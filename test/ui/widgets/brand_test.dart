import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/brand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: Center(child: child)),
    ),
  );

  testWidgets('the logo is read out as the name, and never typed', (
    tester,
  ) async {
    await pump(tester, const BrandWordmark(height: 32));
    expect(find.bySemanticsLabel('Parallog'), findsOneWidget);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('a figure names its authority in words, not only by the mark', (
    tester,
  ) async {
    await pump(tester, const AuthorityPill(jurisdictionId: 'us.faa.part61'));
    expect(find.text('FAA Part 61'), findsOneWidget);
  });

  testWidgets('a locked flight looks solid and an open one hollow', (
    tester,
  ) async {
    Future<SlashMark> mark({required bool locked}) async {
      await pump(
        tester,
        ExportSeal(locked: locked, title: 'Title', detail: 'Detail'),
      );
      expect(find.text('TITLE'), findsOneWidget);
      return tester.widget(find.byType(SlashMark));
    }

    expect((await mark(locked: true)).hollow, isFalse);
    expect((await mark(locked: false)).hollow, isTrue);
  });
}
