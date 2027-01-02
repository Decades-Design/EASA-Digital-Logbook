import 'package:easa_digital_log/domain/model/aerodrome.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/primitives/night_time_support.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart' as logbook;

/// Evening civil twilight in London ends at 16:34Z on 2024-12-21, as the US
/// Naval Observatory gives it (`solar_position_test.dart`).
void main() {
  final directory = AerodromeDirectory([
    Aerodrome(
      icaoCode: 'LOND',
      name: 'London',
      position: GeoCoordinate(latitude: 51.5074, longitude: -0.1278),
    ),
  ]);
  UtcInstant at(int hour, int minute) =>
      UtcInstant.utc(2024, 12, 21, hour, minute);

  ({bool takeoff, bool landing})? night(
    UtcInstant off,
    UtcInstant on, {
    UtcInstant? takeoff,
    UtcInstant? landing,
    List<String> route = const ['LOND', 'LOND'],
  }) => nightAtTakeoffAndLanding(
    logbook.flight().flight.copyWith(
      route: route,
      offBlocks: off,
      onBlocks: on,
      takeoff: takeoff,
      landing: landing,
    ),
    directory,
  );

  test('tells day from night for each end', () {
    expect(night(at(10, 0), at(11, 0)), (takeoff: false, landing: false));
    expect(night(at(15, 30), at(17, 30)), (takeoff: false, landing: true));
    expect(night(at(18, 0), at(19, 0)), (takeoff: true, landing: true));
  });

  test('does not guess how long the taxi took around nightfall', () {
    expect(night(at(16, 25), at(18, 0)), isNull);
    expect(night(at(15, 0), at(16, 40)), isNull);
  });

  test('goes by the wheel times where there are any', () {
    expect(
      night(at(16, 25), at(18, 0), takeoff: at(16, 30), landing: at(17, 50)),
      (takeoff: false, landing: true),
    );
    expect(
      night(at(15, 0), at(16, 40), takeoff: at(15, 10), landing: at(16, 33)),
      (takeoff: false, landing: false),
    );
  });

  test('does not tell for an aerodrome it does not know', () {
    expect(night(at(10, 0), at(11, 0), route: const ['LOND', 'NONE']), isNull);
  });
}
