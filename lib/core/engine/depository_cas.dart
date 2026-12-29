/// India depository consolidated account statement (NSDL / CDSL CAS) (#555):
/// reads the TEXT of the statement (the PDF is opened and its text extracted
/// elsewhere, on the phone) into debt holdings: corporate bonds and NCDs,
/// government securities (including T-bills) and sovereign gold bonds.
/// Equities and mutual fund units are skipped: the mutual fund CAS import
/// already covers funds.
///
/// Pure Dart, no I/O. Layouts handled (as the PDF text comes out):
///
/// NSDL CAS, one table per asset class under each demat account:
///
///     Corporate Bonds (C)
///     ISIN Company Name Coupon Rate Maturity Date Face Value(₹) No. of Bonds Market Price/ Face Value(₹) Value in ₹
///     INE000B07AB1 EXAMPLE FINANCE LIMITED SR I 9.25 NCD 9.25 15-03-2027 1,000.00 25 1,012.40 25,310.00
///
/// CDSL CAS, one holding table per account, balances to three decimals:
///
///     HOLDING STATEMENT AS ON 30-11-2026
///     ISIN Security Current Bal Frozen Bal ... Market Price / Face Value Value (`)
///     INE222D07EF3 DEMO CAPITAL LIMITED SEC RED NCD 10.50% 30JUN2028 FV RS 1000 15.000 0.000 ... 1,020.00 15,300.00
///
/// NSDL tables printed with pipes ("ISIN | Security | No. of Bonds | ...")
/// are read by their column names, so a table without a coupon, maturity or
/// face value column still reads (#626).
///
/// A security name wrapped onto the next line is joined back. The coupon and
/// maturity come from their columns, else from the security name ("10.50%",
/// "30JUN2028", NSDL's short "27JL27"). When a government security or gold
/// bond names only its year ("GOI 7.26% 2040", "SGB 2.50% 2028 SR-VIII") the
/// year is kept as [DepositoryHolding.maturityYear]; [bondMetaFromHolding]
/// then takes 31 December of that year as the estimated maturity, which the
/// user can correct. Values are the market values printed for the statement
/// date. Built against SYNTHETIC samples that follow the public layout; a
/// real statement must confirm the column order before this is trusted.
///
/// Privacy: the investor's name, PAN, address, DP and client ids are never
/// read into the result.
library;

import 'dates.dart';
import 'holdings/holding_meta.dart';

enum Depository { nsdl, cdsl, unknown }

enum DebtSecurity { corporateBond, government, goldBond }

class DepositoryHolding {
  const DepositoryHolding({
    required this.isin,
    required this.name,
    required this.security,
    required this.units,
    required this.valueMinor,
    this.faceValueMinor,
    this.couponBps,
    this.maturesOn,
    this.maturityYear,
    this.perpetual = false,
    this.marketPriceMinor,
  });

  /// The dedupe key: one holding per ISIN.
  final String isin;
  final String name;
  final DebtSecurity security;

  /// Number of bonds / units / grams (gold bonds are one gram a unit).
  final double units;

  /// Face value of one unit, in paise, when the statement shows it.
  final int? faceValueMinor;

  /// Yearly coupon in basis points, when shown (0 for a T-bill).
  final int? couponBps;

  /// The exact maturity date when shown; otherwise [maturityYear] when only
  /// the year is known ("GOI 7.18% 2033").
  final CalDate? maturesOn;
  final int? maturityYear;

  /// A perpetual bond: no maturity date at all.
  final bool perpetual;

  /// Market price of one unit and the market value of the whole holding on
  /// the statement date, in paise.
  final int? marketPriceMinor;
  final int valueMinor;

  DepositoryHolding mergedWith(DepositoryHolding o) => DepositoryHolding(
    isin: isin,
    name: name,
    security: security,
    units: units + o.units,
    valueMinor: valueMinor + o.valueMinor,
    faceValueMinor: faceValueMinor ?? o.faceValueMinor,
    couponBps: couponBps ?? o.couponBps,
    maturesOn: maturesOn ?? o.maturesOn,
    maturityYear: maturityYear ?? o.maturityYear,
    perpetual: perpetual && o.perpetual,
    marketPriceMinor: marketPriceMinor ?? o.marketPriceMinor,
  );
}

class DepositoryCas {
  const DepositoryCas({
    required this.depository,
    required this.statementDate,
    required this.holdings,
    required this.skippedEquities,
    required this.skippedFunds,
    required this.warnings,
  });

  final Depository depository;

  /// The date the market values are for (the period's end or "as on").
  final CalDate? statementDate;

  /// Debt holdings, one per ISIN (the same ISIN in two demat accounts is
  /// added together).
  final List<DepositoryHolding> holdings;

  /// Rows left out because another import covers them (shares, fund units).
  final int skippedEquities, skippedFunds;

  /// Rows that looked like holdings but did not fit the layout.
  final List<String> warnings;

  bool get isEmpty => holdings.isEmpty;
}

// ---- numbers and dates -----------------------------------------------------

final _numTok = RegExp(r'^-?\(?[\d,]+(?:\.\d+)?\)?$');

double? _num(String t) {
  if (!_numTok.hasMatch(t)) return null;
  return double.tryParse(t.replaceAll(RegExp(r'[,()]'), ''));
}

int _paise(double v) => (v * 100).round();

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
  if (m < 1 || m > 12 || d < 1 || d > DateTime.utc(y, m + 1, 0).day) {
    return null;
  }
  return CalDate(y, m, d);
}

final _dateNumRe = RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})\b');
final _dateWordRe = RegExp(
  // "30-JUN-2028", "22 Apr 2064", "1st November 2026" (an ordinal day).
  r'\b(\d{1,2})(?:st|nd|rd|th)?[- ]?([A-Za-z]{3})[A-Za-z]*,?[- ]?(\d{4}|\d{2})\b',
);

/// The first valid date [re] finds in [s] at or after a match start, with
/// its position: a match that is no date ("12 MATURITY 30" before
/// "30-JUN-2028") doesn't hide the one after it.
(int, CalDate)? _firstValid(
  RegExp re,
  String s,
  CalDate? Function(RegExpMatch) read,
) {
  var from = 0;
  while (from <= s.length) {
    final it = re.allMatches(s, from).iterator;
    if (!it.moveNext()) return null;
    final m = it.current;
    final d = read(m);
    if (d != null) return (m.start, d);
    from = m.start + 1;
  }
  return null;
}

/// "2031-03-09": a pipe export's ISO date (#741), year first.
final _dateIsoRe = RegExp(r'(?<![\d\-/.])(\d{4})-(\d{2})-(\d{2})(?![\d\-/])');

CalDate? _dateIn(String s) {
  final iso = _firstValid(
    _dateIsoRe,
    s,
    (m) => _mk(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)),
  );
  final n0 = _firstValid(
    _dateNumRe,
    s,
    (m) => _mk(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!)),
  );
  final n = iso == null || (n0 != null && n0.$1 < iso.$1) ? n0 : iso;
  final w = _firstValid(_dateWordRe, s, (m) {
    final mo = _months[m[2]!.toLowerCase()];
    return mo == null ? null : _mk(int.parse(m[3]!), mo, int.parse(m[1]!));
  });
  if (n == null) return w?.$2;
  if (w == null) return n.$2;
  return n.$1 <= w.$1 ? n.$2 : w.$2;
}

bool _isDateTok(String t) =>
    RegExp(r'^\d{1,2}[-/.]\d{1,2}[-/.]\d{4}$').hasMatch(t) ||
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(t) ||
    RegExp(r'^\d{1,2}-[A-Za-z]{3}-\d{2,4}$').hasMatch(t);

// ---- classification ------------------------------------------------------------

final _isinRe = RegExp(r'^(IN[A-Z0-9]{10})\b');

enum _Section { equity, debtCorporate, government, gold, funds, other, none }

_Section? _sectionOf(String line) {
  final l = line.trim().toLowerCase();
  // A summary row that counts or values a kind of holding ("MUTUAL FUND
  // FOLIOS : 0", "Mutual Fund Folios 2 Folios 2 1,03,976.49") is not the
  // heading of its table.
  if (RegExp(r':\s*\d|\d[\d,]*(?:\.\d+)?\s*$').hasMatch(l)) return null;
  if (RegExp(r'^equities\b|^equity( shares)?\b|^preference shares\b')
      .hasMatch(l)) {
    return _Section.equity;
  }
  if (RegExp(
    r'^(corporate bonds|debentures|bonds|non convertible debentures|'
    r'debt securities|debt instruments)\b',
  ).hasMatch(l)) {
    return _Section.debtCorporate;
  }
  if (RegExp(r'^(government securities|g-?secs?)\b').hasMatch(l)) {
    return _Section.government;
  }
  if (RegExp(r'^sovereign gold bonds?\b').hasMatch(l) &&
      !_isinRe.hasMatch(line)) {
    return _Section.gold;
  }
  if (RegExp(r'^(mutual funds?|mutual fund folios|mutual fund units held)\b')
      .hasMatch(l)) {
    return _Section.funds;
  }
  if (RegExp(
    r'^(securitised|securitized|money market|commercial paper|'
    r'certificate of deposit|alternate investment|nps)\b',
  ).hasMatch(l)) {
    return _Section.other;
  }
  if (RegExp(r'^(nsdl|cdsl) demat account\b').hasMatch(l)) {
    return _Section.none;
  }
  return null;
}

/// A sovereign gold bond, also when CDSL runs the words together
/// ("2.50%GOLDBONDS2031SR-VI").
final _goldRe = RegExp(
  // "SGBDEC27 II-GB", "SGBMAR29XII" (#752): NSE's gold bond codes, "SGB"
  // run into a month and year, or a series ending "-GB".
  r'\bSGB\b|\bSGB(?:JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)\d{2}|'
  r'\b[IVX]{1,5}-GB\b|SOVEREIGN\s*GOLD|\d\s*%\s*GOLD\s?BONDS?|'
  r'GOLD\s?BONDS?\s*(?:19|20)\d\d',
  caseSensitive: false,
);
final _bondWordRe = RegExp(
  r'\bNCDs?\b|DEBENTURE|\bBONDS?\b|\bBD\b|\bDEB\b|\bSEC RED\b|%|'
  r'\bPERP(ETUAL)?\b|\bAT1\b|\bTAX FREE\b',
  caseSensitive: false,
);

/// Words only a debt security's name carries.
final _debtNameRe = RegExp(
  r'%|\bNCDs?\b|DEBENTURE|\bDEB\b|\bSEC RED\b|\bPERP(ETUAL)?\b|'
  r'\bTAX FREE\b|\bBONDS?\b|\bBD\b',
  caseSensitive: false,
);

/// The security type an Indian company ISIN carries in its 8th and 9th
/// characters ("INE280D01584": 01, equity shares; "INE683B07713": 07,
/// debentures; "INE369E08B94": 08, bonds). Null for another ISIN.
String? _isinTypeCode(String isin) {
  if (!isin.startsWith('INE') || isin.length != 12) return null;
  final code = isin.substring(7, 9);
  return RegExp(r'^\d\d$').hasMatch(code) ? code : null;
}

/// The ISIN says equity shares (code 01): an equity, whatever words its
/// issuer's name carries ("GILT EDGE BONDS LIMITED", "NATIONAL DEBT
/// RECOVERY SERVICES LTD").
bool _isinSaysEquity(String isin) => _isinTypeCode(isin) == '01';

/// The ISIN says a debenture or bond (codes 07 and 08).
bool _isinSaysDebt(String isin) {
  final c = _isinTypeCode(isin);
  return c == '07' || c == '08';
}

/// A share, whatever its issuer is called: the ISIN's security code is 01
/// (equity shares), checked before any word of the name, or the name says
/// "equity" or "shares" ("SAMPLE BOND HOLDINGS LTD EQUITY") and its ISIN
/// is not a debenture's.
bool _isShare(String isin, String name) {
  if (_isinSaysEquity(isin)) return true;
  if (_isinSaysDebt(isin)) return false;
  return _nameSaysShare(name);
}

bool _nameSaysShare(String name) =>
    RegExp(
      r'\bEQUITY\b|\bEQ\.? ?SH|\bSHARES\b',
      caseSensitive: false,
    ).hasMatch(name) &&
    !RegExp(r'%|\bNCDs?\b|DEBENTURE', caseSensitive: false).hasMatch(name);

/// "BOND" as a word of an issuer's own name ("BOND STREET TEXTILES LTD",
/// "GOLD BOND FINANCE & INVESTMENTS LTD"): the bond word comes before more
/// name words that end on a company suffix, with no figure after it.
final _issuerBondRe = RegExp(
  r'\bBONDS?\b(?=(?:\s+[A-Z&.,\-]+)*?\s+(?:LTD|LIMITED|CORPORATION|CORP|INC|'
  r'PLC|COMPANY|CO|INDUSTRIES|ENTERPRISES)\.?\s*$)',
  caseSensitive: false,
);

