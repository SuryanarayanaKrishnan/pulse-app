/// Reads a card statement by its own totals, whatever the columns are called
/// (#699).
///
/// A card statement prints what was bought and what was paid, or the balance
/// before and after. The rows are read under every sensible idea of which
/// column holds the amount and which sign means money back, and an answer is
/// used only when it comes to the totals the bank printed. So it is never a
/// guess: when nothing adds up, this gives null and the layouts decide.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dates.dart';
import 'types.dart';

class CardRow {
  const CardRow(this.date, this.description, this.amountMinor, this.direction);
  final CalDate date;
  final String description;
  final int amountMinor;
  final Direction direction;
}

const _mon = 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec';
const _date =
    '(?:\\d{4}-\\d{2}-\\d{2}|\\d{1,2}[/.\\-]\\d{1,2}[/.\\-]\\d{2,4}'
    '|\\d{1,2}[ \\-]?(?:$_mon)[a-z]*[ \\-,]*(?:\\d{4}|\\d{2}))(?!\\d)';
final _dateAt = RegExp('(?<![\\w/])$_date', caseSensitive: false);
final _dayHeading = RegExp(
  '^\\s*(?:(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?,?\\s+)?($_date)\\s*\$',
  caseSensitive: false,
);
final _figure = RegExp(
  r'(?<![\w.,/])(?<s>[+\-−]?)\s{0,2}(?:(?:AED|INR|Rs\.?|₹|C(?= ?\d))\s?)?(?<n>\d[\d,]*\.\d{2})(?![\d.])(?:(?<m>-)(?=\s|$)|\s*(?<m2>cr|dr|c|d)(?![\w.])(?! ?\d))?',
  caseSensitive: false,
);
final _notARow = RegExp(
  r'^\s*(?:opening|closing|previous|brought forward|carried forward|total|sub-?total|due date|minimum|statement (?:date|period)|card (?:no|number)|credit limit)\b',
  caseSensitive: false,
);
final _spentLabel = RegExp(
  r'\b(?:purchases?|spent|spend|charges|debits?|new (?:charges|transactions))\b',
  caseSensitive: false,
);
final _paidLabel = RegExp(
  r'\b(?:payments?|paid|credits?|refunds?)\b',
  caseSensitive: false,
);
final _beforeLabel = RegExp(
  r'\b(?:previous|opening|last (?:month|statement|bill)|brought forward)\b',
  caseSensitive: false,
);
final _afterLabel = RegExp(
  r'\b(?:total (?:amount |payment )?(?:due|dues|outstanding)|(?:closing|new|current|outstanding|statement) balance|balance (?:due|this month)|amount due|now due|total dues)\b',
  caseSensitive: false,
);

class _Fig {
  const _Fig(this.value, this.end, this.endMarked, this.sign, this.mark);
  final int value, end;

  /// Where "CR" ends, when the row has one: a column can be set by either.
  final int endMarked;

  bool endsAt(int column) =>
      (end - column).abs() <= 2 || (endMarked - column).abs() <= 1;

  /// '+', '-' or ''.
  final String sign;

  /// 'c', 'd' or ''.
  final String mark;
}

class _Row {
  _Row(this.date, this.words, this.figures);
  final CalDate date;
  final String words;
  final List<_Fig> figures;
}

List<_Fig> _figures(String line) => [
  for (final m in _figure.allMatches(line))
    if (parseMinorUnits(m.namedGroup('n')!) case final v?)
      _Fig(
        v,
        m.start + m[0]!.indexOf(m.namedGroup('n')!) + m.namedGroup('n')!.length,
        m.end,
        m.namedGroup('s') == '−' ? '-' : m.namedGroup('s')!,
        (m.namedGroup('m') == '-' ? 'c' : m.namedGroup('m2') ?? '')
            .toLowerCase()
            .replaceAll('r', ''),
      ),
];

