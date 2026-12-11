import 'playlist.dart';
import 'track.dart';
import 'user_settings.dart';

/// Serializable email-linked listener progress bundle across playback, library, lyrics, and settings.
class UserProgressProfile {
  final String email;
  final String displayName;
  final int lastSyncedAt;
  final Track? currentTrack;
  final int positionMs;
  final int currentIndex;
  final List<Track> queue;
  final bool shuffleEnabled;
  final int repeatModeIndex;
  final List<Track> likedTracks;
  final List<Track> recentTracks;
  final List<AetheriaPlaylist> playlists;
  final Map<String, int> lyricsOffsets;
  final UserSettings settings;

  const UserProgressProfile({
    required this.email,
    required this.displayName,
    required this.lastSyncedAt,
    this.currentTrack,
    this.positionMs = 0,
    this.currentIndex = 0,
    this.queue = const [],
    this.shuffleEnabled = false,
    this.repeatModeIndex = 0,
    this.likedTracks = const [],
    this.recentTracks = const [],
    this.playlists = const [],
    this.lyricsOffsets = const {},
    this.settings = const UserSettings(),
  });

  static String normalizeEmail(String raw) => raw.trim().toLowerCase();

  static bool isValidEmail(String raw) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(raw.trim());

  Map<String, dynamic> toJson() => {
        'email': normalizeEmail(email),
        'displayName': displayName,
        'lastSyncedAt': lastSyncedAt,
        if (currentTrack != null) 'currentTrack': currentTrack!.toJson(),
        'positionMs': positionMs,
        'currentIndex': currentIndex,
        'queue': queue.take(50).map((t) => t.toJson()).toList(),
        'shuffleEnabled': shuffleEnabled,
        'repeatModeIndex': repeatModeIndex,
        'likedTracks': likedTracks.map((t) => t.toJson()).toList(),
        'recentTracks': recentTracks.take(40).map((t) => t.toJson()).toList(),
        'playlists': playlists
            .map((pl) => {
                  'id': pl.id,
                  'title': pl.title,
                  'description': pl.description,
                  'thumbnailUrl': pl.thumbnailUrl,
                  'authorName': pl.authorName,
                  'isYtmSynced': pl.isYtmSynced,
                  'keepOffline': pl.keepOffline,
                  'trackCount': pl.trackCount,
                  'updatedAt': pl.updatedAt,
                  'tracks': pl.tracks.map((t) => t.toJson()).toList(),
                })
            .toList(),
        'lyricsOffsets': lyricsOffsets,
        'settings': settings.toJson(),
      };

  factory UserProgressProfile.fromJson(Map<String, dynamic> json) {
    List<Track> parseTrackList(dynamic raw) =>
        (raw as List<dynamic>? ?? const [])
            .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();

    final rawOffsets = json['lyricsOffsets'] as Map? ?? const {};
    final offsets = <String, int>{};
    for (final entry in rawOffsets.entries) {
      final v = (entry.value as num?)?.toInt();
      if (v != null) offsets[entry.key.toString()] = v;
    }

    final rawPlaylists = json['playlists'] as List<dynamic>? ?? const [];
    final playlists = rawPlaylists.map((raw) {
      final m = Map<String, dynamic>.from(raw as Map);
      final tracks = parseTrackList(m['tracks']);
      return AetheriaPlaylist(
        id: m['id'] as String,
        title: (m['title'] as String?) ?? 'Playlist',
        description: m['description'] as String?,
        thumbnailUrl: m['thumbnailUrl'] as String?,
        authorName: m['authorName'] as String?,
        isYtmSynced: (m['isYtmSynced'] as bool?) ?? false,
        keepOffline: (m['keepOffline'] as bool?) ?? false,
        trackCount: (m['trackCount'] as num?)?.toInt() ?? tracks.length,
        updatedAt: (m['updatedAt'] as num?)?.toInt() ?? 0,
        tracks: tracks,
      );
    }).toList();

    return UserProgressProfile(
      email: normalizeEmail((json['email'] as String?) ?? ''),
      displayName: (json['displayName'] as String?) ?? '',
      lastSyncedAt: (json['lastSyncedAt'] as num?)?.toInt() ?? 0,
      currentTrack: json['currentTrack'] is Map
          ? Track.fromJson(
              Map<String, dynamic>.from(json['currentTrack'] as Map),
            )
          : null,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      currentIndex: (json['currentIndex'] as num?)?.toInt() ?? 0,
      queue: parseTrackList(json['queue']),
      shuffleEnabled: (json['shuffleEnabled'] as bool?) ?? false,
      repeatModeIndex: (json['repeatModeIndex'] as num?)?.toInt() ?? 0,
      likedTracks: parseTrackList(json['likedTracks']),
      recentTracks: parseTrackList(json['recentTracks']),
      playlists: playlists,
      lyricsOffsets: offsets,
      settings: json['settings'] is Map
          ? UserSettings.fromJson(
              Map<String, dynamic>.from(json['settings'] as Map),
            )
          : const UserSettings(),
    );
  }
}
