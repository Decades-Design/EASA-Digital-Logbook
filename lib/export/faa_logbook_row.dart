import '../domain/experience/aircraft_grouping.dart';
import '../domain/model/aircraft.dart';
import '../domain/model/calendar_date.dart';
import '../domain/model/countersignature.dart';
import '../domain/model/flight.dart';
import '../domain/model/flight_logbook_date.dart';
import '../domain/model/fstd.dart';
import '../domain/model/instructor_presence.dart';
import '../domain/model/pilot_capacity.dart';
import '../domain/model/simulator_session.dart';
import '../domain/primitives/faa_aircraft_class.dart';
import '../domain/projection/projection.dart';
import 'faa_logbook_sheet.dart' show faaDate;
import 'row_text.dart';

const _jurisdictionId = 'us.faa.part61';

/// Every column of the FAA logbook that adds up.
enum FaaFigure {
  flightTime,
  singleEngineLand('airplaneSingleEngineLand'),
  multiEngineLand('airplaneMultiEngineLand'),
  singleEngineSea('airplaneSingleEngineSea'),
  multiEngineSea('airplaneMultiEngineSea'),
  helicopter('helicopter'),
  otherAircraft('otherAircraft'),
  landingsDay._(null, isCount: true),
  landingsNight._(null, isCount: true),
  night('nightFlightTime'),
  actualInstrument('actualInstrument'),
  simulatedInstrument('simulatedInstrument'),
  approaches._(null, isCount: true),

  /// `§61.1(b)` "Cross-country time" (i), with no minimum distance: what may be
  /// logged. What counts towards a certificate depends on the certificate.
  crossCountry('crossCountry'),
  solo,
  pic('loggedPic'),
  sic('sic'),
  dualReceived('dualReceived'),
  instructor('instructor'),

  /// Never part of any other column.
  simulator;

  const FaaFigure([this.quantity]) : isCount = false;
  const FaaFigure._(this.quantity, {required this.isCount});

  /// What starting totals call it under the FAA, or null where they hold one
  /// figure for every authority.
  final String? quantity;

  /// A number of something, and otherwise minutes.
  final bool isCount;

  static const classes = [
    singleEngineLand,
    multiEngineLand,
    singleEngineSea,
    multiEngineSea,
    helicopter,
    otherAircraft,
  ];
}

/// One row's figures, or the sum of several. Whole minutes and whole counts, so
/// that totals always reconcile.
class FaaFigures {
  const FaaFigures(this._values);

  final Map<FaaFigure, int> _values;

  int operator [](FaaFigure figure) => _values[figure] ?? 0;

  FaaFigures operator +(FaaFigures other) => FaaFigures({
    for (final figure in FaaFigure.values) figure: this[figure] + other[figure],
  });
}

/// One printed row: a flight, or a simulator session.
class FaaLogbookRow {
  const FaaLogbookRow({
    required this.date,
    required this.makeAndModel,
    required this.identification,
    this.from = '',
    this.via = '',
    this.to = '',
    required this.figures,
    required this.remarks,
  });

  final String date;
  final String makeAndModel;
  final String identification;
  final String from;

  /// Where else it landed, without which its cross-country time could not be
  /// checked.
  final String via;
  final String to;
  final FaaFigures figures;
  final String remarks;
}

const _eventLabels = {
  AlternativeComplianceEvent.faaFlightReview: 'Flight review (§61.56)',
  AlternativeComplianceEvent.faaInstrumentProficiencyCheck:
      'Instrument proficiency check (§61.57(d))',
  AlternativeComplianceEvent.faaPracticalTest:
      'Practical test or proficiency check (§61.56(d))',
  AlternativeComplianceEvent.faaProficiencyProgramPhase:
      'WINGS phase completed (§61.56(e))',
  AlternativeComplianceEvent.faaPicProficiencyCheck:
      'PIC proficiency check (§61.58)',
  AlternativeComplianceEvent.faaSecondInCommandTraining:
      'Second-in-command training (§61.55)',
};

