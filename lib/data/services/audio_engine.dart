import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart' hide AudioDevice;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/constants/app_constants.dart';
import '../../core/models/track.dart';
import '../../core/models/user_settings.dart';
import '../../core/models/ytm_models.dart';
import '../../core/utils/color_palette_extractor.dart';
import '../../core/utils/local_file_helper.dart';
import '../../core/utils/platform_capabilities.dart';
import '../../core/utils/web_proxy_uri.dart';
import '../database/aetheria_database.dart';
import 'innertube_client.dart';
import 'os_media_bridge.dart';

enum PlaybackLifecycle {
  idle,
  resolvingStream,
  buffering,
  playing,
  paused,
  completed,
  error,
}

enum RepeatSetting { off, all, one }

enum MediaDisplayMode { audio, video }

class PlaybackSnapshot {
  final PlaybackLifecycle lifecycle;
  final Track? currentTrack;
  final List<Track> queue;
  final int currentIndex;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double volume; // 0.0 .. 1.0
  final bool shuffleEnabled;
  final RepeatSetting repeatMode;
  final MediaDisplayMode displayMode;
  final String qualityBadge;
  final String? errorMessage;
  final List<AudioDevice> audioDevices;
  final AudioDevice? selectedDevice;
  final double audioEnergy; // 0..1 gentle envelope for reactive shader

  const PlaybackSnapshot({
    this.lifecycle = PlaybackLifecycle.idle,
    this.currentTrack,
    this.queue = const [],
    this.currentIndex = -1,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.volume = 0.85,
    this.shuffleEnabled = false,
    this.repeatMode = RepeatSetting.off,
    this.displayMode = MediaDisplayMode.audio,
    this.qualityBadge = 'Opus · 160 kbps',
    this.errorMessage,
    this.audioDevices = const [],
    this.selectedDevice,
    this.audioEnergy = 0.0,
  });

  bool get isPlaying => lifecycle == PlaybackLifecycle.playing;
  bool get isLoading =>
      lifecycle == PlaybackLifecycle.resolvingStream ||
      lifecycle == PlaybackLifecycle.buffering;

  PlaybackSnapshot copyWith({
    PlaybackLifecycle? lifecycle,
    Track? currentTrack,
    List<Track>? queue,
    int? currentIndex,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    double? volume,
    bool? shuffleEnabled,
    RepeatSetting? repeatMode,
    MediaDisplayMode? displayMode,
    String? qualityBadge,
    String? errorMessage,
    bool clearError = false,
    List<AudioDevice>? audioDevices,
    AudioDevice? selectedDevice,
    double? audioEnergy,
  }) =>
      PlaybackSnapshot(
        lifecycle: lifecycle ?? this.lifecycle,
        currentTrack: currentTrack ?? this.currentTrack,
        queue: queue ?? this.queue,
        currentIndex: currentIndex ?? this.currentIndex,
        position: position ?? this.position,
        duration: duration ?? this.duration,
        buffered: buffered ?? this.buffered,
        volume: volume ?? this.volume,
        shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
        repeatMode: repeatMode ?? this.repeatMode,
        displayMode: displayMode ?? this.displayMode,
        qualityBadge: qualityBadge ?? this.qualityBadge,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        audioDevices: audioDevices ?? this.audioDevices,
        selectedDevice: selectedDevice ?? this.selectedDevice,
        audioEnergy: audioEnergy ?? this.audioEnergy,
      );
}

class AetheriaAudioEngine {
  final AetheriaDatabase db;
  final InnerTubeClient innerTube;
  final Dio _cacheDio = Dio();

  Player? _player;
  VideoController? _videoController;
  AetheriaOsMediaHandler? _osAudioHandler;
  SmtcBridgeHandle? _smtc;
  Future<void>? _initFuture;

  final StreamController<PlaybackSnapshot> _stateController =
      StreamController<PlaybackSnapshot>.broadcast();
  PlaybackSnapshot _snapshot = const PlaybackSnapshot();
  UserSettings _settings = const UserSettings();

  final Map<String, YtmStreamInfo> _prebufferedStreams = {};
  final Set<String> _cachingTrackIds = {};
  int _playEpoch = 0;
  int _silentRetryCount = 0;
  int? _recoveringErrorEpoch;
  bool _afUnsupportedOnPlatform = false;
  bool _openedFromPlaybackCache = false;
  bool _prebufferedNext = false;
  bool _crossfadingOut = false;
  String? _openedMediaTrackId;
  CancelToken? _webLoadCancelToken;
  Timer? _bufferingDebounceTimer;
  Duration _lastObservedPosition = Duration.zero;
  Timer? _sleepTimer;
  DateTime? _sleepTimerEndsAt;
  final List<StreamSubscription<dynamic>> _subs = [];

  AetheriaAudioEngine({
    required this.db,
    required this.innerTube,
  });

