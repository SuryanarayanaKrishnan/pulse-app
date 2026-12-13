import '../../data/models.dart';
import '../engine/merchants.dart';
import 'brand_domains.dart';

/// The website whose logo stands for [merchant], or null when the row should
/// keep its initials: an unknown or local shop, a person, a move of money, a
/// pharmacy or clinic, or a name too unsure to call.
///
/// Works on the merchant name as Pulse shows it or as the bank wrote it
/// ("CARREFOUR MOE DUBAI AE", "TALABAT*ORDER 8812", "SQ *SHAKE SHACK",
/// "A payment to Five Guys", "Virgin Megastore - Mirdif", "كارفور"). It runs
/// on the phone; only the returned website is ever sent anywhere.
String? merchantLogoDomain(String merchant, SpendCategory category) {
  if (category.isTransfer || _skippedCategories.contains(category.id)) {
    return null;
  }
  final entry = matchEntry(merchant);
  if (entry != null &&
      (_skippedCategories.contains(entry.category) ||
          _noLogoEntries.contains(entry.name))) {
    return null;
  }
  final key = merchantKeyForLogo(merchant);
  if (_careWords.hasMatch(key) || _notTheBrand.hasMatch(key)) return null;
  // The cleaned name itself is the most specific answer: "YOUTUBE PREMIUM"
  // is YouTube even though the dictionary files it under Google.
  final own = _lookup(key);
  if (own != null) return own;
  if (entry == null) return null;
  final hit = _lookup(brandKey(entry.name));
  // A brand whose name is also an everyday word ("COSTA", "SUBWAY") is only
  // trusted when the cleaned name says so, never from a word inside a longer
  // name: "COSTA CRUISES" and "SUBWAY STATION KIOSK" keep their initials.
  if (hit == null || _everydayWordDomains.contains(hit)) return null;
  return hit;
}

/// [merchant] cleaned the way brand names in [brandDomains] are written:
/// Arabic brand names in Latin letters, upper-case, payment wording,
/// gateway prefixes, store numbers and UAE place names taken off.
String merchantKeyForLogo(String merchant) {
  var s = _latin(merchant);
  s = brandKey(cleanDescriptor(s));
  for (var i = 0; i < 2; i++) {
    s = s.replaceFirst(_leadingWords, '');
  }
  String? prev;
  while (prev != s) {
    prev = s;
    s = s.replaceFirst(_trailingPlace, '').trim();
  }
  return s;
}

