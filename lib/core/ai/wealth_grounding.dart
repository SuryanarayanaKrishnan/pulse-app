/// Grounding for the on-device AI's answers about policy, deposit and
/// depository statement text (#762).
///
/// The model is never trusted as is: every value it returns must be found
/// in the text it was shown. [MailEvidence] collects what the text holds
/// (amounts in western, Indian lakh, European and space grouping, and lakh
/// or crore words; dates in the usual day first, ISO and month name forms;
/// rates; names; masked references; currencies) and answers "is this value
/// in the text?". A value that is not is dropped by the caller.
///
/// Pure Dart, no I/O.
library;

import '../engine/dates.dart';
import '../engine/types.dart' show parseMinorUnits;

final _ws = RegExp(r'\s+');

/// Arabic-Indic, Eastern Arabic and Devanagari digits read as 0 to 9.
String asciiDigits(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      out.writeCharCode(0x30 + r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      out.writeCharCode(0x30 + r - 0x06F0);
    } else if (r >= 0x0966 && r <= 0x096F) {
      out.writeCharCode(0x30 + r - 0x0966);
    } else if (r == 0x066B) {
      out.write('.'); // Arabic decimal separator
    } else if (r == 0x066C) {
      out.write(','); // Arabic thousands separator
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

CalDate? _mk(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 1950 || y > 2150 || m < 1 || m > 12 || d < 1) return null;
  final last = DateTime.utc(y, m + 1, 0).day;
  if (d > last) return null;
  return CalDate(y, m, d);
}

const _mon = r'(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?';

final _isoDate = RegExp(r'(?<!\d)(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)');
final _dmyDate = RegExp(r'(?<!\d)(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})(?!\d)');
final _dMonY = RegExp(
  '(?<!\\d)(\\d{1,2})(?:st|nd|rd|th)?[\\s\\-/.,]*$_mon[\\s\\-/.,\']*(\\d{4}|\\d{2})(?!\\d)',
  caseSensitive: false,
);
final _monDY = RegExp(
  '(?<![a-z])$_mon\\s*(\\d{1,2})(?:st|nd|rd|th)?,?\\s*(\\d{4})(?!\\d)',
  caseSensitive: false,
);

/// Every calendar date written in [t].
Set<CalDate> datesIn(String t) {
  final out = <CalDate>{};
  for (final m in _isoDate.allMatches(t)) {
    final d = _mk(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    if (d != null) out.add(d);
  }
  for (final m in _dmyDate.allMatches(t)) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!), y = int.parse(m[3]!);
    // Day first, as in the UAE and India; month first only where day first
    // cannot be a date ("12/25/2026").
    final d = _mk(y, b, a) ?? _mk(y, a, b);
    if (d != null) out.add(d);
  }
  for (final m in _dMonY.allMatches(t)) {
    final mo = _months[m[2]!.toLowerCase().substring(0, 3)];
    if (mo == null) continue;
    final d = _mk(int.parse(m[3]!), mo, int.parse(m[1]!));
    if (d != null) out.add(d);
  }
  for (final m in _monDY.allMatches(t)) {
    final mo = _months[m[1]!.toLowerCase().substring(0, 3)];
    if (mo == null) continue;
    final d = _mk(int.parse(m[3]!), mo, int.parse(m[2]!));
    if (d != null) out.add(d);
  }
  return out;
}

final _numRun = RegExp(r"(?<![\d])\d[\d,.' ]*\d|(?<![\d])\d");
final _western = RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?$');
final _indian = RegExp(r'^\d{1,3}(,\d{2})*,\d{3}(\.\d+)?$');
final _plain = RegExp(r'^\d+(\.\d+)?$');
final _european = RegExp(r'^\d{1,3}(\.\d{3})+(,\d{1,2})?$|^\d+,\d{1,2}$');
final _spaced = RegExp(r"^\d{1,3}([ '’]\d{3})+([.,]\d{1,2})?$");
final _scaleWord = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(lakhs?|lacs?|crores?|cr)\b',
  caseSensitive: false,
);

/// The value of one written number in minor units, or null when it is not
/// one of the groupings above.
int? _minorOf(String tok) {
  if (_plain.hasMatch(tok) || _western.hasMatch(tok) || _indian.hasMatch(tok)) {
    return parseMinorUnits(tok.replaceAll(',', ''));
  }
  if (_european.hasMatch(tok)) {
    return parseMinorUnits(tok.replaceAll('.', '').replaceAll(',', '.'));
  }
  if (_spaced.hasMatch(tok)) {
    final s = tok.replaceAll(RegExp(r"[ '’]"), '');
    return parseMinorUnits(s.replaceAll(',', '.'));
  }
  return null;
}

