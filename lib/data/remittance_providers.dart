import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/engine/remittance.dart';
import 'local/remittance_store.dart';
import 'providers.dart';

/// Every transfer tagged as money sent home, newest first. Empty without a
/// local database. Refreshes whenever the ledger changes.
final remittancesProvider = FutureProvider<List<RemitEntry>>((ref) async {
  ref.watch(transactionsProvider);
  final db = ref.watch(localDatabaseProvider);
  if (db == null) return const [];
  return loadRemittances(db);
});

/// The year the tracker shows; null means the latest year with a transfer.
class RemitYearNotifier extends Notifier<int?> {
  @override
  int? build() => null;
  void set(int? year) => state = year;
}

final remitYearProvider = NotifierProvider<RemitYearNotifier, int?>(
  RemitYearNotifier.new,
);

/// The country (currency code) the transfer list is narrowed to, if any.
class RemitCountryNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? ccy) => state = ccy;
}

final remitCountryProvider = NotifierProvider<RemitCountryNotifier, String?>(
  RemitCountryNotifier.new,
);
