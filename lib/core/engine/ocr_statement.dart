/// Reading a statement from a photo or a scanned PDF: the phone's own text
/// recognition (ML Kit / Apple Vision) returns loose lines with their boxes,
/// in reading order per block, so one table row comes back as three or four
/// separate lines (dates, description, amount) and often out of order. This
/// file puts each row back together by position, repairs the characters OCR
/// usually gets wrong inside numbers and dates, and hands the text to the
/// same rule parser a text PDF uses (`statement_parser.dart`).
///
/// Pure Dart. Nothing here talks to the recogniser, so every case is tested
/// on plain lines with boxes.
library;

import 'dart:math' as math;

import 'statement_parser.dart';
import 'types.dart';

/// One line the recogniser read, with its box in image pixels.
class OcrLine {
  const OcrLine(
    this.text, {
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.angle,
  });

  final String text;
  final double left, top, right, bottom;

  /// Tilt of the line in degrees (positive: rising to the right), when the
  /// recogniser gives corner points. Used to straighten a skewed photo.
  final double? angle;

  double get height => bottom - top;
  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;

  Map<String, Object?> toJson() => {
    't': text,
    'l': left,
    'tp': top,
    'r': right,
    'b': bottom,
    if (angle != null) 'a': angle,
  };

  static OcrLine fromJson(Map<String, Object?> j) => OcrLine(
    j['t']! as String,
    left: (j['l']! as num).toDouble(),
    top: (j['tp']! as num).toDouble(),
    right: (j['r']! as num).toDouble(),
    bottom: (j['b']! as num).toDouble(),
    angle: (j['a'] as num?)?.toDouble(),
  );
}

/// One page (or one photo) of recognised lines.
class OcrPage {
  const OcrPage(this.lines);
  final List<OcrLine> lines;
}

double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// The page's tilt in degrees (positive: the text rises to the right).
///
/// Found by trying angles and keeping the one under which the line centres
/// stack into the sharpest rows (a projection profile): a table's date,
/// description and amount pieces only line up once the tilt is taken out.
/// The recogniser's own per-line angles are too noisy on short lines to use
/// alone; they only break ties.
double pageSkew(OcrPage page) {
  final lines = [
    for (final l in page.lines)
      if (l.text.trim().isNotEmpty) l,
  ];
  if (lines.length < 6) {
    final angles = [
      for (final l in lines)
        if (l.angle != null && l.text.trim().length >= 6) l.angle!,
    ];
    final m = _median(angles);
    return m.abs() > 12 ? 0 : m;
  }
  final h = _median([for (final l in lines) l.height]).clamp(1.0, 1e9);
  final bin = h / 2;
  double score(double deg) {
    final t = deg * math.pi / 180;
    final c = math.cos(t), s = math.sin(t);
    final counts = <int, int>{};
    for (final l in lines) {
      final y = l.cy * c + l.cx * s;
      final k = (y / bin).floor();
      counts[k] = (counts[k] ?? 0) + 1;
    }
    var sum = 0;
    for (final v in counts.values) {
      sum += v * v;
    }
    return sum.toDouble();
  }

  var best = 0.0;
  var bestScore = score(0);
  for (var i = -60; i <= 60; i++) {
    final deg = i / 10;
    final sc = score(deg);
    if (sc > bestScore || (sc == bestScore && deg.abs() < best.abs())) {
      best = deg;
      bestScore = sc;
    }
  }
  return best;
}

/// Puts the page back into rows: lines whose (straightened) centres sit on
/// the same baseline join one row, left to right. Rows come out top to
/// bottom, one per text line.
List<String> rebuildRows(OcrPage page) {
  final lines = [
    for (final l in page.lines)
      if (l.text.trim().isNotEmpty) l,
  ];
  if (lines.isEmpty) return const [];
  final skew = pageSkew(page) * math.pi / 180;
  // Rotating by -skew around the origin: a rising line (positive angle, y
  // shrinking to the right in image space) gets its right end pushed down.
  double yOf(OcrLine l) => l.cy * math.cos(skew) + l.cx * math.sin(skew);
  double xOf(OcrLine l) => l.cx * math.cos(skew) - l.cy * math.sin(skew);

  final h = _median([for (final l in lines) l.height]).clamp(1.0, 1e9);
  final sorted = [...lines]..sort((a, b) => yOf(a).compareTo(yOf(b)));
  final rows = <List<OcrLine>>[];
  final rowY = <double>[];
  for (final l in sorted) {
    final y = yOf(l);
    // Join the nearest open row within half a line height. Only the last
    // couple of rows can still be open, since the list is sorted by y.
    var best = -1;
    var bestD = double.infinity;
    for (var i = math.max(0, rows.length - 3); i < rows.length; i++) {
      final d = (y - rowY[i]).abs();
      // Two pieces that overlap horizontally are different rows even when
      // close vertically (wrapped description under a merchant name).
      final overlaps = rows[i].any(
        (o) =>
            xOf(o) - (o.right - o.left) / 2 < xOf(l) + (l.right - l.left) / 2 &&
            xOf(l) - (l.right - l.left) / 2 < xOf(o) + (o.right - o.left) / 2,
      );
      if (d <= h * 0.5 && d < bestD && !overlaps) {
        best = i;
        bestD = d;
      }
    }
    if (best < 0) {
      rows.add([l]);
      rowY.add(y);
    } else {
      rows[best].add(l);
      final n = rows[best].length;
      rowY[best] = rowY[best] + (y - rowY[best]) / n;
    }
  }
  final order = List.generate(rows.length, (i) => i)
    ..sort((a, b) => rowY[a].compareTo(rowY[b]));
  return [
    for (final i in order)
      ([...rows[i]]..sort((a, b) => xOf(a).compareTo(xOf(b))))
          .map((l) => l.text.trim())
          .join(' '),
  ];
}

