/// Insurance mail detector (#554): reads an email from ANY sender and says
/// whether it is about one of the user's insurance policies, and if so what
/// it says: a renewal is due, a policy (or its renewal) was issued, a premium
/// was paid, or a claim moved on.
///
/// Pure, deterministic Dart: rules only, no network, no model. It sees the
/// sender, the subject and the email's own text (HTML is stripped first).
/// Nothing it reads is stored: callers keep the fields and drop the body.
///
/// It NEVER produces a spend. A premium receipt here only suggests or updates
/// a policy; the money itself is booked by the card, bank or receipt path.
/// The sum insured is kept apart from the premium and is never an amount
/// paid.
///
/// It returns null for promotions, quotes, cross sell offers, newsletters,
/// card benefit adverts, bank mail and anything without a clear policy
/// reference (a policy number, a certificate or member number, or for a
/// claim a claim number).
///
/// UAE (AED, "Dhs") and Indian (INR, "Rs.", "₹", lakh grouping and the words
/// lakh and crore) insurers, English with a few Arabic keywords. Numeric
/// dates are read day first (01/03/2027 is 1 March 2027).
library;

import '../../data/insurance_models.dart' show ClaimStatus, PolicyKind;
import 'dates.dart' show CalDate, toDubaiDate;
import 'institutions.dart' show institutions;
import 'receipts/receipt_parsers.dart' show htmlToLines;

enum InsuranceMailKind {
  /// A renewal or premium is coming due (notice, reminder, lapse warning).
  renewalDue('renewal_due'),

  /// A new policy, or a renewed one, was issued (schedule, certificate,
  /// welcome kit, renewal confirmation).
  policyIssued('policy_issued'),

  /// A premium payment was received (receipt, payment confirmation).
  premiumPaid('premium_paid'),

  /// A claim was registered, asked for more papers, approved, paid or
  /// rejected.
  claimUpdate('claim_update');

  const InsuranceMailKind(this.wire);

  /// snake_case name used in fixtures and stored suggestions.
  final String wire;

  static InsuranceMailKind? fromWire(String? s) {
    for (final k in values) {
      if (k.wire == s || k.name == s) return k;
    }
    return null;
  }
}

/// What [detectInsuranceMail] found. Money is in minor units (fils, paise).
class InsuranceMailResult {
  const InsuranceMailResult({
    required this.kind,
    required this.insurer,
    required this.policyKind,
    required this.confidence,
    this.renewsOn,
    this.startOn,
    this.paidOn,
    this.premiumMinor,
    this.currency,
    this.sumInsuredMinor,
    this.sumInsuredCurrency,
    this.policyRefMasked,
    this.policyRefLast4,
    this.claimRefMasked,
    this.claimStatus,
    this.claimAmountMinor,
    this.reason = '',
  });

  final InsuranceMailKind kind;

  /// Insurer name ("Daman", "HDFC ERGO"); a broker is never the insurer.
  final String insurer;

  /// Best guess from the words in the mail; [PolicyKind.other] when unsure.
  final PolicyKind policyKind;

  /// Renewal, expiry or next premium due date (policy end for a schedule).
  final CalDate? renewsOn;

  /// Start of the period of cover, when a schedule shows one.
  final CalDate? startOn;

  /// When a premium was paid (receipt date, else the day the mail came).
  final CalDate? paidOn;

  /// The premium due (renewal notice), charged (schedule) or received
  /// (receipt). Null for claim updates.
  final int? premiumMinor;

  /// "AED" or "INR" for [premiumMinor]; null when no premium was found.
  final String? currency;

  /// Sum insured or sum assured. Never an amount paid.
  final int? sumInsuredMinor;
  final String? sumInsuredCurrency;

  /// The policy reference with all but its last four characters hidden
  /// ("•••• 1234"), matching InsurancePolicy.maskedNumber.
  final String? policyRefMasked;

  /// Last four characters of the policy reference, to match a saved policy.
  final String? policyRefLast4;

  final String? claimRefMasked;
  final ClaimStatus? claimStatus;
  final int? claimAmountMinor;

  /// 0 to 1: how sure the detector is. Callers suggest, never apply
  /// silently, whatever this says.
  final double confidence;

  /// Short note on why it decided this (for debugging and tests).
  final String reason;

  @override
  String toString() =>
      'InsuranceMailResult(${kind.wire}, $insurer, ${policyKind.wire}, '
      'renews $renewsOn, premium $premiumMinor $currency, '
      'sum insured $sumInsuredMinor, ref $policyRefMasked, '
      'claim $claimStatus, conf ${confidence.toStringAsFixed(2)})';
}

// ---- entry point ---------------------------------------------------------------

