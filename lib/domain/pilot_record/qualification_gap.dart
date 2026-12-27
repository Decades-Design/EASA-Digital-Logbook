import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../primitives/easa_aircraft_class.dart';
import 'held_aircraft_qualification.dart';
import 'held_qualification_records.dart';
import 'held_rating.dart';

part 'qualification_gap.freezed.dart';

/// One qualification [aircraft] requires under a jurisdiction, that the
/// pilot did not hold on the evaluation date — [qualificationGaps] (#105).
///
/// Flat class with a [kind] discriminator, matching [FlightCondition]'s
/// style: an [AircraftQualification] and a type-rating designator are
/// different shapes of "missing", not variants worth a sealed hierarchy.
@freezed
abstract class QualificationGap with _$QualificationGap {
  const factory QualificationGap({
    required QualificationGapKind kind,
    AircraftQualification? aircraftQualification,
    String? typeRatingDesignator,

    /// Whether the qualification was held and has run out for want of flying
    /// (`FCL.710(d)`), rather than never having been given.
    @Default(false) bool lapsed,
  }) = _QualificationGap;

  factory QualificationGap.aircraftQualification(
    AircraftQualification value, {
    bool lapsed = false,
  }) => QualificationGap(
    kind: QualificationGapKind.aircraftQualification,
    aircraftQualification: value,
    lapsed: lapsed,
  );

  factory QualificationGap.typeRating(String designator) => QualificationGap(
    kind: QualificationGapKind.typeRating,
    typeRatingDesignator: designator,
  );
}

enum QualificationGapKind { aircraftQualification, typeRating }

/// Qualifications [aircraft] requires under [jurisdictionId] that are not
/// covered by [heldAircraftQualifications]/[heldRatings] on [asOf] —
/// `docs/ratings-and-endorsements.md` §8's `required_qualifications` vs
/// `held_qualifications` comparison.
///
/// Two independently-required things get compared:
///
/// - [Aircraft.requiredQualifications]'s declared list for [jurisdictionId]
///   — skipped entirely when the key is absent. #104's absent-vs-empty
///   distinction: a missing key means the aircraft was never set up for
///   this authority, which is a "we don't know" the caller must not read
///   as "requires nothing" — silence, not a warning, is the only honest
///   response.
/// - [Aircraft.typeRatingDesignator], checked whenever it is set,
///   independently of whether the qualification list above has been set
///   up. It is a plain fact about the airframe rather than a declared
///   list, so there is no "not set up" state for it to be missing from.
///
/// [flown] is every flight the pilot has logged, which decides whether EASA
/// differences training has lapsed (`FCL.710(d)`). Null while that is not
/// known yet, when no lapse is reported.
///
/// A pure query, never blocking anything itself — the caller (#58's entry
/// form, once built) surfaces the result as a non-blocking warning, per
/// §8: "the pilot may be logging a flight flown under a different licence,
/// on a permit aircraft, or under an exemption the app doesn't model."
///
/// Scoped to a single [jurisdictionId] on purpose. §8's night-rating
/// example — an EASA-primary pilot legally flying at night on an FAA
/// ticket with no EASA night rating — requires evaluating each held
/// licence's jurisdiction independently rather than against the primary
/// jurisdiction only; the caller runs this once per held licence, not this
/// function fanning out internally, since only the caller knows which
/// licences the pilot holds.
List<QualificationGap> qualificationGaps({
  required Aircraft aircraft,
  required String jurisdictionId,
  required List<HeldAircraftQualification> heldAircraftQualifications,
  required List<HeldRating> heldRatings,
  required List<({Aircraft aircraft, CalendarDate date})>? flown,
  required CalendarDate asOf,
}) {
  final gaps = <QualificationGap>[];

  final required = aircraft.requiredQualifications[jurisdictionId];
  if (required != null) {
    for (final qualification in required) {
      final held = heldAircraftQualifications.where(
        (h) =>
            h.qualification == qualification &&
            h.jurisdictionId == jurisdictionId &&
            heldAircraftQualificationHeldRecord(h).coversDate(asOf),
      );
      if (held.isEmpty) {
        gaps.add(QualificationGap.aircraftQualification(qualification));
        continue;
      }
      if (flown == null || !_lapsesWithoutFlying(aircraft, qualification)) {
        continue;
      }
      final since = asOf.addMonths(-24);
      final recent =
          held.any((h) => h.dateGranted >= since) ||
          flown.any(
            (f) =>
                f.date >= since &&
                f.date <= asOf &&
                _isSameVariant(
                  f.aircraft,
                  aircraft,
                  jurisdictionId,
                  qualification,
                ),
          );
      if (!recent) {
        gaps.add(
          QualificationGap.aircraftQualification(qualification, lapsed: true),
        );
      }
    }
  }

  final typeRating = aircraft.typeRatingDesignator;
  if (typeRating != null) {
    final held = heldRatings.any(
      (h) =>
          // §61.55(d): enough to fly as second in command. Which seat the pilot
          // is in is not known here, so no warning rather than a false one.
          (h.kind == HeldRatingKind.typeRating ||
              h.kind == HeldRatingKind.secondInCommandTypeRating) &&
          h.designator == typeRating &&
          h.jurisdictionId == jurisdictionId &&
          heldRatingHeldRecord(h).coversDate(asOf),
    );
    if (!held) {
      gaps.add(QualificationGap.typeRating(typeRating));
    }
  }

  return gaps;
}

/// `FCL.710(d)`: privileges in a variant need it flown in the last two years.
/// `FCL.710(da)` leaves out every TMG variant, and SEP variants that share an
/// engine type. FAA endorsements never lapse.
bool _lapsesWithoutFlying(
  Aircraft aircraft,
  AircraftQualification qualification,
) {
  if (!_easaDifferences.contains(qualification)) return false;
  final classes = easaClassRatings(aircraft);
  if (classes.contains('TMG')) return false;
  return !classes.any((c) => c.startsWith('SEP')) ||
      qualification == AircraftQualification.easaOtherEngineType;
}

/// A variant is within one class or type rating, so a complex MEP does not
/// keep the training for a complex SET alive.
bool _isSameVariant(
  Aircraft flown,
  Aircraft aircraft,
  String jurisdictionId,
  AircraftQualification qualification,
) {
  final sameRating = aircraft.typeRatingDesignator != null
      ? flown.typeRatingDesignator == aircraft.typeRatingDesignator
      : easaClassRatings(
          flown,
        ).intersection(easaClassRatings(aircraft)).isNotEmpty;
  return flown.registration == aircraft.registration ||
      (sameRating &&
          (flown.requiredQualifications[jurisdictionId]?.contains(
                qualification,
              ) ??
              false));
}

const _easaDifferences = {
  AircraftQualification.easaVariablePitchPropeller,
  AircraftQualification.easaRetractableUndercarriage,
  AircraftQualification.easaTurboOrSupercharged,
  AircraftQualification.easaCabinPressurisation,
  AircraftQualification.easaTailwheel,
  AircraftQualification.easaElectronicFlightInstrumentSystem,
  AircraftQualification.easaSingleLeverPowerControl,
  AircraftQualification.easaOtherEngineType,
};
