/// Banks and deposit takers whose own advice mails the deposit reader and the
/// CAS import know (#625, #628): everyday name, country and the sender
/// domains they mail from, UAE and India.
///
/// Indian banks are moving their mail to the RBI-only `.bank.in` domain
/// (alerts.sbi.bank.in, hdfc.bank.in, ...). Every bank keeps its old domains
/// here too, because older mail in the inbox still comes from them. A
/// `.bank.in` sender that is not listed is still an Indian bank: only banks
/// regulated by the RBI can hold that domain.
library;

class DepositBank {
  const DepositBank(this.name, this.country, this.domains, [this.aliases]);

  /// Everyday name ("Emirates NBD", "HDFC Bank").
  final String name;

  /// 'AE' or 'IN'; '' for a global bank whose mail domain serves many
  /// countries ([globalDepositBanks]).
  final String country;

  /// Sender domains; a subdomain of one counts too (mail.hsbc.ae).
  final List<String> domains;

  /// Other names the bank signs with, lower case ("enbd", "fab").
  final List<String>? aliases;
}

const depositBanks = <DepositBank>[
  // ---- UAE --------------------------------------------------------------
  DepositBank(
    'Emirates NBD',
    'AE',
    ['emiratesnbd.com', 'emiratesnbd.ae'],
    ['enbd'],
  ),
  DepositBank('Emirates Islamic', 'AE', [
    'emiratesislamic.ae',
    'emiratesislamic.com',
  ]),
  DepositBank('Liv', 'AE', ['liv.me']),
  DepositBank(
    'ADCB',
    'AE',
    ['adcb.com', 'adcb.ae'],
    ['abu dhabi commercial bank'],
  ),
  DepositBank(
    'First Abu Dhabi Bank',
    'AE',
    ['bankfab.com', 'bankfab.ae'],
    ['fab'],
  ),
  DepositBank(
    'Mashreq',
    'AE',
    ['mashreq.com', 'mashreqbank.com', 'mashreqneo.com'],
    ['mashreq neo', 'mashreq bank'],
  ),
  DepositBank('Dubai Islamic Bank', 'AE', ['dib.ae'], ['dib']),
  DepositBank(
    'ADIB',
    'AE',
    ['adib.ae', 'adib.com'],
    ['abu dhabi islamic bank'],
  ),
  DepositBank('RAKBANK', 'AE', ['rakbank.ae', 'rakbank.com'], ['rak bank']),
  DepositBank('Commercial Bank of Dubai', 'AE', ['cbd.ae'], ['cbd']),
  DepositBank('HSBC UAE', 'AE', ['hsbc.ae'], ['hsbc']),
  DepositBank('National Bank of Fujairah', 'AE', ['nbf.ae'], ['nbf']),
  DepositBank('Ajman Bank', 'AE', ['ajmanbank.ae']),
  DepositBank('Wio Bank', 'AE', ['wio.io'], ['wio']),
  DepositBank('Sharjah Islamic Bank', 'AE', ['sib.ae'], ['sib']),
  DepositBank('Commercial Bank International', 'AE', ['cbiuae.com'], ['cbi']),
  DepositBank('United Arab Bank', 'AE', ['uab.ae'], ['uab']),
  DepositBank('Bank of Sharjah', 'AE', ['bankofsharjah.com']),
  DepositBank('Al Hilal Bank', 'AE', ['alhilalbank.ae']),
  DepositBank('Emirates Investment Bank', 'AE', ['eibank.com']),
  DepositBank('National Bank of Umm Al Qaiwain', 'AE', ['nbq.ae'], ['nbq']),
  DepositBank('Arab Bank UAE', 'AE', ['arabbank.ae']),
  DepositBank('Citibank UAE', 'AE', ['citibank.ae']),
  DepositBank('InvestBank', 'AE', ['investbank.ae']),
  DepositBank('Zand Bank', 'AE', ['zand.ae']),
  DepositBank(
    'Al Masraf',
    'AE',
    ['almasraf.ae'],
    ['arab bank for investment and foreign trade'],
  ),
  DepositBank('Noor Bank', 'AE', ['noorbank.com']),
  DepositBank('Ruya', 'AE', ['ruya.ae'], ['ruya bank']),
  DepositBank('Al Maryah Community Bank', 'AE', ['mbank.ae'], ['mbank']),
  DepositBank('Emirates Development Bank', 'AE', ['edb.gov.ae']),
  DepositBank('Mashreq Al Islami', 'AE', ['mashreqalislami.com']),
  // ---- India: banks -------------------------------------------------------
  DepositBank(
    'State Bank of India',
    'IN',
    ['sbi.co.in', 'sbi.bank.in', 'onlinesbi.com', 'onlinesbi.sbi'],
    ['sbi'],
  ),
  DepositBank(
    'HDFC Bank',
    'IN',
    ['hdfcbank.net', 'hdfcbank.com', 'hdfc.bank.in', 'hdfcbank.bank.in'],
    ['hdfc'],
  ),
  DepositBank(
    'ICICI Bank',
    'IN',
    ['icicibank.com', 'icici.bank.in', 'icicibank.bank.in'],
    ['icici'],
  ),
  DepositBank('Axis Bank', 'IN', [
    'axisbank.com',
    'axis.bank.in',
    'axisbank.bank.in',
  ]),
  DepositBank(
    'Kotak Mahindra Bank',
    'IN',
    ['kotak.com', 'kotakbank.com', 'kotak.bank.in'],
    ['kotak'],
  ),
  DepositBank(
    'IDFC FIRST Bank',
    'IN',
    ['idfcfirstbank.com', 'idfcfirst.bank.in', 'idfcbank.com'],
    ['idfc first'],
  ),
  DepositBank('Yes Bank', 'IN', [
    'yesbank.in',
    'yes.bank.in',
    'yesbank.bank.in',
  ]),
  DepositBank('IndusInd Bank', 'IN', [
    'indusind.com',
    'indusind.bank.in',
    'indusindbank.com',
  ]),
  DepositBank('Federal Bank', 'IN', [
    'federalbank.co.in',
    'federal.bank.in',
    'federalbank.bank.in',
  ]),
  DepositBank(
    'Punjab National Bank',
    'IN',
    ['pnb.co.in', 'pnb.bank.in', 'pnbindia.in'],
    ['pnb'],
  ),
  DepositBank(
    'Bank of Baroda',
    'IN',
    [
      'bankofbaroda.com',
      'bankofbaroda.co.in',
      'bankofbaroda.in',
      'bankofbaroda.bank.in',
      'bob.bank.in',
    ],
    ['bob'],
  ),
  DepositBank(
    'Bank of India',
    'IN',
    [
      'bankofindia.co.in',
      'bankofindia.com',
      'bankofindia.bank.in',
      'boi.bank.in',
    ],
    ['boi'],
  ),
  DepositBank('Canara Bank', 'IN', [
    'canarabank.com',
    'canarabank.in',
    'canarabank.co.in',
    'canarabank.bank.in',
  ]),
  DepositBank('Union Bank of India', 'IN', [
    'unionbankofindia.co.in',
    'unionbankofindia.com',
    'unionbankofindia.bank.in',
    'unionbank.bank.in',
  ]),
  DepositBank(
    'IDBI Bank',
    'IN',
    [
      'idbibank.co.in',
      'idbibank.com',
      'idbi.co.in',
      'idbi.bank.in',
      'idbibank.bank.in',
    ],
    ['idbi'],
  ),
  DepositBank(
    'Indian Overseas Bank',
    'IN',
    ['iob.in', 'iob.co.in', 'iob.bank.in'],
    ['iob'],
  ),
  DepositBank('Indian Bank', 'IN', ['indianbank.in', 'indianbank.bank.in']),
  DepositBank('Central Bank of India', 'IN', [
    'centralbankofindia.co.in',
    'centralbank.bank.in',
  ]),
  DepositBank('UCO Bank', 'IN', [
    'ucobank.com',
    'ucobank.co.in',
    'uco.bank.in',
  ]),
  DepositBank('Bank of Maharashtra', 'IN', [
    'bankofmaharashtra.in',
    'mahabank.co.in',
    'bankofmaharashtra.bank.in',
  ]),
  DepositBank('Punjab & Sind Bank', 'IN', ['psbindia.com', 'psb.bank.in']),
  DepositBank('South Indian Bank', 'IN', [
    'southindianbank.com',
    'southindianbank.bank.in',
    'sib.co.in',
    'sib.bank.in',
  ]),
  DepositBank('Karnataka Bank', 'IN', ['karnatakabank.com', 'ktkbank.com']),
  DepositBank('Karur Vysya Bank', 'IN', ['kvb.co.in', 'kvb.bank.in']),
  DepositBank('City Union Bank', 'IN', ['cityunionbank.com', 'cub.bank.in']),
  DepositBank('RBL Bank', 'IN', ['rblbank.com', 'rbl.bank.in']),
  DepositBank('Bandhan Bank', 'IN', ['bandhanbank.com', 'bandhan.bank.in']),
  DepositBank('DCB Bank', 'IN', ['dcbbank.com', 'dcb.bank.in']),
  DepositBank('CSB Bank', 'IN', ['csb.co.in', 'csb.bank.in']),
  DepositBank('Dhanlaxmi Bank', 'IN', ['dhanbank.com', 'dhanlaxmi.bank.in']),
  DepositBank('Tamilnad Mercantile Bank', 'IN', ['tmb.in', 'tmb.bank.in']),
  DepositBank(
    'AU Small Finance Bank',
    'IN',
    ['aubank.in', 'au.bank.in', 'aubank.bank.in'],
    ['au bank'],
  ),
  DepositBank(
    'Equitas Small Finance Bank',
    'IN',
    ['equitasbank.com', 'equitas.bank.in', 'equitasbank.bank.in'],
    ['equitas'],
  ),
  DepositBank(
    'Ujjivan Small Finance Bank',
    'IN',
    ['ujjivansfb.in', 'ujjivan.bank.in', 'ujjivansfb.bank.in'],
    ['ujjivan'],
  ),
  DepositBank('Jana Small Finance Bank', 'IN', ['janabank.com']),
  DepositBank('Suryoday Small Finance Bank', 'IN', ['suryodaybank.com']),
  DepositBank('ESAF Small Finance Bank', 'IN', ['esafbank.com']),
  DepositBank('Unity Small Finance Bank', 'IN', ['theunitybank.com']),
  DepositBank('Shivalik Small Finance Bank', 'IN', ['shivalikbank.com']),
  DepositBank(
    'Utkarsh Small Finance Bank',
    'IN',
    ['utkarsh.bank'],
    ['utkarsh'],
  ),
  DepositBank('Capital Small Finance Bank', 'IN', ['capitalbank.co.in']),
  DepositBank('North East Small Finance Bank', 'IN', ['nesfb.com']),
  DepositBank(
    'The Jammu & Kashmir Bank',
    'IN',
    ['jkbank.com', 'jkbank.net', 'jkbank.bank.in'],
    ['j&k bank', 'jammu & kashmir bank', 'jammu and kashmir bank', 'jk bank'],
  ),
  DepositBank('Nainital Bank', 'IN', ['nainitalbank.co.in']),
  DepositBank('DBS Bank India', 'IN', ['dbs.bank.in'], ['dbs bank india']),
  // India Post's Post Office Savings Bank takes time deposits (#745): its
  // SMS signs "India Post" or starts "POSB:".
  DepositBank(
    'India Post',
    'IN',
    ['indiapost.gov.in'],
    ['department of posts', 'post office savings bank', 'posb'],
  ),
  // ---- India: co-operative banks ---------------------------------------
  DepositBank(
    'Saraswat Co-operative Bank',
    'IN',
    ['saraswatbank.com', 'saraswat.bank.in'],
    ['saraswat bank', 'saraswat'],
  ),
  DepositBank(
    'Cosmos Co-operative Bank',
    'IN',
    ['cosmosbank.com', 'cosmosbank.in', 'cosmos.bank.in'],
    ['cosmos bank', 'cosmos'],
  ),
  DepositBank(
    'SVC Co-operative Bank',
    'IN',
    ['svcbank.com', 'svc.bank.in'],
    ['svc bank', 'shamrao vithal co-operative bank'],
  ),
  DepositBank(
    'NKGSB Co-operative Bank',
    'IN',
    ['nkgsb-bank.com', 'nkgsb.bank.in'],
    ['nkgsb bank', 'nkgsb'],
  ),
  DepositBank(
    'Abhyudaya Co-operative Bank',
    'IN',
    ['abhyudayabank.co.in', 'abhyudaya.bank.in'],
    ['abhyudaya bank', 'abhyudaya'],
  ),
  DepositBank(
    'TJSB Sahakari Bank',
    'IN',
    ['tjsbbank.co.in', 'tjsb.bank.in'],
    ['tjsb bank', 'tjsb'],
  ),
  DepositBank(
    'Bharat Co-operative Bank',
    'IN',
    ['bharatbank.com'],
    ['bharat bank'],
  ),
  DepositBank(
    'Janata Sahakari Bank',
    'IN',
    ['janatabankpune.com'],
    ['janata sahakari bank'],
  ),
  DepositBank(
    'Kalupur Commercial Co-operative Bank',
    'IN',
    ['kalupurbank.com'],
    ['kalupur bank'],
  ),
  DepositBank('Apna Sahakari Bank', 'IN', ['apnabank.co.in'], ['apna bank']),
  DepositBank('Zoroastrian Co-operative Bank', 'IN', ['zoroastrianbank.com']),
  DepositBank('Citizen Credit Co-operative Bank', 'IN', [
    'citizencreditbank.com',
  ]),
  DepositBank('Thane Bharat Sahakari Bank', 'IN', ['thanebharatbank.com']),
  DepositBank('Kalyan Janata Sahakari Bank', 'IN', ['kalyanjanata.in']),
  DepositBank(
    'Dombivli Nagari Sahakari Bank',
    'IN',
    ['dnsbank.in'],
    ['dns bank'],
  ),
  DepositBank(
    'GP Parsik Sahakari Bank',
    'IN',
    ['gpparsikbank.com'],
    ['gp parsik bank'],
  ),
  DepositBank('Mehsana Urban Co-operative Bank', 'IN', ['mucbank.com']),
  DepositBank('Rajkot Nagarik Sahakari Bank', 'IN', ['rnsbindia.com']),
  DepositBank('Ahmedabad Mercantile Co-operative Bank', 'IN', [
    'amco-bank.com',
  ]),
  DepositBank('New India Co-operative Bank', 'IN', ['newindiabank.in']),
  DepositBank('Bassein Catholic Co-operative Bank', 'IN', ['bccb.co.in']),
  DepositBank('Nutan Nagarik Sahakari Bank', 'IN', ['nutanbank.com']),
  DepositBank('Visakhapatnam Co-operative Bank', 'IN', ['vcbl.in']),
  // ---- India: NBFC and housing finance deposit takers -----------------
  DepositBank(
    'Bajaj Finance',
    'IN',
    ['bajajfinserv.in', 'bajajfinance.in'],
    ['bajaj finserv'],
  ),
  DepositBank(
    'Shriram Finance',
    'IN',
    ['shriramfinance.in', 'shriramfinance.com', 'stfc.in'],
    ['shriram'],
  ),
  DepositBank(
    'Mahindra Finance',
    'IN',
    ['mahindrafinance.com'],
    [
      'mahindra & mahindra financial services',
      'mahindra and mahindra financial',
    ],
  ),
  DepositBank('Sundaram Finance', 'IN', ['sundaramfinance.in']),
  DepositBank('Tata Capital', 'IN', ['tatacapital.com']),
  DepositBank('PNB Housing Finance', 'IN', ['pnbhousing.com']),
  DepositBank('LIC Housing Finance', 'IN', ['lichousing.com'], ['lic hfl']),
  DepositBank('Sundaram Home Finance', 'IN', ['sundaramhome.in']),
  DepositBank(
    'Tamil Nadu Power Finance',
    'IN',
    ['tnpowerfinance.com'],
    ['tnpfidc', 'tamil nadu power finance and infrastructure development'],
  ),
  DepositBank('Muthoot Capital Services', 'IN', ['muthootcap.com']),
  DepositBank(
    'KTDFC',
    'IN',
    ['ktdfc.com'],
    ['kerala transport development finance corporation'],
  ),
  DepositBank('ICICI Home Finance', 'IN', ['icicihfc.com']),
];

