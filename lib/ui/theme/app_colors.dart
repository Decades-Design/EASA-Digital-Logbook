import 'package:flutter/material.dart';

/// Raw palette values, kept private so every screen goes through
/// [ColorScheme], [AppSemanticColors] or [AppSurfaces] rather than reaching for
/// a hex code directly.
///
/// "Neumorphic" palette: one flat blue-grey surface that everything is raised
/// from or pressed into, with an indigo-to-violet accent. Values come from the
/// app redesign, light and dark; oklch() swatches there are converted to sRGB.
class _Palette {
  static const surfaceLight = Color(0xFFE4E9F2);
  static const surfaceDark = Color(0xFF222736);

  /// Dark mode seats the screen header and the navigation bar in darker bands.
  static const headerDark = Color(0xFF0F131A);
  static const navDark = Color(0xFF14171F);

  static const accentLight = Color(0xFF4338CA);
  static const accentEndLight = Color(0xFF6D28D9);
  static const accentDark = Color(0xFFA5B1FF);
  static const accentEndDark = Color(0xFFC9A8FF);
  static const onAccentDark = Color(0xFF141833);

  static const linkLight = Color(0xFF325AC2);
  static const linkDark = Color(0xFF79A1FC);

  static const inkLight = Color(0xFF1C2641);
  static const inkMediumLight = Color(0xFF333E5C);
  static const inkMutedLight = Color(0xFF4A5573);
  // Lightest ink that still clears WCAG AA's 4.5:1 on [surfaceLight] (#67).
  static const inkFaintLight = Color(0xFF59637F);

  static const inkDark = Color(0xFFEEF0F8);
  static const inkMediumDark = Color(0xFFD5DAEA);
  static const inkMutedDark = Color(0xFFB6BED6);
  static const inkFaintDark = Color(0xFF9FA8C4);

  static const edgeLight = Color(0xFF75809F);
  static const edgeDark = Color(0xFF7E89AB);

  static const warnTextLight = Color(0xFF6B3A00);
  static const warnSurfaceLight = Color(0xFFFFEFD5);
  static const warnEdgeLight = Color(0xFFB86B00);
  static const warnTextDark = Color(0xFFFFD999);
  static const warnSurfaceDark = Color(0xFF3A3228);
  static const warnEdgeDark = Color(0xFFEEBA70);

  static const badLight = Color(0xFFB71824);
  static const badDark = Color(0xFFFB817A);
  static const okLight = Color(0xFF00774B);
  static const okDark = Color(0xFF5DC291);
  static const okTextLight = Color(0xFF005C39);
  static const okSurfaceLight = Color(0xFFD3F0E0);
  static const okSurfaceDark = Color(0xFF20382F);

  // Night badge: a dark indigo chip that reads the same on a light or dark
  // page background.
  static const nightBadgeText = Color(0xFFE1E8F6);
  static const nightBadgeSurface = Color(0xFF1F2D4C);
  static const nightBadgeSurfaceDark = Color(0xFF34477A);
}

