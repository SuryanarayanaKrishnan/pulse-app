/// Transaction-mail detector (#511): decides what an email from ANY sender
/// says happened with money, and pulls out who, how much and when.
///
/// Pure, deterministic Dart: rules only, no network, no model. It sees the
/// sender, the subject and the email's own text (HTML is stripped first);
/// attachments are never part of it. Nothing it reads is stored: callers
/// keep the extracted fields and drop the body.
///
/// Kinds:
///  * receipt, order, invoice, subscription renewal: money that left (or is
///    leaving) for a purchase. These are matched to the card charge, never
///    booked on their own.
///  * renewal reminder: a charge that WILL happen (renews on, trial ends,
///    payment due). Feeds Bills and Subscriptions, never spending.
///  * refund: money coming back.
///  * bank alert and statement: the bank's own mail, read by the bank path.
///  * not a transaction: promotions, newsletters, sign-in codes, shipping
///    updates, failed payments.
library;

import 'bank_email.dart' show bankEmailDomains;
import 'receipts/receipt_parsers.dart' show htmlToLines;

enum MailKind {
  receipt('receipt'),
  order('order'),
  invoice('invoice'),
  subscriptionRenewal('subscription_renewal'),
  renewalReminder('renewal_reminder'),
  refund('refund'),
  bankAlert('bank_alert'),
  statement('statement'),
  notTransaction('not_transaction');

  const MailKind(this.wire);

  /// snake_case name used in stored data and in the test set.
  final String wire;

  static MailKind? fromWire(String? s) {
    for (final k in values) {
      if (k.wire == s || k.name == s) return k;
    }
    return null;
  }

  /// Money that left for a purchase (matched to the card charge).
  bool get isSpend =>
      this == receipt ||
      this == order ||
      this == invoice ||
      this == subscriptionRenewal;
}

/// What [detectMail] found. Amount is the total charged (or to be charged,
/// for a reminder, or refunded, for a refund), in minor units; null when the
/// email shows none. It is never guessed from an unrelated figure.
class MailDetection {
  const MailDetection({
    required this.kind,
    required this.merchant,
    required this.date,
    this.amountMinor,
    this.currency,
    this.dueDate,
    this.dateFound = false,
    this.paid = false,
    this.upcoming = false,
    this.reason = '',
  });

  final MailKind kind;

  /// Shop name ("Anthropic", "Tesla"), never a payment processor or "noreply".
  final String merchant;
  final int? amountMinor;

  /// ISO code ("AED", "USD"); null when no amount was found.
  final String? currency;

  /// When it happened: the date the email states, or the day it arrived.
  final DateTime date;

  /// For a renewal reminder, an unpaid invoice or a statement: when the
  /// payment is due.
  final DateTime? dueDate;

  /// True when [date] was read from the email, not the day it arrived.
  final bool dateFound;

  /// The email itself says the money was paid ("Amount paid", "Payment
  /// successful", "Thank you for your payment"), not only that it is owed.
  /// An invoice without it may still be a bill to pay.
  final bool paid;

  /// The email also speaks of a charge still to come ("will renew on",
  /// "upcoming payment", "due on"), so it may be a reminder rather than a
  /// receipt.
  final bool upcoming;

  /// Which rule decided the kind (for tests and debugging only).
  final String reason;

  bool get isTransaction => kind != MailKind.notTransaction;
}

// ---- text preparation ---------------------------------------------------------

const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';
const _persianDigits = '۰۱۲۳۴۵۶۷۸۹';

String _asciiDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    var i = _arabicDigits.indexOf(ch);
    if (i < 0) i = _persianDigits.indexOf(ch);
    if (i >= 0) {
      b.write(i);
    } else if (ch == '٫') {
      b.write('.');
    } else if (ch == '٬') {
      b.write(',');
    } else {
      b.write(ch);
    }
  }
  return b.toString();
}

bool _looksHtml(String body) => RegExp(
  r'<(html|body|div|table|p|br|span|td)\b',
  caseSensitive: false,
).hasMatch(body);

/// Struck-through figures ("was AED 99") are old prices, never the charge.
final _struckRe = RegExp(
  r'<(s|del|strike)\b[^>]*>.*?</\1\s*>|'
  r'<(span|td|div|p)\b[^>]*line-through[^>]*>[^<]*</\2\s*>',
  caseSensitive: false,
  dotAll: true,
);

List<String> _textLines(String body, bool isHtml) {
  final raw = isHtml || _looksHtml(body)
      // One line per table row ("Total | AED 46.85"), so a label and its
      // figure stay together.
      ? htmlToLines(
          body
              .replaceAll(_struckRe, ' ')
              .replaceAll(RegExp(r'</t[dh]\s*>', caseSensitive: false), ' '),
        )
      : body.split(RegExp(r'\r?\n'));
  return [
    for (final l in raw)
      if (l.trim().isNotEmpty)
        _asciiDigits(l.replaceAll(RegExp(r'\s+'), ' ').trim()),
  ];
}

/// Where the email's own message ends and its footer starts: links to
/// manage a subscription, refund policies and legal text say nothing about
/// what this email is.
final _footerRe = RegExp(
  r'unsubscribe|privacy policy|terms of (service|use)|terms and conditions|'
  r'you are receiving this|you received this|this email was sent to|'
  r'manage (your )?(email|notification|communication) preferences|'
  r'©|\(c\) \d{4}|copyright|all rights reserved|'
  r'if you have any questions|need help\?|contact (us|support)|'
  r'please do not reply|do not reply to this',
  caseSensitive: false,
);

String _headOf(List<String> lines) {
  final out = <String>[];
  var chars = 0;
  for (final l in lines) {
    if (chars > 60 && _footerRe.hasMatch(l)) break;
    out.add(l);
    chars += l.length;
  }
  return out.join('\n');
}

// ---- sender -------------------------------------------------------------------

class _Sender {
  _Sender(this.display, this.address, this.domain);
  final String display;
  final String address;
  final String domain;

  List<String> get labels => domain.isEmpty ? const [] : domain.split('.');

  /// "anthropic.com" from "mail.anthropic.com", "example.co.uk" stays whole.
  String get registrable {
    final l = labels;
    if (l.length < 2) return domain;
    final twoPart = l.length >= 3 && _secondLevel.contains(l[l.length - 2]);
    return l.sublist(l.length - (twoPart ? 3 : 2)).join('.');
  }

  /// The brand label of the domain ("anthropic").
  String get brandLabel {
    final r = registrable.split('.');
    return r.isEmpty ? '' : r.first;
  }
}

const _secondLevel = {'co', 'com', 'org', 'net', 'ac', 'gov', 'ne', 'or'};

_Sender _parseFrom(String from) {
  final f = from.trim();
  final addrM = RegExp(r'<([^>]+)>').firstMatch(f);
  var address = (addrM?.group(1) ?? f).trim();
  if (!address.contains('@')) {
    final m = RegExp(r'[\w.+-]+@[\w.-]+').firstMatch(f);
    address = m?.group(0) ?? '';
  }
  var display = addrM == null ? '' : f.substring(0, addrM.start).trim();
  display = display.replaceAll(RegExp(r'^"+|"+$'), '').trim();
  if (display.contains('@')) display = '';
  final at = address.lastIndexOf('@');
  final domain = at < 0 ? '' : address.substring(at + 1).toLowerCase().trim();
  return _Sender(display, address.toLowerCase(), domain);
}

/// Payment processors and platforms that send receipts on behalf of the
/// business that charged. Mail from these is named after that business.
const mailProcessorDomains = {
  'stripe.com',
  'paddle.com',
  'paddle.net',
  'lemonsqueezy.com',
  'fastspring.com',
  'chargebee.com',
  'recurly.com',
  'braintreegateway.com',
  'braintreepayments.com',
  'paypal.com',
  'paypal.ae',
  '2checkout.com',
  'verifone.com',
  'gumroad.com',
  'squareup.com',
  'square.com',
  'shopifyemail.com',
  'checkout.com',
  'tap.company',
  'telr.com',
  'payfort.com',
  'paytabs.com',
  'zoho.com',
  'invoice2go.com',
  'xero.com',
  'quickbooks.com',
  'intuit.com',
  'freshbooks.com',
  'wave.com',
  'waveapps.com',
};

const _processorNames = {
  'stripe',
  'paddle',
  'lemon squeezy',
  'lemonsqueezy',
  'fastspring',
  'chargebee',
  'recurly',
  'braintree',
  'paypal',
  '2checkout',
  'verifone',
  'gumroad',
  'square',
  'shopify',
  'checkout.com',
  'tap',
  'tap payments',
  'telr',
  'payfort',
  'paytabs',
  'zoho',
  'zoho invoice',
  'zoho billing',
  'invoice2go',
  'xero',
  'quickbooks',
  'intuit',
  'intuit quickbooks',
  'freshbooks',
  'wave',
};

