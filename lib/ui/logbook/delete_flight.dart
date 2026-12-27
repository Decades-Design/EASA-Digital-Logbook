import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/repository/flight_read_repository.dart';
import '../providers/flight_records_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../simulator/session_display.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import 'incomplete_flights.dart';

/// Asks, then deletes [record]. One never exported is removed for good; an
/// exported one is retained and can be restored (CLAUDE.md rule 4). Returns
/// whether it was deleted.
///
/// Every function here holds the container rather than a `WidgetRef`, because
/// deleting a flight removes the row that asked for it.
Future<bool> deleteFlight(BuildContext context, FlightRecord record) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final writes = container.read(flightRepositoryProvider);
  // Looked up now: an export may have sealed the flight since the screen
  // showing it was opened.
  final exported =
      await container.read(flightReadRepositoryProvider).findDraft(record.id) ==
      null;
  if (!context.mounted) return false;

  final flight = record.flight;
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => _DeleteFlightDialog(
      summary:
          '${context.dateFormat.formatInstant(flight.offBlocks)} · '
          '${flight.route.join(' → ')} · ${record.aircraft.registration}',
      exported: exported,
    ),
  );
  if (reason == null) return false;

  if (exported) {
    await writes.tombstone(record.id, reason: reason.isEmpty ? null : reason);
    container.invalidate(flightHistoryProvider(record.id));
  } else {
    await writes.deleteDraft(record.id);
  }
  return true;
}

/// Asks, then discards an imported entry that still needs information.
Future<void> deleteIncompleteFlight(
  BuildContext context,
  IncompleteFlightRecord record,
) async {
  final writes = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(flightRepositoryProvider);
  final confirmed = await _confirm(
    context,
    title: 'Delete this entry?',
    message:
        '${incompleteFlightTitle(context, record.flight)}\n\n'
        'It will be removed from this app. Your import file is not changed.',
    action: 'Delete',
  );
  if (confirmed) await writes.deleteIncomplete(record.id);
}

/// Asks, then restores a deleted flight. Returns whether it was restored.
Future<bool> restoreFlight(BuildContext context, String flightId) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final confirmed = await _confirm(
    context,
    title: 'Restore this flight?',
    message:
        'It reappears in the logbook and in every total it used to count '
        'toward.',
    action: 'Restore',
  );
  if (!confirmed) return false;
  await container.read(flightRepositoryProvider).restore(flightId);
  container.invalidate(flightHistoryProvider(flightId));
  return true;
}

/// As [deleteFlight], for a simulator session.
Future<bool> deleteSession(BuildContext context, String id) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final repository = container.read(simulatorSessionRepositoryProvider);
  final record = await repository.find(id);
  if (record == null || !context.mounted) return false;
  final session = record.session;
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => _DeleteFlightDialog(
      entry: 'session',
      summary:
          '${context.dateFormat.format(session.date)} · '
          '${sessionTitle(session)} · ${session.totalTime.text}',
      exported: !record.isDraft,
    ),
  );
  if (reason == null) return false;
  await repository.remove(id, reason: reason.isEmpty ? null : reason);
  container.invalidate(sessionRevisionsProvider(id));
  return true;
}

/// Asks, then restores a deleted session.
Future<void> restoreSession(BuildContext context, String id) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final confirmed = await _confirm(
    context,
    title: 'Restore this session?',
    message: 'It reappears in the logbook and in your simulator time.',
    action: 'Restore',
  );
  if (!confirmed) return;
  await container.read(simulatorSessionRepositoryProvider).restore(id);
  container.invalidate(sessionRevisionsProvider(id));
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Pops with the reason given, which may be empty, or null when cancelled.
class _DeleteFlightDialog extends StatefulWidget {
  const _DeleteFlightDialog({
    required this.summary,
    required this.exported,
    this.entry = 'flight',
  });

  final String summary;
  final bool exported;

  /// What the pilot calls it.
  final String entry;

  @override
  State<_DeleteFlightDialog> createState() => _DeleteFlightDialogState();
}

class _DeleteFlightDialogState extends State<_DeleteFlightDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text('Delete this ${widget.entry}?'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.summary),
          const SizedBox(height: 14),
          Text(
            widget.exported
                ? 'It leaves your logbook and every total. Because it has been '
                      'exported, a record of it is kept, and you can restore '
                      'it from the deleted ones at the bottom of the Logbook. '
                      'PDFs you have already made still show it.'
                : 'It has never been exported, so it is removed for good. '
                      'This cannot be undone.',
          ),
          if (widget.exported) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _reason,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
