/// Storage for insurance policies and claims: the encrypted drift database,
/// or memory (demo data, web builds, tests).
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/dates.dart';
import '../insurance_models.dart';
import 'database.dart';
import 'ids.dart';

abstract class InsuranceStore {
  Future<List<InsurancePolicy>> policies();
  Future<InsurancePolicy> savePolicy(InsurancePolicy p);

  /// Soft delete; its claims go with it.
  Future<void> deletePolicy(String id);

  Future<List<InsuranceClaim>> claims({String? policyId});
  Future<InsuranceClaim> saveClaim(InsuranceClaim c);
  Future<void> deleteClaim(String id);

  /// Runs [run] as one database transaction: every write this store makes
  /// inside it lands together, or none does when it throws (#601, #602).
  Future<T> transaction<T>(Future<T> Function() run);
}

CalDate? _date(String? s) {
  if (s == null || s.isEmpty) return null;
  try {
    return CalDate.parse(s);
  } catch (_) {
    return null;
  }
}

List<String> _strings(String json) {
  try {
    return [for (final v in jsonDecode(json) as List) '$v'];
  } catch (_) {
    return const [];
  }
}

Map<String, Object?> _map(String json) {
  try {
    final v = jsonDecode(json);
    return v is Map ? v.cast<String, Object?>() : const {};
  } catch (_) {
    return const {};
  }
}

InsurancePolicy policyFromRow(InsurancePolicyRow r) => InsurancePolicy(
  id: r.id,
  kind: PolicyKind.fromWire(r.kind),
  insurer: r.insurer,
  planName: r.planName,
  policyNumber: r.policyNumber,
  holder: r.holder,
  members: _strings(r.members),
  currency: r.currency,
  sumInsuredMinor: r.sumInsuredMinor,
  premiumMinor: r.premiumMinor,
  premiumFrequency: PremiumFrequency.fromWire(r.premiumFrequency),
  startOn: _date(r.startOn),
  renewsOn: _date(r.renewsOn),
  maturesOn: _date(r.maturesOn),
  cashValueMinor: r.cashValueMinor,
  employerProvided: r.employerProvided,
  nominee: r.nominee,
  details: _map(r.details),
  filePaths: _strings(r.filePaths),
  notes: r.notes,
  notificationId: r.notificationId,
  owner: r.owner,
  isPrivate: r.isPrivate,
);

InsuranceClaim claimFromRow(InsuranceClaimRow r) => InsuranceClaim(
  id: r.id,
  policyId: r.policyId,
  member: r.member,
  claimedOn: _date(r.claimedOn) ?? const CalDate(1970, 1, 1),
  currency: r.currency,
  amountClaimedMinor: r.amountClaimedMinor,
  amountApprovedMinor: r.amountApprovedMinor,
  amountPaidMinor: r.amountPaidMinor,
  status: ClaimStatus.fromWire(r.status),
  paidTxId: r.paidTxId,
  notes: r.notes,
);

