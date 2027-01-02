import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../aerodromes/aerodromes_screen.dart';
import '../aircraft/aircraft_edit_screen.dart';
import '../aircraft/aircraft_list_screen.dart';
import '../currency/currency_screen.dart';
import '../entry/new_flight_screen.dart';
import '../entry/past_questions_screen.dart';
import '../io/print_logbook_screen.dart';
import '../io/credit_cross_country_screen.dart';
import '../io/export_screen.dart';
import '../io/generic_csv_mapping_screen.dart';
import '../io/import_preview_screen.dart';
import '../io/import_screen.dart';
import '../io/two_file_import_screen.dart';
import '../logbook/deleted_flights_screen.dart';
import '../logbook/flight_detail_screen.dart';
import '../logbook/incomplete_flights.dart';
import '../logbook/logbook_screen.dart';
import '../logbook/revision_history_screen.dart';
import '../logbook/total_times_screen.dart';
import '../logbook/wheel_times_screen.dart';
import '../progress/custom_goal_screen.dart';
import '../progress/goal_screen.dart';
import '../progress/progress_screen.dart';
import '../providers/flight_records_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../settings/about_logbook_screen.dart';
import '../settings/backup_screen.dart';
import '../settings/pilot_record_screen.dart';
import '../settings/privacy_policy_screen.dart';
import '../settings/privacy_screen.dart';
import '../settings/settings_screen.dart';
import '../settings/starting_totals_screen.dart';
import '../simulator/simulator_edit_screen.dart';
import '../simulator/simulator_session_detail_screen.dart';
import '../simulator/simulator_session_screen.dart';
import '../totals/figure_flights_screen.dart';
import '../totals/totals_screen.dart';
import '../welcome/welcome_screen.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';

/// The pages in the website's top menu, and the address of each.
///
/// The Logbook is the front page, so its address is empty. Giving it one of its
/// own would mean sending `/` on to it, and Back would then never get past it.
enum SiteSection {
  logbook('', 'Logbook', LogbookScreen()),
  currency('currency', 'Currency', CurrencyScreen()),
  totals('totals', 'Totals', TotalsScreen()),
  progress('progress', 'Progress', ProgressScreen()),
  settings('settings', 'Settings', SettingsScreen());

  const SiteSection(this.path, this.label, this.screen);

  final String path;
  final String label;
  final Widget screen;

  Uri get uri => Uri(path: '/$path');

  static SiteSection? at(String path) =>
      values.where((section) => section.path == path).firstOrNull;
}

/// The list down the side of Settings.
const settingsPages = <(String path, String label, Widget screen)>[
  ('profile', 'Profile and licences', PilotRecordScreen()),
  ('starting-totals', 'Starting totals', StartingTotalsScreen()),
  ('aircraft', 'Aircraft', AircraftListScreen()),
  ('aerodromes', 'Aerodromes', AerodromesScreen()),
  ('import', 'Import', ImportScreen()),
  ('export', 'Export', ExportScreen()),
  ('print', 'Print EASA logbook', PrintEasaLogbookScreen()),
  ('print-faa', 'Print FAA logbook', PrintFaaLogbookScreen()),
  ('backup', 'Back up and restore', BackupScreen()),
  ('privacy', 'Privacy and your data', PrivacyScreen()),
  ('welcome', 'Welcome guide', WelcomeScreen()),
  ('about', 'What the app can and can’t do', AboutLogbookScreen()),
];

/// How a screen opened from another one appears on the website.
class SitePage {
  /// At the same address wherever it is opened from, and found again by it.
  const SitePage.at(String this._path, this.label) : _below = null;

  /// Only makes sense where it was opened, so its address continues that one.
  const SitePage.below(String this._below, this.label) : _path = null;

  final String? _path;
  final String? _below;

  /// For the breadcrumbs and the browser's tab.
  final String label;

  Uri uri(Uri openedFrom) => Uri(
    path: _path ?? '${openedFrom.path == '/' ? '' : openedFrom.path}/$_below',
  );
}

