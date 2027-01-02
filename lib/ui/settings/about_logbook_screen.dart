import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/currency/currency_rule_loader.dart';
import '../../domain/model/calendar_date.dart';
import '../currency/not_covered.dart';
import '../jurisdiction_display.dart';
import '../preferences/app_preferences.dart';
import '../providers/currency_providers.dart';
import '../site/site_page_body.dart';
import '../theme/app_colors.dart';
import '../widgets/adaptive.dart';
import '../widgets/neu.dart';

/// #94: what the app is and isn't, and which rules it checks.
///
/// With [onAccepted] it is the page a new pilot reads before the app opens, and
/// can be accepted only once its end has been on the screen. Changing what it
/// asks the pilot to accept means raising [aboutLogbookVersion], which shows it
/// to everyone once more.
class AboutLogbookScreen extends ConsumerStatefulWidget {
  const AboutLogbookScreen({super.key, this.onAccepted});

  final VoidCallback? onAccepted;

  @override
  ConsumerState<AboutLogbookScreen> createState() => _AboutLogbookScreenState();
}

class _AboutLogbookScreenState extends ConsumerState<AboutLogbookScreen> {
  /// The empty space below the last line. A screen reader stops scrolling once
  /// that line shows, so the page has been read by then.
  static const _spaceBelow = 40.0;

  final _text = GlobalKey();

  /// Stays true once the end was reached, wherever the pilot scrolls next.
  bool _reachedEnd = false;

