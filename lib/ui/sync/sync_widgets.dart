import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';

/// The frame of every syncing page.
class SyncPage extends StatelessWidget {
  const SyncPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          PushedScreenBar(title: title),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class SyncText extends StatelessWidget {
  const SyncText(this.text, {super.key, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Semantics(
        liveRegion: isError,
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: isError ? theme.colorScheme.error : context.inkTiers.muted,
          ),
        ),
      ),
    );
  }
}

class EmailField extends StatelessWidget {
  const EmailField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => NeuTextField(
    label: 'Email',
    controller: controller,
    keyboardType: TextInputType.emailAddress,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: const [AutofillHints.username, AutofillHints.email],
  );
}

/// There is no second field to repeat it in: the pilot can look at it instead.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.isNew = false,
  });

  final TextEditingController controller;
  final bool isNew;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => NeuTextField(
    label: widget.isNew ? 'New password' : 'Password',
    controller: widget.controller,
    obscureText: !_shown,
    keyboardType: TextInputType.visiblePassword,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    trailing: NeuFieldAction(
      icon: _shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
      tooltip: _shown ? 'Hide password' : 'Show password',
      onPressed: () => setState(() => _shown = !_shown),
    ),
    below: widget.isNew
        ? Text(
            'At least $passwordLength characters. Three or four words that '
            'don’t belong together are easy to remember.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
          )
        : null,
  );
}

/// It protects the logbook even from someone who has everything on the server,
/// and who could try passwords for as long as they like.
const passwordLength = 12;

/// What is wrong with a new [password], or null.
String? passwordProblem(String password, {required String email}) {
  final text = password.toLowerCase();
  final name = email.split('@').first.trim().toLowerCase();
  if (password.runes.length < passwordLength) {
    return 'The password needs at least $passwordLength characters.';
  }
  final guessable =
      text.runes.toSet().length < 6 ||
      '01234567890123456789'.contains(text) ||
      RegExp('^(password|passwort|qwertyuiop|abcdefghi)').hasMatch(text) ||
      (name.length > 3 &&
          text.replaceAll(name, '').runes.length < passwordLength ~/ 2);
  return guessable ? 'That password is too easy to guess.' : null;
}

bool looksLikeEmail(String text) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text.trim());
