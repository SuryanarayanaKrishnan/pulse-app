import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/analytics/analytics.dart';
import '../core/demo/demo_gate.dart';
import '../core/engine/budget_suggest.dart';
import '../core/engine/dates.dart';
import '../core/engine/goals.dart' show GoalKind;
import '../core/utils/app_clock.dart';
import '../core/engine/types.dart' show TxnSource;
import 'demo_wealth.dart' show seedDemoHoldings;
import 'goal_models.dart';
import 'local/ingest_pipeline.dart' show IngestFields, IngestInput;
import 'local/catalog_service.dart';
import 'local/database.dart';
import 'local/open.dart';
import 'local/splits_store.dart' show NewGroupMember;
import 'models.dart';
import 'providers.dart';

/// The demo household's cards: real cards from the verified catalog, so
/// every card fact, rate and combo on screen is the same one a real person
/// sees. Only the person-side details (digits, limit, balance) are made up.
const demoCardIds = ['mashreq-cashback', 'sib-cashback', 'tabby-card'];

/// Opens the demo household: an in-memory ledger with the bundled card
/// catalog, filled with a believable Dubai month. Nothing touches disk.
Future<PulseDatabase> openDemoHousehold({
  PulseDatabase Function()? open,
  Future<String> Function()? bundledCatalog,
}) async {
  final db = (open ?? openInMemoryDatabase)();
  await CatalogService(db: db, bundled: bundledCatalog).loadBundled();
  await seedDemoHousehold(db);
  return db;
}

