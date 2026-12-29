/// Reads an account statement by its running balance, whatever the columns
/// are called or however they are ordered (#699).
///
/// Every row of an account statement checks itself: the balance before, plus
/// or minus the amount, is the balance after. So instead of a layout per bank
/// this looks, in each dated row, for two figures that make that sum work.
/// The answer is used only when every row adds up, so it is never a guess.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dart:math' as math;

import 'dates.dart';
import 'types.dart';

class BalancedRow {
  const BalancedRow({
    required this.date,
    required this.description,
    required this.amountMinor,
    required this.direction,
    required this.balanceMinor,
  });
  final CalDate date;
  final String description;
  final int amountMinor, balanceMinor;
  final Direction direction;
}

const _mon = 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec';
const _date =
    '(?:\\d{4}-\\d{2}-\\d{2}|\\d{1,2}[/.\\-]\\d{1,2}[/.\\-]\\d{2,4}'
    '|\\d{1,2}[ \\-]?(?:$_mon)[a-z]*[ \\-,]*(?:\\d{4}|\\d{2}))';
final _row = RegExp(
  '^(?:\\d{1,4}\\s+)?(?:(?=[A-Z]*\\d{4})[A-Z]{1,5}\\d{4,18}\\s+)?(?<d1>$_date)(?=\\s|\$)(?:\\s+(?:\\d{2}:\\d{2}(?::\\d{2})?\\s+)?(?<d2>$_date)(?=\\s|\$))?(?<rest>.*)\$',
  caseSensitive: false,
);

final _purchaseNote = RegExp('^$_date\\s+[\\d,]+\\.\\d{2}\\s?,\\s?[A-Z]{3}\$');

/// A figure with two decimals: references and counts have none.
final _figure = RegExp(
  r'(?<![\w.,/+\-])(?<s>[+\-]?)(?<n>\d[\d,]*\.\d{2})(?!\d|\.\d)\s*(?<m>(?:cr|dr|c|d)(?![\w.]))?(?![\d])\.?',
  caseSensitive: false,
);
final _open = RegExp(
  r'\b(?:opening balance|balance (?:brought forward|b/?f|as on|on(?= \d)|forward)|brought forward|b/f)\b',
  caseSensitive: false,
);
final _onADay = RegExp(r'\bon$', caseSensitive: false);
final _close = RegExp(
  r'\b(?:closing balance|carried forward|c/f|grand total|total)\b',
  caseSensitive: false,
);
final _valueFirst = RegExp(
  r'value\s+date\b.{0,12}\b(?:transaction|tran|txn|posting)\s+date',
  caseSensitive: false,
);

int? _signed(RegExpMatch m) {
  final v = parseMinorUnits(m.namedGroup('n')!);
  if (v == null) return null;
  final mark = (m.namedGroup('m') ?? '').toLowerCase();
  return m.namedGroup('s') == '-' || mark.startsWith('d') ? -v : v;
}

class _Raw {
  _Raw(this.date, this.text, this.figures, this.ends);
  final CalDate date;
  String text;

  /// The figures printed on the row, and where on the line each one ends.
  List<int> figures;
  List<int> ends;
}

/// The rows of [text], oldest first, or null unless there are at least two
/// and every one adds up from the opening balance on.
List<BalancedRow>? rowsByRunningBalance(String text) =>
    // A figure on an undated line is part of a narration (a rate) far more
    // often than a row of its own.
    _read(text, undatedRows: false) ??
    _read(text, undatedRows: true) ??
    _read(text, undatedRows: true, headings: true) ??
    _read(text, undatedRows: true, flush: true);

/// Whether the rows carry a running balance that adds up, even where the
/// first row could be money in or out.
bool carriesRunningBalance(String text) =>
    _read(text, undatedRows: false, any: true) != null ||
    _read(text, undatedRows: true, any: true) != null ||
    _read(text, undatedRows: true, headings: true, any: true) != null;

