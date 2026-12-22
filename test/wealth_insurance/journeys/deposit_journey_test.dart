import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/widgets/widgets.dart' show Pill;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/deposit_screens.dart';

import 'journey_kit.dart';

/// Fixed deposits end to end through the real app (#549).
void main() {
  testWidgets('an FD is added, matures in Upcoming, edited and deleted', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final before = await j.total();

      await j.addFromWealth('deposit');
      expect(find.text('Add a fixed deposit'), findsOneWidget);
      await j.type('fd_bank', 'Test Bank');
      await j.type('fd_principal', '100000');
      await j.type('fd_rate', '5');
      await j.type('fd_months', '1');
      await j.tapKey('fd_save');

      final fd = (await j.holdings('fd')).single;
      expect(fd.deposit!.startOn, journeyToday);
      expect(fd.deposit!.maturesOn, const CalDate(2027, 1, 22));
      // Started today: worth what went in.
      expect(await j.total(), aedClose(before + 100000));

      // Reminders 7 days and 1 day before maturity, at the app's time.
      for (final d in depositReminderDays) {
        final r = j.reminders.scheduled[depositNotificationId(fd.id, d)];
        expect(r, isNotNull, reason: '$d days before');
        expect(r!.$1, contains('Test Bank fixed deposit matures'));
      }

      // Upcoming on Wealth lists the maturity and opens the deposit.
      final up = (await j.upcoming()).where((u) => u.refId == fd.id);
      expect(up.single.date, const CalDate(2027, 1, 22));
      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text('Test Bank fixed deposit'),
      );
      expect(row, findsOneWidget);
      await j.tap(row);
      expect(find.byType(DepositDetailScreen), findsOneWidget);
      await j.back();

      // The tile opens the deposits section; the FD is listed once.
      await j.openTile(AssetKind.fixedDeposit);
      expect(find.byType(DepositSection), findsOneWidget);
      expect(find.byKey(Key('fd_row_${fd.id}')), findsOneWidget);
      expect(find.byKey(Key('asset_${fd.id}')), findsNothing);

      // Its page, then edit the amount.
      await j.tapKey('fd_row_${fd.id}');
      expect(find.byType(DepositDetailScreen), findsOneWidget);
      await j.tap(find.byTooltip('Edit'));
      expect(find.text('Edit fixed deposit'), findsOneWidget);
      await j.type('fd_principal', '150000');
      await j.tapKey('fd_save');
      expect(await j.total(), aedClose(before + 150000));
      expect((await j.holdings('fd')).single.id, fd.id);

      // Delete: gone, reminders cancelled, total back.
      await j.tapKey('fd_delete');
      await j.confirm('Delete');
      expect(await j.holdings('fd'), isEmpty);
      expect(await j.total(), aedClose(before));
      for (final d in depositReminderDays) {
        expect(j.reminders.scheduled[depositNotificationId(fd.id, d)], isNull);
      }
      expect((await j.upcoming()).where((u) => u.refId == fd.id), isEmpty);
    });
  });

  testWidgets('an INR FD shows rupees and counts in AED in the total', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final before = await j.total();
      await j.addFromWealth('deposit');
      await j.type('fd_bank', 'Test India Bank');
      await j.type('fd_principal', '500000');
      await j.type('fd_rate', '7');
      await j.tap(find.text('More details'));
      await j.tap(find.widgetWithText(Pill, 'INR'));
      await j.tapKey('fd_save');

      final fd = (await j.holdings('fd')).single;
      expect(fd.currency, 'INR');
      final PriceBook book = await j.app.real(
        () => j.app.container.read(priceBookProvider.future),
      );
      final rate = book.fx('INR')!;
      final aed = (50000000 * rate).round() / 100;

      final asset = (await j.assets()).singleWhere((a) => a.id == fd.id);
      expect(asset.originalMinor, 50000000);
      expect(asset.originalCurrency, 'INR');
      expect(asset.value, aedClose(aed));
      expect(await j.total(), aedClose(before + aed));

      await j.openTile(AssetKind.fixedDeposit);
      expect(find.text('₹5,00,000'), findsOneWidget);
    });
  });
}
