import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/cap_tracker.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/merchants.dart';
import '../../core/engine/next_best.dart' show LedgerSpend;
import '../../core/engine/remittance.dart' show remittanceTag;
import '../../core/engine/rewards.dart';
import '../../core/engine/prices.dart' show PriceBook;
import 'database.dart';
import 'fx_rows.dart';
import 'own_transfers_store.dart';

/// A card the user owns: the wallet entry, its account and the catalog
/// product whose reward rules apply.
class OwnedCard {
  OwnedCard(this.user, this.account, this.catalog, this.spec, this.order);
  final UserCardRow user;
  final AccountRow account;
  final CatalogCardRow catalog;
  final CardSpec spec;
  final int order;

  String get title => '${catalog.issuer} ${catalog.name}';

  /// The currency the card bills in: caps, cycles, fee waivers and card value
  /// are all worked out and shown in it, never in the home currency. The
  /// catalog's `currency` (an Indian card says INR) wins, because a card added
  /// from the catalog keeps the account's AED default; else the account's.
  String get currency => cardBillingCurrency(catalog, account);
}

/// The billing currency the catalog itself states for a card, or null when it
/// says nothing (a UAE card).
String? catalogCurrency(CatalogCardRow catalog) {
  for (final raw in [catalog.rewardStructure, catalog.perks]) {
    try {
      final c = (jsonDecode(raw) as Map)['currency'];
      if (c is String && c.trim().length == 3) return c.trim().toUpperCase();
    } on Object {
      // Not JSON: nothing stated.
    }
  }
  return null;
}

/// See [OwnedCard.currency].
String cardBillingCurrency(CatalogCardRow catalog, AccountRow account) {
  final own = catalogCurrency(catalog);
  if (own != null) return own;
  final a = account.currency.trim().toUpperCase();
  return a.length == 3 ? a : 'AED';
}

/// The billing currency most of [cards] share (AED on a tie, and for no
/// cards). Engines that compare cards with each other (missed cashback, the
/// monthly review) compare only cards billed in one currency.
String dominantCardCurrency(Iterable<OwnedCard> cards) {
  final n = <String, int>{};
  for (final c in cards) {
    n[c.currency] = (n[c.currency] ?? 0) + 1;
  }
  if (n.isEmpty) return 'AED';
  final sorted = n.entries.toList()
    ..sort((a, b) {
      final d = b.value.compareTo(a.value);
      if (d != 0) return d;
      return (a.key == 'AED' ? 0 : 1).compareTo(b.key == 'AED' ? 0 : 1);
    });
  return sorted.first.key;
}

/// Category slug used by reward rules for [categoryId] (custom ids count as
/// `other`).
String rewardSlug(String? categoryId) =>
    (categoryId == null || categoryId.startsWith('c_')) ? 'other' : categoryId;

/// [rewardSlug] for comparing cards: money sent abroad and moves between own
/// accounts read as a transfer whatever category they are filed under, so no
/// card is suggested for them (see `isCardPurchase`).
String choiceSlug(TxRow t) =>
    t.tags.contains('"$remittanceTag"') || isOwnTransfer(t)
    ? 'transfer'
    : rewardSlug(t.categoryId);

/// Every non-deleted user card with a usable catalog entry, oldest first.
///
/// Ordered by rowid (insertion order), not createdAt: createdAt has
/// one-second resolution, so cards added in the same second tied and
/// fell back to random id order — the wallet stack shuffled between
/// launches (and flaked the golden screenshots, #456).
Future<List<OwnedCard>> loadOwnedCards(PulseDatabase db) async {
  final users =
      await (db.select(db.userCards)
            ..where((u) => u.deletedAt.isNull() & u.accountId.isNotNull())
            ..orderBy([
              (_) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
            ]))
          .get();
  final out = <OwnedCard>[];
  for (final u in users) {
    final acct =
        await (db.select(db.accounts)
              ..where((a) => a.id.equals(u.accountId!) & a.deletedAt.isNull()))
            .getSingleOrNull();
    final cat = await (db.select(
      db.catalogCards,
    )..where((c) => c.id.equals(u.catalogCardId))).getSingleOrNull();
    if (acct == null || cat == null) continue;
    try {
      final spec = parseStructure(
        Map<String, Object?>.from(jsonDecode(cat.rewardStructure) as Map),
      );
      out.add(OwnedCard(u, acct, cat, spec, out.length));
    } on Object {
      continue;
    }
  }
  return out;
}

