import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/primitives/default_primitives.dart';
import '../../domain/projection/jurisdiction_projection.dart';
import '../../domain/repository/export_record_repository.dart';
import '../../export/logbook_export_plan.dart';
import '../../export/logbook_sheet.dart';
import '../../export/logbook_sheets.dart';
import 'aerodrome_providers.dart';
import 'jurisdiction_providers.dart';
import 'pilot_profile_providers.dart';
import 'repository_providers.dart';
import 'simulator_session_providers.dart';

/// One authority's projection, whether or not the pilot holds its licence. An
/// export is written by that authority's rules whoever asks for it, while
/// `jurisdictionProjectionsProvider` only has the licences held, which would
/// leave a pilot who has entered none unable to export at all.
final authorityProjectionProvider =
    FutureProvider.family<JurisdictionProjection, String>(
      (ref, jurisdictionId) async => JurisdictionProjection(
        registry: await ref.watch(jurisdictionRegistryProvider.future),
        primitives: defaultPrimitives,
        aerodromes: await ref.watch(aerodromeDirectoryProvider.future),
        jurisdictionId: jurisdictionId,
      ),
    );

final easaProjectionProvider = authorityProjectionProvider('eu.easa.part-fcl');

/// The printed logbook an authority's profile names.
final logbookSheetProvider =
    FutureProvider.family<LogbookSheet<Object?, Object?>, String>(
      (ref, jurisdictionId) async => logbookSheetOf(
        (await ref.watch(
          jurisdictionRegistryProvider.future,
        )).resolve(jurisdictionId),
      ),
    );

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

/// Earlier exports in one format that share a date with the given range.
final overlappingExportsProvider = FutureProvider.autoDispose
    .family<
      List<ExportRecord>,
      ({String format, CalendarDate from, CalendarDate to})
    >(
      (ref, export) => ref
          .watch(exportRecordRepositoryProvider)
          .findOverlapping(
            format: export.format,
            from: export.from,
            to: export.to,
          ),
    );
