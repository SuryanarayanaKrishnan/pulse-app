@Tags(['accuracy'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

import 'accuracy_report.dart';

/// Fixed deposit advice accuracy (#555) on the synthetic set from
/// `tool/gen_deposit_mail_corpus.py`. Every number is counted here.
///
/// Detection is right when an advice is found for an advice mail (with the
/// right kind) and nothing is found for a hard negative (rate promotions,
/// maturity reminders, loan offers, statements, interest certificates,
/// interest credits, card alerts). Each field is scored on the advice mails:
/// right when it equals the expected value, null included.
void main() {
  List<Map<String, Object?>> load(String name) => [
    for (final c
        in (jsonDecode(
              File('test/fixtures/deposit_mail/$name.json').readAsStringSync(),
            ) as Map<String, Object?>)['cases']!
            as List)
      Map<String, Object?>.from(c as Map),
  ];

  const fields = [
    'kind',
    'bank',
    'principalMinor',
    'currency',
    'rateBps',
    'startOn',
    'maturesOn',
    'tenureMonths',
    'tenureDays',
    'maturityAmountMinor',
    'last4',
  ];

  Object? field(DepositAdvice a, String f) => switch (f) {
    'kind' => a.kind.name,
    'bank' => a.bank,
    'principalMinor' => a.principalMinor,
    'currency' => a.currency,
    'rateBps' => a.rateBps,
    'startOn' => a.startOn?.toIso(),
    'maturesOn' => a.maturesOn?.toIso(),
    'tenureMonths' => a.tenureMonths,
    'tenureDays' => a.tenureDays,
    'maturityAmountMinor' => a.maturityAmountMinor,
    'last4' => a.last4,
    _ => throw ArgumentError(f),
  };

  ({Tally detect, Map<String, Tally> perField, int promoFp}) score(
    List<Map<String, Object?>> cases,
  ) {
    final detect = Tally('Detection per source');
    final perField = {for (final f in fields) f: Tally('Field $f per source')};
    var promoFp = 0;
    for (final c in cases) {
      final src = c['source']! as String;
      final a = detectDepositAdvice(
        from: c['from']! as String,
        subject: c['subject']! as String,
        body: c['body']! as String,
      );
      final e = c['expect'] as Map?;
      final id = c['id'];
      if (e == null) {
        detect.one(src, a == null, '$id ${c['tag']}: found ${a?.kind.name}');
        if (a != null) promoFp++;
        continue;
      }
      detect.one(
        src,
        a != null && a.kind.name == e['kind'],
        '$id ${c['tag']}: got ${a?.kind.name}',
      );
      for (final f in fields) {
        final got = a == null ? null : field(a, f);
        perField[f]!.one(
          src,
          a != null && got == e[f],
          '$id ${c['tag']}: $f got $got want ${e[f]}',
        );
      }
    }
    return (detect: detect, perField: perField, promoFp: promoFp);
  }

  void gate(String name) {
    final r = score(load(name));
    final b = StringBuffer()
      ..writeln('## Deposit advice mail, $name set')
      ..writeln()
      ..writeln(r.detect.table(groupHeader: 'Source'))
      ..writeln('| Field | Right | Total | Accuracy | Worst source |')
      ..writeln('|---|---:|---:|---:|---|');
    for (final f in fields) {
      final t = r.perField[f]!;
      final worst = t.groups.isEmpty
          ? '-'
          : (t.groups.toList()..sort((a, c) => t.rate(a).compareTo(t.rate(c))))
                .first;
      b.writeln(
        '| $f | ${t.ok} | ${t.all} | ${Tally.pct(t.ok, t.all)} | '
        '$worst ${Tally.pct(t.okOf(worst), t.allOf(worst))} |',
      );
    }
    b.writeln('\nNegatives taken for an advice: ${r.promoFp}');
    writeReport('deposit_mail_$name', b.toString());

    final misses = [
      ...r.detect.fails,
      for (final t in r.perField.values) ...t.fails,
    ];
    for (final g in r.detect.groups) {
      expect(
        r.detect.rate(g),
        greaterThanOrEqualTo(0.95),
        reason: 'detection $g\n${misses.take(30).join('\n')}',
      );
    }
    for (final t in r.perField.values) {
      for (final g in t.groups) {
        expect(
          t.rate(g),
          greaterThanOrEqualTo(0.95),
          reason: '${t.title} $g\n${t.fails.take(30).join('\n')}',
        );
      }
    }
    expect(r.promoFp, 0, reason: r.detect.fails.join('\n'));
  }

  test('training set', () => gate('train'));
  test('held-out set: 95% per source for detection and every field', () {
    gate('heldout');
  });
}
