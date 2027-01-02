import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../preferences/app_preferences.dart';
import '../providers/flight_question_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/adaptive.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import 'flight_question_text.dart';
import 'new_flight_screen.dart';

String _flights(int count) => count == 1 ? '1 flight' : '$count flights';

/// Says how many flights were never asked what a licence added since needs, and
/// opens [PastQuestionsScreen]. Takes no space when there are none.
class PastQuestionsNotice extends ConsumerWidget {
  const PastQuestionsNotice({
    super.key,
    this.dismissKey,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 12),
  });

  /// Names the screen, where the notice can be closed until another flight
  /// joins. Null where it always shows.
  final String? dismissKey;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = {
      for (final records in ref.watch(openFlightQuestionsProvider).values)
        for (final record in records) record.id,
    };
    if (ids.isEmpty) return const SizedBox.shrink();
    final key = dismissKey == null ? null : 'questions.$dismissKey';
    if (key != null &&
        ref.watch(dismissedIncompleteProvider(key)).containsAll(ids)) {
      return const SizedBox.shrink();
    }
    return NeuNotice(
      headline: '${_flights(ids.length)} entered before you added a licence.',
      detail:
          'They were never asked everything it needs, so some figures may be '
          'missing time.',
      margin: margin,
      onTap: () => openPastQuestions(context),
      onDismiss: key == null
          ? null
          : () => ref
                .read(dismissedIncompleteProvider(key).notifier)
                .dismiss(ids),
    );
  }
}

Future<void> openPastQuestions(BuildContext context) => Navigator.of(
  context,
).push<void>(AppPageRoute(builder: (_) => const PastQuestionsScreen()));

/// The questions that flights entered before a licence was added were never
/// asked, each to be answered for many flights at once.
///
/// Nothing is answered for the pilot, and nothing has to be: the flights keep
/// counting either way.
class PastQuestionsScreen extends ConsumerStatefulWidget {
  const PastQuestionsScreen({super.key});

  @override
  ConsumerState<PastQuestionsScreen> createState() =>
      _PastQuestionsScreenState();
}

class _PastQuestionsScreenState extends ConsumerState<PastQuestionsScreen> {
  bool _busy = false;

