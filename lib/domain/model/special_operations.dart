import 'package:freezed_annotation/freezed_annotation.dart';

part 'special_operations.freezed.dart';

/// Facts about a flight that only some pilots or aircraft ever have: towing,
/// how a glider was launched, mountain surfaces, and landing on water.
///
/// Every one is null when nobody said, which is not zero. The entry form asks
/// only those the pilot's ratings or the aircraft call for, so most flights
/// have none, and a rule that needs one must not read its absence as an answer.
///
/// Kept apart from `Flight`'s own fields so that a flight without any of this
/// stays easy to read.
@freezed
abstract class SpecialOperations with _$SpecialOperations {
  const factory SpecialOperations({
    /// How many times this flight towed a sailplane, glider or unpowered
    /// ultralight, and how many times a banner. `FCL.805(e)` counts them for
    /// two different ratings. `§61.69(a)(6)(i)` counts only the first.
    int? sailplaneTows,
    int? bannerTows,

    /// Glider tows practised without a glider. `§61.69(a)(6)(i)` accepts
    /// "actual or simulated" ones and `FCL.805(e)` does not say so.
    int? simulatedTows,

    /// Whether a pilot who meets `§61.69` was aboard for the tows, without
    /// whom `§61.69(a)(6)(i)` does not count them.
    bool? qualifiedTowPilotAboard,

    /// How a glider or motor glider got airborne. `§61.69(a)(6)(ii)` counts
    /// aerotows, and both authorities license launch methods separately
    /// (`SFCL.155`, `§61.31(j)`).
    LaunchMethod? launchMethod,

    /// Landings on a surface designated as requiring a mountain rating,
    /// `FCL.815(d)(1)`. Included in `Flight.landings`.
    int? mountainLandings,

    /// How many of `Flight.takeoffs` and `Flight.landings` were on water.
    /// Asked of amphibians only, since the aircraft itself answers for the
    /// rest. Land and sea are separate classes everywhere (`FCL.710`,
    /// `§61.5(b)`), so this decides which one the flight keeps current.
    int? waterTakeoffs,
    int? waterLandings,
  }) = _SpecialOperations;
}

enum LaunchMethod { aerotow, winch, carTow, bungee, selfLaunch }