// ---- character repair ---------------------------------------------------------

const _digitLike = {
  'O': '0',
  'o': '0',
  'D': '0',
  'Q': '0',
  'I': '1',
  'l': '1',
  '|': '1',
  'i': '1',
  '!': '1',
  'S': '5',
  's': '5',
  'B': '8',
  'Z': '2',
  'z': '2',
  'G': '6',
  'b': '6',
  'g': '9',
  'q': '9',
};

final _amountShape = RegExp(r'^\d{1,3}(?:,\d{3})*\.\d{2}$|^\d+\.\d{2}$');
final _dateShape = RegExp(
  r'^\d{1,2}[/\-.]\d{1,2}[/\-.](?:\d{2}|\d{4})$|^\d{1,2}[/\-.]\d{1,2}$',
);
final _crSuffix = RegExp(r'^(.*?)(\s?(?:CR|Cr|cr|DR|Dr|dr)\.?)$');

/// [token] with OCR look-alikes turned back into digits, when the result is
/// a clean amount or date and the token was mostly digits to begin with.
/// Words stay as they are ("SOLD", "BIG").
String _repairToken(String token) {
  if (token.isEmpty) return token;
  var core = token;
  var suffix = '';
  final cr = _crSuffix.firstMatch(token);
  if (cr != null && RegExp(r'\d').hasMatch(cr[1]!)) {
    core = cr[1]!;
    suffix = cr[2]!.replaceAll('.', '');
  }
  // Brackets or a minus around an amount stay around it.
  final lead = RegExp(r'^[(\-−]*').firstMatch(core)![0]!;
  final trail = RegExp(r'[)]*$').firstMatch(core.substring(lead.length))![0]!;
  core = core.substring(lead.length, core.length - trail.length);
  if (core.isEmpty) return token;
  final digits = RegExp(r'\d').allMatches(core).length;
  if (digits < 2) return token;
  final mapped = StringBuffer();
  var swaps = 0;
  for (final ch in core.split('')) {
    final d = _digitLike[ch];
    if (d != null) {
      mapped.write(d);
      swaps++;
    } else {
      mapped.write(ch);
    }
  }
  var m = mapped.toString().replaceAllMapped(
    RegExp(r'(\d)[;:](\d{2})$'),
    (x) => '${x[1]}.${x[2]}',
  );
  // A decimal comma ("120,50") or a European amount ("1.234,50").
  final euro = RegExp(r'^(\d{1,3}(?:\.\d{3})+),(\d{2})$').firstMatch(m);
  if (euro != null) {
    m = '${euro[1]!.replaceAll('.', ',')}.${euro[2]}';
  } else if (RegExp(r'^\d+,\d{2}$').hasMatch(m)) {
    m = m.replaceFirst(',', '.');
  }
  final ok = _amountShape.hasMatch(m) || _dateShape.hasMatch(m);
  if (!ok) return token;
  // Never turn more look-alikes than real digits: "SOLD.OO" is not money.
  if (swaps > digits) return token;
  final cleanSuffix = suffix.isEmpty
      ? ''
      : (suffix.trim().toUpperCase() == 'CR' ||
                suffix.trim().toUpperCase() == 'DR'
            ? (suffix.startsWith(' ') ? ' ' : '') + suffix.trim().toUpperCase()
            : suffix);
  return '$lead$m$trail$cleanSuffix';
}

