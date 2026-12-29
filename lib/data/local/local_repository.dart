import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:material_ui/material_ui.dart' show Color, DateUtils;

import '../card_util.dart' show formatRate;
import '../../core/currency/home_currency.dart';
import '../../core/engine/card_art.dart';
import '../../core/engine/card_choice.dart';
import '../../core/engine/catalog.dart' show CatalogCard;
import '../../core/engine/dates.dart';
import '../../core/engine/dedupe.dart' show merchantScore, minMerchantScore;
import 'budget_plan_store.dart' show LocalBudgetPlanStore, carryLimitsBack;
import '../../core/engine/due_reminders.dart' show DuePlan, duePlanFor;
import 'card_dues_store.dart' show loadDueInputs, recordSummaryDue;
import '../../core/engine/goals.dart';
import '../goal_service.dart';
import 'goal_store.dart';
import '../../core/engine/merchants.dart';
import '../../core/engine/networth.dart';
import '../../core/engine/nw_history.dart';
import '../../core/engine/pay_cycle.dart';
import '../../core/engine/recategorise.dart';
import '../../core/engine/review.dart';
import '../../core/engine/recurring.dart' as recurring;
import '../../core/engine/recurring_overrides.dart'
    show applyOverrides, typedBillsIn;
import '../../core/engine/typed_bills.dart';
import '../recurring_service.dart' show overrideFromRow;
import '../../core/engine/rewards.dart';
import '../../core/engine/rule_engine.dart' as eng;
import '../../core/engine/types.dart' show Direction, TxnSource;
import '../../core/engine/user_edits.dart';
import '../api/api_exception.dart';
import '../api/dto.dart';
import '../cap_snapshot.dart';
import '../insights.dart';
import '../models.dart';
import '../splits_util.dart';
import '../wealth_service.dart';
import '../insurance_models.dart';
import '../../core/engine/holdings/holding_value.dart';
import 'holding_store.dart';
import '../../core/engine/prices.dart';
import '../recategoriser.dart';
import '../repository.dart';
import '../rules.dart';
import '../statements.dart';
import '../../core/engine/card_value.dart';
import 'card_cycles.dart';
import 'card_cycles.dart'
    as cc
    show separateCapCatalogs, setCapShared, partnerCapCatalogs, setPartnerHolds;
import 'card_value_report.dart';
import 'found_missed_data.dart';
import '../../core/engine/found_missed.dart' show FoundMissed;
import 'month_review_data.dart';
import '../../core/engine/month_review.dart' show MonthReview;
import '../../core/source/payment_source.dart'
    show SourceBook, isPayLaterIssuer, sourceBankName, sourceCardName;
import 'catalog_service.dart';
import 'database.dart';
import 'own_transfers_store.dart';
import 'tabby_instalments_store.dart' show loadInstalmentPlans;
import '../../core/engine/own_transfers.dart'
    show cardBillTag, handPaidWindow, origCategoryTagPrefix, ownTransferTag;
import 'ids.dart';
import 'emailed_statements.dart';
import 'fx_rows.dart';
import 'home_rows.dart';
import 'ingest_pipeline.dart';
import 'splits_store.dart';
import 'split_share_store.dart' show SplitShareConfigStore;
import '../digit_suggestion.dart';
import 'card_assign.dart';
import 'card_assign.dart' as assign show removeStatementPayments;
import 'statement_service.dart';
import '../../core/utils/app_clock.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _cardGradients = [
  [Color(0xFF0B1F4B), Color(0xFF1E3A8A), Color(0xFFB91C1C)],
  [Color(0xFF111827), Color(0xFF374151), Color(0xFF0EA5E9)],
  [Color(0xFF3B0764), Color(0xFF7C3AED), Color(0xFFEC4899)],
  [Color(0xFF064E3B), Color(0xFF059669), Color(0xFF22D3EE)],
];
const _accountGradients = [
  [Color(0xFF1B2433), Color(0xFF2E3B50)],
  [Color(0xFF173530), Color(0xFF285A50)],
  [Color(0xFF38332D), Color(0xFF575047)],
];

double _aed(int minor) => minor / 100;

String _monthKey(int year, int month) =>
    '$year-${month.toString().padLeft(2, '0')}-01';

