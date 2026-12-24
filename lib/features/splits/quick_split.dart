import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/prices.dart' show bundledPriceBook;
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/home_currency_providers.dart';
import '../../data/local/splits_store.dart'
    show NewGroupMember, splitCurrencies;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../data/splits_util.dart';

/// One tap: split your payment [tx] half and half with [person]. Only your
/// half then counts in your budget; the other half shows as owed to you.
///
/// Their group may be kept in another currency than [tx] (#632): the split
/// is then converted at the payment's own rate when it carries one, else at
/// [bookRate] (today's cached rate; the bundled rates when not given), and
/// what was paid is kept beside it. "What was paid" is the currency the
/// payment was made in (#633: a typed ₹ payment is ₹ even in an AED home),
/// so a rupee payment in a rupee group needs no conversion at all.
Future<SplitExpense> splitHalfWith(
  PulseRepository repo,
  Transaction tx,
  SplitPerson person, {
  double? Function(String from, String to)? bookRate,
}) async {
  final (paidIn, paid) = paidAsForSplit(tx);
  final half = _withAmount(halfWith(tx, person), paid);
  final group = (await repo.splitGroups())
      .where((g) => g.id == person.groupId)
      .firstOrNull;
  final to = group?.currency ?? paidIn;
  if (to == paidIn) return repo.addSplitExpense(person.groupId, half);
  final rate = paymentRate(tx, paidIn, to, bookRate ?? bundledPriceBook().fxTo);
  if (rate == null) {
    throw ApiException(
      message:
          'There is no rate from $paidIn to $to yet, so this cannot '
          'go in ${group?.title ?? 'that split'}. Try again once prices have '
          'loaded.',
      code: 'no_rate',
    );
  }
  return repo.addSplitExpense(
    person.groupId,
    inGroupCurrency(half, from: paidIn, to: to, rate: rate),
  );
}

/// The currency and amount [tx] was paid in, for a split (#632, #633): what
/// was charged when that is a currency a split group can be kept in (AED or
/// INR), else the payment's own figure.
(String, double) paidAsForSplit(Transaction tx) {
  final charged = tx.chargedCurrency.toUpperCase();
  if (charged != tx.currency.toUpperCase() &&
      splitCurrencies.contains(charged) &&
      tx.chargedAmount > 0) {
    return (charged, tx.chargedAmount);
  }
  return (tx.currency.toUpperCase(), tx.amount);
}

SplitExpense _withAmount(SplitExpense e, double amount) => amount == e.amount
    ? e
    : SplitExpense(
        id: e.id,
        title: e.title,
        paidBy: e.paidBy,
        amount: amount,
        participants: e.participants,
        date: e.date,
        transactionId: e.transactionId,
      );

/// Someone you have not split with before: a two-person group, you and
/// them, kept on this phone.
Future<SplitPerson> addSplitPerson(PulseRepository repo, String name) async {
  final clean = name.trim();
  if (repo is SplitPeopleLedger) {
    final ledger = repo as SplitPeopleLedger;
    final f = await ledger.addSplitFriend(clean);
    final d = await ledger.directSplitWith([f.id]);
    final m = d.members.firstWhere((m) => m.personId == f.id);
    return SplitPerson(groupId: d.id, memberId: m.id, name: m.name);
  }
  final g = await repo.createSplitGroup(
    name: clean,
    emoji: '🙂',
    members: [NewGroupMember(name: clean)],
  );
  final m = g.members.firstWhere((m) => m.id != 'me');
  return SplitPerson(groupId: g.id, memberId: m.id, name: m.name);
}

/// The line under a split: what is yours and what they owe, in plain words,
/// in [currency] (the payment's).
String shareLine(
  double amount,
  double mine,
  String name, {
  String currency = 'AED',
}) =>
    'Your share ${Money.fmt(mine, currency)} · $name owes you '
    '${Money.fmt(amount - mine, currency)}';

