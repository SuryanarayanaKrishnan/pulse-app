/// "Everything found": the history-first onboarding model (#337, #339).
///
/// Pure Dart, no Flutter imports. After email/statement/texts are read, the
/// first meaningful screen groups what was found by week, with category
/// order counts, provenance (source) chips proving dedupe, a
/// where-you-spent-most summary, and a needs-a-look queue for entries Pulse
/// is unsure about. This is that grouping logic only; screens render it and
/// every entry stays editable/removable there ("you can change or remove
/// anything here"). Amounts are fils (minor units); spend is positive,
/// refunds negative, income flagged separately and never counted as spend.
library;

import 'dates.dart';

/// Where a found entry came from. A deduped entry carries every source that
/// saw the same payment (e.g. email + SMS + wallet = one entry, three
/// chips) — the provenance no single-source competitor can show.
enum FoundSource {
  email('Email'),

  /// A shop's own receipt email (not the bank's): booked when no card
  /// charge for it arrived.
  receipt('Receipt'),
  sms('SMS'),
  wallet('Wallet'),
  voice('Voice'),
  statement('Statement'),
  manual('Manual'),
  imported('Import');

  const FoundSource(this.label);
  final String label;

  /// Map a stored/wire source name (TxnSource wires, TxSource names, plus
  /// voice/import which those enums do not carry yet) to a chip. Unknown
  /// names return null rather than guessing a provenance.
  static FoundSource? fromWire(String? s) => switch (s) {
    'email' => FoundSource.email,
    'email_receipt' => FoundSource.receipt,
    'sms' || 'notification' => FoundSource.sms,
    'wallet' ||
    'walletNotification' ||
    'google_wallet' ||
    'samsung_wallet' ||
    'apple_shortcut' ||
    'applePayShortcut' => FoundSource.wallet,
    'voice' => FoundSource.voice,
    'statement' => FoundSource.statement,
    'manual' => FoundSource.manual,
    'import' || 'imported' => FoundSource.imported,
    _ => null,
  };
}

/// One deduped payment/income line as found, before the person edits it.
class FoundEntry {
  const FoundEntry({
    required this.id,
    required this.merchant,
    required this.categoryId,
    required this.categoryLabel,
    required this.amountMinor,
    required this.date,
    required this.sources,
    this.isIncome = false,
    this.excluded = false,
    this.confidence = 1,
    this.guess = false,
  });

  final String id;
  final String merchant;
  final String categoryId;
  final String categoryLabel;

  /// Fils. Spend positive, refund negative. Income uses [isIncome].
  final int amountMinor;
  final CalDate date;

  /// Every source that saw this payment; more than one means dedupe merged
  /// them into this single entry.
  final Set<FoundSource> sources;
  final bool isIncome;

  /// Person removed it from totals; kept listed so removal is reversible.
  final bool excluded;

  /// Category confidence 0..1; low confidence joins needs-a-look.
  final double confidence;

  /// Category is a super-app best guess awaiting one-tap confirmation.
  final bool guess;

  bool get categorised => categoryId.isNotEmpty && categoryId != 'other';
  bool get deduped => sources.length > 1;

  /// Provenance chips in canonical order, stable for rendering/goldens.
  List<FoundSource> get sourceChips =>
      FoundSource.values.where(sources.contains).toList();
}

/// "Groceries · 3 orders" line inside a week.
class FoundCategoryCount {
  const FoundCategoryCount(
    this.categoryId,
    this.categoryLabel,
    this.count,
    this.totalMinor,
  );
  final String categoryId;
  final String categoryLabel;
  final int count;
  final int totalMinor;
}

/// One calendar week (Monday start) of found entries.
class FoundWeek {
  const FoundWeek({
    required this.label,
    required this.weekStart,
    required this.entries,
    required this.spendMinor,
    required this.categories,
  });

  /// "This week", "Last week", or "N weeks ago".
  final String label;
  final CalDate weekStart;

  /// Newest first; same day, larger spend first; id breaks ties (stable).
  final List<FoundEntry> entries;

  /// Spend only: income and excluded entries never inflate it, refunds
  /// reduce it.
  final int spendMinor;

  /// Category order counts, biggest spend first.
  final List<FoundCategoryCount> categories;
}

/// A where-you-spent-most tile.
class TopMerchant {
  const TopMerchant({
    required this.merchant,
    required this.totalMinor,
    required this.count,
    required this.shareBps,
    required this.categoryId,
  });
  final String merchant;
  final int totalMinor;
  final int count;

  /// Share of window spend in basis points (10000 = 100%).
  final int shareBps;

  /// The category most of this merchant's spend sits in.
  final String categoryId;
}

/// The whole first-screen model.
class EverythingFound {
  const EverythingFound({
    required this.weeks,
    required this.topMerchants,
    required this.needsALook,
    required this.totalFound,
    required this.categorisedCount,
    required this.dedupedCount,
    required this.spendMinor,
    required this.sourceCounts,
  });

  final List<FoundWeek> weeks;
  final List<TopMerchant> topMerchants;

  /// Unsure entries (uncategorised, guess, or low confidence), biggest
  /// amount first so the answer cards that matter come first.
  final List<FoundEntry> needsALook;

  final int totalFound;
  final int categorisedCount;

  /// Entries proven by more than one source (dedupe made visible).
  final int dedupedCount;
  final int spendMinor;

  /// Entries per provenance chip, canonical order, zeros omitted.
  final Map<FoundSource, int> sourceCounts;

