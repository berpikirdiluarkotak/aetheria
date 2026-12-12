import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/download_task.dart';
import '../core/models/lyrics_model.dart';
import '../core/models/playlist.dart';
import '../core/models/track.dart';
import '../core/models/user_settings.dart';
import '../core/models/ytm_models.dart';
import '../data/database/aetheria_database.dart';
import '../data/secure/credential_store.dart';
import '../data/services/audio_engine.dart';
import '../data/services/desktop_integration.dart';
import '../data/services/download_manager.dart';
import '../data/services/innertube_client.dart';
import '../data/services/lyrics_engine.dart';
import '../data/services/progress_sync_service.dart';
import '../data/services/starter_music_seeder.dart';
import '../data/services/translation_engine.dart';

// ==================== CORE SINGLETON PROVIDERS ====================

final databaseProvider = Provider<AetheriaDatabase>((ref) {
  throw UnimplementedError('databaseProvider must be overridden in main()');
});

final credentialStoreProvider = Provider<CredentialStore>((ref) {
  throw UnimplementedError('credentialStoreProvider must be overridden');
});

final innerTubeProvider = Provider<InnerTubeClient>((ref) {
  throw UnimplementedError('innerTubeProvider must be overridden');
});

final audioEngineProvider = Provider<AetheriaAudioEngine>((ref) {
  throw UnimplementedError('audioEngineProvider must be overridden');
});

final lyricsEngineProvider = Provider<LyricsEngine>((ref) {
  throw UnimplementedError('lyricsEngineProvider must be overridden');
});

final translationEngineProvider = Provider<TranslationEngine>((ref) {
  throw UnimplementedError('translationEngineProvider must be overridden');
});

final downloadManagerProvider = Provider<DownloadManager>((ref) {
  throw UnimplementedError('downloadManagerProvider must be overridden');
});

final desktopIntegrationProvider = Provider<DesktopAndDisplayIntegration>((ref) {
  throw UnimplementedError('desktopIntegrationProvider must be overridden');
});

final progressSyncServiceProvider = Provider<ProgressSyncService>((ref) {
  final svc = ProgressSyncService(
    db: ref.read(databaseProvider),
    audioEngine: ref.read(audioEngineProvider),
  );
  ref.onDispose(svc.dispose);
  return svc;
});

final progressSyncStreamProvider = StreamProvider<ProgressSyncState>((ref) async* {
  final svc = ref.read(progressSyncServiceProvider);
  yield svc.current;
  yield* svc.stream;
});

final progressSyncProvider = Provider<ProgressSyncState>((ref) {
  return ref.watch(progressSyncStreamProvider).asData?.value ??
      ref.read(progressSyncServiceProvider).current;
});

// ==================== SETTINGS & NETWORK ====================

class SettingsNotifier extends Notifier<UserSettings> {
  @override
  UserSettings build() {
    return ref.read(databaseProvider).loadSettings();
  }

  Future<void> update(UserSettings Function(UserSettings) transform) async {
    final next = transform(state);
    state = next;
    ref.read(databaseProvider).saveSettings(next);
    await ref.read(audioEngineProvider).applyAudioProcessing(next);
    ref.read(downloadManagerProvider).updateSettings(next);
    await ref
        .read(desktopIntegrationProvider)
        .setMinimizeToTray(next.minimizeToTray);
    ref.read(progressSyncServiceProvider).scheduleSave();
  }

