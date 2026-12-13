/// A subscription's price over time (#340): each price it has charged, from
/// when, and how it moved from the one before. Derived from the charges
/// already seen for the series, so nothing new is stored.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dates.dart';
import 'recurring.dart' show Charge, fixedTolerance;

/// One price the subscription charged, from [since] (the first charge at
/// it) to [lastOn] (the latest), [count] charges in all.
class PricePoint {
  const PricePoint({
    required this.since,
    required this.lastOn,
    required this.amountMinor,
    required this.count,
    this.previousMinor,
  });

  final CalDate since;
  final CalDate lastOn;
  final int amountMinor;
  final int count;

  /// The price before this one; null for the first price seen.
  final int? previousMinor;

  /// This price minus the one before (negative when it went down); null for
  /// the first price seen.
  int? get changeMinor =>
      previousMinor == null ? null : amountMinor - previousMinor!;

  /// The change as a percentage of the price before, one decimal; null for
  /// the first price seen (or a free one before).
  double? get changePct {
    final p = previousMinor;
    if (p == null || p == 0) return null;
    return ((amountMinor - p) / p * 1000).round() / 10;
  }
}

/// The prices in [charges] (one series' charges, in any order), newest
/// first. A run of charges within [fixedTolerance] of each other is one
/// price (a foreign-currency bill wobbles a little every month), so only a
/// real change starts a new point. Zero and negative charges are left out.
List<PricePoint> priceHistory(Iterable<Charge> charges) {
  final asc = [
    for (final c in charges)
      if (c.amountMinor > 0) c,
  ]..sort((a, b) => a.postedOn.compareTo(b.postedOn));
  final points = <PricePoint>[];
  CalDate? since, lastOn;
  var price = 0, count = 0;
  int? previous;

  void close() {
    final from = since, to = lastOn;
    if (from == null || to == null) return;
    points.add(
      PricePoint(
        since: from,
        lastOn: to,
        amountMinor: price,
        count: count,
        previousMinor: previous,
      ),
    );
    previous = price;
  }

  for (final c in asc) {
    final same =
        since != null &&
        (c.amountMinor - price).abs() <= price * fixedTolerance;
    if (same) {
      // The run's price is its latest charge: what it costs now.
      price = c.amountMinor;
      lastOn = c.postedOn;
      count++;
      continue;
    }
    close();
    since = c.postedOn;
    lastOn = c.postedOn;
    price = c.amountMinor;
    count = 1;
  }
  close();
  return points.reversed.toList();
}

/// True when [points] look like a price that steps now and then (a
/// subscription that went up once or twice), not a bill that moves every
/// time (power, water): on average each price held for two charges or more.
bool pricesStep(List<PricePoint> points) {
  if (points.isEmpty) return false;
  final charges = points.fold(0, (n, p) => n + p.count);
  return points.length * 2 <= charges;
}
