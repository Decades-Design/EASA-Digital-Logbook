import '../model/aircraft.dart';
import '../model/countersignature.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/instructor_presence.dart';
import '../model/pilot_capacity.dart';
import '../model/second_pilot.dart';
import '../projection/derived_quantity.dart';
import 'faa_flight_time.dart';

/// FAA `§61.51` pilot function time: logged PIC, acting PIC, dual received,
/// SIC and solo.
///
/// Unlike [easaPilotFunctionTime], these five are **not** mutually
/// exclusive — `pic_sole_occupant.yaml` has logged PIC, acting PIC and solo
/// all simultaneously non-zero for the same flight, because `§61.51`
/// answers five separate questions rather than assigning one flight to one
/// bucket. So each quantity is computed independently below, not as a
/// branching chain where the first match wins.
///
/// [blockTime] is not read: `§1.1` flight time can start later, see
/// [FaaFlightTime.faaFlightTime].
///
/// Every rule was checked against all sixteen documented scenarios in
/// `test/fixtures/capacities/` — see `faa_pilot_function_time_test.dart`,
/// table-driven over that same set, and shared with #18's EASA test so the
/// two jurisdictions' answers for one fixture sit side by side.
Map<String, DerivedQuantity> faaPilotFunctionTime(
  Flight flight,
  Aircraft aircraft,
  FlightDuration blockTime,
) {
  final capacity = flight.capacity;
  final flightTime = flight.faaFlightTime;

  final exclusion = faaAircraftExclusion(flight);
  if (exclusion != null) {
    final nothing = DerivedQuantity.zero(exclusion);
    return {
      'actingPic': nothing,
      'loggedPic': nothing,
      'dualReceived': nothing,
      'sic': nothing,
      'solo': nothing,
    };
  }

  return {
    'actingPic': _actingPic(capacity, flightTime),
    'loggedPic': _loggedPic(capacity, aircraft, flightTime),
    'dualReceived': _dualReceived(capacity, flightTime),
    'sic': _sic(capacity, aircraft, flightTime),
    'solo': _solo(capacity, flightTime),
  };
}

/// `§91.3`: final authority and responsibility. Mirrors
/// [PilotCapacity.commandAuthority] directly — it is the same jurisdiction-
/// agnostic fact FCL.010 reads for command, restated for the FAA reading.
/// `safety_pilot.yaml` is explicit that this and [_loggedPic] can both be
/// full block time for the same flight, for different reasons.
DerivedQuantity _actingPic(PilotCapacity capacity, FlightDuration blockTime) =>
    capacity.commandAuthority
    ? DerivedQuantity.creditable(
        blockTime,
        '§91.3: acting PIC, command authority held',
      )
    : DerivedQuantity.zero('§91.3: command authority not held');

/// `§61.51(d)`. Independent of every other quantity here — a pilot can be
/// solo and receiving no instruction, or solo is simply `false` the moment
/// anyone else is aboard, instructor or not.
DerivedQuantity _solo(PilotCapacity capacity, FlightDuration blockTime) =>
    capacity.soleOccupant
    ? DerivedQuantity.creditable(blockTime, '§61.51(d): sole occupant')
    : DerivedQuantity.zero('§61.51(d): not the sole occupant');

/// Every basis `§61.51(e)` gives for logging PIC, each with the time it
/// covers. The longest one wins: they overlap rather than add up.
///
/// A pilot known not to be rated for the aircraft
/// ([PilotCapacity.ratedForAircraft] false — a student, or someone training
/// for a new class) has only the solo bases. When nobody has said, the pilot
/// is taken to be rated, and the explanation says so.
///
/// Not covered, because the app has no certificate level to test: sport and
/// recreational pilots may not use (e)(1)(iii), and (e)(1)(iv), (e)(2) and
/// (e)(5) are for commercial and airline transport operations.
DerivedQuantity _loggedPic(
  PilotCapacity capacity,
  Aircraft aircraft,
  FlightDuration flightTime,
) {
  final notRated = capacity.ratedForAircraft == false;
  final assumption = capacity.ratedForAircraft == null
      ? ' — assuming you were rated for the aircraft, which was not recorded'
      : '';

  if (capacity.soleOccupant) {
    // §61.51(e)(4): a student needs the §61.87 endorsement as well. A
    // certificated pilot needs nothing more than to be alone, (e)(1)(ii).
    if (capacity.soloEndorsementHeld == false) {
      return DerivedQuantity.zero(
        '§61.51(e)(4): student solo without a §61.87 endorsement',
      );
    }
    if (capacity.soloEndorsementHeld == null &&
        (capacity.studentPilot ?? false)) {
      return DerivedQuantity.notCreditable(
        flightTime,
        '§61.51(e)(4): student solo, and not recorded whether you held a '
        '§61.87 endorsement',
      );
    }
    return DerivedQuantity.creditable(
      flightTime,
      capacity.soloEndorsementHeld == true
          ? '§61.51(e)(4): student solo under a §61.87 endorsement'
          : '§61.51(e)(1)(ii): sole occupant',
    );
  }
  if (notRated) {
    return DerivedQuantity.zero(
      '§61.51(e)(1)(i), (e)(4): not rated for the aircraft and not alone in it',
    );
  }
  if (capacity.actingAsInstructor) {
    // (e)(3) asks for the instructor to be rated to act as PIC, not for them
    // to have been PIC.
    return DerivedQuantity.creditable(
      flightTime,
      '§61.51(e)(3): serving as the authorised instructor$assumption',
    );
  }
  if (capacity.soleManipulator) {
    return DerivedQuantity.creditable(
      flightTime,
      '§61.51(e)(1)(i): sole manipulator$assumption',
    );
  }
  if (capacity.commandAuthority && _needsTwoPilots(capacity, aircraft)) {
    return DerivedQuantity.creditable(
      flightTime,
      '§61.51(e)(1)(iii): acting PIC where more than one pilot is '
      'required$assumption',
    );
  }

  final manipulated = capacity.manipulationTime ?? FlightDuration.zero;
  final asSafetyPilot = capacity.commandAuthority
      ? capacity.safetyPilotTime ?? FlightDuration.zero
      : FlightDuration.zero;
  // As safety pilot the other pilot was flying, so the two never overlap.
  final total = manipulated + asSafetyPilot;
  if (total > FlightDuration.zero) {
    return DerivedQuantity.creditable(
      total > flightTime ? flightTime : total,
      [
            if (manipulated > FlightDuration.zero)
              '§61.51(e)(1)(i): sole manipulator for that part of the flight',
            if (asSafetyPilot > FlightDuration.zero)
              '§61.51(e)(1)(iii), §91.109(c): acting PIC while serving as the '
                  'required safety pilot',
          ].join('; ') +
          assumption,
    );
  }
  return DerivedQuantity.zero(
    '§61.51(e)(1): not the sole manipulator, and not acting PIC of an '
    'aircraft or operation requiring more than one pilot',
  );
}

