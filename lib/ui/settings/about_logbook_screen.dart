import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/currency/currency_rule_loader.dart';
import '../../domain/model/calendar_date.dart';
import '../currency/not_covered.dart';
import '../jurisdiction_display.dart';
import '../preferences/app_preferences.dart';
import '../providers/currency_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/adaptive.dart';
import '../widgets/neu.dart';

/// #94: what the app is and isn't, and which rules it checks.
///
/// With [onAccepted] it is the page a new pilot reads before the app opens.
/// Changing what it asks the pilot to accept means raising
/// [aboutLogbookVersion], which shows it to everyone once more.
class AboutLogbookScreen extends ConsumerWidget {
  const AboutLogbookScreen({super.key, this.onAccepted});

  final VoidCallback? onAccepted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: context.inkTiers.muted,
    );
    final onAccepted = this.onAccepted;
    Widget heading(String text) =>
        SectionCaps(text, padding: const EdgeInsets.fromLTRB(4, 26, 4, 8));

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (onAccepted == null)
              const PushedScreenBar(title: 'What the app can and can’t do'),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onAccepted != null) ...[
                      const SizedBox(height: 28),
                      Text(
                        'Before you start',
                        style: theme.textTheme.headlineMedium,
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
                    for (final MapEntry(key: id, value: items)
                        in notCovered.entries)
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
                ),
              ),
            ),
            if (onAccepted != null)
              PinnedActions(
                children: [
                  NeuButton(
                    label: 'I understand',
                    style: NeuButtonStyle.accent,
                    onPressed: onAccepted,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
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
  const AboutLogbookGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(aboutLogbookAcceptedProvider)
      ? child
      : ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          // Not opened with a route, which would keep it to this width.
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: readableWidth),
              child: AboutLogbookScreen(
                onAccepted: ref
                    .read(aboutLogbookAcceptedProvider.notifier)
                    .accept,
              ),
            ),
          ),
        );
}
