import 'dart:io';

import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/io/foreflight/foreflight_adapter.dart';
import 'package:easa_digital_log/io/foreflight/foreflight_flight_mapper.dart';
import 'package:easa_digital_log/io/garmin/garmin_flight_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

const _aircraft = Aircraft(
  registration: 'N100AB',
  manufacturer: 'Cessna',
  model: 'C172',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

/// No import may present its landings as confirmed full stops: §61.57(a)(1)(ii)
/// and (b)(1) accept nothing else, and only the pilot knows.
void main() {
  test('ForeFlight landings are never imported as confirmed', () {
    final csv = File(
      'test/io/foreflight/fixtures/logbook_template_sample.csv',
    ).readAsStringSync();
    final rows = ForeFlightAdapter().parse({
      ForeFlightAdapter.logbookKey: csv,
    }).rows;

    expect(rows, isNotEmpty);
    expect(rows.map((r) => r.flight.landingTypesRecorded), everyElement(false));
  });

  test('Garmin landings are never imported as confirmed', () {
    final flight = mapGarminFlight(
      row: const {
        'Date': '2026-03-01',
        'Aircraft ID': 'N100AB',
        'Route': 'KABC-KDEF',
        'Time Out': '2026-03-01T10:00:00Z',
        'Time In': '2026-03-01T11:00:00Z',
        'PIC Duration': '1.0',
        'Night Landings': '3',
      },
      aircraft: _aircraft,
    ).flight!;

    expect(flight.landings.nightFullStop, 3);
    expect(flight.landingTypesRecorded, isFalse);
  });

  group('ForeFlight route points', () {
    Map<String, String> row({required String landings}) => {
      'Date': '2026-03-01',
      'AircraftID': 'N100AB',
      'From': 'KABC',
      'To': 'KDEF',
      'Route': 'KXYZ',
      'TimeOut': '10:00',
      'TimeIn': '12:00',
      'PIC': '2:00',
      'AllLandings': landings,
    };

    test('are overflown when there are too few landings to be stops', () {
      final mapping = mapForeFlightFlight(
        row: row(landings: '1'),
        aircraft: _aircraft,
      );

      expect(mapping.flight!.route, ['KABC', 'KDEF']);
      expect(mapping.flight!.overflownPoints, ['KXYZ']);
      expect(mapping.reviewNotes, contains(contains('recorded as overflown')));
    });

    test('stay stops when every leg has a landing', () {
      final flight = mapForeFlightFlight(
        row: row(landings: '2'),
        aircraft: _aircraft,
      ).flight!;

      expect(flight.route, ['KABC', 'KXYZ', 'KDEF']);
      expect(flight.overflownPoints, isEmpty);
    });
  });
}
