import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../domain/model/aircraft.dart';
import '../../domain/model/flight.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/primitives/easa_aircraft_class.dart';
import '../entry/entry_form_types.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_segmented_choice.dart';
import '../entry/widgets/entry_top_bar.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import 'aircraft_labels.dart';
import 'aircraft_qualification_display.dart';
import 'delete_unused.dart';
import '../entry/widgets/counter_stepper.dart';
import '../entry/widgets/entry_toggle_row.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import '../widgets/save_once.dart';

/// #61: add or edit one aircraft record. [existing] null means add;
/// non-null pre-fills every field and offers Archive/Unarchive and Delete — there is
/// no draft/committed split here (`Aircraft` is a current reference record,
/// not a historical one, per its own class dartdoc), so unlike the flight
/// entry form there is exactly one save action. Closes with the saved aircraft.
class AircraftEditScreen extends ConsumerStatefulWidget {
  const AircraftEditScreen({super.key, this.existing, this.registration = ''});

  final AircraftRecord? existing;

  /// What the pilot already typed for the aircraft being added.
  final String registration;

  @override
  ConsumerState<AircraftEditScreen> createState() => _AircraftEditScreenState();
}

class _AircraftEditScreenState extends ConsumerState<AircraftEditScreen>
    with SaveOnce {
  late final TextEditingController _registrationController;
  late final TextEditingController _manufacturerController;
  late final TextEditingController _modelController;
  late final TextEditingController _icaoTypeController;
  late final TextEditingController _typeRatingController;

  late AircraftCategory _category;
  late EngineType _engineType;
  late int _engineCount;
  bool? _certificatedSingleEngine;
  late OperatingSurface _operatingSurface;
  late bool _requiresMultiCrew;
  late bool _usuallyTwoPilots;
  late Map<String, Set<AircraftQualification>> _requiredQualifications;
  AirworthinessBasis? _airworthinessBasis;
  late bool _archived;

  String? _error;

  @override
  void initState() {
    super.initState();
    final aircraft = widget.existing?.aircraft;
    _registrationController = TextEditingController(
      text: aircraft?.registration ?? widget.registration.trim(),
    );
    _manufacturerController = TextEditingController(
      text: aircraft?.manufacturer ?? '',
    );
    _modelController = TextEditingController(text: aircraft?.model ?? '');
    _icaoTypeController = TextEditingController(
      text: aircraft?.icaoTypeDesignator ?? '',
    );
    _typeRatingController = TextEditingController(
      text: aircraft?.typeRatingDesignator ?? '',
    );
    _category = aircraft?.category ?? AircraftCategory.aeroplane;
    _engineType = aircraft?.engineType ?? EngineType.piston;
    _engineCount = aircraft?.engineCount ?? 1;
    _certificatedSingleEngine = aircraft?.certificatedSingleEngine;
    _operatingSurface = aircraft?.operatingSurface ?? OperatingSurface.land;
    _requiresMultiCrew = aircraft?.requiresMultiCrew ?? false;
    _usuallyTwoPilots = aircraft?.usuallyTwoPilots ?? false;
    _requiredQualifications = {
      for (final entry
          in (aircraft?.requiredQualifications ?? const {}).entries)
        entry.key: Set.of(entry.value),
    };
    _airworthinessBasis = aircraft?.airworthinessBasis;
    _archived = aircraft?.archived ?? false;
  }

  @override
  void dispose() {
    _registrationController.dispose();
    _manufacturerController.dispose();
    _modelController.dispose();
    _icaoTypeController.dispose();
    _typeRatingController.dispose();
    super.dispose();
  }

  bool get _classTurnsOnCertification => easaAsksCertificatedSingleEngine(
    category: _category,
    engineType: _engineType,
    engineCount: _engineCount,
    requiresMultiCrew: _requiresMultiCrew,
    hasTypeRating: _typeRatingController.text.trim().isNotEmpty,
  );

  Future<void> _save() async {
    final registration = _registrationController.text.trim().toUpperCase();
    if (registration.isEmpty) {
      setState(() => _error = 'Registration is required.');
      return;
    }
    if (_manufacturerController.text.trim().isEmpty ||
        _modelController.text.trim().isEmpty) {
      setState(() => _error = 'Manufacturer and model are required.');
      return;
    }

    final repository = ref.read(aircraftRepositoryProvider);
    final existingId = widget.existing?.id;
    final duplicateId = await repository.findIdByRegistration(registration);
    if (duplicateId != null && duplicateId != existingId) {
      // It may be written another way there.
      final stored = await repository.find(duplicateId);
      if (!mounted) return;
      setState(
        () => _error =
            '${stored?.registration ?? registration} is already registered to '
            'another aircraft in this logbook.',
      );
      return;
    }

    final requirements = {..._requiredQualifications};
    final unconfirmed = [
      for (final id in _heldAuthorities(ref.read(licencesProvider).value))
        if (!requirements.containsKey(id)) id,
    ];
    if (unconfirmed.isNotEmpty) {
      final nothingRequired = await _askNothingRequired(unconfirmed);
      if (nothingRequired == null) return;
      if (nothingRequired) {
        for (final id in unconfirmed) {
          requirements[id] = {};
        }
      }
    }

    if (existingId != null &&
        !_sameRequirements(
          requirements,
          widget.existing!.aircraft.requiredQualifications,
        )) {
      final confirmed = await _confirmQualificationChange();
      if (confirmed != true) return;
    }

    if (existingId != null &&
        _ruledOut(_airworthinessBasis) !=
            _ruledOut(widget.existing!.aircraft.airworthinessBasis)) {
      final confirmed = await _confirmAirworthinessChange();
      if (confirmed != true) return;
    }

    final aircraft = Aircraft(
      registration: registration,
      manufacturer: _manufacturerController.text.trim(),
      model: _modelController.text.trim(),
      icaoTypeDesignator: _icaoTypeController.text.trim().isEmpty
          ? null
          : _icaoTypeController.text.trim().toUpperCase(),
      category: _category,
      engineType: _engineType,
      engineCount: _engineCount,
      certificatedSingleEngine: _classTurnsOnCertification
          ? _certificatedSingleEngine
          : null,
      operatingSurface: _operatingSurface,
      requiresMultiCrew: _requiresMultiCrew,
      usuallyTwoPilots: !_requiresMultiCrew && _usuallyTwoPilots,
      typeRatingDesignator: _typeRatingController.text.trim().isEmpty
          ? null
          // As the licence stores the rating, or the two never match: a
          // keyboard with keys does not capitalise by itself.
          : _typeRatingController.text.trim().toUpperCase(),
      requiredQualifications: requirements,
      airworthinessBasis: _airworthinessBasis,
      archived: _archived,
    );

    await repository.upsert(aircraft, id: existingId);
    if (mounted) Navigator.of(context).pop(aircraft);
  }

  /// The authorities whose requirements are asked for: those the pilot holds a
  /// licence from. What is stored for any other is kept, only not shown.
  static List<String> _heldAuthorities(List<Licence>? licences) => [
    for (final licence in licences ?? const <Licence>[])
      if (qualificationsByJurisdiction.containsKey(licence.jurisdictionId))
        licence.jurisdictionId,
  ];

  void _toggle(
    String jurisdictionId,
    AircraftQualification qualification,
    bool required,
  ) {
    final set = _requiredQualifications.putIfAbsent(jurisdictionId, () => {});
    required ? set.add(qualification) : set.remove(qualification);
    // One switched on and off again by mistake has confirmed nothing.
    final stored = widget.existing?.aircraft.requiredQualifications;
    if (set.isEmpty && !(stored?.containsKey(jurisdictionId) ?? false)) {
      _requiredQualifications.remove(jurisdictionId);
    }
  }

  /// All switches off can mean "requires nothing" or "nobody has looked", and
  /// `Aircraft.requiredQualifications` keeps the two apart, so the pilot says
  /// which. Null when the question is dismissed, which saves nothing.
  Future<bool?> _askNothingRequired(List<String> jurisdictionIds) {
    final licences = jurisdictionIds
        .map((id) => qualificationJurisdictionLabels[id] ?? id)
        .join(' or ');
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nothing required?'),
        content: Text(
          'No qualifications are turned on for $licences. If you are not '
          'sure, the aircraft is saved as not confirmed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not sure'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Nothing required'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmQualificationChange() {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update required qualifications?'),
        content: const Text(
          'This aircraft carries no history of its own, so the change '
          'applies retroactively: past flights on this registration will be '
          're-checked against the new list next time a qualification gap is '
          'shown.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  /// `§61.51(j)`: the one answer that changes what is logged.
  static bool _ruledOut(AirworthinessBasis? basis) =>
      basis == AirworthinessBasis.notQualifying;

  Future<bool?> _confirmAirworthinessChange() {
    final ruledOut = _ruledOut(_airworthinessBasis);
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          ruledOut
              ? 'Take this aircraft out of your FAA times?'
              : 'Count this aircraft in your FAA times?',
        ),
        content: Text(
          ruledOut
              ? 'Past flights in it will no longer count towards your FAA '
                    'times either. Times for other licences stay as they are.'
              : 'Past flights in it will count towards your FAA times too, '
                    'except any with their own answer saved. Times for other '
                    'licences stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleArchived() async {
    final id = widget.existing?.id;
    if (id == null) return;
    await ref.read(aircraftRepositoryProvider).setArchived(id, !_archived);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final existing = widget.existing!;
    final repository = ref.read(aircraftRepositoryProvider);
    final done = await deleteIfUnused(
      context,
      name: existing.aircraft.registration,
      entry: 'flight',
      findUses: () => repository.findUses(existing.id),
      delete: () => repository.deleteIfUnused(existing.id),
      archive: _archived
          ? null
          : () => repository.setArchived(existing.id, true),
    );
    if (done && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existing != null;
    final licences = ref.watch(licencesProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            EntryTopBar(
              title: isEditing ? 'Edit aircraft' : 'New aircraft',
              onSaveDraft: () => saveOnce(_save),
              saveLabel: 'Save',
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: NeuNote(_error!),
                    ),
                  if (isEditing && _archived)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: NeuNote(
                        'Archived — hidden from the entry-form picker. '
                        'Past flights against $_registrationText still '
                        'resolve it.',
                      ),
                    ),
                  EntrySection(
                    label: 'Identity',
                    child: EntryGrid(
                      children: [
                        NeuTextField(
                          label: 'Registration',
                          controller: _registrationController,
                          hint: 'G-ABCD',
                          mono: true,
                          autocorrect: false,
                          textCapitalization: TextCapitalization.characters,
                        ),
                        NeuTextField(
                          label: 'ICAO type (optional)',
                          controller: _icaoTypeController,
                          hint: 'C152',
                          mono: true,
                          autocorrect: false,
                          textCapitalization: TextCapitalization.characters,
                        ),
                        NeuTextField(
                          label: 'Manufacturer',
                          controller: _manufacturerController,
                          hint: 'Cessna',
                          textCapitalization: TextCapitalization.words,
                        ),
                        NeuTextField(
                          label: 'Model',
                          controller: _modelController,
                          hint: '152',
                        ),
                        NeuTextField(
                          label: 'Type rating (optional)',
                          controller: _typeRatingController,
                          hint: 'A320',
                          mono: true,
                          autocorrect: false,
                          // Decides whether the certification is asked.
                          onChanged: (_) => setState(() {}),
                          textCapitalization: TextCapitalization.characters,
                        ),
                      ],
                    ),
                  ),
                  EntrySection(
                    label: 'Logging facts',
                    child: Column(
                      children: [
                        EntryGrid(
                          children: [
                            NeuMenuField<AircraftCategory>(
                              label: 'Category',
                              value: _category,
                              options: {
                                for (final c in AircraftCategory.values)
                                  c: aircraftCategoryLabel(c),
                              },
                              onChanged: (v) => setState(() => _category = v!),
                            ),
                            NeuMenuField<OperatingSurface>(
                              label: 'Operating surface',
                              value: _operatingSurface,
                              options: {
                                for (final s in OperatingSurface.values)
                                  s: operatingSurfaceLabel(s),
                              },
                              onChanged: (v) =>
                                  setState(() => _operatingSurface = v!),
                            ),
                            NeuMenuField<EngineType>(
                              label: 'Engine type',
                              value: _engineType,
                              options: {
                                for (final e in EngineType.values)
                                  e: engineTypeLabel(e),
                              },
                              onChanged: (v) =>
                                  setState(() => _engineType = v!),
                            ),
                            CounterStepper(
                              title: 'Engines',
                              label: 'engine count',
                              value: _engineCount,
                              minimum: 1,
                              onChanged: (v) =>
                                  setState(() => _engineCount = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        EntryToggleRow(
                          label: 'Multi-pilot certification',
                          subtitle: 'The aircraft needs two pilots',
                          value: _requiresMultiCrew,
                          onChanged: (v) =>
                              setState(() => _requiresMultiCrew = v),
                        ),
                        if (!_requiresMultiCrew)
                          EntryToggleRow(
                            label: 'Normally flown with two pilots',
                            subtitle:
                                'The operator or the rules ask for a second '
                                'one. Fills in that answer on a new flight',
                            value: _usuallyTwoPilots,
                            onChanged: (v) =>
                                setState(() => _usuallyTwoPilots = v),
                          ),
                        if (_heldAuthorities(licences.value).contains(_easa) &&
                            _classTurnsOnCertification) ...[
                          const SizedBox(height: 10),
                          EntrySegmentedChoice<bool>(
                            question: certificatedSingleEngineQuestion,
                            options: const [(true, 'Yes'), (false, 'No')],
                            selected: _certificatedSingleEngine,
                            onChanged: (v) =>
                                setState(() => _certificatedSingleEngine = v),
                          ),
                          const SizedBox(height: 10),
                          const EntryHint(certificatedSingleEngineHint),
                        ],
                      ],
                    ),
                  ),
                  if (licences.value case final held? when held.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(18, 14, 18, 0),
                      child: EntryHint(
                        'Add your licence in Settings to record what you need '
                        'to hold to fly this aircraft.',
                      ),
                    ),
                  for (final jurisdictionId in _heldAuthorities(licences.value))
                    _QualificationSection(
                      jurisdictionId: jurisdictionId,
                      confirmed: _requiredQualifications.containsKey(
                        jurisdictionId,
                      ),
                      required:
                          _requiredQualifications[jurisdictionId] ?? const {},
                      onToggle: (qualification, required) => setState(
                        () => _toggle(jurisdictionId, qualification, required),
                      ),
                    ),
                  if (_heldAuthorities(licences.value).contains(_faa))
                    EntrySection(
                      label: 'Logging time (FAA)',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          NeuMenuField<AirworthinessBasis?>(
                            label: 'Airworthiness certificate (optional)',
                            value: _airworthinessBasis,
                            options: const {
                              null: 'Not recorded',
                              ...airworthinessLabels,
                            },
                            onChanged: (v) =>
                                setState(() => _airworthinessBasis = v),
                          ),
                          const SizedBox(height: 8),
                          const EntryHint(
                            'Only matters for an aircraft with no ordinary '
                            'certificate, such as some microlights: the FAA '
                            'does not let you log time in it.',
                          ),
                        ],
                      ),
                    ),
                  if (isEditing) ...[
                    const SizedBox(height: 22),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: NeuButton(
                        label: _archived ? 'Unarchive' : 'Archive',
                        onPressed: _toggleArchived,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DeleteRecordButton(
                      label: 'Delete this aircraft',
                      onPressed: _delete,
                    ),
                  ],
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _registrationText => _registrationController.text.trim();

  /// Whether past flights would be checked against the same list. Confirming
  /// that nothing is required changes no check.
  bool _sameRequirements(
    Map<String, Set<AircraftQualification>> a,
    Map<String, Set<AircraftQualification>> b,
  ) => {
    ...a.keys,
    ...b.keys,
  }.every((id) => setEquals(a[id] ?? const {}, b[id] ?? const {}));

  bool setEquals(Set<AircraftQualification> a, Set<AircraftQualification> b) {
    return a.length == b.length && a.containsAll(b);
  }
}

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

class _QualificationSection extends StatelessWidget {
  const _QualificationSection({
    required this.jurisdictionId,
    required this.confirmed,
    required this.required,
    required this.onToggle,
  });

  final String jurisdictionId;

  /// False until the pilot has said what this authority requires, if anything.
  final bool confirmed;
  final Set<AircraftQualification> required;
  final void Function(AircraftQualification qualification, bool required)
  onToggle;

  @override
  Widget build(BuildContext context) {
    final label =
        qualificationJurisdictionLabels[jurisdictionId] ?? jurisdictionId;
    return EntrySection(
      label: '$label qualifications',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!confirmed)
            const EntryHint(
              'Not confirmed yet. Turn on what this aircraft requires. If it '
              'requires none of these, confirm that when you save.',
            ),
          for (final (index, qualification)
              in qualificationsByJurisdiction[jurisdictionId]!.indexed) ...[
            if (index > 0 || !confirmed)
              Divider(height: 13, color: context.surfaces.hairline),
            EntryToggleRow(
              label: qualificationInfo[qualification]!.label,
              subtitle: qualificationInfo[qualification]!.explanation,
              value: required.contains(qualification),
              onChanged: (v) => onToggle(qualification, v),
            ),
          ],
        ],
      ),
    );
  }
}
