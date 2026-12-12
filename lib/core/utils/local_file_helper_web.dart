import 'dart:collection';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

const String _webAudioPrefix = 'webaudio://';
const String _webCacheName = 'aetheria-offline-v1';
const int _maxPlaybackBlobCache = 10;

final Map<String, ({Uint8List bytes, String mimeType})> _webMemoryAudio = {};
final Map<String, String> _webObjectUrls = {};
final LinkedHashMap<String, String> _webPlaybackBlobUrls = LinkedHashMap();

bool localFileExistsSync(String? path) {
  if (path == null || path.isEmpty) return false;
  if (path.startsWith(_webAudioPrefix)) {
    final id = path.substring(_webAudioPrefix.length);
    return _webMemoryAudio.containsKey(id);
  }
  return false;
}

String localFileUriString(String path) => path;

Future<String?> resolveOfflinePlaybackUri(String? localAudioPath) async {
  if (localAudioPath == null || !localAudioPath.startsWith(_webAudioPrefix)) {
    return null;
  }
  final trackId = localAudioPath.substring(_webAudioPrefix.length);
  final existingUrl = _webObjectUrls[trackId];
  if (existingUrl != null) return existingUrl;

  var entry = _webMemoryAudio[trackId];
  if (entry == null) {
    try {
      final cache = await web.window.caches.open(_webCacheName).toDart;
      final matched = await cache.match('/offline-audio/$trackId'.toJS).toDart;
      if (matched != null) {
        final blob = await matched.blob().toDart;
        final ab = await blob.arrayBuffer().toDart;
        final u8 = ab.toDart.asUint8List();
        final mime = blob.type.isNotEmpty ? blob.type : 'audio/webm';
        entry = (bytes: u8, mimeType: mime);
        _webMemoryAudio[trackId] = entry;
      }
    } catch (_) {}
  }
  if (entry == null) return null;

  final blob = web.Blob(
    <JSUint8Array>[entry.bytes.toJS].toJS,
    web.BlobPropertyBag(type: entry.mimeType),
  );
  final objUrl = web.URL.createObjectURL(blob);
  _webObjectUrls[trackId] = objUrl;
  return objUrl;
}

Future<String?> seedWebOfflineAsset({
  required String trackId,
  required Uint8List bytes,
  required String mimeType,
}) async {
  _webMemoryAudio[trackId] = (bytes: bytes, mimeType: mimeType);
  final prevUrl = _webObjectUrls.remove(trackId);
  if (prevUrl != null) {
    try {
      web.URL.revokeObjectURL(prevUrl);
    } catch (_) {}
  }
  try {
    final blob = web.Blob(
      <JSUint8Array>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final cache = await web.window.caches.open(_webCacheName).toDart;
    final cachedResp = web.Response(
      blob,
      web.ResponseInit(
        status: 200,
        headers: {'Content-Type': mimeType}.jsify()! as web.HeadersInit,
      ),
    );
    await cache.put('/offline-audio/$trackId'.toJS, cachedResp).toDart;
  } catch (_) {}
  return '$_webAudioPrefix$trackId';
}

/// Preloads audio bytes into an in-memory browser Blob URL so HTML5 playback never
/// pauses or re-buffers on mid-track HTTP range boundaries.
Future<String?> preloadWebPlaybackBlobUrl({
  required Dio dio,
  required String url,
  required String trackId,
  CancelToken? cancelToken,
}) async {
  final cached = _webPlaybackBlobUrls.remove(trackId);
  if (cached != null) {
    _webPlaybackBlobUrls[trackId] = cached;
    return cached;
  }

  final resp = await dio.get<List<int>>(
    url,
    cancelToken: cancelToken,
    options: Options(responseType: ResponseType.bytes),
  );
  final rawList = resp.data;
  if (rawList == null || rawList.isEmpty) return null;

  final bytes = Uint8List.fromList(rawList);
  final mime = resp.headers.value('content-type')?.split(';').first.trim() ??
      'video/mp4';
  final blob = web.Blob(
    <JSUint8Array>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mime),
  );
  final blobUrl = web.URL.createObjectURL(blob);
  _webPlaybackBlobUrls[trackId] = blobUrl;
  while (_webPlaybackBlobUrls.length > _maxPlaybackBlobCache) {
    final oldestKey = _webPlaybackBlobUrls.keys.first;
    final oldUrl = _webPlaybackBlobUrls.remove(oldestKey);
    if (oldUrl != null) {
      try {
        web.URL.revokeObjectURL(oldUrl);
      } catch (_) {}
    }
  }
  return blobUrl;
}

