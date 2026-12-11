import 'package:material_ui/material_ui.dart';

/// Design tokens & Spring Physics constants for Aetheria Liquid Glass UI.
///
/// Design Read:
/// Native cross-platform Apple Liquid Glass music player for audiophiles and
/// global music listeners, balancing Frosted Daylight & Obsidian Glass aesthetics,
/// Dial: ENERGY 2 / RHYTHM 2 / MOTION 3.
class DesignTokens {
  DesignTokens._();

  // Radii scale (purpose-scoped per hierarchy, never pill-everywhere)
  static const double radiusArtworkSmall = 10.0;
  static const double radiusArtworkGrid = 14.0;
  static const double radiusArtworkHero = 24.0;
  static const double radiusCard = 22.0;
  static const double radiusSheet = 30.0;
  static const double radiusGlassPill = 36.0;

  // Blur sigma levels (Dual-Kawase / Gaussian approximation)
  static const double blurCard = 18.0;
  static const double blurPill = 32.0;
  static const double blurNowPlaying = 64.0;

  // Spacing rhythm
  static const double spaceXs = 4.0;
  static const double spaceSm = 8.0;
  static const double spaceMd = 16.0;
  static const double spaceLg = 24.0;
  static const double spaceXl = 32.0;

  // Minimum accessible tap target (WCAG / R-03)
  static const double minTapTarget = 44.0;

  // Spring Physics (PRD Section 2.4)
  static const SpringDescription expandPlayerSpring = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 28.0,
  );

  static const SpringDescription tactilePressSpring = SpringDescription(
    mass: 0.8,
    stiffness: 500.0,
    damping: 22.0,
  );

  static const SpringDescription lyricScrollSpring = SpringDescription(
    mass: 1.0,
    stiffness: 240.0,
    damping: 26.0,
  );

  static const SpringDescription morphingPillSpring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 25.0,
  );

  static const SpringDescription swipeDismissSpring = SpringDescription(
    mass: 1.0,
    stiffness: 280.0,
    damping: 30.0,
  );

  // Core palettes (R-29: 2-3 core colors + 1 accent + neutrals)
  // Light (Frosted Daylight matching UI reference screenshots)
  static const Color lightBgTop = Color(0xFFECE7F4);
  static const Color lightBgBottom = Color(0xFFF7F6FA);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightTextPrimary = Color(0xFF141418);
  static const Color lightTextSecondary = Color(0xFF52525E);
  static const Color lightAccent = Color(0xFF1C1C22);

  // Dark (Obsidian Liquid Glass for OLED displays)
  static const Color darkBgTop = Color(0xFF12101A);
  static const Color darkBgBottom = Color(0xFF0A0A0E);
  static const Color darkSurface = Color(0xFF1A1922);
  static const Color darkTextPrimary = Color(0xFFF6F6FA);
  static const Color darkTextSecondary = Color(0xFFB4B4C2);
  static const Color darkAccent = Color(0xFFFA2D48);
}
