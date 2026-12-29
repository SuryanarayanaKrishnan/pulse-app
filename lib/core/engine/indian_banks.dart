/// Alerts from Indian banks: the other side of an NRE, NRO or savings account
/// (#699). Without them a transfer from the UAE has a debit and no credit, so
/// it can never be seen as one movement.
///
/// Indian banks are kept apart from `institutions.dart` on purpose: every
/// entry there is a UAE bank and books in AED (see `bankCurrencyFor`).
///
/// Indian alerts follow no fixed template per bank, so this reads fields, not
/// sentences: which way the money went, how much, which account, who with and
/// when. Anything it is not sure is a completed movement is left unread.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'account_digits.dart';
import 'alert_fields.dart';
import 'dates.dart';
import 'institutions.dart' show normName;
import 'sms_parser.dart';
import 'types.dart';

class IndianBank {
  const IndianBank(
    this.key,
    this.name, {
    this.aliases = const [],
    this.senders = const [],
    this.domains = const [],
  });
  final String key, name;
  final List<String> aliases;

  /// The six letters after the operator prefix ("VM-HDFCBK").
  final List<String> senders;
  final List<String> domains;
}

const indianBanks = <IndianBank>[
  IndianBank(
    'hdfc',
    'HDFC Bank',
    senders: ['HDFCBK', 'HDFCBN'],
    domains: ['hdfcbank.net', 'hdfcbank.com', 'hdfcbank.bank.in'],
  ),
  IndianBank(
    'icici',
    'ICICI Bank',
    senders: ['ICICIB', 'ICICIT'],
    domains: ['icicibank.com', 'icici.bank.in'],
  ),
  IndianBank(
    'sbi',
    'SBI',
    aliases: ['State Bank of India', 'SBI Card', 'SBI Cards'],
    senders: [
      'SBIINB',
      'SBIPSG',
      'SBICRD',
      'CBSSBI',
      'SBIUPI',
      'SBIBNK',
      'ATMSBI',
    ],
    domains: ['sbi.co.in', 'alerts.sbi.co.in', 'sbicard.com', 'sbi.bank.in'],
  ),
  IndianBank(
    'axis',
    'Axis Bank',
    senders: ['AXISBK', 'AXISCC'],
    domains: ['axisbank.com', 'axis.bank.in'],
  ),
  IndianBank(
    'kotak',
    'Kotak Mahindra Bank',
    aliases: ['Kotak Bank'],
    senders: ['KOTAKB'],
    domains: ['kotak.com', 'kotak.bank.in'],
  ),
  IndianBank(
    'idfc',
    'IDFC FIRST Bank',
    aliases: ['IDFC First'],
    senders: ['IDFCFB'],
    domains: ['idfcfirstbank.com', 'idfcfirst.bank.in'],
  ),
  IndianBank(
    'federal',
    'Federal Bank',
    aliases: ['Federal One'],
    senders: ['FEDBNK', 'FEDFIB'],
    domains: ['federalbank.co.in', 'federal.bank.in'],
  ),
  IndianBank(
    'indusind',
    'IndusInd Bank',
    senders: ['INDUSB'],
    domains: ['indusind.com', 'indusind.bank.in'],
  ),
  IndianBank(
    'pnb',
    'Punjab National Bank',
    senders: ['PNBSMS'],
    domains: ['pnb.co.in', 'pnb.bank.in'],
  ),
  IndianBank(
    'bob',
    'Bank of Baroda',
    senders: ['BOBTXN', 'BOBCRD', 'BOBSMS'],
    domains: ['bankofbaroda.com', 'bankofbaroda.co.in', 'bankofbaroda.bank.in'],
  ),
  IndianBank(
    'canara',
    'Canara Bank',
    senders: ['CANBNK'],
    domains: ['canarabank.com', 'canarabank.bank.in'],
  ),
  IndianBank(
    'yes',
    'YES BANK',
    senders: ['YESBNK'],
    domains: ['yesbank.in', 'yes.bank.in'],
  ),
  IndianBank(
    'union',
    'Union Bank of India',
    aliases: ['Union Bank'],
    senders: ['UNIONB'],
    domains: ['unionbankofindia.bank', 'unionbankofindia.bank.in'],
  ),
  IndianBank(
    'au',
    'AU Small Finance Bank',
    aliases: ['AU Bank'],
    senders: ['AUBANK'],
    domains: ['aubank.in', 'au.bank.in'],
  ),
  IndianBank(
    'rbl',
    'RBL Bank',
    senders: ['RBLBNK'],
    domains: ['rblbank.com', 'rbl.bank.in'],
  ),
  IndianBank(
    'idbi',
    'IDBI Bank',
    senders: ['IDBIBK'],
    domains: ['idbi.co.in', 'idbi.bank.in'],
  ),
  IndianBank(
    'dbs',
    'DBS Bank',
    aliases: ['DBS', 'digibank'],
    senders: ['DBSBNK', 'DBSSMS'],
    domains: ['dbs.com', 'dbs.bank.in'],
  ),
  IndianBank(
    'indian',
    'Indian Bank',
    senders: ['INDBNK'],
    domains: ['indianbank.co.in', 'indianbank.bank.in'],
  ),
  IndianBank(
    'iob',
    'Indian Overseas Bank',
    senders: ['IOBCHN'],
    domains: ['iobnet.co.in', 'iob.bank.in'],
  ),
  IndianBank(
    'boi',
    'Bank of India',
    senders: ['BOIIND'],
    domains: ['bankofindia.co.in', 'bankofindia.bank.in'],
  ),
  IndianBank(
    'bandhan',
    'Bandhan Bank',
    senders: ['BDNSMS'],
    domains: ['bandhanbank.com', 'bandhan.bank.in'],
  ),
  IndianBank(
    'karnataka',
    'Karnataka Bank',
    senders: ['KBLBNK'],
    domains: ['ktkbank.com', 'karnatakabank.bank.in'],
  ),
  IndianBank(
    'scbindia',
    'StanChart',
    aliases: ['Standard Chartered India'],
    senders: ['SCBANK', 'SCBNKI'],
    domains: ['sc.bank.in'],
  ),
  IndianBank(
    'maharashtra',
    'Bank of Maharashtra',
    senders: ['MAHABK'],
    domains: ['mahabank.co.in', 'bankofmaharashtra.bank.in'],
  ),
  IndianBank(
    'central',
    'Central Bank of India',
    senders: ['CENTBK'],
    domains: ['centralbank.co.in', 'centralbank.bank.in'],
  ),
  IndianBank(
    'uco',
    'UCO Bank',
    senders: ['UCOBNK'],
    domains: ['ucobank.com', 'uco.bank.in'],
  ),
  IndianBank(
    'kvb',
    'Karur Vysya Bank',
    senders: ['KVBANK'],
    domains: ['kvbmail.com', 'kvb.bank.in'],
  ),
  IndianBank(
    'cub',
    'City Union Bank',
    senders: ['CUBANK'],
    domains: ['cityunionbank.com', 'cityunionbank.bank.in'],
  ),
  IndianBank(
    'dcb',
    'DCB Bank',
    senders: ['DCBBNK'],
    domains: ['dcbbank.com', 'dcb.bank.in'],
  ),
  IndianBank(
    'csb',
    'CSB Bank',
    senders: ['CSBBNK'],
    domains: ['csb.co.in', 'csb.bank.in'],
  ),
  IndianBank(
    'dhanlaxmi',
    'Dhanlaxmi Bank',
    senders: ['DHANBK'],
    domains: ['dhanbank.co.in', 'dhan.bank.in'],
  ),
  IndianBank(
    'jkbank',
    'J&K Bank',
    aliases: ['Jammu and Kashmir Bank'],
    senders: ['JKBANK'],
    domains: ['jkbmail.com', 'jkb.bank.in'],
  ),
  IndianBank(
    'hsbcindia',
    'HSBC India',
    senders: ['HSBCIN', 'HSBCBK'],
    domains: ['hsbc.co.in', 'hsbc.bank.in'],
  ),
  IndianBank(
    'amexindia',
    'American Express India',
    senders: ['AMEXIN'],
    domains: ['welcome.americanexpress.com', 'aexp.co.in'],
  ),
  IndianBank(
    'southindian',
    'South Indian Bank',
    senders: ['SIBSMS'],
    domains: [
      'sib.co.in',
      'southindianbank.com',
      'southindian.bank.in',
      'southindianbank.bank.in',
    ],
  ),
];

