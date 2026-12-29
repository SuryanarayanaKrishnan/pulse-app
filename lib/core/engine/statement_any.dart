/// Reads a statement whatever its layout, and only when the bank's own
/// figures prove the reading (#699).
///
/// The other readers each know a shape: a row to a line, a column of balances,
/// one cell to a line. A bank with a new shape defeats them all. This one does
/// not look at lines or columns. It takes the page as a stream of dates, sums
/// and words, tries every plain idea of what a row is and which sum in it is
/// the amount, and keeps the one idea whose rows come to what the bank
/// printed: a running balance that adds up, the total in and the total out, or
/// the balance before and after. When none does, it has no answer.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dates.dart';
import 'types.dart';

class ProvenRow {
  const ProvenRow(
    this.date,
    this.words,
    this.amountMinor,
    this.direction,
    this.balanceMinor,
  );
  final CalDate date;
  final String words;
  final int amountMinor;
  final Direction direction;
  final int? balanceMinor;
}

const _mon = 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec';
const _full =
    '(?:\\d{4}-\\d{2}-\\d{2}|\\d{1,2}[/.\\-]\\d{1,2}[/.\\-](?:\\d{4}|\\d{2})'
    '|\\d{1,2}[ \\-/]?(?:$_mon)[a-z]*[ \\-,/]*(?:\\d{4}|\\d{2})'
    '|(?:$_mon)[a-z]* \\d{1,2},? \\d{4})(?![\\w/:])';
const _short =
    '(?:\\d{1,2}[ \\-]?(?:$_mon)(?:[a-z]*)|(?:$_mon)[a-z]* ?\\d{1,2}|\\d{2}/\\d{2})(?![\\d/\\w])';
final _dateHere = RegExp(
  '^(?:(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*,?\\s+)?(?<d>$_full|$_short)',
  caseSensitive: false,
);
final _fullDate = RegExp('^$_full\$', caseSensitive: false);
final _serial = RegExp(r'^(?:\d{1,4}[\s.)]+)(?=\d)');
final _clock = RegExp(
  r'^(?:\d{1,2}:\d{2}(?::\d{2})?(?:\s?[ap]m)?)\b',
  caseSensitive: false,
);

/// A sum in the statement's own money.
final _sum = RegExp(
  r'(?<![\w.])(?<w>(?:debit|credit|withdrawal|deposit)\s+)?(?<o>\()?(?<s>[+\-−])?\s*(?:(?:AED|INR|Rs\.?|₹|`)\s*)?(?<s2>[+\-−])?\s?(?<n>\d{1,3}(?:,\d{2,3})+\.\d{2}|\d+\.\d{2})(?<c>\))?(?![\d%])(?:(?<t>-)(?=\s|$)|\s*(?:\((?<p>cr|dr)\)|(?<m>cr|dr|c|d)(?!\w|\.\w)))?',
  caseSensitive: false,
);

/// The shop's money, a rate, a share.
final _otherMoney = RegExp(
  r'(?<![A-Za-z])(?:USD|EUR|GBP|SAR|TRY|CHF|JPY|THB|SGD|QAR|OMR|KWD|BHD|PKR|LKR|PHP|EGP|CAD|AUD|NZD|HKD|MYR|IDR|ZAR|CNY|GEL|AZN|JOD|SEK|NOK|DKK) ?[+\-]?\d[\d,]*(?:\.\d+)?(?!\d)|\d[\d,]*(?:\.\d+)? (?:POUNDS?|US DOLLARS?|EUROS?|UAE DIRHAMS?|USD|EUR|GBP|SAR|TRY|CHF|JPY|THB|SGD|QAR|OMR|KWD|BHD|PKR|LKR|PHP|EGP)\b|@ ?\d+\.\d+|\brate:? ?\d+\.\d+|\b\d+\.\d+ ?%',
);
final _between = RegExp(
  r'^[\s|,;:.\-–]*(?:(?:balance|bal|debit|credit|amount|running|aed|inr|rs|nil|available|avl|cr|dr)[\s|,;:.\-–]*)*$',
  caseSensitive: false,
);
final _beforeLabel = RegExp(
  r'\b(?:previous|opening|started with|last (?:month|statement|bill)|brought forward|b/f|balance (?:on|as (?:on|of|at)|at start))\b',
  caseSensitive: false,
);
final _afterLabel = RegExp(
  r'\b(?:closing|ended with|carried forward|c/f|new balance|current balance|total (?:amount |payment )?(?:due|dues|outstanding|balance)|statement balance|outstanding|amount due|total dues|available balance|balance (?:on|as (?:on|of|at)|at end|due)|you owe)\b',
  caseSensitive: false,
);
final _notARow = RegExp(
  r'^[\s|,:.]*(?:opening|closing|previous|balance (?:brought|carried|b/f|c/f|on|as)|brought forward|carried forward|total|sub-?total|grand total)\b',
  caseSensitive: false,
);

