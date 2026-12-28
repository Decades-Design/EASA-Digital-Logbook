import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../entry/widgets/committed_edit_dialog.dart';
import '../logbook/delete_flight.dart';
import '../providers/simulator_session_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'session_display.dart';
import 'simulator_session_screen.dart';
import '../widgets/adaptive.dart';
import '../site/site_page_body.dart';

/// One simulator session as it was recorded, with its history once exported.
///
/// Shows no figure per licence, unlike a flight's page: what a session counts
/// for is decided rule by rule on the Currency page.
class SimulatorSessionDetailScreen extends ConsumerWidget {
  const SimulatorSessionDetailScreen({
    super.key,
    required this.record,
    this.pane = false,
  });

  /// As it was when opened. The screen follows later changes itself.
  final SimulatorSessionRecord record;

  /// As in `FlightDetailScreen`.
  final bool pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = [
      ...?ref.watch(simulatorSessionsProvider).value,
      ...?ref.watch(deletedSessionsProvider).value,
    ].where((r) => r.id == record.id).firstOrNull;
    final current = live ?? record;
    final session = current.session;
    final removed = current.removedAt != null;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
              child: Row(
                children: [
                  if (!pane && !context.isSitePage)
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.chevron_left, size: 24),
                      label: const Text('Back'),
                    ),
                  const Spacer(),
                  if (removed)
                    TextButton(
                      onPressed: () => restoreSession(context, current.id),
                      child: const Text('Restore'),
                    )
                  else
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        AppPageRoute(
                          builder: (_) =>
                              SimulatorSessionScreen(existing: current),
                        ),
                      ),
                      child: const Text('Edit'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  _Hero(record: current),
                  const SizedBox(height: 16),
                  if (removed) ...[
                    const NeuNote(
                      'This session has been deleted. It counts towards '
                      'nothing until restored.',
                    ),
                    const SizedBox(height: 16),
                  ],
                  NeuCard(child: _Facts(session: session)),
                  const SizedBox(height: 16),
                  if (!current.isDraft) ...[
                    _History(record: current),
                    const SizedBox(height: 16),
                  ],
                  if (!removed)
                    Center(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        ),
                        onPressed: () async {
                          if (await deleteSession(context, current.id) &&
                              !pane &&
                              context.mounted) {
                            Navigator.of(context).pop();
                          }
                        },
                        icon: const Icon(Icons.delete_outline, size: 20),
                        label: const Text('Delete this session'),
                      ),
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

class _Hero extends StatelessWidget {
  const _Hero({required this.record});

  final SimulatorSessionRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final surfaces = context.surfaces;
    final semantic = context.semanticColors;
    final session = record.session;
    final title = sessionTitle(session);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${context.dateFormat.format(session.date)} · SIMULATOR SESSION',
            style: AppMonoText.value(
              muted,
              size: 12,
            ).copyWith(letterSpacing: 1.1),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppMonoText.value(
                    theme.colorScheme.onSurface,
                    size: 23,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                session.totalTime.text,
                style: AppMonoText.value(
                  theme.colorScheme.onSurface,
                  size: 23,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (title != session.device.name) ...[
            const SizedBox(height: 6),
            Text(
              session.device.name,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              if (record.isDraft)
                const NeuTag('NOT EXPORTED')
              else
                NeuTag(
                  'EXPORTED',
                  color: surfaces.okSurface,
                  ink: surfaces.okText,
                ),
              if (isSessionUnsigned(session))
                NeuTag(
                  'UNSIGNED',
                  color: semantic.currencyWarningSurface,
                  ink: semantic.currencyWarning,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Not counted as flight time.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.session});

  final SimulatorSession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final (label, value) in describeSession(
          session,
          context.dateFormat,
        ))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: context.inkTiers.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 6,
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Every change since the session was exported, newest first.
class _History extends ConsumerWidget {
  const _History({required this.record});

  final SimulatorSessionRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final note = theme.textTheme.bodySmall?.copyWith(color: muted);
    final revisions =
        ref.watch(sessionRevisionsProvider(record.id)).value ?? const [];
    return NeuCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Exported on ${_when(context, record.committedAt!)}. Every change '
            'since then is kept.',
            style: note,
          ),
          for (final (i, revision) in revisions.indexed) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 11),
              child: Divider(),
            ),
            Text(
              '${switch (revision.kind) {
                SessionRevisionKind.edit => 'Edited',
                SessionRevisionKind.remove => 'Deleted',
                SessionRevisionKind.restore => 'Restored',
              }} on ${_when(context, revision.recordedAt)}',
              style: theme.textTheme.titleSmall,
            ),
            if (revision.reason case final reason?) Text(reason, style: note),
            if (revision.kind == SessionRevisionKind.edit) ...[
              const SizedBox(height: 8),
              for (final change in diffSessionsForDisplay(
                revision.before,
                // Each holds the session before it, so the next newer one, or
                // the session now, is what this one left.
                i == 0 ? record.session : revisions[i - 1].before,
                context.dateFormat,
              ))
                FieldChangeRow(change: change),
            ],
          ],
        ],
      ),
    );
  }

  static String _when(BuildContext context, UtcInstant instant) {
    final time = instant.asUtcDateTime;
    return '${context.dateFormat.formatInstant(instant)}, '
        '${'${time.hour}'.padLeft(2, '0')}:'
        '${'${time.minute}'.padLeft(2, '0')}Z';
  }
}
