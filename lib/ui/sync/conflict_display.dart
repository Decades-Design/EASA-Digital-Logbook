import '../../data/sync/conflict_entries.dart';
import '../../data/sync/logbook_records.dart';
import '../../data/sync/sync_engine.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../entry/flight_diff.dart';
import '../jurisdiction_display.dart';
import '../simulator/session_display.dart';
import '../widgets/date_format.dart';

/// Two versions of a record, in words. In [differences], `before` is this
/// device's and `after` the online one.
class ConflictView {
  const ConflictView({
    required this.kind,
    required this.name,
    required this.differences,
  });

  /// What it is, such as "Flight".
  final String kind;

  /// Which one, such as its date and route. Can be empty.
  final String name;

  /// Empty where a side deleted it.
  final List<FlightFieldChange> differences;
}

const conflictKinds = {
  'licences': 'Licence',
  'pilot_profile': 'Your details',
  'holder_addresses': 'Address',
  'medical_certificates': 'Medical',
  'held_aircraft_qualifications': 'Aircraft qualification',
  'held_ratings': 'Rating',
  'custom_aerodromes': 'Aerodrome',
  'aircraft': 'Aircraft',
  'simulators': 'Simulator',
  'incomplete_flights': 'Flight needing information',
  'starting_totals': 'Starting totals',
  'simulator_sessions': 'Simulator session',
  'flights': 'Flight',
};

/// Where the column's own name doesn't say it well.
const _labels = {
  'number': 'Licence number',
  'based_on_jurisdiction_id': 'Based on the licence of',
  'held_higher_licence': 'Held a higher licence before',
  'home_base_icao': 'Home base',
  'holder_name': 'Name',
  'primary_licence_number': 'Licence number',
  'from_date': 'From',
  'to_date': 'Until',
  'jurisdiction_id': 'Authority',
  'certificate_class': 'Class',
  'previous_expiry_date': 'Previous expiry',
  'single_pilot_commercial_passengers':
      'Single-pilot commercial flights with passengers',
  'signatory_name': 'Signed by',
  'signatory_credential_number': 'Signatory’s number',
  'language_proficiency_level': 'Language level',
  'icao_code': 'ICAO code',
  'iata_code': 'IATA code',
  'elevation_ft': 'Elevation in feet',
  'iso_country': 'Country',
  'icao_type_designator': 'ICAO type',
  'requires_multi_crew': 'Needs a multi-pilot crew',
  'type_rating_designator': 'Type rating',
  'aircraft_qualification_jurisdictions': 'Qualifications checked for',
  'aircraft_required_qualifications': 'Qualifications needed',
  'import_batch_id': 'Import it came from',
  'sealed_by_export_id': 'Export it was part of',
  'committed_at': 'Exported',
  'saved_at': 'Saved',
  'up_to_date': 'Up to',
  'total_minutes': 'Total time',
  'solo_minutes': 'Solo time',
  'simulator_minutes': 'Simulator time',
  'landings_day': 'Landings by day',
  'landings_night': 'Landings at night',
  'starting_total_figures': 'Time by authority',
  'aircraft_id': 'Aircraft',
};