/// Every domain alerts from an Indian bank come from.
List<String> get indianBankDomains => [
  for (final b in indianBanks) ...b.domains,
];

/// The bank a name, key or alias stands for ("HDFC", "hdfc bank"). Null for
/// any other bank, a UAE one above all.
IndianBank? indianBankNamed(String? name) {
  if (name == null) return null;
  final n = normName(name);
  if (n.isEmpty) return null;
  for (final b in indianBanks) {
    for (final a in [b.key, b.name, ...b.aliases]) {
      if (normName(a) == n) return b;
    }
  }
  return null;
}

final _ifsc = RegExp(r'\b(?:IFSC|MICR)\b', caseSensitive: false);

/// The Indian bank a statement's heading names, or null. Only the lines
/// before the first dated row count: a UAE statement can list a transfer to
/// one. A page that says AED or carries an AE IBAN there is a UAE bank's.
({IndianBank? bank, bool isIndian}) indianStatementHeading(String text) {
  final head = StringBuffer();
  var n = 0;
  for (final l in text.split('\n')) {
    final t = l.trim();
    if (t.isEmpty) continue;
    if (RegExp(
          r'^\d{1,2}[/\- ](?:\d{1,2}|[A-Za-z]{3})[/\- ]\d{2,4}\b'
          r'|\b\d{1,2}[/\- ](?:\d{1,2}|[A-Za-z]{3})[/\- ]\d{2,4}\b.*\d\.\d{2}\b',
        ).hasMatch(t) ||
        ++n > 45) {
      break;
    }
    head.writeln(t);
  }
  final h = '$head';
  if (RegExp(r'\bAED\b|\bAE\d{2}').hasMatch(h)) {
    return (bank: null, isIndian: false);
  }
  IndianBank? bank;
  for (final b in indianBanks) {
    if ([b.name, ...b.aliases].any(
      (a) =>
          a.length > 4 &&
          RegExp(
            '(?<![A-Za-z])${RegExp.escape(a)}(?![A-Za-z])',
            caseSensitive: false,
          ).hasMatch(h),
    )) {
      bank = b;
      break;
    }
  }
  return (bank: bank, isIndian: bank != null || _ifsc.hasMatch(h));
}