class _Sum {
  const _Sum(this.value, this.mark, this.end, this.cell);
  final int value;

  /// '+', '-', 'c', 'd' or ''.
  final String mark;

  /// Which cell of a table drawn with bars it stands in.
  final int cell;

  /// Where on its line the digits end.
  final int end;
}

class _Item {
  _Item.date(this.date, {required this.alone}) : sum = null, words = '';
  _Item.sum(this.sum) : date = null, alone = false, words = '';
  _Item.words(this.words) : date = null, alone = false, sum = null;
  final CalDate? date;

  /// A date with nothing else on its line.
  final bool alone;
  final _Sum? sum;
  final String words;
}

class _Row {
  _Row(this.date);
  final CalDate date;
  String words = '';
  final List<_Sum> sums = [];
}

CalDate? _closes(String text) {
  CalDate? last;
  for (final l in text.split('\n').take(40)) {
    if (RegExp(
          r'\b(?:due|pay|from|valid)\b',
          caseSensitive: false,
        ).hasMatch(l) &&
        !RegExp(
          r'\b(?:to|statement date)\b',
          caseSensitive: false,
        ).hasMatch(l)) {
      continue;
    }
    for (final m in RegExp(
      '(?<![\\w/])$_full',
      caseSensitive: false,
    ).allMatches(l)) {
      final d = parseDate(m[0]!.replaceAll(RegExp(r'\s+'), ' '));
      if (d != null && (last == null || d > last)) last = d;
    }
    if (last != null) return last;
  }
  // "Statement Date : 28OCT", and the year somewhere else.
  final year = RegExp(r'\b20\d{2}\b').firstMatch(text)?[0];
  if (year == null) return null;
  final day = RegExp(
    '\\b(?:statement|bill|closing) date\\b\\W*(\\d{1,2})[ \\-]?($_mon)',
    caseSensitive: false,
  ).firstMatch(text);
  return parseDate(day == null ? '31 Dec $year' : '${day[1]} ${day[2]} $year');
}

CalDate? _dated(String s, CalDate? close) {
  if (_fullDate.hasMatch(s)) {
    final spaced = s.replaceFirstMapped(
      RegExp(
        '^(\\d{1,2})[ \\-/]?($_mon)[a-z]*[ \\-,/]*(\\d{2,4})\$',
        caseSensitive: false,
      ),
      (m) => '${m[1]} ${m[2]} ${m[3]!.length == 2 ? '20${m[3]}' : m[3]}',
    );
    return parseDate(spaced);
  }
  if (close == null) return null;
  final md = RegExp(
    '^($_mon)[a-z]* ?(\\d{1,2})\$',
    caseSensitive: false,
  ).firstMatch(s);
  final dm = RegExp(
    '^(\\d{1,2})[ \\-]?($_mon)[a-z]*\$',
    caseSensitive: false,
  ).firstMatch(s);
  final day = md != null
      ? '${md[2]} ${md[1]} '
      : dm != null
      ? '${dm[1]} ${dm[2]} '
      : '$s/';
  final d = parseDate('$day${close.year}');
  if (d != null && d.daysSince(close) <= 10) return d;
  return parseDate('$day${close.year - 1}');
}

