import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/account_roles.dart' show movedSums;
import '../../core/engine/own_transfers.dart';
import '../../core/engine/owner_name.dart';
import '../../core/engine/remittance.dart' show remittanceTag;
import '../../core/engine/transfer_match.dart' show viaRemittanceFirm;
import '../../core/engine/types.dart';
import '../../core/engine/wallet_parser.dart' show walletMentioned, walletNamed;
import 'card_dues_store.dart' show markBillPayment;
import 'database.dart';
import 'transfer_links.dart';

List<String> _tags(TxRow t) => [
  for (final x in jsonDecode(t.tags) as List) '$x',
];

String? _tagValue(List<String> tags, String prefix) {
  for (final t in tags) {
    if (t.startsWith(prefix)) return t.substring(prefix.length);
  }
  return null;
}

String? _linkOf(List<String> tags) => _tagValue(tags, linkTagPrefix);

/// The line a folded-away leg now lives on, when it was folded into one.
String? mergedInto(TxRow t) => _tagValue(_tags(t), mergedIntoTagPrefix);

/// A placeholder made from an alert ("Card ending 4521", type unconfirmed)
/// counts as a card here: its credits can be a bill payment's receipt.
String _refType(AccountRow a) =>
    a.type == 'unconfirmed' && a.name.startsWith('Card ending')
    ? 'credit_card'
    : a.type;

String _origOf(List<String> tags) {
  for (final t in tags) {
    if (t.startsWith(origCategoryTagPrefix)) {
      return t.substring(origCategoryTagPrefix.length);
    }
  }
  return '';
}

/// True when the stored line has been seen as money moving between own
/// accounts or paying an own card.
bool isOwnTransfer(TxRow t) => _tags(t).contains(ownTransferTag);

/// The category a line should count in for card rewards: a card bill paid from
/// a card through a wallet earns as what it was captured as (Tabby repaid
/// from SIB earns SIB's online rate), everything else as its own category.
String? rewardCategoryId(TxRow t) {
  final tags = _tags(t);
  if (!tags.contains(rewardableTag)) return t.categoryId;
  final o = _origOf(tags);
  return o.isEmpty ? null : o;
}

const _ownerKey = 'me.names.v1';

/// The person's name as their banks greet them, kept on the phone only.
Future<List<String>> ownerNames(PulseDatabase db) async {
  final raw = await db.setting(_ownerKey);
  if (raw == null) return const [];
  try {
    return [for (final x in jsonDecode(raw) as List) '$x'];
  } on Object {
    return const [];
  }
}

/// Learns the name from a bank's own message. The newest four are kept: banks
/// shorten and reorder names differently.
Future<void> learnOwnerName(PulseDatabase db, String text) async {
  final name = greetedName(text);
  if (name != null) await learnOwner(db, name);
}

/// Keeps [name] as the person's, and looks again at payments that name it.
Future<void> learnOwner(PulseDatabase db, String name) async {
  final all = await ownerNames(db);
  if (all.contains(name)) return;
  await db.putSetting(_ownerKey, jsonEncode([name, ...all].take(4).toList()));
  // A mailbox read newest first meets the name after some of the transfers.
  final told =
      await (db.select(db.rawIngests)..where(
            (r) =>
                r.transactionId.isNotNull() &
                r.payload.like('%${name.split(' ').last}%'),
          ))
          .get();
  for (final r in told) {
    final said = '${(jsonDecode(r.payload) as Map)['raw_text'] ?? ''}';
    if (!otherEndIs(said, name)) continue;
    final t = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(r.transactionId!))).getSingleOrNull();
    if (t == null || t.reviewed) continue;
    await detectOwnTransfer(db, t.id, text: said);
  }
}

const _slipsKey = 'me.slips.v1';
const _slipWindow = Duration(days: 3);

