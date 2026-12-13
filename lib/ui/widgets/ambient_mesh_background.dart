import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';
import '../../core/models/track.dart';
import '../../providers/app_providers.dart';
import '../theme/liquid_glass_controller.dart';

/// 4-point Simplex-noise Ambient Mesh Gradient driven by active TrackPalette.
class AmbientMeshBackground extends ConsumerStatefulWidget {
  final TrackPalette? palette;
  final double audioEnergy;
  final bool isNowPlaying;

  const AmbientMeshBackground({
    super.key,
    this.palette,
    this.audioEnergy = 0.0,
    this.isNowPlaying = false,
  });

  @override
  ConsumerState<AmbientMeshBackground> createState() =>
      _AmbientMeshBackgroundState();
}

class _AmbientMeshBackgroundState extends ConsumerState<AmbientMeshBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double _elapsedSeconds = 0.0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      if (!mounted) return;
      setState(() {
        _elapsedSeconds = elapsed.inMilliseconds / 1000.0;
      });
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.watch(liquidGlassControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = controller.isReduceMotion(context, settings);
    final tier = controller.resolveTier(context, settings);

    final shouldAnimate =
        widget.isNowPlaying && !reduceMotion && tier != EffectiveGlassTier.lite;
    if (!shouldAnimate && _ticker.isActive) {
      _ticker.stop();
    } else if (shouldAnimate && !_ticker.isActive) {
      _ticker.start();
    }

    final pal = widget.palette ??
        (isDark ? TrackPalette.defaultDark : TrackPalette.defaultLight);

    // Light mode keeps delicate Frosted Daylight luminance so dark ink stays >= 12:1
    final c1 = isDark
        ? pal.primaryColor
        : Color.lerp(pal.primaryColor, DesignTokens.lightBgTop, 0.72)!;
    final c2 = isDark
        ? pal.secondaryColor
        : Color.lerp(pal.secondaryColor, const Color(0xFFF6E9E0), 0.78)!;
    final c3 = isDark
        ? pal.accentColor
        : Color.lerp(pal.accentColor, const Color(0xFFEBE4F5), 0.76)!;
    final c4 = isDark
        ? pal.darkBaseColor
        : Color.lerp(pal.darkBaseColor, DesignTokens.lightBgBottom, 0.88)!;

    if (!widget.isNowPlaying) {
      // Rich layered radial color mesh behind translucent glass chrome (cached in RepaintBoundary)
      final glow1 = (isDark ? c1 : pal.primaryColor).withValues(alpha: isDark ? 0.34 : 0.24);
      final glow2 = (isDark ? c2 : pal.secondaryColor).withValues(alpha: isDark ? 0.26 : 0.20);
      final glow3 = (isDark ? c3 : pal.accentColor).withValues(alpha: isDark ? 0.22 : 0.18);
      final baseTop = isDark
          ? Color.lerp(DesignTokens.darkBgTop, c1, 0.24)!
          : Color.lerp(DesignTokens.lightBgTop, c1, 0.20)!;
      final baseBottom = isDark
          ? DesignTokens.darkBgBottom
          : DesignTokens.lightBgBottom;

      return RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [baseTop, baseBottom],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.75, -0.65),
                    radius: 0.95,
                    colors: [glow1, Colors.transparent],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.85, -0.35),
                    radius: 0.90,
                    colors: [glow2, Colors.transparent],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.15, 0.88),
                    radius: 0.95,
                    colors: [glow3, Colors.transparent],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: controller.shadersReady,
      builder: (context, ready, _) {
        if (tier != EffectiveGlassTier.lite && controller.meshProgram != null) {
          return RepaintBoundary(
            child: CustomPaint(
              painter: _MeshShaderPainter(
                program: controller.meshProgram!,
                timeSeconds: reduceMotion ? 1.5 : _elapsedSeconds,
                audioEnergy: reduceMotion ? 0.0 : widget.audioEnergy,
                c1: c1,
                c2: c2,
                c3: c3,
                c4: c4,
              ),
              size: Size.infinite,
            ),
          );
        }

        // Fallback renderer (PRD 11.5)
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [c1, c2, c4],
            ),
          ),
        );
      },
    );
  }
}

class _MeshShaderPainter extends CustomPainter {
  final ui.FragmentProgram program;
  final double timeSeconds;
  final double audioEnergy;
  final Color c1;
  final Color c2;
  final Color c3;
  final Color c4;

  _MeshShaderPainter({
    required this.program,
    required this.timeSeconds,
    required this.audioEnergy,
    required this.c1,
    required this.c2,
    required this.c3,
    required this.c4,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader();
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, timeSeconds);
    shader.setFloat(3, audioEnergy);

    void setVec4(int startIdx, Color c) {
      shader.setFloat(startIdx, c.r);
      shader.setFloat(startIdx + 1, c.g);
      shader.setFloat(startIdx + 2, c.b);
      shader.setFloat(startIdx + 3, c.a);
    }

    setVec4(4, c1);
    setVec4(8, c2);
    setVec4(12, c3);
    setVec4(16, c4);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _MeshShaderPainter old) =>
      old.timeSeconds != timeSeconds ||
      old.audioEnergy != audioEnergy ||
      old.c1 != c1 ||
      old.c2 != c2 ||
      old.c3 != c3 ||
      old.c4 != c4;
}
