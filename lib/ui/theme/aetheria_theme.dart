import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';

class AetheriaTheme {
  AetheriaTheme._();

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: DesignTokens.lightAccent,
      onPrimary: Colors.white,
      secondary: Color(0xFF6B4EFF),
      onSecondary: Colors.white,
      surface: DesignTokens.lightSurface,
      onSurface: DesignTokens.lightTextPrimary,
      onSurfaceVariant: DesignTokens.lightTextSecondary,
      error: Color(0xFFB3261E),
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: DesignTokens.lightBgBottom,
      textTheme: _textTheme(
        DesignTokens.lightTextPrimary,
        DesignTokens.lightTextSecondary,
      ),
      iconTheme: const IconThemeData(color: DesignTokens.lightTextPrimary),
      focusColor: const Color(0xFF4A3AFF).withValues(alpha: 0.28),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: DesignTokens.lightTextPrimary,
        contentTextStyle: const TextStyle(color: Colors.white, fontFamily: 'Inter'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return DesignTokens.lightTextPrimary;
            }
            return Colors.white.withValues(alpha: 0.45);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return Colors.white;
            }
            return DesignTokens.lightTextPrimary;
          }),
        ),
      ),
    );
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: DesignTokens.darkAccent,
      onPrimary: Colors.white,
      secondary: Color(0xFF8C7AE6),
      onSecondary: Colors.white,
      surface: DesignTokens.darkSurface,
      onSurface: DesignTokens.darkTextPrimary,
      onSurfaceVariant: DesignTokens.darkTextSecondary,
      error: Color(0xFFFF6B6B),
      onError: Color(0xFF141418),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: DesignTokens.darkBgBottom,
      textTheme: _textTheme(
        DesignTokens.darkTextPrimary,
        DesignTokens.darkTextSecondary,
      ),
      iconTheme: const IconThemeData(color: DesignTokens.darkTextPrimary),
      focusColor: const Color(0xFFFF6D80).withValues(alpha: 0.32),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF282734),
        contentTextStyle: const TextStyle(color: Colors.white, fontFamily: 'Inter'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return Colors.white;
            }
            return Colors.white.withValues(alpha: 0.08);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return DesignTokens.lightTextPrimary;
            }
            return DesignTokens.darkTextPrimary;
          }),
        ),
      ),
    );
  }

  static TextTheme _textTheme(Color primary, Color secondary) {
    return TextTheme(
      displaySmall: TextStyle(
        fontFamily: 'Inter',
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: primary,
      ),
      headlineMedium: TextStyle(
        fontFamily: 'Inter',
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: primary,
      ),
      titleLarge: TextStyle(
        fontFamily: 'Inter',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: primary,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Inter',
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      bodyLarge: TextStyle(
        fontFamily: 'Inter',
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Inter',
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: secondary,
      ),
      bodySmall: TextStyle(
        fontFamily: 'Inter',
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: secondary,
      ),
      labelMedium: TextStyle(
        fontFamily: 'Inter',
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: secondary,
      ),
    );
  }
}
