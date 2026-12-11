import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

class _CachedManifestMeta {
  final List<yte.StreamInfo> orderedCandidates;
  final String codec;
  final int bitrateKbps;
  final int itag;
  final int contentLength;
  final DateTime expiresAt;

  const _CachedManifestMeta({
    required this.orderedCandidates,
    required this.codec,
    required this.bitrateKbps,
    required this.itag,
    required this.contentLength,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class _BufferedMedia {
  final Uint8List bytes;
  final String codec;
  final int bitrateKbps;
  final int itag;
  final String contentType;
  final String ext;

  const _BufferedMedia({
    required this.bytes,
    required this.codec,
    required this.bitrateKbps,
    required this.itag,
    required this.contentType,
    required this.ext,
  });
}

final Map<String, _CachedManifestMeta> _manifestCache = {};
final LinkedHashMap<String, _BufferedMedia> _mediaBufferLru = LinkedHashMap();
final Map<String, Future<_BufferedMedia>> _inFlightMedia = {};
const int _maxCachedAudioTracks = 16;
const int _maxBufferSizeBytes = 28 * 1024 * 1024;

bool _isRunningAsStandaloneBinary() {
  final exeName = File(Platform.resolvedExecutable)
      .uri
      .pathSegments
      .lastWhere((s) => s.isNotEmpty, orElse: () => '')
      .toLowerCase();
  return exeName.isNotEmpty &&
      exeName != 'dart' &&
      exeName != 'dart.exe' &&
      exeName != 'dartvm' &&
      exeName != 'dartvm.exe';
}

/// Localhost static server + same-origin CORS proxy + reliable YouTube media buffer/streamer.
///
/// Pass a port (`dart run tool/serve_localhost.dart 8787`) for dev serving, or
/// `--app` (default when compiled as a standalone desktop launcher) to open a
/// borderless desktop app window via Edge/Chrome.
Future<void> main(List<String> args) async {
  final flags = args.where((a) => a.startsWith('--')).toSet();
  final posArgs = args.where((a) => !a.startsWith('--')).toList();
  final isStandaloneExe = _isRunningAsStandaloneBinary();
  final launchDesktopApp = flags.contains('--app') ||
      (isStandaloneExe && !flags.contains('--headless'));

  final preferredPort =
      posArgs.isNotEmpty ? (int.tryParse(posArgs.first) ?? 8787) : 8787;
  final webRoot = _resolveWebRoot();
  if (webRoot == null) {
    stderr.writeln(
      'ERROR: Compiled web bundle not found (expected flutter_bootstrap.js). '
      'Run "flutter build web" or place the compiled web folder next to this binary.',
    );
    exit(1);
  }

  final yt = yte.YoutubeExplode();
  final client = HttpClient()
    ..userAgent =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  HttpServer server;
  try {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, preferredPort);
  } on SocketException {
    if (!launchDesktopApp) rethrow;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  }

  final activePort = server.port;
  final appUrl = 'http://127.0.0.1:$activePort';
  stdout.writeln('Aetheria localhost server running at $appUrl');

  if (launchDesktopApp) {
    unawaited(_openDesktopAppWindow(appUrl));
  }

  await for (final req in server) {
    unawaited(_handleRequest(req, activePort, webRoot, client, yt));
  }
}

Directory? _resolveWebRoot() {
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final candidates = [
    Directory('build/web'),
    Directory('$exeDir${Platform.pathSeparator}web'),
    Directory('${Directory.current.path}${Platform.pathSeparator}web'),
  ];
  for (final dir in candidates) {
    if (File('${dir.path}${Platform.pathSeparator}flutter_bootstrap.js')
        .existsSync()) {
      return dir;
    }
  }
  return null;
}

Future<void> _openDesktopAppWindow(String url) async {
  if (Platform.isWindows) {
    final browserCandidates = <String>[
      r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
      r'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
      r'C:\Program Files\Google\Chrome\Application\chrome.exe',
      r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
      '${Platform.environment['LOCALAPPDATA'] ?? ''}\\Google\\Chrome\\Application\\chrome.exe',
    ];
    for (final exe in browserCandidates) {
      if (exe.isNotEmpty && File(exe).existsSync()) {
        await Process.start(
          exe,
          ['--app=$url', '--window-size=1280,820'],
          mode: ProcessStartMode.detached,
        );
        return;
      }
    }
    await Process.start(
      'cmd',
      ['/c', 'start', '', url],
      mode: ProcessStartMode.detached,
    );
  } else if (Platform.isMacOS) {
    await Process.start('open', [url], mode: ProcessStartMode.detached);
  } else if (Platform.isLinux) {
    await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
  }
}

Future<void> _handleRequest(
  HttpRequest req,
  int port,
  Directory webRoot,
  HttpClient client,
  yte.YoutubeExplode yt,
) async {
  _addCorsHeaders(req.response);

  if (req.method == 'OPTIONS') {
    req.response.statusCode = HttpStatus.noContent;
    await req.response.close();
    return;
  }

  if (req.uri.path == '/proxy') {
    await _handleProxy(req, client);
    return;
  }

  if (req.uri.path == '/api/stream') {
    await _handleStreamResolve(req, port, client, yt);
    return;
  }

  if (req.uri.path == '/api/media') {
    await _handleMediaRelay(req, client, yt);
    return;
  }

  if (req.uri.path == '/api/profile') {
    await _handleProfileSync(req);
    return;
  }

  var relPath = req.uri.path;
  if (relPath == '/' || relPath.isEmpty) {
    relPath = '/index.html';
  }
  final cleanRel = relPath.startsWith('/') ? relPath.substring(1) : relPath;
  var file = File('${webRoot.path}/$cleanRel');
  if (!await file.exists()) {
    file = File('${webRoot.path}/index.html');
  }

  final mime = _mimeTypeFor(file.path);
  req.response.headers.set(HttpHeaders.contentTypeHeader, mime);
  if (file.path.endsWith('.html')) {
    req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
  }
  if (req.method != 'HEAD') {
    await req.response.addStream(file.openRead());
  }
  await req.response.close();
}

Future<yte.StreamManifest> _fetchManifestSafe(
  yte.YoutubeExplode yt,
  String videoId,
) async {
  try {
    return await yt.videos.streamsClient.getManifest(
      videoId,
      ytClients: const [yte.YoutubeApiClient.androidSdkless],
    );
  } catch (_) {
    final freshYt = yte.YoutubeExplode();
    try {
      return await freshYt.videos.streamsClient.getManifest(
        videoId,
        ytClients: const [yte.YoutubeApiClient.androidSdkless],
      );
    } finally {
      freshYt.close();
    }
  }
}

Future<_CachedManifestMeta> _resolveCandidates(
  yte.YoutubeExplode yt,
  String videoId,
  String quality,
  bool includeVideo, {
  bool forceRefresh = false,
}) async {
  final key = '$videoId|$quality|$includeVideo';
  final existing = _manifestCache[key];
  if (!forceRefresh && existing != null && !existing.isExpired) {
    return existing;
  }

  final manifest = await _fetchManifestSafe(yt, videoId);
  final candidates = <yte.StreamInfo>[];

  final muxed = manifest.muxed.toList()
    ..sort(
      (a, b) => b.videoResolution.height.compareTo(a.videoResolution.height),
    );

  if (includeVideo && muxed.isNotEmpty) {
    candidates.addAll(muxed);
  } else {
    final targetKbps = switch (quality) {
      'low' => 64,
      'normal' => 128,
      'ultra' => 256,
      _ => 160,
    };
    final audioStreams = manifest.audioOnly.toList()
      ..sort((a, b) {
        final aIsOpus = a.audioCodec.toLowerCase().contains('opus');
        final bIsOpus = b.audioCodec.toLowerCase().contains('opus');
        final aScore = (a.bitrate.kiloBitsPerSecond - targetKbps).abs() +
            (aIsOpus ? 0 : 12);
        final bScore = (b.bitrate.kiloBitsPerSecond - targetKbps).abs() +
            (bIsOpus ? 0 : 12);
        return aScore.compareTo(bScore);
      });
    candidates.addAll(audioStreams);
    candidates.addAll(muxed);
  }

  if (candidates.isEmpty) {
    throw StateError('No playable stream found for $videoId');
  }

  final primary = candidates.first;
  final isOpus = primary is yte.AudioStreamInfo &&
      primary.audioCodec.toLowerCase().contains('opus');

  final meta = _CachedManifestMeta(
    orderedCandidates: candidates,
    codec: primary is yte.MuxedStreamInfo ? 'AAC' : (isOpus ? 'Opus' : 'AAC'),
    bitrateKbps: primary.bitrate.kiloBitsPerSecond.round().clamp(48, 320),
    itag: primary.tag,
    contentLength: primary.size.totalBytes,
    expiresAt: DateTime.now().add(const Duration(minutes: 25)),
  );
  _manifestCache[key] = meta;
  return meta;
}

Future<Uint8List?> _tryFetchFullRange(
  HttpClient client,
  yte.StreamInfo stream,
) async {
  final total = stream.size.totalBytes;
  if (total <= 0 || total > _maxBufferSizeBytes) return null;

  final req = await client.getUrl(stream.url);
  req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${total - 1}');
  final res = await req.close();

  if (res.statusCode != HttpStatus.ok &&
      res.statusCode != HttpStatus.partialContent) {
    await res.drain<void>();
    return null;
  }

  final builder = BytesBuilder(copy: false);
  await for (final chunk in res) {
    builder.add(chunk);
  }
  final bytes = builder.takeBytes();
  if (bytes.isEmpty || bytes.length < total) {
    return null;
  }
  return bytes;
}

Future<_BufferedMedia> _fetchVerifiedAudioBuffer(
  yte.YoutubeExplode yt,
  HttpClient client,
  String videoId,
  String quality,
) {
  final key = '$videoId|$quality|false';
  final cached = _mediaBufferLru.remove(key);
  if (cached != null) {
    _mediaBufferLru[key] = cached;
    return Future.value(cached);
  }
  final existingFuture = _inFlightMedia[key];
  if (existingFuture != null) return existingFuture;

  final future = () async {
    try {
      var meta = await _resolveCandidates(yt, videoId, quality, false);

      // Try audioOnly streams first, then transparently promote progressive muxed (itag 18) if 403
      for (int attempt = 0; attempt < 2; attempt++) {
        for (final candidate in meta.orderedCandidates) {
          final bytes = await _tryFetchFullRange(client, candidate);
          if (bytes != null) {
            final isMuxed = candidate is yte.MuxedStreamInfo;
            final isOpus = !isMuxed &&
                candidate is yte.AudioStreamInfo &&
                candidate.audioCodec.toLowerCase().contains('opus');
            final buffered = _BufferedMedia(
              bytes: bytes,
              codec: isMuxed ? 'AAC' : (isOpus ? 'Opus' : 'AAC'),
              bitrateKbps:
                  candidate.bitrate.kiloBitsPerSecond.round().clamp(48, 320),
              itag: candidate.tag,
              contentType:
                  isMuxed ? 'video/mp4' : (isOpus ? 'audio/webm' : 'audio/mp4'),
              ext: isMuxed ? 'mp4' : (isOpus ? 'webm' : 'm4a'),
            );
            _mediaBufferLru[key] = buffered;
            while (_mediaBufferLru.length > _maxCachedAudioTracks) {
              _mediaBufferLru.remove(_mediaBufferLru.keys.first);
            }
            return buffered;
          }
        }
        meta = await _resolveCandidates(
          yt,
          videoId,
          quality,
          false,
          forceRefresh: true,
        );
      }

      throw StateError('All audio/muxed streams returned incomplete/403 for $videoId');
    } finally {
      _inFlightMedia.remove(key);
    }
  }();

  _inFlightMedia[key] = future;
  return future;
}

String _requestOrigin(HttpRequest req, int port) {
  final hostHeader = req.headers.value(HttpHeaders.hostHeader);
  if (hostHeader != null && hostHeader.isNotEmpty) {
    return 'http://$hostHeader';
  }
  return 'http://127.0.0.1:$port';
}

Future<void> _handleStreamResolve(
  HttpRequest req,
  int port,
  HttpClient client,
  yte.YoutubeExplode yt,
) async {
  final videoId = req.uri.queryParameters['videoId'];
  if (videoId == null || videoId.isEmpty) {
    req.response.statusCode = HttpStatus.badRequest;
    req.response.write(jsonEncode({'error': 'Missing videoId'}));
    await req.response.close();
    return;
  }

  final quality = req.uri.queryParameters['quality'] ?? 'high';
  final includeVideo = req.uri.queryParameters['video'] == 'true';
  final origin = _requestOrigin(req, port);

  try {
    final meta = await _resolveCandidates(yt, videoId, quality, includeVideo);
    if (!includeVideo) {
      // Pre-warm audio buffer immediately so Chrome's subsequent <audio> request is near-instant
      unawaited(
        _fetchVerifiedAudioBuffer(yt, client, videoId, quality)
            .catchError((_) => _BufferedMedia(
                  bytes: _emptyBytes,
                  codec: 'AAC',
                  bitrateKbps: 128,
                  itag: 18,
                  contentType: 'video/mp4',
                  ext: 'mp4',
                )),
      );
    }

    final mediaAudioUrl =
        '$origin/api/media?videoId=${Uri.encodeQueryComponent(videoId)}'
        '&quality=${Uri.encodeQueryComponent(quality)}&video=false';
    final mediaVideoUrl = includeVideo
        ? '$origin/api/media?videoId=${Uri.encodeQueryComponent(videoId)}'
            '&quality=${Uri.encodeQueryComponent(quality)}&video=true'
        : null;

    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({
      'videoId': videoId,
      'audioUrl': mediaAudioUrl,
      'videoUrl': ?mediaVideoUrl,
      'codec': meta.codec,
      'bitrateKbps': meta.bitrateKbps,
      'itag': meta.itag,
      'contentLength': meta.contentLength,
    }));
    await req.response.close();
  } catch (e) {
    req.response.statusCode = HttpStatus.badGateway;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({'error': e.toString()}));
    await req.response.close();
  }
}

