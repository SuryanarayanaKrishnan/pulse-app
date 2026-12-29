import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_lookback.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/mail_background.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';

import '../wealth_insurance/gmail_plans/plan_support.dart';
import 'flow_harness.dart';

/// #753-#755: a new bank email shows on the next open (or when a mail alert
/// starts a check), reading only what is new, and still one payment per
/// purchase. Synthetic mail only.

EmailConnection _conn(String id, String email) =>
    EmailConnection(id: id, email: email, status: 'active');

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

Map<String, Object?> _mail(
  String id,
  DateTime at,
  String body, {
  String from = 'Emirates NBD <alerts@emiratesnbd.com>',
  String subject = 'Transaction alert',
}) => {
  'id': id,
  'internalDate': '${at.millisecondsSinceEpoch}',
  'payload': {
    'mimeType': 'text/plain',
    'headers': [
      {'name': 'From', 'value': from},
      {'name': 'Subject', 'value': subject},
    ],
    'body': {'data': _b64(body)},
  },
};

String _alert(num amount, String shop) =>
    'Dear Customer, Purchase of AED ${amount.toStringAsFixed(2)} with Credit '
    'Card ending 1234 at $shop, DUBAI.';

/// Gmail at the API: a change list as well as search. [lag] hides messages
/// from search, as Gmail does for a moment after they arrive.
class _Box implements GmailReader, GmailHistoryReader {
  final messages = <String, Map<String, Object?>>{};
  final order = <String>[];
  final lag = <String>{};
  final broken = <String>{};
  final read = <String>[];
  var searches = 0, checks = 0, expired = false, offline = false;
  void Function()? onCheck;

  /// Messages the change list does not show until asked [lateAfter] times.
  String? late;
  var lateAfter = 0;

  void add(Map<String, Object?> m) {
    messages[m['id']! as String] = m;
    order.add(m['id']! as String);
  }

  static String _header(Map<String, Object?> m, String name) =>
      '${(((m['payload']! as Map)['headers'] as List).firstWhere((h) => (h as Map)['name'] == name) as Map)['value']}';

  @override
  Future<String?> historyId() async => '${order.length}';