/// An exchange house's or a remittance firm's own receipt is no payment: the
/// bank's debit is. But it says who got the money. When that is the person,
/// the debit it stands for is a transfer to an own account (#702).
Future<void> learnRemittanceSlip(
  PulseDatabase db,
  String text,
  DateTime at,
) async {
  if (!paysTheGreeted(text) && !saysOwnAccounts(text)) return;
  final sums = {
    for (final s in movedSums(text))
      if (s.currency == 'AED') s.minor,
  };
  if (sums.isEmpty) return;
  // "AED 3,300.00 (fee 16.80)": the bank paid both in one.
  final fee = RegExp(
    r'\b(?:fees?|charges?)\b[^\d;]{0,28}(\d[\d,]*(?:\.\d{1,2})?)(?![\d%])',
    caseSensitive: false,
  ).firstMatch(text);
  final cost = fee == null ? null : parseMinorUnits(fee[1]!);
  if (cost != null && cost > 0)
    sums.addAll([
      for (final s in {...sums}) s + cost,
    ]);
  // What arrived, in the money of the account it went to.
  final got = {
    for (final s in movedSums(text))
      if (s.currency != 'AED') '${s.currency} ${s.minor}',
  };
  final all = [
    {
      'at': at.toUtc().toIso8601String(),
      'aed': sums.toList(),
      'got': got.toList(),
    },
    ...await _slips(db),
  ];
  await db.putSetting(_slipsKey, jsonEncode(all.take(20).toList()));
  final near =
      await (db.select(db.transactions)..where(
            (t) =>
                t.deletedAt.isNull() &
                (t.direction.equals('debit') &
                        t.currency.equals('AED') &
                        t.amountMinor.isIn(sums) |
                    t.direction.equals('credit') &
                        t.currency.equals('AED').not()) &
                t.postedAt.isBetweenValues(
                  at.subtract(_slipWindow),
                  at.add(_slipWindow),
                ),
          ))
          .get();
  for (final t in near) {
    if (t.reviewed && !isOwnTransfer(t)) continue;
    if (t.direction == 'credit' &&
        !got.contains('${t.currency} ${t.amountMinor}')) {
      continue;
    }
    final told = await (db.select(
      db.rawIngests,
    )..where((r) => r.transactionId.equals(t.id))).get();
    for (final r in told) {
      final said = '${(jsonDecode(r.payload) as Map)['raw_text'] ?? ''}';
      if (!viaRemittanceFirm(said)) continue;
      await detectOwnTransfer(db, t.id, text: said, toSelf: true);
      break;
    }
  }
}

Future<List<Map<String, Object?>>> _slips(PulseDatabase db) async {
  final raw = await db.setting(_slipsKey);
  if (raw == null) return const [];
  try {
    return [
      for (final x in jsonDecode(raw) as List)
        Map<String, Object?>.from(x as Map),
    ];
  } on Object {
    return const [];
  }
}

Future<bool> _sentHome(PulseDatabase db, TxRow t, String? text) async {
  final came = t.direction == 'credit';
  if (text == null ||
      came == (t.currency == 'AED') ||
      !viaRemittanceFirm(text)) {
    return false;
  }
  for (final s in await _slips(db)) {
    final at = DateTime.tryParse('${s['at']}');
    if (at == null || at.difference(t.postedAt).abs() > _slipWindow) continue;
    final hit = came
        ? (s['got'] as List? ?? const []).contains(
            '${t.currency} ${t.amountMinor}',
          )
        : (s['aed'] as List? ?? const []).contains(t.amountMinor);
    if (hit) return true;
  }
  return false;
}

