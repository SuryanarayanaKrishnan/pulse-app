/// Health cover details (#551), kept inside [InsurancePolicy.details] under
/// the `health` key as a small versioned map, so a later version can add
/// fields without a database change and an older app still reads what it
/// knows. Every field is optional.
library;

import 'insurance_models.dart';

/// Who the cover is for.
enum HealthCoverFor {
  individual('individual', 'Individual'),
  floater('floater', 'Family floater');

  const HealthCoverFor(this.wire, this.label);
  final String wire, label;

  static HealthCoverFor? fromWire(Object? w) =>
      values.where((k) => k.wire == w).firstOrNull;
}

/// A base policy, or extra cover that starts paying above a threshold.
enum HealthLayer {
  base('base', 'Base policy'),
  topUp('top_up', 'Top-up'),
  superTopUp('super_top_up', 'Super top-up');

  const HealthLayer(this.wire, this.label);
  final String wire, label;
  bool get isTopUp => this != base;

  static HealthLayer fromWire(Object? w) =>
      values.where((k) => k.wire == w).firstOrNull ?? base;
}

class HealthCover {
  const HealthCover({
    this.tier = '',
    this.network = '',
    this.annualLimitMinor,
    this.copayPercent,
    this.deductibleMinor,
    this.roomRent = '',
    this.waitingPeriods = '',
    this.noClaimBonusPercent,
    this.coverFor,
    this.layer = HealthLayer.base,
    this.basePolicyId,
  });

  /// The map version this code writes.
  static const version = 1;

  /// The key inside [InsurancePolicy.details].
  static const key = 'health';

  /// Plan tier, like Gold or Enhanced.
  final String tier;

  /// The hospital network, like GN or RN2.
  final String network;

  /// The most the insurer pays in one policy year, in the policy currency.
  final int? annualLimitMinor;

  /// The share of each bill you pay yourself, 0 to 100.
  final double? copayPercent;

  /// What you pay before the cover starts (also the threshold of a top-up).
  final int? deductibleMinor;

  /// Room rent limit as written on the policy ("Single private room",
  /// "1% of sum insured").
  final String roomRent;

  /// Waiting periods as written on the policy.
  final String waitingPeriods;

  /// No-claim bonus earned so far, as a percent of the sum insured.
  final double? noClaimBonusPercent;
  final HealthCoverFor? coverFor;
  final HealthLayer layer;

  /// The base policy a top-up sits on, when it is in Pulse.
  final String? basePolicyId;

  bool get isEmpty =>
      tier.isEmpty &&
      network.isEmpty &&
      annualLimitMinor == null &&
      copayPercent == null &&
      deductibleMinor == null &&
      roomRent.isEmpty &&
      waitingPeriods.isEmpty &&
      noClaimBonusPercent == null &&
      coverFor == null &&
      layer == HealthLayer.base &&
      basePolicyId == null;

  static String _s(Object? v) => v is String ? v.trim() : '';
  static int? _i(Object? v) => v is num ? v.round() : null;
  static double? _d(Object? v) => v is num ? v.toDouble() : null;

  /// Reads the health map out of [details]; empty cover when there is none
  /// or it is not a map. Unknown keys from a newer version are ignored.
  factory HealthCover.fromDetails(Map<String, Object?> details) {
    final raw = details[key];
    if (raw is! Map) return const HealthCover();
    final m = raw.cast<String, Object?>();
    final base = _s(m['basePolicyId']);
    return HealthCover(
      tier: _s(m['tier']),
      network: _s(m['network']),
      annualLimitMinor: _i(m['annualLimitMinor']),
      copayPercent: _d(m['copayPercent']),
      deductibleMinor: _i(m['deductibleMinor']),
      roomRent: _s(m['roomRent']),
      waitingPeriods: _s(m['waitingPeriods']),
      noClaimBonusPercent: _d(m['noClaimBonusPercent']),
      coverFor: HealthCoverFor.fromWire(m['coverFor']),
      layer: HealthLayer.fromWire(m['layer']),
      basePolicyId: base.isEmpty ? null : base,
    );
  }

  factory HealthCover.of(InsurancePolicy p) =>
      HealthCover.fromDetails(p.details);

  /// The versioned map, with empty fields left out.
  Map<String, Object?> toMap() => {
    'v': version,
    if (tier.isNotEmpty) 'tier': tier,
    if (network.isNotEmpty) 'network': network,
    if (annualLimitMinor != null) 'annualLimitMinor': annualLimitMinor,
    if (copayPercent != null) 'copayPercent': copayPercent,
    if (deductibleMinor != null) 'deductibleMinor': deductibleMinor,
    if (roomRent.isNotEmpty) 'roomRent': roomRent,
    if (waitingPeriods.isNotEmpty) 'waitingPeriods': waitingPeriods,
    if (noClaimBonusPercent != null) 'noClaimBonusPercent': noClaimBonusPercent,
    if (coverFor != null) 'coverFor': coverFor!.wire,
    if (layer != HealthLayer.base) 'layer': layer.wire,
    if (layer.isTopUp && basePolicyId != null) 'basePolicyId': basePolicyId,
  };

  /// [details] with this cover written in (or taken out when empty). Other
  /// keys are kept as they are.
  Map<String, Object?> writeTo(Map<String, Object?> details) {
    final out = {...details}..remove(key);
    if (!isEmpty) out[key] = toMap();
    return out;
  }

  /// The same cover with the base policy link taken off (its base was
  /// deleted). It stays a top-up.
  HealthCover unlinked() => HealthCover(
    tier: tier,
    network: network,
    annualLimitMinor: annualLimitMinor,
    copayPercent: copayPercent,
    deductibleMinor: deductibleMinor,
    roomRent: roomRent,
    waitingPeriods: waitingPeriods,
    noClaimBonusPercent: noClaimBonusPercent,
    coverFor: coverFor,
    layer: layer,
  );
}

/// "20%" or "12.5%".
String percentText(double v) =>
    '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}%';

/// The health policies that sit on [baseId] as top-ups.
List<InsurancePolicy> topUpsOf(String baseId, List<InsurancePolicy> all) => [
  for (final p in all)
    if (p.id != baseId &&
        p.kind == PolicyKind.health &&
        HealthCover.of(p).basePolicyId == baseId)
      p,
];
