import '../jurisdiction/jurisdiction_profile.dart';
import '../jurisdiction/jurisdiction_registry.dart';
import '../model/aerodrome_directory.dart';
import '../model/aircraft.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_times.dart';
import '../primitives/primitive_registry.dart';
import 'derived_quantity.dart';
import 'projection.dart';
import 'projection_result.dart';

/// The one, jurisdiction-agnostic [Projection] implementation. An instance
/// is bound to one jurisdiction at construction — `JurisdictionProjection
/// (jurisdictionId: 'eu.easa.part-fcl', ...)` is "the EASA projection" (#18),
/// a second instance bound to `us.faa.part61` is "the FAA projection" (#19)
/// — but this class itself never names either one. It only resolves a
/// profile and dispatches to whatever primitive the profile names.
///
/// This is the acceptance test CLAUDE.md sets for the whole abstraction:
/// adding Transport Canada is a new YAML profile and at most one new
/// primitive, never a change in this file.
class JurisdictionProjection implements Projection {
  JurisdictionProjection({
    required this.registry,
    required this.primitives,
    required this.aerodromes,
    required this.jurisdictionId,
  });

  final JurisdictionRegistry registry;
  final PrimitiveRegistry primitives;
  final AerodromeDirectory aerodromes;
  final String jurisdictionId;

  /// The last result for each [Flight] object, dropped with it. Screens ask
  /// again on every rebuild, and working out night time walks the flight minute
  /// by minute, which over a career's flights took a second (#89). Nothing here
  /// is stored: a flight that changes is a new object.
  final _results = Expando<(Aircraft, ProjectionResult)>();

  @override
  ProjectionResult project(Flight flight, Aircraft aircraft) {
    final known = _results[flight];
    if (known != null && identical(known.$1, aircraft)) return known.$2;
    final result = _project(flight, aircraft);
    _results[flight] = (aircraft, result);
    return result;
  }

  ProjectionResult _project(Flight flight, Aircraft aircraft) {
    // What the pilot recorded for the aircraft stands for each flight with no
    // answer of its own.
    if (flight.airworthinessBasis == null) {
      flight = flight.copyWith(airworthinessBasis: aircraft.airworthinessBasis);
    }
    final profile = registry.resolve(jurisdictionId);
    final quantities = <String, DerivedQuantity>{
      ..._flightTime(profile, flight),
      ..._pilotFunctionTime(profile, flight, aircraft),
      ..._nightTime(profile, flight),
      ..._crossCountry(profile, flight, aircraft),
      ..._instrumentTime(profile, flight),
      ..._multiPilotTime(profile, flight, aircraft),
    };
    return ProjectionResult(
      jurisdictionId: jurisdictionId,
      quantities: quantities,
    );
  }

  /// `flight_time_rule`, or nothing if the profile hasn't set one yet.
  Map<String, DerivedQuantity> _flightTime(
    ResolvedJurisdictionProfile profile,
    Flight flight,
  ) {
    final ruleId = profile['flight_time_rule'];
    return ruleId == null ? const {} : primitives.flightTime(ruleId)(flight);
  }

  /// `pic_rule` quantities, or nothing if the profile hasn't set one yet —
  /// not an error. #25-26 will add instrument/multi-pilot rule keys the
  /// same way; a profile with none of them set yet is incomplete, not
  /// broken.
  Map<String, DerivedQuantity> _pilotFunctionTime(
    ResolvedJurisdictionProfile profile,
    Flight flight,
    Aircraft aircraft,
  ) {
    final ruleId = profile['pic_rule'];
    if (ruleId == null) {
      return const {};
    }
    final rule = primitives.pilotFunctionTime(ruleId);
    return rule(flight, aircraft, flight.blockTime);
  }

  /// `night_rule` quantities, or nothing if the profile hasn't set one yet.
  Map<String, DerivedQuantity> _nightTime(
    ResolvedJurisdictionProfile profile,
    Flight flight,
  ) {
    final ruleId = profile['night_rule'];
    if (ruleId == null) {
      return const {};
    }
    final rule = primitives.nightTime(ruleId);
    return rule(flight, aerodromes);
  }

  /// `cross_country_rule` quantities, or nothing if the profile hasn't set
  /// one yet.
  Map<String, DerivedQuantity> _crossCountry(
    ResolvedJurisdictionProfile profile,
    Flight flight,
    Aircraft aircraft,
  ) {
    final ruleId = profile['cross_country_rule'];
    if (ruleId == null) {
      return const {};
    }
    final rule = primitives.crossCountry(ruleId);
    return rule(flight, aircraft, aerodromes);
  }

  /// `instrument_rule` quantities, or nothing if the profile hasn't set one
  /// yet.
  Map<String, DerivedQuantity> _instrumentTime(
    ResolvedJurisdictionProfile profile,
    Flight flight,
  ) {
    final ruleId = profile['instrument_rule'];
    if (ruleId == null) {
      return const {};
    }
    final rule = primitives.instrumentTime(ruleId);
    return rule(flight, flight.blockTime);
  }

  /// `multi_pilot_rule` quantities, or nothing if the profile hasn't set
  /// one yet — the FAA profile never will, since `AMC1 FCL.050` column 5
  /// has no FAA analogue.
  Map<String, DerivedQuantity> _multiPilotTime(
    ResolvedJurisdictionProfile profile,
    Flight flight,
    Aircraft aircraft,
  ) {
    final ruleId = profile['multi_pilot_rule'];
    if (ruleId == null) {
      return const {};
    }
    final rule = primitives.multiPilotTime(ruleId);
    return rule(flight, aircraft, flight.blockTime);
  }

  @override
  ProjectionResult projectAggregate(Iterable<(Flight, Aircraft)> flights) {
    final perFlight = [
      for (final (flight, aircraft) in flights) project(flight, aircraft),
    ];

    final names = <String>{
      for (final result in perFlight) ...result.quantities.keys,
    };

    final aggregated = <String, DerivedQuantity>{};
    for (final name in names) {
      aggregated[name] = _aggregateQuantity(name, perFlight);
    }

    return ProjectionResult(
      jurisdictionId: jurisdictionId,
      quantities: aggregated,
    );
  }

  /// Sums the creditable contributions to [name] across [perFlight] into one
  /// reliable total. Non-creditable contributions (an unsigned PICUS, say)
  /// are named and counted in the explanation rather than folded into
  /// [DerivedQuantity.value] — see [Projection.projectAggregate].
  DerivedQuantity _aggregateQuantity(
    String name,
    List<ProjectionResult> perFlight,
  ) {
    var creditableTotal = FlightDuration.zero;
    var excludedTotal = FlightDuration.zero;
    var flightCount = 0;
    var excludedCount = 0;

    for (final result in perFlight) {
      final quantity = result[name];
      if (quantity == null) {
        continue;
      }
      flightCount++;
      if (quantity.creditable) {
        creditableTotal = creditableTotal + quantity.value;
      } else {
        excludedTotal = excludedTotal + quantity.value;
        excludedCount++;
      }
    }

    final explanation = excludedCount == 0
        ? '${creditableTotal.toHoursMinutes()} across $flightCount flight(s)'
        : '${creditableTotal.toHoursMinutes()} across $flightCount flight(s); '
              '${excludedTotal.toHoursMinutes()} from $excludedCount flight(s) '
              'excluded — not creditable';

    return DerivedQuantity.creditable(creditableTotal, explanation);
  }
}