/// Brand spellings for domain labels that do not title-case well.
const _brandSpelling = {
  'anthropic': 'Anthropic',
  'claude': 'Anthropic',
  'openai': 'OpenAI',
  'chatgpt': 'OpenAI',
  'youtube': 'YouTube',
  'paypal': 'PayPal',
  'icloud': 'iCloud',
  'noon': 'noon',
  'linkedin': 'LinkedIn',
  'github': 'GitHub',
  'dewa': 'DEWA',
  'du': 'du',
  'etisalat': 'e&',
  'eand': 'e&',
  'americanexpress': 'American Express',
  'amex': 'American Express',
  'amazonwebservices': 'AWS',
  'googleplay': 'Google Play',
  'hbomax': 'HBO Max',
  'osn': 'OSN',
  'osnplus': 'OSN+',
  'airbnb': 'Airbnb',
  'booking': 'Booking.com',
  'amazon': 'Amazon',
  'amzn': 'Amazon',
  'primevideo': 'Prime Video',
  'ikea': 'IKEA',
  'hm': 'H&M',
  'nordvpn': 'NordVPN',
  'expressvpn': 'ExpressVPN',
  'adnoc': 'ADNOC',
  'enoc': 'ENOC',
  'rta': 'RTA',
  'salik': 'Salik',
  'emirates': 'Emirates',
  'flydubai': 'flydubai',
  'tesla': 'Tesla',
  'teslamotors': 'Tesla',
  'microsoft': 'Microsoft',
  'apple': 'Apple',
  'itunes': 'Apple',
  'google': 'Google',
  'spotify': 'Spotify',
  'netflix': 'Netflix',
  'uber': 'Uber',
  'careem': 'Careem',
  'talabat': 'Talabat',
  'deliveroo': 'Deliveroo',
  'shahid': 'Shahid',
  'anghami': 'Anghami',
  'dropbox': 'Dropbox',
  'notion': 'Notion',
  'figma': 'Figma',
  'canva': 'Canva',
  'adobe': 'Adobe',
  'zoom': 'Zoom',
  'slack': 'Slack',
  'midjourney': 'Midjourney',
  'cursor': 'Cursor',
  'perplexity': 'Perplexity',
  'duolingo': 'Duolingo',
  'audible': 'Audible',
  'starbucks': 'Starbucks',
  'carrefouruae': 'Carrefour',
  'carrefour': 'Carrefour',
  'mafcarrefour': 'Carrefour',
  'lulu': 'Lulu',
  'luluhypermarket': 'Lulu',
  'namshi': 'Namshi',
  'sharafdg': 'Sharaf DG',
  'virginmegastore': 'Virgin Megastore',
  'jumbo': 'Jumbo',
  'instashop': 'InstaShop',
  'zomato': 'Zomato',
  'smiles': 'Smiles',
  'aliexpress': 'AliExpress',
  'shein': 'SHEIN',
  'temu': 'Temu',
  'ebay': 'eBay',
  'etsy': 'Etsy',
  'steampowered': 'Steam',
  'steam': 'Steam',
  'playstation': 'PlayStation',
  'xbox': 'Xbox',
  'nintendo': 'Nintendo',
  'disneyplus': 'Disney+',
  'disney': 'Disney',
  'crunchyroll': 'Crunchyroll',
  'grammarly': 'Grammarly',
  'evernote': 'Evernote',
  'medium': 'Medium',
  'substack': 'Substack',
  'patreon': 'Patreon',
  'godaddy': 'GoDaddy',
  'namecheap': 'Namecheap',
  'cloudflare': 'Cloudflare',
  'digitalocean': 'DigitalOcean',
  'aws': 'AWS',
  'heroku': 'Heroku',
  'vercel': 'Vercel',
  'netlify': 'Netlify',
  'jetbrains': 'JetBrains',
  'onedrive': 'OneDrive',
  'lyft': 'Lyft',
  'bolt': 'Bolt',
  'airalo': 'Airalo',
  'expedia': 'Expedia',
  'agoda': 'Agoda',
  'hotels': 'Hotels.com',
  'marriott': 'Marriott',
  'hilton': 'Hilton',
  'etihad': 'Etihad',
  'qatarairways': 'Qatar Airways',
  'wizzair': 'Wizz Air',
  'airarabia': 'Air Arabia',
  'gymnation': 'GymNation',
  'fitnessfirst': 'Fitness First',
  'classpass': 'ClassPass',
  'strava': 'Strava',
  'peloton': 'Peloton',
  'whoop': 'WHOOP',
  'headspace': 'Headspace',
  'calm': 'Calm',
};

/// Words in a sender name that say nothing about the shop.
final _genericNameWords = RegExp(
  r"\b(no[-_ ]?reply|do[-_ ]?not[-_ ]?reply|donotreply|notifications?|"
  r'notify|alerts?|billing|bills|receipts?|invoices?|invoicing|orders?|'
  r'payments?|accounts?|account team|team|support|customer (care|service|support)|'
  r'customer success|help(desk)?|info|hello|hi|mailer|mail|news|updates?|'
  r'subscriptions?|memberships?|app store|admin|sales|finance|accounting|bookings?|reservations?|'
  r'confirmations?|tickets?|e-?receipts?|statements?|purchases?)\b',
  caseSensitive: false,
);

const _genericLocalParts = {
  'noreply',
  'no-reply',
  'no_reply',
  'donotreply',
  'do-not-reply',
  'notifications',
  'notification',
  'billing',
  'receipts',
  'receipt',
  'invoice',
  'invoices',
  'orders',
  'order',
  'info',
  'support',
  'hello',
  'mailer',
  'payments',
  'news',
  'updates',
  'account',
  'accounts',
  'team',
  'alerts',
};

const _genericDomainLabels = {
  'mail',
  'email',
  'e',
  'em',
  'info',
  'news',
  'newsletter',
  'notifications',
  'notification',
  'notify',
  'billing',
  'receipts',
  'orders',
  'accounts',
  'mailer',
  'mg',
  'send',
  'bounce',
  'reply',
  'messages',
  'msg',
  'alerts',
  'service',
  'customer',
  'members',
  'm',
  'go',
  'comms',
  'communications',
  'transactional',
  'txn',
};

