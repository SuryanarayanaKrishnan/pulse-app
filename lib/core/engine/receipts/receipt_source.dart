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
/// only the last fortnight (#494; 3 for the any-sender search, #511).
const receiptQueryVersion = 3;

/// Subject words that mark transaction mail from ANY sender (#511): receipts,
/// orders, invoices, renewals and renewal reminders, refunds, bookings, plus
/// the Arabic words for receipt, invoice, order, payment, renewal,
/// subscription and refund. Gmail matches whole words, so each form a
/// subject uses is listed.
const receiptSubjectWords = [
  'receipt',
  'receipts',
  'invoice',
  'order',
  'payment',
  'charged',
  'renew',
  'renewal',
  'renewed',
  'renewing',
  'renews',
  'subscription',
  'billing',
  'bill',
  'refund',
  'refunded',
  'booking',
  'reservation',
  'purchase',
  'membership',
  'trial',
  'trip',
  'ride',
  'recharge',
  'confirmed',
  'confirmation',
  'tickets',
  'statement',
  'إيصال',
  'فاتورة',
  'طلب',
  'الدفع',
  'تجديد',
  'اشتراك',
  'استرداد',
  'حجز',
];

/// Phrases matched anywhere in a message (Gmail searches the text), for
/// receipts whose subject says only "Thank you".
const receiptPhrases = [
  'thank you for your purchase',
  'thanks for your purchase',
  'thank you for your order',
  'thanks for your order',
  'booking confirmation',
  'payment confirmation',
  'has been renewed',
  'will renew on',
];

/// Sign-in and security mail is never read, whatever its subject says.
const receiptExcludedSubjects = [
  'otp',
  '"one-time password"',
  '"verification code"',
  '"security code"',
  'password',
  'passcode',
  '"sign in"',
  '"sign-in"',
  '"log in"',
  'login',
];

String _gmailDate(DateTime d) =>
    '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

/// The receipt search for one mailbox: transaction-like mail from ANY
/// sender (#511), recent only. Gmail's Promotions and Social tabs and
/// sign-in mail are left out; nothing else in the mailbox is listed or read.
/// The known senders keep their broader subject words ("shipment").
///
/// Mail with a PDF attached is NOT left out (#494): Stripe, Paddle and most
/// subscription billers attach the receipt or invoice as a PDF alongside the
/// email text. Only the email's own text is read; attachments are never
/// downloaded (`bankEmailFromGmail` skips every part that has a file name).
/// Bank mail that also matches is recognised by the detector and left to
/// the bank-email fill.
String gmailReceiptQuery(DateTime since) {
  final from = receiptSenderDomains.map((x) => 'from:$x').join(' OR ');
  final known =
      '($from) '
      '(subject:order OR subject:receipt OR subject:shipment OR '
      'subject:invoice OR subject:subscription OR subject:payment OR '
      'subject:renewal)';
  final subjects = receiptSubjectWords.map((w) => 'subject:$w').join(' OR ');
  final phrases = receiptPhrases.map((p) => '"$p"').join(' OR ');
  final noSignIn = receiptExcludedSubjects.map((w) => '-subject:$w').join(' ');
  return '(($known) OR $subjects OR $phrases) '
      'after:${_gmailDate(since)} -category:promotions -category:social '
      '$noSignIn';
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

/// Whether [gmailReceiptQuery] would find an email with this sender,
/// subject and text (Gmail tabs aside): a whole-word subject word or a
/// phrase in the text, or a known sender with a receipt-like subject, and
/// no sign-in word in the subject. Used by tests and the corpus score to
/// check the search and the detector together.
bool receiptQueryFinds({
  required String from,
  required String subject,
  required String text,
}) {
  final subj = subject.toLowerCase();
  final words = subj
      .split(RegExp(r'[^a-z0-9؀-ۿ]+'))
      .where((w) => w.isNotEmpty)
      .toSet();
  bool hasPhrase(String hay, String p) =>
      RegExp('(^|[^a-z0-9])${RegExp.escape(p)}(\$|[^a-z0-9])').hasMatch(hay);
  for (final x in receiptExcludedSubjects) {
    final p = x.replaceAll('"', '');
    if (p.contains(' ') || p.contains('-')
        ? hasPhrase(subj, p)
        : words.contains(p)) {
      return false;
    }
  }
  if (receiptSubjectWords.any(words.contains)) return true;
  final body = '$subj\n${text.toLowerCase()}';
  if (receiptPhrases.any((p) => hasPhrase(body, p))) return true;
  final at = from.lastIndexOf('@');
  final domain = at < 0
      ? ''
      : from.substring(at + 1).replaceAll('>', '').trim().toLowerCase();
  final known = receiptSenderDomains.any(
    (d) => domain == d || domain.endsWith('.$d'),
  );
  return known &&
      [
        'order',
        'receipt',
        'shipment',
        'invoice',
        'subscription',
        'payment',
        'renewal',
      ].any(words.contains);
}
