import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/primitives/easa_aircraft_class.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency/currency_test_helpers.dart';

void main() {
  test('places each aircraft in its Part-FCL class', () {
    for (final (aircraft, expected) in [
      (testAircraft, {'SEP(land)'}),
      (testAircraft.copyWith(engineType: EngineType.electric), {'SEP(land)'}),
      (
        testAircraft.copyWith(operatingSurface: OperatingSurface.sea),
        {'SEP(sea)'},
      ),
      (
        testAircraft.copyWith(operatingSurface: OperatingSurface.amphibian),
        {'SEP(land)', 'SEP(sea)'},
      ),
      (testAircraft.copyWith(engineType: EngineType.turboprop), {'SET(land)'}),
      (testAircraft.copyWith(engineCount: 2), {'MEP(land)'}),
      (
        testAircraft.copyWith(category: AircraftCategory.touringMotorGlider),
        {'TMG'},
      ),
      // Flown on a type rating, or not an aeroplane: no class.
      (testAircraft.copyWith(typeRatingDesignator: 'PC12'), <String>{}),
      (testAircraft.copyWith(requiresMultiCrew: true), <String>{}),
      (testAircraft.copyWith(engineType: EngineType.turbofan), <String>{}),
      (
        testAircraft.copyWith(category: AircraftCategory.helicopter),
        <String>{},
      ),
    ]) {
      expect(easaClassRatings(aircraft), expected, reason: '$aircraft');
    }
  });
}