final Uint8List _emptyBytes = Uint8List(0);

/// Serves verified media bytes from LRU cache (exact Content-Length / instant 206 seeking)
/// and streams progressive muxed video cleanly.
Future<void> _handleMediaRelay(
  HttpRequest req,
  HttpClient client,
  yte.YoutubeExplode yt,
) async {
  final videoId = req.uri.queryParameters['videoId'];
  if (videoId == null || videoId.isEmpty) {
    req.response.statusCode = HttpStatus.badRequest;
    req.response.write('Missing videoId');
    await req.response.close();
    return;
  }

  final quality = req.uri.queryParameters['quality'] ?? 'high';
  final includeVideo = req.uri.queryParameters['video'] == 'true';
  final isDownload = req.uri.queryParameters['download'] == '1' ||
      req.uri.queryParameters['download'] == 'true';
  final rawTitle = req.uri.queryParameters['title'] ?? videoId;

  if (!includeVideo) {
    try {
      final buffered =
          await _fetchVerifiedAudioBuffer(yt, client, videoId, quality);
      if (buffered.bytes.isEmpty) {
        throw StateError('Empty audio buffer for $videoId');
      }
      final total = buffered.bytes.length;
      final range = _parseRangeHeader(
        req.headers.value(HttpHeaders.rangeHeader),
        total,
      );
      final start = range.$1;
      final end = range.$2;
      final isRangeRequest = range.$3;
      final contentLength = end - start + 1;

      req.response.statusCode =
          isRangeRequest ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.headers
          .set(HttpHeaders.contentTypeHeader, buffered.contentType);
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers
          .set(HttpHeaders.cacheControlHeader, 'public, max-age=86400');
      req.response.headers.set(HttpHeaders.contentLengthHeader, contentLength);
      if (isRangeRequest) {
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$total',
        );
      }
      if (isDownload) {
        final safeName =
            rawTitle.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').trim();
        final fileName =
            '${safeName.isEmpty ? videoId : safeName}.${buffered.ext}';
        req.response.headers.set(
          'Content-Disposition',
          'attachment; filename="$fileName"',
        );
      }
      if (req.method != 'HEAD') {
        req.response.add(buffered.bytes.sublist(start, end + 1));
      }
      await req.response.close();
      return;
    } catch (e) {
      req.response.statusCode = HttpStatus.badGateway;
      req.response.write('Audio relay error: $e');
      await req.response.close();
      return;
    }
  }

  // Video path: muxed MP4 streams full-range directly without PO-token mid-file cutoff
  try {
    final meta = await _resolveCandidates(yt, videoId, quality, true);
    final chosen = meta.orderedCandidates.first;
    final total = chosen.size.totalBytes;
    final range = _parseRangeHeader(
      req.headers.value(HttpHeaders.rangeHeader),
      total,
    );
    final start = range.$1;
    final end = range.$2;
    final isRangeRequest = range.$3;

    final upReq = await client.getUrl(chosen.url);
    upReq.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
    final upRes = await upReq.close();
    if (upRes.statusCode != HttpStatus.ok &&
        upRes.statusCode != HttpStatus.partialContent) {
      await upRes.drain<void>();
      req.response.statusCode = HttpStatus.badGateway;
      req.response.write('Upstream HTTP ${upRes.statusCode}');
      await req.response.close();
      return;
    }

    req.response.statusCode =
        isRangeRequest ? HttpStatus.partialContent : HttpStatus.ok;
    req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp4');
    req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    req.response.headers
        .set(HttpHeaders.cacheControlHeader, 'public, max-age=86400');
    req.response.headers.set(HttpHeaders.contentLengthHeader, end - start + 1);
    if (isRangeRequest) {
      req.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
    }
    if (req.method != 'HEAD') {
      await req.response.addStream(upRes);
    } else {
      await upRes.drain<void>();
    }
    await req.response.close();
  } catch (e) {
    req.response.statusCode = HttpStatus.badGateway;
    req.response.write('Video relay error: $e');
    await req.response.close();
  }
}

