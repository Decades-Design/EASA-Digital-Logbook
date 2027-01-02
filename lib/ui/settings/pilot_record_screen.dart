import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../entry/widgets/entry_section_label.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/pilot_record/held_qualification_records.dart';
import '../../domain/pilot_record/held_rating.dart';
import '../../domain/pilot_record/holder_address.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/pilot_record/medical_certificate.dart';
import '../../domain/pilot_record/pilot_profile.dart';
import '../entry/past_questions_screen.dart';
import '../entry/widgets/entry_toggle_row.dart';
import '../jurisdiction_display.dart';
import '../providers/flight_question_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/date_field.dart';
import '../widgets/date_format.dart';
import '../widgets/licence_number_field.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import '../widgets/adaptive.dart';

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

/// Class rating designators per authority
/// (`docs/ratings-and-endorsements.md` §2). Fixed choices rather than free
/// text because currency rules match on the exact string.
const _classRatings = {
  _easa: [
    'SEP(land)',
    'SEP(sea)',
    'MEP(land)',
    'MEP(sea)',
    'SET(land)',
    'SET(sea)',
    'TMG',
  ],
  _faa: ['ASEL', 'ASES', 'AMEL', 'AMES'],
};

/// What a LAPL can include, `FCL.105.A(a)`.
const _laplClasses = {'SEP(land)', 'SEP(sea)', 'TMG'};

/// The ratings that are one of a few fixed names, by what the currency rules
/// call them. `FCL.800` and `FCL.815` give each of theirs separately.
const _namedRatings = {
  (_easa, HeldRatingKind.towingRating): {
    'Sailplane': 'Sailplane towing',
    'Banner': 'Banner towing',
  },
  (_easa, HeldRatingKind.aerobaticRating): {
    'Aeroplane': 'In aeroplanes',
    'TMG': 'In touring motor gliders',
  },
  (_easa, HeldRatingKind.mountainRating): {'Wheels': 'Wheels', 'Skis': 'Skis'},
  (_faa, HeldRatingKind.towingRating): {'Glider': 'Glider towing (§61.69)'},
};

const _easaInstrumentRatings = {
  'IR': 'Instrument rating (IR)',
  'BIR': 'Basic, single-engine (BIR)',
  'BIR ME': 'Basic, multi-engine (BIR)',
};

const _levelLabels = {
  LicenceLevel.lapl: 'Light aircraft (LAPL)',
  LicenceLevel.ppl: 'Private (PPL)',
  LicenceLevel.cpl: 'Commercial (CPL)',
  LicenceLevel.mpl: 'Multi-crew (MPL)',
  LicenceLevel.atpl: 'Airline transport (ATPL)',
};

/// The same levels by the FAA's names (`§61.5(a)(1)`), which has no
/// multi-crew certificate. Commercial and airline transport certificates give
/// other privileges, and an airline transport one includes the instrument
/// rating (`§61.3(e)(2)`).
const _faaLevelLabels = {
  LicenceLevel.ppl: 'Private',
  LicenceLevel.cpl: 'Commercial',
  LicenceLevel.atpl: 'Airline transport (ATP)',
};

Map<LicenceLevel, String> licenceLevelLabelsOf(String authority) =>
    authority == _faa ? _faaLevelLabels : _levelLabels;

/// What a licence that is not held yet is called after its level.
const notHeldYetLabel = 'in training or planned';

/// `FCL.055(a)`: level 4 is the lowest one accepted.
const _languageLevels = {
  4: 'Level 4, operational',
  5: 'Level 5, extended',
  6: 'Level 6, expert',
};

const _medicalClasses = {
  _easa: [
    MedicalCertificateClass.easaClass1,
    MedicalCertificateClass.easaClass2,
    MedicalCertificateClass.easaLapl,
  ],
  _faa: [
    MedicalCertificateClass.faaFirstClass,
    MedicalCertificateClass.faaSecondClass,
    MedicalCertificateClass.faaThirdClass,
  ],
};

const _medicalLabels = {
  MedicalCertificateClass.easaClass1: 'Class 1',
  MedicalCertificateClass.easaClass2: 'Class 2',
  MedicalCertificateClass.easaLapl: 'LAPL medical',
  MedicalCertificateClass.faaFirstClass: 'First class',
  MedicalCertificateClass.faaSecondClass: 'Second class',
  MedicalCertificateClass.faaThirdClass: 'Third class',
};

const _ratingKindLabels = {
  HeldRatingKind.classRating: 'Class rating',
  HeldRatingKind.typeRating: 'Type rating',
  HeldRatingKind.secondInCommandTypeRating: 'Type rating (second in command)',
  HeldRatingKind.instrumentRating: 'Instrument rating',
  HeldRatingKind.nightRating: 'Night rating',
  HeldRatingKind.towingRating: 'Towing rating',
  HeldRatingKind.aerobaticRating: 'Aerobatic rating',
  HeldRatingKind.mountainRating: 'Mountain rating',
  HeldRatingKind.instructorCertificate: 'Instructor certificate',
  HeldRatingKind.languageProficiency: 'Language proficiency',
};

/// The FAA gives towing as an instructor's endorsement, not a rating.
String _ratingKindLabel(String authority, HeldRatingKind kind) =>
    authority == _faa && kind == HeldRatingKind.towingRating
    ? 'Towing endorsement'
    : _ratingKindLabels[kind]!;