  @override
  Future<GmailHistory?> addedSince(String mark) async {
    checks++;
    onCheck?.call();
    if (offline) throw StateError('offline');
    if (expired) return null;
    if (late != null && checks >= lateAfter) {
      order.add(late!);
      late = null;
    }
    return GmailHistory(
      added: order.skip(int.parse(mark)).toSet(),
      mark: '${order.length}',
    );
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    searches++;
    final receipts = query.startsWith('((');
    return GmailPage([
      for (final id in order.reversed)
        if (!lag.contains(id))
          if (receipts
              ? _header(messages[id]!, 'Subject')
                    .toLowerCase()
                    .split(' ')
                    .any((w) => query.contains('subject:$w '))
              : query.contains(
                  'from:${_header(messages[id]!, 'From').split('@').last.replaceAll('>', '')} ',
                ))
            id,
    ], null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async {
    read.add(id);
    if (broken.contains(id)) throw StateError('unreadable');
    return messages[id]!;
  }
}

class _App {
  _App(this.f, this.boxes, this.conns, this.kv);
  final Flow f;
  final Map<String, _Box> boxes;
  final List<EmailConnection> conns;
  final MemoryKvStore kv;
  _Box get box => boxes['c1']!;
  GmailFillController get fill => f.c.read(gmailFillProvider.notifier);

  /// The app comes back to the front [later] after the last time.
  Future<void> open([Duration later = const Duration(minutes: 1)]) async {
    f.setNow(f.now.add(later));
    await fill.start();
    f.refresh();
  }

  Future<List<Transaction>> txs() => f.c.read(transactionsProvider.future);
  Future<List<double>> amounts() async =>
      [for (final t in await txs()) t.amount]..sort();
}

/// Read to the end at 9:00, all quiet since.
Future<_App> _app({bool plus = false, int mailboxes = 1}) async {
  final boxes = {for (var i = 1; i <= mailboxes; i++) 'c$i': _Box()};
  final conns = [
    for (var i = 1; i <= mailboxes; i++) _conn('c$i', 'me$i@example.com'),
  ];
  final kv = MemoryKvStore();
  late Flow f;
  Future<GmailAccess?> access(String id) async => GmailAccess(
    token: id,
    email: conns.firstWhere((c) => c.id == id).email,
    expiresAt: f.now.add(const Duration(hours: 1)),
  );
  GmailReader reader(Future<String> Function({bool fresh}) t) =>
      _ByToken(t, boxes);
  final overrides = <Override>[
    if (plus) plusPlan(),
    kvStoreProvider.overrideWithValue(kv),
    emailConnectionsProvider.overrideWith((ref) async => List.of(conns)),
    gmailFillServiceProvider.overrideWith(
      (ref) => GmailFillService(
        db: ref.watch(localDatabaseProvider)!,
        pipeline: ref.watch(ingestPipelineProvider)!,
        access: access,
        readerFor: reader,
      ),
    ),
    receiptSourceProvider.overrideWith(
      (ref) => GmailBackedReceiptSource(
        connections: () async => List.of(conns),
        access: access,
        readerFor: reader,
        plan: () => plus ? MailAccess.plus : MailAccess.free,
      ),
    ),
  ];
  f = await Flow.open(
    now: dubai(2026, 12, 16, 9),
    overrides: overrides,
    seed: (f) => f.repo.addCard(
      catalogId: 'enbd-skywards-infinite',
      last4: '1234',
      limit: 20000,
    ),
  );
  addTearDown(() => MailGate.current = MailAccess.free);
  final app = _App(f, boxes, conns, kv);
  for (final c in conns) {
    await f.db.putSetting(
      GmailLookback.key(c.email),
      GmailLookback.targetFor(f.now).toIso(),
    );
  }
  await app.fill.start(force: true);
  for (final b in boxes.values) {
    b
      ..searches = 0
      ..checks = 0
      ..read.clear();
  }
  return app;
}

/// One reader per connection: the token says whose mailbox it is.
class _ByToken implements GmailReader, GmailHistoryReader {
  _ByToken(this._token, this._boxes);
  final Future<String> Function({bool fresh}) _token;
  final Map<String, _Box> _boxes;
  Future<_Box> get _b async => _boxes[await _token()]!;
  @override
  Future<GmailPage> search(String q, {String? pageToken}) async =>
      (await _b).search(q);
  @override
  Future<Map<String, Object?>> message(String id) async =>
      (await _b).message(id);
  @override
  Future<String?> historyId() async => (await _b).historyId();
  @override
  Future<GmailHistory?> addedSince(String mark) async =>
      (await _b).addedSince(mark);
}

void main() {
  group('on every open (#753)', () {
    test('a bank email that came a minute after the last read shows', () async {
      final a = await _app();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.open();
      expect(await a.amounts(), [52]);
      expect(a.box.read, ['n1'], reason: 'only the new email is read');
    });

    test('nothing new: one small call, no search, nothing read', () async {
      final a = await _app();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.open();
      a.box
        ..searches = 0
        ..checks = 0
        ..read.clear();
      await a.open();
      expect((a.box.checks, a.box.searches), (1, 0));
      expect(a.box.read, isEmpty);
    });

    test('opens seconds apart share one check', () async {
      final a = await _app();
      await a.open();
      await a.open(const Duration(seconds: 5));
      await a.open(const Duration(seconds: 5));
      expect(a.box.checks, 1);
      await a.open(const Duration(seconds: 20));
      expect(a.box.checks, 2);
    });

    test(
      'other mail is never opened, and is forgotten after a while',
      () async {
        final a = await _app();
        a.box.add(
          _mail('p1', a.f.now, 'Lunch AED 40?', from: 'friend@example.org'),
        );
        await a.open();
        expect(a.box.read, isEmpty);
        expect(await a.amounts(), isEmpty);
        await a.open(const Duration(minutes: 20));
        a.box.searches = 0;
        await a.open();
        expect(a.box.searches, 0);
        expect(a.box.read, isEmpty);
      },
    );

    test('an email search does not show yet is picked up next time', () async {
      final a = await _app();
      a.box
        ..add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')))
        ..lag.add('n1');
      await a.open();
      expect(await a.amounts(), isEmpty);
      a.box.lag.clear();
      await a.open();
      expect(await a.amounts(), [52]);
    });

    test('an email that could not be read is tried again, once in', () async {
      final a = await _app();
      a.box
        ..add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')))
        ..add(_mail('n2', a.f.now, _alert(18, 'ENOC')))
        ..broken.add('n2');
      await a.open();
      expect(await a.amounts(), [52]);
      a.box.broken.clear();
      await a.open();
      expect(await a.amounts(), [18, 52]);
    });

    test('offline keeps the mark; the next open catches up', () async {
      final a = await _app();
      a.box
        ..add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')))
        ..offline = true;
      await a.open();
      expect(await a.amounts(), isEmpty);
      a.box.offline = false;
      await a.open();
      expect(await a.amounts(), [52]);
    });

    test('a mark Gmail dropped: one normal read, then quick again', () async {
      final a = await _app();
      a.box
        ..add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')))
        ..expired = true;
      await a.open();
      expect(await a.amounts(), [52]);
      final searches = a.box.searches;
      await a.open();
      expect(a.box.searches, searches, reason: 'not on every open');
      a.box
        ..expired = false
        ..add(_mail('n2', a.f.now, _alert(18, 'ENOC')));
      await a.open();
      expect(await a.amounts(), [18, 52]);
    });

    test('a phone updated from an older build has no mark yet', () async {
      final a = await _app();
      await (a.f.db.delete(a.f.db.appSettings)..where(
            (t) => t.key.equals(GmailFillService.historyKey('me1@example.com')),
          ))
          .go();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.open();
      expect(await a.amounts(), [52]);
      a.box.searches = 0;
      await a.open();
      expect(a.box.searches, 0, reason: 'it has one now');
    });

    test('codes, declines and offers from a bank still log nothing', () async {
      final a = await _app();
      a.box
        ..add(_mail('o', a.f.now, 'Your OTP for AED 90.00 at NOON is 123456.'))
        ..add(
          _mail(
            'd',
            a.f.now,
            'Your transaction of AED 75.00 at NOON with Credit Card ending '
                '1234 was declined.',
          ),
        )
        ..add(
          _mail(
            'p',
            a.f.now,
            'Spend AED 500 this weekend and get AED 100 cashback.',
            subject: 'Your weekend offer',
          ),
        );
      await a.open();
      expect(await a.amounts(), isEmpty);
    });
  });

  group('one purchase is one payment', () {
    IngestInput sms(_App a, num amount) => IngestInput(
      channel: TxnSource.sms,
      rawText: _alert(amount, 'CARREFOUR'),
      sender: 'EmiratesNBD',
      receivedAt: a.f.now,
      externalId: 'sms:1',
    );

    test('the text first, then the email', () async {
      final a = await _app();
      await a.f.c.read(ingestPipelineProvider)!.ingest(sms(a, 52));
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.open();
      expect(await a.amounts(), [52]);
    });

    test('the email first, then the text', () async {
      final a = await _app();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.open();
      await a.f.c.read(ingestPipelineProvider)!.ingest(sms(a, 52));
      a.f.refresh();
      expect(await a.amounts(), [52]);
    });

    test('the quick check and the 3-hour read see the same email', () async {
      final a = await _app();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.open();
      await a.open(const Duration(hours: 4));
      expect(await a.amounts(), [52]);
    });

    test('the same alert in two mailboxes, minutes apart', () async {
      final a = await _app(plus: true, mailboxes: 2);
      a.boxes['c1']!.add(_mail('a1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.open();
      a.boxes['c2']!.add(
        _mail(
          'b1',
          a.f.now.subtract(const Duration(minutes: 1)),
          _alert(52, 'CARREFOUR'),
        ),
      );
      await a.open();
      expect(await a.amounts(), [52]);
    });

    test('two real purchases of the same amount stay two', () async {
      final a = await _app();
      a.box.add(_mail('n1', a.f.now, _alert(18, 'STARBUCKS')));
      await a.open();
      a.box.add(
        _mail(
          'n2',
          a.f.now.add(const Duration(minutes: 40)),
          _alert(18, 'STARBUCKS'),
        ),
      );
      await a.open(const Duration(minutes: 41));
      expect(await a.amounts(), [18, 18]);
    });
  });

  group('receipts on Pro', () {
    Map<String, Object?> receipt(String id, DateTime at) => _mail(
      id,
      at,
      'Receipt from Careem\nAmount paid AED 64.00\nDate paid Dec 16, 2026\n'
      'Payment method Visa ending 1234\nThank you for your payment.',
      from: 'Careem <receipts@careem.com>',
      subject: 'Your payment receipt from Careem',
    );

    test('a new receipt is read once and held for its charge', () async {
      final a = await _app(plus: true);
      expect(
        await a.f.c.read(receiptServiceProvider)!.needsFullScan(),
        isFalse,
      );
      a.box.add(receipt('r1', a.f.now));
      await a.open();
      expect(a.box.read, ['r1']);
      final svc = a.f.c.read(receiptServiceProvider)!;
      expect(await svc.waitingCount(), 1);
      a.box.read.clear();
      await a.open();
      expect(a.box.read, isEmpty);

      // Its charge lands: linked, one payment.
      a.box.add(_mail('n1', a.f.now, _alert(64, 'CAREEM')));
      await a.open();
      expect(await a.amounts(), [64]);
      expect(await svc.waitingCount(), 0);
    });

    test(
      'the same receipt in a second mailbox later is not a second one',
      () async {
        final a = await _app(plus: true, mailboxes: 2);
        a.boxes['c1']!.add(receipt('r1', a.f.now));
        await a.open();
        a.boxes['c2']!.add(receipt('r2', a.f.now));
        await a.open();
        expect(await a.f.c.read(receiptServiceProvider)!.waitingCount(), 1);
      },
    );

    test('on the free plan no receipt is opened', () async {
      final a = await _app();
      a.box.add(receipt('r1', a.f.now));
      await a.open();
      expect(a.box.read, isEmpty);
    });

    test('the quick look leaves the full scan\'s own marks alone', () async {
      final a = await _app(plus: true);
      final before = await a.f.db.setting(ReceiptService.lastScanKey);
      a.box.add(receipt('r1', a.f.now));
      await a.open();
      expect(await a.f.db.setting(ReceiptService.lastScanKey), before);
    });
  });

  group('a mail alert (#754, #755)', () {
    test('starts a check at once, however recent the last one', () async {
      final a = await _app();
      await a.open();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      await a.fill.check(MailCheck.alert);
      a.f.refresh();
      expect(await a.amounts(), [52]);
    });

    test('how long the email took is kept, for Connections', () async {
      final a = await _app();
      a.box.add(
        _mail(
          'n1',
          a.f.now.subtract(const Duration(seconds: 14)),
          _alert(52, 'CARREFOUR'),
        ),
      );
      await a.open(Duration.zero);
      expect((await a.f.c.read(mailAlertStatusProvider.future)).last, isNull);
      a.box.add(
        _mail(
          'n2',
          a.f.now.subtract(const Duration(seconds: 14)),
          _alert(18, 'ENOC'),
        ),
      );
      await a.fill.check(MailCheck.alert);
      a.f.c.invalidate(mailAlertStatusProvider);
      final s = await a.f.c.read(mailAlertStatusProvider.future);
      expect(s.last, isNotNull);
      expect(s.delaySeconds, 14);
    });

    test('Gmail not showing the email yet is asked again', () async {
      final a = await _app();
      final m = _mail('n1', a.f.now, _alert(52, 'CARREFOUR'));
      a.box.messages['n1'] = m;
      a.box
        ..late = 'n1'
        ..lateAfter = 2;
      await a.fill.check(MailCheck.alert);
      a.f.refresh();
      expect(await a.amounts(), [52]);
      expect(a.box.checks, 2);
    });

    test('one that comes while a check runs is not lost', () async {
      final a = await _app();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      Future<void>? second;
      a.box.onCheck = () {
        a.box.onCheck = null;
        second = a.fill.check(MailCheck.alert);
        // Arrives after this check already asked Gmail.
        Future<void>.microtask(
          () => a.box.add(_mail('n2', a.f.now, _alert(18, 'ENOC'))),
        );
      };
      await a.fill.check(MailCheck.alert);
      await second;
      a.f.refresh();
      expect(await a.amounts(), [18, 52]);
    });

    test('with Pulse closed: read, and shown on the next open', () async {
      final a = await _app();
      a.box.add(_mail('n1', a.f.now, _alert(52, 'CARREFOUR')));
      final headless = [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(a.f.db)),
        kvStoreProvider.overrideWithValue(a.kv),
        emailConnectionsProvider.overrideWith((ref) async => List.of(a.conns)),
        gmailFillServiceProvider.overrideWith(
          (ref) => GmailFillService(
            db: ref.watch(localDatabaseProvider)!,
            pipeline: ref.watch(ingestPipelineProvider)!,
            access: (id) async => GmailAccess(
              token: id,
              email: 'me1@example.com',
              expiresAt: a.f.now.add(const Duration(hours: 1)),
            ),
            readerFor: (t) => _ByToken(t, a.boxes),
          ),
        ),
      ];
      expect(await a.txs(), isEmpty);
      expect(await refreshMailIn(headless, check: MailCheck.alert), isTrue);
      expect(await a.f.db.setting(mailChangedKey), '1');
      // No newer mail, yet the screens the app kept are refreshed.
      a.f.setNow(a.f.now.add(const Duration(minutes: 1)));
      await a.fill.start();
      expect(await a.amounts(), [52]);
      expect(await a.f.db.setting(mailChangedKey), '0');
    });
  });

  group('one reader at a time', () {
    test('a second holder waits its turn; a dead one runs out', () async {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final t = DateTime.utc(2026, 12, 16, 9);
      Future<bool> take(String who, DateTime now) =>
          db.takeLease('k', who, hold: const Duration(seconds: 60), now: now);
      expect(await take('app', t), isTrue);
      expect(await take('task', t), isFalse);
      expect(await take('app', t.add(const Duration(seconds: 30))), isTrue);
      expect(await take('task', t.add(const Duration(seconds: 80))), isFalse);
      expect(await take('task', t.add(const Duration(seconds: 90))), isTrue);
      await db.dropLease('k', 'app');
      expect(await take('app', t.add(const Duration(seconds: 91))), isFalse);
      await db.dropLease('k', 'task');
      expect(await take('app', t.add(const Duration(seconds: 92))), isTrue);
      // The clock went back a day: not locked out until tomorrow.
      expect(await take('task', t.subtract(const Duration(days: 1))), isTrue);
    });

    test('marks start no backup', () async {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.setting('x');
      var writes = 0;
      final sub = db.tableUpdates().listen((_) => writes++);
      addTearDown(sub.cancel);
      await db.putMark('gmail.history.me@example.com', '5');
      await db.takeLease(
        'k',
        'a',
        hold: const Duration(seconds: 1),
        now: DateTime.utc(2026),
      );
      await db.dropLease('k', 'a');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(writes, 0);
      expect(await db.setting('gmail.history.me@example.com'), '5');
    });
  });
}
