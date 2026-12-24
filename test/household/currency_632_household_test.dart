import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/household/household_models.dart';
import 'package:pulse/core/household/household_rows.dart';
import 'package:pulse/core/household/household_scope.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/household_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/household_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/household/household_providers.dart';

import '../backup/support.dart' show memoryDb;
import '../wealth_insurance/journeys/journey_kit.dart';

/// #632: a bank account kept in rupees is shared with the household with
/// its own currency beside the converted figure, so it reads in rupees on
/// the other phones too. Phones that do not send it read as before.
/// Synthetic names and amounts.
void main() {
  test('the household line of a rupee account carries what it holds in '
      'rupees; an AED one carries nothing extra', () async {
    final PulseDatabase db = memoryDb();
    addTearDown(db.close);
    final store = LocalHouseholdStore(
      db,
      clock: () => DateTime.utc(2026, 12, 24),
      wealth: () async => const [
        Asset(
          id: 'account:inr',
          name: 'Example Bank India',
          kind: AssetKind.cash,
          value: 4250,
          originalMinor: 10000000,
          originalCurrency: 'INR',
        ),
        Asset(
          id: 'account:aed',
          name: 'Example Bank UAE',
          kind: AssetKind.cash,
          value: 1000,
        ),
      ],
      goals: () async => const [],
    );
    final lines = {
      for (final r in await store.ownRows())
        if (r.table == HTable.lines) r.id: r.values,
    };
    expect(lines['account:inr'], {
      'name': 'Example Bank India',
      'liability': false,
      'value_minor': 425000,
      'currency': 'AED',
      'own_minor': 10000000,
      'own_currency': 'INR',
    });
    expect(lines['account:aed']!.containsKey('own_currency'), isFalse);

    final read = lineFromRow('account:inr', {
      ...lines['account:inr']!,
      'owner': 'm1',
    })!;
    expect(read.valueMinor, 425000);
    expect(read.ownMinor, 10000000);
    expect(read.ownCurrency, 'INR');
  });

  test('a line from an older phone, or with a broken currency, has no own '
      'amount', () {
    final old = lineFromRow('x', {
      'name': 'Savings',
      'value_minor': 100,
      'owner': 'm2',
    })!;
    expect(old.ownMinor, isNull);
    expect(old.ownCurrency, isNull);
    for (final bad in ['inr', 'RUPEES', 7, null]) {
      final l = lineFromRow('x', {
        'name': 'Savings',
        'value_minor': 100,
        'owner': 'm2',
        'own_minor': 5000,
        'own_currency': bad,
      })!;
      expect(l.ownMinor, isNull, reason: '$bad');
      expect(l.ownCurrency, isNull, reason: '$bad');
    }
  });

  testWidgets('Wealth > Joint shows a partner\'s rupee account in rupees '
      'beside the converted figure', (tester) async {
    final joint = JointData(
      config: HouseholdConfig(
        id: 'hh-1',
        name: 'Example home',
        myMemberId: 'm1',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
      members: const [
        HMember(id: 'm1', name: 'Sam'),
        HMember(id: 'm2', name: 'Alex'),
      ],
      txs: const [],
      lines: const [
        HLine(
          id: 'account:inr',
          name: 'Example Bank India',
          isLiability: false,
          valueMinor: 425000,
          owner: 'm2',
          ownMinor: 10000000,
          ownCurrency: 'INR',
        ),
        HLine(
          id: 'account:aed',
          name: 'Example Bank UAE',
          isLiability: false,
          valueMinor: 100000,
          owner: Owner.shared,
        ),
      ],
      goals: const [],
      bills: const [],
      limits: const [],
    );
    final j = await Journey.open(
      tester,
      overrides: [jointDataProvider.overrideWith((ref) async => joint)],
    );
    await j.app.go('/wealth');
    final toggle = find.byKey(const Key('scope_toggle'));
    await j.tap(find.descendant(of: toggle, matching: find.text('Joint')));
    await j.settle(4);
    expect(find.byKey(const Key('joint_networth')), findsOneWidget);
    final inr = Money.fmt(100000, 'INR', decimals: false);
    expect(
      find.textContaining(inr),
      findsOneWidget,
      reason: j.app.visibleText.join(' | '),
    );
    expect(find.text(Money.fmt(4250, 'AED', decimals: false)), findsWidgets);
    expect(j.errors(), isEmpty);
  });
}
