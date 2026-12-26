import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/ui/widgets/day_first_date.dart';
import 'package:easa_digital_log/ui/widgets/licence_number_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _value(String text, [int? cursor]) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: cursor ?? text.length),
);

void main() {
  group('DayFirstDateFormatter', () {
    const formatter = DayFirstDateFormatter();

    /// Types [keys] one at a time at the end, the way a phone keyboard does.
    String type(String keys, {String from = ''}) {
      var value = _value(from);
      for (final key in keys.split('')) {
        value = formatter.formatEditUpdate(value, _value(value.text + key));
        expect(value.selection.end, value.text.length);
      }
      return value.text;
    }

    test('adds the dashes as digits are typed', () {
      expect(type('0'), '0');
      expect(type('03'), '03-');
      expect(type('0302'), '03-02-');
      expect(type('03021990'), '03-02-1990');
    });

    test('ignores extra digits and separators the pilot types anyway', () {
      expect(type('030219901'), '03-02-1990');
      expect(type('03-02-1990'), '03-02-1990');
      expect(type('3/2/1990'), '03-02-1990');
    });

    test('backspace can clear the whole field', () {
      var value = _value('03-02-1990');
      var presses = 0;
      while (value.text.isNotEmpty) {
        expect(++presses, lessThan(11));
        value = formatter.formatEditUpdate(
          value,
          _value(value.text.substring(0, value.text.length - 1)),
        );
      }
    });

    test('keeps the cursor in place when correcting a digit', () {
      // The month's first digit deleted, then retyped.
      final deleted = formatter.formatEditUpdate(
        _value('03-02-1990', 4),
        _value('03-2-1990', 3),
      );
      final retyped = formatter.formatEditUpdate(
        deleted,
        TextEditingValue(
          text: deleted.text.replaceRange(
            deleted.selection.end,
            deleted.selection.end,
            '1',
          ),
          selection: TextSelection.collapsed(offset: deleted.selection.end + 1),
        ),
      );
      expect(retyped.text, '03-12-1990');
    });
  });

  test('a day-first date survives formatting and parsing', () {
    const date = CalendarDate(2025, 4, 3);
    expect(formatDayFirst(date), '03-04-2025');
    expect(parseDayFirst('03-04-2025'), date);
    expect(parseDayFirst('30-02-2025'), isNull);
    expect(parseDayFirst('2025-04-03'), isNull);
  });

  testWidgets('the date picker reads typed dates day first', (tester) async {
    DateTime? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showDayFirstDatePicker(
              context: context,
              initialDate: DateTime(2025),
              firstDate: DateTime(1900),
              lastDate: DateTime(2100),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.text('01-01-2025'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '03/04/2025');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(picked, DateTime(2025, 4, 3));
  });

  testWidgets('a licence number loses the space a keyboard adds after a '
      'period', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: LicenceNumberField(controller: controller, label: 'Number'),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'DE. FCL. 12345 A');
    expect(controller.text, 'DE.FCL.12345 A');

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enableSuggestions, isFalse);
    expect(field.autocorrect, isFalse);
  });
}