/// Maps one [flight] to its printed row. Every time comes from
/// [faaProjection], and only what may be logged: see [creditedTime].
///
/// Where a figure is missing because a fact is, the remarks say so. A blank
/// night column would otherwise read as a flight by day.
FaaLogbookRow faaFlightRow(
  Flight flight,
  Aircraft aircraft,
  Projection faaProjection, {
  List<int> corrections = const [],
}) {
  final result = faaProjection.project(flight, aircraft);
  int minutes(String name) => creditedTime(result, name).inMinutes;
  final flightTime = minutes('flightTime');
  final loggable =
      (flight.airworthinessBasis ?? aircraft.airworthinessBasis) !=
      AirworthinessBasis.notQualifying;
  final faaClass = groupOf(faaClasses, flight, aircraft);
  final (landings, capacity, route) = (
    flight.landings,
    flight.capacity,
    flight.route,
  );
  final training = result['dualReceived'];
  final tailwheel =
      aircraft.requiredQualifications[_jurisdictionId]?.contains(
        AircraftQualification.faaTailwheel,
      ) ??
      false;
  final fullStops = landings.dayFullStop + landings.nightFullStop;
  final instructorName = capacity.instructor?.name;

  return FaaLogbookRow(
    date: faaDate(flight.logbookDate),
    makeAndModel: [
      aircraft.manufacturer,
      aircraft.model,
      if (_otherCategory(aircraft) case final category?) '($category)',
    ].where((text) => text.isNotEmpty).join(' '),
    identification: aircraft.registration,
    from: route.firstOrNull ?? '',
    via: route.length > 2 ? route.sublist(1, route.length - 1).join(' ') : '',
    to: route.length > 1 ? route.last : '',
    figures: FaaFigures({
      FaaFigure.flightTime: flightTime,
      if (faaClass != null) _figureOf(faaClass): flightTime,
      FaaFigure.landingsDay: landings.dayFullStop + landings.dayTouchAndGo,
      FaaFigure.landingsNight:
          landings.nightFullStop + landings.nightTouchAndGo,
      FaaFigure.night: minutes('nightFlightTime'),
      FaaFigure.actualInstrument: minutes('actualInstrument'),
      FaaFigure.simulatedInstrument: minutes('simulatedInstrument'),
      FaaFigure.approaches: _approachCount(flight.approaches),
      FaaFigure.crossCountry: minutes('crossCountry'),
      FaaFigure.solo: minutes('solo'),
      FaaFigure.pic: minutes('loggedPic'),
      FaaFigure.sic: minutes('sic'),
      FaaFigure.dualReceived: minutes('dualReceived'),
      if (capacity.actingAsInstructor) FaaFigure.instructor: flightTime,
    }),
    remarks: _remarks(
      [
        if (!loggable) 'Not loggable: aircraft does not meet §61.51(j)',
        ...eventRemarks(
          _eventLabels,
          events: flight.alternativeComplianceEvents,
          result: flight.assessmentResult,
          rating: flight.assessedRating,
        ),
        // §61.51(b)(1)(v), (g)(3)(ii).
        if (capacity.otherPilotRole == OtherPilotRole.safetyPilot)
          'Safety pilot: ${flight.otherPilotName ?? 'name not recorded'}',
        ..._instrumentWork(
          flight.approaches,
          holds: flight.holdingProceduresCount,
          tracking: flight.trackingPerformed,
        ),
        // §61.57(b)(1): not the night of the columns, which is twilight's.
        ?_nightCurrency(
          flight.nightCurrencyTakeoffs,
          flight.nightCurrencyLandings,
        ),
        // §61.57(a)(1)(ii).
        if (tailwheel && flight.landingTypesRecorded && fullStops > 0)
          'Full-stop landings: $fullStops',
        if (training != null && !training.creditable) ...[
          'Training received, ${training.value.toHoursMinutes()}, not counted '
              "without the instructor's signature and certificate number "
              '(§61.51(h)(2))',
          if (instructorName != null) 'Instructor: $instructorName',
        ],
        if (loggable && !(result['nightFlightTime']?.creditable ?? true))
          'Night time not known',
        if (loggable && faaClass == null) 'Land or sea class not recorded',
      ],
      remarks: flight.remarks,
      // Unsigned training has said so above.
      countersignature:
          training?.creditable == false &&
              capacity.countersignature?.status ==
                  CountersignatureStatus.pending
          ? null
          : capacity.countersignature,
      instructorExpiry: capacity.instructor?.credentialExpiry,
      corrections: corrections,
    ),
  );
}

