/// Premiums in the budget (#552): links ledger payments to the policy they
/// paid, notices a premium that has not shown up, and spreads a yearly or
/// half-yearly premium over the months as a flex sinking fund.
///
/// Linking never adds money: the payment stays the single ledger row it is,
/// and the policy only remembers its id. The one thing a link may change is
/// the row's category, and only once the person chose "Save for it monthly":
/// the premium then lands in the fund it was saved in, so the month it is
/// paid is not blown and nothing is counted twice.
library;

import '../core/engine/dates.dart';
import '../core/engine/flex_budget.dart';
import '../core/engine/pay_cycle.dart';
import '../core/engine/premium_match.dart';
import '../core/utils/app_clock.dart';
import 'budget_plan_service.dart';
import 'insurance_models.dart';
import 'insurance_service.dart';
import 'local/budget_plan_store.dart';
import 'local/insurance_store.dart';
import 'models.dart';
import 'repository.dart';

/// Keys this feature keeps in [InsurancePolicy.details].
abstract final class PremiumKeys {
  /// Ledger payment ids linked to the policy as its premium.
  static const txIds = 'premiumTxIds';

  /// The person confirmed a first match; later sure matches link by
  /// themselves.
  static const autoLink = 'autoLinkConfirmed';

  /// Payments the person said are not this premium.
  static const ignored = 'premiumIgnoredTxIds';

  /// The premium is saved for monthly in the sinking fund.
  static const fund = 'premiumFund';

  /// What the fund sets aside for this policy each month, AED fils.
  static const fundMonthly = 'premiumFundMonthlyMinor';

  /// Linked payments still to be filed under the fund: written together
  /// with the link, cleared once the payment is moved, so a kill in between
  /// is put right later ([PremiumService.repairFunds], #604).
  static const fundPending = 'premiumFundPendingTxIds';
}

/// The one budget category all premium sinking funds share, so the pickers
/// gain one line, not one per policy.
const premiumFundCategoryName = 'Insurance premiums';

List<String> _ids(Object? v) => v is List ? [for (final x in v) '$x'] : [];

/// The payment ids linked to [p].
List<String> linkedPremiumIds(InsurancePolicy p) =>
    _ids(p.details[PremiumKeys.txIds]);

bool _flag(Object? v) => v == true || v == 'true';

/// A ledger row as the matcher sees it, or null when it cannot be a premium
/// (money in, a refund, a transfer between own accounts, a pending hold).
LedgerDebit? ledgerDebitOf(Transaction t) {
  if (t.isIncome ||
      t.refund ||
      t.isOwnTransfer ||
      t.pendingHold ||
      t.category.isTransfer ||
      t.category.isIncome) {
    return null;
  }
  final f = t.foreign;
  return LedgerDebit(
    id: t.id,
    merchant: t.merchant,
    description: t.rawDescription,
    date: toDubaiDate(t.date),
    amountMinor: (t.amount * 100).round(),
    currency: t.currency,
    originalCurrency: f?.currency,
    originalMinor: f == null ? null : (f.amount * 100).round(),
  );
}

/// What the card on a policy shows.
class PremiumState {
  const PremiumState({
    required this.policy,
    required this.linked,
    required this.suggestion,
    required this.nextDue,
    required this.note,
    required this.fundOn,
    required this.fundMonthlyMinor,
    required this.canSaveMonthly,
  });
  final InsurancePolicy policy;

  /// Linked payments still on the ledger, newest first.
  final List<Transaction> linked;

  /// The surest match not yet linked or ignored, to ask about.
  final PremiumCandidate? suggestion;
  final CalDate? nextDue;
  final PremiumNote? note;
  final bool fundOn;

  /// What the fund sets aside for this policy each month, AED fils.
  final int fundMonthlyMinor;

  /// A yearly or half-yearly premium that is not saved for yet.
  final bool canSaveMonthly;
}

/// What "Save for it monthly" did.
class PremiumFundResult {
  const PremiumFundResult({
    required this.categoryId,
    required this.monthlyMinor,
    required this.created,
  });
  final String categoryId;

  /// This policy's share each month, AED fils.
  final int monthlyMinor;

  /// False when the policy was already saved for (nothing changed).
  final bool created;
}

