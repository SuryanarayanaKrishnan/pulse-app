import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/prices.dart';
import '../../data/home_currency_providers.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../../data/local/reminder_ledger.dart';
import '../../data/providers.dart';

/// Insurance on the phone: the store, reminders and the same private file
/// storage that Papers uses (so policy photos show with the same viewer).
final insuranceServiceProvider = Provider<InsuranceService>(
  (ref) => InsuranceService(
    store: ref.watch(insuranceStoreProvider),
    reminders: ref.watch(remindersProvider),
    storage: ref.watch(attachmentStorageProvider),
    ledger: ref.watch(reminderLedgerProvider),
  ),
);

final policiesProvider = FutureProvider<List<InsurancePolicy>>(
  (ref) => ref.watch(insuranceServiceProvider).policies(),
);

/// Renewals, maturities and premiums due in the next month, for Upcoming.
final policyUpcomingProvider = FutureProvider<List<PolicyUpcoming>>((
  ref,
) async {
  ref.watch(policiesProvider);
  return ref.watch(insuranceServiceProvider).upcoming();
});

/// The compact card's numbers. Premiums in INR are converted with the price
/// book; without one they are counted as not converted.
final insuranceSummaryProvider = FutureProvider<InsuranceSummary>((ref) async {
  final list = await ref.watch(policiesProvider.future);
  PriceBook? book;
  try {
    book = await ref.watch(priceBookProvider.future);
  } on Object {
    book = null;
  }
  // Totalled in the home currency (#621).
  final home = ref.watch(homeCurrencyProvider).code;
  return ref.watch(insuranceServiceProvider).summarise(list, book, home: home);
});

/// Upcoming insurance items for the Wealth "Upcoming" list.
Future<List<PolicyUpcoming>> insuranceUpcoming(
  WidgetRef ref, {
  int withinDays = 31,
}) => ref.read(insuranceServiceProvider).upcoming(withinDays: withinDays);

/// Refreshes every insurance view after a policy changed.
void invalidateInsurance(WidgetRef ref) {
  ref.invalidate(policiesProvider);
  ref.invalidate(policyUpcomingProvider);
  ref.invalidate(insuranceSummaryProvider);
  // A savings policy's surrender value counts in net worth.
  ref.invalidate(assetsProvider);
  ref.invalidate(netWorthProvider);
}
