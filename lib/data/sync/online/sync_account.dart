import 'dart:convert';

import 'package:sodium/sodium_sumo.dart';

import '../crypto/account_keys.dart';
import '../crypto/locked_sync_server.dart';
import '../crypto/recovery_code.dart';
import '../sync_server.dart';
import 'key_backup.dart';
import 'key_store.dart';
import 'sync_api.dart';

/// There is a logbook online already. [SyncAccount.start] needs to be told
/// that it is to be replaced.
class SyncAlreadyStarted implements Exception {}

/// A pilot who showed that an email address is theirs, with the code sent to
/// it. That is all they showed: nothing of theirs is unlocked yet.
class EmailSignIn {
  EmailSignIn._(this.email, this._token, this.logbooks);

  final String email;
  final String _token;

  /// The newest first. Empty for a new pilot. One that is closed was replaced,
  /// and is deleted for good 30 days after that.
  final List<OnlineCopy> logbooks;

  OnlineCopy? get open =>
      logbooks.where((logbook) => logbook.closed == null).firstOrNull;
}

/// A logbook online, as someone sees it who can't unlock it.
class OnlineCopy {
  OnlineCopy._(this.id, this.started, this.closed, this._codeLock);

  final String id;
  final DateTime started;
  final DateTime? closed;
  final KeyLock _codeLock;
}

/// Who is signed in on this device, and what they can do about their account.
///
/// Forgetting the password loses nothing as long as the pilot has a device with
/// the key ([changePassword], also when it was signed out), the recovery code
/// ([unlock]) or the key saved in their Google or Apple account
/// ([unlockWithSavedKey]). Otherwise all that is left is to [start] again.
class SyncAccount {
  SyncAccount(
    this._sodium,
    this._api,
    this._store, {
    this._now = DateTime.now,
    this.backup,
  });

  final SodiumSumo _sodium;
  final SyncApi _api;
  final KeyStore _store;
  final DateTime Function() _now;

  /// Null where the phone has no such place.
  final KeyBackup? backup;

  _Saved? _saved;

  /// Reads who was signed in when the app last ran. Call before anything else.
  Future<void> load() async {
    final text = await _store.read();
    _saved = text == null ? null : _Saved.fromJson(_sodium, text);
  }

  /// Null if this device has no key, so that syncing is off.
  String? get email => _saved?.email;

  /// False if the pilot has to sign in again before it syncs.
  bool get signedIn => _saved?.token != null;

  /// Whether this device can set a new password for [pilot] without their
  /// recovery code. Not with the key of a copy that was replaced since: that
  /// would put the old one back.
  bool hasKeyOf(EmailSignIn pilot) =>
      _saved != null && pilot.open?.id == _saved!.keys.account;

  /// For the engine. Throws [SyncSignInNeeded] unless [signedIn].
  Future<SyncServer> server() async {
    await _refresh();
    final saved = _signedIn;
    return _WatchedServer(
      this,
      LockedSyncServer(
        OnlineLogbook(
          _api,
          id: saved.keys.account,
          token: saved.token!,
          proof: _proof(saved.keys),
        ),
        _sodium,
        saved.keys,
      ),
    );
  }

  // ---- Signing in

  /// Sends a code to [email], to sign up or after a forgotten password. What it
  /// gives belongs to [enterCode].
  Future<String> requestCode(String email) async {
    final answer = await _api.call(
      'POST',
      '$_pilots/request-otp',
      body: {'email': email.trim()},
    );
    return answer['otpId']! as String;
  }

  /// Throws [WrongSecret] if [code] isn't the one sent, or is too old.
  Future<EmailSignIn> enterCode(
    String email,
    String request,
    String code,
  ) async {
    final token = await _authenticate('auth-with-otp', {
      'otpId': request,
      'password': code.replaceAll(RegExp(r'\s'), ''),
    });
    final answer = await _api.call('GET', '/api/sync/logbooks', token: token);
    DateTime? time(Object? value) =>
        value == null ? null : DateTime.parse(value as String);
    return EmailSignIn._(email.trim(), token, [
      for (final row
          in (answer['logbooks']! as List).cast<Map<String, Object?>>())
        OnlineCopy._(
          row['id']! as String,
          time(row['created'])!,
          time(row['closed']),
          KeyLock.fromJson((row['codeLock']! as Map).cast()),
        ),
    ]);
  }

