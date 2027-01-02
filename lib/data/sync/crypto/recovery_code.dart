import 'package:sodium/sodium_sumo.dart';

/// The code a pilot writes down to get back in without their password.
///
/// 27 random symbols and one to check them: 135 random bits, too many to guess.
class RecoveryCode extends _Code {
  const RecoveryCode._(super.symbols);

  factory RecoveryCode.random(Sodium sodium) =>
      RecoveryCode._(_Code.make(sodium, _length));

  /// See [_Code.read].
  static RecoveryCode? tryParse(String typed) =>
      switch (_Code.read(typed, _length)) {
        final symbols? => RecoveryCode._(symbols),
        null => null,
      };

  static const _length = 28;
}

/// The code a new device shows, to be typed on one that has the key. It locks
/// the key on its way through the server, for a few minutes.
///
/// 75 random bits, short enough to type. Argon2id makes each guess slow for a
/// server that keeps what it passed on.
class DeviceCode extends _Code {
  const DeviceCode._(super.symbols);

  factory DeviceCode.random(Sodium sodium) =>
      DeviceCode._(_Code.make(sodium, _length));

  /// See [_Code.read].
  static DeviceCode? tryParse(String typed) =>
      switch (_Code.read(typed, _length)) {
        final symbols? => DeviceCode._(symbols),
        null => null,
      };

  static const _length = 16;
}

/// Random symbols of the alphabet our ids use, which leaves out letters that
/// look like digits, and a last one that catches a mistyped or swapped symbol.
abstract class _Code {
  const _Code(this.symbols);

  final String symbols;

  static String make(Sodium sodium, int length) {
    final symbols = [
      for (var i = 0; i < length - 1; i++)
        _alphabet[sodium.randombytes.uniform(_alphabet.length)],
    ].join();
    return '$symbols${_check(symbols)}';
  }

  /// Reads a code as typed: in any case, with or without dashes and spaces,
  /// and with O, I and L for the digits they look like. Null if it can't be
  /// one, so the pilot hears of a typing mistake before anything is tried.
  static String? read(String typed, int length) {
    final symbols = typed
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-\u2010-\u2015]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    if (symbols.length != length ||
        symbols.split('').any((symbol) => !_alphabet.contains(symbol))) {
      return null;
    }
    final random = symbols.substring(0, length - 1);
    return _check(random) == symbols[length - 1] ? symbols : null;
  }

  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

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
    for (var i = 0; i < symbols.length; i += 4) symbols.substring(i, i + 4),
  ].join('-');
}
