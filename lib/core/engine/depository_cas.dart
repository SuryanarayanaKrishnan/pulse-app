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
/// A security name wrapped onto the next line is joined back. The coupon and
/// maturity come from their columns, else from the security name ("10.50%",
/// "30JUN2028"). Values are the market values printed for the statement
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
  r'\b(\d{1,2})[- ]?([A-Za-z]{3})[A-Za-z]*[- ]?(\d{4}|\d{2})\b',
);

CalDate? _dateIn(String s) {
  final n = _dateNumRe.firstMatch(s);
  final w = _dateWordRe.firstMatch(s);
  CalDate? fromN() => n == null
      ? null
      : _mk(int.parse(n[3]!), int.parse(n[2]!), int.parse(n[1]!));
  CalDate? fromW() {
    if (w == null) return null;
    final mo = _months[w[2]!.toLowerCase()];
    return mo == null ? null : _mk(int.parse(w[3]!), mo, int.parse(w[1]!));
  }

  if (n != null && (w == null || n.start <= w.start)) return fromN() ?? fromW();
  return fromW() ?? fromN();
}

bool _isDateTok(String t) =>
    RegExp(r'^\d{1,2}[-/.]\d{1,2}[-/.]\d{4}$').hasMatch(t) ||
    RegExp(r'^\d{1,2}-[A-Za-z]{3}-\d{2,4}$').hasMatch(t);

// ---- classification ------------------------------------------------------------

final _isinRe = RegExp(r'^(IN[A-Z0-9]{10})\b');

enum _Section { equity, debtCorporate, government, gold, funds, other, none }

_Section? _sectionOf(String line) {
  final l = line.trim().toLowerCase();
  if (RegExp(r'^equities\b|^equity shares\b|^preference shares\b')
      .hasMatch(l)) {
    return _Section.equity;
  }
  if (RegExp(
    r'^(corporate bonds|debentures|bonds|non convertible debentures)\b',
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
  if (RegExp(r'^(nsdl|cdsl) demat account$').hasMatch(l)) return _Section.none;
  return null;
}

final _goldRe = RegExp(r'\bSGB\b|SOVEREIGN GOLD', caseSensitive: false);
final _bondWordRe = RegExp(
  r'\bNCDs?\b|DEBENTURE|\bBONDS?\b|\bBD\b|\bDEB\b|\bSEC RED\b|%|'
  r'\bPERPETUAL\b|\bTAX FREE\b',
  caseSensitive: false,
);

/// What a row is: a debt security this parser keeps, or why it is skipped.
(DebtSecurity?, bool fund) _classify(String isin, String name, _Section s) {
  if (isin.startsWith('INF') || s == _Section.funds) return (null, true);
  if (_goldRe.hasMatch(name) || s == _Section.gold) {
    return (DebtSecurity.goldBond, false);
  }
  if (RegExp(r'^IN\d').hasMatch(isin) || s == _Section.government) {
    return (DebtSecurity.government, false);
  }
  if (s == _Section.debtCorporate) return (DebtSecurity.corporateBond, false);
  if (s == _Section.equity || s == _Section.other) return (null, false);
  return _bondWordRe.hasMatch(name)
      ? (DebtSecurity.corporateBond, false)
      : (null, false);
}

// ---- rows ------------------------------------------------------------------------

enum _Layout { nsdlDebt, nsdlOther, cdsl, unknown }

_Layout? _layoutOf(String line) {
  if (!line.startsWith('ISIN') && !line.contains(' ISIN ')) return null;
  if (line.contains('Current Bal')) return _Layout.cdsl;
  if (line.contains('Coupon') || line.contains('Maturity')) {
    return _Layout.nsdlDebt;
  }
  return _Layout.nsdlOther;
}

final _pageNoiseRe = RegExp(
  r'^(page \d+ of \d+|sub ?total\b|total\b|portfolio value\b|grand total\b)',
  caseSensitive: false,
);

class _Row {
  _Row(this.isin, this.rest);
  final String isin;
  String rest;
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
  final m = RegExp(r'(\d{1,2}(?:\.\d{1,3})?)\s*%').firstMatch(name);
  if (m == null) return null;
  return (double.parse(m[1]!) * 100).round();
}

int? _faceFromName(String name) {
  final m = RegExp(
    r'\bFV\s*(?:RS\.?|INR|₹|`)?\s*([\d,]+(?:\.\d+)?)',
    caseSensitive: false,
  ).firstMatch(name);
  final v = m == null ? null : _num(m[1]!);
  return v == null ? null : _paise(v);
}

String _cleanName(String name) => name
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'\s*-\s*$'), '')
    .trim();