final _header = RegExp(r'^(?:[A-Z]{2}-)?([A-Z]{6})(?:-[A-Z])?$');

/// The bank behind an SMS header ("VM-HDFCBK-S") or an email address on the
/// bank's own domain.
IndianBank? indianBankFromSender(String? sender) {
  final s = sender?.trim() ?? '';
  if (s.isEmpty) return null;
  final at = s.lastIndexOf('@');
  if (at >= 0) {
    final host = s
        .substring(at + 1)
        .toLowerCase()
        .split(RegExp(r'[>\s]'))
        .first;
    for (final b in indianBanks) {
      for (final d in b.domains) {
        if (host == d || host.endsWith('.$d')) return b;
      }
    }
    // Only a bank the Reserve Bank licenses can hold a .bank.in name, so its
    // first label is the bank, however it spells itself.
    final label = RegExp(r'(?:^|\.)([a-z0-9\-]+)\.bank\.in$')
        .firstMatch(host)?[1]
        ?.replaceAll('-', '');
    if (label == null || label.length < 3) return null;
    final short = label.replaceFirst(RegExp(r'(?:bank|bk)$'), '');
    for (final b in indianBanks) {
      final names = {
        for (final n in [b.key, b.name, ...b.aliases]) normName(n),
        for (final d in b.domains) d.split('.').first,
      };
      if (names.any(
        (n) =>
            n == label ||
            n == short ||
            n == '${label}bank' ||
            n.replaceFirst(RegExp(r'bank$'), '') == short,
      )) {
        return b;
      }
    }
    return null;
  }
  final code = _header.firstMatch(s.toUpperCase())?.group(1);
  if (code == null) return null;
  for (final b in indianBanks) {
    if (b.senders.contains(code)) return b;
  }
  return null;
}

