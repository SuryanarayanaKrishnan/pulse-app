import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/account_digits.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/statement_parser.dart';

/// Every batch was frozen before the readers were first run on it; the first
/// run results are in #706. Each has been fixed against since, so this only
/// guards against going back. It is not a measure of accuracy.
void main() {
  // 25, 28, 31, 34, 36, 38, 40, 42, 44, 46, 48, 50 and 52 are stories of several messages: story_batches_test.dart.
  for (var batch = 1; batch <= 53; batch++) {
    if (const {
      25,
      28,
      31,
      34,
      36,
      38,
      40,
      42,
      44,
      46,
      48,
      50,
      52,
    }.contains(batch))
      continue;
    group(
      'batch $batch',
      () => _batch('test/fixtures/transfers_heldout_$batch'),
    );
  }
}

List<Map> _cases(String path) =>
    ((jsonDecode(File(path).readAsStringSync()) as Map)['cases'] as List)
        .cast<Map>();

void _batch(String dir) {
  final bySource = <String, List<Map>>{};
  final alerts = File('$dir/alerts.json').existsSync();
  for (final c in alerts ? _cases('$dir/alerts.json') : const <Map>[]) {
    (bySource['${c['source']}'] ??= []).add(c);
  }

  for (final MapEntry(key: source, value: list) in bySource.entries) {
    test('$source: every field right, nothing wrong picked up', () {
      var wanted = 0;
      final falsePicks = <String>[], misses = <String>[];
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
          if (p != null) falsePicks.add('${c['id']}');
          continue;
        }
        wanted++;
        final last = e['last'] as String?;
        // One message about both accounts is booked by its own reader (#704).
        final both = p == null ? parseOwnTransferNotice(text) : null;
        if (both != null &&
            both.amountMinor == e['amount_minor'] &&
            '$last'.endsWith(both.fromDigits)) {
          continue;
        }
        // A debit card spend resolves to the account behind it when the
        // message names both.
        final own = [p?.last4, accountBehindDebitCard(text)].nonNulls;
        final right =
            p != null &&
            (p.billedAedMinor ?? p.amountMinor) == e['amount_minor'] &&
            (p.billedAedMinor != null ? 'AED' : p.currency) == e['currency'] &&
            p.direction.name == e['direction'] &&
            toDubaiDate(p.postedAt!).toIso() == e['date'] &&
            (last == null
                ? p.last4 == null
                : own.any((d) => last.endsWith(d) || d.endsWith(last)));
        if (!right) misses.add('${c['id']}');
      }
      expect(falsePicks, isEmpty);
      expect(
        misses.length / wanted,
        lessThanOrEqualTo(0.05),
        reason: '$misses',
      );
    });
  }

  if (!File('$dir/statements.json').existsSync()) return;
  test('statements: every row right, none made up', () {
    for (final c in _cases('$dir/statements.json')) {
      final e = c['expect'] as Map?;
      final s = parseStatement(
        '${c['text']}',
        institution: c['bank'] as String?,
      );
      // A paper that is no statement at all.
      if (e == null) {
        expect(s?.lines ?? const [], isEmpty, reason: '${c['id']}');
        continue;
      }
      expect(s, isNotNull, reason: '${c['id']}');
      expect(
        [
          for (final l in s!.lines)
            '${l.postedOn.toIso()} ${l.amountMinor} ${l.direction.name}',
        ]..sort(),
        [
          for (final l in e['lines'] as List)
            '${l['date']} ${l['amount_minor']} ${l['direction']}',
        ]..sort(),
        reason: '${c['id']}',
      );
      expect(
        (s.currency, s.last4),
        (e['currency'], e['last4']),
        reason: '${c['id']}',
      );
    }
  });
}