  Stream<PlaybackSnapshot> get stream => _stateController.stream;
  PlaybackSnapshot get current => _snapshot;
  VideoController? get videoController => _videoController;
  DateTime? get sleepTimerEndsAt => _sleepTimerEndsAt;

  VideoController? ensureVideoController() {
    final player = _player;
    if (player == null) return _videoController;
    return _videoController ??= VideoController(player);
  }

  Future<void> initialize(UserSettings settings) {
    final existing = _initFuture;
    if (existing != null) return existing;
    final future = _doInitialize(settings).whenComplete(() {
      if (_player == null) {
        _initFuture = null;
      }
    });
    _initFuture = future;
    return future;
  }

  Future<void> _doInitialize(UserSettings settings) async {
    _settings = settings;
    try {
      MediaKit.ensureInitialized();
      final player = Player(
        configuration: const PlayerConfiguration(
          title: AppConstants.appName,
          bufferSize: 32 * 1024 * 1024,
        ),
      );
      _player = player;
      if (_snapshot.displayMode == MediaDisplayMode.video) {
        _videoController ??= VideoController(player);
      }
      _wirePlayerStreams(player);

      try {
        await applyNativeMpvProperty(player, 'gapless-audio', 'yes');
        await applyNativeMpvProperty(player, 'prefetch-playlist', 'yes');
        await applyNativeMpvProperty(player, 'audio-display', 'no');
        await player.setVolume(_snapshot.volume * 100.0);
        await applyAudioProcessing(settings);
      } catch (_) {}
    } catch (e) {
      debugPrint('MediaKit player init error: $e');
    }
    unawaited(_initOsIntegrations());
  }

  void _wirePlayerStreams(Player player) {
    _subs.add(player.stream.playing.listen((playing) {
      if (_snapshot.lifecycle == PlaybackLifecycle.resolvingStream) return;
      if (!playing && _snapshot.lifecycle == PlaybackLifecycle.buffering) {
        return;
      }
      if (playing) {
        _bufferingDebounceTimer?.cancel();
      }
      final nextLife = playing
          ? PlaybackLifecycle.playing
          : (_snapshot.lifecycle == PlaybackLifecycle.completed
              ? PlaybackLifecycle.completed
              : (_snapshot.currentTrack == null
                  ? PlaybackLifecycle.idle
                  : PlaybackLifecycle.paused));
      _emit(_snapshot.copyWith(lifecycle: nextLife));
      _syncOsPlaybackState();
    }));

    _subs.add(player.stream.buffering.listen((buffering) {
      if (_snapshot.currentTrack == null) return;
      if (buffering &&
          _snapshot.lifecycle != PlaybackLifecycle.resolvingStream &&
          _snapshot.lifecycle != PlaybackLifecycle.paused &&
          _snapshot.lifecycle != PlaybackLifecycle.error) {
        final posAtStart = _snapshot.position;
        _bufferingDebounceTimer?.cancel();
        _bufferingDebounceTimer = Timer(const Duration(milliseconds: 550), () {
          final stillBuffering = _player?.state.buffering ?? false;
          if (stillBuffering &&
              _snapshot.position == posAtStart &&
              _snapshot.lifecycle != PlaybackLifecycle.resolvingStream &&
              _snapshot.lifecycle != PlaybackLifecycle.paused &&
              _snapshot.lifecycle != PlaybackLifecycle.error) {
            _emit(_snapshot.copyWith(lifecycle: PlaybackLifecycle.buffering));
            _syncOsPlaybackState();
          }
        });
      } else if (!buffering) {
        _bufferingDebounceTimer?.cancel();
        if (_snapshot.lifecycle == PlaybackLifecycle.buffering) {
          _emit(_snapshot.copyWith(
            lifecycle: player.state.playing
                ? PlaybackLifecycle.playing
                : PlaybackLifecycle.paused,
          ));
          _syncOsPlaybackState();
        }
      }
    }));

    _subs.add(player.stream.position.listen((pos) {
      final dur = _snapshot.duration;
      final moved = pos != _lastObservedPosition && pos > Duration.zero;
      if (moved) {
        _lastObservedPosition = pos;
        _bufferingDebounceTimer?.cancel();
      }
      // Recover immediately if media_kit Web left lifecycle in buffering while position advances.
      final recoveredLife =
          (moved && _snapshot.lifecycle == PlaybackLifecycle.buffering)
              ? PlaybackLifecycle.playing
              : _snapshot.lifecycle;
      final isNowPlaying = recoveredLife == PlaybackLifecycle.playing;
      final energy = isNowPlaying
          ? (0.35 + 0.35 * math.sin(pos.inMilliseconds / 420.0)).clamp(0.0, 1.0)
          : 0.0;
      _emit(_snapshot.copyWith(
        position: pos,
        audioEnergy: energy,
        lifecycle: recoveredLife,
      ));

      // Pre-buffer next track 15 seconds prior to track end (PRD Section 4.3)
      if (dur.inSeconds > 20 &&
          !_prebufferedNext &&
          (dur - pos).inSeconds <= 15) {
        _prebufferedNext = true;
        unawaited(_prebufferNextTrack());
      }

      // Smart Crossfade trigger
      final cf = _settings.crossfadeSeconds;
      if (cf > 0 &&
          !_crossfadingOut &&
          dur.inSeconds > cf + 4 &&
          (dur - pos).inMilliseconds <= cf * 1000 &&
          hasNext) {
        _crossfadingOut = true;
        unawaited(_performCrossfadeNext(Duration(seconds: cf)));
      }
    }));

    _subs.add(player.stream.duration.listen((dur) {
      if (dur > Duration.zero) {
        var nextTrack = _snapshot.currentTrack;
        if (nextTrack != null &&
            (nextTrack.durationMs == 0 ||
                (nextTrack.durationMs - dur.inMilliseconds).abs() > 2500)) {
          nextTrack = nextTrack.copyWith(durationMs: dur.inMilliseconds);
          db.upsertTrack(nextTrack);
        }
        _emit(_snapshot.copyWith(
          duration: dur,
          currentTrack: nextTrack,
        ));
      }
    }));

    _subs.add(player.stream.buffer.listen((buf) {
      _emit(_snapshot.copyWith(buffered: buf));
    }));

    _subs.add(player.stream.audioDevices.listen((devices) {
      _emit(_snapshot.copyWith(audioDevices: devices));
    }));

    _subs.add(player.stream.audioDevice.listen((device) {
      _emit(_snapshot.copyWith(selectedDevice: device));
    }));

    _subs.add(player.stream.completed.listen((completed) {
      if (completed) {
        _onTrackCompleted();
      }
    }));

    _subs.add(player.stream.error.listen((err) {
      if (err.isNotEmpty) {
        unawaited(_handlePlayerError(err));
      }
    }));
  }

