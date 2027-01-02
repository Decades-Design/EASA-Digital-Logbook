import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../feedback/last_error.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/holder_address.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/pilot_record/pilot_profile.dart';
import '../../domain/repository/export_record_repository.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/totals/starting_totals.dart';
import '../../export/logbook_export_plan.dart';
import '../../export/logbook_sheet.dart';
import '../../export/pilot_signature.dart';
import '../jurisdiction_display.dart';
import '../logbook/incomplete_flights.dart';
import '../logbook/logbook_filter.dart';
import '../preferences/app_preferences.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_providers.dart';
import '../providers/logbook_export_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../theme/app_colors.dart';
import '../settings/pilot_record_screen.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/date_field.dart';
import '../widgets/date_format.dart';
import '../widgets/licence_number_field.dart';
import '../entry/widgets/entry_section_label.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'pdf_ready_sheet.dart';
import 'signature_pad.dart';

enum _Work { preview, export }

typedef _DateRange = ({CalendarDate from, CalendarDate to});
typedef _Plan = LogbookExportPlan<Object?, Object?>;

/// #83: exports and seals the PDF logbook of one authority, in the layout its
/// profile names. All dates or a chosen
/// range, the addresses to print, an optional signature, an inline
/// holder-identity editor (nothing else in the app can set this yet — see
/// the #83 design spec's "Section 1"), and two actions: Preview (no state
/// change, watermarked) and Export & Seal (commits every still-draft
/// flight in range, atomically, after a confirmation naming how many). Both
/// end in [showPdfReadySheet], which saves, shares or prints the file (#84).
///
/// Starts from the Logbook filter's dates when it has any (#64). Its other
/// filters are not used: leaving flights out of the dates would make the
/// sheet's running totals wrong.
///
/// A subclass per logbook, because the website finds a screen's address by its
/// type (`site_pages.dart`).
sealed class PrintLogbookScreen extends ConsumerStatefulWidget {
  const PrintLogbookScreen(this.jurisdictionId, {super.key});

  final String jurisdictionId;

  @override
  ConsumerState<PrintLogbookScreen> createState() => _PrintLogbookScreenState();
}

class PrintEasaLogbookScreen extends PrintLogbookScreen {
  const PrintEasaLogbookScreen({super.key}) : super('eu.easa.part-fcl');
}

class PrintFaaLogbookScreen extends PrintLogbookScreen {
  const PrintFaaLogbookScreen({super.key}) : super('us.faa.part61');
}

class _PrintLogbookScreenState extends ConsumerState<PrintLogbookScreen> {
  bool _allDates = true;
  CalendarDate? _from;
  CalendarDate? _to;
  _Work? _work;
  bool _fromFilter = false;
  ({_DateRange range, DatedSignature signature})? _signed;
  final _holderNameController = TextEditingController();
  final _licenceNumberController = TextEditingController();
  bool _holderFieldsLoaded = false;

  bool get _busy => _work != null;

  @override
  void initState() {
    super.initState();
    final filter = ref.read(logbookFilterProvider);
    if (filter.from == null && filter.to == null) return;
    _allDates = false;
    _fromFilter = true;
    _from = filter.from;
    _to = filter.to;
    _fillOpenEnd();
  }

  /// A filter with only one date runs to the end of the logbook the other way.
  Future<void> _fillOpenEnd() async {
    if (_from != null && _to != null) return;
    final span = await ref.read(flightDateSpanProvider.future);
    if (!mounted) return;
    setState(() {
      _from ??= span?.from;
      _to ??= span?.to;
    });
  }

  @override
  void dispose() {
    _holderNameController.dispose();
    _licenceNumberController.dispose();
    super.dispose();
  }

  /// The licence this sheet belongs to, whichever is the pilot's primary one.
  Licence? _licence(List<Licence> licences) => licences
      .where((l) => l.jurisdictionId == widget.jurisdictionId)
      .firstOrNull;

  Future<LogbookSheet<Object?, Object?>> get _sheet =>
      ref.read(logbookSheetProvider(widget.jurisdictionId).future);

