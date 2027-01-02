import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/io/csv_values.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a length of time is read however it is written', () {
    for (final raw in ['1:30', '01:30', '1:30:00', '1.5', '1,5', '1.50']) {
      expect(readDuration(raw), const FlightDuration(90), reason: raw);
    }
    expect(readDuration('.5'), const FlightDuration(30));
    expect(readDuration('2'), const FlightDuration(120));
    expect(readDuration(' '), FlightDuration.zero);
  });

  test('anything else is no length of time, rather than zero', () {
    for (final raw in ['1h30', '1:75', '1:30:20', '-1.5', '1.234,5', 'x']) {
      expect(readDuration(raw), isNull, reason: raw);
    }
  });

  test('a time of day is read with or without its colon', () {
    for (final raw in ['9:05', '09:05', '0905', '905', '09:05:00']) {
      expect(readTimeOfDay(raw), (hour: 9, minute: 5), reason: raw);
    }
    for (final raw in ['', '24:00', '12:60', '5', '9:5', '9:05 PM', '12345']) {
      expect(readTimeOfDay(raw), isNull, reason: raw);
    }
  });

  test('a day must be in the calendar, in a year written in full', () {
    expect(utcInstantFromParts(2024, 2, 29), UtcInstant.utc(2024, 2, 29));
    expect(utcInstantFromParts(2023, 2, 29), isNull);
    expect(utcInstantFromParts(2026, 13, 1), isNull);
    expect(utcInstantFromParts(26, 1, 1), isNull);
    expect(utcInstantFromParts(2026, 1, 1, hour: 24), isNull);
  });
}