String _titleCase(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// "Anthropic, PBC" is "Anthropic".
String cleanCompanyName(String name) {
  var n = name.trim();
  for (var i = 0; i < 2; i++) {
    n = n
        .replaceAll(
          RegExp(
            r'[,\s]+(pbc|inc|llc|l\.l\.c|ltd|limited|gmbh|corp|corporation|co|plc|'
            r'b\.?v|s\.?a|s\.?a\.?r\.?l|pte|pty|fz-?llc|fze|fzco|fz|dmcc|llp|ag|ab|as|oy|srl|spa|kk)\.?$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
  }
  return n.replaceAll(RegExp(r'[,.\-–—:;|]+$'), '').trim();
}

String _brandFor(String name) {
  final first = name
      .toLowerCase()
      .replaceAll(RegExp(r'\.(com|ae|co|net|io|ai|org|app)(\.[a-z]{2})?$'), '')
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .join();
  return _brandSpelling[first] ?? name;
}

/// Cleans a sender display name to a shop name, or '' when nothing is left.
String _cleanDisplay(String display) {
  var d = display.trim();
  if (d.isEmpty) return '';
  // "Anthropic via Stripe", "Acme (via Paddle)", "Acme | Billing".
  d = d.replaceAll(
    RegExp(r'\s*[\(\[]?\s*\bvia\b\s+[^)\]]+[\)\]]?\s*$', caseSensitive: false),
    '',
  );
  d = d.replaceAll(RegExp(r'\s+(?:[|•·\-–—:]|from)\s+.*$'), '');
  d = d.replaceAll(RegExp(r'^\s*the\s+', caseSensitive: false), '');
  d = d.replaceAll(_genericNameWords, ' ');
  // "Gold's Gym" keeps its apostrophe; only a trailing possessive goes
  // ("Sam's" from "Sam's team").
  d = d.replaceAll(RegExp(r"'s\s*$"), '');
  d = d.replaceAll(RegExp(r'\s+'), ' ').trim();
  d = cleanCompanyName(d);
  d = d.replaceAll(RegExp(r'^[\-–—:|&,.\s]+|[\-–—:|&,.\s]+$'), '').trim();
  if (d.length < 2) return '';
  // ".com" in a display name is a website, not part of the shop name.
  d = d.replaceAll(
    RegExp(r'\.(com|ae|co|net|io|org)(\.[a-z]{2})?$', caseSensitive: false),
    '',
  );
  return d;
}

/// "nol pay" is the nol card; a wallet or app word after the product name
/// says how it was paid, not what.
String _productName(String display) {
  final d = display
      .replaceAll(
        RegExp(r'\s+(pay|app|wallet|online)$', caseSensitive: false),
        '',
      )
      .trim();
  return d.length >= 2 ? d : display;
}

bool _isProcessorName(String n) {
  final low = n.toLowerCase().trim();
  if (low.isEmpty) return true;
  return _processorNames.contains(low) ||
      _processorNames.any((p) => low == '$p payments' || low == '$p billing');
}

final _merchantInBody = [
  // "Receipt from Anthropic, PBC #1234", "Your invoice from Acme".
  RegExp(
    r"\b(?:receipt|invoice|payment|order|purchase|subscription|bill)\s+(?:from|to|with|at)\s+([A-Z0-9][\w&'.,+\- ]{1,40}?)(?=\s*(?:[#(\[]|\bfor\b|\bhas\b|\bwas\b|\bis\b|\bon\b|\s-\s|[.!:,]?\s*$|[.!:]\s))",
  ),
  // "You sent a payment of $10.00 USD to Acme Ltd"
  RegExp(
    r"\b(?:sent|paid|payment of [^\n]{1,30}?)\s+to\s+([A-Z0-9][\w&'.,+\- ]{1,40}?)(?=\s*(?:[#(\[]|\bfor\b|\bon\b|[.!,]?\s*$|[.!]\s))",
  ),
  // "Merchant: Acme", "Seller: Acme", "Sold by: Acme", "Billed by: Acme"
  RegExp(
    r"^(?:merchant|seller|sold by|billed by|business|vendor|payee|store)\s*:\s*([^\n]{2,40})$",
    caseSensitive: false,
    multiLine: true,
  ),
  // "Acme has charged you", "Acme charged your card"
  RegExp(
    r"^([A-Z][\w&'.+\- ]{1,30}?)\s+(?:has\s+)?(?:charged|billed)\s+(?:you|your)",
    multiLine: true,
  ),
];

/// Who an email is from, as a shop name. Processor mail (Stripe, Paddle,
/// PayPal…) is named after the business it was sent for.
String mailMerchant(String from, String subject, String head) {
  final s = _parseFrom(from);
  final viaProcessor = mailProcessorDomains.contains(s.registrable);
  final display = _cleanDisplay(s.display);
  final viaInName = RegExp(
    r'\bvia\s+(stripe|paddle|paypal|lemon ?squeezy|fastspring|chargebee|recurly|gumroad|square|shopify)\b',
    caseSensitive: false,
  ).hasMatch(s.display);
  if (viaProcessor || viaInName) {
    if (display.isNotEmpty && !_isProcessorName(display)) {
      return _brandFor(display);
    }
    for (final re in _merchantInBody) {
      for (final text in [subject, head]) {
        final m = re.firstMatch(text);
        if (m == null) continue;
        final n = cleanCompanyName(m.group(1)!.trim());
        if (n.length >= 2 && !_isProcessorName(n)) return _brandFor(n);
      }
    }
    final b = s.brandLabel;
    return _brandSpelling[b] ?? _titleCase(b);
  }
  // A known brand anywhere in the domain wins ("mail.anthropic.com"),
  // unless the sender name says which part of it ("Amazon Web Services").
  for (final l in s.labels.reversed.skip(1)) {
    final b = _brandSpelling[l];
    if (b == null) continue;
    final named = _brandFor(display);
    final squashed = display.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (named != display) return named;
    if (squashed.startsWith(l) && squashed.length > l.length + 2) {
      return display;
    }
    // An umbrella domain sending for its own product: "nol pay" from
    // rta.ae is nol, not RTA.
    if (display.length >= 3 &&
        // Only a Latin name can be compared with the domain's brand
        // ("طلبات" from talabat.com is Talabat).
        RegExp(r"^[A-Za-z0-9 &+.'\-]+$").hasMatch(display) &&
        !squashed.contains(l) &&
        !squashed.contains(
          b.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''),
        ) &&
        s.labels.length <= 3 &&
        l == s.brandLabel) {
      return _productName(display);
    }
    return b;
  }
  // An Arabic-only sender name ("موبايلي") is matched against Latin bank
  // descriptors, so the domain names the shop instead.
  if (display.isNotEmpty &&
      (RegExp(r'[A-Za-z]').hasMatch(display) || s.brandLabel.length < 2)) {
    return _brandFor(display);
  }
  var label = s.brandLabel;
  if (_genericDomainLabels.contains(label) && s.labels.length >= 3) {
    label = s.labels[s.labels.length - 3];
  }
  if (label.isEmpty) {
    final local = s.address.split('@').first;
    return _genericLocalParts.contains(local) ? 'Unknown' : _titleCase(local);
  }
  return _brandSpelling[label] ?? _titleCase(label);
}

/// Bank card text for a shop, as a bank alert or statement spells it, by
/// the lower-case shop name: a renewal email and its card charge are one
/// payment even when the bank prints "CLAUDE.AI SUBSCRIPTION" for Anthropic.
const merchantDescriptorAliases = <String, List<String>>{
  'anthropic': ['claude', 'claude ai', 'claude.ai', 'anthropic'],
  'openai': ['openai', 'chatgpt', 'open ai'],
  'tesla': ['tesla', 'tesla motors', 'tesla inc', 'tesla subscription'],
  'apple': ['apple', 'apple com bill', 'apple.com/bill', 'itunes', 'icloud'],
  'google': ['google', 'google play', 'google one', 'youtube', 'goog'],
  'youtube': ['youtube', 'google youtube', 'youtubepremium'],
  'amazon': ['amazon', 'amzn', 'amzn mktp', 'amazon prime', 'prime video'],
  'microsoft': ['microsoft', 'msft', 'xbox', 'office 365'],
  'netflix': ['netflix', 'netflix com'],
  'spotify': ['spotify', 'spotify ab'],
  'adobe': ['adobe', 'adobe systems'],
  'uber': ['uber', 'uber trip', 'uber eats'],
  'careem': ['careem', 'careem hala', 'careem plus'],
  'talabat': ['talabat'],
  'noon': ['noon', 'noon com'],
  'linkedin': ['linkedin'],
  'github': ['github'],
  'dropbox': ['dropbox'],
  'notion': ['notion', 'notion labs'],
  'figma': ['figma'],
  'canva': ['canva'],
  'midjourney': ['midjourney'],
  'perplexity': ['perplexity', 'perplexity ai'],
  'cursor': ['cursor', 'anysphere'],
  'disney+': ['disney', 'disneyplus', 'disney plus'],
  'osn+': ['osn', 'osnplus', 'osn plus'],
  'shahid': ['shahid', 'mbc shahid'],
  'anghami': ['anghami'],
  'du': ['du', 'emirates integrated'],
  'etisalat': ['etisalat', 'e&', 'eand'],
  'e&': ['etisalat', 'e&', 'eand'],
  'dewa': ['dewa', 'dubai electricity'],
  // Salik and other Dubai government services paid online through
  // DubaiPay: the card line can name the gateway, the authority or the
  // service.
  'salik': ['salik', 'rta salik', 'dubaipay', 'dubai pay', 'dubai epay'],
  'dubaipay': ['dubaipay', 'dubai pay', 'dubai epay', 'digital dubai'],
  'duolingo': ['duolingo'],
  'audible': ['audible'],
  'playstation': ['playstation', 'sony interactive', 'psn'],
  'steam': ['steam', 'steampowered', 'valve'],
};

/// The bank descriptor spellings for [merchant], lower-case, or none.
List<String> descriptorAliasesFor(String merchant) {
  final k = merchant.toLowerCase().trim();
  return merchantDescriptorAliases[k] ??
      merchantDescriptorAliases[k.split(RegExp(r'[\s,]+')).first] ??
      const [];
}

// ---- amounts ------------------------------------------------------------------

const _codes =
    'AED|USD|EUR|GBP|SAR|QAR|KWD|BHD|OMR|INR|CAD|AUD|NZD|CHF|SGD|HKD|JPY|CNY|EGP|PKR|TRY|ZAR|SEK|NOK|DKK|PLN|PHP|LKR|BDT|JOD|MAD';

/// Currency marks, longest first so "US$" wins over "$".
final _curRe =
    r'(?:\b(?:' +
    _codes +
    r')(?![A-Za-z])|US\$|CA\$|C\$|A\$|AU\$|NZ\$|S\$|HK\$|\$|€|£|₹|¥|\bRs\.?|\bDhs?\.?|د\.إ\.?|درهم|ر\.س\.?|ريال|ج\.م)';

const _numRe =
    r'(\d{1,3}(?:,\d{2})+,\d{3}(?:\.\d{1,2})?|\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d{1,3}(?:\.\d{3})+,\d{2}|\d+[.,]\d{1,2}|\d+)';

final _moneyRe = RegExp(
  '(-|−)?\\s*(?:($_curRe)\\s?(-|−)?\\s*$_numRe|$_numRe\\s?($_curRe))',
  caseSensitive: false,
);

String? _isoOf(String mark) {
  final m = mark.trim().toUpperCase().replaceAll(RegExp(r'\.$'), '');
  if (RegExp('^($_codes)\$').hasMatch(m)) return m;
  if (m == r'US$' || m == r'$') return 'USD';
  if (m == r'CA$' || m == r'C$') return 'CAD';
  if (m == r'A$' || m == r'AU$') return 'AUD';
  if (m == r'NZ$') return 'NZD';
  if (m == r'S$') return 'SGD';
  if (m == r'HK$') return 'HKD';
  if (m == '€') return 'EUR';
  if (m == '£') return 'GBP';
  if (m == '₹' || m.startsWith('RS')) return 'INR';
  if (m == '¥') return 'JPY';
  if (m.startsWith('DH') || m.startsWith('د.إ') || m == 'درهم') return 'AED';
  if (m.startsWith('ر.س') || m == 'ريال') return 'SAR';
  if (m == 'ج.م') return 'EGP';
  return null;
}

int? _minorOf(String raw) {
  var t = raw.trim();
  if (RegExp(r'^\d{1,3}(\.\d{3})+,\d{2}$').hasMatch(t)) {
    // 1.234,56 (European)
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d+,\d{1,2}$').hasMatch(t)) {
    t = t.replaceAll(',', '.');
  } else {
    t = t.replaceAll(',', '');
  }
  final v = double.tryParse(t);
  if (v == null) return null;
  return (v * 100).round();
}

class _Money {
  _Money(this.minor, this.currency, this.line, this.label, this.after);
  final int minor;
  final String currency;
  final int line;

  /// Text before the amount on its line (or the line above when the amount
  /// stands alone), lower-case.
  final String label;

  /// Text after the amount on its line, lower-case.
  final String after;
}

List<_Money> _money(List<String> lines) {
  final out = <_Money>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    var prevEnd = 0;
    for (final m in _moneyRe.allMatches(l)) {
      final start = prevEnd;
      prevEnd = m.end;
      // Groups: 1 sign, 2 leading mark, 3 sign, 4 number (leading form),
      // 5 number (trailing form), 6 trailing mark.
      final lead = m.group(2);
      final value = lead != null ? m.group(4) : m.group(5);
      final cur = lead ?? m.group(6);
      if (value == null || cur == null) continue;
      final iso = _isoOf(cur);
      if (iso == null) continue;
      final minor = _minorOf(value);
      if (minor == null) continue;
      // The label is the text since the previous figure on the line:
      // "25.00 AED + VAT 1.25 AED = 26.25 AED" labels the last one "=".
      var label = l.substring(start, m.start).trim();
      if (label.replaceAll(RegExp(r'[^A-Za-z؀-ۿ=]'), '').isEmpty &&
          start == 0 &&
          i > 0) {
        label = lines[i - 1];
      }
      // The words right before the amount label it ("...was used for a
      // purchase of"), not the start of a long sentence.
      if (label.length > 40) label = label.substring(label.length - 40);
      out.add(
        _Money(
          minor,
          iso,
          i,
          label.toLowerCase(),
          l.substring(m.end).toLowerCase(),
        ),
      );
    }
  }
  return out;
}

/// A figure that is a rate, not a charge: "AED 3.08/L", "₹12 per kWh".
final _perUnitRe = RegExp(
  r'^\s*(?:/|per\s+|a\s+)\s*(?:l|ltr|litre|liter|gal|gallon|kwh|kg|g|gm|unit|item|'
  r'piece|pc|pcs|person|pax|guest|hour|hr|km|mile|m3|cubic|ig)\b',
);

/// A figure for a later period, after a trial or an intro offer: "then
/// AED 49.99/month". It is what a reminder will charge, never what a
/// receipt charged.
final _laterRe = RegExp(
  r'\b(then|after (your |the )?(free )?(trial|offer|promo|intro\w*)|from your next|'
  r'thereafter|afterwards|renews at|regular price|standard price)\b',
);

/// Bare totals with no currency mark ("Total: 105.00", "Amount Due (AED)
/// 433.90"): a total-like label, then the number at the end of the line.
final _bareTotalRe = RegExp(
  r'^(?<label>[^\d]{0,60}?(?:total|amount|paid|payable|due|balance|charged|'
  r'refund(?:ed)?|premium|fare|cost|net|الإجمالي|المجموع|المبلغ|المستحق)'
  r'[^\d]{0,40}?)\s*[:\-=]?\s*'
  r'(?<n>\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+\.\d{2}|\d+)\s*$',
  caseSensitive: false,
);

/// "(AED)", "in AED": the currency a table or a label names for its
/// bare figures.
final _headerCurRe = RegExp(
  '\\((?:in\\s+)?($_codes|Dhs?|₹|Rs\\.?|£|€|\\\$)\\)|\\bin\\s+($_codes)\\b',
  caseSensitive: false,
);

final _notTotalRe = RegExp(
  r'sub\s?-?total|before tax|excl|excluding|pre-?tax|without (tax|vat)|'
  r'total (tax|vat|discount|savings|saved)|\btax\b|\bvat\b|'
  r'discount|coupon|promo|voucher|you saved|savings|saved|cashback|'
  r'reward|points|credit (balance|limit)|available|balance(?! (due|paid|payable))|limit|'
  r'unit price|'
  r'per (unit|item)|price was|originally|original|list price|\bmrp\b|\bwas\b|'
  r'bag total|cart total|items? total|basket total|'
  r'sum insured|insured (value|amount)|cover(age)? (limit|amount)|vehicle value|'
  r'deductible|excess|deposit (held|hold)|security deposit|'
  r'previous|last (month|payment|year)|minimum (payment|due|amount)|min\.? (due|amount)|'
  r'opening balance|credit limit|non-?refundable|'
  r'الخصم|الضريبة|المجموع الفرعي',
);

/// The figure a summary block ends on: what actually left the account.
/// Parts of a bill: a fee or delivery charge is never the total, but when
/// it is the only figure ("Parking fee AED 8.00") it is what was paid.
final _feeRe = RegExp(
  r'shipping|delivery|service (fee|charge)|convenience fee|\bfees?\b|\btip\b|'
  r'surcharge|packaging|handling|رسوم',
);

final _finalTotalRe = RegExp(
  r'grand total|total (charged|paid|billed|payable|to pay|amount paid|amount charged|amount payable)|'
  r'amount (charged|paid|billed|debited|payable|to be paid|to pay|deducted)|'
  r'you paid|net (amount )?payable|net (amount|total)|final (amount|total)|'
  r'total amount|total \(incl|total incl|total due|amount due|balance due|'
  r'(^|\s)paid( today| now| in full)?\s*:?$|(^|\s)charged\s*:?$|=\s*$|'
  r'المبلغ المدفوع|المبلغ الإجمالي|إجمالي المبلغ|الإجمالي|المجموع الكلي|المبلغ المستحق',
);

final _totalLabelRe = RegExp(
  r'order total|invoice total|payment total|total price|\btotal\b|'
  r'\bamount\b|\bpaid\b|charged|المجموع|المبلغ|مبلغ',
);

/// What one part of the purchase cost ("Trip fare", "Price"): the total
/// when nothing says "Total".
final _partLabelRe = RegExp(r'\bfare\b|\bcost\b|\bprice\b');

final _refundLabelRe = RegExp(
  r'refund(ed)? (amount|total|of|value)|amount (refunded|credited|returned)|'
  r'total refund|refunded|will be refunded|credited|reimburs|refund\s*:?$|'
  r'المبلغ المسترد|استرداد',
);
final _dueLabelRe = RegExp(
  r'will be (charged|billed|debited)|renew(s|al)?|amount due|\bdue\b|balance due|'
  r'payable|next (payment|charge|bill)|upcoming|charge of|price|premium|'
  r'instal?ment|to be (charged|paid|debited)|starts? (automatically )?at|المستحق',
);

/// Every figure that could be the charge, with or without a currency mark.
List<_Money> _candidates(List<String> lines, String subject) {
  final out = _money(lines);
  final curs = {for (final m in out) m.currency};
  String? header;
  for (final l in lines) {
    final h = _headerCurRe.firstMatch(l);
    if (h != null) {
      header = _isoOf(h.group(1) ?? h.group(2)!);
      if (header != null) break;
    }
  }
  final fallback =
      header ??
      (curs.length == 1 ? curs.first : null) ??
      _money([subject]).map((m) => m.currency).firstOrNull ??
      (curs.isEmpty ? 'AED' : null);
  for (var i = 0; i < lines.length; i++) {
    var l = lines[i];
    if (_moneyRe.hasMatch(l)) continue;
    // A label alone on its line, its figure alone on the next.
    if (!RegExp(r'\d').hasMatch(l) &&
        i + 1 < lines.length &&
        RegExp(r'^\d[\d,]*\.\d{2}$').hasMatch(lines[i + 1].trim())) {
      l = '$l ${lines[i + 1].trim()}';
    }
    final b = _bareTotalRe.firstMatch(l);
    if (b == null) continue;
    final n = b.namedGroup('n')!;
    final label = b.namedGroup('label')!;
    final own = _headerCurRe.firstMatch(label);
    final cur = own != null ? _isoOf(own.group(1) ?? own.group(2)!) : fallback;
    // A plain integer is an id or a count unless a label names its currency.
    if (cur == null || (!n.contains('.') && own == null && header == null)) {
      continue;
    }
    final v = _minorOf(n);
    if (v == null || v == 0) continue;
    var lab = label.trim().toLowerCase();
    if (lab.length > 40) lab = lab.substring(lab.length - 40);
    out.add(_Money(v, cur, i, lab, ''));
  }
  out.sort((a, b) => a.line.compareTo(b.line));
  return out;
}

int _scoreAmount(_Money m, MailKind kind) {
  // "Total paid (inc. VAT)" is the total; only a figure that IS the tax or
  // leaves it out is not.
  final label = m.label
      .replaceAll(
        RegExp(
          r'\(?\b(inc|incl|including|inclusive of|with)\.?\s+(of\s+)?(\d+%?\s*)?(vat|tax(es)?|gst)\b\)?|'
          r'\(?\b(vat|tax|gst) (inclusive|included|incl\.?)\)?|'
          r'(شامل|شاملة|يشمل|متضمن) (ال)?ضريبة( القيمة المضافة)?',
        ),
        ' incl ',
      )
      .trim();
  final fee = _feeRe.hasMatch(label);
  final after = m.after;
  final notTotal = _notTotalRe.hasMatch(label);
  if (_perUnitRe.hasMatch(after)) return 0;
  final later = _laterRe.hasMatch(label);
  switch (kind) {
    case MailKind.statement:
      if (RegExp(
            r'statement (balance|amount)|outstanding|total (amount )?due|closing balance|'
            r'new balance|current balance|amount due|balance due|total payable|المستحق',
          ).hasMatch(label) &&
          !RegExp(r'\bmin').hasMatch(label)) {
        return 12;
      }
    case MailKind.bankAlert:
      if (RegExp(
        r'(amount|purchase|payment|transaction|withdrawal|transfer) of$|used for$|for$|of$|'
        r'spent$|debited( with| by| for)?$|credited( with| by)?$|amount\s*:?$|'
        r'مبلغ\s*:?$|المبلغ\s*:?$',
      ).hasMatch(label)) {
        return 12;
      }
    case MailKind.refund:
      final strip = label.replaceAll(RegExp(r'non-?refundable'), '');
      if (_refundLabelRe.hasMatch(strip) &&
          !RegExp(r'original|less|fee|deduct|penalt|paid|charged')
              .hasMatch(strip)) {
        return 12;
      }
      if (_refundLabelRe.hasMatch(after) && !notTotal) return 9;
    case MailKind.renewalReminder || MailKind.invoice:
      // "Renewal fee", "Annual fee": what the reminder will charge.
      if ((_dueLabelRe.hasMatch(label) ||
              RegExp(r'^\s*(/|per\s)\s*(month|year|mo|yr)\b')
                  .hasMatch(after)) &&
          !notTotal) {
        return 11;
      }
    default:
      break;
  }
  if (later && kind.isSpend) return 1;
  if (notTotal) return 0;
  if (fee && !_finalTotalRe.hasMatch(label)) return 1;
  if (_finalTotalRe.hasMatch(label)) return 10;
  if (_totalLabelRe.hasMatch(label)) return 8;
  if (_partLabelRe.hasMatch(label)) return 7;
  if (RegExp(r'^\s*(total|amount|price|cost)\b').hasMatch(after) ||
      RegExp(r'\b(paid|charged|renewed|refunded|debited)\b').hasMatch(after)) {
    return 6;
  }
  if (RegExp(r'payment of|charge of|for an amount of|amount of|of$|for$|at$|:$')
      .hasMatch(label)) {
    return 4;
  }
  return 1;
}

({int minor, String currency})? _pickAmount(
  List<String> lines,
  String subject,
  MailKind kind,
) {
  final all = _candidates(lines, subject);
  _Money? best;
  var bestScore = 0;
  for (final m in all) {
    final score = _scoreAmount(m, kind);
    if (score == 0) continue;
    // A summary block ends on the figure that was paid: among equally
    // labelled totals the last one wins ("Order total" … "Total paid" is
    // told apart by label; "Total" twice keeps the later). Unlabelled
    // figures keep the largest (a total is never smaller than its parts).
    if (score > bestScore ||
        (score == bestScore &&
            best != null &&
            (score >= 8 || m.minor > best.minor))) {
      best = m;
      bestScore = score;
    }
  }
  if (best != null && bestScore >= 4) {
    return (minor: best.minor, currency: best.currency);
  }
  final subjMoney = _money([subject]);
  if (subjMoney.isNotEmpty) {
    return (minor: subjMoney.first.minor, currency: subjMoney.first.currency);
  }
  if (best != null) return (minor: best.minor, currency: best.currency);
  return null;
}

// ---- dates --------------------------------------------------------------------

const _monthNames = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12, //
  'يناير': 1, 'فبراير': 2, 'مارس': 3, 'أبريل': 4, 'ابريل': 4, 'مايو': 5,
  'يونيو': 6, 'يوليو': 7, 'أغسطس': 8, 'اغسطس': 8, 'سبتمبر': 9,
  'أكتوبر': 10, 'اكتوبر': 10, 'نوفمبر': 11, 'ديسمبر': 12, //
};

