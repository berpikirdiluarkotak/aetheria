import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// WCAG 2.1 contrast helper ensuring adaptive Liquid Glass surfaces preserve AA readability.
class WcagContrast {
  WcagContrast._();

  static double relativeLuminance(Color c) {
    double linearize(double ch) {
      return ch <= 0.03928
          ? ch / 12.92
          : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
    }

    final r = linearize(c.r);
    final g = linearize(c.g);
    final b = linearize(c.b);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }

  static double contrastRatio(Color a, Color b) {
    final la = relativeLuminance(a);
    final lb = relativeLuminance(b);
    final l1 = math.max(la, lb);
    final l2 = math.min(la, lb);
    return (l1 + 0.05) / (l2 + 0.05);
  }

  static bool passesAaNormal(Color fg, Color bg) =>
      contrastRatio(fg, bg) >= 4.5;

  static bool passesAaLarge(Color fg, Color bg) =>
      contrastRatio(fg, bg) >= 3.0;

  /// Picks high-contrast dark or light ink over an arbitrary background color.
  static Color bestForegroundOn(Color background) {
    const darkInk = Color(0xFF141418);
    const lightInk = Color(0xFFF6F6FA);
    return contrastRatio(darkInk, background) >=
            contrastRatio(lightInk, background)
        ? darkInk
        : lightInk;
  }
}