/// Setting key: JSON list of catalog card ids whose caps are NOT shared
/// between cards of the same product in the wallet.
const capSeparateKey = 'caps.separate_catalogs';

Future<Set<String>> separateCapCatalogs(PulseDatabase db) async {
  try {
    final raw = await db.setting(capSeparateKey);
    if (raw == null) return {};
    return {for (final x in jsonDecode(raw) as List) '$x'};
  } on Object {
    return {};
  }
}

Future<void> setCapShared(
  PulseDatabase db,
  String catalogId,
  bool shared,
) async {
  final cur = await separateCapCatalogs(db);
  shared ? cur.remove(catalogId) : cur.add(catalogId);
  await db.putSetting(capSeparateKey, jsonEncode(cur.toList()..sort()));
}

/// Setting key: JSON list of catalog card ids the user's household partner
/// holds a supplementary card of (their spend on it joins this card's cap).
const capPartnerKey = 'caps.partner_catalogs';

Future<Set<String>> partnerCapCatalogs(PulseDatabase db) async {
  try {
    final raw = await db.setting(capPartnerKey);
    if (raw == null) return {};
    return {for (final x in jsonDecode(raw) as List) '$x'};
  } on Object {
    return {};
  }
}

Future<void> setPartnerHolds(
  PulseDatabase db,
  String catalogId,
  bool holds,
) async {
  final cur = await partnerCapCatalogs(db);
  holds ? cur.add(catalogId) : cur.remove(catalogId);
  await db.putSetting(capPartnerKey, jsonEncode(cur.toList()..sort()));
}

/// A household partner's card spend on one product, as the household log
/// shares it (category and merchant, never card digits).
class PartnerSpend {
  const PartnerSpend({
    required this.at,
    required this.amountMinor,
    this.categoryId,
    this.merchant = '',
    this.id,
    this.currency = 'AED',
  });

  /// The household log's row id. A row this phone shared (a payment on the
  /// user's own card tagged to the partner) keeps the local transaction id.
  final String? id;
  final DateTime at;
  final int amountMinor;
  final String? categoryId;
  final String merchant;

  /// What the partner's row is in. Only spend in the card's own billing
  /// currency joins its cap (the household log keeps the original amount).
  final String currency;
}

/// Where partner spend comes from; set once at app start from the household.
/// Null (the default, and in tests) means no partner spend.
typedef PartnerSpendSource = Future<List<PartnerSpend>> Function(
  String catalogId,
);
PartnerSpendSource? partnerSpendSource;

/// Accounts whose spend counts toward [card]'s caps. Partnership mode: a
/// primary card and its supplementary card are two wallet entries of the same
/// catalog product; the issuer pays one cap to the primary's account, so
/// their spend is pooled unless the user turned sharing off for that product.
/// Always contains the card's own account.
Future<Set<String>> capAccountIds(PulseDatabase db, OwnedCard card) async {
  final own = card.account.id;
  if ((await separateCapCatalogs(db)).contains(card.catalog.id)) return {own};
  final rows =
      await (db.select(db.userCards)..where(
            (u) =>
                u.catalogCardId.equals(card.catalog.id) &
                u.deletedAt.isNull() &
                u.accountId.isNotNull(),
          ))
          .get();
  final ids = {for (final r in rows) r.accountId!};
  if (ids.length < 2) return {own};
  final live = await (db.select(
    db.accounts,
  )..where((a) => a.id.isIn(ids.toList()) & a.deletedAt.isNull())).get();
  return {own, for (final a in live) a.id};
}