int? _monthOf(String s) {
  final low = s.toLowerCase();
  if (_monthNames.containsKey(low)) return _monthNames[low];
  if (low.length >= 3) return _monthNames[low.substring(0, 3)];
  return null;
}

final _monthWord = r'([A-Za-z]{3,9}\.?|[؀-ۿ]{3,7})';

final _dateRes = <(RegExp, DateTime? Function(Match, DateTime))>[
  // 2027-01-10
  (
    RegExp(r'\b(20\d{2})-(\d{1,2})-(\d{1,2})\b'),
    (m, _) => _mk(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)),
  ),
  // 10 January 2027, 10 Jan, 10th of January 2027
  (
    RegExp(
      '\\b(\\d{1,2})(?:st|nd|rd|th)?(?:\\s+(?:of\\s+)?|-)$_monthWord(?:,?\\s*|-)(20\\d{2})?\\b',
    ),
    (m, ref) {
      final mo = _monthOf(m[2]!.replaceAll('.', ''));
      if (mo == null) return null;
      final y = m[3] == null ? null : int.parse(m[3]!);
      return _withYear(y, mo, int.parse(m[1]!), ref);
    },
  ),
  // January 10, 2027 / Jan 10
  (
    RegExp(
      '\\b$_monthWord\\s+(\\d{1,2})(?:st|nd|rd|th)?,?(?:\\s+(20\\d{2}))?\\b',
    ),
    (m, ref) {
      final mo = _monthOf(m[1]!.replaceAll('.', ''));
      if (mo == null) return null;
      final y = m[3] == null ? null : int.parse(m[3]!);
      return _withYear(y, mo, int.parse(m[2]!), ref);
    },
  ),
  // 10/01/2027 or 10.01.2027 (day first, as the UAE writes it; month
  // first only when the day-first reading is impossible).
  (
    RegExp(r'\b(\d{1,2})[/.\-](\d{1,2})[/.\-](20\d{2})\b'),
    (m, _) {
      var d = int.parse(m[1]!), mo = int.parse(m[2]!);
      if (mo > 12 && d <= 12) (d, mo) = (mo, d);
      return _mk(int.parse(m[3]!), mo, d);
    },
  ),
];