/// "7,287.70   152.30   02/12/2026   PURCHASE": a table that starts with the
/// balance and ends with the words is turned round.
String _dateFirst(String text) {
  final row = RegExp(
    '^\\s*((?:[\\d,]+\\.\\d{2}(?:\\s*(?:cr|dr))?\\s+){1,3})($_full)\\s+(\\S.*)\$',
    caseSensitive: false,
  );
  final lines = text.split('\n');
  if (lines.where(row.hasMatch).length < 3) return text;
  return [
    for (final l in lines)
      l.replaceFirstMapped(row, (m) {
        final sums = m[1]!.trim().split(RegExp(r'\s{2,}|\s+(?=\d)'));
        return '${m[2]}  ${m[3]}  ${sums.reversed.join('  ')}';
      }),
  ].join('\n');
}

List<_Item> _items(String text) {
  // "DR" or "CR" on the line under its amount.
  text = text.replaceAllMapped(
    RegExp(
      r'(\d\.\d{2})[ \t]*\n[ \t]*(cr|dr)\.?[ \t]*(?=\n|$)',
      caseSensitive: false,
    ),
    (m) => '${m[1]} ${m[2]}',
  );
  // The rupee sign of a font the reader has not got: "r7,081.25".
  text = text.replaceAll(RegExp(r'(?<![A-Za-z])r(?=[\d,]+\.\d{2}\b)'), '');
  text = _dateFirst(text);
  final close = _closes(text);
  final out = <_Item>[];
  for (final raw in text.split('\n')) {
    // The shop's money stays in the words, without its figures.
    var line = raw.replaceAllMapped(
      _otherMoney,
      (m) => m[0]!.replaceAll(RegExp(r'[\d.]'), '#'),
    );
    // A dash between two figures is an empty cell, not a sign.
    line = line.replaceAllMapped(
      RegExp(r'(?<=\d\.\d{2}\s+)[\-–](?=\s+\d)'),
      (_) => '|',
    );
    var t = line.trimLeft();
    if (t.isEmpty) continue;
    if (t.startsWith('|')) t = t.substring(1).trimLeft();
    final s = _serial.firstMatch(t);
    if (s != null &&
        !_dateHere.hasMatch(t) &&
        _dateHere.hasMatch(t.substring(s.end))) {
      t = t.substring(s.end);
    }
    final m = _dateHere.firstMatch(t);
    final d = m == null ? null : _dated(m.namedGroup('d')!, close);
    if (d != null) {
      t = t.substring(m!.end).replaceFirst(RegExp(r'^[\s|,]+'), '');
      t = t.replaceFirst(_clock, '').trimLeft();
      final m2 = _dateHere.firstMatch(t);
      final d2 = m2 == null ? null : _dated(m2.namedGroup('d')!, close);
      if (d2 != null && d2.daysSince(d).abs() < 12) {
        t = t.substring(m2!.end).replaceFirst(RegExp(r'^[\s|,]+'), '');
      }
      // "01 Oct 2026 to 15 Oct 2026" is a period.
      if (RegExp(
        '^(?:to|till|through|-|–)\\s*$_full',
        caseSensitive: false,
      ).hasMatch(t)) {
        continue;
      }
      out.add(_Item.date(d, alone: t.trim().isEmpty));
    }
    final shift = line.length - t.length;
    var from = 0;
    for (final f in _sum.allMatches(t)) {
      final v = parseMinorUnits(f.namedGroup('n')!);
      if (v == null) continue;
      final w = (f.namedGroup('w') ?? '').trim().toLowerCase();
      final words = t.substring(from, f.start).trim();
      if (words.isNotEmpty) out.add(_Item.words(words));
      final sign = f.namedGroup('s') ?? f.namedGroup('s2');
      var mark = (f.namedGroup('m') ?? f.namedGroup('p') ?? '').toLowerCase();
      if (mark.isNotEmpty) mark = mark[0];
      if (mark.isEmpty && w.isNotEmpty) {
        mark = w == 'credit' || w == 'deposit' ? 'c' : 'd';
      }
      if (mark.isEmpty) {
        mark = sign == '+'
            ? '+'
            : sign != null ||
                  f.namedGroup('o') != null ||
                  f.namedGroup('t') != null
            ? '-'
            : '';
      }
      final n = f.namedGroup('n')!;
      out.add(
        _Item.sum(
          _Sum(
            v,
            mark,
            shift + f.start + f[0]!.indexOf(n) + n.length,
            '|'.allMatches(t.substring(0, f.start)).length,
          ),
        ),
      );
      from = f.end;
    }
    final words = t.substring(from).trim();
    if (words.isNotEmpty) out.add(_Item.words(words));
  }
  return out;
}

