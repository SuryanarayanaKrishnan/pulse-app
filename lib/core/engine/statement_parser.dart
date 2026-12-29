/// On-device port of the backend's line-oriented statement parser
/// (`app/services/parsers/statements/layout.py`): PDF text in, a summary
/// (due date, minimum due, balances) and transaction lines out. Pure Dart.
///
/// Credit card sign convention: balances are amounts OWED (a "Cr" balance is
/// negative) and closing = opening + debits - credits. Bank accounts: balances
/// are funds held and closing = opening + credits - debits.
library;

import 'dates.dart';
import 'indian_banks.dart' show indianBankNamed, indianStatementHeading;
import 'institutions.dart';
import 'statement_any.dart';
import 'statement_balance.dart';
import 'statement_cells.dart';
import 'statement_lines.dart';
import 'statement_card.dart';
import 'dedupe.dart' as dd show merchantScore;
import 'types.dart';

enum StatementKind { creditCard, bankAccount }

class Money {
  const Money(this.minor, {this.negative = false, this.marker});
  final int minor; // absolute value
  final bool negative;
  final String? marker; // 'CR' | 'DR'
}

/// Two decimals is the norm; Mashreq NEO accounts print three ("25,000.000")
/// and SIB's transaction history one ("4593.0").
const amountRe =
    r'-?\(?\d{1,3}(?:,\d{2,3})*(?:\.\d{2,3})\)?(?:\s?(?:CR|DR|Cr|Dr|cr|dr))?'
    r'|-?\(?\d+\.\d{1,3}\)?(?:\s?(?:CR|DR|Cr|Dr|cr|dr))?';
final _moneyToken = RegExp(
  r'^(-)?(\()?(\d{1,3}(?:,\d{2,3})*\.\d{2,3}|\d+\.\d{1,3})\)?(?:\s?(CR|DR))?$',
  caseSensitive: false,
);
final _amountToken = RegExp('^(?:$amountRe)\$');

/// '1,234.50', '(12.00)', '-5.00', '250.00 Cr', 'AED 10.00'.
Money? parseMoney(String token) {
  var t = token.trim().replaceAll('−', '-');
  t = t.replaceFirst(RegExp(r'^(?:AED|Dhs?\.?)\s*', caseSensitive: false), '');
  final m = _moneyToken.firstMatch(t);
  if (m == null) return null;
  final minor = parseMinorUnits(m[3]!);
  if (minor == null) return null;
  return Money(
    minor,
    negative: m[1] != null || m[2] != null,
    marker: m[4]?.toUpperCase(),
  );
}

const _month = r'(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*';
const lineDate =
    r'(?:\d{4}-\d{2}-\d{2}'
    r'|\d{1,2}[/.\-]\d{1,2}[/.\-](?:\d{4}|\d{2})(?!\d)'
    '|\\d{1,2}[ \\-]$_month[ \\-,]+(?:\\d{4}|\\d{2})(?!\\d))';
final _rowStart = RegExp(
  '^(?<d1>$lineDate)(?:\\s+(?<d2>$lineDate))?\\s+(?<rest>\\S.*)\$',
  caseSensitive: false,
);
final _rowStartYearless = RegExp(
  r'^(?<d1>\d{1,2}/\d{1,2})(?:\s+(?<d2>\d{1,2}/\d{1,2}))?\s+(?<rest>\S.*)$',
);
const _knownCcy = {
  'AED', 'USD', 'EUR', 'GBP', 'SAR', 'INR', 'PKR', 'QAR', 'KWD', 'BHD', 'OMR',
  'EGP', 'CHF', 'JPY', 'CAD', 'AUD', 'SGD', 'CNY', 'THB', 'TRY', 'LKR', 'PHP',
  'HKD', 'MYR', 'IDR', 'KRW', 'NZD', 'ZAR', //
};
final _openingRow = RegExp(
  r'^(?:opening balance|balance (?:brought forward|b/?f)|previous balance)\b',
  caseSensitive: false,
);
final _closingRow = RegExp(
  r'^(?:closing balance|balance (?:carried forward|c/?f))\b',
  caseSensitive: false,
);
final _creditWords = RegExp(
  r'\b(?:payment received|payment\s*-?\s*thank you|thank you for your payment|'
  r'refund|reversal|cashback|salary|credit interest|deposit)\b',
  caseSensitive: false,
);
final _continuation = RegExp(r"^[A-Za-z0-9][A-Za-z0-9 .,&'*/\-#@()]{1,70}$");

/// A line that is only a date: the row's text and amounts follow on later
/// lines (Mashreq NEO account statements).
final _dateOnly = RegExp('^(?:$lineDate)\$', caseSensitive: false);

/// Bank reference numbers and payment ids inside a row's text
/// ("033AACT26183A6RT", "T_9921b3a9...", an IBAN): noise for a merchant name.
final _refToken = RegExp(r'^(?=[A-Za-z0-9_#]*\d)[A-Za-z0-9_#]{10,}$');

