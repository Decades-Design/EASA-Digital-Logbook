import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/crypto/account_keys.dart';
import '../widgets/adaptive.dart';
import '../widgets/neu.dart';
import 'sync_controller.dart';
import 'sync_email_screen.dart';
import 'sync_widgets.dart';

/// Signs in with the email and password. Closes with true once done.
class SyncSignInScreen extends ConsumerStatefulWidget {
  const SyncSignInScreen({super.key, this.email});

  final String? email;

  @override
  ConsumerState<SyncSignInScreen> createState() => _SyncSignInScreenState();
}

class _SyncSignInScreenState extends ConsumerState<SyncSignInScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!looksLikeEmail(_email.text) || _password.text.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final account = await ref.read(syncAccountProvider.future);
      await account.signIn(_email.text, _password.text);
      TextInput.finishAutofillContext();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is WrongSecret
            ? 'The email or the password is wrong.'
            : SyncProblem.of(error).asAnswer,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _byEmail(EmailReason reason) async {
    final done = await Navigator.of(context).push<bool>(
      AppPageRoute(
        builder: (_) => SyncEmailScreen(email: _email.text, reason: reason),
      ),
    );
    if ((done ?? false) && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => SyncPage(
    title: 'Sign in',
    children: [
      AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EmailField(controller: _email),
            const SizedBox(height: 14),
            PasswordField(controller: _password),
          ],
        ),
      ),
      const SizedBox(height: 18),
      if (_error case final error?) SyncText(error, isError: true),
      NeuButton(
        label: 'Sign in',
        style: NeuButtonStyle.accent,
        busy: _busy,
        onPressed: _busy ? null : _signIn,
      ),
      const SizedBox(height: 14),
      NeuButton(
        label: 'I forgot my password',
        onPressed: _busy ? null : () => _byEmail(EmailReason.forgotten),
      ),
      const SizedBox(height: 14),
      NeuButton(
        label: 'Use a device that already syncs',
        onPressed: _busy ? null : () => _byEmail(EmailReason.otherDevice),
      ),
    ],
  );
}