/// The kinds this screen can add per authority: the ones Totals and Currency
/// read today. The FAA has no night rating.
const _addableKinds = {
  _easa: [
    HeldRatingKind.classRating,
    HeldRatingKind.typeRating,
    HeldRatingKind.instrumentRating,
    HeldRatingKind.nightRating,
    HeldRatingKind.towingRating,
    HeldRatingKind.aerobaticRating,
    HeldRatingKind.mountainRating,
    HeldRatingKind.languageProficiency,
  ],
  _faa: [
    HeldRatingKind.classRating,
    HeldRatingKind.typeRating,
    HeldRatingKind.secondInCommandTypeRating,
    HeldRatingKind.instrumentRating,
    HeldRatingKind.towingRating,
  ],
};

/// The pilot's own details and licences, each with the ratings and medicals
/// held under it: what decides which authorities Totals can show and which
/// currency rules apply. Nothing here is prefilled with a guess: a blank field
/// means "not entered".
class PilotRecordScreen extends ConsumerWidget {
  const PilotRecordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(pilotProfileProvider);
    final licencesAsync = ref.watch(licencesProvider);
    final licences = licencesAsync.value ?? const [];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Profile and licences'),
            Expanded(
              child: profileAsync.hasError || licencesAsync.hasError
                  ? const Center(
                      child: Text('Your profile could not be loaded.'),
                    )
                  : !profileAsync.hasValue || !licencesAsync.hasValue
                  ? const Center(child: CircularProgressIndicator())
                  // Not a lazy list: scrolling the form away would drop what
                  // was typed in it.
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ProfileForm(profile: profileAsync.value),
                          const SectionCaps(
                            'LICENCES',
                            padding: EdgeInsets.fromLTRB(4, 26, 4, 12),
                          ),
                          for (final licence in licences)
                            _LicenceCard(
                              key: ValueKey(licence.jurisdictionId),
                              licence: licence,
                              licences: licences,
                              dateOfBirthKnown: profileAsync.value != null,
                            ),
                          const PastQuestionsNotice(
                            margin: EdgeInsets.only(bottom: 18),
                          ),
                          AddAnotherLicence(licences: licences),
                          const SectionCaps(
                            'ADDRESSES',
                            padding: EdgeInsets.fromLTRB(4, 26, 4, 12),
                          ),
                          const HolderAddressList(),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything a licence decides is read through these.
void _refreshLicences(WidgetRef ref) {
  ref.invalidate(licencesProvider);
  _refreshRatings(ref);
  _refreshMedicals(ref);
  ref.invalidate(heldAircraftQualificationsProvider);
}

void _refreshRatings(WidgetRef ref) {
  ref.invalidate(heldRatingsProvider);
  ref.invalidate(heldRatingRowsProvider);
}

void _refreshMedicals(WidgetRef ref) {
  ref.invalidate(medicalCertificatesProvider);
  ref.invalidate(medicalCertificateRowsProvider);
}

String _authorityLabel(String jurisdictionId) =>
    jurisdictionLabels[jurisdictionId] ?? jurisdictionId;

/// The "+ Add a licence" button, or a line saying there is no other authority
/// left to add one from.
class AddAnotherLicence extends ConsumerWidget {
  const AddAnotherLicence({super.key, required this.licences});

  final List<Licence> licences;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final held = {for (final licence in licences) licence.jurisdictionId};
    if (jurisdictionLabels.keys.every(held.contains)) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          'You have added a licence from every authority the app supports.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
        ),
      );
    }
    return NeuButton(
      label: '+ Add a licence',
      onPressed: () => _editLicence(context, ref, licences: licences),
    );
  }
}

Future<void> _editLicence(
  BuildContext context,
  WidgetRef ref, {
  required List<Licence> licences,
  Licence? current,
  bool hasRatings = false,
}) async {
  final licence = await showDialog<Licence>(
    context: context,
    builder: (_) => _LicenceDialog(
      licences: licences,
      current: current,
      hasRatings: hasRatings,
    ),
  );
  if (licence == null) return;
  await ref.read(licenceRepositoryProvider).save(licence);
  _refreshLicences(ref);
  if (current != null) return;
  // A new licence can need what the form left out until now.
  await ref.read(flightQuestionsProvider.future);
  await ref.read(allFlightRecordsProvider.future);
  if (context.mounted && ref.read(openFlightQuestionsProvider).isNotEmpty) {
    await openPastQuestions(context);
  }
}

/// One licence with everything held under it.
class _LicenceCard extends ConsumerWidget {
  const _LicenceCard({
    super.key,
    required this.licence,
    required this.licences,
    required this.dateOfBirthKnown,
  });

  final Licence licence;

