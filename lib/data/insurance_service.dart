/// Insurance policies on the phone (#550): saving and deleting, renewal
/// reminders 30, 7 and 1 days ahead, premium and renewal dates for Upcoming,
/// policy files in app-private storage, and a one-tap copy into the family
/// vault. Nothing here leaves the phone. The policy number is never put in a
/// notification, a log or an analytics event.
library;

import 'dart:math' as math;

import '../core/engine/dates.dart';
import '../core/engine/prices.dart';
import '../core/engine/valuation.dart';
import '../core/utils/app_clock.dart';
import '../core/vault/vault_models.dart';
import 'health_cover.dart';
import 'insurance_models.dart';
import 'local/attachments.dart';
import 'local/ids.dart';
import 'local/insurance_store.dart';
import 'local/reminder_ledger.dart';
import 'local/reminders.dart';
import 'vault_service.dart';

/// [claim] is an open claim (#551), listed until it is paid back or rejected.
enum PolicyUpcomingKind { renewal, maturity, premium, claim }

/// One insurance line in the Wealth "Upcoming" list.
class PolicyUpcoming {
  const PolicyUpcoming({
    required this.kind,
    required this.policyId,
    required this.title,
    required this.detail,
    required this.date,
    required this.status,
    this.amountMinor,
    this.currency = 'AED',
    this.claimId,
  });
  final PolicyUpcomingKind kind;
  final String policyId, title, detail;
  final CalDate date;
  final DueStatus status;

  /// The premium due, or the amount claimed, in the policy's currency.
  final int? amountMinor;
  final String currency;

  /// The open claim this line is for (claim lines only).
  final String? claimId;
}

/// What the compact Insurance card on Wealth shows.
class InsuranceSummary {
  const InsuranceSummary({
    required this.count,
    this.ended = 0,
    this.nextPolicy,
    this.nextDate,
    this.yearlyPremiumAedMinor = 0,
    this.mixedCurrencies = false,
    this.unconverted = 0,
    this.currency = 'AED',
    int? yearlyPremiumMinor,
    this.otherCurrencies = const [],
  }) : yearlyPremiumMinor = yearlyPremiumMinor ?? yearlyPremiumAedMinor;

  /// Policies still running. Ended ones are counted in [ended] only.
  final int count;

  /// Policies that have ended (#627): kept for their papers and claims.
  final int ended;
  final InsurancePolicy? nextPolicy;
  final CalDate? nextDate;

  /// Yearly premiums you pay yourself, in AED fils. Employer cover is left out.
  final int yearlyPremiumAedMinor;

  /// The home currency the summary totals in ("AED" or "INR", #621).
  final String currency;

  /// Yearly premiums you pay yourself, in [currency] minor units.
  final int yearlyPremiumMinor;

  /// True when some premiums were converted from another currency.
  final bool mixedCurrencies;

  /// The currencies converted into [currency], sorted ("AED", "INR").
  final List<String> otherCurrencies;

  /// Premiums left out because no exchange rate was known.
  final int unconverted;
}

/// The [ReminderLedger] group policies are kept under.
const policyLedgerGroup = 'policy';

/// Days before the renewal (or maturity) that a reminder fires.
const policyReminderDays = [30, 7, 1];

/// A short name for a policy: "Daman, Enhanced" or "Daman health".
String policyTitle(InsurancePolicy p) {
  final plan = p.planName.trim();
  if (plan.isNotEmpty) return '${p.insurer}, $plan';
  return '${p.insurer} ${p.kind.label.toLowerCase()}';
}

/// The date reminders are for: maturity for a savings plan, renewal otherwise
/// (each falling back to the other when it is the only one set).
CalDate? policyReminderDate(InsurancePolicy p) =>
    p.kind == PolicyKind.lifeSavings
    ? (p.maturesOn ?? p.renewsOn)
    : (p.renewsOn ?? p.maturesOn);

/// True when [policyReminderDate] is a maturity rather than a renewal.
bool policyDateIsMaturity(InsurancePolicy p) =>
    p.kind == PolicyKind.lifeSavings ? p.maturesOn != null : p.renewsOn == null;

/// Months between premiums, or null when there is no repeating premium.
int? premiumStepMonths(PremiumFrequency f) => switch (f) {
  PremiumFrequency.monthly => 1,
  PremiumFrequency.quarterly => 3,
  PremiumFrequency.halfYearly => 6,
  PremiumFrequency.yearly => 12,
  PremiumFrequency.single || PremiumFrequency.none => null,
};

