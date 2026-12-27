import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/date_format.dart';
import 'package:easa_digital_log/ui/widgets/licence_number_field.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _value(String text, [int? cursor]) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: cursor ?? text.length),
);

void main() {
  group('DateTextFormatter', () {
    const formatter = DateTextFormatter(AppDateFormat.dayFirstDashes);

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

  group('AppDateFormat', () {
    const date = CalendarDate(2025, 4, 3);
    const shown = {
      AppDateFormat.dayFirstDashes: '03-04-2025',
      AppDateFormat.dayFirstSlashes: '03/04/2025',
      AppDateFormat.dayFirstDots: '03.04.2025',
      AppDateFormat.monthFirst: '04/03/2025',
      AppDateFormat.yearFirst: '2025-04-03',
    };

    for (final format in AppDateFormat.values) {
      test('${format.pattern} is written, read back and typed', () {
        expect(format.format(date), shown[format]);
        expect(format.parse(shown[format]!), date);

        final digits = shown[format]!.replaceAll(RegExp(r'\D'), '');
        expect(format.parse(digits), date);
        var value = _value('');
        for (final digit in digits.split('')) {
          value = DateTextFormatter(
            format,
          ).formatEditUpdate(value, _value(value.text + digit));
        }
        expect(value.text, shown[format]);
      });
    }

    test('rejects a day that does not exist and the wrong order', () {
      const format = AppDateFormat.dayFirstDashes;
      expect(format.parse('30-02-2025'), isNull);
      expect(format.parse('2025-04-03'), isNull);
      expect(format.parse('20250403'), isNull);
      expect(AppDateFormat.monthFirst.parse('13/04/2025'), isNull);
    });
  });

  testWidgets('the date picker reads typed dates in the chosen format', (
    tester,
  ) async {
    DateTime? picked;
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            DateFormatScope(format: AppDateFormat.dayFirstDots, child: child!),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showAppDatePicker(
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
    expect(find.text('01.01.2025'), findsOneWidget);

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
        theme: AppTheme.light(),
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

  test('a flight date goes by UTC and a document date by the clock on the '
      'wall', () {
    final lateEvening = DateTime(2026, 12, 26, 23, 30);
    expect(localToday(lateEvening), const CalendarDate(2026, 12, 26));
    expect(
      utcToday(lateEvening),
      CalendarDate.fromUtcInstant(UtcInstant.fromDateTime(lateEvening.toUtc())),
    );
    // Either way round, whichever form the instant arrives in.
    expect(localToday(lateEvening.toUtc()), localToday(lateEvening));
    expect(
      utcToday(DateTime.utc(2026, 12, 27, 1, 30)),
      const CalendarDate(2026, 12, 27),
    );
  });
}
