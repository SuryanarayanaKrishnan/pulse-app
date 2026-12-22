/// What a policy or deposit email should do to the person's own records
/// (#554, #555): pure decisions, no I/O, no network.
///
/// Nothing here books a payment. A renewal date may move later on a policy
/// the mail clearly names (same insurer and the same last four characters
/// of the policy number), a deposit may roll to its new term, and
/// everything else becomes a suggestion the person accepts or dismisses.
library;

import '../../data/insurance_models.dart';
import 'dates.dart';
import 'deposit_mail.dart';
import 'holdings/holding_meta.dart';
import 'insurance_mail.dart';
import 'premium_match.dart' show insurerSimilarity, premiumMinNameScore;

/// Where a policy added from a mail keeps the last four characters of its
/// number, so the next mail about it is matched even when the person never
/// typed the full number.
const mailRefDetailKey = 'mailRefLast4';

String _alnum(String s) =>
    s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

/// The last four letters or digits of a reference ("5362/0445/971" gives
/// "5971"). Empty when there are none.
String refLast4(String s) {
  final n = _alnum(s);
  return n.length <= 4 ? n : n.substring(n.length - 4);
}

/// The last four characters a saved policy is known by: its number when
/// typed (what its masked number shows), else the reference a mail gave.
String? policyLast4(InsurancePolicy p) {
  final n = refLast4(p.policyNumber);
  if (n.isNotEmpty) return n;
  final m = p.details[mailRefDetailKey];
  final r = m == null ? '' : refLast4('$m');
  return r.isEmpty ? null : r;
}

/// The one saved policy [r] is about, or null when none or more than one
/// fits. Both the insurer and the last four characters must agree.
InsurancePolicy? matchPolicyForMail(
  InsuranceMailResult r,
  List<InsurancePolicy> policies,
) {
  final ref = r.policyRefLast4 == null ? '' : refLast4(r.policyRefLast4!);
  if (ref.isEmpty) return null;
  final hits = [
    for (final p in policies)
      if (policyLast4(p) == ref &&
          insurerSimilarity(p.insurer, r.insurer) >= premiumMinNameScore)
        p,
  ];
  return hits.length == 1 ? hits.single : null;
}

/// The word for the kind in "Add your motor policy": empty for other.
String policyKindWord(PolicyKind k) => switch (k) {
  PolicyKind.health => 'health',
  PolicyKind.lifeTerm || PolicyKind.lifeSavings => 'life',
  PolicyKind.motor => 'motor',
  PolicyKind.home => 'home',
  PolicyKind.travel => 'travel',
  PolicyKind.other => '',
};

sealed class InsuranceMailAction {
  const InsuranceMailAction();
}

/// Nothing to change (a claim update, a date that is not later, a savings
/// plan, a mail Pulse cannot tie to one policy).
class NoInsuranceAction extends InsuranceMailAction {
  const NoInsuranceAction();
}

/// Move [policy]'s renewal from [from] to the later [to].
class PolicyRenewalUpdate extends InsuranceMailAction {
  const PolicyRenewalUpdate(this.policy, this.from, this.to);
  final InsurancePolicy policy;
  final CalDate? from;
  final CalDate to;
}

/// Offer to add a policy Pulse does not have, prefilled from the mail.
/// [prefill] has an empty id, so saving it adds a new policy.
class PolicySuggestion extends InsuranceMailAction {
  const PolicySuggestion(this.key, this.prefill);
  final String key;
  final InsurancePolicy prefill;
}

/// A premium receipt for [policy]: link the ledger payment it describes,
/// never book another one.
class PremiumReceipt extends InsuranceMailAction {
  const PremiumReceipt(this.policy, this.amountMinor, this.paidOn);
  final InsurancePolicy policy;
  final int? amountMinor;
  final CalDate? paidOn;
}

/// The insurer says [policy] has ended (surrendered, cancelled, lapsed for
/// good). Only ever offered: the person confirms before its reminders stop,
/// and only on Plus, like every other suggestion read from mail.
///
/// It extends [NoInsuranceAction] so that a caller that does not show it
/// yet does nothing at all, which is the safe default.
class PolicyEndOffer extends NoInsuranceAction {
  const PolicyEndOffer(this.policy, this.reason);
  final InsurancePolicy policy;
  final PolicyEndReason reason;

