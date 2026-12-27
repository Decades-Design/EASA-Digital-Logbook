import 'package:freezed_annotation/freezed_annotation.dart';

import 'calendar_date.dart';
import 'countersignature.dart';
import 'flight.dart';
import 'flight_duration.dart';
import 'fstd.dart';
import 'instructor_presence.dart';

part 'simulator_session.freezed.dart';

/// A session in a flight simulation training device, as raw facts only.
///
/// **Not a [Flight], and nothing converts one into the other.** Everything
/// that adds flight time up takes a [Flight], so simulator time cannot reach a
/// flight total under any authority. `AMC1 FCL.050` prints it in a column of
/// its own (group 11), and `§61.51(b)` lists it apart from flight time.
///
/// **It does not reuse `PilotCapacity`** (the question issue #28 left open).
/// Command, sole occupancy, PICUS and safety pilots describe who was
/// responsible for an aircraft, and here there is none. Storing them as "no"
/// would be a statement about something that never happened. What does carry
/// over is held directly: [role], [soleManipulator], [supervisor] and
/// [countersignature].
///
/// It does record take-offs and landings. `FCL.060(b)(1)` and
/// `§61.57(a)(3)` count those made in a suitable simulator towards recency,
/// though they are never landings in the logbook's own totals.
///
/// A null means nobody said, never "no".
@freezed
abstract class SimulatorSession with _$SimulatorSession {
  const factory SimulatorSession({
    /// The day it took place, in UTC like every other date in the record.
    required CalendarDate date,

    /// The device as it was that day. Held whole rather than by reference,
    /// because a device can be requalified and an old session must not change
    /// what it was worth.
    required Fstd device,

    /// Entered directly: there are no block times to work it out from.
    required FlightDuration totalTime,

    /// The part flown by reference to instruments, `§61.51(b)(3)(iii)`.
    FlightDuration? instrumentTime,

    required SessionRole role,

    /// Whether the session was flown as a multi-pilot crew. `FCL.060(b)(1)`
    /// wants recency in the kind of operation the pilot is privileged for.
    required bool multiPilotOperation,

    /// Whether the pilot was the only one on the controls for the
    /// [takeoffs] and [landings], `§61.57(a)(1)(i)`.
    bool? soleManipulator,

    /// Made as pilot flying. Day and night are what the visuals showed.
    @Default(CircuitCounts()) CircuitCounts takeoffs,
    @Default(CircuitCounts()) CircuitCounts landings,

    /// As on [Flight], with the visuals set to that period: `§61.57(b)(2)(i)`.
    int? nightCurrencyTakeoffs,
    int? nightCurrencyLandings,

    @Default(<Approach>[]) List<Approach> approaches,
    @Default(0) int holdingProceduresCount,
    @Default(false) bool trackingPerformed,

    /// `FCL.740.A(a)(2)(ii)` accepts one flown with an examiner in an FFS.
    int? routeSectors,

    /// Whether it was part of an approved course at a part 142 training
    /// centre, without which `§61.57(a)(3)(ii)` and `(b)(2)(ii)` count none of
    /// the landings.
    bool? approvedCourse,

    /// The instructor or examiner who ran it, when that was someone else.
    SessionSupervisor? supervisor,

    /// Who had the other pilot's seat.
    String? otherPilotName,

    @Default(<AlternativeComplianceEvent>{})
    Set<AlternativeComplianceEvent> alternativeComplianceEvents,
    AssessmentResult? assessmentResult,
    String? assessedRating,

    /// `§61.51(g)(4)` and `(h)(2)` want the instructor's signature, and
    /// `AMC1 FCL.050(b)(4)` their certification.
    Countersignature? countersignature,

    /// Also the content of the training, which `§61.51(g)(5)` and
    /// `(h)(2)(ii)` ask for.
    @Default('') String remarks,
  }) = _SimulatorSession;
}

/// What the logbook's holder was doing in a [SimulatorSession].
enum SessionRole { pilot, instructor, examiner }

/// The instructor or examiner who ran a [SimulatorSession]. An
/// `InstructorPresence` without its question about influencing the flight,
/// which only tells dual from SPIC in an aircraft.
@freezed
abstract class SessionSupervisor with _$SessionSupervisor {
  const factory SessionSupervisor({
    required InstructorCapacity capacity,
    String? name,
    String? credentialNumber,

    /// `§61.51(h)(2)(ii)`: certificate expiry or recent experience end date.
    CalendarDate? credentialExpiry,
  }) = _SessionSupervisor;
}
