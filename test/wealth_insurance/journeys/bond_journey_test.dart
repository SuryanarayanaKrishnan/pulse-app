import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/bonds.dart';
import 'package:pulse/core/engine/holdings/holding_value.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/wealth_service.dart' show UpcomingKind;
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/bond_screens.dart';

import 'journey_kit.dart';

/// A corporate bond end to end through the real app (#549).
void main() {
  testWidgets('a bond is added, its coupon shows, edited and deleted', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final before = await j.total();

      await j.addFromWealth('bond');
      expect(find.text('Add a bond'), findsOneWidget);
      await j.type('bond-issuer', 'Example Finance');
      await j.type('bond-face', '1000');
      await j.type('bond-units', '10');
      await j.type('bond-rate', '6');
      await j.tapKey('bond-maturity');
      await j.pickDate(const CalDate(2027, 12, 28));
      await j.tapKey('bond-save');

      final bond = (await j.holdings('bond')).single;
      final m = bond.bond!;
      expect(m.maturesOn, const CalDate(2027, 12, 28));
      expect(m.couponsPerYear, 1);
      // Face value plus the interest built up since the last coupon.
      final value = holdingValueMinor(bond, journeyToday)!;
      expect(value, greaterThan(1000000));
      expect(value, 1000000 + accruedInterestMinor(m, journeyToday));
      expect(await j.total(), aedClose(before + value / 100));

      // A maturity reminder, a week before.
      final r = j.reminders.scheduled[bondReminderId(bond.id)];
      expect(r, isNotNull);
      expect(r!.$1, 'Example Finance matures in a week');

      // The coupon on 28 Dec is coming up, and opens the bond.
      final coupon = (await j.upcoming()).singleWhere(
        (u) => u.refId == bond.id,
      );
      expect(coupon.kind, UpcomingKind.bond);
      expect(coupon.date, const CalDate(2026, 12, 28));
      expect(coupon.detail, 'Coupon of AED 600');
      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text('Coupon of AED 600'),
      );
      expect(row, findsOneWidget);
      await j.tap(row);
      expect(find.byType(BondDetailScreen), findsOneWidget);
      await j.back();

      // The tile opens the bonds section; the bond is listed once.
      await j.openTile(AssetKind.bonds);
      expect(find.byType(BondSection), findsOneWidget);
      expect(find.byKey(Key('bond-row-${bond.id}')), findsOneWidget);
      expect(find.byKey(Key('asset_${bond.id}')), findsNothing);

      // Its page, then double the units.
      await j.tapKey('bond-row-${bond.id}');
      expect(find.byType(BondDetailScreen), findsOneWidget);
      await j.tap(find.byTooltip('Edit'));
      expect(find.text('Edit bond'), findsOneWidget);
      await j.type('bond-units', '20');
      await j.tapKey('bond-save');
      final edited = (await j.holdings('bond')).single;
      expect(edited.id, bond.id);
      expect(await j.total(), aedClose(before + 2 * value / 100));

      // Delete: gone, reminder cancelled, total back.
      await j.tapKey('bond-delete');
      await j.confirm('Delete');
      expect(await j.holdings('bond'), isEmpty);
      expect(j.reminders.scheduled[bondReminderId(bond.id)], isNull);
      expect(await j.total(), aedClose(before));
      expect((await j.upcoming()).where((u) => u.refId == bond.id), isEmpty);
    });
  });
}
