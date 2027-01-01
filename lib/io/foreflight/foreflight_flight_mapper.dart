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
class ForeFlightFlightMapping {
  const ForeFlightFlightMapping.mapped({
    required Flight this.flight,
    this.reviewNotes = const [],
  }) : incomplete = null;

  const ForeFlightFlightMapping.incomplete(IncompleteFlight this.incomplete)
    : flight = null,
      reviewNotes = const [];

  final Flight? flight;
  final IncompleteFlight? incomplete;
  final List<String> reviewNotes;
}

/// ForeFlight logs `TimeOut`/`TimeIn`/`TimeOff`/`TimeOn` in Zulu by default
/// — the same convention CLAUDE.md rule 3 requires this app to store in.
/// There is no per-row zone marker to confirm that from the file alone;
/// this is a documented assumption, not a fact this adapter can verify.
/// If a pilot's ForeFlight account was ever configured to export local
/// time instead, every imported time would be silently wrong by that
/// offset — worth a one-time check against a known flight before trusting
/// a full import.
UtcInstant? _parseDateTime(String date, String time) {
  if (date.isEmpty || time.isEmpty) return null;
  final dateParts = date.split('-');
  final timeParts = time.split(':');
  if (dateParts.length != 3 || timeParts.length != 2) return null;
  final year = int.tryParse(dateParts[0]);
  final month = int.tryParse(dateParts[1]);
  final day = int.tryParse(dateParts[2]);
  final hour = int.tryParse(timeParts[0]);
  final minute = int.tryParse(timeParts[1]);
  if (year == null ||
      month == null ||
      day == null ||
      hour == null ||
      minute == null) {
    return null;
  }
  return UtcInstant.utc(year, month, day, hour, minute);
}

FlightDuration _duration(Map<String, String> row, String column) {
  final raw = row[column] ?? '';
  if (raw.isEmpty) return FlightDuration.zero;
  try {
    return FlightDuration.parseHoursMinutes(raw);
  } on FormatException {
    return FlightDuration.zero;
  }
}

int _count(Map<String, String> row, String column) =>
    int.tryParse(row[column] ?? '') ?? 0;

/// Splits ForeFlight's `From`/`Route`/`To` columns into [Flight.route].
/// `Route` holds any intermediate stops as whitespace-separated
/// identifiers (irregular spacing observed in real exports, hence
/// splitting on any run of whitespace rather than a single space).
List<String> _route(Map<String, String> row) {
  final from = row['From'] ?? '';
  final to = row['To'] ?? '';
  final intermediate = (row['Route'] ?? '')
      .split(RegExp(r'\s+'))
      .where((s) => s.isNotEmpty);
  return [if (from.isNotEmpty) from, ...intermediate, if (to.isNotEmpty) to];
}

/// ForeFlight gives four counts (`DayTakeoffs`, `NightTakeoffs`,
/// `DayLandingsFullStop`, `NightLandingsFullStop`, `AllLandings`) rather
/// than this app's own four-way full-stop/touch-and-go split by day and
/// night — CLAUDE.md rule 2's own list names that split as one of the
/// facts a vendor import routinely can't reconstruct cleanly.
///
/// Takeoffs map directly — ForeFlight has no touch-and-go concept for a
/// takeoff (a takeoff is a takeoff regardless of what preceded it), so
/// `DayTakeoffs`/`NightTakeoffs` go straight into the full-stop slots with
/// no ambiguity to flag.
///
/// Landings are genuinely ambiguous: `AllLandings` minus the full-stop
/// counts is the touch-and-go count, but ForeFlight does not say how many
/// of those were flown at night. The whole remainder is assigned to the
/// day bucket — the far more common case — and the row is flagged for
/// review whenever that remainder is nonzero, so a pilot with real night
/// touch-and-goes catches the miscount rather than trusting a silent
/// guess.
({CircuitCounts takeoffs, CircuitCounts landings, String? note}) _circuitCounts(
  Map<String, String> row,
) {
  final dayTakeoffs = _count(row, 'DayTakeoffs');
  final nightTakeoffs = _count(row, 'NightTakeoffs');
  final dayFullStop = _count(row, 'DayLandingsFullStop');
  final nightFullStop = _count(row, 'NightLandingsFullStop');
  final allLandings = _count(row, 'AllLandings');

  final touchAndGo = allLandings - (dayFullStop + nightFullStop);
  final dayTouchAndGo = touchAndGo > 0 ? touchAndGo : 0;

  return (
    takeoffs: CircuitCounts(
      dayFullStop: dayTakeoffs,
      nightFullStop: nightTakeoffs,
    ),
    landings: CircuitCounts(
      dayFullStop: dayFullStop,
      nightFullStop: nightFullStop,
      dayTouchAndGo: dayTouchAndGo,
    ),
    note: dayTouchAndGo > 0
        ? '$dayTouchAndGo touch-and-go landing(s) counted from AllLandings '
              "minus the full-stop counts — ForeFlight doesn't say whether "
              'they were flown by day or night; assigned to day, verify.'
        : null,
  );
}