/// Reads one email. Returns null unless it clearly concerns one of the
/// user's own policies or claims.
InsuranceMailResult? detectInsuranceMail({
  required String from,
  required String subject,
  required String body,
  DateTime? receivedAt,
}) {
  if (_isBankSender(from)) return null;

  final lines = _linesOf(body);
  final subj = _clean(subject);
  final all = [if (subj.isNotEmpty) subj, ...lines];
  final lower = all.map((l) => l.toLowerCase()).toList();
  final text = lower.join('\n');

  final policyRef = _findRef(all, _policyRefRe);
  final claimRef = _findRef(all, _claimRefRe);

  // Must be about insurance at all: its words, or a policy number.
  if (!_insuranceContextRe.hasMatch(text) && policyRef == null) return null;

  // Lines that only say "ignore this if you already paid" say nothing
  // about what happened.
  final cueText = [
    for (final l in lower)
      if (!_ignoreLineRe.hasMatch(l)) l,
  ].join('\n');

  final kind = _kindOf(cueText, claimRef != null);
  if (kind == null) return null;
  if (kind == InsuranceMailKind.claimUpdate) {
    if (claimRef == null && policyRef == null) return null;
  } else if (policyRef == null) {
    return null;
  }

  final received = receivedAt == null ? null : toDubaiDate(receivedAt);
  final money = _money(all);
  final dates = _dates(all);

  int? premium;
  String? currency;
  int? claimAmount;
  if (kind == InsuranceMailKind.claimUpdate) {
    final c = _pickClaimAmount(money);
    claimAmount = c?.minor;
    currency = c?.currency;
  } else {
    final p = _pickPremium(money, kind);
    premium = p?.minor;
    currency = p?.currency;
  }
  final sumInsured = _pickSumInsured(money);

  CalDate? renewsOn;
  CalDate? startOn;
  CalDate? paidOn;
  var dateLabelled = false;
  if (kind != InsuranceMailKind.claimUpdate) {
    final r = _pickRenewal(dates, kind, received);
    renewsOn = r?.date;
    dateLabelled = r != null && r.labelled;
    startOn = _pickStart(dates);
  }
  if (kind == InsuranceMailKind.premiumPaid) {
    paidOn = _pickPaidOn(dates) ?? received;
  }

  // Promotions and cross sell: a reference alone does not make a mail about
  // the policy when it sells something and carries none of its facts.
  final promo = _promoScore(cueText);
  if (kind != InsuranceMailKind.claimUpdate) {
    final facts = (premium != null ? 1 : 0) + (dateLabelled ? 1 : 0);
    if (promo >= 2 && facts == 0) return null;
    if (promo >= 4 && facts < 2) return null;
  }

  final insurer = _insurerOf(from, subj, lines);
  // Banners that sell another cover say nothing about this policy.
  final kindText = [
    for (final l in cueText.split('\n'))
      if (!_promoCues.any((r) => r.hasMatch(l))) l,
  ].join('\n');
  final pk = _policyKindOf(subj.toLowerCase(), kindText, insurer);
  final status = kind == InsuranceMailKind.claimUpdate
      ? _claimStatusOf(cueText)
      : null;

  var conf = 0.45;
  if (policyRef != null || claimRef != null) conf += 0.15;
  if (renewsOn != null) conf += dateLabelled ? 0.15 : 0.05;
  if (premium != null || claimAmount != null) conf += 0.15;
  if (_knownInsurer(insurer)) conf += 0.1;
  conf -= 0.05 * promo;
  conf = conf.clamp(0.05, 0.99);

  final ref = policyRef;
  return InsuranceMailResult(
    kind: kind,
    insurer: insurer,
    policyKind: pk,
    confidence: conf,
    renewsOn: renewsOn,
    startOn: startOn,
    paidOn: paidOn,
    premiumMinor: premium,
    currency: currency,
    sumInsuredMinor: sumInsured?.minor,
    sumInsuredCurrency: sumInsured?.currency,
    policyRefMasked: ref == null ? null : _mask(ref),
    policyRefLast4: ref == null ? null : _last4(ref),
    claimRefMasked: claimRef == null ? null : _mask(claimRef),
    claimStatus: status,
    claimAmountMinor: claimAmount,
    reason: 'kind ${kind.wire}; promo $promo',
  );
}

// ---- text ----------------------------------------------------------------------

String _clean(String s) =>
    s.replaceAll(RegExp(r'[\s\u00a0\u200b]+'), ' ').trim();

List<String> _linesOf(String body) {
  final isHtml = RegExp(
    r'<\s*(html|body|p|div|table|tr|td|br|span)\b',
    caseSensitive: false,
  ).hasMatch(body);
  final raw = isHtml ? htmlToLines(body) : body.split(RegExp(r'\r?\n'));
  return [
    for (final l in raw)
      if (_clean(l).isNotEmpty) _clean(l),
  ];
}

final _insuranceContextRe = RegExp(
  r'insur|takaful|assurance|policy ?holder|premium|sum (insured|assured)|'
  r'\bclaim|mediclaim|تأمين|تكافل|وثيقة',
);

final _ignoreLineRe = RegExp(
  r'(if|in case) (you have )?(already )?(paid|renewed|made the payment)|'
  r'please (ignore|disregard)|kindly (ignore|disregard)|ignore this (mail|email|message|reminder)',
);

// ---- senders -------------------------------------------------------------------

const _indianBankDomains = [
  'hdfcbank.net',
  'hdfcbank.com',
  'icicibank.com',
  'sbi.co.in',
  'onlinesbi.com',
  'sbicard.com',
  'axisbank.com',
  'kotak.com',
  'yesbank.in',
  'idfcfirstbank.com',
  'indusind.com',
  'aubank.in',
  'federalbank.co.in',
  'rblbank.com',
  'bankofbaroda.com',
  'pnb.co.in',
  'canarabank.com',
  'unionbankofindia.co.in',
  'americanexpress.com',
  'aexp.com',
  'enbd.com',
  'ajman.bank',
];

String _domainOf(String from) {
  final at = from.lastIndexOf('@');
  if (at < 0) return '';
  return from
      .substring(at + 1)
      .split('>')
      .first
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9.\-]'), '');
}

bool _isBankSender(String from) {
  if (institutions.fromEmailAddress(from) != null) return true;
  final d = _domainOf(from);
  if (d.isEmpty) return false;
  for (final b in _indianBankDomains) {
    if (d == b || d.endsWith('.$b')) return true;
  }
  return false;
}

// ---- insurers ------------------------------------------------------------------

class _Insurer {
  const _Insurer(this.name, this.aliases, this.domains, [this.defaultKind]);
  final String name;

  /// Lower-case names as they appear in text (matched on word edges).
  final List<String> aliases;

  /// Tokens found in the sender's domain.
  final List<String> domains;
  final PolicyKind? defaultKind;
}

