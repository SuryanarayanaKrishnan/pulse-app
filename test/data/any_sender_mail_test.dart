// Transaction mail from any sender (#511), end to end on the phone: the
// search runs in every connected mailbox, a renewal email and its card
// charge count once, reminders go to Subscriptions, refunds match money
// coming back. Every message here is SYNTHETIC.
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/receipts/mail_renewals.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/core/engine/subscriptions.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/statements.dart';

class _Sink implements Analytics {
  @override
  Future<void> init() async {}
  @override
  void track(AnalyticsEvent e) {}
  @override
  void screen(String name) {}
  @override
  void identify(String userId) {}
  @override
  void reset() {}
}

String _b64(String s) => base64Url.encode(utf8.encode(s));

Map<String, Object?> _gmail(
  String id,
  String from,
  String subject,
  String body,
  DateTime at,
) => {
  'id': id,
  'internalDate': '${at.toUtc().millisecondsSinceEpoch}',
  'payload': {
    'headers': [
      {'name': 'From', 'value': from},
      {'name': 'Subject', 'value': subject},
    ],
    'mimeType': 'text/plain',
    'body': {'data': _b64(body)},
  },
};

/// One mailbox. Answers the search the way Gmail would for the subject
/// words in the query: a message is found when one of the query's
/// `subject:` words is a whole word of its subject. Sender is not checked,
/// so a sender-agnostic search must find mail from anyone.
class _Mailbox implements GmailReader {
  _Mailbox(this.messages);
  final Map<String, Map<String, Object?>> messages;
  final queries = <String>[];