  void _prefillHolderFieldsOnce(PilotProfile? profile, List<Licence> licences) {
    if (_holderFieldsLoaded) return;
    _holderFieldsLoaded = true;
    _holderNameController.text = profile?.holderName ?? '';
    _licenceNumberController.text = _licence(licences)?.number ?? '';
  }

  /// Remembers what was typed for next time, but only on a record that already
  /// exists. A profile needs a date of birth, and a licence is the pilot's to
  /// add: making up either to hold a name or a number would be a guess that
  /// medical validity or Totals then reads. Nor does a licence still in training
  /// have a number: a student may have typed another one. The PDF takes the typed
  /// text either way.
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
    final licence = _licence(await ref.read(licencesProvider.future));
    if (licence != null && licence.held && (licence.number ?? '') != number) {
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
    if (allDates) _fromFilter = false;
    final span = ref.read(flightDateSpanProvider).value;
    if (allDates || _from != null || _to != null) return;
    _from = span?.from;
    _to = span?.to;
  });

  /// The signature given for exactly the dates now chosen. Changing them needs
  /// a new one: it certified other entries.
  DatedSignature? get _signature {
    final signed = _signed;
    return signed != null && signed.range == _range ? signed.signature : null;
  }

  Future<void> _sign(_DateRange range) async {
    final format = context.dateFormat;
    final signed = await showDialog<SignedWith>(
      context: context,
      builder: (_) => SignatureDialog(
        saved: ref.read(savedSignatureProvider),
        covers:
            '${_entriesName(capital: true)} from ${format.format(range.from)} to '
            '${format.format(range.to)}',
      ),
    );
    if (signed == null || !mounted) return;
    if (signed.save) {
      ref.read(savedSignatureProvider.notifier).save(signed.signature);
    }
    setState(
      () => _signed = (
        range: range,
        signature: DatedSignature(signed.signature, on: localToday()),
      ),
    );
  }

  /// Leaves alone an export already signed with it, which has its own Remove.
  Future<void> _deleteSavedSignature() async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete your saved signature?',
      message:
          'PDFs you have already exported keep it. You can draw a new one at '
          'any time.',
      action: 'Delete',
    );
    if (confirmed && mounted) {
      ref.read(savedSignatureProvider.notifier).delete();
    }
  }

  Future<List<HolderAddress>> _addresses() async => [
    for (final row in await ref.read(holderAddressRowsProvider.future))
      row.record,
  ];

  Future<_Plan> _buildPlan(CalendarDate from, CalendarDate to) async {
    final projection = await ref.read(
      authorityProjectionProvider(widget.jurisdictionId).future,
    );
    return (await _sheet).plan(
      flightReadRepository: ref.read(flightReadRepositoryProvider),
      projection: projection,
      from: from,
      to: to,
      sessions: await ref.read(simulatorSessionsProvider.future),
      correctedSessions: await ref
          .read(simulatorSessionRepositoryProvider)
          .correctedSessions(),
      startingTotals: await ref.read(startingTotalsProvider.future),
    );
  }

  Future<Uint8List> _buildPdf(
    _Plan plan, {
    DatedSignature? signature,
    bool isDraftPreview = false,
  }) async => (await _sheet).pdf(
    plan,
    holderName: _holderNameController.text.trim(),
    holderLicenceNumber: _licenceNumberController.text.trim(),
    startingTotals: await ref.read(startingTotalsProvider.future),
    addresses: await _addresses(),
    signature: signature,
    exportedAt: UtcInstant.fromDateTime(DateTime.now().toUtc()),
    isDraftPreview: isDraftPreview,
  );

  /// Null when [action] failed, which it has then told the pilot.
  Future<T?> _run<T extends Object>(
    _Work work,
    Future<T> Function() action,
  ) async {
    setState(() => _work = work);
    try {
      return await action();
    } catch (error, stack) {
      reportFailure('making a PDF, ${work.name}', error, stack);
      _showMessage('The PDF could not be made. Nothing was sealed.');
      return null;
    } finally {
      if (mounted) setState(() => _work = null);
    }
  }

  Future<void> _preview() async {
    final range = _range;
    if (range == null) return;
    final (:from, :to) = range;
    final sheet = await _sheet;

    final bytes = await _run(
      _Work.preview,
      () async => _buildPdf(await _buildPlan(from, to), isDraftPreview: true),
    );
    if (bytes == null || !mounted) return;
    await showPdfReadySheet(
      context,
      fileName: logbookFileName(
        sheet,
        from: from,
        to: to,
        madeOn: localToday(),
        isPreview: true,
      ),
      bytes: bytes,
    );
  }

  Future<void> _exportAndSeal() async {
    final range = _range;
    if (range == null) return;
    final signature = _signature;
    final (:from, :to) = range;
    final sheet = await _sheet;

    final plan = await _run(_Work.export, () => _buildPlan(from, to));
    if (plan == null || !mounted) return;
    final confirmed = await confirmAction(
      context,
      title: 'Export & Seal',
      message: [
        if (signature == null)
          'The certification lines are left blank for you to sign by hand.'
        else
          'Your signature will be printed on every certification line.',
        if (plan.corrections.changes.length case final count when count > 0)
          '${count == 1 ? 'One change' : '$count changes'} to entries you had '
              'already exported, with the date and your reason, will be '
              'listed on the last pages.',
        plan.draftCount == 0
            ? 'No unexported ${_entriesName()} in this range. Saving, sharing '
                  'or printing the PDF will still record a new export entry, '
                  'sealing nothing further.'
            : 'Saving, sharing or printing the PDF will seal '
                  '${_counted(plan.draftFlightIds.length, plan.draftSessionIds.length)} as '
                  'exported and immutable. This cannot be undone.',
      ].join('\n\n'),
      action: 'Export & Seal',
    );
    if (!confirmed || !mounted) return;

    final bytes = await _run(
      _Work.export,
      () => _buildPdf(plan, signature: signature),
    );
    if (bytes == null || !mounted) return;
    final exported = await showPdfReadySheet(
      context,
      fileName: logbookFileName(
        sheet,
        from: from,
        to: to,
        madeOn: localToday(),
      ),
      bytes: bytes,
      seal: () => _seal(range, plan),
    );
    _showMessage(
      exported
          ? '${_counted(plan.flightCount, plan.sessionCount)} exported; '
                '${plan.draftCount} sealed.'
          : 'Nothing was exported or sealed.',
    );
  }

  Future<void> _seal(_DateRange range, _Plan plan) async {
    final sheet = await _sheet;
    // recordExportAndSeal runs both the ledger insert and the seal in one
    // transaction: either both happened or neither did (#83's residual
    // gap — the two used to be separate transactions).
    await ref
        .read(exportSealingCoordinatorProvider)
        .recordExportAndSeal(
          format: sheet.formatLabel,
          from: range.from,
          to: range.to,
          draftFlightIds: plan.draftFlightIds,
          draftSessionIds: plan.draftSessionIds,
        );
    ref.invalidate(overlappingExportsProvider);
    // The next export needs its own confirmation, saved signature or not.
    if (mounted) setState(() => _signed = null);
    try {
      await _saveHolderFieldsIfChanged();
    } catch (error, stack) {
      // The export stands without them: they only fill in the next one.
      reportFailure('keeping the holder fields', error, stack);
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
    final sheet = ref.watch(logbookSheetProvider(widget.jurisdictionId)).value;
    ref.watch(simulatorSessionsProvider);
    final startingAsync = ref.watch(startingTotalsProvider);
    final starting = startingAsync.value;
    // Never print without starting totals that exist but could not be read.
    final rangeValid = sheet != null && range != null && startingAsync.hasValue;
    final signature = _signature;
    final savedSignature = ref.watch(savedSignatureProvider);
    final overlapping = sheet == null || range == null
        ? const <ExportRecord>[]
        : ref
                  .watch(
                    overlappingExportsProvider((
                      format: sheet.formatLabel,
                      from: range.from,
                      to: range.to,
                    )),
                  )
                  .value ??
              const [];
    // Said only where the authority asks for the times, as its sheet does.
    final asksTimes =
        ref
            .watch(jurisdictionRegistryProvider)
            .value
            ?.resolve(widget.jurisdictionId)
            .questions
            .contains(FlightQuestion.blockTimes) ??
        false;
    final withoutTimes = !asksTimes || range == null
        ? 0
        : [
            for (final record
                in ref.watch(allFlightRecordsProvider).value ??
                    const <FlightRecord>[])
              if (record.flight.blockTimes == null &&
                  record.flight.logbookDate >= range.from &&
                  record.flight.logbookDate <= range.to)
                record,
          ].length;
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
            PushedScreenBar(title: printLogbookTitle(widget.jurisdictionId)),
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
                    label:
                        "Holder's "
                        '${jurisdictionShortLabels[widget.jurisdictionId]} '
                        'licence number',
                  ),
                  const SizedBox(height: 16),
                  NeuSegmented<bool>(
                    expand: true,
                    value: _allDates,
                    options: const {true: 'All dates', false: 'Choose dates'},
                    onChanged: _chooseAllDates,
                  ),
                  const SizedBox(height: 12),
                  if (_fromFilter)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'These dates are from your Logbook filter. Every '
                        'flight in them is exported, whatever else you '
                        'filtered by, so that the running totals are right.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: ink.muted,
                        ),
                      ),
                    ),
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
                          onChanged: (date) => setState(() {
                            _from = date;
                            _fromFilter = false;
                          }),
                        ),
                        DateField(
                          label: 'To',
                          value: to,
                          onChanged: (date) => setState(() {
                            _to = date;
                            _fromFilter = false;
                          }),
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
                  if (sheet != null && starting != null) ...[
                    const SizedBox(height: 16),
                    _StartingTotalsNote(
                      starting,
                      missing: sheet.missingStartingFigures(
                        starting,
                        hasSessions: _hasSessions,
                      ),
                    ),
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
                  if (withoutTimes > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: NeuNote(
                        withoutTimes == 1
                            ? '1 flight was logged by its total time. Its '
                                  'departure and arrival times stay empty.'
                            : '$withoutTimes flights were logged by their '
                                  'total time. Their departure and arrival '
                                  'times stay empty.',
                      ),
                    ),
                  if (overlapping.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: NeuNote(
                        'This range overlaps ${overlapping.length} '
                        'previous export(s).',
                      ),
                    ),
                  if (sheet?.hasAddressPage ?? false) ...[
                    const SectionCaps(
                      'ADDRESSES',
                      padding: EdgeInsets.fromLTRB(4, 26, 4, 8),
                    ),
                    const HolderAddressList(),
                  ],
                  const SectionCaps(
                    'SIGNATURE',
                    padding: EdgeInsets.fromLTRB(4, 26, 4, 8),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                    child: Text(
                      signature != null
                          ? 'Dated ${context.dateFormat.format(signature.on)}, '
                                'for this export only. Previews are not signed.'
                          : savedSignature != null
                          ? 'Optional. Sign with your saved signature to have '
                                'it printed on every certification line, or '
                                'leave them blank to sign by hand. The app '
                                'asks you each time and never signs by itself.'
                          : 'Optional. Draw your signature to have it printed '
                                'on every certification line, or leave them '
                                'blank to sign by hand. You can save it '
                                '${kIsWeb ? 'in this browser' : 'on this device'} '
                                'for later exports.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ink.muted,
                      ),
                    ),
                  ),
                  if (signature != null) ...[
                    SignatureWell(signature.signature),
                    const SizedBox(height: 12),
                  ],
                  NeuButton(
                    label: signature != null
                        ? 'Remove signature'
                        : savedSignature != null
                        ? 'Sign with saved signature'
                        : 'Draw signature',
                    onPressed: signature != null
                        ? () => setState(() => _signed = null)
                        : range == null || _busy
                        ? null
                        : () => _sign(range),
                  ),
                  if (savedSignature != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextButton.icon(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Delete saved signature'),
                        onPressed: _busy ? null : _deleteSavedSignature,
                      ),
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
            busy: _work == _Work.preview,
            onPressed: (rangeValid && !_busy) ? _preview : null,
          ),
          NeuButton(
            label: 'Export & Seal',
            style: NeuButtonStyle.accent,
            busy: _work == _Work.export,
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
  const _StartingTotalsNote(this.starting, {required this.missing});

  final StartingTotals starting;

  /// The sheet's columns they have no figure for.
  final List<String> missing;

  @override
  Widget build(BuildContext context) {
    final upTo = context.dateFormat.format(starting.upTo);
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