/// Why "Save for it monthly" could not be done.
class PremiumFundException implements Exception {
  const PremiumFundException(this.message);
  final String message;
  @override
  String toString() => message;
}

class PremiumService {
  PremiumService({
    required this.store,
    required this.repository,
    required this.budget,
    double? Function(String currency)? fx,
    DateTime Function()? clock,
  }) : _fx = fx ?? _aedOnly,
       _clock = clock ?? AppClock.now;

  final InsuranceStore store;
  final PulseRepository repository;
  final BudgetPlanService budget;
  final double? Function(String currency) _fx;
  final DateTime Function() _clock;

  static double? _aedOnly(String c) => c.toUpperCase() == 'AED' ? 1.0 : null;

  CalDate get today => toDubaiDate(_clock());

  Future<InsurancePolicy?> _policy(String id) async =>
      (await store.policies()).where((p) => p.id == id).firstOrNull;

  Future<InsurancePolicy> _save(
    InsurancePolicy p,
    Map<String, Object?> changes,
  ) => store.savePolicy(p.copyWith(details: {...p.details, ...changes}));

  /// [txId] taken off [p]'s list of payments still to file under the fund.
  Map<String, Object?> _withoutPending(InsurancePolicy p, String txId) =>
      p.details.containsKey(PremiumKeys.fundPending)
      ? {
          PremiumKeys.fundPending: [
            for (final id in _ids(p.details[PremiumKeys.fundPending]))
              if (id != txId) id,
          ],
        }
      : const {};

  /// Payment ids linked to any policy, so one payment never pays two.
  Set<String> _allLinked(List<InsurancePolicy> list) => {
    for (final p in list) ...linkedPremiumIds(p),
  };

  /// Matches for [p] among [txs], leaving out payments linked to any policy
  /// and the ones the person ignored for this one.
  List<PremiumCandidate> _candidates(
    InsurancePolicy p,
    List<InsurancePolicy> all,
    List<Transaction> txs,
  ) => matchPremiums(
    p,
    [for (final t in txs) ?ledgerDebitOf(t)],
    fx: _fx,
    exclude: {..._allLinked(all), ..._ids(p.details[PremiumKeys.ignored])},
  );

  /// Payments that may be [policyId]'s premium, surest first.
  Future<List<PremiumCandidate>> suggestions(String policyId) async {
    final all = await store.policies();
    final p = all.where((x) => x.id == policyId).firstOrNull;
    if (p == null) return const [];
    return _candidates(p, all, await repository.transactions());
  }

  /// Everything the card shows for one policy. Sure matches for a policy the
  /// person already confirmed once are linked first.
  Future<PremiumState?> state(String policyId) async {
    await autoLink(policyId: policyId);
    var all = await store.policies();
    var p = all.where((x) => x.id == policyId).firstOrNull;
    if (p == null) return null;
    // A premium a kill left outside the fund it was saved in (#604). Read
    // from the policy itself, so a card with nothing pending costs nothing.
    final pending = _ids(p.details[PremiumKeys.fundPending]);
    if (_flag(p.details[PremiumKeys.fund]) && pending.isNotEmpty) {
      await _fileInFund(p.id, pending);
      all = await store.policies();
      p = all.where((x) => x.id == policyId).firstOrNull;
      if (p == null) return null;
    }
    final txs = await repository.transactions();
    final ids = linkedPremiumIds(p).toSet();
    final linked = [
      for (final t in txs)
        if (ids.contains(t.id)) t,
    ]..sort((a, b) => b.date.compareTo(a.date));
    final suggestion = _candidates(p, all, txs).firstOrNull;
    final fundOn = _flag(p.details[PremiumKeys.fund]);
    final monthly = p.details[PremiumKeys.fundMonthly];
    return PremiumState(
      policy: p,
      linked: linked,
      suggestion: suggestion,
      nextDue: paysPremium(p) ? nextPremiumDate(p, today) : null,
      note: _note(p, linked),
      fundOn: fundOn,
      fundMonthlyMinor: monthly is num ? monthly.toInt() : 0,
      canSaveMonthly:
          !fundOn &&
          paysPremium(p) &&
          (p.premiumFrequency == PremiumFrequency.yearly ||
              p.premiumFrequency == PremiumFrequency.halfYearly),
    );
  }

