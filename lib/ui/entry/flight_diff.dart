/// A human-readable diff between two versions of a [Flight] — #59's "shows
/// a diff of what will change before saving" requirement for editing a
/// committed entry. Compares every field the entry wizard can actually
/// change; fields it has no question for are identical between [before]
/// and [after] by construction (`preserveWizardBlindSpots`), so diffing all
/// of them rather than a curated subset can't produce a false entry.
library;

import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/second_pilot.dart';
import '../../domain/model/special_operations.dart';
import '../../domain/model/utc_instant.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import 'entry_form_types.dart';
import 'flight_question_text.dart';
import 'widgets/crew/crew_with_other_pilot.dart' show secondPilotLabels;
import 'widgets/special_operations_fields.dart';

class FlightFieldChange {
  const FlightFieldChange(this.label, this.before, this.after);
  final String label;
  final String before;
  final String after;
}

List<FlightFieldChange> diffFlightsForDisplay(
  Flight before,
  Flight after, {
  AppDateFormat dateFormat = AppDateFormat.dayFirstDashes,
}) {
  final changes = <FlightFieldChange>[];

  String utc(UtcInstant? instant) {
    if (instant == null) return '—';
    final time = instant.toIso8601String().substring(11, 16);
    return '${dateFormat.formatInstant(instant)} ${time}Z';
  }

  void add(String label, String beforeValue, String afterValue) {
    if (beforeValue != afterValue) {
      changes.add(FlightFieldChange(label, beforeValue, afterValue));
    }
  }

  add('Never asked', _neverAsked(before), _neverAsked(after));
  add('Route', before.route.join(' → '), after.route.join(' → '));
  if (before.offBlocks == null || after.offBlocks == null) {
    add(
      'Date',
      dateFormat.format(before.logbookDate),
      dateFormat.format(after.logbookDate),
    );
  }
  add('Off-blocks', utc(before.offBlocks), utc(after.offBlocks));
  add('On-blocks', utc(before.onBlocks), utc(after.onBlocks));
  add('Block time', before.blockTime.text, after.blockTime.text);
  add(
    'Own power movement',
    utc(before.ownPowerMovement),
    utc(after.ownPowerMovement),
  );
  add(
    'Flown over',
    _list(before.overflownPoints),
    _list(after.overflownPoints),
  );
  add(
    'Rated for the aircraft',
    _yesNoUnknown(before.capacity.ratedForAircraft),
    _yesNoUnknown(after.capacity.ratedForAircraft),
  );
  add(
    'Time as safety pilot',
    before.capacity.safetyPilotTime?.toHoursMinutes() ?? '—',
    after.capacity.safetyPilotTime?.toHoursMinutes() ?? '—',
  );
  add(
    'Airworthiness',
    airworthinessLabels[before.airworthinessBasis] ?? '—',
    airworthinessLabels[after.airworthinessBasis] ?? '—',
  );
  add(
    'Command authority',
    _yesNo(before.capacity.commandAuthority),
    _yesNo(after.capacity.commandAuthority),
  );
  add(
    'Sole manipulator',
    _yesNo(before.capacity.soleManipulator),
    _yesNo(after.capacity.soleManipulator),
  );
  add(
    'Sole occupant',
    _yesNo(before.capacity.soleOccupant),
    _yesNo(after.capacity.soleOccupant),
  );
  final secondPilot = (_secondPilot(before), _secondPilot(after));
  add('Second pilot required', secondPilot.$1, secondPilot.$2);
  // The same answer again, where that one changed.
  if (secondPilot.$1 == secondPilot.$2) {
    add(
      'Multi-pilot operation',
      _yesNo(before.capacity.multiPilotOperation),
      _yesNo(after.capacity.multiPilotOperation),
    );
  }
  add(
    'Other pilot was safety pilot',
    _yesNo(before.capacity.otherPilotRole == OtherPilotRole.safetyPilot),
    _yesNo(after.capacity.otherPilotRole == OtherPilotRole.safetyPilot),
  );
  add(
    'PICUS claimed',
    _yesNo(before.capacity.picusClaimed),
    _yesNo(after.capacity.picusClaimed),
  );
  add(
    'Acting as instructor',
    _yesNo(before.capacity.actingAsInstructor),
    _yesNo(after.capacity.actingAsInstructor),
  );
  add(
    'Acting as examiner',
    _yesNo(before.capacity.actingAsExaminer),
    _yesNo(after.capacity.actingAsExaminer),
  );
  add(
    "Examiner in a pilot's seat",
    _yesNoUnknown(before.capacity.examinerInPilotSeat),
    _yesNoUnknown(after.capacity.examinerInPilotSeat),
  );
  add(
    'Flying as a student',
    _yesNoUnknown(before.capacity.studentPilot),
    _yesNoUnknown(after.capacity.studentPilot),
  );
  add(
    'Solo endorsement (FAA)',
    _yesNoUnknown(before.capacity.soloEndorsementHeld),
    _yesNoUnknown(after.capacity.soloEndorsementHeld),
  );
  add(
    'Endorsing instructor',
    before.capacity.endorsingInstructorName ?? '—',
    after.capacity.endorsingInstructorName ?? '—',
  );
  add('Purpose', _purposes(before), _purposes(after));
  add(
    'Result',
    before.assessmentResult?.name ?? '—',
    after.assessmentResult?.name ?? '—',
  );
  add(
    'Rating tested',
    before.assessedRating ?? '—',
    after.assessedRating ?? '—',
  );
  add(
    'Instructor aboard',
    before.capacity.instructor?.name ?? '—',
    after.capacity.instructor?.name ?? '—',
  );
  add(
    'Countersignature',
    _countersignature(before.capacity.countersignature),
    _countersignature(after.capacity.countersignature),
  );
  add('Other pilot', before.otherPilotName ?? '—', after.otherPilotName ?? '—');
  add(
    'Carrying passengers',
    _yesNo(before.carryingPassengers),
    _yesNo(after.carryingPassengers),
  );
  add(
    'Take-offs (day/night)',
    '${before.takeoffs.dayFullStop + before.takeoffs.dayTouchAndGo}/'
        '${before.takeoffs.nightFullStop + before.takeoffs.nightTouchAndGo}',
    '${after.takeoffs.dayFullStop + after.takeoffs.dayTouchAndGo}/'
        '${after.takeoffs.nightFullStop + after.takeoffs.nightTouchAndGo}',
  );
  add(
    'Landings (day/night)',
    '${before.landings.dayFullStop + before.landings.dayTouchAndGo}/'
        '${before.landings.nightFullStop + before.landings.nightTouchAndGo}',
    '${after.landings.dayFullStop + after.landings.dayTouchAndGo}/'
        '${after.landings.nightFullStop + after.landings.nightTouchAndGo}',
  );
  add(
    'Touch-and-go landings (day/night)',
    '${before.landings.dayTouchAndGo}/${before.landings.nightTouchAndGo}',
    '${after.landings.dayTouchAndGo}/${after.landings.nightTouchAndGo}',
  );
  add(
    'Full stops confirmed',
    _yesNo(before.landingTypesRecorded),
    _yesNo(after.landingTypesRecorded),
  );
  add(
    'FAA night currency (take-offs/landings)',
    _nightCurrency(before),
    _nightCurrency(after),
  );
  add(
    'Pre-planned navigation',
    _yesNo(before.prePlannedNavigation),
    _yesNo(after.prePlannedNavigation),
  );
  add(
    'Route sectors',
    '${before.routeSectors ?? '—'}',
    '${after.routeSectors ?? '—'}',
  );
  final (was, now) = (before.special, after.special);
  add('Glider tows', _count(was.sailplaneTows), _count(now.sailplaneTows));
  add('Simulated tows', _count(was.simulatedTows), _count(now.simulatedTows));
  add(
    'Qualified tow pilot aboard',
    _yesNoUnknown(was.qualifiedTowPilotAboard),
    _yesNoUnknown(now.qualifiedTowPilotAboard),
  );
  add('Banner tows', _count(was.bannerTows), _count(now.bannerTows));
  add('Launched by', _launch(was.launchMethod), _launch(now.launchMethod));
  add(
    'Mountain landings',
    _count(was.mountainLandings),
    _count(now.mountainLandings),
  );
  add(
    'On water (take-offs/landings)',
    '${_count(was.waterTakeoffs)}/${_count(was.waterLandings)}',
    '${_count(now.waterTakeoffs)}/${_count(now.waterLandings)}',
  );
  add(
    'Night time recorded',
    before.recordedNight?.toHoursMinutes() ?? '—',
    after.recordedNight?.toHoursMinutes() ?? '—',
  );
  add(
    'IFR time',
    before.ifrTime?.toHoursMinutes() ?? '—',
    after.ifrTime?.toHoursMinutes() ?? '—',
  );
  add(
    'IFR flight plan filed',
    _yesNo(before.ifrFlightPlanFiled),
    _yesNo(after.ifrFlightPlanFiled),
  );
  add(
    'Actual instrument',
    before.actualInstrumentTime.text,
    after.actualInstrumentTime.text,
  );
  add(
    'Simulated instrument',
    before.simulatedInstrumentTime.text,
    after.simulatedInstrumentTime.text,
  );
  add('Approaches', _approaches(before), _approaches(after));
  add(
    'Holding procedures',
    '${before.holdingProceduresCount}',
    '${after.holdingProceduresCount}',
  );
  add(
    'Tracking performed',
    _yesNo(before.trackingPerformed),
    _yesNo(after.trackingPerformed),
  );
  add(
    'Remarks',
    before.remarks.isEmpty ? '—' : before.remarks,
    after.remarks.isEmpty ? '—' : after.remarks,
  );

  return changes;
}