/// Maps a simulator session to its printed row. `§61.51(b)` wants the device's
/// type and identification, and where the lesson was; what was done goes in the
/// remarks, so that it is never added to the same thing done in an aircraft.
FaaLogbookRow faaSessionRow(
  SimulatorSession session, {
  List<int> corrections = const [],
}) {
  final Fstd(:name, :represents, :qualifications, :operator, :location) =
      session.device;
  final held = qualifications[_jurisdictionId];
  final (takeoffs, landings) = (session.takeoffs, session.landings);
  final supervisor = session.supervisor;
  final trained =
      session.role == SessionRole.pilot &&
      supervisor?.capacity == InstructorCapacity.flightInstructor;
  final place = [
    operator,
    location,
  ].nonNulls.where((text) => text.isNotEmpty).join(', ');

  return FaaLogbookRow(
    date: faaDate(session.date),
    makeAndModel: [
      represents.name.isNotEmpty
          ? represents.name
          : represents.icaoTypeDesignator ?? '',
      name,
      if (_deviceLevels[held?.level] case final level?) '($level)',
    ].where((text) => text.isNotEmpty).join(' '),
    identification:
        held?.identifier ??
        qualifications.values.map((q) => q.identifier).nonNulls.firstOrNull ??
        '',
    figures: FaaFigures({FaaFigure.simulator: session.totalTime.inMinutes}),
    remarks: _remarks(
      [
        'Simulator session',
        if (place.isNotEmpty) 'Location: $place',
        if (held?.qualified == false)
          'Device not qualified by the FAA'
        else if (held?.level == null)
          "Device's FAA level not recorded",
        switch (session.role) {
          SessionRole.pilot => null,
          SessionRole.instructor => 'As instructor',
          SessionRole.examiner => 'As examiner',
        },
        // §61.51(b)(2)(v), (g)(4).
        if (trained)
          [
            'Training received',
            if (supervisor?.name case final name?) 'from $name',
          ].join(' '),
        ...eventRemarks(
          _eventLabels,
          events: session.alternativeComplianceEvents,
          result: session.assessmentResult,
          rating: session.assessedRating,
        ),
        // §61.51(b)(3)(iii).
        if (session.instrumentTime case final time? when time.inMinutes > 0)
          'Simulated instrument: ${time.toHoursMinutes()}',
        ..._instrumentWork(
          session.approaches,
          holds: session.holdingProceduresCount,
          tracking: session.trackingPerformed,
        ),
        ?_circuits('Takeoffs', takeoffs),
        ?_circuits('Landings', landings),
        ?_nightCurrency(
          session.nightCurrencyTakeoffs,
          session.nightCurrencyLandings,
        ),
      ].nonNulls,
      remarks: session.remarks,
      countersignature: session.countersignature,
      instructorExpiry: supervisor?.credentialExpiry,
      corrections: corrections,
    ),
  );
}

FaaFigure _figureOf(String faaClass) => switch (faaClass) {
  'ASEL' => FaaFigure.singleEngineLand,
  'AMEL' => FaaFigure.multiEngineLand,
  'ASES' => FaaFigure.singleEngineSea,
  'AMES' => FaaFigure.multiEngineSea,
  'Helicopter' => FaaFigure.helicopter,
  _ => FaaFigure.otherAircraft,
};

/// The category of an aircraft whose time shares the OTHER column.
String? _otherCategory(Aircraft aircraft) {
  final classes = faaClasses(aircraft);
  return _figureOf(classes.first) == FaaFigure.otherAircraft
      ? classes.single.toLowerCase()
      : null;
}

int _approachCount(List<Approach> approaches) =>
    approaches.fold(0, (sum, approach) => sum + approach.count);

