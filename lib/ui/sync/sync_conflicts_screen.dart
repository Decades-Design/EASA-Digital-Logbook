import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/conflict_entries.dart';
import '../../data/sync/sync_engine.dart';
import '../entry/flight_diff.dart';
import '../providers/database_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'conflict_display.dart';
import 'sync_controller.dart';
import 'sync_widgets.dart';

/// Lets the pilot choose between two versions of what was changed on two
/// devices. Nothing is received while it is open, so what they see is what
/// they choose from.
class SyncConflictsScreen extends ConsumerStatefulWidget {
  const SyncConflictsScreen({super.key});

  @override
  ConsumerState<SyncConflictsScreen> createState() =>
      _SyncConflictsScreenState();
}

class _SyncConflictsScreenState extends ConsumerState<SyncConflictsScreen> {
  late final _entries = ConflictEntries(ref.read(databaseProvider));
  List<SyncConflict>? _conflicts;
  Map<String, String> _registrations = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final conflicts = await ref
        .read(syncControllerProvider.notifier)
        .conflicts();
    final registrations = await _entries.registrations(conflicts);
    if (!mounted) return;
    setState(() {
      _conflicts = conflicts;
      _registrations = registrations;
    });
  }

  Future<void> _choose(
    List<SyncConflict> conflicts, {
    required bool keepMine,
  }) async {
    String? reason;
    if (conflicts.any((conflict) => conflict.exported)) {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => _ReasonDialog(several: conflicts.length > 1),
      );
      if (reason == null || !mounted) return;
    } else if (conflicts.length > 1 &&
        !await confirmAction(
          context,
          title: 'Keep all ${conflicts.length}?',
          message: keepMine
              ? 'Keeps this device’s version of each, on all your devices.'
              : 'Keeps the online version of each, on this device too.',
          action: 'Keep all',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(syncControllerProvider.notifier)
          .resolve(
            conflicts,
            keepMine: keepMine,
            reason: reason == null || reason.isEmpty ? null : reason,
          );
    } catch (error) {
      debugPrint('choosing a version failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your choice could not be saved.')),
        );
      }
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final conflicts = _conflicts;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Changed on two devices'),
            Expanded(
              child: conflicts == null
                  ? const Center(child: CircularProgressIndicator())
                  : conflicts.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: SyncText('There is nothing left to choose.'),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                      itemCount: conflicts.length + 1,
                      itemBuilder: (context, index) => index == 0
                          ? _intro(conflicts)
                          : _ConflictCard(
                              conflict: conflicts[index - 1],
                              view: describeConflict(
                                conflicts[index - 1],
                                _entries,
                                registrations: _registrations,
                                dateFormat: context.dateFormat,
                              ),
                              onChosen: _busy
                                  ? null
                                  : (keepMine) => _choose([
                                      conflicts[index - 1],
                                    ], keepMine: keepMine),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _intro(List<SyncConflict> conflicts) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SyncText(
        'These were changed here and on another device before the two could '
        'sync. Choose which version to keep. Until you do, each device keeps '
        'its own.',
      ),
      if (conflicts.length > 1) ...[
        NeuButton(
          label: 'Keep this device’s version of all',
          onPressed: _busy ? null : () => _choose(conflicts, keepMine: true),
        ),
        const SizedBox(height: 14),
        NeuButton(
          label: 'Keep the online version of all',
          onPressed: _busy ? null : () => _choose(conflicts, keepMine: false),
        ),
        const SizedBox(height: 22),
      ],
    ],
  );
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({
    required this.conflict,
    required this.view,
    required this.onChosen,
  });

  final SyncConflict conflict;
  final ConflictView view;
  final void Function(bool keepMine)? onChosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onChosen = this.onChosen;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: context.inkTiers.muted,
    );
    final deletedHere = ConflictEntries.isDeleted(conflict.mine);
    final deletedOnline = ConflictEntries.isDeleted(conflict.online);
    return NeuCard(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(view.kind, style: muted),
          if (view.name.isNotEmpty)
            Text(view.name, style: theme.textTheme.titleMedium),
          if (conflict.exported) ...[
            const SizedBox(height: 4),
            Text(
              'Already exported. The version you don’t keep stays in its '
              'history.',
              style: muted,
            ),
          ],
          const SizedBox(height: 12),
          if (deletedHere || deletedOnline)
            Text(switch ((deletedHere, deletedOnline)) {
              (true, true) => 'Deleted on both, after different changes.',
              (true, false) => 'Deleted on this device, changed on another.',
              _ => 'Changed on this device, deleted on another.',
            }),
          for (final difference in view.differences) _Difference(difference),
          const SizedBox(height: 6),
          NeuButton(
            label: deletedHere && !deletedOnline
                ? 'Delete it everywhere'
                : 'Keep this device’s version',
            onPressed: onChosen == null ? null : () => onChosen(true),
          ),
          const SizedBox(height: 12),
          NeuButton(
            label: deletedOnline && !deletedHere
                ? 'Delete it here too'
                : 'Keep the online version',
            onPressed: onChosen == null ? null : () => onChosen(false),
          ),
        ],
      ),
    );
  }
}

class _Difference extends StatelessWidget {
  const _Difference(this.difference);

  final FlightFieldChange difference;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget side(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: context.inkTiers.muted,
            ),
          ),
          Text(
            value,
            style: AppMonoText.value(
              theme.colorScheme.onSurface,
              size: 12.5,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(difference.label, style: theme.textTheme.labelMedium),
            const SizedBox(height: 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                side('This device', difference.before),
                const SizedBox(width: 12),
                side('Online', difference.after),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Null when cancelled, and empty without a reason.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.several});

  final bool several;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.several ? 'Keep these versions?' : 'Keep this version?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.several
              ? 'Some were already exported, so your choice is added to their '
                    'history with both versions.'
              : 'It was already exported, so your choice is added to its '
                    'history with both versions.',
        ),
        const SizedBox(height: 14),
        NeuTextField(
          label: 'Reason (optional)',
          controller: _reason,
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
        child: const Text('Keep'),
      ),
    ],
  );
}
