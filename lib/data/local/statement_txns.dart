import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/dedupe.dart' as dd;
import '../../core/engine/indian_banks.dart' show indianBankNamed;
import '../../core/engine/institutions.dart';
import '../../core/engine/own_transfers.dart' show mergedIntoTagPrefix;
import '../../core/engine/receipts/receipt_booking.dart';
import '../../core/engine/receipts/receipt_matcher.dart' show Charge;
import '../../core/engine/salary.dart';
import '../../core/engine/statement_parser.dart';
import '../../core/engine/superapps.dart';
import '../../core/engine/types.dart';
import 'database.dart';
import 'ids.dart';
import 'ingest_pipeline.dart';
import 'own_transfers_store.dart';
import 'remittance_store.dart';

/// What importing a statement's lines did.
class StatementTxnResult {
  const StatementTxnResult({
    this.created = 0,
    this.merged = 0,
    this.skipped = 0,
    this.accountId,
    this.onPlaceholder = false,
  });

  /// Lines no other source had seen: new transactions.
  final int created;

  /// Lines a captured transaction already covered: that row gained the
  /// "statement" source and is now locked to the bank's numbers.
  final int merged;

  /// Lines imported by an earlier statement (overlapping periods, re-reads).
  final int skipped;

  /// The account the lines went to; null only when there were no lines.
  final String? accountId;

  /// Pulse could not tell which card or account the statement is for, so its
  /// payments sit on a placeholder ("Card ending 1234", "Card not known")
  /// until the person adds the card or sets it on a payment. Never a blocker.
  final bool onPlaceholder;

  bool get imported => accountId != null;
  int get total => created + merged + skipped;
}

/// The user's account a statement belongs to: by the card's last four, else
/// by bank and kind when exactly one account fits. Null when it is unclear.
Future<AccountRow?> resolveStatementAccount(
  PulseDatabase db,
  ParsedStatement parsed,
  String? institution,
) async {
  final accts = await (db.select(
    db.accounts,
  )..where((a) => a.deletedAt.isNull())).get();
  String key(String? s) =>
      s == null
      ? ''
      : (institutions.resolveKey(s) ??
            indianBankNamed(s)?.key ??
            normName(s));
  final bank = key(institution ?? parsed.institution);
  bool sameBank(AccountRow a) => bank.isEmpty || key(a.institution) == bank;
  final wantType = parsed.kind == StatementKind.creditCard
      ? 'credit_card'
      : null;

  if (parsed.last4 != null) {
    var c = accts.where((a) => a.last4 == parsed.last4).toList();
    // A real card always wins over a placeholder with the same digits.
    final real = c.where((a) => !IngestPipeline.isAutoCard(a)).toList();
    if (real.isNotEmpty) c = real;
    if (c.length > 1) {
      final narrowed = c.where(sameBank).toList();
      if (narrowed.isNotEmpty) c = narrowed;
    }
    if (c.length == 1) return c.first;
  }
  final c = [
    for (final a in accts)
      // Never an account whose own digits say it is another one.
      if (sameBank(a) &&
          (parsed.last4 == null || a.last4 == null) &&
          (wantType != null
              ? a.type == wantType
              : (a.type == 'bank' || a.type == 'wallet')))
        a,
  ];
  return c.length == 1 ? c.first : null;
}

Future<void> _writeLineLinks(
  PulseDatabase db,
  String statementId,
  Map<int, (String id, String status)> lineTx,
) async {
  for (final e in lineTx.entries) {
    await (db.update(db.statementLines)..where(
          (x) => x.statementId.equals(statementId) & x.lineNo.equals(e.key),
        ))
        .write(
          StatementLinesCompanion(
            transactionId: Value(e.value.$1),
            matchStatus: Value(e.value.$2),
          ),
        );
  }
}