  /// Throws [WrongSecret] if the email or password is wrong.
  Future<void> signIn(String email, String password) async {
    final numbers = await _api.call(
      'POST',
      '/api/sync/password/salt',
      body: {'email': email.trim()},
    );
    final stretched = await StretchedPassword.from(
      _sodium,
      password,
      salt: base64Decode(numbers['salt']! as String),
      passes: numbers['passes']! as int,
      memory: numbers['memory']! as int,
    );
    try {
      final secret = base64Encode(stretched.signInSecret);
      final token = await _authenticate('auth-with-password', {
        'identity': email.trim(),
        'password': secret,
      });
      final answer = await _api.call(
        'POST',
        '/api/sync/password/lock',
        body: {'signInSecret': secret},
        token: token,
      );
      final keys = AccountKeys.openWithPassword(
        _sodium,
        answer['id']! as String,
        KeyLock.fromJson((answer['lock']! as Map).cast()),
        stretched,
      );
      await _save(_Saved(email.trim(), token, _now(), keys));
    } finally {
      stretched.dispose();
    }
  }

  // ---- Unlocking or starting an online logbook

  RecoveryCode newCode() => RecoveryCode.random(_sodium);

  /// Starts an online copy, empty until the first sync. The pilot has to have
  /// written down [code] before. Throws [SyncAlreadyStarted] if there is one,
  /// unless [replace] is set: the old one is then deleted 30 days later.
  Future<void> start(
    EmailSignIn pilot,
    String password,
    RecoveryCode code, {
    bool replace = false,
  }) async {
    if (pilot.open != null && !replace) throw SyncAlreadyStarted();
    final keys = AccountKeys.create(_sodium);
    final Map<String, Object?> answer;
    try {
      answer = await _api.call(
        'POST',
        '/api/sync/logbooks',
        body: {
          'id': keys.account,
          'proof': _proof(keys),
          ...await _passwordPart(keys, password),
          'codeLock': keys.lockWithCode(code).toJson(),
          'replaces': pilot.open?.id,
        },
        token: pilot._token,
      );
    } on SyncRefused catch (refused) {
      keys.dispose();
      // Started from another device since the code was entered.
      if (refused.status == 409) throw SyncAlreadyStarted();
      rethrow;
    }
    await _save(_Saved(pilot.email, answer['token']! as String, _now(), keys));
  }

  /// Opens [copy] with the recovery code and sets a new password. Throws
  /// [WrongSecret] if the code belongs to another copy.
  Future<void> unlock(
    EmailSignIn pilot,
    OnlineCopy copy,
    RecoveryCode code,
    String newPassword,
  ) async => _setPassword(
    pilot.email,
    pilot._token,
    AccountKeys.openWithCode(_sodium, copy.id, copy._codeLock, code),
    newPassword,
  );

  /// Like [unlock], with the key from [backup]. Throws [WrongSecret] if that
  /// isn't the one, which [hasSavedKeyOf] tells before.
  Future<void> unlockWithSavedKey(EmailSignIn pilot, String newPassword) async {
    final keys = await _savedKey();
    if (keys == null || keys.account != pilot.open?.id) {
      keys?.dispose();
      throw WrongSecret();
    }
    await _setPassword(pilot.email, pilot._token, keys, newPassword);
  }

  Future<bool> hasSavedKeyOf(EmailSignIn pilot) =>
      _isSavedKeyOf(pilot.open?.id);

  // ---- The key in the pilot's Google or Apple account

  /// Whether [backup] has the key of the logbook this device syncs.
  Future<bool> isKeySaved() => _isSavedKeyOf(_saved?.keys.account);

  /// False if it can't be stored safely there.
  Future<bool> saveKey() async {
    final (backup, keys) = (this.backup, _saved?.keys);
    if (backup == null || keys == null || !await backup.isSafe()) return false;
    await backup.write(
      jsonEncode({'logbook': keys.account, 'key': base64Encode(keys.export())}),
    );
    return true;
  }

  Future<void> forgetSavedKey() async => backup?.delete();

  Future<bool> _isSavedKeyOf(String? logbook) async {
    if (logbook == null) return false;
    final keys = await _savedKey();
    keys?.dispose();
    return keys?.account == logbook;
  }

  Future<AccountKeys?> _savedKey() async {
    final text = await backup?.read();
    if (text == null) return null;
    final json = (jsonDecode(text) as Map).cast<String, Object?>();
    return AccountKeys.import(
      _sodium,
      json['logbook']! as String,
      base64Decode(json['key']! as String),
    );
  }

  // ---- On a device that has the key

  /// Signs out every other device. Needs [pilot] if this one is signed out.
  Future<void> changePassword(String newPassword, {EmailSignIn? pilot}) async {
    final saved = _saved;
    final token = pilot?._token ?? saved?.token;
    if (saved == null || token == null) throw SyncSignInNeeded();
    await _guarded(
      () => _setPassword(
        pilot?.email ?? saved.email,
        token,
        saved.keys,
        newPassword,
      ),
    );
  }

  /// Makes [code] the recovery code. The one before stops working.
  Future<void> changeCode(RecoveryCode code) => _guarded(() async {
    final saved = _signedIn;
    await _api.call(
      'PUT',
      '/api/sync/logbooks/${saved.keys.account}/code',
      body: {'codeLock': saved.keys.lockWithCode(code).toJson()},
      token: saved.token,
      proof: _proof(saved.keys),
    );
  });

