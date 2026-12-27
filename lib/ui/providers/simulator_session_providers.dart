import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/simulator_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import 'repository_providers.dart';

/// Every saved simulator, active and archived alike.
final simulatorsProvider = StreamProvider<List<SimulatorRecord>>(
  (ref) => ref.watch(simulatorRepositoryProvider).watchAll(),
);

/// Every simulator session, newest first. Kept apart from the flight providers,
/// none of which may count one.
final simulatorSessionsProvider = StreamProvider<List<SimulatorSessionRecord>>(
  (ref) => ref.watch(simulatorSessionRepositoryProvider).watchAll(),
);

/// Exported sessions that were deleted, which nothing else may count.
final deletedSessionsProvider = StreamProvider<List<SimulatorSessionRecord>>(
  (ref) => ref.watch(simulatorSessionRepositoryProvider).watchRemoved(),
);

/// The changes to one session since it was exported. Invalidate after one.
final sessionRevisionsProvider = FutureProvider.autoDispose
    .family<List<SessionRevision>, String>(
      (ref, id) => ref.watch(simulatorSessionRepositoryProvider).revisions(id),
    );
