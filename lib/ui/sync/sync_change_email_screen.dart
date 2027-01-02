import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/crypto/account_keys.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'sync_controller.dart';
import 'sync_widgets.dart';

/// Moves the account to another email, once a code sent there shows that it is
/// the pilot's.
class SyncChangeEmailScreen extends ConsumerStatefulWidget {
  const SyncChangeEmailScreen({super.key});

  @override
  ConsumerState<SyncChangeEmailScreen> createState() =>
      _SyncChangeEmailScreenState();
}

class _SyncChangeEmailScreenState extends ConsumerState<SyncChangeEmailScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();

  /// Where the code went. Null before that.
  String? _sentTo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is WrongSecret
              ? 'That code is wrong or too old.'
              : SyncProblem.of(error).asAnswer,
        );
      }
      await ref.read(syncControllerProvider.notifier).refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    final now = ref.read(syncControllerProvider).value?.email;
    if (!looksLikeEmail(email) || email.toLowerCase() == now?.toLowerCase()) {
      setState(() => _error = 'Enter your new email address.');
      return;
    }
    await _run(() async {
      final account = await ref.read(syncAccountProvider.future);
      await account.requestNewEmail(email);
      _code.clear();
      if (mounted) setState(() => _sentTo = email);
    });
  }

  Future<void> _confirm() => _run(() async {
    final account = await ref.read(syncAccountProvider.future);
    await account.changeEmail(_sentTo!, _code.text);
    await ref.read(syncControllerProvider.notifier).refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Email changed.')));
    Navigator.of(context).pop();
  });

  @override
  Widget build(BuildContext context) {
    final sentTo = _sentTo;
    return SyncPage(
      title: 'Change the email',
      children: [
        if (sentTo == null) ...[
          const SyncText(
            'We send a code to your new email, to check that it is yours. Your '
            'password and recovery code stay the same. Your other devices stop '
            'syncing until you sign in there with the new email.',
          ),
          EmailField(controller: _email),
        ] else ...[
          SyncText(
            'Enter the code we sent to $sentTo. It works for 10 minutes. If '
            'nothing arrives, look in your spam folder.',
          ),
          NeuTextField(
            label: 'Code',
            controller: _code,
            mono: true,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
          ),
        ],
        const SizedBox(height: 18),
        if (_error case final error?) SyncText(error, isError: true),
        NeuButton(
          label: sentTo == null ? 'Send the code' : 'Change the email',
          style: NeuButtonStyle.accent,
          busy: _busy,
          onPressed: _busy ? null : (sentTo == null ? _send : _confirm),
        ),
        if (sentTo != null) ...[
          const SizedBox(height: 14),
          NeuButton(
            label: 'Send another code',
            onPressed: _busy ? null : _send,
          ),
          const SizedBox(height: 14),
          NeuButton(
            label: 'Use a different email',
            onPressed: _busy
                ? null
                : () => setState(() {
                    _sentTo = null;
                    _error = null;
                  }),
          ),
        ],
      ],
    );
  }
}