  /// Every licence, this one included, in the pilot's order.
  final List<Licence> licences;
  final bool dateOfBirthKnown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: context.inkTiers.muted,
    );
    final id = licence.jurisdictionId;
    final label = _authorityLabel(id);
    final ratings = [
      for (final row
          in ref.watch(heldRatingRowsProvider).value ??
              const <({String id, HeldRating record})>[])
        if (row.record.jurisdictionId == id) row,
    ];
    final medicals = [
      for (final row
          in ref.watch(medicalCertificateRowsProvider).value ??
              const <({String id, MedicalCertificate record})>[])
        if (row.record.jurisdictionId == id) row,
    ];
    final isPrimary = licence == licences.first;

    return NeuCard(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NeuRowContent(
            title: label,
            subtitle: [
              ?licenceLevelLabelsOf(licence.jurisdictionId)[licence.level],
              licence.held
                  ? licence.number ?? 'No number entered'
                  : notHeldYetLabel,
              if (isPrimary && licences.length > 1) 'primary',
            ].join(' · '),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'Edit $label',
                  onPressed: () => _editLicence(
                    context,
                    ref,
                    licences: licences,
                    current: licence,
                    hasRatings: ratings.isNotEmpty,
                  ),
                ),
                _RemoveButton(
                  title: label,
                  consequence: _removalConsequence(
                    ratings.length,
                    medicals.length,
                  ),
                  onRemove: () async {
                    await ref.read(licenceRepositoryProvider).delete(id);
                    _refreshLicences(ref);
                  },
                ),
              ],
            ),
          ),
          if (licence.basedOnJurisdictionId case final basis?)
            Text(
              id == _faa
                  ? 'Issued under §61.75, based on your '
                        '${_authorityLabel(basis)} licence'
                  : 'Based on your ${_authorityLabel(basis)} licence',
              style: muted,
            ),
          if (!licence.held) ...[
            const SizedBox(height: 4),
            Text(
              'Once you have it, tap the pencil and answer "Yes". You can then '
              'add your ratings.',
              style: muted,
            ),
          ],
          // Ratings come with the licence, but any that are there can be removed.
          if (licence.held || ratings.isNotEmpty) const _GroupLabel('Ratings'),
          for (final row in ratings)
            _RecordTile(
              title: row.record.designator,
              subtitle:
                  '${_ratingKindLabel(id, row.record.kind)}'
                  '${row.record.languageProficiencyLevel == null ? '' : ' level ${row.record.languageProficiencyLevel}'} · '
                  'issued ${context.dateFormat.format(row.record.issueDate)}'
                  '${row.record.expiryDate == null ? '' : ' · expires ${context.dateFormat.format(row.record.expiryDate!)}'}',
              onEdit: _addableKinds[id]!.contains(row.record.kind)
                  ? () => _editRating(context, ref, ratings, row)
                  : null,
              onRemove: () async {
                await ref.read(heldRatingRepositoryProvider).delete(row.id);
                _refreshRatings(ref);
              },
            ),
          if (licence.held)
            NeuButton(
              label: '+ Add a rating',
              onPressed: () => _editRating(context, ref, ratings, null),
            ),
          const _GroupLabel('Medicals'),
          for (final row in medicals)
            _RecordTile(
              title: _medicalLabels[row.record.certificateClass]!,
              subtitle:
                  'Examined ${context.dateFormat.format(row.record.issueDate)}',
              onEdit: () => _editMedical(context, ref, row),
              onRemove: () async {
                await ref
                    .read(medicalCertificateRepositoryProvider)
                    .delete(row.id);
                _refreshMedicals(ref);
              },
            ),
          if (medicals.isNotEmpty && !dateOfBirthKnown)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Currency leaves medicals out until your date of birth is '
                'saved above, because how long they last depends on your age.',
                style: muted,
              ),
            ),
          NeuButton(
            label: '+ Add a medical',
            onPressed: () => _editMedical(context, ref, null),
          ),
        ],
      ),
    );
  }

  static String _removalConsequence(int ratings, int medicals) {
    String count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
    final lost = [
      if (ratings > 0) count(ratings, 'rating'),
      if (medicals > 0) count(medicals, 'medical'),
    ].join(' and ');
    return '${lost.isEmpty ? '' : 'This also removes the $lost under it. '}'
        'Your flights are not affected.';
  }

  Future<void> _editRating(
    BuildContext context,
    WidgetRef ref,
    List<({String id, HeldRating record})> held,
    ({String id, HeldRating record})? current,
  ) async {
    final entered = await showDialog<_EnteredRating>(
      context: context,
      builder: (_) => _RatingDialog(
        authority: licence.jurisdictionId,
        isLapl: licence.level == LicenceLevel.lapl,
        basis: licence.basedOnJurisdictionId,
        hasEnglish: held.any((row) => isEnglishProficiency(row.record)),
        current: current?.record,
      ),
    );
    if (entered == null) return;
    final repository = ref.read(heldRatingRepositoryProvider);
    await repository.upsert(entered.rating, id: current?.id);
    if (entered.english case final english?) await repository.upsert(english);
    _refreshRatings(ref);
  }

  Future<void> _editMedical(
    BuildContext context,
    WidgetRef ref,
    ({String id, MedicalCertificate record})? current,
  ) async {
    final medical = await showDialog<MedicalCertificate>(
      context: context,
      builder: (_) => _MedicalDialog(
        authority: licence.jurisdictionId,
        current: current?.record,
      ),
    );
    if (medical == null) return;
    await ref
        .read(medicalCertificateRepositoryProvider)
        .upsert(medical, id: current?.id);
    _refreshMedicals(ref);
  }
}