  void _checkEnd() {
    if (_reachedEnd || !mounted || widget.onAccepted == null) return;
    // The list of rules is last, and the page is short until it has loaded.
    final rules = ref.read(currencyRuleLoaderProvider);
    if (!rules.hasValue && !rules.hasError) return;
    final text = _text.currentContext;
    final position = text == null ? null : Scrollable.maybeOf(text)?.position;
    if (position == null || !position.hasContentDimensions) return;
    // Also true where everything fits, and there is nothing to scroll.
    // The extra pixel is for text whose height isn't a whole number.
    if (position.extentAfter > _spaceBelow + 1) return;
    setState(() => _reachedEnd = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: context.inkTiers.muted,
    );
    final onAccepted = widget.onAccepted;
    // For rules that load without changing what can be scrolled.
    if (onAccepted != null && !_reachedEnd) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkEnd());
    }
    Widget heading(String text) =>
        SectionCaps(text, padding: const EdgeInsets.fromLTRB(4, 26, 4, 8));

    final text = Column(
      key: _text,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onAccepted != null) ...[
          const SizedBox(height: 28),
          Text(
            'Before you start',
            style: context.isSitePage
                ? sitePageTitle(context)
                : theme.textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
        ],
        Text(
          'You stay responsible for your logbook and for deciding '
          'whether you may fly. The app works out totals and '
          'currency from what you enter, and it can be wrong or '
          'incomplete. Check anything you rely on against the '
          'regulation.',
          style: muted,
        ),
        heading('YOUR OFFICIAL RECORD'),
        Text(
          'The record to show an authority is the logbook PDF, '
          'printed, signed and dated by you, not the app itself. '
          'Authorities can have their own requirements for '
          'electronic logbooks, so ask yours what it accepts.',
          style: muted,
        ),
        heading('SIGNATURES FROM INSTRUCTORS AND OTHERS'),
        Text(
          'The app doesn’t check signatures. It only records what '
          'you tell it.',
          style: muted,
        ),
        heading('KEEP YOUR PAPER LOGBOOK'),
        Text(
          'Keep the paper logbook you have. Your entries here are '
          'only ${kIsWeb ? 'in this browser' : 'on this device'}, '
          'so save a backup somewhere else regularly: Settings, '
          'then Back up and restore.',
          style: muted,
        ),
        heading('NOT CHECKED BY THE APP'),
        Text(
          'The app says nothing about these on the Currency page. '
          'If one applies to you, keep track of it yourself.',
          style: muted,
        ),
        for (final MapEntry(key: id, value: items) in notCovered.entries)
          _RuleList(jurisdictionId: id, items: items),
        heading('CHECKED BY THE APP'),
        switch (ref.watch(currencyRuleLoaderProvider)) {
          AsyncData(value: final loader) => _CheckedRules(loader),
          AsyncError() => Text(
            'The list of rules could not be loaded.',
            style: muted,
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (onAccepted == null)
              const PushedScreenBar(title: 'What the app can and can’t do'),
            Expanded(
              child: _OnScroll(
                onScroll: _checkEnd,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, _spaceBelow),
                  child: onAccepted == null
                      ? text
                      : _ScrolledByKeys(child: text),
                ),
              ),
            ),
            if (onAccepted != null) ...[
              if (!_reachedEnd)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      'Scroll to the end to continue',
                      // Above the button, which is at the side on a web page.
                      textAlign: context.isSitePage
                          ? TextAlign.end
                          : TextAlign.center,
                      style: muted,
                    ),
                  ),
                ),
              PinnedActions(
                children: [
                  NeuButton(
                    label: 'I understand',
                    style: NeuButtonStyle.accent,
                    onPressed: _reachedEnd ? onAccepted : null,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Lets the arrow, page and space keys scroll [child] from the start. Without
/// it, a pilot who uses only a keyboard could never reach the end.
class _ScrolledByKeys extends StatelessWidget {
  const _ScrolledByKeys({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Shortcuts(
    // On a web page the arrows would move a text selection instead.
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.arrowUp): ScrollIntent(
        direction: AxisDirection.up,
      ),
      SingleActivator(LogicalKeyboardKey.arrowDown): ScrollIntent(
        direction: AxisDirection.down,
      ),
    },
    child: Focus(autofocus: true, includeSemantics: false, child: child),
  );
}

/// Calls [onScroll] when [child] is scrolled, or how far it can be changes.
class _OnScroll extends StatelessWidget {
  const _OnScroll({required this.onScroll, required this.child});

  final VoidCallback onScroll;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollUpdateNotification>(
        onNotification: (_) {
          onScroll();
          return false;
        },
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            onScroll();
            return false;
          },
          child: child,
        ),
      );
}

class _CheckedRules extends StatelessWidget {
  const _CheckedRules(this.loader);

  final CurrencyRuleLoader loader;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final rules = loader.allInForce(CalendarDate(now.year, now.month, now.day));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final id in jurisdictionLabels.keys)
          _RuleList(
            jurisdictionId: id,
            items: {
              for (final rule in rules)
                if (rule.jurisdictionId == id)
                  // A rule written once for every rating of a kind.
                  '${rule.title.replaceAll('{name}', 'Class or type rating')} '
                      '(${rule.citation})',
            }.toList()..sort(),
          ),
      ],
    );
  }
}

class _RuleList extends StatelessWidget {
  const _RuleList({required this.jurisdictionId, required this.items});

  final String jurisdictionId;
  final List<String> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 14),
      Text(
        jurisdictionLabels[jurisdictionId] ?? jurisdictionId,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      for (final item in items)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('•  '),
              Expanded(child: Text(item)),
            ],
          ),
        ),
    ],
  );
}

/// Shows [AboutLogbookScreen] until the pilot has accepted it once, then
/// [child].
class AboutLogbookGate extends ConsumerWidget {
  const AboutLogbookGate({super.key, this.frame, required this.child});

  /// What to show the page in, when not alone on the screen.
  final Widget Function(Widget page)? frame;

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(aboutLogbookAcceptedProvider)) return child;
    final page = AboutLogbookScreen(
      onAccepted: ref.read(aboutLogbookAcceptedProvider.notifier).accept,
    );
    return frame?.call(page) ?? BeforeAppPage(child: page);
  }
}
