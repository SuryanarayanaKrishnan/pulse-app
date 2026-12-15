import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/net_worth/wealth_screen.dart';

Asset a(String id, AssetKind k, double v) =>
    Asset(id: id, kind: k, name: id, value: v);

void main() {
  group('wealthOwnOweLine', () {
    test('empty or zero explains nothing', () {
      expect(wealthOwnOweLine(const []), isNull);
      expect(wealthOwnOweLine([a('x', AssetKind.cash, 0)]), isNull);
    });
    test('own, owe and debt share from same list', () {
      final line = wealthOwnOweLine([
        a('cash', AssetKind.cash, 80000),
        a('gold', AssetKind.gold, 20000),
        a('card:x', AssetKind.liability, 10000),
      ])!;
      expect(line, contains('You own'));
      expect(line, contains('You owe'));
      expect(line, contains('debt is 10% of what you own'));
    });
    test('no debt says nothing owed, never invents a share', () {
      final line = wealthOwnOweLine([a('cash', AssetKind.cash, 5000)])!;
      expect(line, contains('nothing owed'));
      expect(line, isNot(contains('debt is')));
    });
  });
}
