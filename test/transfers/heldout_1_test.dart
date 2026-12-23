import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/sms_parser.dart';

/// Batch 1 was frozen before the readers were first run on it (first run:
/// Indian SMS 86.5%, Indian mail 73.7%, UAE SMS 67.6%, UAE mail 63.6%, #706).
/// It has been fixed against since, so this only guards against going back.
void main() {
  final cases =
      (jsonDecode(
            File('test/fixtures/transfers_heldout_1/alerts.json')
                .readAsStringSync(),
          ) as Map)['cases']
          as List;
  final bySource = <String, List<Map>>{};
  for (final c in cases.cast<Map>()) {
    (bySource['${c['source']}'] ??= []).add(c);
  }

  for (final MapEntry(key: source, value: list) in bySource.entries) {
    test('$source: every field right, nothing wrong picked up', () {
      var right = 0, wanted = 0;
      final wrong = <String>[];
      for (final c in list) {
        final at = DateTime.parse('${c['received_at']}');
        final text = source.startsWith('mail')
            ? BankEmail(
                id: 'x',
                from: '${c['sender']}',
                subject: '${c['subject'] ?? ''}',
                receivedAt: at,
                body: '${c['text']}',
              ).alertText
            : '${c['text']}';
        final p = defaultParserRegistry.parse(
          text,
          sender: '${c['sender']}',
          receivedAt: at,
        );
        final e = c['expect'] as Map?;
        if (e == null) {
          if (p != null) wrong.add('${c['id']}');
          continue;
        }
        wanted++;
        final last = e['last'] as String?;
        if (p != null &&
            p.amountMinor == e['amount_minor'] &&
            p.currency == e['currency'] &&
            p.direction.name == e['direction'] &&
            toDubaiDate(p.postedAt!).toIso() == e['date'] &&
            (last == null
                ? p.last4 == null
                : p.last4 != null &&
                      (last.endsWith(p.last4!) || p.last4!.endsWith(last)))) {
          right++;
        }
      }
      expect(wrong, isEmpty);
      expect(right / wanted, greaterThanOrEqualTo(0.95));
    });
  }
}