/// Every amount written in [t], in minor units. A run of digits with
/// spaces or separators is also read part by part, so "AED 1,200 on
/// 05.03.2027" yields 1,200 as well as the date's parts.
Set<int> amountsIn(String t) {
  final out = <int>{};
  void add(String tok) {
    final v = _minorOf(tok);
    if (v != null) out.add(v);
  }

  for (final m in _numRun.allMatches(t)) {
    var tok = m[0]!.trim();
    // A sentence's full stop or comma is not part of the number.
    tok = tok.replaceAll(RegExp(r'[.,]+$'), '');
    add(tok);
    if (tok.contains(' ') || tok.contains("'")) {
      for (final p in tok.split(RegExp(r"[ '’]+"))) {
        add(p.replaceAll(RegExp(r'[.,]+$'), ''));
      }
    }
  }
  for (final m in _scaleWord.allMatches(t)) {
    final n = double.tryParse(m[1]!.replaceAll(',', '.'));
    if (n == null) continue;
    final w = m[2]!.toLowerCase();
    final scale = w.startsWith('cr') ? 1e7 : 1e5;
    out.add((n * scale * 100).round());
  }
  return out;
}

final _rateNum = RegExp(
  r'(?<![\d.])(\d{1,2}(?:[.,]\d{1,3})?)\s*(%|percent|per cent|p\.?\s?a\b)',
  caseSensitive: false,
);

/// Every yearly rate written in [t] ("7.25%", "7.25 % p.a.", "6,8%"), in
/// basis points.
Set<int> ratesIn(String t) => {
  for (final m in _rateNum.allMatches(t))
    if (double.tryParse(m[1]!.replaceAll(',', '.')) case final v?)
      (v * 100).round(),
};

String _words(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

const _currencyMarks = <String, String>{
  'INR': r'\bINR\b|₹|(?<![A-Za-z])Rs\.?(?![A-Za-z])|\brupees?\b',
  'AED': r'\bAED\b|(?<![A-Za-z])Dhs?\.?(?![A-Za-z])|\bdirhams?\b|د\.إ',
  'USD': r'\bUSD\b|US\$|\$|\bdollars?\b',
  'EUR': r'\bEUR\b|€|\beuros?\b',
  'GBP': r'\bGBP\b|£|\bpounds?\b',
};

/// The model's currency as an ISO code ("Rs", "₹" are INR; "Dhs" AED).
String? currencyCode(String? raw) {
  final c = raw?.trim().toUpperCase().replaceAll(RegExp(r'\.$'), '');
  if (c == null || c.isEmpty) return null;
  if (const {'RS', '₹', 'RUPEE', 'RUPEES'}.contains(c)) return 'INR';
  if (const {'DH', 'DHS', 'DIRHAM', 'DIRHAMS'}.contains(c)) return 'AED';
  if (c == r'$' || c == r'US$') return 'USD';
  if (c == '€') return 'EUR';
  if (c == '£') return 'GBP';
  return RegExp(r'^[A-Z]{3}$').hasMatch(c) ? c : null;
}

/// What one mail's (or statement row's) text holds, for checking the
/// model's answer against it.
class MailEvidence {
  MailEvidence(String raw)
    : text = asciiDigits(raw).replaceAll(_ws, ' ').trim() {
    _lower = text.toLowerCase();
    _words0 = ' ${_words(text)} ';
  }

  /// The text, digits in ASCII and white space collapsed.
  final String text;
  late final String _lower;
  late final String _words0;
  late final Set<int> amounts = amountsIn(text);
  late final Set<CalDate> dates = datesIn(text);
  late final Set<int> rates = ratesIn(text);

  bool hasAmount(int minor) => minor > 0 && amounts.contains(minor);

  bool hasDate(CalDate d) => dates.contains(d);

  bool hasRate(int bps) => bps > 0 && rates.contains(bps);

  /// [name] appears in the text as whole words, case and punctuation
  /// aside ("HDFC ERGO" in "HDFC-Ergo General"). At least two letters,
  /// at most 60 characters.
  bool hasName(String name) {
    final w = _words(name);
    if (w.length < 2 || name.length > 60) return false;
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(w)) return false;
    return _words0.contains(' $w ');
  }

  /// [last4] (four letters or digits, at least one digit) ends a reference
  /// in the text, masked or not ("XXXX1234", "****1234", "•••• 1234",
  /// "5362/0445/971" for "5971").
  bool hasLast4(String last4) {
    final l = last4.toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{4}$').hasMatch(l) || !RegExp(r'\d').hasMatch(l)) {
      return false;
    }
    for (final tok in text.split(' ')) {
      final a = tok.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
      if (a.endsWith(l)) return true;
    }
    return false;
  }

  /// The text names [code] as a code, symbol or word.
  bool hasCurrency(String code) {
    final re = _currencyMarks[code];
    if (re != null) return RegExp(re, caseSensitive: false).hasMatch(text);
    return RegExp(
      '(?<![A-Za-z])$code(?![A-Za-z])',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// Any of [patterns] (regular expressions, case ignored) is in the text.
  bool says(String pattern) => RegExp(pattern).hasMatch(_lower);
}
