import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_parsers.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/statements.dart';

ReceiptMessage _msg(String from, String subject, String body) => ReceiptMessage(
  id: 'm-${from.hashCode}-${subject.hashCode}',
  from: from,
  subject: subject,
  body: body,
  receivedAt: DateTime(2026, 3, 20, 10),
);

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

class _FakeReader implements GmailReader {
  _FakeReader(this.messages);
  final Map<String, Map<String, Object?>> messages;
  String? lastQuery;
  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    lastQuery = query;
    return GmailPage(messages.keys.toList(), null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async => messages[id]!;
}

Map<String, Object?> _gmail(
  String id,
  String from,
  String subject,
  String body,
) {
  String b64(String s) => base64Url.encode(utf8.encode(s));
  return {
    'id': id,
    'internalDate': '${DateTime.utc(2026, 3, 20, 10).millisecondsSinceEpoch}',
    'payload': {
      'headers': [
        {'name': 'From', 'value': from},
        {'name': 'Subject', 'value': subject},
      ],
      'mimeType': 'text/plain',
      'body': {'data': b64(body)},
    },
  };
}

void main() {
  group('app receipt parsing (synthetic, #404)', () {
    final cases = <(String, String, String, String, int)>[
      (
        'Anthropic <invoice@anthropic.com>',
        'Your receipt from Anthropic',
        'Receipt\nAmount paid USD 20.00\nCard ending 1234',
        'Anthropic',
        2000,
      ),
      (
        'Tesla <noreply@tesla.com>',
        'Your Tesla subscription invoice',
        'Invoice total AED 59.00\nPayment successful',
        'Tesla',
        5900,
      ),
      (
        'Amazon.ae <auto-confirm@amazon.ae>',
        'Your Amazon.ae order is confirmed',
        'Order #402-1234567-1234567\nOrder total AED 149.50',
        'Amazon',
        14950,
      ),
      (
        'Netflix <info@netflix.com>',
        'Your Netflix subscription payment',
        'Subscription renewed\nAmount charged AED 56.00',
        'Netflix',
        5600,
      ),
      (
        'Apple <no_reply@email.apple.com>',
        'Your receipt from Apple',
        'Receipt\nTotal AED 21.99\nBilled to card ending 1234',
        'Apple',
        2199,
      ),
    ];
    for (final (from, subject, body, name, total) in cases) {
      test('$name receipt confirms with total', () {
        final r = parseReceipt(_msg(from, subject, body));
        expect(r.stage, ReceiptStage.confirmed);
        expect(r.merchantName, name);
        expect(r.totalMinor, total);
      });
    }

    test('a promo with a total-looking figure never confirms', () {
      final r = parseReceipt(
        _msg(
          'Netflix <info@netflix.com>',
          '50% off — sale ends tonight, shop now',
          'Total AED 28.00 with discount code SAVE50. Limited time offer.',
        ),
      );
      expect(r.stage, ReceiptStage.unknown);
    });

    test('query is narrow: known senders, receipt subjects, no promos', () {
      final q = gmailReceiptQuery(DateTime(2026, 3, 1));
      expect(q, contains('from:anthropic.com'));
      expect(q, contains('from:tesla.com'));
      expect(q, contains('subject:invoice'));
      expect(q, contains('-category:promotions'));
      expect(q, contains('after:2026/03/01'));
    });
  });

  test('Gmail-backed source reuses connections, skips inactive', () async {
    final reader = _FakeReader({
      'g1': _gmail(
        'g1',
        'Anthropic <invoice@anthropic.com>',
        'Your receipt from Anthropic',
        'Receipt\nAmount paid USD 20.00',
      ),
    });
    final src = GmailBackedReceiptSource(
      plan: () => MailAccess.plus,
      connections: () async => const [
        EmailConnection(id: 'c1', email: 'a@example.com', status: 'active'),
        EmailConnection(
          id: 'c2',
          email: 'b@example.com',
          status: 'needs_reauth',
        ),
      ],
      access: (_) async => GmailAccess(
        token: 't',
        email: 'a@example.com',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
      readerFor: (_) => reader,
    );
    final got = await src.fetch(since: DateTime(2026, 3, 1));
    expect(got, hasLength(1));
    expect(got.single.id, 'gmail:c1:g1');
    expect(reader.lastQuery, contains('from:anthropic.com'));
  });

  test('same receipt in two inboxes counts once, charge enriched once', () async {
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO accounts (id, type, name, last4) VALUES ('a1', 'credit_card', 'Card', '1234')",
    );
    final at = DateTime(2026, 3, 20, 10);
    await db.customStatement(
      'INSERT INTO transactions (id, account_id, amount_minor, direction, posted_at, source, merchant_raw, reviewed) '
      "VALUES ('t1', 'a1', 2000, 'debit', ${at.toUtc().millisecondsSinceEpoch ~/ 1000}, 'email', 'ANTHROPIC', 0)",
    );
    ReceiptMessage copy(String id) => ReceiptMessage(
      id: id,
      from: 'Anthropic <invoice@anthropic.com>',
      subject: 'Your receipt from Anthropic',
      body: 'Receipt\nAmount paid AED 20.00\nCard ending 1234',
      receivedAt: at,
    );
    final svc = ReceiptService(
      db: db,
      source: InMemoryReceiptSource([copy('gmail:c1:g1'), copy('gmail:c2:g9')]),
      analytics: _Sink(),
      now: () => DateTime(2026, 3, 22, 12),
    );
    final res = await svc.scan();
    expect(res.matched, 1);
    expect(res.held, 0);
    final rows = await db.select(db.transactions).get();
    expect(rows, hasLength(1), reason: 'receipt never creates a transaction');
    expect(rows.single.receiptRef, 'gmail:c1:g1');
    // Replay: nothing new, nothing double-counted.
    final again = await svc.scan();
    expect(again.matched, 0);
    expect(await db.select(db.transactions).get(), hasLength(1));
  });
}
