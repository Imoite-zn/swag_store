import 'package:flutter/material.dart';
import 'package:shoe_app/components/motion.dart';

const appName = 'Mezens';

abstract final class AppColors {
  static const leaf = Color(0xFF0B5D3B);
  static const leafDark = Color(0xFF07402A);
  static const sprout = Color(0xFFDDF0C8);
  static const citrus = Color(0xFFC2410C);
  static const ink = Color(0xFF14261C);
  static const muted = Color(0xFF52645A);
  static const line = Color(0xFFDCE5DD);
  static const ground = Color(0xFFF3F7F2);
}

/// Below this width the app uses its phone layout.
const wideBreakpoint = 1100.0;
const maxContentWidth = 1240.0;

bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideBreakpoint;

/// Side padding that centres content on large screens.
double gutter(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final base = width >= wideBreakpoint ? 24.0 : 16.0;
  return width > maxContentWidth + 2 * base
      ? (width - maxContentWidth) / 2
      : base;
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.leaf,
    primary: AppColors.leaf,
    surface: Colors.white,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.muted,
    outlineVariant: AppColors.line,
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Figtree');
  final text = base.textTheme
      .apply(bodyColor: AppColors.ink, displayColor: AppColors.ink)
      .copyWith(
        headlineMedium: const TextStyle(
            fontFamily: 'Figtree',
            fontSize: 30,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: AppColors.ink),
        titleLarge: const TextStyle(
            fontFamily: 'Figtree',
            fontSize: 22,
            height: 1.2,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: AppColors.ink),
        titleMedium: const TextStyle(
            fontFamily: 'Figtree',
            fontSize: 16,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: AppColors.ink),
      );
  const buttonShape = StadiumBorder();
  const buttonPadding = EdgeInsets.symmetric(horizontal: 22, vertical: 16);
  const buttonText = TextStyle(
      fontFamily: 'Figtree', fontWeight: FontWeight.w600, fontSize: 15);
  return base.copyWith(
    textTheme: text,
    pageTransitionsTheme: pageTransitions,
    scaffoldBackgroundColor: AppColors.ground,
    dividerTheme: const DividerThemeData(color: AppColors.line, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          shape: buttonShape, padding: buttonPadding, textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          shape: buttonShape, padding: buttonPadding, textStyle: buttonText),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF8A9A90)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const StadiumBorder(side: BorderSide(color: AppColors.line)),
      backgroundColor: Colors.white,
      selectedColor: AppColors.sprout,
    ),
    dialogTheme: DialogTheme(
        backgroundColor: Colors.white, titleTextStyle: text.titleLarge),
    snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating, width: 400),
  );
}