  Future<void> _initOsIntegrations() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _subs.add(session.becomingNoisyEventStream.listen((_) {
        pause();
      }));
      _subs.add(session.interruptionEventStream.listen((event) {
        if (event.begin) {
          if (event.type == AudioInterruptionType.duck) {
            _player?.setVolume((_snapshot.volume * 35.0).clamp(5.0, 100.0));
          } else {
            pause();
          }
        } else {
          if (event.type == AudioInterruptionType.duck) {
            _player?.setVolume(_snapshot.volume * 100.0);
          }
        }
      }));
    } catch (_) {}

    initLinuxMprisIfNeeded();

    if (PlatformCapabilities.isAndroid ||
        PlatformCapabilities.isIOS ||
        PlatformCapabilities.isMacOS ||
        PlatformCapabilities.isLinux) {
      try {
        _osAudioHandler = await AudioService.init(
          builder: () => AetheriaOsMediaHandler(this),
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'com.aetheria.music.playback',
            androidNotificationChannelName: 'Aetheria Music Playback',
            androidNotificationOngoing: true,
            androidStopForegroundOnPause: true,
          ),
        );
      } catch (_) {}
    }

    _smtc = await createWindowsSmtc(
      onPlay: resume,
      onPause: pause,
      onNext: skipNext,
      onPrev: skipPrevious,
      onStop: stop,
    );
  }

  // ==================== PLAYBACK COMMANDS ====================

  Future<void> playTrack(
    Track track, {
    List<Track>? queue,
    bool populateRadioIfSingle = true,
  }) async {
    final effectiveQueue = queue != null && queue.isNotEmpty
        ? List<Track>.from(queue)
        : [track];
    final idx = effectiveQueue.indexWhere((t) => t.id == track.id);
    final resolvedIdx = idx >= 0 ? idx : 0;

    _emit(_snapshot.copyWith(
      queue: effectiveQueue,
      currentIndex: resolvedIdx,
      currentTrack: track,
      position: Duration.zero,
      duration: track.duration,
      clearError: true,
    ));

    await _loadAndPlayIndex(resolvedIdx);

    if (populateRadioIfSingle &&
        effectiveQueue.length <= 1 &&
        !_settings.offlineMode) {
      unawaited(_populateSmartRadio(track));
    }
  }

  Future<void> _loadAndPlayIndex(
    int index, {
    Duration startPosition = Duration.zero,
    bool forceRefresh = false,
  }) async {
    if (index < 0 || index >= _snapshot.queue.length) return;
    final epoch = ++_playEpoch;
    _prebufferedNext = false;
    _crossfadingOut = false;
    _openedFromPlaybackCache = false;
    _recoveringErrorEpoch = null;
    _bufferingDebounceTimer?.cancel();
    _webLoadCancelToken?.cancel('superseded');
    _webLoadCancelToken = CancelToken();

    final track = db.getTrack(_snapshot.queue[index].id) ?? _snapshot.queue[index];
    db.upsertTrack(track);

    final effectiveStart = (track.duration > Duration.zero &&
            startPosition >= track.duration - const Duration(seconds: 2))
        ? Duration.zero
        : startPosition;

    _emit(_snapshot.copyWith(
      currentIndex: index,
      currentTrack: track,
      lifecycle: PlaybackLifecycle.resolvingStream,
      position: effectiveStart,
      duration: track.duration,
      qualityBadge: track.qualityBadgeLabel,
      clearError: true,
    ));
    _syncOsMetadata(track);

    // Extract palette asynchronously for Liquid Glass Mesh Gradient
    unawaited(_ensureTrackPalette(track));

    try {
      String mediaUri;
      String qualityBadge = track.qualityBadgeLabel;
      Map<String, String> streamHeaders = const {};

      // 1. Check explicit offline download first (<80ms target; supports IO files & Web CacheStorage)
      final offlineUri = _snapshot.displayMode == MediaDisplayMode.audio
          ? await resolveOfflinePlaybackUri(track.localAudioPath)
          : null;
      if (track.isOfflineAvailable && offlineUri != null) {
        mediaUri = offlineUri;
        qualityBadge = track.qualityBadgeLabel;
      } else {
        // 2. Check Smart Playback Cache (bypassed when forceRefresh retries after error)
        final cachedPath =
            (!forceRefresh && _snapshot.displayMode == MediaDisplayMode.audio)
                ? db.getPlaybackCachePath(track.id)
                : null;
        if (cachedPath != null && localFileExistsSync(cachedPath)) {
          mediaUri = localFileUriString(cachedPath);
          _openedFromPlaybackCache = true;
          qualityBadge =
              'Cache · ${(track.audioCodec ?? 'Opus').toUpperCase()} · ${track.audioBitrate ?? 160} kbps';
        } else if (_settings.offlineMode) {
          throw StateError(
            'Lagu belum diunduh. Matikan Offline Mode untuk streaming.',
          );
        } else {
          // Resolve from YouTube Music InnerTube
          final includeVideo =
              _snapshot.displayMode == MediaDisplayMode.video;
          final prebuffered = !forceRefresh && !includeVideo
              ? _prebufferedStreams.remove(track.id)
              : null;
          final streamInfo = (prebuffered != null && !prebuffered.isExpired)
              ? prebuffered
              : await innerTube.resolveStream(
                  track.id,
                  quality: _settings.streamQuality,
                  includeVideo: includeVideo,
                  forceRefresh: forceRefresh,
                );
          if (epoch != _playEpoch) return;
          streamHeaders = streamInfo.httpHeaders;
          mediaUri = resolveWebSafeUrl(
            (includeVideo && streamInfo.videoUrl != null)
                ? streamInfo.videoUrl!
                : streamInfo.audioUrl,
          );
          if (kIsWeb && !includeVideo) {
            try {
              final blobUri = await preloadWebPlaybackBlobUrl(
                dio: _cacheDio,
                url: mediaUri,
                trackId: track.id,
                cancelToken: _webLoadCancelToken,
              );
              if (epoch != _playEpoch) return;
              if (blobUri != null && blobUri.isNotEmpty) {
                mediaUri = blobUri;
              }
            } catch (_) {}
          }
          qualityBadge = includeVideo && streamInfo.videoUrl != null
              ? 'Video · HD'
              : '${streamInfo.codec} · ${streamInfo.bitrateKbps} kbps';

          // Persist loudness & codec metadata
          final updatedTrack = track.copyWith(
            loudnessDb: streamInfo.loudnessDb,
            audioCodec: streamInfo.codec.toLowerCase(),
            audioBitrate: streamInfo.bitrateKbps,
          );
          db.upsertTrack(updatedTrack);
          _emit(_snapshot.copyWith(currentTrack: updatedTrack));

          // Smart Playback Cache in background
          if (!includeVideo && !track.isOfflineAvailable) {
            unawaited(_cacheStreamInBackground(
              track.id,
              streamInfo.audioUrl,
              httpHeaders: streamHeaders,
            ));
          }
        }
      }

      if (epoch != _playEpoch) return;

      // Apply per-track loudness normalization compensation
      await _applyTrackVolumeWithLoudness(track);

      _emit(_snapshot.copyWith(
        lifecycle: PlaybackLifecycle.buffering,
        qualityBadge: qualityBadge,
      ));

      if (_player == null) {
        await initialize(_settings);
      }
      final player = _player;
      if (player == null) {
        throw StateError('Audio player gagal diinisialisasi');
      }
      if (_snapshot.displayMode == MediaDisplayMode.video) {
        ensureVideoController();
      }
      await player.open(
        Media(
          mediaUri,
          start: effectiveStart,
          httpHeaders: streamHeaders.isEmpty ? null : streamHeaders,
        ),
        play: true,
      );
      if (epoch != _playEpoch) return;
      _openedMediaTrackId = track.id;
      if (kIsWeb && effectiveStart > Duration.zero) {
        unawaited(
          Future<void>.delayed(
            const Duration(milliseconds: 220),
            () {
              if (epoch == _playEpoch) {
                player.seek(effectiveStart);
              }
            },
          ),
        );
      }

      _silentRetryCount = 0;
      db.recordPlay(track.id);
      _emit(_snapshot.copyWith(lifecycle: PlaybackLifecycle.playing));
      _syncOsPlaybackState();
    } catch (e) {
      if (epoch != _playEpoch) return;
      _emit(_snapshot.copyWith(
        lifecycle: PlaybackLifecycle.error,
        errorMessage: e.toString(),
      ));
      _syncOsPlaybackState();
    }
  }

  Future<void> _handlePlayerError(String error) async {
    final lower = error.toLowerCase();
    final isFilterError = lower.contains('audio filter initialized failed') ||
        lower.contains('option af:') ||
        lower.contains('no such filter') ||
        lower.contains('lavfi');

    final currentEpoch = _playEpoch;
    final track = _snapshot.currentTrack;

    if (isFilterError) {
      _afUnsupportedOnPlatform = true;
      final player = _player;
      if (player != null) {
        try {
          await applyNativeMpvProperty(player, 'af', '');
        } catch (_) {}
      }
      if (track != null &&
          _recoveringErrorEpoch != currentEpoch &&
          _silentRetryCount < AppConstants.streamRefreshMaxRetries) {
        _recoveringErrorEpoch = currentEpoch;
        _silentRetryCount++;
        await _loadAndPlayIndex(
          _snapshot.currentIndex,
          startPosition: _snapshot.position,
          forceRefresh: false,
        );
      }
      return;
    }

    if (track == null || _recoveringErrorEpoch == currentEpoch) {
      return;
    }

    if (_openedFromPlaybackCache) {
      db.deletePlaybackCache(track.id);
      _openedFromPlaybackCache = false;
      if (!_settings.offlineMode &&
          _silentRetryCount < AppConstants.streamRefreshMaxRetries) {
        _recoveringErrorEpoch = currentEpoch;
        _silentRetryCount++;
        await _loadAndPlayIndex(
          _snapshot.currentIndex,
          startPosition: _snapshot.position,
          forceRefresh: true,
        );
        return;
      }
    }

    if (track.isOfflineAvailable || _settings.offlineMode) {
      _emit(_snapshot.copyWith(
        lifecycle: PlaybackLifecycle.error,
        errorMessage: error,
      ));
      return;
    }

    // PRD 11.2: Silent HTTP 403 / expired stream recovery (max 2 attempts)
    if (_silentRetryCount < AppConstants.streamRefreshMaxRetries) {
      _recoveringErrorEpoch = currentEpoch;
      _silentRetryCount++;
      final resumeAt = _snapshot.position;
      await _loadAndPlayIndex(
        _snapshot.currentIndex,
        startPosition: resumeAt,
        forceRefresh: true,
      );
      return;
    }

    _emit(_snapshot.copyWith(
      lifecycle: PlaybackLifecycle.error,
      errorMessage: error,
    ));
  }

  Future<void> _populateSmartRadio(Track seed) async {
    try {
      final next = await innerTube.fetchNext(seed.id);
      if (next.upNextTracks.isEmpty) return;
      final existingIds = _snapshot.queue.map((t) => t.id).toSet();
      final additions =
          next.upNextTracks.where((t) => !existingIds.contains(t.id)).toList();
      if (additions.isNotEmpty && _snapshot.currentTrack?.id == seed.id) {
        _emit(_snapshot.copyWith(queue: [..._snapshot.queue, ...additions]));
      }
    } catch (_) {}
  }

  Future<void> _prebufferNextTrack() async {
    final nextIdx = _nextQueueIndex();
    if (nextIdx == null || _settings.offlineMode) return;
    final nextTrack = _snapshot.queue[nextIdx];
    if (nextTrack.isOfflineAvailable ||
        _prebufferedStreams.containsKey(nextTrack.id)) {
      return;
    }
    try {
      final info = await innerTube.resolveStream(
        nextTrack.id,
        quality: _settings.streamQuality,
      );
      _prebufferedStreams[nextTrack.id] = info;
    } catch (_) {}
  }

  Future<void> _performCrossfadeNext(Duration fadeDuration) async {
    final steps = 10;
    final stepMs = (fadeDuration.inMilliseconds ~/ steps).clamp(40, 1000);
    final baseVol = _snapshot.volume;
    for (int i = steps - 1; i >= 1; i--) {
      if (!_crossfadingOut) return;
      await Future<void>.delayed(Duration(milliseconds: stepMs));
      final factor = math.sin((i / steps) * (math.pi / 2));
      await _player?.setVolume((baseVol * factor * 100).clamp(0.0, 100.0));
    }
    await skipNext();
    await _applyTrackVolumeWithLoudness(_snapshot.currentTrack);
  }

  Future<void> _ensureTrackPalette(Track track) async {
    if (track.palette != null) return;
    try {
      Uint8List? bytes;
      if (localFileExistsSync(track.localThumbnailPath)) {
        bytes = await readLocalFileBytes(track.localThumbnailPath);
      } else if (track.thumbnailUrl.isNotEmpty) {
        final resp = await _cacheDio.get<List<int>>(
          resolveWebSafeUrl(track.thumbnailUrl),
          options: Options(responseType: ResponseType.bytes),
        );
        if (resp.data != null) {
          bytes = Uint8List.fromList(resp.data!);
        }
      }
      if (bytes == null) return;
      final palette = await ColorPaletteExtractor.extractFromBytes(bytes);
      db.updateTrackPalette(track.id, palette);
      if (_snapshot.currentTrack?.id == track.id) {
        _emit(_snapshot.copyWith(
          currentTrack: _snapshot.currentTrack!.copyWith(palette: palette),
        ));
      }
    } catch (_) {}
  }

  Future<void> _cacheStreamInBackground(
    String trackId,
    String url, {
    Map<String, String> httpHeaders = const {},
  }) async {
    if (_cachingTrackIds.contains(trackId) || !PlatformCapabilities.supportsLocalFilesystem) {
      return;
    }
    _cachingTrackIds.add(trackId);
    try {
      final saved = await downloadStreamToCache(
        dio: _cacheDio,
        url: url,
        subDir: 'playback_cache',
        fileName: '$trackId.audio',
        httpHeaders: httpHeaders,
      );
      if (saved != null) {
        db.upsertPlaybackCache(
          trackId: trackId,
          filePath: saved.path,
          fileSizeBytes: saved.size,
        );
        await db.evictPlaybackCacheIfNeeded(
          _settings.smartCacheLimitMb * 1024 * 1024,
        );
      }
    } catch (_) {
    } finally {
      _cachingTrackIds.remove(trackId);
    }
  }

  Future<void> togglePlayPause() async {
    if (_snapshot.isPlaying) {
      await pause();
    } else if (_snapshot.lifecycle == PlaybackLifecycle.completed) {
      await seek(Duration.zero);
      await resume();
    } else if (_snapshot.currentTrack != null) {
      await resume();
    }
  }

  Future<void> pause() async {
    await _player?.pause();
    _emit(_snapshot.copyWith(lifecycle: PlaybackLifecycle.paused));
    _syncOsPlaybackState();
  }

  Future<void> resume() async {
    if (_snapshot.currentTrack != null &&
        (_snapshot.lifecycle == PlaybackLifecycle.error ||
            _openedMediaTrackId != _snapshot.currentTrack!.id)) {
      final resumeAt = _snapshot.position;
      await _loadAndPlayIndex(
        _snapshot.currentIndex >= 0 ? _snapshot.currentIndex : 0,
        startPosition: resumeAt,
        forceRefresh: _snapshot.lifecycle == PlaybackLifecycle.error,
      );
      return;
    }
    await _player?.play();
    _emit(_snapshot.copyWith(lifecycle: PlaybackLifecycle.playing));
    _syncOsPlaybackState();
  }

  /// Restores saved playback position & queue without auto-playing audio on boot.
  void restoreSavedPlaybackState({
    required Track track,
    int positionMs = 0,
    List<Track> queue = const [],
    int currentIndex = 0,
    bool shuffleEnabled = false,
    RepeatSetting repeatMode = RepeatSetting.off,
  }) {
    final effectiveQueue = queue.isNotEmpty ? queue : [track];
    final safeIdx = currentIndex.clamp(0, effectiveQueue.length - 1);
    final pos = Duration(milliseconds: math.max(0, positionMs));
    _openedMediaTrackId = null;
    _emit(_snapshot.copyWith(
      lifecycle: PlaybackLifecycle.paused,
      currentTrack: track,
      queue: effectiveQueue,
      currentIndex: safeIdx,
      position: pos,
      duration: track.duration,
      shuffleEnabled: shuffleEnabled,
      repeatMode: repeatMode,
      qualityBadge: track.qualityBadgeLabel,
      clearError: true,
    ));
    _syncOsMetadata(track);
  }

  Future<void> stop() async {
    await _player?.stop();
    _emit(_snapshot.copyWith(
      lifecycle: PlaybackLifecycle.idle,
      position: Duration.zero,
    ));
    _syncOsPlaybackState();
  }

  Future<void> seek(Duration position) async {
    await _player?.seek(position);
    _emit(_snapshot.copyWith(position: position));
    _syncOsPlaybackState();
  }

  Future<void> setVolume(double volume0to1) async {
    final clamped = volume0to1.clamp(0.0, 1.0);
    _emit(_snapshot.copyWith(volume: clamped));
    await _applyTrackVolumeWithLoudness(_snapshot.currentTrack);
  }

  Future<void> _applyTrackVolumeWithLoudness(Track? track) async {
    double gainFactor = 1.0;
    if (track != null &&
        _settings.loudnessNormalization &&
        track.loudnessDb != 0.0) {
      // Target -14 LUFS loudness compensation (clamped safely)
      final deltaDb = (-14.0 - track.loudnessDb).clamp(-8.0, 6.0);
      gainFactor = math.pow(10.0, deltaDb / 20.0).toDouble().clamp(0.4, 1.35);
    }
    await _player?.setVolume((_snapshot.volume * gainFactor * 100.0).clamp(0.0, 120.0));
  }

  Future<void> setAudioOutputDevice(AudioDevice device) async {
    await _player?.setAudioDevice(device);
    _emit(_snapshot.copyWith(selectedDevice: device));
  }

  Future<void> setDisplayMode(MediaDisplayMode mode) async {
    if (_snapshot.displayMode == mode) return;
    if (mode == MediaDisplayMode.video) {
      ensureVideoController();
    }
    final resumePos = _snapshot.position;
    _emit(_snapshot.copyWith(displayMode: mode));
    if (_snapshot.currentTrack != null) {
      await _loadAndPlayIndex(
        _snapshot.currentIndex,
        startPosition: resumePos,
      );
    }
  }

  void toggleShuffle() {
    _emit(_snapshot.copyWith(shuffleEnabled: !_snapshot.shuffleEnabled));
  }

  void cycleRepeatMode() {
    final next = switch (_snapshot.repeatMode) {
      RepeatSetting.off => RepeatSetting.all,
      RepeatSetting.all => RepeatSetting.one,
      RepeatSetting.one => RepeatSetting.off,
    };
    _emit(_snapshot.copyWith(repeatMode: next));
  }

  bool get hasNext => _nextQueueIndex() != null;

  int? _nextQueueIndex() {
    if (_snapshot.queue.isEmpty) return null;
    if (_snapshot.repeatMode == RepeatSetting.one) {
      return _snapshot.currentIndex;
    }
    if (_snapshot.shuffleEnabled && _snapshot.queue.length > 1) {
      final rnd = math.Random();
      int candidate = _snapshot.currentIndex;
      while (candidate == _snapshot.currentIndex) {
        candidate = rnd.nextInt(_snapshot.queue.length);
      }
      return candidate;
    }
    final next = _snapshot.currentIndex + 1;
    if (next < _snapshot.queue.length) return next;
    if (_snapshot.repeatMode == RepeatSetting.all) return 0;
    return null;
  }

  Future<void> skipNext() async {
    final idx = _nextQueueIndex();
    if (idx == null) {
      _emit(_snapshot.copyWith(lifecycle: PlaybackLifecycle.completed));
      return;
    }
    await _loadAndPlayIndex(idx);
  }

  Future<void> skipPrevious() async {
    if (_snapshot.position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    if (_snapshot.queue.isEmpty) return;
    final prev = _snapshot.currentIndex - 1;
    if (prev >= 0) {
      await _loadAndPlayIndex(prev);
    } else if (_snapshot.repeatMode == RepeatSetting.all) {
      await _loadAndPlayIndex(_snapshot.queue.length - 1);
    } else {
      await seek(Duration.zero);
    }
  }

  Future<void> skipToQueueIndex(int index) async {
    if (index < 0 || index >= _snapshot.queue.length) return;
    await _loadAndPlayIndex(index);
  }

  void addToQueueNext(Track track) {
    final list = List<Track>.from(_snapshot.queue);
    final insertAt = (_snapshot.currentIndex + 1).clamp(0, list.length);
    list.insert(insertAt, track);
    _emit(_snapshot.copyWith(queue: list));
  }

  void addToQueueEnd(Track track) {
    final list = List<Track>.from(_snapshot.queue)..add(track);
    _emit(_snapshot.copyWith(queue: list));
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _snapshot.queue.length) return;
    if (index == _snapshot.currentIndex) return;
    final list = List<Track>.from(_snapshot.queue)..removeAt(index);
    final newIdx = index < _snapshot.currentIndex
        ? _snapshot.currentIndex - 1
        : _snapshot.currentIndex;
    _emit(_snapshot.copyWith(queue: list, currentIndex: newIdx));
  }

  void reorderQueue(int oldIndex, int newIndex) {
    final list = List<Track>.from(_snapshot.queue);
    if (oldIndex < 0 || oldIndex >= list.length) return;
    newIndex = newIndex.clamp(0, list.length - 1);
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);

    int currentIdx = _snapshot.currentIndex;
    if (oldIndex == currentIdx) {
      currentIdx = newIndex;
    } else if (oldIndex < currentIdx && newIndex >= currentIdx) {
      currentIdx--;
    } else if (oldIndex > currentIdx && newIndex <= currentIdx) {
      currentIdx++;
    }
    _emit(_snapshot.copyWith(queue: list, currentIndex: currentIdx));
  }

  void updateCurrentTrackMetadata(Track updated) {
    final list = _snapshot.queue
        .map((t) => t.id == updated.id ? updated : t)
        .toList();
    _emit(_snapshot.copyWith(
      queue: list,
      currentTrack: _snapshot.currentTrack?.id == updated.id
          ? updated
          : _snapshot.currentTrack,
    ));
  }

  void _onTrackCompleted() {
    if (_snapshot.repeatMode == RepeatSetting.one) {
      seek(Duration.zero).then((_) => resume());
      return;
    }
    if (hasNext) {
      skipNext();
    } else {
      _emit(_snapshot.copyWith(lifecycle: PlaybackLifecycle.completed));
      _syncOsPlaybackState();
    }
  }

  Future<void> applyAudioProcessing(UserSettings settings) async {
    _settings = settings;
    final filter = _afUnsupportedOnPlatform
        ? ''
        : (settings.equalizerEnabled
            ? settings.effectiveEqPreset.toMpvAudioFilter(
                spatialCrossfeed: settings.spatialAudioEnabled,
                loudnessNorm: settings.loudnessNormalization,
              )
            : (settings.spatialAudioEnabled
                ? settings.effectiveEqPreset
                    .copyWith(gainsDb: List.filled(10, 0.0))
                    .toMpvAudioFilter(
                      spatialCrossfeed: true,
                      loudnessNorm: false,
                    )
                : ''));
    try {
      final player = _player;
      if (player != null) {
        await applyNativeMpvProperty(player, 'af', filter);
      }
    } catch (_) {}
    await _applyTrackVolumeWithLoudness(_snapshot.currentTrack);
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    if (duration == null) {
      _sleepTimerEndsAt = null;
      return;
    }
    _sleepTimerEndsAt = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () {
      _sleepTimerEndsAt = null;
      pause();
    });
  }

  // ==================== OS MEDIA METADATA & STATE ====================

  void _syncOsMetadata(Track track) {
    final artUri = localFileExistsSync(track.localThumbnailPath)
        ? Uri.tryParse(localFileUriString(track.localThumbnailPath!))
        : (track.thumbnailUrl.isNotEmpty
            ? Uri.tryParse(track.thumbnailUrl)
            : null);

    _osAudioHandler?.publishMediaItem(MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artistDisplay,
      album: track.albumName ?? 'Aetheria',
      duration: track.duration,
      artUri: artUri,
    ));

    _smtc?.updateMetadata(
      title: track.title,
      artist: track.artistDisplay,
      album: track.albumName ?? 'Aetheria',
      thumbnailUrl: track.thumbnailUrl,
    );
  }

  void _syncOsPlaybackState() {
    _osAudioHandler?.publishState(_snapshot);
    _smtc?.updatePlayback(
      isPlaying: _snapshot.lifecycle == PlaybackLifecycle.playing,
      isPaused: _snapshot.lifecycle == PlaybackLifecycle.paused,
      positionMs: _snapshot.position.inMilliseconds,
      durationMs: _snapshot.duration.inMilliseconds,
    );
  }

  void _emit(PlaybackSnapshot next) {
    _snapshot = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    _sleepTimer?.cancel();
    _bufferingDebounceTimer?.cancel();
    _webLoadCancelToken?.cancel('dispose');
    await _smtc?.dispose();
    for (final s in _subs) {
      await s.cancel();
    }
    await _player?.dispose();
    await _stateController.close();
  }
}

