/// Policy and deposit emails on the Wealth tab (#554, #555), Plus only:
/// the reader the receipt scan hands each message to, the suggestions it
/// leaves, and the rows that show them under Upcoming.
///
/// Never silent, never a spend. A renewal date moves only on the one policy
/// the mail names, and only later, with a note. A new policy or deposit is
/// a suggestion that opens its sheet prefilled. A premium receipt only ties
/// the payment already on the ledger to its policy; the card or bank alert,
/// or the statement, books the money.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:material_ui/material_ui.dart';

import '../../core/ai/wealth_ai.dart';
import '../../core/ai/wealth_ai_providers.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/deposit_mail.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/engine/insurance_mail.dart';
import '../../core/engine/mail_wealth.dart';
import '../../core/engine/premium_match.dart'
    show insurerSimilarity, premiumMinNameScore;
import '../../core/engine/receipts/receipt_models.dart';
import '../../core/entitlement/entitlement.dart' show entitlementProvider;
import '../../core/entitlement/mail_access.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../../data/local/mail_suggestions.dart';
import '../../data/premium_service.dart';
import '../../data/providers.dart';
import '../../core/utils/app_clock.dart';
import '../insurance/insurance_providers.dart';
import '../insurance/policy_detail_screen.dart' show openPolicy;
import '../insurance/policy_end_sheet.dart' show showEndPolicySheet;
import '../insurance/policy_sheet.dart';
import '../insurance/premium_providers.dart'
    show premiumNotesProvider, premiumStateProvider;
import 'deposit_providers.dart';
import 'deposit_screens.dart';
import 'wealth_widgets.dart' show formatDate;

String _rate(int bps) {
  final s = (bps / 100).toStringAsFixed(2);
  return '${s.replaceFirst(RegExp(r'\.?0+$'), '')}%';
}

/// Reads one scanned message for policies and deposits. Returns true when
/// the message is one, so the receipt scan never books it as a spend.
class MailWealthReader {
  MailWealthReader({
    required this.insurance,
    required this.deposits,
    required this.premiums,
    required this.store,
    this.ai,
    MailAccess Function()? plan,
    DateTime Function()? clock,
  }) : _plan = plan ?? (() => MailGate.current),
       _clock = clock ?? AppClock.now;

  /// The on-device AI as a second reader for mail the rules flag as a
  /// policy or deposit but cannot read in full (#762). Null: rules only.
  /// What it reads is always offered, never saved by itself.
  final WealthMailAi? ai;

  /// What the AI made of the last mail, for tests and diagnostics.
  WealthAiReading? lastAi;

  final InsuranceService insurance;
  final DepositService deposits;
  final Future<PremiumService?> Function() premiums;
  final MailSuggestionStore store;
  final MailAccess Function() _plan;
  final DateTime Function() _clock;

  /// Something changed this run (a policy, a deposit or the list).
  bool changed = false;

  /// The plan the running scan was started with. A read can start before
  /// [MailGate] has caught up with the saved plan (a background read in a
  /// fresh start), so the scan passes it in; null falls back to the gate.
  MailAccess? scanPlan;

  Future<bool> read(ReceiptMessage m) async {
    var ins = detectInsuranceMail(
      from: m.from,
      subject: m.subject,
      body: m.detectorBody,
      receivedAt: m.receivedAt,
    );
    var dep = ins == null
        ? detectDepositAdvice(
            from: m.from,
            subject: m.subject,
            body: m.detectorBody,
          )
        : null;
    lastAi = null;
    final plus = (scanPlan ?? _plan()).reminders;
    // The rules run first. The AI sees only mail they flag as a policy or
    // deposit but cannot read in full, and only on Plus, where mail is read
    // for reminders at all.
    var assisted = false;
    var missing = const <String>[];
    final helper = ai;
    if (plus && helper != null) {
      try {
        final r = await helper.assist(
          from: m.from,
          subject: m.subject,
          body: m.detectorBody,
          insurance: ins,
          deposit: dep,
        );
        lastAi = r;
        if (r.aiAssisted) {
          ins = r.insurance;
          dep = ins == null ? r.deposit : null;
          assisted = true;
          missing = r.missing;
        }
      } on Object {
        // The AI never stops the rules' reading.
      }
    }
    if (ins == null && dep == null) return false;
    // Reading reminders from mail is Plus; on any other plan the mail is
    // still kept out of spending.
    if (!plus) return true;
    final received = toDubaiDate(m.receivedAt);
    try {
      if (ins != null) {
        await _insurance(ins, received, ai: assisted, missing: missing);
      } else {
        await _deposit(dep!, received, ai: assisted, missing: missing);
      }
    } on Object {
      // One mail that cannot be applied never stops the scan.
    }
    return true;
  }

