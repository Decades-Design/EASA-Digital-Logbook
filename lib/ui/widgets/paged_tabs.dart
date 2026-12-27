import 'package:flutter/material.dart';

import 'neu.dart';

/// A header that scrolls away, a row of tabs that stays, and one page per tab
/// that can also be swiped sideways. With a single page there is nothing to
/// choose, so the tabs are left out.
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
  final PageController controller;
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

  void _select(int index) => widget.controller.animateToPage(
    index,
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final count = widget.pages.length;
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
        controller: widget.controller,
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
}
