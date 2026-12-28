import 'package:flutter/material.dart';

import '../currency/currency_screen.dart';
import '../entry/new_flight_screen.dart';
import '../logbook/logbook_screen.dart';
import '../settings/settings_screen.dart';
import '../theme/app_colors.dart';
import '../totals/totals_screen.dart';
import '../widgets/adaptive.dart';

/// The four tab destinations plus the "New flight" action live here (#55).
///
/// "New flight" is deliberately not a fifth tab: the mockups and
/// docs/entry-form.md both treat entry as a full-screen flow you're pushed
/// into, not a place you sit. Design 1e settled this precisely — of the
/// three nav shapes explored there, "A — labelled, FAB raised" is the pick:
/// labels stay because a logbook has occasional users, not daily ones (a
/// bare ring icon isn't guessable as "Currency"), and the FAB owns the
/// centre slot so a fifth tab can be added later without displacing it.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

enum _TabGlyph { lines, ring, bars, sliders }

class _AppShellState extends State<AppShell> {
  int _index = 0;

  /// Carries the screens, with their scroll position, page and filters, between
  /// the phone and tablet layouts when a split screen is resized.
  final _screensKey = GlobalKey();

  static const _tabs = [
    (_TabGlyph.lines, 'Logbook'),
    (_TabGlyph.ring, 'Currency'),
    (_TabGlyph.bars, 'Totals'),
    (_TabGlyph.sliders, 'Settings'),
  ];

  static const _screens = [
    LogbookScreen(),
    CurrencyScreen(),
    TotalsScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    final screens = IndexedStack(
      key: _screensKey,
      index: _index,
      children: _screens,
    );
    final newFlight = _NewFlightButton(
      onPressed: () => Navigator.of(
        context,
      ).push<void>(AppPageRoute(builder: (_) => const NewFlightScreen())),
    );
    if (context.isTablet) {
      return Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _NavRail(
              newFlight: newFlight,
              tabs: [
                for (final (i, (glyph, label)) in _tabs.indexed)
                  _NavTabButton(
                    glyph: glyph,
                    label: label,
                    selected: i == _index,
                    onTap: () => setState(() => _index = i),
                  ),
              ],
            ),
            Expanded(
              // The rail has already cleared the left edge.
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                child: screens,
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: screens,
      floatingActionButton: newFlight,
      floatingActionButtonLocation: const _RaisedCentre(),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaces.nav,
          boxShadow: [
            BoxShadow(
              color: surfaces.shadow.withValues(alpha: 0.3),
              offset: const Offset(0, -6),
              blurRadius: 14,
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                for (final (i, (glyph, label)) in _tabs.indexed) ...[
                  Expanded(
                    child: _NavTabButton(
                      glyph: glyph,
                      label: label,
                      selected: i == _index,
                      onTap: () => setState(() => _index = i),
                    ),
                  ),
                  // The FAB's reserved slot: the third of five columns.
                  if (i == 1) const SizedBox(width: 74),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The tabs down the left side of a tablet, where a bar along the bottom would
/// put them far from either hand. "New flight" leads, as it does on a phone.
class _NavRail extends StatelessWidget {
  const _NavRail({required this.newFlight, required this.tabs});

  final Widget newFlight;
  final List<Widget> tabs;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaces.nav,
        border: Border(right: BorderSide(color: surfaces.hairline)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          right: false,
          child: SizedBox(
            width: 92,
            // Scrolls at a large text size on a short window.
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: newFlight),
                  const SizedBox(height: 22),
                  for (final tab in tabs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: tab,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sits the button just proud of the bar's top edge, as in 1e-A, rather than
/// half above it as `centerDocked` does.
class _RaisedCentre extends FloatingActionButtonLocation {
  const _RaisedCentre();

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry geometry) => Offset(
    (geometry.scaffoldSize.width - geometry.floatingActionButtonSize.width) / 2,
    geometry.contentBottom - 6,
  );
}

class _NewFlightButton extends StatelessWidget {
  const _NewFlightButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return Tooltip(
      message: 'New flight',
      child: Semantics(
        button: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [surfaces.fabStart, surfaces.fabEnd],
            ),
            boxShadow: [
              BoxShadow(
                color: surfaces.fabStart.withValues(alpha: 0.6),
                offset: const Offset(0, 6),
                blurRadius: 12,
                spreadRadius: -5,
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox.square(
                dimension: 58,
                child: Icon(Icons.add, size: 28, color: surfaces.onAccent),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTabButton extends StatelessWidget {
  const _NavTabButton({
    required this.glyph,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final _TabGlyph glyph;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final color = selected ? context.surfaces.link : ink.muted;

    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Column(
            // The bar is offered the whole screen and would take it.
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CustomPaint(
                size: const Size.square(22),
                painter: _GlyphPainter(
                  glyph: glyph,
                  color: selected ? color : ink.faint,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: color,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The redesign's own tab icons: plain strokes, matched to the bars, rings and
/// rules used on the screens they open.
class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({required this.glyph, required this.color});

  final _TabGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;
    void line(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), stroke);
    switch (glyph) {
      case _TabGlyph.lines:
        line(2, 5, 20, 5);
        line(2, 11, 20, 11);
        line(2, 17, 13, 17);
      case _TabGlyph.ring:
        canvas.drawCircle(size.center(Offset.zero), 8.5, stroke);
      case _TabGlyph.bars:
        stroke.strokeWidth = 3.4;
        line(4, 15, 4, 18.5);
        line(11, 9, 11, 18.5);
        line(18, 4, 18, 18.5);
      case _TabGlyph.sliders:
        line(2, 6.5, 20, 6.5);
        line(2, 15.5, 20, 15.5);
        canvas.drawCircle(const Offset(8, 6.5), 3.8, fill);
        canvas.drawCircle(const Offset(14, 15.5), 3.8, fill);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