/// Split [tx] with [person] and say so, with Undo. Used by the one-tap
/// buttons on a payment.
Future<void> quickSplitAndTell(
  BuildContext context,
  WidgetRef ref,
  Transaction tx,
  SplitPerson person,
) async {
  final repo = ref.read(repositoryProvider);
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final SplitExpense saved;
  try {
    saved = await splitHalfWith(
      repo,
      tx,
      person,
      bookRate: ref.read(homeMoneyProvider).book.fxTo,
    );
  } on ApiException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    return;
  } on Object {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not split that. Try again.')),
    );
    return;
  }
  ref.read(analyticsProvider).track(AnalyticsEvent.splitExpenseAdded);
  invalidateLedger(ref);
  // In what was paid, as the payment's own row reads (#633).
  final (paidIn, paid) = paidAsForSplit(tx);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // An action would keep it up for good (and queue every later
        // note behind it): let it go like any other.
        persist: false,
        content: Text(shareLine(paid, paid / 2, person.name, currency: paidIn)),
        action: repo is SplitLedger
            ? SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  await (repo as SplitLedger).deleteSplitExpense(
                    person.groupId,
                    saved.id,
                  );
                  invalidateLedgerIn(container);
                },
              )
            : null,
      ),
    );
}

/// The "Split with" row of buttons: the people you split with most, then
/// "Someone new". [selected] is highlighted; [onPick] gets the person (or
/// null for Someone new).
class SplitWithChips extends StatelessWidget {
  const SplitWithChips({
    super.key,
    required this.people,
    required this.onPick,
    this.selected,
    this.max = 4,
    this.newLabel = 'Someone new',
  });
  final List<SplitPerson> people;
  final void Function(SplitPerson? person) onPick;
  final String? selected;
  final int max;
  final String newLabel;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: Space.sm,
    children: [
      for (final p in people.take(max))
        Pill(
          p.name,
          key: ValueKey('split-with-${p.name}'),
          selected: selected == p.name,
          onTap: () => onPick(p),
        ),
      Pill(
        newLabel,
        key: const Key('split-with-new'),
        icon: Icons.add_rounded,
        selected: false,
        onTap: () => onPick(null),
      ),
    ],
  );
}

/// One tap: everything between you and [name] is settled (they paid you
/// back, or you paid them). Says so, with Undo.
Future<void> settleUpAndTell(
  BuildContext context,
  WidgetRef ref,
  List<SplitGroup> groups,
  String name,
  double balance, {
  String? key,
}) async {
  final repo = ref.read(repositoryProvider);
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final done = <(String, String)>[];
  // What was settled in each currency and which way (#632): groups keep
  // their own currency.
  final paidIn = <String, double>{}, paidOut = <String, double>{};
  final currencyOf = {for (final g in groups) g.id: g.currency};
  try {
    for (final (groupId, s) in settleUpWith(groups, name, key: key)) {
      final rec = await repo.markSettlementPaid(
        groupId,
        from: s.from,
        to: s.to,
        amount: s.amount,
      );
      await repo.confirmSettlement(groupId, rec.id);
      done.add((groupId, rec.id));
      final ccy = currencyOf[groupId] ?? 'AED';
      final into = s.to == 'me' ? paidIn : paidOut;
      into[ccy] = (into[ccy] ?? 0) + s.amount;
    }
  } on Object {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not settle that. Try again.')),
    );
  }
  if (done.isEmpty) return;
  ref.read(analyticsProvider).track(AnalyticsEvent.firstSplitSettled);
  invalidateLedger(ref);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // An action would keep it up for good (and queue every later
        // note behind it): let it go like any other.
        persist: false,
        content: Text(
          paidOut.isEmpty
              ? '$name paid you back ${amountsText(paidIn, Money.fmt)}'
              : paidIn.isEmpty
              ? 'You paid $name back ${amountsText(paidOut, Money.fmt)}'
              : 'Settled up with $name',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            for (final (g, id) in done) {
              await repo.undoSettlement(g, id);
            }
            invalidateLedgerIn(container);
          },
        ),
      ),
    );
}

/// Someone picked for a split, matched across groups by name (the same way
/// [peopleBalances] and the People list do).
class SplitPick {
  const SplitPick(this.name, {this.phone, this.personId});
  final String name;
  final String? phone;

  /// Their row on People, when known.
  final String? personId;
  String get key => personKey(name);
}

