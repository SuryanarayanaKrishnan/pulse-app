import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/widgets/widgets.dart' show Pill;
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_service.dart' show UpcomingKind;
import 'package:pulse/features/insurance/insurance_screen.dart';
import 'package:pulse/features/insurance/policy_detail_screen.dart';

import 'journey_kit.dart';

/// Insurance policies end to end through the real app (#549): a savings
/// plan whose surrender value counts in net worth, and a health policy
/// whose renewal shows in Upcoming.
void main() {
  Future<List<InsurancePolicy>> policies(Journey j) =>
      j.app.real(() => j.app.container.read(insuranceStoreProvider).policies());

  Future<void> addPolicy(
    Journey j,
    PolicyKind kind,
    String insurer,
    CalDate date, {
    String? cash,
  }) async {
    await j.addFromWealth('policy');
    expect(find.text('Add a policy'), findsOneWidget);
    await j.tap(find.widgetWithText(Pill, kind.label));
    await j.type('policy-insurer', insurer);
    await j.tapKey('policy-date');
    await j.pickDate(date);
    if (cash != null) {
      await j.tapKey('policy-more');
      await j.type('policy-cash', cash);
    }
    await j.tapKey('policy-save');
  }

  testWidgets('a savings policy is added, counted, edited and deleted', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final before = await j.total();
      await addPolicy(
        j,
        PolicyKind.lifeSavings,
        'Example Life',
        const CalDate(2027, 1, 10),
        cash: '50000',
      );

      final p = (await policies(j)).single;
      expect(p.kind, PolicyKind.lifeSavings);
      expect(p.cashValueMinor, 5000000);
      expect(await j.total(), aedClose(before + 50000));

      // Reminders 7 days and 1 day before maturity (30 days is already
      // past), never naming the policy number.
      final ids = InsuranceService.reminderIds(p.id);
      final set = [for (final id in ids) ?j.reminders.scheduled[id]];
      expect(set, hasLength(2));
      expect(set.last.$3.isBefore(DateTime(2027, 1, 10)), isTrue);

      // Upcoming lists the maturity and opens the policy.
      final up = (await j.upcoming()).singleWhere((u) => u.refId == p.id);
      expect(up.kind, UpcomingKind.policy);
      expect(up.date, const CalDate(2027, 1, 10));
      final list = await j.upcomingOnWealth();
      final row = find.descendant(of: list, matching: find.text(up.title));
      expect(row, findsOneWidget);
      await j.tap(row);
      expect(find.byType(PolicyDetailScreen), findsOneWidget);
      await j.back();

      // The insurance value tile: the Insurance card and the policy's
      // value, which opens the policy.
      await j.openTile(AssetKind.insuranceValue);
      expect(find.byType(InsuranceSection), findsOneWidget);
      await j.tapKey('asset_policy:${p.id}');
      expect(find.byType(PolicyDetailScreen), findsOneWidget);

      // Edit the cash value.
      await j.tapKey('policy-edit');
      expect(find.text('Edit policy'), findsOneWidget);
      if (find.byKey(const Key('policy-cash')).evaluate().isEmpty) {
        await j.tapKey('policy-more');
      }
      await j.type('policy-cash', '60000');
      await j.tapKey('policy-save');
      expect((await policies(j)).single.cashValueMinor, 6000000);
      expect(await j.total(), aedClose(before + 60000));

      // Delete: gone, reminders cancelled, total back.
      await j.tapKey('policy-delete');
      await j.tapKey('policy-delete-confirm');
      expect(await policies(j), isEmpty);
      for (final id in ids) {
        expect(j.reminders.scheduled[id], isNull);
      }
      expect(await j.total(), aedClose(before));
      expect((await j.upcoming()).where((u) => u.refId == p.id), isEmpty);
    });
  });

  testWidgets('a health policy renewal shows in Upcoming', (tester) async {
    await journey(tester, (j) async {
      final before = await j.total();
      await addPolicy(
        j,
        PolicyKind.health,
        'Example Health',
        const CalDate(2027, 1, 5),
      );
      final p = (await policies(j)).single;
      // Cover is not something you own: net worth does not move.
      expect(await j.total(), aedClose(before));
      final up = (await j.upcoming()).singleWhere((u) => u.refId == p.id);
      expect(up.date, const CalDate(2027, 1, 5));
      // 7 days and 1 day before; 30 days before was 6 Dec, already past.
      expect(
        j.reminders.scheduled.keys.toSet().intersection(
          InsuranceService.reminderIds(p.id).toSet(),
        ),
        hasLength(2),
      );
      final list = await j.upcomingOnWealth();
      await j.tap(find.descendant(of: list, matching: find.text(up.title)));
      expect(find.byType(PolicyDetailScreen), findsOneWidget);
    });
  });
}
