/// A statement's layout without its private content, for a "send us a
/// sample" report when Pulse cannot read a bank's statement yet.
///
/// Kept: line breaks, spacing, the words a statement uses for its labels
/// ("Statement Date", "Payment Due", "CR"), bank names, currency codes,
/// month names and dates (row dates are what the parser has to find).
/// Changed: every amount keeps its shape ("1,234.50") with different digits;
/// every other number (card, account, IBAN, phone) becomes X; every other
/// word (merchants, names, addresses) keeps its first letter and length
/// ("CARREFOUR" -> "Cxxxxxxxx"). Pure Dart.
library;

import 'dart:math';

import 'statement_parser.dart' show lineDate;

const _vocabulary = {
  // Labels and row words.
  'statement', 'date', 'dates', 'posting', 'posted', 'post', 'transaction',
  'transactions', 'txn', 'trans', 'description', 'details', 'detail',
  'narration', 'particulars', 'amount', 'amounts', 'balance', 'debit',
  'debits', 'credit', 'credits', 'cr', 'dr', 'total', 'totals', 'payment',
  'payments', 'due', 'minimum', 'min', 'previous', 'opening', 'closing',
  'purchase', 'purchases', 'charges', 'charge', 'cash', 'advance',
  'advances', 'card', 'cards', 'number', 'no', 'limit', 'available',
  'period', 'from', 'to', 'page', 'of', 'interest', 'fee', 'fees', 'profit',
  'reward', 'rewards', 'cashback', 'cash-back', 'points', 'miles',
  'account', 'summary', 'value', 'reference', 'ref', 'new', 'outstanding',
  'main', 'primary', 'supplementary', 'foreign', 'currency', 'rate',
  'exchange', 'thank', 'you', 'received', 'reversal', 'refund', 'transfer',
  'salary', 'deposit', 'withdrawal', 'atm', 'pos', 'online', 'brought',
  'forward', 'carried', 'b/f', 'c/f', 'iban', 'swift', 'vat', 'trn',
  'customer', 'name', 'address', 'branch', 'type', 'over', 'overlimit',
  'billed', 'billing', 'original', 'local', 'international', 'other',
  'others', 'monthly', 'annual', 'installment', 'instalment', 'plan',
  'easy', 'murabaha', 'tawarruq', 'covered', 'pay', 'by', 'before',
  'current', 'savings', 'the', 'and', 'for', 'on', 'at', 'in',
  'your', 'is', 'are', 'a', 'an', 'or', 'with', 'this', 'please', 'note',
  'end', 'start', 'continued', 'sub', 'subtotal', 'grand',
  // Banks and places a layout is told apart by.
  'bank', 'islamic', 'emirates', 'nbd', 'dubai', 'abu', 'dhabi', 'sharjah',
  'adcb', 'adib', 'fab', 'first', 'mashreq', 'neo', 'hsbc', 'rakbank', 'rak',
  'citi', 'citibank', 'dib', 'cbd', 'commercial', 'liv', 'wio', 'tabby',
  'hilal', 'al', 'uae', 'ae', 'visa', 'mastercard', 'amex',
  'american', 'express', 'platinum', 'titanium', 'signature', 'infinite',
  'world', 'elite', 'cashplus', 'noqodi', 'emirate',
  // Months.
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'sept',
  'oct', 'nov', 'dec', 'january', 'february', 'march', 'april', 'june',
  'july', 'august', 'september', 'october', 'november', 'december',
};

const _currencies = {
  'AED',
  'USD',
  'EUR',
  'GBP',
  'SAR',
  'INR',
  'PKR',
  'QAR',
  'KWD',
  'BHD',
  'OMR',
  'EGP',
  'CHF',
  'JPY',
  'CAD',
  'AUD',
  'SGD',
  'CNY',
  'THB',
  'TRY',
  'LKR',
  'PHP',
};

final _date = RegExp('^(?:$lineDate)\$', caseSensitive: false);
final _amount = RegExp(
  r'^(-?\(?)(\d{1,3}(?:,\d{3})+|\d+)(\.\d{1,3})(\)?)(.*)$',
);
final _token = RegExp(r'\S+');
final _letters = RegExp(r'[A-Za-z]');
final _digit = RegExp(r'\d');
final _arabic = RegExp('[\u0621-\u064A]');

/// [maxLines] keeps a report small; a layout shows itself in a page or two.
String maskStatementText(String text, {int maxLines = 300, Random? random}) {
  final rnd = random ?? Random.secure();
  String digits(String s) =>
      s.replaceAllMapped(_digit, (_) => '${rnd.nextInt(10)}');
  String word(String w) {
    final bare = w.toLowerCase().replaceAll(
      RegExp(r'^[^a-z]+|[^a-z/:\-]+$'),
      '',
    );
    if (bare.isEmpty && _arabic.hasMatch(w)) return w.replaceAll(_arabic, 'ع');
    if (bare.isEmpty || _vocabulary.contains(bare)) return w;
    if (_currencies.contains(w.toUpperCase())) return w;
    // Every letter goes, the first included: a name's initials are still
    // the person's. Arabic words too (a name can be printed in Arabic).
    return w
        .replaceAllMapped(
          _letters,
          (m) => m[0]!.toUpperCase() == m[0] ? 'X' : 'x',
        )
        .replaceAll(_arabic, 'ع');
  }

  final out = <String>[];
  for (final line in text.split('\n').take(maxLines)) {
    // Dates may span tokens ("12 Mar 2026"): protect them first.
    final kept = <String>[];
    final protected = line.replaceAllMapped(
      RegExp(lineDate, caseSensitive: false),
      (m) {
        kept.add(m[0]!);
        return '\u0000${kept.length - 1}\u0000';
      },
    );
    var masked = protected.replaceAllMapped(_token, (m) {
      final t = m[0]!;
      if (t.contains('\u0000')) return t;
      final a = _amount.firstMatch(t);
      if (a != null &&
          !_letters.hasMatch(
            a[5]!.replaceAll(RegExp(r'cr|dr', caseSensitive: false), ''),
          )) {
        return '${a[1]}${digits(a[2]!)}${a[3]!.replaceAllMapped(_digit, (_) => '${rnd.nextInt(10)}')}${a[4]}${a[5]}';
      }
      if (_date.hasMatch(t)) return t;
      final noDigits = t.replaceAll(_digit, 'X');
      return _letters.hasMatch(noDigits) || _arabic.hasMatch(noDigits)
          ? word(noDigits)
          : noDigits;
    });
    masked = masked.replaceAllMapped(
      RegExp('\u0000(\\d+)\u0000'),
      (m) => kept[int.parse(m[1]!)],
    );
    out.add(masked);
  }
  return out.join('\n');
}
