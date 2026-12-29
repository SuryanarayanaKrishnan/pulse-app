/// State for the UAE end-of-service gratuity estimate (#548): the one
/// gratuity holding (opt-in, absent until the user adds it), a salary hint
/// for the form, and save / delete.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/dates.dart';
import '../../core/utils/app_clock.dart';
import '../../core/engine/holdings/gratuity.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../data/providers.dart';
import '../../data/setup_prefill.dart';

/// Today in Dubai; overridden in tests.
final gratuityTodayProvider = Provider<CalDate>(
  (ref) => toDubaiDate(AppClock.now()),
);

bool isGratuity(ManualHolding h) =>
    h.kind == RetirementMeta.kind &&
    h.retirement?.scheme == RetirementScheme.gratuity;

/// The gratuity holding, or null while the user has not added one.
final gratuityHoldingProvider = FutureProvider<ManualHolding?>((ref) async {
  final all = await ref
      .watch(holdingStoreProvider)
      .holdings(kind: RetirementMeta.kind);
  return all.where(isGratuity).firstOrNull;
});

/// The latest salary Pulse knows, in AED fils, to prefill the basic salary:
/// the salary credits the ledger shows, else the salary typed in by hand.
/// This is total pay; the form says basic pay is often less. Null when
/// there is none (or it cannot be read).
final gratuitySalaryHintProvider = FutureProvider<int?>((ref) async {
  try {
    final found = await ref.watch(detectedSalaryProvider.future);
    if (found != null && found.amountMinor > 0) return found.amountMinor;
  } catch (_) {}
  try {
    final typed = await ref.watch(manualSalaryProvider.future);
    if (typed != null && typed.monthlyMinor > 0) return typed.monthlyMinor;
  } catch (_) {}
  return null;
});

/// The inputs of the add / edit form.
class GratuityInput {
  const GratuityInput({
    required this.joinedOn,
    this.basicMonthlyMinor,
    this.schemeBalanceMinor,
    this.unpaidLeaveDays,
    this.employer = '',
  });

  final CalDate joinedOn;

  /// Required unless [schemeBalanceMinor] is set.
  final int? basicMonthlyMinor;

  /// Set when an employer savings scheme (DIFC DEWS or similar) holds the
  /// end-of-service money: the value is this balance, not the formula.
  final int? schemeBalanceMinor;
  final int? unpaidLeaveDays;
  final String employer;

  bool get valid =>
      schemeBalanceMinor != null ||
      (basicMonthlyMinor != null && basicMonthlyMinor! > 0);

  static GratuityInput? of(ManualHolding h) {
    final m = h.retirement;
    if (m == null) return null;
    final d = m.details;
    final joined = d[GratuityKeys.joinedOn];
    CalDate? on;
    if (joined is String) {
      try {
        on = CalDate.parse(joined);
      } catch (_) {}
    }
    int? n(String k) => d[k] is num ? (d[k] as num).round() : null;
    return GratuityInput(
      joinedOn: on ?? m.openedOn ?? m.balanceOn,
      basicMonthlyMinor: n(GratuityKeys.basicMonthlyMinor),
      schemeBalanceMinor: n(GratuityKeys.schemeBalanceMinor),
      unpaidLeaveDays: n(GratuityKeys.unpaidLeaveDays),
      employer: m.provider,
    );
  }
}

/// Pure: the holding to save for [input] on [today], keeping [existing]'s
/// id and owner. Kind `retirement`, scheme gratuity, AED, with the value
/// worked out now written as its value.
ManualHolding gratuityHolding(
  GratuityInput input,
  CalDate today, {
  ManualHolding? existing,
}) {
  final details = <String, Object?>{
    GratuityKeys.joinedOn: input.joinedOn.toIso(),
    if (input.basicMonthlyMinor != null)
      GratuityKeys.basicMonthlyMinor: input.basicMonthlyMinor,
    if (input.schemeBalanceMinor != null)
      GratuityKeys.schemeBalanceMinor: input.schemeBalanceMinor,
    if (input.unpaidLeaveDays != null && input.unpaidLeaveDays! > 0)
      GratuityKeys.unpaidLeaveDays: input.unpaidLeaveDays,
  };
  final draft = RetirementMeta(
    scheme: RetirementScheme.gratuity,
    provider: input.employer.trim(),
    openedOn: input.joinedOn,
    balanceMinor: 0,
    balanceOn: today,
    details: details,
  );
  final value = gratuityValueMinor(draft, today) ?? 0;
  final meta = RetirementMeta(
    scheme: RetirementScheme.gratuity,
    provider: draft.provider,
    openedOn: input.joinedOn,
    balanceMinor: value,
    balanceOn: today,
    details: details,
  );
  return ManualHolding(
    id: existing?.id ?? '',
    kind: RetirementMeta.kind,
    name: 'Gratuity',
    currency: 'AED',
    valueMinor: value,
    meta: meta.toJson(),
    owner: existing?.owner ?? 'me',
    isPrivate: existing?.isPrivate ?? false,
  );
}

void _refresh(WidgetRef ref) {
  ref.invalidate(gratuityHoldingProvider);
  invalidateWealth(ref);
}

Future<ManualHolding> saveGratuity(
  WidgetRef ref,
  GratuityInput input, {
  ManualHolding? existing,
}) async {
  final saved = await ref
      .read(holdingStoreProvider)
      .saveHolding(
        gratuityHolding(
          input,
          ref.read(gratuityTodayProvider),
          existing: existing,
        ),
      );
  _refresh(ref);
  return saved;
}

Future<void> deleteGratuity(WidgetRef ref, ManualHolding h) async {
  await ref.read(holdingStoreProvider).deleteHolding(h.id);
  _refresh(ref);
}