const _insurers = <_Insurer>[
  // UAE
  _Insurer(
    'Daman',
    ['daman', 'national health insurance company'],
    ['damanhealth', 'daman'],
    PolicyKind.health,
  ),
  _Insurer('GIG Gulf', ['gig gulf', 'axa gulf'], ['gig-gulf', 'giggulf']),
  _Insurer('AXA', ['axa insurance', 'axa'], ['axa-gulf', 'axa']),
  _Insurer(
    'Orient Insurance',
    ['orient insurance'],
    ['orientinsurance', 'orient-insurance', 'orientuae'],
  ),
  _Insurer('Sukoon', ['sukoon', 'oman insurance'], ['sukoon', 'tameen']),
  _Insurer('ADNIC', ['adnic', 'abu dhabi national insurance'], ['adnic']),
  _Insurer(
    'Abu Dhabi National Takaful',
    ['abu dhabi national takaful'],
    ['takaful.ae', 'adntc'],
  ),
  _Insurer('Salama', ['salama', 'islamic arab insurance'], ['salama']),
  _Insurer('Takaful Emarat', ['takaful emarat'], ['takafulemarat']),
  _Insurer(
    'Dubai Insurance',
    ['dubai insurance'],
    ['dubins', 'dubaiinsurance'],
  ),
  _Insurer(
    'Dubai National Insurance',
    ['dubai national insurance', 'dnirc'],
    ['dnirc'],
  ),
  _Insurer('Al Sagr', ['al sagr', 'alsagr'], ['alsagr']),
  _Insurer('Watania', ['watania'], ['watania']),
  _Insurer('Tokio Marine', ['tokio marine'], ['tokiomarine']),
  _Insurer('Union Insurance', ['union insurance'], ['unioninsurance']),
  _Insurer('Al Ain Ahlia', ['al ain ahlia'], ['alainahlia']),
  _Insurer('Emirates Insurance', ['emirates insurance'], ['eminsco']),
  _Insurer('Fidelity United', ['fidelity united'], ['fidelityunited']),
  _Insurer('Liva', ['liva insurance', 'liva'], ['livainsurance', 'liva']),
  _Insurer('RSA', ['rsa insurance', 'royal & sun alliance'], ['rsadirect']),
  _Insurer('Noor Takaful', ['noor takaful'], ['noortakaful']),
  _Insurer('Methaq Takaful', ['methaq takaful', 'methaq'], ['methaq']),
  _Insurer('Cigna', ['cigna'], ['cigna'], PolicyKind.health),
  _Insurer('Bupa', ['bupa global', 'bupa'], ['bupa'], PolicyKind.health),
  _Insurer('MetLife', ['metlife'], ['metlife'], PolicyKind.lifeTerm),
  _Insurer('Zurich', ['zurich'], ['zurich']),
  _Insurer(
    'Allianz Care',
    ['allianz care'],
    ['allianzcare'],
    PolicyKind.health,
  ),
  _Insurer('NEXtCARE', ['nextcare'], ['nextcare'], PolicyKind.health),
  // India
  _Insurer(
    'LIC',
    ['life insurance corporation of india', 'lic of india', 'lic'],
    ['licindia'],
    PolicyKind.lifeSavings,
  ),
  _Insurer('HDFC Life', ['hdfc life'], ['hdfclife']),
  _Insurer('HDFC ERGO', ['hdfc ergo'], ['hdfcergo']),
  _Insurer(
    'ICICI Prudential Life',
    ['icici prudential life', 'icici prudential', 'icici pru'],
    ['iciciprulife', 'icicipru'],
  ),
  _Insurer('ICICI Lombard', ['icici lombard'], ['icicilombard']),
  _Insurer('SBI Life', ['sbi life'], ['sbilife']),
  _Insurer('SBI General', ['sbi general'], ['sbigeneral']),
  _Insurer(
    'Axis Max Life',
    ['axis max life', 'max life'],
    ['axismaxlife', 'maxlifeinsurance', 'maxlife'],
  ),
  _Insurer('Bajaj Allianz Life', ['bajaj allianz life'], ['bajajallianzlife']),
  _Insurer(
    'Bajaj Allianz',
    ['bajaj allianz general', 'bajaj allianz', 'bajaj general'],
    ['bajajallianz', 'bajajgeneral'],
  ),
  _Insurer('Tata AIA', ['tata aia'], ['tataaia']),
  _Insurer('Tata AIG', ['tata aig'], ['tataaig']),
  _Insurer('Star Health', ['star health'], ['starhealth'], PolicyKind.health),
  _Insurer(
    'Niva Bupa',
    ['niva bupa', 'max bupa'],
    ['nivabupa', 'maxbupa'],
    PolicyKind.health,
  ),
  _Insurer(
    'Care Health',
    ['care health', 'religare health'],
    ['careinsurance', 'carehealth', 'religarehealth'],
    PolicyKind.health,
  ),
  _Insurer(
    'Aditya Birla Health',
    ['aditya birla health'],
    ['adityabirlahealth', 'abhicl'],
    PolicyKind.health,
  ),
  _Insurer(
    'Aditya Birla Sun Life Insurance',
    ['aditya birla sun life'],
    ['adityabirlasunlife', 'abslife'],
  ),
  _Insurer('New India Assurance', ['new india assurance'], ['newindia']),
  _Insurer(
    'United India Insurance',
    ['united india insurance', 'united india'],
    ['uiic'],
  ),
  _Insurer('Oriental Insurance', ['oriental insurance'], ['orientalinsurance']),
  _Insurer(
    'National Insurance',
    ['national insurance company', 'national insurance'],
    ['nationalinsurance', 'nic.co.in'],
  ),
  _Insurer('Kotak Life', ['kotak life', 'kotak mahindra life'], ['kotaklife']),
  _Insurer('Kotak General', ['kotak general'], ['kotakgeneral']),
  _Insurer('PNB MetLife', ['pnb metlife'], ['pnbmetlife']),
  _Insurer('Reliance General', ['reliance general'], ['reliancegeneral']),
  _Insurer(
    'Digit',
    ['go digit', 'digit insurance', 'digit general'],
    ['godigit'],
  ),
  _Insurer('Acko', ['acko'], ['acko']),
  _Insurer(
    'ManipalCigna',
    ['manipalcigna', 'manipal cigna'],
    ['manipalcigna'],
    PolicyKind.health,
  ),
  _Insurer('Royal Sundaram', ['royal sundaram'], ['royalsundaram']),
  _Insurer('IFFCO Tokio', ['iffco tokio', 'iffco-tokio'], ['iffcotokio']),
  _Insurer('Future Generali', ['future generali'], ['futuregenerali']),
  _Insurer(
    'Bharti AXA Life',
    ['bharti axa life', 'bharti axa'],
    ['bharti-axalife', 'bhartiaxa'],
  ),
  _Insurer(
    'Canara HSBC Life',
    ['canara hsbc life', 'canara hsbc'],
    ['canarahsbclife'],
  ),
  _Insurer('Chola MS', ['chola ms', 'cholamandalam ms'], ['cholams']),
  _Insurer(
    'Edelweiss Life',
    ['edelweiss tokio life', 'edelweiss life'],
    ['edelweisslife', 'edelweisstokio'],
  ),
  _Insurer('Zuno', ['zuno general', 'zuno'], ['hizuno']),
];

