import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../domain/currency/applicable_rules.dart';
import '../../domain/currency/currency_rule_loader.dart';
import '../../domain/currency/rule_set_summary.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/utc_instant.dart';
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
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'pilot_record_screen.dart';
import '../widgets/date_format.dart';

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
    final jurisdictionIds = {for (final r in ratings) r.jurisdictionId};
    final flights = ref.watch(allFlightRecordsProvider).value;
    final aerodromesLabel = flights == null
        ? 'Loading…'
        : '${{for (final f in flights) ...f.flight.route}.length} visited';
    if (ruleSetSummary == null || packageInfo == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverSafeArea(
            bottom: false,
            sliver: SliverToBoxAdapter(
              child: _Header(holderName: profile?.holderName),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              children: [
                const _SectionHeader('LICENCES & AUTHORITIES'),
                for (final id in jurisdictionIds) ...[
                  const _Divider(),
                  _LicenceRow(
                    jurisdictionId: id,
                    summary: ratingSummary(ratings, id),
                    isPrimary: id == profile?.primaryJurisdictionId,
                  ),
                ],
                const _Divider(),
                const _PilotRecordRow(),
                const _SectionHeader('DISPLAY'),
                const _Divider(),
                const _ThemeRow(),
                const _Divider(),
                const _TimeDisplayRow(),
                const _Divider(),
                const _DateFormatRow(),
                const _SectionHeader('DATA'),
                const _Divider(),
                const _AircraftRow(),
                const _Divider(),
                _InertRow(
                  title: 'Aerodromes',
                  subtitle: '$aerodromesLabel · no management screen yet (#63)',
                ),
                const _Divider(),
                const _ImportRow(),
                const _Divider(),
                const _ExportRow(),
                const _Divider(),
                const _Amc1Fcl050ExportRow(),
                const _Divider(),
                // `exportDatabaseBackup`/`isBackupOverdue`
                // (lib/data/database_backup.dart) are real and tested, but
                // nothing calls them from the UI yet.
                const _InertRow(
                  title: 'Backup & encryption',
                  subtitle: 'Not available in the app yet',
                ),
                const _Divider(),
                // #60: the viewer itself is real now, but it's reached per
                // flight (Logbook -> a committed flight's detail screen ->
                // History), not from a global list here — there is no
                // "every flight's history in one place" screen to link to.
                const _InertRow(
                  title: 'Revision history',
                  subtitle: 'Open a committed flight, then tap History',
                ),
                const _SectionHeader('ABOUT'),
                const _Divider(),
                _InertRow(
                  title: 'Rule set in use',
                  subtitle:
                      '${ruleSetSummary.total} rules · '
                      'EASA ${ruleSetSummary.byJurisdiction['eu.easa.part-fcl'] ?? 0} · '
                      'FAA ${ruleSetSummary.byJurisdiction['us.faa.part61'] ?? 0} · '
                      'medicals ${ruleSetSummary.medicalCount}',
                ),
                const _Divider(),
                _InertRow(
                  title: 'Version',
                  subtitle:
                      '${packageInfo.version} (${packageInfo.buildNumber})',
                ),
                const _Divider(),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.holderName});

  final String? holderName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Settings',
            style: theme.textTheme.displaySmall?.copyWith(fontSize: 27),
          ),
          if (holderName case final name?) ...[
            const SizedBox(height: 4),
            Text(
              name,
              style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final ink = context.inkTiers;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: Text(
        label,
        style: AppMonoText.tag(ink.muted).copyWith(letterSpacing: 1.1),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant);
}

/// A plain label/subtitle row with no interaction — for status information
/// that has nowhere to navigate to yet (Import, Backup, Revision history,
/// Rule set, Version). Deliberately not wrapped in an `InkWell`: a tappable
/// row implies a destination, and showing one where nothing happens is a
/// worse signal than a plain info row.
class _InertRow extends StatelessWidget {
  const _InertRow({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    // `SizedBox(width: double.infinity)` -- a bare `Column` has no width
    // opinion of its own and shrink-wraps to its widest child, so without
    // this the whole row centres in its parent `Column` instead of sitting
    // flush left (regression: every _InertRow rendered centred on-device).
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportRow extends StatelessWidget {
  const _ImportRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

    return InkWell(
      onTap: () => Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => const ImportScreen())),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Import', style: theme.textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(
                '$supportedImportFormatsLabel · preview before applying',
                style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExportRow extends StatelessWidget {
  const _ExportRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

    return InkWell(
      onTap: () => Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => const ExportScreen())),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Export', style: theme.textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(
                '$faaCsvExportFormatLabel CSV · range-scoped, warns about '
                'overlap',
                style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Amc1Fcl050ExportRow extends StatelessWidget {
  const _Amc1Fcl050ExportRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

    return InkWell(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const Amc1Fcl050ExportScreen()),
      ),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Print logbook (AMC1 FCL.050)',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                'PDF, range-scoped, seals drafts to committed',
                style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AircraftRow extends ConsumerWidget {
  const _AircraftRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final recordsAsync = ref.watch(aircraftRecordsProvider);
    final subtitle = recordsAsync.when(
      data: (records) {
        final active = records.where((r) => !r.aircraft.archived).length;
        final archived = records.length - active;
        return archived == 0
            ? '$active aircraft'
            : '$active aircraft · $archived archived';
      },
      loading: () => 'Loading…',
      error: (error, stackTrace) => 'Could not load',
    );

    return InkWell(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const AircraftListScreen()),
      ),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Aircraft', style: theme.textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LicenceRow extends StatelessWidget {
  const _LicenceRow({
    required this.jurisdictionId,
    required this.summary,
    required this.isPrimary,
  });

  final String jurisdictionId;
  final String summary;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final scheme = theme.colorScheme;
    final label = jurisdictionLabels[jurisdictionId] ?? jurisdictionId;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  summary,
                  style: theme.textTheme.labelSmall?.copyWith(color: ink.muted),
                ),
              ],
            ),
          ),
          if (isPrimary)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'PRIMARY',
                style: AppMonoText.tag(
                  context.semanticColors.overriddenText,
                ).copyWith(letterSpacing: 0.7),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the pilot's own details, ratings and medicals.
class _PilotRecordRow extends StatelessWidget {
  const _PilotRecordRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const PilotRecordScreen()),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(
          children: [
            Icon(Icons.edit_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Text(
              'Edit profile, licences and medicals',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pill switch generic over any small enum-like value — the same visual
/// pattern as Totals' `_GranularitySwitch`/Aerodromes' `_AeroTabSwitch`,
/// generalised here since this screen uses it twice (Theme, Time display).
class _PillSwitch<T> extends StatelessWidget {
  const _PillSwitch({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in options.entries)
            InkWell(
              onTap: () => onChanged(entry.key),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: entry.key == value ? scheme.surface : null,
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: entry.key == value
                      ? [
                          BoxShadow(
                            color: scheme.onSurface.withValues(alpha: 0.14),
                            blurRadius: 3,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  entry.value,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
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

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Theme', style: theme.textTheme.titleSmall),
              _PillSwitch<ThemeMode>(
                value: mode,
                options: const {
                  ThemeMode.light: 'Light',
                  ThemeMode.dark: 'Dark',
                  ThemeMode.system: 'System',
                },
                onChanged: (m) => ref.read(themeModeProvider.notifier).set(m),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            note,
            style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
          ),
        ],
      ),
    );
  }
}

class _TimeDisplayRow extends ConsumerWidget {
  const _TimeDisplayRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final preference = ref.watch(timeDisplayProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Time display', style: theme.textTheme.titleSmall),
              _PillSwitch<TimeDisplayPreference>(
                value: preference,
                options: const {
                  TimeDisplayPreference.localWithUtc: 'Local, UTC echo',
                  TimeDisplayPreference.utcOnly: 'UTC only',
                },
                onChanged: (p) => ref.read(timeDisplayProvider.notifier).set(p),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'stored in UTC either way',
            style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
          ),
          const SizedBox(height: 4),
          Text(
            _clockSample(preference),
            style: AppMonoText.value(theme.colorScheme.onSurface, size: 13),
          ),
        ],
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

/// A menu rather than a [_PillSwitch]: five options don't fit in a row.
class _DateFormatRow extends ConsumerWidget {
  const _DateFormatRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Date format', style: theme.textTheme.titleSmall),
              DropdownButton<AppDateFormat>(
                value: ref.watch(dateFormatProvider),
                isDense: true,
                underline: const SizedBox.shrink(),
                style: AppMonoText.value(theme.colorScheme.onSurface, size: 13),
                items: [
                  for (final format in AppDateFormat.values)
                    DropdownMenuItem(
                      value: format,
                      child: Text(format.pattern),
                    ),
                ],
                onChanged: (format) {
                  if (format == null) return;
                  ref.read(dateFormatProvider.notifier).set(format);
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'for typing and reading dates; the printed logbook keeps its own',
            style: theme.textTheme.labelSmall?.copyWith(color: ink.faint),
          ),
        ],
      ),
    );
  }
}
