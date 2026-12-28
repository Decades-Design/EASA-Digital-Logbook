import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/calendar_date.dart';

part 'custom_goal.freezed.dart';

/// A target the pilot set for themselves (#86), such as 100 hours in one type
/// for an insurer. Its progress is worked out from the logbook, never stored.
@freezed
abstract class CustomGoal with _$CustomGoal {
  const factory CustomGoal({
    required String title,

    /// What is counted: one of `customGoalMeasures`, or with a [jurisdictionId]
    /// a quantity of that authority's projection.
    required String measure,

    /// Whose rules [measure] is read under. Null for one that is the same under
    /// all of them.
    String? jurisdictionId,

    /// In minutes for time, and otherwise a number.
    required int target,

    /// As `aircraftTypeLabel` gives it. Null for any aircraft.
    String? aircraftType,

    /// The first day that counts. Null for everything ever flown.
    CalendarDate? from,

    /// The last day that counts, and the date to be done by.
    CalendarDate? by,
  }) = _CustomGoal;
}
