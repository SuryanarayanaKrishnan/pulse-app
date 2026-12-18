import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/receipts/receipt_booking.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_parsers.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/core/learning/global_merchant_map.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/local/statement_txns.dart';

import '../core/engine/receipts/fixture.dart';

/// A shop's receipt from ANY sender becomes a payment when no card charge
/// for it shows up (#511 follow-up: the AED 50 Salik payment on DubaiPay,
/// paid online with Apple Pay on a card that sends no alert), and a later
/// card text, tap or statement line merges into it: one payment, never two.
/// Every email here is SYNTHETIC (test/fixtures/receipts/synthetic/).
void main() {
  late PulseDatabase db;
  late InMemoryReceiptSource source;
  late IngestPipeline pipeline;
  late ReceiptService svc;
  late DateTime now;

  /// Salik paid on DubaiPay, 18 Dec 2026 16:05 on the phone's clock.
  final paidAt = DateTime(2026, 12, 18, 16, 6);

  ReceiptMessage dubaiPay({String id = 'dp-1', DateTime? at}) => loadReceipt(
    'synthetic/dubaipay_salik_receipt.html',
    at: at ?? paidAt,
    id: id,
  );

  Future<List<Map<String, Object?>>> rows() async => [
    for (final r
        in await db
            .customSelect(
              'SELECT id, account_id, amount_minor, currency, category_id, source, '
              'sources, merchant_raw, merchant_normalized, receipt_ref '
              'FROM transactions WHERE deleted_at IS NULL',
            )
            .get())
      r.data,
  ];

  setUp(() async {
    db = PulseDatabase(NativeDatabase.memory());
    await db.customStatement(
      "INSERT INTO accounts (id, type, name, institution, last4) "
      "VALUES ('a1', 'credit_card', 'Card', 'Emirates NBD', '1234')",
    );
    source = InMemoryReceiptSource();
    now = DateTime(2026, 12, 18, 16, 10);
    final map = GlobalMerchantMap.fromJson(
      jsonDecode(File('assets/merchant_map.json').readAsStringSync()),
    );
    pipeline = IngestPipeline(db, clock: () => now, globalMap: map);
    svc = ReceiptService(
      db: db,
      source: source,
      analytics: NoopAnalytics(),
      pipeline: pipeline,
      now: () => now,
    );
  });
  tearDown(() async {
    await pipeline.dispose();
    await db.close();
  });

  test('the DubaiPay notification parses: Salik, AED 50.00, 18 Dec', () {
    final r = parseReceipt(dubaiPay());
    expect(r.stage, ReceiptStage.confirmed);
    expect(r.merchantName, 'Salik');
    expect(r.totalMinor, 5000);
    expect(r.currency, 'AED');
    expect(r.when.year, 2026);
    expect(r.when.month, 12);
    expect(r.when.day, 18);
    expect(r.sure, isTrue);
    expect(r.orderId, '900100200');
    expect(receiptBookable(r), isTrue);
    // The receipt search finds it.
    final m = dubaiPay();
    expect(
      receiptQueryFinds(from: m.from, subject: m.subject, text: m.body),
      isTrue,
    );
  });

  test('a failed DubaiPay payment is never a payment', () async {
    final m = loadReceipt('synthetic/dubaipay_salik_failed.html', at: paidAt);
    final r = parseReceipt(m);
    expect(r.stage, isNot(ReceiptStage.confirmed));
    source.messages.add(m);
    now = paidAt.add(const Duration(hours: 3));
    final res = await svc.scan();
    expect(res.booked, 0);
    expect(await rows(), isEmpty);
    expect(await svc.dueForReview(), isEmpty);
  });

  test('DubaiPay receipt with no card charge: one payment after the wait, '
      'in Transport, from the receipt email', () async {
    source.messages.add(dubaiPay());
    // Four minutes after paying: still waiting for the card charge.
    var res = await svc.scan();
    expect(res.booked, 0);
    expect(res.held, 1);
    expect(await rows(), isEmpty);
    expect(await svc.dueForReview(), isEmpty);
    expect(await svc.waitingCount(), 1);

    now = paidAt.add(receiptBookAfter);
    res = await svc.scan();
    expect(res.booked, 1);
    final all = await rows();
    expect(all, hasLength(1));
    final t = all.single;
    expect(t['amount_minor'], 5000);
    expect(t['currency'], 'AED');
    expect(t['source'], TxnSource.emailReceipt.wire);
    expect(t['sources'], receiptOnlySourcesJson);
    expect(t['category_id'], 'transport');
    expect(t['receipt_ref'], 'dp-1');
    expect(await svc.waitingCount(), 0);
    expect(await svc.dueForReview(), isEmpty);

    // Scanning again, or the same email in a second mailbox, adds nothing.
    source.messages.add(dubaiPay(id: 'dp-1-copy'));
    now = now.add(const Duration(hours: 1));
    res = await svc.scan();
    expect(res.booked, 0);
    expect(await rows(), hasLength(1));
  });

  test(
    'same receipt, then a matching card text: one payment, not two',
    () async {
      source.messages.add(dubaiPay());
      now = paidAt.add(const Duration(hours: 1));
      expect((await svc.scan()).booked, 1);
      // The bank's text for it arrives late, under the gateway's name.
      final out = await pipeline.ingest(
        IngestInput(
          channel: TxnSource.sms,
          sender: 'EmiratesNBD',
          institution: 'Emirates NBD',
          receivedAt: DateTime(2026, 12, 18, 16, 5),
          fields: IngestFields(
            amountMinor: 5000,
            merchant: 'DUBAI PAY',
            last4: '1234',
            postedAt: DateTime(2026, 12, 18, 16, 5),
          ),
        ),
      );
      expect(out.status, IngestStatus.merged);
      final all = await rows();
      expect(all, hasLength(1));
      final t = all.single;
      expect(t['account_id'], 'a1', reason: 'moved onto the real card');
      expect(t['source'], 'sms');
      expect((jsonDecode(t['sources'] as String) as List).toSet(), {
        'email_receipt',
        'sms',
      });
      expect(
        t['merchant_normalized'],
        'Salik',
        reason: "the shop's name stays",
      );
      expect(t['receipt_ref'], 'dp-1');
    },
  );

  test('a card charge that came first: the receipt only enriches it', () async {
    await pipeline.ingest(
      IngestInput(
        channel: TxnSource.sms,
        institution: 'Emirates NBD',
        receivedAt: DateTime(2026, 12, 18, 16, 5),
        fields: IngestFields(
          amountMinor: 5000,
          merchant: 'SALIK RECHARGE',
          last4: '1234',
          postedAt: DateTime(2026, 12, 18, 16, 5),
        ),
      ),
    );
    source.messages.add(dubaiPay());
    now = paidAt.add(const Duration(hours: 1));
    final res = await svc.scan();
    expect(res.matched, 1);
    expect(res.booked, 0);
    final all = await rows();
    expect(all, hasLength(1));
    expect(all.single['source'], 'sms');
    expect(all.single['receipt_ref'], 'dp-1');
  });

  test('a same-amount charge under a name Pulse does not know: asked, '
      'never booked twice', () async {
    await pipeline.ingest(
      IngestInput(
        channel: TxnSource.sms,
        institution: 'Emirates NBD',
        receivedAt: DateTime(2026, 12, 18, 16, 5),
        fields: IngestFields(
          amountMinor: 5000,
          merchant: 'GOVT SVC 0042',
          last4: '1234',
          postedAt: DateTime(2026, 12, 18, 16, 5),
        ),
      ),
    );
    source.messages.add(dubaiPay());
    now = paidAt.add(const Duration(hours: 1));
    final res = await svc.scan();
    expect(res.booked, 0);
    expect(await rows(), hasLength(1));
    final due = await svc.dueForReview();
    expect(due, hasLength(1));
    expect(due.single.ask, isTrue);
    expect(due.single.ambiguousWith, hasLength(1));
  });

  test('receipt booked, then a same-amount card text under an unrelated '
      'name: kept apart for the person to decide', () async {
    source.messages.add(dubaiPay());
    now = paidAt.add(const Duration(hours: 1));
    expect((await svc.scan()).booked, 1);
    final out = await pipeline.ingest(
      IngestInput(
        channel: TxnSource.sms,
        sender: 'EmiratesNBD',
        institution: 'Emirates NBD',
        receivedAt: DateTime(2026, 12, 18, 16, 40),
        fields: IngestFields(
          amountMinor: 5000,
          merchant: 'CITY FLOWERS LLC',
          last4: '1234',
          postedAt: DateTime(2026, 12, 18, 16, 40),
        ),
      ),
    );
    expect(out.status, isNot(IngestStatus.merged));
    expect(await rows(), hasLength(2));
  });

  test('a stay booked to pay later, or a receipt shared in a chat, is never '
      'booked by itself', () {
    final payLater = parseReceipt(
      ReceiptMessage(
        id: 'pl',
        from: 'Hotels <bookings@example-travel.test>',
        subject: 'Your reservation is booked (pay later)',
        body:
            'Your hotel is booked. Booking 1001\nSample Hotel\n'
            'Total: AED 812.40, due at the property\n'
            'Nothing has been charged. You will pay the hotel directly.',
        receivedAt: DateTime(2026, 12, 1, 9),
      ),
    );
    expect(receiptBookable(payLater), isFalse);
    final relayed = parseReceipt(
      ReceiptMessage(
        id: 'rl',
        from: 'Google Chat <chat-noreply@google.com>',
        subject: 'Sam mentioned you in Flat chat',
        body:
            'Sam in Flat chat:\n"here is the receipt, your share is 20.50\n'
            'Order 1002 - Sample Grill\nTotal paid AED 61.50"\n'
            "You're receiving this because you were mentioned.",
        receivedAt: DateTime(2026, 12, 1, 21),
      ),
    );
    expect(receiptBookable(relayed), isFalse);
  });

  test('receipt first, then the statement line: one payment', () async {
    source.messages.add(dubaiPay());
    now = paidAt.add(const Duration(hours: 1));
    expect((await svc.scan()).booked, 1);
    final parsed = ParsedStatement(StatementKind.creditCard)
      ..last4 = '1234'
      ..institution = 'Emirates NBD'
      ..lines.add(
        StatementLine(
          postedOn: const CalDate(2026, 12, 19),
          description: 'DUBAI PAY DUBAI ARE',
          amountMinor: 5000,
          direction: Direction.debit,
        ),
      );
    await db
        .into(db.statements)
        .insert(const StatementsCompanion(id: Value('st1')));
    final r = await importStatementTransactions(
      db,
      pipeline,
      statementId: 'st1',
      parsed: parsed,
    );
    expect(r.merged, 1);
    expect(r.created, 0);
    final all = await rows();
    expect(all, hasLength(1));
    expect(all.single['account_id'], 'a1');
    expect(all.single['source'], 'statement');
    expect((jsonDecode(all.single['sources'] as String) as List).toSet(), {
      'email_receipt',
      'statement',
    });
  });

  test('Anthropic renewal receipt (USD, via Stripe): one payment, in the '
      'category the merchant map gives its card charge', () async {
    final m = loadReceipt(
      'synthetic/stripe_subscription_receipt.txt',
      at: DateTime(2026, 12, 10, 9, 30),
      id: 'an-1',
    );
    final r = parseReceipt(m);
    expect(r.merchantName, 'Anthropic');
    expect(r.mailKind, 'subscription_renewal');
    expect(r.sure, isTrue);
    source.messages.add(m);
    now = DateTime(2026, 12, 10, 12);
    final res = await svc.scan();
    expect(res.booked, 1);
    final t = (await rows()).single;
    expect(t['amount_minor'], 2100);
    expect(t['currency'], 'USD');
    // The same category the card's "CLAUDE.AI" line gets: Fixed expenses,
    // which Activity shows under Bills.
    expect(t['category_id'], 'fixed_expenses');
    expect(t['source'], 'email_receipt');

    // The card's AED charge for it arrives later: the same payment.
    final out = await pipeline.ingest(
      IngestInput(
        channel: TxnSource.email,
        institution: 'Emirates NBD',
        receivedAt: DateTime(2026, 12, 11, 8),
        fields: IngestFields(
          amountMinor: 7840,
          merchant: 'CLAUDE.AI SUBSCRIPTION',
          last4: '4242',
          postedAt: DateTime(2026, 12, 11, 8),
        ),
      ),
    );
    expect(out.status, IngestStatus.merged);
    final after = await rows();
    expect(after, hasLength(1));
    expect(after.single['amount_minor'], 7840);
    expect(after.single['currency'], 'AED');
  });

  test('a promotional email never becomes a payment', () async {
    source.messages.add(
      loadReceipt('synthetic/talabat_promo.txt', at: paidAt, id: 'promo'),
    );
    now = paidAt.add(const Duration(hours: 3));
    final res = await svc.scan();
    expect(res.booked, 0);
    expect(await rows(), isEmpty);
    expect(await svc.dueForReview(), isEmpty);
  });

  test('two Salik top-ups a day apart stay two payments', () async {
    source.messages.add(dubaiPay());
    now = paidAt.add(const Duration(hours: 1));
    expect((await svc.scan()).booked, 1);
    final next = loadReceipt(
      'synthetic/dubaipay_salik_receipt.html',
      at: paidAt.add(const Duration(days: 1)),
      id: 'dp-2',
    );
    // A different payment: its own transaction number.
    source.messages.add(
      ReceiptMessage(
        id: next.id,
        from: next.from,
        subject: next.subject.replaceAll('900100200', '900100777'),
        body: next.body.replaceAll('900100200', '900100777'),
        receivedAt: next.receivedAt,
        isHtml: true,
      ),
    );
    now = paidAt.add(const Duration(days: 1, hours: 1));
    expect((await svc.scan()).booked, 1);
    expect(await rows(), hasLength(2));
  });

  test(
    'an unsure receipt is asked about: Add books it, Not mine drops it',
    () async {
      // The generic layout with no detector-read total: not sure.
      final m = ReceiptMessage(
        id: 'gen-1',
        from: 'Example Shop <orders@exampleshop.example>',
        subject: 'Receipt for your order',
        body:
            'Order #ES-5511\nSubtotal AED 100.00\nShipping AED 10.00\n'
            'Total AED 110.00\nPaid with card ending 4321',
        receivedAt: paidAt,
      );
      final r = parseReceipt(m);
      source.messages.add(m);
      now = paidAt.add(const Duration(hours: 1));
      final res = await svc.scan();
      if (r.sure == true) {
        // The detector was sure of it after all: booked, nothing to ask.
        expect(res.booked, 1);
        return;
      }
      expect(res.booked, 0);
      final due = await svc.dueForReview();
      expect(due, hasLength(1));
      expect(due.single.ask, isTrue);
      expect(await svc.addHeld('gen-1'), isTrue);
      final t = (await rows()).single;
      expect(t['amount_minor'], 11000);
      expect(t['source'], 'email_receipt');
      expect(await svc.dueForReview(), isEmpty);
    },
  );

  test(
    'a held receipt from before is read again and booked when sure',
    () async {
      // Held by an older build: no "sure" recorded.
      final old = parseReceipt(dubaiPay());
      final legacy = ParsedReceipt.fromJson({...old.toJson()}..remove('sure'));
      expect(legacy.sure, isNull);
      await db.putSetting(
        ReceiptService.inboxKey,
        jsonEncode({
          'held': [
            {
              'r': legacy.toJson(),
              'seen': paidAt.toUtc().toIso8601String(),
              'amb': <String>[],
            },
          ],
          'done': <String>[],
        }),
      );
      source.messages.add(dubaiPay());
      now = paidAt.add(const Duration(hours: 2));
      expect((await svc.scan()).booked, 1);
      expect(await rows(), hasLength(1));
    },
  );
}
