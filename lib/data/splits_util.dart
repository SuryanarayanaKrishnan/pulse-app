import '../core/currency/home_currency.dart' show HomeMoney;
import 'models.dart';

/// A single "from pays to" settlement.
class Settlement {
  const Settlement(this.from, this.to, this.amount);
  final String from;
  final String to;
  final double amount;
}

/// Net balance per member id: positive = is owed, negative = owes.
///
/// Only [SettlementStatus.confirmed] settlements move balances; a payment the
/// payee has not confirmed yet is shown as a status, not netted off.
Map<String, double> computeBalances(
  List<SplitExpense> expenses,
  List<Member> members, {
  List<SettlementRecord> settlements = const [],
}) {
  final bal = {for (final m in members) m.id: 0.0};
  for (final s in settlements) {
    if (s.status != SettlementStatus.confirmed) continue;
    bal[s.from] = (bal[s.from] ?? 0) + s.amount;
    bal[s.to] = (bal[s.to] ?? 0) - s.amount;
  }
  for (final e in expenses) {
    bal[e.paidBy] = (bal[e.paidBy] ?? 0) + e.amount;
    if (e.shares != null) {
      e.shares!.forEach((id, s) => bal[id] = (bal[id] ?? 0) - s);
    } else if (e.participants.isNotEmpty) {
      final share = e.amount / e.participants.length;
      for (final id in e.participants) {
        bal[id] = (bal[id] ?? 0) - share;
      }
    }
  }
  return bal.map((k, v) => MapEntry(k, (v * 100).round() / 100));
}

/// Greedy minimal-transfer settle-up plan.
List<Settlement> simplifyDebts(Map<String, double> balances) {
  final debtors =
      balances.entries
          .where((e) => e.value < -0.005)
          .map((e) => [e.key, -e.value])
          .toList()
        ..sort((a, b) => (b[1] as double).compareTo(a[1] as double));
  final creditors =
      balances.entries
          .where((e) => e.value > 0.005)
          .map((e) => [e.key, e.value])
          .toList()
        ..sort((a, b) => (b[1] as double).compareTo(a[1] as double));
  final out = <Settlement>[];
  var i = 0, j = 0;
  while (i < debtors.length && j < creditors.length) {
    final d = debtors[i], c = creditors[j];
    final pay = (d[1] as double) < (c[1] as double)
        ? d[1] as double
        : c[1] as double;
    out.add(
      Settlement(d[0] as String, c[0] as String, (pay * 100).round() / 100),
    );
    d[1] = (d[1] as double) - pay;
    c[1] = (c[1] as double) - pay;
    if ((d[1] as double) < 0.005) i++;
    if ((c[1] as double) < 0.005) j++;
  }
  return out;
}

/// Balances for a whole group, including confirmed settlements.
Map<String, double> groupBalances(SplitGroup g) =>
    computeBalances(g.expenses, g.members, settlements: g.settlements);

/// The settlement awaiting confirmation between [from] and [to], if any.
SettlementRecord? pendingSettlement(SplitGroup g, String from, String to) {
  for (final s in g.settlements) {
    if (s.from == from &&
        s.to == to &&
        s.status == SettlementStatus.awaitingConfirmation) {
      return s;
    }
  }
  return null;
}

/// Converts [amount] (major units) in [currency] to the currency totals are
/// shown in (the home currency); null when there is no rate.
typedef ToHome = double? Function(double amount, String currency);

/// Converts a split amount in its group's currency to [hm]'s home currency,
/// at the phone's cached rate; null when there is no rate. Exact for the
/// home currency itself.
ToHome toHomeWith(HomeMoney hm) => (amount, currency) {
  final m = hm.minorFrom((amount * 100).round(), currency);
  return m == null ? null : m / 100;
};

/// Your net position across groups: (owed to you, you owe). Each group is
/// in its own currency (#632): with [toHome] every balance is converted to
/// the home currency first (one with no rate is left out); without it they
/// are added as they are, which is right only when all are in one currency.
(double owed, double owe) myTotals(List<SplitGroup> groups, {ToHome? toHome}) {
  var owed = 0.0, owe = 0.0;
  for (final g in groups) {
    final raw = groupBalances(g)['me'] ?? 0;
    final v = toHome == null ? raw : toHome(raw, g.currency);
    if (v == null) continue;
    if (v > 0) {
      owed += v;
    } else {
      owe -= v;
    }
  }
  return (owed, owe);
}

