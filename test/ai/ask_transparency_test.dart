import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/answer_card.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/assistant_quick.dart';

void main() {
  final now = DateTime(2026, 12, 13, 12);

  group('structured due card (synthetic)', () {
    final card = dueSoonCard(
      [
        (what: 'Streamly', amount: 59, on: DateTime(2026, 12, 17)),
        (what: 'Example Bank ••1234', amount: 340, on: DateTime(2026, 12, 17)),
        (what: 'Musicly', amount: 25, on: DateTime(2026, 12, 25)),
        (what: 'Old', amount: 10, on: DateTime(2026, 12, 1)),
      ],
      now,
      days: 14,
    )!;

    test('rows sorted, past excluded, total summed from rows', () {
      expect(card.rows.map((r) => r.name), [
        'Streamly',
        'Example Bank ••1234',
        'Musicly',
      ]);
      expect(card.totalMinor, 42400);
      expect(card.rows[1].kind, AnswerRowKind.bank);
    });

    test('due-this-week filter narrows rows and total', () {
      final week = card.filters[1];
      expect(card.rowsFor(week).length, 2);
      expect(card.totalMinorFor(week), 39900);
    });

    test('empty window is no card, not an empty table', () {
      expect(dueSoonCard(const [], now, days: 14), isNull);
    });
  });

  group('ask history', () {
    test('title, subtitle, search, grouping', () {
      final r = AskChatRecord(
        id: '1',
        at: now,
        lines: const [
          (true, 'What is due this week?'),
          (false, 'AED 399 is due.\nDetails follow'),
        ],
      );
      expect(r.title, 'What is due this week?');
      expect(r.subtitle, 'AED 399 is due.');
      expect(r.matches('due'), isTrue);
      expect(r.matches('rent'), isFalse);
      expect(askHistoryGroup(now, now), 'Today');
      expect(
        askHistoryGroup(now.subtract(const Duration(days: 1)), now),
        'Yesterday',
      );
      expect(
        askHistoryGroup(now.subtract(const Duration(days: 9)), now),
        'Earlier',
      );
    });

    test('retention prunes old chats, delete removes one', () async {
      final kv = MemoryKvStore();
      final h = AskHistory(kv, clock: () => now);
      await h.add(
        AskChatRecord(
          id: 'old',
          at: now.subtract(const Duration(days: 31)),
          lines: const [(true, 'old question')],
        ),
      );
      await h.add(
        AskChatRecord(id: 'new', at: now, lines: const [(true, 'new?')]),
      );
      expect((await h.all()).map((c) => c.id), ['new']);
      expect(await h.delete('new'), isEmpty);
      expect(await h.all(), isEmpty);
    });
  });
}