/// Parses one `Approach1`..`Approach6` cell, formatted
/// `count;description;runway;aerodrome;;[CIRCLE]` — e.g.
/// `1;LOC RWY 27;27;LIMG;;` or `1;RNP A;13;LOAV;;CIRCLE`. Returns `null`
/// for a blank cell; the caller adds a review note for a cell that isn't
/// blank but doesn't parse, rather than dropping it silently.
({Approach? approach, String? unparsed}) _parseApproach(String cell) {
  if (cell.trim().isEmpty) return (approach: null, unparsed: null);

  final parts = cell.split(';');
  if (parts.length < 4) return (approach: null, unparsed: cell);

  final count = int.tryParse(parts[0]) ?? 1;
  final description = parts[1].toUpperCase();
  final runway = parts[2];
  final aerodrome = parts[3];
  if (aerodrome.isEmpty) return (approach: null, unparsed: cell);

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
    // "LOC RWY 27" alone (no ILS prefix) is a stand-alone localizer
    // approach — checked last since "ILS" and several others also
    // contain runway text that could coincidentally include "LOC".
    _ when description.contains('LOC') => ApproachType.loc,
    _ => null,
  };
  if (type == null) return (approach: null, unparsed: cell);

  return (
    approach: Approach(
      type: type,
      aerodromeIcao: aerodrome,
      runway: runway,
      count: count,
    ),
    unparsed: null,
  );
}

const _approachColumns = [
  'Approach1',
  'Approach2',
  'Approach3',
  'Approach4',
  'Approach5',
  'Approach6',
];

/// This pilot's [PilotCapacity] reverse-projected from ForeFlight's own
/// derived hour columns — #69's central, "inherently lossy" problem.
/// ForeFlight stores PIC/SIC/dual hours, not the raw command-authority/
/// sole-manipulator/instructor-presence facts CLAUDE.md rule 2 requires;
/// reconstructing one from the other is a best-effort classification of
/// the common cases, never a guess dressed up as certainty — every branch
/// that made a judgement call appends to [notes] rather than staying
/// silent about it. Null when none of those columns is populated.
PilotCapacity? _classifyCapacity(Map<String, String> row, List<String> notes) {
  final pic = _duration(row, 'PIC');
  final sic = _duration(row, 'SIC');
  final solo = _duration(row, 'Solo');
  final picus = _duration(row, 'PICUS');
  final multiPilot = _duration(row, 'MultiPilot');
  final dualGiven = _duration(row, 'DualGiven');
  final dualReceived = _duration(row, 'DualReceived');
  final instructorName = row['InstructorName'] ?? '';

  if (dualReceived.inMinutes > 0) {
    notes.add(
      'Logged as dual received from ForeFlight (instructor: '
      '${instructorName.isEmpty ? "not named" : instructorName}) — EASA '
      "SPIC vs. dual, and countersignature state, aren't recoverable from "
      'ForeFlight\'s export and default to "not SPIC, no countersignature". '
      'Verify against the paper/original record.',
    );
    return PilotCapacity(
      commandAuthority: false,
      soleManipulator: true,
      soleOccupant: false,
      multiPilotOperation: multiPilot.inMinutes > 0,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: picus.inMinutes > 0,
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
      'Logged as dual given from ForeFlight — this pilot is recorded as '
      'the instructor. Whether the student was sole manipulator '
      "isn't recoverable from ForeFlight's export; verify.",
    );
    return PilotCapacity(
      commandAuthority: true,
      soleManipulator: false,
      soleOccupant: false,
      multiPilotOperation: multiPilot.inMinutes > 0,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: true,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
    );
  }

  if (picus.inMinutes > 0) {
    notes.add(
      'Logged as PICUS from ForeFlight — the countersignature and '
      '"PIC intervention not required" state that make it creditable '
      "under FCL.010 aren't recoverable from ForeFlight's export and "
      'default to unset. Verify and countersign.',
    );
    return PilotCapacity(
      commandAuthority: false,
      soleManipulator: true,
      soleOccupant: false,
      multiPilotOperation: multiPilot.inMinutes > 0,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: true,
      picInterventionNotRequired: false,
      instructor: instructorName.isEmpty
          ? null
          : InstructorPresence(
              capacity: InstructorCapacity.flightInstructor,
              influencedFlight: false,
              name: instructorName,
            ),
    );
  }

  if (sic.inMinutes > 0) {
    notes.add(
      'Logged as SIC from ForeFlight — recorded as a multi-pilot '
      'operation with this pilot not holding command authority; verify.',
    );
    return PilotCapacity(
      commandAuthority: false,
      soleManipulator: false,
      soleOccupant: false,
      multiPilotOperation: true,
      additionalCrewRequiredByRule: true,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
    );
  }

  if (pic.inMinutes > 0) {
    return PilotCapacity(
      commandAuthority: true,
      soleManipulator: true,
      soleOccupant: solo.inMinutes > 0,
      multiPilotOperation: multiPilot.inMinutes > 0,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
    );
  }

  return null;
}