List<BalancedRow>? _read(
  String text, {
  required bool undatedRows,
  bool headings = false,
  bool flush = false,
  bool any = false,
}) {
  final clean = text
      // "INR410.00": the figure stands where it stood.
      .replaceAllMapped(
        RegExp(r'\b(?:INR|AED|Rs\.?)(?=\d)', caseSensitive: false),
        (m) => ' ' * m[0]!.length,
      )
      .replaceAll('|', ' ')
      .replaceAllMapped(
        RegExp(r'\((cr|dr)\)', caseSensitive: false),
        (m) => ' ${m[1]} ',
      );
  final second = _valueFirst.hasMatch(clean);
  int? opening;
  // "Balance on 31/05/2026" can be the last one as well as the first.
  var maybeClosing = false;
  CalDate? day;
  var openingNext = false;
  int? rowIndent;
  var summaryNext = false;
  final raws = <_Raw>[];
  for (final line in clean.split('\n')) {
    final t = line.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) continue;
    final figures = _figure.allMatches(t).toList();
    final values = [for (final f in figures) ?_signed(f)];
    // Column positions come from the line as printed.
    // Where the digits end, not the spaces after them.
    final ends = [
      for (final f in _figure.allMatches(line))
        f.start + f.namedGroup('s')!.length + f.namedGroup('n')!.length,
    ];
    var m = _row.firstMatch(t);
    if (m != null) {
      // "   02-09-2026 126.75,AED" under a purchase: when and what the shop
      // took, set in from the rows' own dates.
      final indent = line.length - line.trimLeft().length;
      if (_purchaseNote.hasMatch(t) ||
          (rowIndent != null && indent > rowIndent + 5)) {
        continue;
      }
      rowIndent ??= indent;
    }
    // "31 August 2026" alone, over all of that day's rows.
    if (headings) {
      if (m != null && m.namedGroup('rest')!.trim().isEmpty) {
        day = parseDate(m.namedGroup('d1')!);
        continue;
      }
      if (m != null && values.isEmpty) continue;
      if (m == null &&
          day != null &&
          values.length > 1 &&
          RegExp(r'^[A-Za-z]{2}').hasMatch(t)) {
        raws.add(_Raw(day, _words(t), values, ends));
        continue;
      }
    }
    if (openingNext) {
      // "Opening Balance   Total Debit   ..." with the figures under it.
      openingNext = false;
      if (m == null && values.isNotEmpty) {
        opening ??= values.first;
        continue;
      }
    }
    if (summaryNext) {
      summaryNext = false;
      if (m == null && values.length > 1) {
        opening ??= values.first;
        continue;
      }
    }
    final o = _open.firstMatch(t);
    if (o != null && (m == null || figures.length == 1)) {
      final after = figures.where((f) => f.start >= o.end).firstOrNull;
      if (after != null) {
        if (opening == null) maybeClosing = _onADay.hasMatch(o[0]!);
        opening ??= _signed(after);
      } else if (figures.isEmpty && m == null && raws.isEmpty) {
        openingNext = o.start < 4;
      } else if (figures.isEmpty && m == null && o.start < 4) {
        // The summary under the rows, with its figures on the next line.
        summaryNext = true;
      }
      continue;
    }
    if (_close.hasMatch(t) &&
        (m == null ||
            figures.length < 2 ||
            RegExp(
              r'^\s*(?:closing balance|carried forward|c/f|grand total)\b',
              caseSensitive: false,
            ).hasMatch(m.namedGroup('rest')!))) {
      continue;
    }
    if (m == null) {
      if (raws.isEmpty) continue;
      final last = raws.last;
      if (figures.isNotEmpty) {
        if (last.figures.isEmpty) {
          // The date and the words came first, the figures on the next line.
          last
            ..figures = values
            ..ends = ends
            ..text = _words('${last.text} $t');
        } else if (undatedRows &&
            // Far to the left of every amount: a foreign amount or a rate in
            // the narration.
            !(!flush &&
                ends.isNotEmpty &&
                raws.first.ends.isNotEmpty &&
                ends.last + 20 <
                    raws.map((r) => r.ends.lastOrNull ?? 0).reduce(math.max) &&
                // Unless it stands in a column of amounts.
                !raws.any(
                  (r) => r.ends.any((e) => (e - ends.last).abs() < 2),
                )) &&
            RegExp(r'[A-Za-z]{2}').hasMatch(t) &&
            (flush ? values.length > 1 : line.startsWith(RegExp(r'\s')))) {
          // The date is printed once for all of a day's rows.
          raws.add(_Raw(last.date, _words(t), values, ends));
        }
        continue;
      }
      // The rest of a narration.
      if (last.text.length < 140 && t.length < 80) {
        last.text = '${last.text} $t';
      }
      continue;
    }
    final d1 = parseDate(m.namedGroup('d1')!);
    final d2s = m.namedGroup('d2');
    final d2 = d2s == null ? null : parseDate(d2s);
    final date = second && d2 != null ? d2 : d1;
    if (date == null) return null;
    if (raws.isNotEmpty && raws.last.figures.isEmpty) raws.removeLast();
    raws.add(_Raw(date, _words(m.namedGroup('rest')!), values, ends));
  }
  if (raws.isNotEmpty && raws.last.figures.isEmpty) raws.removeLast();
  if (raws.length < 2) return null;
  if (maybeClosing) {
    final r =
        _solve(raws, opening, any: any) ??
        _solve(raws.reversed.toList(), opening, any: any);
    if (r != null) return r;
    opening = null;
  }
  return _solve(raws, opening, any: any) ??
      _solve(raws.reversed.toList(), opening, any: any);
}

