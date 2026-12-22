/// Fixed deposit advice mail (#555): reads the bank's own booking, renewal,
/// maturity and closure advice for a fixed (term) deposit, from UAE and
/// Indian banks, into the deposit's details.
///
/// Pure, deterministic Dart: rules only, no network, no model. It sees the
/// sender, the subject and the mail's text (HTML is stripped first). Rate
/// promotions, maturity reminders, loan offers, statements, interest
/// certificates and interest credits are NOT advices and return null, so a
/// promotion can never become a holding.
///
/// A field the mail does not show is null; nothing is guessed from an
/// unrelated figure (a promotional rate in the footer is never the deposit's
/// rate).
library;

import 'dates.dart';
import 'holdings/holding_meta.dart';
import 'receipts/receipt_parsers.dart' show htmlToLines;

/// What happened to the deposit.
enum DepositAdviceKind {
  /// A new deposit was booked.
  opened,

  /// A deposit rolled over into a new term (the figures are the new term's).
  renewed,

  /// A deposit reached maturity and was paid out.
  matured,

  /// A deposit was closed before maturity.
  closed,
}

class DepositAdvice {
  const DepositAdvice({
    required this.kind,
    required this.bank,
    required this.country,
    required this.currency,
    required this.principalMinor,
    this.rateBps,
    this.startOn,
    this.maturesOn,
    this.tenureMonths,
    this.tenureDays,
    this.maturityAmountMinor,
    this.last4,
    this.compounding,
    this.payout,
    this.autoRenew,
  });

  final DepositAdviceKind kind;

  /// The bank's everyday name ("Emirates NBD", "HDFC Bank").
  final String bank;

  /// 'AE', 'IN' or '' when the sender is not a known bank.
  final String country;

  /// ISO code of the deposit ("AED", "INR", "USD").
  final String currency;
  final int principalMinor;

  /// Yearly rate in basis points (7.25% is 725); for an Islamic deposit, the
  /// expected profit rate.
  final int? rateBps;
  final CalDate? startOn, maturesOn;

  /// Tenure as printed: whole months (years count as 12) and extra days.
  final int? tenureMonths, tenureDays;

  /// Opened or renewed: the amount due at maturity. Matured or closed: the
  /// amount paid out.
  final int? maturityAmountMinor;

  /// Last four digits of the deposit number (never the full number).
  final String? last4;

  final Compounding? compounding;
  final DepositPayout? payout;
  final bool? autoRenew;

  /// The maturity date, from the mail or worked out from start plus tenure.
  CalDate? get maturityDate {
    if (maturesOn != null) return maturesOn;
    final s = startOn;
    if (s == null || (tenureMonths == null && tenureDays == null)) return null;
    return addTenure(s, tenureMonths ?? 0, tenureDays ?? 0);
  }

  /// Key to find the same deposit again (a renewal or maturity of a deposit
  /// booked earlier): bank plus the last four digits. Null without digits.
  String? get matchKey => last4 == null ? null : '${bank.toLowerCase()}|$last4';
}

/// [start] plus [months] calendar months (clamped to the month's last day)
/// plus [days].
CalDate addTenure(CalDate start, int months, int days) {
  final total = start.month - 1 + months;
  final y = start.year + total ~/ 12;
  final m = total % 12 + 1;
  final last = DateTime.utc(y, m + 1, 0).day;
  return CalDate(y, m, start.day > last ? last : start.day).addDays(days);
}

