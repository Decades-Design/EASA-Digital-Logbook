import 'dart:async';

import 'package:easa_digital_log/domain/currency/currency_rule_loader.dart';
import 'package:easa_digital_log/ui/currency/not_covered.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/providers/currency_providers.dart';
import 'package:easa_digital_log/ui/settings/about_logbook_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';
import '../../support/real_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  const phone = Size(390, 800);

  /// Where the whole page fits.
  const tall = Size(390, 9000);

  Future<void> start(
    WidgetTester tester,
    Map<String, Object> settings, {
    Size size = tall,
    List<Override> overrides = const [],
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // A new scope each time, as on a new start of the app.
        key: UniqueKey(),
        overrides: [await preferencesOverride(settings), ...overrides],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AboutLogbookGate(child: Text('the app')),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets('is shown before the app until accepted, and not again', (
    tester,
  ) async {
    await start(tester, const {});
    expect(find.text('the app'), findsNothing);
    await tester.tap(find.text('I understand'));
    await tester.pumpAndSettle();
    expect(find.text('the app'), findsOneWidget);

    await start(tester, const {aboutLogbookAcceptedKey: aboutLogbookVersion});
    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('is shown again once its version is raised', (tester) async {
    await start(tester, const {
      aboutLogbookAcceptedKey: aboutLogbookVersion - 1,
    });
    expect(find.text('the app'), findsNothing);
  });

  testWidgets(
    'names every rule not covered, and those that are, by authority',
    (tester) async {
      await start(tester, const {});
      for (final item in notCovered.values.expand((items) => items)) {
        expect(find.text(item), findsWidgets, reason: item);
      }
      expect(find.text('EASA Part-FCL'), findsNWidgets(2));
      expect(find.text('FAA Part 61'), findsNWidgets(2));
      expect(find.text('Passenger recency (FCL.060(b)(1))'), findsOneWidget);
      expect(find.textContaining('{'), findsNothing);
    },
  );

  group('can be accepted only once its end was on the screen', () {
    bool canAccept(WidgetTester tester) {
      final enabled =
          tester.widget<NeuButton>(find.byType(NeuButton)).onPressed != null;
      expect(
        find.text('Scroll to the end to continue'),
        enabled ? findsNothing : findsOneWidget,
      );
      return enabled;
    }

    ScrollPosition scroll(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position;

    testWidgets('and stays so when scrolled back', (tester) async {
      await start(tester, const {}, size: phone);
      expect(canAccept(tester), isFalse);
      await tester.tap(find.text('I understand'));
      await tester.pumpAndSettle();
      expect(find.text('the app'), findsNothing);

      scroll(tester).jumpTo(scroll(tester).maxScrollExtent - 200);
      await tester.pumpAndSettle();
      expect(canAccept(tester), isFalse);

      await tester.drag(find.byType(Scrollable), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(canAccept(tester), isTrue);

      scroll(tester).jumpTo(0);
      await tester.pumpAndSettle();
      expect(canAccept(tester), isTrue);
      await tester.tap(find.text('I understand'));
      await tester.pumpAndSettle();
      expect(find.text('the app'), findsOneWidget);
    });

    testWidgets('which a large window shows from the start', (tester) async {
      await start(tester, const {});
      expect(scroll(tester).maxScrollExtent, 0);
      expect(canAccept(tester), isTrue);
    });

    testWidgets('also when the window is made larger', (tester) async {
      await start(tester, const {}, size: phone);
      expect(canAccept(tester), isFalse);
      tester.view.physicalSize = tall;
      await tester.pumpAndSettle();
      expect(canAccept(tester), isTrue);
    });

    for (final key in [
      LogicalKeyboardKey.pageDown,
      LogicalKeyboardKey.arrowDown,
    ]) {
      testWidgets('by keyboard alone, with ${key.keyLabel}', (tester) async {
        await start(tester, const {}, size: phone);
        for (var i = 0; i < 100 && !canAccept(tester); i++) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
        }
        expect(canAccept(tester), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.text('the app'), findsOneWidget);
      });
    }

    testWidgets('by a screen reader, which stops at the last line', (
      tester,
    ) async {
      await start(tester, const {}, size: phone);
      final texts = find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.byType(Text),
      );
      tester.renderObject(texts.last).showOnScreen();
      await tester.pumpAndSettle();
      expect(scroll(tester).extentAfter, greaterThan(0));
      expect(canAccept(tester), isTrue);
    });

    // The rules are the last thing on the page, which ends early without them.
    for (final loads in [true, false]) {
      testWidgets('not while the rules at its end are loading, which '
          '${loads ? 'succeeds' : 'fails'}', (tester) async {
        final rules = Completer<CurrencyRuleLoader>();
        await start(
          tester,
          const {},
          overrides: [
            currencyRuleLoaderProvider.overrideWith((ref) => rules.future),
          ],
          settle: false,
        );
        await tester.pump();
        await tester.pump();
        expect(scroll(tester).maxScrollExtent, 0);
        expect(canAccept(tester), isFalse);

        loads
            ? rules.complete(CurrencyRuleLoader.fromYaml(const []))
            : rules.completeError(StateError('no rules'));
        await tester.pump();
        await tester.pump();
        await tester.pump();
        expect(canAccept(tester), isTrue);
      });
    }
  });
}