  Future<void> reloadFromDb() async {
    final loaded = ref.read(databaseProvider).loadSettings();
    state = loaded;
    await ref.read(audioEngineProvider).applyAudioProcessing(loaded);
    ref.read(downloadManagerProvider).updateSettings(loaded);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, UserSettings>(
  SettingsNotifier.new,
);

final networkOnlineProvider = StreamProvider<bool>((ref) async* {
  final conn = Connectivity();
  bool hasNet(List<ConnectivityResult> res) =>
      res.isNotEmpty && !res.contains(ConnectivityResult.none);

  yield hasNet(await conn.checkConnectivity());
  await for (final event in conn.onConnectivityChanged) {
    yield hasNet(event);
  }
});

final effectiveOfflineProvider = Provider<bool>((ref) {
  final manualOffline = ref.watch(settingsProvider.select((s) => s.offlineMode));
  final networkAsync = ref.watch(networkOnlineProvider);
  final networkOnline = networkAsync.asData?.value ?? true;
  return manualOffline || !networkOnline;
});

// ==================== NAVIGATION & UI SHELL STATE ====================

enum AppNavDestination { home, explore, search, library, you }

enum DesktopInspectorMode { queue, lyrics, audioEq }

class NavigationState {
  final AppNavDestination tab;
  final bool nowPlayingOpen;
  final bool lyricsOverlayOpen;
  final DesktopInspectorMode desktopInspector;
  final bool inspectorVisible;
  final bool sidebarCollapsed;
  final bool isDesktopMiniPlayer;

  const NavigationState({
    this.tab = AppNavDestination.home,
    this.nowPlayingOpen = false,
    this.lyricsOverlayOpen = false,
    this.desktopInspector = DesktopInspectorMode.lyrics,
    this.inspectorVisible = true,
    this.sidebarCollapsed = false,
    this.isDesktopMiniPlayer = false,
  });

  NavigationState copyWith({
    AppNavDestination? tab,
    bool? nowPlayingOpen,
    bool? lyricsOverlayOpen,
    DesktopInspectorMode? desktopInspector,
    bool? inspectorVisible,
    bool? sidebarCollapsed,
    bool? isDesktopMiniPlayer,
  }) =>
      NavigationState(
        tab: tab ?? this.tab,
        nowPlayingOpen: nowPlayingOpen ?? this.nowPlayingOpen,
        lyricsOverlayOpen: lyricsOverlayOpen ?? this.lyricsOverlayOpen,
        desktopInspector: desktopInspector ?? this.desktopInspector,
        inspectorVisible: inspectorVisible ?? this.inspectorVisible,
        sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
        isDesktopMiniPlayer: isDesktopMiniPlayer ?? this.isDesktopMiniPlayer,
      );
}

class NavigationNotifier extends Notifier<NavigationState> {
  @override
  NavigationState build() => const NavigationState();

  void selectTab(AppNavDestination tab) {
    state = state.copyWith(tab: tab, nowPlayingOpen: false);
  }

  void openNowPlaying({bool showLyrics = false}) {
    state = state.copyWith(
      nowPlayingOpen: true,
      lyricsOverlayOpen: showLyrics,
    );
  }

  void closeNowPlaying() {
    state = state.copyWith(nowPlayingOpen: false, lyricsOverlayOpen: false);
  }

  void toggleLyricsOverlay() {
    state = state.copyWith(lyricsOverlayOpen: !state.lyricsOverlayOpen);
  }

  void setDesktopInspector(DesktopInspectorMode mode) {
    state = state.copyWith(desktopInspector: mode, inspectorVisible: true);
  }

  void toggleInspectorVisible() {
    state = state.copyWith(inspectorVisible: !state.inspectorVisible);
  }

  void toggleSidebar() {
    state = state.copyWith(sidebarCollapsed: !state.sidebarCollapsed);
  }

  void setDesktopMiniPlayer(bool enabled) {
    state = state.copyWith(isDesktopMiniPlayer: enabled);
  }
}

final navigationProvider = NotifierProvider<NavigationNotifier, NavigationState>(
  NavigationNotifier.new,
);

// ==================== PLAYBACK STATE ====================

final playbackStreamProvider = StreamProvider<PlaybackSnapshot>((ref) async* {
  final engine = ref.read(audioEngineProvider);
  yield engine.current;
  yield* engine.stream;
});

final playbackProvider = Provider<PlaybackSnapshot>((ref) {
  return ref.watch(playbackStreamProvider).asData?.value ??
      ref.read(audioEngineProvider).current;
});

// ==================== ACCOUNT & SYNC ====================

class AuthState {
  final bool isLoggedIn;
  final String? accountName;
  final String? accountHandle;
  final String? avatarUrl;

  const AuthState({
    this.isLoggedIn = false,
    this.accountName,
    this.accountHandle,
    this.avatarUrl,
  });
}

class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    final creds = ref.read(innerTubeProvider).credentials;
    if (creds == null || !creds.isValid) {
      return const AuthState(isLoggedIn: false);
    }
    return AuthState(
      isLoggedIn: true,
      accountName: creds.accountName ?? 'Akun YouTube Music',
      accountHandle: creds.accountHandle,
      avatarUrl: creds.avatarUrl,
    );
  }