  CalDate get _today => toDubaiDate(_clock());

  Future<void> _insurance(
    InsuranceMailResult r,
    CalDate received, {
    bool ai = false,
    List<String> missing = const [],
  }) async {
    final policies = await insurance.policies();
    final action = planInsuranceMail(r, policies, received: received);
    if (ai) return _insuranceFromAi(r, action, policies, received, missing);
    switch (action) {
      // Before NoInsuranceAction, which it extends.
      case PolicyEndOffer(:final policy, :final reason):
        changed |= await store.add(
          MailSuggestion(
            id: action.key,
            kind: MailSuggestionKind.endPolicy,
            title: action.title,
            detail: action.detail,
            date: received,
            seenOn: _today,
            refId: policy.id,
            data: {'reason': reason.name, 'on': received.toIso()},
          ),
        );
      case NoInsuranceAction():
        return;
      case PolicyRenewalUpdate(:final policy, :final from, :final to):
        await insurance.savePolicy(policy.copyWith(renewsOn: to));
        changed = true;
        await store.add(
          MailSuggestion(
            id: 'renewed|${policy.id}|${to.toIso()}',
            kind: MailSuggestionKind.policyRenewed,
            title: '${policyTitle(policy)} renewal updated',
            detail: from == null
                ? 'Renews ${formatDate(to)}, read from your mail.'
                : 'Now renews ${formatDate(to)}, not ${formatDate(from)}. Read from your mail.',
            date: to,
            seenOn: _today,
            refId: policy.id,
          ),
        );
      case PolicySuggestion(:final key, :final prefill):
        final word = policyKindWord(prefill.kind);
        final renews = prefill.renewsOn;
        changed |= await store.add(
          MailSuggestion(
            id: key,
            kind: MailSuggestionKind.addPolicy,
            title:
                'Add your ${word.isEmpty ? '' : '$word '}policy from ${prefill.insurer}?',
            detail: renews == null
                ? 'Found in your mail. Pulse reminds you before it renews.'
                : 'Renews ${formatDate(renews)}. Found in your mail.',
            date: renews ?? received,
            seenOn: _today,
            data: _policyJson(prefill),
          ),
        );
      case PremiumReceipt(:final policy, :final amountMinor, :final paidOn):
        await _linkPremium(policy, amountMinor, paidOn ?? received);
    }
  }

  /// Ties the payment the receipt describes to [policy]. When no payment on
  /// the ledger fits, nothing happens: the bank alert or the statement will
  /// bring it, and the premium card offers it then.
  Future<void> _linkPremium(
    InsurancePolicy policy,
    int? amountMinor,
    CalDate paidOn,
  ) async {
    final svc = await premiums();
    if (svc == null) return;
    final picks = [
      for (final c in await svc.suggestions(policy.id))
        if (c.debit.date.daysSince(paidOn).abs() <= 7 &&
            (amountMinor == null ||
                (c.amountInPolicyMinor - amountMinor).abs() <=
                    (amountMinor ~/ 100).clamp(100, 1 << 31)))
          c,
    ];
    if (picks.isEmpty) return;
    final c = picks.first;
    await svc.confirmLink(policy.id, c.debit.id);
    changed = true;
    await store.add(
      MailSuggestion(
        id: 'premium|${policy.id}|${c.debit.id}',
        kind: MailSuggestionKind.premiumLinked,
        title: 'Premium tied to ${policyTitle(policy)}',
        detail:
            'The receipt in your mail matches your ${policyMoney(c.debit.currency, c.debit.amountMinor)} payment on ${formatDate(c.debit.date)}. It is still counted once.',
        date: c.debit.date,
        seenOn: _today,
        refId: policy.id,
      ),
    );
  }