/// Brokers and aggregators: they send for an insurer, never are one.
const _brokerDomains = [
  'policybazaar',
  'insurancemarket',
  'yallacompare',
  'coverfox',
  'turtlemint',
  'renewbuy',
  'insurancedekho',
  'policyx',
  'souqalmal',
];

final _aliasIndex = () {
  final out = <(String, _Insurer)>[
    for (final i in _insurers)
      for (final a in i.aliases) (a, i),
  ];
  out.sort((a, b) => b.$1.length.compareTo(a.$1.length));
  return out;
}();

bool _knownInsurer(String name) => _insurers.any((i) => i.name == name);

_Insurer? _byName(String name) =>
    _insurers.where((i) => i.name == name).firstOrNull;

/// The insurer named in [text] at the earliest position, longest name
/// first at that position.
_Insurer? _insurerInText(String text) {
  final t = text.toLowerCase();
  _Insurer? best;
  var bestAt = 1 << 30;
  var bestLen = 0;
  for (final (alias, ins) in _aliasIndex) {
    final m = RegExp('(?<![a-z0-9])${RegExp.escape(alias)}(?![a-z0-9])')
        .firstMatch(t);
    if (m == null) continue;
    if (m.start < bestAt || (m.start == bestAt && alias.length > bestLen)) {
      best = ins;
      bestAt = m.start;
      bestLen = alias.length;
    }
  }
  return best;
}

final _insurerLabelRe = RegExp(
  r'^(?:insurer|insurance company|insurer name|underwritten by|insured with|issued by)\s*[:\-]?\s*(.*)$',
  caseSensitive: false,
);

final _genericInsurerRe = RegExp(
  r"\b((?:[A-Z][A-Za-z&'\-]+\s+){1,3}(?:General\s+|Life\s+|Health\s+)?(?:Insurance|Takaful|Assurance))(?:\s+(?:Company|Co\.?|Limited|Ltd\.?|PJSC|P\.?S\.?C\.?))?\b",
);

String _insurerOf(String from, String subject, List<String> lines) {
  final domain = _domainOf(from);
  final isBroker = _brokerDomains.any(domain.contains);
  if (!isBroker && domain.isNotEmpty) {
    // Longest token first, so "bajajallianzlife" beats "bajajallianz".
    _Insurer? hit;
    var hitLen = 0;
    for (final i in _insurers) {
      for (final d in i.domains) {
        final ok = d.contains('.')
            ? (domain == d || domain.endsWith('.$d'))
            : domain.split(RegExp(r'[.]')).any((part) => part.contains(d));
        if (ok && d.length > hitLen) {
          hit = i;
          hitLen = d.length;
        }
      }
    }
    if (hit != null) return hit.name;
  }
  // "Insurer: Orient Insurance" (brokers), label and value on one line or two.
  for (var i = 0; i < lines.length; i++) {
    final m = _insurerLabelRe.firstMatch(lines[i]);
    if (m == null) continue;
    var v = m.group(1)!.trim();
    if (v.isEmpty && i + 1 < lines.length) v = lines[i + 1];
    final known = _insurerInText(v);
    if (known != null) return known.name;
    if (v.isNotEmpty && v.length <= 60) return _tidyName(v);
  }
  final inSubject = _insurerInText(subject);
  if (inSubject != null) return inSubject.name;
  final inBody = _insurerInText(lines.join('\n'));
  if (inBody != null) return inBody.name;
  // The sender's display name: "Crescent Shield Insurance <renewals@...>".
  final lt = from.indexOf('<');
  if (lt > 0) {
    final dn = from.substring(0, lt).replaceAll('"', '').trim();
    if (RegExp(
      r'insurance|takaful|assurance|\blife\b|general',
      caseSensitive: false,
    ).hasMatch(dn)) {
      return _tidyName(dn);
    }
  }
  final g = _genericInsurerRe.firstMatch([subject, ...lines].join('\n'));
  if (g != null) return _tidyName(g.group(1)!);
  if (domain.isNotEmpty && !isBroker) {
    final parts = domain.split('.');
    final core = parts.length >= 2 ? parts[parts.length - 2] : parts.first;
    if (core.isNotEmpty) return core[0].toUpperCase() + core.substring(1);
  }
  return '';
}

String _tidyName(String s) => s
    .replaceAll(
      RegExp(
        r'\s+(company|co\.?|limited|ltd\.?|pjsc|p\.?s\.?c\.?)$',
        caseSensitive: false,
      ),
      '',
    )
    .replaceAll(RegExp(r'[\s.,;:]+$'), '')
    .trim();

// ---- references ----------------------------------------------------------------

final _policyRefRe = RegExp(
  r'(?<![a-z])(?<!master )(?<!group )(?:policy|pol\.|certificate|cert\.|membership|member|e-?card)\s*'
  r'(?:no\.?|number|num\.?|#|id|ref(?:erence)?(?:\s*(?:no\.?|number))?)?\s*'
  r'(?:is|:|-|#|\.)?\s*([A-Z0-9*•][A-Z0-9/\-*•xX]{4,34})',
  caseSensitive: false,
);

final _claimRefRe = RegExp(
  r'(?<![a-z])(?:claim|intimation|pre-?auth(?:ori[sz]ation)?)\s*'
  r'(?:no\.?|number|id|ref(?:erence)?(?:\s*(?:no\.?|number))?)\s*'
  r'(?:is|:|-|#|\.)?\s*([A-Z0-9][A-Z0-9/\-]{4,30})',
  caseSensitive: false,
);

/// The first value labelled by [re] that looks like a reference: at least
/// four visible digits or letters at its end, three digits in all.
String? _findRef(List<String> lines, RegExp re) {
  // A table puts the label in one cell and the value in the next line.
  final candidates = <String>[
    for (var i = 0; i < lines.length; i++)
      if (i + 1 < lines.length && !RegExp(r'\d').hasMatch(lines[i]))
        '${lines[i]} ${lines[i + 1]}'
      else
        lines[i],
  ];
  for (final l in candidates) {
    for (final m in re.allMatches(l)) {
      var v = m.group(1)!;
      v = v.replaceAll(RegExp(r'[\-/.]+$'), '');
      final digits = RegExp(r'\d').allMatches(v).length;
      if (digits < 3) continue;
      if (_last4(v) == null) continue;
      // A date or a phone number is not a reference.
      if (RegExp(r'^\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}$').hasMatch(v)) continue;
      return v;
    }
  }
  return null;
}

