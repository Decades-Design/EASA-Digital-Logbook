import 'package:flutter/material.dart';

import '../../domain/repository/flight_read_repository.dart';
import 'new_flight_screen.dart';
import '../widgets/adaptive.dart';
import '../widgets/app_sheet.dart';

/// #65: "reachable in one or two taps from the flight detail and from the
/// list" — the single entry point both call. Opens straight into
/// [NewFlightScreen.duplicate] when reversing the route wouldn't produce
/// anything different — a single-aerodrome route, or a round trip already
/// shaped `[A, B, A]`, whose reverse is the identical sequence; offers a
/// same-route/return-leg choice only when reversing genuinely names a
/// different route (e.g. a one-way `[A, B]`).
Future<void> showDuplicateFlightMenu(
  BuildContext context,
  FlightRecord record,
) async {
  if (!reversingChangesRoute(record)) {
    openRepeatedFlight(context, record);
    return;
  }

  final reversed = await showAppSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('Repeat'),
            subtitle: Text(record.flight.route.join(' → ')),
            onTap: () => Navigator.of(context).pop(false),
          ),
          ListTile(
            title: const Text('Repeat reversed'),
            subtitle: Text(record.flight.route.reversed.join(' → ')),
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ),
  );
  if (reversed == null || !context.mounted) return;

  openRepeatedFlight(context, record, reversed: reversed);
}

/// Opens a new entry pre-filled from [record], with the route the other way
/// round when [reversed].
void openRepeatedFlight(
  BuildContext context,
  FlightRecord record, {
  bool reversed = false,
}) {
  Navigator.of(context).push<void>(
    AppPageRoute(
      builder: (_) => NewFlightScreen.duplicate(
        record: record,
        reverseRouteOnDuplicate: reversed,
      ),
    ),
  );
}

/// False for a round trip shaped `[A, B, A]`, or a single aerodrome.
bool reversingChangesRoute(FlightRecord record) {
  final route = record.flight.route;
  return !_sameRoute(route, route.reversed.toList());
}

bool _sameRoute(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