  Future<void> _deposit(
    DepositAdvice a,
    CalDate received, {
    bool ai = false,
    List<String> missing = const [],
  }) async {
    final views = await deposits.deposits();
    final action = planDepositAdvice(
      a,
      [for (final v in views) v.holding],
      await store.depositKeys(),
      received: received,
    );
    if (ai) {
      final routed = await _depositFromAi(action, received, missing);
      if (routed) return;
    }
    switch (action) {
      case NoDepositAction():
        return;
      case DepositSuggestion(
        :final key,
        :final meta,
        :final currency,
        :final complete,
        :final matchKey,
      ):
        // An advice that shows no amount must not read as zero.
        final money = meta.principalMinor > 0
            ? depositMoney(meta.principalMinor, currency)
            : 'Amount not shown';
        changed |= await store.add(
          MailSuggestion(
            id: key,
            kind: MailSuggestionKind.addDeposit,
            // "Opened / rolled over" with deposits at that bank: ask, never
            // offer a new one blindly (#628).
            title: action.askRenewal
                ? '${meta.bank} fixed deposit opened or renewed'
                : 'Add this fixed deposit?',
            detail: action.askRenewal
                ? '$money. $depositNewOrRenewalQuestion'
                : complete
                ? '${meta.bank}, $money at ${_rate(meta.rateBps)}, matures ${formatDate(meta.maturesOn)}. ${ai ? aiReadNote : 'Found in your mail.'}'
                : '${meta.bank}, $money. Found in your mail; add the rate and dates.${ai ? ' $aiReadNote' : ''}',
            date: action.askRenewal ? received : meta.maturesOn,
            seenOn: _today,
            data: {
              if (ai) 'ai': true,
              if (ai && missing.isNotEmpty) 'missing': missing,
              'meta': meta.toJson(),
              'currency': currency,
              'matchKey': ?matchKey,
              if (action.askRenewal) 'renewalOf': action.renewalCandidates,
              if (action.askRenewal && complete) 'rateKnown': true,
              'knownStart': ?action.knownStart?.toIso(),
              'knownMaturity': ?action.knownMaturity?.toIso(),
            },
          ),
        );
      case DepositRenewalUpdate(:final holding, :final meta):
        await deposits.save(
          id: holding.id,
          meta: meta,
          currency: holding.currency,
          owner: holding.owner,
          isPrivate: holding.isPrivate,
        );
        if (a.matchKey case final k?) await store.setDepositKey(k, holding.id);
        changed = true;
        final bank = meta.bank.isEmpty ? holding.name : meta.bank;
        await store.add(
          MailSuggestion(
            id: 'fd-renewed|${holding.id}|${meta.maturesOn.toIso()}',
            kind: MailSuggestionKind.depositRenewed,
            title: '$bank fixed deposit renewed',
            detail:
                'New term to ${formatDate(meta.maturesOn)} at ${_rate(meta.rateBps)}, read from your mail.',
            date: meta.maturesOn,
            seenOn: _today,
            refId: holding.id,
          ),
        );
      case DepositCloseOffer(:final holding, :final advice):
        if (advice.matchKey case final k?) {
          await store.setDepositKey(k, holding.id);
        }
        final m = holding.deposit!;
        final bank = m.bank.isEmpty ? holding.name : m.bank;
        final paid = advice.maturityAmountMinor;
        changed |= await store.add(
          MailSuggestion(
            id: 'fd-close|${holding.id}',
            kind: MailSuggestionKind.closeDeposit,
            title:
                '$bank fixed deposit ${advice.kind == DepositAdviceKind.closed ? 'was closed' : 'has matured'}',
            detail:
                '${paid == null ? 'The bank says it was paid out' : 'The bank paid out ${depositMoney(paid, holding.currency)}'}. Mark it as paid out?',
            date: received,
            seenOn: _today,
            refId: holding.id,
          ),
        );
    }
  }
  // ---- read with the AI's help (#762) -----------------------------------------

