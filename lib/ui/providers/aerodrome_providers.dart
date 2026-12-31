import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/aerodromes/world_map.dart';
import '../../domain/model/aerodrome_directory.dart';

/// The bundled OurAirports dataset, loaded once. `cache: false` — see
/// `jurisdiction_registry_provider.dart`'s note on why.
final aerodromeDirectoryProvider = FutureProvider<AerodromeDirectory>((
  ref,
) async {
  final csv = await rootBundle.loadString(
    'assets/aerodromes/airports.csv',
    cache: false,
  );
  return AerodromeDirectory.fromOurAirportsCsv(csv);
});

/// The map the aerodromes are drawn on, read once.
final worldMapProvider = FutureProvider<WorldMap>((ref) async {
  final bytes = await rootBundle.load('assets/map/world.bin');
  return WorldMap(Uint8List.sublistView(bytes));
});
