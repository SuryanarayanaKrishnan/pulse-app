import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/features/wealth/vehicle_screens.dart';

import 'journey_kit.dart';

/// A car, end to end through the real app: Add to Wealth, its section, its
/// page, edit, net worth, history, delete (#549).
void main() {
  testWidgets('a car is added, valued, edited and deleted', (tester) async {
    await journey(tester, (j) async {
      final before = await j.total();

      await j.addFromWealth('vehicle');
      expect(find.text('Add a car'), findsOneWidget);
      await j.type('vehicle-name', 'Test car');
      await j.type('vehicle-price', '120000');
      await j.tapKey('vehicle-date');
      await j.pickToday();
      expect(find.byKey(const Key('vehicle-preview')), findsOneWidget);
      await j.tapKey('vehicle-save');

      final car = (await j.holdings('vehicle')).single;
      expect(car.name, 'Test car');
      expect(car.vehicle!.purchasedOn, journeyToday);
      // Bought today: worth what was paid.
      expect(await j.total(), aedClose(before + 120000));

      // Net worth history records today's total with the car in it.
      j.app.container.invalidate(netWorthHistoryProvider);
      final history = await j.app.real(
        () => j.app.container.read(netWorthHistoryProvider.future),
      );
      expect(history.last.date, journeyToday);
      expect(
        (history.last.assetsMinor - history.last.liabilitiesMinor) / 100,
        aedClose(before + 120000),
      );

      // Its tile opens its own section, listed once.
      await j.openTile(AssetKind.vehicle);
      expect(find.byType(VehicleSection), findsOneWidget);
      expect(find.byKey(Key('vehicle-row-${car.id}')), findsOneWidget);
      expect(find.text('Other vehicles'), findsNothing);
      expect(find.byKey(Key('asset_${car.id}')), findsNothing);

      // Its page, then edit the price.
      await j.tapKey('vehicle-row-${car.id}');
      expect(find.byType(VehicleDetailScreen), findsOneWidget);
      await j.tapKey('vehicle-edit');
      expect(find.text('Edit car'), findsOneWidget);
      await j.type('vehicle-price', '90000');
      await j.tapKey('vehicle-save');
      expect(await j.total(), aedClose(before + 90000));
      expect(find.text('AED 90,000'), findsWidgets);

      // Delete from its page: gone, and the total is back.
      await j.tapKey('vehicle-delete');
      await j.tapKey('vehicle-delete-confirm');
      expect(await j.holdings('vehicle'), isEmpty);
      expect(await j.total(), aedClose(before));
      expect((await j.assets()).where((a) => a.id == car.id), isEmpty);
    });
  });
}
