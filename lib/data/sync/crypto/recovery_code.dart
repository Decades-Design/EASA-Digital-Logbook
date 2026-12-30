import 'package:sodium/sodium_sumo.dart';

/// The code a pilot writes down to get back in without their password.
///
/// 27 random symbols of the alphabet our ids use, which leaves out letters
/// that look like digits, and one that catches a mistyped or swapped symbol.
/// That is 135 random bits: too many to guess.
class RecoveryCode {
  const RecoveryCode._(this.symbols);

  factory RecoveryCode.random(Sodium sodium) {
    final symbols = [
      for (var i = 0; i < _length - 1; i++)
        _alphabet[sodium.randombytes.uniform(_alphabet.length)],
    ].join();
    return RecoveryCode._('$symbols${_check(symbols)}');
  }

  /// Reads a code as typed: in any case, with or without dashes and spaces,
  /// and with O, I and L for the digits they look like. Null if it can't be
  /// one, so the pilot hears of a typing mistake before anything is tried.
  static RecoveryCode? tryParse(String typed) {
    final symbols = typed
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-\u2010-\u2015]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    if (symbols.length != _length ||
        symbols.split('').any((symbol) => !_alphabet.contains(symbol))) {
      return null;
    }
    final random = symbols.substring(0, _length - 1);
    return _check(random) == symbols[_length - 1]
        ? RecoveryCode._(symbols)
        : null;
  }

  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const _length = 28;

  final String symbols;

  /// Luhn's check digit, in base 32.
  static String _check(String symbols) {
    var sum = 0;
    for (var i = 0; i < symbols.length; i++) {
      final value = _alphabet.indexOf(symbols[symbols.length - 1 - i]);
      final weighted = i.isEven ? value * 2 : value;
      sum += weighted ~/ 32 + weighted % 32;
    }
    return _alphabet[(32 - sum % 32) % 32];
  }

  /// In groups of four, to write down.
  @override
  String toString() => [
    for (var i = 0; i < _length; i += 4) symbols.substring(i, i + 4),
  ].join('-');
}
