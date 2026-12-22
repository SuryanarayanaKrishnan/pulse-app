/// Ledger rows in the person's home currency (#579), for the budget, cash
/// flow, recurring and salary paths.
///
/// The repository loads every row in AED first ([rowsInAed]), because the
/// card engines and the activity list read them that way. A total in the
/// home currency must not convert twice (AED to rupees on top of rupees to
/// AED drifts by a paisa), so a row that was converted to AED is first put
/// back as it was stored (its `fx:` tag holds the original) and converted
/// straight to the home currency with [rowInCurrency]. For AED this is the
/// identity: the rows come back untouched.
library;

import 'dart:convert';

import '../../core/engine/prices.dart';
import 'database.dart';
import 'fx_rows.dart';

final _fx = RegExp(r'^fx:([A-Z]{3}):(-?\d+):(exact|approx)$');

/// [t] as it was stored, before [rowInAed] converted it: its original
/// currency and amount, and its tags without the `fx:` note. A row that was
/// not converted comes back unchanged.
TxRow storedRowOf(TxRow t) {
  if (!t.tags.contains('"fx:')) return t;
  final tags = (jsonDecode(t.tags) as List).cast<Object?>();
  final i = tags.lastIndexWhere((x) => x is String && _fx.hasMatch(x));
  if (i < 0) return t;
  final m = _fx.firstMatch(tags[i]! as String)!;
  return t.copyWith(
    currency: m.group(1),
    amountMinor: int.parse(m.group(2)!),
    tags: jsonEncode([...tags]..removeAt(i)),
  );
}

/// [t] (as loaded, in AED where a rate existed) in [home]. AED returns [t]
/// itself. Otherwise the stored row is converted with [rowInCurrency]; a row
/// with no rate stays in its own currency, which every total leaves out.
TxRow rowInHome(TxRow t, String home, PriceBook book) {
  if (home == 'AED') return t;
  final stored = storedRowOf(t);
  if (stored.currency == home) return stored;
  return rowInCurrency(stored, home, book);
}

/// [rows] in [home] (see [rowInHome]); the same list for AED.
List<TxRow> rowsInHome(List<TxRow> rows, String home, PriceBook book) =>
    home == 'AED' ? rows : [for (final t in rows) rowInHome(t, home, book)];

/// [minor] (AED fils, such as a split share or a balance) in [home] minor
/// units; unchanged for AED, null when there is no rate.
int? aedMinorInHome(int minor, String home, PriceBook book) {
  if (home == 'AED') return minor;
  final rate = book.fxTo('AED', home);
  return rate == null ? null : (minor * rate).round();
}
