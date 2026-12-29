/// Reads a card statement whose rows are cells: one to a line, set apart by
/// bars or dashes, with day and month only, with brackets or a word for money
/// back (#699).
///
/// Like the reader by totals, an answer counts only when it comes to what the
/// bank printed: the balance before, plus what was spent, less what was paid,
/// is the balance after; or both totals; or a running balance on every row.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dates.dart';
import 'statement_card.dart' show CardRow;
import 'types.dart';

const _mon = 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec';
const _full =
    '(?:\\d{4}-\\d{2}-\\d{2}|\\d{1,2}[/.\\-]\\d{1,2}[/.\\-](?:\\d{4}|\\d{2})'
    '|\\d{1,2}[ \\-]?(?:$_mon)[a-z]*[ \\-,]*(?:\\d{4}|\\d{2}(?=\\s|\\|)))(?!\\d)';
const _short =
    '(?:\\d{1,2}[ \\-](?:$_mon)[a-z]*|(?:$_mon)[a-z]* \\d{1,2}|\\d{2}/\\d{2})(?![\\d/])';
final _rowStart = RegExp(
  '^\\s*\\|?\\s*(?:\\d{1,3}[\\s|]+)??(?<d>$_full|$_short)(?:[\\s|]+(?:$_full|$_short))?(?=[\\s|]|\$)(?<rest>.*)\$',
  caseSensitive: false,
);
const _figure =
    r'(?:(?<=\s|\||^)(?<w>debit|credit|dr|cr)\.?\s+)?(?<o>\()?(?<s>[+\-−]?)\s?(?:(?:AED|INR|Rs\.?|₹)\s?)?(?<s2>-?)(?<n>\d[\d,]*\.\d{2})(?!\d)(?<c>\))?(?:\s?(?<m>cr|dr|credit|debit)(?![\w.]))?';
final _figures = RegExp(
  '(?<=^|\\s|\\|)$_figure(?=\\s|\\||\$)',
  caseSensitive: false,
);

/// The figures and empty cells a row ends with.
final _tail = RegExp(
  r'(?:(?<=^|\s|\|)(?:'
  '${_figure.replaceAll(RegExp(r'\?<[a-z]\d?>'), '?:')}'
  r'|--?|nil)(?=\s|\||$)[\s|]*)+$',
  caseSensitive: false,
);
final _notARow = RegExp(
  r'^[\s|]*(?:opening|closing|previous|balance|brought forward|carried forward|total|sub-?total)\b',
  caseSensitive: false,
);
final _labelLine = RegExp(
  r'^\s*(?:page|date|txn|total|opening|closing|previous|balance|summary|new|purchases?|payments?|statement|continued|details|minimum|amount|card|last|spent|paid|outstanding|debits?|credits?|due|pay|points|rewards?|end)\b',
  caseSensitive: false,
);
final _spentLabel = RegExp(
  r'\b(?:purchases?|spent|spend|charges|debits?|new (?:charges|transactions))\b',
  caseSensitive: false,
);
final _paidLabel = RegExp(
  r'\b(?:payments?|paid|credits?|refunds?|refunded)\b',
  caseSensitive: false,
);
final _beforeLabel = RegExp(
  r'\b(?:previous|opening|last (?:month|statement|bill)|brought forward)\b',
  caseSensitive: false,
);
final _afterLabel = RegExp(
  r'\b(?:total (?:amount |payment )?(?:due|dues|outstanding|balance)|(?:closing|new|current|outstanding|statement) balance|balance (?:due|now|as (?:of|on)|this month|carried forward)|carried forward|amount due|now due|total dues|outstanding|what you owe)\b',
  caseSensitive: false,
);
final _debitHead = RegExp(
  r'\b(?:debits?|dr|charges|spends?|purchases?|withdrawals?)\b',
  caseSensitive: false,
);
final _creditHead = RegExp(
  r'\b(?:credits?|cr|payments?|paid|deposits?)\b',
  caseSensitive: false,
);

class _Cell {
  const _Cell(this.value, this.negative, this.mark, {this.plus = false});
  final int value;
  final bool negative, plus;

  /// 'c', 'd' or ''.
  final String mark;
}

class _Row {
  _Row(this.date, this.words);
  final CalDate date;
  String words;
  List<_Cell?> cells = const [];

  /// Lines since the figures, for the rest of a long name.
  int after = 0;
}

_Cell? _cell(RegExpMatch m) {
  final v = parseMinorUnits(m.namedGroup('n')!);
  if (v == null) return null;
  final mark = (m.namedGroup('m') ?? m.namedGroup('w') ?? '').toLowerCase();
  return _Cell(
    v,
    m.namedGroup('o') != null ||
        const {'-', '−'}.contains(m.namedGroup('s')) ||
        m.namedGroup('s2') == '-',
    mark.isEmpty ? '' : mark[0],
    plus: m.namedGroup('s') == '+',
  );
}

