/// Typed details for manual holdings that are valued by a rule rather than a
/// typed number: cars (depreciation), fixed deposits (interest), bonds
/// (coupons) and retirement accounts (balance plus contributions). They ride
/// in the `assets.meta` JSON column, versioned with a `v` key so an older or
/// newer app can still read them. Money is integer minor units in the
/// holding's own currency.
library;

import '../dates.dart';

CalDate? _date(Object? v) {
  if (v is! String || v.isEmpty) return null;
  try {
    return CalDate.parse(v);
  } catch (_) {
    return null;
  }
}

int? _int(Object? v) => v is int ? v : (v is num ? v.round() : null);
double? _double(Object? v) => v is num ? v.toDouble() : null;
String _str(Object? v) => v is String ? v : '';
String? _id(Object? v) => v is String && v.isNotEmpty ? v : null;

T _enum<T extends Enum>(List<T> values, Object? wire, T fallback) =>
    values.where((e) => e.name == wire).firstOrNull ?? fallback;

Map<String, Object?> _clean(Map<String, Object?> m) => {
  for (final e in m.entries)
    if (e.value != null && e.value != '') e.key: e.value,
};

/// How a car's value falls over time.
enum DepreciationModel {
  /// A fixed share of the value lost each year (the default).
  decliningBalance,

  /// India's motor-insurance depreciation table (insured declared value).
  indiaIdv,

  /// No curve: the value the user typed, until they change it.
  manual,
}

class VehicleMeta {
  const VehicleMeta({
    this.make = '',
    this.model = '',
    this.year,
    required this.purchasePriceMinor,
    required this.purchasedOn,
    this.depreciation = DepreciationModel.decliningBalance,
    this.yearlyRatePct = 15,
    this.anchorValueMinor,
    this.anchorOn,
    this.registration = '',
    this.loanId,
    this.policyId,
  });

  final String make, model;
  final int? year;
  final int purchasePriceMinor;
  final CalDate purchasedOn;
  final DepreciationModel depreciation;

  /// For [DepreciationModel.decliningBalance]; an estimate the user can
  /// change.
  final double yearlyRatePct;

  /// "Set today's value": the curve restarts from this value on [anchorOn].
  final int? anchorValueMinor;
  final CalDate? anchorOn;

  /// Plate number, kept on the device for the user's own reference.
  final String registration;

  /// The car loan (a liability id) and motor policy linked to this car.
  final String? loanId, policyId;

  static const kind = 'vehicle';

  Map<String, Object?> toJson() => _clean({
    'v': 1,
    'make': make,
    'model': model,
    'year': year,
    'purchasePriceMinor': purchasePriceMinor,
    'purchasedOn': purchasedOn.toIso(),
    'depreciation': depreciation.name,
    'yearlyRatePct': yearlyRatePct,
    'anchorValueMinor': anchorValueMinor,
    'anchorOn': anchorOn?.toIso(),
    'registration': registration,
    'loanId': loanId,
    'policyId': policyId,
  });

  static VehicleMeta? fromJson(Map<String, Object?> j) {
    final price = _int(j['purchasePriceMinor']);
    final on = _date(j['purchasedOn']);
    if (price == null || on == null) return null;
    return VehicleMeta(
      make: _str(j['make']),
      model: _str(j['model']),
      year: _int(j['year']),
      purchasePriceMinor: price,
      purchasedOn: on,
      depreciation: _enum(
        DepreciationModel.values,
        j['depreciation'],
        DepreciationModel.decliningBalance,
      ),
      yearlyRatePct: _double(j['yearlyRatePct']) ?? 15,
      anchorValueMinor: _int(j['anchorValueMinor']),
      anchorOn: _date(j['anchorOn']),
      registration: _str(j['registration']),
      loanId: _id(j['loanId']),
      policyId: _id(j['policyId']),
    );
  }
}

/// How often interest is added to a deposit.
enum Compounding { monthly, quarterly, halfYearly, yearly, atMaturity }

/// Whether interest stays in the deposit or is paid out as it comes.
enum DepositPayout { cumulative, periodic }