  /// An AI-assisted policy reading is only ever offered: a renewal date is
  /// asked about, not moved; a premium receipt is left to the premium card;
  /// a new policy with a field still missing is offered with the sheet
  /// asking for it.
  Future<void> _insuranceFromAi(
    InsuranceMailResult r,
    InsuranceMailAction action,
    List<InsurancePolicy> policies,
    CalDate received,
    List<String> missing,
  ) async {
    switch (action) {
      case PolicyEndOffer(:final policy, :final reason):
        changed |= await store.add(
          MailSuggestion(
            id: action.key,
            kind: MailSuggestionKind.endPolicy,
            title: action.title,
            detail: action.detail,
            date: received,
            seenOn: _today,
            refId: policy.id,
            data: {'reason': reason.name, 'on': received.toIso(), 'ai': true},
          ),
        );
      case PolicyRenewalUpdate(:final policy, :final from, :final to):
        changed |= await store.add(
          MailSuggestion(
            id: 'check-renewal|${policy.id}|${to.toIso()}',
            kind: MailSuggestionKind.checkMail,
            title: 'Update ${policyTitle(policy)} renewal date?',
            detail: from == null
                ? 'Your mail says it renews ${formatDate(to)}. $aiReadNote'
                : 'Your mail says ${formatDate(to)}, not ${formatDate(from)}. $aiReadNote',
            date: to,
            seenOn: _today,
            refId: policy.id,
            data: {'target': 'policy', 'renewsOn': to.toIso(), 'ai': true},
          ),
        );
      case PolicySuggestion(:final key, :final prefill):
        changed |= await store.add(_askPolicy(key, prefill, received, missing));
      case PremiumReceipt():
        // Tying a payment is a change: the premium card offers it instead.
        return;
      case NoInsuranceAction():
        // No policy number or insurer to tie it to: still offered, with the
        // sheet asking for what is missing, unless it is a saved policy's
        // news, an ended policy or a claim.
        final open =
            r.kind == InsuranceMailKind.renewalDue ||
            r.kind == InsuranceMailKind.policyIssued ||
            r.kind == InsuranceMailKind.premiumPaid;
        final unread =
            missing.contains('policy_number') || missing.contains('insurer');
        if (!open || !unread || r.insurer.trim().isEmpty) return;
        if (matchPolicyForMail(r, policies) != null) return;
        if (policies.any(
          (p) => insurerSimilarity(p.insurer, r.insurer) >= premiumMinNameScore,
        )) {
          // Maybe one already saved: never a second copy offered blind.
          return;
        }
        final renews = r.renewsOn;
        final prefill = InsurancePolicy(
          id: '',
          kind: r.policyKind,
          insurer: r.insurer,
          currency: r.currency ?? r.sumInsuredCurrency ?? 'AED',
          premiumMinor: r.premiumMinor,
          sumInsuredMinor:
              r.sumInsuredCurrency == null ||
                  r.sumInsuredCurrency == (r.currency ?? r.sumInsuredCurrency)
              ? r.sumInsuredMinor
              : null,
          startOn: r.startOn,
          renewsOn: renews != null && renews > received ? renews : null,
          details: const {},
        );
        changed |= await store.add(
          _askPolicy(
            'policy-ai|${r.insurer.toLowerCase()}|${r.kind.wire}|${received.toIso()}',
            prefill,
            received,
            missing,
          ),
        );
    }
  }

  MailSuggestion _askPolicy(
    String key,
    InsurancePolicy prefill,
    CalDate received,
    List<String> missing,
  ) {
    final word = policyKindWord(prefill.kind);
    final renews = prefill.renewsOn;
    final gaps = missingWords(missing);
    return MailSuggestion(
      id: key,
      kind: MailSuggestionKind.addPolicy,
      title:
          'Add your ${word.isEmpty ? '' : '$word '}policy from ${prefill.insurer}?',
      detail: gaps.isNotEmpty
          ? 'Found in your mail, without $gaps. Add it when you check the rest.'
          : renews == null
          ? 'Found in your mail. $aiReadNote'
          : 'Renews ${formatDate(renews)}. $aiReadNote',
      date: renews ?? received,
      seenOn: _today,
      data: {
        ..._policyJson(prefill),
        'ai': true,
        if (missing.isNotEmpty) 'missing': missing,
      },
    );
  }

