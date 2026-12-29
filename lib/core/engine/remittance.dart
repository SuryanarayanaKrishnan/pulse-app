/// Money sent home: recognising a remittance and what it really cost.
///
/// A transfer through Al Ansari, Wise, Lulu, a bank's overseas transfer and so
/// on is not spending in the usual sense, and the number that matters is not
/// the AED amount but the rate and fee the person got. This module spots such
/// a line, reads the destination amount, rate and fee when the message carries
/// them, and compares what was paid with a free mid-market rate.
///
/// Honesty rule: a cost figure needs a mid-market rate saved when the transfer
/// was captured. A rate fetched today says nothing about a transfer from last
/// spring, so an old line shows the rate it got and no verdict.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'types.dart';

/// Tags written on a transaction (the `tags` JSON list).
const remittanceTag = 'remittance';

/// `rem_prov:<provider id>`.
const remProviderPrefix = 'rem_prov:';

/// `rem_ccy:<ISO code>`: the currency that arrived.
const remCurrencyPrefix = 'rem_ccy:';

/// `rem_dest:<minor units>`: how much arrived, in [remCurrencyPrefix].
const remDestPrefix = 'rem_dest:';

/// `rem_fee:<fils>`: the fee in AED, when the message said so.
const remFeePrefix = 'rem_fee:';

/// `rem_mid:<aed per unit>`: the mid-market rate saved at capture time.
const remMidPrefix = 'rem_mid:';

/// A place money is sent through.
class RemitProvider {
  const RemitProvider(this.id, this.name, this.kind, this.pattern);
  final String id, name;

  /// exchange | app | bank
  final String kind;

  /// Matched against the upper-cased, punctuation-free line.
  final String pattern;
}

const remitProviders = <RemitProvider>[
  RemitProvider('al_ansari', 'Al Ansari', 'exchange', r'AL ?ANSARI'),
  RemitProvider(
    'wise',
    'Wise',
    'app',
    r'TRANSFERWISE|WISE PAYMENTS?|WISE COM|WISE EUROPE|WISE US|WISE ASIA',
  ),
  RemitProvider(
    'lulu',
    'Lulu Exchange',
    'exchange',
    r'LULU (?:(?:INTL?|INTERNATIONAL)\.? )?(?:EXCHANGE|MONEY|FINANCIAL)|LULUEXCHANGE',
  ),
  RemitProvider('uae_exchange', 'UAE Exchange', 'exchange', r'UAE EXCHANGE'),
  RemitProvider('western_union', 'Western Union', 'exchange', r'WESTERN UNION'),
  RemitProvider('xpress', 'Xpress Money', 'exchange', r'XPRESS MONEY'),
  RemitProvider('remitly', 'Remitly', 'app', r'REMITLY'),
  RemitProvider('taptap', 'Taptap Send', 'app', r'TAPTAP SEND'),
  RemitProvider('rakmoney', 'RAKMoney', 'bank', r'RAK ?MONEY'),
  RemitProvider('instarem', 'Instarem', 'app', r'INSTAREM'),
  RemitProvider('botim', 'Botim Money', 'app', r'BOTIM MONEY'),
  RemitProvider(
    'al_fardan',
    'Al Fardan Exchange',
    'exchange',
    r'AL FARDAN (?:EXCHANGE|MONEY)',
  ),
  RemitProvider('index', 'Index Exchange', 'exchange', r'INDEX EXCHANGE'),
  RemitProvider(
    'joyalukkas',
    'Joyalukkas Exchange',
    'exchange',
    r'JOYALUKKAS EXCHANGE',
  ),
];

/// A bank's own overseas transfer: no provider in the text, but the words say
/// where the money went.
const bankRemitProvider = RemitProvider(
  'bank',
  'Bank transfer',
  'bank',
  r'(?:OUTWARD|OVERSEAS|INTERNATIONAL|FOREIGN) (?:REMITTANCE|TRANSFER|MONEY TRANSFER|PAYMENT)|SWIFT (?:TRANSFER|PAYMENT)|TELEGRAPHIC TRANSFER|TT TO|SEND MONEY ABROAD|REMITTANCE (?:TO|SENT)',
);

