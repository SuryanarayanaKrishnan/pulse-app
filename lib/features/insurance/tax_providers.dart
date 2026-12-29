/// State for the India tax summary (#553): the person's answers, who sees
/// the view, and one financial year's summary.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../capture/kv_store.dart';
import '../../capture/providers.dart' show kvStoreProvider;
import '../../core/engine/dates.dart';
import '../../core/engine/india_tax.dart';
import '../../core/engine/premium_match.dart' show amountIn;
import '../../core/engine/prices.dart';
import '../../core/utils/app_clock.dart';
import '../../data/home_currency_providers.dart';
import '../../data/insurance_models.dart';
import '../../data/models.dart';
import '../../data/premium_service.dart' show ledgerDebitOf, linkedPremiumIds;
import '../../data/providers.dart';
import '../wealth/retirement_providers.dart' show retirementHoldingsProvider;
import 'insurance_providers.dart';

/// Today in Dubai, for which financial year is "this year". Overridden in
/// tests.
final indiaTaxTodayProvider = Provider<CalDate>(
  (ref) => toDubaiDate(AppClock.now()),
);

/// Opens the share sheet with [text]. Overridden in tests.
final indiaTaxShareProvider = Provider<Future<void> Function(String text)>(
  (ref) => (text) async {
    await SharePlus.instance.share(
      ShareParams(text: text, subject: 'India tax summary'),
    );
  },
);

/// The person's answers on the tax page, in the key-value store under
/// [storageKey] (mirrored into backups, see `mirroredKvKeys`).
class IndiaTaxPrefsController extends AsyncNotifier<IndiaTaxPrefs> {
  static const storageKey = 'tax.india.v1';

  KvStore get _kv => ref.read(kvStoreProvider);

  @override
  Future<IndiaTaxPrefs> build() async {
    try {
      final raw = await _kv.read(storageKey);
      if (raw == null || raw.isEmpty) return const IndiaTaxPrefs();
      return IndiaTaxPrefs.fromJson(jsonDecode(raw));
    } on Object {
      return const IndiaTaxPrefs();
    }
  }

  /// Applies [edit] to the current answers and saves them. Throws when
  /// the save fails, so the page can say so.
  Future<void> change(IndiaTaxPrefs Function(IndiaTaxPrefs) edit) async {
    final now = state.value ?? await future;
    final next = edit(now);
    await _kv.write(storageKey, jsonEncode(next.toJson()));
    state = AsyncData(next);
  }
}

final indiaTaxPrefsProvider =
    AsyncNotifierProvider<IndiaTaxPrefsController, IndiaTaxPrefs>(
      IndiaTaxPrefsController.new,
    );

/// True when the person has something Indian in Pulse (rupees as home
/// currency, a rupee policy, or a PPF, EPF, NPS or Sukanya account). The
/// tax view is offered only then.
final indiaTaxRelevantProvider = FutureProvider<bool>((ref) async {
  final home = ref.watch(homeCurrencyProvider).code;
  if (home == 'INR') return true;
  final policies = await ref.watch(policiesProvider.future);
  final holdings = await ref.watch(retirementHoldingsProvider.future);
  return indiaTaxRelevant(
    homeCurrency: home,
    policies: policies,
    holdings: holdings,
  );
});

/// Ledger payments linked as premiums, per policy, in rupees.
Map<String, List<TaxPayment>> linkedTaxPayments(
  List<InsurancePolicy> policies,
  List<Transaction> txs,
  double? Function(String currency) fx,
) {
  final byId = {for (final t in txs) t.id: t};
  final out = <String, List<TaxPayment>>{};
  for (final p in policies) {
    final ids = linkedPremiumIds(p);
    if (ids.isEmpty) continue;
    final list = <TaxPayment>[];
    for (final id in ids) {
      final t = byId[id];
      if (t == null) continue;
      final d = ledgerDebitOf(t);
      if (d == null) continue;
      list.add(TaxPayment(date: d.date, amountMinor: amountIn(d, 'INR', fx)));
    }
    if (list.isNotEmpty) out[p.id] = list;
  }
  return out;
}

/// One financial year's summary, keyed by its start year.
final indiaTaxSummaryProvider = FutureProvider.family<IndiaTaxSummary, int>((
  ref,
  startYear,
) async {
  final policies = await ref.watch(policiesProvider.future);
  final holdings = await ref.watch(retirementHoldingsProvider.future);
  final prefs = await ref.watch(indiaTaxPrefsProvider.future);
  final today = ref.watch(indiaTaxTodayProvider);
  final hasLinks = policies.any((p) => linkedPremiumIds(p).isNotEmpty);
  var linked = const <String, List<TaxPayment>>{};
  if (hasLinks) {
    final txs = await ref.watch(transactionsProvider.future);
    PriceBook? book;
    try {
      book = await ref.watch(priceBookProvider.future);
    } on Object {
      book = null;
    }
    linked = linkedTaxPayments(
      policies,
      txs,
      (c) => book?.fx(c) ?? (c.toUpperCase() == 'AED' ? 1.0 : null),
    );
  }
  return indiaTaxSummary(
    fy: IndiaFy(startYear),
    policies: policies,
    linked: linked,
    holdings: holdings,
    prefs: prefs,
    today: today,
  );
});

/// Refreshes the tax view after a retirement account changed elsewhere.
void invalidateIndiaTax(WidgetRef ref) {
  ref.invalidate(retirementHoldingsProvider);
  ref.invalidate(indiaTaxRelevantProvider);
  ref.invalidate(indiaTaxSummaryProvider);
}