/// Looks at the stored line [txId] and, when it is money moving between the
/// user's own accounts or paying one of their cards, takes it out of spending
/// and budgets, pairs it with its other leg, and queues it for one-tap review.
///
/// [text] is the full captured text when the caller has it. Returns the
/// verdict, or null when the line is ordinary spending or income.
Future<OwnTransferVerdict?> detectOwnTransfer(
  PulseDatabase db,
  String txId, {
  String? text,
  bool toSelf = false,
}) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null || t.deletedAt != null) return null;
  if (_tags(t).contains(ownTransferTag)) return null;
  if (_tags(t).contains(notTransferTag)) return null;

  final accts = await (db.select(
    db.accounts,
  )..where((a) => a.deletedAt.isNull())).get();
  final refs = [
    for (final a in accts)
      OwnAccountRef(
        id: a.id,
        type: _refType(a),
        institution: a.institution,
        name: a.name,
        last4: a.last4,
      ),
  ];
  final source = refs.where((r) => r.id == t.accountId).firstOrNull;
  if (source == null) return null;
  final direction = Direction.tryParse(t.direction) ?? Direction.debit;

  var verdict = classifyOwnTransfer(
    merchant: t.merchantRaw,
    text: text,
    direction: direction,
    source: source,
    accounts: refs,
    ownerNames: await ownerNames(db),
  );
  if (verdict == null && (toSelf || await _sentHome(db, t, text))) {
    verdict = const OwnTransferVerdict(
      OwnTransferKind.ownAccount,
      'Sent through an exchange to an account in your own name',
    );
  }

  // Nearby lines on other accounts, for pairing.
  final from = t.postedAt.subtract(cardBillWindow);
  final to = t.postedAt.add(cardBillWindow);
  final near =
      await (db.select(db.transactions)..where(
            (x) =>
                x.deletedAt.isNull() &
                x.id.equals(t.id).not() &
                x.accountId.equals(t.accountId).not() &
                x.currency.equals(t.currency) &
                x.amountMinor.equals(t.amountMinor) &
                x.postedAt.isBetweenValues(from, to),
          ))
          .get();
  final byId = {for (final n in near) n.id: n};
  TransferLeg legOf(TxRow x) => TransferLeg(
    id: x.id,
    accountId: x.accountId,
    amountMinor: x.amountMinor,
    currency: x.currency,
    direction: Direction.tryParse(x.direction) ?? Direction.debit,
    postedAt: x.postedAt,
    flagged: _tags(x).contains(ownTransferTag),
    linked:
        _linkOf(_tags(x)) != null ||
        _tagValue(_tags(x), mergedTagPrefix) != null,
    accountIsCard: refs.any((r) => r.id == x.accountId && r.isCard),
  );
  final me = legOf(t);

  // A leg that looked ordinary is still the other half of a flagged line.
  TxRow? other;

  // A card bill paid from an account, and the bank's receipt for it posted
  // on that same account because the receipt names no card ("we have
  // received your payment towards your Credit Card"): one payment told
  // twice. Each receipt goes with the open payment of its own amount.
  var sameAccount = false;
  if (verdict != null &&
      verdict.kind == OwnTransferKind.cardBill &&
      !source.isCard) {
    final mates =
        await (db.select(db.transactions)..where(
              (x) =>
                  x.deletedAt.isNull() &
                  x.id.equals(t.id).not() &
                  x.accountId.equals(t.accountId) &
                  x.currency.equals(t.currency) &
                  x.amountMinor.equals(t.amountMinor) &
                  x.direction.equals(direction.name).not() &
                  x.postedAt.isBetweenValues(from, to),
            ))
            .get();
    TxRow? best;
    for (final m in mates) {
      final tags = _tags(m);
      if (!tags.contains(cardBillTag) ||
          _linkOf(tags) != null ||
          _tagValue(tags, mergedTagPrefix) != null) {
        continue;
      }
      if (best == null ||
          m.postedAt.difference(t.postedAt).abs() <
              best.postedAt.difference(t.postedAt).abs()) {
        best = m;
      }
    }
    if (best != null) {
      other = best;
      sameAccount = true;
    }
  }

  bool close(TxRow n) => n.postedAt.difference(t.postedAt).abs() <= pairWindow;
  if (verdict == null) {
    // A card's receipt can land days after the bank's payment.
    final hit = findOtherLeg(me, window: cardBillWindow, [
      for (final n in near)
        if (_tags(n).contains(ownTransferTag) &&
            (close(n) || _tags(n).contains(cardBillTag)))
          legOf(n),
    ]);
    // Money out of or into a bank account, judged on both messages: other
    // currencies, a fee taken, no "own account" wording (#700, #702).
    Future<OwnTransferVerdict?> across() async =>
        await linkAcrossAccounts(db, t.id, text: text)
        ? const OwnTransferVerdict(
            OwnTransferKind.ownAccount,
            'Matches a payment between your own accounts',
          )
        : null;
    if (hit == null) return across();
    other = byId[hit.id];
    final kind = OwnTransferKind.fromTags(_tags(other!));
    if (kind == null) return null;
    // Between two bank accounts the other message has a say too: a friend's
    // money of the same amount is not the other half.
    if (kind == OwnTransferKind.ownAccount &&
        source.type == 'bank' &&
        accts.any((a) => a.id == other!.accountId && a.type == 'bank')) {
      return across();
    }
    verdict = OwnTransferVerdict(
      kind,
      'Matches a payment between your own accounts',
    );
  } else if (!sameAccount) {
    // Flagged lines pair with another flagged leg, with the account they name,
    // or with a credit into a card (a bill) / a credit on a bank account.
    final named = verdict.counterpartyId;
    final bill = verdict.kind == OwnTransferKind.cardBill;
    final hit = findOtherLeg(me, window: cardBillWindow, [
      for (final n in near)
        if ((close(n) || bill) &&
            (_tags(n).contains(ownTransferTag) ||
                n.accountId == named ||
                (verdict.kind == OwnTransferKind.cardBill &&
                    direction == Direction.debit &&
                    n.direction == 'credit' &&
                    refs.any((r) => r.id == n.accountId && r.isCard)) ||
                (verdict.kind == OwnTransferKind.ownAccount &&
                    refs.any((r) => r.id == n.accountId && !r.isCard)) ||
                // Money added to a wallet, and the card or account debit
                // that names that wallet ("E& MONEY TOP UP").
                (verdict.kind == OwnTransferKind.ownAccount &&
                    source.type == 'wallet' &&
                    n.direction == 'debit' &&
                    walletMentioned(n.merchantRaw ?? '') ==
                        walletNamed(source.institution))))
          legOf(n),
    ]);
    if (hit != null) other = byId[hit.id];
    // Between two bank accounts the amount alone is not enough: what both
    // messages say is weighed below, once this line is marked (#700).
    if (other != null &&
        verdict.kind == OwnTransferKind.ownAccount &&
        other.accountId != named &&
        !_tags(other).contains(ownTransferTag) &&
        source.type == 'bank' &&
        accts.any((a) => a.id == other!.accountId && a.type == 'bank')) {
      other = null;
    }
  }

  final cats = await db.select(db.categories).get();
  final bySlug = {
    for (final c in cats)
      if (c.slug != null) c.slug!: c.id,
  };
  final catId = bySlug[verdict.kind.categorySlug];

  Future<void> mark(
    TxRow x, {
    required String? linkTo,
    required bool askAbout,
    required bool rewardable,
  }) {
    final before = _tags(x);
    // A line already seen as a movement keeps what it was before that.
    final orig = before.any((s) => s.startsWith(origCategoryTagPrefix))
        ? _origOf(before)
        : (x.categoryId ?? '');
    final tags = before
      ..removeWhere(
        (s) =>
            s.startsWith(linkTagPrefix) ||
            s.startsWith(origCategoryTagPrefix) ||
            // The card's own receipt now says it was paid.
            (linkTo != null &&
                (s.startsWith(paysCardTagPrefix) ||
                    s.startsWith(maybePaysTagPrefix) ||
                    // The open question about it is answered.
                    s.startsWith(maybeLinkTagPrefix))),
      )
      ..addAll([
        ownTransferTag,
        verdict!.kind.tag,
        if (linkTo != null) '$linkTagPrefix$linkTo',
        '$origCategoryTagPrefix$orig',
        if (rewardable) rewardableTag,
      ]);
    return (db.update(db.transactions)..where((r) => r.id.equals(x.id))).write(
      TransactionsCompanion(
        tags: Value(jsonEncode(tags.toSet().toList())),
        categoryId: Value(catId ?? x.categoryId),
        excludeFromBudget: const Value(true),
        // The debit is the one question; the credit rides along.
        reviewed: Value(!askAbout),
      ),
    );
  }

  bool paidByCard(TxRow x) =>
      x.direction == 'debit' &&
      verdict!.kind == OwnTransferKind.cardBill &&
      refs.any((r) => r.id == x.accountId && r.isCard);

  await db.transaction(() async {
    final iAmDebit = direction == Direction.debit;
    await mark(
      t,
      linkTo: other?.id,
      askAbout: iAmDebit || other == null,
      rewardable: paidByCard(t),
    );
    if (other != null) {
      final otherIsDebit = other.direction == 'debit';
      await mark(
        other,
        linkTo: t.id,
        // Keep an answer the person already gave; otherwise the debit asks.
        askAbout: otherIsDebit && !other.reviewed,
        rewardable: paidByCard(other),
      );
      // A card bill paid from a bank account, and the card's receipt for it:
      // one payment, kept as the card's credit so the card shows it paid.
      final debit = iAmDebit ? t : other!;
      final credit = iAmDebit ? other! : t;
      bool isCard(String id) => refs.any((r) => r.id == id && r.isCard);
      bool cardNotKnown(String id) => accts.any(
        (a) =>
            a.id == id && a.type == 'unconfirmed' && a.name == 'Card not known',
      );
      if (verdict!.kind == OwnTransferKind.cardBill &&
          debit.direction == 'debit' &&
          credit.direction == 'credit' &&
          !isCard(debit.accountId)) {
        if (isCard(credit.accountId)) {
          await _fold(db, keepId: credit.id, dropId: debit.id);
        } else if (sameAccount || cardNotKnown(credit.accountId)) {
          // No card to show it on: the payment stays on the account it left,
          // and the receipt folds into it.
          await _fold(
            db,
            keepId: debit.id,
            dropId: credit.id,
            fromAccount: false,
          );
        }
      }
    }
  });
  if (other == null) {
    if (verdict.kind == OwnTransferKind.ownAccount) {
      await linkAcrossAccounts(db, t.id, text: text);
    } else if (direction == Direction.debit) {
      await markBillPayment(
        db,
        t.id,
        namedCardId: verdict.counterpartyId,
        unknownCard: paysUnknownCard(
          '${t.merchantRaw ?? ''} ${text ?? ''}',
          refs,
        ),
      );
    }
  }
  return verdict;
}

