import 'package:flutter/material.dart';

import 'neu.dart';
import '../site/site_page_body.dart';
import '../site/site_footer.dart';
import '../theme/app_colors.dart';

/// Turns [PagedTabs] to a page from outside it.
class PagedTabsController {
  final _pages = PageController();

  /// The page shown on the website, which has nothing to swipe.
  final _shown = ValueNotifier(0);

  void show(int index) {
    if (!_pages.hasClients) {
      _shown.value = index;
      return;
    }
    _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void dispose() {
    _pages.dispose();
    _shown.dispose();
  }
}

/// A header that scrolls away, a row of tabs that stays, and one page per tab
/// that can also be swiped sideways. With a single page there is nothing to
/// choose, so the tabs are left out.
///
/// On the website the tabs are links in a row, as wide as their labels, and the
/// page under them is part of the same scroll.
class PagedTabs extends StatefulWidget {
  const PagedTabs({
    super.key,
    required this.controller,
    required this.header,
    required this.tabs,
    required this.pages,
    this.tabFlex,
  });

  /// Owned by the caller, so something in [header] can turn to a page.
  final PagedTabsController controller;
  final Widget header;
  final List<Widget> tabs;

  /// The children of each page's own scrolling list.
  final List<List<Widget>> pages;

  /// Relative tab widths, for labels of very different lengths.
  final List<int>? tabFlex;

  @override
  State<PagedTabs> createState() => _PagedTabsState();
}

class _PagedTabsState extends State<PagedTabs> {
  int _index = 0;

  void _select(int index) => widget.controller.show(index);

  @override
  Widget build(BuildContext context) {
    final count = widget.pages.length;
    if (context.isSitePage) return _site(count);
    final index = _index.clamp(0, count - 1);
    return NestedScrollView(
      headerSliverBuilder: (context, _) => [
        SliverToBoxAdapter(child: widget.header),
        if (count > 1)
          PinnedHeaderSliver(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: NeuWell(
                  radius: 16,
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          flex: widget.tabFlex?[i] ?? 1,
                          child: NeuSegment(
                            selected: i == index,
                            onTap: () => _select(i),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 8,
                            ),
                            // Shrinks rather than overflowing at a large text
                            // size, where the tabs share one phone's width.
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: widget.tabs[i],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
      body: PageView.builder(
        controller: widget.controller._pages,
        onPageChanged: (page) => setState(() => _index = page),
        itemCount: count,
        itemBuilder: (context, page) => ListView(
          key: PageStorageKey(page),
          padding: const EdgeInsets.only(bottom: 56),
          children: widget.pages[page],
        ),
      ),
    );
  }

  Widget _site(int count) => ValueListenableBuilder(
    valueListenable: widget.controller._shown,
    builder: (context, shown, _) {
      final index = shown.clamp(0, count - 1);
      final surfaces = context.surfaces;
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: widget.header),
          if (count > 1)
            PinnedHeaderSliver(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  border: Border(bottom: BorderSide(color: surfaces.hairline)),
                ),
                child: Wrap(
                  spacing: 4,
                  children: [
                    for (var i = 0; i < count; i++)
                      Semantics(
                        selected: i == index,
                        button: true,
                        child: InkWell(
                          onTap: () => _select(i),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  width: 3,
                                  color: i == index
                                      ? surfaces.link
                                      : Colors.transparent,
                                ),
                              ),
                            ),
                            child: widget.tabs[i],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.only(top: 14, bottom: 24),
            sliver: SliverList.list(
              key: ValueKey(index),
              children: widget.pages[index],
            ),
          ),
          const SliverToBoxAdapter(child: SiteFooter()),
        ],
      );
    },
  );
}