/// More than one pilot "required under the type certification of the aircraft
/// or the regulations under which the flight is conducted" —
/// `§61.51(e)(1)(iii)`, `(f)`.
///
/// [PilotCapacity.multiPilotOperation] is not enough: two pilots can choose to
/// share a single-pilot aircraft and neither rule is met. A pilot who said that
/// no second pilot was required is not overruled by the aircraft: some are
/// certificated for two and flown by one under an exemption.
bool _needsTwoPilots(PilotCapacity capacity, Aircraft aircraft) =>
    switch (secondPilotOf(capacity, aircraft)) {
      SecondPilot.byAircraft || SecondPilot.byRules => true,
      SecondPilot.notRequired => false,
      null => capacity.additionalCrewRequiredByRule,
    };

/// `§61.51(h)`. Gated on [InstructorPresence.capacity] as well as
/// [InstructorPresence.influencedFlight] — an examiner's checkride is not
/// "training received" even where an examiner did actively fly, which no
/// fixture exercises but which `§61.51(h)` does not cover either.
///
/// `(h)(2)` requires the instructor's endorsement, so unsigned training has a
/// real value that does not count yet.
DerivedQuantity _dualReceived(
  PilotCapacity capacity,
  FlightDuration flightTime,
) {
  final instructor = capacity.instructor;
  final receivedInstruction =
      instructor != null &&
      instructor.influencedFlight &&
      instructor.capacity == InstructorCapacity.flightInstructor;
  if (!receivedInstruction) {
    return DerivedQuantity.zero('§61.51(h): no training received');
  }
  final signature = capacity.countersignature;
  if (signature?.status != CountersignatureStatus.signed) {
    return DerivedQuantity.notCreditable(
      flightTime,
      "§61.51(h)(2): training received, but the instructor's signature is "
      '${signature?.status == CountersignatureStatus.refused ? 'refused' : 'missing'}',
    );
  }
  if ((signature?.signatoryCredentialNumber ?? instructor.credentialNumber) ==
      null) {
    return DerivedQuantity.notCreditable(
      flightTime,
      "§61.51(h)(2)(ii): training received and signed, but the instructor's "
      'certificate number is missing',
    );
  }
  return DerivedQuantity.creditable(
    flightTime,
    '§61.51(h): training received, endorsed by the instructor',
  );
}

/// `§61.51(f)`. The time does not depend on who was flying, only on holding a
/// required seat that was not the PIC's. A safety pilot not acting as PIC is
/// required crew, `(f)(2)`, for the time the other pilot was under the hood.
///
/// `(f)(1)` also asks for the `§61.55` qualification and `(f)(2)` for the
/// ratings; a pilot recorded as not rated for the aircraft gets nothing.
DerivedQuantity _sic(
  PilotCapacity capacity,
  Aircraft aircraft,
  FlightDuration flightTime,
) {
  if (capacity.commandAuthority || capacity.soleOccupant) {
    return DerivedQuantity.zero('§61.51(f): was acting as PIC');
  }
  if (capacity.ratedForAircraft == false) {
    return DerivedQuantity.zero('§61.51(f): not rated for the aircraft');
  }
  final safetyPilotTime = capacity.safetyPilotTime;
  if (safetyPilotTime != null) {
    return DerivedQuantity.creditable(
      safetyPilotTime,
      '§61.51(f)(2), §91.109(c): required safety pilot in simulated '
      'instrument flight',
    );
  }
  final besideInstructor = capacity.instructor != null;
  return _needsTwoPilots(capacity, aircraft) && !besideInstructor
      ? DerivedQuantity.creditable(
          flightTime,
          '§61.51(f): second in command where more than one pilot is required',
        )
      : DerivedQuantity.zero(
          '§61.51(f): neither the aircraft nor the rules for the flight '
          'required a second pilot',
        );
}
