import 'package:flutter/material.dart';

/// Inter for running text and UI chrome, Space Grotesk for the titles of
/// screens, IBM Plex Mono for anything that's a number, timestamp, tail number
/// or code: a logbook is a ledger, so figures get a tabular mono cut to line up
/// on any screen.
const appSansFamily = 'Inter';
const _titles = 'Space Grotesk';
const _mono = 'IBM Plex Mono';

TextTheme buildTextTheme(Color ink) {
  TextStyle sans(
    double size,
    FontWeight weight, {
    double? height,
    double? letterSpacing,
    String family = appSansFamily,
  }) {
    return TextStyle(
      fontFamily: family,
      fontSize: size,
      fontWeight: weight,
      height: height,
      // Without it, Material adds its own, meant for Roboto.
      letterSpacing: letterSpacing ?? 0,
      color: ink,
    );
  }

  TextStyle title(double size, {required double height}) => sans(
    size,
    FontWeight.w600,
    height: height,
    letterSpacing: size * -0.015,
    family: _titles,
  );

  return TextTheme(
    displayLarge: title(34, height: 1.15),
    displayMedium: title(28, height: 1.2),
    displaySmall: title(24, height: 1.2),
    headlineLarge: title(22, height: 1.25),
    headlineMedium: title(20, height: 1.25),
    headlineSmall: title(18, height: 1.3),
    titleLarge: sans(17, FontWeight.w700, height: 1.3),
    titleMedium: sans(15, FontWeight.w700, height: 1.35),
    titleSmall: sans(13, FontWeight.w700, height: 1.35, letterSpacing: 0.1),
    bodyLarge: sans(16, FontWeight.w400, height: 1.4),
    bodyMedium: sans(14, FontWeight.w400, height: 1.4),
    bodySmall: sans(12.5, FontWeight.w400, height: 1.4),
    labelLarge: sans(14, FontWeight.w600, height: 1.3),
    labelMedium: sans(12, FontWeight.w600, height: 1.3, letterSpacing: 0.2),
    labelSmall: sans(10.5, FontWeight.w600, height: 1.3, letterSpacing: 0.3),
  );
}

/// Mono styles for data — durations, dates, tail numbers, ICAO codes,
/// rule/tag ids. Not part of [TextTheme] because mono is a per-value
/// choice, not a document-structure role.
class AppMonoText {
  const AppMonoText._();

  static TextStyle value(
    Color color, {
    double size = 15,
    FontWeight weight = FontWeight.w500,
  }) {
    return TextStyle(
      fontFamily: _mono,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: 0,
    );
  }

  static TextStyle valueLarge(Color color) =>
      value(color, size: 22, weight: FontWeight.w600);

  static TextStyle tag(Color color) =>
      value(color, size: 10.5, weight: FontWeight.w600);
}
