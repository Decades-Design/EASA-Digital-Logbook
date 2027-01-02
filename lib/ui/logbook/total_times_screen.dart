import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../providers/flight_question_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/adaptive.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'waiting_flights_screen.dart';

/// Says how many of [records] have a total in their file but no block times,
/// and opens [TotalTimesScreen]. Takes no space when there are none.
class TotalTimesOffer extends StatelessWidget {
  const TotalTimesOffer({super.key, required this.records});

  final List<IncompleteFlightRecord> records;

  @override
  Widget build(BuildContext context) {
    final count = records
        .where((record) => record.flight.withSourceTotal != null)
        .length;
    if (count == 0) return const SizedBox.shrink();
    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(builder: (_) => TotalTimesScreen(records: records)),
      ),
      child: NeuRowContent(
        title: 'Use the total times from your file',
        subtitle: count == 1
            ? '1 flight has a total time but no block times.'
            : '$count flights have a total time but no block times.',
        chevron: true,
      ),
    );
  }
}

/// Lets the pilot log the flights nobody has the block times of by the total
/// in their file. Everything is ticked except an entry with wheel times, which
/// may be the block times.
class TotalTimesScreen extends ConsumerWidget {
  const TotalTimesScreen({super.key, required this.records});

  final List<IncompleteFlightRecord> records;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needsTimes =
        ref
            .watch(flightQuestionsProvider)
            .value
            ?.contains(FlightQuestion.blockTimes) ??
        true;
    return WaitingFlightsScreen(
      title: 'Total times',
      intro:
          'Your file has no block times for these flights. Tick the ones to '
          'log with the total time it gives. They then count like any other '
          'flight.'
          '${needsTimes ? ' In your printed logbook their departure and '
                    'arrival times stay empty, unless you add them later.' : ''}',
      records: records,
      change: (flight) => flight.withSourceTotal,
      ticked: (flight) => flight.wheelTimesAsBlockTimes == null,
      untickedNote: (count) =>
          '$count not ticked: ${count == 1 ? 'it has' : 'they have'} wheels off '
          'and on times, which may be your block times. Go back to use those '
          'instead.',
      details: (context, flight) => [
        Text(
          'Total ${flight.sourceTotal!.text}',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
        ),
      ],
      summary: (flights) {
        final minutes = flights.fold(
          0,
          (sum, flight) => sum + flight.recordedTotal!.inMinutes,
        );
        return 'Together: ${FlightDuration(minutes).text}';
      },
      action: (count) => 'Use the total of $count flight(s)',
    );
  }
}