const _approachTypes = {
  ApproachType.ils: 'ILS',
  ApproachType.rnav: 'RNAV',
  ApproachType.gps: 'GPS',
  ApproachType.vor: 'VOR',
  ApproachType.loc: 'LOC',
  ApproachType.ndb: 'NDB',
  ApproachType.backCourse: 'LOC BC',
  ApproachType.lda: 'LDA',
  ApproachType.sdf: 'SDF',
  ApproachType.tacan: 'TACAN',
  ApproachType.par: 'PAR',
  ApproachType.asr: 'ASR',
  ApproachType.mls: 'MLS',
};

/// `§61.51(g)(3)(i)`, the location and type of each approach, and the rest of
/// what `§61.57(c)(1)` counts.
List<String> _instrumentWork(
  List<Approach> approaches, {
  required int holds,
  required bool tracking,
}) => [
  if (approaches.isNotEmpty)
    'Approaches: ${[
      for (final approach in approaches) [if (approach.count > 1) '${approach.count}x', _approachTypes[approach.type]!, if (approach.runway.isNotEmpty) approach.runway, approach.aerodromeIcao, if (approach.flownOnInstruments == false) '(visual)'].join(' '),
    ].join(', ')}',
  if (holds > 0) 'Holds: $holds',
  if (tracking) 'Intercepted and tracked courses',
];

String? _nightCurrency(int? takeoffs, int? landings) =>
    (takeoffs ?? 0) + (landings ?? 0) == 0
    ? null
    : 'Night currency: takeoffs ${takeoffs ?? 0}, full-stop landings '
          '${landings ?? 0} (1 h after sunset to 1 h before sunrise)';

String? _circuits(String label, CircuitCounts counts) {
  final day = counts.dayFullStop + counts.dayTouchAndGo;
  final night = counts.nightFullStop + counts.nightTouchAndGo;
  return day + night == 0
      ? null
      : '$label: ${[if (day > 0) '$day day', if (night > 0) '$night night'].join(', ')}';
}

const _deviceLevels = {
  FstdQualificationLevel.fullFlightSimulatorLevelA: 'FFS level A',
  FstdQualificationLevel.fullFlightSimulatorLevelB: 'FFS level B',
  FstdQualificationLevel.fullFlightSimulatorLevelC: 'FFS level C',
  FstdQualificationLevel.fullFlightSimulatorLevelD: 'FFS level D',
  FstdQualificationLevel.flightTrainingDeviceLevel1: 'FTD level 1',
  FstdQualificationLevel.flightTrainingDeviceLevel2: 'FTD level 2',
  FstdQualificationLevel.flightTrainingDeviceLevel3: 'FTD level 3',
  FstdQualificationLevel.flightTrainingDeviceLevel4: 'FTD level 4',
  FstdQualificationLevel.flightTrainingDeviceLevel5: 'FTD level 5',
  FstdQualificationLevel.flightTrainingDeviceLevel6: 'FTD level 6',
  FstdQualificationLevel.flightTrainingDeviceLevel7: 'FTD level 7',
  FstdQualificationLevel.basicAviationTrainingDevice: 'BATD',
  FstdQualificationLevel.advancedAviationTrainingDevice: 'AATD',
};

/// The remarks cell: [facts], the pilot's own [remarks], who signed, then where
/// the [corrections] are.
/// `§61.51(h)(2)(ii)` wants when the instructor's certificate or recent
/// experience ends as well.
String _remarks(
  Iterable<String> facts, {
  required String remarks,
  required Countersignature? countersignature,
  required CalendarDate? instructorExpiry,
  required List<int> corrections,
}) {
  final expiry =
      countersignature?.signatoryCredentialExpiry ?? instructorExpiry;
  return [
    [...facts, if (remarks.isNotEmpty) remarks].join('. '),
    ?countersignatureLine(
      countersignature,
      credentialExpiry: expiry == null ? null : 'valid to ${faaDate(expiry)}',
    ),
    ?correctionsLine(corrections),
  ].where((text) => text.isNotEmpty).join('\n');
}
