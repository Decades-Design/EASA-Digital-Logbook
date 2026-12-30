import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/logbook_storage_io.dart';
import 'package:easa_digital_log/data/sync/online/sync_account.dart';
import 'package:easa_digital_log/data/sync/online/sync_api.dart';
import 'package:easa_digital_log/data/sync/sync_server.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/sync/sync_controller.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preferences.dart';
import 'sync_devices.dart';

/// An account that is just there, with its logbook in a [FakeSyncServer].
class FakeSyncAccount implements SyncAccount {
  FakeSyncAccount(this._server, {this.email = 'pilot@example.com'});

  final FakeSyncServer _server;

  @override
  String? email;

  @override
  bool signedIn = true;

  /// Thrown instead of syncing.
  Exception? failure;

  @override
  Future<SyncServer> server() async {
    if (failure case final failure?) throw failure;
    if (!signedIn) throw SyncSignInNeeded();
    return _server;
  }

  @override
  Future<bool> saveKey() async => false;

  @override
  Future<bool> isKeySaved() async => false;

  @override
  Future<void> signOut() async {
    email = null;
    signedIn = false;
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One device of the pilot, showing its screens.
class SyncApp {
  SyncApp._(this.tester, this.db, this.container);

  static Future<SyncApp> start(
    WidgetTester tester, {
    required List<Override> overrides,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final folder = Directory.systemTemp.createTempSync('sync_app');
    addTearDown(() => folder.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        logbookStorageProvider.overrideWithValue(
          FileLogbookStorage(File('${folder.path}/none.sqlite'), folder),
        ),
        await preferencesOverride(),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    return SyncApp._(tester, db, container);
  }

  /// Stops its timers, which a widget test must not leave running.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    // As long as Dart keeps a connection open for the next request.
    await tester.pump(const Duration(seconds: 15));
  }

  final WidgetTester tester;
  final AppDatabase db;
  final ProviderContainer container;

  bool get canUndoRestore => container.read(logbookStorageProvider).hasReplaced;

  SyncState get sync =>
      container.read(syncControllerProvider).value ?? const SyncState();

  Future<void> show(Widget screen, {Size size = const Size(400, 3000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Another device may have been on the screen before.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          navigatorObservers: [container.read(openPagesProvider)],
          home: screen,
        ),
      ),
    );
    await tester.pump();
  }

  /// Lets files, isolates and the server work in real time until [found].
  Future<void> waitFor(Finder found) => until(
    () => found.evaluate().isNotEmpty,
    () =>
        'No $found. On the screen: '
        '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}',
  );

  Future<void> until(
    bool Function() done, [
    String Function()? otherwise,
  ]) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done(), isTrue, reason: otherwise?.call());
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(String label) async {
    await waitFor(find.text(label));
    await tester.tap(find.text(label).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> type(String label, String text) async {
    final field = find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (widget) => '${widget.runtimeType}' == 'NeuTextField',
        ),
      ),
      matching: find.byType(TextField),
    );
    await waitFor(field);
    await tester.enterText(field, text);
    await tester.pump();
  }
}
