import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/recurring_plan.dart' show RecurringMonth;
import 'package:pulse/core/household/household_models.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/household_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/household/household_providers.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';
import '../journeys/journey_kit.dart';

/// #639 through the real app over a real (in-memory) database: the
/// household's joint views (Budget > Joint, Wealth > Joint), the member
/// report and the bill shares read in the home currency, converted from
/// the AED the household shares; AED home reads exactly as before. And a
/// home currency switch in Settings words the renewal reminders already set
/// in the new currency at once. Synthetic data only.
final _joint = JointData(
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
  txs: [
    HTx(
      id: 'h1',
      owner: 'm1',
      categoryId: 'groceries',
      amountMinor: 30000,
      isDebit: true,
      postedAt: DateTime.utc(2026, 12, 15, 8),
      merchant: 'Example Mart',
    ),
    HTx(
      id: 'h2',
      owner: 'm2',
      categoryId: 'groceries',
      amountMinor: 20000,
      isDebit: true,
      postedAt: DateTime.utc(2026, 12, 16, 8),
      merchant: 'Example Mart',
    ),
  ],
  lines: const [
    HLine(
      id: 'l1',
      name: 'Joint savings',
      isLiability: false,
      valueMinor: 5000000,
      owner: Owner.shared,
    ),
    HLine(
      id: 'l2',
      name: 'Car loan',
      isLiability: true,
      valueMinor: 1000000,
      owner: 'm2',
    ),
  ],
  goals: const [],
  bills: const [
    HBill(
      id: 'b1',
      name: 'Home internet',
      amountMinor: 40000,
      dueDay: 28,
      split: {'m1': 1, 'm2': 1},
    ),
  ],
  limits: const [
    HLimit(id: 'lim-1', categoryId: 'groceries', limitMinor: 100000),
  ],
);

