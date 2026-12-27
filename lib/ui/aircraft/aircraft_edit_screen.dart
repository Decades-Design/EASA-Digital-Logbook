import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../domain/model/aircraft.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_top_bar.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import 'aircraft_qualification_display.dart';
import '../entry/widgets/counter_stepper.dart';
import '../entry/widgets/entry_toggle_row.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';

/// #61: add or edit one aircraft record. [existing] null means add;
/// non-null pre-fills every field and offers Archive/Unarchive — there is
/// no draft/committed split here (`Aircraft` is a current reference record,
/// not a historical one, per its own class dartdoc), so unlike the flight
/// entry form there is exactly one save action.
class AircraftEditScreen extends ConsumerStatefulWidget {
  const AircraftEditScreen({super.key, this.existing});

  final AircraftRecord? existing;

  @override
  ConsumerState<AircraftEditScreen> createState() => _AircraftEditScreenState();
}

class _AircraftEditScreenState extends ConsumerState<AircraftEditScreen> {
  late final TextEditingController _registrationController;
  late final TextEditingController _manufacturerController;
  late final TextEditingController _modelController;
  late final TextEditingController _icaoTypeController;
  late final TextEditingController _typeRatingController;

  late AircraftCategory _category;
  late EngineType _engineType;
  late int _engineCount;
  late OperatingSurface _operatingSurface;
  late bool _requiresMultiCrew;
  late Map<String, Set<AircraftQualification>> _requiredQualifications;
  late bool _archived;

  String? _error;

  @override
  void initState() {
    super.initState();
    final aircraft = widget.existing?.aircraft;
    _registrationController = TextEditingController(
      text: aircraft?.registration ?? '',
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
    _operatingSurface = aircraft?.operatingSurface ?? OperatingSurface.land;
    _requiresMultiCrew = aircraft?.requiresMultiCrew ?? false;
    _requiredQualifications = {
      for (final entry
          in (aircraft?.requiredQualifications ?? const {}).entries)
        entry.key: Set.of(entry.value),
    };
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
      setState(
        () => _error =
            '$registration is already registered to another '
            'aircraft in this logbook.',
      );
      return;
    }

    if (existingId != null) {
      final qualificationsChanged = !_mapEquals(
        _requiredQualifications,
        widget.existing!.aircraft.requiredQualifications,
      );
      if (qualificationsChanged) {
        final confirmed = await _confirmQualificationChange();
        if (confirmed != true) return;
      }
    }

    final aircraft = Aircraft(
      registration: registration,
      manufacturer: _manufacturerController.text.trim(),
      model: _modelController.text.trim(),
      icaoTypeDesignator: _icaoTypeController.text.trim().isEmpty
          ? null
          : _icaoTypeController.text.trim(),
      category: _category,
      engineType: _engineType,
      engineCount: _engineCount,
      operatingSurface: _operatingSurface,
      requiresMultiCrew: _requiresMultiCrew,
      typeRatingDesignator: _typeRatingController.text.trim().isEmpty
          ? null
          : _typeRatingController.text.trim(),
      requiredQualifications: _requiredQualifications,
      archived: _archived,
    );

    await repository.upsert(aircraft, id: existingId);
    if (mounted) Navigator.of(context).pop();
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
          'shown (#105).',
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

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existing != null;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            EntryTopBar(
              title: isEditing ? 'Edit aircraft' : 'New aircraft',
              onSaveDraft: _save,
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
                                  c: _categoryLabel(c),
                              },
                              onChanged: (v) => setState(() => _category = v!),
                            ),
                            NeuMenuField<OperatingSurface>(
                              label: 'Operating surface',
                              value: _operatingSurface,
                              options: {
                                for (final s in OperatingSurface.values)
                                  s: _surfaceLabel(s),
                              },
                              onChanged: (v) =>
                                  setState(() => _operatingSurface = v!),
                            ),
                            NeuMenuField<EngineType>(
                              label: 'Engine type',
                              value: _engineType,
                              options: {
                                for (final e in EngineType.values)
                                  e: _engineTypeLabel(e),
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
                          value: _requiresMultiCrew,
                          onChanged: (v) =>
                              setState(() => _requiresMultiCrew = v),
                        ),
                      ],
                    ),
                  ),
                  for (final jurisdictionId
                      in qualificationsByJurisdiction.keys)
                    _QualificationSection(
                      jurisdictionId: jurisdictionId,
                      configured: _requiredQualifications.containsKey(
                        jurisdictionId,
                      ),
                      held: _requiredQualifications[jurisdictionId] ?? const {},
                      onToggleConfigured: (configured) => setState(() {
                        if (configured) {
                          _requiredQualifications[jurisdictionId] = {};
                        } else {
                          _requiredQualifications.remove(jurisdictionId);
                        }
                      }),
                      onToggleQualification: (qualification, held) =>
                          setState(() {
                            final set =
                                _requiredQualifications[jurisdictionId] ?? {};
                            if (held) {
                              set.add(qualification);
                            } else {
                              set.remove(qualification);
                            }
                            _requiredQualifications[jurisdictionId] = set;
                          }),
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

  bool _mapEquals(
    Map<String, Set<AircraftQualification>> a,
    Map<String, Set<AircraftQualification>> b,
  ) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!setEquals(a[key]!, b[key]!)) return false;
    }
    return true;
  }

  bool setEquals(Set<AircraftQualification> a, Set<AircraftQualification> b) {
    return a.length == b.length && a.containsAll(b);
  }
}