String _cleanDescription(String d) {
  final words = [
    for (final w in d.split(RegExp(r'\s+')))
      if (w.isNotEmpty && w != '/REF/' && !_refToken.hasMatch(w)) w,
  ];
  if (words.isEmpty) return d.trim();
  return words
      .join(' ')
      // What is left of "A/C No: 0111..." and "With Transaction Ref#..."
      // once the numbers are gone.
      .replaceAll(RegExp(r'\bA/C No:?(?=\s|$)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+With Transaction$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .replaceAll(RegExp(r'(?:\s+-)+\s+'), ' - ')
      .replaceAll(RegExp(r'^[\s-]+'), '')
      .replaceAll(RegExp(r'[\s,\-]+$'), '')
      .trim();
}

final _noise = RegExp(
  r'\b(?:page\s+\d+|statement|total|balance|limit|minimum|payment due|due date|'
  r'date|description|amount|transaction|summary|reward|points|customer|please|'
  r'account|iban|swift|vat|trn)\b',
  caseSensitive: false,
);
final _cardNum = RegExp(
  r'(?:card\s*(?:no\.?|number|#)?|credit card)[:\s]*([\dXx*•\- ]{12,25})',
  caseSensitive: false,
);
final _acctNum = RegExp(
  r'(?:account\s*(?:no\.?|number|#)|a/c\s*(?:no\.?)?)[:\s]*([\dXx*\-]*[Xx*]{2,}\d{4}(?![\dXx*\-])|(?:[\dXx*\-]{6,30}|[\dXx*\-]{3,12})(?: [\dXx*\-]{3,12}(?![\w,.])){0,4}(?: \d{2}(?=\s*$|\s{2,}))?)',
  caseSensitive: false,
);
final _otherAccount = RegExp(
  r'\b(?:from|to)\s+account\b',
  caseSensitive: false,
);
final _iban = RegExp(
  r'\bIBAN[:\s]*(AE\d{2}(?: ?[\dXx*]){16,18}[\dXx*]{2})(?![\dXx*])',
  caseSensitive: false,
);
final _ccyLabel = RegExp(
  r'(?<!foreign )(?:account |statement )?currency[:\s]+([A-Z]{3})\b',
  caseSensitive: false,
);
final _period = RegExp(
  r'(?:statement\s+period|period|from)[:\s]*'
  '(?<a>$lineDate)\\s*(?:to|-|–|through|till)\\s*(?<b>$lineDate)',
  caseSensitive: false,
);

class Labels {
  const Labels({
    this.opening = const [
      r'previous (?:statement )?balance',
      r'opening balance',
      r'balance brought forward',
    ],
    this.closing = const [
      r'total amount due',
      r'closing balance',
      r'new balance',
      r'statement balance',
      r'total outstanding(?: balance)?',
      r'balance carried forward',
    ],
    this.minDue = const [
      r'minimum (?:payment|amount)(?: due)?',
      r'min\.? (?:payment|amount)(?: due)?',
    ],
    this.dueDate = const [r'payment due date', r'due date', r'pay(?:ment)? by'],
    this.statementDate = const [
      r'statement date',
      r'statement closing date',
      r'closing date',
    ],
    this.payments = const [
      r'payments?(?: (?:and|&|/) credits?)?',
      r'total credits?',
    ],
    this.purchases = const [
      r'purchases?(?: (?:and|&|/) (?:charges|debits|cash advances?))?',
      r'total debits?',
      r'new charges',
    ],
  });
  final List<String> opening,
      closing,
      minDue,
      dueDate,
      statementDate,
      payments,
      purchases;
}

class Layout {
  const Layout({
    this.labels = const Labels(),
    this.useSecondDate = false,
    this.foreignBeforeLocal = true,
    this.hasBalanceColumn = true,
    this.negativeIsCredit = true,
    this.inferCreditFromText = true,
    this.summaryTable = false,
    this.extraNoise = const [],
    this.yearlessDates = false,
    this.trailingMinusIsCredit = false,
    this.collapseDuplicateAmounts = false,
    this.amountsOnLaterLine = false,
  });
  final Labels labels;
  final bool useSecondDate, foreignBeforeLocal, hasBalanceColumn;
  final bool negativeIsCredit, inferCreditFromText, summaryTable;
  final List<String> extraNoise;

  /// Rows start with `dd/mm` (no year); the year comes from the statement date.
  final bool yearlessDates;

  /// "44.00 -" after the amount marks a credit.
  final bool trailingMinusIsCredit;

  /// "AED 40.89 40.89": the amount is printed twice (original and AED).
  final bool collapseDuplicateAmounts;

  /// A row's amounts can be on a later line, after the rest of the merchant
  /// name (HSBC): the row is finished by the next line that is only amounts.
  final bool amountsOnLaterLine;

  /// The same layout with the options real Mashreq and Sharjah Islamic card
  /// PDFs need, tried when nothing was found with the standard row format.
  /// Credit-card rows where a minus sign means a purchase rather than a refund.
  Layout withNegativeIsDebit() => Layout(
    labels: labels,
    useSecondDate: useSecondDate,
    foreignBeforeLocal: foreignBeforeLocal,
    hasBalanceColumn: hasBalanceColumn,
    negativeIsCredit: false,
    inferCreditFromText: inferCreditFromText,
    summaryTable: summaryTable,
    extraNoise: extraNoise,
    yearlessDates: yearlessDates,
    trailingMinusIsCredit: trailingMinusIsCredit,
    collapseDuplicateAmounts: collapseDuplicateAmounts,
    amountsOnLaterLine: amountsOnLaterLine,
  );

  Layout asYearless() => Layout(
    labels: labels,
    useSecondDate: useSecondDate,
    foreignBeforeLocal: foreignBeforeLocal,
    hasBalanceColumn: hasBalanceColumn,
    negativeIsCredit: negativeIsCredit,
    inferCreditFromText: inferCreditFromText,
    summaryTable: summaryTable,
    extraNoise: extraNoise,
    yearlessDates: true,
    trailingMinusIsCredit: true,
    collapseDuplicateAmounts: true,
    amountsOnLaterLine: amountsOnLaterLine,
  );
}

class StatementLine {
  const StatementLine({
    required this.postedOn,
    required this.description,
    required this.amountMinor,
    required this.direction,
    this.foreignAmountMinor,
    this.foreignCurrency,
    this.balanceMinor,
    this.rawNegative = false,
  });
  final CalDate postedOn;
  final String description;
  final int amountMinor; // positive
  final Direction direction;
  final int? foreignAmountMinor;
  final String? foreignCurrency;
  final int? balanceMinor;

  /// The row's amount was printed with a minus sign.
  final bool rawNegative;

  StatementLine withDescription(String d) => StatementLine(
    postedOn: postedOn,
    description: d,
    amountMinor: amountMinor,
    direction: direction,
    foreignAmountMinor: foreignAmountMinor,
    foreignCurrency: foreignCurrency,
    balanceMinor: balanceMinor,
    rawNegative: rawNegative,
  );
}

class ParsedStatement {
  ParsedStatement(this.kind);
  final StatementKind kind;
  String? institution;
  String currency = 'AED';
  CalDate? periodStart, periodEnd, statementDate, dueDate;
  int? openingMinor, closingMinor, minDueMinor;
  int? totalPaymentsMinor, totalPurchasesMinor;

  /// The card's credit limit, when the statement prints it.
  int? creditLimitMinor;
  String? last4;
  final lines = <StatementLine>[];
  final warnings = <String>[];
  String parser = '';

  /// Parsed with the `dd/mm` row layout.
  bool usedYearless = false;
}

/// A bank account's transaction table: "Debit Credit Balance" columns and an
/// "OPENING BALANCE" line. A consolidated statement that also lists a credit
/// card in its summary is still an account statement.
final _accountTable = RegExp(r'debit\s+credit\s+balance', caseSensitive: false);
final _openingLine = RegExp(
  r'^\s*opening balance\b',
  caseSensitive: false,
  multiLine: true,
);

StatementKind detectKind(String text) =>
    (_accountTable.hasMatch(text) && _openingLine.hasMatch(text)) ||
        // A row for a card bill names a card number too.
        (!_printsMinimum.hasMatch(text) && carriesRunningBalance(text))
    ? StatementKind.bankAccount
    : _headedAsCard(text) ||
          RegExp(
            r'credit card statement|credit card\s*-?\s*statement|minimum due|card number|minimum (?:payment|amount)|'
            r'payment due date|credit limit|main card|\b\d{4} \d{2}[x*]{2} [x*]{4} \d{4}\b|\b\d{4,6}[ ]?x{4,}[ x]*\d{4}\b',
            caseSensitive: false,
          ).hasMatch(text)
    ? StatementKind.creditCard
    : StatementKind.bankAccount;

String? _last4(String num) {
  // "001-520-XXXX4417-01": the figures after the mask, not the branch code.
  final masked = RegExp(
    r'[xX*]{3,} ?(\d{4})(?:-\d{2,3}|\s{2,}.*|\s\d{1,3})?\s*$',
  ).firstMatch(num);
  if (masked != null) return masked[1];
  final tail = num.length > 8 ? num.substring(num.length - 8) : num;
  final digits = tail.replaceAll(RegExp(r'\D'), '');
  return digits.length >= 4 ? digits.substring(digits.length - 4) : null;
}

RegExp _labelRe(List<String> alts) => RegExp(
  '(?<![A-Za-z])(?:${alts.join('|')})(?![A-Za-z])',
  caseSensitive: false,
);

/// Splits trailing money tokens off a row: (leading text, tokens, foreign ccy).
(String, List<String>, String?) _moneyTokens(
  String rest, {
  bool foreignAfter = false,
  bool trailingMinus = false,
}) {
  final parts = rest.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  final tokens = <String>[];
  var i = parts.length;
  while (i > 0 && tokens.length < 4) {
    final tok = parts[i - 1];
    final up = tok.toUpperCase();
    if (trailingMinus &&
        tok == '-' &&
        tokens.isEmpty &&
        i >= 2 &&
        _amountToken.hasMatch(parts[i - 2])) {
      tokens.add('${parts[i - 2]} CR');
      i -= 2;
      continue;
    }
    if ((up == 'CR' || up == 'DR') &&
        i >= 2 &&
        _amountToken.hasMatch(parts[i - 2])) {
      tokens.add('${parts[i - 2]} $up');
      i -= 2;
      continue;
    }
    if (_amountToken.hasMatch(tok)) {
      tokens.add(tok);
      i -= 1;
      continue;
    }
    break;
  }
  String? ccy;
  if (foreignAfter &&
      tokens.length == 1 &&
      i >= 2 &&
      _knownCcy.contains(parts[i - 1]) &&
      _amountToken.hasMatch(parts[i - 2])) {
    ccy = parts[i - 1];
    tokens.add(parts[i - 2]);
    i -= 2;
  }
  return (parts.sublist(0, i).join(' '), tokens.reversed.toList(), ccy);
}

(StatementLine?, String?) _rowToLine(
  CalDate d1,
  CalDate? d2,
  String desc,
  List<String> tokens,
  String? ccyHint,
  StatementKind kind,
  Layout layout,
  int? prevBalance,
) {
  final posted = layout.useSecondDate && d2 != null ? d2 : d1;
  var money = [for (final t in tokens) ?parseMoney(t)];
  if (money.isEmpty) return (null, 'row without amount');
  int? balance;
  if (kind == StatementKind.bankAccount &&
      layout.hasBalanceColumn &&
      money.length >= 2) {
    final bal = money.last;
    balance = (bal.marker == 'DR' || bal.negative) ? -bal.minor : bal.minor;
    money = money.sublist(0, money.length - 1);
  }
  // Separate Debit and Credit columns, the empty one printed as 0.00: the
  // column that holds the amount says which way the money went.
  Direction? columnDir;
  if (kind == StatementKind.bankAccount &&
      money.length == 2 &&
      (money[0].minor == 0) != (money[1].minor == 0)) {
    columnDir = money[0].minor != 0 ? Direction.debit : Direction.credit;
    money = [money[0].minor != 0 ? money[0] : money[1]];
  }
  int? foreignAmt;
  String? foreignCcy;
  final words = desc.split(' ');
  if (layout.collapseDuplicateAmounts &&
      money.length >= 2 &&
      money.last.minor == money[money.length - 2].minor) {
    money = [money.last];
    if (words.isNotEmpty && words.last == 'AED') {
      words.removeLast();
      desc = words.join(' ');
    }
    // "Currency Amount AED Amount" columns (Sharjah Islamic): a foreign
    // purchase prints "GBP 237.34 AED 1,141.30 1,141.30", so the original
    // amount is left at the end of the description.
    if (words.length >= 3 &&
        _knownCcy.contains(words[words.length - 2]) &&
        words[words.length - 2] != 'AED' &&
        _amountToken.hasMatch(words.last)) {
      final fx = parseMoney(words.last);
      if (fx != null && fx.minor > 0) {
        foreignAmt = fx.minor;
        words.removeLast();
        foreignCcy = words.removeLast();
        desc = words.join(' ');
      }
    }
  }
  if (money.length >= 2) {
    final foreign = layout.foreignBeforeLocal
        ? money[money.length - 2]
        : money.last;
    final local = layout.foreignBeforeLocal
        ? money.last
        : money[money.length - 2];
    money = [local];
    foreignAmt = foreign.minor;
    foreignCcy = ccyHint;
    if (foreignCcy == null &&
        words.isNotEmpty &&
        _knownCcy.contains(words.last)) {
      foreignCcy = words.removeLast();
    }
    desc = words.join(' ');
  }
  final amt = money.first;
  if (amt.minor == 0) return (null, 'zero amount');

  Direction? direction;
  String? note;
  if (balance != null && prevBalance != null) {
    final delta = balance - prevBalance;
    if (delta.abs() == amt.minor) {
      direction = delta > 0 ? Direction.credit : Direction.debit;
    } else {
      note = 'running balance does not match amount';
    }
  }
  direction ??= columnDir;
  if (direction == null) {
    if (amt.marker == 'CR') {
      direction = Direction.credit;
    } else if (amt.marker == 'DR') {
      direction = Direction.debit;
    } else if (kind == StatementKind.creditCard &&
        layout.negativeIsCredit &&
        amt.negative) {
      direction = Direction.credit;
    } else if (kind == StatementKind.creditCard && !layout.negativeIsCredit) {
      // Purchases printed as negatives, credits as positives.
      direction = amt.negative ? Direction.debit : Direction.credit;
    } else if (kind == StatementKind.bankAccount && amt.negative) {
      direction = Direction.debit;
    } else if (layout.inferCreditFromText && _creditWords.hasMatch(desc)) {
      direction = Direction.credit;
    } else {
      direction = Direction.debit;
      if (kind == StatementKind.bankAccount) note ??= 'direction assumed debit';
    }
  }
  return (
    StatementLine(
      postedOn: posted,
      description: _cleanDescription(desc),
      amountMinor: amt.minor,
      direction: direction,
      foreignAmountMinor: foreignAmt,
      foreignCurrency: foreignCcy,
      balanceMinor: balance,
      rawNegative: amt.negative,
    ),
    note,
  );
}

String _clip(String s, [int n = 60]) => s.length > n ? s.substring(0, n) : s;

ParsedStatement parseStatementText(
  String text,
  StatementKind kind,
  Layout layout,
) {
  final stmt = ParsedStatement(kind);
  final lines = [
    for (final ln in text.split('\n'))
      if (ln.replaceAll(RegExp(r'[ \t ]+'), ' ').trim() case final c
          when c.isNotEmpty)
        c.replaceFirst(RegExp(r'^- (?=\d{1,2}[-/ ])'), ''),
  ];
  _extractSummary(lines, stmt, layout);
  final rowStart = layout.yearlessDates ? _rowStartYearless : _rowStart;
  final refDate = stmt.statementDate ?? stmt.periodEnd;
  CalDate? rowDate(String? v) {
    if (v == null) return null;
    if (!layout.yearlessDates) return parseDate(v);
    if (refDate == null) return null;
    final parts = v.split('/');
    final day = int.parse(parts[0]), month = int.parse(parts[1]);
    var d = parseDate('$day/$month/${refDate.year}');
    if (d != null && d > refDate)
      d = parseDate('$day/$month/${refDate.year - 1}');
    return d;
  }

  final extraNoise = [
    for (final p in layout.extraNoise) RegExp(p, caseSensitive: false),
  ];
  var prevBalance = kind == StatementKind.bankAccount
      ? stmt.openingMinor
      : null;
  var canContinue = false;
  // A row whose amounts are printed on a later line (foreign purchases:
  // "09/10 10/10 SHOP CITY CTRY", "USD/AED 3.81", "USD -1,140.00 -4,344.72").
  (CalDate, CalDate?, String)? pending;
  final fxRow = RegExp(r'^([A-Z]{3})\s+(-?[\d,]+\.\d{2})\s+(-?[\d,]+\.\d{2})$');
  final bank = kind == StatementKind.bankAccount;
  var pendingLines = 0;
  var sawOpeningRow = false;
  for (final ln in lines) {
    final m = rowStart.firstMatch(ln);
    // "03/07/2026" on its own: the row's text and amounts are on the lines
    // after it.
    if (m == null &&
        layout.amountsOnLaterLine &&
        _dateOnly.hasMatch(ln) &&
        rowDate(ln) != null) {
      pending = (rowDate(ln)!, null, '');
      pendingLines = 0;
      canContinue = false;
      continue;
    }
    if (m == null && pending != null && layout.amountsOnLaterLine) {
      final boundary = _openingRow.hasMatch(ln) || _closingRow.hasMatch(ln);
      final (rest, toks, _) = _moneyTokens(ln);
      final hasAmount = toks.any((t) => (parseMoney(t)?.minor ?? 0) != 0);
      if (!boundary && hasAmount && (rest.isEmpty || bank)) {
        final p = pending;
        pending = null;
        final (line, note) = _rowToLine(
          p.$1,
          p.$2,
          '${p.$3} $rest'.trim(),
          toks,
          null,
          kind,
          layout,
          prevBalance,
        );
        if (line != null) {
          stmt.lines.add(line);
          canContinue = bank;
          if (line.balanceMinor != null) prevBalance = line.balanceMinor;
        }
        if (note != null) stmt.warnings.add('$note: ${_clip(ln)}');
        continue;
      }
      // Bank rows run over several lines of payee, reference and purpose
      // ("IPP TRANSFER", the payee, "Goods or Services Bought", an id).
      final more = bank
          ? !boundary &&
                toks.isEmpty &&
                pendingLines < 8 &&
                pending.$3.length < 240
          : _continuation.hasMatch(ln) &&
                !_noise.hasMatch(ln) &&
                pending.$3.length < 120;
      if (more) {
        pending = (pending.$1, pending.$2, '${pending.$3} $ln'.trim());
        pendingLines++;
        continue;
      }
      pending = null;
    }
    // Bank accounts: "OPENING BALANCE 0.000 0.000 32,252.720" and "Balance
    // brought forward 3,290.770" without a date; the last amount is the
    // balance. The first opening and the last closing are the statement's.
    if (m == null && bank) {
      final open = _openingRow.hasMatch(ln), close = _closingRow.hasMatch(ln);
      if (open || close) {
        final toks = _moneyTokens(ln).$2;
        final v = toks.isEmpty ? null : parseMoney(toks.last);
        if (v != null) {
          final signed = (v.marker == 'DR' || v.negative) ? -v.minor : v.minor;
          if (open) {
            if (!sawOpeningRow &&
                RegExp(r'^opening', caseSensitive: false).hasMatch(ln)) {
              stmt.openingMinor = signed;
              sawOpeningRow = true;
            }
            prevBalance = signed;
          } else if (RegExp(r'^closing', caseSensitive: false).hasMatch(ln)) {
            stmt.closingMinor = signed;
          }
        }
        canContinue = false;
        pending = null;
        continue;
      }
      // "AL HILAL BANK, CARD PAYMENT 0.000 0.000 0.000": the rest of the
      // row above, printed with empty amounts.
      final (rest, toks, _) = _moneyTokens(ln);
      if (canContinue &&
          stmt.lines.isNotEmpty &&
          toks.isNotEmpty &&
          rest.isNotEmpty &&
          toks.every((t) => (parseMoney(t)?.minor ?? 1) == 0) &&
          !_noise.hasMatch(rest) &&
          stmt.lines.last.description.length < 90) {
        final prev = stmt.lines.last;
        stmt.lines[stmt.lines.length - 1] = prev.withDescription(
          _cleanDescription('${prev.description} $rest'),
        );
        canContinue = false;
        continue;
      }
    }
    if (m == null && pending != null) {
      final fx = fxRow.firstMatch(ln);
      if (fx != null && _knownCcy.contains(fx[1])) {
        final p = pending;
        pending = null;
        final (line, note) = _rowToLine(
          p.$1,
          p.$2,
          p.$3,
          [fx[2]!, fx[3]!],
          fx[1],
          kind,
          layout,
          prevBalance,
        );
        if (line != null) {
          stmt.lines.add(line);
          canContinue = false;
        }
        if (note != null) stmt.warnings.add('$note: ${_clip(ln)}');
        continue;
      }
      if (RegExp(r'^[A-Z]{3}/[A-Z]{3}\s+[\d.]+$').hasMatch(ln)) continue;
      pending = null;
    }
    if (m == null) {
      if (canContinue &&
          _continuation.hasMatch(ln) &&
          !_noise.hasMatch(ln) &&
          !extraNoise.any((p) => p.hasMatch(ln)) &&
          _moneyTokens(ln).$2.isEmpty &&
          stmt.lines.last.description.length < 90) {
        final prev = stmt.lines.last;
        stmt.lines[stmt.lines.length - 1] = prev.withDescription(
          '${prev.description} $ln',
        );
      } else {
        canContinue = false;
      }
      continue;
    }
    canContinue = false;
    pending = null;
    final d1 = rowDate(m.namedGroup('d1'));
    final d2 = rowDate(m.namedGroup('d2'));
    if (d1 == null) continue;
    final (desc, tokens, ccyHint) = _moneyTokens(
      m.namedGroup('rest')!,
      foreignAfter:
          !layout.foreignBeforeLocal && kind == StatementKind.creditCard,
      trailingMinus: layout.trailingMinusIsCredit,
    );
    if (tokens.isEmpty &&
        (layout.yearlessDates || layout.amountsOnLaterLine) &&
        desc.length > 3 &&
        !extraNoise.any((p) => p.hasMatch(ln))) {
      pending = (d1, d2, desc);
      pendingLines = 0;
      continue;
    }
    if (tokens.isEmpty || extraNoise.any((p) => p.hasMatch(ln))) continue;
    if (_openingRow.hasMatch(desc) || _closingRow.hasMatch(desc)) {
      final value = parseMoney(tokens.last);
      if (value != null) {
        final signed = kind == StatementKind.bankAccount
            ? ((value.marker == 'DR' || value.negative)
                  ? -value.minor
                  : value.minor)
            : (value.marker == 'CR' ? -value.minor : value.minor);
        if (_openingRow.hasMatch(desc) && stmt.openingMinor == null) {
          stmt.openingMinor = signed;
          if (kind == StatementKind.bankAccount) prevBalance = signed;
        } else if (_closingRow.hasMatch(desc) && stmt.closingMinor == null) {
          stmt.closingMinor = signed;
        }
      }
      continue;
    }
    final (line, note) = _rowToLine(
      d1,
      d2,
      desc,
      tokens,
      ccyHint,
      kind,
      layout,
      prevBalance,
    );
    if (line == null) {
      if (note != null && note != 'zero amount') {
        stmt.warnings.add('skipped row: ${_clip(ln)} ($note)');
      }
      continue;
    }
    if (note != null) stmt.warnings.add('$note: ${_clip(ln)}');
    stmt.lines.add(line);
    canContinue = true;
    if (line.balanceMinor != null) {
      prevBalance = line.balanceMinor;
    } else if (kind == StatementKind.bankAccount) {
      prevBalance = null;
    }
  }
  _finish(stmt);
  return stmt;
}

int? _firstMoney(String line, int after) {
  for (final m in RegExp(amountRe).allMatches(line.substring(after))) {
    final money = parseMoney(m[0]!);
    if (money != null) {
      return (money.negative || money.marker == 'CR')
          ? -money.minor
          : money.minor;
    }
  }
  return null;
}

int _balance(int value, String line, StatementKind kind) {
  if (kind == StatementKind.creditCard) return value;
  return RegExp(r'\bDR\b|-\s?\d', caseSensitive: false).hasMatch(line)
      ? -value.abs()
      : value.abs();
}

final _limitLabel = RegExp(
  r'(?:total\s+)?credit\s+limit',
  caseSensitive: false,
);

void _extractSummary(List<String> lines, ParsedStatement stmt, Layout layout) {
  final l = layout.labels;
  final kind = stmt.kind;
  final patterns = {
    'opening': _labelRe(l.opening),
    'closing': _labelRe(l.closing),
    'min_due': _labelRe(l.minDue),
    'payments': _labelRe(l.payments),
    'purchases': _labelRe(l.purchases),
  };
  final dueRe = _labelRe(l.dueDate), stmtDateRe = _labelRe(l.statementDate);
  final dateFind = RegExp(lineDate, caseSensitive: false);
  final rewardRe = RegExp(
    r'cash ?back|rewards?|points|miles|loyalty',
    caseSensitive: false,
  );

  for (var li = 0; li < lines.length; li++) {
    final ln = lines[li];
    // A cashback box also has an "Opening balance 0.00 67.75" row (before and
    // after); a real balance row carries one amount.
    final inRewards = lines
        .sublist(li < 4 ? 0 : li - 4, li + 1)
        .any(rewardRe.hasMatch);
    final cc = _ccyLabel.firstMatch(ln);
    // "Currency UAE Dirham" names a country first.
    if (cc != null) {
      final c = cc[1]!.toUpperCase();
      if (_knownCcy.contains(c)) stmt.currency = c;
    }
    if (_rowStart.hasMatch(ln) ||
        (layout.yearlessDates && _rowStartYearless.hasMatch(ln))) {
      continue;
    }
    if (stmt.last4 == null) {
      if (kind == StatementKind.creditCard) {
        final cm = _cardNum.firstMatch(ln);
        if (cm != null) stmt.last4 = _last4(cm[1]!.trim());
      } else {
        final im = _iban.firstMatch(ln);
        if (im != null) {
          stmt.last4 = _last4(im[1]!.replaceAll(' ', ''));
        } else if (_acctNum.firstMatch(ln) case final am?
            when !_otherAccount.hasMatch(ln) && _moneyTokens(ln).$2.isEmpty) {
          // Not a transfer row naming another account ("FROM ACCOUNT No:
          // 0190... TO", "ACCOUNT No: 0191... 0.000 0.000 0.000").
          stmt.last4 = _last4(am[1]!);
        }
      }
    }
    if (stmt.periodStart == null) {
      final pm = _period.firstMatch(ln);
      if (pm != null) {
        stmt.periodStart = parseDate(pm.namedGroup('a')!);
        stmt.periodEnd = parseDate(pm.namedGroup('b')!);
      }
    }
    var dueLine = false;
    for (final (rx, target) in [(dueRe, 'due'), (stmtDateRe, 'stmt')]) {
      final mm = rx.firstMatch(ln);
      if (mm == null) continue;
      dueLine = true;
      final dm = dateFind.firstMatch(ln.substring(mm.end));
      final d = dm == null ? null : parseDate(dm[0]!);
      if (d == null) continue;
      if (target == 'due') stmt.dueDate ??= d;
      if (target == 'stmt') stmt.statementDate ??= d;
    }
    if (dueLine) continue;
    if (kind == StatementKind.creditCard && stmt.creditLimitMinor == null) {
      final lm = _limitLabel.firstMatch(ln);
      final lv = lm == null ? null : _firstMoney(ln, lm.end);
      if (lv != null && lv > 0) stmt.creditLimitMinor = lv;
    }
    for (final name in [
      'min_due',
      'opening',
      'closing',
      'purchases',
      'payments',
    ]) {
      final mm = patterns[name]!.firstMatch(ln);
      if (mm == null) continue;
      if (inRewards &&
          (name == 'opening' || name == 'closing') &&
          RegExp(amountRe).allMatches(ln.substring(mm.end)).length >= 2) {
        continue;
      }
      final value = _firstMoney(ln, mm.end);
      if (value == null) continue;
      switch (name) {
        case 'opening':
          stmt.openingMinor ??= _balance(value, ln, kind);
        case 'closing':
          stmt.closingMinor ??= _balance(value, ln, kind);
        case 'min_due':
          stmt.minDueMinor ??= value.abs();
        case 'payments':
          if (kind == StatementKind.creditCard) {
            stmt.totalPaymentsMinor ??= value.abs();
          }
        case 'purchases':
          if (kind == StatementKind.creditCard) {
            stmt.totalPurchasesMinor ??= value.abs();
          }
      }
      break;
    }
  }
  if (layout.summaryTable) _extractSummaryTable(lines, stmt, layout);
  // A bank-specific label list that found no amount due or minimum (the bank
  // changed its wording) falls back to the common labels for those two.
  if (stmt.closingMinor == null || stmt.minDueMinor == null) {
    const common = Labels();
    final closingRe = _labelRe(common.closing), minRe = _labelRe(common.minDue);
    for (var li = 0; li < lines.length; li++) {
      final ln = lines[li];
      if (_rowStart.hasMatch(ln)) continue;
      // Not a cashback or rewards box's own balance.
      if (lines.sublist(li < 4 ? 0 : li - 4, li + 1).any(rewardRe.hasMatch)) {
        continue;
      }
      if (stmt.closingMinor == null) {
        final mm = closingRe.firstMatch(ln);
        final v = mm == null ? null : _firstMoney(ln, mm.end);
        if (v != null && !_labelRe(l.opening).hasMatch(ln)) {
          stmt.closingMinor = _balance(v, ln, kind);
        }
      }
      if (stmt.minDueMinor == null) {
        final mm = minRe.firstMatch(ln);
        final v = mm == null ? null : _firstMoney(ln, mm.end);
        if (v != null) stmt.minDueMinor = v.abs();
      }
    }
  }
  // Shapes seen in real statements whose labels are not on the same line as
  // their values. They only fire on that exact shape, so every layout runs them.
  _enbdSummary(lines, stmt);
  _sibSummary(lines, stmt);
  _fabDates(lines, stmt);
  _unlabelledSummary(lines, stmt);
  _hsbcSummary(lines, stmt);
}

final _valueToken = RegExp('$lineDate|[\\d,]+\\.\\d{2}|\\d+');
final _plainMoney = RegExp(r'^-?[\d,]+\.\d{2}$');

/// Emirates NBD cards print a row of labels and, on the next line, the values:
/// "Credit Limit ... Statement Date  Payment Due Date  Minimum Payment Due"
/// then "19500 15,878.69 28/10/2026 22/11/2026 180.44"; and a second table
/// "Previous Statement Due | Purchase / Cash Advance | Interest/Other Charges |
/// Payments/Credits | Total Payment Due | Current Balance" with six amounts.
void _enbdSummary(List<String> lines, ParsedStatement stmt) {
  final dueRow = RegExp(
    r'statement date.*payment due date.*minimum payment due',
    caseSensitive: false,
  );
  final balRow = RegExp(
    r'total payment due.*current balance',
    caseSensitive: false,
  );
  for (var i = 0; i < lines.length - 1; i++) {
    if (dueRow.hasMatch(lines[i])) {
      final tokens = [
        for (final m in _valueToken.allMatches(lines[i + 1])) m[0]!,
      ];
      if (tokens.length >= 3) {
        final t = tokens.sublist(tokens.length - 3);
        final stmtDate = parseDate(t[0]), due = parseDate(t[1]);
        final min = _plainMoney.hasMatch(t[2]) ? parseMinorUnits(t[2]) : null;
        if (stmtDate != null && due != null && min != null) {
          stmt.statementDate ??= stmtDate;
          stmt.dueDate ??= due;
          stmt.minDueMinor ??= min;
        }
      }
    }
    if (balRow.hasMatch(lines[i])) {
      for (var j = i + 1; j <= i + 3 && j < lines.length; j++) {
        final t = lines[j].split(RegExp(r'\s+'));
        if (t.length == 6 && t.every(_plainMoney.hasMatch)) {
          final v = [for (final x in t) parseMinorUnits(x)!];
          // opening, purchases, charges, payments, closing, current balance
          stmt.openingMinor ??= v[0];
          stmt.totalPurchasesMinor ??= v[1];
          stmt.totalPaymentsMinor ??= v[3];
          stmt.closingMinor ??= v[4];
          break;
        }
      }
    }
  }
}

/// Sharjah Islamic Bank cards print the summary as two unlabelled rows:
/// "14/NOV/2026 510299XXXXXX1234 -100.00 30/NOV/2026 10,000.00"
/// (statement date, card, minimum due, payment due date, limit) and
/// "-4,449.26 -2,113.66 -360.63 5,417.63 -1,505.92" (previous balance,
/// purchases, charges, payments, closing). Negative means owed.
void _sibSummary(List<String> lines, ParsedStatement stmt) {
  final head = RegExp(
    r'^(\d{1,2}/[A-Za-z]{3}/\d{4})\s+(\d{4,6}X+\d{4})\s+(-?[\d,]+\.\d{2})\s+'
    r'(\d{1,2}/[A-Za-z]{3}/\d{4})\s+([\d,]+\.\d{2})$',
    caseSensitive: false,
  );
  for (var i = 0; i < lines.length - 1; i++) {
    final m = head.firstMatch(lines[i]);
    if (m == null) continue;
    final next = _sibValues(lines, i + 1);
    if (next == null) continue;
    CalDate? d(String v) => parseDate(v.replaceAll('/', '-'));
    stmt.statementDate ??= d(m[1]!);
    stmt.dueDate ??= d(m[4]!);
    stmt.last4 ??= _last4(m[2]!);
    stmt.minDueMinor ??= parseMinorUnits(m[3]!.replaceAll('-', ''));
    stmt.creditLimitMinor ??= parseMinorUnits(m[5]!);
    int owed(String v) =>
        -parseMinorUnits(v.replaceAll('-', ''))! * (v.startsWith('-') ? -1 : 1);
    stmt.openingMinor ??= owed(next[0]);
    stmt.totalPurchasesMinor ??= parseMinorUnits(next[1].replaceAll('-', ''));
    stmt.totalPaymentsMinor ??= parseMinorUnits(next[3].replaceAll('-', ''));
    stmt.closingMinor ??= owed(next[4]);
    return;
  }
}

const _ordinalMonth =
    r'(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*';
final _ordinalDate = RegExp(
  '^(\\d{1,2})(?:st|nd|rd|th)\\s+($_ordinalMonth)\\s+(\\d{4})\$',
  caseSensitive: false,
);
final _barePeriod = RegExp(
  '(?<a>$lineDate)\\s*(?:to|-|–|through|till)\\s*(?<b>$lineDate)',
  caseSensitive: false,
);
final _wholeDate = RegExp('^(?:$lineDate)\$', caseSensitive: false);
final _limitRow = RegExp(
  r'^(\d+(?:\.\d{2})?|[\d,]+\.\d{2})\s+([\d,]+\.\d{2})\s+'
  r'(?<d1>\d{1,2}/\d{1,2}/\d{4})\s+(?<d2>\d{1,2}/\d{1,2}/\d{4})\s+'
  r'([\d,]+\.\d{2})$',
);
final _eiRow = RegExp(
  r'^([\d,]+\.\d{2})\s+([\d,]+\.\d{2})\s+([\d,]+\.\d{2})\s+'
  r'(\d{1,2}/\d{1,2}/\d{2,4})\s+([\d,]+\.\d{2})$',
);

/// Summary rows whose labels the PDF text does not keep next to the values.
/// Every shape is matched by what the values are (counts, dates, and for
/// amounts that they add up), not by where the labels landed.
void _unlabelledSummary(List<String> lines, ParsedStatement stmt) {
  // Statement period printed bare ("29-Sep-26 to 28-Oct-26").
  if (stmt.periodStart == null) {
    for (final ln in lines) {
      final pm = _barePeriod.firstMatch(ln);
      final a = pm == null ? null : parseDate(pm.namedGroup('a')!);
      final b = pm == null ? null : parseDate(pm.namedGroup('b')!);
      if (a != null && b != null && a <= b && b.daysSince(a) < 100) {
        stmt.periodStart = a;
        stmt.periodEnd = b;
        break;
      }
    }
  }
  // Emirates Islamic: two lines "11th Oct 2026" / "10th Nov 2026".
  if (stmt.periodStart == null) {
    for (var i = 0; i < lines.length - 1; i++) {
      final a = _ordinal(lines[i]), b = _ordinal(lines[i + 1]);
      if (a != null && b != null && a <= b && b.daysSince(a) < 100) {
        stmt.periodStart = a;
        stmt.periodEnd = b;
        break;
      }
    }
  }
  // A card number on its own line: masked ("4111 XXXX XXXX 1234",
  // "510299XXXXXX1234") or, in SIB's transaction history, in full.
  if (stmt.last4 == null && stmt.kind == StatementKind.creditCard) {
    final mask = RegExp(
      r'^(?:\d{4,6}[ ]?[Xx*]{2,4}[ ]?[Xx*]{2,4}|\d{4}[- ]\d{4}[- ]\d{4}|\d{12})'
      r'[ -]?(\d{4})$',
    );
    for (final ln in lines) {
      final mm = mask.firstMatch(ln);
      if (mm != null) {
        stmt.last4 = mm[1];
        break;
      }
    }
  }
  for (var i = 0; i < lines.length; i++) {
    final ln = lines[i];
    // Emirates NBD: limit, available, statement date, due date, minimum.
    final lm = _limitRow.firstMatch(ln);
    if (lm != null) {
      final sd = parseDate(lm.namedGroup('d1')!);
      final dd = parseDate(lm.namedGroup('d2')!);
      if (sd != null && dd != null && dd > sd) {
        stmt.creditLimitMinor ??= parseMinorUnits(lm[1]!.replaceAll(',', ''));
        stmt.statementDate ??= sd;
        stmt.dueDate ??= dd;
        stmt.minDueMinor ??= parseMinorUnits(lm[5]!);
      }
    }
    // Emirates Islamic: limit, available, minimum due, due date, total due,
    // then "profit/charges  current balance" (negative = credit balance).
    final em = _eiRow.firstMatch(ln);
    if (em != null) {
      final dueDate = parseDate(em[4]!);
      final cur = RegExp(r'^([\d,]+\.\d{2})\s+(-?[\d,]+\.\d{2})$');
      for (var j = i + 1; j < lines.length && j <= i + 4; j++) {
        final cm = cur.firstMatch(lines[j]);
        if (cm == null || dueDate == null) continue;
        stmt.creditLimitMinor ??= parseMinorUnits(em[1]!);
        stmt.minDueMinor ??= parseMinorUnits(em[3]!);
        stmt.dueDate ??= dueDate;
        stmt.closingMinor ??= _signed(cm[2]!);
        break;
      }
    }
    // Six amounts that add up: previous + purchases + charges - payments =
    // total due (Emirates NBD's summary table).
    final t = ln.split(RegExp(r'\s+'));
    if (t.length == 6 && t.every(_plainMoney.hasMatch)) {
      final v = [for (final x in t) _signed(x)];
      if (v[0] + v[1] + v[2] - v[3] == v[4]) {
        stmt.openingMinor ??= v[0];
        stmt.totalPurchasesMinor ??= v[1];
        stmt.totalPaymentsMinor ??= v[3];
        stmt.closingMinor ??= v[4];
      }
    }
  }
  // Mashreq prints the labels as pictures and the dates on their own lines:
  // the earlier of two dates 10 to 40 days apart is the statement date.
  if (stmt.statementDate == null && stmt.dueDate == null) {
    final dates = <CalDate>{
      for (final ln in lines)
        if (_wholeDate.hasMatch(ln) && parseDate(ln) != null) parseDate(ln)!,
    }.toList()..sort();
    for (var i = 0; i + 1 < dates.length; i++) {
      final gap = dates[i + 1].daysSince(dates[i]);
      if (gap >= 10 && gap <= 40) {
        stmt.statementDate = dates[i];
        stmt.dueDate = dates[i + 1];
        break;
      }
    }
  }
}

/// HSBC cards print the figures as "AED 0.00" lines after their labels, and
/// the due date as "2026 December 05". A "CR" suffix means a credit balance.
void _hsbcSummary(List<String> lines, ParsedStatement stmt) {
  final at = lines.indexWhere((l) => l == 'Total Outstanding');
  if (at < 0) return;
  final aed = RegExp(r'^AED ([\d,]+\.\d{2})( CR)?$');
  final vals = <int>[];
  for (var i = at; i < lines.length && i < at + 40 && vals.length < 4; i++) {
    final m = aed.firstMatch(lines[i]);
    if (m != null) {
      final v = parseMinorUnits(m[1]!)!;
      vals.add(m[2] == null ? v : -v);
    }
  }
  // Outstanding, amount over limit, total payable, minimum due.
  if (vals.length == 4) {
    stmt.closingMinor ??= vals[0];
    stmt.minDueMinor ??= vals[3].abs();
  }
  final due = RegExp('^(\\d{4}) ($_ordinalMonth) (\\d{1,2})(?!\\d)');
  for (var i = at; i < lines.length && i < at + 40; i++) {
    final m = due.firstMatch(lines[i]);
    if (m != null) {
      stmt.dueDate ??= parseDate('${m[3]} ${m[2]} ${m[1]}');
      break;
    }
  }
  final lim = RegExp(r'^[\d,.]+ AED ([\d,]+\.\d{2})$');
  for (var i = at; i < lines.length && i < at + 60; i++) {
    final m = lim.firstMatch(lines[i]);
    if (m != null) {
      stmt.creditLimitMinor ??= parseMinorUnits(m[1]!);
      break;
    }
  }
}

CalDate? _ordinal(String ln) {
  final m = _ordinalDate.firstMatch(ln.trim());
  return m == null ? null : parseDate('${m[1]} ${m[2]} ${m[3]}');
}

/// The five SIB summary values. Normally one row; the PDF text can split the
/// closing balance onto a later line, so the first four are read from the row
/// and the fifth from the next lone amount, accepted only when they add up.
List<String>? _sibValues(List<String> lines, int at) {
  final first = lines[at].split(RegExp(r'\s+'));
  if (!first.every(_plainMoney.hasMatch)) return null;
  if (first.length == 5) return first;
  if (first.length != 4) return null;
  for (var j = at + 1; j < lines.length && j <= at + 5; j++) {
    final t = lines[j].trim();
    if (!_plainMoney.hasMatch(t)) continue;
    final v = [...first, t];
    // Negative means owed: previous + purchases + charges + payments = closing.
    final sum = [for (final x in v.take(4)) _signed(x)]
        .fold(0, (a, b) => a + b);
    return sum == _signed(v[4]) ? v : null;
  }
  return null;
}

int _signed(String v) =>
    (v.startsWith('-') ? -1 : 1) * parseMinorUnits(v.replaceAll('-', ''))!;

/// Dubai First (FAB) cards: "CREDIT 22-Oct-2026 16-Nov-2026" (statement date,
/// payment due date); the labels are not extractable from the PDF.
void _fabDates(List<String> lines, ParsedStatement stmt) {
  final re = RegExp(
    r'^CREDIT\s+(\d{1,2}-[A-Za-z]{3}-\d{4})\s+(\d{1,2}-[A-Za-z]{3}-\d{4})$',
  );
  for (final ln in lines) {
    final m = re.firstMatch(ln);
    if (m == null) continue;
    stmt.statementDate ??= parseDate(m[1]!);
    stmt.dueDate ??= parseDate(m[2]!);
    return;
  }
}

void _extractSummaryTable(
  List<String> lines,
  ParsedStatement stmt,
  Layout layout,
) {
  final order = [
    ('opening', layout.labels.opening),
    ('payments', layout.labels.payments),
    ('purchases', layout.labels.purchases),
    ('closing', layout.labels.closing),
    ('min_due', layout.labels.minDue),
  ];
  for (var i = 0; i < lines.length - 1; i++) {
    // Every label match, longest first, so "Previous Statement Balance" is one
    // opening label and not also a "Statement Balance" closing label inside it.
    final found = <(int, int, String)>[
      for (final (name, alts) in order)
        for (final m in _labelRe(alts).allMatches(lines[i]))
          (m.start, m.end, name),
    ]..sort((a, b) => (b.$2 - b.$1).compareTo(a.$2 - a.$1));
    final taken = <(int, int, String)>[];
    for (final f in found) {
      final overlaps = taken.any((t) => f.$1 < t.$2 && t.$1 < f.$2);
      if (!overlaps && !taken.any((t) => t.$3 == f.$3)) taken.add(f);
    }
    final hits = [for (final t in taken) (t.$1, t.$3)]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    if (hits.length < 3) continue;
    final values = [
      for (final t in RegExp(amountRe).allMatches(lines[i + 1]))
        ?parseMoney(t[0]!),
    ];
    if (values.length != hits.length) continue;
    for (var k = 0; k < hits.length; k++) {
      final money = values[k];
      final signed = money.marker == 'CR' ? -money.minor : money.minor;
      switch (hits[k].$2) {
        case 'opening':
          stmt.openingMinor ??= signed;
        case 'closing':
          stmt.closingMinor ??= signed;
        case 'min_due':
          stmt.minDueMinor ??= money.minor;
        case 'payments':
          stmt.totalPaymentsMinor ??= money.minor;
        case 'purchases':
          stmt.totalPurchasesMinor ??= money.minor;
      }
    }
    return;
  }
}

final _arabicLetter = RegExp(r'[\u0600-\u06FF]');
final _latinLetter = RegExp(r'[A-Za-z]');

/// Some statements (Emirates Islamic) print a purchase twice: once in
/// English and once more in Arabic on the line below. The Arabic copy is
/// dropped when it has the same date, direction and amount as a Latin line
/// and either sits right after it or names the same merchant (Muse #269).
void _dropArabicRepeats(ParsedStatement stmt) {
  bool arabic(String d) =>
      _arabicLetter.allMatches(d).length > _latinLetter.allMatches(d).length;
  final drop = <int>{};
  for (var i = 0; i < stmt.lines.length; i++) {
    final a = stmt.lines[i];
    if (!arabic(a.description)) continue;
    for (var j = 0; j < stmt.lines.length; j++) {
      if (j == i || drop.contains(j)) continue;
      final l = stmt.lines[j];
      if (arabic(l.description) ||
          l.postedOn != a.postedOn ||
          l.direction != a.direction ||
          l.amountMinor != a.amountMinor ||
          (a.balanceMinor != null && a.balanceMinor != l.balanceMinor)) {
        continue;
      }
      final adjacent = (j - i).abs() == 1;
      final score = dd.merchantScore(a.description, l.description) ?? 0;
      if (adjacent || score >= 90) {
        drop.add(i);
        break;
      }
    }
  }
  if (drop.isEmpty) return;
  final kept = [
    for (var i = 0; i < stmt.lines.length; i++)
      if (!drop.contains(i)) stmt.lines[i],
  ];
  stmt.lines
    ..clear()
    ..addAll(kept);
  stmt.warnings.add('${drop.length} Arabic repeat line(s) left out');
}

void _finish(ParsedStatement stmt) {
  _dropArabicRepeats(stmt);
  final dates = [for (final l in stmt.lines) l.postedOn]..sort();
  stmt.periodEnd ??= stmt.statementDate ?? (dates.isEmpty ? null : dates.last);
  if (stmt.periodStart == null && dates.isNotEmpty) {
    stmt.periodStart = dates.first;
  }
  final s = stmt.periodStart, e = stmt.periodEnd;
  if (s != null && e != null && s > e) {
    stmt.periodStart = e;
    stmt.periodEnd = s;
  }
  if (dates.isNotEmpty &&
      stmt.periodEnd != null &&
      dates.last > stmt.periodEnd!) {
    stmt.warnings.add('transactions dated after the statement period end');
  }
}

/// Per-bank layouts, mirroring the backend modules.
const _generic = Layout(hasBalanceColumn: false);
final _cardLayouts = <String, Layout>{
  'enbd': const Layout(hasBalanceColumn: false),
  'adcb': const Layout(hasBalanceColumn: false, summaryTable: true),
  'fab': const Layout(hasBalanceColumn: false, useSecondDate: true),
  'hsbc': const Layout(
    hasBalanceColumn: false,
    collapseDuplicateAmounts: true,
    amountsOnLaterLine: true,
    labels: Labels(
      closing: [r'statement balance', r'total amount due', r'closing balance'],
    ),
  ),
  'citi': const Layout(
    hasBalanceColumn: false,
    labels: Labels(
      closing: [r'new balance', r'total amount due', r'closing balance'],
    ),
  ),
  'mashreq': const Layout(
    hasBalanceColumn: false,
    labels: Labels(
      closing: [
        r'statement balance',
        r'total amount due',
        r'total outstanding balance',
        r'closing balance',
      ],
    ),
  ),
  'rakbank': const Layout(hasBalanceColumn: false, foreignBeforeLocal: false),
};
final _accountLayouts = <String, Layout>{
  'enbd': const Layout(
    labels: Labels(opening: [r'opening balance', r'balance brought forward']),
  ),
  'mashreq': _multiLineAccount,
};

/// Bank account rows that can start with a date alone and carry their
/// amounts a few lines later, with Debit, Credit and Balance columns
/// (Mashreq NEO). Also the fallback when a bank layout finds no rows.
const _multiLineAccount = Layout(amountsOnLaterLine: true);

/// Rows that read as payments, refunds or cashback are mostly positive and
/// the rest mostly negative: this issuer prints purchases with a minus.
final _cardCreditWords = RegExp(
  r'payment[- ]received|card payment|\bbonus\b',
  caseSensitive: false,
);

bool _purchasesLookNegative(ParsedStatement s) {
  var creditPos = 0, creditNeg = 0, otherPos = 0, otherNeg = 0;
  for (final l in s.lines) {
    final credit =
        _creditWords.hasMatch(l.description) ||
        _cardCreditWords.hasMatch(l.description);
    if (credit) {
      l.rawNegative ? creditNeg++ : creditPos++;
    } else {
      l.rawNegative ? otherNeg++ : otherPos++;
    }
  }
  return creditPos > creditNeg && otherNeg > otherPos;
}

bool _closes(ParsedStatement s) {
  final o = s.openingMinor, c = s.closingMinor;
  if (o == null || c == null) return false;
  var net = 0;
  for (final l in s.lines) {
    net += l.direction == Direction.debit ? l.amountMinor : -l.amountMinor;
  }
  return c == o + net;
}

/// A statement PDF can hold several accounts (Mashreq NEO's consolidated
/// statement: the Saver, then the Current account), each with its own
/// opening and closing balance. Each comes back as a statement of its own;
/// a one-account statement comes back alone. Empty when nothing was read.
List<ParsedStatement> parseStatements(
  String text, {
  String? institution,
  StatementKind? kind,
}) {
  if (_isSchedule(text) || (institution == null && !_fromABank(text))) {
    return const [];
  }
  // A tax number is masked like a card's.
  text = text.replaceAll(RegExp(r'\bGSTIN\b[^\n]*'), 'GSTIN');
  text = joinCellLines(dayFirstDates(text));
  text = _purchaseDayOnly(_plainDates(text));
  final full = _withYears(text);
  text = _withYears(withoutSideTables(text));
  if (kind != StatementKind.creditCard && isHsbcAccountText(text)) {
    final h = parseHsbcAccount(text);
    if (h != null) return [h];
  }
  final k = kind ?? detectKind(text);
  if (k == StatementKind.bankAccount) {
    final sections = _accountSections(text);
    if (sections.length > 1) {
      final period = _period.firstMatch(text);
      final out = <ParsedStatement>[];
      for (final sec in sections) {
        final p = _parseOne(sec, institution: institution, kind: k);
        if (p == null) continue;
        if (period != null && p.lines.isNotEmpty) {
          final a = parseDate(period.namedGroup('a')!);
          final b = parseDate(period.namedGroup('b')!);
          if (a != null && b != null && a <= b) {
            p.periodStart = a;
            p.periodEnd = b;
          }
        }
        out.add(p);
      }
      // "Opening Balance" printed again in a summary under the rows is the
      // same account, not a second one.
      final summaryOnly =
          out.where((p) => p.lines.isNotEmpty).length == 1 &&
          (institution == null || out.every((p) => p.last4 == null));
      if (out.isNotEmpty && !summaryOnly) return out;
    }
  }
  final one = _parseOne(text, institution: institution, kind: k, full: full);
  return one == null ? const [] : [one];
}

/// Splits a bank statement at each undated "OPENING BALANCE" line. A
/// section runs to the next one, so it carries its own account footer
/// (IBAN) and not the cover page that lists every account.
List<String> _accountSections(String text) {
  final lines = text.split('\n');
  final open = RegExp(r'^\s*opening balance\b', caseSensitive: false);
  final starts = [
    for (var i = 0; i < lines.length; i++)
      if (open.hasMatch(lines[i]) && !_rowStart.hasMatch(lines[i].trim())) i,
  ];
  if (starts.length < 2) return [text];
  return [
    for (var j = 0; j < starts.length; j++)
      lines
          .sublist(
            starts[j],
            j + 1 < starts.length ? starts[j + 1] : lines.length,
          )
          .join('\n'),
  ];
}

/// Parses statement text for [institution] (null = generic layout). Returns
/// null when no transaction lines were found.
ParsedStatement? parseStatement(
  String text, {
  String? institution,
  StatementKind? kind,
}) {
  // A consolidated file holds several accounts: this gives the first one;
  // [parseStatements] gives them all.
  final all = parseStatements(text, institution: institution, kind: kind);
  return all.isEmpty ? null : all.first;
}

/// Rows dated "Nov 30, 2026", "15 Jan '26" or "03Mar26" as "30 Nov 2026", and
/// "MAY19", "04MAY" or "October 1" as "19 MAY".
String _plainDates(String text) => text
    // "17 Oct - 16 Nov 2026": the first day has a year too.
    .replaceAllMapped(
      RegExp(
        '\\b(\\d{1,2}) ($_month) (-|–|to) (\\d{1,2}) ($_month) (20\\d{2})\\b',
        caseSensitive: false,
      ),
      (m) {
        final a = parseDate('${m[1]} ${m[2]} ${m[6]}');
        final b = parseDate('${m[4]} ${m[5]} ${m[6]}');
        if (a == null || b == null) return m[0]!;
        final y = a > b ? b.year - 1 : b.year;
        return '${m[1]} ${m[2]} $y ${m[3]} ${m[4]} ${m[5]} ${m[6]}';
      },
    )
    // "01/Apr/2026", but not the head of a Sharjah Islamic card summary.
    .replaceAllMapped(
      RegExp(
        '(?<=^[ \\t]*(?:\\d{1,2}/$_month/\\d{2,4}[ \\t]+)?)(\\d{1,2})/($_month)/(\\d{2,4})(?=[ \\t]+(?!\\d{4,6}X))',
        caseSensitive: false,
        multiLine: true,
      ),
      (m) => '${m[1]!.padLeft(2, '0')} ${m[2]} ${m[3]}',
    )
    .replaceAllMapped(
      RegExp(
        '(?<=\\S[ \\t]*)\\b($_month) ?(\\d{1,2}), (\\d{4})\\b',
        caseSensitive: false,
      ),
      (m) => '${m[2]!.padLeft(2, '0')} ${m[1]} ${m[3]} ',
    )
    .replaceAllMapped(
      RegExp(
        '^([ \\t]*)($_month) ?(\\d{1,2})(?:([ \\t]+)($_month) ?(\\d{1,2}))?(?=[ \\t]{2,}\\S)',
        caseSensitive: false,
        multiLine: true,
      ),
      (m) =>
          '${m[1]}${m[3]!.padLeft(2, '0')} ${m[2]}${m[5] == null ? '' : '${m[4]}${m[6]!.padLeft(2, '0')} ${m[5]}'}',
    )
    .replaceAllMapped(
      RegExp(
        '^([ \\t]*)(\\d{2})($_month)(?:([ \\t]{2,})(\\d{2})($_month))?(?=[ \\t]{2,}\\S)',
        caseSensitive: false,
        multiLine: true,
      ),
      (m) =>
          '${m[1]}${m[2]} ${m[3]}${m[4] == null ? '' : '${m[4]}${m[5]} ${m[6]}'}',
    )
    .replaceAllMapped(
      RegExp(
        '^(\\s*)($_month) ?(\\d{1,2}),? (\\d{4})(?=\\s)(?!\\s*(?:-|–|to\\b|till\\b))',
        caseSensitive: false,
        multiLine: true,
      ),
      (m) => '${m[1]}${m[3]!.padLeft(2, '0')} ${m[2]} ${m[4]} ',
    )
    .replaceAllMapped(
      RegExp("(\\d{1,2} $_month) ['’](\\d{2})(?!\\d)", caseSensitive: false),
      (m) => '${m[1]} 20${m[2]}',
    )
    .replaceAllMapped(
      RegExp(
        '^(\\s*)(\\d{2})($_month)(\\d{2})(?=\\s)',
        caseSensitive: false,
        multiLine: true,
      ),
      (m) => '${m[1]}${m[2]} ${m[3]} 20${m[4]}',
    );

/// "Posting Date  Transaction Date": the first of two dates is when the bank
/// booked it. Only the day of the payment itself is kept.
String _purchaseDayOnly(String text) {
  final lines = text.split('\n');
  final booked = RegExp(
    r'\b(?:post(?:ing|ed)?|value|val\.?|book(?:ing|ed)?)\b',
    caseSensitive: false,
  );
  final made = RegExp(
    r'\b(?:trans(?:action)?|tran|trx|txn|sale|purchase)\b',
    caseSensitive: false,
  );
  final day = RegExp(r'\bdate\b', caseSensitive: false);
  var swap = false;
  for (var i = 0; i < lines.length && !swap; i++) {
    final b = booked.firstMatch(lines[i]);
    final t = b == null ? null : made.allMatches(lines[i], b.end).firstOrNull;
    if (b == null || t == null || t.start - b.end > 16) continue;
    // "Date  Value Date  Transaction details" is the other way round.
    final before = lines[i].substring(0, b.start);
    if (day.hasMatch(before) || made.hasMatch(before)) return text;
    final next = i + 1 < lines.length ? lines[i + 1] : '';
    // "Post  Trans  Transaction details" does without the word.
    if (day.allMatches('${lines[i]} $next').length < 2 &&
        !RegExp(
          r'^\s*post(?:ed|ing)?\s{2,}trans\s{2,}',
          caseSensitive: false,
        ).hasMatch(lines[i])) {
      continue;
    }
    swap = true;
  }
  if (!swap) return text;
  const one = '(?:$lineDate|\\d{1,2}[ \\-]?$_month(?![ \\-]?\\d))';
  final two = RegExp(
    '^(\\s*(?:\\d{1,4}\\s+)?)($one)(\\s+)($one)(?=\\s)',
    caseSensitive: false,
  );
  return [
    for (final l in lines)
      l.replaceFirstMapped(
        two,
        (m) => '${m[1]}${m[4]}${m[3]}${' ' * m[2]!.length}',
      ),
  ].join('\n').replaceAll(_bookedFirst, 'Date');
}

final _bookedFirst = RegExp(
  r'\b(?:value|posting) +date(?= {1,12}(?:transaction|tran|txn|posting) +date)',
  caseSensitive: false,
);

/// A hotel's folio, a fund's units: lists of dated amounts on no bank account.
final _notABank = RegExp(
  r'\b(?:guest folio|folio no\b|registration no\b[^\n]*\bguest\b|tax invoice(?! ?/? ?(?:cum )?statement)|unit balance|nav on|itinerary|booking id|credit report|credit bureau|inpatient|outpatient|patient name|final bill|proforma|quotation|policy schedule|benefit illustration|sum assured|investor leaflet|hypothetical example|salary slip|pay ?slip|specimen|tenancy|landlord|post-? ?dated cheques?|wallet (?:id|transaction|summary|statement)|not a (?:bank|card)|(?:customer|member|vendor|supplier|tenant) ledger|cust(?:omer|\.)? code|amount receivable|ageing\b|trading account|brokerage|demat|securities llc|petty cash|cash book|sample (?:account )?statement)\b',
  caseSensitive: false,
);

/// A shop's ledger, a toll account and a school's fees have dates, amounts and
/// even balances, and calls itself a statement of account. Only a bank's paper
/// says above its rows whose it is: a bank by name, or a card.
bool _fromABank(String text) {
  final top = text
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .takeWhile(
        (l) => !(_datedRow.hasMatch(l) && RegExp(r'\d\.\d{2}\b').hasMatch(l)),
      )
      .take(40)
      .join('\n');
  return _bankish.hasMatch(top) ||
      indianStatementHeading(text).isIndian ||
      institutions.all.any(
        (i) => [i.name, ...i.aliases].any(
          (n) =>
              n.length > 2 &&
              RegExp(
                '(?<![A-Za-z])${RegExp.escape(n)}(?![A-Za-z])',
                caseSensitive: false,
              ).hasMatch(top),
        ),
      );
}

final _bankish = RegExp(
  r'\b(?:bank|banking|iban|ifsc|micr|swift|(?:credit|covered|debit|charge) card|card [\dxX*]{4}|monthly statement|card (?:statement|account|number|no|ending|summary)|(?:card|bank) ?statement|statement of card|value date\b[^\n]*\bbalance|\d{6}[xX*]{6}\d{4})\b',
  caseSensitive: false,
);

/// A loan's repayment table: instalments with their principal and interest,
/// none of them paid. Not a statement, whatever the page is called.
bool _isSchedule(String text) =>
    _notABank.hasMatch(
      text.split('\n').take(18).where((l) => !_datedRow.hasMatch(l)).join('\n'),
    ) ||
    // "Premium due date   Base premium   GST   Total premium".
    RegExp(
      r'^\s*(?:premium|instal?l?ment|emi|rent|fee) due (?:date|on)\b[^\n]*\b(?:premium|instal?l?ment|emi|rent|fee|amount)\b',
      caseSensitive: false,
      multiLine: true,
    ).hasMatch(text) ||
    RegExp(
          r'^(?=[^\n]*\bprincipal\b)(?=[^\n]*\binterest\b)(?=[^\n]*\b(?:emi|instal?l?ment|repayments?|due date|opening|closing|outstanding|remaining)\b)[^\n]*$',
          caseSensitive: false,
          multiLine: true,
        ).hasMatch(text) &&
        !RegExp(
          r'\b(?:card statement|statement of account|account statement|closing balance|total amount due|minimum (?:amount |payment )?due)\b',
          caseSensitive: false,
        ).hasMatch(text);

/// The title of a table that lists no payments: instalments still to come,
/// deposits held, cheques in clearing, points.
final _sideTitle = RegExp(
  r'\b(?:(?:easy )?(?:payment|instal?l?ment) plans?(?: summary)?$|plan summary|emi (?:balances?|details|summary)|emi\b.{0,30}\bon credit cards?|fee type|instal?l?ments? (?:yet|not yet|to be|still|due|remaining|schedule)|amorti[sz]ation|repayment schedule|upcoming|reminders?|due to run|to be billed|(?:fixed|time|term|recurring|wakala) deposits?|deposits? (?:held|summary|as on)|subject to (?:realisation|clearance)|cheques? (?:status|deposited|in clearing|issued)|uncleared|unposted|pending|not yet (?:posted|billed|cleared)|points|rewards?|miles|(?:rate|fee|charge|tariff)s? (?:change|revision)s?|revised (?:rates?|fees?|charges)|future|scheduled)\b',
  caseSensitive: false,
);

final _rewardsCard = RegExp(
  r'\b(?:rewards?|miles|points)\b[^\n]{0,20}?\bcard(?: (?:e-?)?statement)?\s*$',
  caseSensitive: false,
);

/// The header of a table of payments.
final _paymentsHeader = RegExp(
  r'^(?=.*\bdate\b)(?=.*\b(?:description|narration|details?|particulars|transactions?|merchant|activity|remarks)\b)(?=.*\b(?:amount|balance|debit|credit|withdrawals?|deposits?)\b)',
  caseSensitive: false,
);

/// [text] without the tables that hold no payments, title and all.
String withoutSideTables(String text) {
  final money = RegExp(r'\d\.\d{2}\b');
  final date = RegExp('^\\s*(?:$lineDate)', caseSensitive: false);
  final out = <String>[];
  var skipping = false;
  for (final l in text.split('\n')) {
    if (skipping) {
      if (!_paymentsHeader.hasMatch(l) || _sideTitle.hasMatch(l)) continue;
      skipping = false;
    } else if (_sideTitle.hasMatch(l) &&
        !money.hasMatch(l) &&
        !date.hasMatch(l) &&
        !_paymentsHeader.hasMatch(l) &&
        // "Membership Rewards Credit Card" is a card's name.
        !_rewardsCard.hasMatch(l) &&
        // The second line of a header ("Reward / Points") is part of it.
        !out.reversed
            .where((x) => x.trim().isNotEmpty)
            .take(2)
            .any(_paymentsHeader.hasMatch) &&
        l.trim().length < 110) {
      // Only when dated lines follow at once; "Pending" alone is a word.
      skipping = true;
      continue;
    }
    out.add(l);
  }
  return out.join('\n');
}

final _rupeeColumn = RegExp(
  r'\(\s*(?:in )?(?:rs\.?|inr|₹|`)\s*\)',
  caseSensitive: false,
);

final _printsMinimum = RegExp(
  r'\bminimum (?:amount |payment )?due\b|\bcredit card (?:monthly )?statement\b',
  caseSensitive: false,
);

final _aCard = RegExp(
  r'\b(?:(?:credit|covered|cash ?back|titanium|platinum|signature|infinite) card|card (?:statement|ending|no|number))\b',
  caseSensitive: false,
);

/// A card statement says so at the top, and never calls itself an account's.
bool _headedAsCard(String text) {
  final top = text
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(12)
      .where((l) => !_datedRow.hasMatch(l))
      .join('\n');
  return RegExp(
        r'\b(?:credit|covered|charge) card\b|\bcard (?:statement|e-?statement|ending|no\b|number)|\byour \w+ card\b',
        caseSensitive: false,
      ).hasMatch(top) &&
      !RegExp(
        r'\b(?:account statement|savings|current account|iban)\b',
        caseSensitive: false,
      ).hasMatch(top) &&
      !RegExp(
        r'\bwithdrawals?\b[^\n]*\bdeposits?\b|\bdeposits?\b[^\n]*\bwithdrawals?\b',
        caseSensitive: false,
      ).hasMatch(text);
}

/// "Quarterly profit", "year ended": dates a month or more apart, each with a
/// figure and no balance, list what is to come or an example, not payments.
bool _farApart(ParsedStatement s) {
  if (s.lines.length < 3) return false;
  final days = [for (final l in s.lines) l.postedOn]
    ..sort((a, b) => a.daysSince(b));
  for (var i = 1; i < days.length; i++) {
    if (days[i].daysSince(days[i - 1]) < 28) return false;
  }
  return true;
}

bool _sameCardRows(
  List<CardRow> a,
  List<StatementLine> b, {
  bool ownLayout = false,
}) {
  if (a.length != b.length) return false;
  // The same rows, the bank's layout knowing which of two dates is the day of
  // the purchase.
  if (ownLayout &&
      [
        for (var i = 0; i < a.length; i++)
          a[i].amountMinor == b[i].amountMinor &&
              a[i].direction == b[i].direction &&
              a[i].date.daysSince(b[i].postedOn).abs() <= 5,
      ].every((x) => x)) {
    return true;
  }
  String key(CalDate d, int m, Direction x) => '${d.toIso()} $m ${x.name}';
  final left = [for (final l in b) key(l.postedOn, l.amountMinor, l.direction)];
  return a.every((r) => left.remove(key(r.date, r.amountMinor, r.direction)));
}

bool _sameProven(List<ProvenRow> a, List<StatementLine> b) {
  String key(CalDate d, int m, Direction x) => '${d.toIso()} $m ${x.name}';
  final left = [for (final l in b) key(l.postedOn, l.amountMinor, l.direction)];
  return a.length == b.length &&
      a.every((r) => left.remove(key(r.date, r.amountMinor, r.direction)));
}

bool _sameRows(List<BalancedRow> a, List<StatementLine> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    // The rows may be listed newest first.
    final l = b[i];
    if (!a.any(
      (r) =>
          r.date == l.postedOn &&
          r.amountMinor == l.amountMinor &&
          r.direction == l.direction,
    )) {
      return false;
    }
  }
  return true;
}

/// The account's or card's digits from the lines above the first row, when
/// no label gave them ("Account ending 2931", "Savings Account - XXXX9473").
String? _headingDigits(String text) {
  final re = RegExp(
    r'\b(?:account|a/c|acct|card)\b[^\n]{0,40}?(?:\bending(?: with| in)?\s*:?\s+|[xX*•#]{2,}[xX*•# \-]*)(\d{4})(?!\d)',
    caseSensitive: false,
  );
  // A masked number on a line of its own, or the first thing under its label.
  final masked = RegExp(
    r'^\s*(?:\d{4,6}[xX*•]{4,}|(?:\d{4}|[xX*•]{4})(?:[ \-]+[xX*•\d]{4}){2}[ \-]+[xX*•]{0,2})(\d{4})(?!\d)',
  );
  final last = RegExp(
    r'(?:^|[\s\-]|\b\d{4,6})[xX*•]{4,}(\d{4})(?:-\d{2,3})?\s*$',
  );
  // "Savings Account - 09910100001884" in full.
  final whole = RegExp(
    r'\b(?:savings?|current|salary|nre|nro) (?:account|a/c)(?: (?:no\.?|number))?\s*[:\-]?\s*\d{5,14}(\d{4})(?!\d)',
    caseSensitive: false,
  );
  // "Account 1911 5520 7733 68 (AED)", "Account: 1002983154".
  final plain = RegExp(
    r'\b(?:account|a/c|acct|(?:transactions? list|statement)(?= -))(?: (?:no\.?|number))?(?: \((?:AED|INR)\))?\s*[:\-]?\s*(?:[A-Z]{2}\d{2} )?(\d(?:[ \-]?\d){7,21})(?![\d,./\-]|\s*(?:to|-)\s*\d)',
    caseSensitive: false,
  );
  final dashed = RegExp(r'\b\d{4}(?:[- ][xX*#]{4}){2}[- ](\d{4})(?!\d)');
  // "Transactions List - A NAME (INR) - 623501559045".
  final atEnd = RegExp(
    r'\b(?:list|account|statement)\b[^\n]* - (\d{9,18})\s*$',
    caseSensitive: false,
  );
  final sixShown = RegExp(
    r'\b\d{4}[ \-]\d{2}[xX*]{2}[ \-][xX*]{4}[ \-](\d{4})\b',
  );
  final amex = RegExp(r'\b[xX*]{4}-[xX*]{6}-\d(\d{4})\b');
  final person = RegExp(
    r'\b(?:customer|cust\.?|cif|pan|mobile|phone|crn|user) ?(?:id|no\.?|number)?\s*:',
    caseSensitive: false,
  );
  String? alone;
  final head = text.split('\n').take(45).toList();
  for (var i = 0; i < head.length; i++) {
    var l = head[i];
    // Tax and identity numbers are masked too.
    if (RegExp(r'\bGST(?:IN)?\b|\bPAN\b').hasMatch(l)) continue;
    // "Account number" with the number on the next line.
    if (i + 1 < head.length &&
        RegExp(
          r'^\s*(?:account|a/c|card)(?: (?:no\.?|number))?\s*:?\s*$',
          caseSensitive: false,
        ).hasMatch(l)) {
      l = '${l.trim()} ${head[i + 1].trim()}';
    }
    if (_datedRow.hasMatch(l) && RegExp(r'\d\.\d{2}\b').hasMatch(l)) {
      break;
    }
    final m =
        re.firstMatch(l) ??
        masked.firstMatch(l) ??
        whole.firstMatch(l) ??
        dashed.firstMatch(l) ??
        sixShown.firstMatch(l) ??
        amex.firstMatch(l);
    if (m != null) return m[1];
    final p = person.hasMatch(l)
        ? null
        : plain.firstMatch(l)?[1] ?? atEnd.firstMatch(l)?[1];
    if (p != null) {
      final digits = p.replaceAll(RegExp(r'\D'), '');
      return digits.substring(digits.length - 4);
    }
    // "Transactions List - A NAME (INR) - XXXXXXXX7053", "021-XXXX4320".
    if (!person.hasMatch(l)) alone ??= last.firstMatch(l)?[1];
  }
  return alone;
}

final _dayMonthRow = RegExp(
  '^(\\s*)(\\d{1,2}[ \\-]$_month)(?:\\s+(\\d{1,2}[ \\-]$_month))?(?=\\s+[^\\d\\s,]|\\s*\\||\\s+\\d{6,}\\s|\\s{2,}\\d+[\\-&A-Za-z]*[A-Za-z])',
  caseSensitive: false,
);

/// Rows dated "02-Oct" get the year of the statement they are in, so every
/// reader sees a full date. Of two dates ("24 Sep  23 Sep") the day of the
/// purchase is kept.
String _withYears(String text) {
  final lines = text.split('\n');
  final rows = [for (final l in lines) _dayMonthRow.firstMatch(l)];
  if (rows.nonNulls.length < 2) return text;
  final period = _period.firstMatch(text)?.namedGroup('b');
  CalDate? end = period == null ? null : parseDate(period);
  if (end == null) {
    final range = RegExp(
      '($lineDate)\\s*(?:to|-|–|through|till)\\s*($lineDate)',
      caseSensitive: false,
    ).firstMatch(text);
    final any = RegExp(lineDate, caseSensitive: false).firstMatch(text);
    end = parseDate(range?[2] ?? any?[0] ?? '');
  }
  if (end == null) return text;
  final close = end;
  final postFirst = RegExp(
    r'post(?:ing|ed)?\s*date\b.{0,12}\btran(?!\S*\s+(?:details|desc|particulars))',
    caseSensitive: false,
  ).hasMatch(text);
  for (var i = 0; i < lines.length; i++) {
    final m = rows[i];
    if (m == null) continue;
    final day = postFirst ? (m[3] ?? m[2]!) : m[2]!;
    final spaced = day.replaceAll('-', ' ');
    var d = parseDate('$spaced ${close.year}');
    if (d == null) continue;
    if (d.daysSince(close) > 10) d = parseDate('$spaced ${close.year - 1}');
    if (d == null) continue;
    lines[i] = '${m[1]}$spaced ${d.year}${lines[i].substring(m.end)}';
  }
  return lines.join('\n');
}

/// "Payment Due Date   Total Dues   Minimum Amount Due" with its figures on
/// the next line looks like a dated row and is not one.
String _withoutDueRow(String text) {
  final lines = text.split('\n');
  final figuresOnly = RegExp('^\\s*(?:$lineDate)[\\d\\s.,]*\$');
  for (var i = 1; i < lines.length; i++) {
    if (RegExp(r'\bdue date\b', caseSensitive: false).hasMatch(lines[i - 1]) &&
        figuresOnly.hasMatch(lines[i]) &&
        _endsInAmount.hasMatch(lines[i])) {
      lines[i] = '';
    }
  }
  return lines.join('\n');
}

final _datedRow = RegExp('^\\s*(?:$lineDate)\\s', caseSensitive: false);
final _endsInAmount = RegExp(
  r'\d\.\d{2}\s*(?:cr|dr)?\s*$',
  caseSensitive: false,
);

/// A purchase abroad can put the shop on the dated line and the rate and the
/// amount on the next ("OMR 82.500 @ 9.6242 794.00"): one row again.
String _joinSplitRows(String text) {
  final lines = text.split('\n');
  // American Express prints the "CR" of a payment on the line under it.
  final mark = RegExp(r'^\s{20,}CR\s*$');
  final foreign = RegExp(r'^\s*[A-Z]{3}\s+[\d,]+(?:\.\d+)?\s*(?:@|x|rate)');
  final out = <String>[];
  for (final l in lines) {
    if (out.isNotEmpty &&
        mark.hasMatch(l) &&
        _endsInAmount.hasMatch(out.last)) {
      out.last = '${out.last.trimRight()} CR';
      continue;
    }
    if (out.isNotEmpty &&
        foreign.hasMatch(l) &&
        _endsInAmount.hasMatch(l) &&
        _datedRow.hasMatch(out.last) &&
        !_endsInAmount.hasMatch(out.last)) {
      final amount = RegExp(
        r'[\d,]+\.\d{2}\s*(?:cr|dr)?\s*$',
        caseSensitive: false,
      ).firstMatch(l)![0]!;
      out.last = '${out.last.trimRight()} $amount';
    } else {
      out.add(l);
    }
  }
  return out.join('\n');
}

/// Card statements with a Debit and a Credit column mark a payment only by
/// where its amount stands: it gets the "CR" other banks print.
String _creditColumn(String text) {
  final lines = text.split('\n');
  final head = RegExp(
    r'\bdebits?\b[^\n]{0,14}?\s{2,}(credits?\b[^\n]*?)\s*$',
    caseSensitive: false,
  );
  int? debitAt, creditAt;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final h = head.firstMatch(l);
    if (h != null && !_datedRow.hasMatch(l)) {
      creditAt = l.trimRight().length;
      debitAt = creditAt - h[1]!.length;
      continue;
    }
    if (creditAt == null || !_datedRow.hasMatch(l)) continue;
    final t = l.trimRight();
    if (!RegExp(r'\d\.\d{2}$').hasMatch(t)) continue;
    if (RegExp(r'\d\.\d{2}\s+[\d,]+\.\d{2}$').hasMatch(t)) continue;
    // Past the debit column's end by more than half the credit column.
    if (t.length > (debitAt! + creditAt) / 2) lines[i] = '$t CR';
  }
  return lines.join('\n');
}