/// Where the pilot has lived, for the address page of the printed logbook.
/// Also shown on the export screen, which is where an empty one is noticed.
class HolderAddressList extends ConsumerWidget {
  const HolderAddressList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(holderAddressRowsProvider).value ?? const [];
    final until = HolderAddress.untilDates([
      for (final row in rows) row.record,
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            rows.isEmpty
                ? 'Optional. Printed on page 2 of the EASA logbook, which is left '
                      'blank to fill in by hand if you add none.'
                : 'Printed on page 2 of the EASA logbook, oldest first. Each one ends '
                      'on the day the next one starts.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
          ),
        ),
        for (final (i, row) in rows.indexed)
          _RecordTile(
            title: row.record.lines.join(', '),
            subtitle: _dates(context.dateFormat, row.record.from, until[i]),
            onEdit: () => _edit(context, ref, rows, row),
            onRemove: () async {
              await ref.read(holderAddressRepositoryProvider).delete(row.id);
              ref.invalidate(holderAddressRowsProvider);
            },
          ),
        NeuButton(
          label: '+ Add an address',
          onPressed: () => _edit(context, ref, rows, null),
        ),
      ],
    );
  }

  static String _dates(
    AppDateFormat format,
    CalendarDate? from,
    CalendarDate? to,
  ) => switch ((from, to)) {
    (null, null) => 'No start date',
    (final from?, null) => 'From ${format.format(from)}',
    (null, final to?) => 'Until ${format.format(to)}',
    (final from?, final to?) =>
      '${format.format(from)} to ${format.format(to)}',
  };

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    List<({String id, HolderAddress record})> rows,
    ({String id, HolderAddress record})? current,
  ) async {
    final address = await showDialog<HolderAddress>(
      context: context,
      builder: (_) => _AddressDialog(
        current: current?.record,
        startRequired: rows.any(
          (row) => row.id != current?.id && row.record.from == null,
        ),
      ),
    );
    if (address == null) return;
    await ref
        .read(holderAddressRepositoryProvider)
        .upsert(address, id: current?.id);
    ref.invalidate(holderAddressRowsProvider);
  }
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog({this.current, required this.startRequired});

  /// The address being edited, or null to add one.
  final HolderAddress? current;

  /// Whether another address already has no start date. Only one can, the
  /// oldest: with two there would be no telling their order.
  final bool startRequired;

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  late final _address = TextEditingController(text: widget.current?.address);
  late CalendarDate? _from = widget.current?.from;
  bool _fromUnfinished = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = _from;
    final valid =
        _address.text.trim().isNotEmpty &&
        !_fromUnfinished &&
        (from == null ? !widget.startRequired : _happened(from));
    return _RecordDialog(
      title: widget.current == null ? 'Add an address' : 'Edit address',
      confirmLabel: widget.current == null ? 'Add' : 'Save',
      result: valid
          ? HolderAddress(address: _address.text.trim(), from: from)
          : null,
      children: [
        NeuTextField(
          label: 'Address, up to ${HolderAddress.maxLines} lines',
          controller: _address,
          maxLines: HolderAddress.maxLines,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
        ),
        DateField(
          label: widget.startRequired
              ? 'Lived here from'
              : 'Lived here from (optional for your first address)',
          latest: localToday(),
          value: from,
          error: _fromUnfinished ? 'Finish this date, or clear it' : null,
          onUnfinished: (value) => setState(() => _fromUnfinished = value),
          onChanged: (date) => setState(() => _from = date),
        ),
      ],
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.labelLarge?.copyWith(color: context.inkTiers.muted),
    ),
  );
}

/// The way in from an empty Logbook, Totals or Currency screen.
class AddLicenceButton extends StatelessWidget {
  const AddLicenceButton({super.key, this.label = 'Add your licence'});

  final String label;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () => Navigator.of(
      context,
    ).push<void>(AppPageRoute(builder: (_) => const PilotRecordScreen())),
    child: Text(label),
  );
}

/// In place of the figures no licence has been entered for.
class LicenceNeeded extends StatelessWidget {
  const LicenceNeeded({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        'PIC, night, cross-country and instrument time depend on the '
        'authority. Add the licence you hold, or the one you are training '
        'for, to see them.',
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted),
      ),
      const SizedBox(height: 14),
      const AddLicenceButton(),
    ],
  );
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({required this.profile});

  final PilotProfile? profile;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  late final _name = TextEditingController(text: widget.profile?.holderName);
  late final _homeBase = TextEditingController(
    text: widget.profile?.homeBaseIcao,
  );
  late CalendarDate? _dateOfBirth = widget.profile?.dateOfBirth;

  @override
  void dispose() {
    _name.dispose();
    _homeBase.dispose();
    super.dispose();
  }

  String? _textOrNull(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _save() async {
    await ref
        .read(pilotProfileRepositoryProvider)
        .save(
          PilotProfile(
            dateOfBirth: _dateOfBirth!,
            homeBaseIcao: _textOrNull(_homeBase)?.toUpperCase(),
            holderName: _textOrNull(_name),
          ),
        );
    ref.invalidate(pilotProfileProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Details saved.')));
  }

  @override
  Widget build(BuildContext context) {
    return NeuCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NeuTextField(
            label: 'Name on your licence',
            controller: _name,
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 14),
          DateField(
            label: 'Date of birth',
            latest: localToday(),
            value: _dateOfBirth,
            onChanged: (date) => setState(() => _dateOfBirth = date),
          ),
          const SizedBox(height: 14),
          NeuTextField(
            label: 'Home aerodrome, ICAO code (optional)',
            controller: _homeBase,
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 16),
          NeuButton(
            label: 'Save details',
            style: NeuButtonStyle.accent,
            onPressed: _happened(_dateOfBirth) ? _save : null,
          ),
        ],
      ),
    );
  }
}

