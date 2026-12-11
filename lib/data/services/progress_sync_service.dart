import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/models/track.dart';
import '../../core/models/user_progress_profile.dart';
import '../../core/models/user_settings.dart';
import '../database/aetheria_database.dart';
import 'audio_engine.dart';

class ProgressSyncState {
  final String? linkedEmail;
  final String? displayName;
  final int? lastSyncedAt;
  final bool isSyncing;
  final String? errorMessage;
  final String? lastTrackTitle;
  final int lastPositionMs;
  final int likedCount;
  final int playlistCount;

  const ProgressSyncState({
    this.linkedEmail,
    this.displayName,
    this.lastSyncedAt,
    this.isSyncing = false,
    this.errorMessage,
    this.lastTrackTitle,
    this.lastPositionMs = 0,
    this.likedCount = 0,
    this.playlistCount = 0,
  });

  bool get isLinked => linkedEmail != null && linkedEmail!.isNotEmpty;

  ProgressSyncState copyWith({
    String? linkedEmail,
    String? displayName,
    int? lastSyncedAt,
    bool? isSyncing,
    String? errorMessage,
    bool clearError = false,
    String? lastTrackTitle,
    int? lastPositionMs,
    int? likedCount,
    int? playlistCount,
  }) =>
      ProgressSyncState(
        linkedEmail: linkedEmail ?? this.linkedEmail,
        displayName: displayName ?? this.displayName,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        isSyncing: isSyncing ?? this.isSyncing,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        lastTrackTitle: lastTrackTitle ?? this.lastTrackTitle,
        lastPositionMs: lastPositionMs ?? this.lastPositionMs,
        likedCount: likedCount ?? this.likedCount,
        playlistCount: playlistCount ?? this.playlistCount,
      );
}

/// Manages linking listener progress (playback position, queue, likes, playlists,
/// lyrics offsets, and settings) with an email address across sessions.
class ProgressSyncService {
  final AetheriaDatabase db;
  final AetheriaAudioEngine audioEngine;
  final Dio _dio;

  final StreamController<ProgressSyncState> _stateController =
      StreamController<ProgressSyncState>.broadcast();

  ProgressSyncState _state = const ProgressSyncState();
  StreamSubscription<PlaybackSnapshot>? _playbackSub;
  Timer? _debounceTimer;
  int _lastAutoSavedAtMs = 0;
  String? _lastSavedTrackId;

