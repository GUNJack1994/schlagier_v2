import 'package:flutter/material.dart';

abstract final class SzlagierColors {
  static const Color background = Color(0xFF0B0E17);
  static const Color panel = Color(0xFF161B2E);
  static const Color border = Color(0xFF353D58);
  static const Color purple = Color(0xFFA855F7);
  static const Color pink = Color(0xFFEC4899);
  static const Color acceptance = Color(0xFF10B981);
  static const Color rejection = Color(0xFFEF4444);
  static const Color token = Color(0xFFF59E0B);
}

abstract final class SzlagierTheme {
  static ThemeData get dark {
    final ColorScheme colors = ColorScheme.fromSeed(
      seedColor: SzlagierColors.purple,
      brightness: Brightness.dark,
      primary: SzlagierColors.purple,
      onPrimary: Colors.white,
      secondary: SzlagierColors.pink,
      surface: SzlagierColors.panel,
      surfaceContainerLow: SzlagierColors.panel,
      surfaceContainer: SzlagierColors.panel,
      surfaceContainerHigh: SzlagierColors.panel,
      surfaceContainerHighest: SzlagierColors.panel,
      outlineVariant: SzlagierColors.border,
      error: SzlagierColors.rejection,
    );
    const BorderRadius radius = BorderRadius.all(Radius.circular(16));
    const OutlineInputBorder inputBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: SzlagierColors.border),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: SzlagierColors.background,
      appBarTheme: const AppBarTheme(
        backgroundColor: SzlagierColors.background,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      cardTheme: const CardThemeData(
        color: SzlagierColors.panel,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: SzlagierColors.border),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: SzlagierColors.panel,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: SzlagierColors.border),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: SzlagierColors.panel,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: SzlagierColors.purple, width: 2),
        ),
      ),
    );
  }

  static BoxDecoration panel({Color borderColor = SzlagierColors.border}) =>
      BoxDecoration(
        color: SzlagierColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      );

  static BoxDecoration glow({
    Color color = SzlagierColors.purple,
    Color backgroundColor = SzlagierColors.panel,
    double radius = 16,
  }) => BoxDecoration(
    color: backgroundColor,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: color, width: 1.5),
    boxShadow: <BoxShadow>[
      BoxShadow(
        color: color.withValues(alpha: 0.35),
        blurRadius: 16,
        spreadRadius: 1,
      ),
    ],
  );
}
