import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/crypto/account_keys.dart';
import '../../data/sync/crypto/recovery_code.dart';
import '../../data/sync/online/sync_account.dart';
import '../../data/sync/online/sync_api.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import '../theme/app_typography.dart';
import 'recovery_code_view.dart';
import 'sync_controller.dart';
import 'sync_widgets.dart';

enum EmailReason {
  newAccount,
  forgotten,

  /// To get the key from another device instead of typing the password.
  otherDevice,
}

enum _Step {
  email,
  code,

  /// For a new account, or for starting a new online copy.
  newPassword,
  recoveryCode,

  /// For a device that still has the key.
  resetHere,

  /// With the key from the pilot's Google or Apple account.
  savedKey,

  /// With the key from a device that syncs.
  otherDevice,

  /// With the recovery code, on any other device.
  unlock,
  noCode,
}

/// Creates an account, or gets into one without the password. Both
/// start with a code sent by email, and what the pilot has decides how it goes
/// on. Closes with true once this device is signed in.
class SyncEmailScreen extends ConsumerStatefulWidget {
  const SyncEmailScreen({
    super.key,
    this.email,
    this.reason = EmailReason.newAccount,
  });

  final String? email;
  final EmailReason reason;

  @override
  ConsumerState<SyncEmailScreen> createState() => _SyncEmailScreenState();
}

