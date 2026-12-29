/// Puts a statement printed one cell to a line back into rows (#699).
///
/// Some PDF readers give a table as "02 Aug 2026 / Etisalat bill / 315.00 /
/// 0.00 / 6,235.00", each on its own line. Every other reader here expects a
/// row on a line, so the cells are joined first.
///
/// Pure Dart, no Flutter and no I/O.
library;

const _mon = 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec';
final _dateOnly = RegExp(
  '^(?:\\d{4}-\\d{2}-\\d{2}|\\d{1,2}[/.\\-]\\d{1,2}[/.\\-]\\d{2,4}'
  '|\\d{1,2}[ \\-](?:$_mon)[a-z]*[ \\-,]+(?:\\d{4}|\\d{2}))\$',
  caseSensitive: false,
);
final _figureOnly = RegExp(
  r'^(?:[+\-−(]?\s?(?:(?:AED|INR|Rs\.?|₹)\s?)?[+\-−]?\d[\d,]*\.\d{2}\)?(?:\s?(?:cr|dr))?|--?)$',
  caseSensitive: false,
);
final _amount = RegExp(r'\d\.\d{2}');

/// [text] with such cells joined, or as it was when it has rows already.
String joinCellLines(String text) {
  final lines = [for (final l in text.split('\n')) l.trim()];
  final dates = lines.where(_dateOnly.hasMatch).length;
  final figures = lines
      .where((l) => _figureOnly.hasMatch(l) && _amount.hasMatch(l))
      .length;
  if (dates < 4 || figures < 4) return text;
  // What it was for can stand above the date instead of under it.
  var above = 0;
  for (var i = 0; i + 1 < lines.length; i++) {
    if (_dateOnly.hasMatch(lines[i]) && _figureOnly.hasMatch(lines[i + 1])) {
      above++;
    }
  }
  final nameFirst = above * 2 > dates;
  final out = <String>[];
  List<String>? row;
  var paid = false;
  void close() {
    if (row != null) out.add(row!.join(' '));
    row = null;
    paid = false;
  }

  for (final l in lines) {
    if (l.isEmpty) continue;
    final date = _dateOnly.hasMatch(l), figure = _figureOnly.hasMatch(l);
    if (date) {
      if (row != null && !paid && row!.every(_dateOnly.hasMatch)) {
        row!.add(l);
        continue;
      }
      close();
      row = [l];
      if (nameFirst && out.isNotEmpty && !_amount.hasMatch(out.last)) {
        row!.add(out.removeLast());
      }
      continue;
    }
    if (row != null) {
      if (figure) {
        row!.add(l);
        paid = paid || _amount.hasMatch(l);
        continue;
      }
      if (!paid && row!.length < 9) {
        row!.add(l);
        continue;
      }
      close();
    }
    // "Opening balance" with its figure under it.
    if (figure && out.isNotEmpty && RegExp('[A-Za-z]').hasMatch(out.last)) {
      out.last = '${out.last} $l';
    } else {
      out.add(l);
    }
  }
  close();
  return out.join('\n');
}

final _slashed = RegExp(r'(?<![\d/])(\d{2})/(\d{2})/(\d{4})(?![\d/])');

/// "06/16/2026" as "16/06/2026", when a page can only mean the month first.
String dayFirstDates(String text) {
  final all = _slashed.allMatches(text).toList();
  if (!all.any((m) => int.parse(m[2]!) > 12) ||
      all.any((m) => int.parse(m[1]!) > 12)) {
    return text;
  }
  return text.replaceAllMapped(_slashed, (m) => '${m[2]}/${m[1]}/${m[3]}');
}
