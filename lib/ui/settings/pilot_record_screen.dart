import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/pilot_record/held_rating.dart';
import '../../domain/pilot_record/medical_certificate.dart';
import '../../domain/pilot_record/pilot_profile.dart';
import '../entry/widgets/entry_toggle_row.dart';
import '../jurisdiction_display.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../widgets/date_format.dart';
import '../widgets/licence_number_field.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';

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

const _easaInstrumentRatings = {
  'IR': 'Instrument rating (IR)',
  'BIR': 'Basic instrument rating (BIR)',
};

const _medicalClasses = {
  _easa: [
    MedicalCertificateClass.easaClass1,
    MedicalCertificateClass.easaClass2,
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
  MedicalCertificateClass.faaFirstClass: 'First class',
  MedicalCertificateClass.faaSecondClass: 'Second class',
  MedicalCertificateClass.faaThirdClass: 'Third class',
};

const _ratingKindLabels = {
  HeldRatingKind.classRating: 'Class rating',
  HeldRatingKind.typeRating: 'Type rating',
  HeldRatingKind.instrumentRating: 'Instrument rating',
  HeldRatingKind.instructorCertificate: 'Instructor certificate',
  HeldRatingKind.languageProficiency: 'Language proficiency',
};

/// The kinds this screen can add: the ones Totals and Currency read today.
const _addableKinds = [
  HeldRatingKind.classRating,
  HeldRatingKind.typeRating,
  HeldRatingKind.instrumentRating,
];

/// The pilot's own details, ratings and medicals — what decides which
/// authorities Totals can show and which currency rules apply. Nothing here
/// is prefilled with a guess: a blank field means "not entered".
class PilotRecordScreen extends ConsumerWidget {
  const PilotRecordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(pilotProfileProvider);
    final ratings = ref.watch(heldRatingRowsProvider).value ?? const [];
    final medicals =
        ref.watch(medicalCertificateRowsProvider).value ?? const [];
    final profile = profileAsync.value;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Profile and licences'),
            Expanded(
              child: profileAsync.hasError
                  ? const Center(
                      child: Text('Your profile could not be loaded.'),
                    )
                  : !profileAsync.hasValue
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                      children: [
                        _ProfileForm(profile: profile),
                        const SectionCaps(
                          'RATINGS',
                          padding: EdgeInsets.fromLTRB(4, 26, 4, 12),
                        ),
                        for (final row in ratings)
                          _RecordTile(
                            title:
                                '${jurisdictionLabels[row.record.jurisdictionId] ?? row.record.jurisdictionId}'
                                ' · ${row.record.designator}',
                            subtitle:
                                '${_ratingKindLabels[row.record.kind]} · '
                                'issued ${context.dateFormat.format(row.record.issueDate)}'
                                '${row.record.expiryDate == null ? '' : ' · expires ${context.dateFormat.format(row.record.expiryDate!)}'}',
                            onRemove: () async {
                              await ref
                                  .read(heldRatingRepositoryProvider)
                                  .delete(row.id);
                              _refreshRatings(ref);
                            },
                          ),
                        _AddButton(
                          label: 'Add a rating',
                          enabled: profile != null,
                          onPressed: () => _addRating(context, ref),
                        ),
                        const SectionCaps(
                          'MEDICALS',
                          padding: EdgeInsets.fromLTRB(4, 26, 4, 12),
                        ),
                        for (final row in medicals)
                          _RecordTile(
                            title:
                                '${jurisdictionLabels[row.record.jurisdictionId] ?? row.record.jurisdictionId}'
                                ' · ${_medicalLabels[row.record.certificateClass]}',
                            subtitle:
                                'Issued ${context.dateFormat.format(row.record.issueDate)}',
                            onRemove: () async {
                              await ref
                                  .read(medicalCertificateRepositoryProvider)
                                  .delete(row.id);
                              _refreshMedicals(ref);
                            },
                          ),
                        _AddButton(
                          label: 'Add a medical',
                          enabled: profile != null,
                          onPressed: () => _addMedical(context, ref),
                        ),
                        if (profile == null)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'Save your details first. Medical validity depends on '
                              'your date of birth.',
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addRating(BuildContext context, WidgetRef ref) async {
    final rating = await showDialog<HeldRating>(
      context: context,
      builder: (_) => const _RatingDialog(),
    );
    if (rating == null) return;
    await ref.read(heldRatingRepositoryProvider).upsert(rating);
    _refreshRatings(ref);
  }

  Future<void> _addMedical(BuildContext context, WidgetRef ref) async {
    final medical = await showDialog<MedicalCertificate>(
      context: context,
      builder: (_) => const _MedicalDialog(),
    );
    if (medical == null) return;
    await ref.read(medicalCertificateRepositoryProvider).upsert(medical);
    _refreshMedicals(ref);
  }

  void _refreshRatings(WidgetRef ref) {
    ref.invalidate(heldRatingsProvider);
    ref.invalidate(heldRatingRowsProvider);
  }

  void _refreshMedicals(WidgetRef ref) {
    ref.invalidate(medicalCertificatesProvider);
    ref.invalidate(medicalCertificateRowsProvider);
  }
}

/// The way in from an empty Logbook, Totals or Currency screen.
class AddLicenceButton extends StatelessWidget {
  const AddLicenceButton({super.key});

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const PilotRecordScreen())),
    child: const Text('Add your licence'),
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
  late final _licenceNumber = TextEditingController(
    text: widget.profile?.primaryLicenceNumber,
  );
  late final _homeBase = TextEditingController(
    text: widget.profile?.homeBaseIcao,
  );
  late CalendarDate? _dateOfBirth = widget.profile?.dateOfBirth;
  late String? _primary = widget.profile?.primaryJurisdictionId;

  @override
  void dispose() {
    _name.dispose();
    _licenceNumber.dispose();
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
            primaryJurisdictionId: _primary!,
            homeBaseIcao: _textOrNull(_homeBase)?.toUpperCase(),
            holderName: _textOrNull(_name),
            primaryLicenceNumber: _textOrNull(_licenceNumber),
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
          _DateField(
            label: 'Date of birth',
            value: _dateOfBirth,
            onChanged: (date) => setState(() => _dateOfBirth = date),
          ),
          const SizedBox(height: 14),
          _Choice<String>(
            label: 'Primary authority',
            value: _primary,
            options: jurisdictionLabels,
            onChanged: (id) => setState(() => _primary = id),
          ),
          const SizedBox(height: 14),
          LicenceNumberField(
            controller: _licenceNumber,
            label: 'Primary licence number (optional)',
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
            onPressed: _dateOfBirth == null || _primary == null ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _RatingDialog extends StatefulWidget {
  const _RatingDialog();

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  String? _authority;
  HeldRatingKind? _kind;
  String? _classRating;
  String? _instrumentRating;
  final _type = TextEditingController();
  CalendarDate? _issued;
  CalendarDate? _expires;

  @override
  void initState() {
    super.initState();
    _type.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _type.dispose();
    super.dispose();
  }

  /// `IR` is the exact designator `FCL.060(b)(2)(ii)`'s instrument-rating
  /// alternative looks for. EASA's basic instrument rating is a rating of its
  /// own (`FCL.835`) which that alternative does not name.
  String? get _designator => switch (_kind) {
    HeldRatingKind.classRating => _classRating,
    HeldRatingKind.typeRating =>
      _type.text.trim().isEmpty ? null : _type.text.trim().toUpperCase(),
    HeldRatingKind.instrumentRating =>
      _authority == _easa ? _instrumentRating : 'IR',
    _ => null,
  };

  /// EASA ratings expire and FAA ones never do
  /// (`docs/ratings-and-endorsements.md` §1).
  bool get _needsExpiry => _authority == _easa;

  HeldRating? get _result {
    final authority = _authority;
    final kind = _kind;
    final designator = _designator;
    final issued = _issued;
    if (authority == null ||
        kind == null ||
        designator == null ||
        issued == null) {
      return null;
    }
    final expires = _expires;
    if (_needsExpiry && (expires == null || expires < issued)) return null;
    return HeldRating(
      kind: kind,
      designator: designator,
      jurisdictionId: authority,
      issueDate: issued,
      expiryDate: _needsExpiry ? expires : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final expires = _expires;
    final issued = _issued;
    return _RecordDialog(
      title: 'Add a rating',
      result: _result,
      children: [
        _Choice<String>(
          label: 'Authority',
          value: _authority,
          options: jurisdictionLabels,
          onChanged: (id) => setState(() {
            _authority = id;
            _classRating = null;
            _instrumentRating = null;
          }),
        ),
        _Choice<HeldRatingKind>(
          label: 'Kind',
          value: _kind,
          options: {for (final k in _addableKinds) k: _ratingKindLabels[k]!},
          onChanged: (kind) => setState(() => _kind = kind),
        ),
        if (_kind == HeldRatingKind.classRating && _authority != null)
          _Choice<String>(
            key: ValueKey(_authority),
            label: 'Class',
            value: _classRating,
            options: {for (final c in _classRatings[_authority]!) c: c},
            onChanged: (value) => setState(() => _classRating = value),
          ),
        if (_kind == HeldRatingKind.instrumentRating && _authority == _easa)
          _Choice<String>(
            label: 'Instrument rating',
            value: _instrumentRating,
            options: _easaInstrumentRatings,
            onChanged: (value) => setState(() => _instrumentRating = value),
          ),
        if (_kind == HeldRatingKind.typeRating)
          NeuTextField(
            label: 'Type, e.g. A320',
            controller: _type,
            textCapitalization: TextCapitalization.characters,
          ),
        _DateField(
          label: 'Issued or last revalidated',
          value: _issued,
          onChanged: (date) => setState(() => _issued = date),
        ),
        if (_needsExpiry)
          _DateField(
            label: 'Expires',
            value: _expires,
            error: expires != null && issued != null && expires < issued
                ? 'Must be after the issue date'
                : null,
            onChanged: (date) => setState(() => _expires = date),
          ),
      ],
    );
  }
}

class _MedicalDialog extends StatefulWidget {
  const _MedicalDialog();

  @override
  State<_MedicalDialog> createState() => _MedicalDialogState();
}

class _MedicalDialogState extends State<_MedicalDialog> {
  String? _authority;
  MedicalCertificateClass? _class;
  CalendarDate? _issued;
  CalendarDate? _previousExpiry;
  bool _singlePilotCommercial = false;

  @override
  Widget build(BuildContext context) {
    final authority = _authority;
    final easa = authority == _easa;
    final previousExpiry = easa ? _previousExpiry : null;
    final certificateClass = _class;
    final issued = _issued;
    return _RecordDialog(
      title: 'Add a medical',
      result: authority == null || certificateClass == null || issued == null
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
        _Choice<String>(
          label: 'Authority',
          value: authority,
          options: jurisdictionLabels,
          onChanged: (id) => setState(() {
            _authority = id;
            _class = null;
          }),
        ),
        if (authority != null)
          _Choice<MedicalCertificateClass>(
            key: ValueKey(authority),
            label: 'Class',
            value: certificateClass,
            options: {
              for (final c in _medicalClasses[authority]!)
                c: _medicalLabels[c]!,
            },
            onChanged: (value) => setState(() => _class = value),
          ),
        _DateField(
          label: 'Date of examination',
          value: issued,
          onChanged: (date) => setState(() => _issued = date),
        ),
        if (easa)
          _DateField(
            label: 'Previous certificate expired or expires (optional)',
            value: _previousExpiry,
            onChanged: (date) => setState(() => _previousExpiry = date),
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

/// Shared dialog frame: "Add" stays disabled until [result] is complete.
class _RecordDialog extends StatelessWidget {
  const _RecordDialog({
    required this.title,
    required this.result,
    required this.children,
  });

  final String title;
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
        child: const Text('Add'),
      ),
    ],
  );
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.title,
    required this.subtitle,
    required this.onRemove,
  });

  final String title;
  final String subtitle;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => NeuCard(
    radius: 18,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
    child: NeuRowContent(
      title: title,
      subtitle: subtitle,
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline),
        tooltip: 'Remove $title',
        onPressed: () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('Remove $title?'),
              content: const Text('Your flights are not affected.'),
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
      ),
    ),
  );
}

class _AddButton extends StatelessWidget {
  const _AddButton({
    required this.label,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      NeuButton(label: '+ $label', onPressed: enabled ? onPressed : null);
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

/// A calendar date typed in the pilot's date format or picked. Typing matters here: a
/// date of birth is decades of scrolling away in a picker.
class _DateField extends StatefulWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.error,
  });

  final String label;
  final CalendarDate? value;
  final ValueChanged<CalendarDate?> onChanged;
  final String? error;

  @override
  State<_DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<_DateField> {
  final _controller = TextEditingController();

  /// Here rather than in `initState`, which cannot read the date format.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final value = widget.value;
    if (value != null) _controller.text = context.dateFormat.format(value);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final current = widget.value;
    final picked = await showAppDatePicker(
      context: context,
      initialDate: current == null
          ? DateTime.now()
          : DateTime(current.year, current.month, current.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    if (!mounted) return;
    final date = CalendarDate(picked.year, picked.month, picked.day);
    _controller.text = context.dateFormat.format(date);
    widget.onChanged(date);
  }

  @override
  Widget build(BuildContext context) {
    final format = context.dateFormat;
    final malformed =
        _controller.text.trim().length >= 10 &&
        format.parse(_controller.text) == null;
    final error = malformed ? 'Not a valid date' : widget.error;
    return NeuTextField(
      label: widget.label,
      controller: _controller,
      hint: format.pattern,
      mono: true,
      keyboardType: TextInputType.datetime,
      inputFormatters: [DateTextFormatter(format)],
      onChanged: (text) => widget.onChanged(format.parse(text)),
      trailing: NeuFieldAction(
        icon: Icons.calendar_today,
        tooltip: 'Pick a date',
        onPressed: _pick,
      ),
      below: error == null
          ? null
          : Text(
              error,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
    );
  }
}
