import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/fstd.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';

/// One mapped row: a complete [flight], or an [incomplete] one when the row
/// lacks a fact every flight must have.
class GarminFlightMapping {
  const GarminFlightMapping.mapped({
    required Flight this.flight,
    this.reviewNotes = const [],
  }) : incomplete = null;

  const GarminFlightMapping.incomplete(IncompleteFlight this.incomplete)
    : flight = null,
      reviewNotes = const [];

  final Flight? flight;
  final IncompleteFlight? incomplete;
  final List<String> reviewNotes;
}

FlightDuration _duration(Map<String, String> row, String column) {
  final raw = row[column] ?? '';
  if (raw.isEmpty) return FlightDuration.zero;
  try {
    return FlightDuration.parseDecimalHours(raw);
  } on FormatException {
    return FlightDuration.zero;
  }
}

int _count(Map<String, String> row, String column) =>
    int.tryParse(row[column] ?? '') ?? 0;

/// Splits Garmin's single `Route` column (e.g. `LIQB-LIRZ-LIPY-LIQB`) into
/// [Flight.route]. Unlike ForeFlight, Garmin's `Route` already includes the
/// departure and destination — `Departure`/`Destination` are redundant
/// duplicates of its first and last element, not a separate fact.
List<String> _route(Map<String, String> row) =>
    (row['Route'] ?? '').split('-').where((s) => s.isNotEmpty).toList();

CalendarDate? _date(Map<String, String> row, [String column = 'Date']) {
  final start = UtcInstant.tryParse('${row[column] ?? ''}T00:00:00Z');
  return start == null ? null : CalendarDate.fromUtcInstant(start);
}

typedef _Times = ({
  UtcInstant? offBlocks,
  UtcInstant? takeoff,
  UtcInstant? landing,
  UtcInstant? onBlocks,
  List<String> notes,
});

/// Reads `Time Out`/`Time Off`/`Time On`/`Time In`, keeping only times that
/// can be trusted. One that can't is left null with a note quoting it.
///
/// Garmin Pilot lets a flight be logged with only take-off and landing times,
/// or only a decimal `Total Duration` — and real exports show the time
/// columns are sometimes stamped with a much later timestamp than `Date`
/// instead of being left blank (an edit-session artifact, e.g. a row dated
/// `2022-06-25` with `Time Out` reading `2023-10-29T11:00:00Z`).
///
/// So `Time Out` must fall on `Date` (UTC); the others on `Date` or the day
/// after, for a flight crossing midnight Zulu; and all of them in order.
/// Block times are never inferred from take-off and landing: how long the
/// taxi took is a raw fact only the pilot has.
_Times _times(Map<String, String> row, CalendarDate? date) {
  final notes = <String>[];

  UtcInstant? read(String column, {required int days}) {
    final raw = row[column] ?? '';
    if (raw.isEmpty) return null;
    final parsed = UtcInstant.tryParse(raw);
    final daysAfter = parsed == null || date == null
        ? null
        : CalendarDate.fromUtcInstant(parsed).differenceInDays(date);
    if (daysAfter == null || daysAfter < 0 || daysAfter >= days) {
      notes.add(
        '$column in Garmin is "$raw", which does not fit the flight\'s date, '
        'so it was not used.',
      );
      return null;
    }
    return parsed;
  }

  var offBlocks = read('Time Out', days: 1);
  var onBlocks = read('Time In', days: 2);
  var takeoff = read('Time Off', days: 2);
  var landing = read('Time On', days: 2);

  void rejectPair(String first, String second) => notes.add(
    '$second (${row[second]}) is not after $first (${row[first]}) in Garmin, '
    'so neither was used.',
  );
  if (offBlocks != null && onBlocks != null && onBlocks <= offBlocks) {
    rejectPair('Time Out', 'Time In');
    offBlocks = null;
    onBlocks = null;
  }
  if (takeoff != null && landing != null && landing <= takeoff) {
    rejectPair('Time Off', 'Time On');
    takeoff = null;
    landing = null;
  }

  // Air time is the optional pair, so it gives way to block times.
  bool outsideBlocks(UtcInstant time) =>
      (offBlocks != null && time < offBlocks) ||
      (onBlocks != null && time > onBlocks);
  if (takeoff != null && outsideBlocks(takeoff)) {
    notes.add('Time Off (${row['Time Off']}) is outside the block times.');
    takeoff = null;
  }
  if (landing != null && outsideBlocks(landing)) {
    notes.add('Time On (${row['Time On']}) is outside the block times.');
    landing = null;
  }

  return (
    offBlocks: offBlocks,
    takeoff: takeoff,
    landing: landing,
    onBlocks: onBlocks,
    notes: notes,
  );
}

