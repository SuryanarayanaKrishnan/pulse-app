/// Ask Pulse answers that draw on mail (#502): card statements, email
/// receipts and renewal emails the app already keeps, each number tagged
/// with where it came from. When a question needs mail and there is none,
/// the turn carries [AssistantTurn.connectMail] so the sheet shows the
/// "Add your email to check statements" card. Unrelated questions never do.
library;

import '../../data/models.dart';
import 'answer_card.dart';
import 'assistant_mail.dart';
import 'assistant_tools.dart';

typedef RecentPayments = Future<List<Transaction>> Function(DateTime from);

String _money(double v) {
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(v.abs() >= 1000 ? 0 : 2);
  final withCommas = s.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '${neg ? '-' : ''}AED $withCommas';
}

String _m(int minor) => _money(minor / 100);

/// Short form for a row's detail: "AED 250" for whole dirhams.
String _short(int minor) =>
    minor % 100 == 0 ? 'AED ${minor ~/ 100}' : _m(minor);

const _mon = [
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
String _date(DateTime d) => '${d.day} ${_mon[d.month - 1]}';
String _up(DateTime d) => '${d.day} ${_mon[d.month - 1].toUpperCase()}';

/// One card in "what do I owe": the balance and due date, or that its bill is
/// not in yet with what was spent so far. Never "owes AED 0" for an unknown
/// bill (#727).
String cardOweLine(CreditCard c) {
  final name = '${c.name} ••${c.last4}';
  if (!c.billKnown) {
    return '$name: bill not in yet'
        '${c.hasDueDate ? ', due ${_date(c.dueDate)}' : ''}'
        '${c.balance > 0 ? ', ${_money(c.balance)} spent so far' : ''}';
  }
  return '$name: owes ${_money(c.balance)}'
      '${c.hasDueDate ? ', due ${_date(c.dueDate)}' : ''}';
}

/// The line under a mail answer when nothing can be checked yet.
const addEmailLine =
    'Add your email and I will check your statements as they arrive.';

final _connectAsk = RegExp(
  r'^(please )?(connect|add|link|hook up|set up)( my| an| your| the)? (e ?mail|gmail|inbox|mailbox)( account)?$',
);
final _statementAsk = RegExp(r'\bstatements?\b');
final _statementChange = RegExp(
  r'\b(upload|import|add|delete|remove|password|unlock|reprocess|reread|fix)\b',
);
final _receiptAsk = RegExp(
  r'\b(receipts?|e ?mails?|inbox|gmail|mailbox|renewal (e ?mails?|notices?))\b',
);
final _mailChange = RegExp(
  r'\b(connect|disconnect|link|unlink|remove|delete|stop|turn off|forward|send|reply)\b',
);

/// Card-owe questions, the same words as the plain cards answer plus the
/// statement ones ("minimum due", "statement balance").
final cardOweAsk = RegExp(
  r'\b(my cards|card due|cards due|when is my .*due|due date|what do i owe|how much do i owe|card bills?|card balances?|total (card )?balance|minimum (due|payment|amount|to pay)|min (due|payment)|statement balance)\b',
);

/// Mail-only questions: add my email, what is on my statement, what did my
/// emails show. Null when the question is not one of them, or when no mail
/// reader was given (answers then stay exactly as before).
Future<AssistantTurn?> mailAsk(
  String t,
  MailBook book, {
  required RecentPayments recent,
  required void Function(String) step,
  required DateTime now,
}) async {
  if (!book.known) return null;
  if (_connectAsk.hasMatch(t)) {
    if (book.mailboxConnected) {
      return const AssistantTurn(
        'Your email is already connected. Statements and receipts it finds '
        'show up in my answers.',
        [],
        useful: false,
      );
    }
    return const AssistantTurn(
      'Add your email here and I will read your card statements and '
      'receipts from it, read-only.',
      [],
      connectMail: true,
      useful: false,
    );
  }
  if (_statementAsk.hasMatch(t) && !_statementChange.hasMatch(t)) {
    step('Checking your statements');
    return statementAnswer(t, book, recent: recent, now: now);
  }
  if (_receiptAsk.hasMatch(t) && !_mailChange.hasMatch(t)) {
    step('Checking your email receipts');
    return receiptsAnswer(book, recent: recent, now: now);
  }
  return null;
}

/// "What is on my statement?": the newest statement (of the bank the
/// question names, if any) with its balance, minimum and due date as
/// printed, and the payments in its period on that card.
Future<AssistantTurn> statementAnswer(
  String t,
  MailBook book, {
  required RecentPayments recent,
  required DateTime now,
}) async {
  String? bankWord;
  for (final s in book.statements) {
    for (final w in s.bank.toLowerCase().split(RegExp(r'\s+'))) {
      if (w.length >= 3 && RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(t)) {
        bankWord = w;
      }
    }
  }
  final st = book.latest(bankWord: bankWord);
  if (st == null) {
    if (book.mailboxConnected) {
      return const AssistantTurn(
        'Your email is connected, but no statement has been read yet. New '
        'statements show up here once they arrive.',
        [],
        useful: false,
      );
    }
    return const AssistantTurn(
      'I have no statements yet. $addEmailLine You can also add one from '
      'Files on the Statements screen.',
      [],
      connectMail: true,
      useful: false,
    );
  }
  final from = st.periodStart, to = st.periodEnd;
  var rows = <Transaction>[];
  if (st.accountId != null && from != null) {
    final end = to == null
        ? null
        : DateTime(to.year, to.month, to.day).add(const Duration(days: 1));
    rows =
        (await recent(from))
            .where(
              (x) =>
                  x.cardId == st.accountId &&
                  !x.isIncome &&
                  !x.isOwnTransfer &&
                  (end == null || x.date.isBefore(end)),
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
  }
  final period = from != null && to != null
      ? '${_date(from)} – ${_date(to)}'
      : (st.asOf == null ? '' : 'of ${_date(st.asOf!)}');
  final facts = [
    if (st.closingMinor != null) 'balance ${_m(st.closingMinor!)}',
    if (st.minDueMinor != null) 'minimum ${_m(st.minDueMinor!)}',
    if (st.dueDate != null) 'due ${_date(st.dueDate!)}',
  ];
  final total = rows.fold<double>(0, (a, x) => a + x.amount);
  final say = [
    'Your ${st.label} statement${period.isEmpty ? '' : ', $period'}'
        '${facts.isEmpty ? '.' : ': ${facts.join(', ')}.'}',
    if (rows.isNotEmpty)
      '${rows.length} payment${rows.length == 1 ? '' : 's'} on it, '
          '${_money(total)} in all.',
    '(From your ${st.emailed ? 'emailed statement' : 'statement file'}.)',
  ].join(' ');
  final AnswerCard card;
  if (rows.isNotEmpty) {
    card = AnswerCard(
      eyebrow: from != null && to != null
          ? 'STATEMENT · ${_up(from)} – ${_up(to)}'
          : 'STATEMENT',
      headline:
          '${rows.length} payment${rows.length == 1 ? '' : 's'} on your '
          '${st.label} statement',
      rows: [
        for (final x in rows.take(40))
          AnswerRow(
            name: x.merchant,
            amountMinor: (x.amount * 100).round(),
            date: x.date,
            categoryId: x.category.id,
          ),
      ],
      provenance: provenanceLine([st.source, 'your payments']),
      asOf: now,
      totalLabel: 'On this statement',
      confidence: facts.isEmpty
          ? 'Exact from your records'
          : 'Printed on the statement: ${facts.join(', ')}',
      followUps: const ['When is my card due?', 'What is due this week?'],
    );
  } else {
    card = AnswerCard(
      eyebrow: 'STATEMENT',
      headline: 'Your ${st.label} statement',
      rows: [
        AnswerRow(
          name: st.label,
          issuer: st.bank,
          kind: AnswerRowKind.bank,
          amountMinor: st.closingMinor ?? 0,
          date: st.dueDate,
          detail: [
            if (st.minDueMinor != null) 'Minimum ${_m(st.minDueMinor!)}',
            if (st.dueDate != null) 'due ${_date(st.dueDate!)}',
          ].join(', '),
        ),
      ],
      provenance: provenanceLine([st.source]),
      asOf: now,
      totalLabel: 'Statement balance',
      rowNoun: 'statement',
      showTotal: st.closingMinor != null,
      confidence: 'As printed on the statement',
    );
  }
  return AssistantTurn(say, const [], card: card);
}

/// "What did my emails show?": payments matched to email receipts in the
/// last 30 days, receipts still waiting for their charge, and renewals the
/// emails announced.
Future<AssistantTurn> receiptsAnswer(
  MailBook book, {
  required RecentPayments recent,
  required DateTime now,
}) async {
  final since = now.subtract(const Duration(days: 30));
  final matched =
      (await recent(since))
          .where((x) => x.receiptRef != null && !x.isIncome)
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
  final renewals = book.renewals;
  if (matched.isEmpty && renewals.isEmpty && book.receiptsWaiting == 0) {
    if (!book.mailboxConnected) {
      return const AssistantTurn(
        'No email is connected, so there are no receipts to check. '
        '$addEmailLine',
        [],
        connectMail: true,
        useful: false,
      );
    }
    return const AssistantTurn(
      'Nothing from your email in the last 30 days: no receipts matched '
      'and no renewals announced.',
      [],
    );
  }
  final total = matched.fold<double>(0, (a, x) => a + x.amount);
  final say = [
    if (matched.isNotEmpty)
      'In the last 30 days ${matched.length} payment'
          '${matched.length == 1 ? ' was' : 's were'} matched to email '
          'receipts, ${_money(total)} in all.',
    if (book.receiptsWaiting > 0)
      '${book.receiptsWaiting} receipt'
          '${book.receiptsWaiting == 1 ? ' is' : 's are'} waiting for '
          'the card charge.',
    if (renewals.isNotEmpty)
      'Renewal emails: ${renewals.take(3).map((r) => '${r.merchant} on ${_date(r.dueOn)}${r.aedMinor == null ? '' : ' (${_m(r.aedMinor!)})'}').join(', ')}.',
  ].join(' ');
  final AnswerCard card;
  if (matched.isNotEmpty) {
    card = AnswerCard(
      eyebrow: 'FROM YOUR EMAIL · LAST 30 DAYS',
      headline:
          '${matched.length} payment${matched.length == 1 ? '' : 's'} with '
          'a receipt',
      rows: [
        for (final x in matched.take(40))
          AnswerRow(
            name: x.merchant,
            amountMinor: (x.amount * 100).round(),
            date: x.date,
            categoryId: x.category.id,
            detail: 'Email receipt',
          ),
      ],
      provenance: provenanceLine([
        'your email receipts',
        'your payments',
        if (renewals.isNotEmpty) 'renewal emails',
      ]),
      asOf: now,
      rowNoun: 'receipt',
      followUps: const ['What is due this week?', 'Show my subscriptions'],
    );
  } else {
    card = AnswerCard(
      eyebrow: 'RENEWALS · FROM YOUR EMAIL',
      headline:
          '${renewals.length} renewal${renewals.length == 1 ? '' : 's'} '
          'coming',
      rows: [
        for (final r in renewals)
          AnswerRow(
            name: r.merchant,
            amountMinor: r.aedMinor ?? 0,
            date: r.dueOn,
            detail: 'Renewal email',
            trailingLabel: r.aedMinor == null ? 'renews' : null,
          ),
      ],
      provenance: provenanceLine(['renewal emails']),
      asOf: now,
      rowNoun: 'renewal',
      showTotal: renewals.any((r) => r.aedMinor != null),
      totalLabel: 'Coming up',
    );
  }
  return AssistantTurn(say, const [], card: card);
}

/// "What do I owe / when is my card due / what is my minimum?": each card
/// with its current statement's balance, minimum and due date as printed
/// (and which statement), else the balance Pulse tracks.
AssistantTurn cardsOweAnswer(
  List<CreditCard> cards,
  MailBook book,
  DateTime now,
) {
  if (cards.isEmpty) {
    if (book.offerConnect) {
      return const AssistantTurn(
        'You have not added any cards yet. $addEmailLine',
        [],
        connectMail: true,
        useful: false,
      );
    }
    return const AssistantTurn(
      'You have not added any cards yet.',
      [],
      useful: false,
    );
  }
  final sources = <String>['your cards'];
  final lines = <String>[];
  final rows = <AnswerRow>[];
  var fromStatements = 0;
  // With a bill not in yet the sum mixes bills and spending: no "you owe".
  var waiting = 0;
  for (final c in cards) {
    final st = book.latestFor(c);
    final name = '${c.name} ••${c.last4}';
    if (st != null && st.currentOn(now) && st.closingMinor != null) {
      fromStatements++;
      sources.add(st.source);
      lines.add(
        '$name: statement balance ${_m(st.closingMinor!)}'
        '${st.minDueMinor == null ? '' : ', minimum ${_m(st.minDueMinor!)}'}'
        ', due ${_date(st.dueDate!)} (from your '
        '${st.emailed ? 'emailed' : ''}${st.emailed ? ' ' : ''}statement'
        '${st.asOf == null ? '' : ' of ${_date(st.asOf!)}'}).',
      );
      rows.add(
        AnswerRow(
          name: name,
          issuer: c.issuer,
          kind: AnswerRowKind.bank,
          amountMinor: st.closingMinor!,
          date: st.dueDate,
          detail: st.minDueMinor != null
              ? 'Min ${_short(st.minDueMinor!)} · statement'
              : 'From statement',
        ),
      );
    } else {
      if (!c.billKnown) waiting++;
      lines.add(
        '${cardOweLine(c)}'
        '${st?.asOf == null ? '' : ' (last statement ${_date(st!.asOf!)})'}.',
      );
      rows.add(
        AnswerRow(
          name: name,
          issuer: c.issuer,
          kind: AnswerRowKind.bank,
          amountMinor: (c.balance * 100).round(),
          date: c.hasDueDate ? c.dueDate : null,
          detail: c.billKnown ? 'Balance in Pulse' : 'Spent, bill not in yet',
        ),
      );
    }
  }
  final owed = rows.fold<int>(0, (a, r) => a + r.amountMinor);
  final say = [
    if (cards.length > 1 && waiting == 0)
      'You owe ${_m(owed)} across ${cards.length} cards.',
    ...lines,
    if (book.offerConnect) addEmailLine,
  ].join('\n');
  return AssistantTurn(
    say,
    const [],
    connectMail: book.offerConnect,
    card: AnswerCard(
      eyebrow: 'CARDS · WHAT YOU OWE',
      headline: fromStatements == 0
          ? '${cards.length} card${cards.length == 1 ? '' : 's'}'
          : '$fromStatements of ${cards.length} from statements',
      rows: rows,
      provenance: provenanceLine(sources),
      asOf: now,
      totalLabel: waiting == 0 ? 'To pay' : 'So far',
      rowNoun: 'card',
      confidence: fromStatements == 0
          ? 'Exact from your records'
          : 'Statement figures as the bank printed them',
      followUps: const ['What is on my statement?', 'What is due this week?'],
    ),
  );
}

/// Card dues only a statement knows: a card with no due date or balance in
/// Pulse whose current statement has one, and a current card statement not
/// matched to any card yet. Returns the extra rows and their sources.
({
  List<({String what, double amount, DateTime on})> items,
  List<String> sources,
})
statementDues(List<CreditCard> cards, MailBook book, DateTime now) {
  final items = <({String what, double amount, DateTime on})>[];
  final sources = <String>[];
  final used = <String>{};
  for (final c in cards) {
    final st = book.latestFor(c);
    if (st != null) used.add(st.id);
    if (c.hasDueDate && c.balance > 0) continue;
    if (st == null || !st.currentOn(now) || (st.closingMinor ?? 0) <= 0) {
      continue;
    }
    items.add((
      what: '${c.name} ••${c.last4}',
      amount: st.closingMinor! / 100,
      on: st.dueDate!,
    ));
    sources.add(st.source);
  }
  final lonely = <String>{};
  for (final st in book.statements) {
    if (!st.isCard || used.contains(st.id) || st.accountId != null) continue;
    if (!st.currentOn(now) || (st.closingMinor ?? 0) <= 0) continue;
    if (cards.any((c) => st.last4 != null && c.last4 == st.last4)) continue;
    // One row per unmatched card: its newest statement only.
    if (!lonely.add(st.label)) continue;
    items.add((
      what: st.last4 == null ? st.bank : '${st.bank} ••${st.last4}',
      amount: st.closingMinor! / 100,
      on: st.dueDate!,
    ));
    sources.add(st.source);
  }
  return (items: items, sources: sources);
}