class LocalInsuranceStore implements InsuranceStore {
  LocalInsuranceStore(this.db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final PulseDatabase db;
  final DateTime Function() _clock;

  @override
  Future<List<InsurancePolicy>> policies() async => [
    for (final r
        in await (db.select(db.insurancePolicies)
              ..where((p) => p.deletedAt.isNull())
              ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
            .get())
      policyFromRow(r),
  ];

  @override
  Future<InsurancePolicy> savePolicy(InsurancePolicy p) async {
    final id = p.id.isEmpty ? newId() : p.id;
    await db
        .into(db.insurancePolicies)
        .insertOnConflictUpdate(
          InsurancePoliciesCompanion.insert(
            id: id,
            kind: p.kind.wire,
            insurer: p.insurer.trim(),
            planName: Value(p.planName.trim()),
            policyNumber: Value(p.policyNumber.trim()),
            holder: Value(p.holder.trim()),
            members: Value(jsonEncode(p.members)),
            currency: Value(p.currency),
            sumInsuredMinor: Value(p.sumInsuredMinor),
            premiumMinor: Value(p.premiumMinor),
            premiumFrequency: Value(p.premiumFrequency.wire),
            startOn: Value(p.startOn?.toIso()),
            renewsOn: Value(p.renewsOn?.toIso()),
            maturesOn: Value(p.maturesOn?.toIso()),
            cashValueMinor: Value(
              p.kind.canHoldValue ? p.cashValueMinor : null,
            ),
            employerProvided: Value(p.employerProvided),
            nominee: Value(p.nominee.trim()),
            details: Value(jsonEncode(p.details)),
            filePaths: Value(jsonEncode(p.filePaths)),
            notes: Value(p.notes),
            notificationId: Value(p.notificationId),
            owner: Value(p.owner),
            isPrivate: Value(p.isPrivate),
            updatedAt: Value(_clock().toUtc()),
            deletedAt: const Value(null),
          ),
        );
    final row = await (db.select(
      db.insurancePolicies,
    )..where((r) => r.id.equals(id))).getSingle();
    return policyFromRow(row);
  }

  @override
  Future<void> deletePolicy(String id) async {
    final now = Value(_clock().toUtc());
    await db.transaction(() async {
      await (db.update(db.insurancePolicies)..where((p) => p.id.equals(id)))
          .write(InsurancePoliciesCompanion(deletedAt: now));
      await (db.update(db.insuranceClaims)
            ..where((c) => c.policyId.equals(id) & c.deletedAt.isNull()))
          .write(InsuranceClaimsCompanion(deletedAt: now));
    });
  }

  @override
  Future<List<InsuranceClaim>> claims({String? policyId}) async {
    final q = db.select(db.insuranceClaims)
      ..where((c) => c.deletedAt.isNull())
      ..orderBy([(c) => OrderingTerm.desc(c.claimedOn)]);
    if (policyId != null) q.where((c) => c.policyId.equals(policyId));
    return [for (final r in await q.get()) claimFromRow(r)];
  }

  @override
  Future<InsuranceClaim> saveClaim(InsuranceClaim c) async {
    final id = c.id.isEmpty ? newId() : c.id;
    await db
        .into(db.insuranceClaims)
        .insertOnConflictUpdate(
          InsuranceClaimsCompanion.insert(
            id: id,
            policyId: c.policyId,
            member: Value(c.member),
            claimedOn: c.claimedOn.toIso(),
            currency: Value(c.currency),
            amountClaimedMinor: c.amountClaimedMinor,
            amountApprovedMinor: Value(c.amountApprovedMinor),
            amountPaidMinor: Value(c.amountPaidMinor),
            status: Value(c.status.wire),
            paidTxId: Value(c.paidTxId),
            notes: Value(c.notes),
            deletedAt: const Value(null),
          ),
        );
    final row = await (db.select(
      db.insuranceClaims,
    )..where((r) => r.id.equals(id))).getSingle();
    return claimFromRow(row);
  }

  @override
  Future<void> deleteClaim(String id) async {
    await (db.update(db.insuranceClaims)..where((c) => c.id.equals(id))).write(
      InsuranceClaimsCompanion(deletedAt: Value(_clock().toUtc())),
    );
  }

  @override
  Future<T> transaction<T>(Future<T> Function() run) => db.transaction(run);
}

/// Demo, web and tests.
class MemoryInsuranceStore implements InsuranceStore {
  final _policies = <String, InsurancePolicy>{};
  final _claims = <String, InsuranceClaim>{};

  @override
  Future<List<InsurancePolicy>> policies() async => [..._policies.values];

  @override
  Future<InsurancePolicy> savePolicy(InsurancePolicy p) async {
    final id = p.id.isEmpty ? newId() : p.id;
    final saved = InsurancePolicy(
      id: id,
      kind: p.kind,
      insurer: p.insurer.trim(),
      planName: p.planName,
      policyNumber: p.policyNumber,
      holder: p.holder,
      members: p.members,
      currency: p.currency,
      sumInsuredMinor: p.sumInsuredMinor,
      premiumMinor: p.premiumMinor,
      premiumFrequency: p.premiumFrequency,
      startOn: p.startOn,
      renewsOn: p.renewsOn,
      maturesOn: p.maturesOn,
      cashValueMinor: p.kind.canHoldValue ? p.cashValueMinor : null,
      employerProvided: p.employerProvided,
      nominee: p.nominee,
      details: p.details,
      filePaths: p.filePaths,
      notes: p.notes,
      notificationId: p.notificationId,
      owner: p.owner,
      isPrivate: p.isPrivate,
    );
    _policies[id] = saved;
    return saved;
  }

  @override
  Future<void> deletePolicy(String id) async {
    _policies.remove(id);
    _claims.removeWhere((_, c) => c.policyId == id);
  }

  @override
  Future<List<InsuranceClaim>> claims({String? policyId}) async => [
    for (final c in _claims.values)
      if (policyId == null || c.policyId == policyId) c,
  ]..sort((a, b) => b.claimedOn.compareTo(a.claimedOn));

  @override
  Future<InsuranceClaim> saveClaim(InsuranceClaim c) async {
    final id = c.id.isEmpty ? newId() : c.id;
    final saved = InsuranceClaim(
      id: id,
      policyId: c.policyId,
      member: c.member,
      claimedOn: c.claimedOn,
      currency: c.currency,
      amountClaimedMinor: c.amountClaimedMinor,
      amountApprovedMinor: c.amountApprovedMinor,
      amountPaidMinor: c.amountPaidMinor,
      status: c.status,
      paidTxId: c.paidTxId,
      notes: c.notes,
    );
    _claims[id] = saved;
    return saved;
  }

  @override
  Future<void> deleteClaim(String id) async => _claims.remove(id);

  @override
  Future<T> transaction<T>(Future<T> Function() run) async {
    final policies = Map.of(_policies), claims = Map.of(_claims);
    try {
      return await run();
    } catch (_) {
      _policies
        ..clear()
        ..addAll(policies);
      _claims
        ..clear()
        ..addAll(claims);
      rethrow;
    }
  }
}