/// A header no list has ("AD-ONECRD-S") on a text that names an Indian bank
/// in its words and speaks of rupees. Operators check who may use a header,
/// so a named bank behind one is that bank or its card partner; promotional
/// headers end in "-P" and never count.
IndianBank? indianBankFromHeader(String? sender, String text) {
  final s = sender?.trim().toUpperCase() ?? '';
  if (!RegExp(r'^[A-Z]{2}-[A-Z]{6}(?:-[STG])?$').hasMatch(s)) return null;
  if (!_rupees.hasMatch(text)) return null;
  for (final b in indianBanks) {
    if ([b.name, ...b.aliases].any(
      (n) => RegExp(
        '(?<![A-Za-z])${RegExp.escape(n)}(?![A-Za-z])',
        caseSensitive: false,
      ).hasMatch(text),
    )) {
      return b;
    }
  }
  return null;
}

const _amt = r'\d[\d,]*(?:\.\d{1,2})?';

const _foreign = 'USD|EUR|GBP|AED|SGD|CAD|AUD|JPY|CHF|SAR|QAR|THB|MYR|HKD';

/// "Rs.", "Rs", "₹", "INR" before a number ("Amount (INR): 4,000.00" too).
final _rupees = RegExp(
  '(?:(?<![A-Za-z])(?:INR|Rs)\\.?|₹)\\)?\\s*:?\\s*($_amt)'
  '|($_amt)\\s*(?:INR|Rs\\.?|rupees)(?![A-Za-z])',
  caseSensitive: false,
);

/// Any currency an Indian card can be used in, rupees included.
final _money = RegExp(
  '(?:(?<![A-Za-z])(?<c1>INR|Rs|$_foreign)\\.?|(?<c2>₹))\\)?(?: (?:equivalent|amount))?(?: (?:credited|debited))?\\s*:?\\s*(?<a1>$_amt)'
  '|(?<![\\dxX*•])(?<a2>$_amt)\\s*(?<c3>INR|Rs\\.?|rupees|$_foreign)(?![A-Za-z]| (?:amount|equivalent)\\b)',
  caseSensitive: false,
);

/// State Bank's UPI texts name no currency: "debited by 500.0 on date".
final _bareAmount = RegExp(
  '(?:debited|credited)\\s+(?:by|for|with)\\s+($_amt)(?=\\s)',
  caseSensitive: false,
);

/// What a figure is when it is not the movement.
final _otherFigure = RegExp(
  r'(?:\b(?:bal(?:ance)?|limit|lmt|available|avail|avl|avbl|aval|clr|clear|outstanding|due|charges?|fees?|gst|rate)\b[^\d₹]{0,24}|@\s*|\bper\s+)$',
  caseSensitive: false,
);

final _balanceFigure = RegExp(
  r'\b(?:bal(?:ance)?|limit|lmt|available|avail|avl|avbl|aval|clr|clear|outstanding|due|rate)\b[^\d₹]{0,24}$',
  caseSensitive: false,
);

final _out = RegExp(
  r'\b(?:debited|money transfer|debit(?= of| for| by| alert|:| inr| rs)|recovered|deducted|moved from|sent(?! by you)|spent|paid|cleared|withdrawn|withdrawal|withdrew|transferred|used|using(?: your| [a-z]+ (?:bank )?(?:debit|credit) card)|processed from|carried out|charged|is billed|purchase|made (?:an?|the) (?:\w+ ){0,3}payment|dr\b)',
  caseSensitive: false,
);
final _in = RegExp(
  r'\b(?:credited|credit(?=\s*:| of| for| by| alert| in your| has been)|by transfer|received|receipt of|posted to|landed in|arrived in|deposited|deposit(?= of| by)|refund(?:ed)?|reversed|reversal|added to your|cr\b)',
  caseSensitive: false,
);

