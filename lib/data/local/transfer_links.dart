/// Links the two sides of money moving between the person's own accounts when
/// the simple same-amount check cannot: across currencies, with a fee taken,
/// or with no "own account" wording on either side (#700, #701, #702, #705).
///
/// Everything is kept in the payment's `tags`, so there is no schema change.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/own_transfers.dart';
import '../../core/engine/owner_name.dart';
import '../../core/engine/prices.dart';
import '../../core/engine/remittance.dart';
import '../../core/engine/transfer_match.dart';
import '../../core/engine/types.dart';
import '../../core/engine/user_edits.dart'
    show editedCategoryTag, userEditedTag;
import '../../core/utils/app_clock.dart';
import 'database.dart';
import 'own_transfers_store.dart';

const _routesKey = 'transfers.routes.v1';
const _relinkKey = 'transfers.relinked.v1';

List<String> _tags(TxRow t) => [
  for (final x in jsonDecode(t.tags) as List) '$x',
];

String? _value(List<String> tags, String prefix) {
  for (final t in tags) {
    if (t.startsWith(prefix)) return t.substring(prefix.length);
  }
  return null;
}

Iterable<String> _values(List<String> tags, String prefix) sync* {
  for (final t in tags) {
    if (t.startsWith(prefix)) yield t.substring(prefix.length);
  }
}

bool _paired(List<String> tags) =>
    _value(tags, linkTagPrefix) != null ||
    _value(tags, mergedTagPrefix) != null ||
    _value(tags, mergedIntoTagPrefix) != null;

/// The full text each payment was read from, where Pulse still has it.
Future<Map<String, String>> _texts(PulseDatabase db, Set<String> ids) async {
  if (ids.isEmpty) return const {};
  final out = <String, StringBuffer>{};
  final rows = await (db.select(
    db.rawIngests,
  )..where((r) => r.transactionId.isIn(ids))).get();
  for (final r in rows) {
    try {
      final p = jsonDecode(r.payload);
      if (p is! Map) continue;
      final b = out.putIfAbsent(r.transactionId!, StringBuffer.new);
      if (p['raw_text'] is String) b.write('${p['raw_text']} \n ');
    } on Object {
      continue;
    }
  }
  return {for (final e in out.entries) e.key: '${e.value}'};
}

/// Confirmed moves between two accounts ("from>to"), so the next one on the
/// same route needs no question.
Future<Set<String>> _routes(PulseDatabase db) async {
  final raw = await db.setting(_routesKey);
  if (raw == null) return {};
  try {
    return {for (final x in jsonDecode(raw) as List) '$x'};
  } on Object {
    return {};
  }
}

Future<void> _learnRoute(PulseDatabase db, TxRow debit, TxRow credit) async {
  final all = await _routes(db);
  if (all.add('${debit.accountId}>${credit.accountId}')) {
    await db.putSetting(_routesKey, jsonEncode(all.toList()..sort()));
  }
}

/// Rates for judging a match on [at]: the market's when it was fetched close
/// to that day, else the built-in stand-in, which can only make Pulse ask.
MoveRate? Function(String, String) _ratesFor(
  List<PriceRow> prices,
  DateTime at,
) {
  final live = <String, double>{'AED': 1};
  for (final row in prices) {
    final m = RegExp(r'^FX_([A-Z]{3})_AED$').firstMatch(row.symbol);
    if (m == null ||
        row.status != 'live' ||
        row.source == 'bundled demo value' ||
        row.price <= 0 ||
        row.fetchedAt.difference(at).abs() > const Duration(days: 10)) {
      continue;
    }
    live[m[1]!] = row.price;
  }
  return (from, to) {
    final a = live[from], b = live[to];
    if (a != null && b != null) return MoveRate(a / b, live: true);
    final v = _stale.fxTo(from, to);
    return v == null ? null : MoveRate(v, live: false);
  };
}

final _stale = bundledPriceBook();

/// Loaded once per run: the accounts, categories and rates a match needs.
class _Context {
  _Context(this.accounts, this.kinds, this.catId, this.routes, this.owner);
  final Map<String, AccountRow> accounts;

  /// Category id to its kind (expense, income, transfer) and slug.
  final Map<String, ({String kind, String? slug})> kinds;