  ProgressSyncService({
    required this.db,
    required this.audioEngine,
    Dio? dio,
  }) : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
            )) {
    final savedEmail = db.getLinkedEmail();
    if (savedEmail != null && savedEmail.isNotEmpty) {
      _state = ProgressSyncState(
        linkedEmail: savedEmail,
        displayName: _defaultNameForEmail(savedEmail),
        likedCount: db.getLikedTracks().length,
        playlistCount: db.getAllPlaylists().length,
      );
    }
    _playbackSub = audioEngine.stream.listen(_onPlaybackSnapshot);
  }

  Stream<ProgressSyncState> get stream => _stateController.stream;
  ProgressSyncState get current => _state;

  bool get _hasLocalServerBackend {
    if (!kIsWeb) return false;
    final host = Uri.base.host;
    return host == 'localhost' || host == '127.0.0.1' || host == '[::1]';
  }

  static String _defaultNameForEmail(String email) {
    final at = email.indexOf('@');
    if (at <= 0) return email;
    return email.substring(0, at);
  }

  void _emit(ProgressSyncState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void _onPlaybackSnapshot(PlaybackSnapshot snap) {
    final email = _state.linkedEmail;
    if (email == null || email.isEmpty) return;

    final track = snap.currentTrack;
    final now = DateTime.now().millisecondsSinceEpoch;
    final trackChanged = track?.id != _lastSavedTrackId && track != null;
    final pausedWithProgress =
        snap.lifecycle == PlaybackLifecycle.paused && snap.position.inSeconds > 0;
    final periodicDue = snap.isPlaying && (now - _lastAutoSavedAtMs) >= 5000;

    if (trackChanged || periodicDue) {
      _lastSavedTrackId = track?.id;
      _lastAutoSavedAtMs = now;
      unawaited(saveCurrentProgress());
    } else if (pausedWithProgress && (now - _lastAutoSavedAtMs) >= 1200) {
      _lastAutoSavedAtMs = now;
      unawaited(saveCurrentProgress());
    }
  }

  void scheduleSave() {
    if (!_state.isLinked) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(saveCurrentProgress());
    });
  }

  Future<UserSettings?> restoreLinkedSessionOnBoot() async {
    final email = db.getLinkedEmail();
    if (email == null || email.isEmpty) return null;
    final res = await linkAndSyncEmail(
      email,
      restoreIfFound: true,
      overwriteActiveTrack: false,
    );
    return res.restoredSettings;
  }

  Future<({bool restored, String message, UserSettings? restoredSettings})>
      linkAndSyncEmail(
    String rawEmail, {
    String? displayName,
    bool restoreIfFound = true,
    bool overwriteActiveTrack = true,
  }) async {
    if (!UserProgressProfile.isValidEmail(rawEmail)) {
      _emit(_state.copyWith(errorMessage: 'Masukkan alamat email yang valid.'));
      return (
        restored: false,
        message: 'Masukkan alamat email yang valid.',
        restoredSettings: null,
      );
    }

    final email = UserProgressProfile.normalizeEmail(rawEmail);
    final chosenName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : _defaultNameForEmail(email);

    _emit(_state.copyWith(
      linkedEmail: email,
      displayName: chosenName,
      isSyncing: true,
      clearError: true,
    ));
    db.setLinkedEmail(email);

    UserProgressProfile? loaded;
    if (_hasLocalServerBackend) {
      try {
        final resp = await _dio.get<dynamic>(
          '${Uri.base.origin}/api/profile',
          queryParameters: {'email': email},
          options: Options(validateStatus: (s) => s != null && s < 500),
        );
        if (resp.statusCode == 200 && resp.data != null) {
          final map = resp.data is Map<String, dynamic>
              ? resp.data as Map<String, dynamic>
              : jsonDecode(resp.data.toString()) as Map<String, dynamic>;
          loaded = UserProgressProfile.fromJson(map);
        }
      } catch (_) {}
    }

    if (loaded == null) {
      final rawLocal = db.getSavedProgressJson(email);
      if (rawLocal != null && rawLocal.isNotEmpty) {
        try {
          loaded = UserProgressProfile.fromJson(
            jsonDecode(rawLocal) as Map<String, dynamic>,
          );
        } catch (_) {}
      }
    }

    final hasMeaningfulProgress = loaded != null &&
        (loaded.currentTrack != null ||
            loaded.likedTracks.isNotEmpty ||
            loaded.playlists.isNotEmpty ||
            loaded.lyricsOffsets.isNotEmpty ||
            loaded.recentTracks.isNotEmpty);

    if (restoreIfFound && hasMeaningfulProgress) {
      final profile = loaded;
      for (final t in profile.recentTracks) {
        db.upsertTrack(t);
      }
      for (final t in profile.likedTracks) {
        db.upsertTrack(t.copyWith(isLiked: true));
        db.setTrackLiked(t.id, true);
      }
      for (final pl in profile.playlists) {
        db.upsertPlaylist(pl);
      }
      if (profile.lyricsOffsets.isNotEmpty) {
        db.restoreLyricsOffsetsMap(profile.lyricsOffsets);
      }
      db.saveSettings(profile.settings);

      if (profile.currentTrack != null &&
          (overwriteActiveTrack || audioEngine.current.currentTrack == null)) {
        final repeat = profile.repeatModeIndex >= 0 &&
                profile.repeatModeIndex < RepeatSetting.values.length
            ? RepeatSetting.values[profile.repeatModeIndex]
            : RepeatSetting.off;
        audioEngine.restoreSavedPlaybackState(
          track: profile.currentTrack!,
          positionMs: profile.positionMs,
          queue: profile.queue,
          currentIndex: profile.currentIndex,
          shuffleEnabled: profile.shuffleEnabled,
          repeatMode: repeat,
        );
      }

      db.saveProgressJson(email, jsonEncode(profile.toJson()));
      _emit(ProgressSyncState(
        linkedEmail: email,
        displayName:
            profile.displayName.isNotEmpty ? profile.displayName : chosenName,
        lastSyncedAt: profile.lastSyncedAt,
        isSyncing: false,
        lastTrackTitle: profile.currentTrack?.title,
        lastPositionMs: profile.positionMs,
        likedCount: profile.likedTracks.length,
        playlistCount: profile.playlists.length,
      ));
      return (
        restored: true,
        message:
            'Progress dipulihkan untuk $email (${profile.likedTracks.length} lagu disukai).',
        restoredSettings: profile.settings,
      );
    }

    final saved = await saveCurrentProgress(
      emailOverride: email,
      displayNameOverride: chosenName,
    );
    return (
      restored: false,
      message: saved
          ? 'Email $email ditautkan & progress disimpan.'
          : 'Email $email ditautkan secara lokal.',
      restoredSettings: null,
    );
  }

  Future<bool> saveCurrentProgress({
    String? emailOverride,
    String? displayNameOverride,
  }) async {
    final email = emailOverride ?? _state.linkedEmail ?? db.getLinkedEmail();
    if (email == null || email.isEmpty) return false;

    final normalized = UserProgressProfile.normalizeEmail(email);
    final name = displayNameOverride ??
        _state.displayName ??
        _defaultNameForEmail(normalized);
    final snap = audioEngine.current;
    final liked = db.getLikedTracks();
    final recent = db.getRecentlyPlayed(limit: 40);
    final playlists = db.getAllPlaylists();
    final offsets = db.getAllLyricsOffsets();
    final settings = db.loadSettings();
    final now = DateTime.now().millisecondsSinceEpoch;

    final profile = UserProgressProfile(
      email: normalized,
      displayName: name,
      lastSyncedAt: now,
      currentTrack: snap.currentTrack,
      positionMs: snap.position.inMilliseconds,
      currentIndex: snap.currentIndex < 0 ? 0 : snap.currentIndex,
      queue: List<Track>.from(snap.queue),
      shuffleEnabled: snap.shuffleEnabled,
      repeatModeIndex: snap.repeatMode.index,
      likedTracks: liked,
      recentTracks: recent,
      playlists: playlists,
      lyricsOffsets: offsets,
      settings: settings,
    );

    final encoded = jsonEncode(profile.toJson());
    db.saveProgressJson(normalized, encoded);

    bool remoteOk = false;
    if (_hasLocalServerBackend) {
      try {
        final resp = await _dio.post<dynamic>(
          '${Uri.base.origin}/api/profile',
          data: encoded,
          options: Options(
            headers: const {'Content-Type': 'application/json'},
          ),
        );
        remoteOk = resp.statusCode == 200;
      } catch (_) {}
    }

    _emit(ProgressSyncState(
      linkedEmail: normalized,
      displayName: name,
      lastSyncedAt: now,
      isSyncing: false,
      lastTrackTitle: snap.currentTrack?.title,
      lastPositionMs: snap.position.inMilliseconds,
      likedCount: liked.length,
      playlistCount: playlists.length,
    ));
    return remoteOk || !_hasLocalServerBackend;
  }

  Future<void> unlinkEmail() async {
    _debounceTimer?.cancel();
    db.setLinkedEmail(null);
    _emit(const ProgressSyncState());
  }

  Future<void> dispose() async {
    _debounceTimer?.cancel();
    await _playbackSub?.cancel();
    await _stateController.close();
  }
}