  PremiumNote? _note(InsurancePolicy p, List<Transaction> linked) =>
      missedPremiumNote(
        p,
        linkedDates: [for (final t in linked) toDubaiDate(t.date)],
        today: today,
        title: policyTitle(p),
        money: policyMoney,
        date: formatPremiumDate,
      );

  /// Gentle notes for premiums that have not shown up, across all policies.
  Future<List<PremiumNote>> notes() async {
    final txs = await repository.transactions();
    final byId = {for (final t in txs) t.id: t};
    return [
      for (final p in await store.policies())
        ?_note(p, [
          for (final id in linkedPremiumIds(p))
            if (byId[id] != null) byId[id]!,
        ]),
    ];
  }

  /// Links [txId] to [policyId] as its premium (the person said yes). The
  /// policy then links later sure matches by itself. A payment already
  /// linked to another policy is moved, never shared.
  ///
  /// Moving a payment writes both policies in one transaction (#602), so a
  /// kill in between never leaves it linked to neither. Filing it under the
  /// premiums fund comes after; a kill before that is put right the next
  /// time the policy's card opens ([repairFunds], #604).
  Future<InsurancePolicy?> confirmLink(String policyId, String txId) async {
    final all = await store.policies();
    final p = all.where((x) => x.id == policyId).firstOrNull;
    if (p == null) return null;
    final others = [
      for (final o in all)
        if (o.id != p.id && linkedPremiumIds(o).contains(txId)) o,
    ];
    final fundOn = _flag(p.details[PremiumKeys.fund]);
    Future<InsurancePolicy> write() async {
      for (final other in others) {
        await _save(other, {
          PremiumKeys.txIds: [
            for (final id in linkedPremiumIds(other))
              if (id != txId) id,
          ],
          ..._withoutPending(other, txId),
        });
      }
      return _save(p, {
        PremiumKeys.txIds: {...linkedPremiumIds(p), txId}.toList(),
        PremiumKeys.autoLink: true,
        PremiumKeys.ignored: [
          for (final id in _ids(p.details[PremiumKeys.ignored]))
            if (id != txId) id,
        ],
        if (fundOn)
          PremiumKeys.fundPending: {
            ..._ids(p.details[PremiumKeys.fundPending]),
            txId,
          }.toList(),
      });
    }

    // One write is atomic by itself; a move touches two policies.
    final saved = others.isEmpty
        ? await write()
        : await store.transaction(write);
    if (fundOn) await _fileInFund(saved.id, [txId]);
    return saved;
  }

  /// "Not this one": the payment is not offered for this policy again.
  Future<void> ignore(String policyId, String txId) async {
    final p = await _policy(policyId);
    if (p == null) return;
    await _save(p, {
      PremiumKeys.ignored: {
        ..._ids(p.details[PremiumKeys.ignored]),
        txId,
      }.toList(),
    });
  }

  /// Takes a link off. The payment stays on the ledger as it is.
  Future<void> unlink(String policyId, String txId) async {
    final p = await _policy(policyId);
    if (p == null) return;
    await _save(p, {
      PremiumKeys.txIds: [
        for (final id in linkedPremiumIds(p))
          if (id != txId) id,
      ],
      ..._withoutPending(p, txId),
    });
  }

  /// For each policy the person confirmed once (or just [policyId]), links
  /// the surest unlinked match per due date when it scores at least
  /// [premiumAutoLinkScore]. Returns how many were linked. Safe to call
  /// often: a linked payment is never offered again.
  Future<int> autoLink({String? policyId}) async {
    var all = await store.policies();
    final todo = [
      for (final p in all)
        if ((policyId == null || p.id == policyId) &&
            _flag(p.details[PremiumKeys.autoLink]))
          p.id,
    ];
    if (todo.isEmpty) return 0;
    final txs = await repository.transactions();
    var n = 0;
    for (final id in todo) {
      final p = all.firstWhere((x) => x.id == id);
      final linkedDue = <CalDate>{
        for (final t in txs)
          if (linkedPremiumIds(p).contains(t.id))
            ?premiumDueNear(p, toDubaiDate(t.date)),
      };
      final picked = <String>[];
      for (final c in _candidates(p, all, txs)) {
        if (c.score < premiumAutoLinkScore) continue;
        // One payment per due date: a second one is more likely something
        // else (a top-up, a different policy at the same insurer).
        if (!linkedDue.add(c.dueOn)) continue;
        picked.add(c.debit.id);
      }
      if (picked.isEmpty) continue;
      final fundOn = _flag(p.details[PremiumKeys.fund]);
      final saved = await _save(p, {
        PremiumKeys.txIds: {...linkedPremiumIds(p), ...picked}.toList(),
        if (fundOn)
          PremiumKeys.fundPending: {
            ..._ids(p.details[PremiumKeys.fundPending]),
            ...picked,
          }.toList(),
      });
      if (fundOn) await _fileInFund(saved.id, picked);
      n += picked.length;
      all = await store.policies();
    }
    return n;
  }