  /// The category own transfers are filed under.
  final String? catId;
  final Set<String> routes;

  /// The person's own name, as their banks write it.
  final List<String> owner;

  static Future<_Context> load(PulseDatabase db) async {
    final accts = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    final cats = await db.select(db.categories).get();
    return _Context(
      {for (final a in accts) a.id: a},
      {for (final c in cats) c.id: (kind: c.kind, slug: c.slug)},
      cats
          .where((c) => c.slug == OwnTransferKind.ownAccount.categorySlug)
          .firstOrNull
          ?.id,
      await _routes(db),
      await ownerNames(db),
    );
  }

  bool isCard(String accountId) {
    final a = accounts[accountId];
    return a == null ||
        a.type == 'credit_card' ||
        (a.type == 'unconfirmed' && !a.name.startsWith('Account ending'));
  }

  bool isCash(String accountId) => accounts[accountId]?.type == 'cash';
}

MoveLine _line(TxRow t, _Context c, String? text) {
  final tags = _tags(t);
  final cat = t.categoryId == null ? null : c.kinds[t.categoryId];
  return MoveLine(
    id: t.id,
    accountId: t.accountId,
    direction: Direction.tryParse(t.direction) ?? Direction.debit,
    amountMinor: t.amountMinor,
    currency: t.currency,
    at: t.postedAt,
    text: '${t.merchantRaw ?? ''} ${text ?? ''}'.trim(),
    last4: c.accounts[t.accountId]?.last4,
    isCard: c.isCard(t.accountId),
    // Filed under a shop, or money back from one. "Other" and no category
    // say nothing.
    isShop:
        tags.contains('refund') ||
        (cat?.kind == 'expense' &&
            cat?.slug != 'other' &&
            !tags.contains(remittanceTag)),
    isPay: cat?.slug == 'salary',
    isOwnFlagged:
        tags.contains(ownAccountTag) ||
        c.owner.any((n) => otherEndIs(text ?? '', n)),
    bank: c.accounts[t.accountId]?.institution,
    dateOnly: t.source == 'statement',
  );
}

/// True when the person has already said what this line is.
bool _decided(TxRow t, List<String> tags) =>
    tags.contains(notTransferTag) ||
    tags.contains(editedCategoryTag) ||
    tags.contains(userEditedTag) ||
    tags.contains(cardBillTag) ||
    tags.contains('pending_hold') ||
    t.source == 'manual';

/// Looks for the other side of [txId] on the person's other accounts and
/// links it when the messages prove it, or leaves a question when it is only
/// likely. Returns true when it linked.
Future<bool> linkAcrossAccounts(
  PulseDatabase db,
  String txId, {
  String? text,
}) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null || t.deletedAt != null) return false;
  final c = await _Context.load(db);
  return _link(db, t, c, text: text);
}

/// Every open bank payment of a stretch of history with its words and rates,
/// read once: looking each one up on its own took half a minute for 10,000.
class _Pool {
  _Pool(this.db, this.rows, this.texts, this.prices);
  final PulseDatabase db;

  /// Oldest first.
  final List<TxRow> rows;
  final Map<String, String> texts;
  final List<PriceRow> prices;

  static Future<_Pool> load(
    PulseDatabase db,
    Set<String> banks,
    DateTime since,
  ) async {
    final rows =
        await (db.select(db.transactions)
              ..where(
                (x) =>
                    x.deletedAt.isNull() &
                    x.accountId.isIn(banks) &
                    x.postedAt.isBiggerOrEqualValue(since),
              )
              ..orderBy([(x) => OrderingTerm.asc(x.postedAt)]))
            .get();
    final texts = <String, String>{};
    final ids = [for (final r in rows) r.id];
    for (var i = 0; i < ids.length; i += 500) {
      final end = i + 500 > ids.length ? ids.length : i + 500;
      texts.addAll(await _texts(db, ids.sublist(i, end).toSet()));
    }
    return _Pool(db, rows, texts, await db.select(db.priceCache).get());
  }