/// Global banks that mail customers in many countries from one domain
/// (Standard Chartered from sc.com): the domain names the bank but not the
/// country, so [DepositBank.country] is ''. The country comes from the
/// mail's own words ([countryForText]). A country's own domain (hsbc.ae,
/// citibank.ae) is listed in [depositBanks] with its country.
const globalDepositBanks = <DepositBank>[
  DepositBank(
    'Standard Chartered',
    '',
    ['sc.com', 'standardchartered.com'],
    ['standard chartered bank', 'stanchart', 'scb'],
  ),
  DepositBank('HSBC', '', ['hsbc.com'], ['hsbc bank']),
  DepositBank('Citibank', '', ['citi.com', 'citibank.com'], ['citi']),
  DepositBank('Deutsche Bank', '', ['db.com']),
  DepositBank('Barclays', '', ['barclays.com']),
  DepositBank('Bank of America', '', ['bankofamerica.com']),
];

/// The country a global bank's mail names: the UAE when it signs as its UAE
/// arm ("Standard Chartered Bank Middle East Limited, UAE", "licensed by
/// the Central Bank of the UAE"), India when it names India's regulator or
/// deposit insurer. '' when it says neither.
String countryForText(String text) {
  final ae = RegExp(
    r'\bU\.?A\.?E\b|United Arab Emirates|Central Bank of the UAE|'
    r'\b(Dubai|Abu Dhabi|Sharjah)\b',
  ).hasMatch(text);
  final inn = RegExp(
    r'Reserve Bank of India|\bRBI\b|\bDICGC\b|\b(India|Mumbai|New Delhi)\b',
  ).hasMatch(text);
  if (ae && !inn) return 'AE';
  if (inn && !ae) return 'IN';
  return '';
}