  bool get isEmpty => totalFound == 0;

  /// Share categorised, 0..1; 1 when nothing was found (nothing to fix).
  double get categorisedShare =>
      totalFound == 0 ? 1 : categorisedCount / totalFound;
}

CalDate _mondayOf(CalDate d) =>
    d.addDays(-(d.toUtcMidnight().weekday - DateTime.monday));

/// Group [entries] into the onboarding model for the last [lookbackDays]
/// days ending [today] (inclusive). Future-dated and older entries are
/// left out entirely; excluded entries stay listed but out of all totals.
EverythingFound everythingFound(
  List<FoundEntry> entries, {
  required CalDate today,
  int lookbackDays = 30,
  int topMerchantLimit = 3,
  double needsALookBelow = 0.6,
}) {
  final start = today.addDays(-(lookbackDays - 1));
  final inWindow = [
    for (final e in entries)
      if (e.date >= start && e.date <= today) e,
  ];

  int spendOf(Iterable<FoundEntry> es) => es
      .where((e) => !e.isIncome && !e.excluded)
      .fold(0, (sum, e) => sum + e.amountMinor);

  final thisMonday = _mondayOf(today);
  final byWeek = <CalDate, List<FoundEntry>>{};
  for (final e in inWindow) {
    byWeek.putIfAbsent(_mondayOf(e.date), () => []).add(e);
  }
  final weekStarts = byWeek.keys.toList()..sort((a, b) => b.compareTo(a));
  final weeks = [
    for (final monday in weekStarts)
      () {
        final es = [...byWeek[monday]!]
          ..sort((a, b) {
            final byDate = b.date.compareTo(a.date);
            if (byDate != 0) return byDate;
            final byAmount = b.amountMinor.compareTo(a.amountMinor);
            return byAmount != 0 ? byAmount : a.id.compareTo(b.id);
          });
        final weeksAgo = thisMonday.daysSince(monday) ~/ 7;
        final catTotals = <String, FoundCategoryCount>{};
        for (final e in es.where((e) => !e.isIncome && !e.excluded)) {
          final prev = catTotals[e.categoryId];
          catTotals[e.categoryId] = FoundCategoryCount(
            e.categoryId,
            e.categoryLabel,
            (prev?.count ?? 0) + 1,
            (prev?.totalMinor ?? 0) + e.amountMinor,
          );
        }
        final categories = catTotals.values.toList()
          ..sort((a, b) {
            final byTotal = b.totalMinor.compareTo(a.totalMinor);
            return byTotal != 0
                ? byTotal
                : a.categoryId.compareTo(b.categoryId);
          });
        return FoundWeek(
          label: switch (weeksAgo) {
            0 => 'This week',
            1 => 'Last week',
            _ => '$weeksAgo weeks ago',
          },
          weekStart: monday,
          entries: es,
          spendMinor: spendOf(es),
          categories: categories,
        );
      }(),
  ];

  final totalSpend = spendOf(inWindow);
  final merchantTotals = <String, ({int total, int count})>{};
  final merchantCats = <String, Map<String, int>>{};
  for (final e in inWindow.where((e) => !e.isIncome && !e.excluded)) {
    final key = e.merchant.trim().toLowerCase();
    final prev = merchantTotals[key];
    merchantTotals[key] = (
      total: (prev?.total ?? 0) + e.amountMinor,
      count: (prev?.count ?? 0) + 1,
    );
    final cats = merchantCats.putIfAbsent(key, () => {});
    cats[e.categoryId] = (cats[e.categoryId] ?? 0) + e.amountMinor;
  }
  // Display name: first-seen original casing for each normalised merchant.
  final display = <String, String>{};
  for (final e in inWindow) {
    display.putIfAbsent(e.merchant.trim().toLowerCase(), () => e.merchant);
  }
  final topMerchants =
      [
        for (final entry in merchantTotals.entries)
          TopMerchant(
            merchant: display[entry.key]!,
            totalMinor: entry.value.total,
            count: entry.value.count,
            shareBps: totalSpend <= 0
                ? 0
                : (entry.value.total * 10000 / totalSpend).round(),
            categoryId:
                (merchantCats[entry.key]!.entries.toList()
                      ..sort((a, b) => b.value.compareTo(a.value)))
                    .first
                    .key,
          ),
      ]..sort((a, b) {
        final byTotal = b.totalMinor.compareTo(a.totalMinor);
        return byTotal != 0 ? byTotal : a.merchant.compareTo(b.merchant);
      });

  final needsALook =
      inWindow
          .where(
            (e) =>
                !e.excluded &&
                (!e.categorised || e.guess || e.confidence < needsALookBelow),
          )
          .toList()
        ..sort((a, b) {
          final byAmount = b.amountMinor.abs().compareTo(a.amountMinor.abs());
          return byAmount != 0 ? byAmount : a.id.compareTo(b.id);
        });

  final sourceCounts = <FoundSource, int>{};
  for (final source in FoundSource.values) {
    final n = inWindow.where((e) => e.sources.contains(source)).length;
    if (n > 0) sourceCounts[source] = n;
  }

  return EverythingFound(
    weeks: weeks,
    topMerchants: topMerchants.take(topMerchantLimit).toList(),
    needsALook: needsALook,
    totalFound: inWindow.length,
    categorisedCount: inWindow.where((e) => e.categorised).length,
    dedupedCount: inWindow.where((e) => e.deduped).length,
    spendMinor: totalSpend,
    sourceCounts: sourceCounts,
  );
}