  List<TxRow> between(DateTime a, DateTime b) {
    var lo = 0, hi = rows.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      rows[mid].postedAt.isBefore(a) ? lo = mid + 1 : hi = mid;
    }
    return [
      for (var i = lo; i < rows.length && !rows[i].postedAt.isAfter(b); i++)
        rows[i],
    ];
  }

  /// After a link or a question was written.
  Future<void> refresh(Set<String> ids) async {
    final now = {
      for (final r in await (db.select(
        db.transactions,
      )..where((x) => x.id.isIn(ids))).get())
        r.id: r,
    };
    for (var i = 0; i < rows.length; i++) {
      final r = now[rows[i].id];
      if (r != null) rows[i] = r;
    }
  }
}

Future<bool> _link(
  PulseDatabase db,
  TxRow t,
  _Context c, {
  String? text,
  _Pool? pool,
}) async {
  final mine = _tags(t);
  if (_paired(mine) || _decided(t, mine)) return false;
  if (c.isCard(t.accountId) || c.isCash(t.accountId)) return false;
  final span = crossBorderWindow + const Duration(days: 1);
  final rates = _ratesFor(
    pool?.prices ?? await db.select(db.priceCache).get(),
    t.postedAt,
  );
  final near = pool != null
      ? [
          for (final x in pool.between(
            t.postedAt.subtract(span),
            t.postedAt.add(span),
          ))
            if (x.accountId != t.accountId &&
                x.direction != t.direction &&
                (t.direction == 'debit'
                    ? amountsCouldFit(
                        t.amountMinor,
                        x.amountMinor,
                        t.currency == x.currency
                            ? null
                            : rates(t.currency, x.currency),
                        cross: t.currency != x.currency,
                      )
                    : amountsCouldFit(
                        x.amountMinor,
                        t.amountMinor,
                        t.currency == x.currency
                            ? null
                            : rates(x.currency, t.currency),
                        cross: t.currency != x.currency,
                      )))
              x,
        ]
      : await (db.select(db.transactions)..where(
              (x) =>
                  x.deletedAt.isNull() &
                  x.id.equals(t.id).not() &
                  x.accountId.equals(t.accountId).not() &
                  x.direction.equals(t.direction).not() &
                  x.postedAt.isBetweenValues(
                    t.postedAt.subtract(span),
                    t.postedAt.add(span),
                  ),
            ))
            .get();
  final refused = _values(mine, notLinkTagPrefix).toSet();
  final open = [
    for (final n in near)
      if (_tags(n) case final tags
          when !_paired(tags) &&
              !_decided(n, tags) &&
              !refused.contains(n.id) &&
              !tags.contains('$notLinkTagPrefix${t.id}') &&
              !c.isCard(n.accountId) &&
              !c.isCash(n.accountId))
        n,
  ];
  if (open.isEmpty) return false;
  final texts =
      pool?.texts ?? await _texts(db, {t.id, for (final n in open) n.id});
  final hit = pickOtherSide(
    _line(t, c, text ?? texts[t.id]),
    [for (final n in open) _line(n, c, texts[n.id])],
    rateFor: rates,
    knownRoute: (a, b) => c.routes.contains('$a>$b'),
  );
  if (hit == null) return false;
  final other = open.firstWhere((n) => n.id == hit.line.id);
  final iAmDebit = t.direction == 'debit';
  final debit = iAmDebit ? t : other, credit = iAmDebit ? other : t;
  // Not on Pulse's word alone: an account it only guessed from digits, or
  // history the person has already looked through.
  bool guessed(TxRow x) => c.accounts[x.accountId]?.type == 'unconfirmed';
  final askFirst =
      (hit.match.rank < 3 && (guessed(debit) || guessed(credit))) ||
      (pool != null && (debit.reviewed || credit.reviewed));
  if (hit.match.fit == TransferFit.sure && !askFirst) {
    final done = await linkPair(
      db,
      debit,
      credit,
      match: hit.match,
      catId: c.catId,
    );
    await pool?.refresh({debit.id, credit.id});
    // Both banks wrote about one payment, under one reference, and both name
    // who is at the other end: that is the person (#702).
    if (done && pool == null) {
      final name = sameNameBothEnds(
        (iAmDebit ? text : null) ?? texts[debit.id],
        (iAmDebit ? null : text) ?? texts[credit.id],
      );
      if (name != null) await learnOwner(db, name);
    }
    return done;
  }
  // Only a question: totals stay exactly as they are until it is answered.
  await _setMaybe(db, debit, credit);
  await pool?.refresh({
    debit.id,
    credit.id,
    ..._values(_tags(debit), maybeLinkTagPrefix),
    ..._values(_tags(credit), maybeLinkTagPrefix),
  });
  return false;
}