/// Turns a parsed statement's lines into transactions, one row per purchase
/// however many sources saw it:
///
///  * a line a captured transaction (SMS, wallet tap, Shortcut) already covers
///    is merged into that row, which gains the `statement` source and is locked
///    to the bank's figures;
///  * a line nothing has seen becomes a new `statement` row, categorised like
///    any capture, and a later SMS or tap for it merges into that row (see
///    `findStatementTransaction`);
///  * a line imported before (an overlapping statement, a re-read) is skipped.
///
/// Card bill payments and own-account transfers go through the same detection
/// as live capture, so they pair with the other leg and stay out of spending.
Future<StatementTxnResult> importStatementTransactions(
  PulseDatabase db,
  IngestPipeline pipeline, {
  required String statementId,
  required ParsedStatement parsed,
  String? institution,
}) async {
  if (parsed.lines.isEmpty) return const StatementTxnResult();
  final inst = institution ?? parsed.institution;
  // The card the person set for this statement wins; then the one Pulse can
  // tell; else a placeholder, so the payments are never held back waiting
  // for an answer (the card is optional and can be set any time later).
  final stmtRow = await (db.select(
    db.statements,
  )..where((s) => s.id.equals(statementId))).getSingleOrNull();
  AccountRow? account;
  final chosen = stmtRow?.accountId;
  if (chosen != null) {
    account =
        await (db.select(db.accounts)
              ..where((a) => a.id.equals(chosen) & a.deletedAt.isNull()))
            .getSingleOrNull();
  }
  account ??= await resolveStatementAccount(db, parsed, institution);
  var onPlaceholder = false;
  if (account == null) {
    final key = institutions.resolveKey(inst);
    account = await pipeline.statementPlaceholder(
      institution: key == null ? inst : institutions.get(key)?.name ?? inst,
      last4: parsed.last4,
      isAccount: parsed.kind == StatementKind.bankAccount,
      currency: parsed.currency,
    );
    onPlaceholder = true;
  } else {
    onPlaceholder = IngestPipeline.isAutoCard(account);
  }
  final acct = account;
  await (db.update(db.statements)..where((s) => s.id.equals(statementId)))
      .write(StatementsCompanion(accountId: Value(acct.id)));

  // Each line's stable key: the same line in an overlapping statement, or the
  // same statement read twice, is the same key. Identical lines on one day
  // (two coffees) are told apart by their order. The key names the card by
  // the statement's own bank and digits, not by Pulse's account, so a line
  // first placed on a placeholder is still known once it moved to the card.
  // Keys from before this (by account id) are still honoured.
  final bankKey = institutions.resolveKey(inst) ?? normName(inst ?? '');
  final seen = <String, int>{}, seenOld = <String, int>{};
  final keys = <String>[], oldKeys = <String>[];
  for (final l in parsed.lines) {
    final tail =
        '${l.postedOn.toIso()}|${l.direction.name}|'
        '${l.amountMinor}|${normName(l.description)}';
    final base =
        'stmt2|${parsed.kind.name}|$bankKey|${parsed.last4 ?? ''}|$tail';
    final n = seen.update(base, (v) => v + 1, ifAbsent: () => 0);
    keys.add(sha256.convert(utf8.encode('$base|$n')).toString());
    final old = 'stmt|${acct.id}|$tail';
    final o = seenOld.update(old, (v) => v + 1, ifAbsent: () => 0);
    oldKeys.add(sha256.convert(utf8.encode('$old|$o')).toString());
  }
  final earlierRows = {
    for (final r in await (db.select(
      db.rawIngests,
    )..where((r) => r.externalHash.isIn([...keys, ...oldKeys]))).get())
      r.externalHash: r.payload,
  };
  final earlier = <String, String>{
    for (var i = 0; i < keys.length; i++)
      keys[i]: ?(earlierRows[keys[i]] ?? earlierRows[oldKeys[i]]),
  };
  final done = earlier.keys.toSet();
  // Which transaction each line ended up as, kept on the statement line so the
  // reconciliation reads the ledger's own answer instead of guessing again.
  final lineTx = <int, (String id, String status)>{};
  for (var i = 0; i < keys.length; i++) {
    final p = earlier[keys[i]];
    if (p == null) continue;
    try {
      final id = (jsonDecode(p) as Map)['transaction_id'];
      if (id is String) lineTx[i] = (id, 'linked');
    } on Object {
      // An unreadable marker just leaves the line unlinked.
    }
  }

  final fresh = <int>[
    for (var i = 0; i < parsed.lines.length; i++)
      if (!done.contains(keys[i])) i,
  ];
  if (fresh.isEmpty) {
    await _writeLineLinks(db, statementId, lineTx);
    return StatementTxnResult(
      skipped: parsed.lines.length,
      accountId: acct.id,
      onPlaceholder: onPlaceholder,
    );
  }
  final lines = [for (final i in fresh) parsed.lines[i]];

  // Captured rows on this account the statement might cover.
  final first = lines
      .map((l) => l.postedOn)
      .reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
  final last = lines
      .map((l) => l.postedOn)
      .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
  final candidates = [
    for (final t
        in await (db.select(db.transactions)..where(
              (t) =>
                  t.accountId.equals(acct.id) &
                  // A card bill's debit folded into the card's receipt is
                  // still the bank's line for that payment.
                  (t.deletedAt.isNull() |
                      t.tags.like('%"$mergedIntoTagPrefix%')) &
                  t.statementLocked.equals(false) &
                  t.postedAt.isBetweenValues(
                    atDate(first.addDays(-dd.dateWindowDays - 1)),
                    atDate(last.addDays(dd.dateWindowDays + 1)),
                  ),
            ))
            .get())
      if (t.source != 'statement') t,
  ];
  final matches = dd.matchLines(
    [
      for (final l in lines)
        dd.StatementLine(
          postedOn: l.postedOn,
          description: l.description,
          amountMinor: l.amountMinor,
          currency: parsed.currency,
          direction: l.direction,
          foreignAmountMinor: l.foreignAmountMinor,
          foreignCurrency: l.foreignCurrency,
        ),
    ],
    [
      for (final t in candidates)
        dd.TxnLike(
          postedAt: t.postedAt,
          amountMinor: t.amountMinor,
          currency: t.currency,
          direction: Direction.tryParse(t.direction) ?? Direction.debit,
          merchantRaw: t.merchantRaw,
          merchantNormalized: t.merchantNormalized,
        ),
    ],
  );
  final matchOf = {
    for (final m in matches) m.lineIndex: candidates[m.txnIndex],
  };

  // Payments booked from a shop's receipt alone (no card text or tap came
  // for them) are this card's lines too: on this card when the receipt
  // named it, on "Card not known" when it named none. The bank's line text
  // can differ from the shop's name ("DUBAI PAY" for Salik) and the receipt
  // may be in another currency, so they are matched as a receipt is to a
  // charge, and each one is claimed by one line at most.
  final unknown = await pipeline.unknownCard();
  final receiptRows =
      await (db.select(db.transactions)..where(
            (t) =>
                t.accountId.isIn([acct.id, ?unknown?.id]) &
                t.deletedAt.isNull() &
                t.sources.equals(receiptOnlySourcesJson) &
                t.direction.equals('debit') &
                t.postedAt.isBetweenValues(
                  atDate(first.addDays(-dd.dateWindowDays - 1)),
                  atDate(last.addDays(dd.dateWindowDays + 1)),
                ),
          ))
          .get();
  final fromReceipt = <String>{};
  if (receiptRows.isNotEmpty) {
    final claimed = {for (final t in matchOf.values) t.id};
    final fits = <(double, int, TxRow)>[];
    for (var n = 0; n < lines.length; n++) {
      if (matchOf.containsKey(n)) continue;
      final l = lines[n];
      if (l.direction != Direction.debit) continue;
      for (final t in receiptRows) {
        if (claimed.contains(t.id)) continue;
        final s = receiptRowFit(
          merchant: t.merchantNormalized ?? t.merchantRaw ?? '',
          amountMinor: t.amountMinor,
          currency: t.currency,
          at: t.postedAt,
          charge: Charge(
            id: '',
            amountMinor: l.amountMinor,
            // The line's day; noon so a day either side reads as one day.
            postedAt: atDate(l.postedOn).add(const Duration(hours: 12)),
            merchant: l.description,
            currency: parsed.currency,
          ),
        );
        if (s != null) fits.add((s, n, t));
      }
    }
    fits.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, n, t) in fits) {
      if (matchOf.containsKey(n) || claimed.contains(t.id)) continue;
      matchOf[n] = t;
      claimed.add(t.id);
    }
  }
  for (final t in [...matchOf.values]) {
    if (t.sources == receiptOnlySourcesJson) fromReceipt.add(t.id);
  }

  final resolver = await pipeline.categoryResolver();
  final cats = await db.select(db.categories).get();
  final systemId = {
    for (final c in cats)
      if (c.slug != null) c.slug!: c.id,
  };
  var created = 0, merged = 0;
  final newIds = <String, String>{}; // tx id -> line description

  await db.transaction(() async {
    for (var n = 0; n < fresh.length; n++) {
      final i = fresh[n];
      final l = lines[n];
      final m = matchOf[n];
      String txId;
      if (m != null) {
        final sources = {
          ...[for (final s in jsonDecode(m.sources) as List) '$s'],
          if ((jsonDecode(m.sources) as List).isEmpty) m.source,
          'statement',
        }.toList();
        // The bank's line may name more than the SMS did ("NOON FOOD" for
        // "NOON"): enrich an unconfirmed row, never one the person reviewed.
        final up = mergeUpgrade(
          existingMerchant: m.merchantNormalized ?? m.merchantRaw,
          incomingMerchant: l.description,
          existingReviewed: m.reviewed,
        );
        final upCat = up.categorySlug == null
            ? null
            : systemId[up.categorySlug!];
        var mtags = (jsonDecode(m.tags) as List).cast<Object?>();
        // The bank's AED figure replaces any estimate for a foreign payment.
        final settled = m.currency != 'AED' && parsed.currency == 'AED';
        if (settled) {
          mtags = [
            for (final t in mtags)
              if (!'$t'.startsWith('aed_billed:')) t,
            'aed_billed:${l.amountMinor}',
          ];
        }
        if (upCat != null) {
          mtags = [
            for (final t in mtags)
              if (t != guessTag) t,
          ];
        }
        // A payment booked from the shop's receipt alone becomes this card's
        // line: on this card, and in the bank's own figure when both are in
        // the statement's currency (a tip or fee the receipt left out).
        final receiptOnly = fromReceipt.contains(m.id);
        final sameCurrency = m.currency == parsed.currency;
        await (db.update(
          db.transactions,
        )..where((t) => t.id.equals(m.id))).write(
          TransactionsCompanion(
            accountId: receiptOnly ? Value(acct.id) : const Value.absent(),
            amountMinor: receiptOnly && sameCurrency
                ? Value(l.amountMinor)
                : const Value.absent(),
            source: receiptOnly
                ? Value(TxnSource.statement.wire)
                : const Value.absent(),
            sources: Value(jsonEncode(sources)),
            statementId: Value(statementId),
            statementLocked: const Value(true),
            merchantNormalized: up.merchantName == null
                ? const Value.absent()
                : Value(up.merchantName),
            categoryId: upCat == null ? const Value.absent() : Value(upCat),
            tags: upCat == null && !settled
                ? const Value.absent()
                : Value(jsonEncode(mtags)),
          ),
        );
        txId = m.id;
        // The folded debit's line links to the card's payment line.
        final into = mergedInto(m);
        if (into != null) {
          final keep = await (db.select(
            db.transactions,
          )..where((t) => t.id.equals(into))).getSingleOrNull();
          if (keep != null) {
            final ks = [for (final s in jsonDecode(keep.sources) as List) '$s'];
            await (db.update(
              db.transactions,
            )..where((t) => t.id.equals(into))).write(
              TransactionsCompanion(
                sources: Value(
                  jsonEncode(
                    {
                      ...(ks.isEmpty ? [keep.source] : ks),
                      'statement',
                    }.toList(),
                  ),
                ),
              ),
            );
            txId = into;
          }
        }
        lineTx[i] = (txId, 'linked');
        merged++;
      } else {
        final direction = l.direction;
        final enr = resolver.enrich(
          l.description,
          direction,
          accountId: acct.id,
          amountMinor: l.amountMinor,
          source: TxnSource.statement,
          notes: null,
        );
        var categoryId = enr.categoryId;
        if (categoryId == null &&
            detectSalary(
                  l.description,
                  direction,
                  l.amountMinor,
                  l.description,
                ) !=
                null) {
          categoryId = systemId['salary'] ?? 'salary';
        }
        // A bare super-app name (Noon, Careem) is a guess until a hint, a
        // habit or one tap says what it was.
        final tags = [...enr.tags];
        var guess = false;
        if (enr.ruleId == null && direction == Direction.debit) {
          if (superAppFor(l.description) != null) {
            final hint = hintFrom(l.description);
            final hinted = hint == null ? null : systemId[hint.category];
            if (hinted != null) {
              categoryId = hinted;
            } else {
              tags.add(guessTag);
              guess = true;
            }
          }
        }
        txId = newId();
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                id: txId,
                accountId: acct.id,
                statementId: Value(statementId),
                amountMinor: l.amountMinor,
                currency: Value(parsed.currency),
                direction: direction.name,
                categoryId: Value(categoryId),
                merchantRaw: Value(l.description),
                merchantNormalized: Value(enr.merchantNormalized),
                postedAt: atDate(l.postedOn),
                source: TxnSource.statement.wire,
                externalHash: const Value.absent(),
                excludeFromBudget: Value(enr.excludeFromBudget),
                tags: Value(jsonEncode(tags)),
                sources: Value(jsonEncode([TxnSource.statement.wire])),
                statementLocked: const Value(true),
                appliedRuleId: Value(enr.ruleId),
                // The bank's own line is right about the amount; the category is
                // still a guess when nothing recognised the merchant.
                reviewed: Value(
                  !guess && categoryId != null && categoryId != 'other',
                ),
              ),
            );
        newIds[txId] = l.description;
        lineTx[i] = (txId, 'created');
        created++;
      }
      await db
          .into(db.rawIngests)
          .insert(
            RawIngestsCompanion.insert(
              id: newId(),
              channel: TxnSource.statement.wire,
              externalHash: keys[i],
              // Not `transactionId`: that column means "a live message maps to
              // this row", which would stop a later SMS from merging into it.
              payload: jsonEncode({
                'statement_id': statementId,
                'line': i,
                'transaction_id': txId,
              }),
              parseStatus: const Value('parsed'),
            ),
          );
    }
    await _writeLineLinks(db, statementId, lineTx);
  });

  // Same detection as live capture: card bill payments and own transfers stay
  // out of spending, pair with the other leg and wait for one tap.
  for (final e in newIds.entries) {
    final moved = await detectOwnTransfer(db, e.key, text: e.value);
    if (moved == null) await detectRemittance(db, e.key, text: e.value);
  }
  // A message nothing could read, now shown by the bank's own statement,
  // leaves the "Couldn't read" list.
  await pipeline.reconcileUnreadWithStatement();
  return StatementTxnResult(
    created: created,
    merged: merged,
    skipped: parsed.lines.length - fresh.length,
    accountId: acct.id,
    onPlaceholder: onPlaceholder,
  );
}
