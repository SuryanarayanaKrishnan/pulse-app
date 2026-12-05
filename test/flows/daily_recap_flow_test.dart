import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/daily_recap.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// Home's "Yesterday you spent..." line, from bank texts arriving on the
/// real pipeline. Yesterday is the Dubai day, whatever the phone's zone.
void main() {
  for (final (label, now) in [
    ('morning', dubai(2026, 12, 2, 9)),
    ('just after Dubai midnight', dubai(2026, 12, 2, 0, 5)),
    ('late at night', dubai(2026, 12, 2, 23, 55)),
  ]) {
    test('recap counts only yesterday in Dubai ($label)', () async {
      final f = await Flow.open(
        now: now,
        payday: 25,
        seed: (f) async {
          await f.repo.addCard(
            catalogId: 'enbd-skywards-infinite',
            last4: '1234',
            limit: 20000,
          );
        },
      );
      final pipe = f.c.read(ingestPipelineProvider)!;
      Future<void> sms(String body, DateTime at) => pipe.ingest(
        IngestInput(
          channel: TxnSource.sms,
          sender: 'ENBD',
          rawText: body,
          receivedAt: at,
        ),
      );
      // 30 Nov: not yesterday.
      await sms(
        'Purchase of AED 70.00 with Credit Card ending 1234 at LULU, DUBAI.',
        dubai(2026, 11, 30, 23, 50),
      );
      // 1 Dec: yesterday, including one five minutes before midnight.
      await sms(
        'Purchase of AED 120.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
        dubai(2026, 12, 1, 10),
      );
      await sms(
        'Purchase of AED 30.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
        dubai(2026, 12, 1, 23, 55),
      );
      await sms(
        'Purchase of AED 25.00 with Credit Card ending 1234 at STARBUCKS, DUBAI.',
        dubai(2026, 12, 1, 8),
      );
      // 2 Dec just after midnight: today.
      if (now.isAfter(dubai(2026, 12, 2, 0, 10))) {
        await sms(
          'Purchase of AED 500.00 with Credit Card ending 1234 at NOON, DUBAI.',
          dubai(2026, 12, 2, 0, 10),
        );
      }
      f.refresh();
      final txs = await f.c.read(transactionsProvider.future);
      final r = dailyRecap(txs, today: toDubaiDate(f.now));
      expect(r.count, 3);
      expect(r.spent, 175);
      expect(r.topMerchant?.toUpperCase(), contains('CARREFOUR'));
      expect(r.line, startsWith('Yesterday you spent AED 175 on 3 payments'));
    });
  }
}