/// A card used, with nothing that says which way: "The transaction on your
/// Credit Card for INR 7,150.00 is Approved".
final _cardUsed = RegExp(
  r'\b(?:transaction|txn|charge)\b.{0,160}?\b(?:approved|successful|done|card)\b|\b(?:transfer|remittance)\b.{0,80}?\b(?:complete|completed|successful|done|executed)\b'
  r'|\b(?:standing instructions?|payment)\b.{0,120}?\b(?:executed|successful)\b|\b(?:neft|rtgs|imps) of (?:rs|inr)\b.{0,20}? from a\/c\b.{0,80}? accepted\b|\bprocessed your (?:imps|neft|rtgs|upi)\b',
  caseSensitive: false,
);

final _paidIn = RegExp(
  r'\bcredited (?:to|account)\b|\bdate of credit\b|\bcredited on\b|\binterest\b[^.]{0,60}\bcredited\b|\bfunds received\b',
  caseSensitive: false,
);

/// A notice about a payee or a limit, not about money.
final _notice = RegExp(
  r'\b(?:beneficiary|payee)\b[^.]{0,60}\b(?:added|registered|activated|in your)\b|\badded\b[^.]{0,80}\bas (?:a )?(?:beneficiary|payee)\b',
  caseSensitive: false,
);

/// "Bal in A/c XX0917 as on 24-11-2026 is Rs 8866.20 CR": what is there, not
/// what moved.
final _balanceOnly = RegExp(
  r'^(?![\s\S]*\b(?:credited|debited|debit|credit(?=\s*:)|spent|paid|sent|received|withdrawn|deposited)\b)[\s\S]{0,120}\bbal(?:ance)?\b[\s\S]{0,80}\bis\b',
  caseSensitive: false,
);

final _pending = RegExp(
  r'\b(?:will be|would be|to be|you can get|pre-?approved|pre-?qualified|eligible|qualif(?:y|ies)|is due|(?<!amount )due on|due date|scheduled|upcoming|request(?:ed|s)? (?:for|money|you|rs|inr)|has requested|pending|initiated a request|mandate (?:is |has been |was )?(?:created|registered|set|successfully)|failed|declined|unsuccessful|not (?:been )?(?:processed|completed|debited|credited)|could not|insufficient|rejected|cancelled|your dispute|dispute (?:registered|received)|matures?|maturing|will be decided|returned unpaid)\b',
  caseSensitive: false,
);

final _dates = RegExp(
  r'(?<![\d.])(\d{4}-\d{2}-\d{2}|\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+\d{1,2},?\s+\d{4}|\d{1,2}[\s\-]?(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s\-,]*\d{2,4})(?!\d)',
  caseSensitive: false,
);

/// The end of a sentence, not the dot of "Rs. 4,000" or "No. 12".
final _stop = RegExp(
  r'(?<!\b(?:rs|no|mr|ms|mrs|dr|ref|acct?|a/c))[.!]\s',
  caseSensitive: false,
);

final _typeField = RegExp(
  r'\b(?:transaction |txn )?type\s*:\s*(?:credit|debit)\b(?! card)',
  caseSensitive: false,
);

final _reachedOther = RegExp(
  r'(?<!could not be )(?<!not been )\bcredited (?:to|in|into) (?:the |your |ur )?(?:beneficiary|payee|recipient|receiver|remittee)\b',
  caseSensitive: false,
);
final _leftMine = RegExp(
  r'\b(?:debited|deducted)\b|\bfrom (?:your|ur|a/?c|acct?|account)\b|\bsent\b',
  caseSensitive: false,
);

final _cameHome = RegExp(
  r'\b(?:returned|reversed|refunded) and credited\b|\bcredited back to your\b',
  caseSensitive: false,
);