List<_Cell?> _cellsOf(String line, String tail) {
  if (line.contains('|')) {
    final parts = line.split('|');
    final from = parts.indexWhere(
      (p) =>
          _figures.hasMatch(p) &&
          p.trim() == _figures.firstMatch(p)![0]!.trim(),
    );
    if (from < 0) return const [];
    // Empty cells before the first figure are columns too.
    var start = from;
    while (start > 0 && parts[start - 1].trim().isEmpty) {
      start--;
    }
    return [
      for (final p in parts.skip(start))
        switch (_figures.firstMatch(p)) {
          final m? => _cell(m),
          null => null,
        },
    ];
  }
  return [
    for (final m in RegExp(
      '(?<=^|\\s)(?:$_figure|(?<dash>--?|nil))(?=\\s|\$)',
      caseSensitive: false,
    ).allMatches(tail))
      m.namedGroup('dash') != null ? null : _cell(m),
  ];
}

/// The day the statement closes, for rows with no year.
CalDate? _closes(String text) {
  for (final l in text.split('\n')) {
    if (RegExp(r'\b(?:due|pay)\b', caseSensitive: false).hasMatch(l)) continue;
    final all = RegExp(
      '(?<![\\w/])$_full',
      caseSensitive: false,
    ).allMatches(l).toList();
    for (final m in all.reversed) {
      final d = parseDate(m[0]!);
      if (d != null) return d;
    }
    final my = RegExp(
      '\\b($_mon)[a-z]* (20\\d{2})\\b',
      caseSensitive: false,
    ).firstMatch(l);
    if (my != null) {
      final d = parseDate('28 ${my[1]} ${my[2]}');
      if (d != null) return d.addDays(3);
    }
  }
  return null;
}

CalDate? _dateOf(String s, CalDate? close) {
  final whole = parseDate(s);
  if (whole != null && RegExp('^$_full\$', caseSensitive: false).hasMatch(s)) {
    return whole;
  }
  if (close == null) return null;
  final md = RegExp(
    '^($_mon)[a-z]* (\\d{1,2})\$',
    caseSensitive: false,
  ).firstMatch(s);
  final day = md != null
      ? '${md[2]} ${md[1]}'
      : RegExp(r'^\d{2}/\d{2}$').hasMatch(s)
      ? s
      : s.replaceAll('-', ' ');
  final sep = day.contains('/') ? '/' : ' ';
  final d = parseDate('$day$sep${close.year}');
  if (d != null && d.daysSince(close) <= 10) return d;
  return parseDate('$day$sep${close.year - 1}');
}

