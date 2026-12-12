import 'dart:io';

/// Counts right and wrong answers per group (issuer, source) and prints them
/// as a table. Every number in the report is counted from a test run; nothing
/// is estimated.
class Tally {
  Tally(this.title);
  final String title;
  final _ok = <String, int>{};
  final _all = <String, int>{};
  final fails = <String>[];

  void add(String group, {required int ok, required int all}) {
    _ok[group] = (_ok[group] ?? 0) + ok;
    _all[group] = (_all[group] ?? 0) + all;
  }

  void one(String group, bool right, [String? why]) {
    add(group, ok: right ? 1 : 0, all: 1);
    if (!right && why != null) fails.add('[$group] $why');
  }

  Iterable<String> get groups => _all.keys;
  int okOf(String g) => _ok[g] ?? 0;
  int allOf(String g) => _all[g] ?? 0;
  int get ok => _ok.values.fold(0, (a, b) => a + b);
  int get all => _all.values.fold(0, (a, b) => a + b);

  double rate(String g) => allOf(g) == 0 ? 1 : okOf(g) / allOf(g);
  double get overall => all == 0 ? 1 : ok / all;

  static String pct(int ok, int all) =>
      all == 0 ? '-' : '${(100 * ok / all).toStringAsFixed(1)}%';

  /// Markdown table, worst group first.
  String table({String groupHeader = 'Group'}) {
    final keys = groups.toList()..sort((a, b) => rate(a).compareTo(rate(b)));
    final b = StringBuffer()
      ..writeln('### $title')
      ..writeln()
      ..writeln('| $groupHeader | Right | Total | Accuracy |')
      ..writeln('|---|---:|---:|---:|');
    for (final k in keys) {
      b.writeln(
        '| $k | ${okOf(k)} | ${allOf(k)} | ${pct(okOf(k), allOf(k))} |',
      );
    }
    b.writeln('| **All** | $ok | $all | **${pct(ok, all)}** |');
    return b.toString();
  }
}

/// Writes build/accuracy/`name`.md and prints it, so a CI log
/// and a local run both show the measured numbers.
void writeReport(String name, String markdown) {
  final dir = Directory('build/accuracy')..createSync(recursive: true);
  File('${dir.path}/$name.md').writeAsStringSync(markdown);
  // ignore: avoid_print
  print(markdown);
}
