import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/held_rating.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/repository/flight_read_repository.dart';
import 'flight_records_providers.dart';
import 'jurisdiction_providers.dart';
import 'pilot_profile_providers.dart';

/// What the flight form asks this pilot: the questions of every licence they
/// hold, are training for or plan. All of them while no licence is on file,
/// because nothing says yet which will be needed.
final flightQuestionsProvider = FutureProvider<Set<FlightQuestion>>((
  ref,
) async {
  final licences = await ref.watch(licencesProvider.future);
  if (licences.isEmpty) return FlightQuestion.values.toSet();
  final registry = await ref.watch(jurisdictionRegistryProvider.future);
  final ratings = await ref.watch(heldRatingsProvider.future);
  return {
    for (final licence in licences)
      ...registry.resolve(licence.jurisdictionId).questions,
    // Flying by instruments counts towards later licences for life
    // (`FCL.510.A(b)(4)`, `§61.159(a)(5)`) and nobody can say afterwards how
    // much it was, so those who are likely to need it are asked either way.
    if (ratings.any((r) => r.kind == HeldRatingKind.instrumentRating) ||
        licences.any(
          (licence) => const {
            LicenceLevel.cpl,
            LicenceLevel.mpl,
            LicenceLevel.atpl,
          }.contains(licence.level),
        ))
      FlightQuestion.instrumentTime,
  };
});

/// Flights entered before a licence was added, by the question of that licence
/// they were never asked. Empty for a pilot with nothing to answer.
final openFlightQuestionsProvider =
    Provider<Map<FlightQuestion, List<FlightRecord>>>((ref) {
      final asked = ref.watch(flightQuestionsProvider).value ?? const {};
      final records = ref.watch(allFlightRecordsProvider).value ?? const [];
      final today = CalendarDate.fromUtcInstant(
        UtcInstant.fromDateTime(DateTime.now().toUtc()),
      );
      final open = <FlightQuestion, List<FlightRecord>>{};
      for (final record in records) {
        for (final question in openQuestions(
          record.flight,
          asked: asked,
          today: today,
        )) {
          (open[question] ??= []).add(record);
        }
      }
      return {
        for (final question in FlightQuestion.values) question: ?open[question],
      };
    });