class _Page {
  final rows = <_Row>[];

  /// Sums that are in no row, and the words before each.
  final outside = <(int, String)>[];
}

/// [underDays]: a date stands over all of that day's rows, and each sum ends a
/// row. Otherwise every row has its own date.
_Page _split(List<_Item> items, {required bool underDays, bool loose = false}) {
  final page = _Page();
  _Row? row;
  CalDate? day;
  var label = '';
  // The sums of a row come together; what follows words is not the row's.
  var closed = false;
  for (final it in items) {
    if (it.date != null) {
      // The day it was booked, on the line under the day it was made.
      if (!underDays &&
          row != null &&
          row.sums.isEmpty &&
          row.words.isEmpty &&
          it.date!.daysSince(row.date).abs() < 12) {
        continue;
      }
      day = it.date;
      row = underDays ? null : _Row(it.date!);
      closed = false;
      label = '';
      continue;
    }
    if (it.sum == null) {
      final w = it.words;
      if (row != null && row.sums.isNotEmpty) {
        // Bars and "Balance" between two sums name nothing.
        if (_between.hasMatch(w)) continue;
        closed = !loose || row.sums.length > 7;
        if (underDays) {
          row = _Row(day!)..words = w;
          closed = false;
          label = w;
          continue;
        }
        if (label.isEmpty && row.words.length < 120) {
          row.words = '${row.words} $w';
        }
        label = w;
        continue;
      }
      if (underDays && row == null && day != null) row = _Row(day);
      if (row != null && row.words.length < 160) {
        row.words = '${row.words} $w'.trim();
      }
      label = label.length > 80 || row != null ? w : '$label $w';
      continue;
    }
    final mine = row != null && !closed;
    if (mine &&
        (_notARow.hasMatch(row.words) ||
            (row.sums.isEmpty && _beforeLabel.hasMatch(label)))) {
      page.outside.add((it.sum!.value, '${row.words} $label'));
      row = null;
      label = '';
      continue;
    }
    if (mine) {
      if (row.sums.isEmpty) page.rows.add(row);
      row.sums.add(it.sum!);
      label = '';
    } else {
      page.outside.add((it.sum!.value, label));
      if (page.rows.isEmpty) label = '';
    }
  }
  // "| 3,12,000.00 Cr. | BALANCE B/F": named after its sum.
  for (final r in page.rows.where((r) => _notARow.hasMatch(r.words))) {
    page.outside.addAll([for (final s in r.sums) (s.value, r.words)]);
  }
  page.rows.removeWhere(
    (r) => r.sums.every((s) => s.value == 0) || _notARow.hasMatch(r.words),
  );
  return page;
}

/// The rows of [text] in the order printed, or null unless they are proven.
/// [card]: a balance is what is owed, so it grows with what is spent.
List<ProvenRow>? provenRows(String text, {required bool card}) {
  final items = _items(text);
  // Loose: sums in what a row was for ("CHARGES 30.00 VAT 1.50") too.
  final pages = [
    for (final (underDays, loose) in [
      (false, false),
      (true, false),
      (false, true),
    ])
      if (!underDays || items.any((i) => i.alone))
        (_split(items, underDays: underDays, loose: loose), loose),
  ];
  // A summary under the last row can be taken for rows, so up to three can
  // go, but only once no way of reading them all adds up.
  for (var less = 0; less <= 3; less++) {
    for (final (page, loose) in pages) {
      final n = page.rows.length - less;
      if (n < 3) continue;
      final rows = page.rows.sublist(0, n);
      final outside = [
        ...page.outside,
        for (final r in page.rows.skip(n))
          for (final s in r.sums) (s.value, r.words),
      ];
      // Loose rows hold sums of any kind: only a running balance settles them.
      final read = loose
          ? _byLooseBalance(rows, outside, card: card)
          : _byBalance(rows, outside, card: card) ??
                _byCells(rows, outside, card: card) ??
                // With rows left out, the two totals alone can fit by chance.
                _byTotals(rows, outside, card: card, balancesOnly: less > 0);
      if (read != null) return read;
    }
  }
  // "01/11/2026 19,784.67 989.23" over the rows: the day a bill is due.
  for (final (page, loose) in pages) {
    if (loose ||
        page.rows.length < 4 ||
        page.rows.first.words.trim().isNotEmpty) {
      continue;
    }
    final read = _byTotals(page.rows.sublist(1), [
      ...page.outside,
      for (final s in page.rows.first.sums) (s.value, page.rows.first.words),
    ], card: card);
    if (read != null) return read;
  }
  return null;
}

