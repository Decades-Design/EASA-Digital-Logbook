import 'dart:convert';
import 'dart:typed_data';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/crypto/recovery_code.dart';
import 'package:easa_digital_log/data/sync/online/key_backup.dart';
import 'package:easa_digital_log/data/sync/online/key_store.dart';
import 'package:flutter/material.dart';
import 'package:sodium/sodium_sumo.dart';

/// Checks on a real phone or tablet what tests on a computer can't: that the
/// encryption compiled for it works, and that it can keep a key.
///
///     flutter run -t tool/check_encryption.dart
///
/// Shows only the result, in place of the app. It doesn't open the logbook,
/// and `flutter run` puts the app back.
void main() => runApp(
  MaterialApp(
    home: EncryptionCheck(
      store: const PhoneKeyStore(),
      backup: phoneKeyBackup(),
    ),
  ),
);

// A key, and a line locked with it, made on a Linux computer. Opening them
// here shows that devices of different kinds understand each other.
const _account = 'madeelsewhere00';
const _password = 'glider teapot rain';
const _text = 'EDDB to EDDH, 1:05';
const _passwordLock =
    '{"salt":"FcvTw2ig4+tUg4hKYQdfQQ==","passes":3,"memory":67108864,"box":'
    '"YTgsJgRYxKyLeCMl7/ZQg0CZJfZkJmIQhYBfwg+/KOrXeXWz3h5N1ciL3FuXVnlozFw21'
    '/O7vuNLZZWWDijgrTs1QpGwdxKE"}';
const _codeLock =
    '{"salt":"","passes":0,"memory":0,"box":"qDWDHLj9llu0BDgQAS8lFtfg6NSmzw'
    'JwcAsDPSRggp6QSIxHFMEMC/vsDYzaE6JD7A6NsnUhoMK9W205fIb0ehuqlggQAT3z"}';
const _box =
    'LYQphzQkpxQJu+cmDS48wWf1m43bi/oVL7T9JLKGanbAlOdE3eTM1H2JA9/+LKdpU0gSRr'
    'KXP2T7Rw==';

class EncryptionCheck extends StatefulWidget {
  const EncryptionCheck({super.key, required this.store, this.backup});

  final KeyStore store;
  final KeyBackup? backup;

  @override
  State<EncryptionCheck> createState() => _EncryptionCheckState();
}

class _EncryptionCheckState extends State<EncryptionCheck> {
  final _lines = <String>[];
  bool? _passed;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _step(String name, Future<void> Function() check) async {
    final watch = Stopwatch()..start();
    await check();
    if (mounted) {
      setState(() => _lines.add('$name: OK, ${watch.elapsedMilliseconds} ms'));
    }
  }

  Future<void> _keep(KeyStore store) async {
    // Someone's key is in here. Reading it shows as much.
    if (await store.read() != null) return;
    await store.write('check');
    final kept = await store.read();
    await store.delete();
    if (kept != 'check' || await store.read() != null) {
      throw StateError('Kept "$kept"');
    }
  }

  Future<void> _run() async {
    var passed = false;
    try {
      late final SodiumSumo sodium;
      await _step('Load the encryption', () async {
        sodium = await SodiumSumoInit.init();
      });
      KeyLock lock(String json) =>
          KeyLock.fromJson((jsonDecode(json) as Map).cast());
      void read(AccountKeys keys) {
        final text = utf8.decode(keys.unseal(base64Decode(_box), ['check']));
        keys.dispose();
        if (text != _text) throw StateError('Read "$text"');
      }

      await _step('Open with a password what a computer locked', () async {
        final locked = lock(_passwordLock);
        final password = await StretchedPassword.from(
          sodium,
          _password,
          salt: locked.salt,
          passes: locked.passes,
          memory: locked.memory,
        );
        read(AccountKeys.openWithPassword(sodium, _account, locked, password));
      });
      await _step('Open it with a recovery code', () async {
        read(
          AccountKeys.openWithCode(
            sodium,
            _account,
            lock(_codeLock),
            RecoveryCode.tryParse('0' * 28)!,
          ),
        );
      });
      await _step('Lock 1,000 records and open them', () async {
        final keys = AccountKeys.create(sodium);
        final record = Uint8List(1024);
        for (var i = 0; i < 1000; i++) {
          keys.unseal(keys.seal(record, [i]), [i]);
        }
        keys.dispose();
      });
      await _step(
        'Keep a key in the protected storage',
        () => _keep(widget.store),
      );
      if (widget.backup case final backup?) {
        late final bool safe;
        await _step('Ask whether the ${backup.place} is safe', () async {
          safe = await backup.isSafe();
        });
        if (mounted) {
          setState(
            () => _lines.add(
              safe
                  ? 'It is, so the app would save the key there'
                  : 'It is not, so the app would not save the key there. '
                        'Is there a screen lock?',
            ),
          );
        }
        await _step('Keep a key for the ${backup.place}', () => _keep(backup));
      }
      passed = true;
    } catch (error, stack) {
      debugPrint('$error\n$stack');
      if (mounted) setState(() => _lines.add('FAILED: $error'));
    }
    debugPrint(
      'ENCRYPTION CHECK ${passed ? 'PASSED' : 'FAILED'}\n${_lines.join('\n')}',
    );
    if (mounted) setState(() => _passed = passed);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(switch (_passed) {
            null => 'Checking…',
            true => 'All checks passed',
            false => 'A check failed',
          }, style: Theme.of(context).textTheme.headlineMedium),
          for (final line in _lines)
            Padding(padding: const EdgeInsets.only(top: 16), child: Text(line)),
        ],
      ),
    ),
  );
}
