/// Merchant normalisation and the curated UAE merchant dictionary.
///
/// Everything here is deterministic and offline: raw card/SMS descriptors such
/// as "CARREFOUR MOE DUBAI AE 0123" are cleaned and matched against the
/// dictionary (first match wins). Port of `app/services/merchants.py`; the
/// dictionary itself is generated from the Python source of truth
/// (`merchant_dictionary.dart`).
library;

import 'merchant_dictionary.dart';
import 'merchant_overlay.dart';
import 'types.dart';

final _ws = RegExp(r'\s+');
final _leadingNoise = RegExp(
  r'^(?:(?:POS|PUR|PURCHASE|ECOM|E-COM|ONLINE|CARD|DEBIT|VISA|MASTERCARD|MC|RECURRING|CONTACTLESS|NFC)'
  r'(?:\s+(?:PURCHASE|PAYMENT|TXN|TRANSACTION))?[\s:*\-]+)+',
);
final _gatewayPrefix = RegExp(
  r'^(?:PAYFORT|PAYPAL|PAYTABS|TELR|NETWORK(?:\s+INTL)?|CCAVENUE|2CHECKOUT|'
  r'ADYEN|WORLDPAY|NGENIUS|MASHREQ\s+PAY|FAB\s+PAY|SQ|SQU|TST|CKO|'
  r'CHECKOUT\.COM|STRIPE|PAY\.GOV|WWW|HTTPS?://)[\s*:\-/]+',
);
const _cities =
    r'DUBAI|ABU\s?DHABI|SHARJAH|AJMAN|RAS\s?AL\s?KHAIMAH|RAK|FUJAIRAH|AL\s?AIN|UMM\s?AL\s?QUWAIN|UAQ|'
    r'DXB|AUH|SHJ|LONDON|NEW\s?YORK|SINGAPORE|MUMBAI|DOHA|RIYADH';
const _countries =
    r'AE|ARE|UAE|UNITED\s?ARAB\s?EMIRATES|US|USA|GB|GBR|UK|IN|IND|SG|SGP|QA|SA';
final _trailingLocation = RegExp('(?:[\\s,\\-]+(?:$_cities|$_countries))+\$');
final _trailingRef = RegExp(r'[\s#*\-]*\d{3,}$');
final _trailingCcy = RegExp(r'\s+(?:AED|USD|EUR|GBP)\s*[\d.,]*$');

class MerchantEntry {
  MerchantEntry(this.name, this.category, this.pattern, this.direction);
  final String name;

  /// Slug of a default category.
  final String category;
  final RegExp pattern;
  final Direction? direction;
}

MerchantEntry _overlayEntry(OverlayEntry e) {
  final aliases = [...e.$3]..sort((a, b) => b.length.compareTo(a.length));
  final pattern =
      '(?<![A-Z0-9])(?:${aliases.map(RegExp.escape).join('|')})(?![A-Z0-9])';
  return MerchantEntry(e.$1, e.$2, RegExp(pattern), null);
}

/// Traps first, then the generated dictionary, then the hand overlay:
/// a lookalike beats the brand it resembles, and a generated entry keeps
/// winning over the overlay where both know a merchant.
final List<MerchantEntry> merchantDictionary = [
  for (final e in merchantTraps) _overlayEntry(e),
  for (final (name, category, pattern, direction) in rawMerchantDictionary)
    MerchantEntry(name, category, RegExp(pattern), direction),
  for (final e in merchantOverlay) _overlayEntry(e),
];

String _stripSet(String s, String chars) {
  var a = 0, b = s.length;
  while (a < b && chars.contains(s[a])) {
    a++;
  }
  while (b > a && chars.contains(s[b - 1])) {
    b--;
  }
  return s.substring(a, b);
}

/// Upper-cases the descriptor and strips POS/gateway prefixes, trailing
/// city/country and reference numbers.
String cleanDescriptor(String raw) {
  var s = raw.toUpperCase().replaceAll(' ', ' ').replaceAll(_ws, ' ').trim();
  for (var i = 0; i < 2; i++) {
    s = s.replaceFirst(_leadingNoise, '');
    s = s.replaceFirst(_gatewayPrefix, '');
  }
  String? prev;
  while (prev != s) {
    prev = s;
    s = s.replaceFirst(_trailingLocation, '');
    s = s.replaceFirst(_trailingCcy, '');
    s = s.replaceFirst(_trailingRef, '');
    s = _stripSet(s, ' -*#,.');
  }
  return s;
}