void main() {
  Future<Journey> open(WidgetTester tester) => Journey.open(
    tester,
    overrides: [jointDataProvider.overrideWith((ref) async => _joint)],
  );

  Future<void> setHome(Journey j, HomeCurrency h) async {
    await j.app.real(
      () => j.app.container.read(homeCurrencyProvider.notifier).set(h),
    );
    invalidateLedgerIn(j.app.container);
    await j.settle(4);
  }

  Future<void> pickJoint(Journey j) async {
    final toggle = find.byKey(const Key('scope_toggle'));
    await j.tap(find.descendant(of: toggle, matching: find.text('Joint')));
    await j.settle(4);
  }

  String joined(Journey j) => j.app.visibleText.join(' | ');

  for (final home in HomeCurrency.values) {
    testWidgets('household views in ${home.code}', (tester) async {
      final j = await open(tester);
      await qaGuard(j.app, () async {
        if (home == HomeCurrency.inr) await setHome(j, home);
        final book = await j.app.real(
          () => j.app.container.read(priceBookProvider.future),
        );
        final rate = home == HomeCurrency.inr ? book.fxTo('AED', 'INR')! : 1;
        String m(int aedMinor) => Money.fmt(
          (aedMinor * rate).round() / 100,
          home.code,
          decimals: false,
        );
        final other = home == HomeCurrency.inr ? 'AED' : '₹';

        // Budget > Joint.
        await j.app.go('/budget');
        await pickJoint(j);
        expect(find.byKey(const Key('joint_budget')), findsOneWidget);
        expect(
          find.textContaining('of ${m(100000)} in joint limits'),
          findsOneWidget,
          reason: joined(j),
        );
        expect(
          find.textContaining('${m(50000)} of ${m(100000)}'),
          findsOneWidget,
          reason: 'the groceries limit row: ${joined(j)}',
        );
        expect(find.text(m(30000)), findsWidgets, reason: 'who spent it');
        expect(
          find.descendant(
            of: find.byKey(const Key('joint_budget')),
            matching: find.textContaining(other),
          ),
          findsNothing,
          reason: joined(j),
        );

        // Wealth > Joint.
        await j.app.go('/wealth');
        await pickJoint(j);
        expect(find.byKey(const Key('joint_networth')), findsOneWidget);
        expect(
          find.text('Own ${m(5000000)} · Owe ${m(1000000)}'),
          findsOneWidget,
          reason: joined(j),
        );
        expect(find.text(m(5000000)), findsWidgets);
        expect(find.text(m(-1000000)), findsWidgets);
        expect(
          find.descendant(
            of: find.byKey(const Key('joint_networth')),
            matching: find.textContaining(other),
          ),
          findsNothing,
          reason: joined(j),
        );

        // The member report.
        await j.app.go('/reports');
        await j.tap(find.text('By member'));
        await j.settle(4);
        expect(
          find.textContaining(m(50000)),
          findsWidgets,
          reason: 'household spent: ${joined(j)}',
        );
        expect(find.textContaining(m(30000)), findsWidgets);

        // The bill share in the month's recurring list.
        AsyncValue<RecurringMonth>? v;
        final sub = j.app.container.listen(
          recurringMonthProvider,
          (_, n) => v = n,
          fireImmediately: true,
        );
        for (var i = 0; i < 80 && !(v?.hasValue ?? false); i++) {
          await j.settle(1);
        }
        sub.close();
        final month = v!.requireValue;
        final bill = month.items.firstWhere((i) => i.title == 'Home internet');
        expect(bill.amountMinor, (20000 * rate).round());
        expect(j.errors(), isEmpty);
      });
    });
  }

  testWidgets('a home currency switch words the renewal reminder again', (
    tester,
  ) async {
    final j = await Journey.open(tester);
    await qaGuard(j.app, () async {
      final c = j.app.container;
      final repo = c.read(repositoryProvider);
      final card = await j.app.real(
        () => repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321'),
      );
      // ₹649 on the 5th of each month: renews 5 Jan, a reminder before.
      for (final (i, mo) in [9, 10, 11, 12].indexed) {
        await j.app.real(
          () => j.app.db!
              .into(j.app.db!.transactions)
              .insert(
                TransactionsCompanion.insert(
                  id: 'nf-$i',
                  accountId: card.id,
                  amountMinor: 64900,
                  currency: const Value('INR'),
                  direction: 'debit',
                  categoryId: const Value('entertainment'),
                  merchantRaw: const Value('Netflix'),
                  merchantNormalized: const Value('Netflix'),
                  postedAt: dubai(2026, mo, 5, 10),
                  source: 'manual',
                  reviewed: const Value(true),
                ),
              ),
        );
      }
      invalidateLedgerIn(c);
      await j.settle(4);

      String? body() {
        for (final v in j.reminders.scheduled.values) {
          if (v.$1.startsWith('Netflix renews')) return v.$2;
        }
        return null;
      }

      // As an app open does: the reminder, in AED.
      var done = false;
      unawaited(
        c
            .read(rescheduleSubscriptionRemindersProvider)()
            .whenComplete(() => done = true),
      );
      for (var i = 0; i < 80 && !done; i++) {
        await j.settle(1);
      }
      expect(done, isTrue, reason: 'the reminders were scheduled');
      final book = await j.app.real(() => c.read(priceBookProvider.future));
      final aed = (64900 * book.fxTo('INR', 'AED')!).round();
      expect(body(), startsWith('AED ${(aed / 100).toStringAsFixed(2)}'));

      // Switch in Settings, as a person does.
      await j.app.go('/settings/look');
      await j.tapKey('settings_more_preferences');
      await j.tapKey('settings_currency_row');
      await j.tapKey('home-currency-option-INR');
      await j.tapKey('home-currency-confirm');
      for (var i = 0; i < 80 && !(body()?.startsWith('₹') ?? false); i++) {
        await j.settle(1);
      }
      expect(c.read(homeCurrencyProvider), HomeCurrency.inr);
      expect(body(), startsWith('₹649'), reason: 'worded again at once');
      expect(j.errors(), isEmpty);
    });
  });
}