  Future<void> signIn(YtmCredentials creds) async {
    await ref.read(innerTubeProvider).setCredentials(creds);
    state = AuthState(
      isLoggedIn: creds.isValid,
      accountName: creds.accountName ?? 'Akun YouTube Music',
      accountHandle: creds.accountHandle,
      avatarUrl: creds.avatarUrl,
    );
    ref.invalidate(homeFeedProvider);
    ref.invalidate(libraryDataProvider);
  }

  Future<void> signOut() async {
    await ref.read(innerTubeProvider).setCredentials(null);
    state = const AuthState(isLoggedIn: false);
    ref.invalidate(homeFeedProvider);
    ref.invalidate(libraryDataProvider);
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

// ==================== HOME & EXPLORE FEEDS ====================

class HomeFeedNotifier extends AsyncNotifier<YtmHomeFeed> {
  String? _selectedMoodTitle;
  String? get selectedMoodTitle => _selectedMoodTitle;
  bool _autoPreloadScheduled = false;
  final Set<String> _prewarmedStreamIds = {};

  @override
  Future<YtmHomeFeed> build() async {
    final offline = ref.watch(effectiveOfflineProvider);
    if (offline) {
      return _offlineHomeFallback();
    }
    try {
      final feed = await ref.read(innerTubeProvider).fetchHomeFeed();
      unawaited(_scheduleAutoPreload(feed));
      return feed;
    } catch (e) {
      final fallback = _offlineHomeFallback();
      if (fallback.shelves.isNotEmpty) {
        return fallback;
      }
      rethrow;
    }
  }

  Future<void> _scheduleAutoPreload(YtmHomeFeed feed) async {
    if (ref.read(effectiveOfflineProvider)) return;
    final settings = ref.read(settingsProvider);
    final innerTube = ref.read(innerTubeProvider);
    final dm = ref.read(downloadManagerProvider);
    final db = ref.read(databaseProvider);

    final playable = <YtmItem>[];
    final seen = <String>{};
    for (final shelf in feed.shelves) {
      for (final item in shelf.items) {
        final vid = item.videoId;
        if (item.isPlayable && vid != null && vid.isNotEmpty && seen.add(vid)) {
          playable.add(item);
        }
      }
    }
    if (playable.isEmpty) return;

    // 1. Pre-warm stream metadata for the top 3 online tracks so first tap starts fast.
    for (final item in playable.take(3)) {
      final vid = item.videoId!;
      if (_prewarmedStreamIds.contains(vid)) continue;
      _prewarmedStreamIds.add(vid);
      unawaited(
        innerTube
            .resolveStream(vid, quality: settings.streamQuality)
            .catchError((_) => YtmStreamInfo(
                  trackId: vid,
                  audioUrl: '',
                  codec: 'Opus',
                  bitrateKbps: 160,
                  itag: 251,
                  expiresAt: DateTime.now(),
                )),
      );
    }

    // 2. Automatically download up to 5 featured Home Feed tracks for instant offline playback.
    if (!kIsWeb && settings.autoPreloadHomeTracks && !_autoPreloadScheduled) {
      _autoPreloadScheduled = true;
      const targetOfflineHomeCount = 5;
      final existingDownloadedYtm = db
          .getDownloadedTracks()
          .where((t) => !StarterMusicSeeder.isStarterTrack(t.id))
          .length;
      final needed = targetOfflineHomeCount - existingDownloadedYtm;
      if (needed <= 0) return;

      int queued = 0;
      for (final item in playable) {
        if (queued >= needed) break;
        final existing = db.getTrack(item.videoId!);
        if (existing != null && existing.isOfflineAvailable) continue;
        queued++;
        unawaited(
          dm.enqueueTrack(
            item.toTrack(),
            priority: 10 - queued,
            triggerBrowserSave: false,
          ),
        );
      }
    }
  }

  Future<void> selectMood(YtmMoodChip chip) async {
    if (_selectedMoodTitle == chip.title) {
      _selectedMoodTitle = null;
      state = const AsyncLoading();
      state = await AsyncValue.guard(
        () => ref.read(innerTubeProvider).fetchHomeFeed(),
      );
      return;
    }
    _selectedMoodTitle = chip.title;
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref
          .read(innerTubeProvider)
          .fetchHomeFeed(browseId: chip.browseId, params: chip.params),
    );
  }

  Future<void> refresh() async {
    _selectedMoodTitle = null;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      if (ref.read(effectiveOfflineProvider)) {
        return _offlineHomeFallback();
      }
      final feed = await ref.read(innerTubeProvider).fetchHomeFeed();
      unawaited(_scheduleAutoPreload(feed));
      return feed;
    });
  }

  YtmHomeFeed _offlineHomeFallback() {
    final db = ref.read(databaseProvider);
    final downloaded = db.getDownloadedTracks();
    final recent = db.getRecentlyPlayed(limit: 12);
    final shelves = <YtmShelf>[];
    if (downloaded.isNotEmpty) {
      shelves.add(YtmShelf(
        title: 'Andalan Offline',
        isQuickPicks: true,
        items: downloaded
            .take(9)
            .map((t) => YtmItem(
                  id: t.id,
                  title: t.title,
                  subtitle: t.artistDisplay,
                  thumbnailUrl: t.thumbnailUrl,
                  kind: YtmItemKind.song,
                  videoId: t.id,
                  artists: t.artists,
                  durationMs: t.durationMs,
                ))
            .toList(),
      ));
    }
    if (recent.isNotEmpty) {
      shelves.add(YtmShelf(
        title: 'Baru Diputar',
        items: recent
            .map((t) => YtmItem(
                  id: t.id,
                  title: t.title,
                  subtitle: t.artistDisplay,
                  thumbnailUrl: t.thumbnailUrl,
                  kind: YtmItemKind.song,
                  videoId: t.id,
                  artists: t.artists,
                  durationMs: t.durationMs,
                ))
            .toList(),
      ));
    }
    return YtmHomeFeed(moods: const [], shelves: shelves);
  }
}

