import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/primitives/default_primitives.dart';
import '../../domain/projection/jurisdiction_projection.dart';
import '../../domain/repository/export_record_repository.dart';
import '../../export/amc1_fcl050_export_plan.dart';
import 'aerodrome_providers.dart';
import 'jurisdiction_providers.dart';
import 'pilot_profile_providers.dart';
import 'repository_providers.dart';
import 'simulator_session_providers.dart';

/// The EASA projection, unconditionally — mirrors
/// `foreflight_export_providers.dart`'s `faaProjectionProvider` exactly,
/// same reasoning: the AMC1 FCL.050 export is EASA-shaped regardless of
/// which licence the pilot actually holds primarily, and
/// `jurisdictionProjectionsProvider` only builds projections for
/// jurisdictions backed by a held rating, which would leave a pilot with
/// no EASA rating unable to export at all.
final easaProjectionProvider = FutureProvider<JurisdictionProjection>((
  ref,
) async {
  final registry = await ref.watch(jurisdictionRegistryProvider.future);
  final aerodromes = await ref.watch(aerodromeDirectoryProvider.future);
  return JurisdictionProjection(
    registry: registry,
    primitives: defaultPrimitives,
    aerodromes: aerodromes,
    jurisdictionId: 'eu.easa.part-fcl',
  );
});

const amc1Fcl050ExportFormatLabel = 'AMC1 FCL.050';

/// The dates "all dates" covers. Read afresh each time the export screen opens.
final flightDateSpanProvider =
    FutureProvider.autoDispose<({CalendarDate from, CalendarDate to})?>(
      (ref) async => flightDateSpan(
        flightReadRepository: ref.watch(flightReadRepositoryProvider),
        projection: await ref.watch(easaProjectionProvider.future),
        sessions: await ref.watch(simulatorSessionsProvider.future),
        startingTotals: await ref.watch(startingTotalsProvider.future),
      ),
    );

/// Earlier exports of this sheet that share a date with the given range.
final overlappingExportsProvider = FutureProvider.autoDispose
    .family<List<ExportRecord>, ({CalendarDate from, CalendarDate to})>(
      (ref, range) => ref
          .watch(exportRecordRepositoryProvider)
          .findOverlapping(
            format: amc1Fcl050ExportFormatLabel,
            from: range.from,
            to: range.to,
          ),
    );
