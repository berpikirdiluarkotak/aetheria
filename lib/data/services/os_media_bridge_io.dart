import 'dart:async';

import 'package:audio_service_mpris/audio_service_mpris.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:smtc_windows/smtc_windows.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/platform_capabilities.dart';

class SmtcBridgeHandle {
  final SMTCWindows _smtc;
  final StreamSubscription<PressedButton> _sub;

  SmtcBridgeHandle._(this._smtc, this._sub);

  void updateMetadata({
    required String title,
    required String artist,
    required String album,
    String? thumbnailUrl,
  }) {
    try {
      _smtc.updateMetadata(MusicMetadata(
        title: title,
        artist: artist,
        album: album,
        thumbnail: (thumbnailUrl != null && thumbnailUrl.isNotEmpty)
            ? thumbnailUrl
            : null,
      ));
    } catch (_) {}
  }

  void updatePlayback({
    required bool isPlaying,
    required bool isPaused,
    required int positionMs,
    required int durationMs,
  }) {
    try {
      final status = isPlaying
          ? PlaybackStatus.playing
          : (isPaused ? PlaybackStatus.paused : PlaybackStatus.stopped);
      _smtc.setPlaybackStatus(status);
      _smtc.updateTimeline(PlaybackTimeline(
        positionMs: positionMs,
        startTimeMs: 0,
        endTimeMs: durationMs,
      ));
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _sub.cancel();
  }
}

Future<void> applyNativeMpvProperty(
  Player player,
  String key,
  String value,
) async {
  if (!kIsWeb && player.platform is NativePlayer) {
    final native = player.platform as NativePlayer;
    await native.setProperty(key, value);
  }
}

void initLinuxMprisIfNeeded() {
  if (!PlatformCapabilities.isLinux) return;
  try {
    AudioServiceMpris.init(
      dBusName: 'AetheriaMusic',
      identity: AppConstants.appName,
      desktopEntry: 'com.aetheria.music.aetheria',
      canControl: true,
      canPlay: true,
      canPause: true,
      canGoNext: true,
      canGoPrevious: true,
    );
  } catch (_) {}
}

Future<SmtcBridgeHandle?> createWindowsSmtc({
  required VoidCallback onPlay,
  required VoidCallback onPause,
  required VoidCallback onNext,
  required VoidCallback onPrev,
  required VoidCallback onStop,
}) async {
  if (!PlatformCapabilities.isWindows) return null;
  try {
    await SMTCWindows.initialize();
    final smtc = SMTCWindows(
      config: const SMTCConfig(
        playEnabled: true,
        pauseEnabled: true,
        nextEnabled: true,
        prevEnabled: true,
        stopEnabled: true,
        fastForwardEnabled: false,
        rewindEnabled: false,
      ),
    );
    final sub = smtc.buttonPressStream.listen((button) {
      switch (button) {
        case PressedButton.play:
          onPlay();
        case PressedButton.pause:
          onPause();
        case PressedButton.next:
          onNext();
        case PressedButton.previous:
          onPrev();
        case PressedButton.stop:
          onStop();
        default:
          break;
      }
    });
    return SmtcBridgeHandle._(smtc, sub);
  } catch (_) {
    return null;
  }
}
