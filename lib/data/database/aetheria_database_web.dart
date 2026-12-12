import 'dart:convert';
import 'package:web/web.dart' as web;

import '../../core/models/download_task.dart';
import '../../core/models/lyrics_model.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/models/user_settings.dart';

/// Web-compatible persistence implementation backed by localStorage & memory store.
class AetheriaDatabase {
  static const _settingsKey = 'aetheria_user_settings_v1';
  static const _tracksKey = 'aetheria_tracks_v1';
  static const _playlistsKey = 'aetheria_playlists_v1';
  static const _linkedEmailKey = 'aetheria_linked_email_v1';
  static const _lyricsOffsetsKey = 'aetheria_lyrics_offsets_v1';
  static const _profilePrefix = 'aetheria_profile_v1_';

  final Map<String, Track> _tracks = {};
  final Map<String, AetheriaPlaylist> _playlists = {};
  final Map<String, SyncedLyrics> _lyrics = {};
  final Map<String, int> _lyricsOffsets = {};
  final Map<String, DownloadTask> _downloads = {};
  UserSettings _settings = const UserSettings();

  AetheriaDatabase._() {
    _restoreSettings();
    _restoreLibrary();
    _restoreLyricsOffsets();
  }

  static Future<AetheriaDatabase> open({String? customDirectory}) async =>
      AetheriaDatabase._();

  factory AetheriaDatabase.inMemory() => AetheriaDatabase._();

  void _restoreSettings() {
    try {
      final raw = web.window.localStorage.getItem(_settingsKey);
      if (raw != null && raw.isNotEmpty) {
        _settings = UserSettings.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}
  }

  void _restoreLyricsOffsets() {
    try {
      final raw = web.window.localStorage.getItem(_lyricsOffsetsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final v = (entry.value as num?)?.toInt();
          if (v != null) _lyricsOffsets[entry.key] = v;
        }
      }
    } catch (_) {}
  }

  void _persistLyricsOffsets() {
    try {
      web.window.localStorage
          .setItem(_lyricsOffsetsKey, jsonEncode(_lyricsOffsets));
    } catch (_) {}
  }

