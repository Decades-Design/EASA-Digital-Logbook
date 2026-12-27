import 'package:easa_digital_log/domain/pilot_record/licence_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('moving swaps neighbours and stops at both ends', () {
    const order = ['a', 'b', 'c'];
    expect(moveLicence(order, 2, up: true), ['a', 'c', 'b']);
    expect(moveLicence(order, 0, up: false), ['b', 'a', 'c']);
    expect(moveLicence(order, 0, up: true), order);
    expect(moveLicence(order, 2, up: false), order);
  });
}
