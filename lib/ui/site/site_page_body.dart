import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../progress/custom_goal_screen.dart';
import '../settings/about_logbook_screen.dart';
import '../simulator/simulator_session_screen.dart';
import '../theme/app_colors.dart';
import '../widgets/neu.dart';
import 'site_pages.dart';
import 'site_router.dart';
import 'site_shell.dart';

/// The widest the website's content gets, with the margins its cards keep.
const siteWidth = 1232.0;

/// A form in one column, which would be hard to follow any wider.
const _formWidth = 860.0;

/// Marks a screen shown as a page of the website, where the breadcrumbs already
/// lead back. One shown in a dialog still needs a way to close it.
class _OnPage extends InheritedWidget {
  const _OnPage({required this.besideMenu, required super.child});

  final bool besideMenu;

  @override
  bool updateShouldNotify(_OnPage oldWidget) =>
      besideMenu != oldWidget.besideMenu;
}

extension SitePageContext on BuildContext {
  bool get isSitePage => getInheritedWidgetOfExactType<_OnPage>() != null;
}

/// A page's title, larger than a phone's.
TextStyle? sitePageTitle(BuildContext context) =>
    Theme.of(context).textTheme.displayLarge;

/// One page of the website: [screen] in a centred column, below the way back to
/// where it was opened from. In Settings, the list of its pages is beside it.
///
/// The page scrolls as a browser's does, from anywhere in the window and with
/// its scroll bar at the window's edge, though only the column moves.
class SitePageBody extends StatefulWidget {
  const SitePageBody({super.key, required this.screen, required this.child});

  /// Only to tell what is being shown. [child] is what is built.
  final Widget screen;
  final Widget child;

  @override
  State<SitePageBody> createState() => _SitePageBodyState();
}

class _SitePageBodyState extends State<SitePageBody> {
  final _scroll = ScrollController();

  /// Selecting text is for the mouse: the Tab key has nothing to do there.
  final _selection = FocusNode(skipTraversal: true);

  /// Whether there is anything to scroll yet, which a scroll bar that always
  /// shows insists on.
  bool _scrollable = false;

  @override
  void dispose() {
    _scroll.dispose();
    _selection.dispose();
    super.dispose();
  }

  bool get _hasOne => _scroll.positions.length == 1;

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_hasOne) return;
    // Whatever is under the pointer goes first, and the first one takes it.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_hasOne) _scroll.position.pointerScroll(event.scrollDelta.dy);
    });
  }

  bool _onMetrics(ScrollMetricsNotification _) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollable != _hasOne) {
        setState(() => _scrollable = _hasOne);
      }
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final router = SiteScope.maybeOf(context);
    final media = MediaQuery.of(context);
    // Room for the scroll bar on both sides, so the column stays central.
    final room = min(media.size.width, siteWidth);
    final before = SiteScope.beforeOf(context) != null;
    final sidebar =
        router?.section == SiteSection.settings && !before && room >= 1000;
    final width =
        widget.screen is CustomGoalScreen ||
            (before && widget.screen is AboutLogbookScreen) ||
            widget.screen is SimulatorSessionScreen
        ? min(room, _formWidth)
        : room - (sidebar ? SettingsMenu.width : 0);

    final page = _OnPage(
      besideMenu: sidebar,
      child: MediaQuery(
        data: media.copyWith(size: Size(width, media.size.height)),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: PrimaryScrollController(
            controller: _scroll,
            automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
            child: ClipRect(
              child: SelectionArea(focusNode: _selection, child: widget.child),
            ),
          ),
        ),
      ),
    );
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: _onWheel,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: _onMetrics,
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: _scrollable && _hasOne,
            child: Center(
              child: SizedBox(
                width: sidebar ? room : width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (router != null)
                      _Breadcrumbs(
                        trail: router.trail,
                        root: before ? 'Welcome' : null,
                      ),
                    // The other sections' titles bring their own space.
                    if (widget.screen == SiteSection.progress.screen)
                      const SizedBox(height: 18),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (sidebar) SettingsMenu(router: router!),
                          Expanded(child: page),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `Totals › PIC › Flight`. Nothing on a section's own page.
class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.trail, this.root});

  final List<(String, VoidCallback)> trail;

  /// In place of the section's name, where another page stands in for it.
  final String? root;

  @override
  Widget build(BuildContext context) {
    if (trail.length == 1) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.labelLarge;
    final muted = context.inkTiers.muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 14, 16, 0),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (i, (label, open))
              in trail.take(trail.length - 1).indexed) ...[
            Semantics(
              link: true,
              child: InkWell(
                onTap: open,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: Text(
                    i == 0 ? root ?? label : label,
                    style: style?.copyWith(color: context.surfaces.link),
                  ),
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: muted),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Text(trail.last.$1, style: style?.copyWith(color: muted)),
          ),
        ],
      ),
    );
  }
}

/// The pages of Settings, down the side of each of them.
class SettingsMenu extends StatelessWidget {
  const SettingsMenu({super.key, required this.router});

  static const width = 256.0;

  /// Whether the page being built has this beside it.
  static bool isShown(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OnPage>()?.besideMenu ??
      false;

  final SiteRouter router;

  @override
  Widget build(BuildContext context) {
    final current = router.currentConfiguration.pathSegments;
    final here = current.length < 2 ? '' : current[1];
    Widget link(String path, String label) => _SettingsLink(
      label: label,
      selected: path == here,
      onTap: () => unawaited(
        router.go(Uri(path: path.isEmpty ? '/settings' : '/settings/$path')),
      ),
    );
    return SizedBox(
      width: width,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(16, 28, 8, 24),
        child: NeuCard(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              link('', 'Licences and display'),
              for (final (path, label, _) in settingsPages) link(path, label),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsLink extends StatelessWidget {
  const _SettingsLink({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    link: true,
    selected: selected,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Ink(
        decoration: BoxDecoration(
          color: selected
              ? context.surfaces.link.withValues(alpha: 0.12)
              : null,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: selected ? context.surfaces.link : context.inkTiers.medium,
          ),
        ),
      ),
    ),
  );
}