/// The country a chat sender's phone number points to (#752): a WhatsApp
/// business number "+971 ..." is a UAE number, "+91 ..." an Indian one.
/// '' for any other sender.
String countryForPhoneSender(String from) {
  final m = RegExp(
    r'(?:whatsapp|wa|tel|phone)\s*:\s*\+?\s*(971|91)(?=[\s\d\-])',
    caseSensitive: false,
  ).firstMatch(from);
  if (m == null) return '';
  return m[1] == '971' ? 'AE' : 'IN';
}

/// The country an unlisted bank's own name points to: India for a
/// co-operative, sahakari, nagari, gramin or small finance bank (a kind of
/// bank only India licenses under that name); the UAE for a name with an
/// emirate in it ("Bank of Fujairah"). '' when the name says neither.
String countryForBankName(String name) {
  final n = name.toLowerCase();
  if (RegExp(
    r'co-?\s?op(erative)?\b|\bsahakari\b|\bnagari(k)?\b|\bgramin\b|\bgrameen\b|'
    r'small finance bank|\burban (co-?op|bank)|\bpattan\b|\bnagrik\b',
  ).hasMatch(n)) {
    return 'IN';
  }
  if (RegExp(
    r'\b(dubai|abu dhabi|sharjah|ajman|fujairah|ras al khaimah|umm al qaiwain|'
    r'emirates)\b',
  ).hasMatch(n)) {
    return 'AE';
  }
  return '';
}

