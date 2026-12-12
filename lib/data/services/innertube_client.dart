import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

import '../../core/constants/app_constants.dart';
import '../../core/models/download_task.dart';
import '../../core/models/lyrics_model.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/models/ytm_models.dart';
import '../../core/utils/web_proxy_uri.dart';
import '../secure/credential_store.dart';

class ExtractorPatchConfig {
  final String webRemixVersion;
  final String androidMusicVersion;
  final String iosVersion;
  final int signatureTimestamp;

  const ExtractorPatchConfig({
    this.webRemixVersion = AppConstants.webRemixClientVersion,
    this.androidMusicVersion = AppConstants.androidMusicClientVersion,
    this.iosVersion = AppConstants.iosClientVersion,
    this.signatureTimestamp = 20055,
  });

  factory ExtractorPatchConfig.fromJson(Map<String, dynamic> json) =>
      ExtractorPatchConfig(
        webRemixVersion: (json['webRemixVersion'] as String?) ??
            AppConstants.webRemixClientVersion,
        androidMusicVersion: (json['androidMusicVersion'] as String?) ??
            AppConstants.androidMusicClientVersion,
        iosVersion:
            (json['iosVersion'] as String?) ?? AppConstants.iosClientVersion,
        signatureTimestamp:
            (json['signatureTimestamp'] as num?)?.toInt() ?? 20055,
      );
}

class YtmLyricsLookupResult {
  final String? plainText;
  final List<LyricLine> timedLines;
  final String? sourceAttribution;

  const YtmLyricsLookupResult({
    this.plainText,
    this.timedLines = const [],
    this.sourceAttribution,
  });
}

class InnerTubeClient {
  final Dio _dio;
  final CredentialStore credentialStore;
  final yte.YoutubeExplode _ytExplode;

  YtmCredentials? _credentials;
  ExtractorPatchConfig _patchConfig = const ExtractorPatchConfig();
  String _visitorData = '';
  String _ytVisitorData = '';
  final Map<String, YtmStreamInfo> _streamCache = {};

  static const Map<YtmItemKind, String> searchFilterParams = {
    YtmItemKind.song: 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV',
    YtmItemKind.video: 'EgWKAQIQAWoMEAMQBBAJEAoQBRAV',
    YtmItemKind.album: 'EgWKAQIYAWoMEAMQBBAJEAoQBRAV',
    YtmItemKind.artist: 'EgWKAQIgAWoMEAMQBBAJEAoQBRAV',
    YtmItemKind.playlist: 'EgWKAQIoAWoMEAMQBBAJEAoQBRAV',
    YtmItemKind.podcast: 'EgWKAQJQAWoMEAMQBBAJEAoQBRAV',
  };

