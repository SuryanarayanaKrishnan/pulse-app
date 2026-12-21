/// Receipt email parsers (HTML or text). Pure Dart.
///
/// Verification status, per merchant:
///  * noon: written against five anonymised REAL emails (food order
///    accepted x2, order confirmed, supermall order confirmed, shipment
///    delivered). Other noon layouts (returns, partial shipments) are unseen.
///  * Talabat and Careem: NO real email was available. Their parsers target
///    SYNTHETIC fixtures that imitate typical receipt structure; the real
///    layouts are UNVERIFIED and results are flagged `verified: false`.
///  * generic: a best-effort label/amount reader for any other merchant.
library;

import '../mail_detector.dart';
import 'receipt_models.dart';
import 'receipt_source.dart' show receiptProcessorDomains;

// ---- text preparation ---------------------------------------------------------

/// HTML to one trimmed line per element. Scripts and styles are dropped.
List<String> htmlToLines(String html) {
  var s = html
      .replaceAll(
        RegExp(
          r'<(script|style)[^>]*>.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
      .replaceAll(
        RegExp(
          r'<\s*(br|/p|/div|/tr|/li|/h\d|/table|/td|/th)\b[^>]*>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&rsquo;', "'")
      .replaceAll('&#x20AC;', '€')
      .replaceAll('&euro;', '€')
      .replaceAll('&pound;', '£')
      .replaceAll('&#36;', r'$')
      .replaceAll('&ndash;', '–')
      .replaceAll('&mdash;', '—');
  return _lines(s);
}

List<String> _lines(String s) => [
  for (final l in s.split(RegExp(r'\r?\n')))
    if (l.replaceAll(RegExp(r'\s+'), ' ').trim().isNotEmpty)
      l.replaceAll(RegExp(r'\s+'), ' ').trim(),
];

List<String> _bodyLines(ReceiptMessage m) =>
    m.isHtml ||
        RegExp(
          r'<(html|body|div|table)\b',
          caseSensitive: false,
        ).hasMatch(m.body)
    ? htmlToLines(m.body)
    : _lines(m.body);

// ---- amounts ------------------------------------------------------------------

final _amountCore =
    r'(-?\s*[\d]{1,3}(?:,\d{3})*(?:\.\d{1,2})?|-?\s*\d+(?:\.\d{1,2})?)';
// Symbols too (#494): Stripe-sent subscription receipts read "$21.00".
// A bare "$" is US dollars, which is what these receipts bill in.
final _cur = r'(AED|USD|EUR|GBP|SAR|Dhs?\.?|US\$|\$|€|£)';
final _amountOnly = RegExp(
  '^(?:-\\s*)?(?:$_cur\\s*)?$_amountCore(?:\\s*$_cur)?\$',
  caseSensitive: false,
);
final _inline = RegExp(
  '^(.*?)[:\\s]+((?:-\\s*)?$_cur\\s*$_amountCore|$_amountCore\\s*$_cur)\$',
  caseSensitive: false,
);

/// fils from "1,200.50", or null.
int? _minor(String raw) {
  final neg = raw.contains('-');
  final t = raw.replaceAll(RegExp(r'[^\d.]'), '');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  if (v == null) return null;
  final m = (v * 100).round();
  return neg ? -m : m;
}

String _curOf(String s) {
  final m = RegExp(_cur, caseSensitive: false).firstMatch(s);
  if (m == null) return 'AED';
  final c = m.group(1)!.toUpperCase();
  if (c.startsWith('DH')) return 'AED';
  return switch (c) {
    r'$' || r'US$' => 'USD',
    '€' => 'EUR',
    '£' => 'GBP',
    _ => c,
  };
}

class _Pair {
  _Pair(this.label, this.minor, this.line, this.currency);
  final String label;
  final int minor; // negative when shown with a minus sign
  final int line; // index of the label line
  final String currency;
}

/// Label/amount pairs, either on one line ("Delivery fee AED 5.00") or label
/// on one line and amount on the next. "FREE" reads as zero.
List<_Pair> _pairs(List<String> lines) {
  final out = <_Pair>[];
  var i = 0;
  while (i < lines.length) {
    final l = lines[i];
    final inl = _inline.firstMatch(l);
    if (inl != null &&
        inl.group(1)!.trim().isNotEmpty &&
        RegExp(r'[A-Za-z]').hasMatch(inl.group(1)!)) {
      final amt = _minor(inl.group(2)!);
      if (amt != null) {
        out.add(
          _Pair(
            inl.group(1)!.trim().replaceAll(RegExp(r'[:\-\s]+$'), ''),
            amt,
            i,
            _curOf(l),
          ),
        );
        i++;
        continue;
      }
    }
    if (i + 1 < lines.length &&
        RegExp(r'[A-Za-z]').hasMatch(l) &&
        !_amountOnly.hasMatch(l)) {
      final n = lines[i + 1].trim();
      if (n.toUpperCase() == 'FREE') {
        out.add(_Pair(l, 0, i, 'AED'));
        i += 2;
        continue;
      }
      // The next line must be a currency-marked amount, so a plain number
      // such as an order number is never read as money.
      if (RegExp(_cur, caseSensitive: false).hasMatch(n) &&
          _amountOnly.hasMatch(n)) {
        final amt = _minor(n);
        if (amt != null) {
          out.add(_Pair(l, amt, i, _curOf(n)));
          i += 2;
          continue;
        }
      }
    }
    i++;
  }
  return out;
}

// ---- shared extraction --------------------------------------------------------

final _last4 = RegExp(
  r'(?:ending(?:\s+in|\s+with)?|ends\s+with|last\s*4(?:\s+digits)?(?:\s+of)?|[•*·]{2,}|x{2,}'
  // "Visa - 4242", "Mastercard – 4242" (Stripe's payment method line).
  r'|\b(?:visa|mastercard|master card|amex|american express|discover|diners|jcb|unionpay)\s*[-–—]\s*)'
  r'\s*:?\s*(\d{4})\b',
  caseSensitive: false,
);

String? _findLast4(List<String> lines) {
  for (final l in lines) {
    final m = _last4.firstMatch(l);
    if (m != null) return m.group(1);
  }
  return null;
}

final _orderRe = RegExp(
  r'order(?:\s+(?:number|no\.?|id|ref(?:erence)?))?\s*[#:,]?\s*#?\s*((?=[A-Z0-9-]*\d)[A-Z0-9][A-Z0-9-]{3,})',
  caseSensitive: false,
);

String? _findOrderId(Iterable<String> texts) {
  for (final t in texts) {
    final m = _orderRe.firstMatch(t);
    if (m != null)
      return m.group(1)!.toUpperCase().replaceAll(RegExp(r'-$'), '');
  }
  return null;
}

final _txnNoRe = RegExp(
  r'\b(?:transaction|txn|payment|receipt)\s*(?:no\.?|number|id|#|ref(?:erence)?)\s*[:#.\-]?\s*((?=[A-Z0-9-]*\d)[A-Z0-9][A-Z0-9-]{5,})\b',
  caseSensitive: false,
);

/// A payment's own reference when the email has no order number
/// ("Transaction No 123456789", also with the value on the next line, as an
/// HTML table puts it). The same payment's copy in a second mailbox carries
/// the same one, so it is never counted twice.
String? _findTxnNo(String subject, List<String> lines) {
  for (var i = -1; i < lines.length; i++) {
    final t = i < 0
        ? subject
        : (i + 1 < lines.length ? '${lines[i]} ${lines[i + 1]}' : lines[i]);
    final m = _txnNoRe.firstMatch(t);
    if (m != null) return m.group(1)!.toUpperCase();
  }
  return null;
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12, //
};

/// "12 Mar 2026, 19:42", "12 March 2026 7:42 PM" or (US style, as Stripe
/// writes it) "Paid December 10, 2026" in a labelled line.
DateTime? _findWhen(List<String> lines) {
  final re = RegExp(
    r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\.?,?\s+(\d{4})(?:[,\sat]+(\d{1,2}):(\d{2})\s*(AM|PM)?)?',
    caseSensitive: false,
  );
  final us = RegExp(
    r'\b([A-Za-z]{3})[a-z]*\.?\s+(\d{1,2}),?\s+(\d{4})(?:[,\sat]+(\d{1,2}):(\d{2})\s*(AM|PM)?)?',
    caseSensitive: false,
  );
  for (final l in lines) {
    if (!RegExp(
      r'date|placed|ordered|delivered on|time|^paid\b|paid on',
      caseSensitive: false,
    ).hasMatch(l))
      continue;
    // A due date, a renewal or a showtime is not when the money moved.
    if (RegExp(
      r'\bdue\b|next|renew|expir|showtime|depart|arriv|check-?in',
      caseSensitive: false,
    ).hasMatch(l))
      continue;
    int? day, mon, year;
    var at = re.firstMatch(l);
    if (at != null && _months[at.group(2)!.toLowerCase()] != null) {
      day = int.parse(at.group(1)!);
      mon = _months[at.group(2)!.toLowerCase()];
      year = int.parse(at.group(3)!);
    } else {
      at = us.firstMatch(l);
      if (at == null) continue;
      mon = _months[at.group(1)!.toLowerCase()];
      day = int.parse(at.group(2)!);
      year = int.parse(at.group(3)!);
    }
    if (mon == null || day < 1 || day > 31) continue;
    var h = int.tryParse(at.group(4) ?? '') ?? 12;
    final min = int.tryParse(at.group(5) ?? '') ?? 0;
    final ap = at.group(6)?.toUpperCase();
    if (ap == 'PM' && h < 12) h += 12;
    if (ap == 'AM' && h == 12) h = 0;
    return DateTime(year, mon, day, h, min);
  }
  return null;
}

final _itemRe = RegExp(r'^(\d{1,2})\s*[x×]\s+(.+)$', caseSensitive: false);

/// Classifies pairs into total, subtotal, fees, discounts, cashback, items.
class _Sorted {
  int? total, subtotal, cashback;
  String currency = 'AED';
  final fees = <ReceiptLine>[];
  final discounts = <ReceiptLine>[];
  final items = <ReceiptItem>[];
}

_Sorted _sort(List<String> lines) {
  final r = _Sorted();
  for (final p in _pairs(lines)) {
    final label = p.label;
    final low = label.toLowerCase();
    final item = _itemRe.firstMatch(label);
    if (item != null) {
      r.items.add(
        ReceiptItem(
          item.group(2)!.trim(),
          quantity: int.parse(item.group(1)!),
          priceMinor: p.minor.abs(),
        ),
      );
      continue;
    }
    // A card line followed by "cashback" text is a reward, never a charge.
    if (RegExp(r'\b(visa|mastercard|master card|amex|card)\b').hasMatch(low) &&
        !low.startsWith('total')) {
      final next = lines.skip(p.line + 1).take(4).join(' ').toLowerCase();
      if (next.contains('cashback') || low.contains('cashback')) {
        r.cashback ??= p.minor.abs();
      }
      continue;
    }
    if (low.contains('cashback')) {
      r.cashback ??= p.minor.abs();
      continue;
    }
    // "Total excluding tax" is the pre-tax figure, not what was charged.
    if (RegExp(r'sub\s?-?total').hasMatch(low) ||
        RegExp(r'^total\b.*\b(excl|excluding|before|without|ex\.?)\b')
            .hasMatch(low)) {
      r.subtotal ??= p.minor;
      continue;
    }
    if (RegExp(
      r'^(grand total|total|amount paid|amount charged|you paid|order total|total paid|total charged|payment total|invoice total|subscription total|charged)',
    ).hasMatch(low)) {
      r.total ??= p.minor;
      r.currency = p.currency;
      continue;
    }
    if (RegExp(r'coupon|promo|discount|voucher|offer|saving|wallet credit')
            .hasMatch(low) ||
        p.minor < 0) {
      r.discounts.add(ReceiptLine(label, p.minor.abs()));
      continue;
    }
    if (RegExp(r'\bvat\b|\btax\b').hasMatch(low)) continue;
    if (RegExp(
      r'fee|charge|delivery|shipping|tip|warranty|service|packaging|surcharge',
    ).hasMatch(low)) {
      r.fees.add(ReceiptLine(label, p.minor));
    }
  }
  return r;
}

/// A short hint that this food order is dining, not groceries, or vice versa,
/// is decided from items in category.dart; here only the delivery context.
bool _looksFood(String text) => RegExp(
  r'restaurant|food|meal|burger|pizza|menu',
  caseSensitive: false,
).hasMatch(text);

// ---- noon ---------------------------------------------------------------------

ParsedReceipt _noon(ReceiptMessage m, List<String> lines) {
  final subj = m.subject.toLowerCase();
  final all = lines.join('\n');
  final food = subj.contains('noon food') || all.contains('noon Food Team');
  if (food) {
    final fm = RegExp(
      r'order number\s+(\S+)\s+from\s+(.+?)\s+has been',
      caseSensitive: false,
    ).firstMatch(all);
    return ParsedReceipt(
      messageId: m.id,
      kind: MerchantKind.noon,
      stage: ReceiptStage.accepted,
      merchantName: 'noon Food',
      venue: fm?.group(2)?.trim(),
      orderId: fm?.group(1),
      when: m.receivedAt,
      dining: true,
      verified: true,
    );
  }
  final delivered =
      subj.contains('delivered') ||
      subj.contains('dispatched') ||
      subj.contains('shipped');
  final confirmed =
      subj.contains('thank you for your') ||
      subj.contains('order is confirmed') ||
      all.contains('is confirmed!');
  final shipment = RegExp(r'[Ss]hipment,?\s+([A-Z]{3,}\d{4,})(?:-S\d+)?')
      .firstMatch(all);
  final order = delivered
      ? shipment?.group(1)
      : RegExp(
              r'order,?\s+((?:N[A-Z]{3,5})\d{6,})',
              caseSensitive: false,
            ).firstMatch(all)?.group(1)?.toUpperCase() ??
            _findOrderId(lines);
  final super_ =
      subj.contains('supermall') ||
      all.toLowerCase().contains('supermall order');
  if (delivered || !confirmed) {
    return ParsedReceipt(
      messageId: m.id,
      kind: MerchantKind.noon,
      stage: delivered ? ReceiptStage.delivered : ReceiptStage.unknown,
      merchantName: 'noon',
      orderId: order,
      when: m.receivedAt,
      verified: true,
    );
  }
  final s = _sort(lines);
  return ParsedReceipt(
    messageId: m.id,
    kind: MerchantKind.noon,
    stage: ReceiptStage.confirmed,
    merchantName: super_ ? 'noon supermall' : 'noon',
    orderId: order,
    totalMinor: s.total,
    subtotalMinor: s.subtotal,
    currency: s.currency,
    items: s.items,
    fees: s.fees,
    discounts: s.discounts,
    cashbackMinor: s.cashback,
    cardLast4: _findLast4(lines),
    when: _findWhen(lines) ?? m.receivedAt,
    verified: true,
  );
}

// ---- Talabat and Careem (synthetic layouts, unverified) ------------------------

ParsedReceipt _marketplace(
  ReceiptMessage m,
  List<String> lines,
  MerchantKind kind,
  String brand,
) {
  final all = lines.join('\n');
  final subj = m.subject.toLowerCase();
  final s = _sort(lines);
  final venueM = RegExp(
    r'^(?:restaurant|store|vendor|from)\s*:\s*(.+)$',
    caseSensitive: false,
    multiLine: true,
  ).firstMatch(all);
  final accepted =
      (subj.contains('accepted') || subj.contains('on its way')) &&
      s.total == null;
  final has = s.total != null;
  final lower = all.toLowerCase();
  final mart =
      lower.contains('talabat mart') ||
      lower.contains('quik') ||
      lower.contains('grocer');
  var name = brand;
  if (kind == MerchantKind.talabat && lower.contains('talabat mart'))
    name = 'Talabat Mart';
  if (kind == MerchantKind.careem && lower.contains('quik'))
    name = 'Careem Quik';
  if (kind == MerchantKind.careem && lower.contains('food') && !mart)
    name = 'Careem Food';
  return ParsedReceipt(
    messageId: m.id,
    kind: kind,
    stage: has
        ? ReceiptStage.confirmed
        : (accepted ? ReceiptStage.accepted : ReceiptStage.unknown),
    merchantName: name,
    venue: venueM?.group(1)?.trim(),
    orderId: _findOrderId(
      lines.where((l) => !l.toLowerCase().startsWith('subject')),
    ),
    totalMinor: s.total,
    subtotalMinor: s.subtotal,
    currency: s.currency,
    items: s.items,
    fees: s.fees,
    discounts: s.discounts,
    cashbackMinor: s.cashback,
    cardLast4: _findLast4(lines),
    when: _findWhen(lines) ?? m.receivedAt,
    dining: !mart && _looksFood(all + subj),
    verified: false,
  );
}

// ---- generic ------------------------------------------------------------------

const _brandByDomain = {
  'anthropic': 'Anthropic',
  'openai': 'OpenAI',
  'netflix': 'Netflix',
  'spotify': 'Spotify',
  'apple': 'Apple',
  'tesla': 'Tesla',
  'amazon': 'Amazon',
  'google': 'Google',
  'microsoft': 'Microsoft',
  'adobe': 'Adobe',
  'youtube': 'YouTube',
  'paypal': 'PayPal',
  'stripe': 'Stripe',
  'deliveroo': 'Deliveroo',
};

/// The sender's domain labels, lower-case ("mail", "anthropic", "com").
List<String> _domainLabels(String from) {
  final d = RegExp(r'@([A-Za-z0-9.-]+)').firstMatch(from)?.group(1);
  return d == null ? const [] : d.toLowerCase().split('.');
}

String _brandOf(String name) {
  final first = name
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .firstWhere((w) => w.isNotEmpty, orElse: () => '');
  return _brandByDomain[first] ?? name;
}

/// "Anthropic, PBC" is "Anthropic": legal suffixes say nothing about the
/// shop and keep the bank's "ANTHROPIC" from looking alike.
String _cleanCompany(String name) => name
    .replaceAll(
      RegExp(
        r'[,\s]+(pbc|inc|llc|l\.l\.c|ltd|limited|gmbh|corp|corporation|co|plc|b\.v|s\.a|s\.a\.r\.l|pte|fz-?llc|fze)\.?$',
        caseSensitive: false,
      ),
      '',
    )
    .trim();

/// Who a receipt email is from, as a shop name.
///
/// A known brand anywhere in the sender's domain wins ("mail.anthropic.com"
/// is Anthropic). Mail from a payment processor (#494: Stripe, Paddle…)
/// is named after the business it was sent for: the sender name, as in
/// `Anthropic, PBC <invoice+statements@stripe.com>`, or failing that the
/// subject ("Your receipt from Anthropic, PBC #1234"). Never the processor,
/// unless the receipt really is the processor's own.
String receiptMerchantName(String from, String subject) {
  final labels = _domainLabels(from);
  final nameM = RegExp(r'^\s*"?([^"<@]+?)"?\s*<').firstMatch(from);
  final display = nameM?.group(1)?.trim() ?? '';
  final domain = labels.length >= 2 ? labels[labels.length - 2] : null;
  final viaProcessor =
      labels.length >= 2 &&
      receiptProcessorDomains.contains(
        labels.sublist(labels.length - 2).join('.'),
      );
  if (viaProcessor) {
    bool isProcessor(String n) =>
        n.isEmpty || n.toLowerCase().contains(domain!);
    final fromName = _cleanCompany(display);
    if (!isProcessor(fromName)) return _brandOf(fromName);
    final subj = RegExp(
      r'\b(?:receipt|invoice|payment|order)\s+(?:from|for|to)\s+(.+?)(?:\s*[#(\[]|\s+-\s|[.!]?\s*$)',
      caseSensitive: false,
    ).firstMatch(subject);
    final fromSubject = _cleanCompany(subj?.group(1)?.trim() ?? '');
    if (!isProcessor(fromSubject)) return _brandOf(fromSubject);
    return _brandByDomain[domain] ?? display;
  }
  for (final l in labels.reversed.skip(1)) {
    final b = _brandByDomain[l];
    if (b != null) return b;
  }
  if (display.isNotEmpty) return display;
  return domain ?? 'Unknown';
}

ParsedReceipt _generic(ReceiptMessage m, List<String> lines, MailDetection d) {
  final s = _sort(lines);
  final text = '${m.subject}\n${lines.join('\n')}'.toLowerCase();
  // Promo guard (#404): an offer with a total-looking figure is not a
  // receipt. Confirmed needs payment evidence, not just an amount.
  final evidence = RegExp(
    r'receipt|invoice|order (confirmed|placed|number|#)|payment (received|successful|confirmed)|'
    r'amount (paid|charged)|you paid|subscription (renewed|payment)|renewal payment|'
    r'thank you for your (order|purchase|payment)',
  ).hasMatch(text);
  final promo = RegExp(
    r'% off|sale ends|limited time|shop now|win |free trial ends|upgrade to|'
    r'pre-?approved|offer ends|discount code|promo code',
  ).hasMatch(text);
  // The any-sender detector (#511) names the shop and picks the total: the
  // labelled figure that was paid ("Total paid" over "Order total", the
  // grand total over a subtotal or a line), in any currency. The
  // label/amount sorter is the fallback for mail the detector passes on.
  final total = d.amountMinor ?? s.total;
  final currency = d.amountMinor != null
      ? (d.currency ?? s.currency)
      : s.currency;
  // A reminder, the bank's own mail or a statement is never a purchase,
  // whatever figures it shows.
  final never =
      d.kind == MailKind.renewalReminder ||
      d.kind == MailKind.bankAlert ||
      d.kind == MailKind.statement;
  final byDetector =
      (d.kind.isSpend || d.kind == MailKind.refund) && total != null;
  final byOldRule =
      s.total != null &&
      evidence &&
      !promo &&
      (d.kind != MailKind.notTransaction || !_hardNo(d));
  // Sure enough to book as a payment when no card charge shows up: the
  // detector itself read a purchase with its total from a named shop, and
  // the email says it was paid. One that also speaks of a charge to come
  // may be a reminder, and an invoice that names a due date may be a bill
  // still to pay: those are asked about, never booked by themselves.
  final paidPurchase =
      d.kind.isSpend &&
      d.paid &&
      !d.upcoming &&
      (d.kind != MailKind.invoice || d.dueDate == null);
  final namedShop =
      d.merchant.trim().isNotEmpty && d.merchant.toLowerCase() != 'unknown';
  final sure =
      !never &&
      byDetector &&
      paidPurchase &&
      namedShop &&
      !notOwnPaidPurchase(m, lines) &&
      RegExp(r'^[A-Z]{3}$').hasMatch(currency);
  return ParsedReceipt(
    messageId: m.id,
    kind: MerchantKind.other,
    stage: !never && (byDetector || byOldRule)
        ? ReceiptStage.confirmed
        : ReceiptStage.unknown,
    merchantName: d.merchant,
    orderId: _findOrderId(lines) ?? _findTxnNo(m.subject, lines),
    totalMinor: total,
    subtotalMinor: s.subtotal,
    currency: currency,
    items: s.items,
    fees: s.fees,
    discounts: s.discounts,
    cashbackMinor: s.cashback,
    cardLast4: _findLast4(lines),
    // The detector's date skips due dates, showtimes and departures. A
    // reminder, a bill, a statement or a bank alert is otherwise dated the
    // day it arrived: the first date in it is a due date or a period.
    when: d.dateFound
        ? _sameDayOr(d.date, m.receivedAt)
        : (d.kind.isSpend && d.kind != MailKind.invoice ||
                  d.kind == MailKind.refund ||
                  d.kind == MailKind.notTransaction
              ? (_findWhen(lines) ?? m.receivedAt)
              : m.receivedAt),
    dining: _looksFood(m.subject),
    mailKind: d.kind == MailKind.notTransaction && byOldRule
        ? MailKind.receipt.wire
        : d.kind.wire,
    dueDate: d.dueDate,
    sure: sure,
  );
}

/// The email shows a purchase that is not the person's own paid payment:
/// one booked to pay later ("nothing has been charged", "due at the
/// property"), or someone else's receipt relayed through a chat, a mention
/// or a forward. It may still be asked about ("Did you pay this?"), but it
/// is never booked as a payment by itself.
bool notOwnPaidPurchase(ReceiptMessage m, List<String> lines) {
  final text = '${m.subject}\n${lines.join('\n')}'.toLowerCase();
  final payLater = RegExp(
    r"nothing (has been|was|is|will be) charged|"
    r"(has|have|was|were) not (yet )?been charged|not (been )?charged yet|"
    r"haven't been charged|hasn't been charged|\bpay later\b|"
    r"due at (the )?(property|hotel|venue|check-?in)|"
    r"pay (the hotel|at the property|at the hotel|on arrival|at check-?in)|"
    r"you('ll| will) pay [^.\n]{0,40}directly",
  ).hasMatch(text);
  if (payLater) return true;
  final from = m.from.toLowerCase();
  final relayer = RegExp(
    r'chat-noreply@google\.com|@slack\.com|@slackmail|@teams\.microsoft|'
    r'@microsoft\.teams|@whatsapp|@discord(app)?\.com|@facebookmail\.com|'
    r'@messenger\.com|@telegram',
  ).hasMatch(from);
  final relayed = RegExp(
    r'mentioned you|shared (a|an|this) [a-z ]{0,20}with you|'
    r'^\s*(fwd?|fw):|-{3,} ?forwarded message|-{3,} ?original message|'
    r"you're receiving this because you were mentioned",
    multiLine: true,
  ).hasMatch(text);
  return relayer || relayed;
}

/// Sign-in codes, failed payments and shipping updates never confirm, even
/// when an older, looser rule would have read a total.
bool _hardNo(MailDetection d) =>
    RegExp(r'otp|failed|shipping|promo').hasMatch(d.reason);

DateTime _sameDayOr(DateTime day, DateTime receivedAt) =>
    day.year == receivedAt.year &&
        day.month == receivedAt.month &&
        day.day == receivedAt.day
    ? receivedAt
    : day;

/// Adds the detector's kind to a merchant-specific parse (noon, Talabat,
/// Careem): their own parsers know the layout, the detector knows a refund
/// or a renewal reminder from an order.
ParsedReceipt _withKind(ParsedReceipt r, MailDetection d, {bool hold = false}) {
  final sold =
      r.stage == ReceiptStage.confirmed || r.stage == ReceiptStage.accepted;
  final refund = d.kind == MailKind.refund;
  final String kind;
  if (refund) {
    kind = MailKind.refund.wire;
  } else if (sold) {
    kind = d.kind.isSpend ? d.kind.wire : MailKind.order.wire;
  } else {
    kind = d.kind.wire;
  }
  final total = r.totalMinor ?? (refund ? d.amountMinor : null);
  // A layout checked against real email is sure of its total; the others
  // (synthetic Talabat and Careem layouts) only when the any-sender
  // detector read the same paid total.
  final sure =
      !refund &&
      !hold &&
      r.stage == ReceiptStage.confirmed &&
      r.totalMinor != null &&
      (r.verified ||
          (d.kind.isSpend && d.amountMinor == r.totalMinor && d.paid));
  return ParsedReceipt(
    messageId: r.messageId,
    kind: r.kind,
    stage: refund && total != null ? ReceiptStage.confirmed : r.stage,
    merchantName: r.merchantName,
    venue: r.venue,
    orderId: r.orderId,
    totalMinor: total,
    subtotalMinor: r.subtotalMinor,
    currency: r.totalMinor == null && refund
        ? (d.currency ?? r.currency)
        : r.currency,
    cardLast4: r.cardLast4,
    items: r.items,
    fees: r.fees,
    discounts: r.discounts,
    cashbackMinor: r.cashbackMinor,
    dining: r.dining,
    verified: r.verified,
    when: r.when,
    mailKind: kind,
    dueDate: d.dueDate,
    sure: sure,
  );
}

/// Parses one email. Never throws: anything unreadable comes back as
/// [ReceiptStage.unknown] with no amounts.
ParsedReceipt parseReceipt(ReceiptMessage m) {
  try {
    final lines = _bodyLines(m);
    final d = detectMail(
      from: m.from,
      subject: m.subject,
      body: m.body,
      receivedAt: m.receivedAt,
      isHtml: m.isHtml,
    );
    final from = m.from.toLowerCase();
    final hold = notOwnPaidPurchase(m, lines);
    if (from.contains('noon.com')) {
      return _withKind(_noon(m, lines), d, hold: hold);
    }
    if (from.contains('talabat')) {
      return _withKind(
        _marketplace(m, lines, MerchantKind.talabat, 'Talabat'),
        d,
        hold: hold,
      );
    }
    if (from.contains('careem')) {
      return _withKind(
        _marketplace(m, lines, MerchantKind.careem, 'Careem'),
        d,
        hold: hold,
      );
    }
    return _generic(m, lines, d);
  } catch (_) {
    return ParsedReceipt(
      messageId: m.id,
      kind: MerchantKind.other,
      stage: ReceiptStage.unknown,
      merchantName: 'Unknown',
      when: m.receivedAt,
    );
  }
}

// ---- paper receipt (on-device OCR text, #427) --------------------------------

/// Parses OCR text off a paper receipt the person chose to scan. The
/// merchant is the first plausible shop line; the total reuses the email
/// sorter, with a bare-number fallback ("TOTAL 45.00" carries no currency
/// on paper). Review-before-save is the caller's job: this never books
/// anything, and a missing total stays missing rather than guessed from
/// the largest figure (which is often the cash tendered or a limit).
ParsedReceipt parsePaperReceipt(String text, {DateTime? now}) {
  final lines = _lines(text);
  final s = _sort(lines);
  var total = s.total;
  if (total == null) {
    final bare = RegExp(
      r'^(?:grand\s+total|total|amount\s+(?:paid|charged|due)|balance\s+due)\b[^0-9-]*(-?[\d,]+(?:\.\d{1,2})?)\s*$',
      caseSensitive: false,
    );
    for (final l in lines) {
      final m = bare.firstMatch(l);
      if (m != null) {
        total = _minor(m.group(1)!);
        if (total != null) break;
      }
    }
  }
  String? merchant;
  for (final l in lines.take(6)) {
    final t = l.trim();
    if (t.length < 2 || t.length > 48) continue;
    if (!RegExp(r'[A-Za-z]').hasMatch(t)) continue;
    if (RegExp(
      r'^(tax invoice|invoice|receipt|vat|trn|tel|phone|www\.|http|total|subtotal|date|time|cashier|table|order)\b',
      caseSensitive: false,
    ).hasMatch(t)) {
      continue;
    }
    if (RegExp(r'\d{2}[/-]\d{2}[/-]\d{2,4}').hasMatch(t)) continue;
    merchant = t;
    break;
  }
  var when = _findWhen(lines);
  if (when == null) {
    final dm = RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{4})\b')
        .firstMatch(lines.join('\n'));
    if (dm != null) {
      final d = int.parse(dm.group(1)!), mo = int.parse(dm.group(2)!);
      if (d >= 1 && d <= 31 && mo >= 1 && mo <= 12) {
        when = DateTime(int.parse(dm.group(3)!), mo, d, 12);
      }
    }
  }
  return ParsedReceipt(
    messageId: 'paper-scan',
    kind: MerchantKind.other,
    stage: total != null ? ReceiptStage.confirmed : ReceiptStage.unknown,
    merchantName: merchant ?? 'Unknown',
    totalMinor: total,
    subtotalMinor: s.subtotal,
    currency: s.currency,
    items: s.items,
    fees: s.fees,
    discounts: s.discounts,
    cashbackMinor: s.cashback,
    cardLast4: _findLast4(lines),
    when: when ?? now ?? DateTime.now(),
  );
}
