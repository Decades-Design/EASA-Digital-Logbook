import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/csv_mapping_profile_repository.dart';
import '../../io/generic_csv/generic_csv_adapter.dart';
import '../../io/generic_csv/generic_csv_field.dart';
import '../../io/generic_csv/generic_csv_mapping.dart';
import '../../io/import_adapter.dart';
import '../providers/csv_mapping_profile_providers.dart';
import '../providers/repository_providers.dart';
import 'import_preview_screen.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_toggle_row.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import '../widgets/adaptive.dart';

const Map<GenericCsvField, String> _fieldLabels = {
  GenericCsvField.date: 'Date',
  GenericCsvField.offBlocksTime: 'Off-blocks time',
  GenericCsvField.onBlocksTime: 'On-blocks time',
  GenericCsvField.totalDuration: 'Total duration',
  GenericCsvField.aircraftRegistration: 'Aircraft registration',
  GenericCsvField.aircraftType: 'Aircraft type (optional)',
  GenericCsvField.departure: 'Departure',
  GenericCsvField.destination: 'Destination',
  GenericCsvField.picDuration: 'PIC duration',
  GenericCsvField.sicDuration: 'SIC duration',
  GenericCsvField.dualReceivedDuration: 'Dual received duration',
  GenericCsvField.soloDuration: 'Solo duration',
  GenericCsvField.crossCountryDuration: 'Cross-country duration',
  GenericCsvField.nightDuration: 'Night duration',
  GenericCsvField.dayTakeoffs: 'Day take-offs',
  GenericCsvField.nightTakeoffs: 'Night take-offs',
  GenericCsvField.dayLandings: 'Day landings',
  GenericCsvField.nightLandings: 'Night landings',
  GenericCsvField.remarks: 'Remarks',
};

const Map<CsvDateFormat, String> _dateFormatLabels = {
  CsvDateFormat.isoYmd: 'YYYY-MM-DD',
  CsvDateFormat.usMdy: 'MM/DD/YYYY',
  CsvDateFormat.dmy: 'DD/MM/YYYY',
};

const Map<CsvDurationFormat, String> _durationFormatLabels = {
  CsvDurationFormat.decimalHours: 'Decimal hours (1.5)',
  CsvDurationFormat.hoursMinutes: 'Hours:minutes (1:30)',
};

/// #72's column-mapping step: detects [csv]'s own header row and lets the
/// pilot assign each to a canonical field, choose the date/duration
/// formats explicitly (never guessed), optionally load or save a named
/// mapping profile, then hands the resulting `ImportParseResult` to
/// [ImportPreviewScreen] — the same preview every other format's importer
/// uses.
class GenericCsvMappingScreen extends ConsumerStatefulWidget {
  const GenericCsvMappingScreen({super.key, required this.csv});

  final String csv;

  @override
  ConsumerState<GenericCsvMappingScreen> createState() =>
      _GenericCsvMappingScreenState();
}

class _GenericCsvMappingScreenState
    extends ConsumerState<GenericCsvMappingScreen> {
  late final List<String> _headers = detectCsvHeaders(widget.csv);
  final Map<GenericCsvField, String?> _selection = {
    for (final field in GenericCsvField.values) field: null,
  };
  CsvDateFormat _dateFormat = CsvDateFormat.isoYmd;
  CsvDurationFormat _durationFormat = CsvDurationFormat.hoursMinutes;
  final _nameController = TextEditingController();
  bool _saveForReuse = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _loadProfile(GenericCsvMapping mapping) {
    setState(() {
      for (final field in GenericCsvField.values) {
        _selection[field] = mapping.columnByField[field];
      }
      _dateFormat = mapping.dateFormat;
      _durationFormat = mapping.durationFormat;
      _nameController.text = mapping.name;
    });
  }

  Future<void> _continue() async {
    final missing = [
      for (final field in requiredGenericCsvFields)
        if (_selection[field] == null) _fieldLabels[field]!,
    ];
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Still needs: ${missing.join(', ')}')),
      );
      return;
    }

    final mapping = GenericCsvMapping(
      name: _nameController.text.trim().isEmpty
          ? 'Untitled mapping'
          : _nameController.text.trim(),
      columnByField: {
        for (final entry in _selection.entries)
          if (entry.value != null) entry.key: entry.value!,
      },
      dateFormat: _dateFormat,
      durationFormat: _durationFormat,
    );

    ImportParseResult parsed;
    try {
      parsed = GenericCsvAdapter(
        mapping,
      ).parse({GenericCsvAdapter.csvKey: widget.csv});
    } on FormatException catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    if (_saveForReuse) {
      await ref.read(csvMappingProfileRepositoryProvider).upsert(mapping);
      ref.invalidate(savedCsvMappingProfilesProvider);
    }

    if (!mounted) return;
    await Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) => ImportPreviewScreen(
          parseResult: parsed,
          sourceLabel: 'Generic CSV (${mapping.name})',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedProfilesAsync = ref.watch(savedCsvMappingProfilesProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Map columns'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                children: [
                  if (savedProfilesAsync.value case final profiles?
                      when profiles.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: NeuMenuField<CsvMappingProfileRecord>(
                        label: 'Load a saved mapping',
                        value: null,
                        options: {
                          for (final record in profiles)
                            record: record.mapping.name,
                        },
                        onChanged: (record) {
                          if (record != null) _loadProfile(record.mapping);
                        },
                      ),
                    ),
                  const SectionCaps('COLUMNS', padding: _capsPadding),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(2, 0, 2, 14),
                    child: EntryHint(
                      'Columns marked * are needed. Flights without block '
                      'times or without your role are kept in the Logbook '
                      'under "needs information".',
                    ),
                  ),
                  for (final field in GenericCsvField.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: NeuMenuField<String?>(
                        label:
                            '${_fieldLabels[field]}'
                            '${requiredGenericCsvFields.contains(field) ? ' *' : ''}',
                        value: _selection[field],
                        options: {
                          null: '— not mapped —',
                          for (final header in _headers) header: header,
                        },
                        onChanged: (value) =>
                            setState(() => _selection[field] = value),
                      ),
                    ),
                  const SectionCaps('FORMATS', padding: _capsPadding),
                  NeuMenuField<CsvDateFormat>(
                    label: 'Date format',
                    value: _dateFormat,
                    options: {
                      for (final format in CsvDateFormat.values)
                        format: _dateFormatLabels[format]!,
                    },
                    onChanged: (value) =>
                        setState(() => _dateFormat = value ?? _dateFormat),
                  ),
                  const SizedBox(height: 14),
                  NeuMenuField<CsvDurationFormat>(
                    label: 'Duration format',
                    value: _durationFormat,
                    options: {
                      for (final format in CsvDurationFormat.values)
                        format: _durationFormatLabels[format]!,
                    },
                    onChanged: (value) => setState(
                      () => _durationFormat = value ?? _durationFormat,
                    ),
                  ),
                  const SizedBox(height: 14),
                  EntryToggleRow(
                    label: 'Save this mapping for reuse',
                    value: _saveForReuse,
                    onChanged: (value) => setState(() => _saveForReuse = value),
                  ),
                  if (_saveForReuse) ...[
                    const SizedBox(height: 8),
                    NeuTextField(
                      label: 'Mapping name',
                      controller: _nameController,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: PinnedActions(
        children: [
          NeuButton(
            label: 'Preview import',
            style: NeuButtonStyle.accent,
            onPressed: _continue,
          ),
        ],
      ),
    );
  }
}

const _capsPadding = EdgeInsets.fromLTRB(2, 16, 2, 12);
