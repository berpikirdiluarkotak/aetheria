import 'track.dart';

enum YtmItemKind { song, video, album, artist, playlist, podcast }

class YtmMoodChip {
  final String title;
  final String browseId;
  final String? params;
  final bool isSelected;

  const YtmMoodChip({
    required this.title,
    required this.browseId,
    this.params,
    this.isSelected = false,
  });
}

class YtmItem {
  final String id; // videoId or browseId/playlistId
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final YtmItemKind kind;
  final String? videoId;
  final String? browseId;
  final String? playlistId;
  final String? params;
  final int? durationMs;
  final List<ArtistRef> artists;
  final String? albumId;
  final String? albumName;

  const YtmItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.thumbnailUrl,
    required this.kind,
    this.videoId,
    this.browseId,
    this.playlistId,
    this.params,
    this.durationMs,
    this.artists = const [],
    this.albumId,
    this.albumName,
  });

  bool get isPlayable => videoId != null && videoId!.isNotEmpty;

  Track toTrack() => Track(
        id: videoId ?? id,
        title: title,
        artists: artists.isNotEmpty
            ? artists
            : [ArtistRef(name: subtitle.split(' · ').first.split(' • ').first)],
        albumId: albumId,
        albumName: albumName,
        durationMs: durationMs ?? 0,
        thumbnailUrl: thumbnailUrl,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        isVideo: kind == YtmItemKind.video,
      );
}

class YtmShelf {
  final String title;
  final String? strapline;
  final bool isQuickPicks;
  final List<YtmItem> items;

  const YtmShelf({
    required this.title,
    this.strapline,
    this.isQuickPicks = false,
    required this.items,
  });
}

class YtmHomeFeed {
  final List<YtmMoodChip> moods;
  final List<YtmShelf> shelves;
  final String? continuationToken;

  const YtmHomeFeed({
    required this.moods,
    required this.shelves,
    this.continuationToken,
  });
}

class YtmSearchResults {
  final YtmItem? topResult;
  final List<YtmShelf> sections;

  const YtmSearchResults({
    this.topResult,
    required this.sections,
  });
}

class YtmCollectionDetail {
  final String id;
  final String title;
  final String subtitle;
  final String? description;
  final String thumbnailUrl;
  final YtmItemKind kind;
  final List<Track> tracks;
  final List<YtmShelf> relatedShelves;
  final String? playlistId;

  const YtmCollectionDetail({
    required this.id,
    required this.title,
    required this.subtitle,
    this.description,
    required this.thumbnailUrl,
    required this.kind,
    required this.tracks,
    this.relatedShelves = const [],
    this.playlistId,
  });
}

class YtmStreamInfo {
  final String trackId;
  final String audioUrl;
  final String? videoUrl;
  final String codec;
  final int bitrateKbps;
  final int itag;
  final double loudnessDb;
  final int? contentLength;
  final Map<String, String> httpHeaders;
  final DateTime expiresAt;

  const YtmStreamInfo({
    required this.trackId,
    required this.audioUrl,
    this.videoUrl,
    required this.codec,
    required this.bitrateKbps,
    required this.itag,
    this.loudnessDb = 0.0,
    this.contentLength,
    this.httpHeaders = const {},
    required this.expiresAt,
  });

  bool get isExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 10)));
}

class YtmNextResult {
  final List<Track> upNextTracks;
  final String? lyricsBrowseId;
  final String? relatedBrowseId;

  const YtmNextResult({
    required this.upNextTracks,
    this.lyricsBrowseId,
    this.relatedBrowseId,
  });
}