/// The deposit's details for a holding, or null when the advice lacks the
/// rate or the dates a holding needs. [fallbackStart] (usually the day the
/// mail arrived) stands in for a missing start date.
DepositMeta? depositMetaFromAdvice(DepositAdvice a, {CalDate? fallbackStart}) {
  final rate = a.rateBps;
  final start = a.startOn ?? fallbackStart;
  if (rate == null || start == null) return null;
  final mat =
      a.maturesOn ??
      ((a.tenureMonths == null && a.tenureDays == null)
          ? null
          : addTenure(start, a.tenureMonths ?? 0, a.tenureDays ?? 0));
  if (mat == null || !(mat > start)) return null;
  // UAE term deposits pay interest at maturity; Indian banks compound
  // quarterly. What the mail states wins.
  final comp =
      a.compounding ??
      (a.country == 'IN' ? Compounding.quarterly : Compounding.atMaturity);
  return DepositMeta(
    bank: a.bank,
    principalMinor: a.principalMinor,
    rateBps: rate,
    startOn: start,
    maturesOn: mat,
    compounding: comp,
    payout: a.payout ?? DepositPayout.cumulative,
    autoRenew: a.autoRenew ?? false,
  );
}

// ---- senders --------------------------------------------------------------------

const _banks = <String, (String, String)>{
  'emiratesnbd.com': ('Emirates NBD', 'AE'),
  'emiratesislamic.ae': ('Emirates Islamic', 'AE'),
  'adcb.com': ('ADCB', 'AE'),
  'bankfab.com': ('First Abu Dhabi Bank', 'AE'),
  'mashreq.com': ('Mashreq', 'AE'),
  'dib.ae': ('Dubai Islamic Bank', 'AE'),
  'adib.ae': ('ADIB', 'AE'),
  'rakbank.ae': ('RAKBANK', 'AE'),
  'cbd.ae': ('Commercial Bank of Dubai', 'AE'),
  'hsbc.ae': ('HSBC UAE', 'AE'),
  'hdfcbank.net': ('HDFC Bank', 'IN'),
  'hdfcbank.com': ('HDFC Bank', 'IN'),
  'icicibank.com': ('ICICI Bank', 'IN'),
  'sbi.co.in': ('State Bank of India', 'IN'),
  'axisbank.com': ('Axis Bank', 'IN'),
  'kotak.com': ('Kotak Mahindra Bank', 'IN'),
  'idfcfirstbank.com': ('IDFC FIRST Bank', 'IN'),
  'yesbank.in': ('Yes Bank', 'IN'),
  'indusind.com': ('IndusInd Bank', 'IN'),
  'federalbank.co.in': ('Federal Bank', 'IN'),
  'aubank.in': ('AU Small Finance Bank', 'IN'),
  'bajajfinserv.in': ('Bajaj Finance', 'IN'),
};

