import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/fstd.dart';
import '../model/simulator_session.dart';

part 'simulator_credit.freezed.dart';

/// Which simulator sessions a requirement counts as well as flights. A
/// requirement without one counts flights only.
@freezed
abstract class SimulatorCredit with _$SimulatorCredit {
  const SimulatorCredit._();

  const factory SimulatorCredit({
    /// The rule's own: a device counts by how this authority qualified it,
    /// whatever another one says about it.
    required String jurisdictionId,
    required Set<FstdQualificationLevel> levels,

    /// Counts sessions and no flights, for a rule that treats the two
    /// differently.
    @Default(false) bool only,

    /// `§61.57(a)(3)(i)`.
    @Default(false) bool approvedForLandings,

    /// `§61.57(a)(3)(ii)`: used in an approved course at a training centre.
    @Default(false) bool approvedCourse,

    /// `§61.57(a)(1)(i)`.
    @Default(false) bool soleManipulator,
  }) = _SimulatorCredit;

  /// Whether [session] is one that counts. Null when a fact that decides it
  /// was never recorded, and nothing recorded rules it out.
  bool? accepts(SimulatorSession session) {
    if (session.role != SessionRole.pilot) return false;
    final qualification = session.device.qualifications[jurisdictionId];
    // The pilot said this authority has not qualified the device, which is an
    // answer, unlike a level nobody gave.
    if (qualification?.qualified == false) return false;
    final level = qualification?.level;
    // With no entry for this authority, nobody was asked.
    final answers = [
      level == null ? null : levels.contains(level),
      if (approvedForLandings) qualification?.approvedForLandings,
      if (approvedCourse) session.approvedCourse,
      if (soleManipulator) session.soleManipulator,
    ];
    if (answers.contains(false)) return false;
    return answers.contains(null) ? null : true;
  }
}