/// The listed bank that mails from [domain] (or a subdomain of it).
DepositBank? depositBankForDomain(String domain) {
  final d = domain.toLowerCase();
  if (d.isEmpty) return null;
  DepositBank? best;
  var bestLen = 0;
  for (final b in [...depositBanks, ...globalDepositBanks]) {
    for (final k in b.domains) {
      if ((d == k || d.endsWith('.$k')) && k.length > bestLen) {
        best = b;
        bestLen = k.length;
      }
    }
  }
  return best;
}

/// The country a sender domain points to when the bank is not listed: a
/// `.bank.in` domain is always an Indian bank; otherwise the country code
/// at the end ('.ae', '.in'). '' when it says nothing.
String countryForDomain(String domain) {
  final d = domain.toLowerCase();
  final listed = depositBankForDomain(d);
  if (listed != null) return listed.country;
  if (d.endsWith('.bank.in') || d.endsWith('.in')) return 'IN';
  if (d.endsWith('.ae')) return 'AE';
  return '';
}

/// The listed bank a signature line or display name names exactly
/// ("Emirates NBD", "FAB", "Regards, ADCB"). Null when none.
DepositBank? depositBankForName(String text) {
  final t = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9& ]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (t.isEmpty) return null;
  // "Bajaj Finance Limited", "Arab Bank PJSC", "Mashreq Bank P.S.C." (#752):
  // a company's legal form is no part of its name, and a bank listed with
  // its country ("Arab Bank UAE") signs without it.
  String bare(String n) => n
      .replaceAll(
        RegExp(r'\s+(limited|ltd|plc|pjsc|p j s c|psc|p s c|pvt|private)\b.*$'),
        '',
      )
      .replaceAll(RegExp(r'\s+(uae|india)$'), '')
      .trim();
  final tb = bare(t);
  for (final b in [...depositBanks, ...globalDepositBanks]) {
    final n = b.name.toLowerCase();
    if (t == n || (tb.contains(' ') && tb == bare(n))) return b;
    for (final a in b.aliases ?? const <String>[]) {
      if (t == a || (tb.contains(' ') && tb == a)) return b;
    }
  }
  return _bankForShortBrand(t);
}

