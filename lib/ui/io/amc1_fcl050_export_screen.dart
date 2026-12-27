import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/pilot_record/holder_address.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/pilot_record/pilot_profile.dart';
import '../../domain/repository/export_record_repository.dart';
import '../../domain/totals/starting_totals.dart';
import '../../export/amc1_fcl050_export_plan.dart';
import '../../export/amc1_fcl050_layout.dart';
import '../../export/amc1_fcl050_totals.dart';
import '../../export/pilot_signature.dart';
import '../logbook/incomplete_flights.dart';
import '../providers/easa_export_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../theme/app_colors.dart';
import '../settings/pilot_record_screen.dart';
import '../widgets/date_field.dart';
import '../widgets/date_format.dart';
import '../widgets/licence_number_field.dart';
import '../entry/widgets/entry_section_label.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'signature_pad.dart';

typedef _DateRange = ({CalendarDate from, CalendarDate to});

/// #83: exports and seals the AMC1 FCL.050 PDF logbook. All dates or a chosen
/// range, the addresses to print, an optional signature, an inline
/// holder-identity editor (nothing else in the app can set this yet — see
/// the #83 design spec's "Section 1"), and two actions: Preview (no state
/// change, watermarked) and Export & Seal (commits every still-draft
/// flight in range, atomically, after a confirmation naming how many).
class Amc1Fcl050ExportScreen extends ConsumerStatefulWidget {
  const Amc1Fcl050ExportScreen({super.key});

  @override
  ConsumerState<Amc1Fcl050ExportScreen> createState() =>
      _Amc1Fcl050ExportScreenState();
}

