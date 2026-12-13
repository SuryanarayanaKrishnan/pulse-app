/// Add-card by scan/photo: parse on-device OCR text from a card front into
/// only what Pulse may keep — issuer/product match, network, last 4 digits
/// and expiry month. Pure Dart, synthetic-testable.
///
/// Security contract (user, 2026-12-13): the full PAN, CVV, cardholder
/// name and the photo itself are NEVER returned, stored, logged or sent
/// anywhere. This parser is the choke point: it reads OCR text in memory,
/// extracts the safe fields, and drops everything else. Callers must
/// discard the image immediately after OCR and never persist OCR text.
library;

import 'catalog.dart';

/// Safe result of scanning a card front. Deliberately has no field that
/// could hold a PAN, CVV, name or image path.
class CardScanResult {
  const CardScanResult({
    this.catalogCard,
    this.issuerGuess,
    this.productGuess,
    this.network,
    this.last4,
    this.expiryMonth,
    this.expiryYear,
    this.confidence = 0,
    this.logoDomain,
  });

  /// Exact catalogue match, when issuer+product were identified.
  final CatalogCard? catalogCard;

  /// Best-guess issuer/product words for an unknown card, so the catalogue
  /// can be fetched/updated by issuer+product (never by card number) and
  /// the user can confirm/correct. Null when nothing readable was found.
  final String? issuerGuess;
  final String? productGuess;

  /// visa | mastercard | amex | unionpay | mada | null
  final String? network;

  /// Last 4 digits only.
  final String? last4;

  /// Expiry month (1-12) and 4-digit year, when printed and plausible.
  final int? expiryMonth;
  final int? expiryYear;

  /// 0..1 identification confidence; UI confirms below 0.8, always lets
  /// the user correct every field.
  final double confidence;

  /// Issuer website for its Logo.dev bank logo on scan-confirm, card and
  /// account rows; null = initials/monogram fallback. Only this public
  /// domain is ever sent to the logo service — never card data.
  final String? logoDomain;

  bool get known => catalogCard != null;
}

final _panLike = RegExp(r'(?:\d[ -]?){12,18}\d');
final _expiry = RegExp(r'\b(0[1-9]|1[0-2])\s*/\s*(\d{2}|\d{4})\b');
final _last4Masked = RegExp(
  r'(?:\*|•|x){2,}\s*(\d{4})\b',
  caseSensitive: false,
);

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _networks = {
  'visa': 'visa',
  'mastercard': 'mastercard',
  'master card': 'mastercard',
  'american express': 'amex',
  'amex': 'amex',
  'unionpay': 'unionpay',
  'mada': 'mada',
};

/// Issuer aliases as printed on UAE card fronts -> catalogue issuer names.
const _issuerAliases = {
  'emirates nbd': 'Emirates NBD',
  'enbd': 'Emirates NBD',
  'mashreq': 'Mashreq',
  'emirates islamic': 'Emirates Islamic',
  'adcb': 'ADCB',
  'abu dhabi commercial bank': 'ADCB',
  'fab': 'First Abu Dhabi Bank',
  'first abu dhabi bank': 'First Abu Dhabi Bank',
  'dubai first': 'Dubai First',
  'al hilal': 'Al Hilal Bank',
  'sharjah islamic': 'SIB',
  'sib': 'SIB',
  'adib': 'ADIB',
  'abu dhabi islamic bank': 'ADIB',
  'dubai islamic bank': 'Dubai Islamic Bank',
  'dib': 'Dubai Islamic Bank',
  'rakbank': 'RAKBANK',
  'cbd': 'CBD',
  'commercial bank of dubai': 'CBD',
  'hsbc': 'HSBC',
  'standard chartered': 'Standard Chartered',
  'citibank': 'Citibank',
  'citi': 'Citibank',
  'liv': 'Liv',
  'wio': 'Wio',
  'tabby': 'Tabby',
  'ajman bank': 'Ajman Bank',
};