final homeFeedProvider = AsyncNotifierProvider<HomeFeedNotifier, YtmHomeFeed>(
  HomeFeedNotifier.new,
);

final exploreFeedProvider = FutureProvider<YtmHomeFeed>((ref) async {
  final offline = ref.watch(effectiveOfflineProvider);
  if (offline) return const YtmHomeFeed(moods: [], shelves: []);
  return ref.read(innerTubeProvider).fetchExploreFeed();
});

// ==================== SEARCH ====================

class SearchState {
  final String query;
  final YtmItemKind? filter; // null = Semua, or specific filter; offline handled separately
  final bool offlineScope;
  final List<String> suggestions;
  final YtmSearchResults? remoteResults;
  final List<Track> localResults;
  final bool isLoading;
  final String? error;

  const SearchState({
    this.query = '',
    this.filter,
    this.offlineScope = false,
    this.suggestions = const [],
    this.remoteResults,
    this.localResults = const [],
    this.isLoading = false,
    this.error,
  });

  SearchState copyWith({
    String? query,
    YtmItemKind? filter,
    bool clearFilter = false,
    bool? offlineScope,
    List<String>? suggestions,
    YtmSearchResults? remoteResults,
    bool clearRemote = false,
    List<Track>? localResults,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) =>
      SearchState(
        query: query ?? this.query,
        filter: clearFilter ? null : (filter ?? this.filter),
        offlineScope: offlineScope ?? this.offlineScope,
        suggestions: suggestions ?? this.suggestions,
        remoteResults: clearRemote ? null : (remoteResults ?? this.remoteResults),
        localResults: localResults ?? this.localResults,
        isLoading: isLoading ?? this.isLoading,
        error: clearError ? null : (error ?? this.error),
      );
}

class SearchNotifier extends Notifier<SearchState> {
  Timer? _debounce;

