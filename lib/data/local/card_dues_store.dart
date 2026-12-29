import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/due_notice.dart';
import '../../core/engine/due_reminders.dart';
import '../../core/engine/dues.dart' show nextDueFromDay;
import '../../core/engine/institutions.dart' show institutions, normName;
import '../../core/engine/own_transfers.dart' show cardBillTag;
import '../../core/engine/statement_parser.dart';
import 'database.dart';
import 'statement_service.dart' show findCardForStatement;

const _key = 'card_dues.v1';

/// With no statement date, payments from this many days before the due date
/// count towards the bill (the previous bill was due about a month earlier).
const _fallbackWindowDays = 25;

Future<Map<String, DueSnapshot>> _load(PulseDatabase db) async {
  final raw = await db.setting(_key);
  if (raw == null) return {};
  try {
    final m = jsonDecode(raw) as Map;
    return {
      for (final e in m.entries) '${e.key}': ?DueSnapshot.fromJson(e.value),
    };
  } on Object {
    return {};
  }
}

/// Keeps the newest bill per card: a later due date replaces an earlier one,
/// the same bill read again refreshes it.
Future<void> _save(PulseDatabase db, String accountId, DueSnapshot s) async {
  final all = await _load(db);
  final old = all[accountId];
  if (old != null && old.dueOn > s.dueOn) return;
  all[accountId] = s;
  await db.putSetting(
    _key,
    jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
  );
}

/// The newest bill per card: what a statement or a due email recorded, and
/// what the statements kept on this phone say for the card they are set to
/// (a card picked by hand, or added after its statement was read).
Future<Map<String, DueSnapshot>> _bills(
  PulseDatabase db,
  List<AccountRow> cards,
) async {
  final bills = await _load(db);
  final live = [
    for (final c in cards)
      if (c.deletedAt == null) c,
  ];
  final rows =
      await (db.select(db.statements)..where(
            (s) =>
                s.kind.equals('credit_card') &
                s.parseStatus.equals('parsed') &
                s.deletedAt.isNull() &
                s.summary.isNotNull(),
          ))
          .get();
  for (final r in rows) {
    final Map m;
    try {
      m = jsonDecode(r.summary!) as Map;
    } on Object {
      continue;
    }
    final card = _cardOf(r, m, live);
    if (card == null) continue;
    final closed =
        parseCalDate(m['statement_date']) ?? parseCalDate(r.periodEnd);
    final due = parseCalDate(m['due_date']) ?? _dueAfter(closed, card.dueDay);
    if (due == null) continue;
    final had = bills[card.id];
    if (had != null &&
        (had.dueOn > due || (had.dueOn == due && had.totalMinor != null))) {
      continue;
    }
    bills[card.id] = DueSnapshot(
      dueOn: due,
      totalMinor: r.closingBalanceMinor,
      minMinor: (m['min_due_minor'] as num?)?.toInt(),
      statementOn: closed,
    );
  }
  return bills;
}

/// The live card a stored statement belongs to: the one it is set to, else
/// the only card with its digits (and its bank, when both name one).
AccountRow? _cardOf(StatementRow r, Map summary, List<AccountRow> cards) {
  for (final c in cards) {
    if (c.id == r.accountId) return c;
  }
  final last4 = summary['last4'];
  if (last4 is! String) return null;
  final hits = [
    for (final c in cards)
      if (c.last4 == last4 &&
          (r.institution == null ||
              c.institution == null ||
              _bank(r.institution!) == _bank(c.institution!)))
        c,
  ];
  return hits.length == 1 ? hits.single : null;
}

String _bank(String s) => institutions.resolveKey(s) ?? normName(s);

/// The card's own due day after a statement that printed no due date.
CalDate? _dueAfter(CalDate? closed, int? dueDay) =>
    closed == null || dueDay == null || dueDay <= 0
    ? null
    : nextDueFromDay(closed.addDays(1), dueDay);