DateTime? _mk(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final t = DateTime(y, m, d);
  return t.month == m ? t : null;
}

/// A date with no year: the occurrence nearest the email date.
DateTime? _withYear(int? y, int mo, int d, DateTime ref) {
  if (y != null) return _mk(y, mo, d);
  final c = [
    for (final yy in [ref.year - 1, ref.year, ref.year + 1]) _mk(yy, mo, d),
  ].whereType<DateTime>().toList();
  if (c.isEmpty) return null;
  c.sort((a, b) => a.difference(ref).abs().compareTo(b.difference(ref).abs()));
  return c.first;
}

DateTime? _firstDate(String text, DateTime ref) {
  (int, DateTime)? best;
  for (final (re, f) in _dateRes) {
    for (final m in re.allMatches(text)) {
      final d = f(m, ref);
      if (d == null) continue;
      if (best == null || m.start < best.$1) best = (m.start, d);
      break;
    }
  }
  return best?.$2;
}

final _dueCueRe = RegExp(
  r'renew(s|al|ing)?|will be (charged|billed|renewed|debited)|charge (on|date)|'
  r'due|expires?|expiring|ends?\b|ending|next (billing|payment|charge|renewal)|'
  r'billing date|payment date|scheduled|trial|on or before|by\b|'
  r'تجديد|استحقاق|تاريخ',
  caseSensitive: false,
);

/// Labels that name the due date itself, read before the looser cues so
/// "for the period 21 Sep to 20 Oct … Payment due date 10 Nov" is 10 Nov.
final _strongDueCueRe = RegExp(
  r'(payment )?due (date|on|by)|\bdue\s*:|pay (by|before|on or before)|payment due|'
  r'last (date|day) (for|of|to) pay|expir(y|ation) date|expires on|'
  r'renew(al|s)? (date|on)|auto-?renew(s|al)? on|will be (charged|debited|billed|deducted) on|'
  r'charge date|(next )?(billing|payment|charge|renewal) date|'
  r'تاريخ الاستحقاق|آخر موعد|يستحق في',
  caseSensitive: false,
);

/// Lines whose dates are the bill's own (issued, period), never the due date.
final _notDueLineRe = RegExp(
  r'\b(bill|invoice|statement|issue|issued|order|purchase|transaction) date\b|'
  r'\b(period|from .{1,20} to)\b|تاريخ الفاتورة|فترة',
  caseSensitive: false,
);

DateTime? _dueDate(List<String> lines, String subject, DateTime ref) {
  final all = [subject, ...lines];
  for (var i = 0; i < all.length; i++) {
    final l = all[i];
    final m = _strongDueCueRe.firstMatch(l);
    if (m == null) continue;
    final d =
        _firstDate(l.substring(m.end), ref) ??
        // The date in the next table cell or line.
        (i + 1 < all.length && all[i + 1].length < 40
            ? _firstDate(all[i + 1], ref)
            : null);
    if (d != null) return d;
  }
  for (final l in all) {
    if (_notDueLineRe.hasMatch(l) && !_strongDueCueRe.hasMatch(l)) continue;
    final m = _dueCueRe.firstMatch(l);
    if (m == null) continue;
    final after = l.substring(m.start);
    final d = _firstDate(after, ref) ?? _firstDate(l, ref);
    if (d != null) return d;
  }
  // "Renews in 3 days" / "in 7 days".
  final inDays = RegExp(
    r'\bin\s+(\d{1,2})\s+days?\b',
    caseSensitive: false,
  ).firstMatch('$subject\n${lines.join('\n')}');
  if (inDays != null) {
    final r = DateTime(ref.year, ref.month, ref.day);
    return r.add(Duration(days: int.parse(inDays.group(1)!)));
  }
  if (RegExp(r'\btomorrow\b', caseSensitive: false).hasMatch(subject)) {
    return DateTime(ref.year, ref.month, ref.day + 1);
  }
  return null;
}

final _paidDateCueRe = RegExp(
  r'(date|paid on|paid|placed on|ordered on|order date|purchase date|'
  r'transaction date|invoice date|billed on|charged on|issued|refunded on|'
  r'renewed on|booked on|booking date|purchased on|ride date|trip date|التاريخ)',
  caseSensitive: false,
);

final _refundDateCueRe = RegExp(
  r'refund(ed)? (on|date)|refund processed on|processed on|returned on|'
  r'return date|credited on|date of (refund|return)',
  caseSensitive: false,
);

/// The date of an earlier payment quoted for reference ("Original receipt
/// … dated 14.11.2026"), never this one's.
final _earlierRe = RegExp(
  r'original|originally|previous|earlier|purchased? on|bought on',
  caseSensitive: false,
);

DateTime? _eventDate(List<String> lines, DateTime receivedAt, MailKind kind) {
  bool near(DateTime d) => d.difference(receivedAt).inDays.abs() <= 45;
  if (kind == MailKind.refund) {
    for (final l in lines.take(60)) {
      final m = _refundDateCueRe.firstMatch(l);
      if (m == null) continue;
      final d = _firstDate(l.substring(m.start), receivedAt);
      if (d != null && near(d)) return d;
    }
  }
  for (final l in lines.take(60)) {
    final m = _paidDateCueRe.firstMatch(l);
    if (m == null) continue;
    if (RegExp(
      r'due|next|renew|expir|valid|period|until|through|show|depart|arriv|check|trial',
      caseSensitive: false,
    ).hasMatch(l)) {
      continue;
    }
    if (kind == MailKind.refund && _earlierRe.hasMatch(l)) continue;
    final d = _firstDate(l.substring(m.start), receivedAt);
    if (d != null && near(d)) return d;
  }
  if (kind == MailKind.refund) {
    // A till stamp: "21.11.2026 12:57 Store 291".
    for (final l in lines.take(60)) {
      if (_earlierRe.hasMatch(l)) continue;
      final stamp = RegExp(r'^\s*(\S+(?:\s\S+){0,2})\s+\d{1,2}:\d{2}\b')
          .firstMatch(l);
      if (stamp == null) continue;
      final d = _firstDate(stamp.group(1)!, receivedAt);
      if (d != null && near(d)) return d;
    }
  }
  return null;
}

final _bnplShopRes = [
  RegExp(
    r"\breceipt for ([A-Z0-9][\w&'+\- ]{1,30}?)[.!,]?\s*$",
    multiLine: true,
  ),
  RegExp(
    r"\bfor your ([A-Z0-9][\w&'+\-]*(?: [A-Z0-9][\w&'+\-]*){0,3}) order\b",
  ),
  RegExp(
    r"\b(?:purchase|order|payment) (?:at|from|to|with) ([A-Z0-9][\w&'+\-]*(?: (?:&|[A-Z0-9][\w&'+\-]*)){0,4})",
  ),
  RegExp(r"^(?:merchant|store|shop)\s*:\s*(.{2,30})$", multiLine: true),
];

/// Where a bank alert says the card was used: "at BIGBASKET on 16-10",
/// "Info: IRCTC.", "لدى: NOON.COM".
final _alertShopRes = [
  RegExp(
    r"\b(?:at|towards|to)\s+([A-Z0-9][A-Z0-9&'.*/\- ]{1,40}?[A-Z0-9.*])(?=\s+(?:on|dated|using|with|for|via)\b|\s*[,;]|\.\s|\.?\s*$)",
    multiLine: true,
  ),
  RegExp(
    r"\b(?:info|merchant(?: name)?|payee|beneficiary|at merchant)\s*[:\-]\s*([A-Za-z0-9][\w&'.*/\- ]{1,40}?)\s*(?:\.?\s*$|\.\s|\s+on\b)",
    caseSensitive: false,
    multiLine: true,
  ),
  RegExp(
    r'(?:لدى|التاجر|عند)\s*:?\s*([^\n]{2,40}?)(?:\s+بتاريخ|\s*$)',
    multiLine: true,
  ),
];

String? _alertShop(String head) {
  for (final re in _alertShopRes) {
    for (final m in re.allMatches(head)) {
      final n = m.group(1)!.trim();
      // A time or a bare number is not a shop.
      if (!RegExp(r'[A-Za-z؀-ۿ]').hasMatch(n)) continue;
      if (RegExp(
        r'^(your|the|a|an|card|account|xx)\b',
        caseSensitive: false,
      ).hasMatch(n)) {
        continue;
      }
      return n;
    }
  }
  return null;
}

String? _bnplShop(String head) {
  for (final re in _bnplShopRes) {
    final m = re.firstMatch(head);
    if (m != null) return cleanCompanyName(m.group(1)!.trim());
  }
  return null;
}

// ---- classification -----------------------------------------------------------

bool _has(RegExp re, String s) => re.hasMatch(s);

