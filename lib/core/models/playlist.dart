import 'track.dart';

class AetheriaPlaylist {
  final String id;
  final String title;
  final String? description;
  final String? thumbnailUrl;
  final String? authorName;
  final bool isYtmSynced;
  final bool keepOffline;
  final int trackCount;
  final int updatedAt;
  final List<Track> tracks;
  final Map<String, String> setVideoIds;

  const AetheriaPlaylist({
    required this.id,
    required this.title,
    this.description,
    this.thumbnailUrl,
    this.authorName,
    this.isYtmSynced = true,
    this.keepOffline = false,
    this.trackCount = 0,
    required this.updatedAt,
    this.tracks = const [],
    this.setVideoIds = const {},
  });

  AetheriaPlaylist copyWith({
    String? id,
    String? title,
    String? description,
    String? thumbnailUrl,
    String? authorName,
    bool? isYtmSynced,
    bool? keepOffline,
    int? trackCount,
    int? updatedAt,
    List<Track>? tracks,
    Map<String, String>? setVideoIds,
  }) =>
      AetheriaPlaylist(
        id: id ?? this.id,
        title: title ?? this.title,
        description: description ?? this.description,
        thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
        authorName: authorName ?? this.authorName,
        isYtmSynced: isYtmSynced ?? this.isYtmSynced,
        keepOffline: keepOffline ?? this.keepOffline,
        trackCount: trackCount ?? this.trackCount,
        updatedAt: updatedAt ?? this.updatedAt,
        tracks: tracks ?? this.tracks,
        setVideoIds: setVideoIds ?? this.setVideoIds,
      );

  Map<String, Object?> toDbRow() => {
        'id': id,
        'title': title,
        'description': description,
        'thumbnail_url': thumbnailUrl,
        'author_name': authorName,
        'is_ytm_synced': isYtmSynced ? 1 : 0,
        'keep_offline': keepOffline ? 1 : 0,
        'track_count': trackCount,
        'updated_at': updatedAt,
      };

  factory AetheriaPlaylist.fromDbRow(
    Map<String, Object?> row, {
    List<Track> tracks = const [],
    Map<String, String> setVideoIds = const {},
  }) =>
      AetheriaPlaylist(
        id: row['id'] as String,
        title: row['title'] as String,
        description: row['description'] as String?,
        thumbnailUrl: row['thumbnail_url'] as String?,
        authorName: row['author_name'] as String?,
        isYtmSynced: ((row['is_ytm_synced'] as num?)?.toInt() ?? 1) == 1,
        keepOffline: ((row['keep_offline'] as num?)?.toInt() ?? 0) == 1,
        trackCount: (row['track_count'] as num?)?.toInt() ?? tracks.length,
        updatedAt: (row['updated_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
        tracks: tracks,
        setVideoIds: setVideoIds,
      );
}
