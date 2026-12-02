import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/db_snapshot.dart';
import 'package:pulse/backup/kv_mirror.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/budget_suggest.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// Journey: set the app up (payday, budget, spending, card, assets, a split),
/// lose the phone, restore on a new one. Every screen must read the same.
void main() {
  _kvTests();
  for (final payday in [1, 25, 31]) {
    test(
      'a restored phone shows what the old one did (payday $payday)',
      () async {
        final f = await Flow.open(
          now: dubai(2026, 12, 2, 9),
          payday: payday,
          seed: (f) async {
            await f.repo.addCard(
              catalogId: 'enbd-skywards-infinite',
              last4: '1234',
              limit: 20000,
              statementDay: 12,
              dueDay: 5,
              owed: 2500,
            );
            await f.repo.addBankAccount(
              bank: 'Mashreq',
              name: 'Neo',
              kind: BankAccountKind.current,
              balance: 14250,
            );
            await f.repo.addAsset(
              name: 'Gold',
              kind: AssetKind.gold,
              value: 18000,
            );
          },
        );
        await f.c
            .read(budgetImportServiceProvider)
            .applySuggestion(
              const SuggestedBudget(
                lines: [
                  SuggestedLine(
                    'groceries',
                    150000,
                    SuggestBasis.known,
                    fixed: false,
                  ),
                  SuggestedLine(
                    'dining',
                    50000,
                    SuggestBasis.known,
                    fixed: false,
                  ),
                ],
                savingsMinor: 0,
                incomeMinor: 800000,
              ),
            );
        final shop = await f.spend(
          'Carrefour',
          312.4,
          'groceries',
          at: dubai(2026, 12, 2, 8),
        );
        final dinner = await f.spend(
          'Dinner',
          120,
          'dining',
          at: dubai(2026, 11, 28, 20),
        );
        final g = await f.repo.createSplitGroup(
          name: 'Flat',
          members: const [NewGroupMember(name: 'Ali')],
        );
        await f.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e1',
            title: 'Dinner',
            paidBy: 'me',
            amount: 120,
            participants: ['me', g.members.last.id],
            date: dubai(2026, 11, 28, 20),
            transactionId: dinner.id,
          ),
        );
        f.refresh();
        expect(shop.amount, 312.4);
        final before = await f.snapshot();

        // The new phone: an empty database filled from the backup.
        final dumps = await dumpTables(f.db);
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
        final fresh = PulseDatabase(NativeDatabase.memory());
        addTearDown(fresh.close);
        await importTables(fresh, dumps);
        final c2 = ProviderContainer(
          overrides: [
            databaseHolderProvider.overrideWith(() => DatabaseHolder(fresh)),
            analyticsProvider.overrideWithValue(NoopAnalytics()),
          ],
        );
        addTearDown(c2.dispose);
        AppClock.source = () => f.now;
        final restored = await _snapshotOf(c2);

        expect(restored, equals(before));
        expect(before['tabPlanned'], 200000, reason: 'the budget survived');
      },
    );
  }
}

/// Same reads as [FlowSnapshot.snapshot], on a bare container.
Future<Map<String, Object?>> _snapshotOf(ProviderContainer c) async {
  final f = Flow.adopt(c);
  return f.snapshot();
}

void _kvTests() {
  test('preferences kept outside the database travel with a backup', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final old = PulseDatabase(NativeDatabase.memory());
    addTearDown(old.close);
    final oldKv = MemoryKvStore()
      ..data['capture.user_senders'] = '["ADCB-ALERTS"]'
      ..data['ai.memory'] = '[{"rule":"Spinneys is groceries"}]'
      ..data['caps.prefs'] = '{"muted":["x"]}'
      ..data['analytics.install_id'] = 'abc'; // a device id: must stay behind
    await mirrorKvToDb(oldKv, old);

    final fresh = PulseDatabase(NativeDatabase.memory());
    addTearDown(fresh.close);
    await importTables(fresh, await dumpTables(old));
    final newKv = MemoryKvStore()..data['ai.memory'] = '[{"rule":"newer"}]';
    await restoreKvFromDb(newKv, fresh);

    expect(newKv.data['capture.user_senders'], '["ADCB-ALERTS"]');
    expect(newKv.data['caps.prefs'], '{"muted":["x"]}');
    expect(
      newKv.data['ai.memory'],
      '[{"rule":"newer"}]',
      reason: 'what the new phone already has wins',
    );
    expect(newKv.data.containsKey('analytics.install_id'), isFalse);
  });
}