ProvenRow _made(_Row r, int amount, bool credit, int? balance) => ProvenRow(
  r.date,
  _tidy(r.words),
  amount,
  credit ? Direction.credit : Direction.debit,
  balance,
);

/// The last sum of every row is what is left (or owed) after it.
List<ProvenRow>? _byBalance(
  List<_Row> rows,
  List<(int, String)> outside, {
  required bool card,
}) {
  if (!rows.every((r) => r.sums.length > 1)) return null;
  int left(_Row r) {
    final s = r.sums.last;
    final under = s.mark == '-' || (card ? s.mark == 'c' : s.mark == 'd');
    return under ? -s.value : s.value;
  }

  for (final order in [rows, rows.reversed.toList()]) {
    final out = <ProvenRow>[];
    var ok = true;
    for (var i = 1; i < order.length && ok; i++) {
      final step = left(order[i]) - left(order[i - 1]);
      final r = order[i];
      ok =
          step != 0 &&
          r.sums.take(r.sums.length - 1).any((s) => s.value == step.abs());
      if (ok) out.add(_made(r, step.abs(), (step > 0) != card, left(r)));
    }
    if (!ok) continue;
    // The first row, from the balance before it.
    final first = order.first;
    final ways = {
      for (final (v, label) in outside)
        for (final s in first.sums.take(first.sums.length - 1))
          if (s.value > 0 &&
              (left(first) - v).abs() == s.value &&
              !(_afterLabel.hasMatch(label) && !_beforeLabel.hasMatch(label)))
            left(first) - v,
    };
    var step = ways.length == 1 ? ways.single : null;
    if (step == null) {
      final own = first.sums
          .take(first.sums.length - 1)
          .where((s) => s.value > 0)
          .toList();
      if (own.length != 1) continue;
      final said = _said(first, own.single);
      if (said == null) continue;
      step = (said == Direction.credit) != card
          ? own.single.value
          : -own.single.value;
    }
    out.insert(0, _made(first, step.abs(), (step > 0) != card, left(first)));
    return identical(order, rows) ? out : out.reversed.toList();
  }
  return null;
}

Direction? _said(_Row r, _Sum s) {
  if (s.mark == 'c' || s.mark == '+') return Direction.credit;
  if (s.mark == 'd' || s.mark == '-') return Direction.debit;
  bool has(String re) =>
      RegExp('\\b(?:$re)\\b', caseSensitive: false).hasMatch(r.words);
  final into = has(
    'salary|received|inward|deposit|refund|interest|profit|credit|cr',
  );
  final out = has(
    'pos|atm|atw|withdrawal|purchase|outward|charges?|fees?|debit|dr|bill',
  );
  return into == out
      ? null
      : into
      ? Direction.credit
      : Direction.debit;
}

