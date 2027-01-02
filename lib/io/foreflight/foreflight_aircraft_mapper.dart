import '../../domain/model/aircraft.dart';
import '../../domain/model/fstd.dart';
import '../icao_type_designator.dart';

/// One aircraft-table row mapped to this app's own [Aircraft] model, plus
/// any notes about assumptions the mapping had to make.
class ForeFlightAircraftMapping {
  const ForeFlightAircraftMapping({
    required this.aircraft,
    this.reviewNotes = const [],
  });

  final Aircraft aircraft;
  final List<String> reviewNotes;
}

const _easaJurisdictionId = 'eu.easa.part-fcl';
const _faaJurisdictionId = 'us.faa.part61';

/// Maps ForeFlight's `EngineType` column. Blank or unrecognised values fall
/// back to [EngineType.none] with a review note — never guessed as piston,
/// the common case, since a wrong engine type feeds directly into the EASA
/// class-rating suffix.
const Map<String, EngineType> _engineTypes = {
  'Piston': EngineType.piston,
  'Turboprop': EngineType.turboprop,
  'Turbojet': EngineType.turbojet,
  'Turbofan': EngineType.turbofan,
  'Electric': EngineType.electric,
};

/// Maps a ForeFlight `aircraftClass (FAA)` value (e.g.
/// `airplane_single_engine_land`) to this app's [AircraftCategory] and
/// [OperatingSurface] — the one column that carries both facts in a single
/// underscore-joined string.
class _ParsedAircraftClass {
  const _ParsedAircraftClass({
    required this.category,
    required this.operatingSurface,
    required this.isMultiEngine,
  });

  final AircraftCategory category;
  final OperatingSurface operatingSurface;
  final bool isMultiEngine;
}

_ParsedAircraftClass? _parseAircraftClass(String value) {
  final category = switch (value) {
    _ when value.startsWith('airplane_') => AircraftCategory.aeroplane,
    _ when value.startsWith('helicopter') => AircraftCategory.helicopter,
    _ when value.startsWith('glider') => AircraftCategory.glider,
    _ when value.startsWith('powered_lift') => AircraftCategory.poweredLift,
    _ when value.startsWith('lighter_than_air_airship') =>
      AircraftCategory.airship,
    _ when value.startsWith('lighter_than_air_balloon') =>
      AircraftCategory.balloon,
    _ => null,
  };
  if (category == null) return null;

  final operatingSurface = value.contains('amphibian')
      ? OperatingSurface.amphibian
      : value.contains('_sea')
      ? OperatingSurface.sea
      : OperatingSurface.land;

  return _ParsedAircraftClass(
    category: category,
    operatingSurface: operatingSurface,
    isMultiEngine: value.contains('multi_engine'),
  );
}

/// Whether ForeFlight's `GearType` column names a tailwheel arrangement —
/// `fixed_tailwheel` is the only value observed to; anything else (fixed or
/// retractable tricycle, floats) is not.
bool _isTailwheel(String gearType) => gearType.contains('tailwheel');

bool _isRetractable(String gearType) => gearType.startsWith('retractable');

/// Maps one aircraft-table [row] to a real [Aircraft], or returns `null`
/// when it has no canonical equivalent to map to at all:
///
/// - A simulator ([isForeFlightSimulator]), which is never an aircraft: see
///   [mapForeFlightSimulator].
/// - No `Make`/`Model` at all — ForeFlight's own aircraft table routinely
///   carries placeholder rows (a bare tail number with every other field
///   blank) for entries the pilot never filled in; there is nothing here
///   to construct a valid [Aircraft] from.
///
/// A flight that names such an aircraft is imported as one that still needs it.
ForeFlightAircraftMapping? mapForeFlightAircraft(Map<String, String> row) {
  if ((row['AircraftID'] ?? '').isEmpty || isForeFlightSimulator(row)) {
    return null;
  }
  if ((row['Make'] ?? '').isEmpty && (row['Model'] ?? '').isEmpty) return null;
  return _mapAircraft(row);
}

/// ForeFlight's `equipType (FAA)` values other than `aircraft`.
const _simulatorTypes = {'ffs', 'ftd', 'aatd', 'batd'};

bool isForeFlightSimulator(Map<String, String> row) =>
    _simulatorTypes.contains((row['equipType (FAA)'] ?? '').toLowerCase());