ConflictView describeConflict(
  SyncConflict conflict,
  ConflictEntries entries, {
  required Map<String, String> registrations,
  required AppDateFormat dateFormat,
}) {
  final kind = conflict.key.kind;
  final (mine, online) = (conflict.mine, conflict.online);
  final some = mine ?? online ?? const <String, Object?>{};
  final deleted =
      ConflictEntries.isDeleted(mine) || ConflictEntries.isDeleted(online);

  List<FlightFieldChange> differences() {
    if (kind == 'flights') {
      String aircraft(RecordContent of) =>
          registrations[of['aircraft_id']] ?? 'not known';
      final changes = [
        if (mine!['aircraft_id'] != online!['aircraft_id'])
          FlightFieldChange('Aircraft', aircraft(mine), aircraft(online)),
        ...diffFlightsForDisplay(
          entries.flight(conflict.key, mine, registration: aircraft(mine)),
          entries.flight(conflict.key, online, registration: aircraft(online)),
          dateFormat: dateFormat,
        ),
      ];
      if (changes.isNotEmpty) return changes;
    }
    if (kind == 'simulator_sessions') {
      final changes = diffSessionsForDisplay(
        entries.session(mine!),
        entries.session(online!),
        dateFormat,
      );
      if (changes.isNotEmpty) return changes;
    }
    return _differences(conflict, entries, dateFormat);
  }

  String text(String column) => some[column] as String? ?? '';
  String date(String column) => _date(text(column), dateFormat) ?? '';
  String authority() =>
      jurisdictionShortLabels[some['jurisdiction_id'] ?? conflict.key.id] ?? '';

  return ConflictView(
    kind: conflictKinds[kind] ?? _words(kind),
    name: switch (kind) {
      'flights' => () {
        final flight = entries.flight(conflict.key, some, registration: '');
        return '${dateFormat.format(flight.logbookDate)}, '
            '${flight.route.join(' → ')}';
      }(),
      'simulator_sessions' => () {
        final session = entries.session(some);
        return '${dateFormat.format(session.date)}, ${sessionTitle(session)}';
      }(),
      'licences' => authority(),
      'aircraft' => text('registration'),
      'custom_aerodromes' => text('icao_code'),
      'medical_certificates' => [
        authority(),
        date('issue_date'),
      ].where((part) => part.isNotEmpty).join(', '),
      'held_ratings' => [
        authority(),
        _words(text('kind')),
        text('designator'),
      ].where((part) => part.isNotEmpty).join(' '),
      'held_aircraft_qualifications' =>
        '${authority()} ${_words(text('qualification'))}',
      'simulators' =>
        '${ConflictEntries.document(some['device'])['name'] ?? ''}',
      _ => '',
    },
    differences: deleted ? const [] : differences(),
  );
}

List<FlightFieldChange> _differences(
  SyncConflict conflict,
  ConflictEntries entries,
  AppDateFormat dateFormat,
) {
  final kind = conflict.key.kind;
  final (mine, online) = (conflict.mine!, conflict.online!);

  String say(String column, Object? value) => switch (value) {
    // Left out where it is the usual value.
    null when entries.isYesOrNo(kind, column) => 'No',
    null => '—',
    final int answer when entries.isYesOrNo(kind, column) =>
      answer == 1 ? 'Yes' : 'No',
    final int minutes when column.endsWith('minutes') =>
      '${minutes ~/ 60}:${'${minutes % 60}'.padLeft(2, '0')}',
    final int time when column.endsWith('_at') => dateFormat.format(
      localToday(DateTime.fromMillisecondsSinceEpoch(time, isUtc: true)),
    ),
    final List<Object?> rows => [
      for (final row in rows)
        (row! as Map).entries
            .where((e) => e.key != 'id')
            .map((e) => say('${e.key}', e.value))
            .join(' '),
    ].join(', '),
    final String text =>
      jurisdictionShortLabels[text] ??
          _date(text, dateFormat) ??
          (RegExp(r'^[a-z]+([A-Z][a-z]+)+$').hasMatch(text)
              ? _words(text)
              : text),
    _ => '$value',
  };

  final changes = <FlightFieldChange>[];
  void compare(String prefix, RecordContent a, RecordContent b) {
    for (final column in {...a.keys, ...b.keys}) {
      final (left, right) = (a[column], b[column]);
      if (canonicalJson(left) == canonicalJson(right)) continue;
      // Kept as one document.
      if (prefix.isEmpty && (column == 'device' || column == 'entry')) {
        final (was, now) = (
          ConflictEntries.document(left),
          ConflictEntries.document(right),
        );
        compare('', was, now);
        continue;
      }
      if (left is Map || right is Map) {
        compare(
          '$prefix${_words(column)}: ',
          {...?_map(left)},
          {...?_map(right)},
        );
        continue;
      }
      // Two ids mean nothing to a pilot.
      if (column.endsWith('_id') && column != 'jurisdiction_id') {
        changes.add(
          FlightFieldChange(
            _labels[column] ?? _words(column),
            'As on this device',
            'As online',
          ),
        );
        continue;
      }
      final (before, after) = (say(column, left), say(column, right));
      changes.add(
        FlightFieldChange(
          '$prefix${_labels[column] ?? _words(column)}',
          before,
          after,
        ),
      );
    }
  }

  compare('', mine, online);
  return changes;
}

RecordContent? _map(Object? value) =>
    value is Map ? value.cast<String, Object?>() : null;

String? _date(String text, AppDateFormat format) =>
    RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(text)
    ? format.format(CalendarDate.parse(text))
    : null;

/// `date_of_birth` and `singleEngine` as words.
String _words(String name) {
  final words = name
      .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll('_', ' ')
      .toLowerCase()
      .trim();
  return words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
}
