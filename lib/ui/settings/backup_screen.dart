import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../feedback/last_error.dart';
import '../../brand.dart';
import '../../data/database_backup.dart';
import '../../data/logbook_storage.dart';
import '../../domain/model/calendar_date.dart';
import '../io/backup_files.dart';
import '../preferences/app_preferences.dart';
import '../providers/database_provider.dart';
import '../providers/flight_records_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import '../widgets/adaptive.dart';

const _whereItIsKept = kIsWeb
    ? 'The app keeps your logbook in this browser, and clearing this site’s '
          'data erases it.'
    : 'The app keeps your logbook on this device.';

/// The pilot's own calendar day of [at], as the rest of the phone shows it.
CalendarDate _localDay(DateTime at) {
  final local = at.toLocal();
  return CalendarDate(local.year, local.month, local.day);
}

String lastBackupLabel(BuildContext context, DateTime? saved) => saved == null
    ? 'No backup saved from this device yet'
    : 'Last saved ${context.dateFormat.format(_localDay(saved))}';

String describeLogbook(BuildContext context, LogbookContents contents) {
  String count(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';
  final last = contents.lastFlight;
  // Each on its own: an import can leave a logbook with nothing but flights
  // that need information, and that is not an empty one.
  return [
    last == null
        ? 'no flights'
        : '${count(contents.flightCount, 'flight')}, the latest on '
              '${context.dateFormat.format(last)}',
    if (contents.incompleteCount > 0)
      '${count(contents.incompleteCount, 'imported flight')} that still '
          '${contents.incompleteCount == 1 ? 'needs' : 'need'} information',
    if (contents.sessionCount > 0)
      count(contents.sessionCount, 'simulator session'),
  ].join(', ');
}

/// Saves the whole logbook to one file, and replaces it from one (#37).
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({
    super.key,
    this.pickFile = pickBackupFile,
    this.saveFile = saveBackupFile,
  });

  /// Replaced in tests, which have no file dialogs.
  final Future<Stream<List<int>>?> Function() pickFile;
  final Future<bool> Function(String fileName, Uint8List bytes) saveFile;

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

enum _Work { saving, restoring, undoing }

class _BackupScreenState extends ConsumerState<BackupScreen> {
  _Work? _work;

  LogbookStorage get _storage => ref.read(logbookStorageProvider);

  Future<void> _run(_Work work, Future<void> Function() action) async {
    setState(() => _work = work);
    try {
      await action();
    } on BackupRejected catch (rejected) {
      _showMessage(rejected.message);
    } catch (error, stack) {
      reportFailure('${work.name} a backup', error, stack);
      _showMessage(
        work == _Work.saving
            ? 'The backup could not be saved.'
            : 'The backup could not be restored. Nothing was changed.',
      );
    } finally {
      if (mounted) setState(() => _work = null);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() => _run(_Work.saving, () async {
    final now = DateTime.now();
    final backup = await _storage.backUp(ref.read(databaseProvider));
    final fileName = '${appName.toLowerCase()}-backup-${_localDay(now)}.sqlite';
    if (!await widget.saveFile(fileName, backup)) return;
    if (!mounted) return;
    ref.read(backupTimesProvider.notifier).markSaved(now.toUtc());
    _showMessage('Backup saved to $fileName.');
  });

  Future<void> _restore() => _run(_Work.restoring, () async {
    final file = await widget.pickFile();
    if (file == null) return;
    await _replaceWith(
      await _storage.stage(file),
      title: 'Restore this backup?',
      source: 'The backup',
      action: 'Restore',
      done: 'Backup restored.',
    );
  });

  Future<void> _undo() => _run(
    _Work.undoing,
    () async => _replaceWith(
      await _storage.stageReplaced(),
      title: 'Undo the last restore?',
      source: 'The logbook from before it',
      action: 'Undo restore',
      done: 'Your earlier logbook is back.',
    ),
  );

  Future<void> _replaceWith(
    StagedLogbook staged, {
    required String title,
    required String source,
    required String action,
    required String done,
  }) async {
    final current = await readLogbookContents(ref.read(databaseProvider));
    if (!mounted) return;
    final confirmed = await confirmAction(
      context,
      title: title,
      message:
          '$source has ${describeLogbook(context, staged.contents)}.\n\n'
          'It replaces everything in the app now: '
          '${describeLogbook(context, current)}, and all your aircraft, licences '
          'and other records. You can undo this until your next restore.',
      action: action,
    );
    if (!confirmed || !mounted) {
      await staged.discard();
      return;
    }
    await ref.read(restoreLogbookProvider)(staged, message: done);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: context.inkTiers.muted,
    );
    final canUndo = ref.watch(logbookStorageProvider).hasReplaced;
    VoidCallback? unlessBusy(VoidCallback action) =>
        _work == null ? action : null;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Back up and restore'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  Text(
                    '$_whereItIsKept A backup is one '
                    'file with all of it: flights and their history, '
                    'simulator sessions, aircraft, licences and starting '
                    'totals. A saved signature is left out, because the file '
                    'is not encrypted. Keep it somewhere else, such as '
                    'Google Drive or your computer.',
                    style: muted,
                  ),
                  const SectionCaps(
                    'BACK UP',
                    padding: EdgeInsets.fromLTRB(4, 26, 4, 8),
                  ),
                  Text(
                    '${lastBackupLabel(context, ref.watch(backupTimesProvider).saved)}. '
                    'The file is not encrypted, so anyone who has it can '
                    'read it.',
                    style: muted,
                  ),
                  const SizedBox(height: 14),
                  NeuButton(
                    label: 'Save a backup',
                    style: NeuButtonStyle.accent,
                    busy: _work == _Work.saving,
                    onPressed: unlessBusy(_save),
                  ),
                  const SectionCaps(
                    'RESTORE',
                    padding: EdgeInsets.fromLTRB(4, 30, 4, 8),
                  ),
                  Text(
                    'Replaces everything in the app with a backup. You see '
                    'what is in the file before anything changes. Theme, '
                    'date format and a saved signature stay as they are.',
                    style: muted,
                  ),
                  const SizedBox(height: 14),
                  NeuButton(
                    label: 'Restore from a backup',
                    busy: _work == _Work.restoring,
                    onPressed: unlessBusy(_restore),
                  ),
                  if (canUndo) ...[
                    const SizedBox(height: 14),
                    NeuButton(
                      label: 'Undo the last restore',
                      busy: _work == _Work.undoing,
                      onPressed: unlessBusy(_undo),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a backup when there is anything logged and none was saved for a
/// month.
/// Closing it is good for another month.
class BackupReminder extends ConsumerWidget {
  const BackupReminder({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = [
      ref.watch(allFlightRecordsProvider),
      ref.watch(incompleteFlightsProvider),
      ref.watch(simulatorSessionsProvider),
    ];
    final (:saved, :dismissed) = ref.watch(backupTimesProvider);
    final now = DateTime.now();
    if (entries.every((list) => list.value?.isEmpty ?? true) ||
        !isBackupOverdue(saved, now) ||
        !isBackupOverdue(dismissed, now)) {
      return const SizedBox.shrink();
    }
    return NeuNotice(
      headline: saved == null
          ? 'Your logbook has no backup.'
          : 'Your last backup is ${now.difference(saved).inDays} days old.',
      detail: 'Save a copy.',
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      onTap: () => Navigator.of(
        context,
      ).push<void>(AppPageRoute(builder: (_) => const BackupScreen())),
      onDismiss: () =>
          ref.read(backupTimesProvider.notifier).dismissReminder(now.toUtc()),
    );
  }
}
