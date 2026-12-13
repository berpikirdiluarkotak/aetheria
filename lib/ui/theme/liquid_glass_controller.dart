import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/models/user_settings.dart';
import '../../core/utils/platform_capabilities.dart';

enum EffectiveGlassTier { ultra, balanced, lite }

/// Manages compiled Impeller fragment shaders, pointer/gyroscope specular light,
/// and GPU/Accessibility performance tiering (PRD 2.5 & 11.5).
class LiquidGlassController {
  ui.FragmentProgram? meshProgram;
  ui.FragmentProgram? glassProgram;
  bool shadersAvailable = false;

  /// Normalized light source (0..1, 0..1) driven by cursor or mobile tilt.
  final ValueNotifier<Offset> lightPosition = ValueNotifier(const Offset(0.22, 0.18));
  final ValueNotifier<bool> shadersReady = ValueNotifier(false);

  StreamSubscription<AccelerometerEvent>? _accelSub;
  int _lastLightUpdateMs = 0;

  Future<void> initialize() async {
    try {
      meshProgram = await ui.FragmentProgram.fromAsset('shaders/liquid_mesh.frag');
      glassProgram = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
      shadersAvailable = true;
      shadersReady.value = true;
    } catch (e) {
      // PRD 11.5: Graceful fallback renderer on legacy GPUs if shader compile fails
      debugPrint('LiquidGlass shader fallback active: $e');
      shadersAvailable = false;
    }

    if (PlatformCapabilities.supportsGyroscope) {
      try {
        _accelSub = accelerometerEventStream(
          samplingPeriod: const Duration(milliseconds: 50),
        ).listen((event) {
          // Subtle physical tilt specular highlight response
          final nx = (0.5 - (event.x / 16.0)).clamp(0.08, 0.92);
          final ny = (0.3 + (event.y / 18.0)).clamp(0.08, 0.92);
          final prev = lightPosition.value;
          lightPosition.value = Offset(
            prev.dx * 0.8 + nx * 0.2,
            prev.dy * 0.8 + ny * 0.2,
          );
        });
      } catch (_) {}
    }
  }

  void updatePointerLight(Offset globalPos, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastLightUpdateMs < 32) return;
    final next = Offset(
      (globalPos.dx / viewportSize.width).clamp(0.05, 0.95),
      (globalPos.dy / viewportSize.height).clamp(0.05, 0.95),
    );
    if ((next - lightPosition.value).distanceSquared < 0.0006) return;
    _lastLightUpdateMs = now;
    lightPosition.value = next;
  }

  EffectiveGlassTier resolveTier(BuildContext context, UserSettings settings) {
    final mq = MediaQuery.maybeOf(context);
    final highContrast = mq?.highContrast ?? false;
    if (settings.reduceTransparency || highContrast) {
      return EffectiveGlassTier.lite;
    }
    switch (settings.performanceTier) {
      case PerformanceTierPreference.lite:
        return EffectiveGlassTier.lite;
      case PerformanceTierPreference.balanced:
        return EffectiveGlassTier.balanced;
      case PerformanceTierPreference.ultra:
        return shadersAvailable
            ? EffectiveGlassTier.ultra
            : EffectiveGlassTier.balanced;
      case PerformanceTierPreference.auto:
        if (!shadersAvailable) return EffectiveGlassTier.balanced;
        // Desktop ANGLE/Skia & Web scroll at 60/120fps without per-frame fragment shaders
        if (kIsWeb ||
            PlatformCapabilities.isWindows ||
            PlatformCapabilities.isLinux) {
          return EffectiveGlassTier.balanced;
        }
        return EffectiveGlassTier.ultra;
    }
  }

  bool isReduceMotion(BuildContext context, UserSettings settings) {
    final mq = MediaQuery.maybeOf(context);
    return settings.reduceMotion || (mq?.disableAnimations ?? false);
  }

  void dispose() {
    _accelSub?.cancel();
    lightPosition.dispose();
    shadersReady.dispose();
  }
}

final liquidGlassControllerProvider = Provider<LiquidGlassController>((ref) {
  throw UnimplementedError('liquidGlassControllerProvider must be overridden');
});