  /// An AI-assisted deposit reading that would roll a saved deposit into a
  /// new term asks instead. Returns false for every other action, which
  /// already only offers (a new deposit, a payout to confirm).
  Future<bool> _depositFromAi(
    DepositMailAction action,
    CalDate received,
    List<String> missing,
  ) async {
    if (action is! DepositRenewalUpdate) return false;
    final h = action.holding;
    final meta = action.meta;
    final bank = meta.bank.isEmpty ? h.name : meta.bank;
    changed |= await store.add(
      MailSuggestion(
        id: 'check-fd|${h.id}|${meta.maturesOn.toIso()}',
        kind: MailSuggestionKind.checkMail,
        title: 'Update your $bank fixed deposit to its new term?',
        detail:
            'Your mail says it renewed to ${formatDate(meta.maturesOn)} at ${_rate(meta.rateBps)}. $aiReadNote',
        date: meta.maturesOn,
        seenOn: _today,
        refId: h.id,
        data: {
          'target': 'deposit',
          'meta': meta.toJson(),
          'currency': h.currency,
          'ai': true,
        },
      ),
    );
    return true;
  }
}

/// Said under every suggestion the on-device AI helped read (#762).
const aiReadNote = 'Read with on-device AI, so check it.';

/// The missing fields in plain words ("the policy number and renewal
/// date"); empty when none that the person can add.
String missingWords(List<String> missing) {
  const words = {
    'insurer': 'the insurer',
    'renews_on': 'the renewal date',
    'policy_number': 'the policy number',
    'premium': 'the premium',
    'currency': 'the currency',
    'bank': 'the bank',
    'principal': 'the amount',
    'rate': 'the rate',
    'matures_on': 'the maturity date',
    'deposit_number': 'the deposit number',
  };
  final w = [for (final f in missing) ?words[f]];
  if (w.isEmpty) return '';
  if (w.length == 1) return w.single;
  return '${w.sublist(0, w.length - 1).join(', ')} and ${w.last}';
}

Map<String, Object?> _policyJson(InsurancePolicy p) => {
  'kind': p.kind.wire,
  'insurer': p.insurer,
  'currency': p.currency,
  'premiumMinor': ?p.premiumMinor,
  'sumInsuredMinor': ?p.sumInsuredMinor,
  'startOn': ?p.startOn?.toIso(),
  'renewsOn': ?p.renewsOn?.toIso(),
  'ref': '${p.details[mailRefDetailKey] ?? ''}',
};

CalDate? _date(Object? v) {
  if (v is! String) return null;
  try {
    return CalDate.parse(v);
  } on Object {
    return null;
  }
}

int? _int(Object? v) => v is num ? v.toInt() : null;

/// The question an "opened / rolled over" advice asks (#628).
const depositNewOrRenewalQuestion = 'New deposit or a renewal of one you have?';

/// The saved deposits an "opened / rolled over" suggestion may renew, in
/// the order the reader ranked them. Deposits deleted since are left out.
List<DepositView> renewalChoices(MailSuggestion s, List<DepositView> all) {
  final ids = s.data['renewalOf'];
  if (ids is! List) return const [];
  final byId = {for (final v in all) v.id: v};
  return [for (final id in ids) ?byId['$id']];
}

/// The renewed term to prefill on [old] from an "opened / rolled over"
/// suggestion: what the mail stated, the rest carried on from [old].
DepositMeta renewalFromSuggestion(MailSuggestion s, DepositMeta old) {
  final d = depositFromSuggestion(s);
  final rateKnown = s.data['rateKnown'] == true;
  final fresh = d?.$1;
  return depositRenewalPrefill(
    old,
    principalMinor: fresh?.principalMinor ?? old.principalMinor,
    rateBps: fresh != null && (rateKnown || fresh.rateBps > 0)
        ? fresh.rateBps
        : null,
    startOn: _date(s.data['knownStart']),
    maturesOn: _date(s.data['knownMaturity']),
  );
}