(String, String) _sender(String from) {
  final addr = RegExp(r'[\w.+\-]+@([\w.\-]+)').firstMatch(from);
  final domain = addr?.group(1)?.toLowerCase() ?? '';
  for (final e in _banks.entries) {
    if (domain == e.key || domain.endsWith('.${e.key}')) return e.value;
  }
  var name = from.split('<').first.replaceAll('"', '').trim();
  if (name.isEmpty) name = domain.split('.').first;
  name = name
      .replaceAll(
        RegExp(
          r'\b(alerts?|insta ?alerts?|no-?reply|notifications?)\b',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  return (name, '');
}

// ---- text -----------------------------------------------------------------------

RegExp _ci(String p) => RegExp(p, caseSensitive: false);

List<String> _lines(String body) {
  final isHtml = _ci(r'<(html|body|div|table|p|br|td)\b').hasMatch(body);
  final raw = isHtml ? htmlToLines(body) : body.split(RegExp(r'\r?\n'));
  return [
    for (final l in raw)
      if (l.replaceAll(RegExp(r'\s+'), ' ').trim() case final t
          when t.isNotEmpty)
        t,
  ];
}

/// Marketing, legal and safety lines that ride along in a real advice.
final _footerRe = _ci(
  r'T&C|terms and conditions|\bup to \d|rates? up to|never share|'
  r'system generated|do not reply|helpline|call us|book now|invest now|'
  r'apply now|click here|form 15[gh]|\bTDS\b|for senior citizens',
);

final _depositWordRe = _ci(
  r'\b(fixed|term|time|investment|wakala|mudaraba(h)?)\s+deposits?\b|'
  r'\bFDs?\b|\bdeposit\s+(number|no\b|account|reference|amount|value)|'
  r'\be-?TDR\b|\bTD\s+(account|no)',
);

// Mail that talks about a deposit but is not an advice.
final _rejectSubjectRe = _ci(
  r'statement|certificate|form 16a|\bTDS\b|\bloan\b|overdraft|borrow|'
  r'revis|interest credited|interest payout|reminder|maturing soon|'
  r'due for renewal|offer|\bearn\b|rates? (are )?here|deserves',
);
final _rejectBodyRe = _ci(
  r'is maturing|is due for (renewal|maturity)|about to mature|'
  r'could not be processed|no deposit was|unsuccessful|was not (booked|created)|'
  r'request (has )?failed|lying idle|pre-?approved',
);

final _closedRe = _ci(
  r'prematur|pre-mature|before (its )?maturity|liquidat|withdrawn before|'
  r'closed (on|at|as per) your request|closed as requested|'
  r'(deposit|has been|was) (closed|broken)(?! on maturity)',
);
final _renewedRe = _ci(
  r'(has been|have been|was|been|is|successfully|auto)\s+(auto\s+)?renewed|'
  r'renewed (successfully|for)|renewal (advice|confirmation)|rolled over|'
  r'renewal of your',
);
final _maturedRe = _ci(
  r'has matured|matured (on|and)|reached maturity|paid on maturity|'
  r'paid out on maturity|closed on maturity|closed upon maturity|'
  r'maturity proceeds|maturity advice|proceeds have been credited|'
  r'(have|has) matured',
);
final _openedRe = _ci(
  r'(has been|have been|is|was|been)\s+(successfully\s+)?'
  r'(booked|opened|created|placed)|booked successfully|'
  r'booking (confirmation|advice)|confirm the booking|'
  r'(deposit|FD) (advice|confirmation)|confirmation: new|'
  r'(is|now) active\b',
);

// ---- money ----------------------------------------------------------------------

const _curRe = r'(AED|INR|USD|US\$|Rs\.?|₹|Dhs?\.?|د\.إ)';
const _numRe = r'(\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)';
final _moneyRe = RegExp(
  '$_curRe\\s*$_numRe|$_numRe\\s*(AED|INR|USD)\\b',
  caseSensitive: false,
);

String? _iso(String? mark) {
  if (mark == null) return null;
  final m = mark.toUpperCase().replaceAll('.', '');
  if (m == 'AED' || m.startsWith('DH') || mark.contains('د')) return 'AED';
  if (m == 'INR' || m == 'RS' || mark == '₹') return 'INR';
  if (m == 'USD' || m == r'US$') return 'USD';
  return null;
}

int _minor(String n) {
  final t = n.replaceAll(',', '');
  final parts = t.split('.');
  final whole = int.parse(parts[0]);
  final frac = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  return whole * 100 + int.parse(frac.substring(0, 2));
}

class _Money {
  const _Money(this.minor, this.currency, this.start, this.end);
  final int minor;
  final String? currency;
  final int start, end;
}

List<_Money> _monies(String s) => [
  for (final m in _moneyRe.allMatches(s))
    _Money(
      _minor(m.group(2) ?? m.group(3)!),
      _iso(m.group(1) ?? m.group(4)),
      m.start,
      m.end,
    ),
];

_Money? _moneyIn(String s) {
  final all = _monies(s);
  if (all.isNotEmpty) return all.first;
  final bare = RegExp('^$_numRe\$').firstMatch(s.trim());
  return bare == null
      ? null
      : _Money(_minor(bare.group(1)!), null, 0, s.length);
}

// ---- dates, rate, tenure, number ---------------------------------------------

const _monthNames = {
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
  if (m < 1 || m > 12 || d < 1 || d > DateTime.utc(y, m + 1, 0).day) {
    return null;
  }
  return CalDate(y, m, d);
}

final _dateFinders = <(RegExp, CalDate? Function(Match))>[
  (
    RegExp(r'\b(\d{4})-(\d{2})-(\d{2})\b'),
    (m) => _mk(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)),
  ),
  (
    RegExp(
      r'\b(\d{1,2})(?:st|nd|rd|th)?[\-/ .]([A-Za-z]{3,9})\.?[\-/ ,.]*'
      r'(\d{4}|\d{2})\b',
    ),
    (m) {
      final mo = _monthNames[m[2]!.substring(0, 3).toLowerCase()];
      return mo == null ? null : _mk(int.parse(m[3]!), mo, int.parse(m[1]!));
    },
  ),
  (
    RegExp(r'\b([A-Za-z]{3,9})\.? (\d{1,2})(?:st|nd|rd|th)?,? (\d{4})\b'),
    (m) {
      final mo = _monthNames[m[1]!.substring(0, 3).toLowerCase()];
      return mo == null ? null : _mk(int.parse(m[3]!), mo, int.parse(m[2]!));
    },
  ),
  (
    RegExp(r'\b(\d{1,2})[\-/.](\d{1,2})[\-/.](\d{4}|\d{2})\b'),
    (m) => _mk(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!)),
  ),
];

