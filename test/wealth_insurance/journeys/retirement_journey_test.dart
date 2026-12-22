import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/gratuity.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/gratuity_screens.dart';
import 'package:pulse/features/wealth/retirement_screens.dart';

import 'journey_kit.dart';

/// PPF (in rupees) and the UAE gratuity end to end through the real app
/// (#549).
void main() {
  testWidgets('a PPF account is added in rupees, edited and deleted', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final before = await j.total();
      final PriceBook book = await j.app.real(
        () => j.app.container.read(priceBookProvider.future),
      );
      final rate = book.fx('INR')!;

      await j.addFromWealth('retirement');
      expect(find.text('Add a retirement account'), findsOneWidget);
      await j.tapKey('retirement-scheme-ppf');
      await j.type('retirement-balance', '500000');
      await j.tap(find.text('Use today'));
      await j.tapKey('retirement-save');

      final ppf = (await j.holdings('retirement')).single;
      expect(ppf.currency, 'INR');
      expect(ppf.retirement!.scheme, RetirementScheme.ppf);
      expect(ppf.retirement!.balanceOn, journeyToday);
      // The balance is from today, so it is worth exactly that, in AED at
      // the rupee rate.
      final aed = (50000000 * rate).round() / 100;
      final asset = (await j.assets()).singleWhere((a) => a.id == ppf.id);
      expect(asset.kind, AssetKind.retirement);
      expect(asset.originalMinor, 50000000);
      expect(await j.total(), aedClose(before + aed));

      // The tile opens the retirement section; listed once.
      await j.openTile(AssetKind.retirement);
      expect(find.byType(RetirementSection), findsOneWidget);
      expect(find.byType(GratuityCard), findsOneWidget);
      expect(find.byKey(Key('retirement_swipe_${ppf.id}')), findsOneWidget);
      expect(find.byKey(Key('asset_${ppf.id}')), findsNothing);

      // Its page, then a newer balance.
      await j.tapKey('retirement_swipe_${ppf.id}');
      expect(find.byType(RetirementDetailScreen), findsOneWidget);
      await j.tap(find.byTooltip('Edit'));
      expect(find.text('Edit account'), findsOneWidget);
      await j.type('retirement-balance', '600000');
      await j.tapKey('retirement-save');
      final aed2 = (60000000 * rate).round() / 100;
      expect(await j.total(), aedClose(before + aed2));

      await j.tapKey('retirement-delete');
      await j.confirm('Delete');
      expect(await j.holdings('retirement'), isEmpty);
      expect(await j.total(), aedClose(before));
    });
  });

  testWidgets('the gratuity estimate is added, counted, edited and removed', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final before = await j.total();

      await j.addFromWealth('gratuity');
      await j.tapKey('gratuity_joined');
      await j.pickDate(const CalDate(2018, 1, 15));
      await j.type('gratuity_basic', '10000');
      await j.tapKey('gratuity_save');

      final g = (await j.holdings('retirement')).single;
      expect(g.retirement!.scheme, RetirementScheme.gratuity);
      final est = gratuityValueMinor(g.retirement!, journeyToday)!;
      // Nearly 9 years: 21 days a year for 5, then 30 days a year.
      expect(est, greaterThan(10000 * 100 * 21 * 5 ~/ 30));
      // Net worth counts the estimate (#548 through retirement.dart).
      final asset = (await j.assets()).singleWhere((a) => a.id == g.id);
      expect(asset.value, aedClose(est / 100));
      expect(await j.total(), aedClose(before + est / 100));

      // The retirement tile shows the card, not a second row for it.
      await j.openTile(AssetKind.retirement);
      expect(find.byKey(const Key('gratuity_card')), findsOneWidget);
      expect(find.byKey(Key('asset_${g.id}')), findsNothing);

      // Tap it to edit the basic pay: the total follows.
      await j.tapKey('gratuity_card');
      await j.type('gratuity_basic', '12000');
      await j.tapKey('gratuity_save');
      final g2 = (await j.holdings('retirement')).single;
      expect(g2.id, g.id);
      final est2 = gratuityValueMinor(g2.retirement!, journeyToday)!;
      expect(est2, (est * 1.2).round());
      expect(await j.total(), aedClose(before + est2 / 100));

      // Remove it.
      await j.tapKey('gratuity_card');
      await j.tapKey('gratuity_remove');
      await j.confirm('Remove');
      expect(await j.holdings('retirement'), isEmpty);
      expect(await j.total(), aedClose(before));
      expect(find.byKey(const Key('gratuity_card')), findsNothing);
    });
  });
}
