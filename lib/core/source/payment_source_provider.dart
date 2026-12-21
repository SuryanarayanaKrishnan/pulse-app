import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/tabby_instalments_store.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../engine/tabby_instalments.dart';
import 'payment_source.dart';

export 'payment_source.dart';

/// Pay-later plans on this device (Tabby), oldest first.
final instalmentPlansProvider = FutureProvider<List<InstalmentPlan>>((
  ref,
) async {
  final db = ref.watch(localDatabaseProvider);
  return db == null ? const [] : loadInstalmentPlans(db);
});

/// The one [SourceBook] every screen names payment sources from (#512).
final paymentSourcesProvider = Provider<SourceBook>(
  (ref) => SourceBook(
    cards: ref.watch(myCardsProvider).value ?? const <CreditCard>[],
    banks: ref.watch(bankAccountsProvider).value ?? const <BankAccount>[],
    plans: ref.watch(instalmentPlansProvider).value ?? const [],
  ),
);

/// Where [t] came from, by the one rule.
PaymentSource sourceOfTx(WidgetRef ref, Transaction t) =>
    ref.watch(paymentSourcesProvider).ofTx(t);
