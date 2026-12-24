/// Registry of supported UAE institutions: names, aliases and SMS sender IDs.
///
/// Port of `app/services/institutions.py` (pulse-api). Pure Dart.
library;

final _nonAlnum = RegExp(r'[^a-z0-9]+');

/// Lower-cases and strips everything but letters and digits.
String normName(String value) => value.toLowerCase().replaceAll(_nonAlnum, '');

class Institution {
  const Institution({
    required this.key,
    required this.name,
    this.aliases = const [],
    this.smsSenders = const [],
    this.textMarkers = const [],
    this.emailDomains = const [],
  });

  /// Canonical key stored on transactions and used as the parser id.
  final String key;
  final String name;
  final List<String> aliases;
  final List<String> smsSenders;
  final List<String> textMarkers;

  /// Domains the bank's alert and statement emails come from (`from:` in the
  /// Gmail search). Subdomains count ("alerts.emiratesnbd.com").
  final List<String> emailDomains;

  List<String> get allNames => [key, name, ...aliases];
}

class InstitutionRegistry {
  InstitutionRegistry(Iterable<Institution> items)
    : _items = {for (final i in items) i.key: i};

  final Map<String, Institution> _items;

  Iterable<Institution> get all => _items.values;
  List<String> get keys => _items.keys.toList();
  Institution? get(String key) => _items[key];

  /// Maps free text ("Emirates NBD", "enbd", "ENBD Bank") to its key.
  String? resolveKey(String? name) {
    if (name == null || name.trim().isEmpty) return null;
    final n = normName(name);
    for (final inst in _items.values) {
      if (inst.allNames.map(normName).contains(n)) return inst.key;
    }
    // "Emirates NBD Credit Card" style: an alias contained in the string
    // (longest alias wins).
    var bestLen = 0;
    String? best;
    for (final inst in _items.values) {
      for (final alias in inst.allNames) {
        final a = normName(alias);
        if (a.length >= 4 && n.contains(a) && a.length > bestLen) {
          bestLen = a.length;
          best = inst.key;
        }
      }
    }
    return best;
  }

  /// Sender IDs delivered with the signed `parser_rules` pack, by institution
  /// key: a bank that starts texting from a new sender ID is understood
  /// without an app build.
  Map<String, Set<String>> _remoteSenders = const {};

  /// Replaces the downloaded sender IDs. Unknown institutions are ignored.
  void setRemoteSenders(Map<String, Iterable<String>> senders) {
    _remoteSenders = {
      for (final e in senders.entries)
        if (_items.containsKey(e.key))
          e.key: {for (final s in e.value) normName(s)}..remove(''),
    };
  }

  /// Every sender ID the app can parse: the built-in ones plus those the
  /// signed pack added. The Android SMS filter is built from this, so a
  /// sender the parser understands is never dropped before it gets there.
  List<String> get allSmsSenders => [
    for (final i in _items.values) ...i.smsSenders,
    for (final e in _remoteSenders.entries) ...e.value,
  ];

  /// Email domains delivered with the signed `parser_rules` pack
  /// (`email_domains`), by institution key.
  Map<String, Set<String>> _remoteDomains = const {};

  void setRemoteEmailDomains(Map<String, Iterable<String>> domains) {
    _remoteDomains = {
      for (final e in domains.entries)
        if (_items.containsKey(e.key))
          e.key: {
            for (final d in e.value)
              if (RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$')
                  .hasMatch(d.toLowerCase()))
                d.toLowerCase(),
          },
    };
  }

  /// Every bank email domain, built-in and from the pack, by institution key.
  Map<String, Set<String>> get emailDomainsByKey => {
    for (final i in _items.values)
      i.key: {...i.emailDomains, ...?_remoteDomains[i.key]},
  };

  /// The institution an email address belongs to, by its domain (or a
  /// subdomain of it). `Name <alerts@info.emiratesnbd.com>` works too.
  String? fromEmailAddress(String? address) {
    if (address == null) return null;
    final at = address.lastIndexOf('@');
    if (at < 0) return null;
    final domain = address
        .substring(at + 1)
        .split('>')
        .first
        .trim()
        .toLowerCase();
    if (domain.isEmpty) return null;
    for (final e in emailDomainsByKey.entries) {
      for (final d in e.value) {
        if (domain == d || domain.endsWith('.$d')) return e.key;
      }
    }
    return null;
  }

