import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/custom_goal_repository.dart';
import '../../domain/experience/experience_goal.dart';
import '../../domain/experience/experience_goal_yaml.dart';
import '../../domain/experience/experience_progress.dart';
import '../../domain/totals/flight_shares.dart';
import '../progress/goal_asset_paths.dart';
import '../widgets/date_format.dart';
import 'aerodrome_providers.dart';
import 'flight_records_providers.dart';
import 'jurisdiction_projection_providers.dart';
import 'pilot_profile_providers.dart';
import 'repository_providers.dart';
import 'simulator_session_providers.dart';

/// Every shipped goal, parsed once. `cache: false`, see
/// `jurisdictionRegistryProvider`'s own note on why.
final experienceGoalsProvider = FutureProvider<List<ExperienceGoal>>(
  (ref) async => [
    for (final yaml in await Future.wait([
      for (final path in goalAssetPaths)
        rootBundle.loadString(path, cache: false),
    ]))
      parseExperienceGoalYaml(yaml),
  ],
);

final customGoalsProvider = StreamProvider<List<CustomGoalRecord>>(
  (ref) => ref.watch(customGoalRepositoryProvider).watchAll(),
);

/// Measures the logbook against the goals of one held jurisdiction. Kept only
/// while a screen uses it: reading a whole logbook under one authority's rules
/// is not cheap, and neither is keeping the result.
final experienceEvaluatorProvider = FutureProvider.autoDispose
    .family<ExperienceEvaluator, String>((ref, jurisdictionId) async {
      final projections = await ref.watch(
        jurisdictionProjectionsProvider.future,
      );
      final flights = await ref.watch(allFlightRecordsProvider.future);
      final sessions = await ref.watch(simulatorSessionsProvider.future);
      final starting = await ref.watch(startingTotalsProvider.future);
      final aerodromes = await ref.watch(aerodromeDirectoryProvider.future);
      final licences = await ref.watch(licencesProvider.future);
      final projection = projections[jurisdictionId];
      return ExperienceEvaluator(
        flights: projection == null
            ? const []
            : projectRecords(flights, projection),
        sessions: [for (final record in sessions) record.session],
        starting: starting,
        aerodromes: aerodromes,
        today: utcToday(),
        licenceLevels: licenceLevels(licences, jurisdictionId),
      );
    });

/// The goals of one jurisdiction that the pilot has not already reached, the
/// licence they are training for first.
final goalProgressProvider = FutureProvider.autoDispose
    .family<List<GoalProgress>, String>((ref, jurisdictionId) async {
      final evaluator = await ref.watch(
        experienceEvaluatorProvider(jurisdictionId).future,
      );
      final goals = await ref.watch(experienceGoalsProvider.future);
      final licences = await ref.watch(licencesProvider.future);
      final ratings = await ref.watch(heldRatingsProvider.future);
      final training = licences
          .where((l) => !l.held && l.jurisdictionId == jurisdictionId)
          .firstOrNull;
      return [
        for (final goal in goalsTowards(
          training?.level,
          goalsInForce(goals, evaluator.today),
        ))
          if (goal.jurisdictionId == jurisdictionId &&
              !goal.isHeldWith(licences, ratings))
            evaluator.evaluate(goal),
      ];
    });