(CalDate, int)? _dateAt(String s) {
  (CalDate, int)? best;
  for (final (re, f) in _dateFinders) {
    for (final m in re.allMatches(s)) {
      final d = f(m);
      if (d == null) continue;
      if (best == null || m.start < best.$2) best = (d, m.start);
      break;
    }
  }
  return best;
}

CalDate? _date(String s) => _dateAt(s)?.$1;

/// The date right after [cue] in [line] ("placed on 22 July 2026").
CalDate? _dateAfter(String line, RegExp cue) {
  for (final m in cue.allMatches(line)) {
    final hit = _dateAt(line.substring(m.end));
    if (hit != null && hit.$2 <= 3) return hit.$1;
  }
  return null;
}

int? _rate(String s) {
  final m = RegExp(r'(\d{1,2}(?:\.\d{1,3})?)\s*%').firstMatch(s);
  if (m == null) return null;
  final v = (double.parse(m[1]!) * 100).round();
  return v > 0 && v < 3000 ? v : null;
}

(int?, int?)? _tenure(String s) {
  int n(String re) {
    final m = _ci(re).firstMatch(s);
    return m == null ? 0 : int.parse(m[1]!);
  }

  final y = n(r'(\d{1,2})\s*(?:years?|yrs?|y)\b');
  final mo = n(r'(\d{1,3})\s*(?:months?|mths?|mos?|m)\b');
  final d = n(r'(\d{1,4})\s*(?:days?|d)\b');
  if (y == 0 && mo == 0 && d == 0) return null;
  final months = y * 12 + mo;
  return (months == 0 ? null : months, d == 0 ? null : d);
}

final _maskRe = RegExp(
  r'(?:[Xx*]{2,}|\.{3}|•{2,})[\s\-]?(\d{4})\b|\bending (?:with )?(\d{4})\b',
);

String? _last4(String s) {
  final m = _maskRe.firstMatch(s);
  if (m != null) return m[1] ?? m[2];
  final bare = RegExp(r'\b\d{6,20}\b').firstMatch(s);
  return bare == null ? null : bare[0]!.substring(bare[0]!.length - 4);
}

// ---- labels ---------------------------------------------------------------------

enum _F { number, principal, rate, start, maturity, tenure, matAmount, payout }

final _labels = <_F, RegExp>{
  _F.number: _ci(
    r'^(fixed |term |time )?(deposit|fd|td|e-?tdr)\s*(account\s*)?'
    r'(number|no\.?|reference|ref\.?|a/?c\s*no\.?)$|^td account number$',
  ),
  _F.principal: _ci(
    r'^(deposit amount|principal( amount)?|amount|deposit value|'
    r'amount deposited|fd amount|deposit principal|investment amount|'
    r'renewed amount|renewal amount)$',
  ),
  _F.rate: _ci(r'\brate\b|^roi$|^interest( \(?p\.?a\.?\)?)?$'),
  _F.start: _ci(
    r'^(value date|start date|date of deposit|booking date|deposit date|'
    r'effective date|opening date|date of booking|renewal date|'
    r'renewed on|booked on)$',
  ),
  _F.maturity: _ci(
    r'^((original )?maturity date|due date|date of maturity|matures on|'
    r'maturing on)$',
  ),
  _F.tenure: _ci(r'^((original )?tenure|period|tenor|term|duration)$'),
  _F.matAmount: _ci(
    r'^(maturity amount|maturity value|amount on maturity|'
    r'expected maturity amount|maturity proceeds|amount credited|'
    r'net maturity value|closure proceeds|net amount paid|payout amount|'
    r'net amount credited|proceeds)$',
  ),
  _F.payout: _ci(
    r'^(interest payout|interest frequency|maturity instruction|'
    r'payout option|interest payment|scheme)$',
  ),
};

