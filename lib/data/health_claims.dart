/// Claim maths (#551): the policy year a date falls in, how much of the
/// annual limit approved claims have used, and which ledger credits look
/// like a claim being paid back. Nothing is linked here: the person confirms
/// each suggestion.
library;

import 'dart:math' as math;

import '../core/engine/dates.dart';
import 'health_cover.dart';
import 'insurance_models.dart';
import 'models.dart';

/// [anchor] moved by whole years, a 29 Feb landing on 28 Feb when needed.
CalDate plusYears(CalDate anchor, int years) {
  final y = anchor.year + years;
  final dim = DateTime.utc(y, anchor.month + 1, 0).day;
  return CalDate(y, anchor.month, math.min(anchor.day, dim));
}

/// One policy year: from [start] up to, not including, [end].
class PolicyYear {
  const PolicyYear(this.start, this.end);
  final CalDate start, end;
  bool contains(CalDate d) => d >= start && d < end;

  @override
  bool operator ==(Object other) =>
      other is PolicyYear && other.start == start && other.end == end;
  @override
  int get hashCode => Object.hash(start, end);
  @override
  String toString() => 'PolicyYear($start, $end)';
}

/// The policy year [on] falls in. Years run between anniversaries of the
/// renewal date (the start date when there is no renewal date). With
/// neither, the calendar year.
PolicyYear policyYearOf(InsurancePolicy p, CalDate on) {
  final anchor = p.renewsOn ?? p.startOn;
  if (anchor == null) {
    return PolicyYear(CalDate(on.year, 1, 1), CalDate(on.year + 1, 1, 1));
  }
  var k = on.year - anchor.year;
  var start = plusYears(anchor, k);
  if (start > on) {
    k--;
    start = plusYears(anchor, k);
  }
  return PolicyYear(start, plusYears(anchor, k + 1));
}

/// What a claim takes off the annual limit: the approved amount (else what
/// was paid back, else what was claimed) once the insurer has approved or
/// paid it. Submitted, waiting and rejected claims take nothing.
int claimUsedMinor(InsuranceClaim c) {
  if (c.status != ClaimStatus.approved && c.status != ClaimStatus.paid) {
    return 0;
  }
  return c.amountApprovedMinor ?? c.amountPaidMinor ?? c.amountClaimedMinor;
}

/// How much of a policy's annual limit is used in one policy year.
class LimitUse {
  const LimitUse({
    required this.year,
    required this.usedMinor,
    this.limitMinor,
    this.claimsCounted = 0,
  });
  final PolicyYear year;
  final int usedMinor;
  final int? limitMinor;
  final int claimsCounted;

  int? get leftMinor =>
      limitMinor == null ? null : math.max(0, limitMinor! - usedMinor);

  /// 0 to 1 (capped), or null with no limit set.
  double? get fraction {
    final l = limitMinor;
    if (l == null || l <= 0) return null;
    return math.min(1, usedMinor / l);
  }
}

/// The limit used in the policy year that holds [on], from approved and
/// paid claims in the policy's own currency.
LimitUse limitUsed(InsurancePolicy p, List<InsuranceClaim> claims, CalDate on) {
  final year = policyYearOf(p, on);
  var used = 0, n = 0;
  for (final c in claims) {
    if (c.policyId != p.id) continue;
    if (c.currency.toUpperCase() != p.currency.toUpperCase()) continue;
    if (!year.contains(c.claimedOn)) continue;
    final u = claimUsedMinor(c);
    if (u == 0) continue;
    used += u;
    n++;
  }
  return LimitUse(
    year: year,
    usedMinor: used,
    limitMinor: HealthCover.of(p).annualLimitMinor,
    claimsCounted: n,
  );
}

/// Credits within this share of the expected amount are suggested.
const reimbursementTolerance = 0.03;

/// Credits up to this many days after the claim date are suggested.
const reimbursementWindowDays = 60;

/// The amount a reimbursement is expected to be: approved, else claimed.
int expectedPaybackMinor(InsuranceClaim c) =>
    c.amountApprovedMinor ?? c.amountClaimedMinor;

/// Money coming in on the ledger that could be [claim] being paid back:
/// a credit in the claim's currency, within 3% of the approved amount, on
/// the claim date or up to 60 days after it, and not already linked to
/// another claim ([linkedElsewhere]). Closest amount first, then earliest.
List<Transaction> reimbursementSuggestions(
  InsuranceClaim claim,
  List<Transaction> ledger, {
  Set<String> linkedElsewhere = const {},
}) {
  final expected = expectedPaybackMinor(claim);
  if (expected <= 0) return const [];
  final slack = (expected * reimbursementTolerance).round();
  final last = claim.claimedOn.addDays(reimbursementWindowDays);
  final out = <(Transaction, int)>[];
  for (final t in ledger) {
    if (!(t.isIncome || t.refund)) continue;
    if (t.pendingHold || t.isOwnTransfer) continue;
    if (t.id == claim.paidTxId) continue;
    if (linkedElsewhere.contains(t.id)) continue;
    if (t.currency.toUpperCase() != claim.currency.toUpperCase()) continue;
    final day = toDubaiDate(t.date);
    if (day < claim.claimedOn || day > last) continue;
    final minor = (t.amount * 100).round();
    final diff = (minor - expected).abs();
    if (diff > slack) continue;
    out.add((t, diff));
  }
  out.sort((a, b) {
    final c = a.$2.compareTo(b.$2);
    return c != 0 ? c : a.$1.date.compareTo(b.$1.date);
  });
  return [for (final e in out) e.$1];
}

/// The claim after the person confirmed [t] as its payback: marked paid,
/// with the paid amount taken from the payment when none was typed.
InsuranceClaim linkReimbursement(InsuranceClaim c, Transaction t) => c.copyWith(
  paidTxId: t.id,
  status: ClaimStatus.paid,
  amountPaidMinor: c.amountPaidMinor ?? (t.amount * 100).round(),
);

/// The claim with its payback link taken off. It stays marked paid.
InsuranceClaim unlinkReimbursement(InsuranceClaim c) => InsuranceClaim(
  id: c.id,
  policyId: c.policyId,
  member: c.member,
  claimedOn: c.claimedOn,
  currency: c.currency,
  amountClaimedMinor: c.amountClaimedMinor,
  amountApprovedMinor: c.amountApprovedMinor,
  amountPaidMinor: c.amountPaidMinor,
  status: c.status,
  notes: c.notes,
);