/// Upper-case, apostrophes dropped, separators turned into spaces, so
/// "Nando's", "NANDOS" and "NANDO'S - CITY WALK" all start "NANDOS".
String brandKey(String s) => s
    .toUpperCase()
    .replaceAll(RegExp("['’`]"), '')
    .replaceAll(RegExp(r'[*_/\\|·:;()\[\]#,"%-]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String? _lookup(String key) {
  if (key.isEmpty) return null;
  final exact = _exact[key];
  if (exact != null) return exact;
  for (final (alias, domain) in _prefixes) {
    if (key.length > alias.length &&
        key.startsWith(alias) &&
        key[alias.length] == ' ') {
      return domain;
    }
    if (key == alias) return domain;
  }
  return null;
}

/// Names that are also everyday words or other businesses' names. These
/// match only when they are the whole name: "MANGO" is the fashion shop,
/// "MANGO TREE RESTAURANT" is not.
const _exactOnly = {
  'ACE',
  'APPLE',
  'BOLT',
  'CARIBOU',
  'COSTA',
  'CRF',
  'DDF',
  'DU',
  'DUNKIN',
  'GAP',
  'GEMS',
  'GOOGLE',
  'INDIGO',
  'JARIR',
  'JUMBO',
  'LULU',
  'LUSH',
  'MANGO',
  'MUJI',
  'NOL',
  'NOON',
  'NOTION',
  'OSN',
  'PRET',
  'PSN',
  'PUMA',
  'SKI',
  'SPLASH',
  'SSS',
  'SUBWAY',
  'TESLA',
  'VOX',
  'XBOX',
};

final Map<String, String> _exact = {
  for (final MapEntry(key: domain, value: names) in brandDomains.entries)
    for (final n in names) brandKey(n): domain,
};

final List<(String, String)> _prefixes = [
  for (final MapEntry(key: domain, value: names) in brandDomains.entries)
    for (final n in names)
      if (!_exactOnly.contains(brandKey(n))) (brandKey(n), domain),
]..sort((a, b) => b.$1.length.compareTo(a.$1.length));

/// Websites of brands with a name that is also an everyday word.
final Set<String> _everydayWordDomains = {
  for (final MapEntry(key: domain, value: names) in brandDomains.entries)
    if (names.any((n) => _exactOnly.contains(brandKey(n)))) domain,
};

/// Names that look like a known brand but are a different business, or a
/// part of a group with its own logo we could not confirm.
final _notTheBrand = RegExp(
  r'^(?:COSTA CRUISES?|SUBWAY STATION|METRO STATION|'
  r'AMAZON WEB SERVICES|AWS|BOOTS (?:SHOES|FOOTWEAR)|'
  r'MAX (?:RESTAURANT|CAFE)|VIVA (?:TELECOM|BAHRAIN|KUWAIT)|'
  r'APPLE PHARMACY|MANGO TREE|LULU EXCHANGE)\b',
);

/// Categories whose rows never ask for a logo.
const _skippedCategories = {
  'health',
  'salary',
  'income',
  'transfer',
  'cc_payment',
  'fees',
  'family',
  'savings',
  'car_loan',
  'home_loan',
};

/// Dictionary entries that are kinds of payment, not shops.
const _noLogoEntries = {
  'Salary',
  'Card Payment',
  'Bank Fees',
  'ATM Withdrawal',
  'Remittance',
  'Transfer',
  'Car Loan',
  'Home Loan',
  'Insurance',
  'Ejari',
};

/// Never ask about care: a shop with one of these words keeps its initials.
final _careWords = RegExp(
  r'\b(?:PHARMACY|PHARMA|CLINIC|HOSPITAL|MEDICAL|MEDICARE|MEDCARE|DENTAL|'
  r'DENTIST|HEALTH|HEALTHCARE|LAB|LABORATORY|DIAGNOSTIC|OPTICAL|OPTICIAN|'
  r'PHYSIO|THERAPY|IVF|FERTILITY)\b',
);

/// Wording a bank puts before the shop's name.
final _leadingWords = RegExp(
  r'^(?:A PAYMENT TO|PAYMENT TO|PAYMENT AT|PURCHASE AT|PAID TO|SPENT AT|AT|'
  r'TO|MAF|POS|ECOM|APPLE PAY|GOOGLE PAY|SAMSUNG PAY) ',
);

/// UAE areas, malls and airports a bank adds after the shop's name, plus
/// store numbers.
final _trailingPlace = RegExp(
  r' (?:\d+|T[123]|DXB|AUH|SHJ|DUBAI|ABU DHABI|SHARJAH|AJMAN|AL AIN|RAK|'
  r'FUJAIRAH|AE|UAE|ARE|MIRDIF|AL BARSHA|BARSHA|BUSINESS BAY|CITY WALK|'
  r'SATWA|IBN BATTUTA|DUBAI MALL|THE DUBAI MALL|MALL OF THE EMIRATES|MOE|'
  r'JBR|MARINA|DUBAI MARINA|DEIRA|BUR DUBAI|AL QUOZ|AL SEEF|JLT|DIFC|'
  r'DOWNTOWN|KARAMA|AL KARAMA|AL WASL|SILICON OASIS|DSO|MOTOR CITY|JVC|'
  r'ARABIAN RANCHES|AL NAHDA|QUSAIS|AL QUSAIS|MUHAISNAH|FESTIVAL CITY|'
  r'DUBAI FESTIVAL CITY|DFC|NAKHEEL MALL|DUBAI HILLS|DUBAI HILLS MALL|'
  r'YAS MALL|YAS ISLAND|AL WAHDA|MARINA MALL|CITY CENTRE|CITY CENTER|'
  r'DEIRA CITY CENTRE|MIRDIF CITY CENTRE|TERMINAL [123]|AIRPORT|LLC|L L C|'
  r'FZ LLC|FZE|FZCO|BR|BRANCH)$',
);

final _arabicName = RegExp(
  '(?<![؀-ۿ])(?:${(arabicBrandNames.keys.toList()..sort((a, b) => b.length - a.length)).join('|')})(?![؀-ۿ])',
);
final _arabicLetter = RegExp('[؀-ۿ]');

String _latin(String s) => _arabicLetter.hasMatch(s)
    ? s.replaceAllMapped(_arabicName, (m) => arabicBrandNames[m[0]]!)
    : s;