String? _last4(String ref) {
  final m = RegExp(r'([A-Za-z0-9]{4})$')
      .firstMatch(ref.replaceAll(RegExp(r'[\s/\-]'), ''));
  final v = m?.group(1);
  if (v == null || RegExp(r'^[xX]+$').hasMatch(v)) return null;
  return v.toUpperCase();
}

String _mask(String ref) {
  final l4 = _last4(ref);
  return l4 == null ? '••••' : '•••• $l4';
}

// ---- kind ----------------------------------------------------------------------

final _claimWordRe = RegExp(
  r'\bclaims?\b(?!\s+(your|now|free|this offer|the offer|cashback|reward|a free|up to|upto))',
);
final _claimCueRe = RegExp(
  r'claim (has been |is |was )?(registered|approved|settled|rejected|repudiated|received|intimated|processed|paid|submitted|lodged|declined|under review|on hold|sanctioned|authori[sz]ed)|'
  r'claim (status|update|intimation|settlement|reference|number|no\b|id\b)|'
  r'cashless (request|approval|authori[sz]ation)|pre-?auth(ori[sz]ation)? (approved|request|status)|'
  r'reimbursement (claim|request)|(additional|pending|missing) documents|documents? (required|pending)|query (has been )?raised|deficiency',
);

final _issuedStrongRe = RegExp(
  r'policy (schedule|kit|bond|certificate)|schedule of (insurance|policy)|'
  r'policy documents?\b|(e-?policy|certificate of insurance|insurance certificate)|'
  r'policy (has been|is|was) (successfully )?(issued|renewed|generated)|'
  r'(has|have) been (successfully )?renewed|successfully renewed|renewal (confirmation|confirmed|successful)|'
  r'policy is (now )?active|\bpolicy (issued|generated|renewed)\b|(is|are) now active|\bis active\b|'
  r'cover (is|has) (now )?(active|started|begun)|welcome (to|aboard)|thank you for (buying|purchasing|renewing)|'
  r'(new|your) policy (details|is ready)|policy issuance|issued (your|the) policy|'
  r'تم إصدار|تم تجديد',
);

final _paidStrongRe = RegExp(
  r'premium (payment )?receipt|payment receipt|renewal premium receipt|receipt (no|number|#)|'
  r'(we have |we\x27ve |we )?received (your |the )?(premium|payment|renewal premium)|'
  r'payment (has been |was )?(received|successful|confirmed|realised|realized|acknowledged)|'
  r'successfully (paid|received|processed)|thank you for (your |the )?(premium )?payment|'
  r'premium (has been |was )?(paid|received|collected|credited)|premium paid (certificate|acknowledg)|'
  r'paid successfully|payment confirmation|acknowledg(e)?ment of (premium|payment)|'
  r'تم استلام',
);

final _renewalRe = RegExp(
  r'due for renewal|renewal (notice|reminder|due|invitation|intimation|alert)|'
  r'(is|are) (expiring|about to expire|due to expire|set to expire|due)\b|will expire|expires on|expiring on|'
  r'expir(y|ing|es) (soon|reminder|notice|alert)|premium (is |will be |falls )?due|premium due|due date|'
  r'renew (your |the )?(policy |cover |plan |insurance )?(before|by|on or before|now|today|online)|'
  r'\blapse|grace period|before it expires|policy expir(y|es|ing)|renewal premium|'
  r'has expired|expired on|time to renew|upcoming renewal|ends on|cover ends|'
  r'تجديد|ينتهي',
);

InsuranceMailKind? _kindOf(String t, bool hasClaimRef) {
  final claimish =
      _claimWordRe.hasMatch(t) && (hasClaimRef || _claimCueRe.hasMatch(t));
  if (claimish && _claimCueRe.hasMatch(t)) return InsuranceMailKind.claimUpdate;
  final issued = _issuedStrongRe.hasMatch(t);
  final paid = _paidStrongRe.hasMatch(t);
  // A receipt that also attaches the renewed policy is the renewal.
  if (issued &&
      !(paid &&
          RegExp(
            r'premium (payment )?receipt|payment receipt|receipt (no|number|#)',
          ).hasMatch(t) &&
          !RegExp(r'renewed|issued').hasMatch(t))) {
    return InsuranceMailKind.policyIssued;
  }
  if (paid) return InsuranceMailKind.premiumPaid;
  if (_renewalRe.hasMatch(t)) return InsuranceMailKind.renewalDue;
  return null;
}

// ---- promotions ----------------------------------------------------------------

final _promoCues = <RegExp>[
  RegExp(
    r'get (a |an |your )?(free |instant )?quotes?\b|quote now|compare (quotes|plans)|request a quote',
  ),
  RegExp(
    r'buy now|buy (online|today)|explore (our )?plans|view plans|check (out )?plans|know more about our',
  ),
  RegExp(
    r'(starting|starts|plans|premiums?) (at|from) |as low as|only (aed|dhs|rs|₹|inr)',
  ),
  RegExp(
    r'\d+\s?% (off|discount)|discount of|special (offer|price|rate)|exclusive (offer|deal|benefit)|limited[- ]time|offer (ends|valid)',
  ),
  RegExp(
    r'newsletter|webinar|blog|tips (for|to)|did you know|read more|health tips|monthly digest',
  ),
  RegExp(r'refer (a|your) friend|referral'),
  RegExp(r'pre-?approved|introducing|launch(ed|ing)? (our|a|the) new|new plan'),
  RegExp(
    r'complimentary (travel |purchase )?(insurance|cover)|card benefit|cardholders? (enjoy|get)|with your (credit|debit) card',
  ),
  RegExp(
    r'protect (your|what)|secure your (family|future|loved)|why wait|don\x27t miss|hurry',
  ),
  RegExp(
    r'add (a |an )?(home|travel|health|motor|life|term)[a-z ]* (cover|plan|policy|insurance)|also (cover|protect)|top-?up plan|upgrade your (cover|plan)',
  ),
];

