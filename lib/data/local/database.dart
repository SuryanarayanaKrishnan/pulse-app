import 'package:drift/drift.dart';

import 'default_categories.dart';
import 'schema_versions.dart';
import 'tables.dart';

part 'database.g.dart';

/// The on-device database. Open it with `openEncryptedDatabase` in the app,
/// or `PulseDatabase.memory()` / a plain `NativeDatabase` in tests.
@DriftDatabase(
  tables: [
    Accounts,
    CatalogCards,
    UserCards,
    Categories,
    Transactions,
    Budgets,
    MerchantRules,
    Statements,
    StatementLines,
    Assets,
    Liabilities,
    SalaryRecords,
    SavingsGoals,
    GoalContributions,
    RawIngests,
    NetWorthSnapshots,
    RecurringReviews,
    AppSettings,
    PriceCache,
    JewelleryItems,
    DocumentAttachments,
    FundHoldings,
    ValuationSnapshots,
    HouseholdConfigs,
    HouseholdMembers,
    HouseholdBills,
    HouseholdLimits,
    HouseholdMirror,
    BudgetMoves,
    BudgetPrefs,
    RecurringChoices,
    RecurringOverrides,
    VaultEntries,
    VaultNominees,
    InvestmentHoldings,
    InvestingRules,
    InvestingOccurrences,
    SplitGroups,
    SplitMembers,
    SplitExpenses,
    SplitSettlements,
    InsurancePolicies,
    InsuranceClaims,
    SplitPeople,
  ],
)
class PulseDatabase extends _$PulseDatabase {
  PulseDatabase(super.e);

