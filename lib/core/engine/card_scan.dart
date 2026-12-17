/// Add-card by scan/photo: parse on-device OCR text from a card front into
/// only what Pulse may keep: the catalogue match (issuer + product), the
/// network and the last 4 digits. Pure Dart, synthetic-testable.
///
/// Security contract (user, 2026-12-13): the full PAN, CVV, expiry,
/// cardholder name, the raw OCR text and the photo itself are NEVER returned, stored, logged or sent
/// anywhere. This parser is the choke point: it reads OCR text in memory,
/// extracts the safe fields, and drops everything else. Callers must
/// discard the image immediately after OCR and never persist OCR text.
library;

import '../logos/bank_domains.dart';
import 'catalog.dart';

/// Safe result of scanning a card front. Deliberately has no field that
/// could hold a PAN, CVV, expiry, name, raw OCR text or image path.
class CardScanResult {
  const CardScanResult({
    this.catalogCard,
    this.alternatives = const [],
    this.issuerGuess,
    this.productGuess,
    this.network,
    this.last4,
    this.confidence = 0,
    this.logoDomain,
  });

  /// Exact catalogue match: the issuer was read and exactly one catalogue
  /// card of that issuer has every word of its product name on the front.
  /// Null when the bank was not read or two cards fit equally well.
  final CatalogCard? catalogCard;

  /// Other catalogue cards the front could be, best first (at most 4), so
  /// the user can pick a different match in one tap. Never includes
  /// [catalogCard].
  final List<CatalogCard> alternatives;

  /// The catalogue issuer the bank name on the front maps to, so the list
  /// can open filtered to that bank and the catalogue can be updated by
  /// issuer (never by card number). Null when no bank was read.
  final String? issuerGuess;

  /// Always null: leftover words on a card front are too likely to be the
  /// cardholder's name, so the product is left for the user to pick or type.
  final String? productGuess;

  /// visa | mastercard | amex | unionpay | mada | diners | null
  final String? network;

  /// Last 4 digits only, from a masked group or a number that passes the
  /// card checksum (a misread number gives nothing rather than wrong digits).
  final String? last4;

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
final _last4Masked = RegExp(
  r'(?:\*|•|x){2,}\s*(\d{4})\b',
  caseSensitive: false,
);

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Whole-word / whole-phrase test on normalised text: "liv" must not match
/// "olivia" (a cardholder name), "fab" must not match "fabric".
bool _hasPhrase(String text, String phrase) =>
    phrase.isNotEmpty && ' $text '.contains(' $phrase ');

/// Luhn checksum: every real card number passes it, an OCR misread almost
/// never does.
bool _luhn(String digits) {
  var sum = 0;
  var alt = false;
  for (var i = digits.length - 1; i >= 0; i--) {
    var d = digits.codeUnitAt(i) - 48;
    if (alt) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
    alt = !alt;
  }
  return sum % 10 == 0;
}

const _networks = {
  'visa': 'visa',
  'mastercard': 'mastercard',
  'master card': 'mastercard',
  'american express': 'amex',
  'amex': 'amex',
  'unionpay': 'unionpay',
  'mada': 'mada',
  'diners club': 'diners',
};

/// Words in catalogue names that name a network rather than the product:
/// often printed only as a logo, so they help rank but are not required.
const _networkWords = {'visa', 'mastercard', 'amex', 'diners'};

/// Words in catalogue names that are rarely printed on the front.
const _fillerWords = {'card', 'credit', 'covered', 'the', 'and', 'by'};

/// Issuer aliases as printed on UAE card fronts -> catalogue issuer names.
const _issuerAliases = {
  'emirates nbd': 'Emirates NBD',
  'emiratesnbd': 'Emirates NBD',
  'enbd': 'Emirates NBD',
  'mashreq': 'Mashreq',
  'mashreqbank': 'Mashreq',
  'emirates islamic': 'Emirates Islamic',
  'adcb': 'ADCB',
  'abu dhabi commercial bank': 'ADCB',
  'fab': 'First Abu Dhabi Bank',
  'first abu dhabi bank': 'First Abu Dhabi Bank',
  'first abu dhabi': 'First Abu Dhabi Bank',
  'dubai first': 'Dubai First',
  'al hilal': 'Al Hilal Bank',
  'al hilal bank': 'Al Hilal Bank',
  'sharjah islamic': 'SIB',
  'sib': 'SIB',
  'adib': 'ADIB',
  'abu dhabi islamic bank': 'ADIB',
  'dubai islamic bank': 'Dubai Islamic Bank',
  'dib': 'Dubai Islamic Bank',
  'rakbank': 'RAKBANK',
  'rak bank': 'RAKBANK',
  'cbd': 'CBD',
  'commercial bank of dubai': 'CBD',
  'commercial bank international': 'Commercial Bank International',
  'cbi': 'Commercial Bank International',
  'hsbc': 'HSBC',
  'standard chartered': 'Standard Chartered',
  'citibank': 'Citibank',
  'citi': 'Citibank',
  'liv': 'Liv',
  'wio': 'Wio',
  'tabby': 'Tabby',
  'ajman bank': 'Ajman Bank',
  'al masraf': 'Al Masraf',
  'mawarid': 'Mawarid',
  'deem': 'Deem Finance',
  'deem finance': 'Deem Finance',
  'nbf': 'NBF',
  'national bank of fujairah': 'NBF',
  'nbq': 'National Bank of Umm Al Quwain',
  'national bank of umm al quwain': 'National Bank of Umm Al Quwain',
  'united arab bank': 'United Arab Bank',
  'uab': 'United Arab Bank',
  'aafaq': 'Aafaq Islamic Finance',
  'invest bank': 'Invest Bank',
  'ruya': 'Ruya Bank',
};

/// Network names that are also an issuer: only the issuer when no bank
/// name is printed (an Emirates NBD Amex card is Emirates NBD's).
const _networkIssuers = {
  'american express': 'American Express',
  'amex': 'American Express',
};

({List<String> core, List<String> net, String phrase}) _productWords(
  String name,
) {
  final clean = _norm(name.replaceAll(RegExp(r'\([^)]*\)'), ' '));
  final words = clean.split(' ').where((w) => w.isNotEmpty);
  final core = <String>[];
  final net = <String>[];
  for (final w in words) {
    if (_networkWords.contains(w)) {
      net.add(w);
    } else if (!_fillerWords.contains(w) && w.length >= 2) {
      core.add(w);
    }
  }
  return (core: core, net: net, phrase: clean);
}

/// How well [c]'s product name fits [text]: null when a required word is
/// missing or its network contradicts the one printed.
(int core, int net)? _fit(CatalogCard c, String text, String? network) {
  if (network != null && c.network != null && c.network != network) {
    return null;
  }
  final w = _productWords(c.name);
  if (w.core.isEmpty) {
    // "Z Card", "X Card", "Credit Card": only the whole name will do.
    return _hasPhrase(text, w.phrase) ? (1, 0) : null;
  }
  if (!w.core.every((x) => _hasPhrase(text, x))) return null;
  // A network word in the name ("Smiles Visa Platinum") must agree with
  // the network printed, when one was read; it also ranks the fit.
  if (network != null && w.net.any((n) => n != network)) return null;
  return (w.core.length, w.net.where((n) => n == network).length);
}

/// Words of [c]'s product name printed on the front; 0 when its network
/// contradicts the printed one.
int _partial(CatalogCard c, String text, String? network) {
  final w = _productWords(c.name);
  if (network != null &&
      ((c.network != null && c.network != network) ||
          w.net.any((n) => n != network))) {
    return 0;
  }
  return w.core.where((x) => _hasPhrase(text, x)).length;
}

int _cmp((int, int) a, (int, int) b) =>
    a.$1 != b.$1 ? b.$1.compareTo(a.$1) : b.$2.compareTo(a.$2);

/// Parse OCR text from a card front against [catalog]. Pure and
/// synchronous: the OCR text is only read here, never kept or returned.
CardScanResult parseCardScan(String ocrText, CardCatalog catalog) {
  final text = _norm(ocrText);

  // Last 4: from a masked group if present, else the tail of a number that
  // passes the card checksum. The full number exists only in this local
  // variable for the length of the loop and is never returned.
  String? last4;
  final masked = _last4Masked.firstMatch(ocrText);
  if (masked != null) {
    last4 = masked.group(1);
  } else {
    for (final m in _panLike.allMatches(ocrText)) {
      final digits = m.group(0)!.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 13 && digits.length <= 19 && _luhn(digits)) {
        last4 = digits.substring(digits.length - 4);
        break;
      }
    }
  }

