/// The real [AssistantWealth]: cars, deposits, bonds, retirement accounts
/// and insurance policies read from the same stores the Wealth tab uses
/// (#584). Read only; values come from the same engine functions as the
/// screens, so Ask Pulse and Wealth never disagree.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/insurance_models.dart';
import '../../data/local/holding_store.dart';
import '../../data/local/insurance_store.dart';
import '../../data/providers.dart'
    show holdingStoreProvider, insuranceStoreProvider, priceBookProvider;
import '../../features/wealth/bond_providers.dart' show bondGoldPerGram;
import '../engine/dates.dart';
import '../engine/holdings/deposits.dart';
import '../engine/holdings/holding_value.dart';
import '../engine/holdings/retirement.dart';
import '../engine/prices.dart';
import 'assistant_wealth.dart';

class StoreAssistantWealth implements AssistantWealth {
  StoreAssistantWealth({
    required this.holdings,
    required this.insurance,
    this.book,
  });

  final HoldingStore holdings;
  final InsuranceStore insurance;

  /// For gold-linked bonds; null values them without gold.
  final Future<PriceBook?> Function()? book;

  @override
  Future<List<WealthLine>> lines(CalDate today) async {
    final out = <WealthLine>[];
    PriceBook? prices;
    try {
      prices = await book?.call();
    } on Object {
      prices = null;
    }
    List<ManualHolding> rows;
    try {
      rows = await holdings.holdings();
    } on Object {
      rows = const [];
    }
    for (final h in rows) {
      final line = _line(h, today, prices);
      if (line != null) out.add(line);
    }
    List<InsurancePolicy> policies;
    try {
      policies = await insurance.policies();
    } on Object {
      policies = const [];
    }
    for (final p in policies) {
      out.add(_policy(p));
    }
    return out;
  }

  WealthLine? _line(ManualHolding h, CalDate today, PriceBook? prices) {
    switch (h.kind) {
      case VehicleMeta.kind:
        final m = h.vehicle;
        return WealthLine(
          kind: WealthKind.car,
          name: _carName(h, m),
          currency: h.currency,
          valueMinor: holdingValueMinor(h, today) ?? h.valueMinor,
          purchasePriceMinor: m?.purchasePriceMinor,
          purchasedOn: m?.purchasedOn,
        );
      case DepositMeta.kind:
        final m = h.deposit;
        final bank = m == null || m.bank.isEmpty ? h.name : m.bank;
        final lower = bank.toLowerCase();
        return WealthLine(
          kind: WealthKind.deposit,
          name: lower.contains('deposit') || RegExp(r'\bfd\b').hasMatch(lower)
              ? bank
              : '$bank fixed deposit',
          currency: h.currency,
          valueMinor: holdingValueMinor(h, today) ?? h.valueMinor,
          maturesOn: m?.maturesOn,
          maturityMinor: m == null ? null : depositMaturityValueMinor(m),
        );
      case BondMeta.kind:
        final m = h.bond;
        return WealthLine(
          kind: WealthKind.bond,
          name: h.name.isNotEmpty ? h.name : (m?.issuer ?? 'Bond'),
          currency: h.currency,
          valueMinor:
              holdingValueMinor(
                h,
                today,
                gold24PerGram: bondGoldPerGram(prices, h.currency),
              ) ??
              h.valueMinor,
          maturesOn: m?.maturesOn,
        );
      case RetirementMeta.kind:
        final m = h.retirement;
        return WealthLine(
          kind: WealthKind.retirement,
          name: h.name.isNotEmpty
              ? h.name
              : (m == null
                    ? 'Retirement account'
                    : m.scheme.name.toUpperCase()),
          currency: h.currency,
          valueMinor: holdingValueMinor(h, today) ?? h.valueMinor,
          maturesOn: m == null ? null : retirementMaturity(m),
          scheme: m?.scheme.name ?? 'other',
        );
    }
    return null;
  }

  String _carName(ManualHolding h, VehicleMeta? m) {
    if (h.name.trim().isNotEmpty) return h.name.trim();
    final parts = [?m?.make, ?m?.model].where((s) => s.isNotEmpty).join(' ');
    return parts.isEmpty ? 'car' : parts;
  }

  WealthLine _policy(InsurancePolicy p) {
    final title = [
      p.insurer,
      p.planName,
    ].where((s) => s.trim().isNotEmpty).join(' ');
    return WealthLine(
      kind: WealthKind.policy,
      name: title.isEmpty ? '${p.kind.label} policy' : title,
      currency: p.currency,
      valueMinor: p.kind.canHoldValue ? p.cashValueMinor : null,
      renewsOn: p.renewsOn,
      maturesOn: p.maturesOn,
      premiumMinor: p.premiumMinor,
      premiumPerYear: p.premiumFrequency.perYear,
      premiumLabel: p.premiumFrequency.label,
      policyKind: p.kind.wire,
    );
  }
}

/// Ask Pulse's view of holdings and policies, from the app's own stores.
final assistantWealthProvider = Provider<AssistantWealth>(
  (ref) => StoreAssistantWealth(
    holdings: ref.watch(holdingStoreProvider),
    insurance: ref.watch(insuranceStoreProvider),
    book: () async {
      try {
        return await ref.read(priceBookProvider.future);
      } on Object {
        return null;
      }
    },
  ),
);
