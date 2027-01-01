import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/ui/feedback/feedback_email.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/settings/settings_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../support/preferences.dart';
import '../../support/sample_currency_data.dart';
import '../../support/seed_sample_data.dart';

void main() {
  /// Sends [kind] from Settings on a phone, and returns the email the phone was
  /// asked to open.
  Future<Uri> send(
    WidgetTester tester,
    FeedbackKind kind, {
    bool hasEmailApp = true,
  }) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    await seedSampleData(db);
    PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'x',
      version: '0.1.0',
      buildNumber: '3',
      buildSignature: '',
      installerStore: 'com.android.vending',
    );
    late String opened;
    const channel = MethodChannel('logbook/feedback');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'device') {
        return {'Device': 'Google Pixel 9 Pro XL', 'Android': '16 (API 36)'};
      }
      opened = call.arguments as String;
      return hasEmailApp;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send feedback'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(kind.title));
    await tester.tap(find.text(kind.title));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // A "+" for a space would show as one in the email.
    expect(opened.replaceAll('%2B', ''), isNot(contains('+')));
    return Uri.parse(opened);
  }

  String bodyOf(Uri email) => email.queryParameters['body']!;

  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets('a problem report describes the device', (tester) async {
    final email = await send(tester, FeedbackKind.problem);
    expect(email.path, feedbackAddress);
    expect(email.queryParameters['subject'], '[Quillog problem]');
    final body = bodyOf(email);
    for (final line in [
      'What happened, and what did you expect?',
      'App: Quillog 0.1.0 (3), from Google Play',
      'Device: Google Pixel 9 Pro XL',
      'Android: 16 (API 36)',
      'Screen: 412 x 915, phone layout, upright',
      'Text size: 100%',
      'Theme: light, follows the device',
      'Database version: ',
      'Last error: none recorded',
    ]) {
      expect(body, contains(line));
    }
    expect(body, isNot(contains('FAA')));
    expect(find.byType(AlertDialog), findsNothing);
  }, variant: android);

  testWidgets('a rule report lists licences, without their numbers', (
    tester,
  ) async {
    final email = await send(tester, FeedbackKind.rule);
    expect(email.queryParameters['subject'], '[Quillog rule]');
    final body = bodyOf(email);
    expect(body, contains('\r\nEASA Part-FCL: '));
    expect(body, contains('\r\nFAA Part 61: '));
    expect(body, contains('SEP'));
    expect(body, endsWith('Quillog 0.1.0 (3), Android phone'));
    expect(body, isNot(contains('Pixel')));
    for (final licence in sampleLicences) {
      if (licence.number case final number?) {
        expect(body, isNot(contains(number)));
      }
    }
  }, variant: android);

  for (final kind in [FeedbackKind.improvement, FeedbackKind.other]) {
    testWidgets('${kind.name} adds only the version and kind of device', (
      tester,
    ) async {
      final body = bodyOf(await send(tester, kind));
      expect(body, endsWith('\nQuillog 0.1.0 (3), Android phone'));
      expect(body, isNot(contains('Pixel')));
      expect(body, isNot(contains('EASA')));
    }, variant: android);
  }

  testWidgets('without an email app, the address and text can be copied', (
    tester,
  ) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await send(tester, FeedbackKind.problem, hasEmailApp: false);

    await tester.tap(find.text('Copy address'));
    await tester.pumpAndSettle();
    expect(copied, feedbackAddress);
    await tester.tap(find.text('Copy text'));
    await tester.pumpAndSettle();
    expect(copied, contains('Device: Google Pixel 9 Pro XL'));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  }, variant: android);
}