/// The on-device data source. Everything personal is computed here from the
/// encrypted database; nothing leaves the phone. Features that need a server
/// (splits with other people, family sharing, statement parsing, Gmail) go
/// to [shared] when a backend is configured and report "not supported"
/// otherwise.
class LocalPulseRepository
    implements
        PulseRepository,
        Recategoriser,
        NetWorthHistorySource,
        CapSource,
        CapShareSettings,
        SplitLedger,
        SplitCurrencyLedger,
        SplitPeopleLedger {
  LocalPulseRepository({
    required this.db,
    required this.catalog,
    required this.pipeline,
    this.shared,
    this.wealth,
    this.statementService,
    this.homeCurrency,
    DateTime Function()? clock,
    // Kept so callers compile; split groups no longer go to the server.
    bool Function()? cloudReady,
    this.homeCurrencyNow,
  }) : _clock = clock ?? AppClock.now;

  /// Reads the person's home currency code (#579), from the same store as
  /// `homeCurrencyProvider`. Null (or anything unreadable) means AED, which
  /// is how the app worked before the choice existed. Only used when
  /// [homeCurrencyNow] is not given (#599).
  final Future<String?> Function()? homeCurrency;

  /// The home currency code (AED or INR): the one answer every total in
  /// this repository uses, ledger and budgets (#579) as much as wealth and
  /// net worth (#582), so the two can never disagree (#599).
  ///
  /// [homeCurrencyNow] wins when given: it is the live setting, so a switch
  /// applies at once and there is no storage read (and no race with the
  /// save that follows a switch) on every total. Otherwise [homeCurrency] is
  /// read from storage. Neither given, or unreadable: AED.
  Future<String> _home() async {
    final now = homeCurrencyNow;
    if (now != null) {
      try {
        return HomeCurrency.fromCode(now()).code;
      } on Object {
        return 'AED';
      }
    }
    final read = homeCurrency;
    if (read == null) return 'AED';
    try {
      return HomeCurrency.fromCode(await read()).code;
    } on Object {
      return 'AED';
    }
  }

  /// The home currency and the rates to reach it; null for AED, where every
  /// path below runs exactly as it did before the choice existed.
  Future<_HomeFx?> _homeFx() async {
    final code = await _home();
    return code == 'AED' ? null : _HomeFx(code, await fxBook());
  }

  /// Statement PDFs read on this device; without it uploads need the server.
  final LocalStatementService? statementService;

  late final LocalSplitsStore _splits = LocalSplitsStore(db, clock: _clock);

  /// Jewellery, funds and prices (optional so older call sites still work).
  final WealthService? wealth;

  /// The live home currency code (AED or INR), read on every call so a
  /// switch applies at once (#582). See [_home], which every total uses.
  final String Function()? homeCurrencyNow;

  final PulseDatabase db;
  final CatalogService catalog;
  final IngestPipeline pipeline;
  final PulseRepository? shared;
  final DateTime Function() _clock;

  CalDate get _today => toDubaiDate(_clock());

  // ---- loading helpers -------------------------------------------------------

  Future<Map<String, AccountRow>> _accountMap() async => {
    for (final a in await db.select(db.accounts).get()) a.id: a,
  };

  Future<Map<String, CategoryRow>> _categoryMap() async => {
    for (final c in await db.select(db.categories).get()) c.id: c,
  };

  static String _label(AccountRow a) {
    final base = (a.institution?.isNotEmpty ?? false) ? a.institution! : a.name;
    return a.last4 == null ? base : '$base ••${a.last4}';
  }

  static CategoryKind _kind(String k) => switch (k) {
    'income' => CategoryKind.income,
    'transfer' => CategoryKind.transfer,
    _ => CategoryKind.expense,
  };

  static const _otherIncome = SpendCategory(
    'other_income',
    'Other Income',
    kind: CategoryKind.income,
  );

  static SpendCategory _spendCategory(CategoryRow? c, {bool income = false}) {
    // Money in with no category, and "Other Income", are not pay: they
    // show as Other Income, never Salary (#221).
    if (c == null) return income ? _otherIncome : SpendCategory.other;
    final known = SpendCategory.byId(c.id);
    if (known != null) return known;
    if (c.id == 'other_income') {
      return SpendCategory.custom(
        c.id,
        c.name,
        kind: CategoryKind.income,
        iconKey: c.iconKey,
      );
    }
    if (c.id == 'transfer') return SpendCategory.cardPayments;
    return SpendCategory.custom(
      c.id,
      c.name,
      kind: _kind(c.kind),
      iconKey: c.iconKey,
    );
  }

  Transaction _toTx(
    TxRow t,
    Map<String, AccountRow> accounts,
    Map<String, CategoryRow> cats, {
    int othersMinor = 0,
    _HomeFx? home,
  }) {
    final income = t.direction == 'credit';
    // In the home currency, when that is not AED and the row is not in it.
    final homeRow = home == null || t.currency == home.code
        ? null
        : rowInHome(t, home.code, home.book);
    final acct = accounts[t.accountId];
    final norm = t.merchantNormalized?.trim() ?? '';
    final raw = t.merchantRaw?.trim() ?? '';
    return Transaction(
      id: t.id,
      merchant: norm.isNotEmpty
          ? norm
          : (raw.isNotEmpty ? raw : 'Unknown merchant'),
      amount: _aed(t.amountMinor),
      category: _spendCategory(cats[t.categoryId], income: income),
      rawDescription: raw.isNotEmpty ? raw : null,
      date: t.postedAt,
      source: txSourceFor(t.source),
      cardId: t.accountId,
      accountLabel: acct == null ? 'Account' : _label(acct),
      isIncome: income,
      excluded: t.excludeFromBudget,
      pendingHold: t.tags.contains('pending_hold'),
      reviewed: t.reviewed,
      receiptNotes: t.receiptNotes,
      note: t.notes,
      receiptRef: t.receiptRef,
      confidence: _transferKind(t) != null && !t.reviewed
          ? 0.2
          : categoryConfidence(
              hasCategory: t.categoryId != null,
              isOther: t.categoryId == 'other',
              ruleApplied: t.appliedRuleId != null,
              fromStatement: t.statementLocked,
              learned: t.tags.contains('"${eng.learnedTag}"'),
            ),
      learned: t.tags.contains('"${eng.learnedTag}"'),
      guess: t.tags.contains('"guess_category"'),
      transferKind: _transferKind(t),
      currency: t.currency,
      othersShare: _aed(othersMinor),
      foreign: _fxOf(t.tags),
      refund: _isRefund(t),
      sources: _sourcesOf(t.sources),
      edited: t.tags.contains('"$userEditedTag"'),
      categoryByYou: t.tags.contains('"$editedCategoryTag"'),
      homeCurrency: home?.code ?? 'AED',
      homeValue: homeRow != null && homeRow.currency == home!.code
          ? _aed(homeRow.amountMinor)
          : null,
    );
  }

  /// A row's stored tag list with "the person picked this category" set to
  /// [byYou]. An unreadable list starts empty (never a reason to fail).
  static String _categoryByYouTags(String raw, {required bool byYou}) {
    List<String> tags;
    try {
      final v = jsonDecode(raw);
      tags = v is List ? [for (final t in v) '$t'] : <String>[];
    } on Object {
      tags = <String>[];
    }
    return jsonEncode(tagsWithCategoryByYou(tags, byYou: byYou));
  }

  /// The stored JSON list of channels that saw a payment; empty when the
  /// column is unreadable (never a reason to fail the ledger).
  static List<String> _sourcesOf(String raw) {
    try {
      final v = jsonDecode(raw);
      return v is List ? [for (final s in v) '$s'] : const [];
    } on Object {
      return const [];
    }
  }

  static final _fxTag = RegExp(r'"fx:([A-Z]{3}):(\d+):(exact|approx)"');

  /// The original amount of a payment shown in AED, from its `fx:` tag.
  static ForeignAmount? _fxOf(String tags) {
    final m = _fxTag.firstMatch(tags);
    if (m == null) return null;
    return ForeignAmount(
      m.group(1)!,
      int.parse(m.group(2)!) / 100,
      approximate: m.group(3) == 'approx',
    );
  }

  /// Own-account movement kind from the tags, else null.
  static String? _transferKind(TxRow t) {
    if (!t.tags.contains('"own_transfer"')) return null;
    return t.tags.contains('"card_bill"') ? 'card_bill' : 'own_account';
  }

  @override
  Future<void> resolveTransfer(String txId, {required bool isTransfer}) =>
      isTransfer ? confirmOwnTransfer(db, txId) : revertOwnTransfer(db, txId);

  @override
  Future<void> setReviewed(Iterable<String> txIds, bool reviewed) async {
    final ids = txIds.toList();
    if (ids.isEmpty) return;
    await (db.update(db.transactions)..where((t) => t.id.isIn(ids))).write(
      TransactionsCompanion(reviewed: Value(reviewed)),
    );
  }

  Future<List<TxRow>> _txRows({DateTime? since}) async {
    await _planSalary();
    return _txRowsQuery(since: since);
  }

  /// Foreign-currency rows as AED, so every total is in one currency. The AED
  /// the bank billed (an `aed_billed:` tag, from the alert or the matched
  /// statement) is exact; otherwise today's cached rate is used and the row is
  /// marked approximate. A currency with no rate stays foreign (and out of
  /// totals). The original amount rides along as an `fx:CCY:minor:exact|approx`
  /// tag, which the domain Transaction shows.
  Future<List<TxRow>> _inAed(List<TxRow> rows) async {
    if (rows.every((t) => t.currency == 'AED')) return rows;
    return rowsInAed(rows, await fxBook());
  }

  /// The rates used to show foreign-currency payments in AED.
  Future<PriceBook> fxBook() async =>
      wealth == null ? bundledPriceBook() : await wealth!.book();

  Future<List<TxRow>> _txRowsQuery({DateTime? since}) async => _inAed(
    await (db.select(db.transactions)
          ..where(
            (t) =>
                t.deletedAt.isNull() &
                (since == null
                    ? const Constant(true)
                    : t.postedAt.isBiggerOrEqualValue(since)),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.postedAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .get(),
  );

  /// [rows] with split payments cut down to your own share, for budgets and
  /// category trends: a AED 120 dinner split in two counts as AED 60 spent.
  /// The payment itself (and cash flow) keep the real amount.
  ///
  /// With [home] (a home currency other than AED) the rows are already in it
  /// and the others' share (kept in AED) is converted to match.
  Future<List<TxRow>> _netOfSplits(List<TxRow> rows, [_HomeFx? home]) async {
    final back = await _splits.othersShares();
    return [
      for (final t in rows)
        if (back[t.id] case final share?)
          t.copyWith(
            amountMinor: (t.amountMinor - _othersIn(share, t, home)).clamp(
              0,
              t.amountMinor,
            ),
          )
        else if (_isRefund(t))
          // A refund gives the money back to the category it was spent in:
          // counted as negative spend, so AED 120 spent and AED 120 refunded
          // is AED 0 spent.
          t.copyWith(direction: 'debit', amountMinor: -t.amountMinor)
        else
          t,
    ];
  }

  /// [rows] (as loaded, in AED) in the home currency; the same list for AED.
  List<TxRow> _toHome(List<TxRow> rows, _HomeFx? home) =>
      home == null ? rows : rowsInHome(rows, home.code, home.book);

  /// A split's others' share in [t]'s currency (minor units): as it is when
  /// the group is in [t]'s currency, converted the way [t] was when [t] was
  /// put in the home currency from AED, else in proportion to [t] (a group
  /// in another currency than the payment, #632). Zero when there is none.
  int _othersIn(OthersShare? share, TxRow t, _HomeFx? home) {
    if (share == null) return 0;
    if (share.currency == t.currency) return share.minor;
    if (share.currency == 'AED' && home != null && t.currency == home.code) {
      return aedMinorInHome(share.minor, home.code, home.book) ?? share.minor;
    }
    return share.inPayment(t.amountMinor, t.currency);
  }

  /// An AED figure (a balance, a card due) in the home currency; unchanged
  /// for AED. With no rate it stays as it is.
  double _aedIn(double aed, _HomeFx? home) {
    if (home == null) return aed;
    final rate = home.book.fxTo('AED', home.code);
    return rate == null ? aed : aed * rate;
  }

  bool _isRefund(TxRow t) =>
      t.direction == 'credit' &&
      !t.excludeFromBudget &&
      (jsonDecode(t.tags) as List).contains(refundTag);

  Future<Transaction> _txById(String id) async {
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(id))).getSingle();
    return _toTx(row, await _accountMap(), await _categoryMap());
  }

  /// Row id of the category the UI picked.
  Future<String> _categoryId(SpendCategory c) async {
    final row = await (db.select(
      db.categories,
    )..where((t) => t.id.equals(c.id))).getSingleOrNull();
    if (row != null) return row.id;
    throw ApiException(
      message: 'No "${c.label}" category exists.',
      code: 'category_unavailable',
    );
  }

  // ---- transactions ------------------------------------------------------------

  @override
  Future<List<Transaction>> transactions() async {
    final (rows, accounts, cats, back, home) = await (
      _txRows(),
      _accountMap(),
      _categoryMap(),
      _splits.othersShares(),
      _homeFx(),
    ).wait;
    return [
      for (final t in rows)
        _toTx(
          t,
          accounts,
          cats,
          othersMinor: _othersIn(back[t.id], t, null),
          home: home,
        ),
    ];
  }

  @override
  Future<TxPage> transactionsPage({String? cursor, int limit = 50}) async {
    if (cursor == null) await _planSalary();
    final q = db.select(db.transactions)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.postedAt),
        (t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit + 1);
    if (cursor != null) {
      final i = cursor.indexOf('|');
      final at = DateTime.fromMillisecondsSinceEpoch(
        int.parse(cursor.substring(0, i)),
        isUtc: true,
      );
      final id = cursor.substring(i + 1);
      q.where(
        (t) =>
            t.postedAt.isSmallerThanValue(at) |
            (t.postedAt.equals(at) & t.id.isSmallerThanValue(id)),
      );
    }
    final (rows, accounts, cats, home) = await (
      q.get(),
      _accountMap(),
      _categoryMap(),
      _homeFx(),
    ).wait;
    final page = await _inAed(rows.take(limit).toList());
    final next = rows.length > limit
        ? '${page.last.postedAt.toUtc().millisecondsSinceEpoch}|${page.last.id}'
        : null;
    return TxPage([
      for (final t in page) _toTx(t, accounts, cats, home: home),
    ], nextCursor: next);
  }

  @override
  Future<Transaction> recategorise(
    String txId,
    SpendCategory category, {
    bool remember = false,
    bool byYou = true,
  }) async {
    final catId = await _categoryId(category);
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(txId))).getSingle();
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        categoryId: Value(catId),
        reviewed: const Value(true),
        tags: Value(_categoryByYouTags(row.tags, byYou: byYou)),
      ),
    );
    if (remember) {
      final key = merchantKey(row.merchantNormalized ?? row.merchantRaw);
      if (key != null) {
        final existing = await (db.select(
          db.merchantRules,
        )..where((r) => r.merchantKey.equals(key))).getSingleOrNull();
        final conditions = jsonEncode([
          {'field': 'merchant', 'op': 'equals', 'value': key},
        ]);
        if (existing != null) {
          await (db.update(
            db.merchantRules,
          )..where((r) => r.id.equals(existing.id))).write(
            MerchantRulesCompanion(
              categoryId: Value(catId),
              conditions: Value(conditions),
            ),
          );
        } else {
          await db
              .into(db.merchantRules)
              .insert(
                MerchantRulesCompanion.insert(
                  id: newId(),
                  merchantKey: Value(key),
                  name: Value(
                    '${row.merchantNormalized ?? row.merchantRaw} is ${category.label}',
                  ),
                  priority: const Value(1000),
                  conditions: Value(conditions),
                  categoryId: Value(catId),
                ),
              );
        }
      }
    }
    return _txById(txId);
  }

  // ---- scoped re-categorise ----------------------------------------------------------

  RecatRow _recatRow(TxRow t) => RecatRow(
    id: t.id,
    categoryId: t.categoryId,
    merchantRaw: t.merchantRaw,
    merchantNormalized: t.merchantNormalized,
    direction: Direction.tryParse(t.direction),
  );

  @override
  Future<RecatPreview?> previewRecategorise(
    String txId,
    SpendCategory to,
  ) async {
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(txId))).getSingleOrNull();
    if (row == null) return null;
    final key = recategoriseKey(
      normalized: row.merchantNormalized,
      raw: row.merchantRaw,
      direction: Direction.tryParse(row.direction),
    );
    if (key == null) return null;
    final plan = planRecategorise(
      key: key,
      targetCategoryId: await _categoryId(to),
      rows: [for (final t in await _txRows()) _recatRow(t)],
      excludeId: txId,
    );
    return RecatPreview(
      merchant:
          row.merchantNormalized ?? normalizeMerchant(row.merchantRaw) ?? key,
      pastCount: plan.pastCount,
    );
  }

  @override
  Future<RecatUndo> recategoriseScoped(
    String txId,
    SpendCategory to,
    RecategoriseScope scope,
  ) async {
    final catId = await _categoryId(to);
    return db.transaction(() async {
      final row = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(txId))).getSingle();
      await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
        TransactionsCompanion(
          categoryId: Value(catId),
          reviewed: const Value(true),
          tags: Value(_categoryByYouTags(row.tags, byYou: true)),
        ),
      );
      final wasByYou = row.tags.contains('"$editedCategoryTag"');
      final key = recategoriseKey(
        normalized: row.merchantNormalized,
        raw: row.merchantRaw,
        direction: Direction.tryParse(row.direction),
      );
      if (scope == RecategoriseScope.once || key == null) {
        return RecatUndo(
          txId: txId,
          txCategoryId: row.categoryId,
          txCategoryByYou: wasByYou,
        );
      }
      final label =
          row.merchantNormalized ?? normalizeMerchant(row.merchantRaw) ?? key;
      final conditions = jsonEncode([
        {'field': 'merchant', 'op': 'equals', 'value': key},
      ]);
      final existing = await (db.select(
        db.merchantRules,
      )..where((r) => r.merchantKey.equals(key))).getSingleOrNull();
      String ruleId;
      Map<String, Object?>? replaced;
      if (existing != null) {
        ruleId = existing.id;
        replaced = {
          'category_id': existing.categoryId,
          'conditions': existing.conditions,
          'name': existing.name,
          'is_active': existing.isActive,
        };
        await (db.update(
          db.merchantRules,
        )..where((r) => r.id.equals(existing.id))).write(
          MerchantRulesCompanion(
            categoryId: Value(catId),
            conditions: Value(conditions),
            isActive: const Value(true),
          ),
        );
      } else {
        ruleId = newId();
        await db
            .into(db.merchantRules)
            .insert(
              MerchantRulesCompanion.insert(
                id: ruleId,
                merchantKey: Value(key),
                name: Value('$label is ${to.label}'),
                priority: const Value(1000),
                conditions: Value(conditions),
                categoryId: Value(catId),
              ),
            );
      }
      final before = <String, (String?, String?)>{};
      if (scope == RecategoriseScope.all) {
        final rows = await _txRows();
        final plan = planRecategorise(
          key: key,
          targetCategoryId: catId,
          rows: [for (final t in rows) _recatRow(t)],
          excludeId: txId,
        );
        final byId = {for (final t in rows) t.id: t};
        for (final id in plan.pastIds) {
          before[id] = (byId[id]!.categoryId, byId[id]!.appliedRuleId);
          await (db.update(
            db.transactions,
          )..where((t) => t.id.equals(id))).write(
            TransactionsCompanion(
              categoryId: Value(catId),
              appliedRuleId: Value(ruleId),
            ),
          );
        }
      }
      return RecatUndo(
        txId: txId,
        txCategoryId: row.categoryId,
        txCategoryByYou: wasByYou,
        createdRuleId: replaced == null ? ruleId : null,
        replacedRule: replaced == null ? null : {'id': ruleId, ...replaced},
        pastBefore: before,
      );
    });
  }

  @override
  Future<void> undoRecategorise(RecatUndo undo) => db.transaction(() async {
    for (final e in undo.pastBefore.entries) {
      await (db.update(
        db.transactions,
      )..where((t) => t.id.equals(e.key))).write(
        TransactionsCompanion(
          categoryId: Value(e.value.$1),
          appliedRuleId: Value(e.value.$2),
        ),
      );
    }
    final tx = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(undo.txId))).getSingleOrNull();
    await (db.update(
      db.transactions,
    )..where((t) => t.id.equals(undo.txId))).write(
      TransactionsCompanion(
        categoryId: Value(undo.txCategoryId),
        tags: tx == null
            ? const Value.absent()
            : Value(_categoryByYouTags(tx.tags, byYou: undo.txCategoryByYou)),
      ),
    );
    final created = undo.createdRuleId;
    if (created != null) {
      await (db.update(db.transactions)
            ..where((t) => t.appliedRuleId.equals(created)))
          .write(const TransactionsCompanion(appliedRuleId: Value(null)));
      await (db.delete(
        db.merchantRules,
      )..where((r) => r.id.equals(created))).go();
    }
    final old = undo.replacedRule;
    if (old != null) {
      await (db.update(
        db.merchantRules,
      )..where((r) => r.id.equals(old['id']! as String))).write(
        MerchantRulesCompanion(
          categoryId: Value(old['category_id'] as String?),
          conditions: Value(old['conditions']! as String),
          name: Value(old['name'] as String?),
          isActive: Value(old['is_active'] as bool),
        ),
      );
    }
  });

  Future<AccountRow> _cashAccount() async {
    Future<AccountRow?> find() =>
        (db.select(db.accounts)
              ..where((a) => a.type.equals('cash') & a.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    final existing = await find();
    if (existing != null) return existing;
    // Several reads can arrive here at once (the first open after payday):
    // look again inside the transaction, so only one of them makes the pot.
    return db.transaction(() async {
      final made = await find();
      if (made != null) return made;
      final id = newId();
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: id,
              type: 'cash',
              name: 'Cash',
              // No anchor: every transaction on the pot counts.
              balanceAnchorMinor: const Value(0),
            ),
          );
      return (db.select(
        db.accounts,
      )..where((a) => a.id.equals(id))).getSingle();
    });
  }

  @override
  Future<Transaction> addManualTransaction({
    required String merchant,
    required double amount,
    required SpendCategory category,
    DateTime? date,
    String? note,
    String? accountId,
    String? currency,
  }) async {
    final acct = await _payAccount(accountId);
    final catId = await _categoryId(category);
    final name = merchant.trim();
    final minor = (amount.abs() * 100).round();
    // Kept in the currency it was paid in (#633); the home one when none was
    // picked or said (#580). Loading converts it for totals and for the card
    // engines (an `fx:` original beside the converted figure).
    final paidIn = (currency == null || currency.trim().isEmpty)
        ? pipeline.homeCurrency
        : currency.trim().toUpperCase();
    final direction = category.isIncome ? 'credit' : 'debit';
    final on = (date ?? _clock()).toUtc();
    final trimmedNote = note == null || note.trim().isEmpty
        ? null
        : note.trim();
    final captured = await _capturedSameDay(
      amountMinor: minor,
      currency: paidIn,
      direction: direction,
      on: on,
      merchant: name,
      accountId: accountId == null || accountId == cashAccountKey
          ? null
          : acct.id,
    );
    if (captured != null) {
      final sources = {
        for (final s in jsonDecode(captured.sources) as List) '$s',
        TxnSource.manual.wire,
      }.toList();
      await (db.update(
        db.transactions,
      )..where((t) => t.id.equals(captured.id))).write(
        TransactionsCompanion(
          sources: Value(jsonEncode(sources)),
          categoryId: Value(catId),
          notes: captured.notes == null && trimmedNote != null
              ? Value(trimmedNote)
              : const Value.absent(),
          reviewed: const Value(true),
        ),
      );
      return _txById(captured.id);
    }
    final id = newId();
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: id,
            accountId: acct.id,
            amountMinor: minor,
            direction: direction,
            categoryId: Value(catId),
            merchantRaw: Value(name),
            merchantNormalized: Value(name),
            notes: Value(trimmedNote),
            currency: Value(paidIn),
            postedAt: on,
            source: 'manual',
            sources: const Value('["manual"]'),
            reviewed: const Value(true),
          ),
        );
    return _txById(id);
  }

  /// The one payment a bank text, email or wallet tap already brought in
  /// for what the person is now typing, saying or adding in chat: the same
  /// day, amount and direction, a matching shop, on the card they picked
  /// (any card when they picked none), and not typed in before. Null when
  /// none or more than one fits, so two real same-price payments stay two
  /// (Muse #276).
  Future<TxRow?> _capturedSameDay({
    required int amountMinor,
    required String currency,
    required String direction,
    required DateTime on,
    required String merchant,
    String? accountId,
  }) async {
    if (merchant.isEmpty) return null;
    final day = toDubaiDate(on);
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.amountMinor.equals(amountMinor) &
                  t.direction.equals(direction) &
                  // The typed payment's own currency (#580, #633).
                  t.currency.equals(currency) &
                  t.postedAt.isBetweenValues(
                    on.subtract(const Duration(days: 2)),
                    on.add(const Duration(days: 2)),
                  ) &
                  t.source.isNotIn([TxnSource.manual.wire, 'import']),
            ))
            .get();
    final hits = [
      for (final t in rows)
        if (toDubaiDate(t.postedAt) == day &&
            (accountId == null || t.accountId == accountId) &&
            !(jsonDecode(t.sources) as List).any(
              (s) => s == TxnSource.manual.wire || s == 'import',
            ) &&
            (merchantScore(t.merchantNormalized ?? t.merchantRaw, merchant) ??
                    0) >=
                minMerchantScore)
          t,
    ];
    return hits.length == 1 ? hits.single : null;
  }

  @override
  Future<MarkPaidResult> markCardPaid({
    required String accountId,
    required double amount,
    DateTime? date,
  }) async {
    final card =
        await (db.select(db.accounts)
              ..where((a) => a.id.equals(accountId) & a.deletedAt.isNull()))
            .getSingleOrNull();
    if (card == null || card.type != 'credit_card') {
      throw ApiException(
        message: 'That card is no longer in Pulse.',
        code: 'card_unavailable',
      );
    }
    final minor = (amount.abs() * 100).round();
    if (minor == 0) {
      throw ApiException(
        message: 'Enter how much you paid.',
        code: 'amount_required',
      );
    }
    final on = (date ?? _clock()).toUtc();
    // Already there: the bank's text or email, a statement, or an earlier
    // tap. Any credit of that amount on this card counts, tagged as a bill
    // or not yet.
    final existing =
        await (db.select(db.transactions)
              ..where(
                (t) =>
                    t.accountId.equals(card.id) &
                    t.deletedAt.isNull() &
                    t.direction.equals('credit') &
                    t.amountMinor.equals(minor) &
                    t.postedAt.isBetweenValues(
                      on.subtract(handPaidWindow),
                      on.add(handPaidWindow),
                    ),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.postedAt)]))
            .get();
    if (existing.isNotEmpty) {
      final closest = existing.reduce(
        (a, b) =>
            a.postedAt.difference(on).abs() <= b.postedAt.difference(on).abs()
            ? a
            : b,
      );
      return (transaction: await _txById(closest.id), alreadyLogged: true);
    }
    final cat = await (db.select(
      db.categories,
    )..where((c) => c.slug.equals('cc_payment'))).getSingleOrNull();
    final id = newId();
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: id,
            accountId: card.id,
            amountMinor: minor,
            currency: Value(card.currency),
            direction: 'credit',
            categoryId: Value(cat?.id),
            merchantRaw: const Value('Card payment'),
            merchantNormalized: const Value('Card payment'),
            postedAt: on,
            source: 'manual',
            sources: const Value('["manual"]'),
            // The bank's debit for this pays into it as the other leg.
            tags: Value(
              jsonEncode([ownTransferTag, cardBillTag, origCategoryTagPrefix]),
            ),
            excludeFromBudget: const Value(true),
            reviewed: const Value(true),
          ),
        );
    return (transaction: await _txById(id), alreadyLogged: false);
  }

  /// The card or account a payment was made with; cash when none is given
  /// or the one given is gone.
  Future<AccountRow> _payAccount(String? accountId) async {
    if (accountId == null || accountId == cashAccountKey) return _cashAccount();
    return await (db.select(db.accounts)
              ..where((a) => a.id.equals(accountId) & a.deletedAt.isNull()))
            .getSingleOrNull() ??
        await _cashAccount();
  }

  @override
  Future<int> setPaymentsCard(List<String> txIds, String accountId) async {
    final target = await _payAccount(accountId);
    return movePaymentsToAccount(
      db,
      pipeline,
      txIds: txIds,
      accountId: target.id,
      clock: _clock,
    );
  }

  @override
  Future<int> setStatementCard(String statementId, String accountId) async {
    final target = await _payAccount(accountId);
    return setStatementAccount(
      db,
      pipeline,
      statementId: statementId,
      accountId: target.id,
      clock: _clock,
    );
  }

  @override
  Future<int> removeStatementPayments(String statementId) => assign
      .removeStatementPayments(db, statementId: statementId, clock: _clock);

  @override
  Future<void> setTransactionNote(String txId, String? note) async {
    final n = note?.trim();
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(notes: Value(n == null || n.isEmpty ? null : n)),
    );
  }

  @override
  Future<void> deleteTransaction(String txId) async {
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(deletedAt: Value(_clock().toUtc())),
    );
  }

  @override
  Future<void> deleteSplitExpense(String groupId, String expenseId) async {
    await _splits.deleteExpense(groupId, expenseId);
    // My share of what a friend paid goes with it.
    await (db.delete(
      db.transactions,
    )..where((t) => t.id.equals(splitShareTxId(expenseId)))).go();
  }

  @override
  Future<SplitExpense> updateSplitExpense(
    String groupId,
    SplitExpense expense,
  ) async {
    if (!await _splits.updateExpense(groupId, expense)) {
      throw ArgumentError('That split is no longer there.');
    }
    final shareId = splitShareTxId(expense.id);
    final share = expense.paidBy == 'me' ? 0.0 : shareOf(expense, 'me');
    if (share <= 0) {
      // I paid it now, or I am no longer in it: no share of mine to log.
      await (db.delete(
        db.transactions,
      )..where((t) => t.id.equals(shareId))).go();
    } else {
      // Written again from the fixed split (amount, title, who paid). A
      // share I had deleted stays deleted.
      await (db.delete(
        db.transactions,
      )..where((t) => t.id.equals(shareId) & t.deletedAt.isNull())).go();
      await _recordOwedShares([await _splits.group(groupId)]);
    }
    return expense;
  }

  /// Tag on a payment that settled a split; it is kept out of budgets.
  static const splitPaybackTag = 'split_payback';

  @override
  Future<void> markSplitPayback(String txId, {bool on = true}) async {
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(txId))).getSingleOrNull();
    if (row == null) return;
    final tags = [for (final t in jsonDecode(row.tags) as List) t as String];
    final had = tags.contains(splitPaybackTag);
    if (on == had) return;
    if (on) {
      tags.add(splitPaybackTag);
    } else {
      tags.remove(splitPaybackTag);
    }
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        tags: Value(jsonEncode(tags)),
        // Only undo the exclusion this step made.
        excludeFromBudget: on || row.excludeFromBudget
            ? Value(on)
            : const Value.absent(),
      ),
    );
  }

  @override
  Future<void> restoreTransaction(String txId) async {
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      const TransactionsCompanion(deletedAt: Value(null)),
    );
  }

  // ---- edits by hand --------------------------------------------------------

  @override
  Future<TxEditUndo> editTransaction(
    String txId, {
    String? merchant,
    double? amount,
    DateTime? date,
    // The currency [amount] is in, when the person picked one; else the
    // home currency every screen shows (#580).
    String? currency,
  }) async {
    final row =
        await (db.select(db.transactions)
              ..where((t) => t.id.equals(txId) & t.deletedAt.isNull()))
            .getSingleOrNull();
    if (row == null) {
      throw ApiException(
        message: 'That payment is no longer here.',
        code: 'not_found',
      );
    }
    final name = merchant?.trim();
    if (name != null && name.isEmpty) {
      throw ApiException(
        message: 'Give the payment a name.',
        code: 'merchant_required',
      );
    }
    final minor = amount == null ? null : (amount.abs() * 100).round();
    if (minor == 0) {
      throw ApiException(
        message: 'Enter an amount above zero.',
        code: 'amount_required',
      );
    }
    final current = (row.merchantNormalized ?? row.merchantRaw ?? '').trim();
    final nameChanged = name != null && name != current;
    // A payment already in that currency keeps it; one in another currency
    // (shown converted) now counts at what the person says it cost.
    final typedIn = (currency ?? pipeline.homeCurrency).toUpperCase();
    final amountChanged =
        minor != null && (minor != row.amountMinor || row.currency != typedIn);
    final on = date?.toUtc();
    final dateChanged = on != null && on != row.postedAt.toUtc();
    final undo = TxEditUndo(txId, row);
    if (!nameChanged && !amountChanged && !dateChanged) return undo;
    final tags = tagsAfterEdit(
      [for (final t in jsonDecode(row.tags) as List) '$t'],
      merchant: nameChanged,
      amount: amountChanged,
      date: dateChanged,
      amountMinor: row.amountMinor,
      currency: row.currency,
      postedAt: row.postedAt,
    );
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        // The bank's own text stays in merchantRaw ("Original text").
        merchantNormalized: nameChanged ? Value(name) : const Value.absent(),
        amountMinor: amountChanged ? Value(minor) : const Value.absent(),
        currency: amountChanged ? Value(typedIn) : const Value.absent(),
        postedAt: dateChanged ? Value(on) : const Value.absent(),
        tags: Value(jsonEncode(tags)),
        reviewed: const Value(true),
      ),
    );
    return undo;
  }

  @override
  Future<void> undoTransactionEdit(TxEditUndo undo) async {
    final before = undo.before;
    if (before is! TxRow || before.id != undo.txId) return;
    await (db.update(
      db.transactions,
    )..where((t) => t.id.equals(undo.txId))).write(
      TransactionsCompanion(
        merchantNormalized: Value(before.merchantNormalized),
        amountMinor: Value(before.amountMinor),
        currency: Value(before.currency),
        postedAt: Value(before.postedAt),
        tags: Value(before.tags),
        reviewed: Value(before.reviewed),
      ),
    );
  }

  // ---- manual salary ------------------------------------------------------

  static const _salaryKey = 'salary.manual';

  @override
  Future<ManualSalary?> manualSalary() async {
    final raw = await db.setting(_salaryKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return ManualSalary.fromJson(jsonDecode(raw) as Map);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> setManualSalary(ManualSalary? salary) async {
    await db.putSetting(
      _salaryKey,
      salary == null ? '' : jsonEncode(salary.toJson()),
    );
    await _planSalary();
  }

  // ---- pay cycle ------------------------------------------------------------

  static const _payCycleKey = 'paycycle.day';

  @override
  Future<PayCycleInfo> payCycle() async {
    final chosen = int.tryParse(await db.setting(_payCycleKey) ?? '');
    final today = _today;
    // Salary credits only: the planned one Pulse adds for a typed salary is
    // not evidence of when pay really lands.
    final credits =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.categoryId.equals('salary') &
                  t.direction.equals('credit') &
                  t.postedAt.isBiggerOrEqualValue(
                    DateTime.utc(today.year, today.month - 5, 1),
                  ),
            ))
            .get();
    return resolvePayCycle(
      chosen: chosen,
      detected: detectPayday([
        for (final t in credits)
          if (!t.id.startsWith('salary-plan-')) toDubaiDate(t.postedAt),
      ], today),
      salaryDay: (await manualSalary())?.day,
    );
  }

  @override
  Future<void> setPayCycleDay(int? day) => db.putSetting(
    _payCycleKey,
    day == null || day < 1 || day > 31 ? '' : '$day',
  );

  /// Keeps this month's salary credit in step with the salary you entered:
  /// a planned credit appears on payday, and gives way to the real one the
  /// moment a salary credit is detected (which also updates the amount).
  Future<void> _planSalary() async {
    final s = await manualSalary();
    final today = _today;
    final monthStart = DateTime.utc(
      today.year,
      today.month,
      1,
    ).subtract(const Duration(hours: 4));
    final planId =
        'salary-plan-${today.year}-${today.month.toString().padLeft(2, '0')}';
    final plan = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(planId))).getSingleOrNull();
    if (s == null) {
      if (plan != null && plan.deletedAt == null)
        await deleteTransaction(planId);
      return;
    }
    final real =
        await (db.select(db.transactions)
              ..where(
                (t) =>
                    t.categoryId.equals('salary') &
                    t.direction.equals('credit') &
                    t.deletedAt.isNull() &
                    t.postedAt.isBiggerOrEqualValue(monthStart) &
                    t.id.equals(planId).not(),
              )
              ..limit(1))
            .getSingleOrNull();
    // The salary you typed is in your home currency (#579).
    final home = await _home();
    if (real != null) {
      if (plan != null && plan.deletedAt == null)
        await deleteTransaction(planId);
      if (real.amountMinor != s.amountMinor &&
          real.amountMinor >= 50000 &&
          real.currency == home) {
        // The real credit is one payday's pay: frequency and employer stay.
        await db.putSetting(
          _salaryKey,
          jsonEncode(s.copyWith(amountMinor: real.amountMinor).toJson()),
        );
      }
      return;
    }
    if (plan != null) return;
    final day = math.min(
      s.day,
      DateUtils.getDaysInMonth(today.year, today.month),
    );
    if (today.day < day) return;
    final acct = await _cashAccount();
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: planId,
            accountId: acct.id,
            // Pay that is not monthly is projected as its monthly figure
            // (the budget month is unchanged).
            amountMinor: s.monthlyMinor,
            currency: home == 'AED' ? const Value.absent() : Value(home),
            direction: 'credit',
            categoryId: Value(await _categoryId(SpendCategory.salary)),
            merchantRaw: Value(s.employer ?? 'Salary'),
            merchantNormalized: Value(s.employer ?? 'Salary'),
            notes: const Value(
              'Added from the salary you entered. Replaced when the real credit arrives.',
            ),
            postedAt: DateTime.utc(today.year, today.month, day, 4),
            source: 'manual',
            sources: const Value('["salary_plan"]'),
            reviewed: const Value(true),
          ),
          // Every ledger read runs this, and on the first open after payday
          // several run at once: whoever is second finds the row there (#723).
          mode: InsertMode.insertOrIgnore,
        );
  }

  @override
  Future<List<ImportCheck>> checkImport(List<ImportedTransaction> txs) async =>
      (await _planImport(txs)).checks;

  /// One decision per row, shared by the preview and the write so the two
  /// never disagree.
  Future<({List<ImportCheck> checks, List<String> catIds})> _planImport(
    List<ImportedTransaction> txs,
  ) async {
    String key(CalDate d, int minor, String cur, String name, String cat) =>
        '${d.year}-${d.month}-${d.day}|$minor|$cur|${name.toLowerCase()}|$cat';
    // How many of each payment an earlier import already brought in. Two
    // parkings of AED 4 on one day are two payments: the sheet's Nth copy is
    // skipped only when an earlier import already holds N, so importing the
    // same sheet twice adds nothing and real repeats are all kept.
    final existing = <String, int>{};
    for (final r in await (db.select(
      db.transactions,
    )..where((t) => t.sources.equals('["import"]'))).get()) {
      final k = key(
        toDubaiDate(r.postedAt),
        r.amountMinor,
        r.currency,
        r.merchantRaw ?? '',
        r.categoryId ?? '',
      );
      existing[k] = (existing[k] ?? 0) + 1;
    }
    final seen = <String, int>{};
    // Payments Pulse already has from banks (texts, emails, taps, statements)
    // or that were typed in: a sheet row for the same payment is not added
    // again. Each existing payment answers for one sheet row.
    final days = [
      for (final t in txs) CalDate(t.date.year, t.date.month, t.date.day),
    ]..sort();
    final already = days.isEmpty
        ? <TxRow>[]
        : await (db.select(db.transactions)..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.sources.equals('["import"]').not() &
                    r.postedAt.isBetweenValues(
                      atDate(days.first.addDays(-3)),
                      atDate(days.last.addDays(3)),
                    ),
              ))
              .get();
    already.removeWhere((r) => r.sources.contains('salary_plan'));
    final claimed = <String>{};
    TxRow? alreadyHave(ImportedTransaction t) {
      final day = CalDate(t.date.year, t.date.month, t.date.day);
      final dir = t.isIncome ? 'credit' : 'debit';
      if (t.monthlyTotal) {
        // A month total next to that month's real payments would count the
        // month twice: Pulse's own payments win.
        return already.where((r) {
          final d = toDubaiDate(r.postedAt);
          return r.direction == dir &&
              d.year == day.year &&
              d.month == day.month;
        }).firstOrNull;
      }
      // Same amount, currency and direction within two days. Among those,
      // the one whose name matches best answers for the row.
      TxRow? best;
      var bestScore = -1;
      for (final r in already) {
        if (claimed.contains(r.id) ||
            r.amountMinor != t.amountMinor ||
            r.currency != t.currency ||
            r.direction != dir ||
            toDubaiDate(r.postedAt).daysSince(day).abs() > 2) {
          continue;
        }
        final score =
            merchantScore(r.merchantNormalized ?? r.merchantRaw, t.merchant) ??
            0;
        if (score > bestScore) {
          best = r;
          bestScore = score;
        }
      }
      if (best != null) claimed.add(best.id);
      return best;
    }

    final checks = <ImportCheck>[];
    final catIds = <String>[];
    for (final t in txs) {
      // A category the preview has not created yet keys by its own id.
      final cat =
          (await (db.select(
            db.categories,
          )..where((c) => c.id.equals(t.category.id))).getSingleOrNull())?.id ??
          t.category.id;
      catIds.add(cat);
      if (t.amountMinor <= 0) {
        checks.add(const ImportCheck(ImportVerdict.alreadyImported));
        continue;
      }
      final have = alreadyHave(t);
      if (have != null) {
        checks.add(
          ImportCheck(
            ImportVerdict.alreadyInPulse,
            matchMerchant: have.merchantNormalized ?? have.merchantRaw,
            matchDate: have.postedAt,
            matchSource: have.source,
          ),
        );
        continue;
      }
      final k = key(
        CalDate(t.date.year, t.date.month, t.date.day),
        t.amountMinor,
        t.currency,
        _importName(t),
        cat,
      );
      final nth = seen[k] = (seen[k] ?? 0) + 1;
      checks.add(
        ImportCheck(
          nth <= (existing[k] ?? 0)
              ? ImportVerdict.alreadyImported
              : ImportVerdict.add,
        ),
      );
    }
    return (checks: checks, catIds: catIds);
  }

  static String _importName(ImportedTransaction t) =>
      t.merchant.trim().isEmpty ? t.category.label : t.merchant.trim();

  @override
  Future<int> importTransactions(
    List<ImportedTransaction> txs, {
    Set<int> skip = const {},
    Set<int> force = const {},
  }) async {
    if (txs.isEmpty) return 0;
    final acct = await _cashAccount();
    final plan = await _planImport(txs);
    var added = 0;
    await db.transaction(() async {
      for (var i = 0; i < txs.length; i++) {
        final t = txs[i];
        if (t.amountMinor <= 0 || skip.contains(i)) continue;
        if (plan.checks[i].verdict != ImportVerdict.add && !force.contains(i)) {
          continue;
        }
        final catId = await _categoryId(t.category);
        final name = _importName(t);
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                id: newId(),
                accountId: acct.id,
                amountMinor: t.amountMinor,
                direction: t.isIncome ? 'credit' : 'debit',
                currency: Value(t.currency),
                categoryId: Value(catId),
                merchantRaw: Value(name),
                merchantNormalized: Value(name),
                notes: t.note.isEmpty ? const Value.absent() : Value(t.note),
                // Noon in Dubai on the sheet's day, whatever zone the phone is in.
                postedAt: atDate(
                  CalDate(t.date.year, t.date.month, t.date.day),
                ),
                source: 'manual',
                sources: const Value('["import"]'),
                reviewed: const Value(true),
              ),
            );
        added++;
      }
    });
    return added;
  }

  // ---- categories & budgets ------------------------------------------------------

  @override
  Future<List<SpendCategory>> categories() async {
    final rows = await (db.select(
      db.categories,
    )..where((c) => c.isHidden.equals(false) & c.isCustom.equals(true))).get();
    final hiddenDefaults = {
      for (final r
          in await (db.select(db.categories)..where(
                (c) => c.isHidden.equals(true) & c.isCustom.equals(false),
              ))
              .get())
        r.id,
    };
    return [
      for (final d in SpendCategory.defaults)
        if (!hiddenDefaults.contains(d.id)) d,
      for (final r in rows)
        SpendCategory.custom(
          r.id,
          r.name,
          kind: _kind(r.kind),
          iconKey: r.iconKey,
        ),
    ];
  }

  @override
  Future<SpendCategory> createCategory({
    required String name,
    CategoryKind kind = CategoryKind.expense,
    String? iconKey,
  }) async {
    final id = newId('c_');
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: id,
            name: name.trim(),
            kind: Value(kind.name),
            isCustom: const Value(true),
            sortOrder: const Value(1000),
            iconKey: Value(iconKey),
          ),
        );
    return SpendCategory.custom(id, name.trim(), kind: kind, iconKey: iconKey);
  }

  @override
  Future<SpendCategory> setCategoryIcon(
    SpendCategory category,
    String iconKey,
  ) async {
    if (!category.custom) return category;
    await (db.update(db.categories)
          ..where((c) => c.id.equals(category.id) & c.isCustom.equals(true)))
        .write(CategoriesCompanion(iconKey: Value(iconKey)));
    return SpendCategory.custom(
      category.id,
      category.label,
      kind: category.kind,
      iconKey: iconKey,
    );
  }

  /// Limit per category in force for [month] (`yyyy-MM-01`): the latest
  /// budget row at or before it. 0 means "no budget".
  Map<String, int> _effectiveBudgets(List<BudgetRow> all, String month) {
    final best = <String, BudgetRow>{};
    for (final b in all) {
      if (b.month.compareTo(month) > 0) continue;
      final cur = best[b.categoryId];
      if (cur == null || b.month.compareTo(cur.month) > 0)
        best[b.categoryId] = b;
    }
    return {
      for (final e in best.entries)
        if (e.value.limitMinor > 0) e.key: e.value.limitMinor,
    };
  }

  /// [home] is the home currency code; a row not in it (no rate) is left
  /// out, as a foreign row always was.
  bool _countsAsSpend(
    TxRow t,
    Map<String, CategoryRow> cats, [
    String home = 'AED',
  ]) {
    if (t.direction != 'debit' || t.excludeFromBudget || t.currency != home)
      return false;
    final kind = cats[t.categoryId]?.kind ?? 'expense';
    return kind == 'expense';
  }

  @override
  Future<BudgetOverview> budgetOverview() async {
    final today = _today;
    // Budgets run payday to payday; with no payday known this is the
    // calendar month.
    final payday = (await payCycle()).payday;
    final cycle = payCycleOn(today, payday);
    // Same alignment the Budget tab does, so both read one budget.
    await carryLimitsBack(
      LocalBudgetPlanStore(db),
      calendarKey: _monthKey(today.year, today.month),
      cycleKey: cycle.key,
    );
    final since = DateTime.utc(
      today.year,
      today.month - 6,
      1,
    ).subtract(const Duration(days: 1));
    // Every row in the home currency (#579); for AED nothing changes.
    final home = await _homeFx();
    final homeCode = home?.code ?? 'AED';
    final (rows, accounts, cats, budgets) = await (
      _txRows(since: since).then((r) => _netOfSplits(_toHome(r, home), home)),
      _accountMap(),
      _categoryMap(),
      db.select(db.budgets).get(),
    ).wait;
    final thisMonth = [
      for (final t in rows)
        if (cycle.contains(toDubaiDate(t.postedAt))) t,
    ];
    final spend = [
      for (final t in thisMonth)
        if (_countsAsSpend(t, cats, homeCode)) t,
    ];
    final spentByCat = <String, int>{};
    for (final t in spend) {
      final k = t.categoryId ?? 'other';
      spentByCat[k] = (spentByCat[k] ?? 0) + t.amountMinor;
    }
    final limits = _effectiveBudgets(budgets, cycle.key);
    // Every category with a limit, plus every category that was spent in but
    // has none: spending must show up in the donut and lists even before the
    // person has set a budget (it used to read "No spending yet" next to a
    // non-zero Spent total).
    final lineKeys = {...limits.keys, ...spentByCat.keys};
    final lines = [
      for (final k in lineKeys)
        BudgetLine(
          category: _spendCategory(cats[k]),
          planned: _aed(limits[k] ?? 0),
          // A refund of last cycle's purchase must not show negative spend.
          spent: _aed((spentByCat[k] ?? 0).clamp(0, 1 << 40)),
        ),
    ]..sort((a, b) => b.spent.compareTo(a.spent));
    final planned = limits.values.fold<int>(0, (a, b) => a + b);
    final spent = spend
        .fold<int>(0, (a, t) => a + t.amountMinor)
        .clamp(0, 1 << 40);

    final trend = <MonthlyTotal>[];
    var back = cycle;
    for (var i = 0; i < 6; i++) {
      final key = back.key;
      var s = 0;
      for (final t in rows) {
        if (_countsAsSpend(t, cats, homeCode) &&
            cycleKeyFor(toDubaiDate(t.postedAt), payday) == key) {
          s += t.amountMinor;
        }
      }
      final p = _effectiveBudgets(
        budgets,
        key,
      ).values.fold<int>(0, (a, b) => a + b);
      trend.insert(
        0,
        MonthlyTotal(_months[back.start.month - 1], _aed(s), _aed(p)),
      );
      back = payCycleOn(back.start.addDays(-1), payday);
    }

    final byMerchant = <String, (SpendCategory, int, int)>{};
    final byCard = <String, double>{}, byAccount = <String, double>{};
    final sourceLabels = <String, String>{};
    for (final t in spend) {
      final tx = _toTx(t, accounts, cats, home: home);
      final cur = byMerchant[tx.merchant];
      byMerchant[tx.merchant] = (
        cur?.$1 ?? tx.category,
        (cur?.$2 ?? 0) + t.amountMinor,
        (cur?.$3 ?? 0) + 1,
      );
      final target = accounts[t.accountId]?.type == 'credit_card'
          ? byCard
          : byAccount;
      // By account id; the screen names it with the one resolver (#512).
      target[t.accountId] = (target[t.accountId] ?? 0) + tx.amount;
      sourceLabels[t.accountId] = tx.accountLabel;
    }
    final merchants = [
      for (final e in byMerchant.entries)
        MerchantTotal(e.key, e.value.$1, _aed(e.value.$2), e.value.$3),
    ]..sort((a, b) => b.total.compareTo(a.total));

    final todaySpend = [
      for (final t in spend)
        if (toDubaiDate(t.postedAt) == today) t,
    ];

    return BudgetOverview(
      planned: _aed(planned),
      spent: _aed(spent),
      daysLeft: cycle.daysLeft(today),
      daysInMonth: cycle.lengthDays,
      lines: lines,
      trend: trend,
      topMerchants: merchants.take(5).toList(),
      byCard: byCard,
      byAccount: byAccount,
      sourceLabels: sourceLabels,
      autoCaptured: spend.where((t) => txSourceFor(t.source).automatic).length,
      manual: spend.where((t) => !txSourceFor(t.source).automatic).length,
      spentToday: _aed(
        todaySpend.fold<int>(0, (a, t) => a + t.amountMinor).clamp(0, 1 << 40),
      ),
      paymentsToday: todaySpend.where((t) => t.amountMinor > 0).length,
    );
  }

  @override
  Future<void> setBudget(SpendCategory category, double monthly) async {
    final catId = await _categoryId(category);
    // Budgets are filed under the budget month (the pay cycle's start month),
    // which is what every screen reads. The calendar month here left a limit
    // set on 2 Dec with payday 25 invisible: the cycle in force is November's.
    final month = payCycleOn(_today, (await payCycle()).payday).key;
    final minor = monthly <= 0 ? 0 : (monthly * 100).round();
    final existing =
        await (db.select(
              db.budgets,
            )..where((b) => b.categoryId.equals(catId) & b.month.equals(month)))
            .getSingleOrNull();
    if (existing != null) {
      await (db.update(db.budgets)..where((b) => b.id.equals(existing.id)))
          .write(BudgetsCompanion(limitMinor: Value(minor)));
    } else {
      if (minor == 0) {
        // Nothing in force to clear, unless an earlier month's budget carries over.
        final carried = _effectiveBudgets(
          await db.select(db.budgets).get(),
          month,
        )[catId];
        if (carried == null) return;
      }
      await db
          .into(db.budgets)
          .insert(
            BudgetsCompanion.insert(
              id: newId(),
              categoryId: catId,
              month: month,
              limitMinor: minor,
            ),
          );
    }
  }

  @override
  Future<SpendCategory> renameCategory(
    SpendCategory category,
    String name,
  ) async {
    final label = name.trim();
    if (label.isEmpty) {
      throw const ApiException(
        message: 'Give the category a name.',
        code: 'invalid_name',
      );
    }
    if (!category.custom) return category;
    await (db.update(db.categories)
          ..where((c) => c.id.equals(category.id) & c.isCustom.equals(true)))
        .write(CategoriesCompanion(name: Value(label)));
    return SpendCategory.custom(
      category.id,
      label,
      kind: category.kind,
      iconKey: category.iconKey,
    );
  }

  /// "Other" is where anything unplaced lands, so it always stays pickable.
  static const _neverHidden = {'other'};

  @override
  Future<void> setCategoryHidden(String categoryId, bool hidden) async {
    if (hidden && _neverHidden.contains(categoryId)) {
      throw const ApiException(
        message: 'Other catches anything unplaced, so it stays.',
        code: 'category_required',
      );
    }
    await (db.update(db.categories)..where((c) => c.id.equals(categoryId)))
        .write(CategoriesCompanion(isHidden: Value(hidden)));
  }

  @override
  Future<List<SpendCategory>> hiddenCategories() async {
    final rows =
        await (db.select(db.categories)
              ..where((c) => c.isHidden.equals(true))
              ..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
            .get();
    return [for (final r in rows) _spendCategory(r)];
  }

  // ---- automations -----------------------------------------------------------------

  Future<Map<String, AccountDto>> _accountDtos() async => {
    for (final a in (await db.select(db.accounts).get()).where(
      (a) => a.deletedAt == null,
    ))
      a.id: AccountDto(
        id: a.id,
        type: a.type,
        name: a.name,
        institution: a.institution,
        last4: a.last4,
      ),
  };

  Future<Map<String, CategoryDto>> _categoryDtos() async => {
    for (final c in await db.select(db.categories).get())
      c.id: CategoryDto(
        id: c.id,
        name: c.name,
        kind: c.kind,
        slug: c.slug,
        userId: c.isCustom ? 'me' : null,
        isHidden: c.isHidden,
      ),
  };

  AutomationRule? _ruleFromRow(
    RuleRow r,
    Map<String, CategoryDto> cats,
    Map<String, AccountDto> accounts,
  ) => ruleFromJson(
    {
      'id': r.id,
      'conditions': jsonDecode(r.conditions),
      'category_id': r.categoryId,
      'rename_merchant': r.renameMerchant,
      'exclude_from_budget': r.excludeFromBudget,
      'mark_transfer': r.markTransfer,
      'is_active': r.isActive,
    },
    categories: cats,
    accounts: accounts,
  );

  @override
  Future<List<AutomationRule>> rules() async {
    final (rows, cats, accounts) = await (
      (db.select(db.merchantRules)..orderBy([
            (r) => OrderingTerm.asc(r.priority),
            (r) => OrderingTerm.asc(r.createdAt),
          ]))
          .get(),
      _categoryDtos(),
      _accountDtos(),
    ).wait;
    return [for (final r in rows) ?_ruleFromRow(r, cats, accounts)];
  }

  Future<Map<String, Object?>> _ruleBody(AutomationRule rule) async {
    final accounts = await _accountDtos();
    return ruleToJson(
      rule,
      categoryId: rule.category == null
          ? null
          : await _categoryId(rule.category!),
      accounts: accounts.values,
    );
  }

  eng.TxnFacts _facts(TxRow t) => eng.TxnFacts(
    merchantRaw: t.merchantRaw,
    merchantNormalized: t.merchantNormalized,
    notes: t.notes,
    amountMinor: t.amountMinor,
    direction: Direction.tryParse(t.direction),
    accountId: t.accountId,
    source: TxnSource.tryParse(t.source),
  );

  @override
  Future<RulePreviewSummary?> previewRule(AutomationRule rule) async {
    final body = await _ruleBody(rule);
    final compiled = eng.compileRule(
      [
        for (final c in body['conditions']! as List)
          Map<String, Object?>.from(c as Map),
      ],
      categoryId: body['category_id'] as String?,
      renameMerchant: body['rename_merchant'] as String?,
      excludeFromBudget: body['exclude_from_budget'] == true,
    );
    final rows = await _txRows();
    final p = eng.previewRule(compiled, [
      for (final t in rows)
        (id: t.id, facts: _facts(t), categoryId: t.categoryId),
    ]);
    return RulePreviewSummary(
      matched: p.matchedCount,
      wouldChange: p.wouldChangeIds.length,
    );
  }

  @override
  Future<AutomationRule> saveRule(AutomationRule rule) async {
    final body = await _ruleBody(rule);
    final id = newId();
    await db
        .into(db.merchantRules)
        .insert(
          MerchantRulesCompanion.insert(
            id: id,
            name: Value(body['name'] as String?),
            priority: const Value(100),
            isActive: Value(body['is_active'] != false),
            conditions: Value(jsonEncode(body['conditions'])),
            categoryId: Value(body['category_id'] as String?),
            renameMerchant: Value(body['rename_merchant'] as String?),
            excludeFromBudget: Value(body['exclude_from_budget'] == true),
          ),
        );
    final row = await (db.select(
      db.merchantRules,
    )..where((r) => r.id.equals(id))).getSingle();
    if (row.isActive) await _applyRuleToHistory(row);
    return _ruleFromRow(row, await _categoryDtos(), await _accountDtos()) ??
        rule.copyWith(id: id);
  }

  Future<void> _applyRuleToHistory(RuleRow row) async {
    final compiled = compileStoredRule(row);
    final rows = await _txRows();
    await db.transaction(() async {
      for (final t in rows) {
        if (!compiled.matches(_facts(t))) continue;
        await (db.update(
          db.transactions,
        )..where((x) => x.id.equals(t.id))).write(
          TransactionsCompanion(
            categoryId: row.categoryId == null
                ? const Value.absent()
                : Value(row.categoryId),
            merchantNormalized: row.renameMerchant == null
                ? const Value.absent()
                : Value(row.renameMerchant),
            excludeFromBudget: row.excludeFromBudget
                ? const Value(true)
                : const Value.absent(),
            appliedRuleId: Value(row.id),
          ),
        );
      }
    });
  }

  @override
  Future<void> deleteRule(String id) async {
    await (db.update(db.transactions)..where((t) => t.appliedRuleId.equals(id)))
        .write(const TransactionsCompanion(appliedRuleId: Value(null)));
    await (db.delete(db.merchantRules)..where((r) => r.id.equals(id))).go();
  }

  // ---- cards -------------------------------------------------------------------------

  /// Amount owed on a card account: the anchored balance plus what was
  /// spent (less what was paid) since.
  ///
  /// Never less than what is left of the card's current bill: a statement
  /// read after the card was added is older than the balance anchor, so its
  /// payments alone would leave the card at zero (#727).
  Future<int> _owed(AccountRow a, {DuePlan? bill}) async {
    final base = a.balanceAnchorMinor ?? 0;
    final after = await _netSince(a);
    return math.max(base - after, bill?.remainingTotalMinor ?? 0);
  }

  /// Each card's current bill: its due date and what is left to pay of it.
  Future<Map<String, DuePlan>> _cardBills() async => {
    for (final c in (await loadDueInputs(db)).cards)
      c.accountId: ?duePlanFor(c, _today),
  };

  /// Credits minus debits on [a] after its balance anchor (AED only).
  Future<int> _netSince(AccountRow a) async {
    final q = db.select(db.transactions)
      ..where((t) => t.accountId.equals(a.id) & t.deletedAt.isNull());
    if (a.balanceAnchorAt != null)
      q.where((t) => t.postedAt.isBiggerThanValue(a.balanceAnchorAt!));
    var net = 0;
    final ccy = a.currency;
    for (final t in await _inAccount(await q.get(), ccy)) {
      if (t.currency != ccy) continue;
      net += t.direction == 'credit' ? t.amountMinor : -t.amountMinor;
    }
    return net;
  }

  /// [rows] in the account currency [ccy] (#632): AED exactly as before
  /// ([_inAed]); for another currency each row as stored, converted when it
  /// was in a third one. A row with no rate stays in its own currency, which
  /// the callers leave out.
  Future<List<TxRow>> _inAccount(List<TxRow> rows, String ccy) async {
    if (ccy == 'AED') return _inAed(rows);
    if (rows.every((t) => t.currency == ccy)) return rows;
    return rowsInHome(rows, ccy, await fxBook());
  }

  static CardNetwork _network(String? n) => switch (n) {
    'mastercard' => CardNetwork.mastercard,
    'amex' => CardNetwork.amex,
    _ => CardNetwork.visa,
  };

  static double _pct(double rate, CardSpec s) => rate * s.pointValueAed * 100;

  static String _highlight(CardSpec s) {
    final best = [...s.rules]..sort((a, b) => b.rate.compareTo(a.rate));
    if (best.isEmpty)
      return 'Earns ${formatRate(_pct(s.baseRate, s))} on everything';
    return '${formatRate(_pct(best.first.rate, s))} on ${best.first.name.toLowerCase()}';
  }

  static CardArtSpec? _artOf(CatalogCardRow cat) {
    try {
      return CatalogCard.artFromPerks(
        Map<String, Object?>.from(jsonDecode(cat.perks) as Map),
      );
    } on Object {
      return null;
    }
  }

  CreditCard _cardModel({
    required String id,
    required String issuer,
    required String name,
    required String last4,
    required CatalogCardRow cat,
    required CardSpec spec,
    required int index,
    bool owned = true,
    double limit = 0,
    double balance = 0,
    DateTime? dueDate,
    DateTime? statementDate,
    double? billLeft,
    double minDue = 0,
    bool minCovered = false,
    double minSpendLeft = 0,
    CycleResult? cycle,
  }) {
    final rates = <SpendCategory, double>{};
    final caps = <SpendCategory, RewardCap>{};
    for (final r in spec.rules) {
      for (final slug in r.categories) {
        final c = SpendCategory.byId(slug);
        if (c == null) continue;
        final pct = _pct(r.rate, spec);
        if ((rates[c] ?? 0) < pct) rates[c] = pct;
        if (r.capUnits != null) {
          caps[c] = RewardCap(
            limit: r.capUnits! * spec.pointValueAed,
            used: (cycle?.usage[r.name]?.usedUnits ?? 0) * spec.pointValueAed,
          );
        }
      }
    }
    final earnedUnits = cycle?.earnedUnits ?? 0;
    return CreditCard(
      id: id,
      issuer: issuer,
      // "Tabby" + "Tabby Card" would read "Tabby Tabby Card": show it once.
      name:
          name.toLowerCase().startsWith('${issuer.toLowerCase()} ') &&
              name.length > issuer.length + 1
          ? name.substring(issuer.length + 1)
          : name,
      last4: last4,
      network: _network(cat.network),
      gradient: _cardGradients[index % _cardGradients.length],
      limit: limit,
      balance: balance,
      dueDate: dueDate ?? DateTime(_clock().year + 1, _clock().month, 1),
      hasDueDate: dueDate != null,
      minDue: minDue,
      minCovered: minCovered,
      minMonthlySpend: _aed(spec.minMonthlySpendMinor),
      minSpendLeft: minSpendLeft,
      statementBalance: billLeft,
      rewardsLabel: spec.isCashback
          ? 'Cashback this cycle'
          : 'Points this cycle',
      rewardPoints: spec.isCashback ? 0 : earnedUnits.round(),
      rewardValueAed: cycle == null ? 0 : _aed(cycle.earnedValueMinor(spec)),
      categoryRates: rates,
      annualFee: _aed(cat.annualFeeMinor),
      owned: owned,
      highlight: _highlight(spec),
      statementDate: statementDate,
      baseRate: _pct(spec.baseRate, spec),
      caps: caps,
      rulesVerifiedOn: cat.verifiedOn == null
          ? null
          : DateTime.tryParse(cat.verifiedOn!),
      catalogId: cat.id,
      art: _artOf(cat),
    );
  }

  Future<CreditCard> _ownedToModel(OwnedCard c, DuePlan? bill) async {
    final today = _today;
    final (cycle, pace) = await cyclePace(db, c, today, fx: await fxBook());
    // For the next AED 100, the purchase every quick answer assumes.
    final min = minSpendOf(
      c.spec,
      cycle,
      purchaseMinor: 10000,
      projectedMinor: pace,
    );
    final owed = await _owed(c.account, bill: bill);
    final dueOn = bill?.dueOn;
    final due = dueOn == null
        ? null
        : DateTime(dueOn.year, dueOn.month, dueOn.day);
    // The amount is known only when a statement or due notice said one.
    final left = bill?.totalMinor == null
        ? null
        : (bill!.paid ? 0 : bill.remainingTotalMinor);
    final minLeft = bill?.remainingMinMinor;
    DateTime? stmt;
    if (c.account.statementDay != null) {
      final d = cycleBounds(today, c.account.statementDay).$1.addDays(-1);
      stmt = DateTime(d.year, d.month, d.day);
    }
    return _cardModel(
      id: c.account.id,
      issuer: c.catalog.issuer,
      name: c.catalog.name,
      last4: c.account.last4 ?? '----',
      cat: c.catalog,
      spec: c.spec,
      index: c.user.colorIndex,
      limit: _aed(c.account.creditLimitMinor ?? 0),
      balance: owed < 0 ? 0 : _aed(owed),
      dueDate: due,
      statementDate: stmt,
      billLeft: left == null ? null : _aed(left),
      minDue: _aed(minLeft ?? 0),
      minCovered: minLeft == 0,
      minSpendLeft: min.isShort ? _aed(min.leftMinor) : 0,
      cycle: cycle,
    ).copyWith(
      statementDay: c.account.statementDay,
      dueDay: c.account.dueDay == 0 ? null : c.account.dueDay,
      nickname: c.user.nickname,
    );
  }

  @override
  Future<Set<String>> separateCapCatalogs() => cc.separateCapCatalogs(db);

  @override
  Future<void> setCapShared(String catalogId, bool shared) =>
      cc.setCapShared(db, catalogId, shared);

  @override
  Future<Set<String>> partnerCapCatalogs() => cc.partnerCapCatalogs(db);

  @override
  Future<void> setPartnerHolds(String catalogId, bool holds) =>
      cc.setPartnerHolds(db, catalogId, holds);

  @override
  Future<CapSnapshot> capSnapshot() async {
    final today = _today;
    final cards = await loadOwnedCards(db);
    return CapSnapshot(
      today: today,
      cards: await capStatuses(db, cards, today, fx: await fxBook()),
      held: await rankablesFor(db, cards, today, fx: await fxBook()),
      history: await spendHistory(db, today, fx: await fxBook()),
    );
  }

  /// Scanned card expiry (month/year only, #394), kept in app settings
  /// keyed by account id: `{accountId: "2029-08"}`. Settings ride the
  /// encrypted backup with the rest of `app_settings`; no PAN, CVV, name
  /// or photo is ever stored. A removed card's entry stays so Undo
  /// restores its expiry too.
  static const _cardExpiryKey = 'cards.expiry.v1';

  Future<Map<String, String>> _cardExpiries() async {
    final raw = await db.setting(_cardExpiryKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is String) '${e.key}': e.value as String,
      };
    } on Object {
      return {};
    }
  }

  @override
  Future<List<CreditCard>> myCards() async {
    unawaited(fillCardsFromEmailedStatements());
    final expiries = await _cardExpiries();
    final bills = await _cardBills();
    return [
      for (final c in await loadOwnedCards(db))
        await _ownedToModel(c, bills[c.account.id]).then((card) {
          final m = RegExp(r'^(\d{4})-(\d{2})$')
              .firstMatch(expiries[card.id] ?? '');
          if (m == null) return card;
          return card.copyWith(
            expiryYear: int.parse(m.group(1)!),
            expiryMonth: int.parse(m.group(2)!),
          );
        }),
    ];
  }

  DateTime? _lastEmailFill;

  /// Emailed statements (Gmail) are read on the server; their summary fills a
  /// card's empty limit, statement day and due day the same way an uploaded
  /// statement does. Best effort and at most every ten minutes: offline or
  /// signed out, it does nothing.
  Future<void> fillCardsFromEmailedStatements({bool force = false}) async {
    final server = shared;
    if (server == null) return;
    final now = _clock();
    final last = _lastEmailFill;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(minutes: 10))
      return;
    _lastEmailFill = now;
    try {
      final remote = await server.statements();
      final svc = statementService;
      if (server is StatementFileSource && svc != null) {
        await pullEmailedStatements(
          db: db,
          service: svc,
          files: server as StatementFileSource,
          remote: remote,
        );
      }
      for (final st in remote) {
        if (st.source != 'gmail' || st.parse != ParseStatus.parsed) continue;
        final m = st.summary;
        int? day(Object? iso) =>
            iso is String ? DateTime.tryParse(iso)?.day : null;
        await fillCardFromSummary(
          db,
          last4: m['last4'] as String?,
          institution: st.institution,
          limitMinor: (m['credit_limit_minor'] as num?)?.toInt(),
          statementDay: day(m['statement_date']),
          dueDay: day(m['due_date']),
        );
        await recordSummaryDue(db, summary: m, institution: st.institution);
      }
    } on Object {
      // Offline, signed out or a bad payload: the cards stay as they are.
    }
  }

  @override
  Future<List<CreditCard>> cardCatalog() async {
    final rows = await db.select(db.catalogCards).get();
    final out = <CreditCard>[];
    for (final (i, r) in rows.indexed) {
      try {
        final spec = parseStructure(
          Map<String, Object?>.from(jsonDecode(r.rewardStructure) as Map),
        );
        out.add(
          _cardModel(
            id: r.id,
            issuer: r.issuer,
            name: r.name,
            last4: '----',
            cat: r,
            spec: spec,
            index: i,
            owned: false,
          ),
        );
      } on Object {
        continue;
      }
    }
    out.sort(
      (a, b) => '${a.issuer} ${a.name}'.compareTo('${b.issuer} ${b.name}'),
    );
    return out;
  }

  @override
  Future<CreditCard> addCustomCatalogCard({
    required String issuer,
    required String name,
  }) async {
    final i = issuer.trim(), n = name.trim();
    if (i.isEmpty || n.isEmpty) {
      throw const ApiException(
        message: 'Enter the bank and the card name.',
        code: 'invalid_card',
      );
    }
    final id = 'custom-${newId()}';
    const structure = {
      'unit': 'cashback',
      'point_value_aed': 1,
      'base_rate': 0,
      'rules': <Object>[],
      'excluded_categories': ['fees', 'cc_payment', 'transfer'],
    };
    await db
        .into(db.catalogCards)
        .insert(
          CatalogCardsCompanion.insert(
            id: id,
            issuer: i,
            name: n,
            rewardStructure: Value(jsonEncode(structure)),
            perks: Value(
              jsonEncode({
                'notes': 'Added by you. Pulse does not know this card\'s rewards, so it tracks spending only.',
              }),
            ),
          ),
        );
    final row = await (db.select(
      db.catalogCards,
    )..where((c) => c.id.equals(id))).getSingle();
    return _cardModel(
      id: id,
      issuer: i,
      name: n,
      last4: '----',
      cat: row,
      spec: parseStructure(structure),
      index: 0,
      owned: false,
    );
  }

  @override
  Future<CreditCard> addCard({
    required String catalogId,
    required String last4,
    double? limit,
    int? statementDay,
    int? dueDay,
    double owed = 0,
    int? expiryMonth,
    int? expiryYear,
  }) async {
    final cat = await (db.select(
      db.catalogCards,
    )..where((c) => c.id.equals(catalogId))).getSingleOrNull();
    if (cat == null)
      throw const ApiException(
        message: 'That card is not in the catalog.',
        code: 'unknown_card',
      );
    // Empty is fine: quick-add skips the digits and they can be added later.
    if (last4.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(last4)) {
      throw const ApiException(
        message: 'Enter the last four digits of the card.',
        code: 'invalid_last4',
      );
    }
    if ((expiryMonth == null) != (expiryYear == null) ||
        (expiryMonth != null && (expiryMonth < 1 || expiryMonth > 12)) ||
        (expiryYear != null && (expiryYear < 2000 || expiryYear > 2100))) {
      throw const ApiException(
        message: 'Enter the card expiry as month and year.',
        code: 'invalid_expiry',
      );
    }
    final accountId = newId();
    final count = (await db.select(db.userCards).get()).length;
    await db.transaction(() async {
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: accountId,
              type: 'credit_card',
              name: cat.name,
              institution: Value(cat.issuer),
              last4: Value(last4.isEmpty ? null : last4),
              creditLimitMinor: Value(
                limit == null ? null : (limit * 100).round(),
              ),
              statementDay: Value(statementDay),
              dueDay: Value(dueDay),
              balanceAnchorMinor: Value((owed * 100).round()),
              balanceAnchorAt: Value(_clock().toUtc()),
            ),
          );
      await db
          .into(db.userCards)
          .insert(
            UserCardsCompanion.insert(
              id: newId(),
              catalogCardId: catalogId,
              accountId: Value(accountId),
              colorIndex: Value(count),
            ),
          );
    });
    if (expiryMonth != null && expiryYear != null) {
      final expiries = await _cardExpiries();
      expiries[accountId] =
          '$expiryYear-${expiryMonth.toString().padLeft(2, '0')}';
      await db.putSetting(_cardExpiryKey, jsonEncode(expiries));
    }
    await pipeline.reprocessPending();
    return (await myCards()).firstWhere((c) => c.id == accountId);
  }

  @override
  Future<void> updateCardDetails(
    String accountId, {
    String? last4,
    double? limit,
    int? statementDay,
    int? dueDay,
  }) async {
    if (last4 != null &&
        last4.isNotEmpty &&
        !RegExp(r'^\d{4}$').hasMatch(last4)) {
      throw const ApiException(
        message: 'Enter all four digits, or leave this empty.',
        code: 'invalid_last4',
      );
    }
    for (final d in [statementDay, dueDay]) {
      if (d != null && (d < 1 || d > 31)) {
        throw const ApiException(
          message: 'A day of the month is 1 to 31.',
          code: 'invalid_day',
        );
      }
    }
    if (limit != null && limit < 0) {
      throw const ApiException(
        message: 'The limit cannot be negative.',
        code: 'invalid_limit',
      );
    }
    await (db.update(db.accounts)..where((a) => a.id.equals(accountId))).write(
      AccountsCompanion(
        last4: Value(last4 == null || last4.isEmpty ? null : last4),
        creditLimitMinor: Value(limit == null ? null : (limit * 100).round()),
        statementDay: Value(statementDay),
        dueDay: Value(dueDay),
      ),
    );
    await pipeline.reprocessPending();
  }

  @override
  Future<void> setCardLast4(String accountId, String last4) async {
    if (!RegExp(r'^\d{4}$').hasMatch(last4)) {
      throw const ApiException(
        message: 'Enter the last four digits of the card.',
        code: 'invalid_last4',
      );
    }
    await (db.update(db.accounts)..where((a) => a.id.equals(accountId))).write(
      AccountsCompanion(last4: Value(last4)),
    );
    await pipeline.reprocessPending();
  }

  @override
  Future<List<DigitSuggestion>> digitSuggestions() =>
      pipeline.digitSuggestions();

  @override
  Future<void> removeCard(String id) async {
    final now = _clock().toUtc();
    await (db.update(db.userCards)..where((u) => u.accountId.equals(id))).write(
      UserCardsCompanion(deletedAt: Value(now)),
    );
    await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(deletedAt: Value(now)),
    );
  }

  @override
  Future<List<BestCardPick>> bestCard(
    SpendCategory category,
    double amount,
  ) async {
    if (!isCardPurchase(category: category.id)) return const [];
    final cards = await loadOwnedCards(db);
    if (cards.isEmpty) return const [];
    final amountMinor = (amount * 100).round();
    final ranked = rankCards(
      await rankablesFor(db, cards, _today, fx: await fxBook()),
      category: rewardSlug(category.id),
      amountMinor: amountMinor,
    );
    return [
      for (final r in ranked)
        BestCardPick(
          cardId: r.card.id,
          name: r.card.title,
          ratePct: amountMinor == 0
              ? 0
              : r.quote.valueMinor / amountMinor * 100,
          estimate: _aed(r.quote.valueMinor),
          hitsCap: r.quote.capped,
          minLeft: r.min.isShort && r.quote.valueMinor > 0
              ? _aed(r.min.leftMinor)
              : 0,
          verified:
              cards
                  .firstWhere((c) => c.account.id == r.card.id)
                  .catalog
                  .verifiedOn !=
              null,
        ),
    ];
  }

  // ---- accounts & wealth ---------------------------------------------------------------

  Future<List<AccountRow>> _liquidAccounts() =>
      (db.select(db.accounts)
            ..where(
              (a) =>
                  a.deletedAt.isNull() &
                  a.type.isNotIn(const [
                    'credit_card',
                    IngestPipeline.unconfirmedType,
                  ]),
            )
            ..orderBy([
              (a) => OrderingTerm.asc(a.createdAt),
              (a) => OrderingTerm.asc(a.id),
            ]))
          .get();

  /// Account balance in minor units. The Cash pot never goes below zero: money
  /// spent in cash with no float entered is spending, not an overdrawn account.
  Future<int> _balance(AccountRow a) async {
    final raw = (a.balanceAnchorMinor ?? 0) + await _netSince(a);
    return a.type == 'cash' && raw < 0 ? 0 : raw;
  }

  static BankAccountKind _accountKind(AccountRow a) => switch (a.type) {
    'wallet' => BankAccountKind.wallet,
    'cash' => BankAccountKind.cash,
    _ =>
      a.name.toLowerCase().contains('saving')
          ? BankAccountKind.savings
          : BankAccountKind.current,
  };

  @override
  Future<List<BankAccount>> bankAccounts() async {
    final accounts = await _liquidAccounts();
    final today = _today;
    final cycle = payCycleOn(today, (await payCycle()).payday);
    final out = <BankAccount>[];
    for (final (i, a) in accounts.indexed) {
      var inflow = 0, outflow = 0;
      final rows = await _inAccount(
        await (db.select(
          db.transactions,
        )..where((t) => t.accountId.equals(a.id) & t.deletedAt.isNull())).get(),
        a.currency,
      );
      for (final t in rows) {
        if (t.currency != a.currency) continue;
        final d = toDubaiDate(t.postedAt);
        if (!cycle.contains(d)) continue;
        if (t.direction == 'credit') {
          inflow += t.amountMinor;
        } else {
          outflow += t.amountMinor;
        }
      }
      final kind = _accountKind(a);
      out.add(
        BankAccount(
          id: a.id,
          bank: _bankAndName(a).$1,
          name: _bankAndName(a).$2,
          kind: kind,
          last4: a.last4,
          balance: _aed(await _balance(a)),
          gradient: _accountGradients[i % _accountGradients.length],
          monthIn: _aed(inflow),
          monthOut: _aed(outflow),
          matchLabels: [_label(a)],
          updatedAt: a.balanceAnchorAt,
          currency: a.currency,
        ),
      );
    }
    return out;
  }

  @override
  Future<BankAccount> addBankAccount({
    required String bank,
    required String name,
    required BankAccountKind kind,
    String? last4,
    double balance = 0,
    String currency = 'AED',
  }) async {
    if (last4 != null &&
        last4.isNotEmpty &&
        !RegExp(r'^\d{4}$').hasMatch(last4)) {
      throw const ApiException(
        message: 'Enter the last four digits, or leave it empty.',
        code: 'invalid_last4',
      );
    }
    final id = newId();
    final type = switch (kind) {
      BankAccountKind.wallet => 'wallet',
      BankAccountKind.cash => 'cash',
      _ => 'bank',
    };
    final label =
        kind == BankAccountKind.savings &&
            !name.toLowerCase().contains('saving')
        ? 'Savings $name'.trim()
        : name.trim();
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: id,
            type: type,
            name: label.isEmpty ? kind.label : label,
            institution: Value(bank.trim().isEmpty ? null : bank.trim()),
            last4: Value(last4 == null || last4.isEmpty ? null : last4),
            balanceAnchorMinor: Value((balance * 100).round()),
            balanceAnchorAt: Value(_clock().toUtc()),
            currency: Value(_accountCurrency(currency)),
          ),
        );
    await pipeline.reprocessPending();
    return (await bankAccounts()).firstWhere((a) => a.id == id);
  }

  /// [code] as an account currency: AED or INR (#632), AED otherwise.
  static String _accountCurrency(String? code) => splitCurrencyOf(code);

  static AssetKind _assetKind(String k) => switch (k) {
    'cash' => AssetKind.cash,
    'fd' => AssetKind.fixedDeposit,
    'stock' || 'crypto' => AssetKind.stocks,
    'fund' => AssetKind.funds,
    'gold' || 'gold_jewellery' => AssetKind.gold,
    'real_estate' => AssetKind.realEstate,
    'vehicle' => AssetKind.vehicle,
    'bond' => AssetKind.bonds,
    'retirement' => AssetKind.retirement,
    _ => AssetKind.other,
  };

  static String _assetWire(AssetKind k) => switch (k) {
    AssetKind.cash => 'cash',
    AssetKind.fixedDeposit => 'fd',
    AssetKind.stocks => 'stock',
    AssetKind.funds => 'fund',
    AssetKind.gold => 'gold',
    AssetKind.realEstate => 'real_estate',
    AssetKind.vehicle => 'vehicle',
    AssetKind.bonds => 'bond',
    AssetKind.retirement => 'retirement',
    _ => 'other',
  };

  @override
  Future<Asset> addAsset({
    required String name,
    required AssetKind kind,
    required double value,
    String currency = 'AED',
  }) async {
    if (kind == AssetKind.liability) {
      final id = newId();
      await db
          .into(db.liabilities)
          .insert(
            LiabilitiesCompanion.insert(
              id: id,
              kind: 'other',
              name: name.trim(),
              outstandingMinor: (value * 100).round(),
            ),
          );
      return Asset(id: id, name: name.trim(), kind: kind, value: value);
    }
    final id = newId();
    await db
        .into(db.assets)
        .insert(
          AssetsCompanion.insert(
            id: id,
            kind: _assetWire(kind),
            name: name.trim(),
            manualValueMinor: Value((value * 100).round()),
            valuedAt: Value(_clock().toUtc()),
            currency: Value(currency.toUpperCase()),
          ),
        );
    final code = currency.toUpperCase();
    if (code == 'AED' && await _home() == 'AED') {
      return Asset(id: id, name: name.trim(), kind: kind, value: value);
    }
    // Held in INR (say): valued in the home currency at the cached rate, as
    // assets() does.
    final home = await _home();
    return _homeAsset(
      id: id,
      name: name.trim(),
      kind: kind,
      held: (value * 100).round(),
      currency: code,
      home: home,
      book: code == home ? null : await fxBook(),
      editable: true,
    );
  }

  /// True when every rate between [from] and [to] (both crossed through AED)
  /// is a live quote got in the last day ([isFreshQuote]), so a converted
  /// amount need not say "about". A rate saved days ago while offline is
  /// approximate (#606).
  static bool _liveFx(PriceBook book, String from, String to) {
    final now = AppClock.now();
    for (final c in {from.toUpperCase(), to.toUpperCase()}) {
      if (c == 'AED') continue;
      if (!isFreshQuote(book.quote('FX_${c}_AED'), now)) return false;
    }
    return true;
  }

  /// [held] minor units of [currency] as an asset valued in [home] (#582).
  /// Held in the home currency: shown as it is. Otherwise converted at the
  /// cached rate with the original amount kept; a currency with no rate is
  /// left out of totals and named in the note, never silently zeroed.
  static Asset _homeAsset({
    required String id,
    required String name,
    required AssetKind kind,
    required int held,
    required String currency,
    required String home,
    required PriceBook? book,
    String note = '',
    bool editable = false,
    DateTime? addedAt,
  }) {
    final code = currency.toUpperCase();
    if (code == home) {
      // Exact. A rupee holding in a rupee home still says what it is held
      // in, so editing it keeps its currency; AED in AED is as before.
      final keep = code != 'AED';
      return Asset(
        id: id,
        name: name,
        kind: kind,
        value: _aed(held),
        note: note,
        editable: editable,
        addedAt: addedAt,
        originalMinor: keep ? held : null,
        originalCurrency: keep ? code : null,
      );
    }
    final b = book ?? bundledPriceBook();
    final rate = b.fxTo(code, home);
    return Asset(
      id: id,
      name: name,
      kind: kind,
      value: rate == null ? 0 : _aed((held * rate).round()),
      note: rate == null ? 'No $code rate yet' : note,
      editable: editable,
      addedAt: addedAt,
      originalMinor: held,
      originalCurrency: code,
      fxApprox: rate == null || !_liveFx(b, code, home),
    );
  }

  @override
  Future<void> updateAsset(
    String id, {
    required String name,
    required double value,
    String currency = 'AED',
  }) async {
    final label = name.trim();
    if (label.isEmpty) throw const ApiException(message: 'Give it a name');
    final minor = (value * 100).round();
    if (id.startsWith('account:')) {
      // The balance typed is in [currency]: the account is kept in it from
      // now on (#632).
      await (db.update(
        db.accounts,
      )..where((a) => a.id.equals(id.substring(8)))).write(
        AccountsCompanion(
          name: Value(label),
          balanceAnchorMinor: Value(minor),
          balanceAnchorAt: Value(_clock().toUtc()),
          currency: Value(_accountCurrency(currency)),
        ),
      );
      return;
    }
    final updated =
        await (db.update(db.liabilities)..where((l) => l.id.equals(id))).write(
          LiabilitiesCompanion(
            name: Value(label),
            outstandingMinor: Value(minor),
          ),
        );
    if (updated > 0) return;
    await (db.update(db.assets)..where((a) => a.id.equals(id))).write(
      AssetsCompanion(
        name: Value(label),
        manualValueMinor: Value(minor),
        valuedAt: Value(_clock().toUtc()),
        currency: Value(currency.toUpperCase()),
      ),
    );
  }

  @override
  Future<void> deleteAsset(String id) async {
    final now = Value(_clock().toUtc());
    if (id.startsWith('account:')) {
      await (db.update(db.accounts)..where((a) => a.id.equals(id.substring(8))))
          .write(AccountsCompanion(deletedAt: now));
      return;
    }
    final updated =
        await (db.update(db.liabilities)..where((l) => l.id.equals(id))).write(
          LiabilitiesCompanion(deletedAt: now),
        );
    if (updated > 0) return;
    await (db.update(
      db.assets,
    )..where((a) => a.id.equals(id))).write(AssetsCompanion(deletedAt: now));
  }

  @override
  Future<List<Asset>> assets() async {
    final (assetRows, liabilityRows, accounts, cards) = await (
      (db.select(db.assets)..where((a) => a.deletedAt.isNull())).get(),
      (db.select(
        db.liabilities,
      )..where((l) => l.deletedAt.isNull() & l.accountId.isNull())).get(),
      _liquidAccounts(),
      loadOwnedCards(db),
    ).wait;
    final out = <Asset>[];
    // Every value below is in the home currency (#582); holdings keep their
    // own currency as the original amount. Balances, cards and pay-later
    // plans are counted in AED, as the ledger keeps them.
    final home = await _home();
    final needBook =
        home != 'AED' ||
        accounts.any((a) => a.currency != home) ||
        assetRows.any((a) => a.currency != home || a.kind == BondMeta.kind);
    final book = needBook ? await fxBook() : null;
    for (final a in accounts) {
      final balance = await _balance(a);
      // An empty Cash pot is just a place for cash expenses; it is not an asset yet.
      if (a.type == 'cash' && balance <= 0) continue;
      out.add(
        _homeAsset(
          id: 'account:${a.id}',
          name: _label(a),
          kind: AssetKind.cash,
          held: balance,
          // In the account's own currency (#632), converted to home.
          currency: a.currency,
          home: home,
          book: book,
          note: 'Account balance',
          editable: true,
          addedAt: a.createdAt,
        ),
      );
    }
    final ruled = {
      VehicleMeta.kind,
      DepositMeta.kind,
      BondMeta.kind,
      RetirementMeta.kind,
    };
    final today = _today;
    for (final a in assetRows) {
      // Cars, deposits, bonds and retirement accounts are valued by their
      // details (depreciation, interest, coupons) when those are filled in;
      // otherwise by the typed value.
      int? ruledValue;
      if (ruled.contains(a.kind) && a.meta.length > 2) {
        final rate = book?.fx(a.currency);
        final gold = book?.gold24;
        try {
          ruledValue = holdingValueMinor(
            holdingFromRow(a),
            today,
            gold24PerGram: gold == null || rate == null || rate == 0
                ? null
                : gold / rate,
          );
        } catch (_) {
          // One holding with broken details never breaks the whole list: it
          // falls back to its typed value.
          ruledValue = null;
        }
      }
      final held = ruledValue ?? a.manualValueMinor ?? a.costBasisMinor ?? 0;
      // Held in another currency (an INR deposit, say): shown in the home
      // currency at the cached rate, with the original amount kept.
      out.add(
        _homeAsset(
          id: a.id,
          name: a.name,
          kind: _assetKind(a.kind),
          held: held,
          currency: a.currency,
          home: home,
          book: book,
          editable: true,
          addedAt: a.createdAt,
        ),
      );
    }
    if (wealth != null) out.addAll(await wealth!.assets(home: home));
    // Savings-plan policies (endowment, whole life): their surrender value
    // is something you own. Term, health and motor cover never counts.
    final valued =
        await (db.select(db.insurancePolicies)..where(
              (p) =>
                  p.deletedAt.isNull() &
                  p.cashValueMinor.isNotNull() &
                  p.kind.equals(PolicyKind.lifeSavings.wire),
            ))
            .get();
    if (valued.isNotEmpty) {
      final fx = book ?? await fxBook();
      for (final p in valued) {
        out.add(
          _homeAsset(
            id: 'policy:${p.id}',
            name: p.planName.isEmpty ? p.insurer : '${p.insurer} ${p.planName}',
            kind: AssetKind.insuranceValue,
            held: p.cashValueMinor!,
            currency: p.currency,
            home: home,
            book: fx,
            note: 'Surrender value',
            addedAt: p.createdAt,
          ),
        );
      }
    }
    for (final l in liabilityRows) {
      out.add(
        _homeAsset(
          id: l.id,
          name: l.name,
          kind: AssetKind.liability,
          held: l.outstandingMinor,
          currency: l.currency,
          home: home,
          book: book ?? (l.currency == home ? null : await fxBook()),
          note: l.lender ?? '',
          editable: true,
          addedAt: l.createdAt,
        ),
      );
    }
    // Named by the one source rule (#512), so a card or account reads the
    // same here as on every screen ("Tabby Card", not "Tabby Tabby Card").
    final names = <String, String>{
      for (final a in accounts) a.id: _sourceName(a),
      for (final c in cards) c.account.id: _ownedCardName(c),
    };
    final payers = await _cardPayers(cards);
    final plans = await loadInstalmentPlans(db);
    final bills = await _cardBills();
    for (final c in cards) {
      final owed = await _owed(c.account, bill: bills[c.account.id]);
      // A pay-later card is paid by its plans' card first (#506), the same
      // answer its payments show.
      final planPayer = isPayLaterIssuer(c.catalog.issuer)
          ? SourceBook.payLaterPayerId(
              plans,
              c.account.id,
              known: names.containsKey,
            )
          : null;
      final payer = names[planPayer ?? payers[c.account.id]];
      if (owed > 0)
        out.add(
          _homeAsset(
            id: 'card:${c.account.id}',
            name: _ownedCardName(c),
            kind: AssetKind.liability,
            held: owed,
            currency: 'AED',
            home: home,
            book: book,
            note: payer == null ? 'Card balance' : 'Paid with $payer',
            addedAt: c.account.createdAt,
          ),
        );
    }
    // Pay-later plans: the debt is with Tabby, once, for what is still
    // unpaid. An instalment already paid from a card is that card's
    // balance now, so it is not counted here as well.
    for (final p in plans) {
      if (p.remainingMinor <= 0) continue;
      final payer = names[p.paidWithCardId];
      out.add(
        _homeAsset(
          id: 'bnpl:${p.id}',
          name: p.merchant.toLowerCase() == 'tabby'
              ? 'Tabby'
              : 'Tabby · ${p.merchant}',
          kind: AssetKind.liability,
          held: p.remainingMinor,
          currency: 'AED',
          home: home,
          book: book,
          note: payer == null ? 'Pay later' : 'Paid with $payer',
        ),
      );
    }
    return out;
  }

  static String _ownedCardName(OwnedCard c) => sourceCardName(
    nickname: c.user.nickname,
    issuer: c.catalog.issuer,
    name: c.catalog.name,
  );

  /// A bank account, wallet or cash pot named as the source resolver names
  /// the [BankAccount] built from it (#512).
  static String _sourceName(AccountRow a) {
    final (bank, name) = _bankAndName(a);
    return _accountKind(a) == BankAccountKind.cash
        ? 'Cash'
        : sourceBankName(bank: bank, name: name);
  }

  /// The bank and account name a [BankAccount] shows for [a].
  static (String, String) _bankAndName(AccountRow a) {
    final kind = _accountKind(a);
    if (a.institution == null && kind == BankAccountKind.cash) {
      return (a.name == bankAndCashName ? bankAndCashName : 'Cash', '');
    }
    return (
      a.institution ?? a.name,
      a.institution == null ? kind.label : a.name,
    );
  }

  /// For each card, the other card that last paid its bill (SIB paying
  /// Tabby): a payment from another of the person's cards, already seen as
  /// money between their own cards, that names this card's issuer.
  Future<Map<String, String>> _cardPayers(List<OwnedCard> cards) async {
    if (cards.length < 2) return const {};
    final ids = [for (final c in cards) c.account.id];
    final paid =
        await (db.select(db.transactions)
              ..where(
                (t) =>
                    t.deletedAt.isNull() &
                    t.direction.equals('debit') &
                    t.accountId.isIn(ids) &
                    t.tags.like('%"$ownTransferTag"%'),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.postedAt)]))
            .get();
    final out = <String, String>{};
    for (final c in cards) {
      final word = c.catalog.issuer.trim().split(RegExp(r'\s+')).first;
      if (word.length < 3) continue;
      final named = RegExp(
        '\\b${RegExp.escape(word)}\\b',
        caseSensitive: false,
      );
      for (final t in paid) {
        if (t.accountId == c.account.id) continue;
        if (!named.hasMatch(
          '${t.merchantRaw ?? ''} ${t.merchantNormalized ?? ''}',
        )) {
          continue;
        }
        out[c.account.id] = t.accountId;
        break;
      }
    }
    return out;
  }

  static String? _isoDay(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _day(String? iso) {
    if (iso == null) return null;
    final d = DateTime.tryParse(iso);
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  @override
  Future<LoanDetails?> loanDetails(String id) async {
    final l = await (db.select(
      db.liabilities,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (l == null || l.accountId != null) return null;
    return LoanDetails(
      kind: LoanKind.fromWire(l.kind),
      lender: l.lender,
      principal: l.principalMinor == null ? null : _aed(l.principalMinor!),
      interestRatePct: l.interestRateBps == null
          ? null
          : l.interestRateBps! / 100,
      monthlyPayment: l.emiMinor == null ? null : _aed(l.emiMinor!),
      nextDueOn: _day(l.nextDueOn),
      endDate: _day(l.endDate),
    );
  }

  @override
  Future<void> saveLoanDetails(String id, LoanDetails d) async {
    for (final v in [d.principal, d.monthlyPayment, d.interestRatePct]) {
      if (v != null && v < 0) {
        throw const ApiException(
          message: 'Amounts and the rate cannot be negative.',
          code: 'invalid_loan',
        );
      }
    }
    if ((d.interestRatePct ?? 0) > 100) {
      throw const ApiException(
        message: 'Enter the yearly rate as a percentage, like 4.5.',
        code: 'invalid_loan',
      );
    }
    final lender = d.lender?.trim() ?? '';
    final n =
        await (db.update(
          db.liabilities,
        )..where((t) => t.id.equals(id) & t.accountId.isNull())).write(
          LiabilitiesCompanion(
            kind: Value(d.kind.wire),
            lender: Value(lender.isEmpty ? null : lender),
            principalMinor: Value(
              d.principal == null ? null : (d.principal! * 100).round(),
            ),
            interestRateBps: Value(
              d.interestRatePct == null
                  ? null
                  : (d.interestRatePct! * 100).round(),
            ),
            emiMinor: Value(
              d.monthlyPayment == null
                  ? null
                  : (d.monthlyPayment! * 100).round(),
            ),
            nextDueOn: Value(_isoDay(d.nextDueOn)),
            endDate: Value(_isoDay(d.endDate)),
          ),
        );
    if (n == 0) {
      throw const ApiException(
        message: 'That loan is not here any more.',
        code: 'not_found',
      );
    }
  }

  @override
  Future<void> restoreCard(String id) async {
    final removed =
        await (db.select(db.userCards)
              ..where((u) => u.accountId.equals(id) & u.deletedAt.isNotNull())
              ..orderBy([(u) => OrderingTerm.desc(u.deletedAt)])
              ..limit(1))
            .getSingleOrNull();
    await db.transaction(() async {
      if (removed != null) {
        await (db.update(db.userCards)..where((u) => u.id.equals(removed.id)))
            .write(const UserCardsCompanion(deletedAt: Value(null)));
      }
      await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(
        const AccountsCompanion(deletedAt: Value(null)),
      );
    });
  }

  @override
  Future<void> setCardNickname(String accountId, String? nickname) async {
    final nick = nickname?.trim() ?? '';
    if (nick.length > 40) {
      throw const ApiException(
        message: 'Keep the name under 40 letters.',
        code: 'invalid_name',
      );
    }
    await (db.update(db.userCards)
          ..where((u) => u.accountId.equals(accountId) & u.deletedAt.isNull()))
        .write(UserCardsCompanion(nickname: Value(nick.isEmpty ? null : nick)));
  }

  @override
  Future<List<SpottedAccount>> spottedAccounts() async {
    final rows =
        await (db.select(db.accounts)
              ..where(
                (a) =>
                    a.deletedAt.isNull() &
                    a.type.equals(IngestPipeline.unconfirmedType),
              )
              ..orderBy([
                (a) => OrderingTerm.asc(a.createdAt),
                (a) => OrderingTerm.asc(a.id),
              ]))
            .get();
    final out = <SpottedAccount>[];
    for (final a in rows) {
      final count = db.transactions.id.count();
      final n =
          await (db.selectOnly(db.transactions)
                ..addColumns([count])
                ..where(
                  db.transactions.accountId.equals(a.id) &
                      db.transactions.deletedAt.isNull(),
                ))
              .map((r) => r.read(count) ?? 0)
              .getSingle();
      out.add((
        id: a.id,
        name: a.name,
        bank: a.institution,
        last4: a.last4,
        payments: n,
      ));
    }
    return out;
  }

  @override
  Future<void> restoreAsset(String id) async {
    const back = Value<DateTime?>(null);
    if (id.startsWith('account:')) {
      await (db.update(db.accounts)..where((a) => a.id.equals(id.substring(8))))
          .write(const AccountsCompanion(deletedAt: back));
      return;
    }
    final updated =
        await (db.update(db.liabilities)..where((l) => l.id.equals(id))).write(
          const LiabilitiesCompanion(deletedAt: back),
        );
    if (updated > 0) return;
    await (db.update(db.assets)..where((a) => a.id.equals(id))).write(
      const AssetsCompanion(deletedAt: back),
    );
  }

  static final _savingsWord = RegExp(r'\bsavings?\b', caseSensitive: false);

  @override
  Future<void> updateBankAccount(
    String id, {
    required String bank,
    required BankAccountKind kind,
    String? last4,
    String? currency,
  }) async {
    final digits = last4?.trim() ?? '';
    if (digits.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(digits)) {
      throw const ApiException(
        message: 'Enter the last four digits, or leave it empty.',
        code: 'invalid_last4',
      );
    }
    final row = await (db.select(
      db.accounts,
    )..where((a) => a.id.equals(id))).getSingleOrNull();
    if (row == null) {
      throw const ApiException(
        message: 'That account is not here any more.',
        code: 'not_found',
      );
    }
    final cash = kind == BankAccountKind.cash;
    final provider = bank.trim();
    if (!cash && provider.isEmpty) {
      throw const ApiException(
        message: 'Enter the bank or provider.',
        code: 'invalid_bank',
      );
    }
    // Savings is read from the name (see [_accountKind]), so the name follows
    // the kind.
    var name = row.name.trim();
    if (kind == BankAccountKind.savings && !_savingsWord.hasMatch(name)) {
      name = 'Savings $name'.trim();
    } else if (kind != BankAccountKind.savings && _savingsWord.hasMatch(name)) {
      name = name.replaceAll(_savingsWord, '').replaceAll(RegExp(r'\s+'), ' ');
      name = name.trim();
    }
    // A name that only said the old kind ("Current", "Wallet") says the new one.
    final plain = {
      for (final k in BankAccountKind.values) k.label.toLowerCase(),
    };
    if (name.isEmpty ||
        plain.contains(name.toLowerCase()) ||
        (row.type == 'cash') != cash) {
      name = kind.label;
    }
    // A new currency is a label fix (#632): the balance keeps the number it
    // reads now, so it is anchored at that number today. Its payments keep
    // their own currency.
    final to = currency == null ? null : _accountCurrency(currency);
    final relabel = to != null && to != row.currency;
    final keep = relabel ? await _balance(row) : null;
    // Anchored after every payment already counted in that number, so none
    // is counted again in the new currency.
    var anchorAt = _clock().toUtc();
    if (relabel) {
      for (final t in await (db.select(
        db.transactions,
      )..where((t) => t.accountId.equals(id) & t.deletedAt.isNull())).get()) {
        if (t.postedAt.isAfter(anchorAt)) anchorAt = t.postedAt.toUtc();
      }
    }
    await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        type: Value(switch (kind) {
          BankAccountKind.wallet => 'wallet',
          BankAccountKind.cash => 'cash',
          _ => 'bank',
        }),
        name: Value(name),
        institution: Value(cash ? null : provider),
        last4: Value(cash || digits.isEmpty ? null : digits),
        currency: relabel ? Value(to) : const Value.absent(),
        balanceAnchorMinor: relabel ? Value(keep) : const Value.absent(),
        balanceAnchorAt: relabel ? Value(anchorAt) : const Value.absent(),
      ),
    );
    await pipeline.reprocessPending();
  }

  @override
  Future<NetWorth> netWorth() async {
    final home = await _home();
    final all = await assets();
    final result = _netWorthIn(all, home);
    final today = _today;
    await _saveSnapshot(today, result);
    final snaps = await (db.select(
      db.netWorthSnapshots,
    )..orderBy([(s) => OrderingTerm.asc(s.snapshotDate)])).get();
    final convert = await _snapshotConverter(snaps, home);
    var converted = false;
    final series = <double>[], labels = <String>[];
    for (var i = 5; i >= 0; i--) {
      final idx = today.year * 12 + today.month - 1 - i;
      final y = idx ~/ 12, m = idx % 12 + 1;
      labels.add(_months[m - 1]);
      if (i == 0) {
        series.add(_aed(result.netWorthMinor));
        continue;
      }
      final end = '$y-${m.toString().padLeft(2, '0')}-31';
      final before = snaps
          .where((s) => s.snapshotDate.compareTo(end) <= 0)
          .toList();
      // No history yet: hold the current value flat rather than invent one.
      if (before.isEmpty) {
        series.add(_aed(result.netWorthMinor));
      } else {
        final s = before.last;
        if (s.currency.toUpperCase() != home) converted = true;
        series.add(_aed(convert(s.netWorthMinor, s.currency)));
      }
    }
    final prev = series.length > 1 ? series[series.length - 2] : series.last;
    // What was put into Pulse is "added", not a gain (#734), and only a total
    // Pulse saved itself before this month can be compared with: the days it
    // rebuilt from payments already hold today's accounts.
    final month = CalDate(today.year, today.month, 1);
    final earlier = snaps
        .where(
          (s) =>
              s.snapshotDate.compareTo(month.toIso()) < 0 &&
              !s.breakdown.contains(_backfillMark),
        )
        .lastOrNull;
    double addedAfter(bool Function(CalDate d) when) => all.fold(0, (sum, a) {
      final at = a.addedAt;
      if (at == null || !when(toDubaiDate(at))) return sum;
      return sum + (a.isLiability ? -a.value : a.value);
    });
    final added = addedAfter((d) => d >= month);
    final change = earlier == null
        ? 0.0
        : series.last -
              prev -
              addedAfter((d) => d > CalDate.parse(earlier.snapshotDate));
    final book = wealth == null ? null : await wealth!.book();
    return NetWorth(
      total: _aed(result.netWorthMinor),
      series: series,
      labels: labels,
      changeAed: change,
      changePct: prev == 0 ? 0 : change / prev.abs() * 100,
      addedAed: added,
      hasEarlier: earlier != null,
      updatedAt: book?.fetchedAt,
      prices: book == null ? const [] : priceInputs(book, home: home),
      pricesLive:
          book != null && !book.isStale && book.origin == PriceOrigin.fetched,
      currency: home,
      pastConverted: converted,
    );
  }

  /// Net worth of [all] (already in [home], see [assets]).
  static NetWorthResult _netWorthIn(List<Asset> all, String home) =>
      computeNetWorth(
        [
          for (final a in all)
            if (!a.isLiability)
              AssetInput('asset', home, (a.value * 100).round()),
        ],
        [
          for (final a in all)
            if (a.isLiability)
              LiabilityInput('liability', home, (a.value * 100).round()),
        ],
        baseCurrency: home,
      );

  /// Converts a snapshot amount from the currency it was saved in to [home]
  /// at today's rate (#582). Snapshots already in [home] are exact; the
  /// price book is read only when some snapshot needs it. With no rate the
  /// amount is kept as saved.
  Future<int Function(int minor, String currency)> _snapshotConverter(
    List<SnapshotRow> snaps,
    String home,
  ) async {
    final book = snaps.any((s) => s.currency.toUpperCase() != home)
        ? await fxBook()
        : null;
    return (int minor, String currency) {
      if (book == null || currency.toUpperCase() == home) return minor;
      final rate = book.fxTo(currency, home);
      return rate == null ? minor : (minor * rate).round();
    };
  }

  /// Stores (or refreshes) today's snapshot. At most one row a day.
  Future<void> _saveSnapshot(CalDate today, NetWorthResult result) async {
    final currency = result.baseCurrency;
    final todayIso = today.toIso();
    final existing = await (db.select(
      db.netWorthSnapshots,
    )..where((s) => s.snapshotDate.equals(todayIso))).getSingleOrNull();
    if (existing == null) {
      await db
          .into(db.netWorthSnapshots)
          .insert(
            NetWorthSnapshotsCompanion.insert(
              id: newId(),
              snapshotDate: todayIso,
              assetsMinor: result.totalAssetsMinor,
              liabilitiesMinor: result.totalLiabilitiesMinor,
              netWorthMinor: result.netWorthMinor,
              currency: Value(currency),
            ),
          );
    } else {
      await (db.update(
        db.netWorthSnapshots,
      )..where((s) => s.id.equals(existing.id))).write(
        NetWorthSnapshotsCompanion(
          assetsMinor: Value(result.totalAssetsMinor),
          liabilitiesMinor: Value(result.totalLiabilitiesMinor),
          netWorthMinor: Value(result.netWorthMinor),
          breakdown: const Value('{}'),
          currency: Value(currency),
        ),
      );
    }
  }

  static const _backfillMark = '"src":"backfill"';

  @override
  Future<List<NwPoint>> netWorthHistory() async {
    final home = await _home();
    final result = _netWorthIn(await assets(), home);
    final today = _today;
    await _saveSnapshot(today, result);
    await _backfillSnapshots(today, result);
    final snaps = await (db.select(
      db.netWorthSnapshots,
    )..orderBy([(s) => OrderingTerm.asc(s.snapshotDate)])).get();
    // Saved in another home currency: shown in this one at today's rate,
    // and marked so the chart can say so.
    final convert = await _snapshotConverter(snaps, home);
    return [
      for (final s in snaps)
        NwPoint(
          CalDate.parse(s.snapshotDate),
          convert(s.assetsMinor, s.currency),
          convert(s.liabilitiesMinor, s.currency),
          estimated: s.breakdown.contains(_backfillMark),
          converted: s.currency.toUpperCase() != home,
        ),
    ];
  }

  /// Fills the days before the first real snapshot from transactions, so a
  /// new install has a line to show. Estimated rows are marked in
  /// `breakdown` and never overwrite a real snapshot. Re-run only when the
  /// ledger's reach changes.
  Future<void> _backfillSnapshots(CalDate today, NetWorthResult result) async {
    final accounts = await _accountMap();
    // Flows in the same currency as [result] (the home currency, #582).
    final home = result.baseCurrency;
    final raw = await (db.select(
      db.transactions,
    )..where((t) => t.deletedAt.isNull())).get();
    final rows = home == 'AED'
        ? await _inAed(raw)
        : rowsInCurrency(raw, home, await fxBook(), onlyTarget: true);
    final flows = <NwFlow>[];
    for (final t in rows) {
      if (t.currency != home) continue;
      final a = accounts[t.accountId];
      if (a == null || a.deletedAt != null) continue;
      // A placeholder from an alert's digits has no balance to track yet.
      if (IngestPipeline.isAutoCard(a)) continue;
      // Anything before the account's balance anchor is already in it.
      if (a.balanceAnchorAt != null && !t.postedAt.isAfter(a.balanceAnchorAt!))
        continue;
      flows.add(
        NwFlow(
          toDubaiDate(t.postedAt),
          t.direction == 'credit' ? t.amountMinor : -t.amountMinor,
          isCard: a.type == 'credit_card',
        ),
      );
    }
    final snaps = await db.select(db.netWorthSnapshots).get();
    final real = [
      for (final s in snaps)
        if (!s.breakdown.contains(_backfillMark)) s.snapshotDate,
    ]..sort();
    final firstReal = real.isEmpty ? today : CalDate.parse(real.first);
    final earliest = flows.isEmpty
        ? null
        : flows.map((f) => f.date).reduce((a, b) => a < b ? a : b);
    final sig =
        '${earliest?.toIso()}|${firstReal.toIso()}|${flows.length ~/ 25}'
        '${home == 'AED' ? '' : '|$home'}';
    if (await db.setting('nw_backfill_sig') == sig) return;
    final points = backfill(
      assetsNowMinor: result.totalAssetsMinor,
      liabilitiesNowMinor: result.totalLiabilitiesMinor,
      flows: flows,
      today: today,
      firstSnapshot: firstReal,
    );
    final byDate = {for (final s in snaps) s.snapshotDate: s};
    await db.batch((b) {
      for (final p in points) {
        final iso = p.date.toIso();
        final old = byDate[iso];
        if (old != null && !old.breakdown.contains(_backfillMark)) continue;
        if (old == null) {
          b.insert(
            db.netWorthSnapshots,
            NetWorthSnapshotsCompanion.insert(
              id: newId(),
              snapshotDate: iso,
              assetsMinor: p.assetsMinor,
              liabilitiesMinor: p.liabilitiesMinor,
              netWorthMinor: p.netMinor,
              breakdown: const Value('{$_backfillMark}'),
              currency: Value(home),
            ),
          );
        } else {
          b.update(
            db.netWorthSnapshots,
            NetWorthSnapshotsCompanion(
              assetsMinor: Value(p.assetsMinor),
              liabilitiesMinor: Value(p.liabilitiesMinor),
              netWorthMinor: Value(p.netMinor),
              currency: Value(home),
            ),
            where: (s) => s.id.equals(old.id),
          );
        }
      }
    });
    await db.putSetting('nw_backfill_sig', sig);
  }

  // ---- insights -----------------------------------------------------------------------------

  /// Money in every account, in AED (callers convert to the home currency).
  /// An account kept in another currency (#632) counts at the cached rate;
  /// one with no rate is left out rather than added as if it were AED.
  Future<double> _cash() async {
    var total = 0;
    PriceBook? book;
    for (final a in await _liquidAccounts()) {
      final held = await _balance(a);
      if (a.currency == 'AED') {
        total += held;
        continue;
      }
      book ??= await fxBook();
      final rate = book.fxTo(a.currency, 'AED');
      if (rate != null) total += (held * rate).round();
    }
    return _aed(total);
  }

  /// [_cash], or infinity when it is not known (#728): no balance was ever
  /// entered, and no income Pulse saw is left. Accounts made from alerts and
  /// the pot for payments typed by hand start at 0, which says nothing about
  /// how much money there is.
  Future<double> _knownCash() async {
    final accounts = await _liquidAccounts();
    final cash = await _cash();
    if (accounts.any((a) => a.balanceAnchorAt != null)) return cash;
    if (cash <= 0) return double.infinity;
    final cats = await _categoryMap();
    final income =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.accountId.isIn([for (final a in accounts) a.id]) &
                  t.direction.equals('credit') &
                  t.deletedAt.isNull(),
            ))
            .get();
    return income.any(
          (t) => _spendCategory(cats[t.categoryId], income: true).isIncome,
        )
        ? cash
        : double.infinity;
  }

  Future<List<CreditCard>> _dueBefore(DateTime end) async => [
    for (final c in await myCards())
      if (c.totalDue > 0 && !c.dueDate.isAfter(end)) c,
  ];

  @override
  Future<Cashflow> cashflow() async {
    final now = _clock();
    final today = _today;
    final payday = (await payCycle()).payday;
    final cycle = payCycleOn(today, payday);
    final since = DateTime.utc(
      today.year,
      today.month - 6,
      1,
    ).subtract(const Duration(days: 1));
    // Every figure in the home currency (#579); for AED nothing changes.
    final home = await _homeFx();
    final homeCode = home?.code ?? 'AED';
    final (rows, accounts, cats, aedCash, back) = await (
      _txRows(since: since).then((r) => _toHome(r, home)),
      _accountMap(),
      _categoryMap(),
      _cash(),
      _splits.othersShares(),
    ).wait;
    final cash = _aedIn(aedCash, home);
    // A split payment counts as your own share here too, the same as the
    // Budget tab; the friend's part is money they owe you, not your spending.
    final domain = [
      for (final t in rows)
        if (t.currency == homeCode)
          _toTx(
            t,
            accounts,
            cats,
            othersMinor: _othersIn(back[t.id], t, home),
            home: home,
          ),
    ];
    final months = cashflowFromTransactions(domain, now: now, payday: payday);
    final end = DateTime(cycle.end.year, cycle.end.month, cycle.end.day);
    final dues = _aedIn(
      (await _dueBefore(end)).fold<double>(0, (a, c) => a + c.totalDue),
      home,
    );
    final bills = _sumBills(
      (await _billsLeft(rows, until: cycle.end, home: home)).due,
    );
    final committed = dues + bills;
    return Cashflow(
      months: months,
      balanceNow: cash,
      periodEnd: end,
      committed: committed,
      projectedEndBalance: projectEndBalance(
        balanceNow: cash,
        spentSoFar: months.last.spend,
        dayOfMonth: today.daysSince(cycle.start) + 1,
        daysInMonth: cycle.lengthDays,
        committed: committed,
      ),
    );
  }

  @override
  Future<CategoryTrends> categoryTrends() async {
    final today = _today;
    final since = DateTime.utc(
      today.year,
      today.month - 5,
      1,
    ).subtract(const Duration(days: 1));
    final home = await _homeFx();
    final (rows, cats) = await (
      _txRows(since: since).then((r) => _netOfSplits(_toHome(r, home), home)),
      _categoryMap(),
    ).wait;
    final monthIdx = [
      for (var i = 5; i >= 0; i--) today.year * 12 + today.month - 1 - i,
    ];
    final by = <String, List<double>>{};
    for (final t in rows) {
      if (!_countsAsSpend(t, cats, home?.code ?? 'AED')) continue;
      final d = toDubaiDate(t.postedAt);
      final i = monthIdx.indexOf(d.year * 12 + d.month - 1);
      if (i < 0) continue;
      (by[t.categoryId ?? 'other'] ??= List.filled(6, 0.0))[i] += _aed(
        t.amountMinor,
      );
    }
    final series = [
      for (final e in by.entries)
        CategoryTrend(_spendCategory(cats[e.key]), e.value),
    ]..sort((a, b) => b.values.last.compareTo(a.values.last));
    return CategoryTrends([
      for (final i in monthIdx) _months[i % 12],
    ], series.take(6).toList());
  }

  /// Known recurring payments still to come before month end, soonest first,
  /// and the typed bills (rent, loans, money sent home) paid since [from].
  /// [rows] and every amount here are in the [home] currency.
  Future<({List<BillLine> due, List<PaidBill> paid})> _billsLeft(
    List<TxRow> rows, {
    CalDate? from,
    CalDate? until,
    _HomeFx? home,
  }) async {
    final homeCode = home?.code ?? 'AED';
    final today = _today;
    final dismissed = {
      for (final r in await db.select(db.recurringChoices).get())
        if (r.choice == 'ignored') r.seriesKey,
    };
    final charges = [
      for (final t in rows)
        if (t.direction == 'debit' && t.currency == homeCode)
          if (merchantKey(t.merchantNormalized ?? t.merchantRaw)
              case final key?)
            recurring.Charge(
              toDubaiDate(t.postedAt),
              t.amountMinor,
              t.merchantNormalized ?? t.merchantRaw ?? key,
              key,
              t.categoryId,
            ),
    ];
    final end =
        until ??
        CalDate(today.year, today.month, daysInMonth(today.year, today.month));
    final out = <BillLine>[];
    // Your word wins: hand-added subscriptions count, edited ones count at
    // the price and dates you gave, stopped ones do not.
    final overrides = [
      for (final r in await db.select(db.recurringOverrides).get())
        overrideFromRow(r),
    ];
    // What a typed bill can be paid by: a bank transfer may name nobody, and
    // money moved between the person's own accounts pays no bill.
    final payments = <recurring.Charge, TxRow>{
      for (final t in rows)
        if (t.direction == 'debit' &&
            t.currency == homeCode &&
            !isOwnTransfer(t))
          recurring.Charge(
            toDubaiDate(t.postedAt),
            t.amountMinor,
            t.merchantNormalized ?? t.merchantRaw ?? '',
            merchantKey(t.merchantNormalized ?? t.merchantRaw) ?? '',
            t.categoryId,
          ): t,
    };
    final used = Set<recurring.Charge>.identity();
    final typed = {
      for (final s in typedBillsIn(overrides, today))
        if (!dismissed.contains(s.key))
          s.key: typedBillState(s, [...payments.keys], today, end, used: used),
    };
    for (final s in applyOverrides(
      [
        // One the person said is not a bill cannot stand in for a typed one.
        for (final s in recurring.detect(charges, today))
          if (!dismissed.contains(s.key)) s,
      ],
      overrides,
      today,
    )) {
      if (dismissed.contains(s.key) || s.status == 'lapsed') continue;
      final dates = isTypedBill(s)
          ? typed[s.key]?.due ?? const <CalDate>[]
          : recurring.occurrencesBetween(s, today, end);
      for (final d in dates) {
        out.add(
          BillLine(
            s.merchant,
            _aed(s.typicalAmountMinor),
            DateTime(d.year, d.month, d.day),
            categoryId: s.categorySlug,
          ),
        );
      }
    }
    out.sort((a, b) => a.on.compareTo(b.on));
    if (from == null) return (due: out, paid: const <PaidBill>[]);
    final (cats, back) = await (_categoryMap(), _splits.othersShares()).wait;
    final paid = <PaidBill>[];
    for (final s in typedBillsIn(overrides, today)) {
      for (final p in typed[s.key]?.paid ?? const []) {
        final row = payments[p.by]!;
        final now = p.by.postedOn >= from;
        // Last month's bill, paid last month.
        if (!now && p.on < from) continue;
        final seen = now && _countsAsSpend(row, cats, homeCode);
        paid.add(
          PaidBill(
            s.categorySlug!,
            _aed(
              row.amountMinor - (seen ? _othersIn(back[row.id], row, home) : 0),
            ),
            seen ? row.categoryId ?? 'other' : null,
          ),
        );
      }
    }
    return (due: out, paid: paid);
  }

  static double _sumBills(List<BillLine> l) =>
      l.fold<double>(0, (a, b) => a + b.amount);

  /// Goals' monthly set-aside, from the pure engine, with linked goals read
  /// from the live Wealth list.
  Future<List<GoalReservation>> _goalReserve() async {
    final store = LocalGoalStore(db);
    final goals = await store.goals();
    if (goals.isEmpty) return const [];
    final contribs = await store.contributions();
    final linked = goals.any((g) => g.linkedRef != null)
        ? {for (final a in await assets()) a.id: a}
        : <String, Asset>{};
    return goalReservations(
      GoalService.inputs(goals, contribs, linked),
      _today,
      payday: (await payCycle()).payday,
    );
  }

  @override
  Future<SafeToSpend> safeToSpend() async {
    final today = _today;
    // Until the next payday: bills and card dues are counted up to the day
    // before it, and the allowance is spread over those days.
    final info = await payCycle();
    final cycle = info.on(today);
    final end = DateTime(cycle.end.year, cycle.end.month, cycle.end.day);
    final since = DateTime.utc(today.year - 1, today.month, 1);
    // In the home currency (#579), like the budget it reads.
    final home = await _homeFx();
    final (budget, aedCash, aedDues, rows, goals) = await (
      budgetOverview(),
      _knownCash(),
      _dueBefore(end),
      _txRows(since: since).then((r) => _toHome(r, home)),
      _goalReserve(),
    ).wait;
    // Not known stays not known: infinity has no exchange rate.
    final cash = aedCash.isFinite ? _aedIn(aedCash, home) : aedCash;
    final dues = [for (final c in aedDues) _aedIn(c.totalDue, home)];
    final bills = await _billsLeft(
      rows,
      from: cycle.start,
      until: cycle.end,
      home: home,
    );
    return computeSafeToSpend(
      nextPayday: info.isCalendar
          ? null
          : DateTime(
              cycle.nextStart.year,
              cycle.nextStart.month,
              cycle.nextStart.day,
            ),
      cash: cash,
      // Without budgets only the cash limit applies.
      budgetLeft: budget.planned > 0 ? budget.remaining : double.infinity,
      bills: _sumBills(bills.due),
      billLines: bills.due,
      paidBills: bills.paid,
      planShift: paidBillShift(
        bills.paid,
        leftIn: (id) => budget.lines
            .where((l) => l.category.id == id && l.planned > 0)
            .map((l) => l.planned - l.spent)
            .firstOrNull,
        inBudget: (_) => true,
      ),
      cardDues: dues.fold<double>(0, (a, d) => a + d),
      goals: _aed(totalReserved(goals)),
      daysLeft: budget.daysLeft,
      goalLines: [
        for (final g in goals) GoalLine(g.goalId, g.name, _aed(g.amountMinor)),
      ],
    );
  }

  @override
  Future<HealthScore> healthScore() async {
    final (flowData, cards, accounts) = await (
      cashflow(),
      myCards(),
      _liquidAccounts(),
    ).wait;
    final active = flowData.months
        .where((m) => m.income > 0 || m.spend > 0)
        .toList();
    if (accounts.isEmpty || active.isEmpty) {
      return const HealthScore(
        0,
        [],
        'Add an account and some spending to see a score.',
        insufficient: true,
      );
    }
    final full = flowData.months.length > 1
        ? flowData.months[flowData.months.length - 2]
        : flowData.months.last;
    final limits = cards.fold<double>(0, (a, c) => a + c.limit);
    final balances = cards.fold<double>(0, (a, c) => a + c.balance);
    final avg = active.fold<double>(0, (a, m) => a + m.spend) / active.length;
    return computeHealthScore(
      savingsRate: full.savingsRate,
      utilisation: limits == 0 ? 0 : balances / limits,
      onTimeRate:
          1, // Needs statement history; neutral until statements are added.
      runwayMonths: avg == 0 ? 0 : flowData.balanceNow / avg,
    );
  }

  // ---- capture ------------------------------------------------------------------------------

  /// Runs a synthetic card tap through the real ingest pipeline. The reward
  /// banner then appears exactly as for a real capture.
  @override
  Future<Transaction> simulateCapture() async {
    final cards = await loadOwnedCards(db);
    final accounts = cards.isNotEmpty
        ? [for (final c in cards) c.account]
        : await _liquidAccounts();
    if (accounts.isEmpty) {
      throw const ApiException(
        message: 'Add a card or account first, then try again.',
        code: 'not_supported',
      );
    }
    final now = _clock();
    final pick = accounts[now.millisecond % accounts.length];
    const samples = [
      ('Carrefour', 8500),
      ('Talabat', 6200),
      ('ADNOC', 15000),
      ('Spinneys', 12400),
      ('Starbucks', 2800),
    ];
    final (merchant, amount) = samples[now.second % samples.length];
    final outcome = await pipeline.ingest(
      IngestInput(
        channel: TxnSource.googleWallet,
        externalId: 'demo:${now.microsecondsSinceEpoch}',
        receivedAt: now,
        appName: 'Wallet',
        fields: IngestFields(
          amountMinor: amount + (now.microsecond % 50) * 100 ~/ 100,
          merchant: merchant,
          last4: pick.last4,
          postedAt: now,
        ),
      ),
    );
    final id = outcome.transactionId;
    if (id == null) {
      throw const ApiException(
        message: 'The tap could not be matched to an account.',
        code: 'not_matched',
      );
    }
    return _txById(id);
  }

  /// Rewards, benefits, rings and hints per owned card, all on the device.
  Future<CardValueReport> cardValueReport() async =>
      buildCardValueReport(db, _today, fx: await fxBook());

  /// Left on the table for the card payments found from [from] to [to]
  /// ("Everything found", #337).
  Future<FoundMissed> foundMissed(CalDate from, CalDate to) async =>
      buildFoundMissedData(db, from, to, fx: await fxBook());

  /// Cashback earned and missed in the month containing [anyDay].
  Future<MonthReview> monthReview(CalDate anyDay) async => buildMonthReviewData(
    db,
    anyDay,
    _today,
    payday: (await payCycle()).payday,
    fx: await fxBook(),
  );

  /// The banner content for a capture outcome that earned something.
  Future<RewardMomentData?> momentFor(IngestOutcome o) async {
    final r = o.reward;
    final id = o.transactionId;
    if (r == null || id == null) return null;
    final tx = await _txById(id);
    final card = (await myCards())
        .where((c) => c.id == r.accountId)
        .firstOrNull;
    if (card == null) return null;
    return RewardMomentData(
      tx: tx,
      card: card,
      earned: _aed(r.earnedValueMinor),
      ratePct: r.ratePct,
      cap: r.capLimitAed == null
          ? null
          : RewardCap(limit: r.capLimitAed!, used: r.capUsedAed ?? 0),
      nudge: r.nudge,
      check: r.check,
    );
  }

  // ---- needs a server ---------------------------------------------------------------------------

  Future<T> _needsServer<T>(
    String what,
    Future<T> Function(PulseRepository s) call,
  ) {
    final s = shared;
    if (s == null) {
      return Future.error(NeedsSignInException(what));
    }
    return call(s);
  }

  Future<T> _orDefault<T>(
    T fallback,
    Future<T> Function(PulseRepository s) call,
  ) async {
    final s = shared;
    if (s == null) return fallback;
    try {
      return await call(s);
    } on Object {
      // Offline, a 401, a bad payload: the on-device ledger still works, so
      // shared features show their empty state instead of an error screen.
      return fallback;
    }
  }

  /// Every group on this phone, including the ones shared with friends (they
  /// sync end to end encrypted; see `docs/SHARING.md`). Nothing comes from
  /// the server in readable form.
  @override
  Future<List<SplitGroup>> splitGroups() async {
    final all = await _splits.groups();
    // Someone else paid and you are in it (you logged it, or a friend did on
    // their phone): your share belongs in your own transactions.
    await _recordOwedShares(all);
    return all;
  }

  @override
  Future<void> syncSharedShares(
    String groupId, {
    Set<String> removedExpenses = const {},
  }) async {
    for (final id in removedExpenses) {
      await (db.delete(
        db.transactions,
      )..where((t) => t.id.equals(splitShareTxId(id)))).go();
    }
    if (await _splits.hasGroup(groupId)) {
      await _recordOwedShares([await _splits.group(groupId)]);
    }
  }

  /// Adds a transaction for your share of every expense someone else paid,
  /// once. The id comes from the expense, so reloading never doubles it, and a
  /// share you deleted stays deleted.
  Future<void> _recordOwedShares(List<SplitGroup> groups) async {
    for (final g in groups) {
      for (final e in g.expenses) {
        if (e.paidBy == 'me') continue;
        final share = shareOf(e, 'me');
        if (share <= 0) continue;
        final id = splitShareTxId(e.id);
        final exists = await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        if (exists != null) {
          // The split was changed (here or on a friend's phone): my share
          // follows. One I deleted stays deleted.
          // In the group's currency (#632): a group put in another currency
          // moves my share with it.
          final minor = (share * 100).round();
          if (exists.deletedAt == null &&
              (exists.amountMinor != minor || exists.currency != g.currency)) {
            await (db.update(
              db.transactions,
            )..where((t) => t.id.equals(id))).write(
              TransactionsCompanion(
                amountMinor: Value(minor),
                currency: Value(g.currency),
              ),
            );
          }
          continue;
        }
        final payer = g.member(e.paidBy)?.name ?? 'someone';
        final acct = await _cashAccount();
        final catId = await _categoryId(SpendCategory.other);
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                id: id,
                accountId: acct.id,
                amountMinor: (share * 100).round(),
                currency: Value(g.currency),
                direction: 'debit',
                categoryId: Value(catId),
                merchantRaw: Value(e.title),
                merchantNormalized: Value(e.title),
                notes: Value('Your share of ${g.name}, paid by $payer'),
                postedAt: e.date.toUtc(),
                source: 'manual',
                sources: const Value('["manual"]'),
                reviewed: const Value(true),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    }
  }

  // ---- people you split with ------------------------------------------------

  @override
  Future<List<Friend>> splitFriends() => _splits.people();

  @override
  Future<Friend> addSplitFriend(String name, {String? phone}) =>
      _splits.findOrAddPerson(name, phone: phone);

  @override
  Future<void> renameSplitFriend(String personId, String name) =>
      _splits.renamePerson(personId, name);

  @override
  Future<SplitGroup> directSplitWith(List<String> personIds) async =>
      _splits.directGroupFor(personIds, currency: await _home());

  @override
  Future<Member> addFriendToGroup(String groupId, String personId) async {
    final g = await _splits.group(groupId);
    final there = g.members.where((m) => m.personId == personId).firstOrNull;
    if (there != null) return there;
    final f = (await _splits.people()).firstWhere((p) => p.id == personId);
    return _splits.addMember(
      groupId,
      name: f.name,
      phone: f.phone,
      personId: f.id,
    );
  }

  @override
  Future<SplitGroup> createSplitGroup({
    required String name,
    String emoji = '👥',
    List<NewGroupMember> members = const [],
    String? currency,
  }) async {
    // Always on this phone. A group never goes to the server in readable
    // form (names, phone numbers, amounts): on-device first. Sharing a group
    // with a friend who uses Pulse will go through the end-to-end encrypted
    // relay the household uses, never as plain rows.
    return _splits.createGroup(
      name: name,
      emoji: emoji,
      members: members,
      // In the home currency unless another was picked (#632).
      currency: currency ?? await _home(),
    );
  }

  @override
  Future<GroupAmounts> setSplitGroupCurrency(
    String groupId,
    String currency, {
    bool convert = false,
  }) async {
    final g = await _splits.group(groupId);
    final to = splitCurrencyOf(currency);
    double? rate;
    if (convert && g.currency != to) {
      rate = (await fxBook()).fxTo(g.currency, to);
      if (rate == null) {
        throw ApiException(
          message:
              'There is no rate from ${g.currency} to $to yet. Try again '
              'once prices have loaded.',
          code: 'no_rate',
        );
      }
    }
    final before = await _splits.setGroupCurrency(groupId, to, rate: rate);
    await _recordOwedShares([await _splits.group(groupId)]);
    return before;
  }

  @override
  Future<void> restoreSplitGroupAmounts(GroupAmounts amounts) async {
    await _splits.restoreGroupAmounts(amounts);
    await _recordOwedShares([await _splits.group(amounts.groupId)]);
  }

  @override
  Future<SplitExpense> addSplitExpense(
    String groupId,
    SplitExpense expense,
  ) async {
    if (await _splits.hasGroup(groupId)) {
      final saved = await _splits.addExpense(
        groupId,
        await _intoGroupCurrency(groupId, expense),
      );
      if (saved.paidBy != 'me') {
        await _recordOwedShares([await _splits.group(groupId)]);
      }
      return saved;
    }
    return _needsServer(
      'Splitting with others',
      (s) => s.addSplitExpense(groupId, expense),
    );
  }

  /// [e] in its group's currency (#632). A split of one of my payments that
  /// came in the payment's currency (a one-tap split, Ask Pulse, voice) is
  /// converted at the payment's own rate when it carries both figures, else
  /// at today's cached rate, and keeps what was paid as its original. One
  /// that is already converted, or typed with no payment, is kept as it is.
  Future<SplitExpense> _intoGroupCurrency(
    String groupId,
    SplitExpense e,
  ) async {
    final txId = e.transactionId;
    if (e.converted || txId == null) return e;
    final g = await _splits.group(groupId);
    final stored = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(txId))).getSingleOrNull();
    if (stored == null) return e;
    final loaded = (await _inAed([stored])).single;
    // The figures this payment carries, in each of its currencies.
    final known = <String, double>{
      stored.currency: _aed(stored.amountMinor),
      loaded.currency: _aed(loaded.amountMinor),
    };
    // Which of them the split was made in: the one its amount matches, else
    // the payment as the app shows it.
    final from =
        known.entries
            .where((k) => (k.value - e.amount).abs() < 0.005)
            .firstOrNull
            ?.key ??
        loaded.currency;
    if (from == g.currency) return e;
    final have = known[from], want = known[g.currency];
    final rate = have != null && want != null && have > 0
        ? want / have
        : (await fxBook()).fxTo(from, g.currency);
    if (rate == null) {
      throw ApiException(
        message:
            'There is no rate from $from to ${g.currency} yet, so this '
            'cannot go in ${g.title}. Try again once prices have loaded.',
        code: 'no_rate',
      );
    }
    return inGroupCurrency(e, from: from, to: g.currency, rate: rate);
  }

  @override
  Future<Member> addMember(
    String groupId, {
    required String name,
    String? phone,
  }) async {
    if (await _splits.hasGroup(groupId))
      return _splits.addMember(groupId, name: name, phone: phone);
    return _needsServer(
      'Splitting with others',
      (s) => s.addMember(groupId, name: name, phone: phone),
    );
  }

  @override
  Future<Set<String>> matchContacts(List<String> phoneHashes) =>
      _orDefault(<String>{}, (s) => s.matchContacts(phoneHashes));

  @override
  Future<SettlementRecord> markSettlementPaid(
    String groupId, {
    required String from,
    required String to,
    required double amount,
  }) async {
    if (await _splits.hasGroup(groupId))
      return _splits.markPaid(groupId, from: from, to: to, amount: amount);
    return _needsServer(
      'Settling up',
      (s) => s.markSettlementPaid(groupId, from: from, to: to, amount: amount),
    );
  }

  @override
  Future<SettlementRecord> confirmSettlement(
    String groupId,
    String settlementId,
  ) async {
    if (await _splits.hasGroup(groupId))
      return _splits.confirm(groupId, settlementId);
    return _needsServer(
      'Settling up',
      (s) => s.confirmSettlement(groupId, settlementId),
    );
  }

  @override
  Future<void> undoSettlement(String groupId, String settlementId) async {
    if (await _splits.hasGroup(groupId))
      return _splits.undo(groupId, settlementId);
    return _needsServer(
      'Settling up',
      (s) => s.undoSettlement(groupId, settlementId),
    );
  }

  Future<void> _ownGroup(String groupId) async {
    if (!await _splits.hasGroup(groupId)) {
      throw const ApiException(
        message: 'That group is not on this phone any more.',
        code: 'not_found',
      );
    }
  }

  static ApiException _invalid(Object e) => ApiException(
    message: e is ArgumentError ? '${e.message}' : 'That did not work.',
    code: 'invalid',
  );

  @override
  Future<void> updateSplitGroup(
    String groupId, {
    required String name,
    required String emoji,
  }) async {
    await _ownGroup(groupId);
    try {
      await _splits.updateGroup(groupId, name: name, emoji: emoji);
    } on ArgumentError catch (e) {
      throw _invalid(e);
    }
  }

  @override
  Future<void> deleteSplitGroup(String groupId) async {
    await _ownGroup(groupId);
    // A shared group's log would carry the deletion to everyone's phone.
    if (await SplitShareConfigStore(db).get(groupId) != null) {
      throw const ApiException(
        message:
            'This group is shared with friends, so it stays. You can rename '
            'it or settle up instead.',
        code: 'group_shared',
      );
    }
    await _splits.deleteGroup(groupId);
  }

  @override
  Future<void> restoreSplitGroup(String groupId) =>
      _splits.restoreGroup(groupId);

  @override
  Future<void> leaveSplitGroup(String groupId) async {
    await _ownGroup(groupId);
    await _splits.deleteGroup(groupId);
  }

  @override
  Future<void> renameSplitMember(
    String groupId,
    String memberId,
    String name,
  ) async {
    await _ownGroup(groupId);
    try {
      await _splits.renameMember(groupId, memberId, name);
    } on ArgumentError catch (e) {
      throw _invalid(e);
    }
  }

  @override
  Future<void> removeSplitMember(String groupId, String memberId) async {
    await _ownGroup(groupId);
    if (memberId == 'me') {
      throw const ApiException(
        message: 'You are in every group you have.',
        code: 'invalid',
      );
    }
    final g = await _splits.group(groupId);
    final m = g.member(memberId);
    if (m == null) return;
    if (m.onPulse) {
      throw ApiException(
        message: '${m.name} joined on their own phone, so they stay.',
        code: 'member_joined',
      );
    }
    final balance = groupBalances(g)[memberId] ?? 0;
    if (balance.abs() >= 0.005) {
      throw ApiException(
        message:
            '${m.name} is not settled up yet. Settle up first, then remove '
            'them.',
        code: 'member_unsettled',
      );
    }
    final uses = await _splits.memberUses(groupId, memberId);
    if (uses > 0) {
      throw ApiException(
        message:
            '${m.name} is in $uses past ${uses == 1 ? 'entry' : 'entries'}, '
            'so they stay and the history still adds up.',
        code: 'member_in_history',
      );
    }
    await _splits.removeMember(groupId, memberId);
  }

  @override
  Future<List<Statement>> statements() {
    final svc = statementService;
    return svc != null
        ? svc.statements()
        : _orDefault(const [], (s) => s.statements());
  }

  @override
  Future<Reconciliation> reconciliation(String statementId) {
    final svc = statementService;
    return svc != null
        ? svc.reconciliation(statementId)
        : _needsServer('Statements', (s) => s.reconciliation(statementId));
  }

  @override
  Future<void> keepCapturedTransaction(String txId, {bool keep = true}) async {
    final svc = statementService;
    if (svc != null) await svc.keepCaptured(txId, keep: keep);
  }

  @override
  Future<void> undoStatementMerge({
    required String capturedId,
    required String statementRowId,
    required int previousAmountMinor,
  }) async {
    final svc = statementService;
    if (svc != null) {
      await svc.undoMerge(
        capturedId: capturedId,
        statementRowId: statementRowId,
        previousAmountMinor: previousAmountMinor,
      );
    }
  }

  @override
  Future<void> mergeStatementDuplicate({
    required String capturedId,
    required String statementRowId,
  }) async {
    final svc = statementService;
    if (svc != null) {
      await svc.mergeDuplicate(
        capturedId: capturedId,
        statementRowId: statementRowId,
      );
    }
  }

  @override
  Future<UploadResult> uploadStatement({
    required Uint8List bytes,
    required String filename,
    String? institution,
  }) async {
    final svc = statementService;
    // Statements are read on this phone and never sent to a server, so a
    // statement PDF and its password stay here.
    if (svc == null) {
      throw const ApiException(
        message:
            'Statements are read on your phone. Open Pulse there to add one.',
        code: 'statement_local_only',
      );
    }
    final r = await svc.upload(
      bytes: bytes,
      filename: filename,
      institution: institution,
    );
    return UploadResult(id: r.id, duplicate: r.duplicate);
  }

  @override
  Future<void> reprocessStatement(String statementId) {
    final svc = statementService;
    return svc != null
        ? svc.reprocess(statementId)
        : _needsServer('Statements', (s) => s.reprocessStatement(statementId));
  }

  @override
  Future<Uri?> startGmailConnect() =>
      _needsServer('Gmail', (s) => s.startGmailConnect());

  @override
  Future<List<EmailConnection>> emailConnections() =>
      _orDefault(const [], (s) => s.emailConnections());

  @override
  Future<void> disconnectEmail(String connectionId) =>
      _needsServer('Gmail', (s) => s.disconnectEmail(connectionId));

  @override
  Future<GmailAccess?> gmailAccess(String connectionId) =>
      _needsServer('Gmail', (s) => s.gmailAccess(connectionId));

  @override
  Future<Household> household() async {
    final b = await budgetOverview();
    return Household('Household', [
      FamilyMember(
        id: 'me',
        name: 'You',
        relation: 'You',
        sharing: SharingLevel.totals,
        isYou: true,
        spent: b.spent,
        budget: b.planned,
      ),
    ]);
  }

  @override
  Future<FamilyMember> inviteFamilyMember({
    required String name,
    required String phone,
    required String relation,
  }) => _needsServer(
    'Family sharing',
    (s) => s.inviteFamilyMember(name: name, phone: phone, relation: relation),
  );

  @override
  Future<void> setSharing(String memberId, SharingLevel level) =>
      _needsServer('Family sharing', (s) => s.setSharing(memberId, level));
}

/// Everything the reward banner needs for one capture.
class RewardMomentData {
  const RewardMomentData({
    required this.tx,
    required this.card,
    required this.earned,
    required this.ratePct,
    this.cap,
    this.nudge,
    this.check,
  });
  final Transaction tx;
  final CreditCard card;
  final double earned, ratePct;
  final RewardCap? cap;
  final String? nudge;
  final CardCheck? check;
}

/// The home currency (when it is not AED) and the rates to reach it (#579).
class _HomeFx {
  const _HomeFx(this.code, this.book);
  final String code;
  final PriceBook book;
}
