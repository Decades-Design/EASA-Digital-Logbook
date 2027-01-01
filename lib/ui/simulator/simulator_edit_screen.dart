import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/simulator_repository.dart';
import '../../domain/model/aircraft.dart';
import '../../domain/model/fstd.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/primitives/easa_aircraft_class.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../aircraft/aircraft_labels.dart';
import '../aircraft/delete_unused.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_segmented_choice.dart';
import '../entry/widgets/entry_top_bar.dart';
import '../jurisdiction_display.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'session_display.dart';

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

/// One authority's part of the qualification section.
class _QualificationFields {
  _QualificationFields(FstdQualification? held)
    : answer = switch (held) {
        null => _notSure,
        FstdQualification(qualified: false) => _notQualified,
        FstdQualification(:final level) => level ?? _notSure,
      },
      approvedForLandings = held?.approvedForLandings {
    number.text = held?.identifier ?? '';
    capabilitySignature.text = held?.capabilitySignature ?? '';
  }

  static const _notSure = 'Not sure';
  static const _notQualified = 'Not qualified';

  /// A [FstdQualificationLevel], or one of the two answers above.
  Object answer;
  bool? approvedForLandings;
  final number = TextEditingController();
  final capabilitySignature = TextEditingController();

  bool get qualified => answer != _notQualified;

  FstdQualificationLevel? get level => answer is FstdQualificationLevel
      ? answer as FstdQualificationLevel
      : null;

  /// `§61.57(a)(3)` counts landings only in a simulator or training device.
  bool get canBeApprovedForLandings =>
      level != null &&
      level != FstdQualificationLevel.basicAviationTrainingDevice &&
      level != FstdQualificationLevel.advancedAviationTrainingDevice;

  FstdQualification get value => qualified
      ? FstdQualification(
          level: level,
          identifier: _text(number),
          capabilitySignature: _text(capabilitySignature),
          approvedForLandings: canBeApprovedForLandings
              ? approvedForLandings
              : null,
        )
      : const FstdQualification(qualified: false);

  void dispose() {
    number.dispose();
    capabilitySignature.dispose();
  }
}

String? _text(TextEditingController controller) {
  final text = controller.text.trim();
  return text.isEmpty ? null : text;
}

/// Adding or editing one of the pilot's simulators, under Aircraft in
/// Settings. Pops with the device once saved.
class SimulatorEditScreen extends ConsumerStatefulWidget {
  const SimulatorEditScreen({super.key, this.existing});

  final SimulatorRecord? existing;

  @override
  ConsumerState<SimulatorEditScreen> createState() =>
      _SimulatorEditScreenState();
}

class _SimulatorEditScreenState extends ConsumerState<SimulatorEditScreen> {
  final _name = TextEditingController();
  final _operator = TextEditingController();
  final _location = TextEditingController();
  final _aircraftName = TextEditingController();
  final _icaoType = TextEditingController();
  final _typeRating = TextEditingController();
  AircraftCategory _category = AircraftCategory.aeroplane;
  OperatingSurface _surface = OperatingSurface.land;

  /// Not defaulted: they decide which rating a session counts for.
  EngineType? _engineType;
  int? _engineCount;
  bool? _certificatedSingleEngine;
  bool? _needsTwoPilots;
  bool _detailsOpen = false;
  bool _saving = false;

  /// By jurisdiction. Holds those of a licence since removed too, which the
  /// form does not show but has to keep.
  final _qualifications = <String, _QualificationFields>{};

