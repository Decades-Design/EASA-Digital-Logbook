import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/sync/crypto/recovery_code.dart';
import '../theme/app_typography.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'sync_widgets.dart';

/// Shows a new recovery code, and goes on only when the pilot has kept it.
class RecoveryCodeView extends StatefulWidget {
  const RecoveryCodeView({
    super.key,
    required this.code,
    required this.action,
    required this.onSaved,
    this.busy = false,
  });

  final RecoveryCode code;
  final String action;
  final VoidCallback onSaved;
  final bool busy;

  @override
  State<RecoveryCodeView> createState() => _RecoveryCodeViewState();
}

class _RecoveryCodeViewState extends State<RecoveryCodeView> {
  final _typed = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _check() {
    // As forgiving as reading a whole code is.
    final start = widget.code.symbols.substring(0, 24);
    final right =
        RecoveryCode.tryParse('$start${_typed.text}')?.symbols ==
        widget.code.symbols;
    setState(() => _wrong = !right);
    if (right) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SyncText(
        'This code opens your logbook if you forget your password or lose your '
        'devices. Write it down, or keep it in a password manager, and not only '
        'on this device.\n\n'
        'We don’t have it and can’t send it to you. Without the code, the '
        'password and a device that syncs, nobody can open the online copy.',
      ),
      NeuWell(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          '${widget.code}',
          textAlign: TextAlign.center,
          style: AppMonoText.value(
            Theme.of(context).colorScheme.onSurface,
            size: 18,
            weight: FontWeight.w600,
          ),
        ),
      ),
      const SizedBox(height: 14),
      NeuButton(
        label: 'Copy the code',
        onPressed: () {
          Clipboard.setData(ClipboardData(text: '${widget.code}'));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('The recovery code was copied.')),
          );
        },
      ),
      const SizedBox(height: 22),
      NeuTextField(
        label: 'Its last four characters, to show that you kept it',
        controller: _typed,
        mono: true,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.characters,
      ),
      const SizedBox(height: 14),
      if (_wrong)
        const SyncText(
          'Those are not its last four characters.',
          isError: true,
        ),
      NeuButton(
        label: widget.action,
        style: NeuButtonStyle.accent,
        busy: widget.busy,
        onPressed: widget.busy ? null : _check,
      ),
    ],
  );
}
