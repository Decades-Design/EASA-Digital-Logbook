import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/adaptive.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import 'recovery_code_view.dart';
import 'sync_change_email_screen.dart';
import 'sync_conflicts_screen.dart';
import 'sync_controller.dart';
import 'sync_devices_screen.dart';
import 'sync_email_screen.dart';
import 'sync_join_screen.dart';
import 'sync_sign_in_screen.dart';
import 'sync_widgets.dart';

/// How syncing is doing, in one line.
String syncLabel(BuildContext context, AsyncValue<SyncState> sync) {
  final state = sync.value;
  if (state == null) return sync.hasError ? 'Could not load' : 'Loading…';
  if (state.email == null) return 'Off. Keep your logbook on several devices';
  if (state.running) return 'Syncing…';
  final conflicts = state.status.conflicts;
  return switch (state.problem) {
    SyncProblem.offline => 'Waiting for a connection',
    _? => 'Not syncing',
    null when conflicts > 0 =>
      conflicts == 1
          ? '1 entry was changed on two devices'
          : '$conflicts entries were changed on two devices',
    null => lastSyncLabel(context, state.status.lastSyncedAt),
  };
}

String lastSyncLabel(BuildContext context, DateTime? at) {
  if (at == null) return 'Not synced yet';
  final ago = DateTime.now().difference(at);
  return switch (ago.inMinutes) {
    < 1 => 'Synced just now',
    1 => 'Synced 1 minute ago',
    < 60 && final minutes => 'Synced $minutes minutes ago',
    < 120 => 'Synced 1 hour ago',
    < 1440 => 'Synced ${ago.inHours} hours ago',
    _ => 'Last synced ${context.dateFormat.format(localToday(at))}',
  };
}

