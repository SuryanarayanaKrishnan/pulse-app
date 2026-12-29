import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/household/household_models.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/household_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/salary_sorter.dart';
import 'package:pulse/household/household_providers.dart';

import '../../flows/flow_harness.dart';

/// #639: the salary plan adds the household bill share (kept in AED) in
/// the home currency, like the salary it is sorted against. AED home: the
/// share as before. Synthetic data only.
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
  txs: const [],
  lines: const [],
  goals: const [],
  bills: const [
    HBill(
      id: 'b1',
      name: 'Home internet',
      amountMinor: 40000,
      dueDay: 20,
      split: {'m1': 1, 'm2': 1},
    ),
  ],
  limits: const [],
);

void main() {
  for (final home in HomeCurrency.values) {
    test('the bill share in the salary plan, ${home.code} home', () async {
      final kv = MemoryKvStore()
        ..data[HomeCurrencyController.storageKey] = home.code;
      final f = await Flow.open(
        now: dubai(2026, 12, 10, 9),
        payday: 1,
        overrides: [
          kvStoreProvider.overrideWithValue(kv),
          jointDataProvider.overrideWith((ref) async => _joint),
        ],
      );
      await f.c.read(homeCurrencyProvider.notifier).set(home);
      final card = await f.repo.addCard(
        catalogId: 'adcb-365-cashback',
        last4: '4321',
      );
      await f.db
          .into(f.db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 'pay-1',
              accountId: card.id,
              amountMinor: home == HomeCurrency.inr ? 15000000 : 1500000,
              currency: Value(home.code),
              direction: 'credit',
              categoryId: const Value('salary'),
              merchantRaw: const Value('Example Employer'),
              merchantNormalized: const Value('Example Employer'),
              postedAt: dubai(2026, 12, 1, 10),
              source: 'manual',
            ),
          );
      f.refresh();
      final state = await f.c.read(salarySorterProvider.future);
      expect(state, isNotNull, reason: 'the salary landed');
      final line = state!.plan.lines.firstWhere(
        (l) => l.title == 'Home internet',
      );
      final book = await (f.repo as LocalPulseRepository).fxBook();
      final rate = home == HomeCurrency.inr ? book.fxTo('AED', 'INR')! : 1;
      expect(line.amountMinor, (20000 * rate).round());
    });
  }
}