/// A small finance or co-operative bank signed with its brand and a short
/// kind (#741): "Unity Bank", "Suryoday SFB", "Saraswat Co-op Bank" for the
/// listed "Unity Small Finance Bank", "Saraswat Co-operative Bank". Only a
/// brand that exactly one listed bank of that kind has, three letters or
/// more, so "India Bank" or "City Bank" names nothing.
final _shortKindRe = RegExp(
  r'^(.+?) (bank|sfb|small finance bank|co ?op(erative)? bank|'
  r'co ?operative bank|cooperative bank|co op bank|coop bank)( ltd)?$',
);
final _longKindRe = RegExp(
  r'^(the )?(.+?) (small finance bank|co ?operative bank|cooperative bank|'
  r'co ?op bank|urban co ?operative bank)( ltd| limited)?$',
);
DepositBank? _bankForShortBrand(String t) {
  final m = _shortKindRe.firstMatch(t);
  if (m == null) return null;
  final brand = m[1]!.trim();
  if (brand.length < 3 ||
      RegExp(
        r'^(the|my|your|our|india|indian|city|state|national|'
        r'central|first|union|new|co|the bank)$',
      ).hasMatch(brand)) {
    return null;
  }
  DepositBank? hit;
  for (final b in depositBanks) {
    final n = b.name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9& ]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final k = _longKindRe.firstMatch(n);
    if (k == null || k[2] != brand) continue;
    if (hit != null) return null;
    hit = b;
  }
  return hit;
}

