import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants/app_constants.dart';

bool localFileExistsSync(String? path) {
  if (path == null || path.isEmpty) return false;
  return File(path).existsSync();
}

String localFileUriString(String path) => Uri.file(path).toString();

Future<String?> resolveOfflinePlaybackUri(String? localAudioPath) async {
  if (!localFileExistsSync(localAudioPath)) return null;
  return Uri.file(localAudioPath!).toString();
}

Future<String?> seedWebOfflineAsset({
  required String trackId,
  required Uint8List bytes,
  required String mimeType,
}) async =>
    null;

Future<String?> preloadWebPlaybackBlobUrl({
  required Dio dio,
  required String url,
  required String trackId,
  CancelToken? cancelToken,
}) async =>
    null;

Future<({String audioPath, int fileSize})> downloadWebTrackOffline({
  required Dio dio,
  required String url,
  required String trackId,
  required String fileName,
  required String mimeType,
  required CancelToken cancelToken,
  required void Function(int downloaded, int total) onProgress,
  bool triggerBrowserSave = true,
}) async =>
    throw UnsupportedError('Web offline helper called on IO platform');

Future<Uint8List?> readLocalFileBytes(String? path) async {
  if (path == null || path.isEmpty) return null;
  final f = File(path);
  if (!await f.exists()) return null;
  return f.readAsBytes();
}

ImageProvider? localFileImageProvider(String? path) {
  if (!localFileExistsSync(path)) return null;
  return FileImage(File(path!));
}

Future<void> deleteLocalFileIfExists(String? path) async {
  if (path == null || path.isEmpty) return;
  try {
    final f = File(path);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

Future<({String path, int size})?> saveBytesToAppSupport({
  required String subDir,
  required String fileName,
  required Uint8List bytes,
  String? overrideBaseDir,
}) async {
  final baseDir = overrideBaseDir != null
      ? Directory(overrideBaseDir)
      : await getApplicationSupportDirectory();
  final dir = Directory(p.join(baseDir.path, subDir));
  if (!await dir.exists()) await dir.create(recursive: true);
  final outPath = p.join(dir.path, fileName);
  final f = File(outPath);
  await f.writeAsBytes(bytes);
  return (path: outPath, size: bytes.length);
}

Future<({String path, int size})?> downloadStreamToCache({
  required Dio dio,
  required String url,
  required String subDir,
  required String fileName,
  Map<String, String> httpHeaders = const {},
}) async {
  final baseDir = await getApplicationSupportDirectory();
  final dir = Directory(p.join(baseDir.path, subDir));
  if (!await dir.exists()) await dir.create(recursive: true);
  final outPath = p.join(dir.path, fileName);
  final tmpPath = '$outPath.part';
  try {
    await dio.download(
      url,
      tmpPath,
      options: httpHeaders.isEmpty ? null : Options(headers: httpHeaders),
    );
    final file = File(tmpPath);
    if (await file.exists()) {
      final size = await file.length();
      if (size >= 4096) {
        await file.rename(outPath);
        return (path: outPath, size: size);
      }
      await file.delete();
    }
  } catch (_) {
    await deleteLocalFileIfExists(tmpPath);
  }
  return null;
}

Future<String> resolveTrackDownloadDir({
  required String? customDownloadDir,
  required String trackId,
}) async {
  Directory baseDir;
  if (customDownloadDir != null && customDownloadDir.isNotEmpty) {
    final custom = Directory(customDownloadDir);
    if (await custom.exists()) {
      baseDir = custom;
    } else {
      final support = await getApplicationSupportDirectory();
      baseDir = Directory(p.join(support.path, 'offline_library'));
    }
  } else {
    final support = await getApplicationSupportDirectory();
    baseDir = Directory(p.join(support.path, 'offline_library'));
  }
  final trackDir = Directory(p.join(baseDir.path, 'tracks', trackId));
  if (!await trackDir.exists()) {
    await trackDir.create(recursive: true);
  }
  return trackDir.path;
}

Future<bool> hasSufficientFreeSpace(String? customDownloadDir) async {
  try {
    final support = await getApplicationSupportDirectory();
    final rootPath = (customDownloadDir != null && customDownloadDir.isNotEmpty)
        ? customDownloadDir
        : support.path;
    if (Platform.isLinux || Platform.isMacOS) {
      final res = await Process.run('df', ['-k', rootPath]);
      if (res.exitCode == 0) {
        final lines = res.stdout.toString().trim().split('\n');
        if (lines.length >= 2) {
          final cols = lines[1].trim().split(RegExp(r'\s+'));
          if (cols.length >= 4) {
            final availKb = int.tryParse(cols[3]) ?? 0;
            return availKb * 1024 >= AppConstants.minFreeStorageBytes;
          }
        }
      }
    } else if (Platform.isWindows) {
      final drive = rootPath.substring(0, 2);
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "(Get-PSDrive -Name '${drive[0]}').Free",
      ]);
      if (res.exitCode == 0) {
        final freeBytes = int.tryParse(res.stdout.toString().trim()) ?? 0;
        if (freeBytes > 0) {
          return freeBytes >= AppConstants.minFreeStorageBytes;
        }
      }
    }
  } catch (_) {}
  return true;
}