Future<Uint8List?> readLocalFileBytes(String? path) async {
  if (path != null && path.startsWith(_webAudioPrefix)) {
    final trackId = path.substring(_webAudioPrefix.length);
    return _webMemoryAudio[trackId]?.bytes;
  }
  return null;
}

ImageProvider? localFileImageProvider(String? path) => null;

Future<void> deleteLocalFileIfExists(String? path) async {
  if (path == null || !path.startsWith(_webAudioPrefix)) return;
  final trackId = path.substring(_webAudioPrefix.length);
  _webMemoryAudio.remove(trackId);
  final url = _webObjectUrls.remove(trackId);
  if (url != null) {
    try {
      web.URL.revokeObjectURL(url);
    } catch (_) {}
  }
  try {
    final cache = await web.window.caches.open(_webCacheName).toDart;
    await cache.delete('/offline-audio/$trackId'.toJS).toDart;
  } catch (_) {}
}

Future<({String path, int size})?> saveBytesToAppSupport({
  required String subDir,
  required String fileName,
  required Uint8List bytes,
  String? overrideBaseDir,
}) async =>
    null;

Future<({String path, int size})?> downloadStreamToCache({
  required Dio dio,
  required String url,
  required String subDir,
  required String fileName,
  Map<String, String> httpHeaders = const {},
}) async =>
    null;

Future<String> resolveTrackDownloadDir({
  required String? customDownloadDir,
  required String trackId,
}) async =>
    '';

Future<bool> hasSufficientFreeSpace(String? customDownloadDir) async => true;

Future<({String audioPath, int fileSize})> downloadFileWithRangeResume({
  required Dio dio,
  required String url,
  required String audioPath,
  required CancelToken cancelToken,
  required int initialTotalBytes,
  required void Function(int downloaded, int total) onProgress,
  Map<String, String> httpHeaders = const {},
}) async =>
    throw UnsupportedError('Use downloadWebTrackOffline on Web');

Future<({String audioPath, int fileSize})> downloadWebTrackOffline({
  required Dio dio,
  required String url,
  required String trackId,
  required String fileName,
  required String mimeType,
  required CancelToken cancelToken,
  required void Function(int downloaded, int total) onProgress,
  bool triggerBrowserSave = true,
}) async {
  final resp = await dio.get<List<int>>(
    url,
    cancelToken: cancelToken,
    onReceiveProgress: onProgress,
    options: Options(responseType: ResponseType.bytes),
  );
  final rawList = resp.data;
  if (rawList == null || rawList.isEmpty) {
    throw StateError('Data audio kosong dari server');
  }
  final bytes = Uint8List.fromList(rawList);
  final actualMime =
      resp.headers.value('content-type')?.split(';').first.trim() ?? mimeType;
  final resolvedFileName = actualMime == 'video/mp4'
      ? fileName.replaceFirst(RegExp(r'\.(webm|m4a)$'), '.mp4')
      : (actualMime == 'audio/mp4'
          ? fileName.replaceFirst(RegExp(r'\.webm$'), '.m4a')
          : fileName);

  _webMemoryAudio[trackId] = (bytes: bytes, mimeType: actualMime);
  final prevUrl = _webObjectUrls.remove(trackId);
  if (prevUrl != null) {
    try {
      web.URL.revokeObjectURL(prevUrl);
    } catch (_) {}
  }

  final blob = web.Blob(
    <JSUint8Array>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: actualMime),
  );

  // Store in Browser CacheStorage so offline playback persists across reloads
  try {
    final cache = await web.window.caches.open(_webCacheName).toDart;
    final cachedResp = web.Response(
      blob,
      web.ResponseInit(
        status: 200,
        headers: {'Content-Type': actualMime}.jsify()! as web.HeadersInit,
      ),
    );
    await cache.put('/offline-audio/$trackId'.toJS, cachedResp).toDart;
  } catch (_) {}

  // Trigger real browser file download to user's Downloads folder
  if (triggerBrowserSave) {
    final dlUrl = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = dlUrl
      ..download = resolvedFileName
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    Future<void>.delayed(const Duration(seconds: 5), () {
      try {
        web.URL.revokeObjectURL(dlUrl);
      } catch (_) {}
    });
  }

  onProgress(bytes.length, bytes.length);
  return (audioPath: '$_webAudioPrefix$trackId', fileSize: bytes.length);
}