/// Mailbox providers people forward mail from: their domain never names a
/// bank (a deposit advice forwarded from a Gmail address is still the
/// bank's).
bool isMailboxDomain(String domain) {
  final d = domain.toLowerCase();
  return RegExp(
    r'(^|\.)(gmail|googlemail|outlook|hotmail|live|msn|yahoo|ymail|icloud|me|'
    r'mac|aol|proton|protonmail|pm|rediffmail|zoho|gmx|mail|yandex)'
    r'\.(com|co\.in|co\.uk|in|ae|me|net|ch)$',
  ).hasMatch(d);
}

/// The listed bank or deposit taker a mail's own words name ("South Indian
/// Bank. Regd. Office ...", "From: LIC Housing Finance Ltd.", "Union Bank
/// of India"): full names and long aliases, read without case; acronyms
/// ("ADCB", "HSBC") only in capitals. A longer name wins over one inside it
/// ("Union Bank of India" over "Bank of India"); among several banks the
/// one named most often, then first. Null when none is named.
DepositBank? depositBankInText(String text) {
  final all = [...depositBanks, ...globalDepositBanks];
  final names = {for (final b in all) b.name.toLowerCase()};
  final terms = <(String, DepositBank, bool)>[];
  for (final b in all) {
    for (final t in [b.name, ...?b.aliases]) {
      final lower = t.toLowerCase();
      // An alias that is another bank's name ("hsbc") is that bank's.
      if (t != b.name && names.contains(lower)) continue;
      if (lower.contains(' ') || lower.length >= 5) {
        terms.add((lower, b, false));
      } else if (lower.length >= 4 && RegExp(r'^[a-z]+$').hasMatch(lower)) {
        terms.add((lower.toUpperCase(), b, true));
      }
    }
  }
  terms.sort((a, b) => b.$1.length.compareTo(a.$1.length));
  // A regulator is no bank of the mail (#752): "registered with the Reserve
  // Bank of India" names no deposit at Bank of India.
  var masked = text.replaceAllMapped(
    RegExp(
      r'reserve\s+bank\s+of\s+india|central\s+bank\s+of\s+(the\s+)?'
      r'(uae|u\.a\.e\.?|united arab emirates|india)',
      caseSensitive: false,
    ),
    (m) => ' ' * m[0]!.length,
  );
  final count = <DepositBank, int>{};
  final first = <DepositBank, int>{};
  for (final (term, bank, caps) in terms) {
    final re = RegExp(
      '(?<![A-Za-z0-9&])${RegExp.escape(term).replaceAll(' ', r'\s+')}'
      '(?![A-Za-z0-9])',
      caseSensitive: caps,
    );
    for (final m in re.allMatches(masked).toList()) {
      count[bank] = (count[bank] ?? 0) + 1;
      first[bank] = first[bank] == null || m.start < first[bank]!
          ? m.start
          : first[bank]!;
    }
    masked = masked.replaceAllMapped(re, (m) => ' ' * m[0]!.length);
  }
  if (count.isEmpty) return null;
  final banks = count.keys.toList()
    ..sort((a, b) {
      final c = count[b]!.compareTo(count[a]!);
      return c != 0 ? c : first[a]!.compareTo(first[b]!);
    });
  return banks.first;
}

