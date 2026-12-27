import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/projection/derived_quantity.dart';
import 'package:easa_digital_log/domain/projection/licence_comparison.dart';
import 'package:easa_digital_log/domain/projection/projection_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ProjectionResult result(String id, Map<String, int> minutes) =>
      ProjectionResult(
        jurisdictionId: id,
        quantities: {
          for (final MapEntry(:key, :value) in minutes.entries)
            key: DerivedQuantity.creditable(FlightDuration(value), ''),
        },
      );

  test('the same times under each authority\'s own names do not differ', () {
    expect(
      countDifferences(
        result('eu.easa.part-fcl', {'pic': 60, 'night': 20, 'ifr': 60}),
        result('us.faa.part61', {'loggedPic': 60, 'nightFlightTime': 20}),
      ),
      0,
    );
  });

  test('a rated sole manipulator under instruction differs in PIC only', () {
    expect(
      countDifferences(
        result('eu.easa.part-fcl', {'dual': 60}),
        result('us.faa.part61', {'loggedPic': 60, 'dualReceived': 60}),
      ),
      1,
    );
  });

  test('time that does not count yet compares as none', () {
    expect(
      countDifferences(
        ProjectionResult(
          jurisdictionId: 'eu.easa.part-fcl',
          quantities: {
            'night': DerivedQuantity.notCreditable(FlightDuration(20), ''),
          },
        ),
        result('us.faa.part61', {'nightFlightTime': 20}),
      ),
      1,
    );
  });
}
