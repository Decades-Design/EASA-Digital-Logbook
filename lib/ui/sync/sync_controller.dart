import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sodium/sodium_sumo.dart';

import '../../data/sync/crypto/locked_sync_server.dart';
import '../../data/sync/online/key_backup.dart';
import '../../data/sync/online/key_store.dart';
import '../../data/sync/online/sync_account.dart';
import '../../data/sync/online/sync_api.dart';
import '../../data/sync/sync_engine.dart';
import '../../data/sync/sync_kinds.dart';
import '../../data/sync/sync_server.dart';
import '../preferences/app_preferences.dart';
import '../feedback/phone.dart';
import '../providers/csv_mapping_profile_providers.dart';
import '../providers/database_provider.dart';
import '../providers/logbook_export_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/simulator_session_providers.dart';
import 'open_pages.dart';

/// The syncing server, given when the app is built:
/// `--dart-define=SYNC_SERVER=https://…`. Without it the app has no trace of
/// syncing. Nor has the browser, where the key has no safe place yet.
final syncAddressProvider = Provider<Uri?>((ref) {
  const address = String.fromEnvironment('SYNC_SERVER');
  return kIsWeb || address.isEmpty ? null : Uri.parse(address);
});

final keyStoreProvider = Provider<KeyStore>((ref) => const PhoneKeyStore());

/// Null where the phone has no place for it.
final keyBackupProvider = Provider<KeyBackup?>((ref) => phoneKeyBackup());

final syncAccountProvider = FutureProvider<SyncAccount>((ref) async {
  final api = SyncApi(ref.watch(syncAddressProvider)!);
  ref.onDispose(api.close);
  final account = SyncAccount(
    await SodiumSumoInit.init(),
    api,
    ref.watch(keyStoreProvider),
    backup: ref.watch(keyBackupProvider),
    deviceName: () async =>
        (await describeDevice())['Device']?.replaceFirst('Apple ', '') ??
        'Device',
  );
  try {
    await account.load();
  } catch (error) {
    // Restored from another phone's backup, for example. Signing in again puts
    // a readable key in its place.
    debugPrint('the saved key could not be read: $error');
  }
  return account;
});

/// Whether the key is in the pilot's Google or Apple account now. Another of
/// their devices may have removed it.
/// [SyncController] refreshes it, so it must not depend on that.
final keySavedProvider = FutureProvider.autoDispose<bool>((ref) async {
  return (await ref.watch(syncAccountProvider.future)).isKeySaved();
  // A phone without Google's services won't have them a second later either.
}, retry: (_, _) => null);

final syncEngineProvider = Provider<SyncEngine>(
  (ref) => SyncEngine(ref.watch(databaseProvider)),
);

final openPagesProvider = Provider<OpenPages>((ref) {
  final pages = OpenPages();
  ref.onDispose(pages.dispose);
  return pages;
});

/// Why the logbook isn't syncing.
enum SyncProblem {
  offline('The server can’t be reached. The app tries again by itself.'),
  tooOften('The server is busy. The app tries again in a few minutes.'),
  signIn(
    'You have been signed out. On another device the password or email was '
    'changed or a device was removed, or this one wasn’t used for a long time. '
    'Sign in to go on syncing.',
    needsPilot: true,
  ),
  replaced(
    'Another device started a new online copy, so this one no longer syncs. '
    'Sign in again to use the new one.',
    needsPilot: true,
  ),
  join(
    'Choose what to do with the logbook on this device and the one online.',
    needsPilot: true,
  ),
  update(
    'Another device has a newer version of the app. Update the app here to go '
    'on syncing.',
    needsPilot: true,
  ),
  tampered(
    'The online copy failed a safety check, so nothing was taken from it. Your '
    'logbook here is fine. Please tell us about this.',
    needsPilot: true,
  ),
  failed('Something went wrong. The app tries again in a few minutes.');

  const SyncProblem(this.message, {this.needsPilot = false});

  factory SyncProblem.of(Object error) => switch (error) {
    SyncOffline() => offline,
    SyncTooOften() || SyncBusy() => tooOften,
    SyncSignInNeeded() => signIn,
    SyncReplaced() => replaced,
    SyncJoinNeeded() => join,
    SyncUpdateNeeded() => update,
    SyncTampered() => tampered,
    _ => failed,
  };

  final String message;

  /// For something the pilot just asked for, which isn't tried again.
  String get asAnswer => switch (this) {
    offline =>
      'The server can’t be reached. Check your connection and try again.',
    tooOften => 'Too many attempts. Try again in a few minutes.',
    failed => 'Something went wrong. Please try again.',
    _ => message,
  };

  /// Trying again won't help until the pilot does something.
  final bool needsPilot;
}