  @override
  SearchState build() => const SearchState();

  void updateQuery(String q) {
    state = state.copyWith(query: q, clearError: true);
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      state = state.copyWith(
        suggestions: const [],
        clearRemote: true,
        localResults: const [],
      );
      return;
    }

    // Immediate offline FTS5 search (<10ms)
    final local = ref
        .read(databaseProvider)
        .searchLocalTracks(q, offlineOnly: state.offlineScope);
    state = state.copyWith(localResults: local);

    if (state.offlineScope || ref.read(effectiveOfflineProvider)) return;

    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final sugs = await ref.read(innerTubeProvider).fetchSearchSuggestions(q);
        if (state.query == q) {
          state = state.copyWith(suggestions: sugs);
        }
      } catch (_) {}
    });
  }

  Future<void> executeSearch([String? overrideQuery]) async {
    final q = (overrideQuery ?? state.query).trim();
    if (q.isEmpty) return;
    _debounce?.cancel();

    final local = ref
        .read(databaseProvider)
        .searchLocalTracks(q, offlineOnly: state.offlineScope);

    if (state.offlineScope || ref.read(effectiveOfflineProvider)) {
      state = state.copyWith(
        query: q,
        suggestions: const [],
        localResults: local,
        clearRemote: true,
        isLoading: false,
      );
      return;
    }

    state = state.copyWith(
      query: q,
      suggestions: const [],
      localResults: local,
      isLoading: true,
      clearError: true,
    );

    try {
      final res = await ref
          .read(innerTubeProvider)
          .search(q, filter: state.filter);
      state = state.copyWith(
        remoteResults: res,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: 'Gagal mencari di YouTube Music: $e',
      );
    }
  }

  Future<void> setFilter({YtmItemKind? kind, bool offlineScope = false}) async {
    state = state.copyWith(
      filter: kind,
      clearFilter: kind == null,
      offlineScope: offlineScope,
    );
    if (state.query.trim().isNotEmpty) {
      await executeSearch();
    } else if (offlineScope) {
      state = state.copyWith(
        localResults: ref.read(databaseProvider).getDownloadedTracks(),
      );
    }
  }

  void clear() {
    _debounce?.cancel();
    state = const SearchState();
  }
}

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

// ==================== LYRICS & TRANSLATION ====================

class ActiveLyricsNotifier extends AsyncNotifier<SyncedLyrics?> {
  final Set<String> _realignedTrackIds = {};

