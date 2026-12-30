import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../domain/currency/applicable_rules.dart';
import '../../domain/currency/currency_rule_loader.dart';
import '../../domain/currency/rule_set_summary.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/pilot_record/licence_order.dart';
import '../aerodromes/aerodromes_screen.dart';
import '../aircraft/aircraft_list_screen.dart';
import '../currency/rule_asset_paths.dart';
import '../io/amc1_fcl050_export_screen.dart';
import '../io/export_screen.dart';
import '../io/import_screen.dart';
import '../../io/export_formats.dart';
import '../../io/supported_import_formats.dart';
import '../jurisdiction_display.dart';
import '../preferences/app_preferences.dart';
import '../providers/aircraft_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../sync/sync_controller.dart';
import '../sync/sync_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'about_logbook_screen.dart';
import 'backup_screen.dart';
import 'pilot_record_screen.dart';
import 'privacy_screen.dart';
import 'starting_totals_screen.dart';
import '../welcome/welcome_screen.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/brand.dart';
import '../widgets/neu.dart';
import '../widgets/neu_dropdown.dart';
import '../widgets/adaptive.dart';
import '../site/site_page_body.dart';
import '../site/site_footer.dart';

/// Settings screen (#62): the pilot's own licences, display preferences and
/// the way in to every data screen. Preferences are persisted via
/// `shared_preferences` (see `app_preferences.dart`); everything else reads
/// the on-device database.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  RuleSetSummary? _ruleSetSummary;
  PackageInfo? _packageInfo;
  late final CalendarDate _today;

  @override
  void initState() {
    super.initState();
    _today = CalendarDate.fromUtcInstant(
      UtcInstant.fromDateTime(DateTime.now().toUtc()),
    );
    _load();
  }

  Future<void> _load() async {
    // `cache: false` — see `NewFlightScreen._loadJurisdictions`'s own note.
    final results = await Future.wait([
      for (final path in ruleAssetPaths)
        rootBundle.loadString(path, cache: false),
    ]);
    final loader = CurrencyRuleLoader.fromYaml(results);
    final ruleSetSummary = summarizeRuleSet(loader.allInForce(_today));
    final packageInfo = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _ruleSetSummary = ruleSetSummary;
      _packageInfo = packageInfo;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ruleSetSummary = _ruleSetSummary;
    final packageInfo = _packageInfo;
    final profile = ref.watch(pilotProfileProvider).value;
    final ratings = ref.watch(heldRatingsProvider).value ?? const [];
    final licences = ref.watch(licencesProvider).value ?? const [];
    final flights = ref.watch(allFlightRecordsProvider).value;
    final aerodromesLabel = flights == null
        ? 'Loading…'
        : '${{for (final f in flights) ...f.flight.route}.length} visited';
    if (ruleSetSummary == null || packageInfo == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    void open(Widget screen) =>
        Navigator.of(context).push<void>(AppPageRoute(builder: (_) => screen));

    final holderName = profile?.holderName;
    // The website lists the data screens beside this one.
    final listedBeside = SettingsMenu.isShown(context);
    // Beside each other on a tablet on its side, otherwise one after the other.
    final halves = [
      <Widget>[
        const _Section('LICENCES · PRIORITY ORDER'),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
          child: Text(
            'Currency pages, flight detail and the entry form list '
            'your licences in this order. The first is your primary '
            'licence, which the Logbook and Totals start from.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
          ),
        ),
        for (final (index, licence) in licences.indexed)
          _LicenceRow(
            position: index + 1,
            jurisdictionId: licence.jurisdictionId,
            summary: switch (ratingSummary(ratings, licence.jurisdictionId)) {
              '' => 'No ratings yet',
              final summary => summary,
            },
            onTap: () => open(const PilotRecordScreen()),
            onMoveUp: index == 0
                ? null
                : () => _moveLicence(licences, index, up: true),
            onMoveDown: index == licences.length - 1
                ? null
                : () => _moveLicence(licences, index, up: false),
          ),
        AddAnotherLicence(licences: licences),
        if (!listedBeside) ...[
          const SizedBox(height: 12),
          _Row(
            title: 'Your details, ratings and medicals',
            onTap: () => open(const PilotRecordScreen()),
          ),
        ],
        const _Section('DISPLAY'),
        const _ThemeRow(),
        const _TimeDisplayRow(),
        const _DateFormatRow(),
      ],
      <Widget>[
        if (!listedBeside) ...[
          const _Section('DATA'),
          _Row(
            title: 'Starting totals',
            subtitle: switch (ref.watch(startingTotalsProvider)) {
              AsyncData(value: final starting?) =>
                '${starting.totalTime.text} up to '
                    '${context.dateFormat.format(starting.upTo)}',
              AsyncData() => 'Carry over hours from a paper logbook',
              AsyncError() => 'Could not load',
              _ => 'Loading…',
            },
            onTap: () => open(const StartingTotalsScreen()),
          ),
          _Row(
            title: 'Aircraft',
            subtitle: _aircraftLabel(ref.watch(aircraftRecordsProvider)),
            onTap: () => open(const AircraftListScreen()),
          ),
          _Row(
            title: 'Aerodromes',
            subtitle: aerodromesLabel,
            onTap: () => open(const AerodromesScreen()),
          ),
          _Row(
            title: 'Import',
            subtitle:
                '$supportedImportFormatsLabel · preview before '
                'applying',
            onTap: () => open(const ImportScreen()),
          ),
          _Row(
            title: 'Export',
            subtitle:
                '$faaCsvExportFormatLabel CSV · range-scoped, warns '
                'about overlap',
            onTap: () => open(const ExportScreen()),
          ),
          _Row(
            title: 'Print logbook (AMC1 FCL.050)',
            subtitle: 'PDF, all dates or a range, locks what it exports',
            onTap: () => open(const Amc1Fcl050ExportScreen()),
          ),
          _Row(
            title: 'Back up and restore',
            subtitle: lastBackupLabel(
              context,
              ref.watch(backupTimesProvider).saved,
            ),
            onTap: () => open(const BackupScreen()),
          ),
          if (ref.watch(syncAddressProvider) != null)
            _Row(
              title: 'Syncing',
              subtitle: syncLabel(context, ref.watch(syncControllerProvider)),
              onTap: () => open(const SyncScreen()),
            ),
          _Row(
            title: 'Privacy and your data',
            subtitle: 'What is stored, export it all, erase it all',
            onTap: () => open(const PrivacyScreen()),
          ),
          // #60: history is reached per flight, from a committed
          // flight's detail screen. There is no "every flight's
          // history in one place" screen to link to.
          const _Row(
            title: 'Revision history',
            subtitle: 'Open an exported flight, then tap its history',
          ),
        ],
        const _Section('ABOUT'),
        if (!listedBeside) ...[
          _Row(
            title: 'Welcome guide',
            subtitle: 'Set up your logbook, and where to find things',
            onTap: () => open(const WelcomeScreen()),
          ),
          _Row(
            title: 'What the app can and can’t do',
            subtitle: 'Your responsibility, and the rules it checks',
            onTap: () => open(const AboutLogbookScreen()),
          ),
        ],
        _Row(
          title: 'Rule set in use',
          subtitle:
              '${ruleSetSummary.total} rules · '
              'EASA ${ruleSetSummary.byJurisdiction['eu.easa.part-fcl'] ?? 0} · '
              'FAA ${ruleSetSummary.byJurisdiction['us.faa.part61'] ?? 0} · '
              'medicals ${ruleSetSummary.medicalCount}',
        ),
        _Row(
          title: 'Version',
          subtitle: '${packageInfo.version} (${packageInfo.buildNumber})',
        ),
      ],
    ];
    return Scaffold(
      body: Column(
        children: [
          TabHeader(
            title: 'Settings',
            trailing: context.isSitePage
                ? null
                : const BrandWordmark(height: 20),
            below: Text(
              [
                if (holderName != null && holderName.isNotEmpty) holderName,
                switch (licences.length) {
                  0 => 'No licences yet',
                  1 => '1 licence',
                  final count => '$count licences',
                },
              ].join(' · '),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
            ),
          ),
          Expanded(
            // Not a lazy list: the whole screen is some twenty short rows.
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 28),
              child: context.hasTwoPanes && !context.isSitePage
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, half) in halves.indexed) ...[
                          if (i > 0) const SizedBox(width: 24),
                          Expanded(child: _column(half)),
                        ],
                      ],
                    )
                  : _column([
                      for (final half in halves) ...half,
                      if (context.isSitePage) const SiteFooter(),
                    ]),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );

  static String _aircraftLabel(AsyncValue<List<AircraftRecord>> records) =>
      records.when(
        data: (records) {
          final active = records.where((r) => !r.aircraft.archived).length;
          final archived = records.length - active;
          return archived == 0
              ? '$active aircraft'
              : '$active aircraft · $archived archived';
        },
        loading: () => 'Loading…',
        error: (_, _) => 'Could not load',
      );

  Future<void> _moveLicence(
    List<Licence> licences,
    int index, {
    required bool up,
  }) async {
    await ref
        .read(licenceRepositoryProvider)
        .reorder(
          moveLicence(
            [for (final licence in licences) licence.jurisdictionId],
            index,
            up: up,
          ),
        );
    ref.invalidate(licencesProvider);
  }
}