  void _restoreLibrary() {
    try {
      final rawTracks = web.window.localStorage.getItem(_tracksKey);
      if (rawTracks != null && rawTracks.isNotEmpty) {
        final decoded = jsonDecode(rawTracks) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final m = Map<String, dynamic>.from(entry.value as Map);
          final t = Track.fromJson(m);
          _tracks[t.id] = t;
        }
      }
      final rawPls = web.window.localStorage.getItem(_playlistsKey);
      if (rawPls != null && rawPls.isNotEmpty) {
        final list = jsonDecode(rawPls) as List<dynamic>;
        for (final item in list) {
          final m = Map<String, dynamic>.from(item as Map);
          final trackIds = (m['trackIds'] as List<dynamic>? ?? const [])
              .cast<String>();
          final plTracks = trackIds
              .map((id) => _tracks[id])
              .whereType<Track>()
              .toList();
          final pl = AetheriaPlaylist(
            id: m['id'] as String,
            title: m['title'] as String,
            description: m['description'] as String?,
            thumbnailUrl: (m['thumbnailUrl'] as String?) ?? '',
            isYtmSynced: (m['isYtmSynced'] as bool?) ?? true,
            keepOffline: (m['keepOffline'] as bool?) ?? false,
            trackCount: (m['trackCount'] as num?)?.toInt() ?? plTracks.length,
            updatedAt: (m['updatedAt'] as num?)?.toInt() ?? 0,
            tracks: plTracks,
          );
          _playlists[pl.id] = pl;
        }
      }
    } catch (_) {}
  }

  void _persistTracks() {
    try {
      final interesting = <String, dynamic>{};
      for (final t in _tracks.values) {
        if (t.isLiked ||
            t.isOfflineAvailable ||
            t.lastPlayedAt != null ||
            t.playCount > 0) {
          interesting[t.id] = t.toJson();
        }
      }
      web.window.localStorage.setItem(_tracksKey, jsonEncode(interesting));
    } catch (_) {}
  }

  void _persistPlaylists() {
    try {
      final list = _playlists.values
          .map((pl) => {
                'id': pl.id,
                'title': pl.title,
                'description': pl.description,
                'thumbnailUrl': pl.thumbnailUrl,
                'isYtmSynced': pl.isYtmSynced,
                'keepOffline': pl.keepOffline,
                'trackCount': pl.trackCount,
                'updatedAt': pl.updatedAt,
                'trackIds': pl.tracks.map((t) => t.id).toList(),
              })
          .toList();
      web.window.localStorage.setItem(_playlistsKey, jsonEncode(list));
    } catch (_) {}
  }

  UserSettings loadSettings() => _settings;

  void saveSettings(UserSettings settings) {
    _settings = settings;
    try {
      web.window.localStorage
          .setItem(_settingsKey, jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  String? getLinkedEmail() {
    try {
      final raw = web.window.localStorage.getItem(_linkedEmailKey);
      return (raw == null || raw.isEmpty) ? null : raw;
    } catch (_) {
      return null;
    }
  }

  void setLinkedEmail(String? email) {
    try {
      if (email == null || email.trim().isEmpty) {
        web.window.localStorage.removeItem(_linkedEmailKey);
      } else {
        web.window.localStorage
            .setItem(_linkedEmailKey, email.trim().toLowerCase());
      }
    } catch (_) {}
  }

  String? getSavedProgressJson(String email) {
    try {
      return web.window.localStorage
          .getItem('$_profilePrefix${email.trim().toLowerCase()}');
    } catch (_) {
      return null;
    }
  }

  void saveProgressJson(String email, String json) {
    try {
      web.window.localStorage
          .setItem('$_profilePrefix${email.trim().toLowerCase()}', json);
    } catch (_) {}
  }

  Track? getTrack(String id) => _tracks[id];

  void upsertTrack(Track track) {
    final existing = _tracks[track.id];
    _tracks[track.id] = existing == null
        ? track
        : track.copyWith(
            palette: track.palette ?? existing.palette,
            isLiked: track.isLiked || existing.isLiked,
            localAudioPath: track.localAudioPath ?? existing.localAudioPath,
            localThumbnailPath:
                track.localThumbnailPath ?? existing.localThumbnailPath,
            downloadState:
                existing.isOfflineAvailable ? existing.downloadState : track.downloadState,
            audioCodec: track.audioCodec ?? existing.audioCodec,
            audioBitrate: track.audioBitrate ?? existing.audioBitrate,
            fileSizeBytes: track.fileSizeBytes > 0
                ? track.fileSizeBytes
                : existing.fileSizeBytes,
            durationMs:
                track.durationMs > 0 ? track.durationMs : existing.durationMs,
            playCount:
                track.playCount > 0 ? track.playCount : existing.playCount,
            lastPlayedAt: track.lastPlayedAt ?? existing.lastPlayedAt,
          );
    _persistTracks();
  }

  void updateTrackPalette(String trackId, TrackPalette palette) {
    final t = _tracks[trackId];
    if (t != null) {
      _tracks[trackId] = t.copyWith(palette: palette);
      _persistTracks();
    }
  }

  void updateTrackDownload({
    required String trackId,
    required DownloadState state,
    String? localAudioPath,
    String? localThumbnailPath,
    String? audioCodec,
    int? audioBitrate,
    int? fileSizeBytes,
  }) {
    final t = _tracks[trackId];
    if (t == null) return;
    _tracks[trackId] = t.copyWith(
      downloadState: state,
      localAudioPath: localAudioPath ?? t.localAudioPath,
      localThumbnailPath: localThumbnailPath ?? t.localThumbnailPath,
      audioCodec: audioCodec ?? t.audioCodec,
      audioBitrate: audioBitrate ?? t.audioBitrate,
      fileSizeBytes: fileSizeBytes ?? t.fileSizeBytes,
    );
    _persistTracks();
  }

  void clearTrackDownload(String trackId) {
    final t = _tracks[trackId];
    if (t == null) return;
    _tracks[trackId] = Track(
      id: t.id,
      title: t.title,
      artists: t.artists,
      albumId: t.albumId,
      albumName: t.albumName,
      durationMs: t.durationMs,
      thumbnailUrl: t.thumbnailUrl,
      loudnessDb: t.loudnessDb,
      isExplicit: t.isExplicit,
      isVideo: t.isVideo,
      downloadState: DownloadState.none,
      isLiked: t.isLiked,
      playCount: t.playCount,
      lastPlayedAt: t.lastPlayedAt,
      createdAt: t.createdAt,
      palette: t.palette,
    );
    _persistTracks();
  }

  void recordPlay(String trackId) {
    final t = _tracks[trackId];
    if (t != null) {
      _tracks[trackId] = t.copyWith(
        playCount: t.playCount + 1,
        lastPlayedAt: DateTime.now().millisecondsSinceEpoch,
      );
      _persistTracks();
    }
  }

  void setTrackLiked(String trackId, bool liked) {
    final t = _tracks[trackId];
    if (t != null) {
      _tracks[trackId] = t.copyWith(isLiked: liked);
      _persistTracks();
    }
  }

  List<Track> getDownloadedTracks({String sortBy = 'recent'}) {
    final list = _tracks.values
        .where((t) => t.downloadState == DownloadState.completed)
        .toList();
    switch (sortBy) {
      case 'title':
        list.sort((a, b) => a.title.compareTo(b.title));
        break;
      case 'artist':
        list.sort((a, b) => a.artistDisplay.compareTo(b.artistDisplay));
        break;
      case 'plays':
        list.sort((a, b) => b.playCount.compareTo(a.playCount));
        break;
      default:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return list;
  }

  List<Track> getLikedTracks() =>
      _tracks.values.where((t) => t.isLiked).toList();

  List<Track> getRecentlyPlayed({int limit = 25}) {
    final list =
        _tracks.values.where((t) => t.lastPlayedAt != null).toList()
          ..sort((a, b) =>
              (b.lastPlayedAt ?? 0).compareTo(a.lastPlayedAt ?? 0));
    return list.take(limit).toList();
  }

  List<Track> searchLocalTracks(String query, {bool offlineOnly = false}) {
    final base = offlineOnly
        ? _tracks.values.where((t) => t.isOfflineAvailable)
        : _tracks.values;
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return offlineOnly ? base.toList() : getRecentlyPlayed(limit: 30);
    }
    return base.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.artistDisplay.toLowerCase().contains(q);
    }).toList();
  }

  void upsertPlaylist(AetheriaPlaylist playlist) {
    _playlists[playlist.id] = playlist;
    for (final t in playlist.tracks) {
      upsertTrack(t);
    }
    _persistPlaylists();
  }

  void setPlaylistKeepOffline(String playlistId, bool keepOffline) {
    final pl = _playlists[playlistId];
    if (pl != null) {
      _playlists[playlistId] = pl.copyWith(keepOffline: keepOffline);
      _persistPlaylists();
    }
  }

  List<AetheriaPlaylist> getAllPlaylists() => _playlists.values.toList();

  List<AetheriaPlaylist> getKeepOfflinePlaylists() =>
      _playlists.values.where((p) => p.keepOffline).toList();

  List<Track> getPlaylistTracks(String playlistId) =>
      _playlists[playlistId]?.tracks ?? const [];

  SyncedLyrics? getCachedLyrics(String trackId, {String? targetLang}) =>
      _lyrics[trackId];

  void saveLyricsCache(SyncedLyrics lyrics) {
    final off =
        lyrics.offsetMs != 0 ? lyrics.offsetMs : (_lyricsOffsets[lyrics.trackId] ?? 0);
    _lyrics[lyrics.trackId] = lyrics.copyWith(offsetMs: off);
  }

  void updateLyricsOffset(String trackId, int offsetMs) {
    final l = _lyrics[trackId];
    if (l != null) _lyrics[trackId] = l.copyWith(offsetMs: offsetMs);
    if (offsetMs == 0) {
      _lyricsOffsets.remove(trackId);
    } else {
      _lyricsOffsets[trackId] = offsetMs;
    }
    _persistLyricsOffsets();
  }

  Map<String, int> getAllLyricsOffsets() => Map<String, int>.from(_lyricsOffsets);

  void restoreLyricsOffsetsMap(Map<String, int> offsets) {
    _lyricsOffsets
      ..clear()
      ..addAll(offsets);
    for (final e in offsets.entries) {
      final l = _lyrics[e.key];
      if (l != null) _lyrics[e.key] = l.copyWith(offsetMs: e.value);
    }
    _persistLyricsOffsets();
  }

  void saveLyricsTranslation({
    required String trackId,
    required String targetLang,
    required List<String> translatedLines,
    required String engine,
  }) {
    final l = _lyrics[trackId];
    if (l == null) return;
    final merged = List<LyricLine>.generate(l.lines.length, (i) {
      return l.lines[i].copyWith(
        translation:
            i < translatedLines.length ? translatedLines[i] : l.lines[i].translation,
      );
    });
    _lyrics[trackId] = l.copyWith(
      lines: merged,
      targetLanguage: targetLang,
      translationEngine: engine,
    );
  }

  void enqueueDownload(DownloadTask task) {
    _downloads[task.trackId] = task;
  }

  void updateDownloadProgress({
    required String trackId,
    required int bytesDownloaded,
    required int totalBytes,
    int? retryCount,
    String? errorMessage,
  }) {
    final existing = _downloads[trackId];
    if (existing == null) return;
    _downloads[trackId] = existing.copyWith(
      bytesDownloaded: bytesDownloaded,
      totalBytes: totalBytes > 0 ? totalBytes : existing.totalBytes,
      retryCount: retryCount,
      errorMessage: errorMessage,
      state: errorMessage != null
          ? DownloadState.failed
          : (bytesDownloaded > 0 ? DownloadState.downloading : existing.state),
    );
  }

  void removeDownloadTask(String trackId) => _downloads.remove(trackId);

  List<DownloadTask> getDownloadQueue() {
    final list = _downloads.values.toList()
      ..sort((a, b) {
        final p = b.priority.compareTo(a.priority);
        return p != 0 ? p : a.addedAt.compareTo(b.addedAt);
      });
    return list;
  }

  String? getPlaybackCachePath(String trackId) => null;

  void deletePlaybackCache(String trackId) {}

  void upsertPlaybackCache({
    required String trackId,
    required String filePath,
    required int fileSizeBytes,
  }) {}

  int getTotalPlaybackCacheBytes() => 0;

  String? getAppFlag(String key) {
    try {
      return web.window.localStorage.getItem('aetheria_flag_$key');
    } catch (_) {
      return null;
    }
  }

  void setAppFlag(String key, String value) {
    try {
      web.window.localStorage.setItem('aetheria_flag_$key', value);
    } catch (_) {}
  }

  int getTotalOfflineDownloadsBytes() => _tracks.values
      .where((t) => t.downloadState == DownloadState.completed)
      .fold<int>(0, (sum, t) => sum + t.fileSizeBytes);

  Future<int> evictPlaybackCacheIfNeeded(int maxBytes) async => 0;

  Future<void> clearAllPlaybackCache() async {}

  void close() {}
}