  @override
  Future<SyncedLyrics?> build() async {
    final track = ref.watch(playbackProvider.select((p) => p.currentTrack));
    if (track == null) return null;

    final settings = ref.watch(settingsProvider);
    final offline = ref.watch(effectiveOfflineProvider);

    final lyricsEngine = ref.read(lyricsEngineProvider);
    SyncedLyrics? lyrics;
    if (offline) {
      lyrics = ref.read(databaseProvider).getCachedLyrics(
            track.id,
            targetLang: settings.translationTargetLang,
          );
    } else {
      final cachedOnly = ref.read(databaseProvider).getCachedLyrics(
            track.id,
            targetLang: settings.translationTargetLang,
          );
      final shouldRealignByDuration = cachedOnly != null &&
          cachedOnly.offsetMs == 0 &&
          track.durationMs > 0 &&
          !_realignedTrackIds.contains(track.id) &&
          (cachedOnly.matchedDurationMs == null ||
              (cachedOnly.matchedDurationMs! - track.durationMs).abs() > 4000);
      if (shouldRealignByDuration) {
        _realignedTrackIds.add(track.id);
      }
      lyrics = await lyricsEngine.getLyrics(
        track,
        targetTranslationLang: settings.translationTargetLang,
        forceRefresh: shouldRealignByDuration,
      );
    }

    if (lyrics == null) return null;

    if (settings.translationEnabled && !offline) {
      final hasTranslation =
          lyrics.targetLanguage == settings.translationTargetLang &&
              lyrics.lines.any(
                (l) => l.translation != null && l.translation!.isNotEmpty,
              );
      if (!hasTranslation) {
        try {
          lyrics = await ref.read(translationEngineProvider).translateLyrics(
                lyrics: lyrics,
                targetLang: settings.translationTargetLang,
                backend: settings.translationBackend,
              );
        } catch (_) {}
      }
    }
    return lyrics;
  }

  void adjustOffset(int deltaMs) {
    final current = state.asData?.value;
    if (current == null) return;
    final nextOffset = (current.offsetMs + deltaMs).clamp(-60000, 60000);
    ref.read(lyricsEngineProvider).saveOffset(current.trackId, nextOffset);
    state = AsyncData(current.copyWith(offsetMs: nextOffset));
    ref.read(progressSyncServiceProvider).scheduleSave();
  }

  void setExactOffset(int offsetMs) {
    final current = state.asData?.value;
    if (current == null) return;
    final clamped = offsetMs.clamp(-60000, 60000);
    ref.read(lyricsEngineProvider).saveOffset(current.trackId, clamped);
    state = AsyncData(current.copyWith(offsetMs: clamped));
    ref.read(progressSyncServiceProvider).scheduleSave();
  }

  Future<void> applyCandidate(SyncedLyrics candidate) async {
    final settings = ref.read(settingsProvider);
    final db = ref.read(databaseProvider);
    db.saveLyricsCache(candidate);
    var res = candidate;
    if (settings.translationEnabled) {
      try {
        res = await ref.read(translationEngineProvider).translateLyrics(
              lyrics: res,
              targetLang: settings.translationTargetLang,
              backend: settings.translationBackend,
            );
      } catch (_) {}
    }
    state = AsyncData(res);
  }

  Future<void> refreshLyrics() async {
    final track = ref.read(playbackProvider).currentTrack;
    if (track == null) return;
    final settings = ref.read(settingsProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      var res = await ref.read(lyricsEngineProvider).getLyrics(
            track,
            targetTranslationLang: settings.translationTargetLang,
            forceRefresh: true,
          );
      if (res != null && settings.translationEnabled) {
        res = await ref.read(translationEngineProvider).translateLyrics(
              lyrics: res,
              targetLang: settings.translationTargetLang,
              backend: settings.translationBackend,
            );
      }
      return res;
    });
  }
}

final activeLyricsProvider =
    AsyncNotifierProvider<ActiveLyricsNotifier, SyncedLyrics?>(
  ActiveLyricsNotifier.new,
);

// ==================== LIBRARY & DOWNLOADS ====================

final downloadQueueProvider = StreamProvider<List<DownloadTask>>((ref) async* {
  final dm = ref.read(downloadManagerProvider);
  final engine = ref.read(audioEngineProvider);
  final sub = dm.completedTrackStream.listen(engine.updateCurrentTrackMetadata);
  ref.onDispose(sub.cancel);
  yield dm.currentQueue;
  yield* dm.queueStream;
});