class _Amc1Fcl050ExportScreenState
    extends ConsumerState<Amc1Fcl050ExportScreen> {
  bool _allDates = true;
  CalendarDate? _from;
  CalendarDate? _to;
  bool _busy = false;
  ({_DateRange range, PilotSignature signature})? _signed;
  final _holderNameController = TextEditingController();
  final _licenceNumberController = TextEditingController();
  bool _holderFieldsLoaded = false;

  @override
  void dispose() {
    _holderNameController.dispose();
    _licenceNumberController.dispose();
    super.dispose();
  }

  /// The licence this sheet belongs to: the layout is EASA's, whichever
  /// licence is the pilot's primary one.
  static Licence? _easaLicence(List<Licence> licences) =>
      licences.where((l) => l.jurisdictionId == 'eu.easa.part-fcl').firstOrNull;

  void _prefillHolderFieldsOnce(PilotProfile? profile, List<Licence> licences) {
    if (_holderFieldsLoaded) return;
    _holderFieldsLoaded = true;
    _holderNameController.text = profile?.holderName ?? '';
    _licenceNumberController.text = _easaLicence(licences)?.number ?? '';
  }

  /// Remembers what was typed for next time, but only on a record that already
  /// exists. A profile needs a date of birth, and a licence is the pilot's to
  /// add: making up either to hold a name or a number would be a guess that
  /// medical validity or Totals then reads. The PDF takes the typed text
  /// either way.
  Future<void> _saveHolderFieldsIfChanged() async {
    final name = _holderNameController.text.trim();
    final profile = await ref.read(pilotProfileProvider.future);
    if (profile != null && (profile.holderName ?? '') != name) {
      await ref
          .read(pilotProfileRepositoryProvider)
          .save(profile.copyWith(holderName: name.isEmpty ? null : name));
      ref.invalidate(pilotProfileProvider);
    }
    final number = _licenceNumberController.text.trim();
    final licence = _easaLicence(await ref.read(licencesProvider.future));
    if (licence != null && (licence.number ?? '') != number) {
      await ref
          .read(licenceRepositoryProvider)
          .save(licence.copyWith(number: number.isEmpty ? null : number));
      ref.invalidate(licencesProvider);
    }
  }

  /// What the buttons export, or null while there is nothing valid to.
  _DateRange? get _range {
    if (_allDates) return ref.read(flightDateSpanProvider).value;
    final (from, to) = (_from, _to);
    if (from == null || to == null || from > to) return null;
    // Earlier flights are in the logbook the starting totals came from, and
    // the export record must not claim to have printed them.
    final startsAt = _firstDay(ref.read(startingTotalsProvider).value);
    if (startsAt == null || from >= startsAt) return (from: from, to: to);
    return startsAt <= to ? (from: startsAt, to: to) : null;
  }

  /// The first day this logbook covers, when an earlier one came before it.
  static CalendarDate? _firstDay(StartingTotals? starting) =>
      starting?.upTo.addDays(1);

  /// Starts a chosen range from the whole logbook, so that narrowing it means
  /// changing one date rather than typing both.
  void _chooseAllDates(bool allDates) => setState(() {
    _allDates = allDates;
    final span = ref.read(flightDateSpanProvider).value;
    if (allDates || _from != null || _to != null) return;
    _from = span?.from;
    _to = span?.to;
  });

  /// The signature drawn for exactly the dates now chosen. Changing them needs
  /// a new one: it certified other entries.
  PilotSignature? get _signature {
    final signed = _signed;
    return signed != null && signed.range == _range ? signed.signature : null;
  }

  Future<void> _sign(_DateRange range) async {
    final format = context.dateFormat;
    final signature = await showDialog<PilotSignature>(
      context: context,
      builder: (_) => SignatureDialog(
        covers:
            '${_entriesName(capital: true)} from ${format.format(range.from)} to '
            '${format.format(range.to)}',
      ),
    );
    if (signature == null || !mounted) return;
    setState(() => _signed = (range: range, signature: signature));
  }

  Future<List<HolderAddress>> _addresses() async => [
    for (final row in await ref.read(holderAddressRowsProvider.future))
      row.record,
  ];

  Future<Amc1Fcl050ExportPlan> _buildPlan(
    CalendarDate from,
    CalendarDate to,
  ) async {
    final easaProjection = await ref.read(easaProjectionProvider.future);
    return buildAmc1Fcl050ExportPlan(
      flightReadRepository: ref.read(flightReadRepositoryProvider),
      easaProjection: easaProjection,
      from: from,
      to: to,
      sessions: await ref.read(simulatorSessionsProvider.future),
      startingTotals: await ref.read(startingTotalsProvider.future),
    );
  }

  Future<String?> _openingBalanceNote() async {
    final starting = await ref.read(startingTotalsProvider.future);
    return starting == null ? null : amc1Fcl050StartingTotalsNote(starting);
  }

  Future<void> _preview() async {
    final range = _range;
    if (range == null) return;
    final (:from, :to) = range;

    setState(() => _busy = true);
    try {
      final plan = await _buildPlan(from, to);
      final document = await buildAmc1Fcl050Logbook(
        holderName: _holderNameController.text.trim(),
        holderLicenceNumber: _licenceNumberController.text.trim(),
        rows: plan.contentRows,
        openingBalance: plan.openingBalance,
        openingBalanceNote: await _openingBalanceNote(),
        addresses: await _addresses(),
        isDraftPreview: true,
      );
      final bytes = await document.save();

      final fileName = 'amc1_fcl050_preview_${from}_to_$to.pdf';
      final savedUri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(bytes),
        mimeType: 'application/pdf',
        dialogTitle: 'Save preview PDF',
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (savedUri == null) return; // pilot cancelled the save dialog.
      _showMessage('Preview saved to $fileName. Nothing was sealed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportAndSeal() async {
    final range = _range;
    if (range == null) return;
    final signature = _signature;
    final (:from, :to) = range;

    setState(() => _busy = true);
    try {
      final plan = await _buildPlan(from, to);

      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Export & Seal'),
          content: Text(
            [
              if (signature == null)
                'The certification lines are left blank for you to sign by hand.'
              else
                'Your signature will be printed on every certification line.',
              plan.draftCount == 0
                  ? 'No unexported ${_entriesName()} in this range. This will still '
                        'generate a PDF and record a new export entry, sealing '
                        'nothing further.'
                  : 'This will seal '
                        '${_counted(plan.draftFlightIds.length, plan.draftSessionIds.length)} as '
                        'exported and immutable. This cannot be undone.',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Export & Seal'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;

      final document = await buildAmc1Fcl050Logbook(
        holderName: _holderNameController.text.trim(),
        holderLicenceNumber: _licenceNumberController.text.trim(),
        rows: plan.contentRows,
        openingBalance: plan.openingBalance,
        openingBalanceNote: await _openingBalanceNote(),
        addresses: await _addresses(),
        signature: signature,
      );
      final bytes = await document.save();
      final fileName = 'amc1_fcl050_${from}_to_$to.pdf';

      final savedUri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(bytes),
        mimeType: 'application/pdf',
        dialogTitle: 'Save $amc1Fcl050ExportFormatLabel export',
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (savedUri == null) return; // pilot cancelled -- nothing sealed.

      await _saveHolderFieldsIfChanged();

      // recordExportAndSeal runs both the ledger insert and the seal in one
      // transaction: either both happened or neither did (#83's residual
      // gap — the two used to be separate transactions).
      await ref
          .read(exportSealingCoordinatorProvider)
          .recordExportAndSeal(
            format: amc1Fcl050ExportFormatLabel,
            from: from,
            to: to,
            draftFlightIds: plan.draftFlightIds,
            draftSessionIds: plan.draftSessionIds,
          );
      ref.invalidate(overlappingExportsProvider);
      // The next export is certified by its own signature.
      if (mounted) setState(() => _signed = null);

      _showMessage(
        '${_counted(plan.flightCount, plan.sessionCount)} exported to '
        '$fileName; '
        '${plan.draftCount} sealed.',
      );
    } catch (e) {
      // The PDF may already be saved to disk by this point (the file write
      // succeeded but recordExportAndSeal then threw) -- nothing was
      // sealed and no ledger entry was recorded (its single transaction
      // guarantees that), but a silent failure here would leave the pilot
      // looking at a PDF that appears to be a completed, sealed export
      // when it isn't. Design spec §Architecture piece 3 promises the
      // pilot sees an error and can retry with a fresh file.
      _showMessage(
        'Export failed while sealing: $e. Nothing was sealed; the saved '
        'PDF is not a sealed export.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Sessions are mentioned only to a pilot who has some.
  bool get _hasSessions =>
      ref.read(simulatorSessionsProvider).value?.isNotEmpty ?? false;

  String _entriesName({bool capital = false}) =>
      '${capital ? 'Flights' : 'flights'}'
      '${_hasSessions ? ' and simulator sessions' : ''}';

  static String _counted(int flights, int sessions) => [
    if (flights > 0 || sessions == 0) '$flights flight(s)',
    if (sessions > 0) '$sessions simulator session(s)',
  ].join(' and ');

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
    final span = ref.watch(flightDateSpanProvider);
    final range = _range;
    ref.watch(simulatorSessionsProvider);
    final startingAsync = ref.watch(startingTotalsProvider);
    final starting = startingAsync.value;
    // Never print without starting totals that exist but could not be read.
    final rangeValid = range != null && startingAsync.hasValue;
    final signature = _signature;
    final overlapping = range == null
        ? const <ExportRecord>[]
        : ref.watch(overlappingExportsProvider(range)).value ?? const [];
    if ((ref.watch(pilotProfileProvider), ref.watch(licencesProvider)) case (
      AsyncData(value: final profile),
      AsyncData(value: final licences),
    )) {
      _prefillHolderFieldsOnce(profile, licences);
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PushedScreenBar(title: 'Export to $amc1Fcl050ExportFormatLabel'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                children: [
                  const IncompleteFlightsNotice(
                    consequence: 'Left out of this export until filled in.',
                    margin: EdgeInsets.only(bottom: 16),
                  ),
                  NeuTextField(
                    label: "Holder's name",
                    controller: _holderNameController,
                    textCapitalization: TextCapitalization.words,
                  ),
                  const SizedBox(height: 12),
                  LicenceNumberField(
                    controller: _licenceNumberController,
                    label: "Holder's EASA licence number",
                  ),
                  const SizedBox(height: 16),
                  NeuSegmented<bool>(
                    expand: true,
                    value: _allDates,
                    options: const {true: 'All dates', false: 'Choose dates'},
                    onChanged: _chooseAllDates,
                  ),
                  const SizedBox(height: 12),
                  if (_allDates)
                    Text(
                      switch (span) {
                        AsyncData(value: final span?) =>
                          'Every ${_hasSessions ? 'flight and session' : 'flight'}, from '
                              '${context.dateFormat.format(span.from)} to '
                              '${context.dateFormat.format(span.to)}.',
                        AsyncData() => 'There are no flights to export yet.',
                        AsyncError() => 'Your flights could not be loaded.',
                        _ => 'Finding your first and last flights…',
                      },
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: ink.muted,
                      ),
                    )
                  else
                    EntryGrid(
                      children: [
                        DateField(
                          label: 'From',
                          value: from,
                          onChanged: (date) => setState(() => _from = date),
                        ),
                        DateField(
                          label: 'To',
                          value: to,
                          onChanged: (date) => setState(() => _to = date),
                        ),
                      ],
                    ),
                  if (!_allDates && from != null && to != null && from > to)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'The "From" date must be on or before "To".',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  if (starting != null) ...[
                    const SizedBox(height: 16),
                    _StartingTotalsNote(starting, hasSessions: _hasSessions),
                    if (!_allDates && to != null && to <= starting.upTo)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Choose a "To" date after your starting totals end.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                  if (overlapping.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: NeuNote(
                        'This range overlaps ${overlapping.length} '
                        'previous export(s).',
                      ),
                    ),
                  const SectionCaps(
                    'ADDRESSES',
                    padding: EdgeInsets.fromLTRB(4, 26, 4, 8),
                  ),
                  const HolderAddressList(),
                  const SectionCaps(
                    'SIGNATURE',
                    padding: EdgeInsets.fromLTRB(4, 26, 4, 8),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                    child: Text(
                      signature == null
                          ? 'Optional. Draw your signature to have it printed '
                                'on every certification line, or leave them '
                                'blank to sign by hand. It is used for one '
                                'export and never saved.'
                          : 'For this export only. Previews are not signed.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ink.muted,
                      ),
                    ),
                  ),
                  if (signature != null) ...[
                    NeuWell(
                      edge: true,
                      padding: const EdgeInsets.all(14),
                      child: SizedBox(
                        height: 70,
                        width: double.infinity,
                        child: SignatureView(signature),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  NeuButton(
                    label: signature == null
                        ? 'Draw signature'
                        : 'Remove signature',
                    onPressed: signature != null
                        ? () => setState(() => _signed = null)
                        : range == null || _busy
                        ? null
                        : () => _sign(range),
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
            label: 'Preview',
            onPressed: (rangeValid && !_busy) ? _preview : null,
          ),
          NeuButton(
            label: 'Export & Seal',
            style: NeuButtonStyle.accent,
            busy: _busy,
            onPressed: (rangeValid && !_busy) ? _exportAndSeal : null,
          ),
        ],
      ),
    );
  }
}

/// What the starting totals do to this export, and which of the sheet's columns
/// they leave short.
class _StartingTotalsNote extends StatelessWidget {
  const _StartingTotalsNote(this.starting, {required this.hasSessions});

  final StartingTotals starting;
  final bool hasSessions;

  @override
  Widget build(BuildContext context) {
    final upTo = context.dateFormat.format(starting.upTo);
    final missing = amc1Fcl050MissingStartingFigures(
      starting,
      hasSessions: hasSessions,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Your starting totals up to $upTo are brought forward onto the first '
          'page. Flights up to that date are left out: your earlier logbook '
          'has them.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted),
        ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 10),
          NeuNote(
            'Your starting totals have no figure for ${missing.join(', ')}. '
            'The printed totals will count only the flights in the app there.',
          ),
        ],
      ],
    );
  }
}
