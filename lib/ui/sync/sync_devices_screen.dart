import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/crypto/recovery_code.dart';
import '../../data/sync/online/sync_account.dart';
import '../widgets/adaptive.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'recovery_code_view.dart';
import 'sync_controller.dart';
import 'sync_widgets.dart';

/// Asked anew each time the page opens.
final syncDevicesProvider = FutureProvider.autoDispose<List<SyncDevice>>(
  (ref) async => (await ref.watch(syncAccountProvider.future)).devices(),
  // The page offers to try again.
  retry: (_, _) => null,
);

/// The devices that sync. Adds one that has no password, and removes one.
class SyncDevicesScreen extends ConsumerWidget {
  const SyncDevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> open(Widget page) async {
      await Navigator.of(
        context,
      ).push<void>(AppPageRoute(builder: (_) => page));
      ref.invalidate(syncDevicesProvider);
    }

    String seen(SyncDevice device) {
      final day = localToday(device.lastSeen);
      return device.lastSeen.isAfter(
            DateTime.now().subtract(const Duration(days: 1)),
          )
          ? 'Synced in the last day'
          : 'Last synced ${context.dateFormat.format(day)}';
    }

    return SyncPage(
      title: 'Your devices',
      children: switch (ref.watch(syncDevicesProvider)) {
        AsyncData(:final value) => [
          const SyncText(
            'These devices sync your logbook. If you don’t know one, or no '
            'longer have it, remove it.',
          ),
          for (final device in value)
            NeuCard(
              radius: 18,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              onTap: device.isThisOne
                  ? null
                  : () => open(_RemoveDeviceScreen(device: device)),
              child: NeuRowContent(
                title: device.name ?? 'Unknown device',
                subtitle: device.isThisOne ? 'This device' : seen(device),
                chevron: !device.isThisOne,
              ),
            ),
          const SizedBox(height: 18),
          NeuButton(
            label: 'Add a device',
            style: NeuButtonStyle.accent,
            onPressed: () => open(const _AddDeviceScreen()),
          ),
        ],
        AsyncError(:final error) => [
          SyncText(SyncProblem.of(error).asAnswer, isError: true),
          NeuButton(
            label: 'Try again',
            onPressed: () => ref.invalidate(syncDevicesProvider),
          ),
        ],
        _ => [const Center(child: CircularProgressIndicator())],
      },
    );
  }
}

/// Gives the key to a device that shows a code.
class _AddDeviceScreen extends ConsumerStatefulWidget {
  const _AddDeviceScreen();

  @override
  ConsumerState<_AddDeviceScreen> createState() => _AddDeviceScreenState();
}

class _AddDeviceScreenState extends ConsumerState<_AddDeviceScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _give() async {
    final code = DeviceCode.tryParse(_code.text);
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = code != null;
      _error = code == null
          ? 'There is a typing mistake in the code. It has 16 letters and '
                'digits.'
          : null;
    });
    if (code == null) return;
    try {
      final account = await ref.read(syncAccountProvider.future);
      await account.giveKey(code);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Done. The new device goes on by itself.'),
        ),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = SyncProblem.of(error).asAnswer);
      await ref.read(syncControllerProvider.notifier).refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SyncPage(
    title: 'Add a device',
    children: [
      const SyncText(
        'On the new device, open Settings, Syncing, “Sign in”, and choose “Use '
        'a device that already syncs”. After a code by email it shows another '
        'code. Type that one here.\n\n'
        'It opens your logbook there, so only type a code that you see on your '
        'own device.',
      ),
      NeuTextField(
        label: 'Code on the new device',
        controller: _code,
        mono: true,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.characters,
      ),
      const SizedBox(height: 18),
      if (_error case final error?) SyncText(error, isError: true),
      NeuButton(
        label: 'Add the device',
        style: NeuButtonStyle.accent,
        busy: _busy,
        onPressed: _busy ? null : _give,
      ),
    ],
  );
}

/// Shuts out a device with a new key, which takes a new password and recovery
/// code: they are what the key is locked with.
class _RemoveDeviceScreen extends ConsumerStatefulWidget {
  const _RemoveDeviceScreen({required this.device});

  final SyncDevice device;

  @override
  ConsumerState<_RemoveDeviceScreen> createState() =>
      _RemoveDeviceScreenState();
}

class _RemoveDeviceScreenState extends ConsumerState<_RemoveDeviceScreen> {
  final _password = TextEditingController();
  RecoveryCode? _code;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _toCode() {
    final problem = passwordProblem(
      _password.text,
      email: ref.read(syncControllerProvider).value?.email ?? '',
    );
    FocusScope.of(context).unfocus();
    setState(() {
      _error = problem;
      if (problem == null) {
        // Loaded, or there would be no list to come from.
        _code = ref.read(syncAccountProvider).requireValue.newCode();
      }
    });
  }

  Future<void> _remove() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final controller = ref.read(syncControllerProvider.notifier);
    try {
      final account = await ref.read(syncAccountProvider.future);
      await account.changeKey(_password.text, _code!);
      TextInput.finishAutofillContext();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Device removed.')));
        Navigator.of(context).pop();
      }
      // Also puts the new key in the pilot's Google or Apple account.
      await controller.connect();
    } catch (error) {
      if (mounted) setState(() => _error = SyncProblem.of(error).asAnswer);
      await controller.refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return SyncPage(
      title: code == null ? 'Remove a device' : 'New recovery code',
      children: [
        if (code == null) ...[
          SyncText(
            '${widget.device.name ?? 'This device'} will no longer sync or open '
            'your online logbook. What is on it already stays there, so erase '
            'the device too if you still can.\n\n'
            'To keep it out, your logbook gets a new key. That takes a new '
            'password and a new recovery code, and your other devices have to '
            'sign in again.',
          ),
          PasswordField(controller: _password, isNew: true),
          const SizedBox(height: 18),
        ] else
          RecoveryCodeView(
            code: code,
            busy: _busy,
            action: 'Remove the device',
            onSaved: _remove,
          ),
        if (_error case final error?) ...[
          const SizedBox(height: 14),
          SyncText(error, isError: true),
        ],
        if (code == null)
          NeuButton(
            label: 'Continue',
            style: NeuButtonStyle.accent,
            onPressed: _toCode,
          ),
      ],
    );
  }
}