  /// Stable id for the suggestion, so the same mail never offers it twice.
  String get key => 'ended|${policy.id}|${reason.name}';

  /// "Mark Acme policy as surrendered?"
  String get title {
    final name = policy.insurer.trim().isEmpty ? 'this' : policy.insurer.trim();
    return 'Mark $name policy as ${reason.word}?';
  }

  /// One line under the title, in plain words.
  String get detail =>
      'Your mail says this policy was ${reason.word}. Pulse stops its reminders once you confirm.';
}

/// What [r] should do, given the saved [policies]. [received] is the day
/// the mail arrived.
InsuranceMailAction planInsuranceMail(
  InsuranceMailResult r,
  List<InsurancePolicy> policies, {
  required CalDate received,
}) {
  if (r.kind == InsuranceMailKind.claimUpdate) return const NoInsuranceAction();
  final m = matchPolicyForMail(r, policies);
  if (r.kind == InsuranceMailKind.policyEnded) {
    // Never suggests adding a policy that has just ended, and never ends
    // one by itself: an offer on the one saved policy the mail names.
    return m == null
        ? const NoInsuranceAction()
        : PolicyEndOffer(m, r.endReason ?? PolicyEndReason.cancelled);
  }
  if (m != null) {
    if (r.kind == InsuranceMailKind.premiumPaid) {
      return PremiumReceipt(m, r.premiumMinor, r.paidOn ?? received);
    }
    // A savings plan's date is its maturity: never moved by a notice.
    if (m.kind == PolicyKind.lifeSavings) return const NoInsuranceAction();
    final to = r.renewsOn;
    if (to == null) return const NoInsuranceAction();
    // A date years away is a misread, not a renewal.
    if (to.daysSince(received) > 366 * 5) return const NoInsuranceAction();
    final from = m.renewsOn;
    if (from != null && !(to > from)) return const NoInsuranceAction();
    return PolicyRenewalUpdate(m, from, to);
  }
  final ref = r.policyRefLast4 == null ? '' : refLast4(r.policyRefLast4!);
  if (ref.isEmpty || r.insurer.trim().isEmpty) {
    return const NoInsuranceAction();
  }
  // The same insurer and number already saved under another insurer name
  // spelling is still "the one": never suggest a second copy.
  if (policies.any(
    (p) =>
        policyLast4(p) == ref &&
        insurerSimilarity(p.insurer, r.insurer) >= premiumMinNameScore,
  )) {
    return const NoInsuranceAction();
  }
  final renews = r.renewsOn;
  final currency = r.currency ?? r.sumInsuredCurrency ?? 'AED';
  return PolicySuggestion(
    'policy|${r.insurer.toLowerCase()}|$ref',
    InsurancePolicy(
      id: '',
      kind: r.policyKind,
      insurer: r.insurer,
      currency: currency,
      sumInsuredMinor:
          r.sumInsuredCurrency == null || r.sumInsuredCurrency == currency
          ? r.sumInsuredMinor
          : null,
      premiumMinor: r.currency == null || r.currency == currency
          ? r.premiumMinor
          : null,
      startOn: r.startOn,
      renewsOn: renews != null && renews > received ? renews : null,
      details: {mailRefDetailKey: ref},
    ),
  );
}

// ---- deposits ------------------------------------------------------------------

sealed class DepositMailAction {
  const DepositMailAction();
}

class NoDepositAction extends DepositMailAction {
  const NoDepositAction();
}

/// Offer to add a deposit, prefilled. [complete] is false when the mail
/// lacked the rate or a maturity date, so the sheet asks for them.
class DepositSuggestion extends DepositMailAction {
  const DepositSuggestion({
    required this.key,
    required this.meta,
    required this.currency,
    required this.complete,
    this.matchKey,
  });
  final String key;
  final DepositMeta meta;
  final String currency;
  final bool complete;

  /// Bank plus last four digits, kept once the deposit is added so later
  /// advices find it.
  final String? matchKey;
}

/// Roll [holding] into the new term the bank's renewal advice states.
class DepositRenewalUpdate extends DepositMailAction {
  const DepositRenewalUpdate(this.holding, this.meta);
  final ManualHolding holding;
  final DepositMeta meta;
}

