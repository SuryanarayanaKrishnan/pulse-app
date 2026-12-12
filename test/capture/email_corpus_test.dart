import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/sms_parser.dart';

/// Bank alert EMAILS through the same path the Gmail fill uses: HTML to
/// text, subject plus the top of the body ([BankEmail.alertText]), then the
/// capture parser with the sender's address. Every case must come out as
/// labelled (tool/gen_email_corpus.py). Prints a table per issuer.
void main() {
  final cases = [
    for (final e in jsonDecode(
      File('test/fixtures/capture/email_corpus.json').readAsStringSync(),
    ) as List)
      Map<String, Object?>.from(e as Map),
  ];
  final at = DateTime.utc(2026, 12, 6, 8);

  String textOf(Map<String, Object?> c) => BankEmail(
    id: 'x',
    from: c['from']! as String,
    subject: c['subject']! as String,
    receivedAt: at,
    body: htmlToText(c['html']! as String),
  ).alertText;

  ParsedTransaction? run(Map<String, Object?> c) {
    final text = textOf(c);
    if (isOtpMessage(text)) return null;
    return defaultParserRegistry.parse(
      text,
      sender: c['from'] as String?,
      receivedAt: at,
    );
  }

  test('email corpus covers every alert layout', () {
    expect(cases.length, greaterThanOrEqualTo(20));
  });

  test('every bank email is captured or rejected exactly as labelled', () {
    final fails = <String>[];
    final ok = <String, int>{}, miss = <String, int>{};
    final junkOk = <String, int>{}, junkBad = <String, int>{};
    void bump(Map<String, int> m, String k) => m[k] = (m[k] ?? 0) + 1;
    for (final c in cases) {
      final who = c['issuer']! as String;
      final exp = c['expect']! as Map;
      final p = run(c);
      final tag = c['tag'];
      if (exp['outcome'] == 'ignore') {
        if (p == null) {
          bump(junkOk, who);
        } else {
          bump(junkBad, who);
          fails.add(
            'JUNK LOGGED [$who/$tag] ${p.amountMinor} ${p.currency} '
            '"${p.merchantRaw}"',
          );
        }
        continue;
      }
      final problems = <String>[];
      if (p == null) {
        problems.add('MISSED');
      } else {
        if (p.amountMinor != exp['amt'])
          problems.add('amount ${p.amountMinor}');
        if (p.currency != exp['cur']) problems.add('cur ${p.currency}');
        if (p.direction.name != exp['dir'])
          problems.add('dir ${p.direction.name}');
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
        bump(ok, who);
      } else {
        bump(miss, who);
        fails.add('${problems.join(", ")} [$who/$tag] ${textOf(c)}');
      }
    }
    final who = {
      ...ok.keys,
      ...miss.keys,
      ...junkOk.keys,
      ...junkBad.keys,
    }.toList()..sort();
    final b = StringBuffer(
      '\nissuer    logged ok  missed  junk-logged  junk-ignored\n',
    );
    for (final k in who) {
      b.writeln(
        '${k.padRight(9)} ${'${ok[k] ?? 0}'.padLeft(9)} '
        '${'${miss[k] ?? 0}'.padLeft(7)} ${'${junkBad[k] ?? 0}'.padLeft(12)} '
        '${'${junkOk[k] ?? 0}'.padLeft(13)}',
      );
    }
    int sum(Map<String, int> m) => m.values.fold(0, (a, x) => a + x);
    b.writeln(
      'EMAIL ${cases.length} cases: recall ${sum(ok)}/${sum(ok) + sum(miss)}, '
      'junk rejected ${sum(junkOk)}/${sum(junkOk) + sum(junkBad)}',
    );
    // ignore: avoid_print
    print(b);
    expect(fails, isEmpty, reason: fails.join('\n'));
  });
}
