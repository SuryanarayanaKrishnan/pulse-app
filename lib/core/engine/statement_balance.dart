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
  '^(?:\\d{1,4}\\s+)?(?<d1>$_date)(?=\\s|\$)(?:\\s+(?:\\d{2}:\\d{2}(?::\\d{2})?\\s+)?(?<d2>$_date)(?=\\s|\$))?(?<rest>.*)\$',
  caseSensitive: false,
);

/// A figure with two decimals: references and counts have none.
final _figure = RegExp(
  r'(?<![\w.,/+\-])(?<s>[+\-]?)(?<n>\d[\d,]*\.\d{2})(?!\d)\s*(?<m>cr|dr|c|d)?(?![\w.])\.?',
  caseSensitive: false,
);
final _open = RegExp(
  r'\b(?:opening balance|balance (?:brought forward|b/?f|as on|forward)|brought forward|b/f)\b',
  caseSensitive: false,
);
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
  _Raw(this.date, this.text, this.figures);
  final CalDate date;
  String text;
  final List<int> figures;
}

/// The rows of [text], oldest first, or null unless there are at least two
/// and every one adds up from the opening balance on.
List<BalancedRow>? rowsByRunningBalance(String text) {
  final clean = text
      .replaceAll('|', ' ')
      .replaceAllMapped(
        RegExp(r'\((cr|dr)\)', caseSensitive: false),
        (m) => ' ${m[1]}',
      );
  final second = _valueFirst.hasMatch(clean);
  int? opening;
  final raws = <_Raw>[];
  for (final line in clean.split('\n')) {
    final t = line.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) continue;
    final figures = _figure.allMatches(t).toList();
    final m = _row.firstMatch(t);
    if (_open.hasMatch(t) && (m == null || figures.length == 1)) {
      if (figures.isNotEmpty) opening ??= _signed(figures.last);
      continue;
    }
    if (_close.hasMatch(t) && (m == null || figures.length < 2)) {
      if (raws.isNotEmpty && m == null && figures.isNotEmpty) {
        // A total ends the table; a page can carry on after it.
        continue;
      }
      continue;
    }
    if (m == null) {
      // The rest of a narration.
      if (raws.isNotEmpty &&
          figures.isEmpty &&
          raws.last.text.length < 140 &&
          t.length < 80) {
        raws.last.text = '${raws.last.text} $t';
      }
      continue;
    }
    if (figures.length < 2) {
      if (figures.isEmpty) continue;
      return null; // A dated row with one figure cannot be checked.
    }
    final d1 = parseDate(m.namedGroup('d1')!);
    final d2s = m.namedGroup('d2');
    final d2 = d2s == null ? null : parseDate(d2s);
    final date = second && d2 != null ? d2 : d1;
    if (date == null) return null;
    raws.add(
      _Raw(
        date,
        m
            .namedGroup('rest')!
            .replaceAll(_figure, ' ')
            .replaceAll(RegExp(r'\s+-(?=\s|$)|\s+'), ' ')
            .trim(),
        [for (final f in figures) ?_signed(f)],
      ),
    );
  }
  if (raws.length < 2) return null;
  return _solve(raws, opening) ?? _solve(raws.reversed.toList(), opening);
}

List<BalancedRow>? _solve(List<_Raw> rows, int? opening) {
  // With no opening balance printed, the first row's own figures give the
  // two it could have been; only the right one lets the second row add up.
  final starts = <int>[
    if (opening != null)
      opening
    else
      for (final b in rows.first.figures)
        for (final a in rows.first.figures)
          if (!identical(a, b)) ...[b - a.abs(), b + a.abs()],
  ];
  for (final start in starts) {
    var prev = start;
    final out = <BalancedRow>[];
    for (final r in rows) {
      BalancedRow? hit;
      // The balance is printed after the amount almost everywhere.
      for (var j = r.figures.length - 1; j >= 0 && hit == null; j--) {
        for (var i = r.figures.length - 1; i >= 0 && hit == null; i--) {
          if (i == j) continue;
          final amount = r.figures[i].abs(), bal = r.figures[j];
          if (amount == 0 || (bal - prev).abs() != amount) continue;
          hit = BalancedRow(
            date: r.date,
            description: r.text.isEmpty ? 'Transaction' : r.text,
            amountMinor: amount,
            direction: bal > prev ? Direction.credit : Direction.debit,
            balanceMinor: bal,
          );
        }
      }
      if (hit == null) break;
      out.add(hit);
      prev = hit.balanceMinor;
    }
    if (out.length == rows.length) return out;
  }
  return null;
}
