import 'package:flutter/material.dart';

import '../../data/repositories/record_uses.dart';
import '../widgets/confirm_dialog.dart';

/// Asks, then deletes an aircraft or simulator that no entry refers to. When
/// one does, says which, and offers to archive it instead. Returns whether it
/// was deleted or archived.
Future<bool> deleteIfUnused(
  BuildContext context, {
  required String name,

  /// What the pilot calls an entry in it: `flight` or `session`.
  required String entry,
  required Future<RecordUses> Function() findUses,

  /// Deletes only if still unused, and returns what it found.
  required Future<RecordUses> Function() delete,

  /// Null when it is archived already.
  required Future<void> Function()? archive,
}) async {
  var uses = await findUses();
  if (!context.mounted) return false;
  if (uses.isEmpty) {
    final confirmed = await confirmAction(
      context,
      title: 'Delete $name?',
      message:
          'Nothing in your logbook uses it, so it is removed for good. This '
          'cannot be undone.',
      action: 'Delete',
    );
    if (!confirmed) return false;
    uses = await delete();
    if (uses.isEmpty) return true;
    if (!context.mounted) return false;
  }

  final title = '$name can’t be deleted';
  final reason = 'It is used by ${describeUses(uses, entry)}.';
  if (archive == null) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(
          '$reason\n\nIt is archived, so new entries do not offer it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    return false;
  }
  final archiveInstead = await confirmAction(
    context,
    title: title,
    message:
        '$reason\n\nYou can archive it instead. New entries then stop offering '
        'it, and the ones you have stay as they are.',
    action: 'Archive',
    cancel: 'Close',
  );
  if (archiveInstead) await archive();
  return archiveInstead;
}

/// For example "3 flights in your logbook and 1 deleted flight that can still
/// be restored".
@visibleForTesting
String describeUses(RecordUses uses, String entry) {
  String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';
  final parts = [
    if (uses.active > 0)
      '${count(uses.active, entry, '${entry}s')} in your logbook',
    if (uses.deleted > 0)
      '${count(uses.deleted, 'deleted $entry', 'deleted ${entry}s')} that can '
          'still be restored',
    if (uses.incomplete > 0)
      count(
        uses.incomplete,
        'imported entry that still needs information',
        'imported entries that still need information',
      ),
  ];
  if (parts.length < 2) return parts.join();
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
}

/// The button at the bottom of an edit screen.
class DeleteRecordButton extends StatelessWidget {
  const DeleteRecordButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.error,
    ),
    onPressed: onPressed,
    icon: const Icon(Icons.delete_outline),
    label: Text(label),
  );
}