class _LicenceDialog extends StatefulWidget {
  const _LicenceDialog({
    required this.licences,
    required this.hasRatings,
    this.current,
  });

  /// Every licence already entered.
  final List<Licence> licences;

  /// The licence being edited, or null to add one.
  final Licence? current;

  /// Whether ratings are entered under [current], so that it must be held.
  final bool hasRatings;

  @override
  State<_LicenceDialog> createState() => _LicenceDialogState();
}

class _LicenceDialogState extends State<_LicenceDialog> {
  late final _number = TextEditingController(text: widget.current?.number);

  /// Null until answered.
  late bool? _holds = widget.current?.held;
  late String? _authority = widget.current?.jurisdictionId;
  late String? _basedOn = widget.current?.basedOnJurisdictionId;
  late LicenceLevel? _level = widget.current?.level;
  late CalendarDate? _issued = widget.current?.issueDate;
  late bool _heldHigher = widget.current?.heldHigherLicence ?? false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    final held = {for (final l in widget.licences) l.jurisdictionId};
    final holds = _holds ?? true;
    // Not one that is itself based on this licence: neither could then stand.
    final bases = [
      for (final l in widget.licences)
        if (l.held &&
            l.jurisdictionId != current?.jurisdictionId &&
            (current == null ||
                l.basedOnJurisdictionId != current.jurisdictionId))
          l.jurisdictionId,
    ];
    final authority = _authority;
    final number = _number.text.trim();
    // An FAA certificate based on another licence is a private one, §61.75(a).
    final asksLevel =
        authority == _easa ||
        (authority == _faa && (_basedOn == null || !holds));
    final lapl = holds && asksLevel && _level == LicenceLevel.lapl;
    final issued = _issued;
    final canBePlanned =
        current == null ||
        !current.held ||
        (!widget.hasRatings &&
            !widget.licences.any(
              (l) => l.basedOnJurisdictionId == current.jurisdictionId,
            ));
    return _RecordDialog(
      title: current == null
          ? 'Add a licence'
          : 'Edit ${_authorityLabel(current.jurisdictionId)}',
      confirmLabel: current == null ? 'Add' : 'Save',
      result: switch (_holds) {
        null => null,
        _ when authority == null => null,
        // Which medical and which hours it takes depend on it.
        false when _level == null => null,
        false => Licence(jurisdictionId: authority, held: false, level: _level),
        true when lapl && (issued == null || !_happened(issued)) => null,
        true => Licence(
          jurisdictionId: authority,
          number: number.isEmpty ? null : number,
          basedOnJurisdictionId: _basedOn,
          level: asksLevel ? _level : null,
          issueDate: lapl ? issued : null,
          heldHigherLicence: lapl ? _heldHigher : null,
        ),
      },
      children: [
        if (canBePlanned) ...[
          _Choice<bool>(
            label: 'Do you hold this licence?',
            value: _holds,
            options: const {
              true: 'Yes',
              false: 'Not yet, in training or planned',
            },
            onChanged: (value) => setState(() => _holds = value),
          ),
          if (!holds)
            const EntryHint(
              'Your flights then keep what this authority asks for, and '
              'Progress counts your hours towards the licence.',
            ),
        ],
        // Fixed once added: ratings and medicals hang off the authority.
        if (current == null)
          _Choice<String>(
            label: 'Authority',
            value: authority,
            options: {
              for (final MapEntry(:key, :value) in jurisdictionLabels.entries)
                if (!held.contains(key)) key: value,
            },
            onChanged: (id) => setState(() => _authority = id),
          ),
        if (asksLevel)
          _Choice<LicenceLevel>(
            label: holds ? 'Type of licence' : 'Which licence will it be?',
            value: _level,
            options: licenceLevelLabelsOf(authority!),
            onChanged: (level) => setState(() => _level = level),
          ),
        if (lapl) ...[
          DateField(
            label: 'LAPL issued',
            latest: localToday(),
            value: issued,
            onChanged: (date) => setState(() => _issued = date),
          ),
          EntryToggleRow(
            label: 'I held a PPL, CPL, MPL or ATPL for aeroplanes before',
            subtitle:
                'Otherwise passengers have to wait for 10 hours as PIC after '
                'the LAPL is issued',
            value: _heldHigher,
            onChanged: (value) => setState(() => _heldHigher = value),
          ),
        ],
        if (holds)
          LicenceNumberField(
            controller: _number,
            label: 'Licence number (optional)',
            onChanged: (_) => setState(() {}),
          ),
        if (holds && bases.isNotEmpty && authority == _faa) ...[
          _Choice<String?>(
            label: 'Issued under §61.75?',
            value: _basedOn,
            options: {
              null: 'No, or converted (BASA)',
              for (final id in bases) id: 'Yes, from ${_authorityLabel(id)}',
            },
            onChanged: (id) => setState(() => _basedOn = id),
          ),
          // Both are issued "on the basis of" the other licence, in the FAA's
          // own words (§61.75(a); AC 61-143 §9), so the difference is spelt out.
          const EntryHint(
            'A §61.75 certificate is issued without any flying, and only works '
            'while your other licence is valid. One converted under the EU-US '
            'agreement (BASA) needed an FAA knowledge test and flight review '
            'first, and stands on its own.',
          ),
        ] else if (holds && bases.isNotEmpty)
          _Choice<String?>(
            label: 'Based on another licence?',
            value: _basedOn,
            options: {
              null: 'No, it stands on its own',
              for (final id in bases) id: 'Yes, ${_authorityLabel(id)}',
            },
            onChanged: (id) => setState(() => _basedOn = id),
          ),
      ],
    );
  }
}