/// The rows of a card statement in the order printed, or null unless they
/// come to the totals printed on it.
List<CardRow>? cardRowsByTotals(String text) {
  final rows = <_Row>[];
  final spent = <int>{}, paid = <int>{}, before = <int>{}, after = <int>{};
  CalDate? day;
  var labels = '', fresh = false;
  for (final line in text.replaceAll('|', ' ').split('\n')) {
    if (line.trim().isEmpty) continue;
    final heading = _dayHeading.firstMatch(line);
    if (heading != null) {
      day = parseDate(heading[1]!);
      labels = '';
      continue;
    }
    final figs = _figures(line);
    final dates = _dateAt.allMatches(line).toList();
    final first = dates.firstOrNull;
    final d = first == null ? null : parseDate(first[0]!);
    if (d != null &&
        figs.isNotEmpty &&
        first!.start < 40 &&
        // A row says what it was for.
        RegExp('[A-Za-z]{2}')
            .hasMatch(line.substring(first.end).replaceAll(_figure, ' ')) &&
        figs.last.end > first.end &&
        !_notARow.hasMatch(
          line.substring(
            dates[dates.length > 1 && dates[1].start - first.end < 6 ? 1 : 0]
                .end,
          ),
        )) {
      // Two dates: the day of the purchase is the first.
      var at = first.end;
      if (dates.length > 1 &&
          line.substring(at, dates[1].start).trim().isEmpty) {
        at = dates[1].end;
      }
      rows.add(_Row(d, _words(line.substring(at)), figs));
      day = null;
      continue;
    }
    if (day != null &&
        figs.isNotEmpty &&
        line.startsWith(RegExp(r'\s')) &&
        RegExp('[A-Za-z]{2}').hasMatch(line)) {
      rows.add(_Row(day, _words(line), figs));
      continue;
    }
    // A total under its label, or beside it.
    if (figs.isEmpty) {
      // Labels can run over two lines.
      if (RegExp('[A-Za-z]{3}').hasMatch(line)) {
        labels = fresh ? '$labels $line' : line;
        fresh = true;
      }
      continue;
    }
    fresh = false;
    var from = 0;
    for (final f in figs) {
      // The words just before the figure, or else all there are.
      final own = line.substring(from, f.end);
      from = f.endMarked;
      final all =
          _spentLabel.hasMatch(own) ||
              _paidLabel.hasMatch(own) ||
              _beforeLabel.hasMatch(own) ||
              _afterLabel.hasMatch(own)
          ? own
          : '$labels $line';
      if (_spentLabel.hasMatch(all)) spent.add(f.value);
      if (_paidLabel.hasMatch(all)) paid.add(f.value);
      if (_beforeLabel.hasMatch(all)) before.add(f.value);
      if (_afterLabel.hasMatch(all)) after.add(f.value);
    }
  }
  if (rows.length < 3) return null;
  final pair = _byTwoColumns(rows, spent, paid, before, after);
  if (pair != null) return pair;
  // Tables under the payments have dates too: the payments come first.
  for (var n = rows.length; n >= 3 && n >= rows.length - 12; n--) {
    final some = rows.sublist(0, n);
    for (final column in _columns(some)) {
      for (final plusIsCredit in [false, true]) {
        final read = _read(some, column, plusIsCredit);
        if (read == null) continue;
        var out = 0, back = 0;
        for (final r in read) {
          r.direction == Direction.debit
              ? out += r.amountMinor
              : back += r.amountMinor;
        }
        // Rows left out that have an amount in the same column belong to the
        // payments, unless every total says otherwise.
        final whole = rows
            .skip(n)
            .every((r) => !r.figures.any((f) => f.endsAt(column)));
        final both =
            spent.contains(out) &&
            (paid.contains(back) || (back == 0 && whole));
        final balances = before.any((b) => after.contains(b + out - back));
        final oneTotal =
            n >= 5 &&
            whole &&
            spent.contains(out) &&
            out % 100000 != 0 &&
            out > 0;
        if (both || (balances && read.length >= 3) || oneTotal) return read;
      }
    }
  }
  return null;
}

/// A debit and a credit column, whichever comes first: every row has a figure
/// in one of them, and the totals say which is which.
List<CardRow>? _byTwoColumns(
  List<_Row> rows,
  Set<int> spent,
  Set<int> paid,
  Set<int> before,
  Set<int> after,
) {
  final ends = <int>{for (final r in rows) ...r.figures.map((f) => f.end)};
  _Fig? at(_Row r, int e) =>
      r.figures.where((f) => (f.end - e).abs() <= 2 && f.value > 0).firstOrNull;
  for (final a in ends) {
    for (final b in ends) {
      if ((a - b).abs() < 6) continue;
      if (!rows.every((r) => (at(r, a) == null) != (at(r, b) == null))) {
        continue;
      }
      var out = 0, back = 0;
      for (final r in rows) {
        out += at(r, a)?.value ?? 0;
        back += at(r, b)?.value ?? 0;
      }
      if (out == 0 || back == 0) continue;
      if ((spent.contains(out) && paid.contains(back)) ||
          before.any((x) => after.contains(x + out - back))) {
        return [
          for (final r in rows)
            CardRow(
              r.date,
              r.words,
              (at(r, a) ?? at(r, b))!.value,
              at(r, a) != null ? Direction.debit : Direction.credit,
            ),
        ];
      }
    }
  }
  return null;
}

/// Where the amounts end, most rows first: "right to left" in a tie.
List<int> _columns(List<_Row> rows) {
  final ends = <int>{for (final r in rows) ...r.figures.map((f) => f.end)};
  int near(int e) =>
      rows.where((r) => r.figures.any((f) => f.endsAt(e))).length;
  final list = ends.toList()
    ..sort((a, b) {
      final c = near(b).compareTo(near(a));
      return c != 0 ? c : b.compareTo(a);
    });
  return list.where((e) => near(e) * 10 >= rows.length * 9).take(6).toList();
}

List<CardRow>? _read(List<_Row> rows, int column, bool plusIsCredit) {
  final out = <CardRow>[];
  for (final r in rows) {
    final f = r.figures.where((f) => f.endsAt(column)).lastOrNull;
    if (f == null) return null;
    if (f.value == 0) continue;
    final credit =
        f.mark == 'c' ||
        (f.mark.isEmpty && f.sign == (plusIsCredit ? '+' : '-'));
    out.add(
      CardRow(
        r.date,
        r.words,
        f.value,
        credit ? Direction.credit : Direction.debit,
      ),
    );
  }
  return out.length < 3 ? null : out;
}

String _words(String s) => s
    .replaceAll(_figure, ' ')
    .replaceAll(RegExp(r'^\s*\d{2}:\d{2}(?::\d{2})?\b'), ' ')
    .replaceAll(RegExp(r'\s{2,}.*$'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
