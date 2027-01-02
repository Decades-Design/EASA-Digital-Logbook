import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../data/ulid.dart';
import '../../domain/model/aircraft.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../../io/duplicate_matcher.dart';
import '../../io/import_adapter.dart';
import '../../io/import_pipeline.dart';
import '../entry/missing_facts_label.dart';
import '../logbook/incomplete_flights.dart';
import '../providers/aircraft_providers.dart';
import '../providers/flight_question_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../simulator/session_display.dart';
import '../theme/app_colors.dart';
import '../widgets/adaptive.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'credit_cross_country_screen.dart';

String _formatUtcTime(UtcInstant instant) {
  final d = instant.asUtcDateTime;
  return '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}Z';
}

/// #73's preview step and #75's duplicate surfacing, in one screen: every
/// mappable row from [parseResult] with a per-row skip/import checkbox
/// (defaulting a flagged duplicate to skipped, everything else to
/// imported), every unmappable row shown read-only with its error, and a
/// bulk "skip all duplicates"/"select all" pair for the common case of a
/// wholly overlapping re-import. Nothing is written until "Import" is
/// pressed.
class ImportPreviewScreen extends ConsumerStatefulWidget {
  const ImportPreviewScreen({
    super.key,
    required this.parseResult,
    required this.sourceLabel,
  });

  final ImportParseResult parseResult;
  final String sourceLabel;

  @override
  ConsumerState<ImportPreviewScreen> createState() =>
      _ImportPreviewScreenState();
}

class _ImportPreviewScreenState extends ConsumerState<ImportPreviewScreen> {
  ImportPreview? _preview;
  Set<int> _excludedRowNumbers = {};
  bool _importing = false;
  bool _unreadableRowsAcknowledged = false;
  bool _wheelTimesAreBlockTimes = false;

  /// Flights already in the logbook that this file says were cross-country.
  List<CrossCountryCandidate> _crossCountry = const [];

  Future<void> _findCrossCountry() async {
    final ids = _preview?.crossCountryDuplicateIds ?? const {};
    if (ids.isEmpty) return;
    final found = await ref
        .read(flightRepositoryProvider)
        .importedAsNotPrePlanned(ids);
    final exportedById = {for (final f in found) f.id: f.exported};
    final records = await ref.read(allFlightRecordsProvider.future);
    if (!mounted) return;
    setState(
      () => _crossCountry = [
        for (final record in records)
          if (exportedById[record.id] case final exported?)
            (record: record, exported: exported),
      ],
    );
  }

