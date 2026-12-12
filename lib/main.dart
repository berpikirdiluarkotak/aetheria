import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/database/aetheria_database.dart';
import 'data/secure/credential_store.dart';
import 'data/services/audio_engine.dart';
import 'data/services/desktop_integration.dart';
import 'data/services/download_manager.dart';
import 'data/services/innertube_client.dart';
import 'data/services/lyrics_engine.dart';
import 'data/services/progress_sync_service.dart';
import 'data/services/starter_music_seeder.dart';
import 'data/services/translation_engine.dart';
import 'providers/app_providers.dart';
import 'ui/theme/liquid_glass_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  final db = await AetheriaDatabase.open();
  try {
    await StarterMusicSeeder.seedIfNeeded(db)
        .timeout(const Duration(seconds: 4));
  } catch (e) {
    debugPrint('Starter music seeding skipped: $e');
  }
  final settings = db.loadSettings();
  final credentialStore = CredentialStore();
  final innerTube = InnerTubeClient(credentialStore: credentialStore);
  final audioEngine = AetheriaAudioEngine(db: db, innerTube: innerTube);
  final lyricsEngine = LyricsEngine(db: db, innerTube: innerTube);
  final translationEngine = TranslationEngine(
    db: db,
    credentials: credentialStore,
  );
  final downloadManager = DownloadManager(
    db: db,
    innerTube: innerTube,
    lyricsEngine: lyricsEngine,
    translationEngine: translationEngine,
  );
  final glassController = LiquidGlassController();
  final progressSyncService = ProgressSyncService(
    db: db,
    audioEngine: audioEngine,
  );
  final desktopIntegration = DesktopAndDisplayIntegration(
    onPlayPause: audioEngine.togglePlayPause,
    onNext: audioEngine.skipNext,
    onPrevious: audioEngine.skipPrevious,
  );

  // Paint UI immediately on boot without blocking on native/web plugin async init.
  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        credentialStoreProvider.overrideWithValue(credentialStore),
        innerTubeProvider.overrideWithValue(innerTube),
        audioEngineProvider.overrideWithValue(audioEngine),
        lyricsEngineProvider.overrideWithValue(lyricsEngine),
        translationEngineProvider.overrideWithValue(translationEngine),
        downloadManagerProvider.overrideWithValue(downloadManager),
        desktopIntegrationProvider.overrideWithValue(desktopIntegration),
        progressSyncServiceProvider.overrideWithValue(progressSyncService),
        liquidGlassControllerProvider.overrideWithValue(glassController),
      ],
      child: const AetheriaApp(),
    ),
  );

  unawaited(_bootServices(
    settings: settings,
    innerTube: innerTube,
    audioEngine: audioEngine,
    downloadManager: downloadManager,
    progressSyncService: progressSyncService,
    glassController: glassController,
    desktopIntegration: desktopIntegration,
  ));
}

Future<void> _bootServices({
  required dynamic settings,
  required InnerTubeClient innerTube,
  required AetheriaAudioEngine audioEngine,
  required DownloadManager downloadManager,
  required ProgressSyncService progressSyncService,
  required LiquidGlassController glassController,
  required DesktopAndDisplayIntegration desktopIntegration,
}) async {
  try {
    await desktopIntegration
        .initialize(minimizeToTray: settings.minimizeToTray as bool)
        .timeout(const Duration(seconds: 3));
  } catch (e) {
    debugPrint('Desktop integration init warning: $e');
  }
  try {
    await glassController.initialize().timeout(const Duration(seconds: 3));
  } catch (e) {
    debugPrint('Glass shader init skipped: $e');
  }
  try {
    await innerTube.initialize().timeout(const Duration(seconds: 2));
  } catch (e) {
    debugPrint('InnerTube credential init warning: $e');
  }
  try {
    await audioEngine.initialize(settings).timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('Audio engine init warning: $e');
  }
  try {
    final restoredSettings = await progressSyncService
        .restoreLinkedSessionOnBoot()
        .timeout(const Duration(seconds: 4));
    if (restoredSettings != null) {
      await audioEngine.applyAudioProcessing(restoredSettings);
    }
  } catch (e) {
    debugPrint('Progress restore warning: $e');
  }
  try {
    await downloadManager
        .initialize(settings)
        .timeout(const Duration(seconds: 3));
    unawaited(downloadManager.syncKeepOfflinePlaylists());
  } catch (e) {
    debugPrint('Download manager init warning: $e');
  }
}
