import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/constants/app_constants.dart';
import '../../core/models/download_task.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/models/user_settings.dart';
import '../../core/utils/color_palette_extractor.dart';
import '../../core/utils/local_file_helper.dart';
import '../../core/utils/mp3_exporter.dart';
import '../../core/utils/web_proxy_uri.dart';
import '../database/aetheria_database.dart';
import 'innertube_client.dart';
import 'lyrics_engine.dart';
import 'translation_engine.dart';

class StorageReport {
  final int offlineDownloadsBytes;
  final int playbackCacheBytes;
  final int downloadedTrackCount;

  const StorageReport({
    required this.offlineDownloadsBytes,
    required this.playbackCacheBytes,
    required this.downloadedTrackCount,
  });

  int get totalBytes => offlineDownloadsBytes + playbackCacheBytes;
}

/// Concurrent persistent Download Manager supporting HTTP Range pause/resume & atomic 4-asset bundles.
class DownloadManager {
  final AetheriaDatabase db;
  final InnerTubeClient innerTube;
  final LyricsEngine lyricsEngine;
  final TranslationEngine translationEngine;
  final Dio _dio;

  final StreamController<List<DownloadTask>> _queueController =
      StreamController<List<DownloadTask>>.broadcast();
  final StreamController<String> _warningController =
      StreamController<String>.broadcast();
  final StreamController<Track> _completedTrackController =
      StreamController<Track>.broadcast();
  final StreamController<({Track track, String path})> _mp3ExportController =
      StreamController<({Track track, String path})>.broadcast();