  static String _header(Map<String, Object?> m, String name) {
    final p = m['payload']! as Map;
    return [
      for (final h in p['headers']! as List)
        if ((h as Map)['name'] == name) '${h['value']}',
    ].join();
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    queries.add(query);
    final words = RegExp(r'(?<!-)subject:([^\s()"]+)')
        .allMatches(query)
        .map((m) => m.group(1)!.toLowerCase())
        .toSet();
    final excluded = RegExp(r'-subject:([^\s()"]+)')
        .allMatches(query)
        .map((m) => m.group(1)!.toLowerCase())
        .toSet();
    final ids = <String>[];
    for (final e in messages.entries) {
      final subj = _header(e.value, 'Subject').toLowerCase();
      final tokens = subj.split(RegExp(r'[^a-z0-9؀-ۿ]+')).toSet();
      if (tokens.any(excluded.contains)) continue;
      if (tokens.any(words.contains)) ids.add(e.key);
    }
    return GmailPage(ids, null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async => messages[id]!;
}

void main() {
  group('search (#511)', () {
    test('is sender-agnostic, narrow, and leaves sign-in mail out', () {
      final q = gmailReceiptQuery(DateTime(2026, 12, 1));
      for (final w in [
        'receipt',
        'invoice',
        'order',
        'payment',
        'charged',
        'renewal',
        'subscription',
        'billing',
        'refund',
        'booking',
        'فاتورة',
      ]) {
        expect(q, contains('subject:$w'), reason: w);
      }
      expect(q, contains('"thank you for your purchase"'));
      expect(q, contains('-category:promotions'));
      expect(q, contains('-category:social'));
      expect(q, contains('-subject:otp'));
      expect(q, contains('-subject:password'));
      expect(q, contains('after:2026/12/01'));
      expect(q, isNot(contains('filename')), reason: 'never asks for files');
      expect(receiptQueryVersion, greaterThanOrEqualTo(3));
    });

    test(
      'reaches top-ups, fines, Arabic subjects and other banks\' alerts',
      () {
        bool finds(String from, String subject, [String text = '']) =>
            receiptQueryFinds(from: from, subject: subject, text: text);
        expect(
          finds('Transit <x@transit.example>', 'Card top-up successful'),
          isTrue,
        );
        expect(
          finds('Police <x@police.example>', 'Traffic violation notice'),
          isTrue,
        );
        expect(finds('Telco <x@telco.example>', 'فاتورتك الشهرية'), isTrue);
        expect(finds('Books <x@books.example>', 'تأكيد الطلب رقم 1'), isTrue);
        expect(finds('Bank <x@examplebank.com>', 'شراء عبر الإنترنت'), isTrue);
        expect(finds('Bank <x@examplebank.com>', 'Transaction alert'), isTrue);
        expect(
          finds('Hotel <x@hotel.example>', 'Your folio from Example Resort'),
          isTrue,
        );
        expect(finds('Pay <x@postpay.io>', 'Your monthly summary'), isTrue);
        expect(
          finds('Anyone <x@any.example>', 'Hello', 'Amount paid AED 10.00'),
          isTrue,
        );
        // Sign-in mail stays out whatever else the subject says.
        expect(finds('Bank <x@examplebank.com>', 'Login alert'), isFalse);
        final q = gmailReceiptQuery(DateTime(2026, 12, 1));
        expect(q, contains('subject:"top-up"'));
        expect(q, contains('subject:فاتورتك'));
        expect(q, contains('subject:alert'));
      },
    );

    test('runs in BOTH connected mailboxes and finds any sender', () async {
      final at = DateTime.utc(2026, 12, 10, 9);
      final boxes = {
        'c1': _Mailbox({
          'a1': _gmail(
            'a1',
            'Tesla <no-reply@tesla.com>',
            'Your subscription has been renewed',
            'Amount charged: AED 39.00',
            at,
          ),
          'a2': _gmail(
            'a2',
            'Google <no-reply@accounts.google.com>',
            'Your verification code',
            'Code 123456',
            at,
          ),
        }),
        'c2': _Mailbox({
          'b1': _gmail(
            'b1',
            'Small Bakery <hello@smallbakery.example>',
            'Your order receipt',
            'Total AED 22.00',
            at,
          ),
        }),
      };
      final src = GmailBackedReceiptSource(
        plan: () => MailAccess.plus,
        connections: () async => const [
          EmailConnection(id: 'c1', email: 'a@example.com', status: 'active'),
          EmailConnection(id: 'c2', email: 'b@example.com', status: 'active'),
        ],
        access: (id) async => GmailAccess(
          token: 't-$id',
          email: '$id@example.com',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ),
        readerFor: (token) {
          // Each mailbox gets its own reader; tell them apart by token.
          late _Mailbox box;
          var resolved = false;
          return _Lazy(() async {
            if (!resolved) {
              final t = await token();
              box = boxes[t.substring(2)]!;
              resolved = true;
            }
            return box;
          });
        },
      );
      final got = await src.fetch(since: DateTime(2026, 12, 1));
      expect(got.map((m) => m.id).toSet(), {'gmail:c1:a1', 'gmail:c2:b1'});
      expect(boxes['c1']!.queries, isNotEmpty);
      expect(boxes['c2']!.queries, isNotEmpty);
      expect(boxes['c1']!.queries.first, boxes['c2']!.queries.first);
    });
  });

  group('wiring (#511)', () {
    late PulseDatabase db;
    late InMemoryReceiptSource source;
    late ReceiptService svc;
    final now = DateTime(2026, 12, 12, 12);

    Future<void> tx(
      String id,
      int amount,
      String merchant,
      DateTime at, {
      String direction = 'debit',
      String currency = 'AED',
    }) => db.customStatement(
      'INSERT INTO transactions (id, account_id, amount_minor, currency, direction, posted_at, source, merchant_raw, reviewed) '
      "VALUES ('$id', 'a1', $amount, '$currency', '$direction', ${at.toUtc().millisecondsSinceEpoch ~/ 1000}, 'sms', '$merchant', 0)",
    );

    ReceiptMessage mail(
      String id,
      String from,
      String subject,
      String body,
      DateTime at,
    ) => ReceiptMessage(
      id: id,
      from: from,
      subject: subject,
      body: body,
      receivedAt: at,
    );

    setUp(() async {
      db = PulseDatabase(NativeDatabase.memory());
      await db.customStatement(
        "INSERT INTO accounts (id, type, name, last4) VALUES ('a1', 'credit_card', 'Card', '1234')",
      );
      source = InMemoryReceiptSource();
      svc = ReceiptService(
        db: db,
        source: source,
        analytics: _Sink(),
        now: () => now,
      );
    });
    tearDown(() => db.close());

    test('a renewal email and its bank charge count once '
        '(USD mail, AED charge, CLAUDE.AI descriptor)', () async {
      await tx('t1', 7345, 'CLAUDE.AI SUBSCRIPTION', DateTime(2026, 12, 11, 8));
      source.messages.addAll([
        mail(
          'm1',
          'Anthropic, PBC <invoice+statements@stripe.com>',
          'Your receipt from Anthropic, PBC #2000-1111',
          'Receipt from Anthropic, PBC\nAmount paid \$20.00\n'
              'Date paid December 10, 2026\nClaude Pro\nTotal \$20.00',
          DateTime(2026, 12, 10, 9),
        ),
        // The same payment again, as the shop's own renewal note a day
        // later: never a second receipt.
        mail(
          'm2',
          'Anthropic <no-reply@mail.anthropic.com>',
          'Your Claude Pro subscription has been renewed',
          'Your subscription has been renewed.\nAmount charged: USD 20.00',
          DateTime(2026, 12, 11, 7),
        ),
      ]);
      final r = await svc.scan();
      expect(r.matched, 1);
      expect(r.held, 0);
      final rows = await db.select(db.transactions).get();
      expect(rows, hasLength(1), reason: 'a receipt never adds a payment');
      expect(rows.single.receiptRef, 'm1');
      expect(rows.single.amountMinor, 7345);
      expect(await svc.dueForReview(), isEmpty);
    });

    test('an unmatched receipt waits in Review; nothing is added', () async {
      source.messages.add(
        mail(
          'm1',
          'Small Bakery <hello@smallbakery.example>',
          'Thank you for your purchase',
          'Total AED 22.00',
          DateTime(2026, 12, 5, 9),
        ),
      );
      final r = await svc.scan();
      expect(r.held, 1);
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await svc.waitingCount(), 1);
      final later = ReceiptService(
        db: db,
        source: source,
        analytics: _Sink(),
        now: () => now.add(const Duration(days: 6)),
      );
      final due = await later.dueForReview();
      expect(due.single.receipt.merchantName, 'Small Bakery');
      expect(due.single.receipt.mailKind, 'receipt');
    });

    test(
      'a renewal reminder goes to upcoming, not spending or Review',
      () async {
        source.messages.add(
          mail(
            'm1',
            'Netflix <info@account.netflix.com>',
            'Your membership will renew on 15 December',
            'Your plan will renew on 15 December 2026. '
                'You will be charged AED 45.00.',
            DateTime(2026, 12, 11, 9),
          ),
        );
        final r = await svc.scan();
        expect(r.upcoming, 1);
        expect(r.held, 0);
        expect(r.matched, 0);
        expect(await svc.dueForReview(), isEmpty);
        expect(await svc.waitingCount(), 0);
        final up = await svc.upcomingRenewals();
        expect(up.single.merchant, 'Netflix');
        expect(up.single.amountMinor, 4500);
        expect(up.single.dueOn, DateTime(2026, 12, 15));
      },
    );

    test(
      'a refund email matches the money coming back, never a charge',
      () async {
        await tx('t1', 1850, 'CAREEM FOOD', DateTime(2026, 12, 8, 10));
        await tx(
          't2',
          1850,
          'CAREEM FOOD',
          DateTime(2026, 12, 11, 10),
          direction: 'credit',
        );
        source.messages.add(
          mail(
            'm1',
            'Careem <no-reply@careem.com>',
            'Your refund has been processed',
            'We have processed a refund of AED 18.50 to your card.',
            DateTime(2026, 12, 10, 9),
          ),
        );
        final r = await svc.scan();
        expect(r.matched, 1);
        final rows = {
          for (final t in await db.select(db.transactions).get()) t.id: t,
        };
        expect(rows['t2']!.receiptRef, 'm1');
        expect(rows['t1']!.receiptRef, isNull);
      },
    );

    test('bank mail and sign-in codes are left alone', () async {
      source.messages.addAll([
        mail(
          'm1',
          'Emirates NBD <alerts@emiratesnbd.com>',
          'Credit Card Transaction Alert',
          'Your credit card ending 1234 was used for AED 73.50 at SHOP.',
          DateTime(2026, 12, 10, 9),
        ),
        mail(
          'm2',
          'Shop <no-reply@shop.example>',
          'Your one-time password',
          'Your OTP for the payment of AED 50.00 is 123456.',
          DateTime(2026, 12, 10, 9),
        ),
      ]);
      final r = await svc.scan();
      expect(r.ignored, 2);
      expect(r.held, 0);
      expect(await db.select(db.transactions).get(), isEmpty);
    });
  });

  group('Subscriptions from renewal emails (#511)', () {
    final today = const CalDate(2026, 12, 12);
    MailRenewal r(String m, DateTime due, {int? a, String? c}) => MailRenewal(
      merchant: m,
      dueOn: due,
      messageId: 'x',
      seenOn: DateTime(2026, 12, 11),
      amountMinor: a,
      currency: c,
    );

    test('a new shop is added as a new subscription renewing soon', () {
      final radar = withMailRenewals(const SubRadar([]), [
        r('Tesla', DateTime(2026, 12, 15), a: 3900, c: 'AED'),
      ], today: today);
      final i = radar.items.single;
      expect(i.merchant, 'Tesla');
      expect(i.amountMinor, 3900);
      expect(i.nextOn, const CalDate(2026, 12, 15));
      expect(i.flags, containsAll([SubFlag.newSub, SubFlag.renewsSoon]));
      expect(i.candidate, isNotNull, reason: 'keep or hide like any new one');
    });

    test('a known subscription takes the emailed date and amount', () {
      final base = SubRadar([
        SubItem(
          key: 'claude ai',
          merchant: 'Claude.Ai',
          cadence: 'monthly',
          amountMinor: 7345,
          nextOn: const CalDate(2027, 1, 20),
          flags: const [],
          confirmed: true,
        ),
      ]);
      final radar = withMailRenewals(base, [
        r('Anthropic', DateTime(2026, 12, 18), a: 2000, c: 'USD'),
      ], today: today);
      expect(radar.items, hasLength(1));
      expect(radar.items.single.nextOn, const CalDate(2026, 12, 18));
      expect(radar.items.single.amountMinor, closeTo(7345, 2));
      expect(radar.items.single.flags, contains(SubFlag.renewsSoon));
    });

    test('past dates and hidden subscriptions stay out', () {
      final radar = withMailRenewals(
        const SubRadar([]),
        [
          r('Tesla', DateTime(2026, 12, 1)),
          r('Netflix', DateTime(2026, 12, 20)),
        ],
        today: today,
        ignoredKeys: {'netflix'},
      );
      expect(radar.items, isEmpty);
    });

    test('stored renewals survive encode and decode', () {
      final list = upsertRenewal(
        [r('Tesla', DateTime(2026, 12, 15))],
        r('Tesla', DateTime(2027, 1, 15), a: 100, c: 'USD'),
        today: DateTime(2026, 12, 12),
      );
      final back = decodeRenewals(encodeRenewals(list));
      expect(back.single.dueOn, DateTime(2027, 1, 15));
      expect(back.single.currency, 'USD');
    });
  });
}

/// A reader that finds out which mailbox it reads on first use.
class _Lazy implements GmailReader {
  _Lazy(this._box);
  final Future<_Mailbox> Function() _box;
  @override
  Future<GmailPage> search(String query, {String? pageToken}) async =>
      (await _box()).search(query, pageToken: pageToken);
  @override
  Future<Map<String, Object?>> message(String id) async =>
      (await _box()).message(id);
}
