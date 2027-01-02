import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/repository/export_record_repository.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../io/export_formats.dart';
import '../logbook/incomplete_flights.dart';
import '../logbook/logbook_filter.dart';
import '../providers/foreflight_export_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/date_format.dart';
import '../entry/widgets/entry_section_label.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'save_file.dart';

/// #70's export screen: a mandatory date range (never inferred — CLAUDE.md's
/// "Export asks which jurisdiction explicitly" spirit applied to a range
/// too), a non-blocking warning when that range overlaps a previously
/// recorded export, then a save-file dialog for the resulting CSV.
///
/// Every complete flight in the range goes in, whether or not a logbook PDF has
/// included it. This file is a copy for another app, not the record asserted to
/// an authority, so exporting it seals nothing (`sealingExportFormats`).
class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key, this.save = saveToFile});

  /// Replaced in tests, which have no save dialog.
  final Future<bool> Function(
    String fileName,
    Uint8List bytes, {
    required String mimeType,
    required String dialogTitle,
  })
  save;

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  // The Logbook filter's dates, if it has any (#64).
  late CalendarDate? _from = ref.read(logbookFilterProvider).from;
  late CalendarDate? _to = ref.read(logbookFilterProvider).to;
  Future<List<ExportRecord>>? _overlapCheck;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _checkOverlap();
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = (isFrom ? _from : _to) ?? _todayAsCalendarDate();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      final date = CalendarDate(picked.year, picked.month, picked.day);
      if (isFrom) {
        _from = date;
      } else {
        _to = date;
      }
      _checkOverlap();
    });
  }

  void _checkOverlap() {
    final from = _from;
    final to = _to;
    _overlapCheck = from == null || to == null || from > to
        ? null
        : ref
              .read(exportRecordRepositoryProvider)
              .findOverlapping(
                format: faaCsvExportFormatLabel,
                from: from,
                to: to,
              );
  }

  CalendarDate _todayAsCalendarDate() {
    final now = DateTime.now();
    return CalendarDate(now.year, now.month, now.day);
  }

  Future<void> _export() async {
    final dateFormat = context.dateFormat;
    final from = _from;
    final to = _to;
    if (from == null || to == null) return;

    setState(() => _exporting = true);
    try {
      final faaProjection = await ref.read(faaProjectionProvider.future);
      final repository = ref.read(flightReadRepositoryProvider);
      final committed = await repository
          .watchFlights(
            projection: faaProjection,
            query: FlightQuery(from: from, to: to),
          )
          .first;
      final drafts = await repository.watchDrafts().first;
      final flights = [
        for (final flight in committed) flight.record,
        for (final record in drafts)
          if (record.flight.logbookDate >= from &&
              record.flight.logbookDate <= to)
            record,
      ]..sort((a, b) => a.flight.logbookOrder.compareTo(b.flight.logbookOrder));

      if (flights.isEmpty) {
        _showMessage(
          'No flights between ${dateFormat.format(from)} '
          'and ${dateFormat.format(to)}.',
        );
        return;
      }

      final csv = buildFaaCsvExport(
        flights: flights,
        faaProjection: faaProjection,
      );
      final fileName = faaCsvExportFilename(from: from, to: to);

      final saved = await widget.save(
        fileName,
        Uint8List.fromList(utf8.encode(csv)),
        mimeType: 'text/csv',
        dialogTitle: 'Save $faaCsvExportFormatLabel export',
      );
      if (!saved) return; // pilot cancelled the save dialog.

      await ref
          .read(exportRecordRepositoryProvider)
          .recordExport(format: faaCsvExportFormatLabel, from: from, to: to);

      _showMessage(
        '${flights.length} ${flights.length == 1 ? 'flight' : 'flights'} '
        'exported to $fileName.',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final from = _from;
    final to = _to;
    final rangeValid = from != null && to != null && from <= to;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PushedScreenBar(title: 'Export to $faaCsvExportFormatLabel'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                children: [
                  const IncompleteFlightsNotice(
                    consequence: 'Left out of this export until filled in.',
                    margin: EdgeInsets.only(bottom: 16),
                  ),
                  Text(
                    'Choose a date range to export. Every complete flight in '
                    'it is included. Simulator sessions are left out.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  EntryGrid(
                    children: [
                      for (final isFrom in const [true, false])
                        NeuField(
                          label: isFrom ? 'From' : 'To',
                          onTap: () => _pickDate(isFrom: isFrom),
                          child: Text(switch (isFrom ? from : to) {
                            null => 'Not set',
                            final date => context.dateFormat.format(date),
                          }),
                        ),
                    ],
                  ),
                  if (from != null && to != null && from > to)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'The "From" date must be on or before "To".',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  if (_overlapCheck != null)
                    FutureBuilder<List<ExportRecord>>(
                      future: _overlapCheck,
                      builder: (context, snapshot) {
                        final overlapping = snapshot.data ?? const [];
                        if (overlapping.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: NeuNote(
                            'This range overlaps ${overlapping.length} '
                            'previous export(s) — re-importing this file '
                            'into $faaCsvExportFormatLabel may create '
                            'duplicates there.',
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: PinnedActions(
        children: [
          NeuButton(
            label: 'Export',
            style: NeuButtonStyle.accent,
            busy: _exporting,
            onPressed: (rangeValid && !_exporting) ? _export : null,
          ),
        ],
      ),
    );
  }
}