/// What [memberId] owes for [e]: their explicit share, or an equal part when
/// they take part in an equal split, else zero.
double shareOf(SplitExpense e, String memberId) {
  if (e.shares != null) return e.shares![memberId] ?? 0;
  if (!e.participants.contains(memberId) || e.participants.isEmpty) return 0;
  return ((e.amount / e.participants.length) * 100).round() / 100;
}

/// The expense in [groups] tied to your transaction [txId], with its group.
(SplitGroup, SplitExpense)? splitForTransaction(
  List<SplitGroup> groups,
  String txId,
) {
  for (final g in groups) {
    for (final e in g.expenses) {
      if (e.linkedTransactionId == txId) return (g, e);
    }
  }
  return null;
}

/// Which person a member is, across groups: their [Member.personId] when
/// linked (the on-device ledger), else their name ignoring case and spaces.
String personKeyOf(Member m) =>
    m.personId ?? 'n:${m.name.trim().toLowerCase()}';

/// What [other] owes you in [g] (negative: you owe them), counted pair by
/// pair the way Splitwise does with "simplify debts" off: for each expense
/// one of you paid, the other's share of it; then confirmed payments
/// between the two of you. Never routed through a third person.
double pairwiseWithMe(SplitGroup g, String other) {
  var v = 0.0;
  for (final e in g.expenses) {
    if (e.paidBy == 'me') v += shareOf(e, other);
    if (e.paidBy == other) v -= shareOf(e, 'me');
  }
  for (final s in g.settlements) {
    if (s.status != SettlementStatus.confirmed) continue;
    if (s.from == other && s.to == 'me') v -= s.amount;
    if (s.from == 'me' && s.to == other) v += s.amount;
  }
  return (v * 100).round() / 100;
}

/// One person you split with, across every group and direct split.
class PersonBalance {
  const PersonBalance({
    required this.key,
    required this.member,
    required this.total,
    required this.byGroup,
    this.byCurrency = const {},
  });

  /// What they owe you (negative: you owe them) in each currency their
  /// groups are kept in (#632), settled currencies left out. One entry when
  /// all their groups share a currency.
  final Map<String, double> byCurrency;

  /// Their groups are in more than one currency with something owed.
  bool get mixed => byCurrency.length > 1;

  /// The one currency [total] is in when nothing is converted: the only
  /// currency owed, or the first group's.
  String get currency => byCurrency.length == 1
      ? byCurrency.keys.single
      : (byGroup.isEmpty ? 'AED' : byGroup.first.$1.currency);

  /// [personKeyOf] of every member row that is this person.
  final String key;

  /// How to draw them (name, colour), from their most recent group.
  final Member member;

  /// What they owe you in all (negative: you owe them): in [currency] when
  /// their groups share one, else in the home currency (converted with the
  /// `toHome` given to [peopleSummary]).
  final double total;

  /// Each group (or direct split) they are in, with what they owe you there.
  final List<(SplitGroup group, Member member, double balance)> byGroup;

  bool get settled => byCurrency.isEmpty
      ? total.abs() < 0.01
      : byCurrency.values.every((v) => v.abs() < 0.01);
}

/// [byCurrency] as words, biggest first: "AED 50.00 and ₹2,000.00", each
/// unsigned. [fmt] formats one amount.
String amountsText(
  Map<String, double> byCurrency,
  String Function(double amount, String currency) fmt,
) {
  final parts = byCurrency.entries.toList()
    ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
  final words = [for (final e in parts) fmt(e.value.abs(), e.key)];
  if (words.length <= 1) return words.join();
  return '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
}