Future<({String audioPath, int fileSize})> downloadFileWithRangeResume({
  required Dio dio,
  required String url,
  required String audioPath,
  required CancelToken cancelToken,
  required int initialTotalBytes,
  required void Function(int downloaded, int total) onProgress,
  Map<String, String> httpHeaders = const {},
}) async {
  const chunkSize = 512 * 1024;
  final partPath = '$audioPath.part';
  final partFile = File(partPath);
  int existingBytes = await partFile.exists() ? await partFile.length() : 0;

  int totalBytes = initialTotalBytes;
  if (totalBytes <= 0) {
    final probeResp = await dio.get<ResponseBody>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: {
          ...httpHeaders,
          'Range': 'bytes=$existingBytes-${existingBytes + chunkSize - 1}',
        },
        validateStatus: (s) => s != null && (s == 200 || s == 206),
      ),
    );
    final cr = probeResp.headers.value('content-range') ?? '';
    final match = RegExp(r'/(\d+)$').firstMatch(cr);
    if (match != null) {
      totalBytes = int.tryParse(match.group(1) ?? '') ?? 0;
    }
    if (probeResp.statusCode == 200) {
      if (existingBytes > 0 && await partFile.exists()) {
        await partFile.delete();
        existingBytes = 0;
      }
      final cl = int.tryParse(probeResp.headers.value('content-length') ?? '') ?? 0;
      if (totalBytes <= 0) totalBytes = cl;
      final sink = partFile.openWrite(mode: FileMode.write);
      int downloaded = 0;
      await for (final chunk in probeResp.data!.stream) {
        if (cancelToken.isCancelled) {
          await sink.close();
          return (audioPath: audioPath, fileSize: 0);
        }
        sink.add(chunk);
        downloaded += chunk.length;
        onProgress(downloaded, totalBytes);
      }
      await sink.flush();
      await sink.close();
      final target = File(audioPath);
      if (await target.exists()) await target.delete();
      await partFile.rename(audioPath);
      return (audioPath: audioPath, fileSize: await target.length());
    }

    final sink = partFile.openWrite(
      mode: existingBytes > 0 ? FileMode.append : FileMode.write,
    );
    await for (final chunk in probeResp.data!.stream) {
      if (cancelToken.isCancelled) {
        await sink.close();
        return (audioPath: audioPath, fileSize: 0);
      }
      sink.add(chunk);
      existingBytes += chunk.length;
      onProgress(existingBytes, totalBytes);
    }
    await sink.flush();
    await sink.close();
  }

  // Stream remaining bytes via bounded 512 KB range chunks so c=ANDROID CDNs never 403.
  int downloaded = existingBytes;
  int lastReportedAt = 0;
  final sink = partFile.openWrite(
    mode: existingBytes > 0 ? FileMode.append : FileMode.write,
  );
  try {
    while (totalBytes <= 0 || downloaded < totalBytes) {
      if (cancelToken.isCancelled) {
        await sink.close();
        return (audioPath: audioPath, fileSize: 0);
      }
      final rangeEnd = totalBytes > 0
          ? math.min(downloaded + chunkSize - 1, totalBytes - 1)
          : downloaded + chunkSize - 1;
      final resp = await dio.get<ResponseBody>(
        url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            ...httpHeaders,
            'Range': 'bytes=$downloaded-$rangeEnd',
          },
          validateStatus: (s) => s != null && (s == 200 || s == 206),
        ),
      );
      if (totalBytes <= 0) {
        final cr = resp.headers.value('content-range') ?? '';
        final match = RegExp(r'/(\d+)$').firstMatch(cr);
        if (match != null) totalBytes = int.tryParse(match.group(1) ?? '') ?? 0;
      }
      int chunkBytesRead = 0;
      await for (final chunk in resp.data!.stream) {
        if (cancelToken.isCancelled) {
          await sink.close();
          return (audioPath: audioPath, fileSize: 0);
        }
        sink.add(chunk);
        downloaded += chunk.length;
        chunkBytesRead += chunk.length;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastReportedAt > 250) {
          lastReportedAt = now;
          onProgress(downloaded, totalBytes);
        }
      }
      if (chunkBytesRead == 0) break;
    }
  } finally {
    await sink.flush();
    await sink.close();
  }

  final target = File(audioPath);
  if (await target.exists()) await target.delete();
  await partFile.rename(audioPath);
  final finalSize = await target.length();
  onProgress(finalSize, finalSize);
  return (audioPath: audioPath, fileSize: finalSize);
}
