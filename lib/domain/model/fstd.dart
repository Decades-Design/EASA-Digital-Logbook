import 'package:freezed_annotation/freezed_annotation.dart';

import 'aircraft.dart';

part 'fstd.freezed.dart';

/// A flight simulation training device.
///
/// **Deliberately not an [Aircraft].** `AMC1 FCL.050` column 11 gives an FSTD
/// session its own date column, separate from column 1, and keeps its total
/// outside total time of flight in column 6 — the printed sheet itself treats
/// a session as a different kind of entry rather than a flight in a different
/// machine. See `docs/amc1-fcl050-layout.md` and `docs/entry-form.md` §9.
///
/// Modelling it as an aircraft with an `isFstd` flag would make "never add
/// simulator time to flight totals" a rule every total, currency check and
/// export has to remember. Two types make it structural: nothing links an
/// [Fstd] to a flight, so the time cannot arrive there by accident. A session
/// in one is a `SimulatorSession`.
@freezed
abstract class Fstd with _$Fstd {
  const Fstd._();

  const factory Fstd({
    /// What the device is called, e.g. `ALSIM AL250`. The "type of the
    /// training device" in `AMC1 FCL.050(a)(3)(i)`.
    required String name,

    /// The aircraft it simulates. Credit follows this, not the device: an FFS
    /// representing an A320 gives A320 credit.
    required RepresentedAircraft represents,

    /// How each authority has qualified the device, keyed by jurisdiction
    /// profile id like `Aircraft.requiredQualifications`. A missing key means
    /// nobody was asked, as for a licence added after the session, and is as
    /// unconfirmed as an entry with every field null.
    ///
    /// Per authority because one device is often qualified by two, at levels
    /// from different ladders: an EASA FNPT II may be an FAA AATD.
    @Default(<String, FstdQualification>{})
    Map<String, FstdQualification> qualifications,

    /// Who operates the device, and where. `§61.51(b)(1)(iii)` records the
    /// location of the lesson where a flight would carry departure and
    /// arrival.
    String? operator,
    String? location,
  }) = _Fstd;
}

/// One authority's qualification of an [Fstd].
///
/// Everything is nullable: what the pilot did not have to hand is unknown,
/// and must not be guessed.
@freezed
abstract class FstdQualification with _$FstdQualification {
  const factory FstdQualification({
    /// False when the pilot said the authority has not qualified the device,
    /// which then gives no credit under it.
    @Default(true) bool qualified,

    /// Null where unknown, and for a device certified under CS-FSTD Issue 1,
    /// which has a [capabilitySignature] and no level.
    FstdQualificationLevel? level,

    /// The qualification number on its certificate, `AMC1 FCL.050(a)(3)(i)`.
    /// Nobody reconstructs which specific box they sat in years afterwards.
    String? identifier,

    /// The FSTD capability signature as printed on the certificate. `FCL.036`
    /// compares it with the levels feature by feature; until something does
    /// that, a device with only a signature has an unknown level.
    String? capabilitySignature,

    /// `§61.57(a)(3)(i)` and `(b)(2)(i)`: approved by the FAA for take-offs
    /// and landings.
    bool? approvedForLandings,
  }) = _FstdQualification;
}

/// The aircraft an [Fstd] simulates, in the terms class and type ratings are
/// decided by. Not an [Aircraft]: it has no registration, and need not be one
/// the holder has ever flown.
@freezed
abstract class RepresentedAircraft with _$RepresentedAircraft {
  const RepresentedAircraft._();

  const factory RepresentedAircraft({
    required AircraftCategory category,
    required EngineType engineType,
    required int engineCount,

    /// As `Aircraft.certificatedSingleEngine`.
    bool? certificatedSingleEngine,
    required OperatingSurface operatingSurface,
    required bool requiresMultiCrew,

    /// Make and model, e.g. `Airbus A320`. Empty for a generic device.
    @Default('') String name,
    String? icaoTypeDesignator,

    /// As `Aircraft.typeRatingDesignator`.
    String? typeRatingDesignator,
  }) = _RepresentedAircraft;

  /// For the class and type comparisons, which take an [Aircraft]. Never
  /// store it or attach it to a flight.
  Aircraft toAircraft() => Aircraft(
    registration: '',
    manufacturer: '',
    model: name,
    icaoTypeDesignator: icaoTypeDesignator,
    category: category,
    engineType: engineType,
    engineCount: engineCount,
    certificatedSingleEngine: certificatedSingleEngine,
    operatingSurface: operatingSurface,
    requiresMultiCrew: requiresMultiCrew,
    typeRatingDesignator: typeRatingDesignator,
  );
}

/// FSTD qualification levels across both authorities.
///
/// CLAUDE.md rule 2 is explicit that the level is required, not just
/// "sim: yes" — creditability depends on it and it cannot be backfilled. EASA
/// and the FAA use different ladders, so both appear here rather than being
/// forced into a common denominator that would lose the distinctions each
/// authority's rules actually read.
enum FstdQualificationLevel {
  /// Full flight simulator, EASA and FAA levels A through D. Level D is the
  /// highest fidelity and carries the widest credit.
  fullFlightSimulatorLevelA,
  fullFlightSimulatorLevelB,
  fullFlightSimulatorLevelC,
  fullFlightSimulatorLevelD,

  /// Flight training device. EASA levels 1 to 3; FAA levels 4 to 7.
  flightTrainingDeviceLevel1,
  flightTrainingDeviceLevel2,
  flightTrainingDeviceLevel3,
  flightTrainingDeviceLevel4,
  flightTrainingDeviceLevel5,
  flightTrainingDeviceLevel6,
  flightTrainingDeviceLevel7,

  /// EASA flight and navigation procedures trainer.
  flightNavigationProceduresTrainerLevel1,
  flightNavigationProceduresTrainerLevel2,
  flightNavigationProceduresTrainerLevel2Mcc,

  /// Helicopters only.
  flightNavigationProceduresTrainerLevel3,
  flightNavigationProceduresTrainerLevel3Mcc,

  /// EASA basic instrument training device.
  basicInstrumentTrainingDevice,

  /// FAA aviation training devices. `§61.51(g)(4)` and `§61.57(c)` treat basic
  /// and advanced differently, so the two are not one value.
  basicAviationTrainingDevice,
  advancedAviationTrainingDevice,
}