(int, int, bool) _parseRangeHeader(String? rangeHeader, int total) {
  int start = 0;
  int end = total - 1;
  bool isRangeRequest = false;
  if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
    isRangeRequest = true;
    final spec = rangeHeader.substring(6).split(',').first.trim();
    final parts = spec.split('-');
    if (parts.length == 2) {
      if (parts[0].isNotEmpty) {
        start = int.tryParse(parts[0]) ?? 0;
        end = parts[1].isNotEmpty
            ? (int.tryParse(parts[1]) ?? (total - 1))
            : (total - 1);
      } else if (parts[1].isNotEmpty) {
        final suffix = int.tryParse(parts[1]) ?? 0;
        start = math.max(0, total - suffix);
        end = total - 1;
      }
    }
    start = start.clamp(0, total - 1);
    end = end.clamp(start, total - 1);
  }
  return (start, end, isRangeRequest);
}

Future<File> _profileFileForEmail(String email) async {
  Directory dir;
  if (_isRunningAsStandaloneBinary()) {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    dir = Directory(
        '$base${Platform.pathSeparator}Aetheria${Platform.pathSeparator}profiles');
  } else {
    dir = Directory('.aetheria_data/profiles');
  }
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  final normalized = email.trim().toLowerCase();
  final hex = normalized.codeUnits
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  final clipped = hex.length > 64 ? hex.substring(0, 64) : hex;
  return File('${dir.path}/$clipped.json');
}