/// [name] without a bond word that is only part of the issuer's name.
String _withoutIssuerBond(String name) =>
    name.replaceAll(_issuerBondRe, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The row's other cells ("Type": "EQ", "Equity", "Equity shares") say it
/// is a share, and nothing in them says debt.
bool _typeSaysShare(String type) =>
    RegExp(
      r'(?:^|\s)(?:EQ|EQUITY|EQUITIES|SHARES?|EQ\.?SH)(?=\s|$)',
      caseSensitive: false,
    ).hasMatch(type) &&
    !_debtNameRe.hasMatch(type) &&
    !RegExp(
      r'\b(DEBT|G-?SECS?|GOVT|GOVERNMENT|SGB|GOLD|T-?BILLS?|SDL|NCDS?)\b',
      caseSensitive: false,
    ).hasMatch(type);

/// What a row is: a debt security this parser keeps, or why it is skipped.
/// [type] is the row's own type cell, where its table has one.
(DebtSecurity?, bool fund) _classify(
  String isin,
  String name,
  _Section s, {
  String type = '',
}) {
  if (isin.startsWith('INF') || s == _Section.funds) return (null, true);
  // The row's own type column says it is a share ("ISIN | Description |
  // Type | ... EQ"), whatever its issuer is called.
  if (_typeSaysShare(type)) return (null, false);
  // An equity ISIN outside a gold bond table is a share, whatever gold
  // words its issuer's name carries ("GOLD BONDS TRADING LIMITED").
  if (_goldRe.hasMatch(name) &&
      _isinSaysEquity(isin) &&
      s != _Section.gold &&
      s != _Section.debtCorporate) {
    return (null, false);
  }
  if (_goldRe.hasMatch(name) || s == _Section.gold) {
    return (DebtSecurity.goldBond, false);
  }
  if (RegExp(r'^IN\d').hasMatch(isin) || s == _Section.government) {
    return (DebtSecurity.government, false);
  }
  if (s == _Section.debtCorporate) {
    // Under a debt heading only a row that says it is a share is skipped
    // (its name, or an equity ISIN with no debt word in the name).
    final share =
        !_isinSaysDebt(isin) &&
        (_nameSaysShare(name) ||
            (_isinSaysEquity(isin) && !_debtNameRe.hasMatch(name)));
    return share ? (null, false) : (DebtSecurity.corporateBond, false);
  }
  if (_isShare(isin, name)) return (null, false);
  if (_isinSaysDebt(isin) && s != _Section.equity && s != _Section.other) {
    return (DebtSecurity.corporateBond, false);
  }
  if (s == _Section.equity || s == _Section.other) return (null, false);
  return _bondWordRe.hasMatch(name)
      ? (DebtSecurity.corporateBond, false)
      : (null, false);
}

// ---- rows ------------------------------------------------------------------------

enum _Layout { nsdlDebt, nsdlOther, cdsl, pipe, cols, unknown }

enum _Col { isin, name, coupon, maturity, face, units, price, value, other }

/// A holding table's header: its layout and which columns it has.
class _Header {
  const _Header(
    this.layout, {
    this.hasCoupon = false,
    this.hasMaturity = false,
    this.hasFace = true,
    this.cols = const [],
    this.spans,
  });
  final _Layout layout;
  final bool hasCoupon, hasMaturity, hasFace;

  /// Pipe and column tables: the column of each cell.
  final List<_Col> cols;

  /// A fixed-width table: each heading's start and end in its line, one per
  /// column of [cols] (#752).
  final List<(int, int)>? spans;

  static const none = _Header(_Layout.unknown);
}

_Col _colOf(String cell) {
  final c = cell.toLowerCase();
  if (c == 'isin') return _Col.isin;
  // "Coupon (%)", "Interest (%)" (a gold bond's 2.50%), "Rate of interest".
  if (c.contains('coupon') ||
      RegExp(
        r'^(?:interest|profit) rate\b|\brate of interest\b|^roi\b|'
        r'^(?:interest|profit)\s*(?:\(\s*%\s*\)|%|p\.?a\.?)',
      ).hasMatch(c)) {
    return _Col.coupon;
  }
  // "Redemption Date" is a gold bond's maturity; "Mat. Date", "Mat Dt" (#752)
  // are short for maturity.
  if (c.contains('maturity') ||
      RegExp(r'^redemption( date)?\b|^mat\.?\s*(date|dt)\b').hasMatch(c)) {
    return _Col.maturity;
  }
  if (c.contains('price') || c.contains('nav')) return _Col.price;
  // "Rate" alone is CDSL's market rate of one unit.
  if (RegExp(r'^(market )?rate\b').hasMatch(c)) return _Col.price;
  if (RegExp(r'^(market |current )?value\b').hasMatch(c)) return _Col.value;
  // "Amount (INR)", "Market Amount" (#760): a fixed-width table's value.
  if (RegExp(r'^(market |closing |current |total )?amount\b').hasMatch(c)) {
    return _Col.value;
  }
  // "Face Value", "Face Val", "Face Val." (#696), "FV".
  if (RegExp(r'\bface val(ue|\.)?(?![a-z])|^fv\b').hasMatch(c)) {
    return _Col.face;
  }
  // CDSL's balance split ("Current | Frozen | Pledged | Free"): the
  // current balance is the holding, pledged and frozen units included; the
  // other balances are parts of it.
  if (RegExp(
    r'^(free|frozen|pledged?|pledge|lock[ \-]?in|locked|earmarked|blocked|'
    r'pending|lent|safe ?keep\w*|remat|demat|pldg|frzn|lckd)\b',
  ).hasMatch(c)) {
    return _Col.other;
  }
  if (RegExp(r'^curr(ent|\.)?$|^(total|closing) (balance|holding)')
      .hasMatch(c)) {
    return _Col.units;
  }
  if (RegExp(
    r'\bno\.? of\b|\bunits?\b|quantity|\bqty\b|'
    r'^curr(ent|\.)? ?bal|\bbalance\b|\bbonds\b|^(no\.? of )?shares$',
  ).hasMatch(c)) {
    return _Col.units;
  }
  if (RegExp(r'security|company|description|name|issuer').hasMatch(c)) {
    return _Col.name;
  }
  // "Instrument", "Scrip", "Particulars" (#761): the security's name.
  if (RegExp(r'^(instrument|scrip|particulars)( name| details)?$')
      .hasMatch(c)) {
    return _Col.name;
  }
  return _Col.other;
}

/// The columns of a fixed-width heading row, split on wide gaps ("ISIN
/// Description   Coupon   Maturity   FV   Units   Market Value"); null when
/// the row is not split that way or lacks the units or value column.
List<_Col>? _gapCols(String raw) {
  final cells = [
    for (final c in raw.trim().split(RegExp(r'\t+| {2,}')))
      if (c.trim().isNotEmpty)
        for (final b in _splitBalanceHeads(c.trim()))
          for (final p in _splitPackedHead(b)) p.$2,
  ];
  // "ISIN / Security" (#752): one heading over the ISIN and the name that
  // follows it in each row.
  if (cells.isNotEmpty) {
    final both = RegExp(
      r'^ISIN\s*[/&+|]\s*(\S.*)$',
      caseSensitive: false,
    ).firstMatch(cells.first);
    if (both != null) cells.replaceRange(0, 1, ['ISIN', both[1]!]);
  }
  if (cells.length < 4) return null;
  final cols = [for (final c in cells) _colOf(c)];
  if (cols.first != _Col.isin ||
      !cols.contains(_Col.units) ||
      !cols.contains(_Col.value) ||
      cols.where((c) => c == _Col.name).length != 1) {
    return null;
  }
  return cols;
}

/// The start and end of each heading in a fixed-width heading row [raw],
/// one per column of [cols] ("ISIN / Security" gives the ISIN and the
/// name the same span); null when they don't line up one to one or the
/// row is split by tabs.
List<(int, int)>? _headSpans(String raw, List<_Col> cols) {
  if (raw.contains('\t')) return null;
  final out = <(int, int)>[];
  for (final m in RegExp(r'\S+(?: \S+)*').allMatches(raw)) {
    if (out.isEmpty &&
        RegExp(r'^ISIN\s*[/&+|]', caseSensitive: false).hasMatch(m[0]!)) {
      out
        ..add((m.start, m.start + 4))
        ..add((m.start, m.end));
      continue;
    }
    // "Qty Closing Price" (#760): two headings packed one space apart.
    for (final (off, part) in _splitPackedHead(m[0]!)) {
      out.add((m.start + off, m.start + off + part.length));
    }
  }
  return out.length == cols.length ? out : null;
}

/// A fixed-width table's row read by its heading's column positions
/// (#752): each figure, date or mark after the name goes to the column it
/// sits under, so an empty cell ("2" under BALANCE, nothing under FACE
/// VAL, "2.50" under CPN%) never shifts the others, and a year inside the
/// name ("GOVT OF INDIA FLOATING RATE BOND 2032") is never a figure. Null
/// when the row can't be read so.
_Parsed? _parseByPosition(String raw, String isin, _Header h) {
  final spans = h.spans!;
  final ni = h.cols.indexOf(_Col.name);
  if (ni < 0 || ni + 1 >= h.cols.length) return null;
  final at = raw.indexOf(isin);
  if (at < 0) return null;
  final firstFig = spans[ni + 1].$1;
  final toks = [
    for (final m in RegExp(r'\S+').allMatches(raw))
      if (m.start >= at + isin.length) m,
  ];
  bool figure(String t) =>
      _num(t.replaceAll(RegExp(r'%$'), '')) != null ||
      _dateIn(t) != null ||
      _isPerpetualTok(t) ||
      RegExp(r'^(perp(etual)?|[-–]+)$', caseSensitive: false).hasMatch(t) ||
      // A floating rate bond's coupon cell (#761): "VAR", "Floating".
      RegExp(r'^(var|variable|float(ing)?)$', caseSensitive: false).hasMatch(t);
  // The figures: from the right, each ending at or after the first figure
  // column's heading starts.
  var cut = toks.length;
  while (cut > 0 && figure(toks[cut - 1][0]!) && toks[cut - 1].end > firstFig) {
    cut--;
  }
  if (cut == toks.length) return null;
  final cells = <_Col, String>{};
  for (final t in toks.sublist(cut)) {
    var best = -1;
    var bestScore = -1 << 30;
    for (var k = ni + 1; k < spans.length; k++) {
      final (s0, e0) = spans[k];
      final overlap = (t.end < e0 ? t.end : e0) - (t.start > s0 ? t.start : s0);
      // Overlap first; else the nearest heading (by its right edge, as
      // figures are printed flush right under their heading).
      final score = overlap > 0 ? overlap * 1000 : -(t.end - e0).abs();
      if (score > bestScore) {
        bestScore = score;
        best = k;
      }
    }
    final col = h.cols[best];
    if (cells.containsKey(col)) return null;
    cells[col] = t[0]!;
  }
  double? numOf(_Col c, {bool pct = false}) {
    final v = cells[c];
    if (v == null) return null;
    return _num(pct ? v.replaceAll(RegExp(r'%$'), '') : v);
  }

  final units = numOf(_Col.units);
  final value = numOf(_Col.value);
  if (units == null || value == null) return null;
  final price = numOf(_Col.price);
  final face = numOf(_Col.face);
  final c = numOf(_Col.coupon, pct: true);
  final mat = cells[_Col.maturity];
  final perp =
      mat != null &&
      RegExp(r'^perp(etual)?$', caseSensitive: false).hasMatch(mat);
  final matYear = mat != null && RegExp(r'^(19|20)\d\d$').hasMatch(mat)
      ? int.parse(mat)
      : null;
  return _Parsed(
    name: [for (final t in toks.take(cut)) t[0]!].join(' '),
    units: units,
    value: _paise(value),
    price: price == null ? null : _paise(price),
    face: face == null || face <= 0 ? null : _paise(face),
    coupon: c != null && c >= 0 && c < 30 ? (c * 100).round() : null,
    maturity: mat == null || perp || matYear != null ? null : _dateIn(mat),
    maturityYear: matYear,
    perpetual: perp,
  );
}

/// Two headings a right-aligned fixed-width row packs one space apart
/// ("Qty Closing Price", "Units Market Value", #760): a units heading next
/// to a price, value or face value heading is two columns. Each part with
/// its offset in [cell]. Any other cell stays whole.
List<(int, String)> _splitPackedHead(String cell) {
  final words = [for (final m in RegExp(r'\S+').allMatches(cell)) m];
  final unitsRe = RegExp(
    r'^(qty|quantity|units?|shares|bonds|balance|no\.? of \w+)$',
    caseSensitive: false,
  );
  const figures = {_Col.price, _Col.value, _Col.face};
  for (var i = 1; i < words.length; i++) {
    final left = cell.substring(0, words[i - 1].end);
    final right = cell.substring(words[i].start);
    final lu = unitsRe.hasMatch(left), ru = unitsRe.hasMatch(right);
    if ((lu && figures.contains(_colOf(right))) ||
        (ru && figures.contains(_colOf(left)))) {
      return [(0, left), (words[i].start, right)];
    }
  }
  return [(0, cell)];
}

/// Two balance headings printed one space apart ("PLEDGE BAL LOCK IN BAL")
/// are two columns, not one (#696): split after each "Bal".
List<String> _splitBalanceHeads(String cell) {
  final bals = RegExp(
    r'\bbal(ance)?\b\.?',
    caseSensitive: false,
  ).allMatches(cell).toList();
  if (bals.length < 2) return [cell];
  final out = <String>[];
  var from = 0;
  for (final m in bals) {
    out.add(cell.substring(from, m.end).trim());
    from = m.end;
  }
  out.add(cell.substring(from).trim());
  return [
    for (final c in out)
      if (c.isNotEmpty) c,
  ];
}

/// The columns of a heading row printed with single spaces, read phrase by
/// phrase; null when any word is not a known heading.
List<_Col>? _phraseCols(String line) {
  const unit = r'(?:\s*\((?:₹|rs\.?|inr|%|`|grams)\))?';
  final phrases = <(RegExp, _Col)>[
    (RegExp(r'^isin\b'), _Col.isin),
    (RegExp('^coupon(?: rate)?$unit'), _Col.coupon),
    (RegExp(r'^maturity(?: date)?\b'), _Col.maturity),
    (RegExp('^(?:market price|price|nav|rate)$unit(?! ?/)'), _Col.price),
    (RegExp('^(?:market |current )?value(?: in ₹)?$unit'), _Col.value),
    (RegExp('^(?:face value|face val\\.?|fv)$unit'), _Col.face),
    (
      RegExp(
        '^(?:no\\.? of (?:bonds|units|shares|securities)|units|quantity|qty|'
        'curr(?:ent|\\.)? ?bal(?:ance)?)$unit',
      ),
      _Col.units,
    ),
    (
      RegExp(
        r'^(?:(?:isin |security |bond |scheme |company |issuer )?'
        r'(?:description|name)|security|company|issuer)\b',
      ),
      _Col.name,
    ),
  ];
  var rest = line.trim().toLowerCase();
  final cols = <_Col>[];
  while (rest.isNotEmpty) {
    final hit = phrases
        .where((p) => cols.isEmpty || p.$2 != _Col.isin)
        .map((p) => (p.$1.firstMatch(rest), p.$2))
        .firstWhere((p) => p.$1 != null, orElse: () => (null, _Col.other));
    if (hit.$1 == null) return null;
    cols.add(hit.$2);
    rest = rest.substring(hit.$1!.end).trim();
  }
  if (cols.isEmpty ||
      cols.first != _Col.isin ||
      !cols.contains(_Col.units) ||
      !cols.contains(_Col.value) ||
      cols.where((c) => c == _Col.name).length != 1) {
    return null;
  }
  return cols;
}

/// A heading repeated after a page break says it goes on: "(contd.)",
/// "(continued)", "contd", "cont'd" (#715). The mark is no column.
final _contdRe = RegExp(
  r"[(\[]?\s*\b(?:contd|cont'd|continued)\b\.*\s*[)\]]?",
  caseSensitive: false,
);

_Header? _layoutOf(String line, [String? raw]) {
  if (_contdRe.hasMatch(line) && RegExp(r'\bISIN\b').hasMatch(line)) {
    // Blanked out in place, so a fixed-width heading keeps its columns.
    String blank(String t) =>
        t.replaceAllMapped(_contdRe, (m) => ' ' * m[0]!.length).trimRight();
    line = blank(line).trim();
    raw = raw == null ? null : blank(raw);
  }
  if (!line.startsWith('ISIN') && !line.contains(' ISIN ')) return null;
  if (!line.contains('|')) {
    // A fixed-width table split on wide gaps is read by its column names.
    // So is a single-spaced heading with no price column (the layouts
    // below take the figure before the value as the price).
    final gap = raw == null ? null : _gapCols(raw);
    if (gap != null) {
      return _Header(_Layout.cols, cols: gap, spans: _headSpans(raw!, gap));
    }
    final phrase = _phraseCols(line);
    if (phrase != null && !phrase.contains(_Col.price)) {
      return _Header(_Layout.cols, cols: phrase);
    }
  }
  if (line.contains('|')) {
    final cols = [
      for (final c in line.split('|'))
        if (c.trim().isNotEmpty) _colOf(c.trim()),
    ];
    if (cols.contains(_Col.units) && cols.contains(_Col.value)) {
      return _Header(_Layout.pipe, cols: cols);
    }
  }
  if (RegExp(r'Curr(ent|\.) ?Bal', caseSensitive: false).hasMatch(line)) {
    return const _Header(_Layout.cdsl);
  }
  // Headings may be printed in capitals ("FACE VALUE", "COUPON RATE").
  final coupon = RegExp('coupon', caseSensitive: false).hasMatch(line);
  final maturity = RegExp('maturity', caseSensitive: false).hasMatch(line);
  // "Market Price/ Face Value" is the price column, not a face value one.
  final face = RegExp(
    r'(?<!Price/ )(?<!Price / )(?<!Price/)Face Val(?:ue)?\b',
    caseSensitive: false,
  ).hasMatch(line);
  if (coupon || maturity) {
    return _Header(
      _Layout.nsdlDebt,
      hasCoupon: coupon,
      hasMaturity: maturity,
      hasFace: face,
    );
  }
  return _Header(_Layout.nsdlOther, hasFace: face);
}

List<String> _pipeCells(String line) => [
  for (final c in line.split('|'))
    if (c.trim().isNotEmpty) c.trim(),
];

/// A pipe row's cells for a heading of [n] columns. An export that leaves a
/// cell empty ("GSEC||2031-03-09|100.00", #741) keeps its place: the cells
/// are read by position when the row has exactly [n] of them, else with
/// the empty ones left out.
List<String> _pipeRowCells(String line, int n) {
  final raw = [for (final c in line.split('|')) c.trim()];
  // A row with no pipe at its ends whose last cells are empty
  // ("INE...;NAME;Bond;4;96519.89;386079.56;7.25;", #745): read by
  // position.
  if (raw.length == n && raw.first.isNotEmpty) return raw;
  while (raw.isNotEmpty && raw.first.isEmpty) {
    raw.removeAt(0);
  }
  while (raw.isNotEmpty && raw.last.isEmpty) {
    raw.removeLast();
  }
  return raw.length == n ? raw : _pipeCells(line);
}

final _pageNoiseRe = RegExp(
  r'^(page \d+ of \d+|sub ?total\b|total\b|portfolio value\b|grand total\b)',
  caseSensitive: false,
);

class _Row {
  _Row(this.isin, this.rest, [this.raw]);
  final String isin;
  String rest;

  /// The row's line as printed, spacing kept (a fixed-width table's row,
  /// read by the heading's column positions, #752).
  final String? raw;

  /// The end of a security name that wrapped onto the line after the row's
  /// numbers ("2026 TAX FREE" under "... CORPORATION LIMITED SERIES").
  String tail = '';
  int tails = 0;

  /// Lines joined onto the row while its figures were still missing.
  int joined = 0;

  /// Labelled detail lines printed under the row ("Coupon 7.72% | Face
  /// value Rs. 1,00,00,000.00 | No fixed maturity").
  _Details? details;
}

/// A row's details read from labelled lines under it.
class _Details {
  int? coupon, face;
  CalDate? maturity;
  bool perpetual = false;
}

final _detailKeyRe = RegExp(
  r'^(coupon(?: rate)?|interest rate|face value|fv|maturity(?: date)?|'
  r'matures on|redemption(?: date)?|call(?: date)?|'
  r'no fixed maturity|perpetual)\b\s*:?\s*(.*)$',
  caseSensitive: false,
);

/// A line of labelled cells under a holding's row, every cell a coupon,
/// face value, maturity or call ("Coupon 8.85% | Face value Rs. 1,000.00",
/// "Coupon: 7.10%   Maturity: 15-03-2029"); null for any other line.
_Details? _detailLine(String line) {
  final cells = [
    // Cells part at a pipe or semicolon, or before the next "Key:" (the
    // line's spacing is gone by now: "Coupon: 9.00% Face Value: Rs.
    // 1,000.00 Maturity: 31/12/2030").
    for (final c in line.trim().split(
      RegExp(
        r'\s*[|;]\s*|\s{3,}|\s+(?=(?:coupon(?: rate)?|interest rate|'
        r'face value|fv|maturity(?: date)?|matures on|redemption(?: date)?|'
        r'call(?: date)?)\s*:)',
        caseSensitive: false,
      ),
    ))
      if (c.trim().isNotEmpty) c.trim(),
  ];
  if (cells.isEmpty) return null;
  final d = _Details();
  for (final c in cells) {
    final m = _detailKeyRe.firstMatch(c);
    if (m == null) return null;
    final key = m[1]!.toLowerCase();
    final v = m[2]!;
    if (key.startsWith('coupon') || key == 'interest rate') {
      final p = RegExp(r'^(\d{1,2}(?:\.\d{1,4})?)\s*%').firstMatch(v);
      if (p == null) return null;
      d.coupon = (double.parse(p[1]!) * 100).round();
    } else if (key == 'face value' || key == 'fv') {
      final f = RegExp(
        r'^(?:rs\.?|inr|₹)?\s*([\d,]+(?:\.\d+)?)$',
        caseSensitive: false,
      ).firstMatch(v);
      final n = f == null ? null : _num(f[1]!);
      if (n == null || n <= 0) return null;
      d.face = _paise(n);
    } else if (key == 'no fixed maturity' || key == 'perpetual') {
      // Alone in its cell: "PERPETUAL BONDS" is the end of a name.
      if (v.trim().isNotEmpty) return null;
      d.perpetual = true;
    } else if (key.startsWith('call')) {
      // A perpetual bond's call date is no maturity: known, not kept.
      continue;
    } else {
      if (RegExp(r'^perp', caseSensitive: false).hasMatch(v)) {
        d.perpetual = true;
        continue;
      }
      final md = _dateIn(v);
      if (md == null) return null;
      d.maturity = md;
    }
  }
  return d;
}

/// A line that can only be the wrapped end of the row above's security
/// name: short, upper case like the names, no cells and no figures, and not
/// a page or account header.
/// The one cell with text in a pipe row whose other cells are all empty
/// ("|              | NCD 22MAY29   |    |   |", #760); null otherwise.
String? _soleCell(String line) {
  if (!line.contains('|')) return null;
  final cells = [
    for (final c in line.split('|'))
      if (c.trim().isNotEmpty) c.trim(),
  ];
  return cells.length == 1 ? cells.single : null;
}

bool _isNameTail(String line, [String? raw]) {
  // A pipe table's name cell wrapped onto a row of its own, every other
  // cell empty ("             | 2.50%", #760).
  final sole = _soleCell(line);
  if (sole != null) {
    line = sole;
    raw = null;
  }
  if (line.contains('|') || line.length > 60) return false;
  // A coupon wrapped alone onto the next line ("SOVEREIGN GOLD BOND 2021
  // SERIES I" over "2.50%", #760).
  if (RegExp(r'^\d{1,2}(?:\.\d{1,3})?\s*%$').hasMatch(line)) return true;
  // A fixed-width table's name column wrapped in mixed case ("Muthoot
  // Finance Ltd 10.25% Sec" over "ured NCD 16-Apr-2029", #752): the tail
  // sits indented under the name.
  final indented = raw != null && RegExp(r'^\s{4,}\S').hasMatch(raw);
  final caps = RegExp(r"^[A-Z0-9][A-Z0-9 &%.,()/'\-]*$").hasMatch(line);
  if (!caps &&
      !(indented &&
          RegExp(r"^[A-Za-z0-9][A-Za-z0-9 &%.,()/'\-]*$").hasMatch(line))) {
    return false;
  }
  if (!RegExp(caps ? r'[A-Z]{2,}' : r'[A-Za-z]{2,}').hasMatch(line)) {
    return false;
  }
  if (_numericTail(line.split(' ')) >= 2) return false;
  return !RegExp(
    r'DEPOSITORY|STATEMENT|ACCOUNT|\bPAN\b|PAGE|SUMMARY|HOLDINGS?\b|'
    r'\bISIN\b|CONSOLIDATED|TOTAL|\bDP\b|CLIENT|'
    // A section heading after the holdings ("TRANSACTIONS DURING THE
    // PERIOD", "NOTES").
    r'TRANSACTIONS?\b|\bDURING\b|\bPERIOD\b|\bNOTES?\b|DISCLAIMER|LEGEND',
    caseSensitive: caps,
  ).hasMatch(line);
}

/// A mutual fund holding printed by its folio, with no ISIN: "91765840/96
/// ICICI Prudential Gilt Fund - Direct Plan - Growth 503.907 64.69
/// 32,597.74", "HDFC Corporate Bond Fund - Direct Growth | Folio 580670054
/// | Units 1204.882 | NAV 68.51 | Value 82,546.47". Never the table's
/// heading ("Folio No. Scheme Name Units NAV Value"), a total or a note.
bool _isFolioRow(String line) {
  final t = line.replaceAll('|', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (RegExp(
    r'^(total|grand total|sub ?total|note|notes|disclaimer|nav as on)\b',
    caseSensitive: false,
  ).hasMatch(t)) {
    return false;
  }
  // A transaction under the funds ("12-01-2027 Sample Liquid Fund
  // Purchase 10.000 ..."): dated, or a purchase, redemption or switch.
  if (RegExp(r'^\d{1,2}[\-/ .](\d{1,2}|[A-Za-z]{3,9})[\-/ .]\d{2,4}\b')
          .hasMatch(t) ||
      RegExp(
        r'\b(purchase|redemption|redeemed|switch(ed)?[ \-](in|out)|'
        r'systematic|sip|stp|swp|opening (balance|units)|'
        r'closing (balance|units)|transactions?)\b',
        caseSensitive: false,
      ).hasMatch(t)) {
    return false;
  }
  final fundName = RegExp(
    r'\b(fund|scheme|plan|growth|idcw|dividend|direct|regular|etf|fof)\b',
    caseSensitive: false,
  ).hasMatch(t);
  if (!fundName) return false;
  final toks = t.split(' ');
  final figures = _numericTail(toks) >= 2;
  final labelled =
      RegExp(
        r'\bunits?\s*:?\s*[\d,]+(?:\.\d+)?\b',
        caseSensitive: false,
      ).hasMatch(t) &&
      RegExp(
        r'\b(value|nav|amount)\b\s*(?:\((?:rs\.?|inr|₹|`)\))?\s*:?\s*'
        r'(?:rs\.?|inr|₹|`)?\s*[\d,]+',
        caseSensitive: false,
      ).hasMatch(t);
  return figures || labelled;
}

/// Trailing numbers of [toks] (numeric tokens from the end).
int _numericTail(List<String> toks) {
  var i = toks.length;
  while (i > 0 && _num(toks[i - 1]) != null) {
    i--;
  }
  return toks.length - i;
}

int? _couponFromName(String name) {
  // "10.50%", or NSDL's "SR III 10.75 NCD" with no percent sign.
  final m =
      RegExp(r'(\d{1,2}(?:\.\d{1,3})?)\s*%').firstMatch(name) ??
      RegExp(
        r'\b(\d{1,2}\.\d{1,3})\s+(?:NCD|BONDS?|DEB|DEBENTURES?|BD|BASEL|'
        r'SEC|SECURED|UNSECURED|TAX FREE|PERPETUAL|TIER)\b',
        caseSensitive: false,
      ).firstMatch(name) ??
      // A figure, then a short code word, then the bond word (#749): "IRFC
      // 8.30 TF BOND" (tax free), "SR X 8.50 PERP BD", "9.10 AT1 BD".
      RegExp(
        r'\b(\d{1,2}\.\d{1,3})\s+(?:TF|TAXFREE|PERP|AT-?1|T2|TIER-?I{1,2}|'
        r'SUB|SR|SEC|UNSEC|SECD|RED|NC|CUM|STRPP)\s+(?:[A-Z0-9\-]{1,6}\s+)?'
        r'(?:NCDS?|BONDS?|BD|DEB\w*)\b',
        caseSensitive: false,
      ).firstMatch(name) ??
      // A government security named by its coupon next to its kind and a
      // date or year (#752): "GOVT OF INDIA 7.25 GS 14 FEB 2052", "SDL
      // Gujarat 7.62 30SP35", "GS 7.18 15AP33", "7.32 GS 17NOV61".
      RegExp(
        r'\b(\d{1,2}\.\d{2,3})\s+(?:GOI|GS|G-?SEC|SDL)\s+'
        '$_nameDate|'
        r'\b(?:GOI|GS|G-?SEC|GOVT|SDL)(?:\s+[A-Za-z][A-Za-z&\-]+){0,3}\s+'
        r'(\d{1,2}\.\d{2,3})\s+'
        '$_nameDate',
        caseSensitive: false,
      ).firstMatch(name) ??
      RegExp(
        r'\b(\d{1,2}\.\d{1,3})\s+(?:GOI|GS|G-?SEC|GOVT|SDL)\s+\d{1,2}[A-Z]{2,3}'
        r'\d{2,4}\b|'
        r'\b(?:GOI|GS|G-?SEC|GOVT|SDL)\s+(\d{1,2}\.\d{1,3})\s+\d{1,2}[A-Z]{2,3}'
        r'\d{2,4}\b',
        caseSensitive: false,
      ).firstMatch(name) ??
      // CDSL encodes the coupon before the maturity code: "SR B 9.25 LOA
      // 30SP30", "10.15 TIER II 14FB33" (a figure, up to three words, then
      // the code).
      RegExp(
        r'\b(\d{1,2}\.\d{1,3})(?:\s+[A-Z]{1,6}){1,3}\s+\d{2}(?:'
        '${_shortMonths.keys.join('|')}'
        r')\d{2}\b',
      ).firstMatch(name) ??
      // CDSL's government names: "GOI 7.10 2034", "GS 7.18 2033", "7.26 GS
      // 2033", "TN SDL 7.45 2035" (a figure next to the maturity year).
      RegExp(
        r'\b(?:GOI|GS|G-?SEC|GOVT|SDL)\s+(\d{1,2}\.\d{1,3})\s+(?:19|20)\d\d\b|'
        r'\b(\d{1,2}\.\d{1,3})\s+(?:GOI|GS|G-?SEC|GOVT|SDL)\s+(?:19|20)\d\d\b|'
        // "SDL KARNATAKA 7.42 2034", "GOI LOAN 7.18 2033": a state or word
        // between the kind and the figure next to the year.
        r'\b(?:GOI|GS|G-?SEC|GOVT|SDL)(?:\s+[A-Z][A-Z&\-]+){1,3}\s+'
        r'(\d{1,2}\.\d{1,3})\s+(?:19|20)\d\d\b',
        caseSensitive: false,
      ).firstMatch(name) ??
      // A compact government name (#760): "7.54GS2063", "6.18GS2028", the
      // coupon run into the kind and its maturity year.
      RegExp(
        r'(?<![\d.])(\d{1,2}\.\d{2})\s?(?:GS|GOI|SDL)\s?(?:19|20)\d\d\b',
        caseSensitive: false,
      ).firstMatch(name) ??
      // A perpetual bond's coupon right before its kind (#760): "STATE BANK
      // OF INDIA 8.00 PERP AT1 SR P", "8.99 AT1 PERP".
      RegExp(
        r'\b(\d{1,2}\.\d{1,3})\s+(?:PERP(?:ETUAL)?|AT-?1)\b',
        caseSensitive: false,
      ).firstMatch(name) ??
      // CDSL puts the coupon first, with no percent sign: "9.50 IIFL
      // FINANCE NCD 21NV28 FVRS1000", "9.75 INDIABULLS HOUSING NCD 30SP29".
      // Only a figure that opens the name, before a debt word.
      // "8.55 MALWA BANK PERP AT1 BD CALL 2029 FVRS1CR" (#696): a word may
      // carry a digit (AT1), and PERP or AT1 is a debt word too.
      RegExp(
        r'^\s*(\d{1,2}\.\d{1,3})\s+(?:[A-Z][A-Z0-9&.\-]*\s+){1,6}'
        r'(?:NCDS?|BONDS?|BD|DEB\w*|SEC(?:URED)?|UNSECURED|TIER|PERP(?:ETUAL)?|'
        r'AT-?1)\b',
      ).firstMatch(name);
  if (m == null) return null;
  final g = m[1] ?? m[2] ?? m[3]!;
  final v = (double.parse(g) * 100).round();
  // A coupon is below 30%.
  return v < 3000 ? v : null;
}

/// A date or year as a security name prints it after the coupon: "2034",
/// "30SP35", "17NOV61", "14 FEB 2052", "16-Mar-2042".
const _nameDate =
    r'(?:(?:19|20)\d\d\b|\d{1,2}[A-Z]{2,3}\d{2,4}\b|'
    r'\d{1,2}[ \-][A-Za-z]{3}[ \-](?:19|20)?\d\d\b)';

/// NSDL short month codes in security names ("NCD 27JL27").
const _shortMonths = {
  'JA': 1,
  'FB': 2,
  'MR': 3,
  'AP': 4,
  'MY': 5,
  'JN': 6,
  'JL': 7,
  'AG': 8,
  'SP': 9,
  'OT': 10,
  'OC': 10,
  'NV': 11,
  'DC': 12,
};

/// A maturity date written in a security name: "30JUN2028", "16DEC26",
/// "15-03-2027" or NSDL's "27JL27".
CalDate? _maturityFromName(String s) {
  final d = _dateIn(s);
  if (d != null) return d;
  final m = RegExp(r'\b(\d{2})([A-Z]{2})(\d{2})\b').firstMatch(s);
  if (m == null) return null;
  final mo = _shortMonths[m[2]!];
  return mo == null ? null : _mk(int.parse(m[3]!), mo, int.parse(m[1]!));
}

/// The year a government security or gold bond names as its maturity
/// ("GOI 7.26% 2040", "7.34% GS 2045", "7.62% GUJARAT SDL 2031",
/// "SGB 2.50% 2028 SR-VIII"); never an issue year written as a financial
/// year ("2023-24").
int? _yearFromName(String name) {
  for (final m in RegExp(
    r'(?<![\d\-/.])(19|20)(\d\d)(?![\d\-/])',
  ).allMatches(name)) {
    return int.parse('${m[1]}${m[2]}');
  }
  return null;
}

/// The maturity year a corporate bond's name ends on ("7.70% ARAVALLI POWER
/// CORPORATION LTD 2033 BONDS", "... NCD 2031"): a year right before the
/// bond word or at the very end, never an issue year ("2023-24") or a
/// series ("2023 SR-IV").
int? _bondYearFromName(String name, [CalDate? asOf]) {
  // "... SEC NCD 2027 FV 1 LAKH": a face value after the year is no part
  // of the name's end.
  final core = name.trim().replaceFirst(
    RegExp(r'\s+FV\b.*$', caseSensitive: false),
    '',
  );
  final m = RegExp(
    r'(?<![\d\-/.])(20\d\d)(?![\d\-/])'
    r'(?=\s+(?:BONDS?|NCDS?|BD|DEB\w*|TAX FREE)\b|\s*$)',
    caseSensitive: false,
  ).firstMatch(core);
  if (m != null) return int.parse(m[1]!);
  // A month and a two-digit year at the name's end or before its bond
  // word (#760): "NHAI 7.39 TF BOND OCT30", "PFC 7.00 TF BOND JAN36".
  final my = RegExp(
    r'\b(JAN|FEB|MAR|APR|MAY|JUNE?|JULY?|AUG|SEPT?|OCT|NOV|DEC)(\d{2})\b'
    r'(?=\s+(?:BONDS?|NCDS?|BD|DEB\w*)\b|\s*$)',
    caseSensitive: false,
  ).firstMatch(core);
  if (my != null) {
    final y = 2000 + int.parse(my[2]!);
    if (asOf == null || y >= asOf.year) return y;
  }
  // The year right after the bond word, then only its series (#760):
  // "LEASING & FINANCE LTD 8.25 NCD 2030 SERIES VR". Only a year after
  // the statement's: "9.75% NCD 2023 SR-IV" on a later statement is an
  // issue year.
  final ser = RegExp(
    r'\b(?:NCDS?|BONDS?|BD|DEB\w*)\s+(20\d\d)\s+(?:SERIES|SER|SR)\b'
    r'[\s\-.]*[A-Z0-9]{1,5}\s*$',
    caseSensitive: false,
  ).firstMatch(core);
  if (ser != null && asOf != null) {
    final y = int.parse(ser[1]!);
    if (y > asOf.year) return y;
  }
  return null;
}

/// The maturity year printed right after a corporate bond's coupon, the
/// way a government security names it (#741): "L&T FINANCE LIMITED 10.20%
/// 2030 SR-6", "ISSUER 8.95% 2030 SR-3", with only a series after it.
/// Never a year with a bond word between it and the coupon ("9.75% NCD
/// 2023 SR-IV"), an issue year ("2024-25"), or a year before the
/// statement's ([asOf]): a bond still held has not matured.
int? _couponYearFromName(String name, CalDate? asOf) {
  final m = RegExp(
    r'\d\s*%\s+(20\d\d)(?![\d\-/])'
    r'(?:\s+(?:SR|SER|SERIES|TR|TRANCHE)\b[\s\-.]*[A-Z0-9]{1,5})?\s*$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!);
  if (asOf != null && y < asOf.year) return null;
  return y;
}

/// "FV 1000", "FV RS 1000", "FV 1 CR" (one crore), "FV 10 L" (ten lakh).
int? _faceFromName(String name) {
  final m = RegExp(
    r'\bFV\s*(?:RS\.?|INR|₹|`)?\s*([\d,]+(?:\.\d+)?)'
    r'(?:\s*(CR(?:ORES?)?|L(?:AKHS?|ACS?|AC)?)\b)?',
    caseSensitive: false,
  ).firstMatch(name);
  final v = m == null ? null : _num(m[1]!);
  if (v == null || v <= 0) return null;
  final scale = switch (m![2]?.toUpperCase().substring(0, 1)) {
    'C' => 10000000,
    'L' => 100000,
    _ => 1,
  };
  return _paise(v * scale);
}

String _cleanName(String name) => name
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'\s*-\s*$'), '')
    .trim();

/// Parses [text], the extracted text of an NSDL or CDSL CAS.
/// A heading row printed value first, its figures' columns before the
/// ISIN ("Value (Rs)   Qty   Rate   ISIN   Description", #745): the number
/// of columns before the ISIN and the heading rewritten ISIN first
/// ("ISIN  Description  Value (Rs)  Qty  Rate"). Null for any other line.
(int, String)? _valueFirstHead(String raw) {
  final cells = [
    for (final c in raw.trim().split(RegExp(r'\t+| {2,}')))
      if (c.trim().isNotEmpty) c.trim(),
  ];
  final at = cells.indexWhere((c) => c.toUpperCase() == 'ISIN');
  if (at < 1 || at + 1 >= cells.length) return null;
  const figures = {_Col.value, _Col.units, _Col.price, _Col.face};
  final before = [for (final c in cells.take(at)) _colOf(c)];
  if (!before.every(figures.contains)) return null;
  final after = [for (final c in cells.skip(at + 1)) _colOf(c)];
  if (after.where((c) => c == _Col.name).length != 1) return null;
  final all = [...before, ...after];
  if (!all.contains(_Col.units) || !all.contains(_Col.value)) return null;
  return (at, ['ISIN', ...cells.skip(at + 1), ...cells.take(at)].join('   '));
}

/// A fixed-width heading row that prints the security's name before its
/// ISIN ("Security Description   ISIN   Face Val   Qty   Closing Price
/// Amount (INR)", #760): where the ISIN heading starts. The columns are
/// read from the heading's own character positions: one name heading
/// before the ISIN, then figure columns with the units and the value.
/// Null for any other line.
int? _nameFirstHead(String raw) {
  if (raw.contains('\t') || raw.contains('|')) return null;
  final cells = [
    for (final m in RegExp(r'\S+(?: \S+)*').allMatches(raw))
      for (final (off, part) in _splitPackedHead(m[0]!)) (m.start + off, part),
  ];
  final at = cells.indexWhere((c) => c.$2.toUpperCase() == 'ISIN');
  if (at < 1 || at + 2 >= cells.length) return null;
  final before = [for (final c in cells.take(at)) _colOf(c.$2)];
  if (before.length != 1 || before.first != _Col.name) return null;
  final after = [for (final c in cells.skip(at + 1)) _colOf(c.$2)];
  if (!after.contains(_Col.units) ||
      !after.contains(_Col.value) ||
      after.contains(_Col.name) ||
      after.contains(_Col.isin)) {
    return null;
  }
  return cells[at].$1;
}

/// A line of a name-first fixed-width table ([_nameFirstHead]) whose ISIN
/// heading starts at [isinAt], rewritten ISIN first: the twelve characters
/// of the ISIN column move to the front with a gap after them, then the
/// name column, then the figures in their own places (each shifted by the
/// same two characters as the heading, so they stay under their headings).
/// A name wrapped onto a line of its own moves with the name column. Null
/// for a line that is no part of the table (it ends there).
String? _nameFirstRow(String raw, int isinAt) {
  if (raw.trim().isEmpty) return null;
  if (RegExp(r'^[\s\-=_~.]+$').hasMatch(raw)) return raw;
  final padded = raw.length < isinAt + 12 ? raw.padRight(isinAt + 12) : raw;
  final isinCell = padded.substring(isinAt, isinAt + 12);
  final hasIsin = RegExp(r'^IN[A-Z0-9]{10}$').hasMatch(isinCell);
  final namePart = padded.substring(0, isinAt);
  final rest = padded.substring(isinAt + 12);
  if (!hasIsin) {
    // A wrapped name: text in the name column only.
    if (isinCell.trim().isNotEmpty || rest.trim().isNotEmpty) return null;
    if (!RegExp(r'^\s+\S').hasMatch(namePart)) return null;
  }
  return '${isinCell.padRight(14)}$namePart$rest'.trimRight();
}

/// A row of a value-first table ([_valueFirstHead]) with its [n] leading
/// figures moved after the name: "545,000.00  5000  109.00  IN0020229954
/// 6.97% GS 2063" becomes "IN0020229954  6.97% GS 2063   545,000.00  5000
/// 109.00". Null for a line that is no such row (a wrapped name, a note).
String? _valueFirstRow(String raw, int n) {
  final toks = raw.trim().split(RegExp(r'\s+'));
  if (toks.length < n + 2) return null;
  for (var k = 0; k < n; k++) {
    if (_num(toks[k]) == null) return null;
  }
  if (!RegExp(r'^IN[A-Z0-9]{10}$').hasMatch(toks[n])) return null;
  return [
    toks[n],
    toks.skip(n + 1).join(' '),
    toks.take(n).join('   '),
  ].join('   ');
}

// ---- layouts rebuilt before reading (#761) ----------------------------------

final _isinAloneRe = RegExp(
  r'^\s*(?:ISIN(?:\s*(?:code|no\.?))?\s*[:\-]?\s*)?(IN[A-Z0-9]{10})\s*$',
  caseSensitive: false,
);
final _isinTokRe = RegExp(r'\bIN[A-Z0-9]{10}\b');

/// A table printed one cell per line (#761): "ISIN", "Security
/// Description", "Current Bal", ..., "Value" on lines of their own, then
/// each holding's cells in the same order. Each holding becomes one pipe
/// row under a pipe heading, its cells counted from the heading, so a
/// year inside the name ("7.90% SIDBI BONDS 2029") is never its units. A
/// holding whose cells don't fill the heading's count (one is missing, as
/// another ISIN comes too soon) is left as printed.
List<String> _oneCellRows(List<String> ls) {
  final out = <String>[];
  var i = 0;
  while (i < ls.length) {
    if (!RegExp(
      r'^isin(\s*(code|no\.?))?$',
      caseSensitive: false,
    ).hasMatch(ls[i].trim())) {
      out.add(ls[i]);
      i++;
      continue;
    }
    final heads = <String>['ISIN'];
    var j = i + 1;
    var ok = true;
    while (j < ls.length && heads.length <= 15) {
      final t = ls[j].trim();
      if (t.isEmpty) {
        j++;
        continue;
      }
      if (_isinAloneRe.hasMatch(t)) break;
      // A heading cell: short, no figures but in brackets ("Value (Rs)").
      if (t.length > 40 ||
          t.contains('|') ||
          RegExp(r'\d').hasMatch(t.replaceAll(RegExp(r'\([^)]*\)'), ''))) {
        ok = false;
        break;
      }
      heads.add(t);
      j++;
    }
    final cols = [for (final h in heads) _colOf(h)];
    if (!ok ||
        heads.length < 4 ||
        j >= ls.length ||
        !_isinAloneRe.hasMatch(ls[j]) ||
        !cols.contains(_Col.units) ||
        !cols.contains(_Col.value) ||
        cols.where((c) => c == _Col.name).length != 1) {
      out.add(ls[i]);
      i++;
      continue;
    }
    final rows = <String>[];
    var k = j;
    while (k < ls.length) {
      final cells = <String>[];
      var m = k;
      while (m < ls.length && cells.length < heads.length) {
        final t = ls[m].trim();
        if (t.isEmpty) {
          m++;
          continue;
        }
        if (cells.isNotEmpty && _isinAloneRe.hasMatch(t)) break;
        cells.add(t);
        m++;
      }
      final isin = cells.isEmpty
          ? null
          : _isinAloneRe.firstMatch(cells.first)?[1];
      // A figure cell is short: a sentence after the table is no cell.
      if (isin == null ||
          cells.skip(1).any((c) => c.contains('|')) ||
          cells.skip(2).any((c) => c.length > 30)) {
        break;
      }
      if (cells.length != heads.length) {
        // A cell is missing (the next ISIN came too soon): which one can't
        // be told, so only the ISIN and the name are kept, its figures
        // left empty (it gives a warning, never wrong units). The end of
        // the table (a short last record) ends the rebuild.
        if (m >= ls.length || cells.length < 2) break;
        final ni = cols.indexOf(_Col.name);
        rows.add(
          [
            isin.toUpperCase(),
            for (var c = 1; c < heads.length; c++)
              c == ni && cells.length > 1 ? cells[1] : '',
          ].join(' | '),
        );
        k = m;
        continue;
      }
      rows.add([isin.toUpperCase(), ...cells.skip(1)].join(' | '));
      k = m;
    }
    if (rows.isEmpty) {
      out.add(ls[i]);
      i++;
      continue;
    }
    out
      ..add(heads.join(' | '))
      ..addAll(rows);
    i = k;
  }
  return out;
}

/// A holdings table that prints each ISIN on a line of its own below its
/// row ("10.00% EDELWEISS ... NCD SR II   76   1013.47   77023.72" over
/// "  ISIN: INE702C08AB2", #761). Each ISIN goes to the nearest row above
/// it that has figures and no ISIN of its own (a wrapped name's tail line
/// in between stays where it is), so the row reads as one that starts
/// with its ISIN; the heading gets an ISIN column the same width, its
/// columns kept in place. An ISIN line with figures of its own under a
/// name alone ("NAME" over "ISIN: INE... 76 1013.47 77023.72") takes the
/// name. An ISIN with no such row above it is left as printed.
List<String> _isinBelowName(List<String> ls) {
  final out = [...ls];
  final drop = <int>{};
  final moved = <int>{};
  final figuresEnd = RegExp(r'(?:\d[\d,]*(?:\.\d+)?)\s*$');
  for (var i = 0; i < out.length; i++) {
    final m = RegExp(
      r'^\s*ISIN(?:\s*(?:code|no\.?))?\s*[:\-]?\s*(IN[A-Z0-9]{10})\b(.*)$',
      caseSensitive: false,
    ).firstMatch(out[i]);
    final bare = m == null ? _isinAloneRe.firstMatch(out[i]) : null;
    if (m == null && bare == null) continue;
    final isin = (m?[1] ?? bare![1]!).toUpperCase();
    final rest = m?[2]?.trim() ?? '';
    // A key / value card's first field ("ISIN : INE..." over "Security
    // Name : ..."): the card is read as it is.
    var nx = i + 1;
    while (nx < out.length && out[nx].trim().isEmpty) {
      nx++;
    }
    if (nx < out.length &&
        RegExp(r'^\s*[A-Za-z][A-Za-z .()/%`]{0,30}\s*[:=]\s*\S')
            .hasMatch(out[nx]) &&
        !RegExp(r'^\s*ISIN\b', caseSensitive: false).hasMatch(out[nx])) {
      continue;
    }
    // Never an ISIN printed beside a name in its own row, or inside a
    // table read by column ("ISIN" heading above).
    var j = i - 1;
    var tails = 0;
    while (j >= 0 && out[j].trim().isEmpty) {
      j--;
    }
    // A wrapped name's tail ("SR II") between the row and its ISIN.
    while (j >= 0 &&
        tails < 1 &&
        !figuresEnd.hasMatch(out[j]) &&
        !_isinTokRe.hasMatch(out[j]) &&
        out[j].trim().length <= 40 &&
        RegExp(r'[A-Za-z]').hasMatch(out[j]) &&
        !RegExp(r'^\s*[-=_]{5,}\s*$').hasMatch(out[j]) &&
        !RegExp(
          r'\b(isin|units?|qty|quantity|price|value|balance)\b|:',
          caseSensitive: false,
        ).hasMatch(out[j]) &&
        rest.isEmpty) {
      j--;
      tails++;
    }
    if (j < 0 || drop.contains(j) || moved.contains(j)) continue;
    final above = out[j];
    if (_isinTokRe.hasMatch(above) ||
        RegExp(r'^\s*[-=_]{5,}\s*$').hasMatch(above) ||
        // A key / value card's line ("Balance : 19"): its ISIN is a card
        // field of its own.
        RegExp(r'^\s*[A-Za-z][A-Za-z .()/%`]{0,30}\s*[:=]\s*\S')
            .hasMatch(above) ||
        RegExp(r'^\s*isin\b', caseSensitive: false).hasMatch(above)) {
      continue;
    }
    if (rest.isEmpty) {
      // The row above: a name and its figures.
      // At least two figures after the name (units and value).
      if (!RegExp(
        r'[A-Za-z]{3}.*\s(?:-?[\d,]+(?:\.\d+)?)\s+(?:-?[\d,]+(?:\.\d+)?)\s*$',
      ).hasMatch(above)) {
        continue;
      }
      out[j] = '${isin.padRight(14)}${above.trimLeft()}';
      moved.add(j);
      drop.add(i);
    } else {
      // The ISIN's own line carries the figures; the line above is the
      // name alone.
      if (figuresEnd.hasMatch(above) ||
          !RegExp(r'[A-Za-z]{3}').hasMatch(above) ||
          !figuresEnd.hasMatch(rest)) {
        continue;
      }
      out[j] = '$isin  ${above.trim()}  $rest';
      moved.add(j);
      drop.add(i);
    }
  }
  // One ISIN that happened to follow a row is no layout: the table pairs
  // its rows and ISINs throughout.
  if (moved.length < 2) return ls;
  // The heading: the nearest line above the first moved row that names a
  // units or value column, given an ISIN column as wide as the moved
  // rows' own.
  final first = moved.reduce((a, b) => a < b ? a : b);
  for (var h = first - 1; h >= 0 && h >= first - 6; h--) {
    final cells = out[h].trim().split(RegExp(r'\s{2,}'));
    final cols = [for (final c in cells) _colOf(c)];
    if (cells.length >= 3 &&
        (cols.contains(_Col.units) || cols.contains(_Col.value)) &&
        cols.contains(_Col.name) &&
        !cols.contains(_Col.isin)) {
      out[h] = '${'ISIN'.padRight(14)}${out[h].trimLeft()}';
      break;
    }
  }
  return [
    for (var i = 0; i < out.length; i++)
      if (!drop.contains(i)) out[i],
  ];
}

/// A transaction statement (#761): each security's block, "INE550M070F4 -
/// 9.50% SHRIRAM FINANCE ... NCD SR II" over its opening balance, the
/// period's credits and debits, and "Closing Balance  6  Value as on
/// 31-Jan-2027: Rs. 6,107.46". The holding is the closing balance (and its
/// value when printed), read as a key / value card; the opening balance
/// and the transactions are no holdings. A block with no closing balance
/// is left as printed.
List<String> _transactionCards(List<String> ls) {
  final headRe = RegExp(r'^\s*(IN[A-Z0-9]{10})\s*(?:[-–—:|]\s*)(\S.{2,})$');
  final openRe = RegExp(r'^\s*opening\s+bal(ance)?\b', caseSensitive: false);
  final closeRe = RegExp(
    r'^\s*closing\s+bal(?:ance)?\s*[:\-]?\s*(-?[\d,]+(?:\.\d+)?)\b(.*)$',
    caseSensitive: false,
  );
  if (!ls.any(openRe.hasMatch) || !ls.any(closeRe.hasMatch)) return ls;
  final out = <String>[];
  var i = 0;
  while (i < ls.length) {
    final h = headRe.firstMatch(ls[i]);
    if (h == null) {
      out.add(ls[i]);
      i++;
      continue;
    }
    // The block: up to the next head, a blank line after the closing
    // balance, or 40 lines.
    var j = i + 1;
    var sawOpen = false;
    RegExpMatch? close;
    String? valueLine;
    while (j < ls.length && j < i + 40 && headRe.firstMatch(ls[j]) == null) {
      final t = ls[j];
      if (openRe.hasMatch(t)) sawOpen = true;
      final c = closeRe.firstMatch(t);
      if (c != null) {
        close = c;
        j++;
        // "Value as on 31-Jan-2027: Rs. 6,107.46" on the closing line, or
        // on the line right after it.
        valueLine = c[2];
        if ((valueLine == null || !_valueAsOnRe.hasMatch(valueLine)) &&
            j < ls.length &&
            _valueAsOnRe.hasMatch(ls[j]) &&
            !_isinTokRe.hasMatch(ls[j])) {
          valueLine = ls[j];
          j++;
        }
        break;
      }
      j++;
    }
    if (!sawOpen || close == null) {
      out.add(ls[i]);
      i++;
      continue;
    }
    final v = valueLine == null ? null : _valueAsOnRe.firstMatch(valueLine);
    out
      ..add('ISIN : ${h[1]}')
      ..add('Security : ${h[2]!.trim()}')
      ..add('Balance : ${close[1]}');
    if (v != null) out.add('Valuation (Rs.) : ${v[1]}');
    out.add('-' * 40);
    i = j;
  }
  return out;
}

final _valueAsOnRe = RegExp(
  r'\b(?:market\s+)?value(?:\s+as\s+on\s+[^:]{4,20})?\s*[:\-]?\s*'
  r'(?:rs\.?|inr|₹)\s*([\d,]+(?:\.\d+)?)',
  caseSensitive: false,
);

DepositoryCas parseDepositoryCas(String text) {
  text = _transactionCards(
    _isinBelowName(
      _oneCellRows(text.replaceAll('\u00a0', ' ').split(RegExp(r'\r?\n'))),
    ),
  ).join('\n');
  final lines = <String>[];
  final rawLines = <String>[];
  // A serial number column ("Sr", "S.No.", "Sl No", "#") before the ISIN:
  // the heading's and each row's first cell go, so the table reads like
  // one that starts with its ISIN.
  final serialHead = RegExp(
    r'^(\s*)(?:sr\.?|s\.?\s?no\.?|sl\.?(?:\s?no\.?)?|no\.|#)(\s+)(?=isin\b)',
    caseSensitive: false,
  );
  final serialRow = RegExp(r'^(\s*)\d{1,3}[.)]?(\s+)(?=IN[A-Z0-9]{10}\b)');
  // A table printed with a pipe at each end of a row ("| INE633Y01317 |
  // MARUTI | ..."): the first pipe goes, so the row starts with its ISIN
  // like any other pipe table.
  // A serial number cell before the ISIN ("| 1 | INE... |", "| Sr | ISIN
  // |") goes with it.
  final leadPipe = RegExp(
    r'^(\s*)\|\s*(?:(?:sr\.?|s\.?\s?no\.?|sl\.?(?:\s?no\.?)?|no\.|#|'
    r'\d{1,3}[.)]?)\s*\|\s*)?(?=(?:IN[A-Z0-9]{10}|ISIN)\b)',
    caseSensitive: false,
  );
  // A semicolon separated export ("ISIN;Security Description;Asset Type;
  // Quantity;Rate;Market Value;Coupon (%);Maturity", #745): read like a
  // pipe table, its empty cells kept in place.
  var semicolons = false;
  // A comma separated export with RFC 4180 quoting ("ISIN","Security",
  // "Quantity","Market Value (INR)" over "INE0A5608795","IRFC TAX FREE
  // BOND SR 1","564","592171.80", #758): its cells read like a pipe
  // table's, any column order, empty cells kept in place, a comma or a
  // doubled quote inside quotes part of the cell.
  var csv = false;
  String? csvCarry;
  // A table printed value first ("Value (Rs)  Qty  Rate  ISIN
  // Description", #745): each row's figures move after its name, so the
  // row starts with its ISIN like any other table.
  var valueFirst = 0;
  // A name-first fixed-width table's ISIN column start, or -1 (#760).
  var nameFirst = -1;
  // A no-break space from the PDF's text is a space: column gaps are read
  // from runs of spaces.
  for (var l in text.replaceAll('\u00a0', ' ').split(RegExp(r'\r?\n'))) {
    // A quoted cell that runs over a line break goes on to the next line.
    if (csvCarry != null) {
      l = '$csvCarry\n$l';
      csvCarry = null;
    }
    final cells = _csvCells(l);
    if (cells == null && csv && '"'.allMatches(l).length.isOdd) {
      csvCarry = l;
      continue;
    }
    if (cells != null &&
        cells.any(
          (c) => RegExp(r'^isin$', caseSensitive: false).hasMatch(c.trim()),
        )) {
      csv = true;
    } else if (cells == null && l.trim().isNotEmpty) {
      csv = false;
    }
    if (csv && cells != null) {
      l = [for (final c in cells) c.replaceAll('\n', ' ').trim()].join(' | ');
    }
    final semi = ';'.allMatches(l).length >= 3 && !l.contains('|');
    if (semi &&
        RegExp(r'(^|;)\s*ISIN\s*(;|$)', caseSensitive: false).hasMatch(l)) {
      semicolons = true;
    } else if (!semi && l.trim().isNotEmpty) {
      semicolons = false;
    }
    if (semicolons && semi) l = l.split(';').join(' | ');
    // A fixed-width table with the name before the ISIN (#760): each line
    // is rewritten ISIN first, its columns kept in place.
    final nfHead = _nameFirstHead(l);
    if (nfHead != null) {
      nameFirst = nfHead;
      l =
          'ISIN'.padRight(14) +
          l.substring(0, nfHead) +
          (l.length > nfHead + 12 ? l.substring(nfHead + 12) : '');
    } else if (nameFirst >= 0) {
      final moved = _nameFirstRow(l, nameFirst);
      if (moved != null) {
        l = moved;
      } else {
        nameFirst = -1;
      }
    }
    final lead = _valueFirstHead(l);
    if (lead != null) {
      valueFirst = lead.$1;
      l = lead.$2;
    } else if (valueFirst > 0) {
      final moved = _valueFirstRow(l, valueFirst);
      if (moved != null) {
        l = moved;
      } else if (RegExp(
        r'^\s*(note|total|page \d)',
        caseSensitive: false,
      ).hasMatch(l)) {
        valueFirst = 0;
      }
    }
    l = l
        .replaceFirstMapped(
          serialHead,
          (m) => '${m[1]}${' ' * (m[0]!.length - m[1]!.length)}',
        )
        .replaceFirstMapped(
          serialRow,
          (m) => '${m[1]}${' ' * (m[0]!.length - m[1]!.length)}',
        )
        .replaceFirstMapped(
          leadPipe,
          (m) => '${m[1]}${' ' * (m[0]!.length - m[1]!.length)}',
        );
    final t = l.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) continue;
    lines.add(t);
    rawLines.add(l);
  }

  // The depository is the statement's issuer (#758): the one its title
  // names, above the holder and the accounts. A CDSL statement lists the
  // holder's NSDL account too ("NSDL Demat Account  DP ID: IN300222"), so a
  // depository named on an account's own line never decides by itself.
  final accountLineRe = RegExp(
    r'\bdemat\s+a/?c|\bdemat\s+account|\bDP\s*ID\b|\bBO\s*ID\b|'
    r'\bclient\s*ID\b|\bDP\s*name\b|\baccount\s+(?:no|number)\b',
    caseSensitive: false,
  );
  Depository? issuer;
  for (final l in lines.take(12)) {
    if (accountLineRe.hasMatch(l)) break;
    final m = RegExp(
      r'\b(NSDL|CDSL)\b|(national securities depository)|'
      r'(central depository services)',
      caseSensitive: false,
    ).firstMatch(l);
    if (m == null) continue;
    final w = m[0]!.toLowerCase();
    issuer = w == 'nsdl' || w.startsWith('national')
        ? Depository.nsdl
        : Depository.cdsl;
    break;
  }
  final head = lines.take(12).join('\n');
  final cdslName = RegExp(
    r'central depository services',
    caseSensitive: false,
  ).hasMatch(head);
  final depository =
      issuer ??
      (cdslName
          ? Depository.cdsl
          : RegExp(
              r'\bNSDL\b|national securities depository',
              caseSensitive: false,
            ).hasMatch(head)
          ? Depository.nsdl
          : RegExp(r'\bCDSL\b', caseSensitive: false).hasMatch(head)
          ? Depository.cdsl
          // A statement that names neither (#752): an NSDL DP ID starts "IN"
          // and six digits ("DP ID : IN302909"); a CDSL BO ID is sixteen digits.
          : RegExp(
              r'\bDP\s*ID\b[^\n]{0,20}?\bIN\d{6}\b|\bIN30\d{4}\b',
              caseSensitive: false,
            ).hasMatch(lines.take(30).join('\n'))
          ? Depository.nsdl
          : RegExp(
              r'\bBO\s*ID\b\s*[:\-]?\s*\d{16}\b',
              caseSensitive: false,
            ).hasMatch(lines.take(30).join('\n'))
          ? Depository.cdsl
          : Depository.unknown);

  CalDate? asOn, periodEnd, stated, valuedOn;
  for (final l in lines) {
    // "For the period 01-Nov-2026 to 30-Nov-2026", "Statement period:
    // 1 Nov 2026 - 30 Nov 2026": the period's end. Both ends must be dates.
    final span = RegExp(
      r'\bperiod\b(?:\s+from)?\s*:?\s*(.+?)\s+(?:to|till|until|-|–)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (span != null && _dateIn(span[1]!) != null) {
      periodEnd ??= _dateIn(span[2]!);
    }
    // "Consolidated Account Statement as on 15-12-2026".
    final stAsOn = RegExp(
      r'\b(?:statement|cas)\b.{0,40}?\bas (?:on|of|at)\s*:?\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (stAsOn != null) stated ??= _dateIn(stAsOn[1]!);
    // "Summary of value of holdings as on 30-Nov-2026": the date the
    // holdings were valued, used when nothing else dates the statement.
    final valued = RegExp(
      // "Holdings as on: 30-Nov-2026" (#741): a colon after "as on".
      // "the securities held in your CDSL demat account as on 12/12/2026"
      // (#760): a sentence that dates what is held.
      r'\b(holdings?|value|valuation|portfolio|balances?|held|securities)\b'
      r'.{0,40}?'
      r'\bas (?:on|of|at)\s*:?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (valued != null) valuedOn ??= _dateIn(valued[2]!);
    final sd = RegExp(
      r'^statement date\s*:?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (sd != null) stated ??= _dateIn(sd[1]!);
    // "As on 30-09-2026", "As of 31 October 2026" on a line of their own
    // under the statement's title (#760).
    final bareAsOn = RegExp(
      r'^as (?:on|of|at)\s*:?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (bareAsOn != null) stated ??= _dateIn(bareAsOn[1]!);
    // "Period ending 30 September 2026", "Period ended: 14/12/2026".
    final periodEnding = RegExp(
      r'\bperiod\s+end(?:ing|ed|s)?(?:\s+on)?\s*:?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (periodEnding != null) periodEnd ??= _dateIn(periodEnding[1]!);
    final ended = RegExp(
      r'\b(?:half year|year|quarter|month|period) ended\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (ended != null) periodEnd ??= _dateIn(ended[1]!);
    final range = RegExp(
      r'^period\s*:?\s*\S+\s*(?:-|to)\s*(\S+)',
      caseSensitive: false,
    ).firstMatch(l);
    if (range != null) periodEnd ??= _dateIn(range[1]!);
    final a = RegExp(
      r'HOLDING STATEMENT AS ON\s*:?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (a != null) asOn ??= _dateIn(a[1]!);
    final p = RegExp(
      r'period from\s+\S+\s+to\s+(\S+)',
      caseSensitive: false,
    ).firstMatch(l);
    if (p != null) periodEnd ??= _dateIn(p[1]!);
    // "For the month of October 2026 (01-Oct-2026 to 31-Oct-2026)": two
    // full dates joined by "to" are the statement's period, wherever the
    // line puts them.
    const d = r'(\d{1,2}[-/. ](?:\d{1,2}|[A-Za-z]{3,9})[-/. ,]+\d{4})';
    final pair = RegExp(
      '$d\\s*(?:to|till|until|-|–)\\s*$d',
      caseSensitive: false,
    ).firstMatch(l);
    if (pair != null &&
        _dateIn(pair[1]!) != null &&
        RegExp(
          r'\b(month|period|statement|from|for)\b|^\(',
          caseSensitive: false,
        ).hasMatch(l)) {
      periodEnd ??= _dateIn(pair[2]!);
    }
    // "Summary (as on 31-Oct-2026)".
    final summary = RegExp(
      r'^summary\b.{0,40}?\bas (?:on|of|at)\s*:?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (summary != null) valuedOn ??= _dateIn(summary[1]!);
  }

  var section = _Section.none;
  var layout = _Header.none;
  // Fund rows printed with the scheme name first ("SCHEME | INF... | ...").
  var fundRows = 0;
  // The ISINs of those fund rows.
  final fundIsins = <String>{};
  final rows = <(_Row, _Section, _Header)>[];
  final labelledRows = <(String, _Section, _Parsed)>[];
  _Row? open;
  _Section openSection = section;
  _Header openLayout = layout;

  void close() {
    if (open != null) rows.add((open!, openSection, openLayout));
    open = null;
  }

  for (var li = 0; li < lines.length; li++) {
    final line = lines[li];
    final s = _sectionOf(line);
    if (s != null) {
      close();
      section = s;
      continue;
    }
    final lay = _layoutOf(line, rawLines[li]);
    if (lay != null) {
      close();
      layout = lay;
      continue;
    }
    // A page break inside a row whose name wrapped and whose figures are
    // still to come: the row goes on after it.
    if (open != null &&
        _needsMore(open!, openLayout) &&
        RegExp(r'^page \d+ of \d+$', caseSensitive: false).hasMatch(line)) {
      continue;
    }
    if (_pageNoiseRe.hasMatch(line) ||
        RegExp(
          r'^(MUTUAL FUND UNITS HELD|HOLDING STATEMENT)',
          caseSensitive: false,
        ).hasMatch(line)) {
      if (RegExp(
        r'^MUTUAL FUND UNITS HELD',
        caseSensitive: false,
      ).hasMatch(line)) {
        section = _Section.funds;
      }
      close();
      continue;
    }
    final isin = _isinRe.firstMatch(line);
    // "ISIN  NAME  Shares: 397  Price: 343.50  Value: 1,36,369.50": a row
    // that labels its own figures, read whatever table it sits in.
    final labelled = isin == null ? null : _labelledRow(line);
    if (labelled != null) {
      close();
      labelledRows.add((isin![1]!, section, labelled));
      continue;
    }
    // A fund unit row of a pipe table whose ISIN column is not the first
    // ("SCHEME | INF... | folio | units | ..."): a skipped fund holding.
    if (isin == null && layout.layout == _Layout.pipe) {
      final at = layout.cols.indexOf(_Col.isin);
      final cells = _pipeRowCells(line, layout.cols.length);
      if (at > 0 &&
          at < cells.length &&
          RegExp(r'^INF[A-Z0-9]{9}$').hasMatch(cells[at])) {
        close();
        fundRows++;
        fundIsins.add(cells[at]);
        continue;
      }
    }
    // A fund held by folio, with no ISIN, under a fund heading (NSDL
    // "Mutual Fund Folios (F)", CDSL "units held in SOA form"): a skipped
    // fund holding (#696).
    if (isin == null && section == _Section.funds && _isFolioRow(line)) {
      close();
      fundRows++;
      continue;
    }
    if (isin != null && layout.layout != _Layout.unknown) {
      close();
      open = _Row(
        isin[1]!,
        line
            .substring(isin.end)
            .replaceAll(
              RegExp(
                r'(?<=\d)\s*\((?:grams?|gms?|gm|g)\)',
                caseSensitive: false,
              ),
              '',
            )
            // "PERP1,040,000.28" (#752): a fixed-width maturity cell run
            // into the next figure.
            .replaceAllMapped(
              RegExp(r'\b(PERP(?:ETUAL)?)(?=\d)', caseSensitive: false),
              (m) => '${m[1]} ',
            )
            .trim(),
        rawLines[li].replaceAllMapped(
          RegExp(r'\b(PERP(?:ETUAL)?)(?=\d)', caseSensitive: false),
          (m) => '${m[1]} ',
        ),
      );
      openSection = section;
      openLayout = layout;
      continue;
    }
    // Labelled details under the row ("Coupon 7.72% | Face value Rs.
    // 1,00,00,000.00 | No fixed maturity"): kept with the row, never read
    // as its name or figures.
    if (open != null && open!.details == null) {
      final d = _detailLine(line);
      if (d != null) {
        open!.details = d;
        continue;
      }
    }
    // A wrapped security name: join it to the open row until the row's
    // numbers have all arrived.
    if (open != null && _needsMore(open!, openLayout)) {
      open!.rest = '${open!.rest} $line';
      open!.joined++;
      continue;
    }
    // The name wrapped after the row's figures: it belongs to the row (and
    // may be what says it is a bond, "TAX FREE").
    // A debt name's maturity wrapped alone onto the next line ("8.50%
    // MUTHOOT FINANCE LIMITED TAX FREE NCD" over "10.03.2027", #745).
    final dateTail =
        open != null &&
        RegExp(
          r'^\d{1,2}[./\-]\d{1,2}[./\-](19|20)\d\d$|'
          r'^\d{1,2}[ \-][A-Za-z]{3}[ \-](19|20)\d\d$|'
          // Its maturity year alone ("IRFC 7.35% TAX FREE BONDS" over
          // "2030", #749).
          r'^(19|20)\d\d$',
        ).hasMatch(line) &&
        _debtNameRe.hasMatch('${open!.rest}${open!.tail}');
    if (open != null &&
        open!.tails < 2 &&
        (dateTail || _isNameTail(line, rawLines[li]))) {
      open!.tail = '${open!.tail} ${_soleCell(line) ?? line}';
      open!.tails++;
      continue;
    }
    close();
  }
  close();

  final byIsin = <String, DepositoryHolding>{};
  final order = <String>[];
  var equities = 0, funds = fundRows;
  final warnings = <String>[];

  // Every holding read: its row (with the table's layout) or a vertical
  // block of "Key: value" lines.
  final entries = <(_Row, _Section, _Header, _Parsed?)>[
    for (final (row, sec, lay) in rows) (row, sec, lay, null),
    for (final (isin, sec, parsed) in _verticalBlocks(lines))
      (_Row(isin, parsed.name), sec, _verticalHeader, parsed),
    for (final (isin, sec, parsed) in labelledRows)
      (_Row(isin, parsed.name), sec, _verticalHeader, parsed),
  ];
  // Any ISIN no table, block or labelled row took (#749): a stacked,
  // key/value, delimited or sentence layout the readers above don't know.
  // Each is read around its ISIN, whatever the layout; a debt holding that
  // still can't be read gives a warning below, never a silent nothing.
  // Where the readers above took some rows, a share or fund ISIN they left
  // is no holding to count again (a folio's ISIN, a summary line): only a
  // debt ISIN is read.
  final taken = {for (final e in entries) e.$1.isin};
  // A share or fund is counted only as a holding read in full (its units
  // and value), never from an ISIN named in passing, and never twice (a
  // fund row or folio counted above).
  for (final (isin, sec, name, parsed) in _anchoredRecords(lines, taken)) {
    if ((parsed == null ||
            fundIsins.contains(isin) ||
            (sec == _Section.funds && fundRows > 0)) &&
        (isin.startsWith('INF') || _isinSaysEquity(isin))) {
      continue;
    }
    entries.add((_Row(isin, name), sec, _verticalHeader, parsed));
  }

  for (final (row, sec, lay, given) in entries) {
    final vertical = identical(lay, _verticalHeader);
    final trail = lay.layout == _Layout.pipe || vertical
        ? _Trailing._none
        : _splitTrailing(row.rest);
    final toks = (lay.layout == _Layout.pipe ? row.rest : trail.core).split(
      ' ',
    );
    final parsed = vertical
        ? given
        : switch (lay.layout) {
            _Layout.cdsl => _parseCdsl(row.isin, toks),
            _Layout.nsdlDebt => _parseNsdlDebt(row.isin, toks, lay),
            _Layout.pipe => _parsePipe(row, lay),
            // A row whose balance cells outnumber the heading's columns:
            // read as CDSL balances, the first being the current balance.
            _Layout.cols =>
              (lay.spans != null && row.raw != null && row.joined == 0
                      ? _parseByPosition(row.raw!, row.isin, lay)
                      : null) ??
                  _parseCols(toks, lay.cols) ??
                  (lay.cols.contains(_Col.units) &&
                          !lay.cols.contains(_Col.coupon) &&
                          !lay.cols.contains(_Col.maturity) &&
                          !lay.cols.contains(_Col.face)
                      ? _parseCdsl(row.isin, toks)
                      : null),
            _ => _parseNsdlOther(row.isin, toks, lay),
          };
    final name = '${parsed?.name ?? row.rest}${row.tail}';
    // A bond word that is only part of the issuer's name is no debt word.
    final own = _withoutIssuerBond(name);
    final (kind, isFund) = _classify(
      row.isin,
      parsed == null || parsed.extra.isEmpty ? own : '$own ${parsed.extra}',
      sec,
      type: parsed?.extra ?? '',
    );
    if (isFund) {
      funds++;
      continue;
    }
    if (kind == null) {
      equities++;
      continue;
    }
    if (parsed == null) {
      warnings.add('${row.isin}: row did not fit the layout');
      continue;
    }
    // Units that are a year printed in the name ("7.90% SIDBI BONDS 2029"
    // read as 2029 units, #761), worth less than ₹10 a unit: the row was
    // misread. No bond, bill or gold bond trades that low; empty over
    // wrong.
    final u = parsed.units;
    if (u == u.roundToDouble() &&
        u >= 1990 &&
        u <= 2099 &&
        RegExp('(?<![\\d.])${u.round()}(?![\\d.])').hasMatch(name) &&
        parsed.value < u * 1000) {
      warnings.add('${row.isin}: row did not fit the layout');
      continue;
    }
    final det = row.details;
    final coupon =
        parsed.coupon ??
        trail.coupon ??
        det?.coupon ??
        _couponFromName(name) ??
        (RegExp(
              // "182 DTB 26 DEC 2026", "364 DAY TREASURY BILL" (#752).
              r'T-?BILL|\bDTB\b|TREASURY\s+BILL|ZERO COUPON|\bZCB\b',
              caseSensitive: false,
            ).hasMatch(name)
            ? 0
            : null);
    final perpetual =
        parsed.perpetual ||
        (det?.perpetual ?? false) ||
        RegExp(r'\bPERP(ETUAL)?\b', caseSensitive: false).hasMatch(name);
    // A full date anywhere in the name is its maturity, also before the
    // coupon ("SGB OCT27 10-OCT-2027 2.50%", #749), when it is after the
    // statement's date: a bond still held has not matured, so an earlier
    // date ("ISSUED 05-AUG-2020") is no maturity, wherever it stands.
    final maturity = perpetual
        ? null
        : parsed.maturity ??
              trail.maturity ??
              det?.maturity ??
              _after(
                _maturityFromName(_afterCoupon(name)),
                asOn ?? stated ?? periodEnd ?? valuedOn,
              ) ??
              _after(_dateIn(name), asOn ?? stated ?? periodEnd ?? valuedOn);
    int? year = maturity == null && !perpetual ? parsed.maturityYear : null;
    if (year == null &&
        maturity == null &&
        !perpetual &&
        (kind == DebtSecurity.government || kind == DebtSecurity.goldBond)) {
      year = _yearFromName(name);
    }
    if (year == null &&
        maturity == null &&
        !perpetual &&
        kind == DebtSecurity.corporateBond) {
      year =
          _bondYearFromName(
            _afterCoupon(name),
            asOn ?? stated ?? periodEnd ?? valuedOn,
          ) ??
          _couponYearFromName(name, asOn ?? stated ?? periodEnd ?? valuedOn);
    }
    if (maturity == null && year == null && kind == DebtSecurity.goldBond) {
      // A gold bond runs eight years from issue; the series names the
      // financial year it was issued in ("SR IV 2019-20").
      final fy = RegExp(r'\b(20\d\d)-(\d\d)\b').firstMatch(name);
      if (fy != null) year = int.parse(fy[1]!) + 8;
    }
    // Nothing about the row is a debt security's but its ISIN's code or a
    // bond word inside its issuer's name ("BHARAT ELECTRONICS LTD",
    // "BOND STREET TEXTILES LTD"): no coupon, maturity, face value, debt
    // word or debt table. Empty over wrong: it is not kept.
    if (kind == DebtSecurity.corporateBond &&
        sec != _Section.debtCorporate &&
        lay.layout != _Layout.nsdlDebt &&
        coupon == null &&
        maturity == null &&
        year == null &&
        !perpetual &&
        parsed.face == null &&
        trail.face == null &&
        det?.face == null &&
        !_debtNameRe.hasMatch(_withoutIssuerBond(name))) {
      equities++;
      continue;
    }
    final face =
        parsed.face ??
        trail.face ??
        det?.face ??
        _faceFromName(name) ??
        (kind == DebtSecurity.government && year != null ||
                kind == DebtSecurity.government && maturity != null
            ? 10000
            : null);
    final h = DepositoryHolding(
      isin: row.isin,
      name: _cleanName(name),
      security: kind,
      units: parsed.units,
      valueMinor: parsed.value,
      faceValueMinor: face,
      couponBps: coupon,
      maturesOn: maturity,
      maturityYear: year,
      perpetual: perpetual,
      marketPriceMinor: parsed.price,
    );
    final prev = byIsin[h.isin];
    if (prev == null) order.add(h.isin);
    byIsin[h.isin] = prev == null ? h : prev.mergedWith(h);
  }

  // Never silent (#749): a statement that names a debt ISIN in its
  // holdings but gave no holding and no warning says so.
  if (byIsin.isEmpty && warnings.isEmpty) {
    final seen = _debtIsinsSeen(lines);
    if (seen.isNotEmpty) {
      warnings.add(
        '${seen.join(', ')}: debt securities named but no holding could be '
        'read',
      );
    }
  }

  return DepositoryCas(
    depository: depository,
    statementDate: asOn ?? stated ?? periodEnd ?? valuedOn,
    holdings: [for (final i in order) byIsin[i]!],
    skippedEquities: equities,
    skippedFunds: funds,
    warnings: warnings,
  );
}

/// A comma separated line's cells, RFC 4180 style (#758): a cell in double
/// quotes may hold commas and line breaks, and a doubled quote inside it is
/// one quote. Null for a line with fewer than three commas between cells,
/// or with a quote left open.
List<String>? _csvCells(String line) {
  if (!line.contains(',')) return null;
  final cells = <String>[];
  final cell = StringBuffer();
  var quoted = false, wasQuoted = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
      continue;
    }
    if (ch == '"' && cell.toString().trim().isEmpty) {
      quoted = true;
      wasQuoted = true;
      cell.clear();
    } else if (ch == ',') {
      cells.add(cell.toString());
      cell.clear();
      wasQuoted = false;
    } else if (!(wasQuoted && ch.trim().isEmpty)) {
      cell.write(ch);
    }
  }
  if (quoted) return null;
  cells.add(cell.toString());
  return cells.length >= 4 ? cells : null;
}

// ---- holdings read around their ISIN (#749) -------------------------------

/// An ISIN anywhere in a line.
final _isinAnyRe = RegExp(r'(?<![A-Za-z0-9])(IN[A-Z0-9]{10})(?![A-Za-z0-9])');

/// A part of the statement that lists no holdings: its transactions,
/// pledges or a corporate action. An ISIN there is no holding.
final _awayHeadRe = RegExp(
  r'^(statement of |details of |summary of )?(transactions?|pledges?|'
  r'corporate actions?|lending|freeze)\b(?!.*\bholdings?\b)',
  caseSensitive: false,
);

/// The end of a block of holdings: a note, a total or the statement's
/// footer.
final _recordEndRe = RegExp(
  r'^(note|notes|total|grand total|sub ?total|this is a computer|'
  r'for grievances|disclaimer|page \d)\b',
  caseSensitive: false,
);

/// Every holding the table readers left out, read around its ISIN:
/// (isin, the heading it sits under, its name, its figures or null).
///
/// - A delimited row ("19,780.00;IN0020193606;07.01 GS 2056;200;98.90",
///   pipes or semicolons, the ISIN in any column): read by the heading row
///   above it that names an ISIN column and has as many cells.
/// - An ISIN alone on its line ("IN0020237700" or "ISIN : INE892J07YX2"),
///   its name and labelled figures on the lines under it ("FV 100.00",
///   "Qty 1000", "Holding (units) : 4", "Value ₹100,440.00") up to the
///   next ISIN, heading or note.
/// - A sentence ("338 units of IRFC 8.40 TF BOND 05-OCT-2035 (ISIN
///   INE450G08F98) worth ₹351,983.06"): the count before a unit word, the
///   value after "worth" or "valued at", the name between them and the
///   ISIN.
///
/// Figures are kept only with both the units and the value; otherwise the
/// record's figures are null (a warning for a debt holding, see
/// [parseDepositoryCas]). Empty over wrong: nothing is guessed from
/// unlabelled numbers.
List<(String, _Section, String, _Parsed?)> _anchoredRecords(
  List<String> lines,
  Set<String> taken,
) {
  final out = <(String, _Section, String, _Parsed?)>[];
  var section = _Section.none;
  var away = false;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final s = _sectionOf(l);
    if (s != null) {
      section = s;
      away = false;
    }
    final ms = _isinAnyRe.allMatches(l).toList();
    if (ms.isEmpty) {
      if (_awayHeadRe.hasMatch(l)) {
        away = true;
      } else if (RegExp(r'\bholdings?\b', caseSensitive: false).hasMatch(l)) {
        away = false;
      }
      continue;
    }
    // A line with two ISINs is no one holding's.
    if (away || ms.length != 1) continue;
    final isin = ms.first[1]!;
    if (taken.contains(isin)) continue;
    final (name, f) = _anchoredFields(lines, i, ms.first);
    final parsed = _fromFields({...f, 'name': name});
    out.add((isin, section, name, parsed));
  }
  return out;
}

/// The debt ISINs (a debenture's or bond's company code, or a government
/// or gold bond's IN0 to IN9) named outside a transactions or pledge part.
List<String> _debtIsinsSeen(List<String> lines) {
  final out = <String>{};
  var away = false;
  for (final l in lines) {
    if (_sectionOf(l) != null) away = false;
    final ms = _isinAnyRe.allMatches(l).toList();
    if (ms.isEmpty) {
      if (_awayHeadRe.hasMatch(l)) {
        away = true;
      } else if (RegExp(r'\bholdings?\b', caseSensitive: false).hasMatch(l)) {
        away = false;
      }
      continue;
    }
    if (away) continue;
    for (final m in ms) {
      final isin = m[1]!;
      if (_isinSaysDebt(isin) || RegExp(r'^IN\d').hasMatch(isin)) {
        out.add(isin);
      }
    }
  }
  return out.toList();
}

/// The cells of a delimited line (pipes, or semicolons with no pipe),
/// empty cells kept; null for a line with fewer than three cells.
List<String>? _delimitedCells(String l) {
  final d = '|'.allMatches(l).length >= 2
      ? '|'
      : ';'.allMatches(l).length >= 2
      ? ';'
      : null;
  if (d == null) return null;
  final cells = [for (final c in l.split(d)) c.trim()];
  while (cells.isNotEmpty && cells.first.isEmpty) {
    cells.removeAt(0);
  }
  while (cells.isNotEmpty && cells.last.isEmpty) {
    cells.removeLast();
  }
  return cells.length >= 3 ? cells : null;
}

/// A label at the start of [l] that names a holding's field ("FV",
/// "Qty", "Face value", "Holding (units)", "Value") and the rest of the
/// line after it: "FV 100.00" gives ("face", "100.00"). The rest must
/// start with a figure, a currency or a dash.
(String, String)? _leadLabel(String l) {
  final kv = RegExp(r"^([A-Za-z][A-Za-z ./()'&%₹]{0,40}?)\s*[:=]\s*(\S.*)$")
      .firstMatch(l);
  if (kv != null) {
    final key = _blockKey(kv[1]!.toLowerCase().trim());
    if (key != null) return (key, kv[2]!.trim());
  }
  final words = l.split(' ');
  for (var k = words.length - 1 < 4 ? words.length - 1 : 4; k >= 1; k--) {
    final key = _blockKey(words.take(k).join(' ').toLowerCase());
    if (key == null) continue;
    final rest = words.skip(k).join(' ').trim();
    if (RegExp(
      r'^(?:[-–(]|rs\.?|inr|₹|\d)',
      caseSensitive: false,
    ).hasMatch(rest)) {
      return (key, rest);
    }
  }
  return null;
}

/// The name and labelled fields of the holding whose ISIN [m] is on line
/// [i] (see [_anchoredRecords]).
(String, Map<String, String>) _anchoredFields(
  List<String> lines,
  int i,
  RegExpMatch m,
) {
  final line = lines[i];
  final f = <String, String>{};
  String name = '';

  // A delimited row under its heading row.
  final cells = _delimitedCells(line);
  if (cells != null) {
    var headed = false;
    for (var j = i - 1; j >= 0 && j >= i - 80; j--) {
      if (_isinAnyRe.hasMatch(lines[j])) continue;
      final heads = _delimitedCells(lines[j]);
      if (heads == null) continue;
      if (heads.length != cells.length ||
          !heads.any(
            (h) => RegExp(r'^isin\b', caseSensitive: false).hasMatch(h),
          )) {
        break;
      }
      headed = true;
      for (var k = 0; k < heads.length; k++) {
        final key = _blockKey(heads[k].toLowerCase());
        if (key == null || cells[k].isEmpty) continue;
        f.putIfAbsent(key, () => cells[k]);
      }
      break;
    }
    // Cells that label their own figures ("ISIN: ... | Name: ... | Units:
    // 40 | Value: 41,200.00"), with or without a heading row.
    for (final c in cells) {
      final lab = _leadLabel(c);
      if (lab != null) f.putIfAbsent(lab.$1, () => lab.$2);
    }
    // A sentence that only uses semicolons ("(ISIN IN0020299077; coupon
    // 7.26%; maturing on 14 Jan 2033) valued at ...", #758) has no heading
    // row and no cell that labels its units or value: it is read as a
    // sentence below.
    final sentence =
        !headed &&
        f['units'] == null &&
        f['value'] == null &&
        RegExp(
          r'\b(?:units?|shares?|grams?)\s+of\b|\b(?:valued at|worth)\b',
          caseSensitive: false,
        ).hasMatch(line);
    if (!sentence) {
      name = f.remove('name') ?? '';
      if (name.isEmpty) {
        // The cell with the most words is the name.
        for (final c in cells) {
          if (_isinAnyRe.hasMatch(c)) continue;
          if (RegExp('[A-Za-z]{3}').hasMatch(c) && c.length > name.length) {
            name = c;
          }
        }
      }
      return (name, f);
    }
  }

  final before = line.substring(0, m.start).trim();
  final after = line.substring(m.end).trim();
  final bare = RegExp(
    r'^(?:isin(?:\s+(?:code|no\.?))?\s*[:\-]?)?$',
    caseSensitive: false,
  );
  if (bare.hasMatch(before) && after.isEmpty) {
    // A stacked or key/value block under the ISIN.
    var nameAt = -1;
    for (var j = i + 1; j < lines.length && j <= i + 12; j++) {
      final l = lines[j];
      if (_isinAnyRe.hasMatch(l) ||
          _sectionOf(l) != null ||
          _recordEndRe.hasMatch(l) ||
          _awayHeadRe.hasMatch(l)) {
        break;
      }
      final lab = _leadLabel(l);
      if (lab != null) {
        if (lab.$1 == 'name') {
          name = lab.$2;
          nameAt = j;
        } else {
          f.putIfAbsent(lab.$1, () => lab.$2);
        }
        continue;
      }
      if (name.isEmpty && RegExp('[A-Za-z]{3}').hasMatch(l)) {
        name = l;
        nameAt = j;
        continue;
      }
      // The name's end wrapped onto the next line ("... NCD" over
      // "2031", "MAT 15-03-2029").
      if (nameAt == j - 1 &&
          (_isNameTail(l) ||
              RegExp(r'^(?:19|20)\d\d$').hasMatch(l) ||
              _dateIn(l) != null && l.length <= 12)) {
        name = '$name $l';
        nameAt = j;
        continue;
      }
      // Any other line ends the record's name.
      nameAt = -2;
    }
    return (name, f);
  }

  // A sentence or a labelled line around the ISIN.
  // A summary-first statement's holding (#760): its ISIN and name on one
  // line, its figures on the next ("Units 434 @ 1,136.90 = 493,414.60").
  // The figures' line goes with the holding above it.
  var src = line;
  if (i + 1 < lines.length &&
      !_isinAnyRe.hasMatch(lines[i + 1]) &&
      RegExp(
        r'^(?:units?|qty|quantity|holding|balance|bonds held|units held)\b'
        r'\s*[:\-]?\s*\d[\d,]*(?:\.\d+)?\s*(?:units?\s*)?@',
        caseSensitive: false,
      ).hasMatch(lines[i + 1])) {
    src = '$line ${lines[i + 1]}';
  }
  final text = src
      .replaceAllMapped(
        RegExp(
          r'[(\[]\s*(?:isin(?:\s+(?:code|no\.?))?\s*[:\-]?\s*)?'
          // "(ISIN IN0020210350; coupon 7.30%, maturing on 19-04-2044)"
          // (#758): the facts after the ISIN in its brackets stay, after it.
          r'IN[A-Z0-9]{10}\s*(?:[;,]\s*([^()\[\]]{1,120}?))?\s*[)\]]',
          caseSensitive: false,
        ),
        (m) => ' @ISIN@ ${m[1] == null ? '' : '; ${m[1]} ;'} ',
      )
      .replaceAll(
        RegExp(
          r'(?:,\s*)?\bisin(?:\s+(?:code|no\.?))?\s*[:\-]?\s*IN[A-Z0-9]{10}',
          caseSensitive: false,
        ),
        ' @ISIN@ ',
      )
      .replaceAll(_isinAnyRe, ' @ISIN@ ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  const n = r'(\d[\d,]*(?:\.\d+)?)';
  final units =
      RegExp(
        // "You hold 55 grams of SGB 2.50% 2030 SR-X" (#752): a gold bond
        // counts its units in grams.
        // Never "... BONDS 2027 Units 434 @ ..." (#760): a word followed by
        // its own figure is a label, and the year before it the name's.
        // Nor the digit of a word ("AT1 BOND").
        '(?<![\\w.,])$n\\s+(?:units?|shares?|bonds?|debentures?|nos\\.?|'
        'grams?|gms?)\\b(?!\\s*[:\\-]?\\s*\\d)',
        caseSensitive: false,
      ).firstMatch(text) ??
      RegExp(
        r'\b(?:units?|qty|quantity|holding|balance|bonds held|units held)'
        '\\s*[:\\-]?\\s*$n',
        caseSensitive: false,
      ).firstMatch(text);
  // The value by its own words (#760): "valued at", "worth", "market
  // value" first; a bare "value" only where it is no face, nominal or par
  // value ("face value ₹100.00, ..., valued at ₹2,00,436.39").
  final value =
      RegExp(
        r'\b(?:worth|valued at|valuation|market value|current value|'
        r'closing value)(?:\s+(?:of|at|is))?\s*[:\-]?\s*(?:rs\.?|inr|₹)?\s*'
        '$n',
        caseSensitive: false,
      ).firstMatch(text) ??
      RegExp(
        r'(?<!\b(?:face|nominal|par|issue|maturity|redemption) )\bvalue'
        r'(?:\s+(?:of|at|is))?\s*[:\-]?\s*(?:rs\.?|inr|₹)?\s*'
        '$n',
        caseSensitive: false,
      ).firstMatch(text);
  final faceValue = RegExp(
    r'\b(?:face|nominal|par) value(?:\s+(?:of|is|per (?:unit|bond)))?\s*'
    r'[:\-]?\s*(?:rs\.?|inr|₹)?\s*'
    '$n',
    caseSensitive: false,
  ).firstMatch(text);
  if (units != null) f['units'] = units[1]!;
  if (value != null) f['value'] = value[1]!;
  if (faceValue != null) f.putIfAbsent('face', () => faceValue[1]!);
  // "Qty 294 @ 989.24 = 2,90,836.56" (#752): the price after "@", the value
  // after "=".
  final priced = RegExp(
    '@\\s*(?:rs\\.?|inr|₹)?\\s*$n\\s*=\\s*(?:rs\\.?|inr|₹)?\\s*$n',
    caseSensitive: false,
  ).firstMatch(text);
  if (priced != null) {
    f.putIfAbsent('price', () => priced[1]!);
    f.putIfAbsent('value', () => priced[2]!);
  }
  // "Redemption: 23 January 2028", "Maturity 15-03-2029" after the
  // figures.
  // "maturing on 19-04-2044", "matures on 2035-09-08" (#758) too.
  final mat = RegExp(
    r'\b(?:redemption(?:\s+on)?|maturity(?:\s+on)?|matur(?:es|ing)(?:\s+on)?|'
    r'redeemable on|mat\.?)(?:\s+date)?\s*[:\-]?\s*'
    r'(perp(?:etual)?\b|\d{1,2}[ \-/.](?:\d{1,2}|[A-Za-z]{3,9})[ \-/.,]+\d{4}|'
    r'\d{4}-\d{2}-\d{2})',
    caseSensitive: false,
  ).firstMatch(text);
  if (mat != null) f.putIfAbsent('maturity', () => mat[1]!);
  // "coupon 7.30%", "coupon rate of 9.60% p.a." in the sentence (#758).
  final coupon = RegExp(
    r'\bcoupon(?:\s+rate)?(?:\s+(?:of|at|is))?\s*[:\-]?\s*'
    r'(\d{1,2}(?:\.\d{1,4})?\s*%)',
    caseSensitive: false,
  ).firstMatch(text);
  if (coupon != null) f.putIfAbsent('coupon', () => coupon[1]!);
  final named = RegExp(
    r'\b(?:units?|shares?|bonds?|debentures?|nos\.?|grams?|gms?)\s+'
    r'(?:of|in)\s+(.+?)\s*'
    r'@ISIN@',
    caseSensitive: false,
  ).firstMatch(text);
  if (named != null) {
    name = named[1]!;
  } else {
    // The words next to the ISIN, up to the first labelled figure.
    // A compact name with few letters ("6.90GS2041", #760) after an ISIN
    // that opens the line is still the name.
    final side =
        after.isNotEmpty &&
            (RegExp('[A-Za-z]{3}').hasMatch(after) ||
                before.isEmpty && RegExp('[A-Za-z]{2}').hasMatch(after))
        ? text.substring(text.indexOf('@ISIN@') + 6)
        : text.substring(0, text.indexOf('@ISIN@'));
    name = side
        .replaceFirst(
          RegExp(
            r'\s*\b(?:units?|qty|quantity|holding|balance|worth|valued at|'
            r'valuation|market value|value|price|face value|fv)\b.*$',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'^[\s,;:\-]+|[\s,;:\-]+$'), '')
        .trim();
  }
  name = name.replaceAll(RegExp(r'[\s,;:\-]+$'), '').trim();
  // A summary-first statement prints each holding's name on a line of its
  // own above its ISIN and figures (#752): "MUTHOOT FINANCE LTD SR-III
  // 9.50 NCD 04AG32" over "INE530Y07353  Qty 294 @ 989.24 = 2,90,836.56".
  if (name.isEmpty && before.isEmpty && i > 0) {
    final up = lines[i - 1];
    if (!_isinAnyRe.hasMatch(up) &&
        _sectionOf(up) == null &&
        !_recordEndRe.hasMatch(up) &&
        !_awayHeadRe.hasMatch(up) &&
        RegExp('[A-Za-z]{3}').hasMatch(up) &&
        _leadLabel(up) == null &&
        (_numericTail(up.split(' ')) == 0 ||
            _numericTail(up.split(' ')) == 1 &&
                RegExp(r'\b(19|20)\d\d$').hasMatch(up)) &&
        !up.contains(':')) {
      name = up;
    }
  }
  return (name, f);
}

/// What a "Key: value" label of a holding block or row names: name, type,
/// coupon, maturity, face, units, price or value; null for anything else.
String? _blockKey(String k) {
  // "Value (Rs.)", "Coupon (%)", "Face value (₹)" (#745): the unit in
  // brackets is no part of the label.
  // "Holding (units)", "Qty (nos.)" (#749): any short unit in brackets.
  k = k
      .replaceAll(
        RegExp(
          r'\s*\((?:in\s+)?(?:rs\.?|inr|₹|%|`|grams?|gms?|units?|nos?\.?|'
          r'qty|numbers?|count)\)\s*$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  if (RegExp(
    r'^(security|scheme|company|issuer|bond|scrip)?\s*(name|description)$|^security$|'
    // "Name of Security", "Name of the Scrip" (#760).
    r'^(name|description) of (the )?(security|scrip|bond|instrument|company)$',
  ).hasMatch(k)) {
    return 'name';
  } else if (RegExp(r'^(security |instrument |asset )?(type|class|category)$')
      .hasMatch(k)) {
    return 'type';
  } else if (RegExp(r'^(coupon|interest|profit)( rate)?$|^rate of interest$')
      .hasMatch(k)) {
    return 'coupon';
  } else if (RegExp(r'^(final )?(maturity|redemption)( date)?$|^matures on$')
      .hasMatch(k)) {
    return 'maturity';
  } else if (RegExp(r'^(face value|fv)( per (unit|bond))?$').hasMatch(k)) {
    return 'face';
  } else if (RegExp(
    r'^(units|shares|bonds|quantity|qty|balance|holding)( held)?$|^no\.? of (units|shares|bonds)$|^current balance$',
  ).hasMatch(k)) {
    return 'units';
  } else if (RegExp(
    r'^(market price|price|nav|closing price|rate)( per (unit|gram))?$',
  ).hasMatch(k)) {
    return 'price';
  } else if (RegExp(r'^(market |current |closing )?value$|^valuation$')
      .hasMatch(k)) {
    return 'value';
  }
  return null;
}

/// A holding's "Key: value" fields (see [_blockKey]) as a parsed row; null
/// without its units and value.
_Parsed? _fromFields(Map<String, String> f) {
  String money(String v) => v
      .replaceAll(RegExp(r'(?:rs\.?|inr|₹|`)\s*', caseSensitive: false), '')
      .replaceAll(_unitWordRe, '')
      .trim()
      .split(' ')
      .first;
  final units = f['units'] == null ? null : _num(money(f['units']!));
  final value = f['value'] == null ? null : _num(money(f['value']!));
  if (units == null || value == null) return null;
  final price = f['price'] == null ? null : _num(money(f['price']!));
  final face = f['face'] == null ? null : _num(money(f['face']!));
  // "7.75% p.a.", or a bare figure under a "Coupon (%)" label (#745).
  final c = f['coupon'] == null
      ? null
      : RegExp(r'(\d{1,2}(?:\.\d{1,4})?)\s*%').firstMatch(f['coupon']!) ??
            RegExp(r'^\s*(\d{1,2}(?:\.\d{1,4})?)\s*$').firstMatch(f['coupon']!);
  final cv = c == null ? null : double.parse(c[1]!);
  final mat = f['maturity'];
  final perp =
      mat != null && RegExp(r'^perp', caseSensitive: false).hasMatch(mat);
  return _Parsed(
    name: f['name'] ?? '',
    units: units,
    value: _paise(value),
    price: price == null ? null : _paise(price),
    face: face == null || face <= 0 ? null : _paise(face),
    coupon: cv != null && cv < 30 ? (cv * 100).round() : null,
    maturity: mat == null || perp ? null : _dateIn(mat),
    perpetual: perp,
    extra: f['type'] ?? '',
  );
}

/// A holding printed on one line as its ISIN, its name and labelled
/// figures ("INE079P016W1   STATE BANK OF INDIA   Shares: 397   Price:
/// 343.50   Value: 1,36,369.50"); null for any other line, or one without
/// its units and value.
_Parsed? _labelledRow(String line) {
  final m = _isinRe.firstMatch(line);
  if (m == null) return null;
  final rest = line.substring(m.end);
  // Each colon's label: the longest run of its last one to four words
  // that names a field.
  final hits = <(int, int, String)>[];
  for (final c in RegExp(r'\s*:\s*').allMatches(rest)) {
    final words = RegExp(r'[A-Za-z][A-Za-z.()/]*')
        .allMatches(rest.substring(0, c.start))
        .toList();
    for (var k = words.length < 4 ? words.length : 4; k >= 1; k--) {
      final from = words[words.length - k];
      final label = rest.substring(from.start, c.start).toLowerCase().trim();
      final key = _blockKey(label);
      if (key == null) continue;
      hits.add((from.start, c.end, key));
      break;
    }
  }
  if (hits.length < 2) return null;
  final f = <String, String>{'name': rest.substring(0, hits.first.$1).trim()};
  for (var i = 0; i < hits.length; i++) {
    final end = i + 1 < hits.length ? hits[i + 1].$1 : rest.length;
    // A value ends at the next pipe ("Value: 48170.00 | Mat 13 Mar 2027").
    final v = rest.substring(hits[i].$2, end).split('|').first.trim();
    f.putIfAbsent(hits[i].$3, () => v);
  }
  // Cells labelled without a colon (#745): "| Cpn 7.60%", "| Mat 13 Mar
  // 2027", "| Coupon 8.25%", "| Maturity 15 Aug 2035".
  for (final cell in rest.split('|').skip(1)) {
    final c = cell.trim();
    final cpn = RegExp(
      r'^(?:cpn|coupon(?: rate)?|int(?:erest)?(?: rate)?)\.?\s+'
      r'(\d{1,2}(?:\.\d{1,4})?\s*%)$',
      caseSensitive: false,
    ).firstMatch(c);
    if (cpn != null) f.putIfAbsent('coupon', () => cpn[1]!);
    final mat = RegExp(
      r'^(?:mat|maturity(?: date)?|matures(?: on)?|redemption(?: date)?)\.?'
      r'\s+(\S.*)$',
      caseSensitive: false,
    ).firstMatch(c);
    if (mat != null && (_dateIn(mat[1]!) != null || _isPerpetualTok(mat[1]!))) {
      f.putIfAbsent('maturity', () => mat[1]!);
    }
  }
  if (f['name']!.isEmpty) return null;
  return _fromFields(f);
}

/// Marks a holding read from a vertical block.
const _verticalHeader = _Header(_Layout.unknown, hasFace: false);

/// Holdings printed as blocks of "Key: value" lines, one block per ISIN:
///
///     ISIN: INE956T07053
///     Security name: CHOLA HOMES FINANCE 7.75% NCD
///     Type: Corporate bond / debenture
///     Coupon: 7.75% p.a.
///     Maturity: 12-Sep-2030
///     Face value per unit: Rs. 1,000.00
///     Units held: 120
///     Market value: Rs. 1,24,560.00
///
/// Each block needs its units and value. The "Type" line goes into the
/// classification, so "Equity shares" and "Mutual fund units" are skipped
/// like a table's shares and funds.
List<(String, _Section, _Parsed)> _verticalBlocks(List<String> lines) {
  final out = <(String, _Section, _Parsed)>[];
  // The heading the blocks sit under ("Government Securities", "Equities",
  // #745), as for a table's rows.
  var section = _Section.none;
  var seen = 0;
  final isinLine = RegExp(
    r'^isin(?:\s+(?:code|no\.?))?\s*[:\-]\s*(IN[A-Z0-9]{10})\s*$',
    caseSensitive: false,
  );
  // "Coupon (%)", "Value (₹)" (#745): a unit in brackets in the label.
  final kv = RegExp(r"^([A-Za-z][A-Za-z ./()'&%₹]{1,40}?)\s*[:\-]\s*(\S.*)$");
  String? keyOf(String l) {
    final p = kv.firstMatch(l);
    return p == null ? null : _blockKey(p[1]!.toLowerCase().trim());
  }

  // Each block is bounded (#752): a block that prints some fields before
  // its ISIN line ("Security Name: ..." over "ISIN: ...") starts with those
  // fields, and the next block's leading fields are never this block's.
  // The keys the first block prints before its ISIN tell which they are.
  final isinAt = [
    for (var i = 0; i < lines.length; i++)
      if (isinLine.hasMatch(lines[i])) i,
  ];
  final preKeys = <String>[];
  if (isinAt.isNotEmpty) {
    for (var j = isinAt.first - 1; j >= 0 && preKeys.length < 3; j--) {
      final k = keyOf(lines[j]);
      if (k == null || preKeys.contains(k)) break;
      preKeys.insert(0, k);
    }
  }
  for (var n = 0; n < isinAt.length; n++) {
    final i = isinAt[n];
    for (; seen <= i; seen++) {
      section = _sectionOf(lines[seen]) ?? section;
    }
    final isin = isinLine.firstMatch(lines[i])![1]!.toUpperCase();
    final f = <String, String>{};
    // The fields printed before the ISIN line: only the keys the layout
    // prints there, in their order.
    for (var b = 1; b <= preKeys.length && i - b >= 0; b++) {
      final l = lines[i - b];
      final k = keyOf(l);
      if (k == null || k != preKeys[preKeys.length - b]) break;
      if (n > 0 && i - b <= isinAt[n - 1]) break;
      f.putIfAbsent(k, () => kv.firstMatch(l)![2]!.trim());
    }
    // The fields after it, up to the next block's leading fields or a
    // field this block already has.
    final end = n + 1 < isinAt.length ? isinAt[n + 1] : lines.length;
    final stop =
        end -
        (n + 1 < isinAt.length ? _leadingRun(lines, end, preKeys, keyOf) : 0);
    final after = <String>{};
    for (var j = i + 1; j < stop && j <= i + 14; j++) {
      final p = kv.firstMatch(lines[j]);
      if (p == null) {
        if (RegExp(
          r'^(holding|security|bond|scrip)\s+\d+$',
          caseSensitive: false,
        ).hasMatch(lines[j])) {
          break;
        }
        continue;
      }
      final key = _blockKey(p[1]!.toLowerCase().trim());
      if (key == null) continue;
      // A key seen twice after the ISIN is the next holding's.
      if (!after.add(key)) break;
      f.putIfAbsent(key, () => p[2]!.trim());
    }
    final parsed = _fromFields(f);
    if (parsed == null) continue;
    out.add((isin, section, parsed));
  }
  return out;
}

/// How many lines right before [at] are the leading fields ([preKeys]) of
/// the block whose ISIN line is at [at].
int _leadingRun(
  List<String> lines,
  int at,
  List<String> preKeys,
  String? Function(String) keyOf,
) {
  var n = 0;
  for (var b = 1; b <= preKeys.length && at - b >= 0; b++) {
    if (keyOf(lines[at - b]) != preKeys[preKeys.length - b]) break;
    n = b;
  }
  return n;
}

/// [d], only when it is after [asOf] (or there is no [asOf]): a date in a
/// name before the statement's own is no maturity of a bond still held.
CalDate? _after(CalDate? d, CalDate? asOf) =>
    d == null || (asOf != null && !(d > asOf)) ? null : d;

/// The part of a name after its coupon ("10.50% 30JUN2028"), so an issue
/// year or series is not read as the maturity.
String _afterCoupon(String name) {
  final m = RegExp(r'\d\s*%').firstMatch(name);
  return m == null ? name : name.substring(m.end);
}

/// Coupon, maturity and face value printed as labelled cells after a row's
/// figures ("... 1,001.50 75,112.50 Coupon 9.75% Maturity 20/12/2027 FV
/// 1000.00", CDSL "Debentures").
class _Trailing {
  const _Trailing(this.core, {this.coupon, this.maturity, this.face});
  static const _none = _Trailing('');

  /// The row without the labelled cells.
  final String core;
  final int? coupon, face;
  final CalDate? maturity;
}

const _trailKey =
    r'(?:coupon(?: rate)?|maturity(?: date)?|matures(?: on)?|'
    r'redemption(?: date)?|fv|face value)';
final _trailStartRe = RegExp('\\s(?=$_trailKey\\b)', caseSensitive: false);
final _trailAllRe = RegExp(
  '^(?:\\s*$_trailKey\\s*:?\\s*(?:rs\\.?|inr|₹)?\\s*'
  r"[\w./\-,%]+(?:\s(?!\s*(?:coupon|maturity|matures|redemption|fv|face)\b)"
  r"[A-Za-z]{3}[\w,]*\s\d{2,4})?)+\s*$",
  caseSensitive: false,
);

/// Splits labelled cells off the end of [rest], only where they follow the
/// row's last figure (a name's own "FV RS 1000" stays in the name).
_Trailing _splitTrailing(String rest) {
  for (final m in _trailStartRe.allMatches(rest)) {
    final before = rest.substring(0, m.start).trimRight();
    final after = rest.substring(m.end);
    final last = before.split(' ').last;
    if (_num(last) == null || !_trailAllRe.hasMatch(after)) continue;
    final c = RegExp(
      r'coupon(?: rate)?\s*:?\s*(\d{1,2}(?:\.\d{1,4})?)\s*%?',
      caseSensitive: false,
    ).firstMatch(after);
    final f = RegExp(
      r'\b(?:fv|face value)\s*:?\s*(?:rs\.?|inr|₹)?\s*([\d,]+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(after);
    final md = RegExp(
      r'\b(?:maturity(?: date)?|matures(?: on)?|redemption(?: date)?)\s*:?\s*'
      r'(.+?)(?=\s+(?:coupon|fv|face value)\b|$)',
      caseSensitive: false,
    ).firstMatch(after);
    final cv = c == null ? null : double.tryParse(c[1]!);
    final fv = f == null ? null : _num(f[1]!);
    return _Trailing(
      before,
      coupon: cv != null && cv < 30 ? (cv * 100).round() : null,
      face: fv == null || fv <= 0 ? null : _paise(fv),
      maturity: md == null ? null : _dateIn(md[1]!),
    );
  }
  return _Trailing(rest);
}

bool _needsMore(_Row r, _Header lay) {
  if (lay.layout == _Layout.pipe) {
    return _pipeRowCells('${r.isin} ${r.rest}', lay.cols.length).length <
        lay.cols.length;
  }
  if (lay.layout == _Layout.cols) {
    if (lay.spans != null &&
        r.raw != null &&
        r.joined == 0 &&
        _parseByPosition(r.raw!, r.isin, lay) != null) {
      return false;
    }
    return r.joined < 2 &&
        _parseCols(_splitTrailing(r.rest).core.split(' '), lay.cols) == null;
  }
  final toks = _splitTrailing(r.rest).core.split(' ');
  final tail = _numericTail(toks);
  return switch (lay.layout) {
    // price, value and at least one balance with three decimals
    _Layout.cdsl => tail < 3,
    _Layout.nsdlDebt => tail < (lay.hasFace ? 4 : 3),
    _ => tail < 3,
  };
}

class _Parsed {
  const _Parsed({
    required this.name,
    required this.units,
    required this.value,
    this.price,
    this.face,
    this.coupon,
    this.maturity,
    this.maturityYear,
    this.perpetual = false,
    this.extra = '',
  });
  final String name;

  /// A maturity cell that prints only the year ("2033" under "Maturity").
  final int? maturityYear;

  /// The text of the row's other cells ("Type": "EQUITY SHARES",
  /// "DEBENTURES (NCD) FV 1000 MAT 30-06-2031"): what kind of security it
  /// is, and maybe its face value and maturity.
  final String extra;
  final double units;
  final int value;
  final int? price, face, coupon;
  final CalDate? maturity;

  /// The maturity cell says "Perpetual".
  final bool perpetual;
}

/// A unit word after a count ("12 (grams)", "12 grams", "5 Nos."): no part
/// of the number.
final _unitWordRe = RegExp(
  r'\s*\(?\b(grams?|gms?|gm|g|nos?\.?|units?|bonds?|qty)\b\)?\.?\s*$',
  caseSensitive: false,
);

/// A maturity written with its label inside another cell ("DEBENTURES
/// (NCD) FV 1000 MAT 30-06-2031", "Maturity: 15/03/2029").
CalDate? _labelledMaturity(String s) {
  final m = RegExp(
    r'\b(?:MAT(?:URITY|URES)?|RED(?:EMPTION)?)\b\.?(?:\s*(?:DATE|ON))?\s*:?\s*'
    r'(.{6,20})',
    caseSensitive: false,
  ).firstMatch(s);
  return m == null ? null : _maturityFromName(m[1]!);
}

bool _isPerpetualTok(String t) =>
    RegExp(r'^perpetual$', caseSensitive: false).hasMatch(t);

/// A pipe table row, read by the header's column names.
_Parsed? _parsePipe(_Row row, _Header h) {
  final cells = _pipeRowCells('${row.isin} ${row.rest}', h.cols.length);
  String? cell(_Col c) {
    final i = h.cols.indexOf(c);
    return i < 0 || i >= cells.length ? null : cells[i];
  }

  final units = cell(_Col.units) == null
      ? null
      : _num(cell(_Col.units)!.replaceAll(_unitWordRe, ''));
  final value = cell(_Col.value) == null ? null : _num(cell(_Col.value)!);
  if (units == null || value == null) return null;
  final price = cell(_Col.price) == null ? null : _num(cell(_Col.price)!);
  final face = cell(_Col.face) == null ? null : _num(cell(_Col.face)!);
  // "7.60%": the sign is part of the cell, not of the number.
  final c = cell(_Col.coupon) == null
      ? null
      : _num(cell(_Col.coupon)!.replaceAll(RegExp(r'\s*%$'), ''));
  final mat = cell(_Col.maturity);
  final extra = [
    for (var i = 0; i < h.cols.length && i < cells.length; i++)
      if (h.cols[i] == _Col.other) cells[i],
  ].join(' ');
  return _Parsed(
    name: cell(_Col.name) ?? '',
    units: units,
    value: _paise(value),
    price: price == null ? null : _paise(price),
    face: face == null ? _faceFromName(extra) : _paise(face),
    coupon: c != null && c >= 0 && c < 30 ? (c * 100).round() : null,
    maturity: mat == null ? _labelledMaturity(extra) : _dateIn(mat),
    perpetual: mat != null && _isPerpetualTok(mat),
    extra: extra,
  );
}

/// A row read by its heading's columns, from the right: each column after
/// the name takes one cell (a figure, a "-" for an empty cell, a coupon with
/// its "%", a date, which may be three words, or "Perpetual"); columns
/// before the name take one word each; the name is what is left. Null when
/// a cell does not fit its column or the units or value are missing.
_Parsed? _parseCols(List<String> toks, List<_Col> cols) {
  final ni = cols.indexOf(_Col.name);
  if (ni < 0) return null;
  // Columns before the name (after the ISIN, which is not in toks).
  var lo = 0;
  for (var k = 1; k < ni; k++) {
    if (lo >= toks.length) return null;
    lo++;
  }
  var hi = toks.length;
  bool dash(String t) => RegExp(r'^[-–]+$').hasMatch(t);
  final cells = <_Col, String>{};
  for (var k = cols.length - 1; k > ni; k--) {
    if (hi <= lo) return null;
    final col = cols[k];
    final t = toks[hi - 1];
    if (col == _Col.maturity) {
      if (hi - 3 >= lo &&
          RegExp(r'^\d{1,2} [A-Za-z]{3,9},? \d{4}$')
              .hasMatch(toks.sublist(hi - 3, hi).join(' '))) {
        cells[col] = toks.sublist(hi - 3, hi).join(' ');
        hi -= 3;
        continue;
      }
      if (dash(t) ||
          _isPerpetualTok(t) ||
          RegExp(r'^perp$', caseSensitive: false).hasMatch(t) ||
          _dateIn(t) != null ||
          // A government security's maturity cell may print only its year:
          // "7.18% GOVERNMENT OF INDIA 2033   7.18%   2033   100.00 ...".
          RegExp(r'^(19|20)\d\d$').hasMatch(t)) {
        cells[col] = t;
        hi--;
        continue;
      }
      return null;
    }
    // A bare year where the face value should be is the end of the name
    // ("GOI 7.18% 2037" over an empty face value cell): the cell is empty.
    if (col == _Col.face && RegExp(r'^(19|20)\d\d$').hasMatch(t)) continue;
    // A column the parser does not keep ("Issue Date", "Folio No."): one
    // cell, a date (maybe three words), a figure, a code or "-".
    if (col == _Col.other) {
      if (hi - 3 >= lo &&
          RegExp(r'^\d{1,2} [A-Za-z]{3,9},? \d{4}$')
              .hasMatch(toks.sublist(hi - 3, hi).join(' '))) {
        hi -= 3;
        continue;
      }
      if (dash(t) ||
          _dateIn(t) != null ||
          _num(t) != null ||
          RegExp(r'^[A-Z0-9/\-]{2,}$').hasMatch(t)) {
        hi--;
        continue;
      }
      return null;
    }
    final numeric = col == _Col.coupon
        ? _num(t.replaceAll(RegExp(r'%$'), ''))
        : _num(t);
    if (numeric == null && !dash(t)) return null;
    if (dash(t) && (col == _Col.units || col == _Col.value)) return null;
    cells[col] = t;
    hi--;
  }
  if (hi <= lo) return null;
  // A balance figure left at the end of the name ("... FVRS1000 60.000"):
  // the row has more balance cells than the heading has columns, so the
  // cells were read off by one (#696).
  if (RegExp(r'^[\d,]+\.\d{3}$').hasMatch(toks[hi - 1])) return null;
  double? numOf(_Col c, {bool pct = false}) {
    final v = cells[c];
    if (v == null) return null;
    return _num(pct ? v.replaceAll(RegExp(r'%$'), '') : v);
  }

  final units = numOf(_Col.units);
  final value = numOf(_Col.value);
  if (units == null || value == null) return null;
  final price = numOf(_Col.price);
  final face = numOf(_Col.face);
  final c = numOf(_Col.coupon, pct: true);
  final mat = cells[_Col.maturity];
  final perp =
      mat != null &&
      RegExp(r'^perp(etual)?$', caseSensitive: false).hasMatch(mat);
  final matYear = mat != null && RegExp(r'^(19|20)\d\d$').hasMatch(mat)
      ? int.parse(mat)
      : null;
  return _Parsed(
    name: toks.sublist(lo, hi).join(' '),
    units: units,
    value: _paise(value),
    price: price == null ? null : _paise(price),
    face: face == null || face <= 0 ? null : _paise(face),
    coupon: c != null && c >= 0 && c < 30 ? (c * 100).round() : null,
    maturity: mat == null || perp || matYear != null ? null : _dateIn(mat),
    maturityYear: matYear,
    perpetual: perp,
  );
}

/// CDSL: name, balances (three decimals; the first is the current balance),
/// market price, value.
_Parsed? _parseCdsl(String isin, List<String> toks) {
  if (toks.length < 4) return null;
  final value = _num(toks.last);
  final price = _num(toks[toks.length - 2]);
  if (value == null || price == null) return null;
  var i = toks.length - 2;
  while (i > 0 && RegExp(r'^[\d,]+\.\d{3}$').hasMatch(toks[i - 1])) {
    i--;
  }
  if (i == toks.length - 2) return null;
  final units = _num(toks[i])!;
  return _Parsed(
    name: toks.sublist(0, i).join(' '),
    units: units,
    value: _paise(value),
    price: _paise(price),
  );
}

/// NSDL debt tables: name, [coupon], [maturity date], [face value],
/// quantity, market price, value (the header says which columns there are;
/// a gold bond table has no face value column).
_Parsed? _parseNsdlDebt(String isin, List<String> toks, _Header h) {
  if (toks.length < (h.hasFace ? 5 : 4)) return null;
  final n = toks.length;
  final value = _num(toks[n - 1]);
  final price = _num(toks[n - 2]);
  final qty = _num(toks[n - 3]);
  if (value == null || price == null || qty == null) return null;
  var i = n - 3;
  double? face;
  if (h.hasFace) {
    face = _num(toks[i - 1]);
    if (face == null) return null;
    i--;
  }
  // Empty coupon or maturity cells print as "-".
  bool dash(String t) => RegExp(r'^[-–]+$').hasMatch(t);
  CalDate? maturity;
  int? maturityYear;
  var perpetual = false;
  if (i > 0 && dash(toks[i - 1])) {
    i--;
  } else if (i > 0 && _isDateTok(toks[i - 1])) {
    maturity = _dateIn(toks[i - 1]);
    i--;
  } else if (i > 0 && _isPerpetualTok(toks[i - 1])) {
    perpetual = true;
    i--;
  } else if (i > 1 &&
      RegExp(r'^(19|20)\d\d$').hasMatch(toks[i - 1]) &&
      RegExp(r'^\d{1,2}(\.\d{1,4})?%$').hasMatch(toks[i - 2])) {
    // A year alone in the maturity cell, right after a coupon cell with
    // its "%": "7.18% GOVERNMENT OF INDIA 2033 7.18% 2033 100.00 ...".
    maturityYear = int.parse(toks[i - 1]);
    i--;
  }
  int? coupon;
  if (i > 1 && dash(toks[i - 1])) {
    i--;
  } else if (i > 1) {
    final c = _num(toks[i - 1]);
    if (c != null && c >= 0 && c < 30 && toks[i - 1].contains('.')) {
      coupon = (c * 100).round();
      i--;
    }
  }
  return _Parsed(
    name: toks.sublist(0, i).join(' '),
    units: qty,
    value: _paise(value),
    price: _paise(price),
    face: face == null ? null : _paise(face),
    coupon: coupon,
    maturity: maturity,
    maturityYear: maturityYear,
    perpetual: perpetual,
  );
}

/// NSDL equity / fund / government tables: name, [face value], quantity,
/// price, value. A debt row met here keeps the year that ends its name
/// ("GOI 7.18% 2033 100.00 300 102.15 30,645.00": the header's face value
/// column is 100.00, and 2033 is the name's).
_Parsed? _parseNsdlOther(String isin, List<String> toks, _Header h) {
  if (toks.length < 4) return null;
  final n = toks.length;
  final value = _num(toks[n - 1]);
  final price = _num(toks[n - 2]);
  final qty = _num(toks[n - 3]);
  if (value == null || price == null || qty == null) return null;
  final tail = _numericTail(toks);
  double? face;
  var end = n - 3;
  final yearTok = RegExp(r'^(19|20)\d\d$');
  // Four figures where the first is a bare year: the face value cell is
  // empty and the year is the name's.
  if (h.hasFace && tail >= 4 && !(tail == 4 && yearTok.hasMatch(toks[n - 4]))) {
    face = _num(toks[n - 4]);
    end = n - 4;
  }
  // Numbers left between the name and the figures: a name's year stays
  // ("2033"), any other figure is a column the header did not name.
  while (end > 0 &&
      _num(toks[end - 1]) != null &&
      !yearTok.hasMatch(toks[end - 1])) {
    end--;
  }
  return _Parsed(
    name: toks.sublist(0, end).join(' '),
    units: qty,
    value: _paise(value),
    price: _paise(price),
    face: face == null || face <= 0 ? null : _paise(face),
  );
}

// ---- holdings ----------------------------------------------------------------

/// A perpetual bond has no maturity; this far date lets it be held and
/// valued at its market price.
const perpetualMaturity = CalDate(2099, 12, 31);

/// The holding's details for a bond holding, or null when no maturity can
/// be told at all. When only the year is known, the maturity is taken as
/// 31 December of that year (an estimate the user can correct).
BondMeta? bondMetaFromHolding(DepositoryHolding h) {
  final mat =
      h.maturesOn ??
      (h.maturityYear != null ? CalDate(h.maturityYear!, 12, 31) : null) ??
      (h.perpetual ? perpetualMaturity : null);
  if (mat == null) return null;
  final face = h.faceValueMinor ?? h.marketPriceMinor;
  if (face == null || face <= 0) return null;
  final coupon = h.couponBps ?? 0;
  final type = switch (h.security) {
    DebtSecurity.goldBond => BondType.goldLinked,
    DebtSecurity.government => BondType.government,
    DebtSecurity.corporateBond => BondType.corporate,
  };
  return BondMeta(
    type: type,
    issuer: h.name,
    isin: h.isin,
    faceValueMinor: face,
    units: h.units,
    couponRateBps: coupon,
    couponsPerYear: coupon == 0
        ? 0
        : (h.security == DebtSecurity.corporateBond ? 1 : 2),
    maturesOn: mat,
    marketPriceMinor: h.marketPriceMinor,
    gramsPerUnit: h.security == DebtSecurity.goldBond ? 1 : null,
  );
}

/// One change an import makes: a new bond holding ([existingId] null) or a
/// refresh of the one already held under the same ISIN.
class BondUpsert {
  const BondUpsert({
    required this.existingId,
    required this.name,
    required this.valueMinor,
    required this.meta,
  });
  final String? existingId;
  final String name;
  final int valueMinor;
  final BondMeta meta;
}

class DepositoryImportPlan {
  const DepositoryImportPlan({
    required this.upserts,
    required this.notInStatement,
    required this.unusable,
  });
  final List<BondUpsert> upserts;

  /// Ids of held bonds with an ISIN that this statement does not list
  /// (sold or matured, or held in another account): shown, never deleted.
  final List<String> notInStatement;

  /// ISINs left out because no maturity could be told.
  final List<String> unusable;

  int get creates => upserts.where((u) => u.existingId == null).length;
  int get updates => upserts.length - creates;
}

/// Matches [cas]'s holdings to [existing] bond holdings by ISIN, so importing
/// the same statement twice changes values but never adds a second holding.
/// An update keeps what the user typed (purchase price and date, issue
/// date, coupon frequency) and refreshes units, prices and value.
DepositoryImportPlan planDepositoryImport(
  List<DepositoryHolding> holdings,
  Iterable<ManualHolding> existing,
) {
  final held = <String, ManualHolding>{};
  for (final h in existing) {
    final isin = h.bond?.isin.trim().toUpperCase() ?? '';
    if (isin.isNotEmpty) held.putIfAbsent(isin, () => h);
  }
  final seen = <String>{};
  final upserts = <BondUpsert>[];
  final unusable = <String>[];
  for (final h in holdings) {
    final isin = h.isin.toUpperCase();
    if (!seen.add(isin)) continue;
    final fresh = bondMetaFromHolding(h);
    if (fresh == null) {
      unusable.add(isin);
      continue;
    }
    final old = held[isin];
    final prev = old?.bond;
    final meta = prev == null
        ? fresh
        : BondMeta(
            type: fresh.type,
            issuer: prev.issuer.isNotEmpty ? prev.issuer : fresh.issuer,
            isin: isin,
            faceValueMinor: h.faceValueMinor ?? prev.faceValueMinor,
            units: fresh.units,
            couponRateBps: h.couponBps ?? prev.couponRateBps,
            couponsPerYear: prev.couponsPerYear,
            issuedOn: prev.issuedOn,
            maturesOn: h.maturesOn ?? prev.maturesOn,
            purchasePriceMinor: prev.purchasePriceMinor,
            purchasedOn: prev.purchasedOn,
            marketPriceMinor: fresh.marketPriceMinor ?? prev.marketPriceMinor,
            gramsPerUnit: fresh.gramsPerUnit ?? prev.gramsPerUnit,
          );
    upserts.add(
      BondUpsert(
        existingId: old?.id,
        name: old?.name ?? h.name,
        valueMinor: h.valueMinor,
        meta: meta,
      ),
    );
  }
  return DepositoryImportPlan(
    upserts: upserts,
    notInStatement: [
      for (final e in held.entries)
        if (!seen.contains(e.key)) e.value.id,
    ],
    unusable: unusable,
  );
}