/// The new policy a suggestion prefills (empty id: saving adds it).
InsurancePolicy policyFromSuggestion(MailSuggestion s) {
  final d = s.data;
  final ref = '${d['ref'] ?? ''}';
  return InsurancePolicy(
    id: '',
    kind: PolicyKind.fromWire('${d['kind']}'),
    insurer: '${d['insurer'] ?? ''}',
    currency: '${d['currency'] ?? 'AED'}',
    premiumMinor: _int(d['premiumMinor']),
    sumInsuredMinor: _int(d['sumInsuredMinor']),
    startOn: _date(d['startOn']),
    renewsOn: _date(d['renewsOn']),
    details: {if (ref.isNotEmpty) mailRefDetailKey: ref},
  );
}

/// The deposit a suggestion prefills, or null when its data is unreadable.
(DepositMeta, String)? depositFromSuggestion(MailSuggestion s) {
  final m = s.data['meta'];
  if (m is! Map) return null;
  final meta = DepositMeta.fromJson(Map<String, Object?>.from(m));
  if (meta == null) return null;
  return (meta, '${s.data['currency'] ?? 'AED'}');
}

// ---- providers -----------------------------------------------------------------

final mailSuggestionStoreProvider = Provider<MailSuggestionStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  return MailSuggestionStore(
    db == null ? MemoryMailSuggestionKv() : DbMailSuggestionKv(db),
  );
});

/// The reader the receipt scan hands every message to.
final mailWealthReaderProvider = Provider<MailWealthReader>(
  (ref) => MailWealthReader(
    insurance: ref.watch(insuranceServiceProvider),
    deposits: ref.watch(depositServiceProvider),
    // Built here rather than awaited from premiumServiceProvider: a scan
    // never waits for the price book. Without a cached one only AED
    // amounts compare, as on the premium card.
    premiums: () async {
      final book = ref.read(priceBookProvider).value;
      return PremiumService(
        store: ref.read(insuranceStoreProvider),
        repository: ref.read(repositoryProvider),
        budget: ref.read(budgetPlanServiceProvider),
        fx: (c) => book?.fx(c) ?? (c.toUpperCase() == 'AED' ? 1.0 : null),
      );
    },
    store: ref.watch(mailSuggestionStoreProvider),
    ai: ref.watch(wealthMailAiProvider),
  ),
);

/// What mail left to see, on Plus only: a free plan shows none, and keeps
/// them for when reminders from mail are on again.
final mailSuggestionsProvider = FutureProvider<List<MailSuggestion>>((
  ref,
) async {
  if (!MailAccess.of(ref.watch(entitlementProvider)).reminders) {
    return const [];
  }
  final store = ref.watch(mailSuggestionStoreProvider);
  return store.all(today: toDubaiDate(AppClock.now()));
});

/// Refreshes what a mail scan may have changed: the list, policies,
/// deposits and the premium cards.
void refreshAfterMailScan(void Function(ProviderOrFamily p) invalidate) {
  invalidate(mailSuggestionsProvider);
  invalidate(policiesProvider);
  invalidate(policyUpcomingProvider);
  invalidate(insuranceSummaryProvider);
  invalidate(depositsProvider);
  invalidate(depositUpcomingProvider);
  invalidate(premiumStateProvider);
  invalidate(premiumNotesProvider);
}

// ---- rows ----------------------------------------------------------------------

IconData _icon(MailSuggestionKind k) => switch (k) {
  MailSuggestionKind.addPolicy ||
  MailSuggestionKind.policyRenewed ||
  MailSuggestionKind.premiumLinked => Icons.shield_outlined,
  MailSuggestionKind.addDeposit ||
  MailSuggestionKind.depositRenewed ||
  MailSuggestionKind.closeDeposit => Icons.savings_outlined,
  MailSuggestionKind.endPolicy => Icons.do_not_disturb_on_outlined,
  MailSuggestionKind.checkMail => Icons.fact_check_outlined,
};

/// The mail rows at the top of Upcoming: suggestions to accept and notes on
/// what changed. Tap acts; the cross dismisses (a dismissed one never comes
/// back). Nothing shows on the free plan.
class MailSuggestionRows extends ConsumerWidget {
  const MailSuggestionRows({super.key, this.limit});