RegExp _ci(String p) => RegExp(p, caseSensitive: false);

final _otpSubjectRe = _ci(
  r'\b(otp|one[- ]time (password|passcode|pin|code)|verification code|'
  r'verify your|security code|passcode|password|confirm your (email|account)|'
  r'sign[- ]?in|log[- ]?in|2fa|two[- ]factor|authentication code|'
  r'access code|magic link|reset your|new device)\b|رمز التحقق|كلمة المرور|رمز الدخول',
);
final _otpBodyRe = _ci(
  r'\b(your (otp|one[- ]time password|verification code|security code|login code) (is|for)|'
  r'use (the )?(code|otp)\s*:?\s*\d{4,8}|(otp|code) is\s*:?\s*\d{4,8})\b|رمز التحقق',
);

final _failedRe = _ci(
  r'\b(payment (failed|declined|unsuccessful|was declined|could not be processed|issue|problem)|'
  r'(card|payment|transaction) (was |has been )?(declined|rejected)|couldn.?t (process|charge|renew)|'
  r'could not (process|charge|renew)|unable to (process|charge|renew)|'
  r'update your (payment|billing|card)|action required|past due|'
  r'subscription (has been )?(cancelled|canceled|paused)|we.?ve cancell?ed|'
  r'has been cancell?ed)\b|فشل الدفع|تم رفض|لم نتمكن من|تعذر|لم تتم? عملية الدفع|'
  r'لم يتم (الدفع|التجديد|الخصم)|فشلت?',
);

/// Money that did move, whatever else the email says.
final _movedRe = _ci(
  r'\b((amount|total) (charged|debited|deducted)|charged to your|'
  r'(we.?ve|we have|has been|have been|was|were) (charged|debited|billed|deducted)|'
  r'payment (received|successful|confirmed|complete)|(has|have) (been )?renewed|'
  r'successfully (charged|paid|renewed))\b',
);

/// Money that is not moving: paid later at the counter, only quoted, only
/// a new price, or a trial that ends with no charge unless they act.
final _noChargeRe = _ci(
  r"\b(pay (at|on) (the )?(property|hotel|counter|desk|pick-?up|check-?in|arrival|venue|restaurant|clinic|centre|center)|"
  r"payable at (the )?(property|hotel|counter|desk|venue)|pay when you (arrive|check in|pick up)|"
  r"(payment|balance|amount) (will be|is) (collected|taken|payable|due|settled) (at|on|upon) (the )?(hotel|property|arrival|check-?in|counter|pick-?up)|"
  r"(you.?ll|you will) pay (at|on|when)|pay on arrival|"
  r"no payment (will be|is|was) (taken|made|needed|required|charged)|no payment (needed|required|due) (now|today|yet)|"
  r"nothing (to pay|is charged|was charged|will be charged) (now|today|yet)|"
  r"(you have|you.?ve) not been charged|you haven.?t been charged|"
  r"(won.?t|will not|wouldn.?t) be charged (unless|if you (don.?t|do not) (subscribe|renew|upgrade))|"
  r"not be charged unless|no charge unless|"
  r"will not (auto-?)?renew|won.?t (auto-?)?renew|(does not|doesn.?t) (auto-?)?renew|"
  r"auto-?renew(al)? is (off|turned off|disabled)|"
  r"estimated (total|price|cost|fare|amount|charges?)|"
  r"(this|your|a) (quote|quotation|estimate) (for|is|from|number|#|no\.?)|"
  r"quote (valid|expires|reference|ref|number|no\.?|#)|quotation (no|number|#|ref)|"
  r"price (change|increase|update|adjustment)|new (monthly |annual |yearly )?price|"
  r"price of your .{0,60}(is changing|will change|will increase|will go up|changes)|"
  r"prices? (is|are|will be) (changing|increasing|going up)|"
  r"(update|change|changes) to your .{0,40}price)\b|"
  r"الدفع (عند|في) (الوصول|الفندق|العقار)|عرض سعر|تغيير (في )?السعر|السعر الجديد",
);

final _promoSubjectRe = _ci(
  r'(\d+\s?% off|(aed|sar|usd|inr|dhs?|rs\.?|[\$€£₹])\s?\d+(\.\d+)? off|\d+(\.\d+)?\s?(aed|sar|dhs?) off|'
  r'off your (next|first)|\bsale\b|\bdeals?\b|\boffers?\b|limited[- ]time|last chance|'
  r"don.?t miss|new arrivals?|shop now|black friday|cyber monday|newsletter|"
  r'webinar|introducing|\bwin\b|giveaway|exclusive|save up to|\bcoupon|promo|'
  r'special (offer|price)|flash|\bfree\b(?! trial)|recommended for you|'
  r'we miss you|come back|upgrade (to|now|your)|try .* free|'
  r'weekly|digest|what.?s new|tips|invite|your .* (summary|recap|wrapped)|'
  r'خصم|عرض|تخفيضات)',
);

final _shippingRe = _ci(
  r'\b(has shipped|have shipped|shipped|out for delivery|was delivered|'
  r'has been delivered|delivered|is on (its|the) way|on its way|dispatched|'
  r'in transit|tracking (number|info)|track your (order|package|parcel)|'
  r'arriving (today|tomorrow|soon)|ready for (pickup|collection)|shipment)\b|'
  r'تم الشحن|تم التوصيل|في الطريق',
);

final _statementRe = _ci(
  r'\b(e-?statement|statement (is )?(ready|available|now available|generated|for)|'
  r'your .{0,30}statement|monthly statement|account statement|card statement|'
  r'statement of account|estatement)\b|كشف الحساب|كشف حساب',
);

final _bankAlertRe = _ci(
  r'(\b(card|account|a/c|acct)\b[^.\n]{0,25}(ending|no\.?|number|xx+|\*+|•+)\s*(with |in )?[x*•]*\d{3,4}[^.\n]{0,80}'
  r'\b(used|debited|credited|charged|spent|withdrawn|transaction|purchase|payment|deducted|declined|approved)\b|'
  r'\b(has been|was|is) (debited|credited)\b|\b(debited|credited) (from|to|with|in)\b|'
  r'\btransaction (alert|of|for|at|on)\b|\b(debit|credit) card (transaction|purchase|alert)\b|'
  r'\bavailable (balance|credit limit|limit)\b|\bavl\.? ?(bal|lmt|limit)\b|'
  r'تم خصم|تم إيداع|عملية شراء|شراء|بطاقة\s*:|مبلغ\s*:|سحب نقدي)',
);

/// An investment or crypto account's statement: holdings, not a bill.
final _investRe = _ci(
  r'\b(portfolio|holdings|open positions|brokerage|trading account|investment account|'
  r'unreali[sz]ed|reali[sz]ed (p&l|gain|loss)|equity value|crypto|dividends?|'
  r'net asset value|stocks?|etfs?|mutual funds?|(opening|closing) equity|p/l|'
  r'capital is at risk)\b',
);
final _cardBillRe = _ci(
  r'\b(credit card|card statement|minimum (payment|amount|due)|payment due|due date|'
  r'amount due|statement balance)\b',
);

/// A charge that will run by itself, with nothing for them to do.
final _autoChargeRe = _ci(
  r'\b(will be (automatically )?(charged|debited|deducted|billed)|auto-?(renew\w*|debit|pay)|'
  r'direct debit|standing instruction|card on file|will renew|renews automatically)\b',
);

MailKind _statementOr(String both, List<String> why) {
  if (_has(_investRe, both) && !_has(_cardBillRe, both)) {
    why.add('investment statement');
    return MailKind.notTransaction;
  }
  why.add('statement');
  return MailKind.statement;
}

final _bankNameRe = _ci(
  r'\b(bank|banque|banking|credit union|card services|cards|amex|american express)\b|بنك|مصرف',
);

final _refundSubjectRe = _ci(
  r'\b(refund|refunded|refunds|reimburse(d|ment)?|money back|return (processed|received|completed|approved|accepted)|'
  r'credit note|credited back|reversal|reversed)\b|استرداد|مسترد|إرجاع المبلغ',
);
final _refundBodyRe = _ci(
  r'\b((issued|processed|initiated|sent|approved) (a|your|the) (full |partial )?refund|'
  r'refund (of|for|amount|total|has been|is on its way|was|is being|will be|processed|issued|initiated|confirmation|completed)|'
  r'(has|have) been refunded|will be refunded|was refunded|credited back to your|refunded to your|'
  r'amount refunded|total refunded|refunded amount)\b|تم استرداد|سيتم استرداد',
);
final _refundNoiseRe = _ci(
  r'non-?refundable|refund policy|refund eligibility|request a refund|eligible for a refund|refund request form|no refunds?',
);

final _reminderRe = _ci(
  r'\b(will (automatically |auto-?)?(renew|be renewed|auto-?renew|be charged|be billed|charge|bill|be debited|be deducted|expire)|'
  r'(renews|renewing|is renewing|set to renew|scheduled to renew|due to renew|about to renew) (on|soon|in|tomorrow|automatically)?|'
  r'auto-?renew(s|al)? (on|soon|in|is coming)|'
  r'upcoming (renewal|payment|charge|bill(ing)?|subscription)|renewal (reminder|notice|is coming|coming up)|'
  r'(subscription|plan|membership) (is )?(renewing|expires|expiring|ending|due)|'
  r'(payment|bill|invoice|amount|premium|instal?ment) (is )?due|due (on|date|soon|in|tomorrow)|'
  r'reminder:? (your|upcoming)|heads up|coming up|will renew|renews automatically on|'
  r'(starts|will start|begins|will begin) automatically|to avoid being (charged|billed)|'
  r'before (you.?re|you are|you.?ll be|you will be) (charged|billed))\b|'
  r'سيتم تجديد|سيتم خصم|يتجدد|موعد التجديد|تذكير',
);