SitePage sitePageOf(Widget screen) {
  for (final (path, label, page) in settingsPages) {
    if (page.runtimeType == screen.runtimeType) {
      return SitePage.at('/settings/$path', label);
    }
  }
  return switch (screen) {
    FlightDetailScreen(:final record) => SitePage.at(
      '/flights/${record.id}',
      'Flight',
    ),
    SimulatorSessionDetailScreen(:final record) => SitePage.at(
      '/sessions/${record.id}',
      'Simulator session',
    ),
    _FlightAt(:final id) => SitePage.at('/flights/$id', 'Flight'),
    _SessionAt(:final id) => SitePage.at('/sessions/$id', 'Simulator session'),
    // Only an empty form can be opened again from its address.
    NewFlightScreen(
      editingRecord: null,
      completing: null,
      duplicatingFrom: null,
    ) =>
      const SitePage.at('/new-flight', 'New flight'),
    NewFlightScreen(editingRecord: null, completing: null) =>
      const SitePage.below('repeat', 'New flight'),
    NewFlightScreen(editingRecord: null) => const SitePage.below(
      'complete',
      'Complete flight',
    ),
    NewFlightScreen() => const SitePage.below('edit', 'Edit flight'),
    IncompleteFlightsScreen() => const SitePage.at(
      '/needs-information',
      'Needs information',
    ),
    DeletedFlightsScreen() => const SitePage.at('/deleted', 'Deleted'),
    PrivacyPolicyScreen() => const SitePage.at(
      '/privacy-policy',
      'Privacy policy',
    ),
    ProgressScreen() => const SitePage.at('/progress', 'Progress'),
    GoalScreen(:final goalId, :final title) => SitePage.below(goalId, title),
    CustomGoalScreen() => const SitePage.below('goal', 'Your goal'),
    FigureFlightsScreen(:final figure) => SitePage.below(
      'flights',
      figure.title,
    ),
    FigureSessionsScreen() => const SitePage.below(
      'simulator',
      'Simulator time',
    ),
    RevisionHistoryScreen() => const SitePage.below(
      'history',
      'Revision history',
    ),
    PastQuestionsScreen() => const SitePage.below('questions', 'Past flights'),
    QuestionFlightsScreen() => const SitePage.below('flights', 'Flights'),
    WheelTimesScreen() => const SitePage.below('wheel-times', 'Wheel times'),
    TotalTimesScreen() => const SitePage.below('total-times', 'Total times'),
    SimulatorSessionScreen() => const SitePage.below(
      'session',
      'Simulator session',
    ),
    SimulatorEditScreen() => const SitePage.below('simulator', 'Simulator'),
    AircraftEditScreen() => const SitePage.below('details', 'Aircraft'),
    TwoFileImportScreen() => const SitePage.below('files', 'Choose files'),
    GenericCsvMappingScreen() => const SitePage.below('columns', 'Map columns'),
    ImportPreviewScreen() => const SitePage.below('preview', 'Preview'),
    CreditCrossCountryScreen() => const SitePage.below(
      'cross-country',
      'Cross-country',
    ),
    _ => const SitePage.below('details', 'Details'),
  };
}

/// The screen to open for an address typed, bookmarked or gone forward to. Null
/// for a page that only makes sense where it was opened.
Widget? screenAt(Uri uri) => switch (uri.pathSegments) {
  ['flights', final id] => _FlightAt(id),
  ['sessions', final id] => _SessionAt(id),
  ['new-flight'] => const NewFlightScreen(),
  ['needs-information'] => const IncompleteFlightsScreen(),
  ['deleted'] => const DeletedFlightsScreen(),
  ['privacy-policy'] => const PrivacyPolicyScreen(),
  ['settings', final page] =>
    settingsPages.where((entry) => entry.$1 == page).firstOrNull?.$3,
  _ => null,
};

/// The section an address belongs under when nothing says where it was opened
/// from.
SiteSection sectionOf(Uri uri) =>
    SiteSection.at(uri.pathSegments.firstOrNull ?? '') ?? SiteSection.logbook;

/// [FlightDetailScreen] by id, once the logbook has been read.
class _FlightAt extends ConsumerWidget {
  const _FlightAt(this.id);

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flights = ref.watch(allFlightRecordsProvider);
    final drafts = ref.watch(draftFlightRecordsProvider);
    final record = ref.watch(flightRecordByIdProvider(id));
    if (record != null && drafts.hasValue) {
      return FlightDetailScreen(
        record: record,
        isDraft: drafts.requireValue.any((draft) => draft.id == id),
      );
    }
    return _NotHere(
      loading: flights.isLoading || drafts.isLoading,
      what: 'flight',
    );
  }
}

class _SessionAt extends ConsumerWidget {
  const _SessionAt(this.id);

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(simulatorSessionsProvider);
    final record = sessions.value
        ?.where((session) => session.id == id)
        .firstOrNull;
    return record != null
        ? SimulatorSessionDetailScreen(record: record)
        : _NotHere(loading: sessions.isLoading, what: 'simulator session');
  }
}

class _NotHere extends StatelessWidget {
  const _NotHere({required this.loading, required this.what});

  final bool loading;
  final String what;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              const PushedScreenBar(title: 'Not found'),
              Expanded(
                child: EmptyStateMessage(
                  icon: Icons.search_off,
                  headline: 'This $what is not in the logbook',
                  caption:
                      'It may have been deleted since the address was '
                      'saved.',
                ),
              ),
            ],
          ),
  );
}
