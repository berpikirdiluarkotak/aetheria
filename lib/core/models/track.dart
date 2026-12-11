import 'dart:convert';
import 'package:material_ui/material_ui.dart';

class ArtistRef {
  final String? id;
  final String name;

  const ArtistRef({this.id, required this.name});

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'name': name,
      };

  factory ArtistRef.fromJson(Map<String, dynamic> json) => ArtistRef(
        id: json['id'] as String?,
        name: (json['name'] as String?) ?? 'Unknown Artist',
      );
}

class TrackPalette {
  final int primary;
  final int secondary;
  final int accent;
  final int darkBase;

  const TrackPalette({
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.darkBase,
  });

  static const TrackPalette defaultDark = TrackPalette(
    primary: 0xFF3E2D5C,
    secondary: 0xFF1D2C4D,
    accent: 0xFFB8436A,
    darkBase: 0xFF0E0D14,
  );

  static const TrackPalette defaultLight = TrackPalette(
    primary: 0xFFE6D6EC,
    secondary: 0xFFF3E2DA,
    accent: 0xFFD9C3EB,
    darkBase: 0xFFF6F4F9,
  );

  Color get primaryColor => Color(primary);
  Color get secondaryColor => Color(secondary);
  Color get accentColor => Color(accent);
  Color get darkBaseColor => Color(darkBase);

  TrackPalette copyWith({
    int? primary,
    int? secondary,
    int? accent,
    int? darkBase,
  }) =>
      TrackPalette(
        primary: primary ?? this.primary,
        secondary: secondary ?? this.secondary,
        accent: accent ?? this.accent,
        darkBase: darkBase ?? this.darkBase,
      );

  Map<String, dynamic> toJson() => {
        'primary': primary,
        'secondary': secondary,
        'accent': accent,
        'darkBase': darkBase,
      };

  factory TrackPalette.fromJson(Map<String, dynamic> json) => TrackPalette(
        primary: (json['primary'] as num).toInt(),
        secondary: (json['secondary'] as num).toInt(),
        accent: (json['accent'] as num).toInt(),
        darkBase: (json['darkBase'] as num).toInt(),
      );
}

enum DownloadState {
  none(0),
  queued(1),
  downloading(2),
  completed(3),
  failed(4);

  final int code;
  const DownloadState(this.code);

  static DownloadState fromCode(int? code) => DownloadState.values.firstWhere(
        (e) => e.code == code,
        orElse: () => DownloadState.none,
      );
}

class Track {
  final String id;
  final String title;
  final List<ArtistRef> artists;
  final String? albumId;
  final String? albumName;
  final int durationMs;
  final String thumbnailUrl;
  final String? localThumbnailPath;
  final double loudnessDb;
  final bool isExplicit;
  final bool isLiked;
  final TrackPalette? palette;
  final DownloadState downloadState;
  final String? localAudioPath;
  final String? audioCodec;
  final int? audioBitrate;
  final int fileSizeBytes;
  final int playCount;
  final int? lastPlayedAt;
  final int createdAt;
  final bool isVideo;

  const Track({
    required this.id,
    required this.title,
    required this.artists,
    this.albumId,
    this.albumName,
    required this.durationMs,
    required this.thumbnailUrl,
    this.localThumbnailPath,
    this.loudnessDb = 0.0,
    this.isExplicit = false,
    this.isLiked = false,
    this.palette,
    this.downloadState = DownloadState.none,
    this.localAudioPath,
    this.audioCodec,
    this.audioBitrate,
    this.fileSizeBytes = 0,
    this.playCount = 0,
    this.lastPlayedAt,
    required this.createdAt,
    this.isVideo = false,
  });

  String get artistDisplay =>
      artists.isEmpty ? 'Unknown Artist' : artists.map((a) => a.name).join(', ');

  String? get primaryArtistId => artists.isNotEmpty ? artists.first.id : null;

  bool get isOfflineAvailable =>
      downloadState == DownloadState.completed &&
      localAudioPath != null &&
      localAudioPath!.isNotEmpty;

  Duration get duration => Duration(milliseconds: durationMs);

  String get qualityBadgeLabel {
    final codec = (audioCodec ?? 'Opus').toUpperCase();
    final kbps = audioBitrate ?? 160;
    if (isOfflineAvailable) {
      return 'Offline · $codec · $kbps kbps';
    }
    return '$codec · $kbps kbps';
  }