/// The listed bank whose name a sender domain spells out under a domain the
/// table does not list ("unionbankofindia.bank", "southindianbank.co"): a
/// label equal to the bank's name or a long alias with the spaces taken
/// out. Never a mailbox domain. Null when none.
DepositBank? depositBankForDomainLabel(String domain) {
  final d = domain.toLowerCase();
  if (d.isEmpty || isMailboxDomain(d)) return null;
  final labels = d.split('.');
  String squash(String t) => t
      .toLowerCase()
      .replaceAll('&', 'and')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  for (final b in [...depositBanks, ...globalDepositBanks]) {
    for (final t in [b.name, ...?b.aliases]) {
      final k = squash(t);
      if (k.length < 6) continue;
      if (labels.any((l) => l == k)) return b;
    }
  }
  return null;
}

/// Indian bank SMS headers registered on the DLT platform: a two letter
/// operator and circle prefix, a dash and a six character header, at times
/// with a "-S", "-T" or "-P" tail ("JD-PNBSMS", "AX-HDFCBK", "JM-SBIINB-S")
/// (#715). Only headers known to be the bank's own; any other header names
/// no bank, and the raw code is never a bank's name.
const _smsHeaderBanks = <String, String>{
  'HDFCBK': 'HDFC Bank',
  'HDFCBN': 'HDFC Bank',
  'ICICIB': 'ICICI Bank',
  'ICICIT': 'ICICI Bank',
  'SBIINB': 'State Bank of India',
  'SBIPSG': 'State Bank of India',
  'CBSSBI': 'State Bank of India',
  'ATMSBI': 'State Bank of India',
  'AXISBK': 'Axis Bank',
  'KOTAKB': 'Kotak Mahindra Bank',
  'INDUSB': 'IndusInd Bank',
  'YESBNK': 'Yes Bank',
  'IDFCFB': 'IDFC FIRST Bank',
  'BOBTXN': 'Bank of Baroda',
  'PNBSMS': 'Punjab National Bank',
  'CANBNK': 'Canara Bank',
  'UNIONB': 'Union Bank of India',
  'FEDBNK': 'Federal Bank',
  'AUBANK': 'AU Small Finance Bank',
  'RBLBNK': 'RBL Bank',
  'IDBIBK': 'IDBI Bank',
  'BOIIND': 'Bank of India',
  'INDBNK': 'Indian Bank',
  'UCOBNK': 'UCO Bank',
  'MAHABK': 'Bank of Maharashtra',
  // India Post's Post Office Savings Bank (#745).
  'INDPST': 'India Post',
};