/// (label, value) pairs: "Label: value" on one line, or a short label line
/// followed by its value (an HTML table cell pair).
Map<_F, String> _pairs(List<String> lines) {
  final out = <_F, String>{};
  void put(String label, String value) {
    // "Deposit Amount (AED)": the bracket names the currency, not the field.
    final cur = RegExp(
      r'\((AED|INR|USD|Rs\.?|₹)\)',
      caseSensitive: false,
    ).firstMatch(label);
    if (cur != null && !_moneyRe.hasMatch(value)) {
      value = '${cur[1]} ${value.trim()}';
    }
    final l = label
        .replaceAll(
          RegExp(r'\((AED|INR|USD|Rs\.?|₹)\)', caseSensitive: false),
          '',
        )
        .trim()
        .replaceAll(RegExp(r'[:\-]+$'), '')
        .trim();
    for (final e in _labels.entries) {
      if (!out.containsKey(e.key) && e.value.hasMatch(l)) {
        out[e.key] = value.trim();
        return;
      }
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final colon = line.indexOf(':');
    if (colon > 0 && colon < 40) {
      put(line.substring(0, colon), line.substring(colon + 1));
    }
    if (line.length <= 40 && i + 1 < lines.length) put(line, lines[i + 1]);
  }
  return out;
}

// ---- prose ----------------------------------------------------------------------

final _matAmountCtxRe = _ci(
  r'(maturity (amount|value|proceeds)( of| will be| is)?|proceeds of|'
  r'amount of)\s*:?\s*$',
);
final _creditedAfterRe = _ci(r'^\s*(has|have) been (credited|paid)');

/// The detector. Null for anything that is not a fixed deposit advice.
DepositAdvice? detectDepositAdvice({
  required String from,
  required String subject,
  required String body,
}) {
  final all = _lines(body);
  final lines = [
    for (final l in all)
      if (!_footerRe.hasMatch(l)) l,
  ];
  final text = lines.join('\n');
  final both = '$subject\n$text';

  if (!_depositWordRe.hasMatch(both)) return null;
  if (_rejectSubjectRe.hasMatch(subject)) return null;
  if (_rejectBodyRe.hasMatch(both)) return null;

  final kind = _closedRe.hasMatch(both)
      ? DepositAdviceKind.closed
      : _renewedRe.hasMatch(both)
      ? DepositAdviceKind.renewed
      : _maturedRe.hasMatch(both)
      ? DepositAdviceKind.matured
      : _openedRe.hasMatch(both)
      ? DepositAdviceKind.opened
      : null;
  if (kind == null) return null;

  final (bank, country) = _sender(from);
  final p = _pairs(lines);

  // Principal and the maturity / payout figure: labels first, then prose.
  _Money? principal = p[_F.principal] == null
      ? null
      : _moneyIn(p[_F.principal]!);
  _Money? matAmount = p[_F.matAmount] == null
      ? null
      : _moneyIn(p[_F.matAmount]!);
  final prose = [
    for (final l in lines)
      if (l.length > 40 && _monies(l).isNotEmpty) l,
  ];
  for (final l in prose) {
    for (final m in _monies(l)) {
      final before = l.substring(0, m.start);
      final after = l.substring(m.end);
      final isMat =
          _matAmountCtxRe.hasMatch(before) ||
          (_creditedAfterRe.hasMatch(after) &&
              kind != DepositAdviceKind.opened &&
              kind != DepositAdviceKind.renewed);
      if (isMat) {
        matAmount ??= m;
      } else {
        principal ??= m;
      }
    }
  }
  if (principal == null) return null;

  // Rate: the labelled one, else "at 7.10%" in the advice's own sentences.
  var rate = p[_F.rate] == null ? null : _rate(p[_F.rate]!);
  if (rate == null) {
    for (final l in prose) {
      final m = RegExp(r'\bat (\d{1,2}(?:\.\d{1,3})?)\s*%').firstMatch(l);
      if (m != null) {
        rate = _rate('${m[1]}%');
        break;
      }
    }
  }

  CalDate? start = p[_F.start] == null ? null : _date(p[_F.start]!);
  CalDate? maturity = p[_F.maturity] == null ? null : _date(p[_F.maturity]!);
  for (final l in prose.isEmpty ? lines : prose) {
    start ??= _dateAfter(
      l,
      _ci(
        r'(booked|opened|created|placed|renewed|starting|effective)\s+on\s+|'
        r'\bfrom\s+',
      ),
    );
    maturity ??= _dateAfter(
      l,
      _ci(r'(mature|matured|maturing|matures)\s+on\s+|\btill\s+|\buntil\s+'),
    );
  }

  (int?, int?)? tenure = p[_F.tenure] == null ? null : _tenure(p[_F.tenure]!);
  if (tenure == null) {
    for (final l in prose) {
      final m = _ci(
        r'\b(?:for|tenure)\s+((?:\d+\s*(?:years?|yrs?|months?|mths?|days?|[ymd])\b\s*)+)',
      ).firstMatch(l);
      if (m != null) {
        tenure = _tenure(m[1]!);
        break;
      }
    }
  }

  // Deposit number: the labelled one, else the first masked number in the
  // advice's own sentences (never the account the proceeds went to).
  String? last4 = p[_F.number] == null ? null : _last4(p[_F.number]!);
  if (last4 == null) {
    final payTo = _ci(r'credited to|to your (savings|current|linked) account');
    for (var i = 0; i < lines.length && last4 == null; i++) {
      var l = lines[i];
      // The account the proceeds went to is not the deposit.
      if (i > 0 && payTo.hasMatch(lines[i - 1]) && lines[i - 1].length <= 40) {
        continue;
      }
      final cut = payTo.firstMatch(l);
      if (cut != null) l = l.substring(0, cut.start);
      final m = _maskRe.firstMatch(l);
      if (m != null) last4 = m[1] ?? m[2];
    }
  }

  if (last4 == null && start == null && maturity == null) return null;

  final currency =
      principal.currency ??
      matAmount?.currency ??
      (country == 'IN' ? 'INR' : (country == 'AE' ? 'AED' : null));
  if (currency == null) return null;

  Compounding? comp;
  DepositPayout? payout;
  bool? autoRenew;
  final po = p[_F.payout]?.toLowerCase() ?? '';
  if (po.isNotEmpty) {
    if (po.contains('cumulative') || po.contains('reinvest')) {
      payout = DepositPayout.cumulative;
    } else if (po.contains('monthly')) {
      payout = DepositPayout.periodic;
      comp = Compounding.monthly;
    } else if (po.contains('quarterly')) {
      payout = DepositPayout.periodic;
      comp = Compounding.quarterly;
    }
    if (po.contains('renew')) autoRenew = true;
    if (po.contains('credit to')) autoRenew = false;
  }

  return DepositAdvice(
    kind: kind,
    bank: bank,
    country: country,
    currency: currency,
    principalMinor: principal.minor,
    rateBps: rate,
    startOn: start,
    maturesOn: maturity,
    tenureMonths: tenure?.$1,
    tenureDays: tenure?.$2,
    maturityAmountMinor: matAmount?.minor,
    last4: last4,
    compounding: comp,
    payout: payout,
    autoRenew: autoRenew,
  );
}