class DepositMeta {
  const DepositMeta({
    this.bank = '',
    required this.principalMinor,
    required this.rateBps,
    required this.startOn,
    required this.maturesOn,
    this.compounding = Compounding.quarterly,
    this.payout = DepositPayout.cumulative,
    this.autoRenew = false,
    this.documentId,
  });

  final String bank;
  final int principalMinor;

  /// Yearly rate in basis points (7.25% is 725).
  final int rateBps;
  final CalDate startOn, maturesOn;
  final Compounding compounding;
  final DepositPayout payout;
  final bool autoRenew;

  /// The FD certificate in Papers, when there is one.
  final String? documentId;

  static const kind = 'fd';

  Map<String, Object?> toJson() => _clean({
    'v': 1,
    'bank': bank,
    'principalMinor': principalMinor,
    'rateBps': rateBps,
    'startOn': startOn.toIso(),
    'maturesOn': maturesOn.toIso(),
    'compounding': compounding.name,
    'payout': payout.name,
    'autoRenew': autoRenew ? true : null,
    'documentId': documentId,
  });

  static DepositMeta? fromJson(Map<String, Object?> j) {
    final p = _int(j['principalMinor']);
    final r = _int(j['rateBps']);
    final s = _date(j['startOn']);
    final m = _date(j['maturesOn']);
    if (p == null || r == null || s == null || m == null) return null;
    return DepositMeta(
      bank: _str(j['bank']),
      principalMinor: p,
      rateBps: r,
      startOn: s,
      maturesOn: m,
      compounding: _enum(
        Compounding.values,
        j['compounding'],
        Compounding.quarterly,
      ),
      payout: _enum(
        DepositPayout.values,
        j['payout'],
        DepositPayout.cumulative,
      ),
      autoRenew: j['autoRenew'] == true,
      documentId: _id(j['documentId']),
    );
  }
}

enum BondType { corporate, sukuk, government, goldLinked }

class BondMeta {
  const BondMeta({
    this.type = BondType.corporate,
    this.issuer = '',
    this.isin = '',
    required this.faceValueMinor,
    required this.units,
    required this.couponRateBps,
    this.couponsPerYear = 1,
    this.issuedOn,
    required this.maturesOn,
    this.purchasePriceMinor,
    this.purchasedOn,
    this.marketPriceMinor,
    this.gramsPerUnit,
  });

  final BondType type;
  final String issuer, isin;

  /// Face value of one unit.
  final int faceValueMinor;
  final double units;
  final int couponRateBps;

  /// 0 for a zero-coupon bond.
  final int couponsPerYear;
  final CalDate? issuedOn;
  final CalDate maturesOn;

  /// Price paid per unit, and when.
  final int? purchasePriceMinor;
  final CalDate? purchasedOn;

  /// Latest market price per unit, when the user enters one.
  final int? marketPriceMinor;

  /// Gold-linked bonds: grams of gold one unit stands for.
  final double? gramsPerUnit;

  static const kind = 'bond';

  Map<String, Object?> toJson() => _clean({
    'v': 1,
    'type': type.name,
    'issuer': issuer,
    'isin': isin,
    'faceValueMinor': faceValueMinor,
    'units': units,
    'couponRateBps': couponRateBps,
    'couponsPerYear': couponsPerYear,
    'issuedOn': issuedOn?.toIso(),
    'maturesOn': maturesOn.toIso(),
    'purchasePriceMinor': purchasePriceMinor,
    'purchasedOn': purchasedOn?.toIso(),
    'marketPriceMinor': marketPriceMinor,
    'gramsPerUnit': gramsPerUnit,
  });

  static BondMeta? fromJson(Map<String, Object?> j) {
    final face = _int(j['faceValueMinor']);
    final units = _double(j['units']);
    final m = _date(j['maturesOn']);
    if (face == null || units == null || m == null) return null;
    return BondMeta(
      type: _enum(BondType.values, j['type'], BondType.corporate),
      issuer: _str(j['issuer']),
      isin: _str(j['isin']),
      faceValueMinor: face,
      units: units,
      couponRateBps: _int(j['couponRateBps']) ?? 0,
      couponsPerYear: _int(j['couponsPerYear']) ?? 1,
      issuedOn: _date(j['issuedOn']),
      maturesOn: m,
      purchasePriceMinor: _int(j['purchasePriceMinor']),
      purchasedOn: _date(j['purchasedOn']),
      marketPriceMinor: _int(j['marketPriceMinor']),
      gramsPerUnit: _double(j['gramsPerUnit']),
    );
  }
}

