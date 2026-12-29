// Subscription receipts sent by a payment processor (#494). Every message
// here is SYNTHETIC: made-up account, receipt and invoice numbers and
// amounts, shaped like a receipt a business billed through Stripe sends.
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/merchants.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_parsers.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/core/engine/recurring.dart' as rec;
import 'package:pulse/core/engine/subscriptions.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/statements.dart';

import '../core/engine/receipts/fixture.dart';

const _from =
    'Anthropic, PBC <invoice+statements+acct_0SYNTHETIC000000@stripe.com>';
const _subject = 'Your receipt from Anthropic, PBC #9999-0001';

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

/// Answers a search only when the query would find the message the way
/// Gmail does for these operators: the sender's domain is listed, and a
/// "-filename:pdf" in the query hides mail that carries a PDF.
class _GmailLike implements GmailReader {
  _GmailLike(this.messages);
  final Map<String, Map<String, Object?>> messages;
  final reads = <String>[];
  String? lastQuery;

  static bool _hasPdf(Object? part) {
    if (part is! Map) return false;
    if ('${part['filename'] ?? ''}'.toLowerCase().endsWith('.pdf')) {
      return true;
    }
    return ((part['parts'] as List?) ?? const []).any(_hasPdf);
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    lastQuery = query;
    final ids = <String>[];
    for (final MapEntry(:key, :value) in messages.entries) {
      final payload = value['payload']! as Map;
      final from = [
        for (final h in payload['headers']! as List)
          if ((h as Map)['name'] == 'From') '${h['value']}',
      ].join().toLowerCase();
      final domain = from.split('@').last.replaceAll('>', '').trim();
      final listed = RegExp(r'from:([a-z0-9.-]+)')
          .allMatches(query)
          .map((m) => m.group(1)!)
          .any((d) => domain == d || domain.endsWith('.$d'));
      if (!listed) continue;
      if (query.contains('-filename:pdf') && _hasPdf(payload)) continue;
      ids.add(key);
    }
    return GmailPage(ids, null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async {
    reads.add(id);
    return messages[id]!;
  }
}

String _b64(String s) => base64Url.encode(utf8.encode(s));

/// A Stripe-style message: plain text, HTML and two PDF attachments (only
/// referenced by attachment id, as Gmail's `format=full` returns them).
Map<String, Object?> _stripeGmail(String id, DateTime at) {
  final plain = loadReceipt('synthetic/stripe_subscription_receipt.txt').body;
  final html = loadReceipt('synthetic/stripe_subscription_receipt.html').body;
  return {
    'id': id,
    'internalDate': '${at.toUtc().millisecondsSinceEpoch}',
    'payload': {
      'headers': [
        {'name': 'From', 'value': _from},
        {'name': 'Subject', 'value': _subject},
      ],
      'mimeType': 'multipart/mixed',
      'body': {'size': 0},
      'parts': [
        {
          'mimeType': 'multipart/alternative',
          'filename': '',
          'body': {'size': 0},
          'parts': [
            {
              'mimeType': 'text/plain',
              'filename': '',
              'body': {'data': _b64(plain)},
            },
            {
              'mimeType': 'text/html',
              'filename': '',
              'body': {'data': _b64(html)},
            },
          ],
        },
        {
          'mimeType': 'application/pdf',
          'filename': 'Invoice-SYNTH000-0001.pdf',
          'body': {'attachmentId': 'att-1', 'size': 31000},
        },
        {
          'mimeType': 'application/pdf',
          'filename': 'Receipt-9999-0001.pdf',
          'body': {'attachmentId': 'att-2', 'size': 30000},
        },
      ],
    },
  };
}

Future<GmailBackedReceiptSource> _source(_GmailLike reader) async =>
    GmailBackedReceiptSource(
      plan: () => MailAccess.plus,
      connections: () async => const [
        EmailConnection(id: 'c1', email: 'a@example.com', status: 'active'),
      ],
      access: (_) async => GmailAccess(
        token: 't',
        email: 'a@example.com',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
      readerFor: (_) => reader,
    );

void main() {
  group('receipt search (#494)', () {
    test('finds receipts with a PDF attached and from payment processors', () {
      final q = gmailReceiptQuery(DateTime(2026, 12, 1));
      expect(q, isNot(contains('filename:pdf')));
      for (final d in ['stripe.com', 'paddle.com', 'lemonsqueezy.com']) {
        expect(q, contains('from:$d'));
      }
      // Still narrow: receipt subjects only, promotions left out.
      expect(q, contains('subject:receipt'));
      expect(q, contains('-category:promotions'));
      expect(q, contains('after:2026/12/01'));
    });

    test('never asks for a bank: bank mail has its own search', () {
      final q = gmailReceiptQuery(DateTime(2026, 12, 1));
      for (final d in bankEmailDomains()) {
        expect(q, isNot(contains('from:$d ')), reason: d);
        expect(q, isNot(contains('from:$d)')), reason: d);
      }
    });

    test(
      'a Stripe-sent receipt is found and read from its text only',
      () async {
        final reader = _GmailLike({
          'g1': _stripeGmail('g1', DateTime.utc(2026, 12, 10, 9)),
        });
        final got = await (await _source(reader))
            .fetch(since: DateTime(2026, 12, 1));
        expect(got, hasLength(1));
        expect(reader.reads, ['g1']);
        final m = got.single;
        expect(m.id, 'gmail:c1:g1');
        expect(m.from, _from);
        expect(m.body, contains(r'Amount paid $21.00'));
        expect(m.body, isNot(contains('att-1')));
        final r = parseReceipt(m);
        expect(r.stage, ReceiptStage.confirmed);
        expect(r.merchantName, 'Anthropic');
        expect(r.totalMinor, 2100);
        expect(r.currency, 'USD');
      },
    );

    test('the old search (PDFs left out) missed it', () async {
      final reader = _GmailLike({
        'g1': _stripeGmail('g1', DateTime.utc(2026, 12, 10, 9)),
      });
      final old = (await reader.search(
        '${gmailReceiptQuery(DateTime(2026, 12, 1))} -filename:pdf',
      )).ids;
      expect(old, isEmpty);
    });
  });

  group('Stripe-sent receipt parsing (#494)', () {
    for (final f in ['txt', 'html']) {
      test('$f: merchant, amount, currency, card and date', () {
        final r = parseReceipt(
          loadReceipt(
            'synthetic/stripe_subscription_receipt.$f',
            from: _from,
            subject: _subject,
          ),
        );
        expect(r.stage, ReceiptStage.confirmed);
        expect(r.kind, MerchantKind.other);
        expect(r.merchantName, 'Anthropic', reason: 'never "Stripe"');
        expect(r.totalMinor, 2100, reason: 'tax included, not the subtotal');
        expect(r.subtotalMinor, 2000);
        expect(r.currency, 'USD');
        expect(r.cardLast4, '4242');
        expect(r.when, DateTime(2026, 12, 10, 12));
      });
    }

    test('sender name missing: the subject names the business', () {
      expect(
        receiptMerchantName(
          'Stripe <receipts+acct_0SYNTH@stripe.com>',
          'Your receipt from Example Studio Ltd #1000-2000',
        ),
        'Example Studio',
      );
      expect(
        receiptMerchantName('receipts@stripe.com', 'Your Stripe invoice'),
        'Stripe',
      );
    });

    test('a brand anywhere in the sender domain wins', () {
      expect(
        receiptMerchantName(
          'Billing <invoice@mail.anthropic.com>',
          'Your receipt',
        ),
        'Anthropic',
      );
      expect(
        receiptMerchantName('OpenAI, L.L.C. <x@stripe.com>', 'Receipt'),
        'OpenAI',
      );
      expect(
        receiptMerchantName('Paddle <help@paddle.com>', 'Your receipt'),
        'Paddle',
      );
    });

    test('symbols read as their currency', () {
      ParsedReceipt p(String total) => parseReceipt(
        ReceiptMessage(
          id: 'x',
          from: 'Example Co <billing@example.com>',
          subject: 'Your receipt',
          body: 'Receipt\nTotal $total',
          receivedAt: DateTime(2026, 12, 10),
        ),
      );
      expect(p(r'$9.99').currency, 'USD');
      expect(p(r'US$9.99').currency, 'USD');
      expect(p('€9.99').currency, 'EUR');
      expect(p('£9.99').currency, 'GBP');
      expect(p('£9.99').totalMinor, 999);
      expect(p('AED 36.70').currency, 'AED');
    });
  });

  group('linked to the card charge and shown as a subscription (#494)', () {
    late PulseDatabase db;
    setUp(() async {
      db = PulseDatabase(NativeDatabase.memory());
      await db.customStatement(
        "INSERT INTO accounts (id, type, name, last4) VALUES ('a1', 'credit_card', 'Card', '4242')",
      );
      // The bank booked the USD 21.00 receipt as AED 78.28 (spot plus a
      // typical foreign-currency markup), under the bank's own text.
      final at = DateTime(2026, 12, 10, 15);
      await db.customStatement(
        'INSERT INTO transactions (id, account_id, amount_minor, currency, direction, posted_at, source, merchant_raw, merchant_normalized, reviewed) '
        "VALUES ('t1', 'a1', 7828, 'AED', 'debit', ${at.toUtc().millisecondsSinceEpoch ~/ 1000}, 'sms', 'CLAUDE.AI SUBSCRIPTION', "
        "'${normalizeMerchant('CLAUDE.AI SUBSCRIPTION')}', 0)",
      );
    });
    tearDown(() => db.close());

    ReceiptService svc(DateTime now) => ReceiptService(
      db: db,
      source: InMemoryReceiptSource([
        loadReceipt(
          'synthetic/stripe_subscription_receipt.txt',
          id: 'gmail:c1:g1',
          at: DateTime(2026, 12, 10, 9),
        ),
      ]),
      analytics: _Sink(),
      now: () => now,
    );

    test('an older receipt is found after the search widened', () async {
      // The phone already scanned with the old search five days ago, so a
      // normal scan would look back only a fortnight.
      await db.putSetting(
        ReceiptService.lastScanKey,
        DateTime(2027, 1, 20).toUtc().toIso8601String(),
      );
      final res = await svc(DateTime(2027, 1, 25, 12)).scan();
      expect(res.matched, 1);
      final rows = await db.select(db.transactions).get();
      expect(rows, hasLength(1), reason: 'a receipt never adds a payment');
      expect(rows.single.receiptRef, 'gmail:c1:g1');
      expect(rows.single.amountMinor, 7828, reason: 'bank amount kept');
      expect(
        await db.setting(ReceiptService.queryVersionKey),
        '$receiptQueryVersion',
      );
    });

    test('once on the new search, scans look back a fortnight again', () async {
      await db.putSetting(
        ReceiptService.lastScanKey,
        DateTime(2027, 1, 20).toUtc().toIso8601String(),
      );
      await db.putSetting(
        ReceiptService.queryVersionKey,
        '$receiptQueryVersion',
      );
      final res = await svc(DateTime(2027, 1, 25, 12)).scan();
      expect(res.matched, 0);
      expect(res.held, 0);
    });

    test('the charge shows as a subscription from its first month', () {
      final name = normalizeMerchant('CLAUDE.AI SUBSCRIPTION')!;
      expect(name, 'Anthropic');
      final key = merchantKey(name)!;
      expect(rec.isSubscriptionMerchant(key), isTrue);
      final found = detectCandidates(
        [rec.Charge(const CalDate(2026, 12, 10), 7828, name, key)],
        const CalDate(2026, 12, 16),
        seriesKeys: const {},
      );
      expect(found, hasLength(1));
      expect(found.single.merchant, 'Anthropic');
      expect(found.single.cadence, 'monthly');
      expect(found.single.nextOn, const CalDate(2027, 1, 10));
    });
  });
}
