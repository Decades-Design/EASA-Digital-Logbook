import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brand.dart';
import '../../data/data_export.dart';
import '../../data/database_backup.dart';
import '../../domain/model/calendar_date.dart';
import '../feedback/last_error.dart';
import '../io/backup_files.dart';
import '../preferences/app_preferences.dart';
import '../providers/database_provider.dart';
import '../sync/sync_controller.dart';
import '../theme/app_colors.dart';
import '../widgets/adaptive.dart';
import '../widgets/neu.dart';
import 'backup_screen.dart';
import 'privacy_policy_screen.dart';

/// What the pilot types to confirm, so that no slip of the finger can erase
/// a logbook.
const eraseWord = 'ERASE';

const _whereItIsKept = kIsWeb
    ? 'It is all kept in this browser. There is no account, and the app sends '
          'nothing to us or anyone else.\n\n'
          'It is not encrypted, so anyone who can use this browser on this '
          'computer can read it.'
    : 'It is all kept on this device. There is no account, and the app sends '
          'nothing to us or anyone else.\n\n'
          'Your phone may include it, with a saved signature, in its own backup '
          "to your Google or Apple account. You can turn that off in the phone's settings.";

/// #91: what is stored and where, all of it as a file, and erasing it.
class PrivacyScreen extends ConsumerStatefulWidget {
  const PrivacyScreen({
    super.key,
    this.saveFile = saveDataExportFile,
    this.clearFiles = clearChosenAndSharedFiles,
  });

  /// Replaced in tests, which have no file dialogs.
  final Future<bool> Function(String fileName, Uint8List bytes) saveFile;
  final Future<void> Function() clearFiles;

  @override
  ConsumerState<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends ConsumerState<PrivacyScreen> {
  bool _exporting = false;
  bool _erasing = false;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final now = DateTime.now();
      final json = await exportAllData(ref.read(databaseProvider), at: now);
      final fileName =
          '${appName.toLowerCase()}-data-${CalendarDate(now.year, now.month, now.day)}.json';
      if (await widget.saveFile(fileName, utf8.encode(json))) {
        _showMessage('Your data was saved to $fileName.');
      }
    } catch (error, stack) {
      reportFailure('saving all data', error, stack);
      _showMessage('Your data could not be saved.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _erase() async {
    setState(() => _erasing = true);
    try {
      final contents = await readLogbookContents(ref.read(databaseProvider));
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _EraseDialog(
          contents: describeLogbook(context, contents),
          lastBackup: lastBackupLabel(
            context,
            ref.read(backupTimesProvider).saved,
          ),
        ),
      );
      if (confirmed != true || !mounted) return;
      await widget.clearFiles();
      if (!mounted) return;
      // Kept outside the app's files. The online copy stays: another device
      // may be using it.
      if (ref.read(syncAddressProvider) != null) {
        await ref.read(keyStoreProvider).delete();
        if (!mounted) return;
      }
      await ref.read(eraseEverythingProvider)();
    } catch (error, stack) {
      reportFailure('erasing', error, stack);
      _showMessage('Nothing was erased. Please try again.');
    } finally {
      if (mounted) setState(() => _erasing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted);
    final busy = _exporting || _erasing;
    Widget heading(String text) =>
        SectionCaps(text, padding: const EdgeInsets.fromLTRB(4, 26, 4, 8));

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Privacy and your data'),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'The app stores what you enter: your flights and '
                      'simulator sessions, your name, date of birth, '
                      'addresses, licences and medicals, your aircraft, and '
                      'your signature if you save it for signing exports. '
                      'It also keeps a note of its last error, with nothing '
                      'you entered in it, for you to send in a problem '
                      'report. '
                      '$_whereItIsKept',
                      style: muted,
                    ),
                    const SizedBox(height: 14),
                    NeuButton(
                      label: 'Read the privacy policy',
                      onPressed: () => Navigator.of(context).push(
                        AppPageRoute<void>(
                          builder: (_) => const PrivacyPolicyScreen(),
                        ),
                      ),
                    ),
                    heading('OTHER PEOPLE'),
                    Text(
                      'Your logbook also holds names, and sometimes licence '
                      'numbers, of pilots, instructors and examiners you flew '
                      'with. They are there because the rules ask for them: '
                      'the name of the PIC on each flight, and who signed for '
                      'training, tests and supervised time (AMC1 FCL.050, '
                      '§61.51). Enter only what your record needs, and '
                      'remember that anyone you give a copy to can read them.',
                      style: muted,
                    ),
                    heading('EXPORT EVERYTHING'),
                    Text(
                      'Saves every record as one JSON file that other '
                      'software can read, including deleted flights and the '
                      'history of changes. A saved signature is left out. The '
                      'app cannot restore from this file: use a backup for '
                      'that.',
                      style: muted,
                    ),
                    const SizedBox(height: 14),
                    NeuButton(
                      label: 'Save all my data',
                      busy: _exporting,
                      onPressed: busy ? null : _export,
                    ),
                    heading('ERASE EVERYTHING'),
                    Text(
                      'Deletes the whole logbook from this device, exported '
                      'flights and their history included, with your '
                      'settings, a saved signature and every copy the app '
                      'keeps. Files you saved yourself, such as backups and '
                      'PDFs, stay where you put them.\n\n'
                      'Pilots have to keep a record of their flights '
                      '(FCL.050, §61.51), so save a backup or your logbook '
                      'PDF first.',
                      style: muted,
                    ),
                    const SizedBox(height: 14),
                    NeuButton(
                      label: 'Erase everything…',
                      busy: _erasing,
                      onPressed: busy ? null : _erase,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EraseDialog extends StatefulWidget {
  const _EraseDialog({required this.contents, required this.lastBackup});

  final String contents;
  final String lastBackup;

  @override
  State<_EraseDialog> createState() => _EraseDialogState();
}

class _EraseDialogState extends State<_EraseDialog> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      scrollable: true,
      title: const Text('Erase everything?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This erases your whole logbook: ${widget.contents}, and all '
            'your other records. The app cannot undo it.\n\n'
            '${widget.lastBackup}.\n\n'
            'Type $eraseWord to confirm.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _typed,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(hintText: eraseWord),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ListenableBuilder(
          listenable: _typed,
          builder: (context, _) => TextButton(
            style: TextButton.styleFrom(foregroundColor: error),
            onPressed: _typed.text.trim().toUpperCase() == eraseWord
                ? () => Navigator.of(context).pop(true)
                : null,
            child: const Text('Erase everything'),
          ),
        ),
      ],
    );
  }
}