enum RetirementScheme { ppf, epf, nps, ssy, gratuity, other }

class RetirementMeta {
  const RetirementMeta({
    required this.scheme,
    this.provider = '',
    this.openedOn,
    required this.balanceMinor,
    required this.balanceOn,
    this.yearlyContributionMinor,
    this.rateBps,
    this.rateOn,
    this.maturesOn,
    this.details = const {},
  });

  final RetirementScheme scheme;
  final String provider;
  final CalDate? openedOn;

  /// Balance from the latest statement, as of [balanceOn].
  final int balanceMinor;
  final CalDate balanceOn;
  final int? yearlyContributionMinor;

  /// The published rate the user entered, and the date it was published, so
  /// an old rate reads as old.
  final int? rateBps;
  final CalDate? rateOn;
  final CalDate? maturesOn;

  /// Scheme-specific inputs (gratuity: joining date, basic salary...).
  final Map<String, Object?> details;

  static const kind = 'retirement';

  Map<String, Object?> toJson() => _clean({
    'v': 1,
    'scheme': scheme.name,
    'provider': provider,
    'openedOn': openedOn?.toIso(),
    'balanceMinor': balanceMinor,
    'balanceOn': balanceOn.toIso(),
    'yearlyContributionMinor': yearlyContributionMinor,
    'rateBps': rateBps,
    'rateOn': rateOn?.toIso(),
    'maturesOn': maturesOn?.toIso(),
    'details': details.isEmpty ? null : details,
  });

  static RetirementMeta? fromJson(Map<String, Object?> j) {
    final b = _int(j['balanceMinor']);
    final on = _date(j['balanceOn']);
    if (b == null || on == null) return null;
    final d = j['details'];
    return RetirementMeta(
      scheme: _enum(
        RetirementScheme.values,
        j['scheme'],
        RetirementScheme.other,
      ),
      provider: _str(j['provider']),
      openedOn: _date(j['openedOn']),
      balanceMinor: b,
      balanceOn: on,
      yearlyContributionMinor: _int(j['yearlyContributionMinor']),
      rateBps: _int(j['rateBps']),
      rateOn: _date(j['rateOn']),
      maturesOn: _date(j['maturesOn']),
      details: d is Map ? d.cast<String, Object?>() : const {},
    );
  }
}

/// One manual holding row as the wealth features see it.
class ManualHolding {
  const ManualHolding({
    required this.id,
    required this.kind,
    required this.name,
    this.currency = 'AED',
    this.valueMinor,
    this.meta = const {},
    this.owner = 'me',
    this.isPrivate = false,
  });

  final String id;

  /// The `assets.kind` wire value: vehicle | fd | bond | retirement | ...
  final String kind;
  final String name;
  final String currency;

  /// The typed value, or the last computed one for rule-valued holdings.
  final int? valueMinor;
  final Map<String, Object?> meta;
  final String owner;
  final bool isPrivate;

  VehicleMeta? get vehicle =>
      kind == VehicleMeta.kind ? VehicleMeta.fromJson(meta) : null;
  DepositMeta? get deposit =>
      kind == DepositMeta.kind ? DepositMeta.fromJson(meta) : null;
  BondMeta? get bond => kind == BondMeta.kind ? BondMeta.fromJson(meta) : null;
  RetirementMeta? get retirement =>
      kind == RetirementMeta.kind ? RetirementMeta.fromJson(meta) : null;

  ManualHolding copyWith({
    String? name,
    String? currency,
    int? valueMinor,
    Map<String, Object?>? meta,
  }) => ManualHolding(
    id: id,
    kind: kind,
    name: name ?? this.name,
    currency: currency ?? this.currency,
    valueMinor: valueMinor ?? this.valueMinor,
    meta: meta ?? this.meta,
    owner: owner,
    isPrivate: isPrivate,
  );
}