/// Card rows that end in "D" or "C" ("3,066.25 D", SBI Card): spelled out so
/// the usual markers read them.
String _spellMarkers(String text) {
  // "- 12.00": the sign belongs to the figure.
  text = text.replaceAllMapped(
    RegExp(r'(\s)- (?=[\d,]+\.\d{2}\s*$)', multiLine: true),
    (m) => '${m[1]}-',
  );
  final re = RegExp(r'(\d\.\d{2}) {1,3}([DC])[ \t]*$', multiLine: true);
  if (re.allMatches(text).length < 2) return text;
  return text.replaceAllMapped(re, (m) => '${m[1]} ${m[2]}R');
}

ParsedStatement? _parseOne(
  String text, {
  String? institution,
  StatementKind? kind,
  // The page with its side tables, for when a payment table was taken for one.
  String? full,
}) {
  var k = kind ?? detectKind(text);
  final whole = text;
  // The totals printed on a card statement settle its rows for certain.
  final byTotals =
      (k == StatementKind.creditCard ||
              (_aCard.hasMatch(text) && !carriesRunningBalance(text))
          ? cardRowsByTotals(_joinSplitRows(text))
          : null) ??
      (kind == StatementKind.creditCard || _headedAsCard(text)
          ? cardRowsByCells(text)
          : null);
  if (byTotals != null) k = StatementKind.creditCard;
  if (k == StatementKind.creditCard) {
    text = _spellMarkers(_creditColumn(_joinSplitRows(_withoutDueRow(text))));
  }
  final layout = k == StatementKind.creditCard
      ? (_cardLayouts[institution] ?? _generic)
      : (_accountLayouts[institution] ?? const Layout());
  var stmt = parseStatementText(text, k, layout);
  if (stmt.lines.isEmpty &&
      k == StatementKind.bankAccount &&
      !layout.amountsOnLaterLine) {
    final retry = parseStatementText(text, k, _multiLineAccount);
    if (retry.lines.isNotEmpty) stmt = retry;
  }
  if (stmt.lines.isEmpty && k == StatementKind.creditCard) {
    // Real Mashreq and Sharjah Islamic cards print rows as "dd/mm dd/mm ...".
    final retry = parseStatementText(text, k, layout.asYearless());
    if (retry.lines.isNotEmpty) {
      stmt = retry;
      stmt.usedYearless = true;
    }
  }
  // Some issuers print purchases as negative amounts (SIB's older layout):
  // when the rows do not add up to the printed balances under the usual sign
  // convention, try the other one and keep whichever closes.
  if (k == StatementKind.creditCard &&
      stmt.lines.isNotEmpty &&
      !_closes(stmt) &&
      stmt.lines.any((l) => l.rawNegative)) {
    final flipped = parseStatementText(
      text,
      k,
      (stmt.usedYearless ? layout.asYearless() : layout).withNegativeIsDebit(),
    );
    if (flipped.lines.isNotEmpty && _closes(flipped)) {
      stmt = flipped;
    } else if (stmt.openingMinor == null &&
        stmt.closingMinor == null &&
        flipped.lines.length == stmt.lines.length &&
        _purchasesLookNegative(stmt)) {
      // No balances to check against (SIB's transaction history): payments
      // and cashback printed positive, purchases negative.
      stmt = flipped;
    }
  }
  // The running balance settles what a layout missed: used only when every
  // row adds up, and only when it differs from what was read (#699).
  var proven = byTotals != null;
  if (kind != StatementKind.creditCard && byTotals == null) {
    final rows = _printsMinimum.hasMatch(text)
        ? null
        : rowsByRunningBalance(text);
    proven = rows != null;
    if (rows != null && !_sameRows(rows, stmt.lines)) {
      final bank = stmt.kind == StatementKind.bankAccount
          ? stmt
          : parseStatementText(text, StatementKind.bankAccount, const Layout());
      bank.lines
        ..clear()
        ..addAll([
          for (final r in rows)
            StatementLine(
              postedOn: r.date,
              description: _cleanDescription(r.description),
              amountMinor: r.amountMinor,
              direction: r.direction,
              balanceMinor: r.balanceMinor,
            ),
        ]);
      bank
        ..warnings.clear()
        ..openingMinor =
            rows.first.balanceMinor -
            (rows.first.direction == Direction.credit
                ? rows.first.amountMinor
                : -rows.first.amountMinor)
        ..closingMinor = rows.last.balanceMinor;
      stmt = bank;
    }
  }
  if (byTotals != null &&
      !_sameCardRows(byTotals, stmt.lines, ownLayout: institution != null)) {
    final had = [...stmt.lines];
    stmt.lines
      ..clear()
      ..addAll([
        for (final r in byTotals)
          // The layout's own reading of the row knows more about it.
          had
                  .where(
                    (l) =>
                        l.postedOn == r.date &&
                        l.amountMinor == r.amountMinor &&
                        l.direction == r.direction,
                  )
                  .firstOrNull ??
              StatementLine(
                postedOn: r.date,
                description: _cleanDescription(r.description),
                amountMinor: r.amountMinor,
                direction: r.direction,
              ),
      ]);
    stmt.warnings.clear();
  }
  // The oldest row has no balance before it to go by, but the page often
  // prints one.
  if (proven && byTotals == null && kind != StatementKind.creditCard) {
    final again = provenRows(whole, card: false);
    if (again != null &&
        again.length == stmt.lines.length &&
        {
          for (final r in again) '${r.date.toIso()} ${r.amountMinor}',
        }.difference({
          for (final l in stmt.lines) '${l.postedOn.toIso()} ${l.amountMinor}',
        }).isEmpty &&
        !_sameProven(again, stmt.lines)) {
      proven = false;
    }
  }
  // A shape nobody described, read by the bank's own figures.
  if (!proven) {
    final card =
        kind == StatementKind.creditCard ||
        stmt.kind == StatementKind.creditCard ||
        _headedAsCard(whole);
    final rows =
        provenRows(whole, card: card) ??
        (full == null ? null : provenRows(full, card: card));
    if (rows != null &&
        (!_sameProven(rows, stmt.lines) ||
            card != (stmt.kind == StatementKind.creditCard))) {
      final kept = stmt;
      stmt = parseStatementText(
        text,
        card ? StatementKind.creditCard : StatementKind.bankAccount,
        const Layout(),
      );
      stmt
        ..last4 = kept.last4 ?? stmt.last4
        ..warnings.clear()
        ..lines.clear()
        ..lines.addAll([
          for (final r in rows)
            StatementLine(
              postedOn: r.date,
              description: _cleanDescription(r.words),
              amountMinor: r.amountMinor,
              direction: r.direction,
              balanceMinor: card ? null : r.balanceMinor,
            ),
        ]);
    }
  }
  stmt.last4 ??=
      _headingDigits(text) ?? (full == null ? null : _headingDigits(full));
  stmt.institution = institution;
  // No "Currency:" label, and the heading is an Indian bank's: rupees (#699).
  // "FOREIGN CURRENCY TXN" is no label.
  final labelled = _ccyLabel
      .allMatches(text)
      .any((m) => _knownCcy.contains(m[1]!.toUpperCase()));
  if (institution != null &&
      !labelled &&
      institutions.resolveKey(institution) == null &&
      indianBankNamed(institution) != null) {
    stmt.currency = 'INR';
  }
  if (institution != null &&
      !labelled &&
      !RegExp(r'\bAED\b').hasMatch(text) &&
      (_rupeeColumn.hasMatch(text) ||
          RegExp(r'(?<![A-Za-z])(?:Rs\b|₹|INR\b)').hasMatch(text))) {
    stmt.currency = 'INR';
  }
  if (institution == null &&
      !labelled &&
      !RegExp(
        r'\b(?:AED|UAE|DUBAI|ABU DHABI|dirhams?)\b',
        caseSensitive: false,
      ).hasMatch(text) &&
      RegExp(r'\.co\.in\b|\bIndia\b|\bGST\b').hasMatch(text)) {
    stmt.currency = 'INR';
  }
  if (institution == null && !labelled) {
    // "Amount (Rs.)" over the rows, and dirhams nowhere.
    if (!RegExp(r'\bAED\b').hasMatch(text) &&
        (_rupeeColumn.hasMatch(text) ||
            RegExp(r'(?<![A-Za-z])(?:Rs\b|₹)').allMatches(text).length > 1)) {
      stmt.currency = 'INR';
    }
    final h = indianStatementHeading(text);
    if (h.isIndian) {
      stmt
        ..currency = 'INR'
        ..institution = h.bank?.name;
    }
  }
  stmt.parser =
      '${institution ?? 'generic'}:${k == StatementKind.creditCard ? 'credit_card' : 'bank_account'}';
  // A statement with no purchases is still a statement when its summary was
  // read (a card unused this month); anything else with no rows is not one.
  final readable = stmt.closingMinor != null || stmt.dueDate != null;
  if (!readable &&
      stmt.openingMinor == null &&
      byTotals == null &&
      _farApart(stmt)) {
    return null;
  }
  return stmt.lines.isEmpty && !readable ? null : stmt;
}