  /// This policy's premium per month in AED fils (yearly / 12), or null when
  /// no rate converts its currency.
  int? monthlyShareMinor(InsurancePolicy p) {
    final y = p.yearlyPremiumMinor;
    if (y == null || p.employerProvided) return null;
    final rate = _fx(p.currency);
    if (rate == null) return null;
    return (y * rate / 12).round();
  }

  /// "Save for this premium monthly": puts the premium into the shared
  /// Insurance premiums sinking fund, at its yearly cost spread over twelve
  /// months. Doing it twice changes nothing. Linked payments from this
  /// budget month on move into the fund, so the premium is paid from it.
  Future<PremiumFundResult> saveMonthly(String policyId) async {
    final p = await _policy(policyId);
    if (p == null) throw const PremiumFundException('Policy not found.');
    if (!paysPremium(p) ||
        (p.premiumFrequency != PremiumFrequency.yearly &&
            p.premiumFrequency != PremiumFrequency.halfYearly)) {
      throw const PremiumFundException(
        'Only a yearly or six monthly premium needs saving for.',
      );
    }
    final share = monthlyShareMinor(p);
    if (share == null) {
      throw PremiumFundException(
        'No ${p.currency} rate yet, so the monthly amount cannot be worked out. Try again when you are online.',
      );
    }
    final cat = await _fundCategory();
    final key = await budget.currentKey();
    if (_flag(p.details[PremiumKeys.fund])) {
      // Already marked: set the fund up again in case the first try was cut
      // off after the mark (#603). Doing it twice changes nothing.
      await _repairFund(p, cat.id);
      return PremiumFundResult(
        categoryId: cat.id,
        monthlyMinor: share,
        created: false,
      );
    }
    final toMove = await _fromMonth(linkedPremiumIds(p), key);
    final saved = await _save(p, {
      PremiumKeys.fund: true,
      PremiumKeys.fundMonthly: share,
      PremiumKeys.fundPending: toMove,
    });
    await _syncFund(cat.id, key);
    await _fileInFund(saved.id, toMove);
    return PremiumFundResult(
      categoryId: cat.id,
      monthlyMinor: share,
      created: true,
    );
  }

  /// Puts right what a kill can leave behind for policies saved for monthly
  /// (or just [policyId]): the fund's budget not set to every saved share
  /// (#603), and linked premiums still waiting to be filed under the fund
  /// (#604). Runs on app start; safe to call often: when nothing is off it
  /// writes nothing, and a payment the person moved out of the fund by hand
  /// stays where it is.
  Future<void> repairFunds({String? policyId}) async {
    final saving = [
      for (final p in await store.policies())
        if ((policyId == null || p.id == policyId) &&
            _flag(p.details[PremiumKeys.fund]))
          p,
    ];
    if (saving.isEmpty) return;
    final cat = await _fundCategory();
    for (final p in saving) {
      await _repairFund(p, cat.id);
    }
  }

  Future<void> _repairFund(InsurancePolicy p, String categoryId) async {
    var monthly = 0;
    for (final x in await store.policies()) {
      if (!_flag(x.details[PremiumKeys.fund])) continue;
      final v = x.details[PremiumKeys.fundMonthly];
      if (v is num) monthly += v.toInt();
    }
    final plan = (await budget.store.categories())
        .where((c) => c.id == categoryId)
        .firstOrNull;
    if (plan == null ||
        plan.cycleCostMinor != monthly * 12 ||
        plan.cycleMonths != 12 ||
        plan.group != BudgetGroup.nonMonthly) {
      await _syncFund(categoryId, await budget.currentKey());
    }
    final pending = _ids(p.details[PremiumKeys.fundPending]);
    if (pending.isNotEmpty) await _fileInFund(p.id, pending);
  }

