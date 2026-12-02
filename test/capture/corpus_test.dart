import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';

/// Capture regression harness: every message in the labelled corpus
/// (tool/gen_capture_corpus.py) must come out exactly as labelled.
/// Reports recall (real spends/credits logged) and precision (nothing junk
/// logged) per bank, and fails on any single miss.
void main() {
  final cases = [
    for (final e
        in jsonDecode(
              File('test/fixtures/capture/corpus.json').readAsStringSync(),
            )
            as List)
      Map<String, Object?>.from(e as Map),
  ];
  final at = DateTime.utc(2026, 12, 2, 6, 0);

  ParsedTransaction? run(Map<String, Object?> c) {
    final text = c['text']! as String;
    if (isOtpMessage(text)) return null;
    return defaultParserRegistry.parse(
      text,
      sender: c['sender'] as String?,
      receivedAt: at,
    );
  }

  test('corpus is substantial', () => expect(cases.length, greaterThan(60)));

  test('every message is captured or rejected exactly as labelled', () {
    final fails = <String>[];
    final tp = <String, int>{}, fn = <String, int>{}, fp = <String, int>{};
    final tn = <String, int>{};
    void bump(Map<String, int> m, String k) => m[k] = (m[k] ?? 0) + 1;
    for (final c in cases) {
      final bank = c['bank']! as String;
      final exp = c['expect']! as Map;
      final p = run(c);
      final text = c['text']! as String;
      final short = text.length > 70 ? '${text.substring(0, 70)}…' : text;
      if (exp['outcome'] == 'ignore') {
        if (p != null) {
          bump(fp, bank);
          fails.add('JUNK LOGGED [$bank/${exp['why']}] $short -> ${p.amountMinor}');
        } else {
          bump(tn, bank);
        }
        continue;
      }
      final problems = <String>[];
      if (p == null) {
        problems.add('MISSED');
      } else {
        if (p.amountMinor != exp['amt']) problems.add('amount ${p.amountMinor}');
        if (p.currency != exp['cur']) problems.add('cur ${p.currency}');
        if (p.direction.name != exp['dir']) problems.add('dir ${p.direction.name}');
        if (exp['l4'] != null && p.last4 != exp['l4']) {
          problems.add('last4 ${p.last4}');
        }
        final m = exp['merchant'] as String?;
        if (m != null &&
            !(p.merchantRaw ?? '').toLowerCase().contains(m.toLowerCase())) {
          problems.add('merchant "${p.merchantRaw}"');
        }
      }
      if (problems.isEmpty) {
        bump(tp, bank);
      } else {
        bump(fn, bank);
        fails.add('${problems.join(", ")} [$bank/${c['tag']}] $short');
      }
    }
    final banks = {...tp.keys, ...fn.keys, ...fp.keys, ...tn.keys}.toList()
      ..sort();
    final b = StringBuffer('\nbank      logged ok  missed  junk-logged  junk-ignored\n');
    for (final k in banks) {
      b.writeln(
        '${k.padRight(9)} ${'${tp[k] ?? 0}'.padLeft(9)} ${'${fn[k] ?? 0}'.padLeft(7)} ${'${fp[k] ?? 0}'.padLeft(12)} ${'${tn[k] ?? 0}'.padLeft(13)}',
      );
    }
    final sum = (Map<String, int> m) => m.values.fold(0, (a, x) => a + x);
    b.writeln(
      'TOTAL ${cases.length} cases: recall ${sum(tp)}/${sum(tp) + sum(fn)}, '
      'junk rejected ${sum(tn)}/${sum(tn) + sum(fp)}',
    );
    // ignore: avoid_print
    print(b);
    expect(fails, isEmpty, reason: fails.join('\n'));
  });
}
