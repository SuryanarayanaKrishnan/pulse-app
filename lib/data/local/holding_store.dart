/// Storage for rule-valued manual holdings (cars, deposits, bonds,
/// retirement accounts) in the `assets` table, with their typed details in
/// `assets.meta`. The plain typed assets keep going through the repository's
/// addAsset/updateAsset; this store is for the holdings with details.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/holdings/holding_meta.dart';
import 'database.dart';
import 'ids.dart';

abstract class HoldingStore {
  /// Live (not deleted) holdings, optionally of one `assets.kind`.
  Future<List<ManualHolding>> holdings({String? kind});
  Future<ManualHolding> saveHolding(ManualHolding h);

  /// Soft delete.
  Future<void> deleteHolding(String id);

  /// Runs [run] as one database transaction: every write this store makes
  /// inside it lands together, or none does when it throws (the app killed
  /// half way through an import, #605).
  Future<T> transaction<T>(Future<T> Function() run);
}

Map<String, Object?> _meta(String json) {
  try {
    final v = jsonDecode(json);
    return v is Map ? v.cast<String, Object?>() : const {};
  } catch (_) {
    return const {};
  }
}

ManualHolding holdingFromRow(AssetRow r) => ManualHolding(
  id: r.id,
  kind: r.kind,
  name: r.name,
  currency: r.currency,
  valueMinor: r.manualValueMinor ?? r.costBasisMinor,
  meta: _meta(r.meta),
  owner: r.owner,
  isPrivate: r.isPrivate,
);

class LocalHoldingStore implements HoldingStore {
  LocalHoldingStore(this.db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final PulseDatabase db;
  final DateTime Function() _clock;

  @override
  Future<List<ManualHolding>> holdings({String? kind}) async {
    final q = db.select(db.assets)
      ..where((a) => a.deletedAt.isNull())
      ..orderBy([(a) => OrderingTerm.asc(a.createdAt)]);
    if (kind != null) q.where((a) => a.kind.equals(kind));
    return [for (final r in await q.get()) holdingFromRow(r)];
  }

  @override
  Future<ManualHolding> saveHolding(ManualHolding h) async {
    final id = h.id.isEmpty ? newId() : h.id;
    await db
        .into(db.assets)
        .insertOnConflictUpdate(
          AssetsCompanion.insert(
            id: id,
            kind: h.kind,
            name: h.name.trim(),
            currency: Value(h.currency),
            manualValueMinor: Value(h.valueMinor),
            valuedAt: Value(_clock().toUtc()),
            meta: Value(jsonEncode(h.meta)),
            owner: Value(h.owner),
            isPrivate: Value(h.isPrivate),
            deletedAt: const Value(null),
          ),
        );
    final row = await (db.select(
      db.assets,
    )..where((a) => a.id.equals(id))).getSingle();
    return holdingFromRow(row);
  }

  @override
  Future<void> deleteHolding(String id) async {
    await (db.update(db.assets)..where((a) => a.id.equals(id))).write(
      AssetsCompanion(deletedAt: Value(_clock().toUtc())),
    );
  }

  @override
  Future<T> transaction<T>(Future<T> Function() run) => db.transaction(run);
}

/// Demo, web and tests.
class MemoryHoldingStore implements HoldingStore {
  final _rows = <String, ManualHolding>{};

  @override
  Future<List<ManualHolding>> holdings({String? kind}) async => [
    for (final h in _rows.values)
      if (kind == null || h.kind == kind) h,
  ];

  @override
  Future<ManualHolding> saveHolding(ManualHolding h) async {
    final saved = h.id.isEmpty
        ? ManualHolding(
            id: newId(),
            kind: h.kind,
            name: h.name.trim(),
            currency: h.currency,
            valueMinor: h.valueMinor,
            meta: h.meta,
            owner: h.owner,
            isPrivate: h.isPrivate,
          )
        : h;
    _rows[saved.id] = saved;
    return saved;
  }

  @override
  Future<void> deleteHolding(String id) async => _rows.remove(id);

  @override
  Future<T> transaction<T>(Future<T> Function() run) async {
    final before = Map.of(_rows);
    try {
      return await run();
    } catch (_) {
      _rows
        ..clear()
        ..addAll(before);
      rethrow;
    }
  }
}
