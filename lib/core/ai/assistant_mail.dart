/// What Ask Pulse can read from mail (#502): card statements (emailed or
/// added from Files), renewal emails and email receipts the app already
/// stores. Plain data, so the rules stay testable without Flutter. The real
/// reader (Riverpod) is `AppAssistantMail` in `assistant_providers.dart`.
///
/// Nothing here reads a mailbox: it only looks at what the statement import
/// and the mail detector (#511) already kept on this phone.
library;

import '../../data/models.dart' show CreditCard;
import '../../data/statements.dart';
import '../engine/receipts/mail_renewals.dart';

/// One parsed statement, reduced to what an answer may quote.
class StatementFact {
  const StatementFact({
    required this.id,
    required this.bank,
    this.last4,
    this.accountId,
    this.isCard = true,
    this.emailed = false,
    this.periodStart,
    this.periodEnd,
    this.statementDate,
    this.dueDate,
    this.minDueMinor,
    this.closingMinor,
  });

  final String id;

  /// "Emirates NBD", or "Card" when the bank prints its name only in a logo.
  final String bank;
  final String? last4;

  /// The card or account it was matched to, when known.
  final String? accountId;
  final bool isCard;

  /// Came in by email (Gmail) rather than from Files.
  final bool emailed;
  final DateTime? periodStart, periodEnd, statementDate, dueDate;

  /// As printed on the statement, in fils. Null when it was not read.
  final int? minDueMinor, closingMinor;

  /// The day the statement speaks for.
  DateTime? get asOf => statementDate ?? periodEnd;

  String get label => last4 == null ? bank : '$bank ••$last4';

  /// Still to pay: the due date is today or later.
  bool currentOn(DateTime now) {
    final d = dueDate;
    if (d == null) return false;
    return !DateTime(
      d.year,
      d.month,
      d.day,
    ).isBefore(DateTime(now.year, now.month, now.day));
  }

  /// For the provenance line: "Emirates NBD statement of 22 Nov (email)".
  String get source {
    final on = asOf;
    return '$bank statement'
        '${on == null ? '' : ' of ${on.day} ${_mon[on.month - 1]}'}'
        ' (${emailed ? 'email' : 'file'})';
  }
}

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

/// A statement the parser read, as a fact; null for one still waiting
/// (password, processing, failed), which has nothing to quote yet.
StatementFact? statementFactOf(Statement s) {
  if (s.parse != ParseStatus.parsed) return null;
  final m = s.summary;
  DateTime? day(Object? v) => v is String ? DateTime.tryParse(v) : null;
  int? minor(Object? v) => v is num ? v.toInt() : null;
  final last4 = s.last4 ?? (m['last4'] is String ? m['last4'] as String : null);
  return StatementFact(
    id: s.id,
    bank: s.institution != null
        ? institutionName(s.institution)
        : (s.isCard ? 'Card' : 'Account'),
    last4: last4,
    accountId: s.cardNotSet ? null : s.accountId,
    isCard: s.isCard,
    emailed: s.source == 'gmail',
    periodStart: s.periodStart,
    periodEnd: s.periodEnd,
    statementDate: day(m['statement_date']),
    dueDate: day(m['due_date']),
    minDueMinor: minor(m['min_due_minor']),
    closingMinor: minor(m['closing_balance_minor']),
  );
}

/// Everything mail-sourced an answer may use.
class MailBook {
  const MailBook({
    this.mailboxConnected = false,
    this.statements = const [],
    this.renewals = const [],
    this.receiptsWaiting = 0,
  }) : known = true;

  /// No mail reader was given (tests, demo): answers stay as they were and
  /// never offer to add an email.
  const MailBook.unknown()
    : known = false,
      mailboxConnected = false,
      statements = const [],
      renewals = const [],
      receiptsWaiting = 0;

  final bool known;

  /// A Gmail account is connected and reading.
  final bool mailboxConnected;

  /// Parsed statements, newest first.
  final List<StatementFact> statements;

  /// Renewals the mail detector read from reminder emails, soonest first.
  final List<MailRenewal> renewals;

  /// Email receipts still waiting for their card charge.
  final int receiptsWaiting;

  /// Nothing to check statements with: no mailbox and no statement on the
  /// phone. Only then does a mail question get the "Add your email" card.
  bool get offerConnect =>
      known && !mailboxConnected && !statements.any((s) => s.isCard);

  /// The newest statement for [c]: the card it was matched to, else the same
  /// last four digits.
  StatementFact? latestFor(CreditCard c) {
    StatementFact? best;
    for (final s in statements) {
      if (!s.isCard) continue;
      final same =
          s.accountId == c.id ||
          (s.accountId == null && s.last4 != null && s.last4 == c.last4);
      if (!same) continue;
      final a = s.asOf, b = best?.asOf;
      if (best == null || (a != null && (b == null || a.isAfter(b)))) {
        best = s;
      }
    }
    return best;
  }

  /// The newest statement overall (card or account), optionally only one
  /// whose bank name contains [bankWord].
  StatementFact? latest({String? bankWord}) {
    StatementFact? best;
    for (final s in statements) {
      if (bankWord != null &&
          !s.bank.toLowerCase().contains(bankWord.toLowerCase())) {
        continue;
      }
      final a = s.asOf, b = best?.asOf;
      if (best == null || (a != null && (b == null || a.isAfter(b)))) {
        best = s;
      }
    }
    return best;
  }

  /// The renewal email behind a subscription row, if one is.
  MailRenewal? renewalFor(String merchant, String key) {
    for (final r in renewals) {
      if (renewalIsFor(merchant, key, r)) return r;
    }
    return null;
  }
}

/// Reads the [MailBook]. Never throws: a part that cannot be read is empty.
abstract interface class AssistantMail {
  Future<MailBook> read();
}

/// The provenance line for an answer built from [sources], in the order
/// they were used: "From your cards + Emirates NBD statement of 22 Nov
/// (email) · checked on this phone".
String provenanceLine(List<String> sources) {
  final seen = <String>[];
  for (final s in sources) {
    if (!seen.contains(s)) seen.add(s);
  }
  return 'From ${seen.join(' + ')} · checked on this phone';
}