/// Maps a simulator's aircraft-table [row], which describes the aircraft it
/// represents. Leaves every qualification out: `equipType (FAA)` says what
/// kind of device the pilot picked, not the level an authority gave it.
({Fstd device, List<String> reviewNotes}) mapForeFlightSimulator(
  Map<String, String> row,
) {
  final ForeFlightAircraftMapping(:aircraft, :reviewNotes) = _mapAircraft(row);
  return (
    device: Fstd(
      name: aircraft.registration,
      represents: RepresentedAircraft(
        category: aircraft.category,
        engineType: aircraft.engineType,
        engineCount: aircraft.engineCount,
        operatingSurface: aircraft.operatingSurface,
        requiresMultiCrew: aircraft.requiresMultiCrew,
        name: '${aircraft.manufacturer} ${aircraft.model}'.trim(),
        icaoTypeDesignator: aircraft.icaoTypeDesignator,
      ),
    ),
    reviewNotes: reviewNotes,
  );
}

ForeFlightAircraftMapping _mapAircraft(Map<String, String> row) {
  final notes = <String>[];

  final parsedClass = _parseAircraftClass(row['aircraftClass (FAA)'] ?? '');
  final category = parsedClass?.category ?? AircraftCategory.aeroplane;
  if (parsedClass == null) {
    notes.add(
      'ForeFlight does not say what class of aircraft it is, so it is '
      'recorded as a single-engine land aeroplane.',
    );
  }
  final operatingSurface =
      parsedClass?.operatingSurface ?? OperatingSurface.land;

  final engineTypeRaw = row['EngineType'] ?? '';
  final engineType = _engineTypes[engineTypeRaw];
  if (engineType == null) {
    notes.add(
      engineTypeRaw.isEmpty
          ? 'ForeFlight does not say what engine it has, so it is recorded '
                'with none.'
          : 'Engine type "$engineTypeRaw" in ForeFlight was not recognised, so '
                'it is recorded with none.',
    );
  }

  final engineCount = parsedClass?.isMultiEngine == true ? 2 : 1;

  final gearType = row['GearType'] ?? '';
  final requiredQualifications = <String, Set<AircraftQualification>>{};

  final faaQualifications = <AircraftQualification>{
    if (row['complexAircraft (FAA)'] == 'TRUE')
      AircraftQualification.faaComplex,
    if (row['highPerformance (FAA)'] == 'TRUE')
      AircraftQualification.faaHighPerformance,
    if (_isTailwheel(gearType)) AircraftQualification.faaTailwheel,
  };
  if (faaQualifications.isNotEmpty) {
    requiredQualifications[_faaJurisdictionId] = faaQualifications;
  }

  final easaQualifications = <AircraftQualification>{
    if (_isTailwheel(gearType)) AircraftQualification.easaTailwheel,
    if (_isRetractable(gearType))
      AircraftQualification.easaRetractableUndercarriage,
  };
  if (easaQualifications.isNotEmpty) {
    requiredQualifications[_easaJurisdictionId] = easaQualifications;
  }

  for (final column in ['taa (FAA)', 'pressurized (FAA)']) {
    if (row[column] == 'TRUE') {
      notes.add(
        'ForeFlight marks it as '
        '${column == 'taa (FAA)' ? 'technically advanced' : 'pressurised'}, '
        'which is not recorded. Add the training it needs under Aircraft.',
      );
    }
  }

  final typeCode = row['TypeCode'] ?? '';
  if (typeCode.isNotEmpty && !looksLikeIcaoTypeDesignator(typeCode)) {
    notes.add(
      'The type "$typeCode" does not look like a real ICAO type designator. '
      'It is kept as it is.',
    );
  }

  return ForeFlightAircraftMapping(
    aircraft: Aircraft(
      registration: row['AircraftID'] ?? '',
      manufacturer: row['Make'] ?? '',
      model: row['Model'] ?? '',
      icaoTypeDesignator: typeCode.isEmpty ? null : typeCode,
      category: category,
      engineType: engineType ?? EngineType.none,
      engineCount: engineCount,
      operatingSurface: operatingSurface,
      requiresMultiCrew: false,
      requiredQualifications: requiredQualifications,
    ),
    reviewNotes: notes,
  );
}