const _unknownCapacity = PilotCapacity(
  commandAuthority: false,
  soleManipulator: false,
  soleOccupant: false,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
);

/// The `TimeOn` of a row without a `TimeOut` or `TimeOff`, where it is clearly
/// the off-blocks time typed in the wrong box: counted from there to `TimeIn`,
/// the time is exactly the flight's total. Only the pilot can say so, and a
/// landing that long before on blocks would be wrong as well.
bool _landingLooksLikeOffBlocks(
  Map<String, String> row, {
  required UtcInstant landing,
  required UtcInstant onBlocks,
}) {
  final total = _duration(row, 'TotalTime').inMinutes;
  return (row['TimeOut'] ?? '').isEmpty &&
      (row['TimeOff'] ?? '').isEmpty &&
      total > 0 &&
      onBlocks.minutesSince(landing) == total;
}

/// Maps one flights-table [row] to a [Flight] against the [aircraft] already
/// resolved from the aircraft table, or to an [IncompleteFlight] when the row
/// lacks an aircraft, date, route or block times. [aircraft] is null when that
/// table has no make or model for the row's `AircraftID`; [aircraftType] is
/// then what it does say. Not for a simulator: see [mapForeFlightSession].
ForeFlightFlightMapping mapForeFlightFlight({
  required Map<String, String> row,
  required Aircraft? aircraft,
  String aircraftType = '',
}) {
  final registration = row['AircraftID'] ?? '';
  final offBlocks = _parseDateTime(row['Date'] ?? '', row['TimeOut'] ?? '');
  var onBlocks = _parseDateTime(row['Date'] ?? '', row['TimeIn'] ?? '');
  final takeoff = _parseDateTime(row['Date'] ?? '', row['TimeOff'] ?? '');
  var landing = _parseDateTime(row['Date'] ?? '', row['TimeOn'] ?? '');
  if (takeoff != null && landing != null && landing < takeoff) {
    landing = landing.add(const Duration(days: 1));
  }

  // A flight landing after midnight Zulu has an earlier time-of-day than
  // it departed with; ForeFlight's Date column names the departure date
  // only, so the day rolls over here rather than misreading the block
  // time as negative.
  final departed = offBlocks ?? takeoff;
  if (departed != null) {
    if (onBlocks != null && onBlocks < departed) {
      onBlocks = onBlocks.add(const Duration(days: 1));
    }
    if (takeoff == null && landing != null && landing < departed) {
      landing = landing.add(const Duration(days: 1));
    }
  }

  final notes = <String>[];
  if (landing != null &&
      onBlocks != null &&
      _landingLooksLikeOffBlocks(row, landing: landing, onBlocks: onBlocks)) {
    notes.add(
      'The landing time in ForeFlight is ${row['TimeOn']}, but from then to '
      'on blocks at ${row['TimeIn']} is the whole flight, '
      '${row['TotalTime']}. It may be the off-blocks time in the wrong box, '
      'so it was not used.',
    );
    landing = null;
  }

  final from = row['From'] ?? '';
  final to = row['To'] ?? '';
  final hasRoute = from.isNotEmpty && to.isNotEmpty;
  // A lone destination would read as the departure.
  final route = hasRoute ? _route(row) : [if (from.isNotEmpty) from];
  if (from.isEmpty && to.isNotEmpty) {
    notes.add('Destination in ForeFlight: $to.');
  }
  if (!hasRoute && (row['Route'] ?? '').isNotEmpty) {
    notes.add('Route in ForeFlight: ${row['Route']}.');
  }

  final circuits = _circuitCounts(row);

  // ForeFlight's `Route` lists fixes flown over as well as stops, without
  // saying which. With fewer landings than the route has legs they can't all
  // be stops, and a point nobody landed at must not count towards FAA
  // cross-country credit, which mostly needs a landing (§61.1(b)).
  final via = hasRoute ? route.sublist(1, route.length - 1) : <String>[];
  final landingCount = _count(row, 'AllLandings');
  final viaAreStops = landingCount > via.length;
  if (via.isNotEmpty && !viaAreStops) {
    notes.add(
      'Route points ${via.join(', ')} are recorded as overflown, because '
      'ForeFlight logged $landingCount landing(s) for ${via.length + 1} legs. '
      'Add any you landed at to the route.',
    );
  }
  if (circuits.note != null) notes.add(circuits.note!);

  // Not the same test: ForeFlight's is about distance, FCL.010's about
  // following a pre-planned route. The pilot decided that a flight they logged
  // as cross-country was planned as one.
  final crossCountry = _duration(row, 'CrossCountry');

  final ifrTime = _duration(row, 'IFR');
  final ifrFlightPlanFiled = ifrTime.inMinutes > 0;
  if (ifrFlightPlanFiled) {
    notes.add(
      'ifrFlightPlanFiled inferred from ForeFlight logging IFR time on '
      'this flight — verify.',
    );
  }

  final approaches = <Approach>[];
  for (final column in _approachColumns) {
    final parsed = _parseApproach(row[column] ?? '');
    if (parsed.approach != null) approaches.add(parsed.approach!);
    if (parsed.unparsed != null) {
      notes.add(
        '$column ("${parsed.unparsed}") could not be parsed — dropped.',
      );
    }
  }

  // The one custom field this adapter gives specific meaning to, rather
  // than leaving out: ForeFlight's own
  // `[Text]Safety pilot` field records the *other* pilot's name on a
  // simulated-instrument flight — `Flight.otherPilotName` and
  // `PilotCapacity.otherPilotRole` exist for exactly this
  // (`§61.51(b)(1)(v)`). Any other `[Type]Label` custom field is
  // left out.
  String? otherPilotName;
  var capacity = _classifyCapacity(row, notes);
  for (final key in row.keys.where((k) => k.startsWith('['))) {
    final match = RegExp(r'^\[(\w+)\](.+)$').firstMatch(key);
    if (match == null) continue;
    final label = match.group(2)!.trim();
    final value = row[key] ?? '';
    if (label.toLowerCase() == 'safety pilot' && value.trim().isNotEmpty) {
      otherPilotName = value.trim();
      capacity = capacity?.copyWith(otherPilotRole: OtherPilotRole.safetyPilot);
    }
  }

  final date = _parseDateTime(row['Date'] ?? '', '00:00');
  final entry = IncompleteFlight(
    aircraftRegistration: registration,
    route: viaAreStops || via.isEmpty ? route : [route.first, route.last],
    overflownPoints: viaAreStops ? const [] : via,
    date: date == null ? null : CalendarDate.fromUtcInstant(date),
    offBlocks: offBlocks,
    onBlocks: onBlocks,
    takeoff: takeoff,
    landing: landing,
    prePlannedNavigation: crossCountry.inMinutes > 0 ? true : null,
    capacity: capacity,
    otherPilotName: otherPilotName,
    takeoffs: circuits.takeoffs,
    landings: circuits.landings,
    // ForeFlight does name full-stop counts, but every import is treated
    // alike: the pilot confirms the split before it can satisfy a rule.
    landingTypesRecorded: false,
    ifrFlightPlanFiled: ifrFlightPlanFiled,
    ifrTime: ifrFlightPlanFiled ? ifrTime : null,
    actualInstrumentTime: _duration(row, 'ActualInstrument'),
    simulatedInstrumentTime: _duration(row, 'SimulatedInstrument'),
    approaches: approaches,
    holdingProceduresCount: _count(row, 'Holds'),
    remarks: (row['PilotComments'] ?? '').trim(),
  );
  final flight = registration.isEmpty || aircraft == null
      ? null
      : entry
            .copyWith(
              capacity:
                  capacity ??
                  (otherPilotName == null
                      ? _unknownCapacity
                      : _unknownCapacity.copyWith(
                          otherPilotRole: OtherPilotRole.safetyPilot,
                        )),
            )
            .toFlight();

  if (flight == null) {
    String? said(String label, String column, {bool duration = false}) {
      final value = row[column] ?? '';
      if (value.isEmpty) return null;
      if (!duration) return '$label in ForeFlight: $value.';
      return _duration(row, column).inMinutes > 0
          ? '$label in ForeFlight: $value h.'
          : null;
    }

    return ForeFlightFlightMapping.incomplete(
      entry.copyWith(
        // Kept with the entry, unlike a complete row's: it may be weeks
        // before the pilot fills in the rest, with no file at hand.
        notes: [
          // Read back by [IncompleteFlight.sourceTotal].
          ?said('Total duration', 'TotalTime', duration: true),
          ?said('Night duration', 'Night', duration: true),
          if (aircraft == null && aircraftType.isNotEmpty)
            'Aircraft type in ForeFlight: $aircraftType.',
          if (date == null) ?said('Date', 'Date'),
          if (offBlocks == null) ?said('Off blocks', 'TimeOut'),
          if (onBlocks == null) ?said('On blocks', 'TimeIn'),
          ...notes,
        ],
      ),
    );
  }

  if (capacity == null) {
    notes.add(
      'None of ForeFlight\'s PIC/SIC/PICUS/dual columns were populated for '
      "this row — pilot capacity couldn't be determined and defaults to "
      'every flag unset. Verify.',
    );
  }

  return ForeFlightFlightMapping.mapped(flight: flight, reviewNotes: notes);
}

