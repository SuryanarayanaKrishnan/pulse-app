import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_lookback.dart';
import 'package:pulse/data/mail_background.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';

import '../flows/flow_harness.dart';

/// #428: connected mailboxes are read while Pulse is closed, on the same
/// code as an app open, and the OS task follows whether any mailbox is
/// connected. Synthetic mail only.

class _Scheduler implements MailRefreshScheduler {
  final calls = <String>[];
  var fail = false;
  @override
  Future<void> schedule() async {
    if (fail) throw StateError('no scheduler');
    calls.add('schedule');
  }

  @override
  Future<void> cancel() async => calls.add('cancel');
}

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

Map<String, Object?> _mail(String id, DateTime at, String body) => {
  'id': id,
  'internalDate': '${at.millisecondsSinceEpoch}',
  'payload': {
    'mimeType': 'text/plain',
    'headers': [
      {'name': 'From', 'value': 'Emirates NBD <alerts@emiratesnbd.com>'},
      {'name': 'Subject', 'value': 'Transaction alert'},
    ],
    'body': {'data': _b64(body)},
  },
};

/// One mailbox, newest first, honouring `after:`.
class _Box implements GmailReader {
  final messages = <Map<String, Object?>>[];
  var searches = 0;
  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    searches++;
    final a = RegExp(r'after:(\d{4})/(\d{2})/(\d{2})').firstMatch(query)!;
    final after = DateTime.utc(
      int.parse(a[1]!),
      int.parse(a[2]!),
      int.parse(a[3]!),
    );
    return GmailPage([
      for (final m in messages)
        if (!DateTime.fromMillisecondsSinceEpoch(
          int.parse('${m['internalDate']}'),
          isUtc: true,
        ).isBefore(after))
          m['id']! as String,
    ], null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async =>
      messages.firstWhere((m) => m['id'] == id);
}

void main() {
  group('the OS task follows the connected mailboxes', () {
    test('scheduled once when a mailbox is connected, cancelled when none '
        'is', () async {
      final kv = MemoryKvStore();
      final s = _Scheduler();
      Future<void> sync(bool on) =>
          syncMailBackground(kv, connected: on, scheduler: s, supported: true);
      await sync(true);
      await sync(true);
      expect(s.calls, ['schedule'], reason: 'the OS is asked once');
      expect(await kv.read(mailBackgroundKey), '1');
      await sync(false);
      expect(s.calls, ['schedule', 'cancel']);
      expect(await kv.read(mailBackgroundKey), '0');
    });

    test('a schedule the OS refused is asked for again next time', () async {
      final kv = MemoryKvStore();
      final s = _Scheduler()..fail = true;
      await syncMailBackground(
        kv,
        connected: true,
        scheduler: s,
        supported: true,
      );
      expect(await kv.read(mailBackgroundKey), isNull);
      s.fail = false;
      await syncMailBackground(
        kv,
        connected: true,
        scheduler: s,
        supported: true,
      );
      expect(s.calls, ['schedule']);
      expect(await kv.read(mailBackgroundKey), '1');
    });

    test('where the OS has no background tasks nothing is asked', () async {
      final kv = MemoryKvStore();
      final s = _Scheduler();
      await syncMailBackground(
        kv,
        connected: true,
        scheduler: s,
        supported: false,
      );
      expect(s.calls, isEmpty);
    });
  });

  test('a background read brings in what is new, then waits for the mailbox '
      'to be due again', () async {
    const conn = EmailConnection(
      id: 'c1',
      email: 'me@example.com',
      status: 'active',
    );
    final box = _Box();
    final kv = MemoryKvStore();
    final f = await Flow.open(
      now: dubai(2026, 12, 16, 15),
      seed: (f) => f.repo.addCard(
        catalogId: 'enbd-skywards-infinite',
        last4: '1234',
        limit: 20000,
      ),
    );
    // Read 4 hours ago, the year read already.
    await f.db.putSetting(
      GmailFillService.syncedKey(conn.email),
      dubai(2026, 12, 16, 11).toUtc().toIso8601String(),
    );
    await f.db.putSetting(
      GmailLookback.key(conn.email),
      GmailLookback.targetFor(f.now).toIso(),
    );
    box.messages.add(
      _mail(
        'n1',
        dubai(2026, 12, 16, 13),
        'Dear Customer, Purchase of AED 52.00 with Credit Card ending 1234 '
            'at CARREFOUR, DUBAI.',
      ),
    );
    final overrides = [
      databaseHolderProvider.overrideWith(() => DatabaseHolder(f.db)),
      analyticsProvider.overrideWithValue(NoopAnalytics()),
      kvStoreProvider.overrideWithValue(kv),
      emailConnectionsProvider.overrideWith((ref) async => [conn]),
      receiptSourceProvider.overrideWithValue(InMemoryReceiptSource()),
      gmailFillServiceProvider.overrideWith(
        (ref) => GmailFillService(
          db: ref.watch(localDatabaseProvider)!,
          pipeline: ref.watch(ingestPipelineProvider)!,
          access: (_) async => GmailAccess(
            token: 't',
            email: conn.email,
            expiresAt: dubai(2026, 12, 16, 18),
          ),
          readerFor: (_) => box,
        ),
      ),
    ];

    expect(await refreshMailIn(overrides), isTrue);
    expect(box.searches, 1, reason: 'only what is new');
    f.refresh();
    final txs = await f.c.read(transactionsProvider.future);
    expect(txs.map((t) => t.amount), [52.0]);
    expect(
      await kv.read(mailBackgroundKey),
      '1',
      reason: 'a connected mailbox keeps the background read on',
    );

    // An hour later the OS wakes it again: not due, nothing is read.
    f.setNow(dubai(2026, 12, 16, 16));
    expect(await refreshMailIn(overrides), isTrue);
    expect(box.searches, 1);
    f.refresh();
    expect(await f.c.read(transactionsProvider.future), hasLength(1));
  });
}
