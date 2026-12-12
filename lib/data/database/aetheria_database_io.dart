import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/models/download_task.dart';
import '../../core/models/lyrics_model.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/models/user_settings.dart';

/// Local SQLite (WAL + FTS5) database implementing PRD Section 8.1 verbatim.
class AetheriaDatabase {
  final Database db;

  AetheriaDatabase._(this.db);

  static Future<AetheriaDatabase> open({String? customDirectory}) async {
    final dir = customDirectory != null
        ? Directory(customDirectory)
        : await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final dbPath = p.join(dir.path, 'aetheria.db');
    final db = sqlite3.open(dbPath);
    final instance = AetheriaDatabase._(db);
    instance._configureAndMigrate();
    return instance;
  }

  /// Opens an isolated in-memory database for unit & integration tests.
  factory AetheriaDatabase.inMemory() {
    final db = sqlite3.openInMemory();
    final instance = AetheriaDatabase._(db);
    instance._configureAndMigrate();
    return instance;
  }

  void _configureAndMigrate() {
    db.execute('PRAGMA journal_mode = WAL;');
    db.execute('PRAGMA foreign_keys = ON;');
    db.execute('PRAGMA synchronous = NORMAL;');
    db.execute('PRAGMA temp_store = MEMORY;');

    db.execute('''
      CREATE TABLE IF NOT EXISTS tracks (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          artist_names TEXT NOT NULL,
          album_id TEXT,
          album_name TEXT,
          duration_ms INTEGER NOT NULL,
          thumbnail_url TEXT NOT NULL,
          local_thumbnail_path TEXT,
          loudness_db REAL DEFAULT 0.0,
          is_explicit INTEGER DEFAULT 0,
          is_liked INTEGER DEFAULT 0,
          color_primary INTEGER,
          color_secondary INTEGER,
          color_accent INTEGER,
          color_dark_base INTEGER,
          download_state INTEGER DEFAULT 0,
          local_audio_path TEXT,
          audio_codec TEXT,
          audio_bitrate INTEGER,
          file_size_bytes INTEGER DEFAULT 0,
          play_count INTEGER DEFAULT 0,
          last_played_at INTEGER,
          created_at INTEGER NOT NULL
      );
    ''');

    db.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS tracks_fts USING fts5(
          id UNINDEXED,
          title,
          artist_names,
          album_name,
          content='tracks',
          content_rowid='rowid'
      );
    ''');

    db.execute('''
      CREATE TRIGGER IF NOT EXISTS tracks_ai AFTER INSERT ON tracks BEGIN
          INSERT INTO tracks_fts(rowid, id, title, artist_names, album_name)
          VALUES (new.rowid, new.id, new.title, new.artist_names, new.album_name);
      END;
    ''');
    db.execute('''
      CREATE TRIGGER IF NOT EXISTS tracks_ad AFTER DELETE ON tracks BEGIN
          INSERT INTO tracks_fts(tracks_fts, rowid, id, title, artist_names, album_name)
          VALUES ('delete', old.rowid, old.id, old.title, old.artist_names, old.album_name);
      END;
    ''');
    db.execute('''
      CREATE TRIGGER IF NOT EXISTS tracks_au AFTER UPDATE ON tracks BEGIN
          INSERT INTO tracks_fts(tracks_fts, rowid, id, title, artist_names, album_name)
          VALUES ('delete', old.rowid, old.id, old.title, old.artist_names, old.album_name);
          INSERT INTO tracks_fts(rowid, id, title, artist_names, album_name)
          VALUES (new.rowid, new.id, new.title, new.artist_names, new.album_name);
      END;
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS playlists (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          description TEXT,
          thumbnail_url TEXT,
          author_name TEXT,
          is_ytm_synced INTEGER DEFAULT 1,
          keep_offline INTEGER DEFAULT 0,
          track_count INTEGER DEFAULT 0,
          updated_at INTEGER NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS playlist_tracks (
          playlist_id TEXT NOT NULL,
          track_id TEXT NOT NULL,
          position INTEGER NOT NULL,
          set_video_id TEXT,
          added_at INTEGER NOT NULL,
          PRIMARY KEY (playlist_id, track_id, position),
          FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE,
          FOREIGN KEY (track_id) REFERENCES tracks(id) ON DELETE CASCADE
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS lyrics_cache (
          track_id TEXT PRIMARY KEY,
          provider TEXT NOT NULL,
          sync_type TEXT NOT NULL,
          raw_content TEXT NOT NULL,
          romanized_content TEXT,
          offset_ms INTEGER DEFAULT 0,
          fetched_at INTEGER NOT NULL,
          FOREIGN KEY (track_id) REFERENCES tracks(id) ON DELETE CASCADE
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS lyrics_translations (
          track_id TEXT NOT NULL,
          target_lang TEXT NOT NULL,
          translated_lines TEXT NOT NULL,
          engine TEXT NOT NULL,
          translated_at INTEGER NOT NULL,
          PRIMARY KEY (track_id, target_lang),
          FOREIGN KEY (track_id) REFERENCES lyrics_cache(track_id) ON DELETE CASCADE
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS download_queue (
          track_id TEXT PRIMARY KEY,
          priority INTEGER DEFAULT 0,
          quality_profile TEXT NOT NULL,
          bytes_downloaded INTEGER DEFAULT 0,
          total_bytes INTEGER DEFAULT 0,
          retry_count INTEGER DEFAULT 0,
          error_message TEXT,
          added_at INTEGER NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS playback_cache (
          track_id TEXT PRIMARY KEY,
          file_path TEXT NOT NULL,
          file_size_bytes INTEGER NOT NULL,
          last_accessed_at INTEGER NOT NULL,
          created_at INTEGER NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
      );
    ''');

    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tracks_download ON tracks(download_state);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tracks_played ON tracks(last_played_at DESC);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tracks_liked ON tracks(is_liked);',
    );
  }

  UserSettings loadSettings() {
    final rows = db.select(
      'SELECT value FROM app_settings WHERE key = ?',
      ['user_settings'],
    );
    if (rows.isEmpty) return const UserSettings();
    try {
      final map = jsonDecode(rows.first['value'] as String) as Map<String, dynamic>;
      return UserSettings.fromJson(map);
    } catch (_) {
      return const UserSettings();
    }
  }

  void saveSettings(UserSettings settings) {
    db.execute(
      'INSERT INTO app_settings(key, value) VALUES(?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      ['user_settings', jsonEncode(settings.toJson())],
    );
  }

  Track? getTrack(String id) {
    final rows = db.select('SELECT * FROM tracks WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    return Track.fromDbRow(rows.first);
  }

  void upsertTrack(Track track) {
    final existing = getTrack(track.id);
    final merged = existing == null
        ? track
        : track.copyWith(
            localThumbnailPath:
                track.localThumbnailPath ?? existing.localThumbnailPath,
            palette: track.palette ?? existing.palette,
            downloadState: track.downloadState == DownloadState.none
                ? existing.downloadState
                : track.downloadState,
            localAudioPath: track.localAudioPath ?? existing.localAudioPath,
            audioCodec: track.audioCodec ?? existing.audioCodec,
            audioBitrate: track.audioBitrate ?? existing.audioBitrate,
            fileSizeBytes: track.fileSizeBytes > 0
                ? track.fileSizeBytes
                : existing.fileSizeBytes,
            playCount: track.playCount > 0 ? track.playCount : existing.playCount,
            lastPlayedAt: track.lastPlayedAt ?? existing.lastPlayedAt,
            isLiked: track.isLiked || existing.isLiked,
            durationMs:
                track.durationMs > 0 ? track.durationMs : existing.durationMs,
            albumId: track.albumId ?? existing.albumId,
            albumName: track.albumName ?? existing.albumName,
          );

    final row = merged.toDbRow();
    db.execute(
      '''
      INSERT INTO tracks (
        id, title, artist_names, album_id, album_name, duration_ms,
        thumbnail_url, local_thumbnail_path, loudness_db, is_explicit,
        is_liked, color_primary, color_secondary, color_accent,
        color_dark_base, download_state, local_audio_path, audio_codec,
        audio_bitrate, file_size_bytes, play_count, last_played_at, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        artist_names = excluded.artist_names,
        album_id = COALESCE(excluded.album_id, tracks.album_id),
        album_name = COALESCE(excluded.album_name, tracks.album_name),
        duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE tracks.duration_ms END,
        thumbnail_url = CASE WHEN excluded.thumbnail_url != '' THEN excluded.thumbnail_url ELSE tracks.thumbnail_url END,
        local_thumbnail_path = COALESCE(excluded.local_thumbnail_path, tracks.local_thumbnail_path),
        loudness_db = excluded.loudness_db,
        is_explicit = excluded.is_explicit,
        is_liked = excluded.is_liked,
        color_primary = COALESCE(excluded.color_primary, tracks.color_primary),
        color_secondary = COALESCE(excluded.color_secondary, tracks.color_secondary),
        color_accent = COALESCE(excluded.color_accent, tracks.color_accent),
        color_dark_base = COALESCE(excluded.color_dark_base, tracks.color_dark_base),
        download_state = excluded.download_state,
        local_audio_path = excluded.local_audio_path,
        audio_codec = excluded.audio_codec,
        audio_bitrate = excluded.audio_bitrate,
        file_size_bytes = excluded.file_size_bytes,
        play_count = excluded.play_count,
        last_played_at = excluded.last_played_at
      ''',
      [
        row['id'],
        row['title'],
        row['artist_names'],
        row['album_id'],
        row['album_name'],
        row['duration_ms'],
        row['thumbnail_url'],
        row['local_thumbnail_path'],
        row['loudness_db'],
        row['is_explicit'],
        row['is_liked'],
        row['color_primary'],
        row['color_secondary'],
        row['color_accent'],
        row['color_dark_base'],
        row['download_state'],
        row['local_audio_path'],
        row['audio_codec'],
        row['audio_bitrate'],
        row['file_size_bytes'],
        row['play_count'],
        row['last_played_at'],
        row['created_at'],
      ],
    );
  }

  void updateTrackPalette(String trackId, TrackPalette palette) {
    db.execute(
      '''
      UPDATE tracks
      SET color_primary = ?, color_secondary = ?, color_accent = ?, color_dark_base = ?
      WHERE id = ?
      ''',
      [
        palette.primary,
        palette.secondary,
        palette.accent,
        palette.darkBase,
        trackId,
      ],
    );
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
    db.execute(
      '''
      UPDATE tracks SET
        download_state = ?,
        local_audio_path = COALESCE(?, local_audio_path),
        local_thumbnail_path = COALESCE(?, local_thumbnail_path),
        audio_codec = COALESCE(?, audio_codec),
        audio_bitrate = COALESCE(?, audio_bitrate),
        file_size_bytes = COALESCE(?, file_size_bytes)
      WHERE id = ?
      ''',
      [
        state.code,
        localAudioPath,
        localThumbnailPath,
        audioCodec,
        audioBitrate,
        fileSizeBytes,
        trackId,
      ],
    );
  }

  void clearTrackDownload(String trackId) {
    db.execute(
      '''
      UPDATE tracks SET
        download_state = 0,
        local_audio_path = NULL,
        file_size_bytes = 0
      WHERE id = ?
      ''',
      [trackId],
    );
  }

  void recordPlay(String trackId) {
    final now = DateTime.now().millisecondsSinceEpoch;
    db.execute(
      'UPDATE tracks SET play_count = play_count + 1, last_played_at = ? WHERE id = ?',
      [now, trackId],
    );
  }

  void setTrackLiked(String trackId, bool liked) {
    db.execute(
      'UPDATE tracks SET is_liked = ? WHERE id = ?',
      [liked ? 1 : 0, trackId],
    );
  }

  List<Track> getDownloadedTracks({String sortBy = 'recent'}) {
    final orderClause = switch (sortBy) {
      'title' => 'ORDER BY title COLLATE NOCASE ASC',
      'artist' => 'ORDER BY artist_names COLLATE NOCASE ASC',
      'plays' => 'ORDER BY play_count DESC',
      _ => 'ORDER BY created_at DESC',
    };
    final rows = db.select(
      'SELECT * FROM tracks WHERE download_state = 3 $orderClause',
    );
    return rows.map(Track.fromDbRow).toList();
  }

  List<Track> getLikedTracks() {
    final rows = db.select(
      'SELECT * FROM tracks WHERE is_liked = 1 ORDER BY created_at DESC',
    );
    return rows.map(Track.fromDbRow).toList();
  }

  List<Track> getRecentlyPlayed({int limit = 25}) {
    final rows = db.select(
      'SELECT * FROM tracks WHERE last_played_at IS NOT NULL ORDER BY last_played_at DESC LIMIT ?',
      [limit],
    );
    return rows.map(Track.fromDbRow).toList();
  }

  List<Track> searchLocalTracks(String query, {bool offlineOnly = false}) {
    final cleaned = query.trim().replaceAll('"', '');
    if (cleaned.isEmpty) {
      return offlineOnly ? getDownloadedTracks() : getRecentlyPlayed(limit: 40);
    }
    final tokens = cleaned
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => '"$t"*')
        .join(' ');
    final filter = offlineOnly ? 'AND t.download_state = 3' : '';
    try {
      final rows = db.select(
        '''
        SELECT t.* FROM tracks t
        JOIN tracks_fts f ON t.rowid = f.rowid
        WHERE tracks_fts MATCH ? $filter
        ORDER BY rank
        LIMIT 60
        ''',
        [tokens],
      );
      return rows.map(Track.fromDbRow).toList();
    } catch (_) {
      final like = '%$cleaned%';
      final rows = db.select(
        '''
        SELECT * FROM tracks
        WHERE (title LIKE ? OR artist_names LIKE ? OR album_name LIKE ?)
          ${offlineOnly ? 'AND download_state = 3' : ''}
        LIMIT 60
        ''',
        [like, like, like],
      );
      return rows.map(Track.fromDbRow).toList();
    }
  }

  void upsertPlaylist(AetheriaPlaylist playlist) {
    final row = playlist.toDbRow();
    db.execute('BEGIN TRANSACTION');
    try {
      db.execute(
        '''
        INSERT INTO playlists (
          id, title, description, thumbnail_url, author_name,
          is_ytm_synced, keep_offline, track_count, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          title = excluded.title,
          description = COALESCE(excluded.description, playlists.description),
          thumbnail_url = COALESCE(excluded.thumbnail_url, playlists.thumbnail_url),
          author_name = COALESCE(excluded.author_name, playlists.author_name),
          is_ytm_synced = excluded.is_ytm_synced,
          keep_offline = playlists.keep_offline,
          track_count = excluded.track_count,
          updated_at = excluded.updated_at
        ''',
        [
          row['id'],
          row['title'],
          row['description'],
          row['thumbnail_url'],
          row['author_name'],
          row['is_ytm_synced'],
          row['keep_offline'],
          row['track_count'],
          row['updated_at'],
        ],
      );

      if (playlist.tracks.isNotEmpty) {
        db.execute(
          'DELETE FROM playlist_tracks WHERE playlist_id = ?',
          [playlist.id],
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        for (int i = 0; i < playlist.tracks.length; i++) {
          final track = playlist.tracks[i];
          upsertTrack(track);
          db.execute(
            '''
            INSERT INTO playlist_tracks (playlist_id, track_id, position, set_video_id, added_at)
            VALUES (?, ?, ?, ?, ?)
            ''',
            [
              playlist.id,
              track.id,
              i,
              playlist.setVideoIds[track.id],
              now,
            ],
          );
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void setPlaylistKeepOffline(String playlistId, bool keepOffline) {
    db.execute(
      'UPDATE playlists SET keep_offline = ? WHERE id = ?',
      [keepOffline ? 1 : 0, playlistId],
    );
  }

  List<AetheriaPlaylist> getAllPlaylists() {
    final rows = db.select(
      'SELECT * FROM playlists ORDER BY updated_at DESC',
    );
    return rows.map((row) {
      final id = row['id'] as String;
      final tracks = getPlaylistTracks(id);
      return AetheriaPlaylist.fromDbRow(row, tracks: tracks);
    }).toList();
  }

  List<AetheriaPlaylist> getKeepOfflinePlaylists() {
    final rows = db.select(
      'SELECT * FROM playlists WHERE keep_offline = 1',
    );
    return rows.map((row) {
      final id = row['id'] as String;
      final tracks = getPlaylistTracks(id);
      return AetheriaPlaylist.fromDbRow(row, tracks: tracks);
    }).toList();
  }

  List<Track> getPlaylistTracks(String playlistId) {
    final rows = db.select(
      '''
      SELECT t.* FROM tracks t
      JOIN playlist_tracks pt ON t.id = pt.track_id
      WHERE pt.playlist_id = ?
      ORDER BY pt.position ASC
      ''',
      [playlistId],
    );
    return rows.map(Track.fromDbRow).toList();
  }

  SyncedLyrics? getCachedLyrics(String trackId, {String? targetLang}) {
    final cacheRows = db.select(
      'SELECT * FROM lyrics_cache WHERE track_id = ?',
      [trackId],
    );
    if (cacheRows.isEmpty) return null;

    Map<String, Object?>? transRow;
    if (targetLang != null && targetLang.isNotEmpty) {
      final tRows = db.select(
        'SELECT * FROM lyrics_translations WHERE track_id = ? AND target_lang = ?',
        [trackId, targetLang],
      );
      if (tRows.isNotEmpty) transRow = tRows.first;
    }

    return SyncedLyrics.fromDbRows(
      cacheRow: cacheRows.first,
      translationRow: transRow,
    );
  }

  void saveLyricsCache(SyncedLyrics lyrics) {
    if (getTrack(lyrics.trackId) == null) return;
    final savedOffset =
        lyrics.offsetMs != 0 ? lyrics.offsetMs : (getAllLyricsOffsets()[lyrics.trackId] ?? 0);
    db.execute(
      '''
      INSERT INTO lyrics_cache (
        track_id, provider, sync_type, raw_content, romanized_content, offset_ms, fetched_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(track_id) DO UPDATE SET
        provider = excluded.provider,
        sync_type = excluded.sync_type,
        raw_content = excluded.raw_content,
        romanized_content = COALESCE(excluded.romanized_content, lyrics_cache.romanized_content),
        fetched_at = excluded.fetched_at
      ''',
      [
        lyrics.trackId,
        lyrics.provider,
        lyrics.syncType.value,
        lyrics.toRawContentJson(),
        lyrics.toRomanizedJson(),
        savedOffset,
        lyrics.fetchedAt,
      ],
    );
  }

  void updateLyricsOffset(String trackId, int offsetMs) {
    db.execute(
      'UPDATE lyrics_cache SET offset_ms = ? WHERE track_id = ?',
      [offsetMs, trackId],
    );
    final map = getAllLyricsOffsets();
    if (offsetMs == 0) {
      map.remove(trackId);
    } else {
      map[trackId] = offsetMs;
    }
    _saveAppSetting('lyrics_offsets_map', jsonEncode(map));
  }

  Map<String, int> getAllLyricsOffsets() {
    final out = <String, int>{};
    final raw = _loadAppSetting('lyrics_offsets_map');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final e in decoded.entries) {
          final v = (e.value as num?)?.toInt();
          if (v != null) out[e.key] = v;
        }
      } catch (_) {}
    }
    final rows = db.select(
      'SELECT track_id, offset_ms FROM lyrics_cache WHERE offset_ms != 0',
    );
    for (final r in rows) {
      final id = r['track_id'] as String;
      final off = (r['offset_ms'] as num?)?.toInt() ?? 0;
      if (off != 0) out.putIfAbsent(id, () => off);
    }
    return out;
  }

  void restoreLyricsOffsetsMap(Map<String, int> offsets) {
    _saveAppSetting('lyrics_offsets_map', jsonEncode(offsets));
    for (final e in offsets.entries) {
      db.execute(
        'UPDATE lyrics_cache SET offset_ms = ? WHERE track_id = ?',
        [e.value, e.key],
      );
    }
  }

  String? _loadAppSetting(String key) {
    final rows = db.select(
      'SELECT value FROM app_settings WHERE key = ?',
      [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  void _saveAppSetting(String key, String value) {
    db.execute(
      '''
      INSERT INTO app_settings (key, value) VALUES (?, ?)
      ON CONFLICT(key) DO UPDATE SET value = excluded.value
      ''',
      [key, value],
    );
  }

  void _deleteAppSetting(String key) {
    db.execute('DELETE FROM app_settings WHERE key = ?', [key]);
  }

  String? getAppFlag(String key) => _loadAppSetting('flag_$key');

  void setAppFlag(String key, String value) =>
      _saveAppSetting('flag_$key', value);

  String? getLinkedEmail() => _loadAppSetting('linked_email');

  void setLinkedEmail(String? email) {
    if (email == null || email.trim().isEmpty) {
      _deleteAppSetting('linked_email');
    } else {
      _saveAppSetting('linked_email', email.trim().toLowerCase());
    }
  }

  String? getSavedProgressJson(String email) =>
      _loadAppSetting('profile_${email.trim().toLowerCase()}');

  void saveProgressJson(String email, String json) =>
      _saveAppSetting('profile_${email.trim().toLowerCase()}', json);

  void saveLyricsTranslation({
    required String trackId,
    required String targetLang,
    required List<String> translatedLines,
    required String engine,
  }) {
    db.execute(
      '''
      INSERT INTO lyrics_translations (
        track_id, target_lang, translated_lines, engine, translated_at
      ) VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(track_id, target_lang) DO UPDATE SET
        translated_lines = excluded.translated_lines,
        engine = excluded.engine,
        translated_at = excluded.translated_at
      ''',
      [
        trackId,
        targetLang,
        jsonEncode(translatedLines),
        engine,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  void enqueueDownload(DownloadTask task) {
    if (task.track != null) {
      upsertTrack(task.track!);
    }
    final row = task.toDbRow();
    db.execute(
      '''
      INSERT INTO download_queue (
        track_id, priority, quality_profile, bytes_downloaded,
        total_bytes, retry_count, error_message, added_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(track_id) DO UPDATE SET
        priority = excluded.priority,
        quality_profile = excluded.quality_profile,
        error_message = NULL
      ''',
      [
        row['track_id'],
        row['priority'],
        row['quality_profile'],
        row['bytes_downloaded'],
        row['total_bytes'],
        row['retry_count'],
        row['error_message'],
        row['added_at'],
      ],
    );
  }

  void updateDownloadProgress({
    required String trackId,
    required int bytesDownloaded,
    required int totalBytes,
    int? retryCount,
    String? errorMessage,
  }) {
    db.execute(
      '''
      UPDATE download_queue SET
        bytes_downloaded = ?,
        total_bytes = ?,
        retry_count = COALESCE(?, retry_count),
        error_message = ?
      WHERE track_id = ?
      ''',
      [bytesDownloaded, totalBytes, retryCount, errorMessage, trackId],
    );
  }

  void removeDownloadTask(String trackId) {
    db.execute('DELETE FROM download_queue WHERE track_id = ?', [trackId]);
  }

  List<DownloadTask> getDownloadQueue() {
    final rows = db.select(
      'SELECT * FROM download_queue ORDER BY priority DESC, added_at ASC',
    );
    return rows.map((row) {
      final track = getTrack(row['track_id'] as String);
      return DownloadTask.fromDbRow(row, track: track);
    }).toList();
  }

  String? getPlaybackCachePath(String trackId) {
    final rows = db.select(
      'SELECT file_path FROM playback_cache WHERE track_id = ?',
      [trackId],
    );
    if (rows.isEmpty) return null;
    final path = rows.first['file_path'] as String;
    final file = File(path);
    if (file.existsSync() && file.lengthSync() >= 4096) {
      db.execute(
        'UPDATE playback_cache SET last_accessed_at = ? WHERE track_id = ?',
        [DateTime.now().millisecondsSinceEpoch, trackId],
      );
      return path;
    }
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
    db.execute('DELETE FROM playback_cache WHERE track_id = ?', [trackId]);
    return null;
  }

  void deletePlaybackCache(String trackId) {
    final rows = db.select(
      'SELECT file_path FROM playback_cache WHERE track_id = ?',
      [trackId],
    );
    db.execute('DELETE FROM playback_cache WHERE track_id = ?', [trackId]);
    for (final row in rows) {
      final path = row['file_path'] as String?;
      if (path != null && path.isNotEmpty) {
        try {
          final f = File(path);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  void upsertPlaybackCache({
    required String trackId,
    required String filePath,
    required int fileSizeBytes,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    db.execute(
      '''
      INSERT INTO playback_cache (track_id, file_path, file_size_bytes, last_accessed_at, created_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(track_id) DO UPDATE SET
        file_path = excluded.file_path,
        file_size_bytes = excluded.file_size_bytes,
        last_accessed_at = excluded.last_accessed_at
      ''',
      [trackId, filePath, fileSizeBytes, now, now],
    );
  }

  int getTotalPlaybackCacheBytes() {
    final rows = db.select(
      'SELECT COALESCE(SUM(file_size_bytes), 0) AS total FROM playback_cache',
    );
    return (rows.first['total'] as num?)?.toInt() ?? 0;
  }

  int getTotalOfflineDownloadsBytes() {
    final rows = db.select(
      'SELECT COALESCE(SUM(file_size_bytes), 0) AS total FROM tracks WHERE download_state = 3',
    );
    return (rows.first['total'] as num?)?.toInt() ?? 0;
  }

  Future<int> evictPlaybackCacheIfNeeded(int maxBytes) async {
    int total = getTotalPlaybackCacheBytes();
    if (total <= maxBytes) return 0;

    int freed = 0;
    final rows = db.select(
      'SELECT track_id, file_path, file_size_bytes FROM playback_cache ORDER BY last_accessed_at ASC',
    );
    for (final r in rows) {
      if (total <= maxBytes) break;
      final id = r['track_id'] as String;
      final path = r['file_path'] as String;
      final size = (r['file_size_bytes'] as num).toInt();
      try {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
      db.execute('DELETE FROM playback_cache WHERE track_id = ?', [id]);
      total -= size;
      freed += size;
    }
    return freed;
  }

  Future<void> clearAllPlaybackCache() async {
    final rows = db.select('SELECT file_path FROM playback_cache');
    for (final r in rows) {
      try {
        final f = File(r['file_path'] as String);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    db.execute('DELETE FROM playback_cache');
  }

  void close() {
    db.close();
  }
}
