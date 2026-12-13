import 'package:aetheria/app.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:aetheria/core/models/lyrics_model.dart';
import 'package:aetheria/core/models/track.dart';
import 'package:aetheria/core/models/user_settings.dart';
import 'package:aetheria/core/models/ytm_models.dart';
import 'package:aetheria/data/database/aetheria_database.dart';
import 'package:aetheria/data/secure/credential_store.dart';
import 'package:aetheria/data/services/audio_engine.dart';
import 'package:aetheria/data/services/desktop_integration.dart';
import 'package:aetheria/data/services/download_manager.dart';
import 'package:aetheria/data/services/innertube_client.dart';
import 'package:aetheria/data/services/lyrics_engine.dart';
import 'package:aetheria/data/services/translation_engine.dart';
import 'package:aetheria/providers/app_providers.dart';
import 'package:aetheria/ui/theme/liquid_glass_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _StubHomeNotifier extends HomeFeedNotifier {
  @override
  Future<YtmHomeFeed> build() async => YtmHomeFeed(
        moods: const [
          YtmMoodChip(title: 'Bersantai', browseId: 'FEmusic_home', params: '1'),
          YtmMoodChip(title: 'Senang', browseId: 'FEmusic_home', params: '2'),
          YtmMoodChip(title: 'Pesta', browseId: 'FEmusic_home', params: '3'),
        ],
        shelves: [
          YtmShelf(
            title: 'Andalan kamu',
            isQuickPicks: true,
            items: List.generate(
              6,
              (i) => YtmItem(
                id: 'trk_$i',
                videoId: 'trk_$i',
                title: 'Lagu Pilihan $i',
                subtitle: 'Artis $i',
                thumbnailUrl: '',
                kind: YtmItemKind.song,
                artists: [ArtistRef(name: 'Artis $i')],
              ),
            ),
          ),
        ],
      );
}

class _StubLyricsNotifier extends ActiveLyricsNotifier {
  @override
  Future<SyncedLyrics?> build() async => const SyncedLyrics(
        trackId: 'trk_0',
        provider: 'lrclib',
        syncType: LyricsSyncType.word,
        lines: [
          LyricLine(
            index: 0,
            startTimeMs: 70000,
            endTimeMs: 78000,
            text: 'World is below',
            translation: 'Dunia berada di bawah',
            words: [
              LyricWord(text: 'World ', startTimeMs: 70000, endTimeMs: 72500),
              LyricWord(text: 'is ', startTimeMs: 72500, endTimeMs: 74500),
              LyricWord(text: 'below', startTimeMs: 74500, endTimeMs: 78000),
            ],
          ),
        ],
        fetchedAt: 1000,
        targetLanguage: 'id',
      );
}

class _StubAudioEngine extends AetheriaAudioEngine {
  _StubAudioEngine({required super.db, required super.innerTube});

  PlaybackSnapshot _snap = PlaybackSnapshot(
    lifecycle: PlaybackLifecycle.paused,
    currentTrack: Track(
      id: 'trk_0',
      title: 'My Ordinary Life',
      artists: const [ArtistRef(name: 'The Living Tombstone')],
      durationMs: 230000,
      thumbnailUrl: '',
      createdAt: 1000,
    ),
    position: const Duration(seconds: 74),
    duration: const Duration(seconds: 230),
  );

  @override
  PlaybackSnapshot get current => _snap;

  @override
  Future<void> initialize(UserSettings settings) async {}

  @override
  Future<void> applyAudioProcessing(UserSettings settings) async {}

  @override
  Future<void> togglePlayPause() async {
    _snap = _snap.copyWith(
      lifecycle: _snap.isPlaying
          ? PlaybackLifecycle.paused
          : PlaybackLifecycle.playing,
    );
  }
}

