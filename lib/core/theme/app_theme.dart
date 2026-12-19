import 'package:flutter/material.dart';

import 'app_tokens.dart';

abstract final class IndexTheme {
  static final ThemeData light = _build(Brightness.light);
  static final ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final palette = AppTokens.colors(brightness);
    final isDark = brightness == Brightness.dark;
    final focusOutline = WidgetStateProperty.resolveWith<BorderSide?>((states) {
      if (states.contains(WidgetState.focused)) {
        return BorderSide(color: palette.focus, width: 2);
      }
      return null;
    });
    final scheme = ColorScheme.fromSeed(
      seedColor: AppTokens.navy,
      brightness: brightness,
      onPrimary: isDark ? AppTokens.navy : AppTokens.white,
      onSecondary: isDark ? AppTokens.navy : AppTokens.white,
      onSurface: palette.ink,
      onSurfaceVariant: palette.muted,
      outline: isDark ? palette.line : null,
      primaryContainer: palette.greenSoft,
      onPrimaryContainer: palette.ink,
      primary: palette.green,
      secondary: palette.green,
      surface: palette.surface,
      error: palette.danger,
    );
    final controlShape = WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      ),
    );
    final typography = Typography.material2021(colorScheme: scheme);
    final text = (isDark ? typography.white : typography.black).apply(
      bodyColor: palette.ink,
      displayColor: palette.ink,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.canvas,
      focusColor: palette.focus.withValues(alpha: .22),
      hoverColor: palette.greenSoft,
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppTokens.navy,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: AppTokens.gold,
        indicatorShape: const StadiumBorder(),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return AppTokens.blue.withValues(alpha: .18);
          }
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.pressed)) {
            return AppTokens.navy.withValues(alpha: .08);
          }
          return Colors.transparent;
        }),
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(color: AppTokens.white, fontWeight: FontWeight.w600),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppTokens.navy
                : AppTokens.white,
            size: 23,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          side: focusOutline,
          shape: controlShape,
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(side: focusOutline, shape: controlShape),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(side: focusOutline),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(side: focusOutline),
      ),
      fontFamilyFallback: const ['Noto Sans Arabic'],
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(
          fontSize: 40,
          height: 1.22,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
        headlineMedium: text.headlineMedium?.copyWith(
          fontSize: 26,
          height: 1.3,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontSize: 18,
          height: 1.45,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: 15,
          height: 1.5,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
        bodyLarge: text.bodyLarge?.copyWith(
          fontSize: 15,
          height: 1.7,
          color: palette.ink,
        ),
        bodyMedium: text.bodyMedium?.copyWith(
          fontSize: 13,
          height: 1.65,
          color: palette.muted,
        ),
        labelLarge: text.labelLarge?.copyWith(
          fontSize: 13,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.blueSoft,
        selectedColor: palette.selection,
        side: BorderSide(color: palette.line),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppTokens.navy,
        foregroundColor: AppTokens.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        hintStyle: TextStyle(color: palette.muted, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          borderSide: BorderSide(color: palette.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          borderSide: BorderSide(color: palette.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          borderSide: BorderSide(color: palette.focus, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          side: BorderSide(color: palette.line),
        ),
      ),
      dividerColor: palette.line,
    );
  }
}