  /// Forgets the key and the sign-in. The logbook stays on the device.
  Future<void> signOut() async {
    await _store.delete();
    _saved?.keys.dispose();
    _saved = null;
  }

  /// Deletes the account and the online copy. The logbook stays on the device.
  /// False if something is only deleted 30 days later, as it is with [pilot] on
  /// a device without the key.
  Future<bool> delete({EmailSignIn? pilot}) => _guarded(() async {
    final saved = _saved;
    final answer = await _api.call(
      'DELETE',
      '/api/sync/account',
      token: pilot?._token ?? _signedIn.token,
      proof: saved == null ? null : _proof(saved.keys),
    );
    try {
      // It opens nothing any more.
      if (await isKeySaved()) await forgetSavedKey();
    } catch (_) {
      // The account is gone all the same.
    }
    await signOut();
    return answer['deleted']! as bool;
  });

  // ----

  static const _pilots = '/api/collections/pilots';

  static String _proof(AccountKeys keys) => base64Encode(keys.proof);

  _Saved get _signedIn {
    final saved = _saved;
    if (saved?.token == null) throw SyncSignInNeeded();
    return saved!;
  }

  Future<String> _authenticate(String way, Map<String, Object?> body) async {
    try {
      final answer = await _api.call('POST', '$_pilots/$way', body: body);
      return answer['token']! as String;
    } on SyncRefused catch (refused) {
      if (refused.status == 400) throw WrongSecret();
      rethrow;
    }
  }

  Future<void> _setPassword(
    String email,
    String token,
    AccountKeys keys,
    String password,
  ) async {
    final answer = await _api.call(
      'PUT',
      '/api/sync/logbooks/${keys.account}/password',
      body: await _passwordPart(keys, password),
      token: token,
      proof: _proof(keys),
    );
    await _save(_Saved(email, answer['token']! as String, _now(), keys));
  }

  Future<Map<String, Object?>> _passwordPart(
    AccountKeys keys,
    String password,
  ) async {
    final made = await keys.lockWithPassword(password);
    return {
      'signInSecret': base64Encode(made.signInSecret),
      'passwordLock': made.lock.toJson(),
    };
  }

  Future<void> _save(_Saved saved) async {
    await _store.write(saved.toJson());
    final before = _saved;
    _saved = saved;
    if (before != null && !identical(before.keys, saved.keys)) {
      before.keys.dispose();
    }
  }

  /// Renews a sign-in once a week, so that a device in use never has to sign in
  /// again. The server lets one lapse after 90 days.
  Future<void> _refresh() async {
    final saved = _signedIn;
    if (_now().difference(saved.since) < const Duration(days: 7)) return;
    await _guarded(() async {
      final answer = await _api.call(
        'POST',
        '$_pilots/auth-refresh',
        token: saved.token,
      );
      await _save(
        _Saved(saved.email, answer['token']! as String, _now(), saved.keys),
      );
    });
  }

  /// Keeps the key when the sign-in turns out to be over, but not the token.
  Future<T> _guarded<T>(Future<T> Function() run) async {
    final used = _saved;
    try {
      return await run();
    } on SyncSignInNeeded {
      if (used != null && identical(used, _saved)) {
        await _save(_Saved(used.email, null, used.since, used.keys));
      }
      rethrow;
    }
  }
}

/// Lets the account notice that the sign-in is over.
class _WatchedServer implements SyncServer {
  _WatchedServer(this._account, this._server);

  final SyncAccount _account;
  final SyncServer _server;

  @override
  Future<SyncDownload> download({required int after, String? epoch}) =>
      _account._guarded(() => _server.download(after: after, epoch: epoch));

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<SyncChange> changes,
  }) => _account._guarded(
    () => _server.upload(expectedSequence: expectedSequence, changes: changes),
  );
}

/// What the device keeps in its protected storage.
class _Saved {
  _Saved(this.email, this.token, this.since, this.keys);

  factory _Saved.fromJson(SodiumSumo sodium, String text) {
    final json = (jsonDecode(text) as Map).cast<String, Object?>();
    return _Saved(
      json['email']! as String,
      json['token'] as String?,
      DateTime.parse(json['since']! as String),
      AccountKeys.import(
        sodium,
        json['logbook']! as String,
        base64Decode(json['key']! as String),
      ),
    );
  }

  String toJson() => jsonEncode({
    'email': email,
    'token': token,
    'since': since.toUtc().toIso8601String(),
    'logbook': keys.account,
    'key': base64Encode(keys.export()),
  });

  final String email;

  /// Null once the server no longer accepts it.
  final String? token;
  final DateTime since;
  final AccountKeys keys;
}
