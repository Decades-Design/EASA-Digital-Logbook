import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/keyboard_done_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A form in the app's own frame, with the keyboard up.
Future<void> _pump(
  WidgetTester tester, {
  TextInputType? type,
  int maxLines = 1,
  Size size = const Size(393, 852),
  double keyboard = 336,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      builder: (_, child) => KeyboardDoneBar(child: child!),
      home: Scaffold(
        body: Column(
          children: [
            TextField(keyboardType: type, maxLines: maxLines),
            const Spacer(),
            const Text('bottom of the form'),
          ],
        ),
      ),
    ),
  );
  await tester.tap(find.byType(TextField));
  await tester.pumpAndSettle();
}

void main() {
  const iPhone = TargetPlatformVariant({TargetPlatform.iOS});

  testWidgets('closes the number pad, and the form makes room for it', (
    tester,
  ) async {
    await _pump(tester, type: TextInputType.number);
    expect(
      tester.getBottomLeft(find.text('bottom of the form')).dy,
      852 - 336 - KeyboardDoneBar.height,
    );

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('Done'), findsNothing);
  }, variant: iPhone);

  testWidgets('closes the keyboard of a field with several lines', (
    tester,
  ) async {
    await _pump(tester, maxLines: 3);
    expect(find.text('Done'), findsOneWidget);
  }, variant: iPhone);

  testWidgets('is left out where the keyboard can close itself', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Done'), findsNothing, reason: 'it has a Return key');
    await _pump(
      tester,
      type: const TextInputType.numberWithOptions(signed: true),
    );
    expect(find.text('Done'), findsNothing, reason: 'it has a Return key');
    await _pump(
      tester,
      type: TextInputType.number,
      size: const Size(820, 1180),
    );
    expect(find.text('Done'), findsNothing, reason: 'an iPad');
    await _pump(tester, type: TextInputType.number, keyboard: 0);
    expect(find.text('Done'), findsNothing, reason: 'no keyboard on screen');
  }, variant: iPhone);

  testWidgets(
    'never appears on Android',
    (tester) async {
      await _pump(tester, type: TextInputType.number);
      expect(find.text('Done'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