  /// Bump together with a new step in [migration] and a dump in
  /// `drift_schemas/` (`dart run drift_dev schema dump ...`).
  static const currentSchemaVersion = 20;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await seedDefaults();
    },
    // Each schema change: bump [currentSchemaVersion], dump the schema
    // (`dart run drift_dev schema dump lib/data/local/database.dart drift_schemas/`),
    // regenerate steps (`schema steps drift_schemas/ lib/data/local/schema_versions.dart`)
    // and add a `fromNToN+1` callback below. Never drop user data.
    onUpgrade: stepByStep(
      // v2: price cache, jewellery, documents, fund holdings, valuation
      // snapshots. Purely additive: nothing existing is touched.
      from1To2: (m, schema) async {
        await m.createTable(schema.priceCache);
        await m.createTable(schema.jewelleryItems);
        await m.createTable(schema.documentAttachments);
        await m.createTable(schema.fundHoldings);
        await m.createTable(schema.valuationSnapshots);
      },
      // v3: `transactions.reviewed` for swipe-to-review. Everything already in
      // the ledger counts as reviewed, so nobody opens the app to a backlog.
      from2To3: (m, schema) async {
        await m.addColumn(schema.transactions, schema.transactions.reviewed);
        await schema.database.customStatement(
          'UPDATE transactions SET reviewed = 1',
        );
      },
      // v4: `categories.icon_key`, the glyph picked for a custom category.
      // Null everywhere to start with; defaults resolve theirs from the slug.
      from3To4: (m, schema) async {
        await m.addColumn(schema.categories, schema.categories.iconKey);
      },
      // v5: goals. `savings_goals` gains kind, icon, link, pause and
      // completion; contributions get their own table. Additive only: goals
      // saved before keep their name, target and date as `save` goals.
      from4To5: (m, schema) async {
        await m.addColumn(schema.savingsGoals, schema.savingsGoals.kind);
        await m.addColumn(schema.savingsGoals, schema.savingsGoals.iconKey);
        await m.addColumn(schema.savingsGoals, schema.savingsGoals.linkedRef);
        await m.addColumn(schema.savingsGoals, schema.savingsGoals.paused);
        await m.addColumn(schema.savingsGoals, schema.savingsGoals.completedAt);
        await m.createTable(schema.goalContributions);
      },
      // v6: household planning. Ownership (`owner`, `is_private`) on the five
      // things a household can share, and the household's own tables.
      // Additive only: everything existing stays `me`, not private.
      from5To6: (m, schema) async {
        await m.addColumn(schema.accounts, schema.accounts.owner);
        await m.addColumn(schema.accounts, schema.accounts.isPrivate);
        await m.addColumn(schema.transactions, schema.transactions.owner);
        await m.addColumn(schema.transactions, schema.transactions.isPrivate);
        await m.addColumn(schema.assets, schema.assets.owner);
        await m.addColumn(schema.assets, schema.assets.isPrivate);
        await m.addColumn(schema.liabilities, schema.liabilities.owner);
        await m.addColumn(schema.liabilities, schema.liabilities.isPrivate);
        await m.addColumn(schema.savingsGoals, schema.savingsGoals.owner);
        await m.addColumn(schema.savingsGoals, schema.savingsGoals.isPrivate);
        await m.createTable(schema.householdConfigs);
        await m.createTable(schema.householdMembers);
        await m.createTable(schema.householdBills);
        await m.createTable(schema.householdLimits);
        await m.createTable(schema.householdMirror);
      },
      // v7: flex budgeting. A budget group, rollover and sinking-fund cycle
      // on categories, plus `budget_moves` and `budget_prefs`. Additive only:
      // every category keeps its group by default (fixed stays Fixed, the
      // rest Flexible), no rollover, and no moves.
      from6To7: (m, schema) async {
        await m.addColumn(schema.categories, schema.categories.budgetGroup);
        await m.addColumn(schema.categories, schema.categories.rollover);
        await m.addColumn(schema.categories, schema.categories.rolloverStart);
        await m.addColumn(
          schema.categories,
          schema.categories.rolloverStartMinor,
        );
        await m.addColumn(schema.categories, schema.categories.cycleCostMinor);
        await m.addColumn(schema.categories, schema.categories.cycleMonths);
        await m.createTable(schema.budgetMoves);
        await m.createTable(schema.budgetPrefs);
      },
      // v8: recurring payments. `recurring_choices` holds the user's confirm
      // or ignore verdicts. Additive only: rows of the old, never-written
      // `recurring_reviews` are carried over (dismissed becomes ignored).
      from7To8: (m, schema) async {
        await m.createTable(schema.recurringChoices);
        await schema.database.customStatement(
          'INSERT OR IGNORE INTO recurring_choices (series_key, choice) '
          "SELECT series_key, CASE status WHEN 'dismissed' THEN 'ignored' WHEN 'ignored' THEN 'ignored' ELSE 'confirmed' END "
          'FROM recurring_reviews',
        );
      },
      // v9: email receipts. `transactions.receipt_ref` and `receipt_notes`
      // (extracted fields only). Additive, null for everything existing.
      from8To9: (m, schema) async {
        await m.addColumn(schema.transactions, schema.transactions.receiptRef);
        await m.addColumn(
          schema.transactions,
          schema.transactions.receiptNotes,
        );
      },
      // v10: the family vault. Two new tables; nothing existing is touched.
      from9To10: (m, schema) async {
        await m.createTable(schema.vaultEntries);
        await m.createTable(schema.vaultNominees);
      },
      // v11: investing. Three new tables (stock/ETF holdings, recurring
      // rules, their planned buys) and `jewellery_items.approximate` for gold
      // entered from an estimate. Additive only: existing gold stays exact.
      from10To11: (m, schema) async {
        await m.createTable(schema.investmentHoldings);
        await m.createTable(schema.investingRules);
        await m.createTable(schema.investingOccurrences);
        await m.addColumn(
          schema.jewelleryItems,
          schema.jewelleryItems.approximate,
        );
      },
      // v12: household ownership for jewellery and fund holdings. Until now
      // they were always treated as Private; the existing rows are marked
      // Private so nothing starts being shared by this upgrade. Members also
      // gain `removed_by` for the remove-member and re-key flow.
      from11To12: (m, schema) async {
        await m.addColumn(schema.jewelleryItems, schema.jewelleryItems.owner);
        await m.addColumn(
          schema.jewelleryItems,
          schema.jewelleryItems.isPrivate,
        );
        await m.addColumn(schema.fundHoldings, schema.fundHoldings.owner);
        await m.addColumn(schema.fundHoldings, schema.fundHoldings.isPrivate);
        await m.addColumn(
          schema.householdMembers,
          schema.householdMembers.removedBy,
        );
        await schema.database.customStatement(
          'UPDATE jewellery_items SET is_private = 1',
        );
        await schema.database.customStatement(
          'UPDATE fund_holdings SET is_private = 1',
        );
      },
      // v13: the splits ledger on the phone (groups, members, expenses,
      // settlements). Purely additive, so Splits works with no backend.
      from12To13: (m, schema) async {
        await m.createTable(schema.splitGroups);
        await m.createTable(schema.splitMembers);
        await m.createTable(schema.splitExpenses);
        await m.createTable(schema.splitSettlements);
      },
      // v14: `split_expenses.transaction_id`, the payment a split was started
      // from. Null on every existing expense.
      from13To14: (m, schema) async {
        await m.addColumn(
          schema.splitExpenses,
          schema.splitExpenses.transactionId,
        );
      },
      // v15: `recurring_overrides`, subscriptions you add by hand and your
      // edits to the ones Pulse found. A new table; nothing existing changes.
      from14To15: (m, schema) async {
        await m.createTable(schema.recurringOverrides);
      },
      // v16: `recurring_overrides.paused_until`, the day a paused subscription
      // starts again. Null on every existing row (nothing is paused).
      from15To16: (m, schema) async {
        await m.addColumn(
          schema.recurringOverrides,
          schema.recurringOverrides.pausedUntil,
        );
      },
      // v17: people apart from groups. `split_people` (one row per friend),
      // `split_members.person_id` (which person a member is; existing members
      // are linked by name when the splits load) and `split_groups.kind`
      // (`direct` for splits with people outside any group). The two-person
      // groups older builds made for "split with Ali" become direct, so they
      // move from Groups to People. Nothing is deleted.
      from16To17: (m, schema) async {
        await m.createTable(schema.splitPeople);
        await m.addColumn(schema.splitMembers, schema.splitMembers.personId);
        await m.addColumn(schema.splitGroups, schema.splitGroups.kind);
        await schema.database.customStatement("""
UPDATE split_groups SET kind = 'direct'
WHERE emoji = '🙂'
  AND (SELECT COUNT(*) FROM split_members WHERE group_id = split_groups.id) = 2
  AND name = (SELECT name FROM split_members
              WHERE group_id = split_groups.id AND id != 'me')""");
      },
      // v18: insurance policies and claims. Purely additive. Cars, deposits,
      // bonds and retirement accounts use the existing `assets.meta` JSON.
      from17To18: (m, schema) async {
        await m.createTable(schema.insurancePolicies);
        await m.createTable(schema.insuranceClaims);
      },
      // v19: the currency a net worth snapshot was saved in (#582), so
      // history can be shown in the home currency. Additive; old rows are
      // AED.
      from18To19: (m, schema) async {
        await m.addColumn(
          schema.netWorthSnapshots,
          schema.netWorthSnapshots.currency,
        );
      },
      // v20: a currency per split group (#632), and the original amount of
      // an expense paid in another currency than its group's. Additive:
      // every existing group is AED, every existing expense has no original.
      from19To20: (m, schema) async {
        await m.addColumn(schema.splitGroups, schema.splitGroups.currency);
        await m.addColumn(
          schema.splitExpenses,
          schema.splitExpenses.originalAmountMinor,
        );
        await m.addColumn(
          schema.splitExpenses,
          schema.splitExpenses.originalCurrency,
        );
      },
    ),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      if (!details.wasCreated) await seedDefaults();
    },
  );

  /// Idempotent first-run seed: the default categories. (The card catalog is
  /// loaded by `CatalogService`.)
  Future<void> seedDefaults() async {
    await batch((b) {
      for (final c in defaultCategories) {
        b.insert(
          categories,
          CategoriesCompanion.insert(
            id: c.slug,
            slug: Value(c.slug),
            name: c.name,
            kind: Value(c.kind),
            isFixed: Value(c.isFixed),
            icon: Value(c.icon),
            color: Value(c.color),
            sortOrder: Value(c.order),
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
    });
    await into(appSettings).insert(
      AppSettingsCompanion.insert(
        key: 'seeded_at',
        value: DateTime.now().toUtc().toIso8601String(),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  Future<String?> setting(String key) async {
    final row = await (select(
      appSettings,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  /// [putSetting] for a bookkeeping mark of this phone's own reading: it is
  /// not a change of the person's data, so it starts no backup or sync.
  Future<void> putMark(String key, String value) => customUpdate(
    'INSERT INTO app_settings ("key", "value") VALUES (?1, ?2) '
    'ON CONFLICT ("key") DO UPDATE SET "value" = excluded."value"',
    variables: [Variable(key), Variable(value)],
  );

  /// Takes the lock [key] for [hold], unless another holder's has not run
  /// out: the app and a background task are separate programs on one
  /// database. One statement, so two of them can never both get it.
  Future<bool> takeLease(
    String key,
    String holder, {
    required Duration hold,
    required DateTime now,
  }) async {
    final t = now.millisecondsSinceEpoch;
    final n = await customUpdate(
      'INSERT INTO app_settings ("key", "value") VALUES (?1, ?2) '
      'ON CONFLICT ("key") DO UPDATE SET "value" = excluded."value" '
      'WHERE CAST("value" AS INTEGER) <= ?3 '
      "OR substr(\"value\", instr(\"value\", '|') + 1) = ?4 "
      // A clock set back must not lock mail reading out for long.
      'OR CAST("value" AS INTEGER) > ?5',
      variables: [
        Variable(key),
        Variable('${t + hold.inMilliseconds}|$holder'),
        Variable(t),
        Variable(holder),
        Variable(t + const Duration(minutes: 10).inMilliseconds),
      ],
    );
    return n > 0;
  }

  /// Gives [key] back, if [holder] still has it.
  Future<void> dropLease(String key, String holder) => customUpdate(
    'DELETE FROM app_settings WHERE "key" = ?1 '
    "AND substr(\"value\", instr(\"value\", '|') + 1) = ?2",
    variables: [Variable(key), Variable(holder)],
  );

  Future<void> putSetting(String key, String value) => into(
    appSettings,
  ).insertOnConflictUpdate(AppSettingsCompanion.insert(key: key, value: value));
}
