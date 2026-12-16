/// Where receipt emails come from. Pure Dart; no tokens are kept in code.
library;

import 'receipt_models.dart';

/// Read-only access to receipt emails.
abstract class ReceiptSource {
  /// True when this source can run (OAuth client configured and signed in).
  bool get isConfigured;

  /// Messages received at or after [since], newest last.
  Future<List<ReceiptMessage>> fetch({required DateTime since});
}

/// Test and demo source.
class InMemoryReceiptSource implements ReceiptSource {
  InMemoryReceiptSource([List<ReceiptMessage>? messages])
    : messages = messages ?? [];
  final List<ReceiptMessage> messages;
  @override
  bool get isConfigured => true;
  @override
  Future<List<ReceiptMessage>> fetch({required DateTime since}) async => [
    for (final m in messages)
      if (!m.receivedAt.isBefore(since)) m,
  ];
}

/// The only Gmail permission ever requested: read-only.
const gmailReadOnlyScope = 'https://www.googleapis.com/auth/gmail.readonly';

/// Payment processors that send receipts on behalf of the business that
/// charged (#494): a subscription billed through Stripe arrives from
/// `…@stripe.com` with the business's name as the sender name ("Anthropic,
/// PBC"), not from the business's own domain. The parser names the
/// merchant from that sender name, never "Stripe".
const receiptProcessorDomains = [
  'stripe.com',
  'paddle.com',
  'lemonsqueezy.com',
  'fastspring.com',
];

/// Known app/subscription/marketplace receipt senders (#404), plus the
/// payment processors above. Narrow on purpose: a connected inbox is
/// searched for these senders with receipt-like subjects only, never read
/// wholesale. Banks are not here; bank emails have their own search.
const receiptSenderDomains = [
  'noon.com',
  'talabat.com',
  'careem.com',
  'amazon.ae',
  'amazon.com',
  'anthropic.com',
  'openai.com',
  'netflix.com',
  'spotify.com',
  'apple.com',
  'tesla.com',
  'google.com',
  'microsoft.com',
  'adobe.com',
  'youtube.com',
  'paypal.com',
  'deliveroo.ae',
  'deliveroo.com',
  ...receiptProcessorDomains,
];

/// Bumped whenever [gmailReceiptQuery] starts finding mail it used to miss,
/// so the next scan looks back the full first-scan window once instead of
/// only the last fortnight (#494).
const receiptQueryVersion = 2;

/// Narrow search: known receipt senders, receipt-like subjects, recent only.
/// Nothing else in the mailbox is listed or read.
///
/// Mail with a PDF attached is NOT left out (#494): Stripe, Paddle and most
/// subscription billers attach the receipt or invoice as a PDF alongside the
/// email text, so leaving PDFs out dropped exactly those receipts. Only the
/// email's own text is read; attachments are never downloaded
/// (`bankEmailFromGmail` skips every part that has a file name).
String gmailReceiptQuery(DateTime since) {
  final d =
      '${since.year}/${since.month.toString().padLeft(2, '0')}/${since.day.toString().padLeft(2, '0')}';
  final from = receiptSenderDomains.map((x) => 'from:$x').join(' OR ');
  return '($from) '
      '(subject:order OR subject:receipt OR subject:shipment OR '
      'subject:invoice OR subject:subscription OR subject:payment OR '
      'subject:renewal) '
      'after:$d -category:promotions';
}

/// Legacy stub, superseded by GmailBackedReceiptSource
/// (lib/data/local/gmail_receipt_source.dart), which reuses the existing
/// Gmail connection/token (#404) — no second OAuth client is needed.
class GmailReceiptSource implements ReceiptSource {
  const GmailReceiptSource({this.oauthClientId});

  /// Supplied at build time by the owner (`--dart-define`), never committed.
  final String? oauthClientId;

  static const clientIdFromEnvironment = String.fromEnvironment(
    'GMAIL_OAUTH_CLIENT_ID',
  );

  static GmailReceiptSource fromEnvironment() => GmailReceiptSource(
    oauthClientId: clientIdFromEnvironment.isEmpty
        ? null
        : clientIdFromEnvironment,
  );

  /// Even with a client id the sign-in and fetch calls are not written yet.
  @override
  bool get isConfigured => false;

  @override
  Future<List<ReceiptMessage>> fetch({required DateTime since}) async {
    throw UnsupportedError(
      'Gmail receipts are not configured. See docs/RECEIPTS.md.',
    );
  }
}