/// Folds the bank's debit [dropId] into the card's credit [keepId]: one line,
/// with both sources, that remembers which account paid ([fromAccount]). With
/// no card to keep it on, the receipt folds into the payment instead. Soft-deletes the
/// debit so "not a transfer" can bring it back.
Future<void> _fold(
  PulseDatabase db, {
  required String keepId,
  required String dropId,
  bool fromAccount = true,
}) async {
  final rows = await (db.select(
    db.transactions,
  )..where((x) => x.id.isIn([keepId, dropId]))).get();
  final keep = rows.where((r) => r.id == keepId).firstOrNull;
  final drop = rows.where((r) => r.id == dropId).firstOrNull;
  if (keep == null || drop == null) return;
  List<String> srcs(TxRow x) {
    final l = [for (final s in jsonDecode(x.sources) as List) '$s'];
    return l.isEmpty ? [x.source] : l;
  }

  final keepTags = _tags(keep)
    ..removeWhere((s) => s.startsWith(linkTagPrefix))
    ..addAll([
      '$mergedTagPrefix$dropId',
      if (fromAccount) '$fromAccountTagPrefix${drop.accountId}',
    ]);
  final dropTags = _tags(drop)
    ..removeWhere((s) => s.startsWith(linkTagPrefix))
    ..add('$mergedIntoTagPrefix$keepId');
  await (db.update(db.transactions)..where((r) => r.id.equals(keepId))).write(
    TransactionsCompanion(
      tags: Value(jsonEncode(keepTags.toSet().toList())),
      sources: Value(jsonEncode({...srcs(keep), ...srcs(drop)}.toList())),
      // The one question about this payment now sits on the line that stays.
      reviewed: Value(keep.reviewed && drop.reviewed),
    ),
  );
  await (db.update(db.transactions)..where((r) => r.id.equals(dropId))).write(
    TransactionsCompanion(
      tags: Value(jsonEncode(dropTags.toSet().toList())),
      deletedAt: Value(DateTime.now().toUtc()),
    ),
  ); // A bank statement's line for the debit now points at the payment line.
  await (db.update(db.statementLines)
        ..where((x) => x.transactionId.equals(dropId)))
      .write(StatementLinesCompanion(transactionId: Value(keepId)));
}

