import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;

import '../../core/models/lyrics_model.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/utils/local_file_helper.dart';
import '../database/aetheria_database.dart';

class _StarterTrackSpec {
  final String id;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final TrackPalette palette;
  final List<(int startMs, int endMs, String text)> lines;

  const _StarterTrackSpec({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.palette,
    required this.lines,
  });
}

/// Unpacks bundled AAC (.m4a) starter tracks, covers, palettes, and synced lyrics
/// shipped inside the installer so first-run & offline playback start immediately.
class StarterMusicSeeder {
  StarterMusicSeeder._();

  static const String _seedFlag = 'starter_pack_v1';
  static const String starterPlaylistId = 'local_starter_offline_v1';

  static const List<_StarterTrackSpec> _specs = [
    _StarterTrackSpec(
      id: 'starter_midnight_prism',
      title: 'Midnight Prism',
      artist: 'Aetheria Sessions',
      album: 'Liquid Glass Editions',
      durationMs: 34286,
      palette: TrackPalette(
        primary: 0xFFD25898,
        secondary: 0xFF4E348A,
        accent: 0xFFE886BA,
        darkBase: 0xFF101224,
      ),
      lines: [
        (0, 6000, 'Cahaya kaca mengalir lembut di malam sunyi'),
        (6000, 13000, 'Pantulan nada bergetar tanpa jeda'),
        (13000, 20000, 'Setiap ketukan hadir seketika di ruangmu'),
        (20000, 27000, 'Biar waktu berjalan di balik embun biru'),
        (27000, 34286, 'Midnight Prism tetap menyala meski tanpa sinyal'),
      ],
    ),
    _StarterTrackSpec(
      id: 'starter_hujan_senja',
      title: 'Hujan di Senja',
      artist: 'Lofi Nusantara',
      album: 'Liquid Glass Editions',
      durationMs: 37895,
      palette: TrackPalette(
        primary: 0xFF2A5C84,
        secondary: 0xFF6A9EBA,
        accent: 0xFF9AC8E0,
        darkBase: 0xFF121C2A,
      ),
      lines: [
        (0, 7500, 'Rintik gerimis mengetuk jendela kaca senja'),
        (7500, 15000, 'Aroma kopi hangat menyatu bersama piano'),
        (15000, 23000, 'Nada lo-fi berputar pelan menemani tenangmu'),
        (23000, 30500, 'Tak perlu menunggu jaringan saat ingin bernafas'),
        (30500, 37895, 'Hujan di Senja selalu siap diputar kapan saja'),
      ],
    ),
    _StarterTrackSpec(
      id: 'starter_aurora_drift',
      title: 'Aurora Drift',
      artist: 'Skyline Echo',
      album: 'Liquid Glass Editions',
      durationMs: 31304,
      palette: TrackPalette(
        primary: 0xFF249492,
        secondary: 0xFF7C60D2,
        accent: 0xFF66D4CE,
        darkBase: 0xFF0C1A26,
      ),
      lines: [
        (0, 6200, 'Gelombang hijau menari di atas langit kutub'),
        (6200, 12500, 'Synth analog membawa melodi melayang bebas'),
        (12500, 19000, 'Setiap harmoni bergerak jernih enam puluh frame'),
        (19000, 25000, 'Lintasi cakrawala hening tanpa batas jarak'),
        (25000, 31304, 'Aurora Drift menyimpan gema malam di sakumu'),
      ],
    ),
    _StarterTrackSpec(
      id: 'starter_kopi_pagi',
      title: 'Kopi Pagi',
      artist: 'Akustik Santai',
      album: 'Liquid Glass Editions',
      durationMs: 36000,
      palette: TrackPalette(
        primary: 0xFFC47648,
        secondary: 0xFFEAB280,
        accent: 0xFFF2C89C,
        darkBase: 0xFF2E1C18,
      ),
      lines: [
        (0, 7200, 'Sinar pagi hangat menyentuh sudut meja kayu'),
        (7200, 14400, 'Petikan lembut membuka hari dengan damai'),
        (14400, 21600, 'Ritme ringan menjaga fokus tanpa tergesa'),
        (21600, 28800, 'Langkah kecil dimulai bersama secangkir kopi'),
        (28800, 36000, 'Musik selalu siap hadir sebelum hari dimulai'),
      ],
    ),
    _StarterTrackSpec(
      id: 'starter_starlight_echo',
      title: 'Starlight Echo',
      artist: 'Aetheria Sessions',
      album: 'Liquid Glass Editions',
      durationMs: 40000,
      palette: TrackPalette(
        primary: 0xFF586CCE,
        secondary: 0xFFE886B0,
        accent: 0xFF9EAEE8,
        darkBase: 0xFF121028,
      ),
      lines: [
        (0, 8000, 'Bintang kecil berpijar di ruang hampa yang tenang'),
        (8000, 16000, 'Gema lembut memantul di dinding kaca cair'),
        (16000, 24000, 'Detak pelan memandu pikiran menuju sunyi'),
        (24000, 32000, 'Semua lagu tersimpan rapi untuk menemani malam'),
        (32000, 40000, 'Starlight Echo bersinar hingga akhir nada'),
      ],
    ),
  ];

