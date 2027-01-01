import 'logbook_export_providers.dart';

/// The FAA projection, unconditionally — #70's own instruction ("Derived
/// values computed via the FAA projection, since ForeFlight is FAA-shaped")
/// applies regardless of which licence the pilot actually holds.
/// See [authorityProjectionProvider].
final faaProjectionProvider = authorityProjectionProvider('us.faa.part61');