/// Parses Garmin's `Approaches` cell, formatted as one or more
/// `'AERODROME' 'TYPE' 'RUNWAY' (COUNT)` groups, e.g. `'LIPO' 'ILS' '32'
/// (1)`. Returns every group matched; the caller adds a review note when
/// the cell is non-blank but nothing matched, rather than dropping it
/// silently.
final _approachPattern = RegExp(r"'(\w+)'\s*'([\w]+)'\s*'(\w+)'\s*\((\d+)\)");

({List<Approach> approaches, String? unparsed}) _parseApproaches(String cell) {
  if (cell.trim().isEmpty) return (approaches: const [], unparsed: null);

  final matches = _approachPattern.allMatches(cell).toList();
  if (matches.isEmpty) return (approaches: const [], unparsed: cell);

  final approaches = <Approach>[];
  for (final match in matches) {
    final aerodrome = match.group(1)!;
    final description = match.group(2)!.toUpperCase();
    final runway = match.group(3)!;
    final count = int.tryParse(match.group(4)!) ?? 1;

    final type = switch (description) {
      _ when description.contains('ILS') => ApproachType.ils,
      _ when description.contains('RNAV') => ApproachType.rnav,
      _ when description.contains('RNP') => ApproachType.rnav,
      _ when description.contains('GNSS') => ApproachType.rnav,
      _ when description.contains('GPS') => ApproachType.gps,
      _ when description.contains('VOR') => ApproachType.vor,
      _ when description.contains('NDB') => ApproachType.ndb,
      _ when description.contains('TACAN') => ApproachType.tacan,
      _ when description.contains('SDF') => ApproachType.sdf,
      _ when description.contains('LDA') => ApproachType.lda,
      _ when description.contains('MLS') => ApproachType.mls,
      _ when description.contains('ASR') => ApproachType.asr,
      _ when description.contains('PAR') => ApproachType.par,
      _ when description.contains('LOC') => ApproachType.loc,
      _ => null,
    };
    if (type == null) continue;

    approaches.add(
      Approach(
        type: type,
        aerodromeIcao: aerodrome,
        runway: runway,
        count: count,
      ),
    );
  }

  return (approaches: approaches, unparsed: approaches.isEmpty ? cell : null);
}