  /// Show only the first [limit] suggestions (the Wealth tab shows 3 and
  /// "See all" for the rest, #619); null shows every one.
  final int? limit;

  Future<void> _resolve(WidgetRef ref, MailSuggestion s) async {
    await ref.read(mailSuggestionStoreProvider).resolve(s.id);
    ref.invalidate(mailSuggestionsProvider);
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    MailSuggestion s,
  ) async {
    switch (s.kind) {
      case MailSuggestionKind.addPolicy:
        final id = await showPulseSheet<String>(
          context,
          full: true,
          builder: (_) => PolicySheet(initial: policyFromSuggestion(s)),
        );
        if (id != null) await _resolve(ref, s);
      case MailSuggestionKind.addDeposit:
        final d = depositFromSuggestion(s);
        if (d == null) return _resolve(ref, s);
        final (meta, currency) = d;
        ManualHolding? saved;
        final svc = ref.read(depositServiceProvider);
        if (s.data['renewalOf'] is List) {
          final choices = renewalChoices(
            s,
            await ref.read(depositsProvider.future),
          );
          if (choices.isNotEmpty) {
            if (!context.mounted) return;
            final pick = await showPulseSheet<_NewOrRenewal>(
              context,
              builder: (_) =>
                  _NewOrRenewalSheet(bank: meta.bank, choices: choices),
            );
            if (pick == null) return;
            if (pick.renews case final old?) {
              if (!context.mounted) return;
              await showPulseSheet<void>(
                context,
                full: true,
                builder: (_) => AddDepositSheet(
                  initial: DepositView(
                    holding: old.holding,
                    meta: renewalFromSuggestion(s, old.meta),
                    today: svc.today,
                  ),
                  onSaved: (h) => saved = h,
                ),
              );
              final h = saved;
              if (h == null) return;
              final key = s.data['matchKey'];
              final store = ref.read(mailSuggestionStoreProvider);
              if (key is String) await store.setDepositKey(key, h.id);
              await _resolve(ref, s);
              return;
            }
          }
        }
        if (!context.mounted) return;
        await showPulseSheet<void>(
          context,
          full: true,
          builder: (_) => AddDepositSheet(
            initial: DepositView(
              holding: ManualHolding(
                id: '',
                kind: DepositMeta.kind,
                name: meta.bank,
                currency: currency,
                meta: meta.toJson(),
              ),
              meta: meta,
              today: svc.today,
            ),
            onSaved: (h) => saved = h,
          ),
        );
        final h = saved;
        if (h == null) return;
        final key = s.data['matchKey'];
        final store = ref.read(mailSuggestionStoreProvider);
        if (key is String) await store.setDepositKey(key, h.id);
        await _resolve(ref, s);
      case MailSuggestionKind.closeDeposit:
        final list = await ref.read(depositsProvider.future);
        final v = list.where((x) => x.id == s.refId).firstOrNull;
        if (v == null) return _resolve(ref, s);
        if (!context.mounted) return;
        if (await confirmDeleteDeposit(context, ref, v, paidOut: true)) {
          await _resolve(ref, s);
        }
      case MailSuggestionKind.endPolicy:
        final list = await ref.read(policiesProvider.future);
        final p = list.where((x) => x.id == s.refId).firstOrNull;
        // Gone, or already marked by hand: nothing left to ask.
        if (p == null || p.isEnded) return _resolve(ref, s);
        if (!context.mounted) return;
        final done = await showEndPolicySheet(
          context,
          p,
          reason: PolicyEndReason.fromWire(s.data['reason']),
          on: _date(s.data['on']),
        );
        if (done) await _resolve(ref, s);
      case MailSuggestionKind.checkMail:
        await _check(context, ref, s);
      case MailSuggestionKind.policyRenewed:
      case MailSuggestionKind.premiumLinked:
        await openPolicy(context, s.refId);
      case MailSuggestionKind.depositRenewed:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DepositDetailScreen(depositId: s.refId),
          ),
        );
    }
  }

  /// A change the on-device AI read (#762): the saved policy or deposit's
  /// sheet opens with the new figures filled in, and nothing changes until
  /// the person saves it.
  Future<void> _check(
    BuildContext context,
    WidgetRef ref,
    MailSuggestion s,
  ) async {
    if (s.data['target'] == 'policy') {
      final list = await ref.read(policiesProvider.future);
      final p = list.where((x) => x.id == s.refId).firstOrNull;
      if (p == null || p.isEnded) return _resolve(ref, s);
      if (!context.mounted) return;
      final id = await showPulseSheet<String>(
        context,
        full: true,
        builder: (_) => PolicySheet(
          initial: p.copyWith(
            renewsOn: _date(s.data['renewsOn']) ?? p.renewsOn,
          ),
        ),
      );
      if (id != null) await _resolve(ref, s);
      return;
    }
    final list = await ref.read(depositsProvider.future);
    final v = list.where((x) => x.id == s.refId).firstOrNull;
    final d = depositFromSuggestion(s);
    if (v == null || d == null) return _resolve(ref, s);
    if (!context.mounted) return;
    ManualHolding? saved;
    await showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => AddDepositSheet(
        initial: DepositView(
          holding: v.holding,
          meta: d.$1,
          today: ref.read(depositServiceProvider).today,
        ),
        onSaved: (h) => saved = h,
      ),
    );
    if (saved != null) await _resolve(ref, s);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(mailSuggestionsProvider).value ?? const [];
    if (all.isEmpty) return const SizedBox.shrink();
    final list = limit == null ? all : all.take(limit!);
    final c = context.pc;
    return RowGroup(
      children: [
        for (final s in list)
          ListRow(
            key: Key('mail-suggestion-${s.kind.name}-${s.id}'),
            dense: true,
            leading: IconWell(
              _icon(s.kind),
              color: s.kind.isNote ? c.calm : c.accent,
            ),
            title: s.title,
            subtitle: s.detail,
            subtitleMaxLines: 3,
            stackTrailingOnLargeText: true,
            trailing: IconButton(
              key: Key('mail-suggestion-dismiss-${s.id}'),
              tooltip: s.kind.isNote ? 'Got it' : 'Not now',
              icon: Icon(Icons.close_rounded, size: 18, color: c.textTertiary),
              onPressed: () => _resolve(ref, s),
            ),
            onTap: () => _open(context, ref, s),
          ),
      ],
    );
  }
}