/// Rows with other sums among their words: in each, the first that is what the
/// balance before comes to with an earlier sum of that row.
List<ProvenRow>? _byLooseBalance(
  List<_Row> rows,
  List<(int, String)> outside, {
  required bool card,
}) {
  final starts = {
    for (final (v, l) in outside)
      if (_beforeLabel.hasMatch(l)) v,
  };
  for (final start in starts) {
    var at = start;
    final out = <ProvenRow>[];
    for (final r in rows) {
      ProvenRow? hit;
      for (var j = 1; j < r.sums.length && hit == null; j++) {
        final step = r.sums[j].value - at;
        if (step != 0 && r.sums.take(j).any((s) => s.value == step.abs())) {
          hit = _made(r, step.abs(), (step > 0) != card, r.sums[j].value);
        }
      }
      if (hit == null) break;
      out.add(hit);
      at = hit.balanceMinor!;
    }
    if (out.length == rows.length) return out;
  }
  return null;
}

/// Money in and money out in cells of their own, between bars.
List<ProvenRow>? _byCells(
  List<_Row> rows,
  List<(int, String)> outside, {
  required bool card,
}) {
  final one = [for (final r in rows) r.sums.where((s) => s.value > 0).toList()];
  if (one.any((s) => s.length != 1)) return null;
  final cells = {for (final s in one) s.single.cell};
  if (cells.length != 2) return null;
  final before = {
    for (final (v, l) in outside)
      if (_beforeLabel.hasMatch(l)) v,
  };
  final after = {
    for (final (v, l) in outside)
      if (_afterLabel.hasMatch(l)) v,
  };
  for (final inCell in cells) {
    final read = [
      for (var i = 0; i < rows.length; i++)
        _made(rows[i], one[i].single.value, one[i].single.cell == inCell, null),
    ];
    var net = 0;
    for (final r in read) {
      net += r.direction == Direction.credit ? r.amountMinor : -r.amountMinor;
    }
    if (net != 0 &&
        before.any((b) => after.contains(card ? b - net : b + net))) {
      return read;
    }
  }
  return null;
}

/// One sum in every row is the amount, by its sign or mark.
List<ProvenRow>? _byTotals(
  List<_Row> rows,
  List<(int, String)> outside, {
  required bool card,
  bool balancesOnly = false,
}) {
  final all = {for (final (v, _) in outside) v};
  final before = {
    for (final (v, l) in outside)
      if (_beforeLabel.hasMatch(l)) v,
  };
  final after = {
    for (final (v, l) in outside)
      if (_afterLabel.hasMatch(l)) v,
  };
  // The balances before and after say which way is which; the two totals alone
  // fit either way round, so they come second.
  for (final byBalances in [true, if (!balancesOnly) false])
    for (var i = 0; i < 3; i++) {
      for (final fromEnd in [true, false]) {
        _Sum? at(_Row r) => i < r.sums.length
            ? r.sums[fromEnd ? r.sums.length - 1 - i : i]
            : null;
        if (!rows.every((r) => at(r) != null)) continue;
        final marks = {for (final r in rows) at(r)!.mark};
        if (marks.length < 2 && marks.contains('')) continue;
        for (final minusIsBack in card ? [true, false] : [false]) {
          final read = <ProvenRow>[];
          for (final r in rows) {
            final s = at(r)!;
            if (s.value == 0) continue;
            final credit = switch (s.mark) {
              'c' => true,
              'd' => false,
              '+' => !minusIsBack,
              '-' => minusIsBack,
              // No mark: the other one of the two that are used.
              _ =>
                marks.contains('c') || marks.contains('+') && !minusIsBack
                    ? false
                    : marks.contains('d')
                    ? true
                    : marks.contains('-')
                    ? !minusIsBack
                    : false,
            };
            read.add(_made(r, s.value, credit, null));
          }
          var out = 0, back = 0;
          for (final r in read) {
            r.direction == Direction.debit
                ? out += r.amountMinor
                : back += r.amountMinor;
          }
          if (out == back || read.length < 3) continue;
          final net = card ? out - back : back - out;
          if (byBalances
              ? before.any((b) => after.contains(b + net))
              : out > 0 &&
                    back > 0 &&
                    all.contains(out) &&
                    all.contains(back)) {
            return read;
          }
        }
      }
    }
  return null;
}

String _tidy(String s) => s
    .replaceAll(RegExp(r'[|]|\b(?:AED|INR)\b'), ' ')
    .replaceAll(RegExp(r'(?<=\s|^)[\-–,]+(?=\s|$)'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