  /// Moves [txIds] into the fund, then clears them from the policy's
  /// pending list.
  Future<void> _fileInFund(String policyId, List<String> txIds) async {
    await _moveIntoFund(txIds, since: null);
    final p = await _policy(policyId);
    if (p == null) return;
    final was = _ids(p.details[PremiumKeys.fundPending]);
    final left = [
      for (final id in was)
        if (!txIds.contains(id)) id,
    ];
    if (left.length != was.length) {
      await _save(p, {PremiumKeys.fundPending: left});
    }
  }

  /// The ones of [txIds] still on the ledger and dated in budget month
  /// [since] or later.
  Future<List<String>> _fromMonth(List<String> txIds, String since) async {
    if (txIds.isEmpty) return const [];
    final ids = txIds.toSet();
    final pd = await budget.currentPayday();
    return [
      for (final t in await repository.transactions())
        if (ids.contains(t.id) &&
            cycleKeyFor(toDubaiDate(t.date), pd).compareTo(since) >= 0)
          t.id,
    ];
  }

  /// Stops saving for [policyId]; the fund keeps what it already holds.
  Future<void> stopSaving(String policyId) async {
    final p = await _policy(policyId);
    if (p == null || !_flag(p.details[PremiumKeys.fund])) return;
    await _save(p, {
      PremiumKeys.fund: false,
      PremiumKeys.fundMonthly: 0,
      if (p.details.containsKey(PremiumKeys.fundPending))
        PremiumKeys.fundPending: const <String>[],
    });
    final cat = await _existingFundCategory();
    if (cat != null) await _syncFund(cat.id, await budget.currentKey());
  }

  Future<SpendCategory?> _existingFundCategory() async =>
      (await repository.categories())
          .where(
            (c) =>
                c.custom &&
                !c.isIncome &&
                c.label.toLowerCase() == premiumFundCategoryName.toLowerCase(),
          )
          .firstOrNull;

  Future<SpendCategory> _fundCategory() async =>
      await _existingFundCategory() ??
      await repository.createCategory(
        name: premiumFundCategoryName,
        iconKey: 'umbrella',
      );

  /// Sets the fund's yearly cost to the sum of every saved policy's share.
  Future<void> _syncFund(String categoryId, String monthKey) async {
    var monthly = 0;
    for (final p in await store.policies()) {
      if (!_flag(p.details[PremiumKeys.fund])) continue;
      final v = p.details[PremiumKeys.fundMonthly];
      if (v is num) monthly += v.toInt();
    }
    final plans = await budget.store.categories();
    final existing = plans.where((c) => c.id == categoryId).firstOrNull;
    final base =
        existing ??
        CategoryPlan(
          id: categoryId,
          group: BudgetGroup.nonMonthly,
          groupChosen: true,
        );
    await budget.saveCategoryPlan(
      base.copyWith(
        group: BudgetGroup.nonMonthly,
        cycleMonths: 12,
        cycleCostMinor: monthly * 12,
        rolloverStart: base.rolloverStart ?? monthKey,
      ),
    );
  }

  /// Files the linked payments under the fund's category, so the premium is
  /// spent from what was saved. Only payments from [since] (a budget month
  /// key) on, when given. The row stays one row.
  Future<void> _moveIntoFund(Iterable<String> txIds, {String? since}) async {
    final ids = txIds.toSet();
    if (ids.isEmpty) return;
    final cat = await _existingFundCategory();
    if (cat == null) return;
    final pd = await budget.currentPayday();
    for (final t in await repository.transactions()) {
      if (!ids.contains(t.id) || t.category.id == cat.id) continue;
      if (since != null &&
          cycleKeyFor(toDubaiDate(t.date), pd).compareTo(since) < 0) {
        continue;
      }
      await repository.recategorise(t.id, cat);
    }
  }
}

/// "1 Dec 2026".
String formatPremiumDate(CalDate d) {
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}