  @override
  void initState() {
    super.initState();
    final device = widget.existing?.device;
    if (device == null) return;
    final aircraft = device.represents;
    _name.text = device.name;
    _operator.text = device.operator ?? '';
    _location.text = device.location ?? '';
    _aircraftName.text = aircraft.name;
    _icaoType.text = aircraft.icaoTypeDesignator ?? '';
    _typeRating.text = aircraft.typeRatingDesignator ?? '';
    _category = aircraft.category;
    _surface = aircraft.operatingSurface;
    _engineType = aircraft.engineType;
    _engineCount = aircraft.engineCount;
    _certificatedSingleEngine = aircraft.certificatedSingleEngine;
    _needsTwoPilots = aircraft.requiresMultiCrew;
    for (final MapEntry(:key, :value) in device.qualifications.entries) {
      _qualifications[key] = _QualificationFields(value);
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _operator,
      _location,
      _aircraftName,
      _icaoType,
      _typeRating,
    ]) {
      controller.dispose();
    }
    for (final fields in _qualifications.values) {
      fields.dispose();
    }
    super.dispose();
  }

  void _set(VoidCallback change) => setState(change);

  /// What is still missing depends on the text.
  void _typed(String _) => setState(() {});

  bool get _classTurnsOnCertification => easaAsksCertificatedSingleEngine(
    category: _category,
    engineType: _engineType,
    engineCount: _engineCount,
    requiresMultiCrew: _needsTwoPilots,
    hasTypeRating: _text(_typeRating) != null,
  );

  RepresentedAircraft? get _represents {
    final (engineType, engineCount, needsTwoPilots) = (
      _engineType,
      _engineType == EngineType.none ? 0 : _engineCount,
      _needsTwoPilots,
    );
    if (engineType == null || engineCount == null || needsTwoPilots == null) {
      return null;
    }
    return RepresentedAircraft(
      category: _category,
      engineType: engineType,
      engineCount: engineCount,
      certificatedSingleEngine: _classTurnsOnCertification
          ? _certificatedSingleEngine
          : null,
      operatingSurface: _surface,
      requiresMultiCrew: needsTwoPilots,
      name: _aircraftName.text.trim(),
      icaoTypeDesignator: _text(_icaoType)?.toUpperCase(),
      typeRatingDesignator: _text(_typeRating)?.toUpperCase(),
    );
  }

  List<String> get _missing => [
    if (_name.text.trim().isEmpty) 'its name',
    if (_engineType == null ||
        (_engineCount == null && _engineType != EngineType.none))
      'the engines',
    if (_needsTwoPilots == null) 'how many pilots the aircraft needs',
  ];

  /// Call only when nothing is [_missing].
  Fstd _build() => Fstd(
    name: _name.text.trim(),
    operator: _text(_operator),
    location: _text(_location),
    represents: _represents!,
    qualifications: {
      for (final MapEntry(:key, :value) in _qualifications.entries)
        key: value.value,
    },
  );

  Future<void> _save() async {
    if (_missing.isNotEmpty || _saving) return;
    final device = _build();
    final existing = widget.existing;
    final repository = ref.read(simulatorRepositoryProvider);
    final navigator = Navigator.of(context);
    if (existing == null) {
      setState(() => _saving = true);
      await repository.create(device);
    } else if (device != existing.device) {
      // Each session keeps its own copy, so only the pilot can say whether
      // this corrects those too or the simulator changed after them.
      final earlier = [
        for (final record
            in ref.read(simulatorSessionsProvider).value ??
                const <SimulatorSessionRecord>[])
          if (record.session.device == existing.device) record.id,
      ];
      final correct = earlier.isEmpty
          ? false
          : await _askEarlierSessions(earlier.length);
      if (correct == null || !mounted) return;
      setState(() => _saving = true);
      await repository.update(
        existing.id,
        device,
        alsoInSessions: correct ? earlier : const [],
      );
      if (correct && mounted) ref.invalidate(sessionRevisionsProvider);
    }
    if (mounted) navigator.pop(device);
  }

  Future<bool?> _askEarlierSessions(int count) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        count == 1
            ? 'Change the session you logged in it too?'
            : 'Change the $count sessions you logged in it too?',
      ),
      content: const Text(
        'Change them if you are correcting a mistake. Leave them if the '
        'simulator itself has changed since. Exported sessions keep their '
        'earlier version in their history.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Leave them'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Change them'),
        ),
      ],
    ),
  );

  Future<void> _toggleArchived() async {
    final existing = widget.existing!;
    await ref
        .read(simulatorRepositoryProvider)
        .setArchived(existing.id, !existing.archived);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final existing = widget.existing!;
    final repository = ref.read(simulatorRepositoryProvider);
    final done = await deleteIfUnused(
      context,
      name: existing.device.name,
      entry: 'session',
      findUses: () => repository.findUses(existing.id),
      delete: () => repository.deleteIfUnused(existing.id),
      archive: existing.archived
          ? null
          : () => repository.setArchived(existing.id, true),
    );
    if (done && mounted) Navigator.of(context).pop();
  }

  static const _gap = SizedBox(height: 14);

  Widget _yesNo(String question, bool? value, ValueChanged<bool> onChanged) =>
      EntrySegmentedChoice<bool>(
        question: question,
        options: const [(true, 'Yes'), (false, 'No')],
        selected: value,
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    // Watched, so that saving knows of every session.
    ref.watch(simulatorSessionsProvider);
    final held = [
      for (final licence
          in ref.watch(licencesProvider).value ?? const <Licence>[])
        licence.jurisdictionId,
    ];
    final existing = widget.existing;
    final missing = _missing;
    return Scaffold(
      body: Column(
        children: [
          EntryTopBar(
            title: existing == null ? 'New simulator' : 'Edit simulator',
          ),
          Expanded(
            // Not a lazy list: scrolling a field away would drop its focus.
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 4, bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (existing != null && existing.archived)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: NeuNote(
                        'Archived. New entries do not offer it, and sessions '
                        'logged in it are unchanged.',
                      ),
                    ),
                  EntrySection(
                    label: 'Simulator',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _fields(held),
                    ),
                  ),
                  for (final id in held) _qualificationSection(id),
                  if (existing != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: NeuButton(
                        label: existing.archived
                            ? 'Restore from archive'
                            : 'Archive this simulator',
                        onPressed: _toggleArchived,
                      ),
                    ),
                    DeleteRecordButton(
                      label: 'Delete this simulator',
                      onPressed: _delete,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (missing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: EntryHint('Still needed: ${missing.join(', ')}.'),
              ),
            PinnedActions(
              children: [
                NeuButton(
                  label: 'Save simulator',
                  style: NeuButtonStyle.accent,
                  busy: _saving,
                  onPressed: missing.isEmpty && !_saving ? _save : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _fields(List<String> held) => [
    NeuTextField(
      label: 'Name',
      controller: _name,
      hint: 'ALSIM AL250',
      autocorrect: false,
      onChanged: _typed,
    ),
    _gap,
    // §61.51(b)(1)(iii) wants the place, and only the pilot knows it.
    NeuTextField(
      label: 'Location (optional)',
      controller: _location,
      textCapitalization: TextCapitalization.words,
      onChanged: _typed,
    ),
    _gap,
    NeuTextField(
      label: 'Aircraft it represents (blank if generic)',
      controller: _aircraftName,
      hint: 'Airbus A320',
      autocorrect: false,
      onChanged: _typed,
    ),
    _gap,
    EntryGrid(
      children: [
        NeuTextField(
          label: 'Type rating (optional)',
          controller: _typeRating,
          hint: 'A320',
          mono: true,
          autocorrect: false,
          onChanged: _typed,
          textCapitalization: TextCapitalization.characters,
        ),
        NeuMenuField<EngineType>(
          label: 'Engine type',
          value: _engineType,
          options: {for (final e in EngineType.values) e: engineTypeLabel(e)},
          onChanged: (v) => _set(() => _engineType = v),
        ),
        if (_engineType != EngineType.none)
          NeuMenuField<int>(
            label: 'Engines',
            value: _engineCount,
            options: {
              for (var n = 1; n <= max(8, _engineCount ?? 0); n++) n: '$n',
            },
            onChanged: (v) => _set(() => _engineCount = v),
          ),
      ],
    ),
    _gap,
    _yesNo(
      'Does that aircraft need two pilots?',
      _needsTwoPilots,
      (v) => _set(() => _needsTwoPilots = v),
    ),
    _gap,
    if (held.contains(_easa) && _classTurnsOnCertification) ...[
      _yesNo(
        certificatedSingleEngineQuestion,
        _certificatedSingleEngine,
        (v) => _set(() => _certificatedSingleEngine = v),
      ),
      const SizedBox(height: 10),
      const EntryHint(certificatedSingleEngineHint),
      _gap,
    ],
    if (!_detailsOpen) ...[
      EntryHint(
        'Recorded as: ${aircraftCategoryLabel(_category)}, '
        '${operatingSurfaceLabel(_surface)}.',
      ),
      const SizedBox(height: 10),
      NeuButton(
        label: 'Change that, or add the operator',
        onPressed: () => setState(() => _detailsOpen = true),
      ),
    ] else
      EntryGrid(
        children: [
          NeuMenuField<AircraftCategory>(
            label: 'Category',
            value: _category,
            options: {
              for (final c in AircraftCategory.values)
                c: aircraftCategoryLabel(c),
            },
            onChanged: (v) => _set(() => _category = v!),
          ),
          NeuMenuField<OperatingSurface>(
            label: 'Operating surface',
            value: _surface,
            options: {
              for (final s in OperatingSurface.values)
                s: operatingSurfaceLabel(s),
            },
            onChanged: (v) => _set(() => _surface = v!),
          ),
          NeuTextField(
            label: 'Operator (optional)',
            controller: _operator,
            textCapitalization: TextCapitalization.words,
            onChanged: _typed,
          ),
          NeuTextField(
            label: 'ICAO type (optional)',
            controller: _icaoType,
            hint: 'A320',
            mono: true,
            autocorrect: false,
            onChanged: _typed,
            textCapitalization: TextCapitalization.characters,
          ),
        ],
      ),
  ];

  Widget _qualificationSection(String id) {
    final fields = _qualifications.putIfAbsent(
      id,
      () => _QualificationFields(null),
    );
    final authority = jurisdictionShortLabels[id] ?? id;
    final levels =
        fstdLevelsByJurisdiction[id] ??
        {for (final l in FstdQualificationLevel.values) l: fstdLevelLabel(l)};
    return EntrySection(
      label: '$authority qualification',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EntryGrid(
            children: [
              NeuMenuField<Object>(
                label: 'Level',
                value: fields.answer,
                options: {
                  _QualificationFields._notSure: _QualificationFields._notSure,
                  ...levels,
                  _QualificationFields._notQualified:
                      _QualificationFields._notQualified,
                },
                onChanged: (v) => _set(() => fields.answer = v!),
              ),
              if (fields.qualified)
                NeuTextField(
                  label: 'Number on certificate',
                  controller: fields.number,
                  mono: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => _set(() {}),
                ),
            ],
          ),
          // Newer certificates carry a signature and no level (CS-FSTD).
          if (id == _easa && fields.qualified && fields.level == null) ...[
            _gap,
            NeuTextField(
              label: 'Capability signature, if it has no level',
              controller: fields.capabilitySignature,
              mono: true,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => _set(() {}),
            ),
          ],
          if (id == _faa && fields.canBeApprovedForLandings) ...[
            _gap,
            _yesNo(
              'Has the FAA approved it for take-offs and landings?',
              fields.approvedForLandings,
              (v) => _set(() => fields.approvedForLandings = v),
            ),
          ],
          if (fields.answer == _QualificationFields._notSure) ...[
            const SizedBox(height: 10),
            EntryHint(
              'Its sessions cannot count for $authority currency until the '
              'level is known.',
            ),
          ],
        ],
      ),
    );
  }
}