/// The answer to "New deposit or a renewal of one you have?": [renews] is
/// the saved deposit it renews, null for a new one.
class _NewOrRenewal {
  const _NewOrRenewal(this.renews);
  final DepositView? renews;
}

/// Asks whether an "opened / rolled over" advice is a new deposit or the
/// renewal of one already saved, listing those (#628).
class _NewOrRenewalSheet extends StatelessWidget {
  const _NewOrRenewalSheet({required this.bank, required this.choices});
  final String bank;
  final List<DepositView> choices;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SheetScaffold(
      title: depositNewOrRenewalQuestion,
      subtitle:
          'Your bank says a ${bank.isEmpty ? '' : '$bank '}deposit was opened or rolled over, not which.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            children: [
              ListRow(
                key: const Key('deposit-choice-new'),
                leading: IconWell(Icons.add_rounded, color: c.accent),
                title: 'A new deposit',
                subtitle: 'Add it as its own deposit',
                subtitleMaxLines: 2,
                chevron: true,
                onTap: () =>
                    Navigator.of(context).pop(const _NewOrRenewal(null)),
              ),
            ],
          ),
          const SectionHeader('A renewal of'),
          RowGroup(
            children: [
              for (final v in choices)
                ListRow(
                  key: Key('deposit-choice-renew-${v.id}'),
                  leading: IconWell(Icons.autorenew_rounded, color: c.calm),
                  title:
                      '${v.title}, ${depositMoney(v.meta.principalMinor, v.currency)}',
                  subtitle:
                      '${v.daysToMaturity < 0 ? 'Matured' : 'Matures'} ${formatDate(v.meta.maturesOn)}',
                  subtitleMaxLines: 2,
                  stackTrailingOnLargeText: true,
                  chevron: true,
                  onTap: () => Navigator.of(context).pop(_NewOrRenewal(v)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
