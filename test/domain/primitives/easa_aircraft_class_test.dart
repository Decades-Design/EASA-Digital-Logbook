import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/primitives/easa_aircraft_class.dart';
import 'package:easa_digital_log/domain/primitives/faa_aircraft_class.dart';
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

  group('several electric engines or a hybrid, Article 2(8c)(b) and (c)', () {
    final twinElectric = testAircraft.copyWith(
      engineType: EngineType.electric,
      engineCount: 2,
    );
    final hybrid = testAircraft.copyWith(engineType: EngineType.hybrid);

    test('are in the SEP class only if certificated as single-engine', () {
      for (final aircraft in [
        twinElectric,
        hybrid,
        hybrid.copyWith(engineCount: 2),
      ]) {
        for (final (answer, expected) in [
          (true, {'SEP(land)'}),
          (false, <String>{}),
          // Never guessed.
          (null, <String>{}),
        ]) {
          expect(
            easaClassRatings(
              aircraft.copyWith(certificatedSingleEngine: answer),
            ),
            expected,
            reason: '${aircraft.engineType} x${aircraft.engineCount}: $answer',
          );
        }
      }
      expect(
        easaClassRatings(
          hybrid.copyWith(
            certificatedSingleEngine: true,
            operatingSurface: OperatingSurface.sea,
          ),
        ),
        {'SEP(sea)'},
      );
    });

    test('the answer does not reach an aircraft it is not about', () {
      for (final (aircraft, expected) in [
        (testAircraft.copyWith(engineCount: 2), {'MEP(land)'}),
        (hybrid.copyWith(requiresMultiCrew: true), <String>{}),
        (hybrid.copyWith(typeRatingDesignator: 'X1'), <String>{}),
      ]) {
        expect(
          easaClassRatings(aircraft.copyWith(certificatedSingleEngine: true)),
          expected,
        );
      }
    });

    test('are single-engine time once certificated so, for EASA and not for '
        'the FAA', () {
      final certificated = twinElectric.copyWith(
        certificatedSingleEngine: true,
      );
      expect(easaIsSingleEngine(twinElectric), isFalse);
      expect(easaIsSingleEngine(certificated), isTrue);
      expect(faaClasses(certificated), {'AMEL'});
    });

    test('are the only ones asked about', () {
      bool asked(Aircraft aircraft) => easaAsksCertificatedSingleEngine(
        category: aircraft.category,
        engineType: aircraft.engineType,
        engineCount: aircraft.engineCount,
        requiresMultiCrew: aircraft.requiresMultiCrew,
        hasTypeRating: aircraft.typeRatingDesignator != null,
      );
      expect(asked(twinElectric), isTrue);
      expect(asked(hybrid), isTrue);
      for (final aircraft in [
        testAircraft,
        testAircraft.copyWith(engineCount: 2),
        twinElectric.copyWith(engineCount: 1),
        hybrid.copyWith(category: AircraftCategory.helicopter),
        hybrid.copyWith(requiresMultiCrew: true),
        hybrid.copyWith(typeRatingDesignator: 'X1'),
      ]) {
        expect(asked(aircraft), isFalse, reason: '$aircraft');
      }
    });
  });
}
