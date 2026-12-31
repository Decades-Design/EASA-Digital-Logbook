import 'package:flutter/material.dart';

/// Raw palette values, kept private so every screen goes through
/// [ColorScheme], [AppSemanticColors] or [AppSurfaces] rather than reaching for
/// a hex code directly.
///
/// The brand palette: warm off-white paper in light mode, a cockpit at night in
/// dark mode, and instrument teal for whatever is active. Everything is raised
/// from or pressed into one flat surface. Values come from the owner's brand kit
/// and design file. Two are a shade darker than drawn, where the original missed
/// WCAG AA's 4.5:1 as small text: [inkFaintLight] and [copperTextLight].
class _Palette {
  static const navy = Color(0xFF0F1E2E);
  static const offWhite = Color(0xFFF6F5F1);
  static const charcoal = Color(0xFF0B1117);

  static const surfaceLight = Color(0xFFECEAE4);
  static const surfaceDark = Color(0xFF131C27);

  static const tealLight = Color(0xFF1C6E7D);
  static const tealEndLight = Color(0xFF175F6C);
  static const tealDark = Color(0xFF4FB3C4);
  static const tealEndDark = Color(0xFF6CC3D2);

  static const inkMediumLight = Color(0xFF2A3846);
  static const inkMutedLight = Color(0xFF4A5866);
  static const inkFaintLight = Color(0xFF5C6771);

  static const inkMediumDark = Color(0xFFDDDBD3);
  static const inkMutedDark = Color(0xFFAEB9C4);
  static const inkFaintDark = Color(0xFF8B959F);

  static const edgeLight = Color(0xFF7A8590);
  static const edgeDark = Color(0xFF728293);

  static const mapWaterLight = Color(0xFFCBDADC);
  static const mapBorderLight = Color(0xFFB3AFA3);
  static const mapLandDark = Color(0xFF263544);
  static const mapBorderDark = Color(0xFF52657A);

  static const trackLight = Color(0xFFD3D0C6);
  static const trackDark = Color(0xFF2A3947);
  static const tickLight = Color(0xFF3A4756);

  // Copper, for due soon, needing attention and licences that differ.
  static const copper = Color(0xFFA8541C);
  static const copperDeep = Color(0xFF86400F);
  static const copperTextLight = Color(0xFFA3511B);
  static const warnTextLight = Color(0xFF7A3A10);
  static const warnSurfaceLight = Color(0xFFF6E5D8);
  static const copperDark = Color(0xFFF2A36B);
  static const warnSurfaceDark = Color(0xFF38271F);

  static const vermilion = Color(0xFFB83A2D);
  static const vermilionDeep = Color(0xFF8F2A20);
  static const vermilionDark = Color(0xFFF08577);

  static const sage = Color(0xFF2E6F52);
  static const sageDark = Color(0xFF6CC29A);
  static const okTextLight = Color(0xFF1F5A41);
  static const okSurfaceLight = Color(0xFFD3F0E0);
  static const okSurfaceDark = Color(0xFF1C3530);

  static const nightDeep = Color(0xFF12404A);
  static const nightInkLight = Color(0xFFDCEBEC);
  static const nightPaleDark = Color(0xFFBFE5EA);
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

  /// Background for the "NIGHT" tag, deep teal in light mode, pale in dark.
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
    nightBadgeText: _Palette.nightInkLight,
    nightBadgeSurface: _Palette.nightDeep,
    overriddenText: _Palette.tealLight,
  );

  static const dark = AppSemanticColors(
    divergence: _Palette.copperDark,
    divergenceSurface: _Palette.warnSurfaceDark,
    currencyWarning: _Palette.copperDark,
    currencyWarningSurface: _Palette.warnSurfaceDark,
    neutralBadgeText: _Palette.inkMutedDark,
    neutralBadgeSurface: _Palette.surfaceDark,
    neutralBadgeBorder: _Palette.edgeDark,
    nightBadgeText: _Palette.nightDeep,
    nightBadgeSurface: _Palette.nightPaleDark,
    overriddenText: _Palette.tealDark,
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
  primary: _Palette.tealLight,
  onPrimary: Colors.white,
  primaryContainer: _Palette.tealLight,
  onPrimaryContainer: Colors.white,
  secondary: _Palette.copper,
  onSecondary: Colors.white,
  surface: _Palette.surfaceLight,
  onSurface: _Palette.navy,
  surfaceContainerLowest: _Palette.surfaceLight,
  surfaceContainerLow: _Palette.surfaceLight,
  surfaceContainer: _Palette.surfaceLight,
  surfaceContainerHigh: _Palette.surfaceLight,
  surfaceContainerHighest: _Palette.trackLight,
  onSurfaceVariant: _Palette.inkMutedLight,
  outline: _Palette.edgeLight,
  outlineVariant: _Palette.trackLight,
  error: _Palette.vermilion,
  onError: Colors.white,
  inversePrimary: _Palette.tealDark,
);

