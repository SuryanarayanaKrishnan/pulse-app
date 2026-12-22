import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/statement_txns.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';

import 'flow_harness.dart';

/// Journey: the person connects Gmail -> Pulse reads six months of bank
/// alert emails on the phone -> cards appear, payments land on every screen,
/// and nothing is counted twice: not a payment a text or a tap already
/// logged, not one typed in by hand, not a month brought in from a sheet,
/// not a stretch a statement already covers. Reading again adds nothing.

const _conn = EmailConnection(
  id: 'c1',
  email: 'me@example.com',
  status: 'active',
);

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

/// A Gmail API message (format=full) with a plain-text body.
Map<String, Object?> _mail(
  String id,
  DateTime at,
  String body, {
  String from = 'Emirates NBD <alerts@emiratesnbd.com>',
  String subject = 'Transaction alert',
  bool html = false,
}) => {
  'id': id,
  'internalDate': '${at.millisecondsSinceEpoch}',
  'payload': {
    'mimeType': 'multipart/alternative',
    'headers': [
      {'name': 'From', 'value': from},
      {'name': 'Subject', 'value': subject},
    ],
    'parts': [
      {
        'mimeType': html ? 'text/html' : 'text/plain',
        'filename': '',
        'body': {
          'data': _b64(html ? '<html><body><p>$body</p></body></html>' : body),
        },
      },
    ],
  },
};

/// Gmail, faked at the API: search honours `after:`, `before:` and the
/// sender domains, and answers newest first like the real one, [page] ids
/// at a time.
class FakeGmail implements GmailReader {
  FakeGmail({this.page = 500});
  final int page;
  final messages = <String, Map<String, Object?>>{};
  final queries = <String>[];
  final read = <String>[];
  var reads = 0;