  InnerTubeClient({
    required this.credentialStore,
    Dio? dio,
  })  : _ytExplode = yte.YoutubeExplode(),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 15),
                headers: kIsWeb
                    ? null
                    : const {
                        'User-Agent':
                            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
                        'Accept-Language':
                            'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
                      },
              ),
            );

  bool get isLoggedIn => _credentials?.isValid ?? false;
  YtmCredentials? get credentials => _credentials;

  Future<void> initialize() async {
    _credentials = await credentialStore.loadYtmCredentials();
  }

  Future<void> setCredentials(YtmCredentials? creds) async {
    _credentials = creds;
    if (creds == null) {
      await credentialStore.clearYtmCredentials();
    } else {
      await credentialStore.saveYtmCredentials(creds);
    }
  }

  void applyExtractorPatch(Map<String, dynamic> patchJson) {
    _patchConfig = ExtractorPatchConfig.fromJson(patchJson);
  }

  Map<String, dynamic> _webRemixContext({String hl = 'id', String gl = 'ID'}) =>
      {
        'client': {
          'clientName': AppConstants.webRemixClientName,
          'clientVersion': _patchConfig.webRemixVersion,
          'hl': hl,
          'gl': gl,
          if (_visitorData.isNotEmpty) 'visitorData': _visitorData,
        },
      };

  Map<String, String> _buildHeaders({bool includeAuth = true}) {
    if (kIsWeb) {
      return const {'Content-Type': 'application/json'};
    }
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Origin': AppConstants.ytmBaseUrl,
      'Referer': '${AppConstants.ytmBaseUrl}/',
      'X-YouTube-Client-Name': '67',
      'X-YouTube-Client-Version': _patchConfig.webRemixVersion,
      if (_visitorData.isNotEmpty) 'X-Goog-Visitor-Id': _visitorData,
    };
    final creds = _credentials;
    if (includeAuth && creds != null && creds.isValid) {
      headers['Cookie'] = creds.cookieHeader;
      final sapisid = _extractCookieValue(creds.cookieHeader, 'SAPISID') ??
          _extractCookieValue(creds.cookieHeader, '__Secure-3PAPISID');
      if (sapisid != null) {
        final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final hash = sha1
            .convert(utf8.encode('$ts $sapisid ${AppConstants.ytmBaseUrl}'))
            .toString();
        headers['Authorization'] = 'SAPISIDHASH ${ts}_$hash';
        headers['X-Goog-AuthUser'] = '0';
      }
    }
    return headers;
  }

  String? _extractCookieValue(String cookieHeader, String key) {
    for (final part in cookieHeader.split(';')) {
      final idx = part.indexOf('=');
      if (idx > 0) {
        final k = part.substring(0, idx).trim();
        if (k == key) return part.substring(idx + 1).trim();
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body, {
    bool includeAuth = true,
  }) async {
    final targetUrl = '${AppConstants.ytmApiUrl}/$endpoint?prettyPrint=false';
    final response = await _dio.post<dynamic>(
      resolveWebSafeUrl(targetUrl),
      data: jsonEncode(body),
      options: Options(headers: _buildHeaders(includeAuth: includeAuth)),
    );
    final raw = response.data;
    final map = raw is Map<String, dynamic>
        ? raw
        : jsonDecode(raw.toString()) as Map<String, dynamic>;
    final vd = _digString(map, ['responseContext', 'visitorData']);
    if (vd != null && vd.isNotEmpty) {
      _visitorData = vd;
    }
    return map;
  }

  // ==================== HOME & EXPLORE ====================

  Future<YtmHomeFeed> fetchHomeFeed({
    String browseId = 'FEmusic_home',
    String? params,
  }) async {
    final json = await _post('browse', {
      'context': _webRemixContext(),
      'browseId': browseId,
      if (params != null && params.isNotEmpty) 'params': params,
    });
    return compute(parseHomeFeed, json);
  }

  Future<YtmHomeFeed> fetchExploreFeed() =>
      fetchHomeFeed(browseId: 'FEmusic_explore');

  // ==================== SEARCH & SUGGESTIONS ====================

  Future<List<String>> fetchSearchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final json = await _post('music/get_search_suggestions', {
      'context': _webRemixContext(),
      'input': trimmed,
    });
    final out = <String>[];
    final contents = json['contents'] as List<dynamic>? ?? const [];
    for (final section in contents) {
      final renderer = (section as Map?)?['searchSuggestionsSectionRenderer']
          as Map<String, dynamic>?;
      final items = renderer?['contents'] as List<dynamic>? ?? const [];
      for (final item in items) {
        final sRenderer = (item as Map?)?['searchSuggestionRenderer']
            as Map<String, dynamic>?;
        final runs = (sRenderer?['suggestion']?['runs'] as List<dynamic>?) ??
            const [];
        final text = runs.map((r) => (r as Map)['text'] ?? '').join().trim();
        if (text.isNotEmpty) out.add(text);
      }
    }
    return out;
  }

  Future<YtmSearchResults> search(
    String query, {
    YtmItemKind? filter,
  }) async {
    final json = await _post('search', {
      'context': _webRemixContext(),
      'query': query.trim(),
      if (filter != null && searchFilterParams.containsKey(filter))
        'params': searchFilterParams[filter],
    });
    return compute(parseSearchResults, json);
  }

  // ==================== COLLECTION / ALBUM / PLAYLIST / ARTIST ====================

  Future<YtmCollectionDetail> fetchCollectionDetail(String browseId) async {
    final normalizedId =
        browseId.startsWith('PL') ? 'VL$browseId' : browseId;
    final json = await _post('browse', {
      'context': _webRemixContext(),
      'browseId': normalizedId,
    });
    return compute((Map<String, dynamic> d) => parseCollectionDetail(normalizedId, d), json);
  }

  // ==================== NEXT / AUTOMIX / LYRICS ====================

  Future<YtmNextResult> fetchNext(
    String videoId, {
    String? playlistId,
  }) async {
    final json = await _post('next', {
      'context': _webRemixContext(),
      'videoId': videoId,
      if (playlistId != null && playlistId.isNotEmpty) 'playlistId': playlistId,
      'isAudioOnly': true,
      'enablePersistentPlaylistPanel': true,
    });
    return compute(parseNextResult, json);
  }

  Future<YtmLyricsLookupResult?> fetchYtmLyrics(String lyricsBrowseId) async {
    final json = await _post('browse', {
      'context': _webRemixContext(),
      'browseId': lyricsBrowseId,
    });
    return compute(parseYtmLyrics, json);
  }

  // ==================== USER LIBRARY & TWO-WAY SYNC ====================

  Future<List<AetheriaPlaylist>> fetchUserPlaylists() async {
    if (!isLoggedIn) return const [];
    final json = await _post('browse', {
      'context': _webRemixContext(),
      'browseId': 'FEmusic_liked_playlists',
    });
    return compute(parseUserPlaylists, json);
  }

  Future<List<Track>> fetchLikedSongs() async {
    if (!isLoggedIn) return const [];
    final detail = await fetchCollectionDetail('VLLM');
    return detail.tracks.map((t) => t.copyWith(isLiked: true)).toList();
  }

  Future<bool> syncLikeStatus(String videoId, bool liked) async {
    if (!isLoggedIn) return false;
    try {
      await _post(liked ? 'like/like' : 'like/removelike', {
        'context': _webRemixContext(),
        'target': {'videoId': videoId},
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> createRemotePlaylist({
    required String title,
    String description = '',
    List<String> videoIds = const [],
  }) async {
    if (!isLoggedIn) return null;
    final json = await _post('playlist/create', {
      'context': _webRemixContext(),
      'title': title,
      'description': description,
      'privacyStatus': 'PRIVATE',
      if (videoIds.isNotEmpty) 'videoIds': videoIds,
    });
    return json['playlistId'] as String?;
  }

  Future<bool> addTrackToRemotePlaylist({
    required String playlistId,
    required String videoId,
  }) async {
    if (!isLoggedIn) return false;
    final cleanId =
        playlistId.startsWith('VL') ? playlistId.substring(2) : playlistId;
    try {
      await _post('browse/edit_playlist', {
        'context': _webRemixContext(),
        'playlistId': cleanId,
        'actions': [
          {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': videoId},
        ],
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  // ==================== STREAM RESOLUTION & ANTI-THROTTLING ====================

  Future<YtmStreamInfo> resolveStream(
    String videoId, {
    QualityProfile quality = QualityProfile.high,
    bool includeVideo = false,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '${videoId}_${quality.key}_$includeVideo';
    final cached = _streamCache[cacheKey];
    if (!forceRefresh && cached != null && !cached.isExpired) {
      return cached;
    }

    if (kIsWeb) {
      final base = Uri.base;
      final isLocal = base.host == 'localhost' ||
          base.host == '127.0.0.1' ||
          base.host == '[::1]';
      if (isLocal) {
        try {
          final resp = await _dio.get<dynamic>(
            '${base.origin}/api/stream',
            queryParameters: {
              'videoId': videoId,
              'quality': quality.key,
              'video': '$includeVideo',
            },
          );
          final raw = resp.data;
          final map = raw is Map<String, dynamic>
              ? raw
              : jsonDecode(raw.toString()) as Map<String, dynamic>;
          final audioUrl = map['audioUrl'] as String?;
          if (audioUrl != null && audioUrl.isNotEmpty) {
            final resolved = YtmStreamInfo(
              trackId: videoId,
              audioUrl: audioUrl,
              videoUrl: map['videoUrl'] as String?,
              codec: (map['codec'] as String?) ?? 'Opus',
              bitrateKbps: (map['bitrateKbps'] as num?)?.toInt() ?? 160,
              itag: (map['itag'] as num?)?.toInt() ?? 251,
              contentLength: (map['contentLength'] as num?)?.toInt(),
              expiresAt: DateTime.now().add(const Duration(hours: 5)),
            );
            _streamCache[cacheKey] = resolved;
            return resolved;
          }
        } catch (_) {}
      }
      throw StateError(
        'Stream audio tidak dapat di-resolve di browser untuk $videoId',
      );
    }

    final ytVisitor = await _ensureYoutubeVisitorData();
    YtmStreamInfo? partialFallback;

    // Ordered native InnerTube player profiles (VISIONOS provides unrestricted
    // full-range Opus/AAC + HLS playback without PO-token 403 cutoffs).
    final profiles = <({
      String userAgent,
      String clientNameId,
      String? clientVersionHeader,
      Map<String, dynamic> clientPayload,
    })>[
      (
        userAgent:
            'com.google.ios.youtube/1.0 (RealityDevice14,1; U; CPU OS 1_2 like Mac OS X)',
        clientNameId: '101',
        clientVersionHeader: '0.1',
        clientPayload: {
          'clientName': 'VISIONOS',
          'clientVersion': '0.1',
          'osName': 'visionOS',
          'hl': 'id',
          'gl': 'ID',
          if (ytVisitor.isNotEmpty) 'visitorData': ytVisitor,
        },
      ),
      (
        userAgent:
            'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)',
        clientNameId: '5',
        clientVersionHeader: '20.10.4',
        clientPayload: {
          'clientName': 'IOS',
          'clientVersion': '20.10.4',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'id',
          'gl': 'ID',
          if (ytVisitor.isNotEmpty) 'visitorData': ytVisitor,
        },
      ),
      (
        userAgent:
            'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
        clientNameId: '28',
        clientVersionHeader: '1.65.10',
        clientPayload: {
          'clientName': 'ANDROID_VR',
          'clientVersion': '1.65.10',
          'deviceMake': 'Oculus',
          'deviceModel': 'Quest 3',
          'androidSdkVersion': 32,
          'osName': 'Android',
          'osVersion': '12L',
          'hl': 'id',
          'gl': 'ID',
          if (ytVisitor.isNotEmpty) 'visitorData': ytVisitor,
        },
      ),
      (
        userAgent:
            'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
        clientNameId: '3',
        clientVersionHeader: '20.10.38',
        clientPayload: {
          'clientName': 'ANDROID',
          'clientVersion': '20.10.38',
          'userAgent':
              'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
          'osName': 'Android',
          'osVersion': '11',
          'hl': 'id',
          'gl': 'ID',
          if (ytVisitor.isNotEmpty) 'visitorData': ytVisitor,
        },
      ),
    ];

    for (final profile in profiles) {
      try {
        final reqHeaders = <String, String>{
          'Content-Type': 'application/json',
          'User-Agent': profile.userAgent,
          'X-YouTube-Client-Name': profile.clientNameId,
          if (profile.clientVersionHeader != null)
            'X-YouTube-Client-Version': profile.clientVersionHeader!,
          if (ytVisitor.isNotEmpty) 'X-Goog-Visitor-Id': ytVisitor,
        };
        final resp = await _dio.post<dynamic>(
          'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
          data: jsonEncode({
            'context': {'client': profile.clientPayload},
            'videoId': videoId,
            'contentCheckOk': true,
            'racyCheckOk': true,
          }),
          options: Options(headers: reqHeaders),
        );
        final raw = resp.data;
        final data = raw is Map<String, dynamic>
            ? raw
            : jsonDecode(raw.toString()) as Map<String, dynamic>;
        final mediaHeaders = <String, String>{'User-Agent': profile.userAgent};
        final candidate = await _extractVerifiedStreamFromPlayerJson(
          videoId,
          data,
          quality: quality,
          includeVideo: includeVideo,
          httpHeaders: mediaHeaders,
        );
        if (candidate != null) {
          if (candidate.score >= 2) {
            _streamCache[cacheKey] = candidate.info;
            return candidate.info;
          }
          partialFallback ??= candidate.info;
        }
      } catch (_) {}
    }

    // Fallback strategy: youtube_explode_dart across individual clients
    // (each client tried independently so one 403 video-only tag doesn't abort others).
    final explodeClients = <yte.YoutubeApiClient>[
      yte.YoutubeApiClient.androidSdkless,
      yte.YoutubeApiClient.ios,
      yte.YoutubeApiClient.androidVr,
      yte.YoutubeApiClient.android,
    ];
    Object? lastExplodeError;
    for (final client in explodeClients) {
      try {
        final manifest = await _ytExplode.videos.streamsClient.getManifest(
          videoId,
          ytClients: [client],
        );

        final audioStreams = manifest.audioOnly.toList()
          ..sort((a, b) {
            final aIsOpus = a.audioCodec.toLowerCase().contains('opus');
            final bIsOpus = b.audioCodec.toLowerCase().contains('opus');
            if (quality == QualityProfile.ultra) {
              return b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond);
            }
            if (quality == QualityProfile.mp3) {
              final aScore = (aIsOpus ? 500000 : 0) +
                  (a.bitrate.bitsPerSecond - 192000).abs();
              final bScore = (bIsOpus ? 500000 : 0) +
                  (b.bitrate.bitsPerSecond - 192000).abs();
              return aScore.compareTo(bScore);
            }
            final targetBps = quality.targetBitrateKbps * 1000;
            final aDiff = (a.bitrate.bitsPerSecond - targetBps).abs() +
                (aIsOpus ? 0 : 12000);
            final bDiff = (b.bitrate.bitsPerSecond - targetBps).abs() +
                (bIsOpus ? 0 : 12000);
            return aDiff.compareTo(bDiff);
          });

        final muxed = manifest.muxed.toList()
          ..sort((a, b) =>
              b.videoResolution.height.compareTo(a.videoResolution.height));

        if (audioStreams.isEmpty && muxed.isEmpty) continue;

        final candidates = <yte.StreamInfo>[
          if (includeVideo && muxed.isNotEmpty) ...muxed,
          ...audioStreams,
          if (!includeVideo) ...muxed,
        ];

        for (final chosen in candidates.take(4)) {
          final clientUa =
              (client.payload['context']?['client']?['userAgent'] as String?) ??
                  'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';
          final mediaHdrs = <String, String>{'User-Agent': clientUa};
          final score = await _probeStreamReachable(
            chosen.url.toString(),
            mediaHdrs,
            contentLength: chosen.size.totalBytes,
          );
          if (score <= 0) continue;

          String? videoUrl;
          if (includeVideo && muxed.isNotEmpty) {
            videoUrl = muxed.first.url.toString();
          }
          final isMuxed = chosen is yte.MuxedStreamInfo;
          final resolved = YtmStreamInfo(
            trackId: videoId,
            audioUrl: chosen.url.toString(),
            videoUrl: videoUrl,
            codec: isMuxed
                ? 'AAC'
                : ((chosen as yte.AudioStreamInfo)
                        .audioCodec
                        .toLowerCase()
                        .contains('opus')
                    ? 'Opus'
                    : 'AAC'),
            bitrateKbps: (chosen.bitrate.kiloBitsPerSecond).round().clamp(48, 320),
            itag: chosen.tag,
            contentLength: chosen.size.totalBytes,
            httpHeaders: mediaHdrs,
            expiresAt: DateTime.now().add(const Duration(hours: 5)),
          );
          if (score >= 2) {
            _streamCache[cacheKey] = resolved;
            return resolved;
          }
          partialFallback ??= resolved;
        }
      } catch (e) {
        lastExplodeError = e;
      }
    }

    if (partialFallback != null) {
      _streamCache[cacheKey] = partialFallback;
      return partialFallback;
    }

    if (lastExplodeError != null) {
      throw lastExplodeError;
    }
    throw StateError('Tidak ada stream audio yang dapat diputar untuk $videoId');
  }

  Future<String> _ensureYoutubeVisitorData() async {
    if (_ytVisitorData.isNotEmpty) return _ytVisitorData;
    try {
      final resp = await _dio.post<dynamic>(
        'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false',
        data: jsonEncode({
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': '2.20250312.04.00',
            },
          },
        }),
        options: Options(headers: const {'Content-Type': 'application/json'}),
      );
      final raw = resp.data;
      final map = raw is Map<String, dynamic>
          ? raw
          : jsonDecode(raw.toString()) as Map<String, dynamic>;
      final vd = _digString(map, ['responseContext', 'visitorData']);
      if (vd != null && vd.isNotEmpty) {
        _ytVisitorData = vd;
        return vd;
      }
    } catch (_) {}
    return _visitorData;
  }

  /// Returns 2 when start & near-EOF range succeed, 1 when start-only succeeds, 0 when blocked.
  Future<int> _probeStreamReachable(
    String url,
    Map<String, String> headers, {
    int? contentLength,
  }) async {
    try {
      final r0 = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 6),
          headers: {...headers, 'Range': 'bytes=0-1023'},
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (r0.statusCode != 200 && r0.statusCode != 206) {
        return 0;
      }
      if (contentLength != null && contentLength > 4096) {
        final endStart = contentLength - 2048;
        final rEnd = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            receiveTimeout: const Duration(seconds: 6),
            headers: {...headers, 'Range': 'bytes=$endStart-${contentLength - 1}'},
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        if (rEnd.statusCode == 200 || rEnd.statusCode == 206) {
          return 2;
        }
        return 1;
      }
      return 2;
    } catch (_) {
      return 0;
    }
  }

  Future<({YtmStreamInfo info, int score})?>
      _extractVerifiedStreamFromPlayerJson(
    String videoId,
    Map<String, dynamic> json, {
    required QualityProfile quality,
    required bool includeVideo,
    required Map<String, String> httpHeaders,
  }) async {
    final playability = json['playabilityStatus']?['status'] as String?;
    if (playability != 'OK') return null;

    final streamingData = json['streamingData'] as Map<String, dynamic>?;
    if (streamingData == null) return null;

    final expiresSec =
        int.tryParse(streamingData['expiresInSeconds']?.toString() ?? '') ??
            21600;
    final loudnessDb =
        (json['playerConfig']?['audioConfig']?['loudnessDb'] as num?)
                ?.toDouble() ??
            0.0;

    final adaptive =
        (streamingData['adaptiveFormats'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
    final audioCandidates = adaptive.where((f) {
      final mime = (f['mimeType'] as String? ?? '').toLowerCase();
      final url = f['url'] as String?;
      return mime.startsWith('audio/') && url != null && url.isNotEmpty;
    }).toList();

    if (audioCandidates.isEmpty) return null;

    int scoreFormat(Map<String, dynamic> f) {
      final itag = (f['itag'] as num?)?.toInt() ?? 0;
      final bitrate = (f['bitrate'] as num?)?.toInt() ?? 128000;
      final kbps = bitrate ~/ 1000;
      return switch (quality) {
        QualityProfile.low =>
          (kbps - 64).abs() + (itag == 249 || itag == 250 ? -20 : 10),
        QualityProfile.normal =>
          (kbps - 128).abs() + (itag == 250 || itag == 140 ? -20 : 10),
        QualityProfile.high => (itag == 251 ? -1000 : (kbps - 160).abs()),
        QualityProfile.ultra =>
          (itag == 141 ? -2000 : (itag == 251 ? -1000 : (256 - kbps).abs())),
        QualityProfile.mp3 =>
          (itag == 140 || itag == 141
              ? -2500 + (192 - kbps).abs()
              : ((f['mimeType'] as String? ?? '').toLowerCase().contains('mp4')
                  ? -1500
                  : (192 - kbps).abs())),
      };
    }

    audioCandidates.sort((a, b) => scoreFormat(a).compareTo(scoreFormat(b)));

    String? videoUrl;
    if (includeVideo) {
      final muxed =
          (streamingData['formats'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .where((f) => (f['url'] as String?)?.isNotEmpty ?? false)
              .toList();
      if (muxed.isNotEmpty) {
        muxed.sort((a, b) => ((b['height'] as num?)?.toInt() ?? 0)
            .compareTo((a['height'] as num?)?.toInt() ?? 0));
        videoUrl = muxed.first['url'] as String?;
      } else {
        final hls = streamingData['hlsManifestUrl'] as String?;
        if (hls != null && hls.isNotEmpty) {
          videoUrl = hls;
        }
      }
    }

    ({YtmStreamInfo info, int score})? partialMatch;
    for (final candidate in audioCandidates.take(4)) {
      final url = candidate['url'] as String;
      final contentLen =
          int.tryParse(candidate['contentLength']?.toString() ?? '');
      final score = await _probeStreamReachable(
        url,
        httpHeaders,
        contentLength: contentLen,
      );
      if (score <= 0) continue;

      final itag = (candidate['itag'] as num?)?.toInt() ?? 251;
      final mime = (candidate['mimeType'] as String? ?? '').toLowerCase();
      final codec = mime.contains('opus') ? 'Opus' : 'AAC';
      final bitrateKbps =
          (((candidate['bitrate'] as num?)?.toInt() ?? 160000) / 1000).round();

      final info = YtmStreamInfo(
        trackId: videoId,
        audioUrl: url,
        videoUrl: videoUrl,
        codec: codec,
        bitrateKbps: bitrateKbps.clamp(48, 320),
        itag: itag,
        loudnessDb: loudnessDb,
        contentLength: contentLen,
        httpHeaders: httpHeaders,
        expiresAt: DateTime.now().add(Duration(seconds: expiresSec)),
      );
      if (score >= 2) {
        return (info: info, score: 2);
      }
      partialMatch ??= (info: info, score: 1);
    }

    return partialMatch;
  }

  void dispose() {
    _ytExplode.close();
  }

  // ==================== STATIC PARSERS (ISOLATE-SAFE) ====================

  static String upgradeThumbnailUrl(String url, {int size = 544}) {
    if (url.isEmpty) return url;
    if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
      return url.replaceAll(
        RegExp(r'=w\d+-h\d+[^&\s]*'),
        '=w$size-h$size-l90-rj',
      );
    }
    return url;
  }

  static YtmHomeFeed parseHomeFeed(Map<String, dynamic> json) {
    final moods = <YtmMoodChip>[];
    final shelves = <YtmShelf>[];

    final tabContent = _digList(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (tabContent.isEmpty) {
      return const YtmHomeFeed(moods: [], shelves: []);
    }

    final sectionList = _digMap(tabContent.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
    ]);

    // Parse Mood Chips
    final chipClouds =
        _digList(sectionList, ['header', 'chipCloudRenderer', 'chips']);
    for (final chip in chipClouds) {
      final r = (chip as Map?)?['chipCloudChipRenderer'] as Map<String, dynamic>?;
      if (r == null) continue;
      final title = _extractRunsText(r['text']);
      final browseId =
          _digString(r, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
      final params =
          _digString(r, ['navigationEndpoint', 'browseEndpoint', 'params']);
      if (title.isNotEmpty && browseId != null) {
        moods.add(YtmMoodChip(
          title: title,
          browseId: browseId,
          params: params,
          isSelected: (r['isSelected'] as bool?) ?? false,
        ));
      }
    }

    final contents = sectionList?['contents'] as List<dynamic>? ?? const [];
    for (final section in contents) {
      if (section is! Map<String, dynamic>) continue;
      final carousel =
          section['musicCarouselShelfRenderer'] as Map<String, dynamic>?;
      if (carousel != null) {
        final header = carousel['header']
                ?['musicCarouselShelfBasicHeaderRenderer']
            as Map<String, dynamic>?;
        final title = _extractRunsText(header?['title']);
        final strapline = _extractRunsText(header?['strapline']);
        final items = _parseShelfItems(
          carousel['contents'] as List<dynamic>? ?? const [],
        );
        if (items.isNotEmpty) {
          final lower = title.toLowerCase();
          final isQuick = lower.contains('andalan') ||
              lower.contains('quick') ||
              lower.contains('pilihan cepat');
          shelves.add(YtmShelf(
            title: title.isEmpty ? 'Rekomendasi' : title,
            strapline: strapline.isEmpty ? null : strapline,
            isQuickPicks: isQuick,
            items: items,
          ));
        }
        continue;
      }

      final grid = section['musicGridRenderer'] as Map<String, dynamic>?;
      if (grid != null) {
        final header = grid['header']?['musicGridHeaderRenderer']
            as Map<String, dynamic>?;
        final title = _extractRunsText(header?['title']);
        final items = _parseShelfItems(
          grid['items'] as List<dynamic>? ?? const [],
        );
        if (items.isNotEmpty) {
          shelves.add(YtmShelf(title: title, items: items));
        }
      }
    }

    return YtmHomeFeed(moods: moods, shelves: shelves);
  }

  static YtmSearchResults parseSearchResults(Map<String, dynamic> json) {
    final tabs = _digList(json, [
      'contents',
      'tabbedSearchResultsRenderer',
      'tabs',
    ]);
    if (tabs.isEmpty) {
      return const YtmSearchResults(sections: []);
    }

    final sectionList = _digMap(tabs.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
    ]);
    final contents = sectionList?['contents'] as List<dynamic>? ?? const [];
    YtmItem? topResult;
    final sections = <YtmShelf>[];

    for (final entry in contents) {
      if (entry is! Map<String, dynamic>) continue;
      final cardShelf = entry['musicCardShelfRenderer'] as Map<String, dynamic>?;
      if (cardShelf != null) {
        final title = _extractRunsText(cardShelf['title']);
        final subtitle = _extractRunsText(cardShelf['subtitle']);
        final thumb = _extractThumbnail(cardShelf['thumbnail']);
        final nav = cardShelf['onTap'] as Map<String, dynamic>?;
        final videoId = _digString(nav, ['watchEndpoint', 'videoId']);
        final browseId = _digString(nav, ['browseEndpoint', 'browseId']);
        final kind = _inferKind(browseId: browseId, videoId: videoId);
        topResult = YtmItem(
          id: videoId ?? browseId ?? title,
          title: title,
          subtitle: subtitle,
          thumbnailUrl: upgradeThumbnailUrl(thumb, size: 544),
          kind: kind,
          videoId: videoId,
          browseId: browseId,
        );
        final subItems = _parseShelfItems(
          cardShelf['contents'] as List<dynamic>? ?? const [],
        );
        if (subItems.isNotEmpty) {
          sections.add(YtmShelf(title: 'Hasil Teratas', items: subItems));
        }
        continue;
      }

      final shelf = entry['musicShelfRenderer'] as Map<String, dynamic>?;
      if (shelf != null) {
        final title = _extractRunsText(shelf['title']);
        final items = _parseShelfItems(
          shelf['contents'] as List<dynamic>? ?? const [],
        );
        if (items.isNotEmpty) {
          sections.add(YtmShelf(
            title: title.isEmpty ? 'Hasil Pencarian' : title,
            items: items,
          ));
        }
      }
    }

    return YtmSearchResults(topResult: topResult, sections: sections);
  }

  static YtmCollectionDetail parseCollectionDetail(
    String browseId,
    Map<String, dynamic> json,
  ) {
    final header = json['header'] as Map<String, dynamic>?;

    String title = 'Koleksi';
    String subtitle = '';
    String? description;
    String thumb = '';
    String? playlistId;

    if (header != null) {
      final detailHeader = header['musicDetailHeaderRenderer'] ??
          header['musicResponsiveHeaderRenderer'] ??
          header['musicImmersiveHeaderRenderer'] ??
          header['musicVisualHeaderRenderer'];
      if (detailHeader is Map<String, dynamic>) {
        title = _extractRunsText(detailHeader['title']);
        subtitle = _extractRunsText(detailHeader['subtitle']);
        description = _extractRunsText(detailHeader['description']);
        thumb = _extractThumbnail(detailHeader['thumbnail']);
      }
    }

    final tracks = <Track>[];
    final shelves = <YtmShelf>[];

    // Extract from twoColumnBrowseResultsRenderer (modern YTM layout)
    final twoColTabs = _digList(json, [
      'contents',
      'twoColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (twoColTabs.isNotEmpty) {
      final primaryContents = _digList(twoColTabs.first, [
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]);
      for (final c in primaryContents) {
        final rh = (c as Map?)?['musicResponsiveHeaderRenderer']
            as Map<String, dynamic>?;
        if (rh != null) {
          title = _extractRunsText(rh['title']);
          subtitle = _extractRunsText(rh['subtitle']);
          description = _extractRunsText(
            rh['description']?['musicDescriptionShelfRenderer']?['description'],
          );
          thumb = _extractThumbnail(rh['thumbnail']);
        }
      }
      final secContents = _digList(json, [
        'contents',
        'twoColumnBrowseResultsRenderer',
        'secondaryContents',
        'sectionListRenderer',
        'contents',
      ]);
      for (final sec in secContents) {
        if (sec is! Map<String, dynamic>) continue;
        final shelf = sec['musicPlaylistShelfRenderer'] ??
            sec['musicShelfRenderer'];
        if (shelf is Map<String, dynamic>) {
          playlistId ??= shelf['playlistId'] as String?;
          final items = _parseShelfItems(
            shelf['contents'] as List<dynamic>? ?? const [],
          );
          tracks.addAll(
            items.where((i) => i.isPlayable).map((i) => i.toTrack()),
          );
        }
      }
    }

    // Extract from singleColumnBrowseResultsRenderer (Artist / Classic Playlist)
    final singleTabs = _digList(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (singleTabs.isNotEmpty) {
      final secContents = _digList(singleTabs.first, [
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]);
      for (final sec in secContents) {
        if (sec is! Map<String, dynamic>) continue;
        final shelf = sec['musicPlaylistShelfRenderer'] ??
            sec['musicShelfRenderer'] ??
            sec['musicCarouselShelfRenderer'];
        if (shelf is Map<String, dynamic>) {
          playlistId ??= shelf['playlistId'] as String?;
          final items = _parseShelfItems(
            shelf['contents'] as List<dynamic>? ?? const [],
          );
          final shelfTitle = _extractRunsText(
            shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['title'] ??
                shelf['title'],
          );
          if (shelf.containsKey('musicCarouselShelfRenderer') ||
              shelfTitle.isNotEmpty && tracks.isNotEmpty) {
            shelves.add(YtmShelf(title: shelfTitle, items: items));
          } else {
            tracks.addAll(
              items.where((i) => i.isPlayable).map((i) => i.toTrack()),
            );
          }
        }
      }
    }

    return YtmCollectionDetail(
      id: browseId,
      title: title.isEmpty ? 'Koleksi' : title,
      subtitle: subtitle,
      description: (description?.isEmpty ?? true) ? null : description,
      thumbnailUrl: upgradeThumbnailUrl(thumb, size: 720),
      kind: _inferKind(browseId: browseId),
      tracks: tracks,
      relatedShelves: shelves,
      playlistId: playlistId,
    );
  }

  static YtmNextResult parseNextResult(Map<String, dynamic> json) {
    final tabs = _digList(json, [
      'contents',
      'singleColumnMusicWatchNextResultsRenderer',
      'tabbedRenderer',
      'watchNextTabbedResultsRenderer',
      'tabs',
    ]);

    final upNext = <Track>[];
    String? lyricsBrowseId;
    String? relatedBrowseId;

    for (final tab in tabs) {
      final tr = (tab as Map?)?['tabRenderer'] as Map<String, dynamic>?;
      if (tr == null) continue;
      final endpointBrowseId =
          _digString(tr, ['endpoint', 'browseEndpoint', 'browseId']);
      if (endpointBrowseId != null && endpointBrowseId.startsWith('MPLYt')) {
        lyricsBrowseId = endpointBrowseId;
      } else if (endpointBrowseId != null &&
          endpointBrowseId.startsWith('MPTRt')) {
        relatedBrowseId = endpointBrowseId;
      }

      final queueItems = _digList(tr, [
        'content',
        'musicQueueRenderer',
        'content',
        'playlistPanelRenderer',
        'contents',
      ]);
      for (final q in queueItems) {
        final pr = (q as Map?)?['playlistPanelVideoRenderer']
            as Map<String, dynamic>?;
        if (pr == null) continue;
        final videoId = pr['videoId'] as String?;
        if (videoId == null || videoId.isEmpty) continue;
        final title = _extractRunsText(pr['title']);
        final bylineRuns =
            (pr['longBylineText']?['runs'] as List<dynamic>?) ??
                (pr['shortBylineText']?['runs'] as List<dynamic>?) ??
                const [];
        final artists = _extractArtistsFromRuns(bylineRuns);
        final durationStr = _extractRunsText(pr['lengthText']);
        final thumb = upgradeThumbnailUrl(_extractThumbnail(pr['thumbnail']));
        upNext.add(Track(
          id: videoId,
          title: title,
          artists: artists,
          durationMs: _parseDurationMs(durationStr),
          thumbnailUrl: thumb,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ));
      }
    }

    return YtmNextResult(
      upNextTracks: upNext,
      lyricsBrowseId: lyricsBrowseId,
      relatedBrowseId: relatedBrowseId,
    );
  }

  static YtmLyricsLookupResult? parseYtmLyrics(Map<String, dynamic> json) {
    final sections = _digList(json, [
      'contents',
      'sectionListRenderer',
      'contents',
    ]);
    for (final sec in sections) {
      if (sec is! Map<String, dynamic>) continue;
      final timed = sec['musicTimedLyricsRenderer'] as Map<String, dynamic>?;
      if (timed != null) {
        final timedData = timed['timedLyricsData'] as List<dynamic>? ?? const [];
        final lines = <LyricLine>[];
        for (int i = 0; i < timedData.length; i++) {
          final item = timedData[i] as Map<String, dynamic>;
          final text = (item['lyricLine'] as String?) ?? '';
          final range = item['cueRange'] as Map<String, dynamic>?;
          final startMs =
              int.tryParse(range?['startTimeMilliseconds']?.toString() ?? '') ??
                  0;
          final endMs =
              int.tryParse(range?['endTimeMilliseconds']?.toString() ?? '') ??
                  (startMs + 3000);
          lines.add(LyricLine(
            index: i,
            startTimeMs: startMs,
            endTimeMs: endMs,
            text: text,
          ));
        }
        if (lines.isNotEmpty) {
          return YtmLyricsLookupResult(
            timedLines: lines,
            sourceAttribution: timed['sourceMessage'] as String?,
          );
        }
      }

      final desc =
          sec['musicDescriptionShelfRenderer'] as Map<String, dynamic>?;
      if (desc != null) {
        final plain = _extractRunsText(desc['description']);
        final footer = _extractRunsText(desc['footer']);
        if (plain.isNotEmpty) {
          return YtmLyricsLookupResult(
            plainText: plain,
            sourceAttribution: footer.isEmpty ? null : footer,
          );
        }
      }
    }
    return null;
  }

  static List<AetheriaPlaylist> parseUserPlaylists(Map<String, dynamic> json) {
    final out = <AetheriaPlaylist>[];
    final tabs = _digList(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (tabs.isEmpty) return out;
    final contents = _digList(tabs.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);
    for (final sec in contents) {
      final grid = (sec as Map?)?['gridRenderer'] as Map<String, dynamic>?;
      final items = _parseShelfItems(
        grid?['items'] as List<dynamic>? ?? const [],
      );
      for (final item in items) {
        final id = item.playlistId ?? item.browseId ?? item.id;
        out.add(AetheriaPlaylist(
          id: id,
          title: item.title,
          thumbnailUrl: item.thumbnailUrl,
          authorName: item.subtitle,
          isYtmSynced: true,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ));
      }
    }
    return out;
  }

  static List<YtmItem> _parseShelfItems(List<dynamic> rawItems) {
    final items = <YtmItem>[];
    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      final twoRow = raw['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
      if (twoRow != null) {
        final parsed = _parseTwoRow(twoRow);
        if (parsed != null) items.add(parsed);
        continue;
      }
      final resp =
          raw['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
      if (resp != null) {
        final parsed = _parseResponsiveItem(resp);
        if (parsed != null) items.add(parsed);
      }
    }
    return items;
  }

  static YtmItem? _parseTwoRow(Map<String, dynamic> r) {
    final title = _extractRunsText(r['title']);
    if (title.isEmpty) return null;
    final subtitle = _extractRunsText(r['subtitle']);
    final nav = r['navigationEndpoint'] as Map<String, dynamic>?;
    final videoId = _digString(nav, ['watchEndpoint', 'videoId']);
    final playlistId = _digString(nav, ['watchEndpoint', 'playlistId']) ??
        _digString(nav, ['browseEndpoint', 'browseId']);
    final browseId = _digString(nav, ['browseEndpoint', 'browseId']);
    final thumb = upgradeThumbnailUrl(
      _extractThumbnail(r['thumbnailRenderer']),
      size: 544,
    );
    final artists = _extractArtistsFromRuns(
      (r['subtitle']?['runs'] as List<dynamic>?) ?? const [],
    );
    final kind = _inferKind(browseId: browseId, videoId: videoId);

    return YtmItem(
      id: videoId ?? browseId ?? playlistId ?? title,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumb,
      kind: kind,
      videoId: videoId,
      browseId: browseId,
      playlistId: playlistId,
      artists: artists,
    );
  }

  static YtmItem? _parseResponsiveItem(Map<String, dynamic> r) {
    final flexCols = r['flexColumns'] as List<dynamic>? ?? const [];
    if (flexCols.isEmpty) return null;

    String readColText(int idx) {
      if (idx >= flexCols.length) return '';
      final col = flexCols[idx] as Map<String, dynamic>?;
      return _extractRunsText(
        col?['musicResponsiveListItemFlexColumnRenderer']?['text'],
      );
    }

    List<dynamic> readColRuns(int idx) {
      if (idx >= flexCols.length) return const [];
      final col = flexCols[idx] as Map<String, dynamic>?;
      return (col?['musicResponsiveListItemFlexColumnRenderer']?['text']
              ?['runs'] as List<dynamic>?) ??
          const [];
    }

    final title = readColText(0);
    if (title.isEmpty) return null;
    final subtitle = readColText(1);
    final col1Runs = readColRuns(1);

    final playlistData = r['playlistItemData'] as Map<String, dynamic>?;
    String? videoId = playlistData?['videoId'] as String?;
    videoId ??= _digString(r, [
      'overlay',
      'musicItemThumbnailOverlayRenderer',
      'content',
      'musicPlayButtonRenderer',
      'playNavigationEndpoint',
      'watchEndpoint',
      'videoId',
    ]);
    videoId ??= _digString(flexCols.first, [
      'musicResponsiveListItemFlexColumnRenderer',
      'text',
      'runs',
    ]);

    // Extract videoId from first run navigationEndpoint if present
    final firstRuns = readColRuns(0);
    if ((videoId == null || videoId.isEmpty) && firstRuns.isNotEmpty) {
      videoId = _digString(
        firstRuns.first,
        ['navigationEndpoint', 'watchEndpoint', 'videoId'],
      );
    }

    final browseId =
        _digString(r, ['navigationEndpoint', 'browseEndpoint', 'browseId']) ??
            (firstRuns.isNotEmpty
                ? _digString(
                    firstRuns.first,
                    ['navigationEndpoint', 'browseEndpoint', 'browseId'],
                  )
                : null);

    final artists = _extractArtistsFromRuns(col1Runs);
    String? albumId;
    String? albumName;
    int durationMs = 0;

    for (final run in col1Runs) {
      if (run is! Map<String, dynamic>) continue;
      final t = (run['text'] as String?) ?? '';
      final b = _digString(run, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
      if (b != null && b.startsWith('MPRE')) {
        albumId = b;
        albumName = t;
      }
      if (RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(t.trim())) {
        durationMs = _parseDurationMs(t.trim());
      }
    }

    final fixedCols = r['fixedColumns'] as List<dynamic>? ?? const [];
    if (durationMs == 0 && fixedCols.isNotEmpty) {
      final durText = _extractRunsText(
        (fixedCols.first as Map?)?['musicResponsiveListItemFixedColumnRenderer']
            ?['text'],
      );
      durationMs = _parseDurationMs(durText);
    }

    final thumb = upgradeThumbnailUrl(_extractThumbnail(r['thumbnail']), size: 544);
    final kind = _inferKind(
      browseId: browseId,
      videoId: videoId,
      subtitle: subtitle,
    );

    return YtmItem(
      id: videoId ?? browseId ?? '${title}_${math.Random().nextInt(99999)}',
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumb,
      kind: kind,
      videoId: videoId,
      browseId: browseId,
      durationMs: durationMs > 0 ? durationMs : null,
      artists: artists,
      albumId: albumId,
      albumName: albumName,
    );
  }

  static YtmItemKind _inferKind({
    String? browseId,
    String? videoId,
    String subtitle = '',
  }) {
    if (browseId != null) {
      if (browseId.startsWith('MPRE') || browseId.startsWith('OLAK')) {
        return YtmItemKind.album;
      }
      if (browseId.startsWith('UC')) return YtmItemKind.artist;
      if (browseId.startsWith('VL') ||
          browseId.startsWith('PL') ||
          browseId.startsWith('RD')) {
        return YtmItemKind.playlist;
      }
      if (browseId.startsWith('MPSP')) return YtmItemKind.podcast;
    }
    final lower = subtitle.toLowerCase();
    if (lower.startsWith('video') || lower.contains(' · video')) {
      return YtmItemKind.video;
    }
    if (lower.startsWith('podcast') || lower.contains('episode')) {
      return YtmItemKind.podcast;
    }
    if (videoId != null && videoId.isNotEmpty) return YtmItemKind.song;
    return YtmItemKind.playlist;
  }

  static List<ArtistRef> _extractArtistsFromRuns(List<dynamic> runs) {
    final artists = <ArtistRef>[];
    for (final run in runs) {
      if (run is! Map<String, dynamic>) continue;
      final text = (run['text'] as String?)?.trim() ?? '';
      if (text.isEmpty ||
          text == '•' ||
          text == '&' ||
          text == ',' ||
          text == '·') {
        continue;
      }
      final bId =
          _digString(run, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
      if (bId != null && bId.startsWith('UC')) {
        artists.add(ArtistRef(id: bId, name: text));
      }
    }
    if (artists.isEmpty && runs.isNotEmpty) {
      for (final run in runs) {
        if (run is! Map<String, dynamic>) continue;
        final text = (run['text'] as String?)?.trim() ?? '';
        if (text.isEmpty || text == '•' || text == '·') continue;
        final lower = text.toLowerCase();
        if (lower == 'lagu' ||
            lower == 'song' ||
            lower == 'video' ||
            lower == 'album' ||
            lower == 'playlist' ||
            RegExp(r'^\d{1,2}:\d{2}').hasMatch(text) ||
            RegExp(r'^\d+[\d.,]*\s*(x|jt|rb|views|plays)').hasMatch(lower)) {
          continue;
        }
        artists.add(ArtistRef(name: text));
        break;
      }
    }
    return artists;
  }

  static int _parseDurationMs(String text) {
    final parts = text.trim().split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]) ?? 0;
      final s = int.tryParse(parts[1]) ?? 0;
      return (m * 60 + s) * 1000;
    }
    if (parts.length == 3) {
      final h = int.tryParse(parts[0]) ?? 0;
      final m = int.tryParse(parts[1]) ?? 0;
      final s = int.tryParse(parts[2]) ?? 0;
      return (h * 3600 + m * 60 + s) * 1000;
    }
    return 0;
  }

  static String _extractRunsText(dynamic node) {
    if (node is! Map<String, dynamic>) return '';
    if (node['simpleText'] is String) return node['simpleText'] as String;
    final runs = node['runs'] as List<dynamic>?;
    if (runs == null) return '';
    return runs.map((r) => (r as Map?)?['text'] ?? '').join().trim();
  }

  static String _extractThumbnail(dynamic node) {
    if (node is! Map<String, dynamic>) return '';
    final list = node['musicThumbnailRenderer']?['thumbnail']?['thumbnails']
            as List<dynamic>? ??
        node['thumbnails'] as List<dynamic>?;
    if (list == null || list.isEmpty) return '';
    final last = list.last as Map<String, dynamic>?;
    return (last?['url'] as String?) ?? '';
  }

  static dynamic _dig(dynamic root, List<String> path) {
    dynamic cur = root;
    for (final key in path) {
      if (cur is Map<String, dynamic>) {
        cur = cur[key];
      } else {
        return null;
      }
    }
    return cur;
  }

  static String? _digString(dynamic root, List<String> path) {
    final v = _dig(root, path);
    return v is String ? v : null;
  }

  static Map<String, dynamic>? _digMap(dynamic root, List<String> path) {
    final v = _dig(root, path);
    return v is Map<String, dynamic> ? v : null;
  }

  static List<dynamic> _digList(dynamic root, List<String> path) {
    final v = _dig(root, path);
    return v is List<dynamic> ? v : const [];
  }
}