/// Everyone you split with, one row per person however many groups they are
/// in. [friends] (People on this phone) adds the ones with no split yet.
/// Owing people first, biggest balance first, then the settled by name.
///
/// Each group is in its own currency (#632): [PersonBalance.byCurrency]
/// keeps them apart, and with [toHome] a person owed in more than one
/// currency gets a [PersonBalance.total] in the home currency (for order).
List<PersonBalance> peopleSummary(
  List<SplitGroup> groups, {
  List<Friend> friends = const [],
  ToHome? toHome,
}) {
  final rows = <String, (Member, List<(SplitGroup, Member, double)>)>{};
  for (final g in groups) {
    for (final m in g.members) {
      if (m.id == 'me' || m.name.trim().isEmpty) continue;
      final k = personKeyOf(m);
      final prev = rows[k];
      final entry = (g, m, pairwiseWithMe(g, m.id));
      rows[k] = (prev?.$1 ?? m, [...?prev?.$2, entry]);
    }
  }
  for (final f in friends) {
    // People's own name wins: "ali" typed in one group is still "Ali".
    final prev = rows[f.id];
    rows[f.id] = (f.asMember, prev?.$2 ?? const []);
  }
  double round2(double v) => (v * 100).round() / 100;
  PersonBalance person(
    String key,
    Member m,
    List<(SplitGroup, Member, double)> by,
  ) {
    final byCcy = <String, double>{};
    for (final (g, _, v) in by) {
      byCcy[g.currency] = (byCcy[g.currency] ?? 0) + v;
    }
    byCcy.updateAll((_, v) => round2(v));
    byCcy.removeWhere((_, v) => v.abs() < 0.01);
    double total;
    if (byCcy.length > 1 && toHome != null) {
      total = 0;
      for (final e in byCcy.entries) {
        total += toHome(e.value, e.key) ?? 0;
      }
    } else if (byCcy.length == 1) {
      total = byCcy.values.single;
    } else {
      total = round2(by.fold(0.0, (a, x) => a + x.$3));
    }
    return PersonBalance(
      key: key,
      member: m,
      total: round2(total),
      byGroup: by,
      byCurrency: byCcy,
    );
  }

  final out =
      [for (final e in rows.entries) person(e.key, e.value.$1, e.value.$2)]
        ..sort((a, b) {
          if (a.settled != b.settled) return a.settled ? 1 : -1;
          if (!a.settled) return b.total.abs().compareTo(a.total.abs());
          return a.member.name.toLowerCase().compareTo(
            b.member.name.toLowerCase(),
          );
        });
  return out;
}

/// What each person owes you (positive) or you owe them (negative) across all
/// groups, biggest first. One row per person however many groups they are
/// in. Settled people are left out.
List<(Member, double)> peopleBalances(
  List<SplitGroup> groups, {
  ToHome? toHome,
}) => [
  for (final p in peopleSummary(groups, toHome: toHome))
    if (!p.settled) (p.member, p.total),
];

/// The expenses between you and person [key] in every group, newest first:
/// the ones either of you paid where the other has a share.
List<(SplitGroup, SplitExpense)> expensesWithPerson(
  List<SplitGroup> groups,
  String key,
) {
  final out = <(SplitGroup, SplitExpense)>[];
  for (final g in groups) {
    for (final m in g.members) {
      if (m.id == 'me' || personKeyOf(m) != key) continue;
      for (final e in g.expenses) {
        final mine = e.paidBy == 'me' && shareOf(e, m.id) > 0;
        final theirs = e.paidBy == m.id && shareOf(e, 'me') > 0;
        final inIt =
            e.participants.contains(m.id) ||
            (e.shares?.containsKey(m.id) ?? false);
        if (mine || theirs || (inIt && e.paidBy == 'me')) out.add((g, e));
      }
    }
  }
  out.sort((a, b) => b.$2.date.compareTo(a.$2.date));
  return out;
}

/// Someone you split with, for the one-tap "Split with" buttons: the group
/// a new split with them goes into, and who they are in it.
class SplitPerson {
  const SplitPerson({
    required this.groupId,
    required this.memberId,
    required this.name,
  });
  final String groupId;
  final String memberId;
  final String name;
}

/// The people you split with, most recently used first, one per name. A
/// friend in a two-person group ("you and Ali") is reached through that
/// group; otherwise through the group you last split something in with them.
List<SplitPerson> splitPeople(List<SplitGroup> groups) {
  final best = <String, (SplitPerson, bool, DateTime)>{};
  for (final g in groups) {
    final pair = g.members.length == 2;
    for (final m in g.members) {
      if (m.id == 'me' || m.name.trim().isEmpty) continue;
      var last = DateTime(2000);
      for (final e in g.expenses) {
        if ((e.participants.contains(m.id) || e.paidBy == m.id) &&
            e.date.isAfter(last)) {
          last = e.date;
        }
      }
      final key = m.name.trim().toLowerCase();
      final prev = best[key];
      final better =
          prev == null ||
          (pair && !prev.$2) ||
          (pair == prev.$2 && last.isAfter(prev.$3));
      if (better) {
        best[key] = (
          SplitPerson(groupId: g.id, memberId: m.id, name: m.name.trim()),
          pair,
          last,
        );
      }
    }
  }
  final out = best.values.toList()..sort((a, b) => b.$3.compareTo(a.$3));
  return [for (final e in out) e.$1];
}

/// A split of your own payment [tx] with [person], half each: you paid, so
/// they owe you the other half.
SplitExpense halfWith(Transaction tx, SplitPerson person, {String? id}) =>
    SplitExpense(
      id: id ?? 'new${tx.id}',
      title: tx.merchant,
      paidBy: 'me',
      amount: tx.amount,
      participants: ['me', person.memberId],
      date: tx.date,
      transactionId: tx.id,
    );

