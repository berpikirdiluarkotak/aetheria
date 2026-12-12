import 'dart:io';
import 'dart:typed_data';

import 'package:aetheria/core/models/download_task.dart';
import 'package:aetheria/core/models/lyrics_model.dart';
import 'package:aetheria/core/models/playlist.dart';
import 'package:aetheria/core/models/track.dart';
import 'package:aetheria/core/models/user_settings.dart';
import 'package:aetheria/core/utils/mp3_exporter.dart';
import 'package:aetheria/core/utils/mp3_id3_helper.dart';
import 'package:aetheria/data/database/aetheria_database.dart';
import 'package:aetheria/data/secure/credential_store.dart';
import 'package:aetheria/data/services/audio_engine.dart';
import 'package:aetheria/data/services/innertube_client.dart';
import 'package:aetheria/data/services/progress_sync_service.dart';
import 'package:aetheria/data/services/starter_music_seeder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AetheriaDatabase db;

  setUp(() {
    db = AetheriaDatabase.inMemory();
  });

  tearDown(() {
    db.close();
  });

  Track sampleTrack(String id, String title, String artist) => Track(
        id: id,
        title: title,
        artists: [ArtistRef(id: 'UC_$id', name: artist)],
        albumId: 'MPRE_$id',
        albumName: 'Album $title',
        durationMs: 210000,
        thumbnailUrl: 'https://example.com/$id.jpg',
        createdAt: 1700000000000,
      );

  test('SQLite FTS5 search finds tracks offline by title or artist', () {
    final t1 = sampleTrack('vid001', 'My Ordinary Life', 'The Living Tombstone')
        .copyWith(downloadState: DownloadState.completed, localAudioPath: '/tmp/1.opus');
    final t2 = sampleTrack('vid002', 'Teh Hijau', 'Tulus');

    db.upsertTrack(t1);
    db.upsertTrack(t2);

    final allMatches = db.searchLocalTracks('Ordinary');
    expect(allMatches.map((e) => e.id), contains('vid001'));
    expect(allMatches.map((e) => e.id), isNot(contains('vid002')));

    final offlineMatches = db.searchLocalTracks('Tulus', offlineOnly: true);
    expect(offlineMatches, isEmpty);
  });

  test('Playlist keep_offline & track relations persist cleanly', () {
    final t1 = sampleTrack('vid003', 'Negoro Angin', 'Denny Caknan');
    final pl = AetheriaPlaylist(
      id: 'PL_test_01',
      title: 'Campursari Favorit',
      trackCount: 1,
      updatedAt: 1700000001000,
      tracks: [t1],
    );

    db.upsertPlaylist(pl);
    db.setPlaylistKeepOffline('PL_test_01', true);

    final keepList = db.getKeepOfflinePlaylists();
    expect(keepList.length, 1);
    expect(keepList.first.tracks.first.title, 'Negoro Angin');
  });

  test('Lyrics cache, translation cache, and manual offset persist', () {
    final t1 = sampleTrack('vid004', 'Yoru ni Kakeru', 'YOASOBI');
    db.upsertTrack(t1);

    final lyrics = SyncedLyrics(
      trackId: 'vid004',
      provider: 'netease',
      syncType: LyricsSyncType.word,
      lines: const [
        LyricLine(
          index: 0,
          startTimeMs: 12400,
          endTimeMs: 16200,
          text: '夜に駆ける',
          romanized: 'yoru ni kakeru',
        ),
      ],
      fetchedAt: 1700000002000,
    );

    db.saveLyricsCache(lyrics);
    db.saveLyricsTranslation(
      trackId: 'vid004',
      targetLang: 'id',
      translatedLines: const ['Berlari menuju malam'],
      engine: 'nmt_default',
    );
    db.updateLyricsOffset('vid004', 200);

    final loaded = db.getCachedLyrics('vid004', targetLang: 'id');
    expect(loaded, isNotNull);
    expect(loaded!.offsetMs, 200);
    expect(loaded.lines.first.romanized, 'yoru ni kakeru');
    expect(loaded.lines.first.translation, 'Berlari menuju malam');
  });

  test('Download queue and settings roundtrip', () {
    final s = const UserSettings(
      themePreference: AppThemePreference.dark,
      translationTargetLang: 'ja',
      downloadQuality: QualityProfile.ultra,
      maxConcurrentDownloads: 4,
    );
    db.saveSettings(s);
    final loaded = db.loadSettings();
    expect(loaded.themePreference, AppThemePreference.dark);
    expect(loaded.translationTargetLang, 'ja');
    expect(loaded.downloadQuality, QualityProfile.ultra);
    expect(loaded.maxConcurrentDownloads, 4);

    final t = sampleTrack('vid005', 'Dunia Yang Indah', 'Nadin');
    db.enqueueDownload(DownloadTask(
      trackId: 'vid005',
      qualityProfile: QualityProfile.high,
      addedAt: 1000,
      track: t,
    ));
    final queue = db.getDownloadQueue();
    expect(queue.length, 1);
    expect(queue.first.track?.title, 'Dunia Yang Indah');
  });

  test('LRU playback cache eviction removes oldest entries beyond limit', () async {
    final tmpDir = await Directory.systemTemp.createTemp('aetheria_lru_test');
    try {
      final f1 = File('${tmpDir.path}/a.audio')..writeAsBytesSync(List.filled(600, 1));
      final f2 = File('${tmpDir.path}/b.audio')..writeAsBytesSync(List.filled(600, 2));

      db.upsertPlaybackCache(trackId: 'a', filePath: f1.path, fileSizeBytes: 600);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      db.upsertPlaybackCache(trackId: 'b', filePath: f2.path, fileSizeBytes: 600);

      expect(db.getTotalPlaybackCacheBytes(), 1200);
      final freed = await db.evictPlaybackCacheIfNeeded(800);
      expect(freed, 600);
      expect(db.getTotalPlaybackCacheBytes(), 600);
      expect(f1.existsSync(), isFalse);
      expect(f2.existsSync(), isTrue);
    } finally {
      await tmpDir.delete(recursive: true);
    }
  });

  test('Email progress link saves and restores playback position, likes, and lyrics offsets', () async {
    final innerTube = InnerTubeClient(credentialStore: CredentialStore());
    final engine = AetheriaAudioEngine(db: db, innerTube: innerTube);
    final sync = ProgressSyncService(db: db, audioEngine: engine);

    final track = sampleTrack('prog001', 'Pelangi', 'Hivi').copyWith(isLiked: true);
    db.upsertTrack(track);
    db.setTrackLiked(track.id, true);
    db.updateLyricsOffset(track.id, -3500);
    engine.restoreSavedPlaybackState(track: track, positionMs: 84000, queue: [track]);

    final linked = await sync.linkAndSyncEmail(
      'Pendengar@Example.com',
      displayName: 'Budi',
    );
    expect(linked.restored, isFalse);
    expect(db.getLinkedEmail(), 'pendengar@example.com');
    expect(sync.current.lastTrackTitle, 'Pelangi');
    expect(sync.current.lastPositionMs, 84000);

    // Unlink, reset active state, then re-link same email to verify full restore
    await sync.unlinkEmail();
    expect(db.getLinkedEmail(), isNull);
    final freshEngine = AetheriaAudioEngine(db: db, innerTube: innerTube);
    final freshSync = ProgressSyncService(db: db, audioEngine: freshEngine);

    final restored = await freshSync.linkAndSyncEmail('pendengar@example.com');
    expect(restored.restored, isTrue);
    expect(freshEngine.current.currentTrack?.id, 'prog001');
    expect(freshEngine.current.position.inMilliseconds, 84000);
    expect(db.getAllLyricsOffsets()['prog001'], -3500);

    await sync.dispose();
    await freshSync.dispose();
    await engine.dispose();
    await freshEngine.dispose();
  });

  test('StarterMusicSeeder unpacks bundled offline tracks, covers, and synced lyrics idempotently', () async {
    final tmpDir = await Directory.systemTemp.createTemp('aetheria_starter_');
    try {
      final count = await StarterMusicSeeder.seedIfNeeded(
        db,
        overrideAppSupportDir: tmpDir.path,
      );
      expect(count, 5);
      expect(db.getAppFlag('starter_pack_v1'), '1');

      final offline = db.getDownloadedTracks();
      expect(offline.length, 5);
      for (final track in offline) {
        expect(StarterMusicSeeder.isStarterTrack(track.id), isTrue);
        expect(track.isOfflineAvailable, isTrue);
        expect(track.localAudioPath, isNotNull);
        expect(File(track.localAudioPath!).existsSync(), isTrue);
        expect(track.localThumbnailPath, isNotNull);
        expect(File(track.localThumbnailPath!).existsSync(), isTrue);
        final lyrics = db.getCachedLyrics(track.id);
        expect(lyrics, isNotNull);
        expect(lyrics!.lines, isNotEmpty);
      }

      final playlists = db.getAllPlaylists();
      expect(
        playlists.any((p) =>
            p.id == StarterMusicSeeder.starterPlaylistId &&
            p.keepOffline &&
            p.trackCount == 5),
        isTrue,
      );

      // Re-running must be idempotent and seed 0 additional tracks
      final repeat = await StarterMusicSeeder.seedIfNeeded(
        db,
        overrideAppSupportDir: tmpDir.path,
      );
      expect(repeat, 0);

      // UserSettings autoPreloadHomeTracks defaults true and roundtrips
      const def = UserSettings();
      expect(def.autoPreloadHomeTracks, isTrue);
      final parsed = UserSettings.fromJson(
        def.copyWith(autoPreloadHomeTracks: false).toJson(),
      );
      expect(parsed.autoPreloadHomeTracks, isFalse);
    } finally {
      await tmpDir.delete(recursive: true);
    }
  });

  test('EqualizerPreset filter never emits unsupported dynaudnorm/bs2b and cache guard evicts tiny/deleted entries', () async {
    const settings = UserSettings();
    expect(settings.loudnessNormalization, isTrue);
    final flatFilter = settings.effectiveEqPreset.toMpvAudioFilter(
      spatialCrossfeed: false,
      loudnessNorm: true,
    );
    expect(flatFilter, '');

    final eqFilter = settings.effectiveEqPreset
        .copyWith(gainsDb: [4.0, 2.0, 0, 0, 0, 0, 0, 0, 0, 3.0])
        .toMpvAudioFilter(spatialCrossfeed: true, loudnessNorm: true);
    expect(eqFilter, startsWith('lavfi=['));
    expect(eqFilter, isNot(contains('dynaudnorm')));
    expect(eqFilter, isNot(contains('bs2b')));
    expect(eqFilter, contains('equalizer='));

    final tmpDir = await Directory.systemTemp.createTemp('aetheria_cache_guard_');
    try {
      final tinyFile = File('${tmpDir.path}/tiny.audio');
      await tinyFile.writeAsBytes(List.filled(128, 1));
      final validFile = File('${tmpDir.path}/valid.audio');
      await validFile.writeAsBytes(List.filled(8192, 2));

      final t1 = sampleTrack('cache_tiny', 'Tiny Track', 'Artist A');
      final t2 = sampleTrack('cache_valid', 'Valid Track', 'Artist B');
      db.upsertTrack(t1);
      db.upsertTrack(t2);

      db.upsertPlaybackCache(
        trackId: t1.id,
        filePath: tinyFile.path,
        fileSizeBytes: 128,
      );
      expect(db.getPlaybackCachePath(t1.id), isNull);
      expect(tinyFile.existsSync(), isFalse);

      db.upsertPlaybackCache(
        trackId: t2.id,
        filePath: validFile.path,
        fileSizeBytes: 8192,
      );
      expect(db.getPlaybackCachePath(t2.id), validFile.path);
      db.deletePlaybackCache(t2.id);
      expect(db.getPlaybackCachePath(t2.id), isNull);
      expect(validFile.existsSync(), isFalse);
    } finally {
      if (tmpDir.existsSync()) {
        await tmpDir.delete(recursive: true);
      }
    }
  });

  test('QualityProfile.mp3 roundtrips and pure-Dart MP3 encoder + ID3v2.3 tagger produce valid MP3', () {
    expect(QualityProfile.fromKey('mp3'), QualityProfile.mp3);
    expect(QualityProfile.mp3.isMp3, isTrue);
    final parsed = UserSettings.fromJson(
      const UserSettings(downloadQuality: QualityProfile.mp3).toJson(),
    );
    expect(parsed.downloadQuality, QualityProfile.mp3);

    // Build valid minimal 0.25s stereo PCM16 WAV (44100 Hz)
    const frames = 11025;
    final dataLen = frames * 4;
    final wav = ByteData(44 + dataLen);
    wav.setUint32(0, 0x52494646, Endian.big); // RIFF
    wav.setUint32(4, 36 + dataLen, Endian.little);
    wav.setUint32(8, 0x57415645, Endian.big); // WAVE
    wav.setUint32(12, 0x666d7420, Endian.big); // fmt 
    wav.setUint32(16, 16, Endian.little);
    wav.setUint16(20, 1, Endian.little); // PCM
    wav.setUint16(22, 2, Endian.little); // Stereo
    wav.setUint32(24, 44100, Endian.little);
    wav.setUint32(28, 44100 * 4, Endian.little);
    wav.setUint16(32, 4, Endian.little);
    wav.setUint16(34, 16, Endian.little);
    wav.setUint32(36, 0x64617461, Endian.big); // data
    wav.setUint32(40, dataLen, Endian.little);
    for (int i = 0; i < frames; i++) {
      final sample = ((i % 90) * 300) - 13500;
      wav.setInt16(44 + i * 4, sample, Endian.little);
      wav.setInt16(46 + i * 4, -sample, Endian.little);
    }

    final rawMp3 = encodeWavBytesToMp3(wav.buffer.asUint8List(), bitrateKbps: 192);
    expect(rawMp3.length, greaterThan(1024));

    final tagged = prependId3v2TagIfNeeded(
      rawMp3,
      title: 'Aurora Drift',
      artist: 'Aetheria Ensemble',
      album: 'Starter Pack',
    );
    expect(tagged.sublist(0, 3), [0x49, 0x44, 0x33]); // ID3
    expect(tagged.length, greaterThan(rawMp3.length));
    expect(sanitizeMp3FileName('A/B:C', 'Title?', 'id1'), 'A_B_C - Title_.mp3');
  });
}