  String? network;
  for (final e in _networks.entries) {
    if (_hasPhrase(text, e.key)) {
      network = e.value;
      break;
    }
  }

  // Issuer: longest whole-phrase alias wins (emirates islamic over
  // emirates). A network-issuer (American Express) only when no bank is.
  String? issuer;
  var bestLen = 0;
  for (final e in _issuerAliases.entries) {
    if (e.key.length > bestLen && _hasPhrase(text, e.key)) {
      issuer = e.value;
      bestLen = e.key.length;
    }
  }
  if (issuer == null) {
    for (final e in _networkIssuers.entries) {
      if (_hasPhrase(text, e.key)) {
        issuer = e.value;
        break;
      }
    }
  }

  // Product: every required word of the catalogue name printed as a whole
  // word; the most specific fit wins. A tie is not exact: both become
  // alternatives and the user picks.
  final pool = issuer == null
      ? catalog.cards
      : catalog.cards.where((c) => c.issuer == issuer).toList();
  final fits = <(CatalogCard, (int, int))>[
    for (final c in pool)
      if (_fit(c, text, network) case final f?) (c, f),
  ]..sort((a, b) => _cmp(a.$2, b.$2));
  CatalogCard? match;
  if (issuer != null && fits.isNotEmpty) {
    final tie = fits.length > 1 && _cmp(fits[0].$2, fits[1].$2) == 0;
    if (!tie) match = fits.first.$1;
  }

  // Alternatives: other full fits first (without a bank, only names of two
  // or more words, to stay meaningful), then partial fits of that bank.
  final alternatives = <CatalogCard>[
    for (final f in fits)
      if (f.$1 != match && (issuer != null || f.$2.$1 >= 2)) f.$1,
  ];
  if (issuer != null) {
    final partial =
        [
          for (final c in pool)
            if (c != match &&
                !alternatives.contains(c) &&
                _partial(c, text, network) > 0)
              c,
        ]..sort(
          (a, b) =>
              _partial(b, text, network).compareTo(_partial(a, text, network)),
        );
    alternatives.addAll(partial);
  }

  final confidence = match != null
      ? (last4 != null ? 0.95 : 0.85)
      : issuer != null
      ? 0.5
      : alternatives.isNotEmpty
      ? 0.3
      : 0.0;

  return CardScanResult(
    catalogCard: match,
    alternatives: List.unmodifiable(alternatives.take(4)),
    issuerGuess: issuer,
    network: network ?? match?.network,
    last4: last4,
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

/// Public domain for [issuer]'s Logo.dev bank logo: the same confirmed map
/// the bank logos on card and account rows use, so the scan-confirm logo
/// always matches them. Unknown issuer -> null -> monogram fallback (never
/// guess a domain: a wrong bank logo is worse than initials).
String? issuerLogoDomain(String? issuer) =>
    issuer == null ? null : bankLogoDomain(issuer);