/// Maps one flights-table [row] flown in the simulator [device], or returns
/// null when it has no date or no length of time.
///
/// What ForeFlight never says stays null: who was on the controls, whether it
/// was an approved course, and whether the instructor signed.
({SimulatorSession session, List<String> reviewNotes})? mapForeFlightSession({
  required Map<String, String> row,
  required Fstd device,
}) {
  final date = _parseDateTime(row['Date'] ?? '', '00:00');
  final start = _parseDateTime(row['Date'] ?? '', row['TimeOut'] ?? '');
  var end = _parseDateTime(row['Date'] ?? '', row['TimeIn'] ?? '');
  if (start != null && end != null && end < start) {
    end = end.add(const Duration(days: 1));
  }
  var total = _duration(row, 'SimulatedFlight');
  if (total.inMinutes == 0 && start != null && end != null) {
    total = FlightDuration(end.minutesSince(start));
  }
  if (date == null || total.inMinutes <= 0) return null;

  final notes = <String>[];
  final role = _duration(row, 'DualGiven').inMinutes > 0
      ? SessionRole.instructor
      : _duration(row, 'Examiner').inMinutes > 0
      ? SessionRole.examiner
      : SessionRole.pilot;
  // The rest is what the pilot did in the device, which a session given to
  // someone else does not record.
  final flying = role == SessionRole.pilot;

  FlightDuration? instrumentTime = FlightDuration(
    _duration(row, 'SimulatedInstrument').inMinutes +
        _duration(row, 'ActualInstrument').inMinutes,
  );
  if (instrumentTime.inMinutes > total.inMinutes) {
    notes.add(
      'The instrument time in ForeFlight is longer than the session, so it '
      'was not used.',
    );
    instrumentTime = null;
  } else if (instrumentTime.inMinutes == 0) {
    instrumentTime = null;
  }

  final circuits = _circuitCounts(row);
  final approaches = <Approach>[];
  if (flying) {
    if (circuits.note != null) notes.add(circuits.note!);
    for (final column in _approachColumns) {
      final parsed = _parseApproach(row[column] ?? '');
      if (parsed.approach != null) approaches.add(parsed.approach!);
      if (parsed.unparsed != null) {
        notes.add(
          '$column ("${parsed.unparsed}") could not be parsed — dropped.',
        );
      }
    }
  }

  final instructorName = (row['InstructorName'] ?? '').trim();
  final supervised =
      flying &&
      (instructorName.isNotEmpty ||
          _duration(row, 'DualReceived').inMinutes > 0);

  return (
    session: SimulatorSession(
      date: CalendarDate.fromUtcInstant(date),
      device: device,
      totalTime: total,
      instrumentTime: flying ? instrumentTime : null,
      role: role,
      multiPilotOperation: _duration(row, 'MultiPilot').inMinutes > 0,
      takeoffs: flying ? circuits.takeoffs : const CircuitCounts(),
      landings: flying ? circuits.landings : const CircuitCounts(),
      approaches: approaches,
      holdingProceduresCount: flying ? _count(row, 'Holds') : 0,
      supervisor: supervised
          ? SessionSupervisor(
              capacity: InstructorCapacity.flightInstructor,
              name: instructorName.isEmpty ? null : instructorName,
            )
          : null,
      remarks: (row['PilotComments'] ?? '').trim(),
    ),
    reviewNotes: notes,
  );
}
