import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../data/repositories/csv_mapping_profile_repository.dart';
import '../../data/repositories/custom_aerodrome_repository.dart';
import '../../data/repositories/custom_goal_repository.dart';
import '../../data/repositories/export_record_repository_drift.dart';
import '../../data/repositories/export_sealing_coordinator_drift.dart';
import '../../data/repositories/flight_read_repository_drift.dart';
import '../../data/repositories/flight_repository_drift.dart';
import '../../data/repositories/held_aircraft_qualification_repository.dart';
import '../../data/repositories/held_rating_repository.dart';
import '../../data/repositories/holder_address_repository.dart';
import '../../data/repositories/licence_repository.dart';
import '../../data/repositories/medical_certificate_repository.dart';
import '../../data/repositories/pilot_profile_repository.dart';
import '../../data/repositories/simulator_repository.dart';
import '../../data/repositories/simulator_session_repository_drift.dart';
import '../../data/repositories/starting_totals_repository.dart';
import '../../domain/repository/export_record_repository.dart';
import '../../domain/repository/export_sealing_coordinator.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/repository/flight_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import 'database_provider.dart';

/// Repository providers (#56) — each just closes over [databaseProvider];
/// see `database_provider.dart`'s dartdoc for the conventions these follow.

final flightRepositoryProvider = Provider<FlightRepository>(
  (ref) => DriftFlightRepository(ref.watch(databaseProvider)),
);

final flightReadRepositoryProvider = Provider<FlightReadRepository>(
  (ref) => DriftFlightReadRepository(ref.watch(databaseProvider)),
);

final simulatorSessionRepositoryProvider = Provider<SimulatorSessionRepository>(
  (ref) => DriftSimulatorSessionRepository(ref.watch(databaseProvider)),
);

final simulatorRepositoryProvider = Provider<SimulatorRepository>(
  (ref) => SimulatorRepository(
    ref.watch(databaseProvider),
    ref.watch(simulatorSessionRepositoryProvider),
  ),
);

final aircraftRepositoryProvider = Provider<AircraftRepository>(
  (ref) => AircraftRepository(ref.watch(databaseProvider)),
);

final pilotProfileRepositoryProvider = Provider<PilotProfileRepository>(
  (ref) => PilotProfileRepository(ref.watch(databaseProvider)),
);

final holderAddressRepositoryProvider = Provider<HolderAddressRepository>(
  (ref) => HolderAddressRepository(ref.watch(databaseProvider)),
);

final startingTotalsRepositoryProvider = Provider<StartingTotalsRepository>(
  (ref) => StartingTotalsRepository(ref.watch(databaseProvider)),
);

final licenceRepositoryProvider = Provider<LicenceRepository>(
  (ref) => LicenceRepository(ref.watch(databaseProvider)),
);

final heldRatingRepositoryProvider = Provider<HeldRatingRepository>(
  (ref) => HeldRatingRepository(ref.watch(databaseProvider)),
);

final heldAircraftQualificationRepositoryProvider =
    Provider<HeldAircraftQualificationRepository>(
      (ref) => HeldAircraftQualificationRepository(ref.watch(databaseProvider)),
    );

final medicalCertificateRepositoryProvider =
    Provider<MedicalCertificateRepository>(
      (ref) => MedicalCertificateRepository(ref.watch(databaseProvider)),
    );

final customAerodromeRepositoryProvider = Provider<CustomAerodromeRepository>(
  (ref) => CustomAerodromeRepository(ref.watch(databaseProvider)),
);

final exportRecordRepositoryProvider = Provider<ExportRecordRepository>(
  (ref) => DriftExportRecordRepository(ref.watch(databaseProvider)),
);

final exportSealingCoordinatorProvider = Provider<ExportSealingCoordinator>(
  (ref) => DriftExportSealingCoordinator(
    ref.watch(databaseProvider),
    ref.watch(exportRecordRepositoryProvider),
    ref.watch(flightRepositoryProvider),
    ref.watch(simulatorSessionRepositoryProvider),
  ),
);

final csvMappingProfileRepositoryProvider =
    Provider<CsvMappingProfileRepository>(
      (ref) => CsvMappingProfileRepository(ref.watch(databaseProvider)),
    );

final customGoalRepositoryProvider = Provider<CustomGoalRepository>(
  (ref) => CustomGoalRepository(ref.watch(databaseProvider)),
);