/// The bank says [holding] matured or was closed: offer to mark it paid out.
class DepositCloseOffer extends DepositMailAction {
  const DepositCloseOffer(this.holding, this.advice);
  final ManualHolding holding;
  final DepositAdvice advice;
}

String _bankKey(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

bool _sameBank(String a, String b) {
  final x = _bankKey(a), y = _bankKey(b);
  if (x.isEmpty || y.isEmpty) return false;
  return x == y ||
      (x.length >= 4 && y.contains(x)) ||
      (y.length >= 4 && x.contains(y));
}

/// The one saved deposit [a] is about: by its bank and last four digits
/// when a mail added it ([keys]: match key to holding id), else by bank,
/// currency and amount (or, for a renewal, the old maturity day it rolled
/// over on). Null when none or more than one fits.
ManualHolding? matchDepositForAdvice(
  DepositAdvice a,
  List<ManualHolding> deposits,
  Map<String, String> keys,
) {
  final k = a.matchKey;
  if (k != null && keys[k] != null) {
    final byKey = deposits.where((h) => h.id == keys[k]).firstOrNull;
    if (byKey != null) return byKey;
  }
  final hits = <ManualHolding>[];
  for (final h in deposits) {
    final m = h.deposit;
    if (m == null) continue;
    final bank = m.bank.isEmpty ? h.name : m.bank;
    if (!_sameBank(bank, a.bank) || h.currency != a.currency) continue;
    // Held under a key of its own for another deposit: not this one.
    if (k != null && keys.entries.any((e) => e.value == h.id && e.key != k)) {
      continue;
    }
    final samePrincipal = m.principalMinor == a.principalMinor;
    final rolledOn =
        a.kind == DepositAdviceKind.renewed &&
        a.startOn != null &&
        m.maturesOn == a.startOn;
    if (samePrincipal || rolledOn) hits.add(h);
  }
  return hits.length == 1 ? hits.single : null;
}

/// What [a] should do, given the saved [deposits].
DepositMailAction planDepositAdvice(
  DepositAdvice a,
  List<ManualHolding> deposits,
  Map<String, String> keys, {
  required CalDate received,
}) {
  final held = matchDepositForAdvice(a, deposits, keys);
  switch (a.kind) {
    case DepositAdviceKind.matured:
    case DepositAdviceKind.closed:
      return held == null
          ? const NoDepositAction()
          : DepositCloseOffer(held, a);
    case DepositAdviceKind.renewed:
      if (held != null) {
        final fresh = depositMetaFromAdvice(a, fallbackStart: received);
        final old = held.deposit!;
        if (fresh == null || !(fresh.maturesOn > old.maturesOn)) {
          return const NoDepositAction();
        }
        return DepositRenewalUpdate(
          held,
          DepositMeta(
            bank: old.bank.isEmpty ? fresh.bank : old.bank,
            principalMinor: fresh.principalMinor,
            rateBps: fresh.rateBps,
            startOn: fresh.startOn,
            maturesOn: fresh.maturesOn,
            compounding: a.compounding ?? old.compounding,
            payout: a.payout ?? old.payout,
            autoRenew: a.autoRenew ?? old.autoRenew,
            documentId: old.documentId,
          ),
        );
      }
      return _suggest(a, received);
    case DepositAdviceKind.opened:
      if (held != null) return const NoDepositAction();
      return _suggest(a, received);
  }
}

DepositSuggestion _suggest(DepositAdvice a, CalDate received) {
  final full = depositMetaFromAdvice(a, fallbackStart: received);
  final start = a.startOn ?? received;
  final meta =
      full ??
      DepositMeta(
        bank: a.bank,
        principalMinor: a.principalMinor,
        rateBps: a.rateBps ?? 0,
        startOn: start,
        maturesOn: a.maturityDate != null && a.maturityDate! > start
            ? a.maturityDate!
            : addTenure(start, 12, 0),
        compounding:
            a.compounding ??
            (a.country == 'IN'
                ? Compounding.quarterly
                : Compounding.atMaturity),
        payout: a.payout ?? DepositPayout.cumulative,
        autoRenew: a.autoRenew ?? false,
      );
  return DepositSuggestion(
    key:
        'fd|${a.matchKey ?? '${_bankKey(a.bank)}|${a.principalMinor}|${start.toIso()}'}',
    meta: meta,
    currency: a.currency,
    complete: full != null,
    matchKey: a.matchKey,
  );
}
