/// Net worth calculation. Pure functions over lightweight inputs. Port of
/// `app/services/networth.py`.
library;

import 'types.dart';

class AssetInput {
  const AssetInput(
    this.kind,
    this.currency,
    this.manualValueMinor, [
    this.costBasisMinor,
  ]);
  final String kind, currency;
  final int? manualValueMinor, costBasisMinor;

  /// Current value; falls back to cost basis when never revalued, else zero.
  int get valueMinor => manualValueMinor ?? costBasisMinor ?? 0;
}

class LiabilityInput {
  const LiabilityInput(this.kind, this.currency, this.outstandingMinor);
  final String kind, currency;
  final int outstandingMinor;
}

class NetWorthResult {
  NetWorthResult(this.baseCurrency);
  final String baseCurrency;
  int totalAssetsMinor = 0, totalLiabilitiesMinor = 0;
  Map<String, int> assetsByKind = {}, liabilitiesByKind = {};

  /// Currencies with no FX rate: excluded from totals and reported here,
  /// never silently dropped.
  List<String> unconvertedCurrencies = [];
  int get netWorthMinor => totalAssetsMinor - totalLiabilitiesMinor;
}

/// The largest amount a converted value is held to, in minor units: far
/// above any real holding (about AED 10 quadrillion) and well inside int64,
/// so totals of many such values cannot wrap around.
const maxConvertedMinor = 1000000000000000000;

/// [amountMinor] in another currency at [rate], rounded half to even. The
/// product is first rounded to 6 decimals to drop binary noise (so 0.5
/// ties land as ties), done in doubles: scaling an int by 1e6 overflowed
/// int64 past about AED 92 billion (#610). Same-currency amounts are exact.
int convertMinor(int amountMinor, double rate) {
  if (rate == 1.0) return amountMinor;
  final x = amountMinor * rate;
  if (!x.isFinite) return x.isNegative ? -maxConvertedMinor : maxConvertedMinor;
  // Past 1e9 a double has no room for 6 decimals; it is already whole-ish.
  final cleaned = x.abs() < 1e9 ? (x * 1e6).roundToDouble() / 1e6 : x;
  final c = cleaned.clamp(
    -maxConvertedMinor.toDouble(),
    maxConvertedMinor.toDouble(),
  );
  return roundHalfEven(c);
}

/// [fxRates] maps currency -> units of base currency per 1 unit of it.
NetWorthResult computeNetWorth(
  Iterable<AssetInput> assets,
  Iterable<LiabilityInput> liabilities, {
  String baseCurrency = 'AED',
  Map<String, double> fxRates = const {},
}) {
  final rates = {baseCurrency: 1.0, ...fxRates};
  final res = NetWorthResult(baseCurrency);
  final missing = <String>{};
  final aKind = <String, int>{}, lKind = <String, int>{};
  for (final a in assets) {
    final r = rates[a.currency];
    if (r == null) {
      missing.add(a.currency);
      continue;
    }
    aKind[a.kind] = (aKind[a.kind] ?? 0) + convertMinor(a.valueMinor, r);
  }
  for (final l in liabilities) {
    final r = rates[l.currency];
    if (r == null) {
      missing.add(l.currency);
      continue;
    }
    lKind[l.kind] = (lKind[l.kind] ?? 0) + convertMinor(l.outstandingMinor, r);
  }
  res.assetsByKind = aKind;
  res.liabilitiesByKind = lKind;
  res.totalAssetsMinor = aKind.values.fold(0, (a, b) => a + b);
  res.totalLiabilitiesMinor = lKind.values.fold(0, (a, b) => a + b);
  res.unconvertedCurrencies = missing.toList()..sort();
  return res;
}