/// Arabic spellings of merchants an Arabic alert names, mapped to the Latin
/// name the dictionary matches, so "كارفور" and "CARREFOUR MOE" are one
/// merchant for categories and dedupe. Whole words only.
const _arabicBrands = <String, String>{
  'كارفور': 'CARREFOUR',
  'لولو': 'LULU',
  'سبينس': 'SPINNEYS',
  'سبينيس': 'SPINNEYS',
  'ويتروز': 'WAITROSE',
  'تعاونية الاتحاد': 'UNION COOP',
  'الاتحاد التعاونية': 'UNION COOP',
  'طلبات': 'TALABAT',
  'ديليفرو': 'DELIVEROO',
  'نون': 'NOON',
  'كريم': 'CAREEM',
  'أوبر': 'UBER',
  'اوبر': 'UBER',
  'سالك': 'SALIK',
  'إينوك': 'ENOC',
  'اينوك': 'ENOC',
  'أدنوك': 'ADNOC',
  'ادنوك': 'ADNOC',
  'ديوا': 'DEWA',
  'هيئة كهرباء ومياه دبي': 'DEWA',
  'ستاربكس': 'STARBUCKS',
  'ماكدونالدز': 'MCDONALDS',
  'كنتاكي': 'KFC',
  'أمازون': 'AMAZON',
  'امازون': 'AMAZON',
  'طيران الإمارات': 'EMIRATES AIRLINE',
  'طيران الامارات': 'EMIRATES AIRLINE',
  'نستو': 'NESTO',
  'البيك': 'AL BAIK',
  'باركن': 'PARKIN',
  'سيفورا': 'SEPHORA',
  'هيئة الطرق والمواصلات': 'RTA',
  'اتصالات': 'ETISALAT',
  'برجر كنج': 'BURGER KING',
  'بيتزا هت': 'PIZZA HUT',
  'كوستا': 'COSTA COFFEE',
  'نمشي': 'NAMSHI',
  'ايكيا': 'IKEA',
  'هوم سنتر': 'HOME CENTRE',
  'شرف دي جي': 'SHARAF DG',
  'زارا': 'ZARA',
  'تابي': 'TABBY',
  'تمارا': 'TAMARA',
  'نتفليكس': 'NETFLIX',
  'فلاي دبي': 'FLYDUBAI',
  'العربية للطيران': 'AIR ARABIA',
  'جرير': 'JARIR',
};
final _arabicLetter = RegExp('[\u0600-\u06FF]');
final _arabicBrandRe = RegExp(
  '(?<![\u0600-\u06FF])(?:${(_arabicBrands.keys.toList()..sort((a, b) => b.length - a.length)).join('|')})(?![\u0600-\u06FF])',
);

/// Replaces the Arabic merchant names in [raw] that [_arabicBrands] knows
/// with their Latin names; anything else is left as it is.
String latinBrands(String raw) => _arabicLetter.hasMatch(raw)
    ? raw.replaceAllMapped(_arabicBrandRe, (m) => _arabicBrands[m[0]]!)
    : raw;

MerchantEntry? matchEntry(String? raw, [Direction? direction]) {
  if (raw == null || raw.isEmpty) return null;
  raw = latinBrands(raw);
  final cleaned = cleanDescriptor(raw);
  final full = raw.toUpperCase().replaceAll(_ws, ' ');
  for (final e in merchantDictionary) {
    if (e.direction != null && direction != null && e.direction != direction) {
      continue;
    }
    if (e.pattern.hasMatch(cleaned) || e.pattern.hasMatch(full)) return e;
  }
  // Generic shop-type words a bank descriptor spells out, with a branch
  // number or city between them ("DEPARTMENT 5 STORE"): the type itself
  // is the category, no brand is invented.
  if (RegExp(r'\bDEPARTMENT\b.*\bSTORE\b').hasMatch(cleaned)) {
    return MerchantEntry('Department Store', 'shopping', RegExp(r'.'), null);
  }
  return null;
}

/// Python's `str.title()`: first letter of every run of letters upper-case,
/// the rest lower-case.
String pythonTitle(String s) {
  final b = StringBuffer();
  var prevLetter = false;
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final isLetter = ch.toLowerCase() != ch.toUpperCase();
    if (isLetter) {
      b.write(prevLetter ? ch.toLowerCase() : ch.toUpperCase());
    } else {
      b.write(ch);
    }
    prevLetter = isLetter;
  }
  return b.toString();
}

/// Canonical merchant name: dictionary hit, else the cleaned descriptor in
/// title case.
String? normalizeMerchant(String? raw, [Direction? direction]) {
  if (raw == null || raw.trim().isEmpty) return null;
  final entry = matchEntry(raw, direction);
  if (entry != null) return entry.name;
  final cleaned = pythonTitle(cleanDescriptor(raw));
  final cut = cleaned.length > 160 ? cleaned.substring(0, 160) : cleaned;
  return cut.isEmpty ? null : cut;
}

String? guessCategorySlug(String? raw, [Direction? direction]) =>
    matchEntry(raw, direction)?.category;

/// Rule key: case/whitespace-insensitive normalised merchant.
String? merchantKey(String? normalized) {
  if (normalized == null || normalized.trim().isEmpty) return null;
  final k = normalized.trim().toLowerCase().replaceAll(_ws, ' ');
  return k.length > 160 ? k.substring(0, 160) : k;
}