/// Colour roles that Material's [ColorScheme] doesn't have a slot for —
/// the jurisdiction-divergence and currency-warning treatments used across
/// the logbook, entry form and currency dashboard.
///
/// Read through `Theme.of(context).extension<AppSemanticColors>()!`, or the
/// `context.semanticColors` shortcut below.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.divergence,
    required this.divergenceSurface,
    required this.currencyWarning,
    required this.currencyWarningSurface,
    required this.neutralBadgeText,
    required this.neutralBadgeSurface,
    required this.neutralBadgeBorder,
    required this.nightBadgeText,
    required this.nightBadgeSurface,
    required this.overriddenText,
  });

  /// Text/icon colour for jurisdiction-divergence badges (the "MISMATCH"
  /// chip).
  final Color divergence;

  /// Background tint behind a divergence badge.
  final Color divergenceSurface;

  /// Text/icon colour for a currency-lapse, approaching-lapse, or
  /// needs-attention warning (draft/unsigned flights, the "N flights need
  /// attention" banner).
  final Color currencyWarning;

  /// Background tint behind a currency/attention warning.
  final Color currencyWarningSurface;

  /// Text colour for a flat, hueless badge (e.g. "IFR").
  final Color neutralBadgeText;

  /// Background tint behind a neutral badge.
  final Color neutralBadgeSurface;

  /// Border colour for a neutral badge.
  final Color neutralBadgeBorder;

  /// Text colour for the "NIGHT" tag.
  final Color nightBadgeText;

  /// Background for the "NIGHT" tag, an indigo chip in both modes.
  final Color nightBadgeSurface;

  /// Text/marker colour for a manually-overridden derived value.
  final Color overriddenText;

  static const light = AppSemanticColors(
    divergence: _Palette.warnTextLight,
    divergenceSurface: _Palette.warnSurfaceLight,
    currencyWarning: _Palette.warnTextLight,
    currencyWarningSurface: _Palette.warnSurfaceLight,
    neutralBadgeText: _Palette.inkMutedLight,
    neutralBadgeSurface: _Palette.surfaceLight,
    neutralBadgeBorder: _Palette.edgeLight,
    nightBadgeText: _Palette.nightBadgeText,
    nightBadgeSurface: _Palette.nightBadgeSurface,
    overriddenText: _Palette.accentLight,
  );

  static const dark = AppSemanticColors(
    divergence: _Palette.warnTextDark,
    divergenceSurface: _Palette.warnSurfaceDark,
    currencyWarning: _Palette.warnTextDark,
    currencyWarningSurface: _Palette.warnSurfaceDark,
    neutralBadgeText: _Palette.inkMutedDark,
    neutralBadgeSurface: _Palette.surfaceDark,
    neutralBadgeBorder: _Palette.edgeDark,
    nightBadgeText: _Palette.nightBadgeText,
    nightBadgeSurface: _Palette.nightBadgeSurfaceDark,
    overriddenText: _Palette.accentDark,
  );

  @override
  AppSemanticColors copyWith({
    Color? divergence,
    Color? divergenceSurface,
    Color? currencyWarning,
    Color? currencyWarningSurface,
    Color? neutralBadgeText,
    Color? neutralBadgeSurface,
    Color? neutralBadgeBorder,
    Color? nightBadgeText,
    Color? nightBadgeSurface,
    Color? overriddenText,
  }) {
    return AppSemanticColors(
      divergence: divergence ?? this.divergence,
      divergenceSurface: divergenceSurface ?? this.divergenceSurface,
      currencyWarning: currencyWarning ?? this.currencyWarning,
      currencyWarningSurface:
          currencyWarningSurface ?? this.currencyWarningSurface,
      neutralBadgeText: neutralBadgeText ?? this.neutralBadgeText,
      neutralBadgeSurface: neutralBadgeSurface ?? this.neutralBadgeSurface,
      neutralBadgeBorder: neutralBadgeBorder ?? this.neutralBadgeBorder,
      nightBadgeText: nightBadgeText ?? this.nightBadgeText,
      nightBadgeSurface: nightBadgeSurface ?? this.nightBadgeSurface,
      overriddenText: overriddenText ?? this.overriddenText,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      divergence: Color.lerp(divergence, other.divergence, t)!,
      divergenceSurface: Color.lerp(
        divergenceSurface,
        other.divergenceSurface,
        t,
      )!,
      currencyWarning: Color.lerp(currencyWarning, other.currencyWarning, t)!,
      currencyWarningSurface: Color.lerp(
        currencyWarningSurface,
        other.currencyWarningSurface,
        t,
      )!,
      neutralBadgeText: Color.lerp(
        neutralBadgeText,
        other.neutralBadgeText,
        t,
      )!,
      neutralBadgeSurface: Color.lerp(
        neutralBadgeSurface,
        other.neutralBadgeSurface,
        t,
      )!,
      neutralBadgeBorder: Color.lerp(
        neutralBadgeBorder,
        other.neutralBadgeBorder,
        t,
      )!,
      nightBadgeText: Color.lerp(nightBadgeText, other.nightBadgeText, t)!,
      nightBadgeSurface: Color.lerp(
        nightBadgeSurface,
        other.nightBadgeSurface,
        t,
      )!,
      overriddenText: Color.lerp(overriddenText, other.overriddenText, t)!,
    );
  }
}