/// A transfer the person marked as sent home by hand: no provider known.
const otherRemitProvider = RemitProvider('other', 'Other', 'other', r'(?!)');

/// Every provider an entry can carry.
List<RemitProvider> get allRemitProviders => [
  ...remitProviders,
  bankRemitProvider,
  otherRemitProvider,
];

/// Countries by currency code. Only places people commonly send money to.
const remitCountries = <String, ({String name, String flag})>{
  'INR': (name: 'India', flag: '🇮🇳'),
  'PKR': (name: 'Pakistan', flag: '🇵🇰'),
  'PHP': (name: 'Philippines', flag: '🇵🇭'),
  'BDT': (name: 'Bangladesh', flag: '🇧🇩'),
  'LKR': (name: 'Sri Lanka', flag: '🇱🇰'),
  'NPR': (name: 'Nepal', flag: '🇳🇵'),
  'EGP': (name: 'Egypt', flag: '🇪🇬'),
  'JOD': (name: 'Jordan', flag: '🇯🇴'),
  'IDR': (name: 'Indonesia', flag: '🇮🇩'),
  'KES': (name: 'Kenya', flag: '🇰🇪'),
  'NGN': (name: 'Nigeria', flag: '🇳🇬'),
  'GBP': (name: 'United Kingdom', flag: '🇬🇧'),
  'EUR': (name: 'Europe', flag: '🇪🇺'),
  'USD': (name: 'United States', flag: '🇺🇸'),
  'CAD': (name: 'Canada', flag: '🇨🇦'),
  'AUD': (name: 'Australia', flag: '🇦🇺'),
  'LBP': (name: 'Lebanon', flag: '🇱🇧'),
  'MAD': (name: 'Morocco', flag: '🇲🇦'),
  'ETB': (name: 'Ethiopia', flag: '🇪🇹'),
  'GHS': (name: 'Ghana', flag: '🇬🇭'),
  'THB': (name: 'Thailand', flag: '🇹🇭'),
  'VND': (name: 'Vietnam', flag: '🇻🇳'),
};

/// The currencies the price snapshot should carry so a transfer can be
/// compared with a mid-market rate.
List<String> get remitCurrencies => remitCountries.keys.toList();

String countryName(String ccy) => remitCountries[ccy]?.name ?? ccy;

/// What a captured line says about a remittance.
class RemitHit {
  const RemitHit({
    required this.provider,
    this.currency,
    this.destMinor,
    this.feeMinor,
  });
  final RemitProvider provider;

  /// Destination currency and amount, when the message carries them.
  final String? currency;
  final int? destMinor;

  /// Fee in AED fils, when the message says so.
  final int? feeMinor;

  @override
  String toString() =>
      'RemitHit(${provider.id}, $currency, $destMinor, $feeMinor)';
}

