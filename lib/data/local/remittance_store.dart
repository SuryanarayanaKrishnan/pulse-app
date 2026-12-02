import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/remittance.dart';
import '../../core/engine/types.dart';
import 'database.dart';
import '../../core/utils/app_clock.dart';

List<String> _tags(TxRow t) => [
  for (final x in jsonDecode(t.tags) as List) '$x',
];

String? _tagValue(List<String> tags, String prefix) {
  for (final t in tags) {
    if (t.startsWith(prefix)) return t.substring(prefix.length);
  }
  return null;
}

/// How recent a transfer must be for today's mid-market rate to stand in for
/// the rate of that day.
const midRateWindow = Duration(days: 2);

/// The latest live mid-market rate for [ccy] (AED per unit) that was fetched
/// close enough to [postedAt] to describe it. Null when there is none: the
/// bundled demo values and old caches never count.
Future<double?> midRateFor(
  PulseDatabase db,
  String ccy,
  DateTime postedAt, {
  DateTime? now,
}) async {
  final clock = now ?? AppClock.now();
  if (clock.difference(postedAt).abs() > midRateWindow) return null;
  final row =
      await (db.select(db.priceCache)
            ..where((p) => p.symbol.equals('FX_${ccy.toUpperCase()}_AED')))
          .getSingleOrNull();
  if (row == null || row.status != 'live') return null;
  if (clock.difference(row.fetchedAt).abs() > midRateWindow) return null;
  if (row.source == 'bundled demo value' || row.price <= 0) return null;
  return row.price;
}

/// Looks at the stored line [txId] and, when it is money sent abroad, tags it
/// as a remittance with what the message said (destination, fee) and the
/// mid-market rate of the day when one is fresh. The line keeps its category
/// and budget treatment; the tracker reads it from the tags.
///
/// [text] is the full captured text when the caller has it.
Future<RemitHit?> detectRemittance(
  PulseDatabase db,
  String txId, {
  String? text,
  DateTime? now,
}) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null || t.deletedAt != null) return null;
  final tags = _tags(t);
  if (tags.contains(remittanceTag) || tags.contains('own_transfer')) {
    return null;
  }
  final direction = Direction.tryParse(t.direction) ?? Direction.debit;
  final hit = classifyRemittance(
    merchant: t.merchantRaw,
    text: text,
    direction: direction,
    currency: t.currency,
    amountMinor: t.amountMinor,
  );
  if (hit == null) return null;
  tags.addAll([remittanceTag, '$remProviderPrefix${hit.provider.id}']);
  if (hit.currency != null) tags.add('$remCurrencyPrefix${hit.currency}');
  if (hit.destMinor != null) tags.add('$remDestPrefix${hit.destMinor}');
  if (hit.feeMinor != null) tags.add('$remFeePrefix${hit.feeMinor}');
  if (hit.currency != null) {
    final mid = await midRateFor(db, hit.currency!, t.postedAt, now: now);
    if (mid != null) tags.add('$remMidPrefix$mid');
  }
  await (db.update(db.transactions)..where((r) => r.id.equals(txId))).write(
    TransactionsCompanion(tags: Value(jsonEncode(tags))),
  );
  return hit;
}

RemitEntry? _entry(TxRow t) {
  final tags = _tags(t);
  if (!tags.contains(remittanceTag) || t.direction != 'debit') return null;
  int? intOf(String p) => int.tryParse(_tagValue(tags, p) ?? '');
  return RemitEntry(
    id: t.id,
    date: t.postedAt.toUtc().add(const Duration(hours: 4)),
    aedMinor: t.amountMinor,
    providerId: _tagValue(tags, remProviderPrefix) ?? 'bank',
    currency: _tagValue(tags, remCurrencyPrefix),
    destMinor: intOf(remDestPrefix),
    feeMinor: intOf(remFeePrefix),
    midAedPerUnit: double.tryParse(_tagValue(tags, remMidPrefix) ?? ''),
  );
}