final _cardGotPaid = RegExp(
  r'\b(?:payment|paid)\b(?:[^.]|\.(?=\d)){0,80}?\bcard\b(?:[^.]|\.(?=\d)){0,50}?\b(?:has been |was |is )?received\b|\breceived\b(?:[^.]|\.(?=\d)){0,30}?\bpayment\b(?:[^.]|\.(?=\d)){0,40}?\bcard\b',
  caseSensitive: false,
);

final _movedOn = RegExp(
  r'\b(?:cleared|debited|credited|executed|processed|paid)\s+on\s*:?\s*$',
  caseSensitive: false,
);

/// A name after from, to or at, up to the next field.
const _who =
    r"(?<m>[A-Za-z][A-Za-z0-9&'.@\-*/ ]{1,48}?)"
    r'(?=\s+(?:on|ref|refno|upi|via|avl|aval|avail|info|for|dated?|at|has|is|was|if|not|using|with|through|by)\b|\s*[.;,(]\s*(?:\D|$)|\s*\||\s*$|\s+\d{1,2}[/\-])';
final _notAccount =
    r'(?!(?:your|my|the|hdfc|icici|sbi|axis|kotak)?\s*(?:bank\s*)?(?:a\s?/\s?c|acct?|account|card|ac)\b)';
const _month = '(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*';
final _toWho = RegExp(
  '\\b(?:to|trf to|towards|at|on(?=\\s+[A-Z]{3}))\\s+(?:vpa\\s+)?$_notAccount(?!your\\b|$_month\\s*\\d|date\\b|\\d)$_who',
  caseSensitive: false,
);
final _fromWho = RegExp(
  '\\b(?:from|by)\\s+(?:vpa\\s+)?$_notAccount(?!your\\b|rs\\b|inr\\b|\\d|neft\\b|imps\\b|upi\\b|rtgs\\b|transfer\\b|cash\\b)$_who',
  caseSensitive: false,
);

/// "RAHUL SHARMA credited" (ICICI names the other side this way).
final _thenCredited = RegExp(
  r';\s*(?<m>[A-Za-z][A-Za-z0-9 .&]{1,40}?)\s+credited',
  caseSensitive: false,
);

/// "Info: NEFT-CITIN26123-AL ANSARI EXCHANGE", "UPI/P2A/6345/RAHUL".
final _info = RegExp(
  r'(?:\binfo\b\s*[:.\-]?\s*|(?<![A-Za-z]))(?<m>(?:UPI|IMPS|NEFT|RTGS|ACH|NACH|INWARD|FT|TT|SWIFT)\s?(?:Cr|Dr)?\s?[\-/:*][A-Za-z0-9/\-:*. &]{3,90})',
  caseSensitive: false,
);

/// "Info: IRCTC."
final _plainInfo = RegExp(
  r"\binfo\s*:\s*(?<m>[A-Za-z][A-Za-z0-9&'*\- ]{1,40}?)(?=\s*(?:[.|,;]|$))",
  caseSensitive: false,
);

/// The named part of a slash or dash separated reference.
String? _nameInRef(String ref) {
  final parts = [
    for (final p in ref.split(RegExp(r'[/\-:*]')))
      if (p.trim().isNotEmpty) p.trim(),
  ];
  String? best;
  for (final p in parts) {
    if (RegExp(r'\d').hasMatch(p) || p.length < 3) continue;
    if (RegExp(
      r'^(?:UPI|IMPS|NEFT|RTGS|ACH|NACH|INWARD|SWIFT|P2A|P2M|P2P|CR|DR|INFO|INB|MOB|INR|HDFC|ICIC|SBIN|UTIB|KKBK|CITI|PAYMENT|TRANSFER|NEFT CR|NEFT DR)$',
      caseSensitive: false,
    ).hasMatch(p)) {
      continue;
    }
    if (best == null || p.length > best.length) best = p;
  }
  return best;
}

/// The reader for one Indian bank (or, with no bank, for a text that names
/// one in its words).
class IndianBankParser implements MessageParser {
  IndianBankParser(this.bank);
  final IndianBank bank;

  @override
  String get institution => bank.key;