class LibraryData {
  final List<Track> downloadedTracks;
  final List<Track> likedTracks;
  final List<Track> recentTracks;
  final List<AetheriaPlaylist> playlists;
  final StorageReport storageReport;

  const LibraryData({
    required this.downloadedTracks,
    required this.likedTracks,
    required this.recentTracks,
    required this.playlists,
    required this.storageReport,
  });
}

class LibraryDataNotifier extends AsyncNotifier<LibraryData> {
  String _sortBy = 'recent';
  String get sortBy => _sortBy;

  @override
  Future<LibraryData> build() async {
    ref.watch(downloadQueueProvider);
    return _loadFromDbAndSync();
  }

  Future<LibraryData> _loadFromDbAndSync() async {
    final db = ref.read(databaseProvider);
    final innerTube = ref.read(innerTubeProvider);
    final offline = ref.read(effectiveOfflineProvider);

    if (!offline && innerTube.isLoggedIn) {
      try {
        final remotePlaylists = await innerTube.fetchUserPlaylists();
        for (final pl in remotePlaylists) {
          db.upsertPlaylist(pl);
        }
        final remoteLiked = await innerTube.fetchLikedSongs();
        for (final t in remoteLiked) {
          db.upsertTrack(t);
        }
      } catch (_) {}
    }

    return LibraryData(
      downloadedTracks: db.getDownloadedTracks(sortBy: _sortBy),
      likedTracks: db.getLikedTracks(),
      recentTracks: db.getRecentlyPlayed(limit: 30),
      playlists: db.getAllPlaylists(),
      storageReport: ref.read(downloadManagerProvider).getStorageReport(),
    );
  }

  Future<void> setSortBy(String sortBy) async {
    _sortBy = sortBy;
    await refresh();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(_loadFromDbAndSync);
  }

  Future<void> toggleLike(Track track) async {
    final nextLiked = !track.isLiked;
    final db = ref.read(databaseProvider);
    db.upsertTrack(track.copyWith(isLiked: nextLiked));
    db.setTrackLiked(track.id, nextLiked);
    ref
        .read(audioEngineProvider)
        .updateCurrentTrackMetadata(track.copyWith(isLiked: nextLiked));

    if (!ref.read(effectiveOfflineProvider)) {
      unawaited(ref.read(innerTubeProvider).syncLikeStatus(track.id, nextLiked));
    }
    ref.read(progressSyncServiceProvider).scheduleSave();
    await refresh();
  }

  Future<void> createLocalPlaylist(String title, {Track? initialTrack}) async {
    final db = ref.read(databaseProvider);
    final innerTube = ref.read(innerTubeProvider);
    String id = 'local_${DateTime.now().millisecondsSinceEpoch}';
    bool synced = false;

    if (!ref.read(effectiveOfflineProvider) && innerTube.isLoggedIn) {
      final remoteId = await innerTube.createRemotePlaylist(
        title: title,
        videoIds: initialTrack != null ? [initialTrack.id] : const [],
      );
      if (remoteId != null) {
        id = remoteId;
        synced = true;
      }
    }

    db.upsertPlaylist(AetheriaPlaylist(
      id: id,
      title: title,
      isYtmSynced: synced,
      trackCount: initialTrack != null ? 1 : 0,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      tracks: initialTrack != null ? [initialTrack] : const [],
    ));
    ref.read(progressSyncServiceProvider).scheduleSave();
    await refresh();
  }

  Future<void> toggleKeepPlaylistOffline(AetheriaPlaylist pl) async {
    final next = !pl.keepOffline;
    ref.read(databaseProvider).setPlaylistKeepOffline(pl.id, next);
    if (next) {
      await ref.read(downloadManagerProvider).enqueuePlaylist(pl);
    }
    ref.read(progressSyncServiceProvider).scheduleSave();
    await refresh();
  }
}

final libraryDataProvider =
    AsyncNotifierProvider<LibraryDataNotifier, LibraryData>(
  LibraryDataNotifier.new,
);
