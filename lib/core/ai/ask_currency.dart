/// The currency Ask Pulse writes its answers in (#584), and the amounts it
/// reads from what people type.
///
/// Totals (spending, budgets, safe to spend, net worth, splits) are in the
/// person's home currency, AED or INR. A single payment or holding is shown
/// in its own currency. Card figures (balances, cashback, caps) stay in the
/// card's billing currency, AED, because the card engines work in it.
///
/// The home currency for one answer is set once, where the answer starts
/// ([inAskCurrency] around `quickAnswer` and `Assistant.respond`), and every
/// formatter below reads it from the zone, so the many answer builders need
/// no extra argument. Outside an answer (and in every existing test) it is
/// AED, and each AED string is exactly what the app printed before.
library;

import 'dart:async';

import '../../data/models.dart' show Transaction;
import '../utils/money.dart';

const _zoneKey = #pulseAskCurrency;

/// The home currency of the answer being built: "AED" or "INR".
String get askCurrency => (Zone.current[_zoneKey] as String?) ?? 'AED';

/// Runs [body] with [code] as the answer's home currency.
Future<T> inAskCurrency<T>(String code, Future<T> Function() body) {
  final c = code.trim().toUpperCase();
  return runZoned(body, zoneValues: {_zoneKey: c.isEmpty ? 'AED' : c});
}

String _groupWestern(String digits) => digits.replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (m) => '${m[1]},',
);

/// Indian grouping of a run of digits: "12345678" -> "1,23,45,678".
String _groupIndian(String digits) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  final rest = digits.substring(0, digits.length - 3);
  final head = rest.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{2})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '$head,$last3';
}

/// A sentence amount: "AED 1,234" from a thousand up, "AED 45.50" below
/// (the wording Ask Pulse always used), "₹1,23,456" / "₹450.50" for INR,
/// "USD 20.00" for any other code. [currency] defaults to [askCurrency].
String askMoney(double v, {String? currency}) {
  final ccy = (currency ?? askCurrency).toUpperCase();
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(v.abs() >= 1000 ? 0 : 2);
  final dot = s.indexOf('.');
  final whole = dot < 0 ? s : s.substring(0, dot);
  final frac = dot < 0 ? '' : s.substring(dot);
  final sign = neg ? '-' : '';
  if (ccy == 'INR') return '$sign₹${_groupIndian(whole)}$frac';
  return '$sign$ccy ${_groupWestern(whole)}$frac';
}

/// An exact amount in minor units: "AED 1,240" for whole dirhams, "AED
/// 230.50" with fils; "₹1,24,000" / "₹230.50" for INR.
String askMinor(int minor, {String? currency}) {
  final ccy = (currency ?? askCurrency).toUpperCase();
  final neg = minor < 0;
  final abs = minor.abs();
  final digits = (abs ~/ 100).toString();
  final cents = abs % 100;
  final tail = cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  final sign = neg ? '-' : '';
  if (ccy == 'INR') return '$sign₹${_groupIndian(digits)}$tail';
  return '$sign$ccy ${_groupWestern(digits)}$tail';
}

/// The amount in a proposal sentence: "45.00 AED" (as before) or, for any
/// other home currency, the app's own format ("₹1,23,456.00").
String askProposalAmount(double v, String currency) {
  final ccy = currency.toUpperCase();
  if (ccy == 'AED') return '${v.toStringAsFixed(2)} AED';
  return Money.fmt(v, ccy);
}

/// A whole amount in a proposal sentence: "500 AED" (as before) or
/// "₹2,00,000".
String askProposalWhole(double v, String currency) {
  final ccy = currency.toUpperCase();
  if (ccy == 'AED') return '${v.toStringAsFixed(0)} AED';
  return Money.fmt(v, ccy, decimals: false);
}

/// What a payment was charged, in its own currency. The ledger hands rows
/// over converted to AED for the card engines, with the original amount
/// kept in [Transaction.foreign]; this reads the original back.
({String currency, double amount}) askPaid(Transaction t) {
  final f = t.foreign;
  if (f != null) return (currency: f.currency.toUpperCase(), amount: f.amount);
  return (currency: t.currency.toUpperCase(), amount: t.amount);
}

// ---- reading amounts ---------------------------------------------------------

/// Currency words people type, by the code they mean. "rs." and "₹" are
/// rupees; "dhs" and "dirhams" are dirhams.
final _inrWord = RegExp(
  r'(?:₹|\binr\b|\brs\b\.?|\brupees?\b|\brupaye\b)',
  caseSensitive: false,
);
final _aedWord = RegExp(
  r'(?:\baed\b|\bdhs?\b\.?|\bdirhams?\b|\bdirham\b|د\.إ)',
  caseSensitive: false,
);
final _otherWord = RegExp(
  r'(?:\b(usd|eur|gbp|sar|qar|omr|kwd|bhd)\b|\$|€|£)',
  caseSensitive: false,
);

/// The currency [text] names ("INR", "AED", "USD"...), or null when it names
/// none.
String? askNamedCurrency(String text) {
  if (_inrWord.hasMatch(text)) return 'INR';
  if (_aedWord.hasMatch(text)) return 'AED';
  final m = _otherWord.firstMatch(text);
  if (m == null) return null;
  if (m.group(1) != null) return m.group(1)!.toUpperCase();
  return switch (m.group(0)) {
    r'$' => 'USD',
    '€' => 'EUR',
    '£' => 'GBP',
    _ => null,
  };
}

/// "2 lakh" -> "200000", "1.5 crore" -> "15000000", "3.25 lakhs" ->
/// "325000", "₹2 lac" -> "₹200000". Everything else is left as typed.
String expandIndianUnits(String text) => text.replaceAllMapped(
  RegExp(
    r'(\d[\d,]*(?:\.\d+)?)\s*(lakhs?|lacs?|lakh|crores?|cr)\b\.?',
    caseSensitive: false,
  ),
  (m) {
    final n = double.tryParse(m[1]!.replaceAll(',', ''));
    if (n == null) return m[0]!;
    final unit = m[2]!.toLowerCase();
    final mult = unit.startsWith('c') ? 1e7 : 1e5;
    final v = n * mult;
    return v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
  },
);

/// The regex piece for an optional currency word before an amount, on text
/// already lowered and stripped of symbols ("₹" gone, "rs." kept).
const askCurrencyWordPattern =
    r'(?:(?:aed|dhs?|dirhams?|inr|rs\.?|rupees?) ?)?';

/// The regex piece for an amount with an optional "k", lakh or crore after
/// it, and an optional currency word after that. One capture group: the
/// whole amount phrase, read with [askPhraseAmount].
const askAmountPattern =
    r'(\d[\d,]*(?:\.\d+)?(?: ?(?:k|lakhs?|lacs?|crores?|cr)\b)?)'
    r'(?: (?:aed|dhs?|dirhams?|inr|rs\.?|rupees?)\b)?';

/// The value of an amount phrase matched by [askAmountPattern]: "500",
/// "1,500", "2 lakh", "1.2k", "1 crore". Null when it is not a number.
double? askPhraseAmount(String phrase) {
  final p = expandIndianUnits(phrase.trim());
  final m = RegExp(r'^(\d[\d,]*(?:\.\d+)?)\s*(k)?$').firstMatch(p);
  if (m == null) return null;
  final v = double.tryParse(m[1]!.replaceAll(',', ''));
  if (v == null) return null;
  return m[2] == null ? v : v * 1000;
}