Future<void> _handleProfileSync(HttpRequest req) async {
  req.response.headers.contentType = ContentType.json;
  if (req.method == 'GET') {
    final email = req.uri.queryParameters['email'] ?? '';
    if (!email.contains('@') || !email.contains('.')) {
      req.response.statusCode = HttpStatus.badRequest;
      req.response.write(jsonEncode({'error': 'Email tidak valid'}));
      await req.response.close();
      return;
    }
    final file = await _profileFileForEmail(email);
    if (!await file.exists()) {
      req.response.statusCode = HttpStatus.notFound;
      req.response.write(jsonEncode({'exists': false}));
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.ok;
    req.response.write(await file.readAsString());
    await req.response.close();
    return;
  }

  if (req.method == 'POST') {
    try {
      final rawBody = await utf8.decodeStream(req);
      final map = jsonDecode(rawBody) as Map<String, dynamic>;
      final email = (map['email'] as String?)?.trim().toLowerCase() ?? '';
      if (!email.contains('@') || !email.contains('.')) {
        req.response.statusCode = HttpStatus.badRequest;
        req.response.write(jsonEncode({'error': 'Email tidak valid'}));
        await req.response.close();
        return;
      }
      final file = await _profileFileForEmail(email);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(map));
      if (await file.exists()) await file.delete();
      await tmp.rename(file.path);
      req.response.statusCode = HttpStatus.ok;
      req.response.write(jsonEncode({
        'ok': true,
        'email': email,
        'lastSyncedAt': map['lastSyncedAt'],
      }));
    } catch (e) {
      req.response.statusCode = HttpStatus.badRequest;
      req.response.write(jsonEncode({'error': e.toString()}));
    }
    await req.response.close();
    return;
  }

  req.response.statusCode = HttpStatus.methodNotAllowed;
  req.response.write(jsonEncode({'error': 'Method not allowed'}));
  await req.response.close();
}

