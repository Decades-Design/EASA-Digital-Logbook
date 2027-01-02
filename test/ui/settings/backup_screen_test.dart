import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/app_database_bootstrap.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/database_backup.dart';
import 'package:easa_digital_log/data/database_files.dart';
import 'package:easa_digital_log/data/logbook_storage_io.dart';
import 'package:easa_digital_log/main.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
import 'package:easa_digital_log/ui/settings/about_logbook_screen.dart';
import 'package:easa_digital_log/ui/settings/backup_screen.dart';
import 'package:easa_digital_log/ui/settings/privacy_screen.dart';
import 'package:easa_digital_log/ui/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/seed_sample_data.dart';

/// Runs the real app on a real file, since restoring swaps the database out
/// from under it.
void main() {
  late Directory directory;
  late File liveFile;
  late SharedPreferences prefs;

  AppDatabase open(File file) => AppDatabase(
    DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true),
  );

  Future<int> flightCount(File file) async {
    final db = open(file);
    final contents = await readLogbookContents(db);
    await db.close();
    return contents.flightCount;
  }

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('backup_screen_test');
    liveFile = File('${directory.path}/live.sqlite');
    SharedPreferences.setMockInitialValues({
      aboutLogbookAcceptedKey: aboutLogbookVersion,
      welcomeFinishedKey: true,
    });
    prefs = await SharedPreferences.getInstance();
    PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });
  tearDown(() => directory.deleteSync(recursive: true));

  /// Lets file and database work finish on the real clock until [done].
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done(), isTrue);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> startApp(WidgetTester tester, {required bool seeded}) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppDatabase? current;
    await tester.runAsync(() async {
      if (seeded) {
        final db = open(liveFile);
        await seedSampleData(db);
        await db.close();
      }
      await tester.pumpWidget(
        RootApp(
          prefs: prefs,
          bootstrap: () async => DatabaseBootstrapReady(
            current = open(liveFile),
            storage: FileLogbookStorage(liveFile, directory),
          ),
        ),
      );
    });
    addTearDown(() => current?.close());
    await waitFor(tester, () => tester.any(find.byType(AppShell)));
  }

  Future<void> openScreen(
    WidgetTester tester, {
    File? toRestore,
    Future<bool> Function(String, Uint8List)? save,
  }) async {
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => BackupScreen(
              pickFile: () async => toRestore?.openRead(),
              saveFile: save ?? (_, _) async => false,
            ),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a backup saved from one device restores on another, and can be '
      'undone', (tester) async {
    await startApp(tester, seeded: true);
    final backup = File('${directory.path}/chosen.sqlite');
    String? savedAs;
    await openScreen(
      tester,
      save: (name, bytes) async {
        savedAs = name;
        backup.writeAsBytesSync(bytes);
        return true;
      },
    );
    expect(find.textContaining('No backup saved'), findsOneWidget);
    await tester.tap(find.text('Save a backup'));
    await waitFor(
      tester,
      () =>
          tester.any(find.textContaining('saved to')) &&
          !File('${directory.path}/backup_to_save.sqlite').existsSync(),
    );
    expect(savedAs, matches(r'^quillog-backup-\d{4}-\d\d-\d\d\.sqlite$'));
    expect(prefs.getInt('backup.last_saved'), isNotNull);
    expect(find.textContaining('Last saved'), findsOneWidget);
    final flights = (await tester.runAsync(() => flightCount(backup)))!;
    expect(flights, greaterThan(0));

    // A second device, with nothing on it.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    for (final file in directory.listSync()) {
      if (file.path != backup.path) file.deleteSync();
    }
    await startApp(tester, seeded: false);
    await openScreen(tester, toRestore: backup);
    expect(find.text('Undo the last restore'), findsNothing);
    await tester.tap(find.text('Restore from a backup'));
    await waitFor(tester, () => tester.any(find.text('Restore this backup?')));
    expect(find.textContaining('The backup has $flights flights'), findsOne);
    expect(find.textContaining('in the app now: no flights'), findsOne);

    await tester.tap(find.text('Restore'));
    await waitFor(tester, () => tester.any(find.text('Backup restored.')));
    expect(find.byType(BackupScreen), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
    expect(await tester.runAsync(() => flightCount(liveFile)), flights);

    await openScreen(tester);
    await tester.tap(find.text('Undo the last restore'));
    await waitFor(
      tester,
      () => tester.any(find.text('Undo the last restore?')),
    );
    await tester.tap(find.text('Undo restore'));
    await waitFor(
      tester,
      () => tester.any(find.text('Your earlier logbook is back.')),
    );
    expect(await tester.runAsync(() => flightCount(liveFile)), 0);
  });

  testWidgets('cancelling, or choosing a file that is not a backup, changes '
      'nothing', (tester) async {
    await startApp(tester, seeded: true);
    final before = await tester.runAsync(() => flightCount(liveFile));
    final chosen = File('${directory.path}/chosen.sqlite')
      ..writeAsStringSync('not a logbook');
    await openScreen(tester, toRestore: chosen);
    await tester.tap(find.text('Restore from a backup'));
    await waitFor(
      tester,
      () => tester.any(find.textContaining('not a logbook backup')),
    );

    await tester.runAsync(() async {
      final empty = open(chosen..deleteSync());
      await empty.customStatement('SELECT 1');
      await empty.close();
    });
    await tester.tap(find.text('Restore from a backup'));
    await waitFor(tester, () => tester.any(find.text('Restore this backup?')));
    expect(find.textContaining('The backup has no flights'), findsOne);
    await tester.tap(find.text('Cancel'));
    await waitFor(
      tester,
      () => !File('${directory.path}/restore_candidate.sqlite').existsSync(),
    );
    expect(await tester.runAsync(() => flightCount(liveFile)), before);
    expect(replacedLogbookFile(directory).existsSync(), isFalse);
  });

  testWidgets('a logbook with no whole flight is not described as empty', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    expect(
      describeLogbook(context, (
        flightCount: 0,
        lastFlight: null,
        incompleteCount: 1,
        sessionCount: 2,
      )),
      'no flights, 1 imported flight that still needs information, '
      '2 simulator sessions',
    );
  });

  testWidgets('the Logbook asks for a backup until one is saved or the '
      'reminder is closed', (tester) async {
    await startApp(tester, seeded: true);
    final reminder = find.descendant(
      of: find.byType(LogbookScreen),
      matching: find.textContaining(
        'Your logbook has no backup.',
        findRichText: true,
      ),
    );
    await waitFor(tester, () => tester.any(reminder));

    await tester.tap(
      find.descendant(
        of: find.byType(BackupReminder),
        matching: find.byTooltip('Dismiss'),
      ),
    );
    await tester.pump();
    expect(reminder, findsNothing);
    expect(prefs.getInt('backup.reminder_dismissed'), isNotNull);
  });

  Future<void> openPrivacy(
    WidgetTester tester, {
    Future<bool> Function(String, Uint8List)? save,
  }) async {
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => PrivacyScreen(
              saveFile: save ?? (_, _) async => false,
              clearFiles: () async {},
            ),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('opens the privacy policy that Google Play links to', (
    tester,
  ) async {
    await startApp(tester, seeded: true);
    await openPrivacy(tester);
    await tester.tap(find.text('Read the privacy policy'));
    await waitFor(tester, () => tester.any(find.text('IN SHORT')));
    expect(find.textContaining('Your logbook stays with you'), findsOneWidget);
    // No Markdown left showing.
    expect(find.textContaining('##'), findsNothing);
  });

  testWidgets('saves every record as JSON', (tester) async {
    await startApp(tester, seeded: true);
    String? name;
    late Uint8List saved;
    await openPrivacy(
      tester,
      save: (fileName, bytes) async {
        name = fileName;
        saved = bytes;
        return true;
      },
    );
    await tester.tap(find.text('Save all my data'));
    await waitFor(
      tester,
      () => tester.any(find.textContaining('Your data was saved')),
    );
    expect(name, matches(r'^quillog-data-\d{4}-\d\d-\d\d\.json$'));
    final json = jsonDecode(utf8.decode(saved)) as Map<String, dynamic>;
    final flights = (json['tables'] as Map<String, dynamic>)['flights'] as List;
    expect(
      flights,
      hasLength((await tester.runAsync(() => flightCount(liveFile)))!),
    );
  });

  testWidgets('erasing needs the word typed, and then leaves no trace of the '
      'logbook in any file or setting', (tester) async {
    await startApp(tester, seeded: true);
    await prefs.setString('settings.theme_mode', 'dark');
    await prefs.setString(savedSignatureKey, '[[[1,2]]]');
    // Every kind of copy the app can leave behind.
    for (final copy in [
      replacedLogbookFile(directory).path,
      '${directory.path}/before_restore.incoming.sqlite',
      '${directory.path}/restore_candidate.sqlite',
      '${directory.path}/backup_to_save.sqlite',
      '${liveFile.path}.backup',
      '${liveFile.path}.incoming',
    ]) {
      File(copy).writeAsStringSync('G-ARRW');
    }
    List<String> filesNaming(String text) => [
      for (final file in directory.listSync().whereType<File>())
        if (latin1.decode(file.readAsBytesSync()).contains(text)) file.path,
    ];
    expect(filesNaming('G-ARRW').length, greaterThanOrEqualTo(8));

    await openPrivacy(tester);
    await tester.ensureVisible(find.text('Erase everything…'));
    await tester.tap(find.text('Erase everything…'));
    await waitFor(tester, () => tester.any(find.text('Erase everything?')));
    final confirm = find.widgetWithText(TextButton, 'Erase everything');
    expect(tester.widget<TextButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'eras');
    await tester.pump();
    expect(tester.widget<TextButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, eraseWord);
    await tester.pump();
    await tester.tap(confirm);
    await waitFor(
      tester,
      () => tester.any(find.text('Everything was erased.')),
    );

    // Like a new install, which starts by asking again.
    expect(find.byType(AboutLogbookScreen), findsOneWidget);
    expect(filesNaming('G-ARRW'), isEmpty);
    expect(prefs.getKeys(), isEmpty);
    expect(await tester.runAsync(() => flightCount(liveFile)), 0);
  });

  testWidgets('cancelling the erase dialog erases nothing', (tester) async {
    await startApp(tester, seeded: true);
    final before = await tester.runAsync(() => flightCount(liveFile));
    await openPrivacy(tester);
    await tester.ensureVisible(find.text('Erase everything…'));
    await tester.tap(find.text('Erase everything…'));
    await waitFor(tester, () => tester.any(find.text('Erase everything?')));
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PrivacyScreen), findsOneWidget);
    expect(await tester.runAsync(() => flightCount(liveFile)), before);
  });
}
