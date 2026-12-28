import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../widgets/neu.dart';
import 'site_page_body.dart';
import 'site_pages.dart';
import 'site_router.dart';

/// Gives the pages below it their [SiteRouter], and rebuilds those that show
/// where they are when that changes. Dialogs are not below it.
class SiteScope extends InheritedNotifier<SiteRouter> {
  const SiteScope({super.key, required SiteRouter router, required super.child})
    : super(notifier: router);

  static SiteRouter? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SiteScope>()?.notifier;
}

/// The menu across the top, which stays, over the page being read.
class SiteShell extends StatefulWidget {
  const SiteShell({super.key, required this.router});

  final SiteRouter router;

  @override
  State<SiteShell> createState() => _SiteShellState();
}

class _SiteShellState extends State<SiteShell> {
  @override
  void initState() {
    super.initState();
    // The navigator the pages open on is not there until the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.router.start();
    });
  }

  @override
  Widget build(BuildContext context) => SiteScope(
    router: widget.router,
    child: Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          // Where the Tab key starts from. The navigator below would claim that
          // for the page if it came first.
          const Focus(autofocus: true, skipTraversal: true, child: _TopMenu()),
          Expanded(
            child: Listener(
              onPointerDown: (_) => widget.router.forgetPending(),
              // Its own part of the page to a screen reader. A route hides what
              // was drawn before it, which here would be the menu.
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                child: Navigator(
                  key: widget.router.pagesKey,
                  // The Tab key goes through the menu and then the page, as if
                  // they were one. A navigator would keep it to the page.
                  requestFocus: false,
                  routeTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
                  observers: [widget.router.pagesObserver],
                  onGenerateRoute: (_) => PageRouteBuilder<void>(
                    pageBuilder: (_, _, _) => const _Sections(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The sections, each kept as it was left. One is only built once it is first
/// opened, so that the page asked for is not kept waiting by the others.
class _Sections extends StatefulWidget {
  const _Sections();

  @override
  State<_Sections> createState() => _SectionsState();
}

class _SectionsState extends State<_Sections> {
  final _opened = <SiteSection>{};

  @override
  Widget build(BuildContext context) {
    final section = SiteScope.maybeOf(context)!.section;
    _opened.add(section);
    return IndexedStack(
      index: section.index,
      children: [
        for (final each in SiteSection.values)
          _opened.contains(each)
              ? SitePageBody(screen: each.screen, child: each.screen)
              : const SizedBox.shrink(),
      ],
    );
  }
}

class _TopMenu extends StatelessWidget {
  const _TopMenu();

  static const _height = 68.0;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    final router = SiteScope.maybeOf(context)!;
    void open(Uri uri) => unawaited(router.go(uri));
    final wide = MediaQuery.sizeOf(context).width >= 840;
    return Title(
      title: '${router.title} · DigiLog',
      color: Theme.of(context).colorScheme.primary,
      child: Container(
        height: _height,
        decoration: BoxDecoration(
          color: surfaces.nav,
          border: Border(bottom: BorderSide(color: surfaces.hairline)),
          boxShadow: [
            BoxShadow(
              color: surfaces.shadow.withValues(alpha: 0.18),
              offset: const Offset(0, 4),
              blurRadius: 14,
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: siteWidth),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _Logo(onTap: () => open(SiteSection.logbook.uri)),
                    if (wide) ...[
                      const SizedBox(width: 28),
                      Expanded(
                        // Scrolls at a very large text size.
                        child: SingleChildScrollView(
                          primary: false,
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final section in SiteSection.values)
                                _MenuLink(
                                  label: section.label,
                                  selected: section == router.section,
                                  onTap: () => open(section.uri),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ] else
                      const Spacer(),
                    NeuButton(
                      label: 'New flight',
                      style: NeuButtonStyle.accent,
                      compact: true,
                      onPressed: () => open(Uri(path: '/new-flight')),
                    ),
                    if (!wide) ...[
                      const SizedBox(width: 6),
                      PopupMenuButton<SiteSection>(
                        tooltip: 'Menu',
                        icon: const Icon(Icons.menu),
                        initialValue: router.section,
                        position: PopupMenuPosition.under,
                        onSelected: (section) => open(section.uri),
                        itemBuilder: (_) => [
                          for (final section in SiteSection.values)
                            PopupMenuItem(
                              value: section,
                              child: Text(section.label),
                            ),
                        ],
                      ),
                    ],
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

class _Logo extends StatelessWidget {
  const _Logo({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: surfaces.accentGradient,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.flight, size: 19, color: surfaces.onAccent),
            ),
            const SizedBox(width: 10),
            Text('DigiLog', style: Theme.of(context).textTheme.headlineMedium),
          ],
        ),
      ),
    );
  }
}

class _MenuLink extends StatelessWidget {
  const _MenuLink({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return Semantics(
      link: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: _TopMenu._height - 1,
          alignment: Alignment.center,
          padding: const EdgeInsets.fromLTRB(14, 3, 14, 0),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 3,
                color: selected ? surfaces.link : Colors.transparent,
              ),
            ),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: selected ? surfaces.link : context.inkTiers.medium,
            ),
          ),
        ),
      ),
    );
  }
}