String _categoryLabel(AircraftCategory category) => switch (category) {
  AircraftCategory.aeroplane => 'Aeroplane',
  AircraftCategory.helicopter => 'Helicopter',
  AircraftCategory.poweredLift => 'Powered lift',
  AircraftCategory.glider => 'Glider',
  AircraftCategory.touringMotorGlider => 'Touring motor glider',
  AircraftCategory.airship => 'Airship',
  AircraftCategory.balloon => 'Balloon',
  AircraftCategory.poweredParachute => 'Powered parachute',
};

String _engineTypeLabel(EngineType type) => switch (type) {
  EngineType.none => 'None',
  EngineType.piston => 'Piston',
  EngineType.turboprop => 'Turboprop',
  EngineType.turbojet => 'Turbojet',
  EngineType.turbofan => 'Turbofan',
  EngineType.electric => 'Electric',
};

String _surfaceLabel(OperatingSurface surface) => switch (surface) {
  OperatingSurface.land => 'Land',
  OperatingSurface.sea => 'Sea',
  OperatingSurface.amphibian => 'Amphibian',
};

class _QualificationSection extends StatelessWidget {
  const _QualificationSection({
    required this.jurisdictionId,
    required this.configured,
    required this.held,
    required this.onToggleConfigured,
    required this.onToggleQualification,
  });

  final String jurisdictionId;
  final bool configured;
  final Set<AircraftQualification> held;
  final ValueChanged<bool> onToggleConfigured;
  final void Function(AircraftQualification qualification, bool held)
  onToggleQualification;

  @override
  Widget build(BuildContext context) {
    final label =
        qualificationJurisdictionLabels[jurisdictionId] ?? jurisdictionId;
    return EntrySection(
      label: '$label qualifications',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EntryToggleRow(
            label: 'Configured for $label',
            value: configured,
            onChanged: onToggleConfigured,
          ),
          if (!configured)
            EntryHint(
              'Not set up yet — distinct from "set up, nothing required". A '
              'qualification gap is never checked against $label until this '
              'is turned on.',
            )
          else
            for (final qualification
                in qualificationsByJurisdiction[jurisdictionId]!) ...[
              Divider(height: 13, color: context.surfaces.hairline),
              EntryToggleRow(
                label: qualificationInfo[qualification]!.label,
                subtitle: qualificationInfo[qualification]!.explanation,
                value: held.contains(qualification),
                onChanged: (v) => onToggleQualification(qualification, v),
              ),
            ],
        ],
      ),
    );
  }
}