extension AppSemanticColorsContext on BuildContext {
  AppSemanticColors get semanticColors =>
      Theme.of(this).extension<AppSemanticColors>()!;
}

ColorScheme buildLightColorScheme() => const ColorScheme.light(
  primary: _Palette.accentLight,
  onPrimary: Colors.white,
  primaryContainer: _Palette.accentLight,
  onPrimaryContainer: Colors.white,
  secondary: _Palette.warnEdgeLight,
  onSecondary: Colors.white,
  surface: _Palette.surfaceLight,
  onSurface: _Palette.inkLight,
  surfaceContainerLowest: _Palette.surfaceLight,
  surfaceContainerLow: _Palette.surfaceLight,
  surfaceContainer: _Palette.surfaceLight,
  surfaceContainerHigh: _Palette.surfaceLight,
  surfaceContainerHighest: Color(0xFFD5DBE8),
  onSurfaceVariant: _Palette.inkMutedLight,
  outline: _Palette.edgeLight,
  outlineVariant: Color(0xFFCBD2E0),
  error: _Palette.badLight,
  onError: Colors.white,
  inversePrimary: _Palette.accentDark,
);

ColorScheme buildDarkColorScheme() => const ColorScheme.dark(
  // Lightened for dark mode: `primary` is read as a text and icon colour all
  // over the app, so it has to hold up against the dark surface (#67).
  primary: _Palette.accentDark,
  onPrimary: _Palette.onAccentDark,
  primaryContainer: _Palette.accentDark,
  onPrimaryContainer: _Palette.onAccentDark,
  secondary: _Palette.warnEdgeDark,
  onSecondary: _Palette.onAccentDark,
  surface: _Palette.surfaceDark,
  onSurface: _Palette.inkDark,
  surfaceContainerLowest: _Palette.surfaceDark,
  surfaceContainerLow: _Palette.surfaceDark,
  surfaceContainer: _Palette.surfaceDark,
  surfaceContainerHigh: Color(0xFF2A3042),
  surfaceContainerHighest: Color(0xFF394057),
  onSurfaceVariant: _Palette.inkMutedDark,
  outline: _Palette.edgeDark,
  outlineVariant: Color(0xFF394057),
  error: _Palette.badDark,
  onError: _Palette.onAccentDark,
  inversePrimary: _Palette.accentLight,
);

/// The muted/faint ink tiers sit outside [ColorScheme]'s roles too — expose
/// them the same way as the semantic colours rather than hard-coding hex in
/// screens. Kept in this file, next to the palette they're drawn from.
@immutable
class AppInkTiers extends ThemeExtension<AppInkTiers> {
  const AppInkTiers({
    required this.medium,
    required this.muted,
    required this.faint,
  });

  final Color medium;
  final Color muted;
  final Color faint;

  static const light = AppInkTiers(
    medium: _Palette.inkMediumLight,
    muted: _Palette.inkMutedLight,
    faint: _Palette.inkFaintLight,
  );

  static const dark = AppInkTiers(
    medium: _Palette.inkMediumDark,
    muted: _Palette.inkMutedDark,
    faint: _Palette.inkFaintDark,
  );

  @override
  AppInkTiers copyWith({Color? medium, Color? muted, Color? faint}) {
    return AppInkTiers(
      medium: medium ?? this.medium,
      muted: muted ?? this.muted,
      faint: faint ?? this.faint,
    );
  }