/// HSBC UAE account statements: "Date Details Withdrawals Deposits Balance",
/// dates as `08SEP2026`, a row's text over several lines and its amount and
/// balance on the last one ("REF IBAD-12345 1,234.00 5,678.00"), rows after
/// the first on a day undated, and a row that runs across a page break
/// (footer, then "BALANCE BROUGHT FORWARD" with no amount, then the rest).
/// Withdrawal or deposit is told by the balance, as the columns do not
/// survive text extraction.
final _hsbcTable = RegExp(
  r'date\s+details\s+withdrawals\s+deposits\s+balance',
  caseSensitive: false,
);
final _hsbcDate = RegExp(r'^(\d{2})([A-Za-z]{3})(\d{4})\b\s*(.*)$');
final _hsbcEnd = RegExp(
  r'^(.*?)\s*(\d{1,3}(?:,\d{3})*\.\d{2})\s+(\d{1,3}(?:,\d{3})*\.\d{2})(DR)?\s*$',
);
final _hsbcMoney = RegExp(r'^(\d{1,3}(?:,\d{3})*\.\d{2})(DR)?$');
const _hsbcMonths = {
  'JAN': 1,
  'FEB': 2,
  'MAR': 3,
  'APR': 4,
  'MAY': 5,
  'JUN': 6,
  'JUL': 7,
  'AUG': 8,
  'SEP': 9,
  'OCT': 10,
  'NOV': 11,
  'DEC': 12,
};