/// Parse OCR text from a card front against [catalog]. [now] bounds expiry
/// plausibility (tests inject it).
CardScanResult parseCardScan(
  String ocrText,
  CardCatalog catalog, {
  DateTime? now,
}) {
  final text = _norm(ocrText);

  // Last 4: from a masked group if present, else the tail of a PAN-like
  // run. The full number is used only transiently and never returned.
  String? last4;
  final masked = _last4Masked.firstMatch(ocrText);
  if (masked != null) {
    last4 = masked.group(1);
  } else {
    for (final m in _panLike.allMatches(ocrText)) {
      final digits = m.group(0)!.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 13 && digits.length <= 19) {
        last4 = digits.substring(digits.length - 4);
      }
    }
  }

  // Expiry: first plausible MM/YY[YY] not in the past, within 12 years.
  int? expM, expY;
  final ref = now ?? DateTime.now();
  for (final m in _expiry.allMatches(ocrText)) {
    final mm = int.parse(m.group(1)!);
    var yy = int.parse(m.group(2)!);
    if (yy < 100) yy += 2000;
    if (yy >= ref.year && yy <= ref.year + 12) {
      expM = mm;
      expY = yy;
      break;
    }
  }

  String? network;
  for (final e in _networks.entries) {
    if (text.contains(e.key)) {
      network = e.value;
      break;
    }
  }

  // Issuer: longest alias hit wins (emirates islamic over emirates nbd).
  String? issuer;
  var bestLen = 0;
  for (final e in _issuerAliases.entries) {
    if (text.contains(e.key) && e.key.length > bestLen) {
      issuer = e.value;
      bestLen = e.key.length;
    }
  }

  // Product: catalogue card of that issuer whose name words all appear;
  // prefer the longest name (Skywards Infinite over Skywards).
  CatalogCard? match;
  if (issuer != null) {
    for (final c in catalog.cards.where((c) => c.issuer == issuer)) {
      final words = _norm(c.name).split(' ').where((w) => w.length > 2);
      if (words.isNotEmpty && words.every(text.contains)) {
        if (match == null || c.name.length > match.name.length) match = c;
      }
    }
  }

  // Unknown card: keep only issuer guess; product guess = leftover
  // capitalised-ish words are too risky (could be the cardholder name),
  // so product is left for the user to type/confirm.
  final confidence = match != null
      ? (last4 != null ? 0.95 : 0.85)
      : issuer != null
      ? 0.5
      : 0.0;

  return CardScanResult(
    catalogCard: match,
    issuerGuess: issuer,
    network: network ?? match?.network,
    last4: last4,
    expiryMonth: expM,
    expiryYear: expY,
    confidence: confidence,
    logoDomain: issuerLogoDomain(issuer),
  );
}

/// Duplicate guard: same issuer (or catalogue id) + same last4 already in
/// the wallet. Last4 alone is not enough — different issuers collide.
bool isDuplicateCard({
  required String? issuer,
  required String? catalogId,
  required String? last4,
  required Iterable<({String issuer, String? catalogId, String last4})>
  existing,
}) {
  if (last4 == null || last4.isEmpty) return false;
  return existing.any(
    (e) =>
        e.last4 == last4 &&
        ((catalogId != null && e.catalogId == catalogId) ||
            (issuer != null && _norm(e.issuer) == _norm(issuer))),
  );
}

/// Correct public domain per catalogue issuer, for Logo.dev bank logos.
/// Unknown issuer -> null -> monogram fallback (never guess a domain:
/// a wrong bank logo is worse than initials).
const issuerLogoDomains = <String, String>{
  'Emirates NBD': 'emiratesnbd.com',
  'Mashreq': 'mashreqbank.com',
  'Emirates Islamic': 'emiratesislamic.ae',
  'ADCB': 'adcb.com',
  'First Abu Dhabi Bank': 'bankfab.com',
  'Dubai First': 'dubaifirst.com',
  'Al Hilal Bank': 'alhilalbank.ae',
  'SIB': 'sib.ae',
  'ADIB': 'adib.ae',
  'Dubai Islamic Bank': 'dib.ae',
  'RAKBANK': 'rakbank.ae',
  'CBD': 'cbd.ae',
  'HSBC': 'hsbc.ae',
  'Standard Chartered': 'sc.com',
  'Citibank': 'citi.com',
  'Liv': 'liv.me',
  'Wio': 'wio.io',
  'Tabby': 'tabby.ai',
  'Ajman Bank': 'ajmanbank.ae',
};

String? issuerLogoDomain(String? issuer) =>
    issuer == null ? null : issuerLogoDomains[issuer];