  String? fromSender(String? sender) {
    if (sender == null || sender.isEmpty) return null;
    final n = normName(sender);
    for (final inst in _items.values) {
      if (inst.smsSenders.map(normName).contains(n)) return inst.key;
    }
    for (final e in _remoteSenders.entries) {
      if (e.value.contains(n)) return e.key;
    }
    // The bank's id with an alert suffix ("ADCBAlert", "ENBD-SMS",
    // "MashreqAlerts").
    final bare = n.replaceFirst(_alertSuffix, '');
    if (bare != n && bare.length >= 3) return fromSender(bare);
    // Sender names stop at eleven letters, so a long bank name arrives cut
    // short ("EmiratesIsl"). One bank only may start that way: "Emirates"
    // fits two and is an airline.
    if (n.length >= 8) {
      final cut = {
        for (final i in _items.values)
          if ([i.name, ...i.aliases].any((x) => normName(x).startsWith(n)))
            i.key,
      };
      if (cut.length == 1) return cut.single;
    }
    return null;
  }

  static final _alertSuffix = RegExp(
    r'(?:alerts?|sms|info|notify|notifications?|txn|banking)$',
  );
}

/// The institutions the app understands (the backend's twelve, then Al Hilal,
/// Sharjah Islamic, Dubai First and Standard Chartered, read on the phone).
final institutions = InstitutionRegistry(const [
  Institution(
    key: 'enbd',
    name: 'Emirates NBD',
    aliases: ['ENBD', 'Emirates National Bank of Dubai'],
    smsSenders: ['ENBD', 'EmiratesNBD', 'Emirates NBD'],
    textMarkers: ['EMIRATES NBD', 'EMIRATESNBD.COM', 'ENBD'],
    emailDomains: ['emiratesnbd.com'],
  ),
  Institution(
    key: 'adcb',
    name: 'ADCB',
    aliases: ['Abu Dhabi Commercial Bank'],
    smsSenders: ['ADCB'],
    textMarkers: ['ABU DHABI COMMERCIAL BANK', 'ADCB'],
    emailDomains: ['adcb.com'],
  ),
  Institution(
    key: 'fab',
    name: 'First Abu Dhabi Bank',
    aliases: ['FAB', 'Bank FAB', 'BankFAB'],
    smsSenders: ['FAB', 'BankFAB'],
    textMarkers: ['FIRST ABU DHABI BANK', 'BANKFAB.COM', 'BANK FAB'],
    emailDomains: ['bankfab.com'],
  ),
  Institution(
    key: 'mashreq',
    name: 'Mashreq',
    aliases: ['Mashreq Bank', 'MashreqBank'],
    smsSenders: ['MASHREQ', 'Mashreq', 'SHREQ'],
    textMarkers: ['MASHREQ', 'MASHREQBANK'],
    emailDomains: ['mashreq.com', 'mashreqbank.com'],
  ),
  Institution(
    key: 'rakbank',
    name: 'RAKBANK',
    aliases: ['RAK Bank', 'National Bank of Ras Al Khaimah'],
    smsSenders: ['RAKBANK', 'RAK BANK'],
    textMarkers: ['RAKBANK', 'RAK BANK'],
    emailDomains: ['rakbank.ae'],
  ),
  Institution(
    key: 'dib',
    name: 'Dubai Islamic Bank',
    aliases: ['DIB'],
    smsSenders: ['DIB', 'DubaiIslamic', 'DubaiIslamicBank'],
    textMarkers: ['DUBAI ISLAMIC BANK', 'DIB'],
    emailDomains: ['dib.ae'],
  ),
  Institution(
    key: 'adib',
    name: 'Abu Dhabi Islamic Bank',
    aliases: ['ADIB'],
    smsSenders: ['ADIB'],
    textMarkers: ['ABU DHABI ISLAMIC BANK', 'ADIB'],
    emailDomains: ['adib.ae', 'adib.com'],
  ),
  Institution(
    key: 'hsbc',
    name: 'HSBC UAE',
    aliases: ['HSBC', 'HSBC Bank Middle East'],
    smsSenders: ['HSBC', 'HSBCUAE'],
    textMarkers: ['HSBC'],
    emailDomains: ['hsbc.ae'],
  ),
  Institution(
    key: 'citi',
    name: 'Citi UAE',
    aliases: ['Citi', 'Citibank', 'Citibank UAE'],
    smsSenders: ['Citibank', 'CITI', 'Citi'],
    textMarkers: ['CITIBANK', 'CITI'],
    emailDomains: ['citi.com', 'citibank.com'],
  ),
  Institution(
    key: 'cbd',
    name: 'Commercial Bank of Dubai',
    aliases: ['CBD'],
    smsSenders: ['CBD', 'CBDUAE'],
    textMarkers: ['COMMERCIAL BANK OF DUBAI', 'CBD'],
    emailDomains: ['cbd.ae'],
  ),
  Institution(
    key: 'eib',
    name: 'Emirates Islamic',
    aliases: ['EIB', 'Emirates Islamic Bank'],
    smsSenders: [
      'EmiratesIslamic',
      'EmiratesIslm',
      'EI',
      'EIBank',
      'EmIslamic',
      'EIB',
      'E-Islamic',
      'EI SMS',
      'EISMS',
    ],
    textMarkers: ['EMIRATES ISLAMIC'],
    emailDomains: ['emiratesislamic.ae'],
  ),
  Institution(
    key: 'liv',
    name: 'Liv',
    aliases: ['Liv.', 'Liv by Emirates NBD'],
    smsSenders: ['LIV', 'Liv.'],
    textMarkers: ['LIV.ME', 'LIV BANKING', 'LIV'],
    emailDomains: ['liv.me'],
  ),
  Institution(
    key: 'alhilal',
    name: 'Al Hilal Bank',
    aliases: ['Al Hilal', 'AlHilal', 'Al Hilal Islamic Bank'],
    smsSenders: ['AlHilal', 'ALHILALBANK', 'AlHilalBank'],
    textMarkers: ['AL HILAL'],
    emailDomains: ['alhilalbank.ae', 'alhilal.abudhabi'],
  ),
  Institution(
    key: 'sib',
    name: 'Sharjah Islamic Bank',
    aliases: ['SIB', 'Sharjah Islamic'],
    smsSenders: ['SIB', 'SIBANK', 'SharjahIslamic'],
    textMarkers: ['SHARJAH ISLAMIC BANK'],
    emailDomains: ['sib.ae'],
  ),
  Institution(
    key: 'dubaifirst',
    name: 'Dubai First',
    aliases: ['DubaiFirst', 'Dubai First by FAB'],
    smsSenders: ['DubaiFirst', 'DUBAIFIRST', 'Dubai First'],
    textMarkers: ['DUBAI FIRST'],
    emailDomains: ['dubaifirst.com'],
  ),
  Institution(
    key: 'scb',
    name: 'Standard Chartered UAE',
    aliases: ['Standard Chartered', 'StanChart', 'SCB'],
    smsSenders: ['StanChart', 'StandardChartered', 'SCBank'],
    textMarkers: ['STANDARD CHARTERED'],
    emailDomains: ['sc.com'],
  ),
  Institution(
    key: 'wio',
    name: 'Wio Bank',
    aliases: ['Wio'],
    smsSenders: ['Wio', 'WioBank'],
    textMarkers: ['WIO BANK', 'WIO'],
    emailDomains: ['wio.io'],
  ),
  Institution(
    key: 'ajman',
    name: 'Ajman Bank',
    smsSenders: ['AjmanBank', 'AJMANBNK'],
    textMarkers: ['AJMAN BANK'],
    emailDomains: ['ajmanbank.ae'],
  ),
  Institution(
    key: 'nbf',
    name: 'National Bank of Fujairah',
    aliases: ['NBF'],
    smsSenders: ['NBF', 'NBFBank'],
    textMarkers: ['NATIONAL BANK OF FUJAIRAH'],
    emailDomains: ['nbf.ae'],
  ),
  Institution(
    key: 'uab',
    name: 'United Arab Bank',
    aliases: ['UAB'],
    smsSenders: ['UAB', 'UABank'],
    textMarkers: ['UNITED ARAB BANK'],
    emailDomains: ['uab.ae'],
  ),
  Institution(
    key: 'cbi',
    name: 'Commercial Bank International',
    aliases: ['CBI'],
    smsSenders: ['CBI', 'CBIUAE'],
    textMarkers: ['COMMERCIAL BANK INTERNATIONAL'],
    emailDomains: ['cbiuae.com'],
  ),
]);