/// The rows of a card statement, or null unless the bank's own figures prove
/// them.
List<CardRow>? cardRowsByCells(String text) {
  final close = _closes(text);
  final rows = <_Row>[];
  final spent = <int>{}, paid = <int>{}, before = <int>{}, after = <int>{};
  final pairs = <(int, int)>[];
  bool? debitFirst;
  _Row? open;
  var label = '';
  for (final line in text.split('\n')) {
    final t = line.trim();
    if (t.isEmpty) continue;
    if (RegExp(r'^cr\.?$', caseSensitive: false).hasMatch(t)) {
      // "CR" on the line under its amount.
      final c = rows.lastOrNull?.cells;
      if (c != null && c.length == 1 && c.single != null) {
        rows.last.cells = [_Cell(c.single!.value, false, 'c')];
      }
      continue;
    }
    final m = _rowStart.firstMatch(line);
    final rest = m?.namedGroup('rest') ?? '';
    final date = m == null ? null : _dateOf(m.namedGroup('d')!, close);
    if (date != null && !_notARow.hasMatch(rest)) {
      open = _Row(date, '');
      final tail = _tail.firstMatch(rest);
      if (tail != null && _figures.hasMatch(tail[0]!)) {
        open
          ..words = rest.substring(0, tail.start)
          ..cells = _cellsOf(rest, tail[0]!);
        rows.add(open);
      } else {
        open.words = rest;
      }
      continue;
    }
    final tail = _tail.firstMatch(line);
    final has = tail != null && _figures.hasMatch(tail[0]!);
    if (open != null && open.cells.isEmpty) {
      if (has) {
        open
          ..words = '${open.words} ${line.substring(0, tail.start)}'
          ..cells = _cellsOf(line, tail[0]!);
        rows.add(open);
        continue;
      }
      if (open.words.length < 160 &&
          (open.words.trim().isEmpty || !_labelLine.hasMatch(t))) {
        open.words = '${open.words} $t';
        continue;
      }
      open = null;
    }
    if (!has) {
      if (open != null &&
          open.after++ == 0 &&
          t.length < 40 &&
          !_labelLine.hasMatch(t)) {
        open.words = '${open.words} $t';
      }
      final d = _debitHead.firstMatch(t), c = _creditHead.firstMatch(t);
      if (d != null &&
          c != null &&
          RegExp(r'\bdate\b', caseSensitive: false).hasMatch(t)) {
        debitFirst = d.start < c.start;
      }
      label = t;
      continue;
    }
    open = null;
    final values = [
      for (final f in _figures.allMatches(line))
        ?parseMinorUnits(f.namedGroup('n')!),
    ];
    if (RegExp(
          r'^[\s|]*(?:grand )?totals?\b[\s|]*(?=\d)',
          caseSensitive: false,
        ).hasMatch(line) &&
        values.length > 1) {
      pairs.add((values[0], values[1]));
      continue;
    }
    var from = 0;
    for (final f in _figures.allMatches(line)) {
      final v = parseMinorUnits(f.namedGroup('n')!);
      var own = line.substring(from, f.start);
      from = f.end;
      if (!RegExp('[A-Za-z]{3}').hasMatch(own)) own = label;
      if (v == null) continue;
      if (_beforeLabel.hasMatch(own)) {
        before.add(v);
      } else if (_afterLabel.hasMatch(own)) {
        after.add(v);
      } else {
        if (_spentLabel.hasMatch(own)) spent.add(v);
        if (_paidLabel.hasMatch(own)) paid.add(v);
      }
    }
  }
  rows.removeWhere((r) => r.cells.every((c) => c == null));
  if (rows.length < 3) return null;

  bool proven(List<CardRow> read, {bool columns = false}) {
    var out = 0, back = 0;
    for (final r in read) {
      r.direction == Direction.debit
          ? out += r.amountMinor
          : back += r.amountMinor;
    }
    if (out == back) return false;
    return before.any((b) => after.contains(b + out - back)) ||
        (out > 0 && back > 0 && spent.contains(out) && paid.contains(back)) ||
        (columns &&
            debitFirst != null &&
            out > 0 &&
            back > 0 &&
            pairs.contains(debitFirst ? (out, back) : (back, out)));
  }

  _Cell? at(_Row r, int i) =>
      i < r.cells.length ? r.cells[r.cells.length - 1 - i] : null;
  CardRow made(_Row r, int amount, bool credit) => CardRow(
    r.date,
    _words(r.words),
    amount,
    credit ? Direction.credit : Direction.debit,
  );

  for (var i = 0; i < 3; i++) {
    if (!rows.every((r) => at(r, i) != null)) continue;
    // "+ 2,140.00" for money back, and no sign on what was spent.
    final plusBack =
        rows.any((r) => at(r, i)!.plus) && !rows.any((r) => at(r, i)!.negative);
    for (final minusIsCredit in [true, false]) {
      final read = [
        for (final r in rows)
          if (at(r, i) case final c? when c.value > 0)
            made(
              r,
              c.value,
              c.mark.isNotEmpty
                  ? c.mark == 'c'
                  : plusBack
                  ? c.plus == minusIsCredit
                  : c.negative == minusIsCredit,
            ),
      ];
      if (read.length >= 3 && proven(read)) return read;
    }
  }
  for (var a = 0; a < 4; a++) {
    for (var b = 0; b < 4; b++) {
      if (a == b) continue;
      bool on(_Row r, int i) => (at(r, i)?.value ?? 0) > 0;
      if (!rows.every((r) => on(r, a) != on(r, b))) continue;
      final read = [
        for (final r in rows) made(r, at(r, on(r, a) ? a : b)!.value, on(r, b)),
      ];
      // The debit column stands where the heading has it.
      if (debitFirst != null && debitFirst != (a > b)) continue;
      if (proven(read, columns: true)) return read;
    }
  }
  // What is owed after each row.
  for (final start in before) {
    for (final order in [rows, rows.reversed.toList()]) {
      var owed = start;
      final read = <CardRow>[];
      for (final r in order) {
        final now = at(r, 0);
        if (now == null) break;
        final step = now.value - owed;
        if (step == 0 ||
            !r.cells
                .take(r.cells.length - 1)
                .any((c) => c?.value == step.abs())) {
          break;
        }
        read.add(made(r, step.abs(), step < 0));
        owed = now.value;
      }
      // On a card what comes off is a payment or money back, by its words.
      final off = read.where((r) => r.direction == Direction.credit);
      final said = off.where((r) => _moneyBack.hasMatch(r.description));
      if (read.length == rows.length && said.length * 2 > off.length) {
        return read;
      }
    }
  }
  return null;
}

final _moneyBack = RegExp(
  r'\b(?:payments?|paid|settlement|received|refund|revers(?:al|ed)|cash ?back|credit|thank)\b',
  caseSensitive: false,
);

String _words(String s) => s
    .replaceAll('|', ' ')
    .replaceAll(RegExp(r'^\s*\d{6,}\s'), ' ')
    .replaceAll(
      RegExp(
        r'\s(?:debit|credit)\s*(?:AED|INR|Rs\.?)?\s*$',
        caseSensitive: false,
      ),
      ' ',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
