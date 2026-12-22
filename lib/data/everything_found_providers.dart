import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/kv_store.dart';
import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/dates.dart';
import '../core/engine/everything_found.dart';
import '../core/engine/found_missed.dart';
import '../core/engine/subscriptions.dart';
import 'local/local_repository.dart';
import 'models.dart';
import 'providers.dart';
import 'recurring_providers.dart';

/// The provenance chip for a transaction's primary capture channel.
FoundSource foundSourceOf(TxSource s) => switch (s) {
  TxSource.statement => FoundSource.statement,
  TxSource.sms => FoundSource.sms,
  TxSource.walletNotification ||
  TxSource.applePayShortcut => FoundSource.wallet,
  TxSource.email => FoundSource.email,
  TxSource.emailReceipt => FoundSource.receipt,
  TxSource.manual => FoundSource.manual,
};

/// Every channel that saw [tx]: the stored list when the repository keeps
/// one, else the primary source alone. Unknown wire names are left out
/// rather than guessed.
Set<FoundSource> foundSourcesOf(Transaction tx) {
  final out = <FoundSource>{
    for (final w in tx.sources) ?FoundSource.fromWire(w),
  };
  if (out.isEmpty) out.add(foundSourceOf(tx.source));
  return out;
}

/// One ledger row as an "Everything found" entry. Amounts count the way
/// every other spend figure in the app does ([Transaction.spendAmount]):
/// only AED, only your share of a split, refunds negative. Moves between
/// your own accounts, card holds and excluded rows stay listed but out of
/// the totals. Something you already looked at is never "unsure".
FoundEntry foundEntryOf(Transaction tx) => FoundEntry(
  id: tx.id,
  merchant: tx.merchant,
  categoryId: tx.category.id,
  categoryLabel: tx.category.label,
  // In the home currency (#583), money in and out alike; a payment with no
  // rate counts as nothing. For AED: the amount as loaded.
  amountMinor: tx.isIncome
      ? ((tx.homeAmount ?? 0) * 100).round()
      : (tx.spendAmount * 100).round(),
  date: toDubaiDate(tx.date),
  sources: foundSourcesOf(tx),
  isIncome: tx.isIncome,
  excluded:
      tx.excluded ||
      tx.isOwnTransfer ||
      tx.pendingHold ||
      tx.category.kind == CategoryKind.transfer,
  confidence: tx.reviewed ? 1 : tx.confidence,
  guess: tx.guess && !tx.reviewed,
);

/// True when an entry came from history Pulse read (email, texts, wallet,
/// a statement or an import), not only from what the person typed or said.
bool isFoundByPulse(FoundEntry e) =>
    e.sources.any((s) => s != FoundSource.manual && s != FoundSource.voice);

/// The screen's model plus the ledger rows behind it (for the detail sheet
/// and the answer cards, which edit the real transaction).
class FoundView {
  const FoundView({
    required this.model,
    required this.txById,
    required this.lookbackDays,
  });
  final EverythingFound model;
  final Map<String, Transaction> txById;

  /// 30, or 60 when the last 30 days were empty but the 30 before were not
  /// (a statement for last month read in the middle of this one).
  final int lookbackDays;

  /// Something Pulse read, not only typed in: worth a "see what we found".
  bool get hasFound => model.weeks.any((w) => w.entries.any(isFoundByPulse));
}

/// Pure: the view for [txs] on [today].
FoundView buildFoundView(List<Transaction> txs, {required CalDate today}) {
  final entries = [for (final t in txs) foundEntryOf(t)];
  var lookback = 30;
  var model = everythingFound(entries, today: today);
  if (model.isEmpty) {
    final wider = everythingFound(entries, today: today, lookbackDays: 60);
    if (!wider.isEmpty) {
      model = wider;
      lookback = 60;
    }
  }
  return FoundView(
    model: model,
    txById: {for (final t in txs) t.id: t},
    lookbackDays: lookback,
  );
}

final everythingFoundProvider = FutureProvider<FoundView>((ref) async {
  final txs = await ref.watch(transactionsProvider.future);
  return buildFoundView(txs, today: ref.watch(recurringTodayProvider));
});

/// "Left on the table": what the best card the person holds would have
/// added over the found window. Nothing off the device (demo data) and
/// nothing when the window is empty, so the tile never shows a made-up
/// figure.
final foundMissedProvider = FutureProvider<FoundMissed>((ref) async {
  final view = await ref.watch(everythingFoundProvider.future);
  final repo = ref.watch(repositoryProvider);
  if (repo is! LocalPulseRepository || view.model.isEmpty) {
    return FoundMissed.none;
  }
  final today = ref.watch(recurringTodayProvider);
  return repo.foundMissed(today.addDays(-(view.lookbackDays - 1)), today);
});

/// Subscriptions renewing in the next 7 days, soonest first.
final foundRenewalsProvider = FutureProvider<List<SubItem>>((ref) async {
  final radar = await ref.watch(subRadarProvider.future);
  return [
    for (final i in radar.items)
      if (i.flags.contains(SubFlag.renewsSoon)) i,
  ]..sort((a, b) => a.nextOn.compareTo(b.nextOn));
});

/// The first day history was brought in on this phone (ISO date): a Gmail
/// fill that added payments, or "Everything found" opened after a
/// statement or sheet was read. Unset until then.
const foundSinceKey = 'found.since';

/// Home's "See everything found" line was hidden by the person.
const foundHomeHiddenKey = 'found.home_hidden';

/// How long "Everything found" is offered on Home and the setup list.
const foundOfferDays = 30;

/// Pure: still inside the first [foundOfferDays] days since [since].
bool withinFoundOffer(CalDate since, CalDate today) =>
    today.daysSince(since) < foundOfferDays;

/// Remembers [today] as the day history was first brought in (once).
Future<void> markHistoryFound(KvStore kv, CalDate today) async {
  try {
    if (await kv.read(foundSinceKey) == null) {
      await kv.write(foundSinceKey, today.toIso());
    }
  } on Object {
    // Storage unreadable: the way back is just not offered.
  }
}

/// True while "Everything found" is offered: within 30 days of the day
/// history was first brought in. False before any history.
final foundOfferOpenProvider = FutureProvider<bool>((ref) async {
  final kv = ref.watch(kvStoreProvider);
  final today = ref.watch(recurringTodayProvider);
  try {
    final raw = await kv.read(foundSinceKey);
    final since = raw == null ? null : parseDate(raw);
    return since != null && withinFoundOffer(since, today);
  } on Object {
    return false;
  }
});

/// Whether Home's line was hidden ("Hide" on the card).
final foundHomeHiddenProvider = FutureProvider<bool>((ref) async {
  try {
    return await ref.watch(kvStoreProvider).read(foundHomeHiddenKey) == '1';
  } on Object {
    return false;
  }
});

Future<void> hideFoundOnHome(WidgetRef ref) async {
  try {
    await ref.read(kvStoreProvider).write(foundHomeHiddenKey, '1');
  } on Object {
    // Not worth an error: it shows again next launch.
  }
  ref.invalidate(foundHomeHiddenProvider);
}