  void add(Map<String, Object?> m) => messages[m['id']! as String] = m;

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    queries.add(query);
    final a = RegExp(r'after:(\d{4})/(\d{2})/(\d{2})').firstMatch(query)!;
    final after = DateTime.utc(
      int.parse(a[1]!),
      int.parse(a[2]!),
      int.parse(a[3]!),
    );
    final b = RegExp(r'before:(\d{4})/(\d{2})/(\d{2})').firstMatch(query);
    final before = b == null
        ? null
        : DateTime.utc(int.parse(b[1]!), int.parse(b[2]!), int.parse(b[3]!));
    final hits =
        messages.values.where((m) {
          final at = DateTime.fromMillisecondsSinceEpoch(
            int.parse('${m['internalDate']}'),
            isUtc: true,
          );
          final from =
              '${((m['payload']! as Map)['headers'] as List).first['value']}';
          final domain = from.split('@').last.replaceAll('>', '');
          return !at.isBefore(after) &&
              (before == null || at.isBefore(before)) &&
              query.contains('from:$domain');
        }).toList()..sort(
          (x, y) => '${y['internalDate']}'.compareTo('${x['internalDate']}'),
        );
    final start = int.tryParse(pageToken ?? '') ?? 0;
    final end = (start + page).clamp(0, hits.length);
    return GmailPage([
      for (final m in hits.sublist(start, end)) m['id']! as String,
    ], end < hits.length ? '$end' : null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async {
    reads++;
    read.add(id);
    return messages[id]!;
  }
}

String _alert(double amount, String merchant, {String card = '1234'}) =>
    'Dear Customer, Purchase of AED ${amount.toStringAsFixed(2)} with Credit Card ending $card at $merchant, DUBAI. '
    'If you did not make this transaction, call 600 54 0000. '
    'Get 10% cashback of up to AED 500 on travel with your card. Terms and conditions apply.';

Future<Flow> _open(DateTime now, {bool card = true}) => Flow.open(
  now: now,
  payday: 1,
  seed: (f) async {
    if (card) {
      await f.repo.addCard(
        catalogId: 'enbd-skywards-infinite',
        last4: '1234',
        limit: 20000,
      );
    }
  },
);

GmailFillService _service(
  Flow f,
  FakeGmail gmail, {
  Object? accessError,
  int batch = 4,
  int maxMessages = gmailMaxMessages,
}) => GmailFillService(
  db: f.db,
  pipeline: f.c.read(ingestPipelineProvider)!,
  access: (_) async {
    if (accessError != null) throw accessError;
    return GmailAccess(
      token: 't',
      email: 'me@example.com',
      expiresAt: f.now.add(const Duration(hours: 1)),
    );
  },
  readerFor: (_) => gmail,
  batchSize: batch,
  maxMessages: maxMessages,
);

Future<List<GmailFillProgress>> _fill(
  Flow f,
  FakeGmail gmail, {
  int batch = 4,
}) async {
  final steps = await _service(
    f,
    gmail,
    batch: batch,
  ).run(_conn, access: MailAccess.plus).toList();
  f.refresh();
  f.c.invalidate(myCardsProvider);
  return steps;
}

Future<List<Transaction>> _txs(Flow f) => f.c.read(transactionsProvider.future);

void main() {
  test('first fill: payments from 12 months of emails land on every screen, no banners', () async {
    final now = dubai(2026, 12, 2, 9);
    final f = await _open(now);
    final gmail = FakeGmail()
      ..add(_mail('m1', dubai(2026, 12, 1, 13), _alert(45, 'CARREFOUR')))
      ..add(_mail('m2', dubai(2026, 11, 20, 20), _alert(120, 'NOON.COM')))
      ..add(_mail('m3', dubai(2026, 7, 3, 10), _alert(80, 'ENOC'), html: true))
      // Older than a year (#428): not read.
      ..add(_mail('old', dubai(2025, 11, 20), _alert(999, 'IKEA')))
      // Not a bank: never asked for.
      ..add(
        _mail(
          'shop',
          dubai(2026, 12, 1),
          _alert(30, 'X'),
          from: 'deals@shop.ae',
        ),
      )
      // A bank promo: read, never logged.
      ..add(
        _mail(
          'promo',
          dubai(2026, 11, 2),
          'Exclusive offer! Spend AED 500 and get AED 100 cashback.',
          subject: 'Your weekend offer',
        ),
      );
    final banners = <IngestOutcome>[];
    final sub = f.c.read(ingestPipelineProvider)!.results.listen(banners.add);
    addTearDown(sub.cancel);

    final steps = await _fill(f, gmail, batch: 2);
    expect(steps.first.phase, GmailFillPhase.connecting);
    expect(steps.last.phase, GmailFillPhase.done);
    expect(steps.last.found, 4, reason: 'm1, m2, m3 and the promo');
    expect(steps.last.added, 3);
    // The recent six months, then the older half of the year (#428).
    expect(gmail.queries, hasLength(2));
    expect(gmail.queries, everyElement(contains('-category:promotions')));
    expect(gmail.queries, everyElement(isNot(contains('from:shop.ae'))));
    expect(steps.last.lookbackDone, isTrue);
    // The newest batch was on screen before the oldest email was read.
    final firstWithPayments = steps.firstWhere((s) => s.added > 0);
    expect(firstWithPayments.read, lessThan(steps.last.found));

    final txs = await _txs(f);
    expect(txs.map((t) => t.amount).toList()..sort(), [45.0, 80.0, 120.0]);
    expect(txs.every((t) => t.source == TxSource.email), isTrue);
    // The cashback banner under the alert is not a payment.
    expect(txs.any((t) => t.amount == 500), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(banners, isEmpty, reason: 'history never pops a Logged banner');

    // December's payment counts this month on Budget, Home and overview.
    expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 4500);
    expect((await f.c.read(currentFlexPlanProvider.future)).spentMinor, 4500);
    expect((await f.c.read(budgetProvider.future)).spent, 45.0);
  });

  test(
    'reading again adds nothing, and the next read starts where the last ended',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final gmail = FakeGmail()
        ..add(_mail('m1', dubai(2026, 12, 1, 13), _alert(45, 'CARREFOUR')));
      await _fill(f, gmail);
      f.setNow(dubai(2026, 12, 3, 9));
      gmail.add(_mail('m2', dubai(2026, 12, 3, 8), _alert(15, 'STARBUCKS')));
      final again = await _fill(f, gmail);
      expect(again.last.added, 1);
      expect(gmail.queries.last, contains('after:2026/11/30'));
      expect((await _txs(f)).length, 2);
    },
  );