  UserSettings _settings = const UserSettings();
  final Map<String, CancelToken> _activeCancels = {};
  final Set<String> _pausedByUser = {};
  bool _pausedForWifi = false;
  bool _isScheduling = false;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  DownloadManager({
    required this.db,
    required this.innerTube,
    required this.lyricsEngine,
    required this.translationEngine,
    Dio? dio,
  }) : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 60),
            ));

  Stream<List<DownloadTask>> get queueStream => _queueController.stream;
  Stream<String> get warningStream => _warningController.stream;
  Stream<Track> get completedTrackStream => _completedTrackController.stream;
  Stream<({Track track, String path})> get mp3ExportStream =>
      _mp3ExportController.stream;
  bool get isPausedForWifi => _pausedForWifi;

  List<DownloadTask> get currentQueue => db.getDownloadQueue();

  Future<void> initialize(UserSettings settings) async {
    _settings = settings;
    _connSub = Connectivity().onConnectivityChanged.listen(_onConnectivity);
    final initial = await Connectivity().checkConnectivity();
    _onConnectivity(initial);
    _emitQueue();
    unawaited(_processQueue());
  }

  void updateSettings(UserSettings settings) {
    _settings = settings;
    unawaited(_checkWifiConstraintAndProcess());
  }

  void _onConnectivity(List<ConnectivityResult> results) {
    final hasWifiOrEth = results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet) ||
        (kIsWeb && results.contains(ConnectivityResult.other));
    final hasAny = !results.contains(ConnectivityResult.none) && results.isNotEmpty;

    if (!kIsWeb && _settings.downloadOverWifiOnly && !hasWifiOrEth) {
      _pausedForWifi = true;
      for (final token in _activeCancels.values) {
        if (!token.isCancelled) token.cancel('wifi_only');
      }
      _activeCancels.clear();
      _emitQueue();
      return;
    }

    _pausedForWifi = false;
    if (hasAny) {
      unawaited(_processQueue());
    }
  }

  Future<void> _checkWifiConstraintAndProcess() async {
    final conn = await Connectivity().checkConnectivity();
    _onConnectivity(conn);
  }

  Future<void> enqueueTrack(
    Track track, {
    QualityProfile? quality,
    int priority = 0,
    bool triggerBrowserSave = true,
  }) async {
    if (track.isOfflineAvailable && localFileExistsSync(track.localAudioPath)) {
      if (quality == QualityProfile.mp3) {
        unawaited(exportTrackAsMp3(track));
        return;
      }
      if (kIsWeb && triggerBrowserSave) {
        final ext = (track.audioCodec ?? 'opus').toLowerCase() == 'opus'
            ? 'webm'
            : 'm4a';
        final safeTitle = '${track.artistDisplay} - ${track.title}'
            .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
            .trim();
        final mediaUrl = buildWebSafeUrl(
          '${Uri.base.origin}/api/media',
          {
            'videoId': track.id,
            'quality': (quality ?? _settings.downloadQuality).key,
            'video': 'false',
          },
        );
        unawaited(
          downloadWebTrackOffline(
            dio: _dio,
            url: mediaUrl,
            trackId: track.id,
            fileName: '${safeTitle.isEmpty ? track.id : safeTitle}.$ext',
            mimeType: ext == 'webm' ? 'audio/webm' : 'audio/mp4',
            cancelToken: CancelToken(),
            onProgress: (_, _) {},
            triggerBrowserSave: true,
          ),
        );
      }
      return;
    }

    _pausedByUser.remove(track.id);
    final savedTrack = track.copyWith(downloadState: DownloadState.queued);
    db.upsertTrack(savedTrack);
    db.enqueueDownload(DownloadTask(
      trackId: track.id,
      priority: priority,
      qualityProfile: quality ?? _settings.downloadQuality,
      addedAt: DateTime.now().millisecondsSinceEpoch,
      state: DownloadState.queued,
      track: savedTrack,
    ));
    _emitQueue();
    unawaited(_processQueue());
  }

  /// Exports an offline track immediately to `.mp3` in Downloads, or queues an
  /// online download + MP3 conversion if not downloaded yet.
  Future<String?> exportTrackAsMp3(Track track) async {
    final current = db.getTrack(track.id) ?? track;
    if (!kIsWeb &&
        current.isOfflineAvailable &&
        localFileExistsSync(current.localAudioPath)) {
      final srcPath = current.localAudioPath!;
      String? exported;
      if (srcPath.toLowerCase().endsWith('.mp3')) {
        exported = await exportMp3ToUserDownloads(
          mp3FilePath: srcPath,
          artist: current.artistDisplay,
          title: current.title,
          fallbackId: current.id,
          customDownloadDir: _settings.customDownloadDir,
        );
      } else {
        final trackDirPath = await resolveTrackDownloadDir(
          customDownloadDir: _settings.customDownloadDir,
          trackId: current.id,
        );
        final destMp3 = p.join(trackDirPath, 'audio.mp3');
        final coverBytes = localFileExistsSync(current.localThumbnailPath)
            ? await readLocalFileBytes(current.localThumbnailPath)
            : null;
        await convertAudioFileToMp3(
          sourcePath: srcPath,
          destMp3Path: destMp3,
          title: current.title,
          artist: current.artistDisplay,
          album: current.albumName,
          coverBytes: coverBytes,
          bitrateKbps: 192,
        );
        if (srcPath != destMp3) {
          await deleteLocalFileIfExists(srcPath);
        }
        final mp3Bytes = await readLocalFileBytes(destMp3);
        db.updateTrackDownload(
          trackId: current.id,
          state: DownloadState.completed,
          localAudioPath: destMp3,
          localThumbnailPath: current.localThumbnailPath,
          audioCodec: 'mp3',
          audioBitrate: 192,
          fileSizeBytes: mp3Bytes?.length ?? current.fileSizeBytes,
        );
        exported = await exportMp3ToUserDownloads(
          mp3FilePath: destMp3,
          artist: current.artistDisplay,
          title: current.title,
          fallbackId: current.id,
          customDownloadDir: _settings.customDownloadDir,
        );
        final refreshed = db.getTrack(current.id);
        if (refreshed != null && !_completedTrackController.isClosed) {
          _completedTrackController.add(refreshed);
        }
      }
      if (!_mp3ExportController.isClosed) {
        _mp3ExportController.add((track: current, path: exported));
      }
      return exported;
    }

    await enqueueTrack(
      current.copyWith(downloadState: DownloadState.none),
      quality: QualityProfile.mp3,
      priority: 1,
      triggerBrowserSave: true,
    );
    return null;
  }

  Future<void> enqueuePlaylist(AetheriaPlaylist playlist) async {
    db.upsertPlaylist(playlist.copyWith(keepOffline: true));
    db.setPlaylistKeepOffline(playlist.id, true);
    for (int i = 0; i < playlist.tracks.length; i++) {
      await enqueueTrack(
        playlist.tracks[i],
        priority: -i,
        triggerBrowserSave: false,
      );
    }
  }

  Future<void> syncKeepOfflinePlaylists() async {
    final keepPlaylists = db.getKeepOfflinePlaylists();
    for (final pl in keepPlaylists) {
      try {
        final detail = await innerTube.fetchCollectionDetail(pl.id);
        if (detail.tracks.isNotEmpty) {
          db.upsertPlaylist(pl.copyWith(
            tracks: detail.tracks,
            trackCount: detail.tracks.length,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ));
          for (final t in detail.tracks) {
            final local = db.getTrack(t.id);
            if (local == null || !local.isOfflineAvailable) {
              await enqueueTrack(t);
            }
          }
        }
      } catch (_) {}
    }
  }

  Future<void> pauseTask(String trackId) async {
    _pausedByUser.add(trackId);
    final token = _activeCancels.remove(trackId);
    if (token != null && !token.isCancelled) {
      token.cancel('user_paused');
    }
    db.updateTrackDownload(trackId: trackId, state: DownloadState.queued);
    _emitQueue();
  }

  Future<void> resumeTask(String trackId) async {
    _pausedByUser.remove(trackId);
    db.updateDownloadProgress(
      trackId: trackId,
      bytesDownloaded: 0,
      totalBytes: 0,
      errorMessage: null,
    );
    db.updateTrackDownload(trackId: trackId, state: DownloadState.queued);
    _emitQueue();
    unawaited(_processQueue());
  }

  Future<void> removeDownload(String trackId) async {
    _pausedByUser.remove(trackId);
    final token = _activeCancels.remove(trackId);
    if (token != null && !token.isCancelled) {
      token.cancel('deleted');
    }
    db.removeDownloadTask(trackId);

    final track = db.getTrack(trackId);
    if (track?.localAudioPath != null) {
      await deleteLocalFileIfExists(track!.localAudioPath);
      await deleteLocalFileIfExists('${track.localAudioPath!}.part');
    }
    if (track?.localThumbnailPath != null) {
      await deleteLocalFileIfExists(track!.localThumbnailPath);
    }

    db.clearTrackDownload(trackId);
    _emitQueue();
  }

  Future<void> _processQueue() async {
    if (_isScheduling || _pausedForWifi || _settings.offlineMode) return;
    _isScheduling = true;
    try {
      final maxConc = _settings.maxConcurrentDownloads.clamp(
        AppConstants.minConcurrentDownloads,
        AppConstants.maxConcurrentDownloads,
      );

      while (_activeCancels.length < maxConc && !_pausedForWifi) {
        final queue = db.getDownloadQueue();
        final next = queue.where((t) {
          return !_activeCancels.containsKey(t.trackId) &&
              !_pausedByUser.contains(t.trackId) &&
              t.state != DownloadState.completed &&
              t.retryCount < 3 &&
              t.errorMessage == null;
        }).firstOrNull;

        if (next == null) break;

        final hasSpace = await _hasSufficientFreeSpace();
        if (!hasSpace) {
          _warningController.add(
            'Ruang penyimpanan di bawah 200 MB. Unduhan dijeda sementara.',
          );
          break;
        }

        final cancelToken = CancelToken();
        _activeCancels[next.trackId] = cancelToken;
        unawaited(_executeAtomicDownload(next, cancelToken));
      }
    } finally {
      _isScheduling = false;
    }
  }

  Future<void> _executeAtomicDownload(
    DownloadTask task,
    CancelToken cancelToken,
  ) async {
    final track = task.track ?? db.getTrack(task.trackId);
    if (track == null) {
      db.removeDownloadTask(task.trackId);
      _activeCancels.remove(task.trackId);
      _emitQueue();
      return;
    }

    try {
      db.updateTrackDownload(
        trackId: track.id,
        state: DownloadState.downloading,
      );
      _emitQueue();

      // 1. Resolve Audio Stream & Save Locally (Native disk or Web CacheStorage + Browser Download)
      final streamInfo = await innerTube.resolveStream(
        track.id,
        quality: task.qualityProfile,
      );
      if (cancelToken.isCancelled) return;

      final wantMp3 = task.qualityProfile.isMp3;
      final isOpus = streamInfo.codec.toLowerCase() == 'opus';
      final ext = kIsWeb
          ? (isOpus ? 'webm' : 'm4a')
          : (isOpus ? 'opus' : 'm4a');

      String audioPath;
      int finalSize;
      String? localCoverPath;
      Uint8List? coverBytes;

      // Fetch cover art first so MP3 ID3 tags include high-res artwork
      if (!kIsWeb && track.thumbnailUrl.isNotEmpty) {
        try {
          final hiResUrl = InnerTubeClient.upgradeThumbnailUrl(
            track.thumbnailUrl,
            size: 1080,
          );
          final coverResp = await _dio.get<List<int>>(
            hiResUrl,
            cancelToken: cancelToken,
            options: Options(responseType: ResponseType.bytes),
          );
          if (coverResp.data != null && coverResp.data!.isNotEmpty) {
            coverBytes = Uint8List.fromList(coverResp.data!);
            final savedCover = await saveBytesToAppSupport(
              subDir: p.join('offline_library', 'tracks', track.id),
              fileName: 'cover.jpg',
              bytes: coverBytes,
            );
            localCoverPath = savedCover?.path;
            final palette =
                await ColorPaletteExtractor.extractFromBytes(coverBytes);
            db.updateTrackPalette(track.id, palette);
          }
        } catch (_) {}
      } else if (localFileExistsSync(track.localThumbnailPath)) {
        coverBytes = await readLocalFileBytes(track.localThumbnailPath);
        localCoverPath = track.localThumbnailPath;
      }

      if (kIsWeb) {
        if (wantMp3) {
          final webMp3 = await downloadAndExportWebMp3(
            dio: _dio,
            url: resolveWebSafeUrl(streamInfo.audioUrl),
            trackId: track.id,
            title: track.title,
            artist: track.artistDisplay,
            album: track.albumName,
            coverBytes: coverBytes,
            cancelToken: cancelToken,
            bitrateKbps: 192,
            onProgress: (downloaded, totalBytes) {
              db.updateDownloadProgress(
                trackId: track.id,
                bytesDownloaded: downloaded,
                totalBytes: totalBytes > 0
                    ? totalBytes
                    : (streamInfo.contentLength ?? 0),
              );
              _emitQueue();
            },
          );
          if (cancelToken.isCancelled) return;
          audioPath = webMp3.audioPath;
          finalSize = webMp3.fileSize;
          if (!_mp3ExportController.isClosed) {
            _mp3ExportController.add((track: track, path: webMp3.exportedPath));
          }
        } else {
          final safeTitle = '${track.artistDisplay} - ${track.title}'
              .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
              .trim();
          final webResult = await downloadWebTrackOffline(
            dio: _dio,
            url: resolveWebSafeUrl(streamInfo.audioUrl),
            trackId: track.id,
            fileName: '${safeTitle.isEmpty ? track.id : safeTitle}.$ext',
            mimeType: isOpus ? 'audio/webm' : 'audio/mp4',
            cancelToken: cancelToken,
            onProgress: (downloaded, totalBytes) {
              db.updateDownloadProgress(
                trackId: track.id,
                bytesDownloaded: downloaded,
                totalBytes: totalBytes > 0
                    ? totalBytes
                    : (streamInfo.contentLength ?? 0),
              );
              _emitQueue();
            },
            triggerBrowserSave: true,
          );
          if (cancelToken.isCancelled) return;
          audioPath = webResult.audioPath;
          finalSize = webResult.fileSize;
        }
      } else {
        final trackDirPath = await resolveTrackDownloadDir(
          customDownloadDir: _settings.customDownloadDir,
          trackId: track.id,
        );
        final rawPath = p.join(trackDirPath, wantMp3 ? 'source.$ext' : 'audio.$ext');
        final dlResult = await downloadFileWithRangeResume(
          dio: _dio,
          url: streamInfo.audioUrl,
          audioPath: rawPath,
          cancelToken: cancelToken,
          initialTotalBytes: streamInfo.contentLength ?? 0,
          httpHeaders: streamInfo.httpHeaders,
          onProgress: (downloaded, totalBytes) {
            db.updateDownloadProgress(
              trackId: track.id,
              bytesDownloaded: downloaded,
              totalBytes: totalBytes,
            );
            _emitQueue();
          },
        );
        if (cancelToken.isCancelled) return;

        if (wantMp3) {
          audioPath = p.join(trackDirPath, 'audio.mp3');
          await convertAudioFileToMp3(
            sourcePath: rawPath,
            destMp3Path: audioPath,
            title: track.title,
            artist: track.artistDisplay,
            album: track.albumName,
            coverBytes: coverBytes,
            bitrateKbps: 192,
          );
          await deleteLocalFileIfExists(rawPath);
          final mp3Bytes = await readLocalFileBytes(audioPath);
          finalSize = mp3Bytes?.length ?? dlResult.fileSize;
          final exportedPath = await exportMp3ToUserDownloads(
            mp3FilePath: audioPath,
            artist: track.artistDisplay,
            title: track.title,
            fallbackId: track.id,
            customDownloadDir: _settings.customDownloadDir,
          );
          if (!_mp3ExportController.isClosed) {
            _mp3ExportController.add((track: track, path: exportedPath));
          }
        } else {
          audioPath = rawPath;
          finalSize = dlResult.fileSize;
        }
      }

      // 4. Bundle Synced Lyrics + Romanization + Translation
      try {
        final lyrics = await lyricsEngine.getLyrics(
          track,
          targetTranslationLang: _settings.translationTargetLang,
        );
        if (lyrics != null && _settings.translationEnabled) {
          await translationEngine.translateLyrics(
            lyrics: lyrics,
            targetLang: _settings.translationTargetLang,
            backend: _settings.translationBackend,
          );
        }
      } catch (_) {}

      // Mark track completed in DB
      db.updateTrackDownload(
        trackId: track.id,
        state: DownloadState.completed,
        localAudioPath: audioPath,
        localThumbnailPath: localCoverPath,
        audioCodec: wantMp3 ? 'mp3' : streamInfo.codec.toLowerCase(),
        audioBitrate: wantMp3 ? 192 : streamInfo.bitrateKbps,
        fileSizeBytes: finalSize,
      );
      db.removeDownloadTask(track.id);
      final updated = db.getTrack(track.id);
      if (updated != null && !_completedTrackController.isClosed) {
        _completedTrackController.add(updated);
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        db.updateTrackDownload(trackId: track.id, state: DownloadState.queued);
      } else {
        db.updateDownloadProgress(
          trackId: track.id,
          bytesDownloaded: task.bytesDownloaded,
          totalBytes: task.totalBytes,
          retryCount: task.retryCount + 1,
          errorMessage: e.message ?? 'Network error',
        );
        db.updateTrackDownload(trackId: track.id, state: DownloadState.failed);
      }
    } catch (e) {
      db.updateDownloadProgress(
        trackId: track.id,
        bytesDownloaded: task.bytesDownloaded,
        totalBytes: task.totalBytes,
        retryCount: task.retryCount + 1,
        errorMessage: e.toString(),
      );
      db.updateTrackDownload(trackId: track.id, state: DownloadState.failed);
    } finally {
      _activeCancels.remove(track.id);
      _emitQueue();
      unawaited(_processQueue());
    }
  }

  /// Checks whether at least 200 MB of free disk space remains (PRD 11.6).
  Future<bool> _hasSufficientFreeSpace() =>
      hasSufficientFreeSpace(_settings.customDownloadDir);

  StorageReport getStorageReport() {
    return StorageReport(
      offlineDownloadsBytes: db.getTotalOfflineDownloadsBytes(),
      playbackCacheBytes: db.getTotalPlaybackCacheBytes(),
      downloadedTrackCount: db.getDownloadedTracks().length,
    );
  }

  Future<void> clearPlaybackCache() => db.clearAllPlaybackCache();

  void _emitQueue() {
    if (!_queueController.isClosed) {
      _queueController.add(db.getDownloadQueue());
    }
  }

  Future<void> dispose() async {
    await _connSub?.cancel();
    for (final c in _activeCancels.values) {
      if (!c.isCancelled) c.cancel('dispose');
    }
    _activeCancels.clear();
    await _queueController.close();
    await _warningController.close();
    await _completedTrackController.close();
    await _mp3ExportController.close();
  }
}
