import 'package:flutter/material.dart';

abstract final class AppTokens {
  static const navy = Color(0xFF123B38);
  static const navyDeep = Color(0xFF123B38);
  static const blue = Color(0xFF155C4D);
  static const green = Color(0xFF155C4D);
  static const greenSoft = Color(0xFFDDEFE7);
  static const ink = Color(0xFF174438);
  static const muted = Color(0xFF566D64);
  static const canvas = Color(0xFFF3F5F4);
  static const focus = Color(0xFF155C4D);
  static const line = Color(0xFFD8E2DC);
  static const white = Color(0xFFFFFFFF);
  static const danger = Color(0xFFB54745);
  static const gold = Color(0xFFE5D398);
  static const blueSoft = Color(0xFFEAF4EF);
  static const onNavy = Color(0xFFDDEFE7);

  static const goldSoft = Color(0xFFFCFAEE);
  static const photoScrim = Color(0xB30A2035);

  static AppPalette of(BuildContext context) =>
      colors(Theme.of(context).brightness);

  static AppPalette colors(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : _light;

  static const AppPalette _light = (
    surface: white,
    canvas: canvas,
    ink: ink,
    muted: muted,
    line: line,
    navy: navy,
    green: green,
    greenSoft: greenSoft,
    blueSoft: blueSoft,
    goldSoft: goldSoft,
    selection: gold,
    focus: focus,
    danger: danger,
  );

  static const AppPalette _dark = (
    surface: Color(0xFF182923),
    canvas: Color(0xFF101D19),
    ink: Color(0xFFE5F3EC),
    muted: Color(0xFFB0C7BD),
    line: Color(0xFF587568),
    navy: Color(0xFFA9DDC8),
    green: Color(0xFF93D6BC),
    greenSoft: Color(0xFF203C32),
    blueSoft: Color(0xFF263C35),
    goldSoft: Color(0xFF302B20),
    selection: Color(0xFF514829),
    focus: Color(0xFF9BE1C6),
    danger: Color(0xFFFFB4AB),
  );

  static Color adaptiveAccent(BuildContext context, Color accent) =>
      Theme.of(context).brightness == Brightness.dark
      ? Color.lerp(accent, of(context).ink, .72)!
      : accent;

  static const radiusSm = 10.0;
  static const radiusMd = 16.0;
  static const radiusLg = 24.0;
  static const radiusPill = 999.0;

  static const space1 = 4.0;
  static const space2 = 8.0;
  static const space3 = 12.0;
  static const space4 = 16.0;
  static const space5 = 20.0;
  static const space6 = 24.0;
  static const space8 = 32.0;
  static const space10 = 40.0;
  static const space12 = 48.0;
  static const maxContentWidth = 1320.0;
}

typedef AppPalette = ({
  Color surface,
  Color canvas,
  Color ink,
  Color muted,
  Color line,
  Color navy,
  Color green,
  Color greenSoft,
  Color blueSoft,
  Color goldSoft,
  Color selection,
  Color focus,
  Color danger,
});
