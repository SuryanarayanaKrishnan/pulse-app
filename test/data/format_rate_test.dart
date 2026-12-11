import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/card_util.dart';

void main() {
  test('rates read as the bank states them, without trailing zeros', () {
    expect(formatRate(7), '7%');
    expect(formatRate(7.000001), '7%');
    expect(formatRate(4.5), '4.5%');
    expect(formatRate(1.25), '1.25%');
    expect(formatRate(0.15), '0.15%');
    expect(formatRate(0.5), '0.5%');
    expect(formatRate(0), '0%');
  });
}