/// This pilot's [PilotCapacity] reverse-projected from Garmin's own
/// derived duration columns — the same "inherently lossy" problem
/// `foreflight_flight_mapper.dart` documents for ForeFlight, with a
/// different set of gaps: Garmin has no PICUS-hours column at all (so an
/// EASA PICUS claim can never be reconstructed from this export), but does
/// have `Evaluator Duration`, which ForeFlight's schema lacks. Every
/// branch that made a judgement call appends to [notes] rather than
/// staying silent about it. Null when no such column is populated at all.
PilotCapacity? _classifyCapacity({
  required Map<String, String> row,
  required Aircraft? aircraft,
  required List<String> notes,
}) {
  final pic = _duration(row, 'PIC Duration');
  final sic = _duration(row, 'SIC Duration');
  final solo = _duration(row, 'Solo Duration');
  final dualReceived = _duration(row, 'Dual Received Duration');
  final dualGiven = _duration(row, 'Dual Given Duration');
  final evaluator = _duration(row, 'Evaluator Duration');
  final instructorName = row['Instructor Name'] ?? '';

  // multiPilotOperation is a fact about the aircraft's type certificate
  // (AMC1 FCL.050 column 5), not about how many pilots happened to be
  // required on this one flight — PilotCapacity.multiPilotOperation's own
  // dartdoc calls out exactly this distinction. Garmin's own "Multi-Pilot"
  // column conflates the two (it is also set for a single-pilot aircraft
  // flown with a required safety pilot), so it is deliberately not read
  // here; the aircraft record is the more precise source.
  final multiPilotOperation = aircraft?.requiresMultiCrew ?? false;
  if ((row['Multi-Pilot'] ?? '').toLowerCase() == 'true' &&
      !multiPilotOperation) {
    notes.add(
      "Garmin's own Multi-Pilot flag was set on this row, but the aircraft "
      "record isn't marked as requiring multiple crew — multiPilotOperation "
      'left false. Garmin also sets this flag for a single-pilot aircraft '
      'flown with a required second pilot for other reasons (e.g. a '
      "safety pilot), which AMC1 FCL.050's multi-pilot time column does "
      'not count; verify.',
    );
  }

  if (dualReceived.inMinutes > 0) {
    notes.add(
      'Logged as dual received from Garmin (instructor: '
      '${instructorName.isEmpty ? "not named" : instructorName}) — EASA '
      "SPIC vs. dual, and countersignature state, aren't recoverable from "
      'Garmin\'s export and default to "not SPIC, no countersignature". '
      'Verify against the original record.',
    );
    return PilotCapacity(
      commandAuthority: false,
      soleManipulator: true,
      soleOccupant: false,
      multiPilotOperation: multiPilotOperation,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
      instructor: InstructorPresence(
        capacity: InstructorCapacity.flightInstructor,
        influencedFlight: true,
        name: instructorName.isEmpty ? null : instructorName,
      ),
    );
  }

  if (dualGiven.inMinutes > 0) {
    notes.add(
      'Logged as dual given from Garmin — this pilot is recorded as the '
      "instructor. Whether the student was sole manipulator isn't "
      "recoverable from Garmin's export; verify.",
    );
    return PilotCapacity(
      commandAuthority: true,
      soleManipulator: false,
      soleOccupant: false,
      multiPilotOperation: multiPilotOperation,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: true,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
    );
  }

  if (evaluator.inMinutes > 0) {
    notes.add(
      'Logged as evaluator time from Garmin — read as this pilot being '
      "examined (a checkride), not acting as the examiner; Garmin's export "
      "doesn't distinguish the two directions. Correct actingAsExaminer "
      'manually if this pilot was the examiner instead.',
    );
    return PilotCapacity(
      commandAuthority: pic.inMinutes > 0,
      soleManipulator: true,
      soleOccupant: false,
      multiPilotOperation: multiPilotOperation,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
      instructor: InstructorPresence(
        capacity: InstructorCapacity.flightExaminer,
        influencedFlight: false,
        name: instructorName.isEmpty ? null : instructorName,
      ),
    );
  }

  if (sic.inMinutes > 0) {
    notes.add(
      'Logged as SIC from Garmin — recorded as required crew, not holding '
      'command authority. Garmin uses this same figure for a §91.109 '
      "safety-pilot arrangement, which it doesn't distinguish from genuine "
      'multi-crew SIC; verify, and set otherPilotRole to safetyPilot '
      'manually if that applies.',
    );
    return PilotCapacity(
      commandAuthority: false,
      soleManipulator: false,
      soleOccupant: false,
      multiPilotOperation: multiPilotOperation,
      additionalCrewRequiredByRule: true,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
      otherPilotRole: OtherPilotRole.requiredCrew,
    );
  }

  if (pic.inMinutes > 0) {
    return PilotCapacity(
      commandAuthority: true,
      soleManipulator: true,
      soleOccupant: solo.inMinutes > 0,
      multiPilotOperation: multiPilotOperation,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
    );
  }

  return null;
}

