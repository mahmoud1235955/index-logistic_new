import 'package:flutter/material.dart';

import 'app_tokens.dart';

abstract final class IndexTheme {
  static ThemeData get light {
    final focusOutline = WidgetStateProperty.resolveWith<BorderSide?>((states) {
      if (states.contains(WidgetState.focused)) {
        return const BorderSide(color: AppTokens.focus, width: 2);
      }
      return null;
    });
    final scheme = ColorScheme.fromSeed(
      seedColor: AppTokens.navy,
      primary: AppTokens.navy,
      secondary: AppTokens.green,
      surface: AppTokens.white,
      error: AppTokens.danger,
    );
    final text = Typography.material2021().black;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppTokens.canvas,
      focusColor: AppTokens.focus.withValues(alpha: .22),
      hoverColor: AppTokens.greenSoft,
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppTokens.white,
        surfaceTintColor: AppTokens.white,
        indicatorColor: AppTokens.navy,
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
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppTokens.white
                : AppTokens.navy,
            size: 23,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          side: focusOutline,
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(side: focusOutline),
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
          color: AppTokens.ink,
        ),
        headlineMedium: text.headlineMedium?.copyWith(
          fontSize: 26,
          height: 1.3,
          fontWeight: FontWeight.w700,
          color: AppTokens.ink,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontSize: 18,
          height: 1.45,
          fontWeight: FontWeight.w700,
          color: AppTokens.ink,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: 15,
          height: 1.5,
          fontWeight: FontWeight.w600,
          color: AppTokens.ink,
        ),
        bodyLarge: text.bodyLarge?.copyWith(
          fontSize: 15,
          height: 1.7,
          color: AppTokens.ink,
        ),
        bodyMedium: text.bodyMedium?.copyWith(
          fontSize: 13,
          height: 1.65,
          color: AppTokens.muted,
        ),
        labelLarge: text.labelLarge?.copyWith(
          fontSize: 13,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppTokens.white,
        foregroundColor: AppTokens.ink,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppTokens.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        hintStyle: const TextStyle(color: AppTokens.muted, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          borderSide: const BorderSide(color: AppTokens.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          borderSide: const BorderSide(color: AppTokens.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          borderSide: const BorderSide(color: AppTokens.focus, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        color: AppTokens.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          side: const BorderSide(color: AppTokens.line),
        ),
      ),
      dividerColor: AppTokens.line,
    );
  }
}
