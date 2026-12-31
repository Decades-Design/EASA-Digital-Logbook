import 'dart:io';

import 'package:csv/csv.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';

/// Cuts a downloaded OurAirports `airports.csv` down to the rows and columns
/// the app reads, for `assets/aerodromes/airports.csv` (issue #106). What it
/// keeps is [parseOurAirportsCsv]'s own answer, so the two cannot disagree, and
/// every ICAO code that the output already had.
///
///     dart run tool/slim_aerodromes.dart <downloaded.csv> assets/aerodromes/airports.csv
void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('Usage: slim_aerodromes.dart <downloaded.csv> <output.csv>');
    exitCode = 64;
    return;
  }
  final kept = parseOurAirportsCsv(File(args[0]).readAsStringSync());
  final codes = {for (final aerodrome in kept) aerodrome.icaoCode};
  final iataCodes = {for (final aerodrome in kept) aerodrome.iataCode};
  // A code that has since been withdrawn or changed may be in an old flight.
  final output = File(args[1]);
  if (output.existsSync()) {
    kept.addAll([
      for (final old in parseOurAirportsCsv(output.readAsStringSync()))
        if (old.icaoCode != null && !codes.contains(old.icaoCode))
          // Its IATA code may belong to the airport that replaced it.
          iataCodes.contains(old.iataCode) ? old.copyWith(iataCode: null) : old,
    ]);
  }
  final csv = Csv(lineDelimiter: '\n').encode([
    [
      'icao_code',
      'iata_code',
      'name',
      'latitude_deg',
      'longitude_deg',
      'elevation_ft',
      'iso_country',
    ],
    for (final aerodrome in kept)
      [
        aerodrome.icaoCode ?? '',
        aerodrome.iataCode ?? '',
        aerodrome.name,
        aerodrome.position.latitude,
        aerodrome.position.longitude,
        aerodrome.elevationFt ?? '',
        aerodrome.isoCountry ?? '',
      ],
  ]);
  output.writeAsStringSync('$csv\n');
  stdout.writeln('Kept ${kept.length} aerodromes.');
}
