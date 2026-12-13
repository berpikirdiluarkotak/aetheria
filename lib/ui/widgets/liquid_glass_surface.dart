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
            ? const Color(0xFF1A1926).withValues(alpha: tier == EffectiveGlassTier.lite ? 0.92 : 0.38)
            : Colors.white.withValues(alpha: tier == EffectiveGlassTier.lite ? 0.94 : 0.52));

    final radius = BorderRadius.circular(borderRadius);

    final shadows = isElevated
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
              blurRadius: isDark ? 24 : 18,
              offset: const Offset(0, 8),
              spreadRadius: -3,
            ),
          ]
        : const <BoxShadow>[];

    Widget content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;

    if (tier == EffectiveGlassTier.lite || !enableBlur) {
      return RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: enableBlur
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? [
                            Colors.white.withValues(alpha: 0.14),
                            const Color(0xFF1E1D2B).withValues(alpha: 0.62),
                            Colors.white.withValues(alpha: 0.05),
                          ]
                        : [
                            Colors.white.withValues(alpha: 0.86),
                            Colors.white.withValues(alpha: 0.62),
                            Colors.white.withValues(alpha: 0.72),
                          ],
                  ),
            color: enableBlur ? baseTint : null,
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: enableBlur ? 0.24 : 0.22)
                  : (enableBlur
                      ? Colors.black.withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.82)),
              width: 1.0,
            ),
            boxShadow: shadows,
          ),
          child: ClipRRect(borderRadius: radius, child: content),
        ),
      );
    }

    // Optical glass blur bounded for 60/120Hz compositing while preserving clear depth
    final sigma = (tier == EffectiveGlassTier.ultra
            ? blurSigma * 0.75
            : blurSigma * 0.55)
        .clamp(10.0, 18.0);

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
        child: ClipRRect(
          borderRadius: radius,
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
                          borderRadius: radius,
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
