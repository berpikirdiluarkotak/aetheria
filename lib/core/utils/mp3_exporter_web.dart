import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:glint_audio_pure/glint_audio_pure.dart';
import 'package:web/web.dart' as web;

import 'local_file_helper.dart';
import 'mp3_id3_helper.dart';

Future<String> convertAudioFileToMp3({
  required String sourcePath,
  required String destMp3Path,
  String? title,
  String? artist,
  String? album,
  Uint8List? coverBytes,
  int bitrateKbps = 192,
}) async =>
    destMp3Path;

Future<String> exportMp3ToUserDownloads({
  required String mp3FilePath,
  required String artist,
  required String title,
  required String fallbackId,
  String? customDownloadDir,
}) async =>
    sanitizeMp3FileName(artist, title, fallbackId);

Future<({String audioPath, int fileSize, String exportedPath})>
    downloadAndExportWebMp3({
  required Dio dio,
  required String url,
  required String trackId,
  required String title,
  required String artist,
  String? album,
  Uint8List? existingAudioBytes,
  Uint8List? coverBytes,
  required CancelToken cancelToken,
  required void Function(int downloaded, int total) onProgress,
  int bitrateKbps = 192,
}) async {
  Uint8List srcBytes;
  if (existingAudioBytes != null && existingAudioBytes.isNotEmpty) {
    srcBytes = existingAudioBytes;
  } else {
    final resp = await dio.get<List<int>>(
      url,
      cancelToken: cancelToken,
      onReceiveProgress: (rec, tot) {
        onProgress((rec * 0.7).round(), tot);
      },
      options: Options(responseType: ResponseType.bytes),
    );
    final raw = resp.data;
    if (raw == null || raw.isEmpty) {
      throw StateError('Data audio kosong dari server');
    }
    srcBytes = Uint8List.fromList(raw);
  }

  final ctx = web.AudioContext();
  try {
    final tightCopy = (srcBytes.offsetInBytes == 0 &&
            srcBytes.lengthInBytes == srcBytes.buffer.lengthInBytes)
        ? srcBytes
        : Uint8List.fromList(srcBytes);
    final decoded = await ctx.decodeAudioData(tightCopy.buffer.toJS).toDart;
    final sampleRate = decoded.sampleRate.round();
    final ch = decoded.numberOfChannels;
    var left = _toFloat64(decoded.getChannelData(0).toDart);
    var right = ch > 1 ? _toFloat64(decoded.getChannelData(1).toDart) : Float64List(0);

    int targetRate = sampleRate;
    if (!kMp3SampleRates.contains(targetRate)) {
      targetRate = 44100;
      left = _resample(left, sampleRate, targetRate);
      if (ch > 1) right = _resample(right, sampleRate, targetRate);
    }

    final validBitrate = kMp3Bitrates.contains(bitrateKbps) ? bitrateKbps : 192;
    final rawMp3 = ch > 1
        ? mp3EncodeJointStereo(
            left,
            right,
            sampleRate: targetRate,
            bitrate: validBitrate,
          )
        : mp3EncodeMono(
            left,
            sampleRate: targetRate,
            bitrate: validBitrate,
          );
    final mp3Bytes = prependId3v2TagIfNeeded(
      rawMp3,
      title: title,
      artist: artist,
      album: album,
      coverJpegBytes: coverBytes,
    );

    final fileName = sanitizeMp3FileName(artist, title, trackId);
    final audioPath = await seedWebOfflineAsset(
      trackId: trackId,
      bytes: mp3Bytes,
      mimeType: 'audio/mpeg',
    );

    final blob = web.Blob(
      <JSUint8Array>[mp3Bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'audio/mpeg'),
    );
    final dlUrl = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = dlUrl
      ..download = fileName
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    Future<void>.delayed(const Duration(seconds: 5), () {
      try {
        web.URL.revokeObjectURL(dlUrl);
      } catch (_) {}
    });

    onProgress(mp3Bytes.length, mp3Bytes.length);
    return (
      audioPath: audioPath ?? 'idb://aetheria-cache/$trackId',
      fileSize: mp3Bytes.length,
      exportedPath: fileName,
    );
  } finally {
    try {
      await ctx.close().toDart;
    } catch (_) {}
  }
}

Float64List _toFloat64(Float32List src) {
  final out = Float64List(src.length);
  for (int i = 0; i < src.length; i++) {
    out[i] = src[i].toDouble();
  }
  return out;
}

Float64List _resample(Float64List input, int fromRate, int toRate) {
  if (fromRate <= 0 || fromRate == toRate || input.length < 2) return input;
  final outLen = ((input.length * toRate) / fromRate).round().clamp(1, input.length * 4);
  final out = Float64List(outLen);
  final ratio = (input.length - 1) / math.max(1, outLen - 1);
  for (int i = 0; i < outLen; i++) {
    final pos = i * ratio;
    final i0 = pos.floor();
    final i1 = math.min(i0 + 1, input.length - 1);
    final frac = pos - i0;
    out[i] = input[i0] * (1.0 - frac) + input[i1] * frac;
  }
  return out;
}