String _norm(String s) => s
    .toUpperCase()
    .replaceAll(RegExp(r'[^A-Z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _ccyAlt = remitCountries.keys.join('|');

/// "INR 27,500.00", "27,500 INR", "PHP27500".
final _destAmount = RegExp(
  '(?:(?<![A-Z])($_ccyAlt)\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)'
  '|([0-9][0-9,]*(?:\\.[0-9]+)?)\\s*($_ccyAlt)(?![A-Z]))',
  caseSensitive: false,
);

final _feeAmount = RegExp(
  r'(?:FEES?|CHARGES?|COMMISSION)\s*(?:OF|:|-|=|IS)?\s*(?:AED|DHS?|DIRHAMS?)?\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
  caseSensitive: false,
);

final _rateStated = RegExp(
  r'(?:EXCHANGE\s+)?RATE\s*(?:OF|:|-|=|IS|@)?\s*(?:AED\s*1\s*=\s*)?(?:[A-Z]{3}\s*)?([0-9]+(?:\.[0-9]+)?)',
  caseSensitive: false,
);

/// Looks at one captured debit. Null when it is not a remittance.
///
/// [merchant] is the merchant as captured; [text] the full message when the
/// caller has it. [amountMinor] is the AED paid, used to turn a stated rate
/// into a destination amount.
RemitHit? classifyRemittance({
  required String? merchant,
  required String? text,
  required Direction direction,
  String currency = 'AED',
  int? amountMinor,
}) {
  if (direction != Direction.debit || currency != 'AED') return null;
  final body = '${merchant ?? ''} ${text ?? ''}'.trim();
  if (body.isEmpty) return null;
  final up = _norm(body);

  RemitProvider? hit;
  // The merchant is the strongest signal: look there first.
  final m = _norm(merchant ?? '');
  for (final p in remitProviders) {
    if (m.isNotEmpty && _word(p.pattern).hasMatch(m)) {
      hit = p;
      break;
    }
  }
  if (hit == null) {
    for (final p in [...remitProviders, bankRemitProvider]) {
      if (p.id == 'wise') continue; // too common a word in free text
      if (_word(p.pattern).hasMatch(up)) {
        hit = p;
        break;
      }
    }
  }
  // "Wise" alone only counts as the whole merchant.
  if (hit == null && m == 'WISE') hit = remitProviders[1];
  if (hit == null) return null;

  String? ccy;
  int? dest;
  final d = _destAmount.firstMatch(body);
  if (d != null) {
    ccy = (d[1] ?? d[4])!.toUpperCase();
    dest = parseMinorUnits(d[2] ?? d[3]!);
  }
  // A destination currency named without an amount ("to INR account").
  ccy ??= RegExp('(?<![A-Za-z])($_ccyAlt)(?![A-Za-z])')
      .firstMatch(body.toUpperCase())
      ?.group(1);
  int? fee;
  final f = _feeAmount.firstMatch(body);
  if (f != null) fee = parseMinorUnits(f[1]!);

  // A stated rate with no destination amount: amount sent minus the fee, times
  // the rate. Only when it reads as a rate (not a fee or a date).
  if (dest == null && amountMinor != null) {
    final r = _rateStated.firstMatch(body);
    final rate = r == null ? null : double.tryParse(r[1]!);
    if (rate != null && rate > 0 && ccy != null) {
      final sent = amountMinor - (fee ?? 0);
      if (sent > 0) dest = roundHalfEven(sent * rate);
    }
  }
  return RemitHit(provider: hit, currency: ccy, destMinor: dest, feeMinor: fee);
}

RegExp _word(String p) => RegExp('(?:^| )(?:$p)(?: |\$)');

/// One transfer as the tracker sees it.
class RemitEntry {
  const RemitEntry({
    required this.id,
    required this.date,
    required this.aedMinor,
    required this.providerId,
    this.currency,
    this.destMinor,
    this.feeMinor,
    this.midAedPerUnit,
  });
  final String id;
  final DateTime date;

  /// Everything that left the account, in fils (fee included).
  final int aedMinor;
  final String providerId;
  final String? currency;
  final int? destMinor;
  final int? feeMinor;

  /// Mid-market AED per one unit of [currency], saved when it was captured.
  final double? midAedPerUnit;

  RemitProvider get provider => allRemitProviders.firstWhere(
    (p) => p.id == providerId,
    orElse: () => otherRemitProvider,
  );

  /// What the person got per AED, all in (fee included in what was paid).
  double? get effectiveRate =>
      currency == null || destMinor == null || aedMinor <= 0
      ? null
      : (destMinor! / 100) / (aedMinor / 100);

  RemitCost? get cost => remitCost(this);
}

/// What a transfer cost against the mid-market rate saved when it was made.
class RemitCost {
  const RemitCost({
    required this.feeMinor,
    required this.spreadMinor,
    required this.totalMinor,
    required this.pct,
    required this.midRate,
    required this.effectiveRate,
  });

  /// The stated fee (zero when none was stated).
  final int feeMinor;

  /// The margin hidden in the rate, after the fee.
  final int spreadMinor;
  final int totalMinor;

  /// Total cost as a share of what was paid.
  final double pct;

  /// Units of destination currency per AED at mid-market, and what was got.
  final double midRate, effectiveRate;
}

/// Null when the destination amount or the saved mid-market rate is missing.
RemitCost? remitCost(RemitEntry e) {
  final mid = e.midAedPerUnit;
  final dest = e.destMinor;
  if (e.currency == null || dest == null || mid == null || mid <= 0) {
    return null;
  }
  if (e.aedMinor <= 0) return null;
  final fairAed = (dest / 100) * mid; // AED the destination amount is worth
  final total = e.aedMinor - fairAed * 100;
  final totalMinor = roundHalfEven(total);
  final fee = (e.feeMinor ?? 0).clamp(0, totalMinor < 0 ? 0 : totalMinor);
  return RemitCost(
    feeMinor: fee,
    spreadMinor: totalMinor - fee,
    totalMinor: totalMinor,
    pct: totalMinor / e.aedMinor * 100,
    midRate: 1 / mid,
    effectiveRate: e.effectiveRate!,
  );
}

class RemitGroup {
  const RemitGroup(this.key, this.aedMinor, this.count);
  final String key;
  final int aedMinor, count;
}

class RemitSummary {
  const RemitSummary({
    required this.year,
    required this.totalMinor,
    required this.count,
    required this.feesMinor,
    required this.lostMinor,
    required this.analysedMinor,
    required this.byCountry,
    required this.byProvider,
    required this.byMonth,
    required this.providerCost,
  });
  final int year;
  final int totalMinor, count;

  /// Stated fees, and fees plus rate margin, over the transfers that could be
  /// compared with a mid-market rate.
  final int feesMinor, lostMinor;

  /// What those comparable transfers add up to, for the average cost.
  final int analysedMinor;

  /// Biggest first. Country key is the currency code, or `?` when unknown.
  final List<RemitGroup> byCountry, byProvider;

  /// Index 0..11 -> fils sent that month.
  final List<int> byMonth;

  /// Average cost % per provider over comparable transfers, cheapest first.
  final List<({String providerId, double pct, int count})> providerCost;

  double? get avgCostPct =>
      analysedMinor == 0 ? null : lostMinor / analysedMinor * 100;
}

/// Totals for calendar [year], per country, provider and month.
RemitSummary summarise(Iterable<RemitEntry> entries, int year) {
  final mine = [
    for (final e in entries)
      if (e.date.year == year) e,
  ];
  final country = <String, (int, int)>{};
  final prov = <String, (int, int)>{};
  final months = List<int>.filled(12, 0);
  final cost = <String, (double, int)>{};
  var total = 0, fees = 0, lost = 0, analysed = 0;
  for (final e in mine) {
    total += e.aedMinor;
    months[e.date.month - 1] += e.aedMinor;
    final ck = e.currency ?? '?';
    final c = country[ck] ?? (0, 0);
    country[ck] = (c.$1 + e.aedMinor, c.$2 + 1);
    final p = prov[e.providerId] ?? (0, 0);
    prov[e.providerId] = (p.$1 + e.aedMinor, p.$2 + 1);
    final k = e.cost;
    if (k != null) {
      fees += k.feeMinor;
      lost += k.totalMinor;
      analysed += e.aedMinor;
      final pc = cost[e.providerId] ?? (0, 0);
      cost[e.providerId] = (pc.$1 + k.pct, pc.$2 + 1);
    }
  }
  List<RemitGroup> groups(Map<String, (int, int)> m) => stableSorted([
    for (final x in m.entries) RemitGroup(x.key, x.value.$1, x.value.$2),
  ], (a, b) => b.aedMinor.compareTo(a.aedMinor));
  return RemitSummary(
    year: year,
    totalMinor: total,
    count: mine.length,
    feesMinor: fees,
    lostMinor: lost,
    analysedMinor: analysed,
    byCountry: groups(country),
    byProvider: groups(prov),
    byMonth: months,
    providerCost: stableSorted([
      for (final x in cost.entries)
        (providerId: x.key, pct: x.value.$1 / x.value.$2, count: x.value.$2),
    ], (a, b) => a.pct.compareTo(b.pct)),
  );
}

/// Years that have at least one transfer, newest first.
List<int> remitYears(Iterable<RemitEntry> entries) =>
    ({for (final e in entries) e.date.year}.toList()
      ..sort((a, b) => b.compareTo(a)));