/// The other legs of [t]: its linked leg, or the debit folded into it.
List<String> _legsOf(TxRow t) {
  final tags = _tags(t);
  return [?_linkOf(tags), ?_tagValue(tags, mergedTagPrefix)];
}

Future<TxRow?> _lineFor(PulseDatabase db, String txId) async {
  var t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  final into = t == null ? null : mergedInto(t);
  if (into != null) {
    t = await (db.select(
      db.transactions,
    )..where((x) => x.id.equals(into))).getSingleOrNull();
  }
  return t;
}

/// "Yes, it is a transfer": the person has looked. Confirms the other leg too.
Future<void> confirmOwnTransfer(PulseDatabase db, String txId) async {
  final t = await _lineFor(db, txId);
  if (t == null) return;
  final ids = [t.id, ..._legsOf(t)];
  await (db.update(db.transactions)..where((x) => x.id.isIn(ids))).write(
    const TransactionsCompanion(reviewed: Value(true)),
  );
}

/// The tags [t] had before it was linked, or null when it never was.
List<String>? tagsBeforeLink(TxRow t) {
  final was = _tagValue(_tags(t), wasTagPrefix);
  if (was == null) return null;
  try {
    final m = jsonDecode(utf8.decode(base64Url.decode(was))) as Map;
    return [for (final s in m['t'] as List) '$s'];
  } on Object {
    return null;
  }
}