int _promoScore(String t) => _promoCues.where((r) => r.hasMatch(t)).length;

// ---- money ---------------------------------------------------------------------

const _curMark =
    r'(?:\bAED(?![a-z])|\bDhs?(?![a-z])\.?|د\.إ\.?|درهم|\bINR(?![a-z])|\bRs(?![a-z])\.?|₹|\bRupees\b)';
const _num =
    r'(\d{1,3}(?:,\d{2})+,\d{3}(?:\.\d{1,2})?|\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)';
const _scale = r'(?:\s*(lakhs?|lacs?|lac|crores?|cr\b))?';

final _moneyRe = RegExp(
  '(?:($_curMark)\\s*$_num$_scale(?:/-)?|$_num$_scale\\s*($_curMark))',
  caseSensitive: false,
);

/// "(AED)", "(in ₹)", "in INR": the currency a label names for a bare figure.
final _labelCurRe = RegExp(
  r'\((?:in\s+)?(aed|dhs?|inr|rs\.?|₹)\)|\bin\s+(aed|inr|rs\.?|₹)\b',
  caseSensitive: false,
);
final _bareNumRe = RegExp(r'(?:^|[:\s])' + _num + r'(?:/-)?\s*$');

String? _isoOf(String mark) {
  final m = mark.trim().toLowerCase().replaceAll('.', '');
  if (m == 'aed' || m.startsWith('dh') || m == 'د إ' || m.startsWith('د')) {
    return 'AED';
  }
  if (m == 'inr' || m == 'rs' || m == '₹' || m == 'rupees') return 'INR';
  return null;
}

int? _minorOf(String n, String? scale) {
  final v = double.tryParse(n.replaceAll(',', ''));
  if (v == null) return null;
  var mult = 1.0;
  final s = scale?.toLowerCase() ?? '';
  if (s.startsWith('lakh') || s.startsWith('lac')) mult = 100000;
  if (s.startsWith('cr')) mult = 10000000;
  return (v * mult * 100).round();
}

class _Money {
  _Money(this.minor, this.currency, this.label, this.line);
  final int minor;
  final String currency;

  /// Lower-case words that name the figure (the text before it on its line,
  /// or the line above when it stands alone).
  final String label;
  final int line;
}

bool _hasWords(String s) => RegExp(r'[a-z\u0600-\u06ff]{3,}').hasMatch(s);

String _labelBefore(List<String> lines, int i, String before) {
  var label = before.trim().toLowerCase();
  if (!_hasWords(label) && i > 0) label = lines[i - 1].toLowerCase();
  if (label.length > 60) label = label.substring(label.length - 60);
  return label;
}

List<_Money> _money(List<String> lines) {
  final out = <_Money>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    var prevEnd = 0;
    var found = false;
    for (final m in _moneyRe.allMatches(l)) {
      final mark = m.group(1) ?? m.group(6);
      final n = m.group(1) != null ? m.group(2) : m.group(4);
      final sc = m.group(1) != null ? m.group(3) : m.group(5);
      if (mark == null || n == null) continue;
      final cur = _isoOf(mark);
      final minor = _minorOf(n, sc);
      if (cur == null || minor == null || minor == 0) continue;
      found = true;
      final label = _labelBefore(lines, i, l.substring(prevEnd, m.start));
      prevEnd = m.end;
      out.add(_Money(minor, cur, label, i));
    }
    if (found) continue;
    // A bare figure under or beside a label that names the currency.
    final bare = _bareNumRe.firstMatch(l);
    if (bare == null) continue;
    final before = l.substring(0, bare.start);
    final ownCur = _labelCurRe.firstMatch(before);
    final prevCur = i > 0 && !_hasWords(before)
        ? _labelCurRe.firstMatch(lines[i - 1])
        : null;
    final c = ownCur ?? prevCur;
    if (c == null) continue;
    final cur = _isoOf((c.group(1) ?? c.group(2))!);
    final minor = _minorOf(bare.group(1)!, null);
    if (cur == null || minor == null || minor == 0) continue;
    out.add(_Money(minor, cur, _labelBefore(lines, i, before), i));
  }
  return out;
}

final _sumInsuredRe = RegExp(
  r'sum (insured|assured)|insured (value|amount|declared value)|\bidv\b|'
  r'cover(age)? (amount|limit)|basic sum|vehicle value|value of (the )?vehicle|'
  r'annual (limit|benefit)|aggregate limit|death benefit|life cover\b',
);

final _notPremiumRe = RegExp(
  r'sum (insured|assured)|insured (value|amount|declared)|\bidv\b|cover(age)?\b|limit|'
  r'deductible|excess|co-?pay|bonus|\bncb\b|fund value|maturity|surrender|claim|'
  r'discount|save|saving|off\b|starting|\bfrom\b|as low as|cashback|refund|'
  r'balance|benefit|value of|outstanding loan|loan|vehicle value|death',
);

final _taxOnlyRe = RegExp(
  r'\b(gst|vat|tax|cgst|sgst|igst|stamp duty|levy|fee)\b',
);
final _totalishRe = RegExp(
  r'total|incl|inclusive|with (gst|vat)|payable|net payable',
);

int _premiumScore(String label, InsuranceMailKind kind) {
  if (_notPremiumRe.hasMatch(label)) {
    // "Premium for sum insured of" still names the premium first.
    if (!RegExp(r'premium\s*(amount|payable|due|paid)?\s*[:\-]?\s*$')
        .hasMatch(label)) {
      return -1;
    }
  }
  if (_taxOnlyRe.hasMatch(label) && !_totalishRe.hasMatch(label)) return -1;
  var s = 0;
  if (RegExp(r'premium').hasMatch(label)) s += 3;
  // "Thank you for your payment of AED 450", "a payment of".
  if (RegExp(r'payment of\s*$|instal+ment of\s*$').hasMatch(label)) s += 3;
  if (RegExp(
    r'amount (due|payable|paid|received|to be paid|debited|charged)|total (amount|payable|due|paid)|'
    r'amount\s*[:\-]?\s*$|you paid|paid\s*[:\-]?\s*$|received\s*[:\-]?\s*$|payable\s*[:\-]?\s*$|'
    r'renewal (amount|price)|total\s*[:\-]?\s*$|قسط|المبلغ',
  ).hasMatch(label)) {
    s += 2;
  }
  if (_totalishRe.hasMatch(label)) s += 1;
  if (RegExp(r'\b(net|base|basic)\b').hasMatch(label) &&
      !RegExp(r'net payable|total').hasMatch(label)) {
    s -= 1;
  }
  if (kind == InsuranceMailKind.premiumPaid &&
      RegExp(r'paid|received|receipt').hasMatch(label)) {
    s += 1;
  }
  return s;
}