/// How people are matched across groups: by name, ignoring case and spaces.
String personKey(String name) => name.trim().toLowerCase();

/// Where a split ends up: the group, and each picked person's member id in
/// it (`me` for you).
class SplitTarget {
  const SplitTarget(this.group, this.ids);
  final SplitGroup group;

  /// [personKey] -> member id; you are under [meKey].
  final Map<String, String> ids;
  static const meKey = '';
  String idOf(String key) => key == meKey ? 'me' : ids[key]!;
}

String _joinNames(List<String> names) => names.length <= 1
    ? names.join()
    : '${names.sublist(0, names.length - 1).join(', ')} & ${names.last}';

/// Finds (or makes) the group for a split between you and [people], picked
/// from anyone you have split with or typed in new. No group to choose:
///
/// 1. A group of exactly these people is used ([preferred] first).
/// 2. A real group ([preferred], three or more people) that holds at least
///    one of them takes the rest in, so "Trip + Omar" stays in Trip.
/// 3. One person: their own two-person group ("you and Ali").
/// 4. Otherwise a new group named after them, "Ali & Sara".
Future<SplitTarget> resolveSplitTarget(
  PulseRepository repo, {
  required List<SplitGroup> groups,
  required List<SplitPick> people,
  SplitGroup? preferred,
}) async {
  final picks = <String, SplitPick>{};
  for (final p in people) {
    if (p.name.trim().isEmpty) continue;
    picks.putIfAbsent(p.key, () => SplitPick(p.name.trim(), phone: p.phone));
  }
  if (picks.isEmpty) throw ArgumentError('Pick someone to split with.');
  Set<String> keysOf(SplitGroup g) => {
    for (final m in g.members)
      if (m.id != 'me') personKey(m.name),
  };
  SplitTarget target(SplitGroup g) => SplitTarget(g, {
    for (final m in g.members)
      if (m.id != 'me' && picks.containsKey(personKey(m.name)))
        personKey(m.name): m.id,
  });
  Future<SplitGroup> reload(String id) async =>
      (await repo.splitGroups()).firstWhere((g) => g.id == id);

  final want = picks.keys.toSet();
  bool exact(SplitGroup g) {
    final k = keysOf(g);
    return k.length == want.length && k.containsAll(want);
  }

  if (preferred != null && exact(preferred)) return target(preferred);
  final same = groups.where(exact).firstOrNull;
  if (same != null) return target(same);

  if (preferred != null && preferred.members.length > 2) {
    final have = keysOf(preferred);
    if (want.any(have.contains)) {
      for (final k in want.where((k) => !have.contains(k))) {
        await repo.addMember(
          preferred.id,
          name: picks[k]!.name,
          phone: picks[k]!.phone,
        );
      }
      return target(await reload(preferred.id));
    }
  }

  if (picks.length == 1) {
    final p = picks.values.single;
    final made = await repo.createSplitGroup(
      name: p.name,
      emoji: '🙂',
      members: [NewGroupMember(name: p.name, phone: p.phone)],
    );
    return target(made);
  }
  final made = await repo.createSplitGroup(
    name: _joinNames([for (final p in picks.values) p.name]),
    emoji: '👥',
    members: [
      for (final p in picks.values)
        NewGroupMember(name: p.name, phone: p.phone),
    ],
  );
  return target(made);
}