const _rowGap = EdgeInsets.only(bottom: 12);

class _Section extends StatelessWidget {
  const _Section(this.label);

  final String label;

  @override
  Widget build(BuildContext context) =>
      SectionCaps(label, padding: const EdgeInsets.fromLTRB(8, 20, 8, 10));
}

/// One line of the list. Without [onTap] it is information only, and shows no
/// chevron: a tappable row implies a destination.
class _Row extends StatelessWidget {
  const _Row({required this.title, this.subtitle, this.onTap});

  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => NeuCard(
    radius: 18,
    margin: _rowGap,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    onTap: onTap,
    child: NeuRowContent(
      title: title,
      subtitle: subtitle,
      chevron: onTap != null,
    ),
  );
}

class _LicenceRow extends StatelessWidget {
  const _LicenceRow({
    required this.position,
    required this.jurisdictionId,
    required this.summary,
    required this.onTap,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final int position;
  final String jurisdictionId;
  final String summary;
  final VoidCallback onTap;

  /// Null at the end the licence cannot move past.
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final label = jurisdictionLabels[jurisdictionId] ?? jurisdictionId;
    return NeuCard(
      radius: 18,
      margin: _rowGap,
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      onTap: onTap,
      child: Row(
        children: [
          SizedBox.square(
            dimension: 28,
            child: NeuWell(
              child: Center(
                child: Text(
                  '$position',
                  style: AppMonoText.value(
                    Theme.of(context).colorScheme.primary,
                    size: 13,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: NeuRowContent(
              title: label,
              subtitle: summary,
              isAuthority: true,
            ),
          ),
          const SizedBox(width: 8),
          NeuIconButton(
            icon: Icons.arrow_upward,
            tooltip: 'Move $label up',
            size: 40,
            onPressed: onMoveUp,
          ),
          const SizedBox(width: 10),
          NeuIconButton(
            icon: Icons.arrow_downward,
            tooltip: 'Move $label down',
            size: 40,
            onPressed: onMoveDown,
          ),
        ],
      ),
    );
  }
}

/// The card of one display preference: its name, the choice, then a line on
/// what the choice means.
class _PreferenceCard extends StatelessWidget {
  const _PreferenceCard({
    required this.title,
    required this.child,
    required this.below,
    this.aside,
  });

  final String title;
  final String? aside;
  final Widget child;
  final Widget below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NeuCard(
      radius: 18,
      margin: _rowGap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              if (aside case final aside?)
                Text(
                  aside,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: context.inkTiers.muted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          child,
          const SizedBox(height: 9),
          below,
        ],
      ),
    );
  }
}

class _ThemeRow extends ConsumerWidget {
  const _ThemeRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final mode = ref.watch(themeModeProvider);
    final note = switch (mode) {
      ThemeMode.system =>
        'Following the device — twilight palette after sunset if it uses one.',
      ThemeMode.dark => 'Always dark, whatever the device is set to.',
      ThemeMode.light => 'Always light, whatever the device is set to.',
    };

    return _PreferenceCard(
      title: 'Theme',
      below: Text(
        note,
        style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
      ),
      child: NeuSegmented<ThemeMode>(
        value: mode,
        expand: true,
        options: const {
          ThemeMode.light: 'Light',
          ThemeMode.dark: 'Dark',
          ThemeMode.system: 'System',
        },
        onChanged: (m) => ref.read(themeModeProvider.notifier).set(m),
      ),
    );
  }
}

class _TimeDisplayRow extends ConsumerWidget {
  const _TimeDisplayRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preference = ref.watch(timeDisplayProvider);
    return _PreferenceCard(
      title: 'Time display',
      aside: 'stored in UTC either way',
      below: Text(
        _clockSample(preference),
        style: AppMonoText.value(context.inkTiers.muted, size: 12.5),
      ),
      child: NeuSegmented<TimeDisplayPreference>(
        value: preference,
        expand: true,
        options: const {
          TimeDisplayPreference.localWithUtc: 'Local, UTC echo',
          TimeDisplayPreference.utcOnly: 'UTC only',
        },
        onChanged: (p) => ref.read(timeDisplayProvider.notifier).set(p),
      ),
    );
  }

  /// Previews the *device's own current* offset via plain `DateTime`
  /// (`.timeZoneName`/`.timeZoneOffset` need no timezone database for "right
  /// now") — never a stored flight instant resolved against a named zone,
  /// which is the historical-lookup case CLAUDE.md reserves for M4.
  String _clockSample(TimeDisplayPreference preference) {
    final now = DateTime.now();
    final utc = now.toUtc();
    final utcLabel =
        '${utc.hour.toString().padLeft(2, '0')}'
        '${utc.minute.toString().padLeft(2, '0')}Z';
    if (preference == TimeDisplayPreference.utcOnly) {
      return utcLabel;
    }
    final localLabel =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')} ${now.timeZoneName}';
    return '$localLabel · $utcLabel';
  }
}

/// A menu rather than a segmented choice: five options don't fit in a row.
class _DateFormatRow extends ConsumerWidget {
  const _DateFormatRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final format = ref.watch(dateFormatProvider);
    return NeuCard(
      radius: 18,
      margin: _rowGap,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: NeuRowContent(
        title: 'Date format',
        subtitle: 'The printed logbook keeps its own',
        trailing: NeuDropdown<AppDateFormat>(
          value: format,
          label: format.pattern,
          options: {
            for (final option in AppDateFormat.values) option: option.pattern,
          },
          onChanged: ref.read(dateFormatProvider.notifier).set,
        ),
      ),
    );
  }
}
