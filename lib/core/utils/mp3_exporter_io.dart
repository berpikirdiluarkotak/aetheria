import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:glint_audio_pure/glint_audio_pure.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'mp3_id3_helper.dart';

const MethodChannel _audioToolsChannel =
    MethodChannel('com.aetheria.music/audio_tools');

/// Encodes an uncompressed PCM16 WAV buffer into MP3 bytes using pure Dart.
Uint8List encodeWavBytesToMp3(Uint8List wavBytes, {int bitrateKbps = 192}) {
  final wav = readWavPcm16(wavBytes);
  final ch = wav.channels.clamp(1, 2);
  final frames = wav.samples.length ~/ ch;
  if (frames <= 0) {
    throw const FormatException('WAV audio data empty');
  }

  var left = Float64List(frames);
  var right = ch > 1 ? Float64List(frames) : Float64List(0);
  if (ch == 1) {
    for (int i = 0; i < frames; i++) {
      left[i] = wav.samples[i] / 32768.0;
    }
  } else {
    for (int i = 0; i < frames; i++) {
      final base = i * ch;
      left[i] = wav.samples[base] / 32768.0;
      right[i] = wav.samples[base + 1] / 32768.0;
    }
  }

  int sampleRate = wav.sampleRate;
  if (!kMp3SampleRates.contains(sampleRate)) {
    const targetRate = 44100;
    left = _resampleLinear(left, sampleRate, targetRate);
    if (ch > 1) {
      right = _resampleLinear(right, sampleRate, targetRate);
    }
    sampleRate = targetRate;
  }

  final validBitrate = kMp3Bitrates.contains(bitrateKbps) ? bitrateKbps : 192;
  if (ch == 1) {
    return mp3EncodeMono(left, sampleRate: sampleRate, bitrate: validBitrate);
  }
  return mp3EncodeJointStereo(
    left,
    right,
    sampleRate: sampleRate,
    bitrate: validBitrate,
  );
}

Float64List _resampleLinear(Float64List input, int fromRate, int toRate) {
  if (fromRate <= 0 || fromRate == toRate || input.length < 2) return input;
  final outLen = ((input.length * toRate) / fromRate).round().clamp(1, input.length * 4);
  final out = Float64List(outLen);
  final ratio = (input.length - 1) / (outLen - 1).clamp(1, outLen);
  for (int i = 0; i < outLen; i++) {
    final pos = i * ratio;
    final i0 = pos.floor();
    final i1 = (i0 + 1).clamp(0, input.length - 1);
    final frac = pos - i0;
    out[i] = input[i0] * (1.0 - frac) + input[i1] * frac;
  }
  return out;
}

