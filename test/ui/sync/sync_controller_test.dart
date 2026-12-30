import 'dart:async';
import 'dart:math';

import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/sync/logbook_records.dart';
import 'package:easa_digital_log/data/sync/online/sync_api.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/ui/providers/pilot_profile_providers.dart';
import 'package:easa_digital_log/ui/settings/settings_screen.dart';
import 'package:easa_digital_log/ui/sync/sync_controller.dart';
import 'package:easa_digital_log/ui/sync/sync_join_screen.dart';
import 'package:easa_digital_log/ui/sync/sync_screen.dart';
import 'package:easa_digital_log/ui/sync/sync_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../tool/seed_dev_data.dart';
import '../../support/sync_app.dart';
import '../../support/sync_devices.dart';

/// When syncing happens by itself, and what the pilot sees of it.
void main() {
  late FakeSyncServer server;
  late FakeSyncAccount account;
  late Device other;

  setUp(() {
    server = FakeSyncServer();
    account = FakeSyncAccount(server);
    other = Device(server);
    PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  Future<SyncApp> start(WidgetTester tester) => SyncApp.start(
    tester,
    overrides: [
      syncAddressProvider.overrideWithValue(Uri.parse('https://example.com')),
      syncAccountProvider.overrideWith((ref) => account),
    ],
  );

  /// The app after its first sync, on a page with nothing open above it.
  Future<SyncApp> connected(WidgetTester tester) async {
    final app = await start(tester);
    await tester.runAsync(other.join);
    await app.show(const Scaffold(body: Text('Home')));
    app.container.listen(syncControllerProvider, (_, _) {});
    await tester.runAsync(
      () => app.container.read(syncControllerProvider.future),
    );
    await app.until(() => app.sync.problem == SyncProblem.join);
    // Not in runAsync, or its timer would follow the real clock.
    unawaited(app.container.read(syncControllerProvider.notifier).connect());
    await app.until(() => app.sync.status.lastSyncedAt != null);
    expect(app.sync.problem, isNull);
    return app;
  }

  const licence = Licence(jurisdictionId: 'us.faa.part61', number: '123');

  testWidgets('a change is sent after a few seconds', (tester) async {
    final app = await connected(tester);
    await tester.runAsync(() => LicenceRepository(app.db).save(licence));
    await tester.pump(const Duration(seconds: 9));
    expect(server.contents, isEmpty);
    await app.until(() => server.contents.isNotEmpty);
    await app.close();
  });

  testWidgets('what changed elsewhere arrives within minutes, and screens '
      'show it', (tester) async {
    final app = await connected(tester);
    app.container.listen(licencesProvider, (_, _) {});
    await tester.runAsync(() => app.container.read(licencesProvider.future));
    await tester.runAsync(() async {
      await LicenceRepository(other.db).save(licence);
      await other.sync();
    });
    await tester.pump(const Duration(minutes: 5));
    await app.until(
      () => app.container.read(licencesProvider).value?.length == 1,
    );
    await app.close();
  });

  testWidgets('nothing arrives while a form is open', (tester) async {
    final app = await connected(tester);
    await tester.runAsync(() async {
      await LicenceRepository(other.db).save(licence);
      await other.sync();
    });
    final before = await tester.runAsync(LogbookRecords(app.db).readAll);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Form'))),
    );
    await tester.pumpAndSettle();
    for (var minute = 0; minute < 12; minute++) {
      await tester.pump(const Duration(minutes: 1));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    expect(await tester.runAsync(LogbookRecords(app.db).readAll), before);
    navigator.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    await app.until(() => app.sync.status.lastSyncedAt != null);
    await app.until(() => !app.sync.running);
    expect(
      await tester.runAsync(LogbookRecords(app.db).readAll),
      isNot(before),
    );
    await app.close();
  });

  testWidgets('without the server it tries again, without the sign-in it '
      'doesn’t', (tester) async {
    final app = await connected(tester);
    account.failure = SyncOffline();
    await tester.runAsync(() => LicenceRepository(app.db).save(licence));
    await tester.pump(const Duration(seconds: 10));
    await app.until(() => app.sync.problem == SyncProblem.offline);
    account.failure = null;
    await tester.pump(const Duration(minutes: 5));
    await app.until(() => server.contents.isNotEmpty);
    expect(app.sync.problem, isNull);

    account.signedIn = false;
    await app.show(const SyncScreen());
    await app.tap('Sync now');
    await tester.runAsync(
      app.container.read(syncControllerProvider.notifier).refresh,
    );
    await tester.pump();
    expect(find.textContaining('You have been signed out'), findsOneWidget);
    await app.close();
  });

  testWidgets('two logbooks wait for a choice, which can be undone', (
    tester,
  ) async {
    final app = await start(tester);
    await tester.runAsync(() async {
      for (final (db, seed) in [(other.db, 4), (app.db, 7)]) {
        await seedDevFlights(
          db,
          flightCount: seed,
          years: 1,
          random: Random(seed),
        );
      }
      await other.join();
    });
    await app.show(const Scaffold(body: SyncNotice()));
    await app.waitFor(find.textContaining('has stopped syncing'));
    await app.show(const SyncJoinScreen());
    await app.waitFor(find.textContaining('This device has 7 flights'));
    expect(find.textContaining('Online there are 4 flights'), findsOneWidget);
    await app.tap('Use the online logbook');
    await app.tap('Continue');
    await app.until(() => app.sync.problem == null);
    expect(
      await tester.runAsync(LogbookRecords(app.db).readAll),
      await tester.runAsync(other.records.readAll),
    );
    expect(app.canUndoRestore, isTrue);
    await app.close();
  });

  testWidgets('Settings shows it only where there is a server', (tester) async {
    for (final offered in [true, false]) {
      final app = offered
          ? await start(tester)
          : await SyncApp.start(tester, overrides: []);
      if (offered) account.email = null;
      await app.show(const SettingsScreen());
      await app.waitFor(find.text('Back up and restore'));
      expect(find.text('Syncing'), offered ? findsOneWidget : findsNothing);
      await app.close();
    }
  });

  test('each failure has its own words', () {
    expect(SyncProblem.of(SyncReplaced()), SyncProblem.replaced);
    expect(SyncProblem.of(SyncUpdateNeeded()), SyncProblem.update);
    expect(SyncProblem.of(StateError('')), SyncProblem.failed);
  });

  test('passwords that are easy to guess are refused', () {
    for (final (password, fine) in [
      ('short', false),
      ('aaaaaaaaaaaaaaaa', false),
      ('123456789012', false),
      ('Password2026!', false),
      ('amelia.pilot1', false),
      ('glider teapot rain', true),
      ('x7#Kq9!mZp2w', true),
    ]) {
      expect(
        passwordProblem(password, email: 'amelia.pilot@example.com') == null,
        fine,
        reason: password,
      );
    }
  });
}