/// Maps one flight-log [row] to a [Flight] against the [aircraft] already
/// resolved from the aircraft-types export, or to an [IncompleteFlight] when
/// the row lacks an aircraft, date, route or block times. [aircraft] is null
/// when the row's `Aircraft Type` can't be described from that export.
GarminFlightMapping mapGarminFlight({
  required Map<String, String> row,
  required Aircraft? aircraft,
}) {
  final registration = row['Aircraft ID'] ?? '';
  final date = _date(row);
  final times = _times(row, date);
  final route = _route(row);

  final notes = <String>[];
  final classified = _classifyCapacity(
    row: row,
    aircraft: aircraft,
    notes: notes,
  );
  final capacity =
      classified ??
      PilotCapacity(
        commandAuthority: false,
        soleManipulator: false,
        soleOccupant: false,
        multiPilotOperation: aircraft?.requiresMultiCrew ?? false,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
      );
  final picName = (row['PIC Name'] ?? '').trim();
  final otherPilotName = capacity.otherPilotRole != null && picName.isNotEmpty
      ? picName
      : null;

  final dayTakeoffs = _count(row, 'Day Takeoffs');
  final nightTakeoffs = _count(row, 'Night Takeoffs');
  final dayLandings = _count(row, 'Day Landings');
  final nightLandings = _count(row, 'Night Landings');
  final expectedLandings = route.length - 1;
  // Garmin logs one landings total per day/night with no full-stop vs.
  // touch-and-go split at all (unlike ForeFlight, which at least gives an
  // AllLandings figure to compare against). More landings than the route
  // has legs usually means extra circuits at one aerodrome; the whole
  // total sits in the full-stop counts below, since there is nothing to
  // subtract it from, and landingTypesRecorded says it was never split.
  if (route.length > 1 && dayLandings + nightLandings > expectedLandings) {
    notes.add(
      'Garmin logs one landings total per day/night with no full-stop '
      'vs. touch-and-go split — more landings ($dayLandings day, '
      '$nightLandings night) were recorded than the route has legs '
      '($expectedLandings), which usually means extra circuits at one '
      'aerodrome. Set how many were full-stop if FAA night or tailwheel '
      'currency matters.',
    );
  }

  // Not the same test: Garmin's is about distance, FCL.010's about following
  // a pre-planned route. The pilot decided that a flight they logged as
  // cross-country was planned as one. Without that time the file says nothing.
  final crossCountry = _duration(row, 'Cross Country Duration');

  final approachParse = _parseApproaches(row['Approaches'] ?? '');
  if (approachParse.unparsed != null) {
    notes.add(
      'Approaches ("${approachParse.unparsed}") could not be parsed — '
      'dropped.',
    );
  }

  final actualInstrumentTime = _duration(row, 'Actual Instrument Duration');
  if (actualInstrumentTime.inMinutes > 0) {
    notes.add(
      'ifrFlightPlanFiled defaulted to false — Garmin has no field for '
      'this, unlike actual/simulated instrument time; set manually if an '
      'IFR flight plan was filed.',
    );
  }

  final simulatorDuration = _duration(row, 'Simulator Duration');
  if (simulatorDuration.inMinutes > 0) {
    notes.add(
      'Garmin also has simulator time on this entry. It was not imported, '
      'because a simulator session is logged apart from flights.',
    );
  }

  final remarks = (row['Remarks'] ?? '').trim();
  final takeoffs = CircuitCounts(
    dayFullStop: dayTakeoffs,
    nightFullStop: nightTakeoffs,
  );
  final landings = CircuitCounts(
    dayFullStop: dayLandings,
    nightFullStop: nightLandings,
  );
  final simulatedInstrumentTime = _duration(
    row,
    'Simulated Instrument Duration',
  );
  final holdingProceduresCount = _count(row, 'Holding Patterns');
  final trackingPerformed =
      (row['Track Nav Aid'] ?? '').toLowerCase() == 'true';

  final entry = IncompleteFlight(
    aircraftRegistration: registration,
    route: route,
    date: date,
    offBlocks: times.offBlocks,
    onBlocks: times.onBlocks,
    takeoff: times.takeoff,
    landing: times.landing,
    prePlannedNavigation: crossCountry.inMinutes > 0 ? true : null,
    capacity: classified,
    otherPilotName: otherPilotName,
    takeoffs: takeoffs,
    landings: landings,
    actualInstrumentTime: actualInstrumentTime,
    simulatedInstrumentTime: simulatedInstrumentTime,
    approaches: approachParse.approaches,
    holdingProceduresCount: holdingProceduresCount,
    trackingPerformed: trackingPerformed,
    remarks: remarks,
  );
  final flight = registration.isEmpty || aircraft == null
      ? null
      : entry.copyWith(capacity: capacity).toFlight();

  if (flight == null) {
    final type = row['Aircraft Type'] ?? '';
    final totalDuration = row['Total Duration'] ?? '';
    final nightDuration = _duration(row, 'Night Duration');
    return GarminFlightMapping.incomplete(
      entry.copyWith(
        // Kept with the entry, unlike a complete row's: it may be weeks
        // before the pilot fills in the rest, with no file at hand.
        notes: [
          if (totalDuration.isNotEmpty)
            // Read back by [IncompleteFlight.sourceTotal].
            'Total duration in Garmin: $totalDuration h.',
          if (nightDuration.inMinutes > 0)
            'Night duration in Garmin: ${row['Night Duration']} h.',
          if (aircraft == null && type.isNotEmpty)
            'Aircraft type in Garmin: $type.',
          if (date == null && (row['Date'] ?? '').isNotEmpty)
            'Date in Garmin: ${row['Date']}.',
          ...times.notes,
          ...notes,
        ],
      ),
    );
  }

  if (classified == null) {
    notes.add(
      "None of Garmin's PIC/SIC/dual/evaluator duration columns were "
      "populated for this row — pilot capacity couldn't be determined and "
      'defaults to every flag unset. Verify.',
    );
  }

  return GarminFlightMapping.mapped(flight: flight, reviewNotes: notes);
}

