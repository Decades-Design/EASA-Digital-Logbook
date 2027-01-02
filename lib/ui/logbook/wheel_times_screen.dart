import 'package:flutter/material.dart';

import '../../domain/model/flight_duration.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../theme/app_colors.dart';
import '../widgets/neu.dart';
import 'waiting_flights_screen.dart';
import '../widgets/adaptive.dart';

/// Says how many of [records] have wheel times but no block times, and opens
/// [WheelTimesScreen]. Takes no space when there are none.
class WheelTimesOffer extends StatelessWidget {
  const WheelTimesOffer({super.key, required this.records});

  final List<IncompleteFlightRecord> records;

  @override
  Widget build(BuildContext context) {
    final count = records
        .where((record) => record.flight.wheelTimesAsBlockTimes != null)
        .length;
    if (count == 0) return const SizedBox.shrink();
    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(builder: (_) => WheelTimesScreen(records: records)),
      ),
      child: NeuRowContent(
        title: 'Use wheel times as block times',
        subtitle: count == 1
            ? '1 flight has wheels off and on times but no block times.'
            : '$count flights have wheels off and on times but no block '
                  'times.',
        chevron: true,
      ),
    );
  }
}

/// Lets the pilot choose which entries logged their block times as wheel
/// times, and switches those. Everything is ticked except an entry whose
/// imported total says its wheel times are what they claim to be.
class WheelTimesScreen extends StatelessWidget {
  const WheelTimesScreen({super.key, required this.records});

  final List<IncompleteFlightRecord> records;

  static String _time(UtcInstant instant) {
    final time = instant.asUtcDateTime;
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}Z';
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return WaitingFlightsScreen(
      title: 'Wheel times',
      intro:
          'Tick the flights where you logged your block times as wheels off '
          'and on. Those times become the block times, and the air times are '
          'left empty.',
      records: records,
      change: (flight) => flight.wheelTimesAsBlockTimes,
      ticked: (flight) => !flight.wheelTimesDisagreeWithTotal,
      untickedNote: (count) =>
          '$count not ticked: the total in your import does not match the '
          'wheel times, so they may really be air time.',
      details: (context, flight) {
        final (off, on) = (flight.takeoff!, flight.landing!);
        final total = flight.sourceTotal;
        return [
          Text(
            '${_time(off)}–${_time(on)} · '
            '${FlightDuration(on.minutesSince(off)).toHoursMinutes()}',
            style: small?.copyWith(color: context.inkTiers.muted),
          ),
          if (total != null && flight.wheelTimesDisagreeWithTotal)
            Text(
              'Imported total: ${total.toHoursMinutes()}',
              style: small?.copyWith(
                color: context.semanticColors.currencyWarning,
              ),
            ),
        ];
      },
      action: (count) => 'Switch $count flight(s)',
    );
  }
}