({int minor, String currency})? _pickPremium(
  List<_Money> money,
  InsuranceMailKind kind,
) {
  _Money? best;
  var bestScore = 0;
  for (final m in money) {
    final s = _premiumScore(m.label, kind);
    if (s <= 0) continue;
    if (best == null ||
        s > bestScore ||
        (s == bestScore && m.minor > best.minor)) {
      best = m;
      bestScore = s;
    }
  }
  if (best == null) return null;
  return (minor: best.minor, currency: best.currency);
}

({int minor, String currency})? _pickSumInsured(List<_Money> money) {
  for (final m in money) {
    if (_sumInsuredRe.hasMatch(m.label)) {
      return (minor: m.minor, currency: m.currency);
    }
  }
  return null;
}

({int minor, String currency})? _pickClaimAmount(List<_Money> money) {
  _Money? best;
  var bestScore = 0;
  for (final m in money) {
    var s = 0;
    if (RegExp(r'claim(ed)? amount|amount claimed|claim of|claim for')
        .hasMatch(m.label))
      s = 1;
    if (RegExp(
      r'approved|sanctioned|settled|paid|credited|transferred|payable|reimbursed',
    ).hasMatch(m.label))
      s = 2;
    if (_sumInsuredRe.hasMatch(m.label) || _taxOnlyRe.hasMatch(m.label)) s = 0;
    if (RegExp(r'deduct|disallow|non-?payable|co-?pay').hasMatch(m.label))
      s = 0;
    if (s > bestScore) {
      best = m;
      bestScore = s;
    }
  }
  if (best == null) return null;
  return (minor: best.minor, currency: best.currency);
}

// ---- dates ---------------------------------------------------------------------

const _mon =
    r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';

final _dateRe = RegExp(
  r'(\d{4})-(\d{2})-(\d{2})(?!\d)|'
  r'(?<!\d)(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})(?![\d/])|'
  '(?<!\\d)(\\d{1,2})(?:st|nd|rd|th)?[\\s\\-]+(?:of\\s+)?$_mon\\.?[\\s\\-,]+(\\d{4})|'
  '\\b$_mon\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?,?\\s+(\\d{4})',
  caseSensitive: false,
);

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

CalDate? _mk(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 1990 || y > 2100 || m < 1 || m > 12 || d < 1) return null;
  if (d > DateTime.utc(y, m + 1, 0).day) return null;
  return CalDate(y, m, d);
}