final _paidRe = _ci(
  r'\b(payment (received|successful|confirmed|complete|completed|processed|confirmation)|'
  r'(amount|total) (paid|charged)|you paid|paid (on|with|by|via|using)|was (charged|paid)|'
  r'has been (renewed|charged|paid|processed|billed|extended)|have been (charged|billed)|'
  r'we.?ve (charged|received|renewed|billed)|we have (charged|received|renewed|billed)|'
  r'successfully (renewed|charged|paid|processed|extended)|'
  r'thanks? (you )?for (your )?(payment|purchase|order|renewing|subscribing|your subscription)|'
  r'thank you for (shopping|buying|being a)|renewal (confirmation|receipt|successful)|'
  r'(subscription|membership|plan) (has been |was |is )?(renewed|extended|activated|confirmed)|'
  r'receipt|charged to your|billed to your|payment method charged|'
  r'payment (method|mode)\s*[:\-]\s*(card|visa|master|amex|apple pay|google pay|cash|credit|debit|wallet|upi|net ?banking|\S+ \*+\d)|'
  r'paid (with|by|via|using) (card|visa|master|amex|apple pay|google pay|cash|wallet|upi)|'
  r'order (confirmed|confirmation|placed|received)|booking (is )?confirmed|'
  r'تم الدفع|تم تجديد|شكرا لك على الدفع|إيصال)\b',
);

final _renewedRe = _ci(
  r'\b(renewed|renewal (confirmation|receipt|successful|payment|processed|complete)|'
  r'(subscription|membership|plan) (payment|charge|renewal|receipt|fee)|'
  r'(monthly|annual|yearly|recurring) (payment|charge|subscription|membership|plan)|'
  r'recurring (payment|billing)|auto-?renew(ed|al) (payment|receipt|successful)|'
  r'has been extended|thanks for (renewing|your subscription|subscribing)|'
  r'billing period|next billing date|next renewal|next payment date|renews on|'
  r'your (subscription|membership|plan) (has been |is |was )?(renewed|extended|active)|'
  r'premium (plan|membership|subscription))\b|تم تجديد|اشتراك',
);

final _invoiceSubjectRe = _ci(
  r'\b(invoice|tax invoice|e-?invoice|bill (is )?(ready|available|generated)|your .{0,20}bill\b|bill for|bill\b|'
  r'billing statement|new bill|monthly bill|traffic fine|fine (no|number|#|ref)|'
  r'(violation|penalty|fine) notice|(premium|payment|bill|amount|invoice) due notice)\b|'
  r'فاتورة|فاتورتك|مخالفة',
);

final _receiptSubjectRe = _ci(
  r'\b(receipt|payment (received|successful|confirmation|confirmed|complete|processed|sent|to)|'
  r'thank you for your (purchase|payment)|thanks for your (purchase|payment)|'
  r'you paid|you sent|payment sent|purchase (confirmation|receipt)|your purchase|'
  r'transaction (receipt|confirmation)|charged|paid|top[- ]?up|recharge|recharged|'
  r'purchased|folio|e-?ticket|ticket (purchased|confirmed|receipt))\b|'
  r'إيصال|تم الدفع|شكرا لشرائك|تأكيد الدفع',
);

/// Buy-now-pay-later apps: their mail names the shop that was paid
/// ("Here's your receipt for SHEIN"), and they are not banks here.
const bnplDomains = {'tabby.ai', 'tamara.co', 'postpay.io', 'cashew.ae'};

bool _isBnpl(_Sender s) => bnplDomains.contains(s.registrable);

/// Banks outside the app's own list whose alerts reach the any-sender
/// search: the domain names a bank ("…bank.com", "bank….com") or is one of
/// the big regional banks whose domain does not say so.
const regionalBankDomains = {
  'sbi.co.in',
  'onlinesbi.com',
  'kotak.com',
  'kotak.bank.in',
  'idfcfirst.com',
  'sabb.com',
  'alahli.com',
  'snb.com',
  'alinma.com',
  'qnb.com',
  'cbq.qa',
  'nbk.com',
  'kfh.com',
  'boubyan.com',
  'nbo.om',
  'bbk.com',
  'ahliunited.com',
  'barclays.co.uk',
  'natwest.com',
};

bool _isBankSender(_Sender s) {
  if (_isBnpl(s)) return false;
  final d = s.domain;
  if (d.isNotEmpty) {
    for (final b in [...bankEmailDomains(), ...regionalBankDomains]) {
      if (d == b || d.endsWith('.$b')) return true;
    }
    final brand = s.brandLabel;
    if (RegExp(r'^(bank\w+|\w+bank)$').hasMatch(brand) &&
        !mailProcessorDomains.contains(s.registrable)) {
      return true;
    }
  }
  return _bankNameRe.hasMatch(s.display) &&
      !mailProcessorDomains.contains(s.registrable);
}

final _bookingRe = _ci(
  r'\b(booking|booked|reservation|reserved|tickets?|e-?ticket|itinerary|'
  r'your (stay|flight)|trip|ride|stay is confirmed|check-?in|boarding)\b|حجز|تذكرة',
);

final _shopOrderRe = _ci(r'\b(order|ordered|purchase confirmation)\b|طلب');

final _itemLineRe = RegExp(r'^\s*\d{1,3}\s*[x×]\s+\S', multiLine: true);

/// A purchase that is a subscription charge: the plan renews, or it bills
/// by the month or year.
final _subscriptionChargeRe = _ci(
  r'\b(renews?|renewed|(subscription|plan|membership|monthly|annual|yearly) renewal|'
  r'renewal (payment|receipt|confirmation|charge|successful|processed)|'
  r'auto-?renew(ing|s|al)?|renews automatically|'
  r'subscription|billing period|next billing|'
  r'\d{1,2} [a-z]{3,9},? \d{4}\s*[–—-]\s*\d{1,2} [a-z]{3,9},? \d{4}|'
  r'\b[a-z]{3} \d{1,2}\s*[–—-]\s*[a-z]{3} \d{1,2}\b|'
  r'(pro|plus|premium|team|business|personal)\s*[-–(]\s*(annual|monthly|yearly)|'
  r'per month|per year|/\s?month|/\s?year|/\s?mo\b|/\s?yr\b|'
  r'\((monthly|annual|yearly)\)|monthly plan|annual plan|yearly plan|'
  r'(pro|plus|premium|team|business|family|individual|starter|basic|standard) plan|'
  r'plan has renewed|premium (plan|membership|subscription|family|individual|student|duo)|'
  r'(youtube|spotify|linkedin|tidal|deezer|anghami|shahid|duolingo|headspace|starzplay) premium|'
  r'connectivity (plan|package|subscription)|icloud\+?|google one)\b|اشتراك',
);

final _paidStrongRe = _ci(
  r'\b(thank you for your payment|thanks for your payment|payment (received|successful|confirmed|confirmation)|'
  r'amount paid|total (amount )?paid|you paid|paid (on|with|by|via|using)|has renewed|has been renewed|'
  r'(?<!be )charged (to|on)|billed to)\b',
);

final _thanksPurchaseRe = _ci(
  r'\bthank(s| you) for (your|the)( recent)? [\w+\- ]{0,25}(purchase|order|payment|booking|transaction)\b',
);