String _words(String s) => s
    .replaceAll(_figure, ' ')
    .replaceAll(RegExp(r'\s+-(?=\s|$)|\s+'), ' ')
    .trim();

/// Rows that add up are right, so all that is left to settle is a first row
/// with no opening balance: the same two figures fit money in and money out. The columns of the other rows, then its words, say
/// which; with neither, it is left unread.
List<BalancedRow>? _solve(List<_Raw> rows, int? opening, {bool any = false}) {
  if (opening != null) {
    final r = _walk(rows, opening);
    if (r != null) return r;
  }
  // A printed opening balance that does not fit can be another figure.
  final answers = <List<BalancedRow>>[];
  final first = rows.first.figures;
  if (first.length < 2) return null;
  for (var j = first.length - 1; j >= 0; j--) {
    for (var i = first.length - 1; i >= 0; i--) {
      if (i == j) continue;
      for (final start in [
        first[j] - first[i].abs(),
        first[j] + first[i].abs(),
      ]) {
        final r = _walk(rows, start);
        if (r != null) answers.add(r);
      }
    }
    if (answers.isNotEmpty) break;
  }
  if (answers.isEmpty) return null;
  if (any && rows.length > 2) return answers.first;
  if (opening != null) return null;
  final asIn = answers
      .where((a) => a.first.direction == Direction.credit)
      .firstOrNull;
  final asOut = answers
      .where((a) => a.first.direction == Direction.debit)
      .firstOrNull;
  if (asIn == null || asOut == null) return asIn ?? asOut;
  // "147.50 DR" in a single column, as every other row has it.
  int? signOf(_Raw r, int amount) =>
      r.figures.where((f) => f.abs() == amount).firstOrNull;
  var signed = true, minus = false;
  for (var k = 1; k < rows.length; k++) {
    final f = signOf(rows[k], asIn[k].amountMinor);
    if (f == null || (f < 0) != (asIn[k].direction == Direction.debit)) {
      signed = false;
    }
    if (f != null && f < 0) minus = true;
  }
  if (signed && minus) {
    return signOf(rows.first, asIn.first.amountMinor)! < 0 ? asOut : asIn;
  }
  double? column(Direction d) {
    var n = 0, sum = 0;
    for (var k = 1; k < rows.length; k++) {
      if (asIn[k].direction != d) continue;
      final at = _endOf(rows[k], asIn[k].amountMinor);
      if (at == null) continue;
      n++;
      sum += at;
    }
    return n == 0 ? null : sum / n;
  }

  final at = _endOf(rows.first, asIn.first.amountMinor);
  final inCol = column(Direction.credit), outCol = column(Direction.debit);
  if (at != null && inCol != null && outCol != null) {
    if ((inCol - outCol).abs() > 4) {
      return (at - inCol).abs() < (at - outCol).abs() ? asIn : asOut;
    }
  } else if (at != null && (inCol ?? outCol) != null) {
    final same = (at - (inCol ?? outCol)!).abs() <= 3;
    final apart = (at - (inCol ?? outCol)!).abs() > 6;
    if (apart) return inCol != null ? asOut : asIn;
    if (same && rows.length > 3) {
      final words = _wordsSay(rows.first.text);
      if (words == null) return inCol != null ? asIn : asOut;
    }
  }
  return switch (_wordsSay(rows.first.text)) {
    Direction.credit => asIn,
    Direction.debit => asOut,
    null => null,
  };
}