/// What [_RatingDialog] returns: the rating, and the English proficiency asked
/// for with an instrument rating if it was filled in.
typedef _EnteredRating = ({HeldRating rating, HeldRating? english});

class _RatingDialog extends StatefulWidget {
  const _RatingDialog({
    required this.authority,
    required this.isLapl,
    required this.basis,
    required this.hasEnglish,
    this.current,
  });

  /// The licence the rating is held under.
  final String authority;

  /// A LAPL takes fewer classes, which do not expire, and no type or
  /// instrument rating (`FCL.105.A(a)`, `FCL.700(a)(1)`).
  final bool isLapl;

  /// The authority of the licence this one was issued on the basis of, §61.75.
  final String? basis;

  /// Whether an English proficiency is already on file under this licence.
  final bool hasEnglish;

  /// The rating being edited, or null to add one.
  final HeldRating? current;

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  String get _authority => widget.authority;
  late HeldRatingKind? _kind = widget.current?.kind;
  late String? _classRating = _currentIf(HeldRatingKind.classRating);
  late String? _instrumentRating = _currentIf(HeldRatingKind.instrumentRating);

  /// The one chosen of [_namedRatings], and the kind it was chosen for.
  late (HeldRatingKind, String)? _named = switch (widget.current) {
    final rating? when _namedRatings.containsKey((_authority, rating.kind)) => (
      rating.kind,
      rating.designator,
    ),
    _ => null,
  };
  late final _type = TextEditingController(
    text:
        _currentIf(HeldRatingKind.typeRating) ??
        _currentIf(HeldRatingKind.secondInCommandTypeRating),
  );
  late final _language = TextEditingController(
    text: _currentIf(HeldRatingKind.languageProficiency),
  );
  late int? _languageLevel = widget.current?.languageProficiencyLevel;
  late CalendarDate? _issued = widget.current?.issueDate;
  late CalendarDate? _expires = widget.current?.expiryDate;

  int? _englishLevel;
  CalendarDate? _englishIssued;
  CalendarDate? _englishExpires;

  /// `FCL.055(d)`: an IR needs English, and only English. A BIR does not.
  bool get _asksEnglish =>
      _authority == _easa &&
      _kind == HeldRatingKind.instrumentRating &&
      _instrumentRating == 'IR' &&
      !widget.hasEnglish;

  /// An FAA instrument rating on a §61.75 certificate comes from the other
  /// licence's one or from the FAA's own test, and only the first lapses with it.
  bool get _asksInstrumentSource =>
      _authority == _faa &&
      widget.basis != null &&
      _kind == HeldRatingKind.instrumentRating;

  String? _currentIf(HeldRatingKind kind) =>
      widget.current?.kind == kind ? widget.current?.designator : null;

  @override
  void initState() {
    super.initState();
    _type.addListener(() => setState(() {}));
    _language.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _type.dispose();
    _language.dispose();
    super.dispose();
  }

  /// `IR` is the exact designator `FCL.060(b)(2)(ii)`'s instrument-rating
  /// alternative looks for. EASA's basic instrument rating is a rating of its
  /// own (`FCL.835`) which that alternative does not name.
  String? get _designator => switch (_kind) {
    HeldRatingKind.classRating => _classRating,
    HeldRatingKind.typeRating || HeldRatingKind.secondInCommandTypeRating =>
      _type.text.trim().isEmpty ? null : _type.text.trim().toUpperCase(),
    HeldRatingKind.instrumentRating =>
      _authority == _easa || _asksInstrumentSource
          ? _instrumentRating
          // Kept on a certificate that no longer asks, not overwritten.
          : _instrumentRating ?? 'IR',
    HeldRatingKind.nightRating => 'Night',
    HeldRatingKind.languageProficiency =>
      _language.text.trim().isEmpty || _languageLevel == null
          ? null
          : _language.text.trim(),
    HeldRatingKind.towingRating ||
    HeldRatingKind.aerobaticRating ||
    HeldRatingKind.mountainRating => _namedDesignator,
    _ => null,
  };

  Map<String, String> get _namedOptions =>
      _namedRatings[(_authority, _kind)] ?? const {};

  String? get _namedDesignator {
    if (_namedOptions.length == 1) return _namedOptions.keys.single;
    return switch (_named) {
      (final kind, final name) when kind == _kind => name,
      _ => null,
    };
  }

  static const _neverExpiring = {
    HeldRatingKind.nightRating,
    HeldRatingKind.towingRating,
    HeldRatingKind.aerobaticRating,
    HeldRatingKind.mountainRating,
  };

  /// Whether the authority prints a new date on it at each revalidation.
  bool get _isIssuedOnce =>
      _neverExpiring.contains(_kind) ||
      (widget.isLapl && _kind == HeldRatingKind.classRating);