MailKind _classify(
  _Sender sender,
  String subject,
  String head,
  bool hasAmount,
  List<String> why,
) {
  final s = subject;
  final both = '$s\n$head';

  // A reply in a conversation is people talking about money, not a
  // receipt ("Re: team lunch receipt").
  if (RegExp(r'^\s*(re|aw|sv)\s*:', caseSensitive: false).hasMatch(s)) {
    why.add('reply');
    return MailKind.notTransaction;
  }
  // A forwarded receipt is a copy: the original is (or was) in the sender's
  // own mailbox, and counting the copy would count the payment twice.
  if (RegExp(
    r'^\s*(fwd?|fw|tr|wg|rv|enc)\s*:',
    caseSensitive: false,
  ).hasMatch(s)) {
    why.add('forward');
    return MailKind.notTransaction;
  }

  final head400 = head.length > 400 ? head.substring(0, 400) : head;
  if (_has(_otpSubjectRe, s) || _has(_otpBodyRe, head400)) {
    if (!_has(_receiptSubjectRe, s) || _has(_otpBodyRe, head)) {
      why.add('otp');
      return MailKind.notTransaction;
    }
  }

  if (_has(_failedRe, both) && !_has(_refundSubjectRe, s)) {
    why.add('failed/cancelled');
    return MailKind.notTransaction;
  }

  // Is money moving now, already, or on a set date? A booking paid at the
  // property, a quote, a price-change notice or a trial that ends without
  // a charge shows a price but moves nothing.
  if (_has(_noChargeRe, both) &&
      !_has(_paidStrongRe, both) &&
      !_has(_movedRe, both)) {
    why.add('no charge');
    return MailKind.notTransaction;
  }

  final bank = _isBankSender(sender);
  if (bank) {
    if (_has(_statementRe, s) ||
        (_has(_statementRe, head) && !_has(_bankAlertRe, both))) {
      return _statementOr(both, why);
    }
    if (_has(
      _ci(r'\b(refund|refunded|reversal|reversed|returned)\b|استرداد'),
      both,
    )) {
      why.add('bank refund');
      return MailKind.refund;
    }
    if (_has(_bankAlertRe, both) ||
        _has(
          _ci(
            r'\b(purchase|transaction|payment|spent|debit|credit|withdrawal|transfer|due|reminder|alert)\b|'
            r'خصم|عملية|شراء|سحب|إيداع|ايداع|حوالة|بطاقة',
          ),
          s,
        )) {
      why.add('bank alert');
      return MailKind.bankAlert;
    }
    why.add('bank other');
    return MailKind.notTransaction;
  }

  // Refund before anything else a merchant sends: "Your refund for order
  // #123" is a refund, not an order.
  final refundLine = head
      .split('\n')
      .firstWhere((l) => _refundBodyRe.hasMatch(l), orElse: () => '');
  final refundBody = refundLine.isNotEmpty && !_has(_refundNoiseRe, refundLine);
  if ((_has(_refundSubjectRe, s) && !_has(_refundNoiseRe, s)) || refundBody) {
    why.add('refund');
    return MailKind.refund;
  }

  final paidSubject =
      _has(_paidRe, s) ||
      _has(_receiptSubjectRe, s) ||
      _has(_thanksPurchaseRe, s);
  final paidBody = _has(_paidRe, head) || _has(_thanksPurchaseRe, head);
  final reminderSubject = _has(_reminderRe, s);
  final reminderBody = _has(_reminderRe, head);
  final invoiceSubject = _has(_invoiceSubjectRe, s);
  if (_has(_statementRe, s) && !invoiceSubject && !paidSubject) {
    return _statementOr(both, why);
  }
  // A pay-later app's monthly summary is its statement.
  if (_isBnpl(sender) && _has(_ci(r'\b(summary|statement)\b'), s)) {
    return _statementOr(both, why);
  }
  // A bill to pay ("Premium due notice") is an invoice; a charge that will
  // run by itself ("renews on") is a reminder.
  if (invoiceSubject &&
      _has(_ci(r'\bdue\b|مستحق'), s) &&
      !_has(_autoChargeRe, both)) {
    why.add('bill due');
    return MailKind.invoice;
  }
  if (reminderSubject && !paidSubject) {
    why.add('reminder subject');
    return MailKind.renewalReminder;
  }
  if (!paidSubject && reminderBody && !paidBody && !invoiceSubject) {
    why.add('reminder body');
    return MailKind.renewalReminder;
  }

  final promo =
      _has(_promoSubjectRe, s) &&
      !paidSubject &&
      !_has(
        _ci(
          r'\border (confirmed|confirmation|placed|received|number|no\b|#)|your (?!next|first)\S.{0,30}order|thanks? (you )?for your order|طلبك',
        ),
        s,
      ) &&
      !_has(
        _ci(
          r'\b(booking|reservation) (confirmed|confirmation)|your (booking|tickets|stay|trip|ride)',
        ),
        s,
      ) &&
      !invoiceSubject;
  if (promo) {
    why.add('promo');
    return MailKind.notTransaction;
  }

  // "Your order's on its way" that also carries the receipt ("Here's your
  // receipt … Paid with Apple Pay") is the receipt; a bare tracking update
  // is not.
  final receiptInBody =
      hasAmount &&
      (_has(_ci(r"\bhere.?s your receipt|\byour receipt\b|إيصالك"), head) ||
          _has(_paidStrongRe, head));
  if (_has(_shippingRe, s) &&
      !_has(
        _ci(r'\b(confirmed|confirmation|placed|receipt|invoice|thank)'),
        s,
      )) {
    if (!receiptInBody) {
      why.add('shipping');
      return MailKind.notTransaction;
    }
    why.add('shipping with receipt');
    return MailKind.receipt;
  }

  if (_has(_statementRe, s) && !invoiceSubject && !paidSubject) {
    return _statementOr(both, why);
  }

  // "You've started a free trial" shows a price but charges nothing yet.
  if (_has(_ci(r'\bfree trial\b'), both) && !_has(_paidStrongRe, both)) {
    why.add('free trial');
    return MailKind.notTransaction;
  }

  final subCharge =
      _has(_subscriptionChargeRe, both) ||
      // "Clipwise Monthly 8,00 €": a plan billed by the period.
      RegExp(
        r'^[A-Z][\w+]* (Monthly|Annual|Yearly)\b',
        multiLine: true,
      ).hasMatch(head);
  final paidStrong = _has(_paidStrongRe, both) || paidSubject;
  MailKind purchase(MailKind k, String rule) {
    // A paid charge for a plan that renews is a subscription renewal.
    final unpaid = k == MailKind.invoice && !_has(_paidStrongRe, both);
    if (subCharge && !unpaid && (paidStrong || paidBody || hasAmount)) {
      why.add('$rule+subscription');
      return MailKind.subscriptionRenewal;
    }
    why.add(rule);
    return k;
  }

  // A ride or trip that was paid is a receipt, whatever the subject calls
  // it ("Ride report", "Ride invoice").
  if (_has(_ci(r'\b(ride|trip|journey|taxi|cab)\b|رحلة|رحلتك'), s) &&
      hasAmount &&
      (paidBody ||
          paidStrong ||
          _has(
            _ci(r'\b(ride|trip) (cost|fare|total)|\bfare\b|paid (by|in) cash'),
            head,
          ))) {
    return purchase(MailKind.receipt, 'ride');
  }
  if (invoiceSubject) return purchase(MailKind.invoice, 'invoice');
  if (_has(_renewedRe, s) && (paidSubject || paidBody || hasAmount)) {
    why.add('renewal');
    return MailKind.subscriptionRenewal;
  }
  if (_has(_bookingRe, s) &&
      (_has(_ci(r'confirm|booked|reserved|your|receipt'), s) || paidBody) &&
      hasAmount) {
    return purchase(MailKind.receipt, 'booking');
  }
  final orderBody =
      _has(_ci(r'\border\s*(id|number|no\.?|#)'), head) &&
      _itemLineRe.hasMatch(head);
  if (_has(_receiptSubjectRe, s) || _has(_thanksPurchaseRe, s)) {
    final saysReceipt = _has(_ci(r'receipt|إيصال'), s);
    if (orderBody || (!saysReceipt && _has(_shopOrderRe, s))) {
      return purchase(MailKind.order, 'receipt subject, order');
    }
    return purchase(MailKind.receipt, 'receipt subject');
  }
  if (_has(_shopOrderRe, s) &&
      (hasAmount || _has(_ci(r'confirm|placed|received|thank|#|\d{4,}'), s))) {
    return purchase(MailKind.order, 'order');
  }
  if (_has(_renewedRe, head) && paidBody && subCharge) {
    why.add('renewal body');
    return MailKind.subscriptionRenewal;
  }
  if (_has(_ci(r'\b(confirmed|confirmation)\b'), s) &&
      _has(_bookingRe, head) &&
      hasAmount) {
    return purchase(MailKind.receipt, 'confirmed booking');
  }
  if ((paidBody || paidStrong) && hasAmount) {
    if (_has(
      _ci(r'\border (number|no|#|id|confirmed|placed|details|summary)'),
      head,
    )) {
      return purchase(MailKind.order, 'order body');
    }
    if (_has(_ci(r'\binvoice (number|no|#|date)'), head) &&
        !_has(_ci(r'receipt'), head)) {
      return purchase(MailKind.invoice, 'invoice body');
    }
    return purchase(MailKind.receipt, 'paid body');
  }
  why.add('no signal');
  return MailKind.notTransaction;
}

/// Reads one email. Never throws: anything it cannot make sense of is
/// [MailKind.notTransaction].
MailDetection detectMail({
  required String from,
  required String subject,
  required String body,
  required DateTime receivedAt,
  bool isHtml = false,
}) {
  try {
    final lines = _textLines(body, isHtml);
    final subj = _asciiDigits(subject.replaceAll(RegExp(r'\s+'), ' ').trim());
    final head = _headOf(lines);
    final headLines = head.split('\n');
    final sender = _parseFrom(from);
    final why = <String>[];
    final anyMoney =
        _candidates(headLines, subj).isNotEmpty || _money([subj]).isNotEmpty;
    final kind = _classify(sender, subj, head, anyMoney, why);
    var merchant = mailMerchant(from, subj, head);
    final day = DateTime(receivedAt.year, receivedAt.month, receivedAt.day);
    MailDetection none(String reason) => MailDetection(
      kind: MailKind.notTransaction,
      merchant: merchant,
      date: day,
      reason: reason,
    );
    if (kind == MailKind.notTransaction) return none(why.join(','));
    final amt =
        _pickAmount(headLines, subj, kind) ?? _pickAmount(lines, subj, kind);
    // Money is what makes it a transaction: an email that shows no amount
    // ("your trial ends soon", "statement ready") is not one.
    if (amt == null) return none('${why.join(',')},no amount');
    if (_isBnpl(sender) && kind.isSpend) {
      merchant = _bnplShop(head) ?? merchant;
    }
    if (kind == MailKind.bankAlert) {
      // The shop the card was used at, not the bank.
      merchant = _alertShop(head) ?? merchant;
    }
    // A hotel group's folio is for the property: "Your folio from Le
    // Méridien Mina Seyahi".
    final folio = RegExp(
      r'\bfolio (?:from|for)\s+(.{3,50}?)\s*$',
      caseSensitive: false,
    ).firstMatch(subj);
    if (folio != null) merchant = folio.group(1)!.trim();
    // Google Play bills for the app or service named on the item line:
    // "YouTube Premium (YouTube) AED 26.99/month".
    if (sender.domain.endsWith('google.com') &&
        RegExp(
          r'google (play|payments)',
          caseSensitive: false,
        ).hasMatch(sender.display)) {
      final item =
          RegExp(
            '^([A-Z][^()\n]{1,40}?) \\([^)]*\\) $_curRe',
            multiLine: true,
          ).firstMatch(head) ??
          RegExp(
            r'^your (?!google\b)([A-Z][\w+&\- ]{1,40}?) (?:receipt|order|subscription)\b',
            caseSensitive: false,
          ).firstMatch(subj);
      if (item != null) merchant = item.group(1)!.trim();
    }
    // DubaiPay, the Dubai government's payment gateway, sends one
    // notification for every service it takes money for, naming the
    // service at the end of the subject: "DubaiPay Notification for
    // Transaction No - 123 - SALIK" is a Salik payment.
    if (sender.registrable == 'digitaldubai.ae' ||
        RegExp(
          r'\bdubai ?pay\b',
          caseSensitive: false,
        ).hasMatch(sender.display)) {
      final service = RegExp(
        r'\btransaction\b[^\n]*?-\s*\d+\s*-\s*([A-Za-z][A-Za-z&. ]{1,30}?)\s*$',
        caseSensitive: false,
      ).firstMatch(subj);
      if (service != null) {
        final name = service.group(1)!.trim();
        final key = name.toLowerCase();
        merchant = _brandSpelling[key] ?? _titleCase(key);
      }
    }
    final due =
        (kind == MailKind.renewalReminder ||
            kind == MailKind.invoice ||
            kind == MailKind.statement)
        ? _dueDate(headLines, subj, receivedAt)
        : null;
    // A statement is dated the day it arrived, as the bank sends it the
    // day it is cut; its own dates are the period and the due date.
    final when = kind == MailKind.statement
        ? null
        : _eventDate(headLines, receivedAt, kind);
    return MailDetection(
      kind: kind,
      merchant: merchant,
      amountMinor: amt.minor,
      currency: amt.currency,
      date: when ?? day,
      dateFound: when != null,
      dueDate: due,
      paid:
          _has(_paidStrongRe, '$subj\n$head') ||
          _has(_paidRe, subj) ||
          _has(_paidRe, head),
      upcoming: _has(_reminderRe, subj) || _has(_reminderRe, head),
      reason: why.join(','),
    );
  } on Object {
    return MailDetection(
      kind: MailKind.notTransaction,
      merchant: 'Unknown',
      date: receivedAt,
      reason: 'error',
    );
  }
}