  Track copyWith({
    String? id,
    String? title,
    List<ArtistRef>? artists,
    String? albumId,
    String? albumName,
    int? durationMs,
    String? thumbnailUrl,
    String? localThumbnailPath,
    double? loudnessDb,
    bool? isExplicit,
    bool? isLiked,
    TrackPalette? palette,
    DownloadState? downloadState,
    String? localAudioPath,
    String? audioCodec,
    int? audioBitrate,
    int? fileSizeBytes,
    int? playCount,
    int? lastPlayedAt,
    int? createdAt,
    bool? isVideo,
  }) =>
      Track(
        id: id ?? this.id,
        title: title ?? this.title,
        artists: artists ?? this.artists,
        albumId: albumId ?? this.albumId,
        albumName: albumName ?? this.albumName,
        durationMs: durationMs ?? this.durationMs,
        thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
        localThumbnailPath: localThumbnailPath ?? this.localThumbnailPath,
        loudnessDb: loudnessDb ?? this.loudnessDb,
        isExplicit: isExplicit ?? this.isExplicit,
        isLiked: isLiked ?? this.isLiked,
        palette: palette ?? this.palette,
        downloadState: downloadState ?? this.downloadState,
        localAudioPath: localAudioPath ?? this.localAudioPath,
        audioCodec: audioCodec ?? this.audioCodec,
        audioBitrate: audioBitrate ?? this.audioBitrate,
        fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
        playCount: playCount ?? this.playCount,
        lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
        createdAt: createdAt ?? this.createdAt,
        isVideo: isVideo ?? this.isVideo,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artists': artists.map((a) => a.toJson()).toList(),
        'albumId': albumId,
        'albumName': albumName,
        'durationMs': durationMs,
        'thumbnailUrl': thumbnailUrl,
        'localThumbnailPath': localThumbnailPath,
        'localAudioPath': localAudioPath,
        'audioCodec': audioCodec,
        'audioBitrate': audioBitrate,
        'loudnessDb': loudnessDb,
        'isExplicit': isExplicit,
        'isVideo': isVideo,
        'downloadState': downloadState.code,
        'fileSizeBytes': fileSizeBytes,
        'isLiked': isLiked,
        'playCount': playCount,
        'lastPlayedAt': lastPlayedAt,
        'createdAt': createdAt,
        if (palette != null) 'palette': palette!.toJson(),
      };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
        id: json['id'] as String,
        title: (json['title'] as String?) ?? 'Unknown Track',
        artists: (json['artists'] as List<dynamic>? ?? const [])
            .map((e) => ArtistRef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        albumId: json['albumId'] as String?,
        albumName: json['albumName'] as String?,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        thumbnailUrl: (json['thumbnailUrl'] as String?) ?? '',
        localThumbnailPath: json['localThumbnailPath'] as String?,
        localAudioPath: json['localAudioPath'] as String?,
        audioCodec: json['audioCodec'] as String?,
        audioBitrate: (json['audioBitrate'] as num?)?.toInt(),
        loudnessDb: (json['loudnessDb'] as num?)?.toDouble() ?? 0.0,
        isExplicit: (json['isExplicit'] as bool?) ?? false,
        isVideo: (json['isVideo'] as bool?) ?? false,
        downloadState:
            DownloadState.fromCode((json['downloadState'] as num?)?.toInt()),
        fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
        isLiked: (json['isLiked'] as bool?) ?? false,
        playCount: (json['playCount'] as num?)?.toInt() ?? 0,
        lastPlayedAt: (json['lastPlayedAt'] as num?)?.toInt(),
        createdAt: (json['createdAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
        palette: json['palette'] is Map
            ? TrackPalette.fromJson(
                Map<String, dynamic>.from(json['palette'] as Map),
              )
            : null,
      );

  Map<String, Object?> toDbRow() => {
        'id': id,
        'title': title,
        'artist_names': jsonEncode(artists.map((a) => a.toJson()).toList()),
        'album_id': albumId,
        'album_name': albumName,
        'duration_ms': durationMs,
        'thumbnail_url': thumbnailUrl,
        'local_thumbnail_path': localThumbnailPath,
        'loudness_db': loudnessDb,
        'is_explicit': isExplicit ? 1 : 0,
        'is_liked': isLiked ? 1 : 0,
        'color_primary': palette?.primary,
        'color_secondary': palette?.secondary,
        'color_accent': palette?.accent,
        'color_dark_base': palette?.darkBase,
        'download_state': downloadState.code,
        'local_audio_path': localAudioPath,
        'audio_codec': audioCodec,
        'audio_bitrate': audioBitrate,
        'file_size_bytes': fileSizeBytes,
        'play_count': playCount,
        'last_played_at': lastPlayedAt,
        'created_at': createdAt,
      };

  factory Track.fromDbRow(Map<String, Object?> row) {
    final rawArtists = (row['artist_names'] as String?) ?? '[]';
    final decoded = (jsonDecode(rawArtists) as List<dynamic>)
        .map((e) => ArtistRef.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    final cp = row['color_primary'] as int?;
    final cs = row['color_secondary'] as int?;
    final ca = row['color_accent'] as int?;
    final cb = row['color_dark_base'] as int?;
    final palette = (cp != null && cs != null && ca != null && cb != null)
        ? TrackPalette(primary: cp, secondary: cs, accent: ca, darkBase: cb)
        : null;

    return Track(
      id: row['id'] as String,
      title: row['title'] as String,
      artists: decoded,
      albumId: row['album_id'] as String?,
      albumName: row['album_name'] as String?,
      durationMs: (row['duration_ms'] as num?)?.toInt() ?? 0,
      thumbnailUrl: (row['thumbnail_url'] as String?) ?? '',
      localThumbnailPath: row['local_thumbnail_path'] as String?,
      loudnessDb: (row['loudness_db'] as num?)?.toDouble() ?? 0.0,
      isExplicit: ((row['is_explicit'] as num?)?.toInt() ?? 0) == 1,
      isLiked: ((row['is_liked'] as num?)?.toInt() ?? 0) == 1,
      palette: palette,
      downloadState: DownloadState.fromCode((row['download_state'] as num?)?.toInt()),
      localAudioPath: row['local_audio_path'] as String?,
      audioCodec: row['audio_codec'] as String?,
      audioBitrate: (row['audio_bitrate'] as num?)?.toInt(),
      fileSizeBytes: (row['file_size_bytes'] as num?)?.toInt() ?? 0,
      playCount: (row['play_count'] as num?)?.toInt() ?? 0,
      lastPlayedAt: (row['last_played_at'] as num?)?.toInt(),
      createdAt: (row['created_at'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}