bool isHsbcAccountText(String text) =>
    _hsbcTable.hasMatch(text) &&
    RegExp(r'balance brought forward', caseSensitive: false).hasMatch(text);

ParsedStatement? parseHsbcAccount(String text) {
  int minor(String s, String? dr) {
    final v = (double.parse(s.replaceAll(',', '')) * 100).round();
    return dr == null ? v : -v;
  }

  final stmt = ParsedStatement(StatementKind.bankAccount)
    ..institution = 'hsbc'
    ..parser = 'hsbc_account';
  CalDate? day;
  int? prev;
  final desc = <String>[];
  var inTable = false;
  var skipping = false;
  final boring = RegExp(
    r'^(\(DR=Debit\)|International transactions|as determined by|'
    r'HSBC (Account Statement|Bank Middle East)|©|any means|Limited U\.A\.E|'
    r'This is a system generated|Page \d+ of \d+)',
    caseSensitive: false,
  );
  for (final raw in text.split('\n')) {
    final ln = raw.trim();
    if (ln.isEmpty) continue;
    if (_hsbcTable.hasMatch(ln)) {
      inTable = true;
      skipping = false;
      continue;
    }
    final up = ln.toUpperCase();
    if (up.startsWith('BALANCE BROUGHT FORWARD')) {
      final m = _hsbcMoney.firstMatch(
        ln.substring('BALANCE BROUGHT FORWARD'.length).trim(),
      );
      if (m != null) {
        final v = minor(m[1]!, m[2]);
        stmt.openingMinor ??= v;
        prev ??= v;
      }
      inTable = true;
      skipping = false;
      continue;
    }
    // "08SEP2026 BALANCE BROUGHT FORWARD 1,234.00": the first row of all.
    final dm = _hsbcDate.firstMatch(ln);
    if (dm != null &&
        dm[4]!.toUpperCase().startsWith('BALANCE BROUGHT FORWARD')) {
      final m = _hsbcMoney.firstMatch(
        dm[4]!.substring('BALANCE BROUGHT FORWARD'.length).trim(),
      );
      if (m != null) {
        final v = minor(m[1]!, m[2]);
        stmt.openingMinor ??= v;
        prev ??= v;
      }
      inTable = true;
      continue;
    }
    if (up.contains('BALANCE CARRIED FORWARD')) {
      // The page ends here; a row may carry on after the next header.
      skipping = true;
      continue;
    }
    if (!inTable || skipping || boring.hasMatch(ln)) continue;
    var rest = ln;
    if (dm != null) {
      final mon = _hsbcMonths[dm[2]!.toUpperCase()];
      if (mon != null) {
        day = CalDate(int.parse(dm[3]!), mon, int.parse(dm[1]!));
        rest = dm[4]!;
      }
    }
    if (day == null) continue;
    final end = _hsbcEnd.firstMatch(rest);
    if (end == null) {
      if (rest.isNotEmpty) desc.add(rest);
      continue;
    }
    if (end[1]!.isNotEmpty) desc.add(end[1]!);
    final amount = minor(end[2]!, null);
    final balance = minor(end[3]!, end[4]);
    final Direction dir;
    if (prev != null && prev - amount == balance) {
      dir = Direction.debit;
    } else if (prev != null && prev + amount == balance) {
      dir = Direction.credit;
    } else {
      dir = Direction.debit;
      stmt.warnings.add('direction guessed on ${day.toIso()}');
    }
    final text = _cleanDescription(
      desc
          .where((d) => !RegExp(r'^REF\b').hasMatch(d))
          .join(' ')
          // A full card number is never shown: "TO 4111 1111 1111 1234".
          .replaceAllMapped(
            RegExp(r'\bTO\s+\d{4}\s+\d{4}\s+\d{4}\s+(\d{4})\b'),
            (m) => 'Card payment ••${m[1]}',
          )
          .replaceAll(RegExp(r'\bHIB-?(?=\s|$)'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
    );
    stmt.lines.add(
      StatementLine(
        postedOn: day,
        description: text.isEmpty ? desc.join(' ') : text,
        amountMinor: amount,
        direction: dir,
        balanceMinor: balance,
      ),
    );
    desc.clear();
    prev = balance;
  }
  if (stmt.lines.isEmpty) return null;
  stmt.closingMinor = prev;
  stmt.periodStart = stmt.lines.first.postedOn;
  stmt.periodEnd = stmt.lines.last.postedOn;
  final acct = RegExp(r'ACCOUNT NUMBER\s+\d{3}-(\d{6})-\d{3}').firstMatch(text);
  if (acct != null) stmt.last4 = acct[1]!.substring(2);
  final sd = RegExp(r'STATEMENT DATE\s+(\d{2})([A-Z]{3})(\d{4})')
      .firstMatch(text);
  if (sd != null && _hsbcMonths[sd[2]] != null) {
    stmt.statementDate = CalDate(
      int.parse(sd[3]!),
      _hsbcMonths[sd[2]]!,
      int.parse(sd[1]!),
    );
    stmt.periodEnd = stmt.statementDate;
  }
  return stmt;
}