/// Fills [db] through the same providers the screens use, so the demo runs
/// the real app end to end. Dates are relative to today (Dubai), so the demo
/// always shows "this month".
Future<void> seedDemoHousehold(PulseDatabase db) async {
  final prevGate = DemoGate.db;
  DemoGate.db = db;
  final c = ProviderContainer(
    overrides: [
      databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
      analyticsProvider.overrideWithValue(NoopAnalytics()),
    ],
  );
  try {
    final repo = c.read(repositoryProvider);
    final today = toDubaiDate(AppClock.now());
    // Noon in Dubai, [daysAgo] days back.
    DateTime day(int daysAgo) {
      final d = today.addDays(-daysAgo);
      return DateTime.utc(d.year, d.month, d.day, 8);
    }

    // Salary on the 25th: the budget runs on that pay cycle.
    await repo.setPayCycleDay(25);
    await repo.setManualSalary(
      const ManualSalary(amountMinor: 2200000, day: 25),
    );

    await repo.addCard(
      catalogId: demoCardIds[0],
      last4: '4821',
      limit: 25000,
      statementDay: 12,
      dueDay: 7,
      owed: 3190,
    );
    await repo.addCard(
      catalogId: demoCardIds[1],
      last4: '1093',
      limit: 15000,
      statementDay: 20,
      dueDay: 15,
      owed: 1240,
    );
    await repo.addCard(
      catalogId: demoCardIds[2],
      last4: '7710',
      limit: 5000,
      owed: 640,
    );

    await c
        .read(budgetImportServiceProvider)
        .applySuggestion(
          const SuggestedBudget(
            lines: [
              SuggestedLine('rent', 650000, SuggestBasis.known, fixed: true),
              SuggestedLine(
                'groceries',
                180000,
                SuggestBasis.known,
                fixed: false,
              ),
              SuggestedLine('dining', 90000, SuggestBasis.known, fixed: false),
              SuggestedLine(
                'transport',
                70000,
                SuggestBasis.known,
                fixed: false,
              ),
              SuggestedLine(
                'utilities',
                60000,
                SuggestBasis.known,
                fixed: true,
              ),
              SuggestedLine(
                'shopping',
                80000,
                SuggestBasis.known,
                fixed: false,
              ),
              SuggestedLine(
                'entertainment',
                40000,
                SuggestBasis.known,
                fixed: false,
              ),
            ],
            savingsMinor: 300000,
            incomeMinor: 2200000,
          ),
        );

    // A current account the salary lands in, so Safe to spend has money.
    await repo.addBankAccount(
      bank: 'Emirates NBD',
      name: 'Current account',
      kind: BankAccountKind.current,
      last4: '3310',
      balance: 14800,
    );

    final cats = {
      for (final k in [...SpendCategory.defaults, ...await repo.categories()])
        k.id: k,
    };
    // About six weeks of everyday life, captured the way a real phone does
    // (bank texts through the real pipeline), so each payment shows its card
    // and what it earned. (merchant, AED, category, card last4, days ago)
    const rows = <(String, double, String, String, int)>[
      ('Carrefour', 214.50, 'groceries', '4821', 0),
      ('Careem', 38, 'transport', '1093', 1),
      ('Talabat', 67, 'dining', '7710', 1),
      ('ENOC', 120, 'transport', '1093', 2),
      ('Noon', 189, 'shopping', '7710', 3),
      ('Starbucks', 29, 'dining', '7710', 4),
      ('Spinneys', 146.25, 'groceries', '4821', 5),
      ('du', 349, 'utilities', '1093', 6),
      ('VOX Cinemas', 95, 'entertainment', '1093', 7),
      ('Lulu Hypermarket', 302.75, 'groceries', '4821', 9),
      ('Salik', 48, 'transport', '1093', 10),
      ('Deliveroo', 54, 'dining', '7710', 11),
      ('Amazon', 129, 'shopping', '7710', 12),
      ('DEWA', 410, 'utilities', '1093', 14),
      ('Carrefour', 188, 'groceries', '4821', 16),
      ('Rent', 6500, 'rent', '3310', 18),
      ('Talabat', 72, 'dining', '7710', 20),
      ('Careem', 41, 'transport', '1093', 22),
      ('IKEA', 455, 'shopping', '7710', 24),
      ('Spinneys', 132, 'groceries', '4821', 27),
      ('ENOC', 115, 'transport', '1093', 30),
      ('Zuma', 380, 'dining', '1093', 33),
      ('Lulu Hypermarket', 276, 'groceries', '4821', 36),
      ('du', 349, 'utilities', '1093', 37),
      ('Noon', 98, 'shopping', '7710', 40),
    ];
    final pipeline = c.read(ingestPipelineProvider)!;
    var n = 0;
    for (final (merchant, aed, cat, last4, ago) in rows) {
      final at = day(ago).add(Duration(minutes: 37 * n));
      final out = await pipeline.ingest(
        IngestInput(
          channel: TxnSource.sms,
          externalId: 'demo:${n++}',
          receivedAt: at,
          fields: IngestFields(
            amountMinor: (aed * 100).round(),
            merchant: merchant,
            last4: last4,
            postedAt: at,
          ),
        ),
      );
      final id = out.transactionId;
      final want = cats[cat];
      if (id != null && want != null)
        await repo.recategorise(id, want, byYou: false);
    }

    final flat = await repo.createSplitGroup(
      name: 'Flat 1204',
      members: const [
        NewGroupMember(name: 'Omar'),
        NewGroupMember(name: 'Priya'),
      ],
    );
    final omar = flat.members.firstWhere((m) => m.name == 'Omar').id;
    final priya = flat.members.firstWhere((m) => m.name == 'Priya').id;
    await repo.addSplitExpense(
      flat.id,
      SplitExpense(
        id: 'demo-internet',
        title: 'Internet',
        paidBy: 'me',
        amount: 389,
        participants: ['me', omar, priya],
        date: day(8),
      ),
    );
    await repo.addSplitExpense(
      flat.id,
      SplitExpense(
        id: 'demo-cleaning',
        title: 'Cleaning',
        paidBy: omar,
        amount: 240,
        participants: ['me', omar, priya],
        date: day(13),
      ),
    );

    await repo.addAsset(name: 'Gold coins', kind: AssetKind.gold, value: 18500);
    await repo.addAsset(
      name: 'Index fund',
      kind: AssetKind.funds,
      value: 42300,
    );

    // A car, an FD, a bond, a PPF account, gratuity, and health and motor
    // policies with one claim, so every Wealth and insurance screen has
    // something to show (#556).
    await seedDemoHoldings(
      holdings: c.read(holdingStoreProvider),
      insurance: c.read(insuranceStoreProvider),
      today: today,
    );

    final goals = c.read(goalServiceProvider);
    await goals.save(
      GoalRecord(
        id: 'demo-holiday',
        name: 'Holiday',
        kind: GoalKind.save,
        targetMinor: 1000000,
        monthlyMinor: 100000,
        createdAt: day(60),
      ),
    );
    await goals.contribute('demo-holiday', 300000, on: today.addDays(-30));
  } finally {
    c.dispose();
    DemoGate.db = prevGate;
  }
}