Future<void> _handleProxy(HttpRequest req, HttpClient client) async {
  final rawTarget = req.uri.queryParameters['url'];
  if (rawTarget == null || rawTarget.isEmpty) {
    req.response.statusCode = HttpStatus.badRequest;
    req.response.write('Missing url query parameter');
    await req.response.close();
    return;
  }

  Uri targetUri;
  try {
    targetUri = Uri.parse(rawTarget);
    if (targetUri.scheme != 'http' && targetUri.scheme != 'https') {
      throw const FormatException('Unsupported scheme');
    }
  } catch (e) {
    req.response.statusCode = HttpStatus.badRequest;
    req.response.write('Invalid url: $e');
    await req.response.close();
    return;
  }

  try {
    final upstreamReq = await client.openUrl(req.method, targetUri);
    upstreamReq.headers.set(
      HttpHeaders.userAgentHeader,
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    );

    if (targetUri.host.contains('youtube.com')) {
      upstreamReq.headers.set('Origin', 'https://music.youtube.com');
      upstreamReq.headers.set('Referer', 'https://music.youtube.com/');
      upstreamReq.headers.set('X-YouTube-Client-Name', '67');
      upstreamReq.headers.set(
        HttpHeaders.acceptLanguageHeader,
        'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
      );
    } else if (targetUri.host.contains('163.com')) {
      upstreamReq.headers.set('Referer', 'https://music.163.com/');
    }

    final range = req.headers.value(HttpHeaders.rangeHeader);
    if (range != null) {
      upstreamReq.headers.set(HttpHeaders.rangeHeader, range);
    }
    final contentType = req.headers.contentType;
    if (contentType != null) {
      upstreamReq.headers.contentType = contentType;
    }

    if (req.method == 'POST' || req.method == 'PUT') {
      await upstreamReq.addStream(req);
    }

    final upstreamResp = await upstreamReq.close();
    req.response.statusCode = upstreamResp.statusCode;

    final passthroughHeaders = [
      HttpHeaders.contentTypeHeader,
      HttpHeaders.contentLengthHeader,
      HttpHeaders.contentRangeHeader,
      HttpHeaders.acceptRangesHeader,
    ];
    for (final h in passthroughHeaders) {
      final v = upstreamResp.headers.value(h);
      if (v != null) req.response.headers.set(h, v);
    }

    if (req.method != 'HEAD') {
      await req.response.addStream(upstreamResp);
    } else {
      await upstreamResp.drain<void>();
    }
    await req.response.close();
  } catch (e) {
    req.response.statusCode = HttpStatus.badGateway;
    req.response.write('Proxy upstream error: $e');
    await req.response.close();
  }
}

void _addCorsHeaders(HttpResponse res) {
  res.headers.set('Access-Control-Allow-Origin', '*');
  res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS, HEAD');
  res.headers.set('Access-Control-Allow-Headers', '*');
  res.headers.set(
    'Access-Control-Expose-Headers',
    'Content-Length, Content-Range, Accept-Ranges, Content-Disposition',
  );
}

String _mimeTypeFor(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.html')) return 'text/html; charset=utf-8';
  if (lower.endsWith('.js') || lower.endsWith('.mjs')) {
    return 'application/javascript; charset=utf-8';
  }
  if (lower.endsWith('.css')) return 'text/css; charset=utf-8';
  if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
  if (lower.endsWith('.wasm')) return 'application/wasm';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.svg')) return 'image/svg+xml';
  if (lower.endsWith('.ttf')) return 'font/ttf';
  if (lower.endsWith('.otf')) return 'font/otf';
  if (lower.endsWith('.frag')) return 'text/plain; charset=utf-8';
  return 'application/octet-stream';
}