  @override
  bool matches(String? sender, String text) {
    if (indianBankFromSender(sender)?.key == bank.key) return true;
    if (sender != null && sender.trim().isNotEmpty) return false;
    // A UAE bank's own text can name an Indian bank it sent money to: only a
    // text in rupees and in nothing else is that bank's.
    if (!_rupees.hasMatch(text) ||
        RegExp(r'\b(?:AED|Dhs?)\b', caseSensitive: false).hasMatch(text)) {
      return false;
    }
    return [bank.name, ...bank.aliases].any(
      (n) => RegExp(
        '(?<![A-Za-z])${RegExp.escape(n)}(?![A-Za-z])',
        caseSensitive: false,
      ).hasMatch(text),
    );
  }

  @override
  ParsedTransaction? parse(String text, {DateTime? receivedAt}) {
    // One field a line in many mails: a line's end keeps "XX1694" and the
    // next line's "INR" apart. A label alone on its line belongs to the next.
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.isEmpty) return null;
    final t = text
        .trim()
        .replaceAll(RegExp(r':[ \t]*\r?\n\s*'), ': ')
        .replaceAll(RegExp(r'\s*\n\s*'), ' | ')
        .replaceAll(RegExp(r'\s+'), ' ');

    // Which way: the first completed verb is about the person's account.
    // Anything after it ("RAHUL credited") is about the other side.
    final o = _out.firstMatch(t), i = _in.firstMatch(t);
    if (_notice.hasMatch(t) || _balanceOnly.hasMatch(t)) return null;
    final used = o == null && i == null ? _cardUsed.firstMatch(t) : null;
    final typed = _typeField.firstMatch(t);
    if (o == null && i == null && used == null && typed == null) return null;
    Direction direction;
    if (used != null || (o == null && i == null)) {
      direction = Direction.debit;
    } else if (o == null) {
      direction = Direction.credit;
    } else if (i == null) {
      direction = Direction.debit;
    } else {
      direction = i.start < o.start ? Direction.credit : Direction.debit;
    }
    // "NEFT for INR 25,000 has been credited to beneficiary RAVI": the far
    // end's confirmation of money that already left. Its own debit alert is
    // the payment; this one alone would invent income.
    if (_reachedOther.hasMatch(t)) {
      if (!_leftMine.hasMatch(t)) return null;
      direction = Direction.debit;
    }
    // Interest or a remittance "paid" to an account the text says was
    // credited came in.
    if (direction == Direction.debit &&
        !_reachedOther.hasMatch(t) &&
        _paidIn.hasMatch(t) &&
        !RegExp(r'\bdebited\b', caseSensitive: false).hasMatch(t)) {
      direction = Direction.credit;
    }
    // "INR 15,120.75 paid towards your Credit Card has been received": the
    // card's own receipt.
    if (direction == Direction.debit && _cardGotPaid.hasMatch(t)) {
      direction = Direction.credit;
    }
    final type = statedDirection(t);
    if (type != null && !_reachedOther.hasMatch(t)) direction = type;
    // "NEFT could not be credited to the beneficiary. The amount has been
    // returned and credited to your account".
    final home = _cameHome.firstMatch(t);
    if (home != null) direction = Direction.credit;
    final verb =
        home ??
        used ??
        (direction == Direction.credit ? i ?? o : o ?? i) ??
        typed!;
    // A sentence that says it has yet to happen, or did not, moved nothing.
    final from = t.lastIndexOf(_stop, verb.start);
    final next = t.indexOf(_stop, verb.end);
    final sentence = t.substring(
      from < 0 ? 0 : from,
      next < 0 ? t.length : next,
    );
    if (_pending.hasMatch(sentence)) return null;