/// Every transfer tagged as money sent home, newest first.
Future<List<RemitEntry>> loadRemittances(PulseDatabase db) async {
  final rows =
      await (db.select(db.transactions)
            ..where(
              (x) => x.deletedAt.isNull() & x.tags.contains('"$remittanceTag"'),
            )
            ..orderBy([(x) => OrderingTerm.desc(x.postedAt)]))
          .get();
  return [for (final r in rows) ?_entry(r)];
}

/// "Not money sent home": takes the tracker's tags off, nothing else changes.
Future<void> unflagRemittance(PulseDatabase db, String txId) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null) return;
  final tags = _tags(t)
    ..removeWhere(
      (s) =>
          s == remittanceTag ||
          s.startsWith(remProviderPrefix) ||
          s.startsWith(remCurrencyPrefix) ||
          s.startsWith(remDestPrefix) ||
          s.startsWith(remFeePrefix) ||
          s.startsWith(remMidPrefix),
    );
  await (db.update(db.transactions)..where((r) => r.id.equals(txId))).write(
    TransactionsCompanion(tags: Value(jsonEncode(tags))),
  );
}

/// The person types what arrived (and the fee when they know it). The
/// mid-market rate is added when this transfer is recent enough for one.
Future<void> setRemittanceDetails(
  PulseDatabase db,
  String txId, {
  required String currency,
  required int destMinor,
  int? feeMinor,
  DateTime? now,
}) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null) return;
  final ccy = currency.toUpperCase();
  final tags = _tags(t)
    ..removeWhere(
      (s) =>
          s.startsWith(remCurrencyPrefix) ||
          s.startsWith(remDestPrefix) ||
          s.startsWith(remFeePrefix) ||
          s.startsWith(remMidPrefix),
    )
    ..addAll(['$remCurrencyPrefix$ccy', '$remDestPrefix$destMinor']);
  if (!tags.contains(remittanceTag)) tags.add(remittanceTag);
  if (feeMinor != null) tags.add('$remFeePrefix$feeMinor');
  final mid = await midRateFor(db, ccy, t.postedAt, now: now);
  if (mid != null) tags.add('$remMidPrefix$mid');
  await (db.update(db.transactions)..where((r) => r.id.equals(txId))).write(
    TransactionsCompanion(tags: Value(jsonEncode(tags))),
  );
}

/// "Mark as sent home": the person says this debit went abroad, whether or not
/// the detector knew the service. Anything the text still tells us (provider,
/// what arrived, fee) is kept; otherwise it is filed under "Other" and the
/// details can be typed in later. Returns false when it cannot be one (not a
/// debit, or already own-account money).
Future<bool> flagRemittance(
  PulseDatabase db,
  String txId, {
  String? text,
  DateTime? now,
}) async {
  final t = await (db.select(
    db.transactions,
  )..where((x) => x.id.equals(txId))).getSingleOrNull();
  if (t == null || t.deletedAt != null || t.direction != 'debit') return false;
  final tags = _tags(t);
  if (tags.contains(remittanceTag)) return true;
  if (tags.contains('own_transfer')) return false;
  final hit = classifyRemittance(
    merchant: t.merchantRaw,
    text: text ?? t.notes,
    direction: Direction.debit,
    currency: t.currency,
    amountMinor: t.amountMinor,
  );
  tags.addAll([
    remittanceTag,
    '$remProviderPrefix${hit?.provider.id ?? otherRemitProvider.id}',
  ]);
  if (hit?.currency != null) tags.add('$remCurrencyPrefix${hit!.currency}');
  if (hit?.destMinor != null) tags.add('$remDestPrefix${hit!.destMinor}');
  if (hit?.feeMinor != null) tags.add('$remFeePrefix${hit!.feeMinor}');
  if (hit?.currency != null) {
    final mid = await midRateFor(db, hit!.currency!, t.postedAt, now: now);
    if (mid != null) tags.add('$remMidPrefix$mid');
  }
  await (db.update(db.transactions)..where((r) => r.id.equals(txId))).write(
    TransactionsCompanion(tags: Value(jsonEncode(tags))),
  );
  return true;
}
