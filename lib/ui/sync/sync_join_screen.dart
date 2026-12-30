import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/sync_engine.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/neu.dart';
import 'sync_controller.dart';
import 'sync_widgets.dart';

/// Asks what to do with a logbook here and one online that don't belong
/// together yet. Closes with true once they do.
class SyncJoinScreen extends ConsumerStatefulWidget {
  const SyncJoinScreen({super.key});

  @override
  ConsumerState<SyncJoinScreen> createState() => _SyncJoinScreenState();
}

class _SyncJoinScreenState extends ConsumerState<SyncJoinScreen> {
  SyncPreview? _preview;
  JoinChoice? _joining;
  String? _error;

  SyncController get _controller => ref.read(syncControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final preview = await _controller.preview();
      if (mounted) setState(() => _preview = preview);
    } catch (error) {
      if (mounted) setState(() => _error = SyncProblem.of(error).asAnswer);
    }
  }

  Future<void> _join(JoinChoice choice) async {
    final replaced = switch (choice) {
      JoinChoice.combine || JoinChoice.addMissing => null,
      JoinChoice.keepOnline =>
        'What is only on this device is removed from it. You can get it back '
            'with “Undo the last restore” under Back up and restore.',
      JoinChoice.keepDevice =>
        'What is only online is removed from all your devices. This can’t be '
            'undone from here, so save a backup on one of them first if you '
            'are not sure. Flights you exported are marked as deleted, not '
            'removed.',
    };
    if (replaced != null &&
        !await confirmAction(
          context,
          title: _title(choice),
          message: replaced,
          action: 'Continue',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _joining = choice;
      _error = null;
    });
    final done = await _controller.join(choice);
    if (!mounted) return;
    if (done) {
      Navigator.of(context).pop(true);
      return;
    }
    final problem = ref.read(syncControllerProvider).value?.problem;
    setState(() {
      _joining = null;
      _error = (problem ?? SyncProblem.failed).asAnswer;
    });
  }

  static String _title(JoinChoice choice) => switch (choice) {
    JoinChoice.combine => 'Combine the two',
    JoinChoice.keepOnline => 'Use the online logbook',
    JoinChoice.addMissing => 'Use the online logbook, and add to it',
    JoinChoice.keepDevice => 'Use this device’s logbook',
  };

  static String _detail(JoinChoice choice) => switch (choice) {
    JoinChoice.combine =>
      'Keeps everything of both. Where the same entry differs, you choose '
          'which version to keep.',
    JoinChoice.keepOnline =>
      'Right for a new device, or after restoring an old backup. It replaces '
          'what is on this device.',
    JoinChoice.addMissing =>
      'The online version of every entry, plus what is only on this device.',
    JoinChoice.keepDevice => 'It replaces the online one on all your devices.',
  };

  static String _count(Map<String, int> counts) {
    String of(String kind, String one, String several) =>
        switch (counts[kind] ?? 0) {
          1 => '1 $one',
          final count => '$count $several',
        };
    return [
      of('flights', 'flight', 'flights'),
      if ((counts['incomplete_flights'] ?? 0) > 0)
        of(
          'incomplete_flights',
          'flight needing information',
          'flights needing information',
        ),
      of('simulator_sessions', 'simulator session', 'simulator sessions'),
      of('aircraft', 'aircraft', 'aircraft'),
      of('licences', 'licence', 'licences'),
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final busy = _joining != null;
    return SyncPage(
      title: 'Two logbooks',
      children: [
        if (preview == null && _error == null)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (preview != null) ...[
          SyncText(
            'This device has ${_count(preview.onDevice)}.\n\n'
            'Online there are ${_count(preview.online)}.',
          ),
          if (preview.flightsOnBoth > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: NeuNote(
                '${preview.flightsOnBoth == 1 ? '1 flight' : '${preview.flightsOnBoth} flights'} '
                'left at the same minute in both but '
                '${preview.flightsOnBoth == 1 ? 'was' : 'were'} entered '
                'separately. If you keep both logbooks, any that are not '
                'identical count twice until you delete one of them.',
              ),
            ),
        ],
        if (_error case final error?) SyncText(error, isError: true),
        if (preview == null && _error != null)
          NeuButton(label: 'Try again', onPressed: _load),
        if (preview != null)
          for (final choice in const [
            JoinChoice.combine,
            JoinChoice.keepOnline,
            JoinChoice.addMissing,
            JoinChoice.keepDevice,
          ])
            NeuCard(
              radius: 18,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              onTap: busy ? null : () => _join(choice),
              child: NeuRowContent(
                title: _title(choice),
                subtitle: _detail(choice),
                chevron: !busy,
                trailing: _joining == choice
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
              ),
            ),
      ],
    );
  }
}