ColorScheme buildDarkColorScheme() => const ColorScheme.dark(
  // Lightened for dark mode: `primary` is read as a text and icon colour all
  // over the app, so it has to hold up against the dark surface (#67).
  primary: _Palette.tealDark,
  onPrimary: _Palette.charcoal,
  primaryContainer: _Palette.tealDark,
  onPrimaryContainer: _Palette.charcoal,
  secondary: _Palette.copperDark,
  onSecondary: _Palette.charcoal,
  surface: _Palette.surfaceDark,
  onSurface: _Palette.offWhite,
  surfaceContainerLowest: _Palette.surfaceDark,
  surfaceContainerLow: _Palette.surfaceDark,
  surfaceContainer: _Palette.surfaceDark,
  surfaceContainerHigh: Color(0xFF212E3C),
  surfaceContainerHighest: _Palette.trackDark,
  onSurfaceVariant: _Palette.inkMutedDark,
  outline: _Palette.edgeDark,
  outlineVariant: _Palette.trackDark,
  error: _Palette.vermilionDark,
  onError: _Palette.charcoal,
  inversePrimary: _Palette.tealLight,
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
    required this.secondAction,
    required this.link,
    required this.selected,
    required this.warningEdge,
    required this.bad,
    required this.warn,
    required this.ok,
    required this.okText,
    required this.okSurface,
    required this.mapWater,
    required this.mapLand,
    required this.mapBorder,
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

  /// Behind the second of two actions side by side, with white on it.
  final Color secondAction;
  final Color link;

  /// The chosen segment of a segmented control.
  final Color selected;
  final Color warningEdge;
  final Color bad;
  final Color warn;
  final Color ok;
  final Color okText;
  final Color okSurface;

  /// The map of aerodromes. Borders stay fainter than anything on top of them.
  final Color mapWater;
  final Color mapLand;
  final Color mapBorder;

  LinearGradient get accentGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentStart, accentEnd],
  );

  static const light = AppSurfaces(
    header: _Palette.surfaceLight,
    nav: _Palette.surfaceLight,
    highlight: Color(0xF2FFFFFF),
    shadow: Color(0x7A8C8470),
    hairline: Color(0x386E695A),
    edge: _Palette.edgeLight,
    track: _Palette.trackLight,
    tick: _Palette.tickLight,
    accentStart: _Palette.tealLight,
    accentEnd: _Palette.tealEndLight,
    onAccent: Colors.white,
    fabStart: _Palette.tealLight,
    fabEnd: _Palette.tealEndLight,
    secondAction: Color(0xFF2B3F5C),
    link: _Palette.tealLight,
    selected: _Palette.surfaceLight,
    warningEdge: _Palette.copper,
    bad: _Palette.vermilion,
    warn: _Palette.copperTextLight,
    ok: _Palette.sage,
    okText: _Palette.okTextLight,
    okSurface: _Palette.okSurfaceLight,
    mapWater: _Palette.mapWaterLight,
    mapLand: _Palette.offWhite,
    mapBorder: _Palette.mapBorderLight,
  );

  static const dark = AppSurfaces(
    header: _Palette.charcoal,
    nav: _Palette.surfaceDark,
    highlight: Color(0x11FFFFFF),
    shadow: Color(0x80000000),
    hairline: Color(0x12FFFFFF),
    edge: _Palette.edgeDark,
    track: _Palette.trackDark,
    tick: _Palette.inkMediumDark,
    accentStart: _Palette.tealDark,
    accentEnd: _Palette.tealEndDark,
    onAccent: _Palette.charcoal,
    fabStart: _Palette.tealDark,
    fabEnd: _Palette.tealDark,
    secondAction: Color(0xFF354250),
    link: _Palette.tealDark,
    selected: Color(0xFF2D3B4A),
    warningEdge: _Palette.copperDark,
    bad: _Palette.vermilionDark,
    warn: _Palette.copperDark,
    ok: _Palette.sageDark,
    okText: _Palette.sageDark,
    okSurface: _Palette.okSurfaceDark,
    mapWater: _Palette.charcoal,
    mapLand: _Palette.mapLandDark,
    mapBorder: _Palette.mapBorderDark,
  );

  /// Behind the cards above the currency tabs, the same in light and dark mode:
  /// white text clears 4.5:1 over the whole of either.
  static const lapsedGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [_Palette.vermilion, _Palette.vermilionDeep],
  );
  static const dueSoonGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [_Palette.copper, _Palette.copperDeep],
  );
  static const heroShadow = Color(0x730B1117);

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