Direction? _wordsSay(String text) {
  final isIn = RegExp(
    r'\b(?:cr|credit|credited|received|salary|inward|deposit|refund|interest|profit)\b',
    caseSensitive: false,
  ).hasMatch(text);
  final isOut = RegExp(
    r'\b(?:dr|debit|debited|pos|atm|atw|withdrawal|purchase|outward|charges?|fees?|payment)\b',
    caseSensitive: false,
  ).hasMatch(text);
  if (isIn == isOut) return null;
  return isIn ? Direction.credit : Direction.debit;
}

int? _endOf(_Raw r, int amount) {
  for (var i = 0; i < r.figures.length && i < r.ends.length; i++) {
    if (r.figures[i].abs() == amount) return r.ends[i];
  }
  return null;
}

List<BalancedRow>? _walk(List<_Raw> rows, int start) {
  var prev = start;
  final out = <BalancedRow>[];
  // Rows whose balance is printed only after the last of them.
  final waiting = <_Raw>[];
  BalancedRow row(_Raw r, int signed, int bal) => BalancedRow(
    date: r.date,
    description: r.text.isEmpty ? 'Transaction' : r.text,
    amountMinor: signed.abs(),
    direction: signed > 0 ? Direction.credit : Direction.debit,
    balanceMinor: bal,
  );
  for (final r in rows) {
    if (r.figures.length == 1) {
      if (waiting.length == 4) return null;
      waiting.add(r);
      continue;
    }
    List<BalancedRow>? hit;
    // The balance is printed after the amount almost everywhere.
    for (var j = r.figures.length - 1; j >= 0 && hit == null; j--) {
      for (var i = r.figures.length - 1; i >= 0 && hit == null; i--) {
        if (i == j) continue;
        final amount = r.figures[i].abs(), bal = r.figures[j];
        if (amount == 0) continue;
        // Every way the waiting rows and this one can add up; only one may.
        final ways = <List<BalancedRow>>[];
        for (var bits = 0; bits < 1 << (waiting.length + 1); bits++) {
          var at = prev;
          final some = <BalancedRow>[];
          for (var k = 0; k <= waiting.length; k++) {
            final src = k < waiting.length ? waiting[k] : r;
            final a = k < waiting.length ? src.figures.first.abs() : amount;
            final signed = bits & (1 << k) == 0 ? -a : a;
            at += signed;
            some.add(row(src, signed, at));
          }
          if (at == bal) ways.add(some);
        }
        if (ways.length == 1) hit = ways.first;
      }
    }
    if (hit == null) return null;
    out.addAll(hit);
    waiting.clear();
    prev = hit.last.balanceMinor;
  }
  return waiting.isEmpty ? out : null;
}