final _smsHeaderRe = RegExp(r'^[A-Z]{2}-([A-Z0-9]{6})(?:-[A-Z])?$');

/// Whether [from] is an SMS header rather than a mail address or a name
/// ("JD-PNBSMS", "VM-HDFCBK-S"). Such a code is never a bank's name.
bool isSmsHeader(String from) => _smsHeaderRe.hasMatch(from.trim());

/// The listed bank an SMS header belongs to: "JD-PNBSMS" or a bare
/// "PNBSMS". Null for a header that is not known.
DepositBank? depositBankForSmsHeader(String from) {
  final t = from.trim();
  final code = _smsHeaderRe.firstMatch(t)?.group(1) ?? t;
  final name = _smsHeaderBanks[code];
  if (name == null) return null;
  for (final b in depositBanks) {
    if (b.name == name) return b;
  }
  return null;
}

/// The listed bank an SMS or a short alert signs with at its very end:
/// "... maturity 08/12/2029. -PNB", "Call 1800101098 -SBI", "- Team HDFC
/// Bank", "Regards, Team ICICI Bank" (#715). Only a dash or a sign off
/// right before a listed bank's own name or alias counts; a dash inside a
/// number ("1800-11-2211") or a sentence is no signature. A person's name
/// that is also a short alias ("Thanks, Bob", "Nominee - Bob") is none
/// either: the name must be in capitals ("-PNB"), say "Bank" ("- Kotak
/// Bank") or follow "Team" ("- Team Kotak"). Null when none.
DepositBank? depositBankForSignature(String line) {
  final m = RegExp(
    r'(?:^|[\s.,;:!?)])(?:[-–—]+|regards,?|thanks,?|thank you,?|sincerely,?|'
    r'warm regards,?)\s*(team\s+|from\s+)?'
    r"([A-Za-z][A-Za-z&' ]{1,40}?)\s*[.!]?\s*$",
    caseSensitive: false,
  ).firstMatch(line.trim());
  if (m == null) return null;
  final name = m[2]!;
  final team = (m[1] ?? '').toLowerCase().startsWith('team');
  final caps = !RegExp('[a-z]').hasMatch(name);
  final saysBank = RegExp(r'\bbank\b', caseSensitive: false).hasMatch(name);
  if (!team && !caps && !saysBank) return null;
  return depositBankForName(name);
}

/// The listed bank a UAE style alphanumeric SMS sender ID names
/// ("ADCBAlert", "EmiratesNBD", "MashreqBank", "FAB", #745): the ID with an
/// alert word at its end taken off must equal a listed bank's name or alias
/// with its spaces taken out. Null for anything else: a mail address, a
/// display name with spaces, an Indian DLT header or an unknown ID. The
/// raw ID itself is never a bank's name.
DepositBank? depositBankForSenderId(String from) {
  final t = from.trim();
  if (!RegExp(r'^[A-Za-z][A-Za-z0-9]{1,15}$').hasMatch(t)) return null;
  String squash(String s) => s
      .toLowerCase()
      .replaceAll('&', 'and')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  final id = squash(t);
  final stems = {
    id,
    id.replaceFirst(
      RegExp(r'(alerts?|sms|info|notify|notifications?|txn|msg)$'),
      '',
    ),
  }..removeWhere((s) => s.length < 2);
  for (final b in [...depositBanks, ...globalDepositBanks]) {
    for (final n in [b.name, ...?b.aliases]) {
      if (stems.contains(squash(n))) return b;
    }
  }
  return null;
}

/// Whether [from] is a bare alphanumeric SMS sender ID ("ADCBAlert",
/// "EmiratesNBD"): one word, no mail address and no DLT prefix.
bool isSenderId(String from) {
  final t = from.trim();
  return RegExp(r'^[A-Za-z][A-Za-z0-9]{1,15}$').hasMatch(t) &&
      RegExp(r'[A-Za-z]{2}').hasMatch(t);
}