  test(
    'cards it did not know are found and shown, with their payments',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9), card: false);
      final gmail = FakeGmail()
        ..add(_mail('a', dubai(2026, 11, 28), _alert(60, 'LULU', card: '4321')))
        ..add(
          _mail('b', dubai(2026, 11, 29), _alert(25, 'ZOOM', card: '4321')),
        );
      final steps = await _fill(f, gmail);
      expect(steps.last.newCards, hasLength(1));
      expect(steps.last.newCards.single, contains('4321'));
      expect((await _txs(f)).length, 2);
    },
  );

  test('a payment a text already logged is matched, not added again', () async {
    final f = await _open(dubai(2026, 12, 2, 9));
    final pipe = f.c.read(ingestPipelineProvider)!;
    await pipe.ingest(
      IngestInput(
        channel: TxnSource.sms,
        sender: 'ENBD',
        rawText: 'Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
        receivedAt: dubai(2026, 12, 1, 13),
      ),
    );
    // The email came hours later.
    final gmail = FakeGmail()
      ..add(_mail('m1', dubai(2026, 12, 1, 17), _alert(45, 'CARREFOUR')));
    final steps = await _fill(f, gmail);
    expect(steps.last.added, 0);
    expect(steps.last.matched, 1);
    final txs = await _txs(f);
    expect(txs, hasLength(1));
    expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 4500);
  });

  test(
    'two real coffees at the same price stay two, each matched once',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final pipe = f.c.read(ingestPipelineProvider)!;
      for (final h in [8, 16]) {
        await pipe.ingest(
          IngestInput(
            channel: TxnSource.sms,
            sender: 'ENBD',
            rawText: 'Purchase of AED 18.00 with Credit Card ending 1234 at STARBUCKS, DUBAI.',
            receivedAt: dubai(2026, 12, 1, h),
          ),
        );
      }
      final gmail = FakeGmail()
        ..add(_mail('a', dubai(2026, 12, 1, 8, 2), _alert(18, 'STARBUCKS')))
        ..add(_mail('b', dubai(2026, 12, 1, 16, 1), _alert(18, 'STARBUCKS')))
        // A third coffee the texts missed.
        ..add(_mail('c', dubai(2026, 12, 1, 18), _alert(18, 'STARBUCKS')));
      final steps = await _fill(f, gmail);
      expect(steps.last.matched, 2);
      expect(steps.last.added, 1);
      expect((await _txs(f)).length, 3);
    },
  );

  test(
    'a payment typed in by hand the same day is matched, not doubled',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      await f.spend('Groceries', 45, 'groceries', at: dubai(2026, 12, 1, 12));
      final gmail = FakeGmail()
        ..add(_mail('m1', dubai(2026, 12, 1, 13), _alert(45, 'CARREFOUR')));
      final steps = await _fill(f, gmail);
      expect(steps.last.matched, 1);
      expect((await _txs(f)).length, 1);
      expect((await f.c.read(budgetProvider.future)).spent, 45.0);
    },
  );

  test(
    'months brought in from a sheet are never added again from Gmail',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final groceries = await f.category('groceries');
      // The sheet covers September and October.
      await f.repo.importTransactions([
        ImportedTransaction(
          date: DateTime(2026, 9, 10),
          merchant: 'Carrefour',
          amountMinor: 30000,
          category: groceries,
        ),
        ImportedTransaction(
          date: DateTime(2026, 10, 20),
          merchant: 'Lulu',
          amountMinor: 12000,
          category: groceries,
        ),
      ]);
      final gmail = FakeGmail()
        // The same Lulu shop the sheet has (bank posted it a day later).
        ..add(_mail('a', dubai(2026, 10, 21), _alert(120, 'LULU HYPERMARKET')))
        // Something the sheet did not list in a month it covers: the sheet is
        // the record for that month.
        ..add(_mail('b', dubai(2026, 10, 5), _alert(75, 'ADNOC')))
        // November is after the sheet: added.
        ..add(_mail('c', dubai(2026, 11, 3), _alert(50, 'CARREFOUR')));
      final steps = await _fill(f, gmail);
      expect(steps.last.added, 1);
      expect(steps.last.matched, 1);
      expect(steps.last.alreadyImported, 1);
      final txs = await _txs(f);
      expect(txs.map((t) => t.amount).toList()..sort(), [50.0, 120.0, 300.0]);
    },
  );

  test(
    'a sheet imported after Gmail does not double what Gmail already found',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final gmail = FakeGmail()
        ..add(_mail('a', dubai(2026, 11, 3), _alert(50, 'CARREFOUR')))
        ..add(_mail('b', dubai(2026, 11, 9), _alert(200, 'IKEA')));
      await _fill(f, gmail);
      final groceries = await f.category('groceries');
      final added = await f.repo.importTransactions([
        // Same payment, the person's own name for it.
        ImportedTransaction(
          date: DateTime(2026, 11, 3),
          merchant: 'Weekly shop',
          amountMinor: 5000,
          category: groceries,
        ),
        // Cash, which no bank email has: added.
        ImportedTransaction(
          date: DateTime(2026, 11, 4),
          merchant: 'Fruit stall',
          amountMinor: 2000,
          category: groceries,
        ),
        // A grid's monthly total for November: Pulse has November's payments.
        ImportedTransaction(
          date: DateTime(2026, 11, 15),
          merchant: 'Groceries (from your sheet)',
          amountMinor: 90000,
          category: groceries,
          monthlyTotal: true,
        ),
      ]);
      expect(added, 1);
      f.refresh();
      expect((await _txs(f)).map((t) => t.amount).toList()..sort(), [
        20.0,
        50.0,
        200.0,
      ]);
    },
  );

  test('a statement already read is the record for its period', () async {
    final f = await _open(dubai(2026, 12, 2, 9));
    final pipe = f.c.read(ingestPipelineProvider)!;
    final card = (await f.db.select(f.db.accounts).get()).single;
    await f.db
        .into(f.db.statements)
        .insert(
          StatementsCompanion(
            id: const Value('st1'),
            accountId: Value(card.id),
            periodStart: const Value('2026-10-01'),
            periodEnd: const Value('2026-10-31'),
            parseStatus: const Value('parsed'),
          ),
        );
    final parsed = ParsedStatement(StatementKind.creditCard)
      ..last4 = '1234'
      ..lines.add(
        StatementLine(
          postedOn: const CalDate(2026, 10, 12),
          description: 'SPINNEYS DUBAI',
          amountMinor: 9000,
          direction: Direction.debit,
        ),
      );
    await importStatementTransactions(
      f.db,
      pipe,
      statementId: 'st1',
      parsed: parsed,
    );
    final gmail = FakeGmail()
      ..add(_mail('a', dubai(2026, 10, 11, 19), _alert(90, 'SPINNEYS')))
      ..add(_mail('b', dubai(2026, 10, 15), _alert(40, 'SOMETHING ELSE')))
      // The last days of the period may post on the next statement.
      ..add(_mail('c', dubai(2026, 10, 30), _alert(33, 'CAFE')));
    final steps = await _fill(f, gmail);
    expect(steps.last.matched, 1);
    expect(steps.last.alreadyImported, 1);
    expect(steps.last.added, 1);
    expect((await _txs(f)).map((t) => t.amount).toList()..sort(), [33.0, 90.0]);
  });

  test(
    'refunds net against spend; foreign payments keep the AED the bank billed',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final gmail = FakeGmail()
        ..add(_mail('p', dubai(2026, 12, 1, 10), _alert(200, 'NOON.COM')))
        ..add(
          _mail(
            'r',
            dubai(2026, 12, 1, 15),
            'Dear Customer, a refund of AED 200.00 has been credited to your Credit Card ending 1234 from NOON.COM.',
          ),
        )
        ..add(
          _mail(
            'fx',
            dubai(2026, 12, 1, 18),
            'Purchase of USD 50.00 (AED 187.00) with Credit Card ending 1234 at AMAZON.COM.',
          ),
        );
      await _fill(f, gmail);
      final txs = await _txs(f);
      expect(txs, hasLength(3));
      final fx = txs.firstWhere((t) => t.foreign != null);
      expect(fx.foreign!.approximate, isFalse);
      expect(
        (await f.c.read(budgetProvider.future)).spent,
        closeTo(187.0, 0.01),
      );
    },
  );

  test(
    'a lapsed Google link asks to sign in again and changes nothing',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final steps = await _service(
        f,
        FakeGmail()
          ..add(_mail('m1', dubai(2026, 12, 1), _alert(45, 'CARREFOUR'))),
        accessError: const ApiException(
          message: 'ended',
          statusCode: 409,
          code: 'gmail_needs_reauth',
        ),
      ).run(_conn, access: MailAccess.plus).toList();
      expect(steps.last.phase, GmailFillPhase.needsSignIn);
      f.refresh();
      expect(await _txs(f), isEmpty);
    },
  );

  test(
    'a mailbox over the per-fill cap says truncated and keeps the old mark',
    () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final gmail = FakeGmail()
        ..add(_mail('m1', dubai(2026, 12, 1), _alert(45, 'CARREFOUR')))
        ..add(_mail('m2', dubai(2026, 11, 20), _alert(120, 'NOON.COM')))
        ..add(_mail('m3', dubai(2026, 11, 10), _alert(80, 'ENOC')));
      final svc = _service(f, gmail, maxMessages: 2);
      final steps = await svc.run(_conn, access: MailAccess.plus).toList();
      expect(steps.last.phase, GmailFillPhase.done);
      expect(steps.last.truncated, isTrue);
      expect(steps.last.found, 2, reason: 'newest two read, oldest left');
      expect(
        await svc.lastFilled(_conn.email),
        isNull,
        reason: 'mark must not advance past unread history',
      );
    },
  );

  group('12-month look-back (#428)', () {
    test('first connect reads back a year, older is never asked for, and the '
        'next fill reads only what is new', () async {
      final now = dubai(2026, 12, 2, 9);
      final f = await _open(now);
      final gmail = FakeGmail()
        ..add(_mail('new', dubai(2026, 11, 30, 10), _alert(45, 'CARREFOUR')))
        ..add(_mail('m9', dubai(2026, 3, 4, 10), _alert(320, 'IKEA')))
        ..add(_mail('m11', dubai(2026, 1, 10, 10), _alert(75, 'ENOC')))
        ..add(_mail('m13', dubai(2025, 11, 1, 10), _alert(999, 'GUCCI')));
      final banners = <IngestOutcome>[];
      final sub = f.c.read(ingestPipelineProvider)!.results.listen(banners.add);
      addTearDown(sub.cancel);
      final steps = await _fill(f, gmail);
      expect(steps.last.phase, GmailFillPhase.done);
      expect(steps.last.added, 3);
      expect(steps.last.lookbackDone, isTrue);
      expect(steps.last.lookbackDay, const CalDate(2025, 12, 2));
      expect(gmail.read, isNot(contains('m13')), reason: 'over a year');
      expect(gmail.queries.last, contains('before:'));
      // Progress said how far back it was reading while it ran.
      expect(
        steps
            .where((s) => s.running && s.phase != GmailFillPhase.connecting)
            .every((s) => s.lookbackDay != null),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(banners, isEmpty, reason: 'old payments are history');

      f.setNow(dubai(2026, 12, 3, 9));
      gmail.add(_mail('m2', dubai(2026, 12, 3, 8), _alert(15, 'STARBUCKS')));
      final readBefore = gmail.reads;
      final again = await _fill(f, gmail);
      expect(again.last.added, 1);
      expect(gmail.reads - readBefore, 2, reason: 'm2 and the overlap');
      expect(gmail.queries.last, isNot(contains('before:')));
      expect((await _txs(f)).map((t) => t.amount).toList()..sort(), [
        15.0,
        45.0,
        75.0,
        320.0,
      ]);
    });

    test('a year over the per-fill cap carries on next fill: nothing skipped, '
        'nothing twice', () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      final gmail = FakeGmail(page: 2)
        ..add(_mail('r1', dubai(2026, 11, 30, 10), _alert(10, 'CARREFOUR')));
      // Ten older payments, every 18 days from 6 to 12 months ago.
      for (var i = 0; i < 10; i++) {
        gmail.add(
          _mail(
            'o$i',
            dubai(2026, 5, 20).subtract(Duration(days: 18 * i)),
            _alert(100.0 + i, 'SHOP $i'),
          ),
        );
      }
      final svc = _service(f, gmail, maxMessages: 4);
      final one = await svc.run(_conn, access: MailAccess.plus).toList();
      expect(one.last.found, 4, reason: 'the cap holds');
      expect(one.last.truncated, isFalse, reason: 'recent emails all read');
      expect(one.last.lookbackDone, isFalse);
      expect(await svc.lastFilled(_conn.email), isNotNull);
      final reached = one.last.lookbackDay!;
      expect(reached < const CalDate(2026, 6, 2), isTrue);

      var fills = 1;
      var last = one.last;
      while (!last.lookbackDone && fills < 10) {
        f.setNow(dubai(2026, 12, 2, 9 + fills));
        last = (await svc.run(_conn, access: MailAccess.plus).toList()).last;
        fills++;
        expect(last.phase, GmailFillPhase.done);
      }
      expect(last.lookbackDone, isTrue);
      expect(fills, greaterThan(2), reason: 'read over several fills');
      f.refresh();
      final amounts = (await _txs(f)).map((t) => t.amount).toList()..sort();
      expect(amounts, [
        10.0,
        for (var i = 0; i < 10; i++) 100.0 + i,
      ], reason: 'every payment once, even where fills overlapped');
    });

    test(
      'a mailbox read before the look-back existed reads only the older half '
      'of the year, once',
      () async {
        final f = await _open(dubai(2026, 12, 2, 9));
        // Its six months were read yesterday.
        await f.db.putSetting(
          GmailFillService.syncedKey(_conn.email),
          dubai(2026, 12, 1, 9).toUtc().toIso8601String(),
        );
        final gmail = FakeGmail()
          ..add(_mail('two', dubai(2026, 10, 1, 10), _alert(60, 'LULU')))
          ..add(_mail('nine', dubai(2026, 3, 1, 10), _alert(250, 'IKEA')));
        final steps = await _fill(f, gmail);
        expect(steps.last.lookbackDone, isTrue);
        expect(gmail.read, contains('nine'));
        expect(gmail.read, isNot(contains('two')), reason: 'already read');
        expect(gmail.queries.last, contains('before:2026/06/0'));
        final reads = gmail.reads;
        f.setNow(dubai(2026, 12, 2, 15));
        await _fill(f, gmail);
        expect(gmail.reads, reads, reason: 'the look-back runs once');
      },
    );

    test('an old payment a text already logged, or sent to two mailboxes, '
        'counts once', () async {
      final f = await _open(dubai(2026, 12, 2, 9));
      await f.c
          .read(ingestPipelineProvider)!
          .ingest(
            IngestInput(
              channel: TxnSource.sms,
              sender: 'ENBD',
              rawText:
                  'Purchase of AED 410.00 with Credit Card ending 1234 at '
                  'EMIRATES, DUBAI.',
              receivedAt: dubai(2026, 2, 14, 11),
            ),
          );
      final first = FakeGmail()
        ..add(_mail('a', dubai(2026, 2, 14, 12), _alert(410, 'EMIRATES')))
        ..add(_mail('b', dubai(2026, 4, 2, 9), _alert(88, 'AMAZON')));
      final one = await _fill(f, first);
      expect(one.last.matched, 1);
      expect(one.last.added, 1);
      // The same Amazon alert, in a second mailbox under its own id.
      const other = EmailConnection(
        id: 'c2',
        email: 'other@example.com',
        status: 'active',
      );
      final second = FakeGmail()
        ..add(_mail('z', dubai(2026, 4, 2, 9, 3), _alert(88, 'AMAZON')));
      final two = await _service(
        f,
        second,
      ).run(other, access: MailAccess.plus).toList();
      expect(two.last.added, 0);
      f.refresh();
      expect((await _txs(f)).map((t) => t.amount).toList()..sort(), [
        88.0,
        410.0,
      ]);
    });
  });
}
