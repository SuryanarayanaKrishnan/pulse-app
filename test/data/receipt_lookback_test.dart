import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/receipt_service.dart';

/// #428: receipt and subscription mail is read back 12 months, a month at a
/// time and a bounded number of messages per scan, then only what is new.
/// Synthetic mail only.

/// Remembers every window it was asked for; can play a mailbox that could
/// not be read.
class _Source extends InMemoryReceiptSource implements PartialReceiptSource {
  final calls = <(DateTime, DateTime?)>[];
  var complete = true;

  @override
  bool get lastFetchComplete => complete;

  @override
  Future<List<ReceiptMessage>> fetch({
    required DateTime since,
    DateTime? until,
  }) {
    calls.add((since, until));
    return super.fetch(since: since, until: until);
  }

  Iterable<(DateTime, DateTime?)> get older => calls.where((c) => c.$2 != null);
}

ReceiptMessage _receipt(String id, DateTime at, int aed) => ReceiptMessage(
  id: id,
  from: 'Example Shop <orders@exampleshop.example>',
  subject: 'Receipt for your order',
  body: 'Order #ES-$id\nTotal AED $aed.00\nPaid with card ending 1234',
  receivedAt: at,
);

void main() {
  late PulseDatabase db;
  late _Source source;
  late DateTime now;

  ReceiptService svc({int budget = ReceiptService.defaultLookbackBudget}) =>
      ReceiptService(
        db: db,
        source: source,
        analytics: NoopAnalytics(),
        now: () => now,
        lookbackBudget: budget,
      );

  Future<void> charge(String id, int aed, DateTime at) => db.customStatement(
    'INSERT INTO transactions (id, account_id, amount_minor, direction, posted_at, source, merchant_raw, reviewed) '
    "VALUES ('$id', 'a1', ${aed * 100}, 'debit', ${at.toUtc().millisecondsSinceEpoch ~/ 1000}, 'sms', 'EXAMPLE SHOP', 0)",
  );

  Future<String?> linkOf(String txId) async =>
      (await db
              .customSelect(
                "SELECT receipt_ref FROM transactions WHERE id = '$txId'",
              )
              .getSingle())
          .readNullable<String>('receipt_ref');

  DateTime ago(int days) => now.subtract(Duration(days: days));

  setUp(() async {
    db = PulseDatabase(NativeDatabase.memory());
    await db.customStatement(
      "INSERT INTO accounts (id, type, name, last4) VALUES ('a1', 'credit_card', 'Card', '1234')",
    );
    source = _Source();
    now = DateTime(2026, 12, 16, 12);
  });
  tearDown(() => db.close());

  test('first scan reads a year back in month slices; older is not read; a '
      'months-old receipt with no charge never waits in Review', () async {
    await charge('t300', 110, ago(300));
    await charge('t400', 77, ago(400));
    source.messages.addAll([
      _receipt('r300', ago(300).add(const Duration(minutes: 5)), 110),
      _receipt('r250', ago(250), 55), // no charge, over six months old
      _receipt('r100', ago(100), 66), // no charge, recent enough to wait
      _receipt('r400', ago(400).add(const Duration(minutes: 5)), 77),
    ]);
    final s = svc();
    final r = await s.scan();
    expect(r.matched, 1);
    expect(await linkOf('t300'), 'r300');
    expect(await linkOf('t400'), isNull, reason: 'over a year: not read');
    expect(await s.waitingCount(), 1, reason: 'only the 100-day receipt');
    now = now.add(const Duration(days: 6));
    expect(
      [for (final h in await s.dueForReview()) h.receipt.messageId],
      ['r100'],
    );
    now = now.subtract(const Duration(days: 6));

    // Bounded slices of at most a month, newest first, down to a year.
    expect(source.older, isNotEmpty);
    for (final (since, until) in source.older) {
      expect(until!.difference(since).inDays, lessThanOrEqualTo(32));
    }
    final lowest = source.older
        .map((c) => c.$1)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    expect(lowest, ago(365));
    expect(
      await db.setting(ReceiptService.lookbackKey),
      ago(365).toUtc().toIso8601String(),
    );

    // The next scan only reads what is new.
    source.calls.clear();
    now = now.add(const Duration(hours: 3));
    await s.scan();
    expect(source.older, isEmpty);
    expect(source.calls, hasLength(1));
  });

  test(
    'a phone that scanned before the look-back reads the older half once',
    () async {
      await db.putSetting(
        ReceiptService.lastScanKey,
        ago(1).toUtc().toIso8601String(),
      );
      await db.putSetting(
        ReceiptService.queryVersionKey,
        '$receiptQueryVersion',
      );
      await charge('t100', 66, ago(100));
      await charge('t250', 55, ago(250));
      source.messages.addAll([
        _receipt('r100', ago(100).add(const Duration(minutes: 5)), 66),
        _receipt('r250', ago(250).add(const Duration(minutes: 5)), 55),
      ]);
      final s = svc();
      await s.scan();
      expect(await linkOf('t250'), 'r250');
      expect(
        await linkOf('t100'),
        isNull,
        reason: 'six months were read before; not read again',
      );
      source.calls.clear();
      await s.scan();
      expect(source.older, isEmpty, reason: 'once');
    },
  );

  test(
    'a mailbox that could not be read keeps the look-back where it was',
    () async {
      await charge('t200', 90, ago(200));
      source.messages.add(
        _receipt('r200', ago(200).add(const Duration(minutes: 5)), 90),
      );
      source.complete = false;
      final s = svc();
      await s.scan();
      expect(source.older, isEmpty, reason: 'nothing older tried offline');
      expect(
        await db.setting(ReceiptService.lookbackKey),
        ago(ReceiptService.lookbackDays).toUtc().toIso8601String(),
      );
      expect(await linkOf('t200'), isNull);

      source.complete = true;
      now = now.add(const Duration(hours: 3));
      await s.scan();
      expect(await linkOf('t200'), 'r200', reason: 'picked up next time');
    },
  );

  test(
    'a busy year is read over several scans: every receipt linked once',
    () async {
      for (var i = 0; i < 10; i++) {
        final at = ago(20 + i * 34);
        await charge('t$i', 100 + i, at);
        source.messages.add(
          _receipt('r$i', at.add(const Duration(minutes: 5)), 100 + i),
        );
      }
      final s = svc(budget: 2);
      var scans = 0;
      while (await db.setting(ReceiptService.lookbackKey) !=
              ago(365).toUtc().toIso8601String() &&
          scans < 20) {
        await s.scan();
        scans++;
      }
      expect(scans, greaterThan(1), reason: 'the budget spread it out');
      for (var i = 0; i < 10; i++) {
        expect(await linkOf('t$i'), 'r$i', reason: 'receipt $i');
      }
      final n = await db
          .customSelect('SELECT COUNT(*) AS n FROM transactions')
          .getSingle();
      expect(n.read<int>('n'), 10, reason: 'a receipt never adds a payment');
    },
  );

  test('the Gmail search for an older slice is bounded on both sides', () {
    final q = gmailReceiptQuery(
      DateTime(2026, 1, 1),
      until: DateTime(2026, 2, 2),
    );
    expect(q, contains('after:2026/01/01'));
    expect(q, contains('before:2026/02/02'));
    expect(gmailReceiptQuery(DateTime(2026, 1, 1)), isNot(contains('before:')));
  });
}