@immutable
class SyncState {
  const SyncState({
    this.email,
    this.running = false,
    this.problem,
    this.status = (waiting: 0, conflicts: 0, lastSyncedAt: null),
  });

  /// Null while syncing is off.
  final String? email;
  final bool running;
  final SyncProblem? problem;
  final SyncStatus status;
}

/// Syncs by itself while the app is open: at the start and on coming back to
/// it, a few seconds after a change, and every few minutes.
class SyncController extends AsyncNotifier<SyncState> {
  static const afterChange = Duration(seconds: 10);
  static const betweenSyncs = Duration(minutes: 5);

  late SyncAccount _account;
  Timer? _timer;
  bool _running = false;

  /// Whether something may have changed here since the last sync.
  bool _due = false;

  /// Whether something was written while syncing: by it, or by the pilot.
  bool _written = false;
  bool _inFront = true;

  SyncEngine get _engine => ref.read(syncEngineProvider);
  OpenPages get _pages => ref.read(openPagesProvider);

  @override
  Future<SyncState> build() async {
    final db = ref.watch(databaseProvider);
    final pages = ref.watch(openPagesProvider);
    _account = await ref.watch(syncAccountProvider.future);
    final lifecycle = AppLifecycleListener(
      onResume: () {
        _inFront = true;
        unawaited(sync());
      },
      onPause: () {
        _inFront = false;
        _timer?.cancel();
        // The change that was waiting for its few seconds.
        if (_due) unawaited(sync());
      },
    );
    final changes = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            for (final kind in syncKindsOf(db)) ...[
              kind.table,
              for (final child in kind.children) child.table,
            ],
          ]),
        )
        .listen((_) {
          if (_running) {
            _written = true;
          } else {
            _syncIn(afterChange, due: true);
          }
        });
    void onPages() {
      if (_due && pages.atRest) _syncIn(afterChange, due: true);
    }

    pages.addListener(onPages);
    ref.onDispose(() {
      _timer?.cancel();
      lifecycle.dispose();
      changes.cancel();
      pages.removeListener(onPages);
    });
    final state = SyncState(
      email: _account.email,
      problem: _account.email != null && !_account.signedIn
          ? SyncProblem.signIn
          : null,
      status: await _engine.status(),
    );
    if (_account.signedIn) _syncIn(Duration.zero, due: true);
    return state;
  }

  void _syncIn(Duration wait, {bool due = false}) {
    if (!_account.signedIn) return;
    _due = _due || due;
    _timer?.cancel();
    if (_inFront) _timer = Timer(wait, () => unawaited(sync()));
  }

  /// Does nothing while syncing is off, or while a page is open that a change
  /// from another device could pull the ground from under.
  Future<void> sync({bool asked = false}) async {
    final before = state.value;
    if (_running || !_account.signedIn || before == null) return;
    if (!asked && (before.problem?.needsPilot ?? false)) return;
    if (!_pages.atRest) {
      _due = true;
      return;
    }
    final onlyAsk = !_due && !asked;
    await _run(() async {
      final server = await _server();
      if (onlyAsk && await _engine.nothingNew(server)) return null;
      return _engine.sync(server);
    });
  }

  /// [join]s, or finds out that the pilot has to choose how. Also for an
  /// account the device belonged to before: then it goes on where it was.
  Future<void> connect() async {
    if (ref.read(saveSyncKeyProvider)) await _saveKey();
    await _run(() async {
      final server = await _account.server();
      try {
        return await _engine.sync(server);
      } on SyncJoinNeeded {
        final found = await _engine.preview(server);
        final empty = found.onDevice.values.every((count) => count == 0);
        if (!empty && found.online.values.any((count) => count > 0)) rethrow;
        // Only one side has anything, so there is nothing to choose.
        return _engine.join(server, JoinChoice.combine);
      }
    });
  }

  /// Syncing works without it, so a failure stops nothing.
  Future<bool> _saveKey() async {
    var saved = false;
    try {
      saved = await _account.saveKey();
    } catch (error) {
      debugPrint('the key could not be saved: $error');
    }
    if (ref.mounted) ref.invalidate(keySavedProvider);
    return saved;
  }

  /// Puts the key in the pilot's Google or Apple account, or takes it out.
  /// False if that didn't work.
  Future<bool> keepKeyInAccount(bool keep) async {
    if (keep) {
      final saved = await _saveKey();
      if (saved) ref.read(saveSyncKeyProvider.notifier).set(true);
      return saved;
    }
    try {
      await _account.forgetSavedKey();
    } catch (error) {
      debugPrint('the saved key could not be removed: $error');
      return false;
    } finally {
      if (ref.mounted) ref.invalidate(keySavedProvider);
    }
    ref.read(saveSyncKeyProvider.notifier).set(false);
    return true;
  }

  Future<SyncPreview> preview() async =>
      _engine.preview(await _account.server());

  /// Keeps the logbook as it is now first, for "Undo the last restore". False
  /// if it didn't work, with the reason in the state.
  Future<bool> join(JoinChoice choice) => _run(() async {
    final storage = ref.read(logbookStorageProvider);
    await storage.keepReplaced(ref.read(databaseProvider));
    return _engine.join(await _account.server(), choice);
  });

  Future<List<SyncConflict>> conflicts() => _engine.conflicts();

  Future<void> resolve(
    Iterable<SyncConflict> conflicts, {
    required bool keepMine,
    String? reason,
  }) async {
    for (final conflict in conflicts) {
      await _engine.resolve(conflict.key, keepMine: keepMine, reason: reason);
    }
    _refreshScreens();
    await refresh();
    _syncIn(afterChange, due: true);
  }

  Future<void> signOut() async {
    _timer?.cancel();
    await _account.signOut();
    await refresh();
  }

  /// See [SyncAccount.delete].
  Future<bool> deleteAccount() async {
    final deleted = await _account.delete();
    await _engine.leave();
    await refresh();
    return deleted;
  }

  /// After something changed that isn't a sync.
  Future<void> refresh() async => _set(
    SyncProblem.signIn == state.value?.problem && _account.signedIn
        ? null
        : state.value?.problem,
  );

  Future<void> _set(SyncProblem? problem, [SyncStatus? known]) async {
    final status = known ?? await _engine.status();
    if (!ref.mounted) return;
    final email = _account.email;
    state = AsyncData(
      SyncState(
        email: email,
        running: _running,
        problem: email == null
            ? null
            : _account.signedIn || problem == SyncProblem.replaced
            ? problem
            : SyncProblem.signIn,
        status: status,
      ),
    );
  }

  Future<SyncServer> _server() async =>
      _ServerAtRest(await _account.server(), _pages);

  /// [work] gives null if there was nothing to do.
  Future<bool> _run(Future<SyncResult?> Function() work) async {
    if (_running) return false;
    _running = true;
    _due = false;
    _written = false;
    _timer?.cancel();
    final before = state.value ?? const SyncState();
    state = AsyncData(
      SyncState(
        email: _account.email,
        running: true,
        problem: before.problem,
        status: before.status,
      ),
    );
    SyncProblem? problem;
    SyncStatus? status;
    try {
      final result = await work();
      if ((result?.received ?? 0) > 0 && ref.mounted) _refreshScreens();
      // Otherwise the whole logbook has to be compared once more.
      if (!_written) {
        status = (
          waiting: 0,
          conflicts: result?.conflicts ?? before.status.conflicts,
          lastSyncedAt: DateTime.now().toUtc(),
        );
      }
    } on _PageOpened {
      _due = true;
      problem = before.problem;
    } catch (error, stack) {
      problem = SyncProblem.of(error);
      if (problem == SyncProblem.failed) {
        debugPrint('syncing failed: $error\n$stack');
      }
    } finally {
      _running = false;
    }
    if (!ref.mounted) return false;
    await _set(problem, status);
    if (!ref.mounted) return false;
    // Changed while it ran.
    final waiting = problem == null && state.value!.status.waiting > 0;
    // Without the server, what changed before is still to be sent.
    _syncIn(
      waiting ? afterChange : betweenSyncs,
      due: waiting || problem != null,
    );
    return problem == null;
  }

  /// Most of these read the logbook once and are told of the app's own changes.
  void _refreshScreens() {
    ref
      ..invalidate(pilotProfileProvider)
      ..invalidate(licencesProvider)
      ..invalidate(heldRatingsProvider)
      ..invalidate(heldRatingRowsProvider)
      ..invalidate(heldAircraftQualificationsProvider)
      ..invalidate(medicalCertificatesProvider)
      ..invalidate(medicalCertificateRowsProvider)
      ..invalidate(holderAddressRowsProvider)
      ..invalidate(startingTotalsHistoryProvider)
      ..invalidate(savedCsvMappingProfilesProvider)
      ..invalidate(flightHistoryProvider)
      ..invalidate(sessionRevisionsProvider)
      ..invalidate(overlappingExportsProvider);
  }
}

final syncControllerProvider = AsyncNotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

class _PageOpened implements Exception {}

/// Gives up when a page was opened while it was downloading. See [OpenPages].
class _ServerAtRest implements SyncServer {
  _ServerAtRest(this._server, this._pages);

  final SyncServer _server;
  final OpenPages _pages;

  @override
  Future<SyncDownload> download({required int after, String? epoch}) async {
    final download = await _server.download(after: after, epoch: epoch);
    if (!_pages.atRest) throw _PageOpened();
    return download;
  }

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<SyncChange> changes,
  }) => _server.upload(expectedSequence: expectedSequence, changes: changes);
}