/// One card's spends in the reward cycle around [today], oldest first, with
/// the cycle's dates and basis (calendar or statement, see [resolveCycle]).
Future<({List<Spend> spends, CalDate start, CalDate end, CycleBasis basis})>
cycleSpends(
  PulseDatabase db,
  OwnedCard card,
  CalDate today, {
  String? excludeTxId,
  PriceBook? fx,
}) async {
  final (from, to, basis) = resolveCycle(
    card.spec,
    today,
    card.account.statementDay,
  );
  final start = atDate(from).subtract(const Duration(hours: 12));
  final end = atDate(to).add(const Duration(hours: 12));
  final accounts = (await capAccountIds(db, card)).toList();
  final rawRows =
      await (db.select(db.transactions)
            ..where(
              (t) =>
                  t.accountId.isIn(accounts) &
                  t.deletedAt.isNull() &
                  t.direction.equals('debit') &
                  t.postedAt.isBiggerOrEqualValue(start) &
                  t.postedAt.isSmallerThanValue(end),
            )
            ..orderBy([
              (t) => OrderingTerm.asc(t.postedAt),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .get();
  // Caps run in the card's billing currency. A purchase in another currency
  // counts at its value in that currency, as the bank counts it: the billed
  // amount when the alert or statement gave it, else the rate (approximate).
  final rows = rowsInCurrency(rawRows, card.currency, fx, onlyTarget: true);
  final dated = <(DateTime, Spend)>[
    for (final t in rows)
      if (t.id != excludeTxId)
        (
          t.postedAt,
          Spend(
            t.amountMinor,
            rewardSlug(rewardCategoryId(t)),
            merchantKey(t.merchantNormalized ?? t.merchantRaw),
          ),
        ),
  ];
  // Partnership mode: the partner's supplementary card, from the household.
  final src = partnerSpendSource;
  if (src != null && (await partnerCapCatalogs(db)).contains(card.catalog.id)) {
    try {
      // Each payment counts once. The household log also carries this
      // phone's own rows: a payment on this card that the user tagged to the
      // partner is already in [rows], so it must not come back as the
      // partner's spend. Same id: the very row. Otherwise a row here tagged
      // to someone else, same amount, within 36 hours (each used once).
      final ownIds = {for (final t in rawRows) t.id};
      final tagged = [
        for (final t in rawRows)
          if (t.owner != 'me') t,
      ];
      for (final p in await src(card.catalog.id)) {
        if (p.amountMinor <= 0 ||
            p.currency.toUpperCase() != card.currency ||
            p.at.isBefore(start) ||
            !p.at.isBefore(end)) {
          continue;
        }
        if (p.id != null && ownIds.contains(p.id)) continue;
        final twin = tagged.indexWhere(
          (t) =>
              t.amountMinor == p.amountMinor &&
              t.postedAt.difference(p.at).inMinutes.abs() <= 36 * 60,
        );
        if (twin >= 0) {
          tagged.removeAt(twin);
          continue;
        }
        dated.add((
          p.at,
          Spend(
            p.amountMinor,
            rewardSlug(p.categoryId),
            merchantKey(p.merchant),
          ),
        ));
      }
      dated.sort((a, b) => a.$1.compareTo(b.$1));
    } on Object {
      // Household unavailable: the card's own spend still counts.
    }
  }
  return (
    spends: [for (final d in dated) d.$2],
    start: from,
    end: to,
    basis: basis,
  );
}

/// Reward cycle state of [card]: spends of the cycle around [today], in
/// chronological order. [excludeTxId] leaves one transaction out ("before").
Future<CycleResult> cycleState(
  PulseDatabase db,
  OwnedCard card,
  CalDate today, {
  String? excludeTxId,
  PriceBook? fx,
}) async => computeCycle(
  card.spec,
  (await cycleSpends(db, card, today, excludeTxId: excludeTxId, fx: fx)).spends,
);

/// [cycleState] plus the cycle's total at the current pace, for the card's
/// minimum spend (null when it is too early to tell).
Future<(CycleResult, int?)> cyclePace(
  PulseDatabase db,
  OwnedCard card,
  CalDate today, {
  String? excludeTxId,
  PriceBook? fx,
}) async {
  final cy = await cycleSpends(
    db,
    card,
    today,
    excludeTxId: excludeTxId,
    fx: fx,
  );
  final state = computeCycle(card.spec, cy.spends);
  return (
    state,
    paceSpendMinor(
      spentMinor: state.spendMinor,
      payments: cy.spends.length,
      start: cy.start,
      end: cy.end,
      today: today,
    ),
  );
}

/// Cap status of every owned card for the cycle around [today].
Future<List<CardCapStatus>> capStatuses(
  PulseDatabase db,
  List<OwnedCard> cards,
  CalDate today, {
  PriceBook? fx,
}) async => [
  for (final c in cards)
    await () async {
      final cy = await cycleSpends(db, c, today, fx: fx);
      final group = (await capAccountIds(db, c)).toList()..sort();
      return cardCapStatus(
        sharedWith: group.length > 1 ? group : const [],
        withPartner:
            partnerSpendSource != null &&
            (await partnerCapCatalogs(db)).contains(c.catalog.id),
        cardId: c.account.id,
        catalogId: c.catalog.id,
        title: c.title,
        currency: c.currency,
        spec: c.spec,
        spends: cy.spends,
        cycleStart: cy.start,
        cycleEnd: cy.end,
        basis: cy.basis,
      );
    }(),
];

/// Every expense of the last [months] months in [currency] (AED unless a
/// budget path asks for the home currency, #579), any account, as the
/// forecast's history. Transfers, card payments and fees are not spend.
Future<List<LedgerSpend>> spendHistory(
  PulseDatabase db,
  CalDate today, {
  int months = 7,
  PriceBook? fx,
  String currency = 'AED',
}) async {
  final since = atDate(
    CalDate(today.year, today.month, 1).addDays(-31 * months),
  );
  final rows = rowsInCurrency(
    await (db.select(db.transactions)..where(
          (t) =>
              t.deletedAt.isNull() &
              t.direction.equals('debit') &
              t.excludeFromBudget.equals(false) &
              t.postedAt.isBiggerOrEqualValue(since),
        ))
        .get(),
    currency,
    fx,
    onlyTarget: true,
  );
  const notSpend = {'cc_payment', 'transfer', 'fees', 'savings', 'family'};
  return [
    for (final t in rows)
      if (!notSpend.contains(rewardSlug(t.categoryId)))
        LedgerSpend(
          toDubaiDate(t.postedAt),
          t.amountMinor,
          rewardSlug(t.categoryId),
        ),
  ];
}

/// All owned cards with their current cycle, ready to rank. With
/// [excludeTxId] that transaction is left out ("before this payment").
Future<List<RankableCard>> rankablesFor(
  PulseDatabase db,
  List<OwnedCard> cards,
  CalDate today, {
  String? excludeTxId,
  PriceBook? fx,
}) async => [
  for (final c in cards)
    await cyclePace(db, c, today, excludeTxId: excludeTxId, fx: fx).then(
      (p) => RankableCard(
        id: c.account.id,
        title: c.title,
        spec: c.spec,
        state: p.$1,
        projectedSpendMinor: p.$2,
        createdOrder: c.order,
      ),
    ),
];

Future<List<RankableCard>> rankables(
  PulseDatabase db,
  List<OwnedCard> cards,
  CalDate today,
) => rankablesFor(db, cards, today);
