import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/export_record_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/export_sealing_coordinator_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/repository/export_record_repository.dart';

/// Commits a flight the way the app does: by exporting it.
Future<void> exportFlight(AppDatabase db, String flightId) =>
    DriftExportSealingCoordinator(
      db,
      DriftExportRecordRepository(db),
      DriftFlightRepository(db),
      DriftSimulatorSessionRepository(db),
    ).recordExportAndSeal(
      format: amc1Fcl050ExportFormatLabel,
      from: const CalendarDate(2026, 6, 1),
      to: const CalendarDate(2026, 6, 1),
      draftFlightIds: [flightId],
    );