  @override
  AppInkTiers lerp(ThemeExtension<AppInkTiers>? other, double t) {
    if (other is! AppInkTiers) return this;
    return AppInkTiers(
      medium: Color.lerp(medium, other.medium, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      faint: Color.lerp(faint, other.faint, t)!,
    );
  }
}

extension AppInkTiersContext on BuildContext {
  AppInkTiers get inkTiers => Theme.of(this).extension<AppInkTiers>()!;
}

/// What the neumorphic surfaces are drawn with: the two shadow colours, the
/// accent gradient, and the status colours that carry a currency verdict.
/// `widgets/neu.dart` is the only place that turns these into shadows.
@immutable
class AppSurfaces extends ThemeExtension<AppSurfaces> {
  const AppSurfaces({
    required this.header,
    required this.nav,
    required this.highlight,
    required this.shadow,
    required this.hairline,
    required this.edge,
    required this.track,
    required this.tick,
    required this.accentStart,
    required this.accentEnd,
    required this.onAccent,
    required this.fabStart,
    required this.fabEnd,
    required this.link,
    required this.selected,
    required this.warningEdge,
    required this.bad,
    required this.warn,
    required this.ok,
    required this.okText,
    required this.okSurface,
  });

  /// Behind a tab's title. The page colour in light mode, a darker band in dark.
  final Color header;
  final Color nav;

  /// Light from the top left, and the shade it leaves at the bottom right.
  final Color highlight;
  final Color shadow;

  /// Rules between rows inside a card.
  final Color hairline;

  /// Outline of an unselected control. 3:1 against the surface, since a shadow
  /// alone is too faint to say "this can be pressed".
  final Color edge;

  final Color track;
  final Color tick;
  final Color accentStart;
  final Color accentEnd;
  final Color onAccent;
  final Color fabStart;
  final Color fabEnd;
  final Color link;

  /// The chosen segment of a segmented control.
  final Color selected;
  final Color warningEdge;
  final Color bad;
  final Color warn;
  final Color ok;
  final Color okText;
  final Color okSurface;

  LinearGradient get accentGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentStart, accentEnd],
  );

  static const light = AppSurfaces(
    header: _Palette.surfaceLight,
    nav: _Palette.surfaceLight,
    highlight: Color(0xF2FFFFFF),
    shadow: Color(0x7A8290B2),
    hairline: Color(0x3875809F),
    edge: _Palette.edgeLight,
    track: Color(0xFFC6CEDE),
    tick: Color(0xFF404860),
    accentStart: _Palette.accentLight,
    accentEnd: _Palette.accentEndLight,
    onAccent: Colors.white,
    fabStart: _Palette.accentLight,
    fabEnd: _Palette.accentEndLight,
    link: _Palette.linkLight,
    selected: _Palette.surfaceLight,
    warningEdge: _Palette.warnEdgeLight,
    bad: _Palette.badLight,
    warn: Color(0xFF854F15),
    ok: _Palette.okLight,
    okText: _Palette.okTextLight,
    okSurface: _Palette.okSurfaceLight,
  );

  static const dark = AppSurfaces(
    header: _Palette.headerDark,
    nav: _Palette.navDark,
    highlight: Color(0x11FFFFFF),
    shadow: Color(0x80000000),
    hairline: Color(0x12FFFFFF),
    edge: _Palette.edgeDark,
    track: Color(0xFF394057),
    tick: Color(0xFFD5DAEA),
    accentStart: _Palette.accentDark,
    accentEnd: _Palette.accentEndDark,
    onAccent: _Palette.onAccentDark,
    fabStart: _Palette.linkDark,
    fabEnd: _Palette.linkDark,
    link: _Palette.linkDark,
    selected: Color(0xFF373D49),
    warningEdge: _Palette.warnEdgeDark,
    bad: _Palette.badDark,
    warn: _Palette.warnEdgeDark,
    ok: _Palette.okDark,
    okText: _Palette.okDark,
    okSurface: _Palette.okSurfaceDark,
  );

  /// Only [light] and [dark] exist; nothing varies them one colour at a time.
  @override
  AppSurfaces copyWith() => this;

  /// Snaps halfway instead of blending: there are only two modes, and the
  /// switch between them happens on the Settings screen.
  @override
  AppSurfaces lerp(ThemeExtension<AppSurfaces>? other, double t) =>
      other is AppSurfaces && t >= 0.5 ? other : this;
}

extension AppSurfacesContext on BuildContext {
  AppSurfaces get surfaces => Theme.of(this).extension<AppSurfaces>()!;
}
