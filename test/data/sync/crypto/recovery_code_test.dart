import 'package:easa_digital_log/data/sync/crypto/recovery_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

void main() {
  late SodiumSumo sodium;
  setUpAll(() async => sodium = await SodiumSumoInit.init());

  test('reads back what it printed, however it is typed', () {
    for (var i = 0; i < 200; i++) {
      final code = RecoveryCode.random(sodium);
      final printed = '$code';
      expect(printed, matches(r'^([0-9A-Z]{4}-){6}[0-9A-Z]{4}$'));
      for (final typed in [
        printed,
        ' ${printed.toLowerCase().replaceAll('-', ' ')} ',
        printed.replaceAll('-', '').replaceAll('0', 'o').replaceAll('1', 'l'),
        printed.replaceAll('-', '–').replaceAll('1', 'I'),
      ]) {
        expect(RecoveryCode.tryParse(typed)?.symbols, code.symbols);
      }
    }
  });

  test('notices any one wrong symbol, and anything of another length', () {
    final symbols = RecoveryCode.random(sodium).symbols;
    for (var i = 0; i < symbols.length; i++) {
      for (final other in '0123456789ABCDEFGHJKMNPQRSTVWXYZ'.split('')) {
        if (other == symbols[i]) continue;
        final typed = symbols.replaceRange(i, i + 1, other);
        expect(RecoveryCode.tryParse(typed), isNull, reason: '$i $other');
      }
    }
    for (final typed in ['', symbols.substring(1), '${symbols}0', 'U' * 28]) {
      expect(RecoveryCode.tryParse(typed), isNull);
    }
  });

  test('notices two neighbours swapped', () {
    for (var n = 0; n < 50; n++) {
      final symbols = RecoveryCode.random(sodium).symbols;
      for (var i = 0; i + 1 < symbols.length; i++) {
        final (a, b) = (symbols[i], symbols[i + 1]);
        // Luhn's one blind spot: the first and last symbol of the alphabet.
        if (a == b || {a, b}.containsAll({'0', 'Z'})) continue;
        final typed = symbols.replaceRange(i, i + 2, '$b$a');
        expect(RecoveryCode.tryParse(typed), isNull, reason: '$symbols $i');
      }
    }
  });
}