  /// EASA ratings expire, except the additional ratings of Subpart I, the
  /// classes on a LAPL and level 6 in a language (`FCL.055(c)`), and FAA ones
  /// never do
  /// (`docs/ratings-and-endorsements.md` §1, §6).
  bool get _needsExpiry =>
      _authority == _easa &&
      !_isIssuedOnce &&
      !(_kind == HeldRatingKind.languageProficiency && _languageLevel == 6);

  HeldRating? get _result {
    final kind = _kind;
    final designator = _designator;
    final issued = _issued;
    if (kind == null || designator == null) return null;
    if (issued == null || !_happened(issued)) return null;
    final expires = _expires;
    if (_needsExpiry && (expires == null || expires < issued)) return null;
    return HeldRating(
      kind: kind,
      designator: designator,
      jurisdictionId: _authority,
      issueDate: issued,
      expiryDate: _needsExpiry ? expires : null,
      languageProficiencyLevel: kind == HeldRatingKind.languageProficiency
          ? _languageLevel
          : null,
    );
  }

  /// Null until everything needed is there. English can be left for later, but
  /// not half filled in.
  _EnteredRating? get _entered {
    final rating = _result;
    if (rating == null) return null;
    final level = _englishLevel;
    if (!_asksEnglish || level == null) return (rating: rating, english: null);
    final issued = _englishIssued;
    final expires = level == 6 ? null : _englishExpires;
    if (issued == null || !_happened(issued)) return null;
    if (level != 6 && (expires == null || expires < issued)) return null;
    return (
      rating: rating,
      english: HeldRating(
        kind: HeldRatingKind.languageProficiency,
        designator: englishLanguage,
        jurisdictionId: _authority,
        issueDate: issued,
        expiryDate: expires,
        languageProficiencyLevel: level,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final expires = _expires;
    final issued = _issued;
    final englishIssued = _englishIssued;
    final englishExpires = _englishExpires;
    return _RecordDialog(
      title:
          '${widget.current == null ? 'Add a rating' : 'Edit rating'} · '
          '${jurisdictionShortLabels[_authority] ?? _authority}',
      confirmLabel: widget.current == null ? 'Add' : 'Save',
      result: _entered,
      children: [
        _Choice<HeldRatingKind>(
          label: 'Kind',
          value: _kind,
          options: {
            for (final k in _addableKinds[_authority]!)
              if (!widget.isLapl ||
                  k == _kind ||
                  (k != HeldRatingKind.typeRating &&
                      k != HeldRatingKind.instrumentRating))
                k: _ratingKindLabel(_authority, k),
          },
          onChanged: (kind) => setState(() => _kind = kind),
        ),
        if (_kind == HeldRatingKind.classRating)
          _Choice<String>(
            label: 'Class',
            value: _classRating,
            options: {
              for (final c in _classRatings[_authority]!)
                if (!widget.isLapl || _laplClasses.contains(c)) c: c,
            },
            onChanged: (value) => setState(() => _classRating = value),
          ),
        if (_namedOptions.length > 1)
          _Choice<String>(
            label: 'For',
            value: _namedDesignator,
            options: _namedOptions,
            onChanged: (value) =>
                setState(() => _named = value == null ? null : (_kind!, value)),
          ),
        if (_kind == HeldRatingKind.instrumentRating && _authority == _easa)
          _Choice<String>(
            label: 'Instrument rating',
            value: _instrumentRating,
            options: _easaInstrumentRatings,
            onChanged: (value) => setState(() => _instrumentRating = value),
          ),
        if (_asksInstrumentSource) ...[
          _Choice<String>(
            label: 'It came from',
            value: _instrumentRating,
            options: {
              'IR': 'My ${_authorityLabel(widget.basis!)} rating',
              HeldRating.faaTestedInstrumentRating: 'The FAA practical test',
            },
            onChanged: (value) => setState(() => _instrumentRating = value),
          ),
          const EntryHint(
            'A rating earned by the FAA test is marked "U.S. TEST PASSED" on '
            'the certificate.',
          ),
        ],
        if (_kind == HeldRatingKind.typeRating ||
            _kind == HeldRatingKind.secondInCommandTypeRating)
          NeuTextField(
            label: 'Type, e.g. A320',
            controller: _type,
            textCapitalization: TextCapitalization.characters,
          ),
        if (_kind == HeldRatingKind.typeRating && _authority == _easa)
          const EntryHint(
            'Aeroplanes only for now: the revalidation rules for helicopter '
            'types are not in the app.',
          ),
        if (_kind == HeldRatingKind.languageProficiency) ...[
          NeuTextField(
            label: 'Language, e.g. English',
            controller: _language,
            textCapitalization: TextCapitalization.words,
          ),
          _Choice<int>(
            label: 'Level',
            value: _languageLevel,
            options: _languageLevels,
            onChanged: (level) => setState(() => _languageLevel = level),
          ),
        ],
        DateField(
          label: _isIssuedOnce ? 'Issued' : 'Issued or last revalidated',
          latest: localToday(),
          value: _issued,
          onChanged: (date) => setState(() => _issued = date),
        ),
        if (_needsExpiry)
          DateField(
            label: 'Expires',
            value: _expires,
            error: expires != null && issued != null && expires < issued
                ? 'Must be after the issue date'
                : null,
            onChanged: (date) => setState(() => _expires = date),
          ),
        if (_asksEnglish) ...[
          const EntryHint(
            'An IR can only be used with a valid English proficiency '
            '(FCL.055(d)). Until you add it, Currency shows the IR as not '
            'current.',
          ),
          _Choice<int?>(
            label: 'English proficiency',
            value: _englishLevel,
            options: const {null: 'Add it later', ..._languageLevels},
            onChanged: (level) => setState(() => _englishLevel = level),
          ),
          if (_englishLevel != null)
            DateField(
              label: 'English issued or last revalidated',
              latest: localToday(),
              value: englishIssued,
              onChanged: (date) => setState(() => _englishIssued = date),
            ),
          if (_englishLevel != null && _englishLevel != 6)
            DateField(
              label: 'English expires',
              value: englishExpires,
              error:
                  englishExpires != null &&
                      englishIssued != null &&
                      englishExpires < englishIssued
                  ? 'Must be after the issue date'
                  : null,
              onChanged: (date) => setState(() => _englishExpires = date),
            ),
        ],
      ],
    );
  }
}

class _MedicalDialog extends StatefulWidget {
  const _MedicalDialog({required this.authority, this.current});

  /// The licence the medical is held under.
  final String authority;

  /// The medical being edited, or null to add one.
  final MedicalCertificate? current;

  @override
  State<_MedicalDialog> createState() => _MedicalDialogState();
}

class _MedicalDialogState extends State<_MedicalDialog> {
  late MedicalCertificateClass? _class = widget.current?.certificateClass;
  late CalendarDate? _issued = widget.current?.issueDate;
  late CalendarDate? _previousExpiry = widget.current?.previousExpiryDate;
  bool _previousUnfinished = false;
  late bool _singlePilotCommercial =
      widget.current?.singlePilotCommercialPassengers ?? false;

  @override
  Widget build(BuildContext context) {
    final authority = widget.authority;
    final easa = authority == _easa;
    final previousExpiry = easa ? _previousExpiry : null;
    final certificateClass = _class;
    final issued = _issued;
    return _RecordDialog(
      title:
          '${widget.current == null ? 'Add a medical' : 'Edit medical'} · '
          '${jurisdictionShortLabels[authority] ?? authority}',
      confirmLabel: widget.current == null ? 'Add' : 'Save',
      result:
          certificateClass == null ||
              issued == null ||
              !_happened(issued) ||
              _previousUnfinished
          ? null
          : MedicalCertificate(
              certificateClass: certificateClass,
              jurisdictionId: authority,
              issueDate: issued,
              previousExpiryDate: previousExpiry,
              singlePilotCommercialPassengers:
                  certificateClass == MedicalCertificateClass.easaClass1 &&
                  _singlePilotCommercial,
            ),
      children: [
        _Choice<MedicalCertificateClass>(
          label: 'Class',
          value: certificateClass,
          options: {
            for (final c in _medicalClasses[authority]!) c: _medicalLabels[c]!,
          },
          onChanged: (value) => setState(() => _class = value),
        ),
        DateField(
          label: 'Date of examination',
          latest: localToday(),
          value: issued,
          onChanged: (date) => setState(() => _issued = date),
        ),
        if (easa)
          DateField(
            label: 'Previous certificate expired or expires (optional)',
            value: _previousExpiry,
            onChanged: (date) => setState(() => _previousExpiry = date),
            onUnfinished: (unfinished) => _previousUnfinished = unfinished,
          ),
        if (certificateClass == MedicalCertificateClass.easaClass1)
          EntryToggleRow(
            label: 'I fly single-pilot commercial flights with passengers',
            subtitle: 'Valid for 6 months instead of 12 from age 40',
            value: _singlePilotCommercial,
            onChanged: (value) =>
                setState(() => _singlePilotCommercial = value),
          ),
      ],
    );
  }
}

/// Shared dialog frame: its button stays disabled until [result] is complete.
class _RecordDialog extends StatelessWidget {
  const _RecordDialog({
    required this.title,
    required this.confirmLabel,
    required this.result,
    required this.children,
  });

  final String title;
  final String confirmLabel;
  final Object? result;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(title),
    scrollable: true,
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: children,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: result == null
            ? null
            : () => Navigator.of(context).pop(result),
        child: Text(confirmLabel),
      ),
    ],
  );
}

/// A rating or medical inside a licence's card, or an address. Tapping it edits
/// it.
class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.title,
    required this.subtitle,
    required this.onEdit,
    required this.onRemove,
  });

  final String title;
  final String subtitle;

  /// Null for a kind of rating this screen has no form for.
  final VoidCallback? onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => NeuCard(
    radius: 16,
    depth: NeuDepth.small,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
    onTap: onEdit,
    child: NeuRowContent(
      title: title,
      subtitle: subtitle,
      trailing: _RemoveButton(
        title: title,
        consequence: 'Your flights are not affected.',
        onRemove: onRemove,
      ),
    ),
  );
}

/// A bin that asks before it removes anything.
class _RemoveButton extends StatelessWidget {
  const _RemoveButton({
    required this.title,
    required this.consequence,
    required this.onRemove,
  });

  final String title;
  final String consequence;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.delete_outline),
    tooltip: 'Remove $title',
    onPressed: () async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Remove $title?'),
          content: Text(consequence),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed == true) onRemove();
    },
  );
}

class _Choice<T> extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T? value;
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) => NeuMenuField<T>(
    label: label,
    value: value,
    options: options,
    onChanged: onChanged,
  );
}

bool _happened(CalendarDate? date) => date != null && date <= localToday();