CalDate _plusMonths(CalDate anchor, int months) {
  final idx = anchor.year * 12 + anchor.month - 1 + months;
  final y = idx ~/ 12, m = idx % 12 + 1;
  final dim = DateTime.utc(y, m + 1, 0).day;
  return CalDate(y, m, math.min(anchor.day, dim));
}

/// The first premium date on or after [today], counted from the start date
/// in steps of the premium frequency. Null with no start date, no premium,
/// employer cover, a one-off premium, or when the plan has matured.
CalDate? nextPremiumDate(InsurancePolicy p, CalDate today) {
  final start = p.startOn, step = premiumStepMonths(p.premiumFrequency);
  if (start == null || step == null) return null;
  if (p.employerProvided || p.premiumMinor == null) return null;
  if (p.isEnded) return null;
  CalDate next;
  if (start >= today) {
    next = start;
  } else {
    final months =
        (today.year * 12 + today.month) - (start.year * 12 + start.month);
    var k = months ~/ step;
    next = _plusMonths(start, k * step);
    while (next < today) {
      k++;
      next = _plusMonths(start, k * step);
    }
  }
  final end = p.maturesOn;
  if (end != null && next > end) return null;
  return next;
}

String _date(CalDate d) {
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

/// "AED 1,250" / "INR 12,000" from minor units.
String policyMoney(String currency, int minor) {
  final v = (minor / 100).round().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '$currency $v';
}

class InsuranceService {
  InsuranceService({
    required this.store,
    Reminders? reminders,
    AttachmentStorage? storage,
    ReminderLedger? ledger,
    DateTime Function()? clock,
  }) : reminders = reminders ?? const NoopReminders(),
       storage = storage ?? MemoryAttachmentStorage(),
       ledger = ledger ?? MemoryReminderLedger(),
       _clock = clock ?? AppClock.now;

  final InsuranceStore store;
  final Reminders reminders;
  final AttachmentStorage storage;
  final ReminderLedger ledger;
  final DateTime Function() _clock;

  CalDate get today => toDubaiDate(_clock());

  /// The notification ids of one policy's reminders, one per day in
  /// [policyReminderDays]. Derived from the id, so they survive a reinstall.
  static List<int> reminderIds(String policyId) => [
    for (final d in policyReminderDays)
      notificationIdFor('policy:$policyId:$d'),
  ];

  Future<List<InsurancePolicy>> policies() => store.policies();

  Future<InsurancePolicy?> policy(String id) async =>
      (await store.policies()).where((p) => p.id == id).firstOrNull;

  /// Saves the policy. [newFileSources] are temporary picker files copied
  /// into app-private storage; [removedFiles] are deleted from it. Its
  /// reminders are replaced to match the saved dates.
  Future<InsurancePolicy> savePolicy(
    InsurancePolicy p, {
    List<String> newFileSources = const [],
    List<String> removedFiles = const [],
  }) async {
    final copied = [for (final s in newFileSources) await storage.import(s)];
    final kept = [
      for (final f in p.filePaths)
        if (!removedFiles.contains(f)) f,
    ];
    final id = p.id.isEmpty ? newId() : p.id;
    final withFiles = InsurancePolicy(
      id: id,
      kind: p.kind,
      insurer: p.insurer,
      planName: p.planName,
      policyNumber: p.policyNumber,
      holder: p.holder,
      members: p.members,
      currency: p.currency,
      sumInsuredMinor: p.sumInsuredMinor,
      premiumMinor: p.employerProvided ? null : p.premiumMinor,
      premiumFrequency: p.premiumFrequency,
      startOn: p.startOn,
      renewsOn: p.renewsOn,
      maturesOn: p.maturesOn,
      cashValueMinor: p.cashValueMinor,
      employerProvided: p.employerProvided,
      nominee: p.nominee,
      details: p.details,
      filePaths: [...kept, ...copied],
      notes: p.notes,
      notificationId: reminderIds(id).first,
      owner: p.owner,
      isPrivate: p.isPrivate,
    );
    final saved = await store.savePolicy(withFiles);
    await storage.delete(removedFiles);
    await _schedule(saved);
    return saved;
  }

  /// Deletes the policy, its claims, its reminders and its files. Health
  /// top-ups that sit on it are kept and unlinked, unless [deleteTopUps].
  ///
  /// Killed anywhere, nothing is left half done (#601): the delete is marked
  /// first, the reminders are cancelled before the rows go, the unlinking
  /// and the delete land in one transaction, and the next app start
  /// finishes a marked delete ([rescheduleAll]).
  Future<void> deletePolicy(String id, {bool deleteTopUps = false}) async {
    final all = await store.policies();
    final gone = _deleteSet(id, all, deleteTopUps);
    for (final g in gone) {
      await ledger.mark(policyLedgerGroup, g, LedgerMark.deleting);
    }
    for (final g in gone) {
      await _cancel(g);
    }
    await _deleteRows(gone);
    for (final g in gone) {
      await ledger.drop(policyLedgerGroup, g);
    }
  }

  /// [id] and, with [withTopUps], every top-up resting on it (and on those).
  static List<String> _deleteSet(
    String id,
    List<InsurancePolicy> all,
    bool withTopUps,
  ) {
    final out = <String>[id];
    if (!withTopUps) return out;
    for (var i = 0; i < out.length; i++) {
      for (final t in topUpsOf(out[i], all)) {
        if (!out.contains(t.id)) out.add(t.id);
      }
    }
    return out;
  }

  /// Unlinks the top-ups left behind and deletes [ids] with their claims in
  /// one transaction, then deletes their files.
  Future<void> _deleteRows(List<String> ids) async {
    final files = <String>[];
    await store.transaction(() async {
      final all = await store.policies();
      final byId = {for (final p in all) p.id: p};
      for (final id in ids) {
        for (final t in topUpsOf(id, all)) {
          if (ids.contains(t.id)) continue;
          await store.savePolicy(
            t.copyWith(
              details: HealthCover.of(t).unlinked().writeTo(t.details),
            ),
          );
        }
      }
      for (final id in ids) {
        files.addAll(byId[id]?.filePaths ?? const []);
        await store.deletePolicy(id);
      }
    });
    if (files.isNotEmpty) await storage.delete(files);
  }

  Future<void> _cancel(String policyId) async {
    for (final n in reminderIds(policyId)) {
      await reminders.cancel(n);
    }
  }

  Future<void> _schedule(InsurancePolicy p, {bool mark = true}) async {
    if (mark) await ledger.mark(policyLedgerGroup, p.id, LedgerMark.scheduled);
    final ids = reminderIds(p.id);
    for (final n in ids) {
      await reminders.cancel(n);
    }
    // An ended policy has nothing left to remind about (#627).
    if (p.isEnded) return;
    final due = policyReminderDate(p);
    if (due == null) return;
    final verb = policyDateIsMaturity(p) ? 'matures' : 'renews';
    final now = _clock();
    for (var i = 0; i < policyReminderDays.length; i++) {
      final days = policyReminderDays[i];
      final at = reminderTime(due, days, now);
      if (at == null) continue;
      final when = days == 1 ? 'tomorrow' : 'in $days days';
      await reminders.schedule(
        id: ids[i],
        title: policyTitle(p),
        body:
            '${p.kind.label} policy $verb $when, on ${_date(due)}. Check the cover and premium before then.',
        at: at,
      );
    }
  }

  /// Re-registers every policy's reminders; safe on each app open (after a
  /// reboot, a restore or a clock change).
  ///
  /// First clears the reminders of policies that are gone and finishes a
  /// delete that was cut off ([sweepReminderLedger]).
  Future<void> rescheduleAll() async {
    final rows = await store.policies();
    final live = await sweepReminderLedger(
      ledger: ledger,
      group: policyLedgerGroup,
      live: {for (final p in rows) p.id},
      cancel: _cancel,
      finishDelete: (id) => _deleteRows([id]),
    );
    for (final p in rows) {
      if (live.contains(p.id)) await _schedule(p, mark: false);
    }
  }

  /// Marks [id] as ended on [on] (today when null) for [reason] (#627): its
  /// reminders are cancelled, it leaves Upcoming and the totals, and a
  /// savings plan's cash value leaves net worth. Its papers and claims stay.
  /// Null when there is no such policy.
  Future<InsurancePolicy?> endPolicy(
    String id, {
    required PolicyEndReason reason,
    CalDate? on,
  }) async {
    final p = await policy(id);
    if (p == null) return null;
    final cash = p.cashValueMinor;
    final details = {
      ...p.details,
      PolicyEndKeys.endedOn: (on ?? today).toIso(),
      PolicyEndKeys.endReason: reason.name,
      if (p.kind.canHoldValue && cash != null)
        PolicyEndKeys.cashValueAtEnd: cash,
    };
    final saved = await store.savePolicy(
      _withValue(p, details: details, cashValueMinor: null),
    );
    await _schedule(saved);
    return saved;
  }

  /// Undoes [endPolicy]: the policy runs again, with its reminders and, for
  /// a savings plan, the cash value it had when it ended.
  Future<InsurancePolicy?> reopenPolicy(String id) async {
    final p = await policy(id);
    if (p == null) return null;
    final kept = p.details[PolicyEndKeys.cashValueAtEnd];
    final details = {...p.details}
      ..remove(PolicyEndKeys.endedOn)
      ..remove(PolicyEndKeys.endReason)
      ..remove(PolicyEndKeys.cashValueAtEnd);
    final saved = await store.savePolicy(
      _withValue(
        p,
        details: details,
        cashValueMinor:
            p.cashValueMinor ??
            (p.kind.canHoldValue && kept is num ? kept.toInt() : null),
      ),
    );
    await _schedule(saved);
    return saved;
  }

  /// [p] with new [details] and a cash value that may be null (copyWith
  /// cannot clear one).
  static InsurancePolicy _withValue(
    InsurancePolicy p, {
    required Map<String, Object?> details,
    required int? cashValueMinor,
  }) => InsurancePolicy(
    id: p.id,
    kind: p.kind,
    insurer: p.insurer,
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
    cashValueMinor: cashValueMinor,
    employerProvided: p.employerProvided,
    nominee: p.nominee,
    details: details,
    filePaths: p.filePaths,
    notes: p.notes,
    notificationId: p.notificationId,
    owner: p.owner,
    isPrivate: p.isPrivate,
  );

  /// A policy's claims, newest first.
  Future<List<InsuranceClaim>> claims({String? policyId}) =>
      store.claims(policyId: policyId);

  /// Saves a claim in its policy's currency.
  Future<InsuranceClaim> saveClaim(InsuranceClaim c) async {
    final p = await policy(c.policyId);
    final fixed = p == null || p.currency == c.currency
        ? c
        : InsuranceClaim(
            id: c.id,
            policyId: c.policyId,
            member: c.member,
            claimedOn: c.claimedOn,
            currency: p.currency,
            amountClaimedMinor: c.amountClaimedMinor,
            amountApprovedMinor: c.amountApprovedMinor,
            amountPaidMinor: c.amountPaidMinor,
            status: c.status,
            paidTxId: c.paidTxId,
            notes: c.notes,
          );
    return store.saveClaim(fixed);
  }

  Future<void> deleteClaim(String id) => store.deleteClaim(id);

  /// Asks the OS for notification permission.
  Future<bool> requestReminderPermission() => reminders.requestPermission();

  /// Renewals, maturities and premium due dates in the next [withinDays]
  /// days, renewals missed in the last 30 days, and every open claim (until
  /// it is paid back or rejected), soonest first.
  Future<List<PolicyUpcoming>> upcoming({int withinDays = 31}) async {
    final t = today;
    final out = <PolicyUpcoming>[];
    final policies = await store.policies();
    final byId = {for (final p in policies) p.id: p};
    for (final c in await store.claims()) {
      final p = byId[c.policyId];
      if (p == null || !c.status.isOpen) continue;
      out.add(
        PolicyUpcoming(
          kind: PolicyUpcomingKind.claim,
          policyId: p.id,
          claimId: c.id,
          title: policyTitle(p),
          detail: claimUpcomingDetail(c),
          date: c.claimedOn,
          // The insurer waiting on you is the one that needs a look.
          status: c.status == ClaimStatus.infoRequested
              ? DueStatus.dueSoon
              : DueStatus.upcoming,
          amountMinor: c.amountClaimedMinor,
          currency: c.currency,
        ),
      );
    }
    for (final p in policies) {
      // An ended policy has no renewal or premium coming (#627). Its open
      // claims above still show: the insurer still owes the answer.
      if (p.isEnded) continue;
      final title = policyTitle(p);
      final due = policyReminderDate(p);
      if (due != null) {
        final d = due.daysSince(t);
        if (d <= withinDays && d >= -30) {
          final maturity = policyDateIsMaturity(p);
          out.add(
            PolicyUpcoming(
              kind: maturity
                  ? PolicyUpcomingKind.maturity
                  : PolicyUpcomingKind.renewal,
              policyId: p.id,
              title: title,
              detail:
                  '${maturity ? 'Matures' : (d < 0 ? 'Renewal was due' : 'Renews')} ${dueText(due, t)}',
              date: due,
              status: dueStatus(due, t),
            ),
          );
        }
      }
      final next = nextPremiumDate(p, t);
      if (next != null && next.daysSince(t) <= withinDays) {
        out.add(
          PolicyUpcoming(
            kind: PolicyUpcomingKind.premium,
            policyId: p.id,
            title: title,
            detail:
                'Premium ${policyMoney(p.currency, p.premiumMinor!)} ${dueText(next, t)}',
            date: next,
            // A regular payment, not something to worry about.
            status: DueStatus.upcoming,
            amountMinor: p.premiumMinor,
            currency: p.currency,
          ),
        );
      }
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  /// The compact numbers for the Wealth card, totalled in [home] (the home
  /// currency, #621). Premiums in another currency are converted with
  /// [book]; ones with no rate are counted in [InsuranceSummary.unconverted]
  /// rather than guessed. The AED total is kept alongside.
  InsuranceSummary summarise(
    List<InsurancePolicy> list,
    PriceBook? book, {
    String home = 'AED',
  }) {
    final t = today;
    final homeCode = home.toUpperCase();
    InsurancePolicy? nextP;
    CalDate? nextD;
    var totalAed = 0.0, totalHome = 0.0;
    var missing = 0;
    final others = <String>{};
    var ended = 0;
    for (final p in list) {
      if (p.isEnded) {
        ended++;
        continue;
      }
      final due = policyReminderDate(p);
      if (due != null && due >= t && (nextD == null || due < nextD)) {
        nextD = due;
        nextP = p;
      }
      final y = p.employerProvided ? null : p.yearlyPremiumMinor;
      if (y == null) continue;
      final cur = p.currency.toUpperCase();
      final toAed = cur == 'AED' ? 1.0 : book?.fx(cur);
      final toHome = cur == homeCode ? 1.0 : book?.fxTo(cur, homeCode);
      if (cur != homeCode) others.add(cur);
      if (toHome == null) {
        missing++;
      } else {
        totalHome += y * toHome;
      }
      if (toAed != null) totalAed += y * toAed;
    }
    return InsuranceSummary(
      count: list.length - ended,
      ended: ended,
      nextPolicy: nextP,
      nextDate: nextD,
      yearlyPremiumAedMinor: totalAed.round(),
      currency: homeCode,
      yearlyPremiumMinor: totalHome.round(),
      mixedCurrencies: others.isNotEmpty,
      otherCurrencies: others.toList()..sort(),
      unconverted: missing,
    );
  }
}

/// The Upcoming line for an open claim: "Claim AED 1,200 for Sample Person,
/// more info asked".
String claimUpcomingDetail(InsuranceClaim c) {
  final who = c.member.trim().isEmpty ? '' : ' for ${c.member.trim()}';
  final state = switch (c.status) {
    ClaimStatus.infoRequested => 'more info asked',
    ClaimStatus.approved => 'approved, not paid back yet',
    _ => 'waiting on the insurer',
  };
  return 'Claim ${policyMoney(c.currency, c.amountClaimedMinor)}$who, $state';
}

/// The vault link a policy's entry carries.
String policyVaultRef(String policyId) => 'policy:$policyId';

/// Adds [p] to the family vault as an insurance entry, unless an entry made
/// from it already exists. Returns the entry and whether it was new. The
/// policy number is not copied. Throws [VaultGuardException] when the vault
/// refuses the text.
Future<(VaultEntry, bool)> addPolicyToVault(
  VaultService vault,
  InsurancePolicy p, {
  DateTime? now,
}) async {
  final ref = policyVaultRef(p.id);
  final existing = (await vault.entries())
      .where((e) => e.sourceRef == ref)
      .firstOrNull;
  if (existing != null) return (existing, false);
  final at = (now ?? AppClock.now()).toUtc();
  final saved = await vault.saveEntry(
    VaultEntry(
      id: newId(),
      type: VaultType.insurance,
      institution: p.insurer.trim(),
      title: p.planName.trim().isEmpty ? p.kind.label : p.planName.trim(),
      nomineeName: p.nominee.trim(),
      sourceRef: ref,
      createdAt: at,
      updatedAt: at,
    ),
  );
  return (saved, true);
}