    int? minor;
    var currency = 'INR';
    // Rupees first: a remittance advice also says what was sent in dirhams.
    final figures = _money.allMatches(t).toList();
    bool rupees(RegExpMatch m) =>
        m.namedGroup('c2') != null ||
        RegExp('^(?:INR|RS|RUPEES)').hasMatch(
          (m.namedGroup('c1') ?? m.namedGroup('c3') ?? '').toUpperCase(),
        );
    for (final m in [
      ...figures.where(rupees),
      ...figures.where((m) => !rupees(m)),
    ]) {
      final before = t.substring(m.start < 34 ? 0 : m.start - 34, m.start);
      if (_otherFigure.hasMatch(before)) continue;
      final v = parseMinorUnits(m.namedGroup('a1') ?? m.namedGroup('a2')!);
      if (v == null || v <= 0) continue;
      minor = v;
      final c = (m.namedGroup('c1') ?? m.namedGroup('c3') ?? '').toUpperCase();
      if (RegExp('^(?:$_foreign)\$').hasMatch(c)) currency = c;
      break;
    }
    // A bank's own charge is the movement when nothing else is.
    if (minor == null) {
      for (final m in figures.where(rupees)) {
        final before = t.substring(m.start < 34 ? 0 : m.start - 34, m.start);
        if (_balanceFigure.hasMatch(before)) continue;
        minor = parseMinorUnits(m.namedGroup('a1') ?? m.namedGroup('a2')!);
        if (minor != null && minor > 0) break;
      }
    }
    final whole = labelledAmount(flat, direction);
    if (whole != null) {
      minor = whole.minor;
      currency = whole.currency;
    }
    if (minor == null) {
      final m = _bareAmount.firstMatch(t);
      if (m != null) minor = parseMinorUnits(m.group(1)!);
    }
    if (minor == null || minor <= 0) return null;

    // A debit card with the account beside it is that account.
    final digits =
        (direction == Direction.debit ? accountBehindDebitCard(flat) : null) ??
        ownAccountDigits(flat, direction);

    var postedAt = receivedAt;
    var dateOnly = false;
    // The day the money moved, before a cheque's or a value date.
    final days = _dates.allMatches(t).toList();
    bool moved(RegExpMatch m) => _movedOn.hasMatch(
      t.substring(m.start < 24 ? 0 : m.start - 24, m.start),
    );
    for (final m in [...days.where(moved), ...days.where((m) => !moved(m))]) {
      final d = _day(m.group(1)!.trim());
      if (d == null) continue;
      if (receivedAt != null &&
          toDubaiDate(receivedAt).daysSince(d).abs() > 40) {
        continue;
      }
      postedAt = atDate(d, receivedAt);
      dateOnly = true;
      break;
    }

    return ParsedTransaction(
      amountMinor: minor,
      currency: currency,
      direction: direction,
      merchantRaw: _merchant(t, direction),
      last4: digits,
      postedAt: postedAt,
      institution: bank.name,
      confidence: digits == null ? 0.6 : 0.85,
      dateOnly: dateOnly,
    );
  }

  /// "02-12-26", "02Dec26" and "Nov 25, 2026".
  static CalDate? _day(String s) {
    final m = RegExp(r'^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})$').firstMatch(s);
    return parseDate(m == null ? s : '${m[2]} ${m[1]} ${m[3]}');
  }

  String? _merchant(String t, Direction direction) {
    String? clean(String? s) {
      final v = s
          ?.replaceAll(RegExp(r'^[\s.\-,*]+|[\s.\-,*]+$'), '')
          .replaceAll(RegExp(r'\s{2,}'), ' ');
      return v == null || v.length < 2 ? null : v;
    }

    if (direction == Direction.debit) {
      final then = clean(_thenCredited.firstMatch(t)?.namedGroup('m'));
      if (then != null) return then;
    }
    final info = _info.firstMatch(t)?.namedGroup('m');
    final inRef = info == null
        ? null
        : clean(
            _nameInRef(
              info.split(RegExp(r'\bnot you\b', caseSensitive: false)).first,
            ),
          );
    final who = clean(
      (direction == Direction.debit ? _toWho : _fromWho)
          .firstMatch(t)
          ?.namedGroup('m'),
    );
    return who ?? inRef ?? clean(_plainInfo.firstMatch(t)?.namedGroup('m'));
  }
}

/// One reader per bank.
final List<IndianBankParser> indianBankParsers = [
  for (final b in indianBanks) IndianBankParser(b),
];