/// What the flight itself says, whatever its aircraft needs.
String _secondPilot(Flight flight) {
  final answer = secondPilotIn(
    secondPilotFactsOf(flight.capacity),
    otherInCommand: !flight.capacity.commandAuthority,
    aircraftNeedsTwo: false,
  );
  return secondPilotLabels[answer] ?? '—';
}

String _neverAsked(Flight flight) => _list([
  for (final question in FlightQuestion.values)
    if (flight.notAsked.contains(question)) questionLabels[question]!,
]);

String _yesNo(bool value) => value ? 'Yes' : 'No';

String _yesNoUnknown(bool? value) => value == null ? '—' : _yesNo(value);

String _count(int? value) => value == null ? '—' : '$value';

String _launch(LaunchMethod? method) =>
    method == null ? '—' : launchMethodLabel(method);

String _list(List<String> values) => values.isEmpty ? '—' : values.join(', ');

String _nightCurrency(Flight flight) {
  final (takeoffs, landings) = (
    flight.nightCurrencyTakeoffs,
    flight.nightCurrencyLandings,
  );
  return takeoffs == null && landings == null
      ? '—'
      : '${takeoffs ?? '—'}/${landings ?? '—'}';
}

String _approaches(Flight flight) => _list([
  for (final a in flight.approaches)
    '${a.count}x ${a.type.name.toUpperCase()} ${a.runway} ${a.aerodromeIcao}'
        '${switch (a.flownOnInstruments) {
          true => ' on instruments',
          false => ' visually',
          null => '',
        }}',
]);

String _purposes(Flight flight) {
  final names = purposesOfEvents(flight.alternativeComplianceEvents);
  return names.isEmpty ? '—' : names.join(', ');
}

String _countersignature(Countersignature? c) => switch (c?.status) {
  null => '—',
  CountersignatureStatus.pending => 'Pending',
  CountersignatureStatus.signed => 'Signed',
  CountersignatureStatus.refused => 'Refused',
};