class _SyncEmailScreenState extends ConsumerState<SyncEmailScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _recovery = TextEditingController();

  _Step _step = _Step.email;
  bool _busy = false;
  String? _error;

  late SyncAccount _account;
  late String _request;
  late EmailSignIn _pilot;
  late RecoveryCode _newCode;
  late DeviceCode _deviceCode;
  Timer? _looking;

  bool get _isNew => widget.reason == EmailReason.newAccount;

  @override
  void dispose() {
    _looking?.cancel();
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _recovery.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, {String wrong = ''}) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = switch (error) {
          WrongSecret() => wrong,
          SyncAlreadyStarted() =>
            'Another device started an online copy just now. Go back and start '
                'again with a new code.',
          SyncSignInNeeded() =>
            'That took too long. Go back and start again with a new code.',
          _ => SyncProblem.of(error).asAnswer,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(_Step step) {
    _looking?.cancel();
    setState(() {
      _step = step;
      _error = null;
    });
  }

  void _askOtherDevice() {
    _deviceCode = _account.newDeviceCode();
    _show(_Step.otherDevice);
    _lookAgain();
  }

  void _lookAgain() =>
      _looking = Timer(const Duration(seconds: 3), () => unawaited(_look()));

  /// Asks the server whether the other device has sent the key.
  Future<void> _look() async {
    final code = _deviceCode;
    String? error;
    try {
      if (await _account.takeKey(_pilot, code)) return _finish();
    } on WrongSecret {
      error =
          'The code typed on the other device was not this one. Type this one '
          'there.';
    } on SyncSignInNeeded {
      error = 'That took too long. Go back and start again with a new code.';
    } catch (problem) {
      // Goes away by itself, or stays on the screen.
      error = SyncProblem.of(problem).asAnswer;
    }
    if (!mounted || _step != _Step.otherDevice || code != _deviceCode) return;
    setState(() => _error = error ?? _error);
    _lookAgain();
  }

  Future<void> _sendCode() async {
    if (!looksLikeEmail(_email.text)) {
      setState(() => _error = 'Enter your email address.');
      return;
    }
    await _run(() async {
      _account = await ref.read(syncAccountProvider.future);
      _request = await _account.requestCode(_email.text);
      _code.clear();
      if (mounted) _show(_Step.code);
    });
  }

  Future<void> _enterCode() =>
      _run(wrong: 'That code is wrong or too old.', () async {
        _pilot = await _account.enterCode(_email.text, _request, _code.text);
        if (!mounted) return;
        if (widget.reason == EmailReason.otherDevice && _pilot.open != null) {
          _askOtherDevice();
        } else if (_account.hasKeyOf(_pilot)) {
          _show(_Step.resetHere);
        } else if (await _keyIsSaved()) {
          _show(_Step.savedKey);
        } else if (_pilot.logbooks.isNotEmpty) {
          _show(_Step.unlock);
        } else if (!_isNew) {
          _show(_Step.newPassword);
          _error =
              'There is no account with this email yet. You can create one '
              'here, or go back and try another email.';
        } else {
          _show(_Step.newPassword);
        }
      });

  Future<bool> _keyIsSaved() async {
    try {
      return await _account.hasSavedKeyOf(_pilot);
    } catch (error) {
      // The recovery code still works.
      debugPrint('the saved key could not be read: $error');
      return false;
    }
  }

  bool _passwordIsFine() {
    final problem = passwordProblem(_password.text, email: _email.text);
    if (problem != null) setState(() => _error = problem);
    return problem == null;
  }

  void _showNewCode() {
    if (!_passwordIsFine()) return;
    FocusScope.of(context).unfocus();
    _newCode = _account.newCode();
    _show(_Step.recoveryCode);
  }

  Future<void> _start() => _run(() async {
    await _account.start(
      _pilot,
      _password.text,
      _newCode,
      replace: _pilot.open != null,
    );
    _finish();
  });

  Future<void> _resetHere() async {
    if (!_passwordIsFine()) return;
    await _run(() async {
      await _account.changePassword(_password.text, pilot: _pilot);
      _finish();
    });
  }

  Future<void> _useSavedKey() async {
    if (!_passwordIsFine()) return;
    await _run(
      wrong:
          'The saved key no longer fits. Go back and use your recovery code.',
      () async {
        await _account.unlockWithSavedKey(_pilot, _password.text);
        _finish();
      },
    );
  }

  Future<void> _unlock() async {
    final code = RecoveryCode.tryParse(_recovery.text);
    if (code == null) {
      setState(
        () => _error =
            'There is a typing mistake in the recovery code. It has 28 letters '
            'and digits.',
      );
      return;
    }
    if (!_passwordIsFine()) return;
    await _run(wrong: 'This recovery code is not for your logbook.', () async {
      final open = _pilot.open;
      if (open != null) {
        try {
          await _account.unlock(_pilot, open, code, _password.text);
          return _finish();
        } on WrongSecret {
          final others = _pilot.logbooks.length > 1;
          if (!others || !mounted || !await _mayUseOlder(open)) rethrow;
        }
      }
      for (final copy in _pilot.logbooks) {
        if (identical(copy, open)) continue;
        try {
          await _account.unlock(_pilot, copy, code, _password.text);
          return _finish();
        } on WrongSecret {
          continue;
        }
      }
      throw WrongSecret();
    });
  }

  Future<bool> _mayUseOlder(OnlineCopy open) => confirmAction(
    context,
    title: 'Look in your older copies?',
    message:
        'This recovery code is not for your current online copy, started '
        '${_day(open.started)}. It may be for one that was replaced. If it is, '
        'that one becomes the current copy again on all your devices, and the '
        'other is deleted after 30 days.',
    action: 'Look',
  );

  String _day(DateTime time) => context.dateFormat.format(localToday(time));

  Future<void> _startAgain() async {
    final sure = await confirmAction(
      context,
      title: 'Start a new online copy?',
      message:
          'The logbook on this device becomes the new online copy. The old one '
          'can no longer be used by your other devices, and is deleted after '
          '30 days. Until then your old recovery code still opens it.',
      action: 'Start again',
    );
    if (sure && mounted) {
      _password.clear();
      _show(_Step.newPassword);
    }
  }

  void _finish() {
    TextInput.finishAutofillContext();
    if (mounted) Navigator.of(context).pop(true);
  }

  Widget _button(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(top: 18),
    child: NeuButton(
      label: label,
      style: NeuButtonStyle.accent,
      busy: _busy,
      onPressed: _busy ? null : onPressed,
    ),
  );

  Widget _otherButton(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: NeuButton(label: label, onPressed: _busy ? null : onPressed),
  );

  @override
  Widget build(BuildContext context) {
    final problem = _error == null
        ? const <Widget>[]
        : [const SizedBox(height: 14), SyncText(_error!, isError: true)];
    return SyncPage(
      title: switch (_step) {
        _Step.recoveryCode => 'Your recovery code',
        _Step.noCode => 'Without the recovery code',
        _Step.otherDevice => 'Use another device',
        _ when widget.reason == EmailReason.otherDevice => 'Use another device',
        _ when !_isNew => 'Forgotten password',
        _ => 'Create an account',
      },
      children: switch (_step) {
        _Step.email => [
          SyncText(
            !_isNew
                ? 'We send a code to your email, to check that it is yours.'
                : 'We send a code to your email, to check that it is yours. '
                      'You need it again if you ever forget your password.',
          ),
          EmailField(controller: _email),
          ...problem,
          _button('Send the code', _sendCode),
        ],
        _Step.code => [
          SyncText(
            'Enter the code we sent to ${_email.text.trim()}. It works for 10 '
            'minutes. If nothing arrives, look in your spam folder.',
          ),
          NeuTextField(
            label: 'Code',
            controller: _code,
            mono: true,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
          ),
          ...problem,
          _button('Continue', _enterCode),
          _otherButton('Send another code', _sendCode),
          _otherButton('Change the email', () => _show(_Step.email)),
        ],
        _Step.newPassword => [
          const SyncText(
            'Choose a password for your account. It also locks your logbook, '
            'so we can’t look it up or send it to you.',
          ),
          PasswordField(controller: _password, isNew: true),
          ...problem,
          _button('Continue', _showNewCode),
        ],
        _Step.recoveryCode => [
          RecoveryCodeView(
            code: _newCode,
            busy: _busy,
            action: 'Turn on syncing',
            onSaved: _start,
          ),
          ...problem,
        ],
        _Step.resetHere => [
          const SyncText(
            'This device still has the key to your logbook, so all you need is '
            'a new password. Your other devices have to sign in again with it.',
          ),
          PasswordField(controller: _password, isNew: true),
          ...problem,
          _button('Save the new password', _resetHere),
        ],
        _Step.savedKey => [
          SyncText(
            'The key to your logbook was in your ${_account.backup!.place}, so '
            'all you need is a new password. Your other devices have to sign in '
            'again with it.',
          ),
          PasswordField(controller: _password, isNew: true),
          ...problem,
          _button('Save the new password', _useSavedKey),
          _otherButton(
            'Use my recovery code instead',
            () => _show(_Step.unlock),
          ),
        ],
        _Step.otherDevice => [
          const SyncText(
            'On a device that syncs, open Settings, Syncing, Your devices, and '
            'choose “Add a device”. Type this code there:',
          ),
          NeuWell(
            padding: const EdgeInsets.all(16),
            child: Text(
              '$_deviceCode',
              textAlign: TextAlign.center,
              style: AppMonoText.value(
                Theme.of(context).colorScheme.onSurface,
                size: 20,
                weight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 14),
          const SyncText(
            'Keep this page open. It goes on by itself once the code is typed. '
            'Your password stays as it is.',
          ),
          ...problem,
          _otherButton(
            'Use my recovery code instead',
            () => _show(_Step.unlock),
          ),
        ],
        _Step.unlock => [
          SyncText(
            '${!_isNew ? '' : 'You already have an account. If you '
                      'know your password, go back and choose “Sign in”.\n\n'}'
            'Your logbook is locked, and we don’t have the key. Your recovery '
            'code opens it. Then choose a new password.',
          ),
          NeuTextField(
            label: 'Recovery code',
            controller: _recovery,
            mono: true,
            maxLines: 2,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 14),
          PasswordField(controller: _password, isNew: true),
          ...problem,
          _button('Open my logbook', _unlock),
          if (_pilot.open != null)
            _otherButton('Use a device that still syncs', _askOtherDevice),
          _otherButton(
            'I don’t have the recovery code',
            () => _show(_Step.noCode),
          ),
        ],
        _Step.noCode => [
          const SectionCaps('IF ANOTHER DEVICE STILL SYNCS'),
          const SyncText('It can open your logbook here. Nothing is lost.'),
          if (_pilot.open != null)
            _otherButton('Use that device', _askOtherDevice),
          const SizedBox(height: 22),
          const SectionCaps('IF NONE DOES'),
          const SyncText(
            'Then nobody can open the online copy any more, not even we can. '
            'You can start a new one from the logbook on this device.',
          ),
          _button('Start a new online copy', _startAgain),
          _otherButton('Back to the recovery code', () => _show(_Step.unlock)),
        ],
      },
    );
  }
}