/// "No, that was spending": puts the line (and its other leg) back as they
/// were captured, counted again in budgets, and marks them reviewed.
Future<void> revertOwnTransfer(PulseDatabase db, String txId) async {
  final t = await _lineFor(db, txId);
  if (t == null) return;
  final ids = [t.id, ..._legsOf(t)];
  final rows = await (db.select(
    db.transactions,
  )..where((x) => x.id.isIn(ids))).get();
  await db.transaction(() async {
    for (final x in rows) {
      final tags = _tags(x);
      if (!tags.contains(ownTransferTag)) continue;
      final orig = _origOf(tags);
      tags.removeWhere(
        (s) =>
            s == ownTransferTag ||
            s == cardBillTag ||
            s == ownAccountTag ||
            s == rewardableTag ||
            s.startsWith(linkTagPrefix) ||
            s.startsWith(origCategoryTagPrefix) ||
            s.startsWith(mergedTagPrefix) ||
            s.startsWith(mergedIntoTagPrefix) ||
            s.startsWith(fromAccountTagPrefix) ||
            s.startsWith(moveFeeTagPrefix) ||
            s.startsWith(paysCardTagPrefix) ||
            s.startsWith(maybePaysTagPrefix) ||
            s.startsWith(maybeLinkTagPrefix) ||
            s.startsWith(wasTagPrefix),
      );
      // What linking added about money sent abroad goes with the link.
      final was = tagsBeforeLink(x);
      if (was != null) {
        bool rem(String s) => s == remittanceTag || s.startsWith('rem_');
        tags
          ..removeWhere(rem)
          ..addAll(was.where(rem));
      }
      tags.add(notTransferTag);
      // A debit folded into the card's credit comes back as its own line,
      // with its statement line, if it had one.
      final folded = mergedInto(x) != null;
      final stmt = x.statementId;
      if (folded && stmt != null) {
        await (db.update(db.statementLines)..where(
              (l) => l.statementId.equals(stmt) & l.transactionId.equals(t.id),
            ))
            .write(StatementLinesCompanion(transactionId: Value(x.id)));
      }
      await (db.update(db.transactions)..where((r) => r.id.equals(x.id))).write(
        TransactionsCompanion(
          deletedAt: folded ? const Value(null) : const Value.absent(),
          tags: Value(jsonEncode(tags)),
          categoryId: Value(orig.isEmpty ? null : orig),
          excludeFromBudget: const Value(false),
          reviewed: const Value(true),
        ),
      );
    }
  });
}