Future<void> _setMaybe(PulseDatabase db, TxRow debit, TxRow credit) async {
  // One open question per line, the newest candidate being the best fit.
  await _clearMaybe(db, [debit, credit]);
  for (final (row, other) in [(debit, credit), (credit, debit)]) {
    final now = await (db.select(
      db.transactions,
    )..where((x) => x.id.equals(row.id))).getSingle();
    final tags = _tags(now)..add('$maybeLinkTagPrefix${other.id}');
    await _writeTags(db, row.id, tags);
  }
}

Future<void> _writeTags(PulseDatabase db, String id, List<String> tags) =>
    (db.update(db.transactions)..where((r) => r.id.equals(id))).write(
      TransactionsCompanion(tags: Value(jsonEncode(tags.toSet().toList()))),
    );

/// Takes open questions off [rows] and off whatever they pointed at.
Future<void> _clearMaybe(PulseDatabase db, List<TxRow> rows) async {
  final ids = {
    for (final r in rows) ...[r.id, ..._values(_tags(r), maybeLinkTagPrefix)],
  };
  final own = {for (final r in rows) r.id};
  final all = await (db.select(
    db.transactions,
  )..where((x) => x.id.isIn(ids))).get();
  for (final x in all) {
    final tags = _tags(x);
    final before = tags.length;
    tags.removeWhere(
      (s) =>
          s.startsWith(maybeLinkTagPrefix) &&
          (own.contains(x.id) ||
              own.contains(s.substring(maybeLinkTagPrefix.length))),
    );
    if (tags.length != before) await _writeTags(db, x.id, tags);
  }
}

/// Makes [debit] and [credit] one movement: out of spending and income, filed
/// as a transfer, each knowing the other side. [asked] when the person
/// already said yes.
Future<bool> linkPair(
  PulseDatabase db,
  TxRow debit,
  TxRow credit, {
  required TransferMatch match,
  String? catId,
  bool asked = false,
}) => db.transaction(() async {
  final rows = await (db.select(
    db.transactions,
  )..where((x) => x.id.isIn([debit.id, credit.id]))).get();
  final d = rows.firstWhere((r) => r.id == debit.id);
  final k = rows.firstWhere((r) => r.id == credit.id);
  // Things may have moved on since this pair was picked: another link, an
  // edit, a delete. The person's word and the newer link win.
  bool open(TxRow x) {
    final tags = _tags(x);
    return x.deletedAt == null &&
        !_paired(tags) &&
        (asked || !_decided(x, tags));
  }

  final refused =
      _tags(d).contains('$notLinkTagPrefix${k.id}') ||
      _tags(k).contains('$notLinkTagPrefix${d.id}');
  if (!open(d) || !open(k) || (refused && !asked)) return false;
  await _clearMaybe(db, [d, k]);
  final cross = d.currency != k.currency;
  for (final (row, other) in [(d, k), (k, d)]) {
    final tags = _tags(row)
      ..removeWhere((s) => s.startsWith(maybeLinkTagPrefix));
    tags.add(_snapshot(row, tags));
    // What it was before, so "that was spending" can put it back. A line
    // already seen as a movement keeps what it had.
    if (_value(tags, origCategoryTagPrefix) == null) {
      tags.add('$origCategoryTagPrefix${row.categoryId ?? ''}');
    }
    tags
      ..removeWhere((s) => s.startsWith(linkTagPrefix))
      ..addAll([
        ownTransferTag,
        ownAccountTag,
        '$linkTagPrefix${other.id}',
        if (match.feeMinor != null) '$moveFeeTagPrefix${match.feeMinor}',
      ]);
    // Dirhams sent abroad stay in the tracker of money sent home, now with
    // what really arrived.
    if (cross && identical(row, d) && row.currency == 'AED') {
      tags.removeWhere(
        (s) => s.startsWith(remDestPrefix) || s.startsWith(remCurrencyPrefix),
      );
      if (_value(tags, remProviderPrefix) == null) {
        tags.add('$remProviderPrefix${otherRemitProvider.id}');
      }
      tags.addAll([
        remittanceTag,
        '$remCurrencyPrefix${k.currency}',
        '$remDestPrefix${k.amountMinor}',
      ]);
    }
    await (db.update(db.transactions)..where((r) => r.id.equals(row.id))).write(
      TransactionsCompanion(
        tags: Value(jsonEncode(tags.toSet().toList())),
        categoryId: Value(catId ?? row.categoryId),
        excludeFromBudget: const Value(true),
        // One question for the pair, on the debit. The credit rides along.
        reviewed: Value(asked || identical(row, k)),
      ),
    );
  }
  if (asked) await _learnRoute(db, d, k);
  return true;
});

