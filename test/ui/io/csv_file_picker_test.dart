import 'dart:convert';

import 'package:easa_digital_log/ui/io/csv_file_picker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a file in UTF-8 is read, with or without the mark Excel puts first',
    () {
      expect(csvText(utf8.encode('Zürich')), 'Zürich');
      expect(csvText([0xEF, 0xBB, 0xBF, ...utf8.encode('Zürich')]), 'Zürich');
    },
  );

  test('a file in another encoding says how to save it again, rather than '
      'losing its letters', () {
    expect(
      () => csvText(latin1.encode('Zürich')),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('CSV UTF-8'),
        ),
      ),
    );
  });
}