/// Maps one flight-log [row] flown in the simulator [device], or returns null
/// when it has no date or no length of time.
///
/// What Garmin never says stays null: who was on the controls, whether it was
/// an approved course, and whether the instructor signed.
({SimulatorSession session, List<String> reviewNotes})? mapGarminSession({
  required Map<String, String> row,
  required Fstd device,
}) {
  final date = _date(row);
  final times = _times(row, date);
  var total = _duration(row, 'Simulator Duration');
  if (total.inMinutes == 0) total = _duration(row, 'Total Duration');
  if (total.inMinutes == 0) {
    if ((times.offBlocks, times.onBlocks) case (final start?, final end?)) {
      total = FlightDuration(end.minutesSince(start));
    }
  }
  if (date == null || total.inMinutes <= 0) return null;

  final notes = <String>[];
  final role = _duration(row, 'Dual Given Duration').inMinutes > 0
      ? SessionRole.instructor
      : SessionRole.pilot;
  // The rest is what the pilot did in the device, which a session given to
  // someone else does not record.
  final flying = role == SessionRole.pilot;

  FlightDuration? instrumentTime = FlightDuration(
    _duration(row, 'Simulated Instrument Duration').inMinutes +
        _duration(row, 'Actual Instrument Duration').inMinutes,
  );
  if (instrumentTime.inMinutes > total.inMinutes) {
    notes.add(
      'The instrument time in Garmin is longer than the session, so it was '
      'not used.',
    );
    instrumentTime = null;
  } else if (instrumentTime.inMinutes == 0) {
    instrumentTime = null;
  }

  final approaches = _parseApproaches(row['Approaches'] ?? '');
  final landings = CircuitCounts(
    dayFullStop: _count(row, 'Day Landings'),
    nightFullStop: _count(row, 'Night Landings'),
  );
  if (flying) {
    if (approaches.unparsed != null) {
      notes.add(
        'Approaches ("${approaches.unparsed}") could not be parsed — dropped.',
      );
    }
    if (landings != const CircuitCounts()) {
      notes.add(
        'Garmin does not say which landings were touch-and-go, so all are '
        'recorded as full stop. Verify.',
      );
    }
  }

  // As for a flight, evaluator time is read as this pilot being examined.
  final examined = _duration(row, 'Evaluator Duration').inMinutes > 0;
  final instructorName = (row['Instructor Name'] ?? '').trim();
  final instructorNumber = (row['Instructor Certificate ID'] ?? '').trim();
  final supervised =
      flying &&
      (examined ||
          instructorName.isNotEmpty ||
          _duration(row, 'Dual Received Duration').inMinutes > 0);
  if (flying && examined) {
    notes.add(
      'Garmin has evaluator time on this session, read as you being '
      'examined. Verify.',
    );
  }

  return (
    session: SimulatorSession(
      date: date,
      device: device,
      totalTime: total,
      instrumentTime: flying ? instrumentTime : null,
      role: role,
      // Unlike for a flight, this asks how the session was flown, not what
      // the aircraft's type certificate requires, so Garmin's flag answers it.
      multiPilotOperation: (row['Multi-Pilot'] ?? '').toLowerCase() == 'true',
      takeoffs: flying
          ? CircuitCounts(
              dayFullStop: _count(row, 'Day Takeoffs'),
              nightFullStop: _count(row, 'Night Takeoffs'),
            )
          : const CircuitCounts(),
      landings: flying ? landings : const CircuitCounts(),
      approaches: flying ? approaches.approaches : const [],
      holdingProceduresCount: flying ? _count(row, 'Holding Patterns') : 0,
      trackingPerformed:
          flying && (row['Track Nav Aid'] ?? '').toLowerCase() == 'true',
      supervisor: supervised
          ? SessionSupervisor(
              capacity: examined
                  ? InstructorCapacity.flightExaminer
                  : InstructorCapacity.flightInstructor,
              name: instructorName.isEmpty ? null : instructorName,
              credentialNumber: instructorNumber.isEmpty
                  ? null
                  : instructorNumber,
              credentialExpiry: _date(row, 'Instructor Certificate Expiration'),
            )
          : null,
      remarks: (row['Remarks'] ?? '').trim(),
    ),
    reviewNotes: notes,
  );
}
