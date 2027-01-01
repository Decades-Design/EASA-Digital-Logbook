import '../domain/jurisdiction/jurisdiction_profile.dart';
import 'amc1_fcl050_layout.dart';
import 'faa_logbook_sheet.dart';
import 'logbook_sheet.dart';

/// Every printed logbook, by the name a profile's `logbook_layout` gives it.
const Map<String, LogbookSheet<Object?, Object?>> logbookSheets = {
  'easa.amc1_fcl050': amc1Fcl050Sheet,
  'faa.section_61_51': faaLogbookSheet,
};

/// Throws when [profile] names no sheet, or one that doesn't exist: printing
/// another authority's layout instead would be worse than printing none.
LogbookSheet<Object?, Object?> logbookSheetOf(
  ResolvedJurisdictionProfile profile,
) =>
    logbookSheets[profile['logbook_layout']] ??
    (throw ArgumentError.value(
      profile['logbook_layout'],
      'logbook_layout',
      '${profile.id} has no printed logbook under this name',
    ));