CalDate? _dateOf(RegExpMatch m) {
  if (m.group(1) != null) {
    return _mk(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  if (m.group(4) != null) {
    return _mk(int.parse(m[6]!), int.parse(m[5]!), int.parse(m[4]!));
  }
  if (m.group(7) != null) {
    final mo = _months[m[8]!.substring(0, 3).toLowerCase()];
    return mo == null ? null : _mk(int.parse(m[9]!), mo, int.parse(m[7]!));
  }
  final mo = _months[m[10]!.substring(0, 3).toLowerCase()];
  return mo == null ? null : _mk(int.parse(m[12]!), mo, int.parse(m[11]!));
}

class _Date {
  _Date(
    this.date,
    this.label, {
    this.rangeStart = false,
    this.rangeEnd = false,
  });
  final CalDate date;
  final String label;
  final bool rangeStart, rangeEnd;
}

final _rangeJoinRe = RegExp(
  r'^\s*(to|till|until|upto|up to|-|–|—|through)\s*$',
  caseSensitive: false,
);

List<_Date> _dates(List<String> lines) {
  final out = <_Date>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final ms = _dateRe.allMatches(l).toList();
    var prevEnd = 0;
    String? rangeLabel;
    for (var k = 0; k < ms.length; k++) {
      final m = ms[k];
      final d = _dateOf(m);
      final between = l.substring(prevEnd, m.start);
      prevEnd = m.end;
      if (d == null) continue;
      final isEnd =
          k > 0 && _rangeJoinRe.hasMatch(between) && rangeLabel != null;
      final isStart =
          k + 1 < ms.length &&
          _rangeJoinRe.hasMatch(l.substring(m.end, ms[k + 1].start));
      final label = isEnd ? '$rangeLabel to' : _labelBefore(lines, i, between);
      if (isStart) rangeLabel = label;
      out.add(_Date(d, label, rangeStart: isStart, rangeEnd: isEnd));
    }
  }
  return out;
}

final _notRenewalRe = RegExp(
  r'issue|issued|start|commence|inception|risk (start|from)|from date|effective|'
  r'payment date|paid on|receipt|transaction|date of (payment|receipt|birth)|\bdob\b|birth|'
  r'claim|admission|admitted|discharge|loss|accident|statement|grace|generated|printed|'
  r'sent on|dated|request date|proposal|enrol|joining|registration date|letter date|'
  r'last (paid|payment)|previous|bill date|invoice date|from\s*[:\-]?\s*$|'
  r'(card|account|a/c|number|mobile)\s+ending|ending (with|in)\b|ending \d',
);

int _renewalScore(_Date d, InsuranceMailKind kind) {
  final l = d.label;
  if (d.rangeStart) return -1;
  if (d.rangeEnd) {
    return RegExp(r'period|cover|valid|from|insurance|policy|term|duration')
            .hasMatch(l)
        ? 3
        : 2;
  }
  if (_notRenewalRe.hasMatch(l) &&
      !RegExp(r'next (premium )?due|renewal|expir').hasMatch(l)) {
    return -1;
  }
  if (RegExp(
    r'renewal date|due for renewal|renew(al)? (by|before|on or before|on)|renewal due|'
    r'expiry|expires|expiring|expire|expired|end date|ends|ending|\bend\s*[:\-]?\s*$|valid (till|until|upto|up to|to)|'
    r'validity|cover(age)? (ends|till|until)|due date|due on|\bdue\b|next (premium )?due|'
    r'next renewal|renews|lapse|maturity|period of (insurance|cover)|to\s*[:\-]?\s*$|till|until|upto|'
    r'تاريخ الانتهاء|تاريخ التجديد',
  ).hasMatch(l)) {
    // A maturity date is not a renewal, but it is what a life policy ends on.
    if (RegExp(r'maturity').hasMatch(l)) return 1;
    return 3;
  }
  if (kind == InsuranceMailKind.renewalDue &&
      RegExp(r'\bon\s*$|\bby\s*$|before\s*$').hasMatch(l)) {
    return 2;
  }
  return 0;
}

({CalDate date, bool labelled})? _pickRenewal(
  List<_Date> dates,
  InsuranceMailKind kind,
  CalDate? received,
) {
  _Date? best;
  var bestScore = 0;
  for (final d in dates) {
    final s = _renewalScore(d, kind);
    if (s <= 0) continue;
    // In a receipt only the NEXT due date is a renewal.
    var sc = s;
    if (kind == InsuranceMailKind.premiumPaid) {
      if (!RegExp(r'next|renewal|expir|valid|\bend|to\s*$|till|until')
              .hasMatch(d.label) &&
          !d.rangeEnd) {
        continue;
      }
      if (RegExp(r'next').hasMatch(d.label)) sc += 1;
    }
    if (best == null || sc > bestScore) {
      best = d;
      bestScore = sc;
    }
  }
  if (best != null) return (date: best.date, labelled: true);
  if (kind != InsuranceMailKind.renewalDue || received == null) return null;
  // No label: the only date ahead of the mail, within a year and a bit.
  final ahead = <CalDate>{
    for (final d in dates)
      if (!d.rangeStart &&
          !_notRenewalRe.hasMatch(d.label) &&
          d.date.daysSince(received) >= -45 &&
          d.date.daysSince(received) <= 400)
        d.date,
  };
  if (ahead.length == 1) return (date: ahead.first, labelled: false);
  return null;
}

CalDate? _pickStart(List<_Date> dates) {
  for (final d in dates) {
    if (d.rangeStart) return d.date;
    if (RegExp(
      r'start date|commencement|inception|risk start|effective (from|date)|valid from|cover starts',
    ).hasMatch(d.label)) {
      return d.date;
    }
  }
  return null;
}

CalDate? _pickPaidOn(List<_Date> dates) {
  for (final d in dates) {
    if (RegExp(
      r'payment date|paid on|date of (payment|receipt)|receipt date|transaction date|received on|'
      r'realisation date|realization date|(received|paid|collected|debited)\b.*\bon\s*$',
    ).hasMatch(d.label)) {
      return d.date;
    }
  }
  return null;
}

// ---- policy kind ---------------------------------------------------------------

final _kindWords = <PolicyKind, RegExp>{
  PolicyKind.motor: RegExp(
    r'\bmotor\b|vehicle|car insurance|private car|\bcar\b|comprehensive (motor|cover|car)|third[- ]party|two[- ]wheeler|\bbike\b|'
    r'registration (no|number)|plate|chassis|\bidv\b|no claim (bonus|discount)|\bncb\b|own damage|سيارة|مركبة',
  ),
  PolicyKind.health: RegExp(
    r'health|medical|mediclaim|hospital|cashless|\bnetwork\b|\btpa\b|family floater|'
    r'in-?patient|out-?patient|e-?card|member id|thiqa|enhanced plan|صحي',
  ),
  PolicyKind.lifeTerm: RegExp(
    r'term (plan|insurance|life|cover|policy|assurance)|life cover|pure (risk|protection)|'
    r'iprotect|e-?shield|smart shield|click ?2 ?protect|sampoorna raksha|life shield|death benefit',
  ),
  PolicyKind.lifeSavings: RegExp(
    r'endowment|\bulip\b|unit[- ]linked|money ?back|savings plan|fund value|maturity|(?<!claim )bonus|'
    r'jeevan|guaranteed (income|savings|returns|benefit)|pension|annuity|investment plan|surrender value|'
    r'whole life|child plan|wealth plan',
  ),
  PolicyKind.home: RegExp(
    r'home (insurance|contents|cover|shield|policy|protect)|household|contents|\bbuilding\b|'
    r'householder|property insurance|home & contents|منزل',
  ),
  PolicyKind.travel: RegExp(
    r'\btravel\b|\btrip\b|journey|schengen|overseas travel|single trip|multi[- ]trip|سفر',
  ),
};

PolicyKind _policyKindOf(String subject, String text, String insurer) {
  final score = <PolicyKind, int>{};
  for (final e in _kindWords.entries) {
    final s =
        3 * e.value.allMatches(subject).length +
        e.value.allMatches(text).length;
    if (s > 0) score[e.key] = s;
  }
  // "Life" alone does not say term or savings, so it stays unsure.
  final def = _byName(insurer)?.defaultKind;
  if (def != null) score[def] = (score[def] ?? 0) + 2;
  if (score.isEmpty) return PolicyKind.other;
  final best = score.entries.reduce((a, b) => b.value > a.value ? b : a);
  return best.key;
}

ClaimStatus _claimStatusOf(String t) {
  if (RegExp(r'rejected|repudiated|declined|not admissible|denied')
      .hasMatch(t)) {
    return ClaimStatus.rejected;
  }
  if (RegExp(
    r'settled|(has been|was) paid|credited|transferred to your|disbursed|reimbursed|released|payment (of|has been) made',
  ).hasMatch(t)) {
    return ClaimStatus.paid;
  }
  if (RegExp(r'approved|sanctioned|authori[sz]ed').hasMatch(t)) {
    return ClaimStatus.approved;
  }
  if (RegExp(
    r'(additional|pending|missing) (documents|information|details)|documents? (required|pending)|query (has been )?raised|deficiency|please (submit|upload|share|send)',
  ).hasMatch(t)) {
    return ClaimStatus.infoRequested;
  }
  return ClaimStatus.submitted;
}