void main() {
  Future<void> pumpAetheria(
    WidgetTester tester, {
    required Size size,
    AppThemePreference themePref = AppThemePreference.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AetheriaDatabase.inMemory();
    db.saveSettings(UserSettings(themePreference: themePref));
    addTearDown(db.close);

    final creds = CredentialStore();
    final innerTube = InnerTubeClient(credentialStore: creds);
    final engine = _StubAudioEngine(db: db, innerTube: innerTube);
    final lyricsEngine = LyricsEngine(db: db, innerTube: innerTube);
    final transEngine = TranslationEngine(db: db, credentials: creds);
    final dm = DownloadManager(
      db: db,
      innerTube: innerTube,
      lyricsEngine: lyricsEngine,
      translationEngine: transEngine,
    );
    final desktop = DesktopAndDisplayIntegration(
      onPlayPause: engine.togglePlayPause,
      onNext: engine.skipNext,
      onPrevious: engine.skipPrevious,
    );
    final glass = LiquidGlassController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          credentialStoreProvider.overrideWithValue(creds),
          innerTubeProvider.overrideWithValue(innerTube),
          audioEngineProvider.overrideWithValue(engine),
          lyricsEngineProvider.overrideWithValue(lyricsEngine),
          translationEngineProvider.overrideWithValue(transEngine),
          downloadManagerProvider.overrideWithValue(dm),
          desktopIntegrationProvider.overrideWithValue(desktop),
          liquidGlassControllerProvider.overrideWithValue(glass),
          networkOnlineProvider.overrideWith((ref) => Stream.value(true)),
          playbackStreamProvider.overrideWith((ref) => Stream.value(engine.current)),
          downloadQueueProvider.overrideWith((ref) => Stream.value(const [])),
          homeFeedProvider.overrideWith(_StubHomeNotifier.new),
          activeLyricsProvider.overrideWith(_StubLyricsNotifier.new),
        ],
        child: const AetheriaApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Phone layout renders Home, Mini-Player, Nav Pill, and opens Search & Library cleanly', (tester) async {
    await pumpAetheria(tester, size: const Size(390, 844));

    expect(find.text('Andalan kamu'), findsOneWidget);
    expect(find.text('My Ordinary Life'), findsOneWidget);
    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Cari'), findsOneWidget);
    expect(find.text('Pustaka'), findsOneWidget);
    expect(find.text('Kamu'), findsOneWidget);

    // Navigate to Search
    await tester.tap(find.text('Cari'));
    await tester.pumpAndSettle();
    expect(find.text('Temukan Musik Favorit'), findsOneWidget);

    // Return Home via collapsed circular lens button
    await tester.tap(find.bySemanticsLabel('Kembali ke Beranda').last);
    await tester.pumpAndSettle();
    expect(find.text('Andalan kamu'), findsOneWidget);
  });

  testWidgets('Desktop 3-column layout and Dark Mode render without overflow', (tester) async {
    await pumpAetheria(
      tester,
      size: const Size(1366, 860),
      themePref: AppThemePreference.dark,
    );

    expect(find.text('Aetheria'), findsWidgets);
    expect(find.text('Andalan kamu'), findsOneWidget);
    expect(find.text('Lirik'), findsOneWidget);
    expect(find.text('Antrean'), findsOneWidget);

    // Navigate to Settings ("Kamu")
    await tester.tap(find.text('Kamu'));
    await tester.pumpAndSettle();
    expect(find.text('Kamu & Pengaturan'), findsOneWidget);
  });

  testWidgets('Tablet breakpoint renders collapsible sidebar without overflow', (tester) async {
    await pumpAetheria(tester, size: const Size(820, 1180));

    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Andalan kamu'), findsOneWidget);
  });

  testWidgets('Interactive click-through: Library tabs, Settings toggles, Now Playing & Lyrics', (tester) async {
    await pumpAetheria(tester, size: const Size(390, 844));

    // Open Pustaka (Library) & cycle through Offline / Playlist & Suka / Unduhan
    await tester.tap(find.text('Pustaka'));
    await tester.pumpAndSettle();
    expect(find.text('Belum Ada Lagu Offline'), findsOneWidget);

    await tester.tap(find.text('Playlist & Suka'));
    await tester.pumpAndSettle();
    expect(find.text('Lagu Disukai'), findsOneWidget);

    await tester.tap(find.text('Unduhan (0)'));
    await tester.pumpAndSettle();
    expect(find.text('Antrean Unduhan Kosong'), findsOneWidget);

    // Open Kamu (Settings) & switch Theme Dark -> Light
    await tester.tap(find.text('Kamu'));
    await tester.pumpAndSettle();
    expect(find.text('Kamu & Pengaturan'), findsOneWidget);
    await tester.ensureVisible(find.text('Gelap'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gelap'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terang'));
    await tester.pumpAndSettle();

    // Tap Floating Mini-Player to expand Full-Screen Now Playing
    await tester.tap(find.text('My Ordinary Life'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('Sedang diputar'), findsOneWidget);
    expect(find.text('Audio'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);

    // Open Lyrics Overlay via lyric preview / lyrics dock icon
    await tester.tap(find.bySemanticsLabel('Buka Lirik & Terjemahan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Dunia berada di bawah'), findsOneWidget);
    expect(find.text('Romaji'), findsOneWidget);
  });

  testWidgets('App uses Apple BouncingScrollPhysics globally', (tester) async {
    await pumpAetheria(tester, size: const Size(390, 844));
    final scrollConfig = ScrollConfiguration.of(
      tester.element(find.byType(CustomScrollView).first),
    );
    final physics = scrollConfig.getScrollPhysics(
      tester.element(find.byType(CustomScrollView).first),
    );
    expect(physics, isA<BouncingScrollPhysics>());
    expect((physics as BouncingScrollPhysics).decelerationRate, ScrollDecelerationRate.fast);
  });

  testWidgets('Desktop mouse wheel interpolates smoothly via Ticker glide', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await pumpAetheria(tester, size: const Size(1366, 460));
      final customScrollFinder = find.byType(CustomScrollView).first;
      final scrollableFinder = find.descendant(
        of: customScrollFinder,
        matching: find.byType(Scrollable),
      ).first;
      final state = tester.state<ScrollableState>(scrollableFinder);
      expect(state.position.maxScrollExtent, greaterThan(50));
      final initialPixels = state.position.pixels;

      final center = tester.getCenter(customScrollFinder);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          kind: PointerDeviceKind.mouse,
          scrollDelta: const Offset(0, 120),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final midPixels = state.position.pixels;
      expect(midPixels, greaterThan(initialPixels));
      expect(midPixels, lessThan(initialPixels + 150));

      await tester.pump(const Duration(milliseconds: 450));
      expect(state.position.pixels, greaterThan(midPixels));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