/// Converts a downloaded `.m4a`/`.opus`/`.webm` audio file to a real `.mp3`
/// with ID3v2.3 metadata and optional cover art across Windows, Android, Linux, macOS.
Future<String> convertAudioFileToMp3({
  required String sourcePath,
  required String destMp3Path,
  String? title,
  String? artist,
  String? album,
  Uint8List? coverBytes,
  int bitrateKbps = 192,
}) async {
  final destFile = File(destMp3Path);
  await destFile.parent.create(recursive: true);

  // 1. Desktop fast path: system ffmpeg if available
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
      final res = await Process.run('ffmpeg', [
        '-y',
        '-i',
        sourcePath,
        '-vn',
        '-codec:a',
        'libmp3lame',
        '-b:a',
        '${bitrateKbps}k',
        '-id3v2_version',
        '3',
        destMp3Path,
      ]);
      if (res.exitCode == 0 &&
          await destFile.exists() &&
          await destFile.length() >= 2048) {
        final raw = await destFile.readAsBytes();
        final tagged = prependId3v2TagIfNeeded(
          raw,
          title: title,
          artist: artist,
          album: album,
          coverJpegBytes: coverBytes,
        );
        if (!identical(tagged, raw)) {
          await destFile.writeAsBytes(tagged, flush: true);
        }
        return destMp3Path;
      }
    } catch (_) {}
  }

  // 2. Windows fallback: native WinRT MediaTranscoder (no external binaries required)
  if (Platform.isWindows) {
    final tmpDir = await Directory.systemTemp.createTemp('aetheria_winmp3_');
    final scriptPath = p.join(tmpDir.path, 'transcode.ps1');
    try {
      await destFile.writeAsBytes(const [], flush: true);
      await File(scriptPath).writeAsString(r'''
param([string]$InPath, [string]$OutPath)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]
$null = [Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media.MediaProperties, ContentType=WindowsRuntime]
$null = [Windows.Media.Transcoding.MediaTranscoder, Windows.Media.Transcoding, ContentType=WindowsRuntime]
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function AwaitOp($op, $t) { $asTaskGeneric.MakeGenericMethod($t).Invoke($null, @($op)).GetAwaiter().GetResult() }
$inFile = AwaitOp ([Windows.Storage.StorageFile]::GetFileFromPathAsync($InPath)) ([Windows.Storage.StorageFile])
$outFile = AwaitOp ([Windows.Storage.StorageFile]::GetFileFromPathAsync($OutPath)) ([Windows.Storage.StorageFile])
$profile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp3([Windows.Media.MediaProperties.AudioEncodingQuality]::High)
$transcoder = [Windows.Media.Transcoding.MediaTranscoder]::new()
$prep = AwaitOp ($transcoder.PrepareFileTranscodeAsync($inFile, $outFile, $profile)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
if (-not $prep.CanTranscode) { throw "Cannot transcode: $($prep.FailureReason)" }
$op = $prep.TranscodeAsync()
while ($op.Status -eq 'Started') { Start-Sleep -Milliseconds 60 }
if ($op.Status -ne 'Completed') { throw "Transcode failed: $($op.ErrorCode)" }
''');
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptPath,
        sourcePath,
        destMp3Path,
      ]);
      if (res.exitCode == 0 &&
          await destFile.exists() &&
          await destFile.length() >= 2048) {
        final raw = await destFile.readAsBytes();
        final tagged = prependId3v2TagIfNeeded(
          raw,
          title: title,
          artist: artist,
          album: album,
          coverJpegBytes: coverBytes,
        );
        await destFile.writeAsBytes(tagged, flush: true);
        return destMp3Path;
      }
    } catch (_) {
    } finally {
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  // 3. Android / macOS fallback: OS PCM16 WAV decode + pure-Dart glint MP3 encoder
  final wavTmpDir = await Directory.systemTemp.createTemp('aetheria_wav_');
  final wavPath = p.join(wavTmpDir.path, 'pcm16.wav');
  try {
    bool wavReady = false;
    if (Platform.isAndroid) {
      final ok = await _audioToolsChannel.invokeMethod<bool>('decodeToWav', {
        'inputPath': sourcePath,
        'outputWavPath': wavPath,
      });
      wavReady = ok == true && await File(wavPath).exists();
    } else if (Platform.isMacOS) {
      final res = await Process.run('/usr/bin/afconvert', [
        '-f',
        'WAVE',
        '-d',
        'LEI16@44100',
        sourcePath,
        wavPath,
      ]);
      wavReady = res.exitCode == 0 && await File(wavPath).exists();
    }

    if (wavReady) {
      final wavBytes = await File(wavPath).readAsBytes();
      final rawMp3 = await Isolate.run(
        () => encodeWavBytesToMp3(wavBytes, bitrateKbps: bitrateKbps),
      );
      final tagged = prependId3v2TagIfNeeded(
        rawMp3,
        title: title,
        artist: artist,
        album: album,
        coverJpegBytes: coverBytes,
      );
      await destFile.writeAsBytes(tagged, flush: true);
      return destMp3Path;
    }
  } finally {
    try {
      await wavTmpDir.delete(recursive: true);
    } catch (_) {}
  }

  throw StateError(
    'Konverter MP3 tidak tersedia untuk format sumber ini di perangkat.',
  );
}

/// Copies a generated `.mp3` into the user's Downloads folder (`Aetheria MP3`)
/// with a human-readable `<Artist> - <Title>.mp3` filename.
Future<String> exportMp3ToUserDownloads({
  required String mp3FilePath,
  required String artist,
  required String title,
  required String fallbackId,
  String? customDownloadDir,
}) async {
  final fileName = sanitizeMp3FileName(artist, title, fallbackId);
  final candidates = <Directory>[];

  if (customDownloadDir != null && customDownloadDir.isNotEmpty) {
    candidates.add(Directory(p.join(customDownloadDir, 'MP3')));
  }
  if (Platform.isAndroid) {
    candidates.add(Directory('/storage/emulated/0/Download/Aetheria'));
    try {
      final extDirs =
          await getExternalStorageDirectories(type: StorageDirectory.downloads);
      if (extDirs != null) {
        for (final d in extDirs) {
          candidates.add(Directory(p.join(d.path, 'Aetheria')));
        }
      }
    } catch (_) {}
  } else {
    try {
      final dl = await getDownloadsDirectory();
      if (dl != null) {
        candidates.add(Directory(p.join(dl.path, 'Aetheria MP3')));
      }
    } catch (_) {}
  }

  final docs = await getApplicationDocumentsDirectory();
  candidates.add(Directory(p.join(docs.path, 'Aetheria MP3')));

  final src = File(mp3FilePath);
  for (final dir in candidates) {
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final outPath = p.join(dir.path, fileName);
      await src.copy(outPath);
      return outPath;
    } catch (_) {
      continue;
    }
  }
  return mp3FilePath;
}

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
}) async =>
        throw UnsupportedError('Web MP3 exporter called on IO platform');