/// Turns syncing on and off, and shows how it is doing.
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  bool _busy = false;

  SyncController get _controller => ref.read(syncControllerProvider.notifier);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Nothing on this page can be overtaken by a change from elsewhere.
    if (ModalRoute.of(context) case final route?) {
      final pages = ref.read(openPagesProvider);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) pages.allow(route);
      });
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Opens a page that signs this device in, and then syncs.
  Future<void> _signIn(Widget page) async {
    final done = await Navigator.of(
      context,
    ).push<bool>(AppPageRoute(builder: (_) => page));
    if (!(done ?? false) || !mounted) return;
    await _controller.connect();
    if (!mounted) return;
    if (ref.read(syncControllerProvider).value?.problem == SyncProblem.join) {
      await _choose();
    }
  }

  Future<void> _choose() => Navigator.of(
    context,
  ).push<void>(AppPageRoute(builder: (_) => const SyncJoinScreen()));

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _say(SyncProblem.of(error).asAnswer);
      await _controller.refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut(SyncState sync) async {
    final waiting = sync.status.waiting;
    if (await confirmAction(
      context,
      title: 'Sign out on this device?',
      message:
          'Your logbook stays here, but no longer syncs.'
          '${waiting == 0 ? '' : ' $waiting ${waiting == 1 ? 'change has' : 'changes have'} not been sent to your other devices yet.'}'
          ' To sign in again you need your password, or your recovery code and '
          'a code by email.',
      action: 'Sign out',
    )) {
      await _run(_controller.signOut);
    }
  }

  Future<void> _delete() async {
    if (await confirmAction(
      context,
      title: 'Delete your account?',
      message:
          'This deletes your account and the online copy of your logbook for '
          'good. The logbooks on your devices stay, but no longer sync.',
      action: 'Delete the account',
    )) {
      await _run(() async {
        final deleted = await _controller.deleteAccount();
        _say(
          deleted
              ? 'Your account and the online copy were deleted.'
              : 'The online copy was deleted. An older one, and your account '
                    'with it, are deleted within 30 days.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    return SyncPage(
      title: 'Syncing',
      children: switch (sync) {
        AsyncData(value: SyncState(email: null)) => _off(),
        AsyncData(:final value) => _on(value),
        AsyncError() => [const SyncText('Syncing could not be loaded.')],
        _ => [const Center(child: CircularProgressIndicator())],
      },
    );
  }

  Future<void> _keepKey(bool keep, String place) async {
    if (!keep &&
        !await confirmAction(
          context,
          title: 'Remove the key from your $place?',
          message:
              'If you forget your password after that, you need your recovery '
              'code or a device that still syncs.',
          action: 'Remove',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final done = await _controller.keepKeyInAccount(keep);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) return;
    _say(
      keep
          ? 'The key could not be saved. Your phone needs a screen lock and a '
                '$place for it.'
          : 'The key could not be removed. Please try again.',
    );
  }

  List<Widget> _off() => [
    const SyncText(
      'Keeps the same logbook on all your devices, and brings it back if you '
      'lose one. It is optional: without it, your logbook stays on this device '
      'only.\n\n'
      'Your logbook is locked on this device before it is sent, and only you '
      'have the key. We can’t read it. That also means we can’t open it for '
      'you, so you get a recovery code to keep somewhere safe.\n\n'
      'A saved signature and the app’s settings stay on this device.',
    ),
    if (ref.watch(keyBackupProvider)?.place case final place?)
      SyncText(
        'So that a forgotten password is no trouble, your phone also keeps the '
        'key in your $place, where only you can use it. You can turn that off '
        'here.',
      ),
    NeuButton(
      label: 'Create an account',
      style: NeuButtonStyle.accent,
      onPressed: () => _signIn(const SyncEmailScreen()),
    ),
    const SizedBox(height: 14),
    NeuButton(
      label: 'Sign in',
      onPressed: () => _signIn(const SyncSignInScreen()),
    ),
  ];

  List<Widget> _on(SyncState sync) {
    final (:waiting, :conflicts, :lastSyncedAt) = sync.status;
    final problem = sync.problem;
    final busy = _busy || sync.running;
    Widget row(String title, String subtitle, VoidCallback onTap) => NeuCard(
      radius: 18,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: busy ? null : onTap,
      child: NeuRowContent(title: title, subtitle: subtitle, chevron: true),
    );

    return [
      if (conflicts > 0) ...[
        NeuNotice(
          headline: conflicts == 1
              ? '1 entry was changed on two devices.'
              : '$conflicts entries were changed on two devices.',
          detail: 'Choose which version to keep.',
          onTap: () => Navigator.of(context).push<void>(
            AppPageRoute(builder: (_) => const SyncConflictsScreen()),
          ),
        ),
        const SizedBox(height: 18),
      ],
      NeuCard(
        radius: 18,
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: NeuRowContent(
          title: sync.running
              ? 'Syncing…'
              : problem != null
              ? 'Not syncing'
              : lastSyncLabel(context, lastSyncedAt),
          subtitle: switch (waiting) {
            _ when sync.running || problem != null && waiting == 0 =>
              sync.email,
            0 when conflicts > 0 => 'The rest is up to date · ${sync.email}',
            0 => 'Everything is up to date · ${sync.email}',
            1 => '1 change to send · ${sync.email}',
            _ => '$waiting changes to send · ${sync.email}',
          },
        ),
      ),
      if (problem != null) SyncText(problem.message, isError: true),
      switch (problem) {
        SyncProblem.signIn || SyncProblem.replaced => NeuButton(
          label: 'Sign in',
          style: NeuButtonStyle.accent,
          onPressed: busy
              ? null
              : () => _signIn(SyncSignInScreen(email: sync.email)),
        ),
        SyncProblem.join => NeuButton(
          label: 'Choose',
          style: NeuButtonStyle.accent,
          onPressed: busy ? null : _choose,
        ),
        _ => NeuButton(
          label: 'Sync now',
          style: NeuButtonStyle.accent,
          busy: sync.running,
          onPressed: busy ? null : () => _controller.sync(asked: true),
        ),
      },
      const SectionCaps('ACCOUNT', padding: EdgeInsets.fromLTRB(8, 30, 8, 10)),
      if (problem != SyncProblem.signIn && problem != SyncProblem.replaced) ...[
        row(
          'Your devices',
          'See which ones sync, add one or remove one',
          () => Navigator.of(
            context,
          ).push<void>(AppPageRoute(builder: (_) => const SyncDevicesScreen())),
        ),
        row(
          'Change the email',
          'Your other devices have to sign in again',
          () => Navigator.of(context).push<void>(
            AppPageRoute(builder: (_) => const SyncChangeEmailScreen()),
          ),
        ),
        row(
          'Change the password',
          'Your other devices have to sign in again',
          () => Navigator.of(context).push<void>(
            AppPageRoute(
              builder: (_) => _NewPasswordScreen(email: sync.email!),
            ),
          ),
        ),
        row(
          'Get a new recovery code',
          'The one you have now stops working',
          () => Navigator.of(
            context,
          ).push<void>(AppPageRoute(builder: (_) => const _NewCodeScreen())),
        ),
      ],
      if (ref.watch(keyBackupProvider)?.place case final place?)
        NeuCard(
          radius: 18,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: NeuRowContent(
            title: 'Key in your $place',
            subtitle: 'For a new phone or a forgotten password',
            trailing: Semantics(
              label: 'Key in your $place',
              child: Switch(
                value: ref.watch(keySavedProvider).value ?? false,
                onChanged: busy ? null : (keep) => _keepKey(keep, place),
              ),
            ),
          ),
        ),
      row(
        'Sign out',
        'Your logbook stays on this device',
        () => _signOut(sync),
      ),
      if (problem != SyncProblem.signIn && problem != SyncProblem.replaced)
        row(
          'Delete your account',
          'And the online copy of your logbook',
          _delete,
        ),
    ];
  }
}

class _NewPasswordScreen extends ConsumerStatefulWidget {
  const _NewPasswordScreen({required this.email});

  final String email;

  @override
  ConsumerState<_NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<_NewPasswordScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = passwordProblem(_password.text, email: widget.email);
    setState(() {
      _error = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    try {
      final account = await ref.read(syncAccountProvider.future);
      await account.changePassword(_password.text);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Password changed.')));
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
    title: 'Change the password',
    children: [
      const SyncText(
        'Your other devices stop syncing until you sign in there with the new '
        'password. Your recovery code stays the same.',
      ),
      PasswordField(controller: _password, isNew: true),
      const SizedBox(height: 18),
      if (_error case final error?) SyncText(error, isError: true),
      NeuButton(
        label: 'Save the new password',
        style: NeuButtonStyle.accent,
        busy: _busy,
        onPressed: _busy ? null : _save,
      ),
    ],
  );
}

class _NewCodeScreen extends ConsumerStatefulWidget {
  const _NewCodeScreen();

  @override
  ConsumerState<_NewCodeScreen> createState() => _NewCodeScreenState();
}

class _NewCodeScreenState extends ConsumerState<_NewCodeScreen> {
  // The controller has loaded it before this page can be opened.
  late final _account = ref.read(syncAccountProvider).requireValue;
  late final _code = _account.newCode();
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _account.changeCode(_code);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The new recovery code works now.')),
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
    title: 'New recovery code',
    children: [
      RecoveryCodeView(
        code: _code,
        busy: _busy,
        action: 'Use this code from now on',
        onSaved: _save,
      ),
      if (_error case final error?) ...[
        const SizedBox(height: 14),
        SyncText(error, isError: true),
      ],
    ],
  );
}

/// On the Logbook, when syncing needs the pilot.
class SyncNotice extends ConsumerWidget {
  const SyncNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(syncAddressProvider) == null) return const SizedBox.shrink();
    final sync = ref.watch(syncControllerProvider).value;
    final conflicts = sync?.status.conflicts ?? 0;
    final stopped = sync?.problem?.needsPilot ?? false;
    if (!stopped && conflicts == 0) return const SizedBox.shrink();
    return NeuNotice(
      headline: stopped
          ? 'Your logbook has stopped syncing.'
          : conflicts == 1
          ? '1 entry was changed on two devices.'
          : '$conflicts entries were changed on two devices.',
      detail: stopped ? 'See why.' : 'Choose which version to keep.',
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(
          builder: (_) =>
              stopped ? const SyncScreen() : const SyncConflictsScreen(),
        ),
      ),
    );
  }
}