String _snapshot(TxRow row, List<String> tags) =>
    '$wasTagPrefix${base64Url.encode(utf8.encode(jsonEncode({
      't': [for (final s in tags)
        if (!s.startsWith(wasTagPrefix)) s],
      'c': row.categoryId,
      'e': row.excludeFromBudget,
      'r': row.reviewed,
    })))}';

/// Puts [row] back exactly as it was before it was linked, with [extra] tags.
/// False when nothing says how that was.
Future<bool> _putBack(
  PulseDatabase db,
  TxRow row, {
  List<String> extra = const [],
}) async {
  final was = _value(_tags(row), wasTagPrefix);
  if (was == null) return false;
  final Map<String, dynamic> m;
  try {
    m = jsonDecode(utf8.decode(base64Url.decode(was))) as Map<String, dynamic>;
  } on Object {
    return false;
  }
  await (db.update(db.transactions)..where((r) => r.id.equals(row.id))).write(
    TransactionsCompanion(
      tags: Value(
        jsonEncode({for (final s in m['t'] as List) '$s', ...extra}.toList()),
      ),
      categoryId: Value(m['c'] as String?),
      excludeFromBudget: Value(m['e'] as bool),
      reviewed: Value(m['r'] as bool),
    ),
  );
  return true;
}

/// [txId] was deleted: the payment it was linked to stands on its own again,
/// counted as it was before, and free to find its real other side.
Future<void> releaseOtherSide(PulseDatabase db, String txId) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null) return;
  final mine = _tags(t);
  if (_value(mine, wasTagPrefix) == null) return;
  final other = _value(mine, linkTagPrefix);
  if (other == null) return;
  final o = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(other))).getSingleOrNull();
  if (o != null && _value(_tags(o), linkTagPrefix) == txId) {
    await _putBack(db, o);
  }
}

/// [txId] came back from being deleted: it is linked again when the other
/// side is still free, and stands on its own when it is not.
Future<void> rejoinOtherSide(PulseDatabase db, String txId) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null || t.deletedAt != null) return;
  final other = _value(_tags(t), linkTagPrefix);
  if (other == null || _value(_tags(t), wasTagPrefix) == null) return;
  final o = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(other))).getSingleOrNull();
  if (o != null && _value(_tags(o), linkTagPrefix) == txId) return;
  await _putBack(db, t);
  if (o == null || o.deletedAt != null || _paired(_tags(o))) return;
  final p = await _pair(db, txId, other);
  if (p == null) return;
  final diff = p.$1.amountMinor - p.$2.amountMinor;
  await linkPair(
    db,
    p.$1,
    p.$2,
    asked: t.reviewed && o.reviewed,
    catId: (await _Context.load(db)).catId,
    match: TransferMatch(
      TransferFit.sure,
      feeMinor: p.$1.currency == p.$2.currency && diff > 0 ? diff : null,
    ),
  );
}

/// [fromId] was folded into [toId] (a statement row and its message): the
/// link moves with it.
Future<void> moveLink(PulseDatabase db, String fromId, String toId) async {
  final rows = {
    for (final r in await (db.select(
      db.transactions,
    )..where((x) => x.id.isIn([fromId, toId]))).get())
      r.id: r,
  };
  final from = rows[fromId], to = rows[toId];
  if (from == null || to == null || from.direction != to.direction) return;
  final other = _value(_tags(from), linkTagPrefix);
  if (other == null || _value(_tags(from), wasTagPrefix) == null) return;
  if (_paired(_tags(to))) return releaseOtherSide(db, fromId);
  final o = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(other))).getSingleOrNull();
  if (o == null || !await _putBack(db, o)) return;
  await _putBack(db, from);
  final p = await _pair(db, toId, other);
  if (p == null) return;
  final diff = p.$1.amountMinor - p.$2.amountMinor;
  await linkPair(
    db,
    p.$1,
    p.$2,
    asked: from.reviewed && o.reviewed,
    catId: (await _Context.load(db)).catId,
    match: TransferMatch(
      TransferFit.sure,
      feeMinor: p.$1.currency == p.$2.currency && diff > 0 ? diff : null,
    ),
  );
}

