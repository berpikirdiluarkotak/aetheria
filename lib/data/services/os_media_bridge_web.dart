import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;

class SmtcBridgeHandle {
  void updateMetadata({
    required String title,
    required String artist,
    required String album,
    String? thumbnailUrl,
  }) {}

  void updatePlayback({
    required bool isPlaying,
    required bool isPaused,
    required int positionMs,
    required int durationMs,
  }) {}

  Future<void> dispose() async {}
}

Future<void> applyNativeMpvProperty(
  Player player,
  String key,
  String value,
) async {}

void initLinuxMprisIfNeeded() {}

Future<SmtcBridgeHandle?> createWindowsSmtc({
  required VoidCallback onPlay,
  required VoidCallback onPause,
  required VoidCallback onNext,
  required VoidCallback onPrev,
  required VoidCallback onStop,
}) async =>
    null;