  static bool isStarterTrack(String trackId) =>
      trackId.startsWith('starter_');

  static Future<int> seedIfNeeded(
    AetheriaDatabase db, {
    String? overrideAppSupportDir,
  }) async {
    final flagDone = db.getAppFlag(_seedFlag) == '1';
    if (flagDone) {
      final first = db.getTrack(_specs.first.id);
      if (first != null &&
          first.isOfflineAvailable &&
          localFileExistsSync(first.localAudioPath)) {
        return 0;
      }
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final seededTracks = <Track>[];
    int newlySeeded = 0;

    for (int i = 0; i < _specs.length; i++) {
      final spec = _specs[i];
      final existing = db.getTrack(spec.id);
      if (existing != null &&
          existing.isOfflineAvailable &&
          localFileExistsSync(existing.localAudioPath)) {
        seededTracks.add(existing);
        continue;
      }

      try {
        final audioData =
            await rootBundle.load('assets/starter_tracks/${spec.id}.m4a');
        final audioBytes = audioData.buffer.asUint8List(
          audioData.offsetInBytes,
          audioData.lengthInBytes,
        );
        final coverData =
            await rootBundle.load('assets/starter_tracks/${spec.id}.png');
        final coverBytes = coverData.buffer.asUint8List(
          coverData.offsetInBytes,
          coverData.lengthInBytes,
        );

        String? localAudioPath;
        String? localCoverPath;
        if (kIsWeb) {
          localAudioPath = await seedWebOfflineAsset(
            trackId: spec.id,
            bytes: audioBytes,
            mimeType: 'audio/mp4',
          );
        } else {
          final subDir = p.join('offline_library', 'tracks', spec.id);
          final savedAudio = await saveBytesToAppSupport(
            subDir: subDir,
            fileName: 'audio.m4a',
            bytes: audioBytes,
            overrideBaseDir: overrideAppSupportDir,
          );
          final savedCover = await saveBytesToAppSupport(
            subDir: subDir,
            fileName: 'cover.png',
            bytes: coverBytes,
            overrideBaseDir: overrideAppSupportDir,
          );
          localAudioPath = savedAudio?.path;
          localCoverPath = savedCover?.path;
        }

        if (localAudioPath == null || localAudioPath.isEmpty) continue;

        final track = Track(
          id: spec.id,
          title: spec.title,
          artists: [ArtistRef(name: spec.artist)],
          albumName: spec.album,
          durationMs: spec.durationMs,
          thumbnailUrl: 'asset:assets/starter_tracks/${spec.id}.png',
          localThumbnailPath: localCoverPath,
          palette: spec.palette,
          downloadState: DownloadState.completed,
          localAudioPath: localAudioPath,
          audioCodec: 'aac',
          audioBitrate: 128,
          fileSizeBytes: audioBytes.length,
          createdAt: now - (_specs.length - i) * 1000,
        );
        db.upsertTrack(track);
        db.updateTrackDownload(
          trackId: spec.id,
          state: DownloadState.completed,
          localAudioPath: localAudioPath,
          localThumbnailPath: localCoverPath,
          audioCodec: 'aac',
          audioBitrate: 128,
          fileSizeBytes: audioBytes.length,
        );
        db.updateTrackPalette(spec.id, spec.palette);

        final lyricLines = <LyricLine>[];
        for (int li = 0; li < spec.lines.length; li++) {
          final (startMs, endMs, text) = spec.lines[li];
          final tokens = text.split(' ');
          final span = (endMs - startMs) ~/ tokens.length;
          final words = <LyricWord>[
            for (int wi = 0; wi < tokens.length; wi++)
              LyricWord(
                text: tokens[wi],
                startTimeMs: startMs + wi * span,
                endTimeMs: wi == tokens.length - 1
                    ? endMs
                    : startMs + (wi + 1) * span,
              ),
          ];
          lyricLines.add(LyricLine(
            index: li,
            startTimeMs: startMs,
            endTimeMs: endMs,
            text: text,
            words: words,
          ));
        }

        db.saveLyricsCache(SyncedLyrics(
          trackId: spec.id,
          provider: 'Aetheria Starter Pack',
          syncType: LyricsSyncType.word,
          matchedDurationMs: spec.durationMs,
          lines: lyricLines,
          fetchedAt: now,
        ));

        seededTracks.add(track);
        newlySeeded++;
      } catch (e) {
        debugPrint('StarterMusicSeeder skipped ${spec.id}: $e');
      }
    }

    if (seededTracks.isNotEmpty) {
      db.upsertPlaylist(AetheriaPlaylist(
        id: starterPlaylistId,
        title: 'Aetheria Starter Offline',
        description:
            'Koleksi musik bawaan siap putar seketika tanpa menunggu loading atau koneksi.',
        thumbnailUrl: 'asset:assets/starter_tracks/${seededTracks.first.id}.png',
        isYtmSynced: false,
        keepOffline: true,
        trackCount: seededTracks.length,
        updatedAt: now,
        tracks: seededTracks,
      ));
      db.setPlaylistKeepOffline(starterPlaylistId, true);
      db.setAppFlag(_seedFlag, '1');
    }

    return newlySeeded;
  }
}