/// The payments that settle everything between you and the person called
/// [name] (or with [key], their [personKeyOf]), group by group: they pay you
/// what they owe, you pay them what you owe. Pair by pair, so settling with
/// Ali never touches what Sara owes.
List<(String groupId, Settlement)> settleUpWith(
  List<SplitGroup> groups,
  String name, {
  String? key,
}) {
  final byName = name.trim().toLowerCase();
  final out = <(String, Settlement)>[];
  for (final g in groups) {
    for (final m in g.members) {
      if (m.id == 'me') continue;
      final match = key != null
          ? personKeyOf(m) == key
          : m.name.trim().toLowerCase() == byName;
      if (!match) continue;
      final v = pairwiseWithMe(g, m.id);
      if (v.abs() < 0.01) continue;
      out.add((
        g.id,
        v > 0 ? Settlement(m.id, 'me', v) : Settlement('me', m.id, -v),
      ));
    }
  }
  return out;
}

// ---- currencies (#632) --------------------------------------------------------

/// [e], typed in [from], as it is kept in a group in [to]: at [rate] (units
/// of [to] per unit of [from]) its amount and any exact shares are
/// converted, the shares still adding up to the amount to the fils or
/// paisa, and what was typed is kept as its original so both can be shown.
/// In the group's own currency it comes back with no original.
SplitExpense inGroupCurrency(
  SplitExpense e, {
  required String from,
  required String to,
  required double rate,
}) {
  if (from.toUpperCase() == to.toUpperCase()) {
    return _withAmounts(e, e.amount, e.shares, null, null);
  }
  final total = (e.amount * rate * 100).round();
  final shares = e.shares == null
      ? null
      : scaleMinorShares({
          for (final s in e.shares!.entries) s.key: (s.value * 100).round(),
        }, total);
  return _withAmounts(
    e,
    total / 100,
    shares == null
        ? null
        : {for (final s in shares.entries) s.key: s.value / 100},
    e.amount,
    from.toUpperCase(),
  );
}

SplitExpense _withAmounts(
  SplitExpense e,
  double amount,
  Map<String, double>? shares,
  double? originalAmount,
  String? originalCurrency,
) => SplitExpense(
  id: e.id,
  title: e.title,
  paidBy: e.paidBy,
  amount: amount,
  participants: e.participants,
  date: e.date,
  shares: shares,
  transactionId: e.transactionId,
  originalAmount: originalAmount,
  originalCurrency: originalCurrency,
);

/// [shares] (minor units) scaled to add up to exactly [total], the last one
/// taking the rounding.
Map<String, int> scaleMinorShares(Map<String, int> shares, int total) {
  final sum = shares.values.fold<int>(0, (a, v) => a + v);
  if (shares.isEmpty || sum == 0) return {for (final k in shares.keys) k: 0};
  final out = <String, int>{};
  var given = 0;
  final keys = shares.keys.toList();
  for (var i = 0; i < keys.length; i++) {
    final v = i == keys.length - 1
        ? total - given
        : (shares[keys[i]]! * total / sum).round();
    out[keys[i]] = v;
    given += v;
  }
  return out;
}

/// Units of [to] per unit of [from] for a split of [tx]: the payment's own
/// rate when it carries both figures (what was charged and what the card
/// billed), so a split of it adds exactly what was paid; else [bookRate]
/// (today's cached rate). 1 for the same currency; null when there is none.
double? paymentRate(
  Transaction? tx,
  String from,
  String to,
  double? Function(String from, String to) bookRate,
) {
  final f = from.toUpperCase(), t = to.toUpperCase();
  if (f == t) return 1;
  if (tx != null) {
    final known = <String, double>{
      tx.currency.toUpperCase(): tx.amount,
      tx.chargedCurrency.toUpperCase(): tx.chargedAmount,
    };
    final a = known[f], b = known[t];
    if (a != null && b != null && a > 0) return b / a;
  }
  return bookRate(f, t);
}

extension SplitExpenseOriginal on SplitExpense {
  /// This expense with [amount] kept, and [originalAmount] and
  /// [originalCurrency] set (both null: in its group's currency).
  SplitExpense withOriginal(double? originalAmount, String? originalCurrency) =>
      _withAmounts(this, amount, shares, originalAmount, originalCurrency);
}

/// The rate an expense was converted at: its amount over what was paid.
/// Null for an expense in its group's currency.
double? expenseRate(SplitExpense e) =>
    e.converted && e.originalAmount! > 0 ? e.amount / e.originalAmount! : null;
