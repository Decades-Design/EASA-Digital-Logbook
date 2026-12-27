import '../../domain/model/flight_duration.dart';

/// `0:45`, not `00:45`: the hours of a duration are not padded on screen, so
/// it never looks like a time of day. The printed logbook keeps its own
/// format, [FlightDuration.toHoursMinutes].
String formatHoursMinutes(Duration duration) {
  final minutes = duration.inMinutes.abs();
  return '${duration.isNegative ? '-' : ''}${minutes ~/ 60}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';
}

extension FlightDurationText on FlightDuration {
  String get text => formatHoursMinutes(Duration(minutes: inMinutes));
}
