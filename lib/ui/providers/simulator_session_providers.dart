import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/simulator_session_repository_drift.dart';
import '../../domain/repository/simulator_session_repository.dart';
import 'database_provider.dart';

final simulatorSessionRepositoryProvider = Provider<SimulatorSessionRepository>(
  (ref) => DriftSimulatorSessionRepository(ref.watch(databaseProvider)),
);

/// Every simulator session in the logbook, newest first.
final simulatorSessionRecordsProvider =
    StreamProvider<List<SimulatorSessionRecord>>(
      (ref) => ref.watch(simulatorSessionRepositoryProvider).watchAll(),
    );
