import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/own_transfers.dart';
import 'database.dart';

/// Tag on a transfer that came back and on the credit that brought it: the
/// two cancel out (#704).
const returnedTag = 'came_back';

/// A transfer sent out and refused at the other end can take days to return.
const returnedWindow = Duration(days: 14);

final _returned = RegExp(
  r'\b(?:transfer|payment|remittance|funds?|neft|rtgs|imps)\b[\s\S]{0,220}?\b(?:returned|rejected|could not be applied)\b[\s\S]{0,220}?\bcredited\b'
  r'|\b(?:transfer|payment|remittance)\b[\s\S]{0,220}?\breturned to your (?:account|a/c)\b'
  r'|\bcredited\b[\s\S]{0,120}?\b(?:neft|rtgs|imps|transfer) (?:ref\S* )?\S+ returned\b'
  r'|\breturned (?:transfer|payment|remittance)\b[\s\S]{0,160}?\bcredited\b'
  r'|\bcredited\b[\s\S]{0,120}?\b(?:returned|rejected) (?:transfer|payment|remittance|by the beneficiary)\b'
  r'|\bcredited\b[\s\S]{0,120}?\b(?:transfer|payment|remittance|neft|rtgs|imps|uaefts|swift) return(?:ed)?\b',
  caseSensitive: false,
);

/// "Your transfer to RAKBANK was returned. AED 2,300.00 has been credited
/// back to your account".
bool saysCameBack(String text) =>
    _returned.hasMatch(text) ||
    (_aMove.hasMatch(text) &&
        _refused.hasMatch(text) &&
        _backAgain.hasMatch(text));

final _aMove = RegExp(
  r'\b(?:transfer|payment|remittance|neft|rtgs|imps|aani|ipp|swift|sent|(?:beneficiary|receiving|recipient|other) bank)\b',
  caseSensitive: false,
);
final _refused = RegExp(
  r'\b(?:returned|rejected|refused|bounced|undelivered|not accepted|came back|(?:could|did)(?: not|n.t) (?:be |accept|take|reach|go)|unable to (?:accept|credit|deliver)|(?:account|details) (?:is |are |was )?(?:closed|invalid|incorrect))\b',
  caseSensitive: false,
);
final _backAgain = RegExp(
  r'\b(?:put|placed|credited|added|paid|moved|returned|reversed|sent|it.s|money is|now)\b[^!?]{0,60}?\bback\b|\bback (?:in|into|to|with|on)\b|\breturned (?:in)?to (?:your |the )?(?:account|a/c|acct)\b|\bre-?credited\b|\breversal\b|\bavailable in your account\b',
  caseSensitive: false,
);

List<String> _tags(TxRow t) => [
  for (final x in jsonDecode(t.tags) as List) '$x',
];

Future<TxRow?> _row(PulseDatabase db, String id) => (db.select(
  db.transactions,
)..where((t) => t.id.equals(id))).getSingleOrNull();

/// Joins the transfer or the returned money [txId] with its other half on the
/// same account, whichever message came first. A transfer to another person
/// that came back is a refund of it; one between own accounts stays neither
/// spending nor income, and the other account never got it.
Future<bool> settleReturned(PulseDatabase db, String txId) async {
  final t = await _row(db, txId);
  if (t == null || t.deletedAt != null) return false;
  final back = t.direction == 'credit';
  if (back != _tags(t).contains(returnedTag)) return false;
  final from = back ? t.postedAt.subtract(returnedWindow) : t.postedAt;
  final to = back ? t.postedAt : t.postedAt.add(returnedWindow);
  final rows =
      await (db.select(db.transactions)..where(
            (x) =>
                x.deletedAt.isNull() &
                x.accountId.equals(t.accountId) &
                x.direction.equals(back ? 'debit' : 'credit') &
                x.currency.equals(t.currency) &
                x.amountMinor.equals(t.amountMinor) &
                x.postedAt.isBetweenValues(
                  from.subtract(const Duration(days: 1)),
                  to.add(const Duration(days: 1)),
                ),
          ))
          .get();
  // Each return goes with one transfer, the nearest still open.
  const joined = 'came_back_from:';
  final open =
      [
        for (final x in rows)
          if (back
              ? !_tags(x).contains(returnedTag)
              : _tags(x).contains(returnedTag) &&
                    !_tags(x).any((g) => g.startsWith(joined)))
            x,
      ]..sort(
        (a, b) => a.postedAt
            .difference(t.postedAt)
            .abs()
            .compareTo(b.postedAt.difference(t.postedAt).abs()),
      );
  if (open.isEmpty) return false;
  final debit = back ? open.first : t, credit = back ? t : open.first;
  final dt = _tags(debit), ct = _tags(credit);
  final own = dt.contains(ownTransferTag);
  await _write(db, debit.id, [...dt, returnedTag]);
  await (db.update(
    db.transactions,
  )..where((x) => x.id.equals(credit.id))).write(
    TransactionsCompanion(
      categoryId: Value(debit.categoryId),
      excludeFromBudget: Value(debit.excludeFromBudget),
      tags: Value(
        jsonEncode(
          {
            ...ct,
            '$joined${debit.id}',
            if (own) ...[
              ownTransferTag,
              ownAccountTag,
              '$origCategoryTagPrefix${credit.categoryId ?? ''}',
            ] else
              'refund',
          }.toList(),
        ),
      ),
    ),
  );
  await dropAssumedSide(db, debit.id);
  return true;
}

/// One message about both accounts books both sides. When that transfer came
/// back, the side only that message told of never happened.
Future<void> dropAssumedSide(PulseDatabase db, String debitId) async {
  final debit = await _row(db, debitId);
  if (debit == null || !_tags(debit).contains(returnedTag)) return;
  final link = _tags(debit)
      .where((g) => g.startsWith(linkTagPrefix))
      .firstOrNull;
  if (link == null) return;
  final other = await _row(db, link.substring(linkTagPrefix.length));
  if (other == null || other.direction != 'credit') return;
  Future<Set<String>> told(String id) async => {
    for (final r in await (db.select(
      db.rawIngests,
    )..where((r) => r.transactionId.equals(id))).get())
      '${(jsonDecode(r.payload) as Map)['raw_text']}',
  };
  final mine = await told(debit.id), theirs = await told(other.id);
  if (theirs.isEmpty || !mine.containsAll(theirs)) return;
  await (db.update(db.transactions)..where((x) => x.id.equals(other.id))).write(
    TransactionsCompanion(deletedAt: Value(DateTime.now().toUtc())),
  );
  await _write(db, debit.id, [
    for (final g in _tags(debit))
      if (g != link) g,
  ]);
}

Future<void> _write(PulseDatabase db, String id, List<String> tags) =>
    (db.update(db.transactions)..where((x) => x.id.equals(id))).write(
      TransactionsCompanion(tags: Value(jsonEncode(tags.toSet().toList()))),
    );