/// Where a split goes when you pick the people and, if you like, a group
/// (Splitwise's "with you and: ... in group ..."):
///
/// * In [group]: there, and anyone picked who is not in it yet joins it.
/// * No group, on the on-device ledger: the hidden direct holder for exactly
///   these people (shows under People, never Groups). People typed in new
///   are added to People.
/// * No group elsewhere (sample data): [resolveSplitTarget] as before.
Future<SplitTarget> resolveSplitInto(
  PulseRepository repo, {
  required List<SplitGroup> groups,
  required List<SplitPick> people,
  SplitGroup? group,
}) async {
  final picks = <String, SplitPick>{};
  for (final p in people) {
    if (p.name.trim().isEmpty) continue;
    picks.putIfAbsent(p.key, () => p);
  }
  if (picks.isEmpty) throw ArgumentError('Pick someone to split with.');
  SplitTarget target(SplitGroup g) => SplitTarget(g, {
    for (final m in g.members)
      if (m.id != 'me' && picks.containsKey(personKey(m.name)))
        personKey(m.name): m.id,
  });
  final ledger = repo is SplitPeopleLedger ? repo as SplitPeopleLedger : null;
  if (group != null && !group.isDirect) {
    final have = {
      for (final m in group.members)
        if (m.id != 'me') personKey(m.name),
    };
    for (final p in picks.values) {
      if (have.contains(p.key)) continue;
      if (ledger != null && p.personId != null) {
        await ledger.addFriendToGroup(group.id, p.personId!);
      } else {
        await repo.addMember(group.id, name: p.name.trim(), phone: p.phone);
      }
    }
    final fresh = (await repo.splitGroups()).firstWhere(
      (g) => g.id == group.id,
      orElse: () => group,
    );
    return target(fresh);
  }
  if (ledger == null) {
    return resolveSplitTarget(repo, groups: groups, people: people);
  }
  final ids = <String>[];
  for (final p in picks.values) {
    ids.add(
      p.personId ??
          (await ledger.addSplitFriend(p.name.trim(), phone: p.phone)).id,
    );
  }
  return target(await ledger.directSplitWith(ids));
}

/// How a split is shared out: equally, exact amounts, percentages, or
/// shares (2 shares pays twice what 1 share does), like Splitwise.
enum SplitMode { equally, amounts, percent, shares }

/// Turns what was typed per person into amounts that add up to [total]
/// exactly (fils): amounts as typed, or percentages of the total with any
/// rounding fils on the last person. Null with a reason when they do not add
/// up.
({Map<String, double>? shares, String? problem}) sharesFrom(
  SplitMode mode,
  double total,
  Map<String, String> typed, {
  String currency = 'AED',
}) {
  if (mode == SplitMode.equally) return (shares: null, problem: null);
  final vals = <String, double>{};
  for (final e in typed.entries) {
    final v = double.tryParse(e.value.trim().replaceAll(',', '')) ?? 0;
    if (v < 0 || !v.isFinite) {
      return (shares: null, problem: 'Shares cannot be below zero.');
    }
    vals[e.key] = v;
  }
  final totalMinor = (total * 100).round();
  if (mode == SplitMode.amounts) {
    final sum = vals.values.fold(0, (a, v) => a + (v * 100).round());
    if (sum != totalMinor) {
      final left = (totalMinor - sum) / 100;
      return (
        shares: null,
        problem: left > 0
            ? '${Money.fmt(left, currency)} left to assign.'
            : 'Shares are ${Money.fmt(-left, currency)} more than the total.',
      );
    }
    return (
      shares: {for (final e in vals.entries) e.key: e.value},
      problem: null,
    );
  }
  if (mode == SplitMode.shares) {
    final units = vals.values.fold(0.0, (a, v) => a + v);
    if (units <= 0) {
      return (shares: null, problem: 'Give someone at least 1 share.');
    }
    final out = <String, double>{};
    var used = 0;
    final keys = vals.keys.toList();
    // The last person with a share takes the rounding fils.
    final last = keys.lastWhere((k) => vals[k]! > 0);
    for (final k in keys) {
      final minor = k == last
          ? totalMinor - used
          : (totalMinor * vals[k]! / units).round();
      used += minor;
      out[k] = minor / 100;
    }
    return (shares: out, problem: null);
  }
  final pct = vals.values.fold(0.0, (a, v) => a + v);
  if ((pct - 100).abs() > 0.001) {
    return (
      shares: null,
      problem: pct < 100
          ? '${_pct(100 - pct)}% left to assign.'
          : 'Percentages add up to ${_pct(pct)}%, not 100%.',
    );
  }
  final out = <String, double>{};
  var used = 0;
  final keys = vals.keys.toList();
  for (final (i, k) in keys.indexed) {
    final minor = i == keys.length - 1
        ? totalMinor - used
        : (totalMinor * vals[k]! / 100).round();
    used += minor;
    out[k] = minor / 100;
  }
  return (shares: out, problem: null);
}

String _pct(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
