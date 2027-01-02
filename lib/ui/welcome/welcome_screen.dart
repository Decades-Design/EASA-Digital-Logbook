import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brand.dart';
import '../../io/supported_import_formats.dart';
import '../aircraft/aircraft_list_screen.dart';
import '../io/import_screen.dart';
import '../jurisdiction_display.dart';
import '../preferences/app_preferences.dart';
import '../providers/aircraft_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../settings/backup_screen.dart';
import '../settings/pilot_record_screen.dart';
import '../settings/starting_totals_screen.dart';
import '../site/site_footer.dart';
import '../site/site_page_body.dart';
import '../sync/sync_controller.dart';
import '../sync/sync_screen.dart';
import '../theme/app_colors.dart';
import '../widgets/adaptive.dart';
import '../widgets/brand.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import '../widgets/tab_icon.dart';

const _welcomeText =
    'A few minutes now, and the app can work out your totals and currency '
    'under each licence you hold or are training for.';

enum _Step { hello, licence, flights, tour }

/// Sets up a new logbook and says where things are, in four short pages. It
/// opens the app's own screens for the work, so nothing is entered in a way the
/// pilot won't meet again.
///
/// With [onFinished] it is what a new pilot sees before the app, and can skip.
/// Without, it was opened from Settings to look at again.
///
/// On the website it is one page to scroll, not four to go through: the
/// browser's Back would leave the site from any of them.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key, this.onFinished});

  final VoidCallback? onFinished;

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  late _Step _step = _isFirstRun
      ? _Step.values.elementAtOrNull(
              ref.read(welcomeProgressProvider).step ?? 0,
            ) ??
            _Step.hello
      : _Step.hello;

  bool get _isFirstRun => widget.onFinished != null;

  void _goTo(_Step step) {
    setState(() => _step = step);
    if (_isFirstRun) {
      ref.read(welcomeProgressProvider.notifier).goTo(step.index);
    }
  }

  void _back() => _goTo(_Step.values[_step.index - 1]);

  void _next() {
    if (_step != _Step.values.last) {
      _goTo(_Step.values[_step.index + 1]);
    } else if (widget.onFinished case final finish?) {
      finish();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _skip() async {
    final skip = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Skip the set-up?'),
        content: const Text(
          'We recommend you don’t. It only takes a few minutes, and Currency '
          'and most of Totals need to know your licence before they can show '
          'anything.\n\n'
          'You can come back to it later: Settings, then Welcome guide.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Skip anyway'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continue set-up'),
          ),
        ],
      ),
    );
    if (skip == true && mounted) widget.onFinished!();
  }

  Future<void> _open(Widget screen) {
    // The website has no steps to have gone through. Without one, a licence
    // added before the page is reloaded would look like an older logbook's.
    if (_isFirstRun && _step == _Step.hello) {
      ref.read(welcomeProgressProvider.notifier).goTo(_Step.licence.index);
    }
    return _push(screen);
  }

  Future<void> _push(Widget screen) =>
      Navigator.of(context).push<void>(AppPageRoute(builder: (_) => screen));

  /// Restoring starts the app again on the backup's licences and flights, which
  /// leaves only the last page to read.
  Future<void> _restore() async {
    final progress = ref.read(welcomeProgressProvider.notifier)
      ..goTo(_Step.tour.index);
    await _push(const BackupScreen());
    if (mounted) progress.goTo(_step.index);
  }

  /// The licences and flights may arrive from the pilot's other devices.
  Future<void> _sync() async {
    await _push(const SyncScreen());
    final licences = await ref.read(licencesProvider.future);
    if (mounted && licences.isNotEmpty) _goTo(_Step.tour);
  }

  Widget _buildWebPage(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyLarge?.copyWith(
      color: context.inkTiers.muted,
    );
    // After a restore there is nothing left to set up.
    final setUp = !_isFirstRun || _step != _Step.tour;
    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    _isFirstRun ? 'Welcome to $appName' : 'Welcome guide',
                    style: sitePageTitle(context),
                  ),
                ),
                if (_isFirstRun && setUp)
                  NeuButton(
                    label: 'Skip set-up',
                    compact: true,
                    onPressed: _skip,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              setUp
                  ? _welcomeText
                  : 'Your logbook is set up. Here is where to find things.',
              style: muted,
            ),
            if (_isFirstRun && setUp) ...[
              const SizedBox(height: 16),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 14,
                runSpacing: 8,
                children: [
                  Text('Have a backup from this app?', style: muted),
                  NeuButton(
                    label: 'Restore it instead',
                    compact: true,
                    onPressed: _restore,
                  ),
                ],
              ),
            ],
            for (final section in [
              if (setUp) ...[
                _YourLicence(open: _open),
                _YourFlights(open: _open),
              ],
              const _Tour(),
            ]) ...[const Divider(height: 65), section],
            if (_isFirstRun) ...[
              const Divider(height: 65),
              NeuButton(
                label: 'Open my logbook',
                style: NeuButtonStyle.accent,
                onPressed: widget.onFinished,
              ),
            ],
            const SiteFooter(margin: 0),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (context.isSitePage) return _buildWebPage(context);
    final first = _step == _Step.values.first;
    final last = _step == _Step.values.last;
    return PopScope(
      // The phone's own Back goes back a page while there is no app behind
      // this to go back to.
      canPop: !_isFirstRun || first,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              if (!_isFirstRun) const PushedScreenBar(title: 'Welcome guide'),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(
                        child: first
                            ? const SizedBox.shrink()
                            : _StepsDone(
                                step: _step.index,
                                of: _Step.values.length - 1,
                              ),
                      ),
                      const SizedBox(width: 12),
                      if (_isFirstRun && !last)
                        TextButton(onPressed: _skip, child: const Text('Skip')),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  // Each page starts at its top.
                  key: ValueKey(_step),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  child: switch (_step) {
                    _Step.hello => _Hello(
                      onRestore: _isFirstRun ? _restore : null,
                      onSync:
                          _isFirstRun && ref.watch(syncAddressProvider) != null
                          ? _sync
                          : null,
                    ),
                    _Step.licence => _YourLicence(open: _open),
                    _Step.flights => _YourFlights(open: _open),
                    _Step.tour => const _Tour(),
                  },
                ),
              ),
              PinnedActions(
                children: [
                  if (!first) NeuButton(label: 'Back', onPressed: _back),
                  NeuButton(
                    label: switch (_step) {
                      _Step.hello => 'Get started',
                      _Step.tour when _isFirstRun => 'Open my logbook',
                      _Step.tour => 'Done',
                      _ => 'Next',
                    },
                    style: NeuButtonStyle.accent,
                    onPressed: _next,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lines or cards one under another, or on a web page side by side, as many as
/// fit and each row as tall as its tallest.
class _Grid extends StatelessWidget {
  const _Grid({required this.children, this.gap = 0});

  final List<Widget> children;

  /// Between cards. Lines bring their own space.
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (!context.isSitePage) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: children,
      );
    }
    final between = gap == 0 ? 24.0 : gap;
    final narrowest = MediaQuery.textScalerOf(context).scale(230);
    // Four in rows of three would leave one alone.
    final most = children.length == 4 ? 2 : 3;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            ((constraints.maxWidth + between) ~/ (narrowest + between)).clamp(
              1,
              most,
            );
        return Column(
          spacing: gap,
          children: [
            for (var row = 0; row < children.length; row += columns)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: between,
                  children: [
                    for (var i = row; i < row + columns; i++)
                      Expanded(
                        child: children.elementAtOrNull(i) ?? const SizedBox(),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StepsDone extends StatelessWidget {
  const _StepsDone({required this.step, required this.of});

  final int step;
  final int of;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Step $step of $of',
    child: Row(
      children: [
        for (var i = 1; i <= of; i++) ...[
          if (i > 1) const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 5,
              decoration: BoxDecoration(
                color: i <= step
                    ? context.surfaces.accentStart
                    : context.surfaces.track,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// The title and opening line of a page, then what is on it.
class _Page extends StatelessWidget {
  const _Page({
    required this.title,
    required this.text,
    required this.children,
  });

  final String title;
  final String text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSite = context.isSitePage;
    final opening = [
      Semantics(
        header: true,
        child: Text(
          title,
          style: onSite
              ? theme.textTheme.displaySmall
              : theme.textTheme.headlineMedium,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: context.inkTiers.muted,
        ),
      ),
    ];
    if (onSite && context.isTablet) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 250,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: opening,
            ),
          ),
          const SizedBox(width: 40),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [...opening, const SizedBox(height: 20), ...children],
    );
  }
}

/// Something in front of a title and a line about it.
class _Line extends StatelessWidget {
  const _Line({
    required this.leading,
    required this.title,
    required this.detail,
  });

  final Widget leading;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 28,
          child: Align(alignment: Alignment.topLeft, child: leading),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: NeuRowContent(title: title, subtitle: detail),
        ),
      ],
    ),
  );
}

class _Hello extends StatelessWidget {
  const _Hello({required this.onRestore, required this.onSync});

  final VoidCallback? onRestore;
  final VoidCallback? onSync;

  @override
  Widget build(BuildContext context) {
    Widget number(int number) => Text(
      '$number',
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(color: context.surfaces.link),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const BrandWordmark(height: 44),
        const SizedBox(height: 28),
        _Page(
          title: 'Welcome',
          text: _welcomeText,
          children: [
            NeuCard(
              padding: const EdgeInsets.fromLTRB(18, 9, 18, 9),
              child: Column(
                children: [
                  _Line(
                    leading: number(1),
                    title: 'Add your licences',
                    detail: 'With your ratings and medical',
                  ),
                  _Line(
                    leading: number(2),
                    title: 'Bring in your flying so far',
                    detail: 'From another app or a paper logbook',
                  ),
                  _Line(
                    leading: number(3),
                    title: 'See where things are',
                    detail: 'A one-page tour',
                  ),
                ],
              ),
            ),
            if (onSync case final sync?) ...[
              const SizedBox(height: 16),
              NeuCard(
                onTap: sync,
                child: const NeuRowContent(
                  title: 'I use the app on another device',
                  subtitle: 'Sign in, and your logbook comes to this one',
                  chevron: true,
                ),
              ),
            ],
            if (onRestore case final restore?) ...[
              const SizedBox(height: 16),
              NeuCard(
                onTap: restore,
                child: const NeuRowContent(
                  title: 'I have a backup from this app',
                  subtitle: 'Restore it instead of setting up again',
                  chevron: true,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _YourLicence extends ConsumerWidget {
  const _YourLicence({required this.open});

  final Future<void> Function(Widget screen) open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final licences = ref.watch(licencesProvider).value ?? const [];
    final hasProfile = ref.watch(pilotProfileProvider).value != null;
    // Ratings go on a licence that is held, so a student has none to add.
    final asksRatings = licences.isEmpty || licences.any((l) => l.held);
    final hasRatings = ref.watch(heldRatingsProvider).value?.isNotEmpty;
    final hasMedical = ref.watch(medicalCertificatesProvider).value?.isNotEmpty;

    Widget item(bool? done, String title, String detail) => _Line(
      leading: Icon(
        done ?? false ? Icons.check_circle : Icons.circle_outlined,
        size: 22,
        color: done ?? false ? context.surfaces.link : context.inkTiers.faint,
        semanticLabel: done ?? false ? 'Added' : 'Not added yet',
      ),
      title: title,
      detail: detail,
    );

    return _Page(
      title: 'Your licences',
      text:
          'These decide which rules the app checks. It covers '
          '${jurisdictionShortLabels.values.join(' and ')} licences.',
      children: [
        NeuCard(
          padding: const EdgeInsets.fromLTRB(18, 9, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Grid(
                children: [
                  item(
                    hasProfile,
                    'Name and date of birth',
                    'How long a medical lasts depends on your age',
                  ),
                  item(
                    licences.isNotEmpty,
                    'Licence',
                    licences.isEmpty
                        ? 'The one you hold or are training for. With more than '
                              'one, add your main one first'
                        : [
                            for (final licence in licences)
                              jurisdictionLabels[licence.jurisdictionId] ??
                                  licence.jurisdictionId,
                          ].join(', '),
                  ),
                  if (asksRatings)
                    item(
                      hasRatings,
                      'Ratings',
                      'Class, type, night, instrument and others',
                    ),
                  item(hasMedical, 'Medical', 'Class and date of examination'),
                ],
              ),
              const SizedBox(height: 10),
              NeuButton(
                label: licences.isEmpty
                    ? 'Add your details'
                    : hasProfile &&
                          (!asksRatings || hasRatings == true) &&
                          hasMedical == true
                    ? 'Change your details'
                    : 'Add the rest',
                style: licences.isEmpty
                    ? NeuButtonStyle.dark
                    : NeuButtonStyle.soft,
                onPressed: () => open(const PilotRecordScreen()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _YourFlights extends ConsumerWidget {
  const _YourFlights({required this.open});

  final Future<void> Function(Widget screen) open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incomplete = ref.watch(incompleteFlightsProvider).value?.length ?? 0;
    final flights =
        (ref.watch(allFlightRecordsProvider).value?.length ?? 0) + incomplete;
    final starting = ref.watch(startingTotalsProvider).value;
    final aircraft = ref.watch(aircraftRecordsProvider).value?.length ?? 0;

    Widget row(String title, String subtitle, Widget screen) => NeuCard(
      onTap: () => open(screen),
      child: NeuRowContent(title: title, subtitle: subtitle, chevron: true),
    );

    return _Page(
      title: 'Your flying so far',
      text:
          'Use whichever fits you. If you are starting a new logbook, go '
          'straight on.',
      children: [
        _Grid(
          gap: 14,
          children: [
            row(
              'Import from another app',
              flights == 0
                  ? '$supportedImportFormatsLabel. You see every flight before '
                        'anything is saved'
                  : [
                      '${flights == 1 ? '1 flight' : '$flights flights'} in your '
                          'logbook',
                      if (incomplete > 0)
                        '$incomplete ${incomplete == 1 ? 'needs' : 'need'} '
                            'information',
                    ].join(' · '),
              const ImportScreen(),
            ),
            row(
              'Carry over a paper logbook',
              starting == null
                  ? 'Enter its totals, without typing in every flight'
                  : '${starting.totalTime.text} up to '
                        '${context.dateFormat.format(starting.upTo)}',
              const StartingTotalsScreen(),
            ),
            row(
              'Add your aircraft',
              aircraft == 0
                  ? 'An import adds its own. You can also add one while logging a '
                        'flight'
                  : '$aircraft aircraft',
              const AircraftListScreen(),
            ),
          ],
        ),
      ],
    );
  }
}

class _Tour extends StatelessWidget {
  const _Tour();

  @override
  Widget build(BuildContext context) {
    final color = context.surfaces.link;
    final onSite = context.isWebsite;
    return _Page(
      title: 'Where things are',
      text: onSite
          ? 'You find all of this in the menu at the top.'
          : context.isTablet
          ? 'Everything is in the bar on the left.'
          : 'Everything is in the bar at the bottom.',
      children: [
        NeuCard(
          padding: const EdgeInsets.fromLTRB(18, 9, 18, 9),
          child: _Grid(
            children: [
              _Line(
                leading: Icon(Icons.add_circle, size: 24, color: color),
                title: 'New flight',
                detail: onSite
                    ? 'Log a flight or a simulator session'
                    : 'The + button logs a flight or a simulator session',
              ),
              _Line(
                leading: TabIcon(TabGlyph.lines, color: color),
                title: 'Logbook',
                detail: 'Everything you logged, newest first, with search',
              ),
              _Line(
                leading: TabIcon(TabGlyph.ring, color: color),
                title: 'Currency',
                detail: 'What you are current for under each licence, and why',
              ),
              _Line(
                leading: TabIcon(TabGlyph.bars, color: color),
                title: 'Totals',
                detail: onSite
                    ? 'Your hours, by period and by licence'
                    : 'Your hours, and your progress towards the next licence',
              ),
              if (onSite)
                _Line(
                  leading: Icon(Icons.flag_outlined, size: 24, color: color),
                  title: 'Progress',
                  detail: 'How far you are towards your next licence',
                ),
              _Line(
                leading: TabIcon(TabGlyph.sliders, color: color),
                title: 'Settings',
                detail:
                    'Licences, aircraft, import, printing, backups and this '
                    'guide',
              ),
            ],
          ),
        ),
        const SectionCaps(
          'GOOD TO KNOW',
          padding: EdgeInsets.fromLTRB(4, 26, 4, 6),
        ),
        const _Grid(
          children: [
            _Line(
              leading: Icon(Icons.save_outlined, size: 22),
              title: 'Save backups',
              detail:
                  'Your logbook is only ${kIsWeb ? 'in this browser' : 'on this device'}. '
                  'Settings, then Back up and restore',
            ),
            _Line(
              leading: Icon(Icons.help_outline, size: 22),
              title: 'Some imported flights need information',
              detail:
                  'The app asks you for what the file didn’t say, rather than '
                  'guessing. The Logbook lists them',
            ),
            _Line(
              leading: Icon(Icons.lock_outline, size: 22),
              title: 'Printing locks a flight',
              detail:
                  'You can still correct it after it was in a logbook PDF, but its '
                  'history keeps what it said before',
            ),
            _Line(
              leading: Icon(Icons.mail_outline, size: 22),
              title: 'Found a problem, or have an idea?',
              detail: 'Tell us: Settings, then Send feedback',
            ),
          ],
        ),
      ],
    );
  }
}

/// Shows [WelcomeScreen] on a new install until the pilot has finished or
/// skipped it, then [child].
class WelcomeGate extends ConsumerStatefulWidget {
  const WelcomeGate({super.key, this.frame, required this.child});

  /// What to show the guide in, when not alone on the screen.
  final Widget Function(Widget page)? frame;

  final Widget child;

  @override
  ConsumerState<WelcomeGate> createState() => _WelcomeGateState();
}

class _WelcomeGateState extends ConsumerState<WelcomeGate> {
  /// Whether what is already in the logbook has been looked at.
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final (:finished, :step) = ref.read(welcomeProgressProvider);
    if (finished) {
      _ready = true;
    } else {
      unawaited(_look(step));
    }
  }

  /// A logbook that was set up before this guide existed needs no welcome. Only
  /// asked on starting, or adding a licence during the guide would end it.
  Future<void> _look(int? step) async {
    var setUp = false;
    try {
      setUp = (await ref.read(licencesProvider.future)).isNotEmpty;
    } catch (_) {
      // The app's own screens say what is wrong.
      setUp = true;
    }
    if (!mounted) return;
    final progress = ref.read(welcomeProgressProvider.notifier);
    if (setUp && step == null) {
      progress.finish();
    } else if (!setUp && step == _Step.tour.index) {
      // Closed while choosing a backup, which was then never restored.
      progress.goTo(_Step.hello.index);
    }
    setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(welcomeProgressProvider);
    if (progress.finished) return widget.child;
    if (!_ready) {
      return ColoredBox(color: Theme.of(context).scaffoldBackgroundColor);
    }
    final guide = WelcomeScreen(
      onFinished: ref.read(welcomeProgressProvider.notifier).finish,
    );
    return widget.frame?.call(guide) ?? BeforeAppPage(child: guide);
  }
}