Future<(TxRow, TxRow)?> _pair(PulseDatabase db, String a, String b) async {
  final rows = await (db.select(
    db.transactions,
  )..where((x) => x.id.isIn([a, b]) & x.deletedAt.isNull())).get();
  final d = rows.where((r) => r.direction == 'debit').firstOrNull;
  final k = rows.where((r) => r.direction == 'credit').firstOrNull;
  return d == null || k == null ? null : (d, k);
}

/// "Same money": the person confirms the pair.
Future<void> confirmMaybePair(PulseDatabase db, String a, String b) async {
  final p = await _pair(db, a, b);
  if (p == null) return;
  final (d, k) = p;
  if (_paired(_tags(d)) || _paired(_tags(k))) return;
  final diff = d.amountMinor - k.amountMinor;
  final c = await _Context.load(db);
  await linkPair(
    db,
    d,
    k,
    asked: true,
    catId: c.catId,
    match: TransferMatch(
      TransferFit.sure,
      feeMinor: d.currency == k.currency && diff > 0 ? diff : null,
    ),
  );
}

/// "Not the same": never asked again for this pair.
Future<void> refuseMaybePair(PulseDatabase db, String a, String b) async {
  final p = await _pair(db, a, b);
  if (p == null) return;
  await db.transaction(() async {
    await _clearMaybe(db, [p.$1, p.$2]);
    for (final (id, other) in [(a, b), (b, a)]) {
      final row = await (db.select(
        db.transactions,
      )..where((x) => x.id.equals(id))).getSingle();
      await _writeTags(db, id, _tags(row)..add('$notLinkTagPrefix$other'));
    }
  });
}

/// Undo of either answer: the question is open again and both lines are as
/// they were.
Future<void> reopenMaybePair(PulseDatabase db, String a, String b) async {
  final p = await _pair(db, a, b);
  if (p == null) return;
  // An answer taken back teaches nothing.
  final routes = await _routes(db);
  if (routes.remove('${p.$1.accountId}>${p.$2.accountId}')) {
    await db.putSetting(_routesKey, jsonEncode(routes.toList()..sort()));
  }
  await db.transaction(() async {
    if (_paired(_tags(p.$1))) {
      final ok = await _putBack(db, p.$1) && await _putBack(db, p.$2);
      if (!ok) await revertOwnTransfer(db, p.$1.id);
    }
    for (final (id, other) in [(a, b), (b, a)]) {
      final row = await (db.select(
        db.transactions,
      )..where((x) => x.id.equals(id))).getSingle();
      final tags = _tags(row)
        ..remove('$notLinkTagPrefix$other')
        ..add('$maybeLinkTagPrefix$other');
      await _writeTags(db, id, tags);
    }
  });
}

/// How far back the pass over existing payments looks.
const relinkSpan = Duration(days: 400);

/// Goes over payments already in the app once after an update, and again
/// whenever [force] is set (an account was added). Adds links and questions
/// only; anything the person decided is left alone (#705). Returns how many
/// pairs it linked.
Future<int> relinkTransfers(PulseDatabase db, {bool force = false}) async {
  if (!force && await db.setting(_relinkKey) != null) return 0;
  final since = AppClock.now().subtract(relinkSpan);
  final c = await _Context.load(db);
  final banks = {
    for (final a in c.accounts.values)
      if (!c.isCard(a.id) && !c.isCash(a.id)) a.id,
  };
  var linked = 0;
  if (banks.length > 1) {
    final pool = await _Pool.load(db, banks, since);
    for (var i = 0; i < pool.rows.length; i++) {
      final d = pool.rows[i];
      if (d.direction != 'debit') continue;
      if (await _link(db, d, c, pool: pool)) linked++;
    }
  }
  await db.putSetting(_relinkKey, '1');
  return linked;
}