/// Repairs one row of recognised text: stray spaces inside amounts, look-alike
/// characters in amounts and dates, a "CR" split from its amount.
String repairOcrRow(String row) {
  var r = row.replaceAll('\t', ' ').replaceAll(RegExp(r' {2,}'), ' ').trim();
  // "1, 234.50" -> "1,234.50"; "120 .50" / "120. 50" -> "120.50".
  r = r.replaceAllMapped(
    RegExp(r'(\d),\s(\d{3}[.,]\d{2})(?!\d)'),
    (m) => '${m[1]},${m[2]}',
  );
  r = r.replaceAllMapped(
    RegExp(r'(\d)\s\.(\d{2})(?!\d)'),
    (m) => '${m[1]}.${m[2]}',
  );
  r = r.replaceAllMapped(
    RegExp(r'(\d)\.\s(\d{2})(?![\d/\-])'),
    (m) => '${m[1]}.${m[2]}',
  );
  // "31Jan2026" -> "31 Jan 2026" (the recogniser drops narrow spaces).
  r = r.replaceAllMapped(
    RegExp(
      r'\b(\d{1,2})\s?(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s?(\d{2,4})\b',
    ),
    (m) => '${m[1]} ${m[2]} ${m[3]}',
  );
  // "C R" or "C.R." after an amount.
  r = r.replaceAllMapped(
    RegExp(r'(\d\.\d{2})\s?C\.?\s?R\.?(?=\s|$)'),
    (m) => '${m[1]} CR',
  );
  return r.split(' ').map(_repairToken).join(' ');
}

/// The statement text a photo or scan gives once its rows are rebuilt and
/// repaired, pages in order.
String ocrStatementText(List<OcrPage> pages) =>
    [for (final p in pages) ...rebuildRows(p).map(repairOcrRow)].join('\n');

// ---- checking the result --------------------------------------------------------

/// Whether the lines add up to the printed balances: for a card, closing =
/// opening + debits - credits; for an account, closing = opening + credits -
/// debits. Null when the statement does not print both balances.
bool? statementBalances(ParsedStatement s) {
  final o = s.openingMinor, c = s.closingMinor;
  if (o == null || c == null) return null;
  var net = 0;
  for (final l in s.lines) {
    final d = l.direction == Direction.debit ? l.amountMinor : -l.amountMinor;
    net += s.kind == StatementKind.creditCard ? d : -d;
  }
  return o + net == c;
}

/// How far off the lines are from the printed balances, in minor units
/// (0 when they add up); null when either balance is missing.
int? balanceGap(ParsedStatement s) {
  final o = s.openingMinor, c = s.closingMinor;
  if (o == null || c == null) return null;
  var net = 0;
  for (final l in s.lines) {
    final d = l.direction == Direction.debit ? l.amountMinor : -l.amountMinor;
    net += s.kind == StatementKind.creditCard ? d : -d;
  }
  return (c - (o + net)).abs();
}

/// Rows that hold an amount but did not become a statement line: what the
/// on-device model is asked about, and what the user is shown when nothing
/// can read them. Summary rows (balances, totals, limits) are left out.
List<String> unreadMoneyRows(String text, ParsedStatement s) {
  final read = <int>{for (final l in s.lines) l.amountMinor};
  final money = RegExp(r'\d{1,3}(?:,\d{3})*\.\d{2}|\d+\.\d{2}');
  final date = RegExp(
    r'\b\d{1,2}[/\-.]\d{1,2}(?:[/\-.]\d{2,4})?\b|\b\d{1,2}[\s\-]?(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)',
    caseSensitive: false,
  );
  final summary = RegExp(
    r'balance|total|minimum|limit|due|statement|opening|closing|previous|available|payments?\s*/|purchases?\s*/|page \d',
    caseSensitive: false,
  );
  final out = <String>[];
  for (final row in text.split('\n')) {
    final t = row.trim();
    if (t.isEmpty || summary.hasMatch(t) || !date.hasMatch(t)) continue;
    final amounts = [
      for (final m in money.allMatches(t)) parseMinorUnits(m[0]!),
    ].whereType<int>().toList();
    if (amounts.isEmpty) continue;
    if (amounts.any(read.contains)) continue;
    out.add(t);
  }
  return out;
}

/// Which issuer printed [text], by the name on it; null when none is named.
/// Covers the banks the rule parser has layouts for and the card issuers
/// whose statements reach Pulse only as uploads (Al Hilal keeps statements
/// in its app; Standard Chartered and Tabby use the plain table).
String? detectStatementIssuer(String text) {
  final up = text.toUpperCase();
  const markers = {
    'eib': ['EMIRATES ISLAMIC'],
    'enbd': ['EMIRATES NBD', 'EMIRATESNBD'],
    'adcb': ['ABU DHABI COMMERCIAL BANK', 'ADCB'],
    'adib': ['ABU DHABI ISLAMIC BANK', 'ADIB'],
    'fab': ['FIRST ABU DHABI BANK', 'BANKFAB', 'DUBAI FIRST'],
    'mashreq': ['MASHREQ'],
    'rakbank': ['RAKBANK', 'RAK BANK'],
    'dib': ['DUBAI ISLAMIC BANK'],
    'hsbc': ['HSBC'],
    'citi': ['CITIBANK', 'CITI '],
    'cbd': ['COMMERCIAL BANK OF DUBAI'],
    'liv': ['LIV '],
    'sib': ['SHARJAH ISLAMIC'],
  };
  for (final e in markers.entries) {
    if (e.value.any(up.contains)) return e.key;
  }
  return null;
}