  Future<void> _answer(
    FlightQuestion question,
    List<FlightRecord> records, {
    required bool yes,
  }) async {
    setState(() => _busy = true);
    // The undo outlives this screen, so it can't use [ref].
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(flightRepositoryProvider);
    final changes = [
      for (final FlightRecord(:id, :flight) in records)
        (
          id: id,
          from: flight,
          to: yes ? answerYes(flight, question) : answerNo(flight, question),
        ),
    ];

    void say(String text, [SnackBarAction? undo]) => messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        persist: false,
        content: Text(text),
        action: undo,
      ),
    );

    try {
      await repository.changeFlights(
        changes,
        reason: 'Answered for past flights: ${questionLabels[question]}',
      );
      container.invalidate(flightHistoryProvider);
      say(
        'Answered for ${_flights(changes.length)}.',
        SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await repository.changeFlights([
                for (final c in changes) (id: c.id, from: c.to, to: c.from),
              ], reason: 'Took the answer back');
              container.invalidate(flightHistoryProvider);
            } on StateError {
              say('Not undone: one of these flights has changed since.');
            }
          },
        ),
      );
    } on StateError {
      say('Nothing was saved: one of these flights has changed. Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(openFlightQuestionsProvider);
    final muted = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Past flights'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                    child: Text(
                      open.isEmpty
                          ? 'Nothing left to answer.'
                          : 'You entered these flights before you added one of '
                                'your licences, so the form never asked what '
                                'it needs. Answer what you remember. The '
                                'flights count either way.',
                      style: muted,
                    ),
                  ),
                  for (final MapEntry(key: question, value: records)
                      in open.entries)
                    _QuestionCard(
                      key: ValueKey(question),
                      question: question,
                      records: records,
                      onAnswer: _busy
                          ? null
                          : (records, {required yes}) =>
                                _answer(question, records, yes: yes),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _OnAnswer =
    void Function(List<FlightRecord> records, {required bool yes});

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    super.key,
    required this.question,
    required this.records,
    required this.onAnswer,
  });

  final FlightQuestion question;
  final List<FlightRecord> records;
  final _OnAnswer? onAnswer;

  /// The flights that probably share an answer. An empty name is for all of
  /// them.
  Map<String, List<FlightRecord>> get _groups {
    final groups = <String, List<FlightRecord>>{};
    for (final record in records) {
      final FlightRecord(:flight, :aircraft) = record;
      final name = switch (question) {
        FlightQuestion.prePlannedRoute =>
          flight.route.toSet().length > 1
              ? 'Landed somewhere else'
              : 'Came back without landing elsewhere',
        FlightQuestion.ratedForAircraft =>
          '${aircraft.registration} · ${aircraft.manufacturer} '
              '${aircraft.model}',
        _ => '',
      };
      (groups[name] ??= []).add(record);
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = pastQuestions[question]!;
    final groups = _groups;
    final onAnswer = this.onAnswer;
    return NeuCard(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(text.question, style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            text.why,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.inkTiers.muted,
            ),
          ),
          for (final MapEntry(key: name, value: records) in groups.entries) ...[
            const SizedBox(height: 14),
            InkWell(
              onTap: () => Navigator.of(context).push<void>(
                AppPageRoute(
                  builder: (_) => QuestionFlightsScreen(
                    question: question,
                    only: {for (final record in records) record.id},
                  ),
                ),
              ),
              child: NeuRowContent(
                title: name.isEmpty ? _flights(records.length) : name,
                subtitle: name.isEmpty
                    ? 'See them, or change one at a time'
                    : _flights(records.length),
                chevron: true,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                if (text.canSayYes)
                  NeuButton(
                    label: records.length == 1 ? 'Yes' : 'Yes, all of them',
                    compact: true,
                    onPressed: onAnswer == null
                        ? null
                        : () => onAnswer(records, yes: true),
                  ),
                NeuButton(
                  label: records.length == 1 ? 'No' : 'No, none of them',
                  compact: true,
                  onPressed: onAnswer == null
                      ? null
                      : () => onAnswer(records, yes: false),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The flights behind one question, each opening the flight form, which now
/// asks it. One that has been answered leaves the list.
class QuestionFlightsScreen extends ConsumerWidget {
  const QuestionFlightsScreen({
    super.key,
    required this.question,
    required this.only,
  });

  final FlightQuestion question;
  final Set<String> only;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = context.inkTiers.muted;
    final records = [
      for (final record
          in ref.watch(openFlightQuestionsProvider)[question] ??
              const <FlightRecord>[])
        if (only.contains(record.id)) record,
    ]..sort((a, b) => b.flight.logbookOrder.compareTo(a.flight.logbookOrder));
    final drafts = {
      for (final record
          in ref.watch(draftFlightRecordsProvider).value ??
              const <FlightRecord>[])
        record.id,
    };
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Flights'),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                itemCount: records.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                      child: Text(
                        records.isEmpty
                            ? 'Nothing left to answer.'
                            : '${pastQuestions[question]!.question} Open a '
                                  'flight to answer for it alone.',
                        style: Theme.of(
                          context,
                        ).textTheme.bodyMedium?.copyWith(color: muted),
                      ),
                    );
                  }
                  final record = records[index - 1];
                  return _FlightCard(
                    flight: record.flight,
                    onTap: () => Navigator.of(context).push<void>(
                      AppPageRoute(
                        builder: (_) => NewFlightScreen.edit(
                          record: record,
                          isDraft: drafts.contains(record.id),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlightCard extends StatelessWidget {
  const _FlightCard({required this.flight, required this.onTap});

  final Flight flight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => NeuCard(
    radius: 18,
    margin: const EdgeInsets.only(bottom: 11),
    onTap: onTap,
    child: NeuRowContent(
      title:
          '${context.dateFormat.format(flight.logbookDate)} · '
          '${flight.aircraftRegistration}',
      subtitle:
          '${flight.route.join(' → ')} · ${flight.blockTime.toHoursMinutes()}',
      chevron: true,
    ),
  );
}