/// Parses [text], the extracted text of an NSDL or CDSL CAS.
DepositoryCas parseDepositoryCas(String text) {
  final lines = [
    for (final l in text.split(RegExp(r'\r?\n')))
      if (l.replaceAll(RegExp(r'\s+'), ' ').trim() case final t
          when t.isNotEmpty)
        t,
  ];

  final head = lines.take(12).join('\n');
  final depository =
      RegExp(r'\bNSDL\b').hasMatch(head) &&
          !RegExp(r'Central Depository').hasMatch(head)
      ? Depository.nsdl
      : RegExp(r'\bCDSL\b|Central Depository').hasMatch(head)
      ? Depository.cdsl
      : Depository.unknown;

  CalDate? asOn, periodEnd;
  for (final l in lines) {
    final a = RegExp(
      r'HOLDING STATEMENT AS ON\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(l);
    if (a != null) asOn ??= _dateIn(a[1]!);
    final p = RegExp(
      r'period from\s+\S+\s+to\s+(\S+)',
      caseSensitive: false,
    ).firstMatch(l);
    if (p != null) periodEnd ??= _dateIn(p[1]!);
  }

  var section = _Section.none;
  var layout = _Layout.unknown;
  final rows = <(_Row, _Section, _Layout)>[];
  _Row? open;
  _Section openSection = section;
  _Layout openLayout = layout;

  void close() {
    if (open != null) rows.add((open!, openSection, openLayout));
    open = null;
  }

  for (final line in lines) {
    final s = _sectionOf(line);
    if (s != null) {
      close();
      section = s;
      continue;
    }
    final lay = _layoutOf(line);
    if (lay != null) {
      close();
      layout = lay;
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
    if (isin != null && layout != _Layout.unknown) {
      close();
      open = _Row(isin[1]!, line.substring(isin.end).trim());
      openSection = section;
      openLayout = layout;
      continue;
    }
    // A wrapped security name: join it to the open row until the row's
    // numbers have all arrived.
    if (open != null && _needsMore(open!, openLayout)) {
      open!.rest = '${open!.rest} $line';
      continue;
    }
    close();
  }
  close();

  final byIsin = <String, DepositoryHolding>{};
  final order = <String>[];
  var equities = 0, funds = 0;
  final warnings = <String>[];

  for (final (row, sec, lay) in rows) {
    final toks = row.rest.split(' ');
    final parsed = switch (lay) {
      _Layout.cdsl => _parseCdsl(row.isin, toks),
      _Layout.nsdlDebt => _parseNsdlDebt(row.isin, toks),
      _ => _parseNsdlOther(row.isin, toks),
    };
    final name = parsed?.name ?? row.rest;
    final (kind, isFund) = _classify(row.isin, name, sec);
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
    final coupon =
        parsed.coupon ??
        _couponFromName(name) ??
        (RegExp(
              r'T-?BILL|ZERO COUPON|\bZCB\b',
              caseSensitive: false,
            ).hasMatch(name)
            ? 0
            : null);
    final maturity = parsed.maturity ?? _dateIn(_afterCoupon(name));
    int? year;
    if (maturity == null && kind == DebtSecurity.government) {
      final y = RegExp(r'%\s*(20\d\d)\b').firstMatch(name);
      if (y != null) year = int.parse(y[1]!);
    }
    if (maturity == null && kind == DebtSecurity.goldBond) {
      // A gold bond runs eight years from issue; the series names the
      // financial year it was issued in ("SR IV 2019-20").
      final fy = RegExp(r'\b(20\d\d)-(\d\d)\b').firstMatch(name);
      if (fy != null) year = int.parse(fy[1]!) + 8;
    }
    final face =
        parsed.face ??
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
      perpetual: RegExp(r'PERPETUAL', caseSensitive: false).hasMatch(name),
      marketPriceMinor: parsed.price,
    );
    final prev = byIsin[h.isin];
    if (prev == null) order.add(h.isin);
    byIsin[h.isin] = prev == null ? h : prev.mergedWith(h);
  }

  return DepositoryCas(
    depository: depository,
    statementDate: asOn ?? periodEnd,
    holdings: [for (final i in order) byIsin[i]!],
    skippedEquities: equities,
    skippedFunds: funds,
    warnings: warnings,
  );
}

/// The part of a name after its coupon ("10.50% 30JUN2028"), so an issue
/// year or series is not read as the maturity.
String _afterCoupon(String name) {
  final m = RegExp(r'\d\s*%').firstMatch(name);
  return m == null ? name : name.substring(m.end);
}

bool _needsMore(_Row r, _Layout lay) {
  final toks = r.rest.split(' ');
  final tail = _numericTail(toks);
  return switch (lay) {
    // price, value and at least one balance with three decimals
    _Layout.cdsl => tail < 3,
    _Layout.nsdlDebt => tail < 4,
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
  });
  final String name;
  final double units;
  final int value;
  final int? price, face, coupon;
  final CalDate? maturity;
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

/// NSDL debt tables: name, [coupon], [maturity date], face value, quantity,
/// market price, value.
_Parsed? _parseNsdlDebt(String isin, List<String> toks) {
  if (toks.length < 5) return null;
  final n = toks.length;
  final value = _num(toks[n - 1]);
  final price = _num(toks[n - 2]);
  final qty = _num(toks[n - 3]);
  final face = _num(toks[n - 4]);
  if (value == null || price == null || qty == null || face == null) {
    return null;
  }
  var i = n - 4;
  // Empty coupon or maturity cells print as "-".
  bool dash(String t) => RegExp(r'^[-–]+$').hasMatch(t);
  CalDate? maturity;
  if (i > 0 && dash(toks[i - 1])) {
    i--;
  } else if (i > 0 && _isDateTok(toks[i - 1])) {
    maturity = _dateIn(toks[i - 1]);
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
    face: _paise(face),
    coupon: coupon,
    maturity: maturity,
  );
}

/// NSDL equity / fund tables: only the name matters (the row is skipped),
/// but a debt row met here is read as name, quantity, price, value.
_Parsed? _parseNsdlOther(String isin, List<String> toks) {
  if (toks.length < 4) return null;
  final n = toks.length;
  final value = _num(toks[n - 1]);
  final price = _num(toks[n - 2]);
  final qty = _num(toks[n - 3]);
  if (value == null || price == null || qty == null) return null;
  final tail = _numericTail(toks);
  return _Parsed(
    name: toks.sublist(0, n - tail).join(' '),
    units: qty,
    value: _paise(value),
    price: _paise(price),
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
