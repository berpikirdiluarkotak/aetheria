import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';
import '../../providers/app_providers.dart';
import '../theme/liquid_glass_controller.dart';

/// Optical Liquid Glass surface combining BackdropFilter blur, continuous squircle geometry,
/// dynamic specular rim lighting (cursor/gyroscope reactive), and fallback performance tiers.
class LiquidGlassSurface extends ConsumerWidget {
  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final Color? tintOverride;
  final bool isElevated;
  final bool enableBlur;
  final VoidCallback? onTap;

  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = DesignTokens.radiusGlassPill,
    this.blurSigma = DesignTokens.blurPill,
    this.padding,
    this.tintOverride,
    this.isElevated = true,
    this.enableBlur = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.watch(liquidGlassControllerProvider);
    final tier = controller.resolveTier(context, settings);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final baseTint = tintOverride ??
        (isDark
            ? const Color(0xFF1E1D29).withValues(alpha: tier == EffectiveGlassTier.lite ? 0.94 : 0.62)
            : Colors.white.withValues(alpha: tier == EffectiveGlassTier.lite ? 0.95 : 0.70));

    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius * 1.45),
    );

    final shadows = isElevated
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.08),
              blurRadius: isDark ? 28 : 22,
              offset: const Offset(0, 10),
              spreadRadius: -4,
            ),
          ]
        : const <BoxShadow>[];

    Widget content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;

    if (tier == EffectiveGlassTier.lite || !enableBlur) {
      return RepaintBoundary(
        child: Container(
          decoration: ShapeDecoration(
            color: enableBlur
                ? baseTint
                : (tintOverride ??
                    (isDark
                        ? const Color(0xFF1F1E2A).withValues(alpha: 0.78)
                        : Colors.white.withValues(alpha: 0.78))),
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(borderRadius * 1.45),
              side: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: enableBlur ? 0.24 : 0.16)
                    : (enableBlur
                        ? Colors.black.withValues(alpha: 0.14)
                        : Colors.white.withValues(alpha: 0.68)),
                width: 1.0,
              ),
            ),
            shadows: shadows,
          ),
          child: content,
        ),
      );
    }

    final sigma = (tier == EffectiveGlassTier.ultra
            ? blurSigma
            : (blurSigma * 0.6))
        .clamp(6.0, 20.0);

    return RepaintBoundary(
      child: Container(
        decoration: ShapeDecoration(shape: shape, shadows: shadows),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                // Shader or Gradient Specular Rim Overlay
                Positioned.fill(
                  child: ValueListenableBuilder<Offset>(
                    valueListenable: controller.lightPosition,
                    builder: (context, lightPos, _) {
                      if (tier == EffectiveGlassTier.ultra &&
                          controller.glassProgram != null) {
                        return CustomPaint(
                          painter: _LiquidGlassShaderPainter(
                            program: controller.glassProgram!,
                            lightPos: lightPos,
                            radius: borderRadius,
                            isDark: isDark,
                            tint: baseTint,
                          ),
                        );
                      }
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          color: baseTint,
                          gradient: LinearGradient(
                            begin: Alignment(
                              (lightPos.dx * 2 - 1).clamp(-1.0, 1.0),
                              (lightPos.dy * 2 - 1).clamp(-1.0, 1.0),
                            ),
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withValues(alpha: isDark ? 0.16 : 0.55),
                              baseTint,
                              Colors.white.withValues(alpha: isDark ? 0.06 : 0.25),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: isDark ? 0.22 : 0.72),
                            width: 1.0,
                          ),
                          borderRadius: BorderRadius.circular(borderRadius),
                        ),
                      );
                    },
                  ),
                ),
                content,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassShaderPainter extends CustomPainter {
  final ui.FragmentProgram program;
  final Offset lightPos;
  final double radius;
  final bool isDark;
  final Color tint;

  _LiquidGlassShaderPainter({
    required this.program,
    required this.lightPos,
    required this.radius,
    required this.isDark,
    required this.tint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader();
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, lightPos.dx);
    shader.setFloat(3, lightPos.dy);
    shader.setFloat(4, radius);
    shader.setFloat(5, 0.0);
    shader.setFloat(6, isDark ? 1.0 : 0.0);
    shader.setFloat(7, tint.r);
    shader.setFloat(8, tint.g);
    shader.setFloat(9, tint.b);
    shader.setFloat(10, tint.a);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassShaderPainter old) =>
      old.lightPos != lightPos ||
      old.radius != radius ||
      old.isDark != isDark ||
      old.tint != tint;
}
