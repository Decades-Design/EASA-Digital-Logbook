import '../domain/model/flight_duration.dart';

/// One printed row of the `AMC1 FCL.050` twelve-column-group logbook sheet
/// — already resolved to exactly what a page renders, per
/// `docs/amc1-fcl050-layout.md` §2. Durations, not pre-formatted strings,
/// for every time-bearing column: #77's running totals need to sum these
/// exactly (`FlightDuration` sums in whole minutes, never floating-point
/// hours — see that class's own dartdoc), so formatting to `HH:MM` stays a
/// render-time concern, not something baked in here.
///
/// A flight, or a simulator session ([Amc1Fcl050Row.fstdSession]): the sheet
/// gives a session a row of its own, filled in only under groups 11 and 12.
class Amc1Fcl050Row {
  const Amc1Fcl050Row({
    required this.date,
    required this.departurePlace,
    required this.departureTime,
    required this.arrivalPlace,
    required this.arrivalTime,
    required this.aircraftMakeModelVariant,
    required this.aircraftRegistration,
    required this.singlePilotSingleEngine,
    required this.singlePilotMultiEngine,
    required this.multiPilotTime,
    required this.totalTimeOfFlight,
    required this.namesPic,
    required this.landingsDay,
    required this.landingsNight,
    this.countersignature,
    required this.operationalNight,
    required this.operationalIfr,
    required this.pilotFunctionPic,
    required this.pilotFunctionCoPilot,
    required this.pilotFunctionDual,
    required this.pilotFunctionInstructor,
    required this.remarks,
    this.corrections,
  }) : fstdDate = '',
       fstdType = '',
       fstdTime = FlightDuration.zero;

  /// Leaves every flight column empty, so that the session adds nothing to any
  /// flight total.
  const Amc1Fcl050Row.fstdSession({
    required this.fstdDate,
    required this.fstdType,
    required this.fstdTime,
    required this.remarks,
    this.countersignature,
    this.corrections,
  }) : date = '',
       departurePlace = '',
       departureTime = '',
       arrivalPlace = '',
       arrivalTime = '',
       aircraftMakeModelVariant = '',
       aircraftRegistration = '',
       singlePilotSingleEngine = FlightDuration.zero,
       singlePilotMultiEngine = FlightDuration.zero,
       multiPilotTime = FlightDuration.zero,
       totalTimeOfFlight = FlightDuration.zero,
       namesPic = '',
       landingsDay = 0,
       landingsNight = 0,
       operationalNight = FlightDuration.zero,
       operationalIfr = FlightDuration.zero,
       pilotFunctionPic = FlightDuration.zero,
       pilotFunctionCoPilot = FlightDuration.zero,
       pilotFunctionDual = FlightDuration.zero,
       pilotFunctionInstructor = FlightDuration.zero;

  /// Group 1, formatted `dd/mm/yy` per the sheet's own sub-heading — the one
  /// column not left as a raw value, since there is nothing to total or
  /// otherwise compute from a formatted date string.
  final String date;

  /// Group 2.
  final String departurePlace;
  final String departureTime;

  /// Group 3.
  final String arrivalPlace;
  final String arrivalTime;

  /// Group 4. Make, model and variant as one free-text sub-column — the
  /// sheet has no separate cell for each, and `Aircraft` has no distinct
  /// "variant" field beyond `manufacturer`/`model` free text.
  final String aircraftMakeModelVariant;
  final String aircraftRegistration;

  /// Group 5 — `easaMultiPilotTime`'s three mutually-exclusive quantities,
  /// which always sum to [totalTimeOfFlight].
  final FlightDuration singlePilotSingleEngine;
  final FlightDuration singlePilotMultiEngine;
  final FlightDuration multiPilotTime;

  /// Group 6.
  final FlightDuration totalTimeOfFlight;

  /// Group 7. `'SELF'` when this pilot held command, by paper-logbook
  /// convention; otherwise whoever else did, or blank when neither is
  /// known — see `amc1_fcl050_row_mapper.dart`'s own dartdoc for exactly
  /// which raw fact each case reads.
  final String namesPic;

  /// Group 8. Full-stop and touch-and-go combined per period — the sheet
  /// has no further split, unlike `Flight.landings`' own four counts.
  final int landingsDay;
  final int landingsNight;

  /// Group 9 — `easaNightTime`'s `night`, `easaInstrumentTime`'s `ifr`.
  final FlightDuration operationalNight;
  final FlightDuration operationalIfr;

  /// Group 10 — `easaPilotFunctionTime`'s six named quantities folded to
  /// this sheet's four: SPIC and PICUS are both claimed *as* PIC time on
  /// the printed sheet (FCL.010 has no separate PIC sub-column for either),
  /// so both fold into [pilotFunctionPic] alongside plain PIC.
  final FlightDuration pilotFunctionPic;
  final FlightDuration pilotFunctionCoPilot;
  final FlightDuration pilotFunctionDual;
  final FlightDuration pilotFunctionInstructor;

  /// Group 11, which has a date of its own instead of using group 1. Empty on
  /// a flight.
  final String fstdDate;
  final String fstdType;
  final FlightDuration fstdTime;

  /// Group 12. Mandatory remarks (skill tests, proficiency checks,
  /// SPIC/PICUS countersignatures, instrument training) share this one
  /// free-text cell with ordinary pilot remarks — `docs/amc1-fcl050-
  /// layout.md` §5 is explicit the printed sheet has no structured field
  /// for either.
  final String remarks;

  /// A printable line for `PilotCapacity.countersignature` (#78) — null
  /// when none is required or expected, the ordinary case. Shares group
  /// 12's free-text cell with [remarks] rather than getting a structural
  /// space of its own, per the same §5 note: naming *why* a countersign-
  /// ature applies (SPIC, PICUS, instruction received) is a projection
  /// concern this row does not attempt, only its current status and
  /// signatory.
  final String? countersignature;

  /// Where the last pages list what was changed in this entry since it was
  /// first exported. Null when nothing was. Shares group 12 with [remarks] too.
  final String? corrections;
}