class AetheriaOsMediaHandler extends BaseAudioHandler with SeekHandler {
  final AetheriaAudioEngine _engine;

  AetheriaOsMediaHandler(this._engine);

  void publishMediaItem(MediaItem item) {
    mediaItem.add(item);
  }

  void publishState(PlaybackSnapshot snap) {
    final processingState = switch (snap.lifecycle) {
      PlaybackLifecycle.idle => AudioProcessingState.idle,
      PlaybackLifecycle.resolvingStream => AudioProcessingState.loading,
      PlaybackLifecycle.buffering => AudioProcessingState.buffering,
      PlaybackLifecycle.playing ||
      PlaybackLifecycle.paused =>
        AudioProcessingState.ready,
      PlaybackLifecycle.completed => AudioProcessingState.completed,
      PlaybackLifecycle.error => AudioProcessingState.error,
    };

    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (snap.isPlaying) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: processingState,
      playing: snap.isPlaying,
      updatePosition: snap.position,
      bufferedPosition: snap.buffered,
      queueIndex: snap.currentIndex >= 0 ? snap.currentIndex : 0,
    ));
  }

  @override
  Future<void> play() => _engine.resume();

  @override
  Future<void> pause() => _engine.pause();

  @override
  Future<void> stop() => _engine.stop();

  @override
  Future<void> seek(Duration position) => _engine.seek(position);

  @override
  Future<void> skipToNext() => _engine.skipNext();

  @override
  Future<void> skipToPrevious() => _engine.skipPrevious();
}