/// What a card statement says about the bill: due date, statement amount and
/// minimum. Needs a due date and a card Pulse can identify.
Future<void> recordStatementDue(
  PulseDatabase db,
  ParsedStatement parsed,
  String? institution,
) async {
  if (parsed.kind != StatementKind.creditCard) return;
  final due = parsed.dueDate;
  if (due == null) return;
  final card = await findCardForStatement(
    db,
    last4: parsed.last4,
    institution: institution,
  );
  if (card == null) return;
  await _save(
    db,
    card.id,
    DueSnapshot(
      dueOn: due,
      totalMinor: parsed.closingMinor,
      minMinor: parsed.minDueMinor,
      statementOn: parsed.statementDate ?? parsed.periodEnd,
    ),
  );
}

/// The same from the summary of a statement read on the server (an emailed
/// one has no file here): only what it states, on the card it names.
Future<void> recordSummaryDue(
  PulseDatabase db, {
  required Map<String, Object?> summary,
  String? institution,
}) async {
  final due = parseCalDate(summary['due_date']);
  if (due == null) return;
  final card = await findCardForStatement(
    db,
    last4: summary['last4'] as String?,
    institution: institution,
  );
  if (card == null) return;
  int? minor(String k) => (summary[k] as num?)?.toInt();
  await _save(
    db,
    card.id,
    DueSnapshot(
      dueOn: due,
      totalMinor: minor('closing_balance_minor'),
      minMinor: minor('min_due_minor'),
      statementOn: parseCalDate(summary['statement_date']),
    ),
  );
}

/// A Tabby Card "payment due" email or notification. Returns true when [text]
/// was one and the Tabby card was found (the text is then not a purchase).
Future<bool> recordDueNotice(
  PulseDatabase db,
  String text,
  DateTime receivedAt,
) async {
  final DueNotice? n;
  try {
    n = parseTabbyCardDue(text, receivedAt: receivedAt);
  } on Object {
    return false;
  }
  if (n == null) return false;
  final cards = await (db.select(
    db.accounts,
  )..where((a) => a.type.equals('credit_card') & a.deletedAt.isNull())).get();
  final tabby = [
    for (final c in cards)
      if ('${c.institution} ${c.name}'.toLowerCase().contains('tabby')) c,
  ];
  if (tabby.length != 1) return false;
  await _save(
    db,
    tabby.single.id,
    DueSnapshot(
      dueOn: CalDate(n.dueDate.year, n.dueDate.month, n.dueDate.day),
      totalMinor: n.statementMinor,
      minMinor: n.minDueMinor,
      source: 'email',
    ),
  );
  return true;
}

/// Payments into [accountId] that Pulse saw as card bills since [since].
Future<int> paidIntoCard(
  PulseDatabase db,
  String accountId,
  DateTime since,
) async {
  final rows =
      await (db.select(db.transactions)..where(
            (t) =>
                t.accountId.equals(accountId) &
                t.deletedAt.isNull() &
                t.direction.equals('credit') &
                t.postedAt.isBiggerOrEqualValue(since),
          ))
          .get();
  var sum = 0;
  for (final t in rows) {
    final tags = [for (final x in jsonDecode(t.tags) as List) '$x'];
    if (tags.contains(cardBillTag)) sum += t.amountMinor;
  }
  return sum;
}

String cardLabel(AccountRow a) {
  final inst = (a.institution ?? '').trim();
  var name = a.name.trim();
  if (inst.isNotEmpty && !name.toLowerCase().contains(inst.toLowerCase())) {
    name = '$inst $name';
  }
  return a.last4 == null ? name : '$name ····${a.last4}';
}

/// Every card the phone knows, with its latest bill and what was paid on it.
Future<({List<DueCardInput> cards, List<String> allIds})> loadDueInputs(
  PulseDatabase db,
) async {
  final all = await (db.select(
    db.accounts,
  )..where((a) => a.type.equals('credit_card'))).get();
  final snaps = await _bills(db, all);
  final inputs = <DueCardInput>[];
  for (final a in all) {
    if (a.deletedAt != null) continue;
    final s = snaps[a.id];
    var paid = 0;
    if (s != null) {
      final from = s.statementOn ?? s.dueOn.addDays(-_fallbackWindowDays);
      paid = await paidIntoCard(
        db,
        a.id,
        DateTime(from.year, from.month, from.day),
      );
    }
    inputs.add(
      DueCardInput(
        accountId: a.id,
        label: cardLabel(a),
        snapshot: s,
        dueDay: a.dueDay,
        paidMinor: paid,
      ),
    );
  }
  return (cards: inputs, allIds: [for (final a in all) a.id]);
}