  Future<void> _creditCrossCountry() async {
    await Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) => CreditCrossCountryScreen(
          candidates: _crossCountry,
          sourceLabel: widget.sourceLabel,
        ),
      ),
    );
    if (mounted) await _findCrossCountry();
  }

  ImportPreview _buildPreview(
    List<FlightRecord> existingFlights,
    List<IncompleteFlightRecord> existingIncomplete,
    List<SimulatorSessionRecord> existingSessions,
  ) {
    final preview = buildImportPreview(
      parseResult: widget.parseResult,
      existingFlights: existingFlights,
      existingIncomplete: existingIncomplete,
      existingSessions: existingSessions,
    );
    // Default a flagged duplicate to skipped, everything else to imported
    // — computed once, the first time the existing-flights data resolves,
    // never recomputed just because the pilot toggled a checkbox.
    _excludedRowNumbers = {
      for (final row in preview.rows)
        if (row.duplicate != null) row.row.sourceRowNumber,
      for (final row in preview.incomplete)
        if (row.duplicate != null) row.row.sourceRowNumber,
      for (final row in preview.sessions)
        if (row.duplicate != null) row.row.sourceRowNumber,
    };
    return preview;
  }

  Future<void> _import(ImportPreview preview) async {
    final selected = [
      for (final row in preview.rows)
        if (!_excludedRowNumbers.contains(row.row.sourceRowNumber)) row.row,
    ];
    final incomplete = [
      for (final row in preview.incomplete)
        if (!_excludedRowNumbers.contains(row.row.sourceRowNumber)) row.row,
    ];
    final sessions = {
      for (final row in preview.sessions)
        if (!_excludedRowNumbers.contains(row.row.sourceRowNumber))
          generateUlid(): row.row,
    };
    if (selected.isEmpty && incomplete.isEmpty && sessions.isEmpty) return;

    setState(() => _importing = true);
    try {
      final imported = await applyImport(
        rows: selected,
        incomplete: incomplete,
        sessions: sessions,
        sourceLabel: widget.sourceLabel,
        aircraftRepository: ref.read(aircraftRepositoryProvider),
        flightRepository: ref.read(flightRepositoryProvider),
        asked: await ref.read(flightQuestionsProvider.future),
      );
      if (!mounted) return;
      // Captured before popping: ScaffoldMessenger.of resolves to the app's
      // single ancestor messenger (above the Navigator), which stays
      // mounted across this pop — the "Undo" SnackBar's own action, and its
      // own follow-up report, both need to post after this screen is gone.
      final messenger = ScaffoldMessenger.of(context);
      final flightRepository = ref.read(flightRepositoryProvider);
      // `true` tells the screen below that the import went through.
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        SnackBar(
          // One with an action stays until dismissed by default.
          persist: false,
          // Long enough to read, and to undo: there is no other way to.
          duration: const Duration(seconds: 10),
          content: Text(
            '${selected.length} flight(s) imported.'
            '${sessions.isEmpty ? '' : ' ${sessions.length} simulator session(s) too.'}'
            '${incomplete.isEmpty ? '' : ' ${incomplete.length} ${incomplete.length == 1 ? 'needs' : 'need'} information: see the Logbook.'}',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                // #73: "reporting the split to the user" — a flight already
                // committed in the meantime is tombstoned, not deleted, so
                // the pilot needs to know both counts, not just "undone".
                final result = await flightRepository.undoImportBatch(
                  imported.batchId,
                  sessionIds: sessions.keys,
                  aircraftIds: imported.addedAircraftIds,
                );
                // Replace the "imported" SnackBar immediately rather than
                // queuing behind its own display duration — the pilot just
                // asked for this outcome, they shouldn't wait ~4s to see it
                // confirmed.
                messenger.hideCurrentSnackBar();
                final removed = sessions.isEmpty ? 'flight(s)' : 'entries';
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      result.tombstonedCommittedCount == 0
                          ? '${result.deletedDraftCount} $removed removed.'
                          : '${result.deletedDraftCount} $removed removed, '
                                '${result.tombstonedCommittedCount} already '
                                'committed $removed tombstoned.',
                    ),
                  ),
                );
              } on StateError {
                // Already undone (e.g. double-tapped) — nothing more to do.
              }
            },
          ),
        ),
      );
    } catch (error, stack) {
      // The entries are written together or not at all.
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nothing was imported. Your logbook is unchanged.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final existingAsync = ref.watch(allFlightRecordsProvider);
    final incompleteAsync = ref.watch(incompleteFlightsProvider);
    final sessionsAsync = ref.watch(simulatorSessionsProvider);
    final needsTimes =
        ref
            .watch(flightQuestionsProvider)
            .value
            ?.contains(FlightQuestion.blockTimes) ??
        true;
    final storedRegistrations = {
      for (final record
          in ref.watch(aircraftRecordsProvider).value ??
              const <AircraftRecord>[])
        registrationKey(record.aircraft.registration),
    };

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Preview import'),
            Expanded(
              child: existingAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stackTrace) => Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Could not check for duplicates: $error',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                data: (existingFlights) {
                  if (incompleteAsync.isLoading || sessionsAsync.isLoading) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (_preview == null) {
                    _preview = _buildPreview(
                      existingFlights,
                      incompleteAsync.value ?? const [],
                      sessionsAsync.value ?? const [],
                    );
                    unawaited(_findCrossCountry());
                  }
                  final parsed = _preview!;
                  final switched = _wheelTimesAreBlockTimes
                      ? parsed.withWheelTimesAsBlockTimes()
                      : parsed;
                  // Waits for the times only where a licence asks for them.
                  final preview = needsTimes
                      ? switched
                      : switched.withTotalsForMissingTimes();
                  return _PreviewBody(
                    preview: preview,
                    // One already stored is used as the pilot has it.
                    newAircraft: {
                      for (final MapEntry(:key, :value)
                          in preview.aircraftNotes.entries)
                        if (!storedRegistrations.contains(registrationKey(key)))
                          key: value,
                    },
                    wheelTimesCount: parsed.wheelTimesCount,
                    wheelTimesAreBlockTimes: _wheelTimesAreBlockTimes,
                    onWheelTimesChanged: (value) =>
                        setState(() => _wheelTimesAreBlockTimes = value),
                    crossCountryCount: _crossCountry.length,
                    onCreditCrossCountry: _creditCrossCountry,
                    excludedRowNumbers: _excludedRowNumbers,
                    importing: _importing,
                    unreadableRowsAcknowledged: _unreadableRowsAcknowledged,
                    onExcludedChanged: (updated) =>
                        setState(() => _excludedRowNumbers = updated),
                    onUnreadableRowsAcknowledgedChanged: (value) =>
                        setState(() => _unreadableRowsAcknowledged = value),
                    onImport: () => _import(preview),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewBody extends StatelessWidget {
  const _PreviewBody({
    required this.preview,
    required this.newAircraft,
    required this.wheelTimesCount,
    required this.wheelTimesAreBlockTimes,
    required this.onWheelTimesChanged,
    required this.crossCountryCount,
    required this.onCreditCrossCountry,
    required this.excludedRowNumbers,
    required this.importing,
    required this.unreadableRowsAcknowledged,
    required this.onExcludedChanged,
    required this.onUnreadableRowsAcknowledgedChanged,
    required this.onImport,
  });

  final ImportPreview preview;

  /// What to check about each aircraft this import adds.
  final Map<String, List<String>> newAircraft;

  /// Entries whose wheel times can stand in for missing block times.
  final int wheelTimesCount;
  final bool wheelTimesAreBlockTimes;
  final ValueChanged<bool> onWheelTimesChanged;

  /// Flights already stored that the file marks as cross-country.
  final int crossCountryCount;
  final VoidCallback onCreditCrossCountry;
  final Set<int> excludedRowNumbers;
  final bool importing;
  final bool unreadableRowsAcknowledged;
  final ValueChanged<Set<int>> onExcludedChanged;
  final ValueChanged<bool> onUnreadableRowsAcknowledgedChanged;
  final VoidCallback onImport;

  int get _selectedCount => [
    for (final r in preview.rows) r.row.sourceRowNumber,
    for (final r in preview.incomplete) r.row.sourceRowNumber,
    for (final r in preview.sessions) r.row.sourceRowNumber,
  ].where((number) => !excludedRowNumbers.contains(number)).length;

  Set<int> get _duplicateRowNumbers => {
    for (final r in preview.rows)
      if (r.duplicate != null) r.row.sourceRowNumber,
    for (final r in preview.incomplete)
      if (r.duplicate != null) r.row.sourceRowNumber,
    for (final r in preview.sessions)
      if (r.duplicate != null) r.row.sourceRowNumber,
  };

  int get _duplicateCount => _duplicateRowNumbers.length;

  void _toggle(int rowNumber, bool selected) {
    final updated = Set<int>.of(excludedRowNumbers);
    if (selected) {
      updated.remove(rowNumber);
    } else {
      updated.add(rowNumber);
    }
    onExcludedChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            '${preview.rows.length + preview.incomplete.length} flight(s) found'
            '${preview.sessions.isNotEmpty ? ' · ${preview.sessions.length} simulator session(s)' : ''}'
            '${preview.incomplete.isNotEmpty ? ' · ${preview.incomplete.length} need information' : ''}'
            '${_duplicateCount > 0 ? ' · $_duplicateCount possible duplicate(s)' : ''}'
            '${preview.errors.isNotEmpty ? ' · ${preview.errors.length} row(s) could not be read' : ''}.',
            style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
          ),
        ),
        if (_duplicateCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => onExcludedChanged(_duplicateRowNumbers),
                  child: const Text('Skip all duplicates'),
                ),
                TextButton(
                  onPressed: () => onExcludedChanged({}),
                  child: const Text('Select all'),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: 6, bottom: 24),
            children: [
              if (crossCountryCount > 0)
                NeuCard(
                  radius: 18,
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  onTap: onCreditCrossCountry,
                  child: NeuRowContent(
                    title: 'Credit cross-country flights',
                    subtitle: crossCountryCount == 1
                        ? '1 flight in your logbook is cross-country in this '
                              'file but not counted as EASA cross-country.'
                        : '$crossCountryCount flights in your logbook are '
                              'cross-country in this file but not counted as '
                              'EASA cross-country.',
                    chevron: true,
                  ),
                ),
              if (wheelTimesCount > 0)
                NeuCard(
                  radius: 18,
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: SwitchListTile(
                    value: wheelTimesAreBlockTimes,
                    onChanged: onWheelTimesChanged,
                    title: const Text('Use wheel times as block times'),
                    subtitle: Text(
                      wheelTimesCount == 1
                          ? '1 flight has wheels off and on times but no block '
                                'times. Turn this on if you logged block times '
                                'there.'
                          : '$wheelTimesCount flights have wheels off and on '
                                'times but no block times. Turn this on if you '
                                'logged block times there.',
                    ),
                  ),
                ),
              if (newAircraft.isNotEmpty) ...[
                const SectionCaps('AIRCRAFT TO CHECK'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                  child: Text(
                    'After the import, open these under Aircraft and correct '
                    'them. Your currency and class ratings depend on them.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                ),
                for (final MapEntry(key: registration, value: notes)
                    in newAircraft.entries)
                  NeuCard(
                    radius: 18,
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 11),
                    child: NeuRowContent(
                      title: registration,
                      subtitle: notes.join('\n'),
                    ),
                  ),
                if (preview.rows.isNotEmpty) const SectionCaps('FLIGHTS'),
              ],
              for (final row in preview.rows)
                _PreviewRowTile(
                  row: row,
                  selected: !excludedRowNumbers.contains(
                    row.row.sourceRowNumber,
                  ),
                  onChanged: (selected) =>
                      _toggle(row.row.sourceRowNumber, selected),
                ),
              if (preview.incomplete.isNotEmpty) ...[
                const SectionCaps('NEEDS INFORMATION'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                  child: Text(
                    'These are imported too, but not counted until you fill '
                    'in what is missing.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                ),
                for (final row in preview.incomplete)
                  _SelectableTile(
                    title: incompleteFlightTitle(context, row.row.flight),
                    subtitle: missingFactsLabel(row.row.missing),
                    notes: row.row.flight.notes,
                    duplicate: row.duplicate,
                    selected: !excludedRowNumbers.contains(
                      row.row.sourceRowNumber,
                    ),
                    onChanged: (selected) =>
                        _toggle(row.row.sourceRowNumber, selected),
                  ),
              ],
              if (preview.sessions.isNotEmpty) ...[
                const SectionCaps('SIMULATOR SESSIONS'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                  child: Text(
                    'These are not counted as flight time. To have them count '
                    "for currency, add the simulator's qualification level "
                    'under Aircraft.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                ),
                for (final row in preview.sessions)
                  _SelectableTile(
                    title:
                        '${context.dateFormat.format(row.row.session.date)} · '
                        '${simulatorLabel(row.row.session.device)}',
                    subtitle: row.row.session.totalTime.text,
                    notes: row.row.reviewNotes,
                    duplicate: row.duplicate,
                    selected: !excludedRowNumbers.contains(
                      row.row.sourceRowNumber,
                    ),
                    onChanged: (selected) =>
                        _toggle(row.row.sourceRowNumber, selected),
                  ),
              ],
              if (preview.errors.isNotEmpty) ...[
                const SectionCaps('ROWS THAT COULD NOT BE READ'),
                for (final error in preview.errors) _ErrorRowTile(error: error),
                CheckboxListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  value: unreadableRowsAcknowledged,
                  onChanged: (value) =>
                      onUnreadableRowsAcknowledgedChanged(value ?? false),
                  title: Text(
                    "I've reviewed the ${preview.errors.length} row(s) "
                    "above that won't be imported",
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ],
          ),
        ),
        PinnedActions(
          children: [
            NeuButton(
              label: preview.sessions.isEmpty
                  ? 'Import $_selectedCount flight(s)'
                  : 'Import $_selectedCount entries',
              style: NeuButtonStyle.accent,
              busy: importing,
              onPressed:
                  (_selectedCount == 0 ||
                      importing ||
                      (preview.errors.isNotEmpty &&
                          !unreadableRowsAcknowledged))
                  ? null
                  : onImport,
            ),
          ],
        ),
      ],
    );
  }
}

class _PreviewRowTile extends StatelessWidget {
  const _PreviewRowTile({
    required this.row,
    required this.selected,
    required this.onChanged,
  });

  final ImportPreviewRow row;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final flight = row.row.flight;
    return _SelectableTile(
      title:
          '${context.dateFormat.format(flight.logbookDate)} · '
          '${row.row.aircraft.registration} · '
          '${flight.route.join(" → ")}',
      subtitle: switch (flight.blockTimes) {
        null => 'Total ${flight.blockTime.text}, no block times',
        (:final off, :final on) =>
          '${_formatUtcTime(off)}–${_formatUtcTime(on)}',
      },
      notes: row.row.reviewNotes,
      duplicate: row.duplicate,
      selected: selected,
      onChanged: onChanged,
    );
  }
}

class _SelectableTile extends StatefulWidget {
  const _SelectableTile({
    required this.title,
    required this.subtitle,
    required this.notes,
    required this.duplicate,
    required this.selected,
    required this.onChanged,
  });

  final String title;
  final String subtitle;

  /// What was filled in, left out or assumed.
  final List<String> notes;
  final DuplicateMatch? duplicate;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  State<_SelectableTile> createState() => _SelectableTileState();
}

class _SelectableTileState extends State<_SelectableTile>
    with AutomaticKeepAliveClientMixin {
  bool _notesShown = false;

  /// Keeps the notes open while the list is scrolled.
  @override
  bool get wantKeepAlive => _notesShown;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final semantic = context.semanticColors;
    final _SelectableTile(
      :title,
      :subtitle,
      :notes,
      :duplicate,
      :selected,
      :onChanged,
    ) = widget;

    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 11),
      padding: const EdgeInsets.fromLTRB(6, 8, 14, 10),
      onTap: () => onChanged(!selected),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(value: selected, onChanged: (v) => onChanged(v ?? false)),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
                ),
                if (duplicate != null) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.currencyWarningSurface,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      duplicate.confidence == DuplicateConfidence.exact
                          ? 'Exact duplicate — ${duplicate.reason}'
                          : 'Possible duplicate — ${duplicate.reason}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: semantic.currencyWarning,
                      ),
                    ),
                  ),
                ],
                if (notes.isNotEmpty)
                  TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () {
                      setState(() => _notesShown = !_notesShown);
                      updateKeepAlive();
                    },
                    child: Text(
                      '${_notesShown ? 'Hide' : 'Show'} ${notes.length} '
                      '${notes.length == 1 ? 'note' : 'notes'} to check',
                    ),
                  ),
                if (_notesShown)
                  for (final note in notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(note, style: theme.textTheme.bodySmall),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorRowTile extends StatelessWidget {
  const _ErrorRowTile({required this.error});

  final ImportRowError error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: colorScheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Row ${error.rowNumber}: ${error.message}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
