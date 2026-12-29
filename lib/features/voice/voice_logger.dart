import '../../core/engine/dates.dart';
import '../../core/engine/voice_entry.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../data/local/splits_store.dart' show NewGroupMember;
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../data/splits_util.dart';
import '../splits/quick_split.dart';

/// What one spoken payment became, and how to take it back.
class VoiceSaved {
  const VoiceSaved({
    required this.txId,
    required this.amount,
    required this.myShare,
    required this.merchant,
    required this.category,
    required this.income,
    this.groupId,
    this.expenseId,
    this.splitWith = const [],
    this.paidBy,
    this.cardId,
    this.cardLabel,
    this.owed = const {},
    this.note,
    this.newPeople = const [],
    this.currency = 'AED',
  });

  /// The currency [amount] and [myShare] are in (#633): what was said, else
  /// the home currency.
  final String currency;

  /// The words kept as the note ("her birthday"), or null.
  final String? note;

  /// People this added to Splits because they were not there yet.
  final List<String> newPeople;

  /// What each person in [splitWith] owes, when it was said unequally.
  final Map<String, double> owed;

  /// My transaction: the payment I made, or my share when someone else paid.
  final String txId;
  final double amount;
  final double myShare;
  final String merchant;
  final SpendCategory category;
  final bool income;
  final String? groupId;
  final String? expenseId;
  final List<String> splitWith;
  final String? paidBy;

  /// The card it was put on, when one was said or tapped.
  final String? cardId;
  final String? cardLabel;

  VoiceSaved copyWith({
    SpendCategory? category,
    String? cardId,
    String? cardLabel,
  }) => VoiceSaved(
    txId: txId,
    amount: amount,
    myShare: myShare,
    merchant: merchant,
    category: category ?? this.category,
    income: income,
    groupId: groupId,
    expenseId: expenseId,
    splitWith: splitWith,
    paidBy: paidBy,
    cardId: cardId ?? this.cardId,
    cardLabel: cardLabel ?? this.cardLabel,
    owed: owed,
    note: note,
    newPeople: newPeople,
    currency: currency,
  );

  String _m(double v) => Money.fmt(v, currency);

  /// "AED 50 · Carrefour", "₹500.00 · Chai Point".
  String get headline => '${income ? '+' : ''}${_m(amount)} · $merchant';

  /// "Your share AED 50 · KP owes you AED 50", or null when not split.
  String? get splitLine {
    if (splitWith.isEmpty) return null;
    if (paidBy != null) {
      return 'Your share ${_m(myShare)} · you owe $paidBy';
    }
    final others = amount - myShare;
    if (owed.length > 1 && owed.values.toSet().length > 1) {
      final parts = [for (final n in splitWith) '$n ${_m(owed[n] ?? 0)}'];
      return 'Your share ${_m(myShare)} · owed to you: ${parts.join(', ')}';
    }
    if (splitWith.length == 1)
      return shareLine(amount, myShare, splitWith.first);
    final each = others / splitWith.length;
    return 'Your share ${_m(myShare)} · ${splitWith.join(', ')} owe you ${_m(each)} each';
  }
}

/// Saves [d] the way Add a payment and Split do: one ledger row, and a split
/// that leaves only my share in the budget. [d] must be [VoiceDraft.ready].
Future<VoiceSaved> saveVoiceDraft(
  PulseRepository repo,
  VoiceDraft d, {
  List<SpendCategory> categories = const [],

  /// The card said or tapped; null saves as cash, as before.
  String? accountId,
  String? cardLabel,
}) async {
  final amount = d.amount!;
  final category = _category(d, categories);
  final merchant = d.merchant ?? category.label;
  final date = _date(d.daysAgo);

  if (!d.isSplit) {
    final tx = await repo.addManualTransaction(
      merchant: merchant,
      amount: amount,
      category: category,
      date: date,
      note: _said(d),
      accountId: d.income ? null : accountId,
      // As said: "500 rupees" is kept in rupees (#633). Null is the home
      // currency.
      currency: d.currency == d.homeCurrency ? null : d.currency,
    );
    return VoiceSaved(
      txId: tx.id,
      amount: amount,
      myShare: amount,
      merchant: tx.merchant,
      category: category,
      income: d.income,
      cardId: d.income ? null : accountId,
      cardLabel: d.income ? null : cardLabel,
      note: d.note,
      currency: d.currency,
    );
  }

  final groups = await repo.splitGroups();
  // Who is not in Splits yet: saving adds them, and the result says so.
  final have = {for (final p in splitPeople(groups)) p.name.toLowerCase()};
  final newPeople = [
    for (final n in d.splitWith)
      if (!have.contains(n.toLowerCase())) n,
  ];
  final (groupId, memberIds) = await _groupFor(repo, groups, d.splitWith);
  final participants = ['me', ...memberIds.values];
  // "split 70 30 with KP", "KP owes me 30": each person's part as said.
  final shares = d.shares.isEmpty
      ? null
      : <String, double>{
          'me': d.myShare!,
          for (final e in d.shares.entries)
            ?memberIds[e.key.toLowerCase()]: e.value,
        };
  final myShare = shares?['me'] ?? amount / participants.length;

  if (d.paidBy == null) {
    // I paid: the whole payment is mine on the ledger, the split takes the
    // others' part back out of the budget.
    final tx = await repo.addManualTransaction(
      merchant: merchant,
      amount: amount,
      category: category,
      date: date,
      note: _said(d),
      accountId: accountId,
    );
    final saved = await repo.addSplitExpense(
      groupId,
      SplitExpense(
        id: 'new${tx.id}',
        title: tx.merchant,
        paidBy: 'me',
        amount: amount,
        participants: participants,
        date: tx.date,
        transactionId: tx.id,
        shares: shares,
      ),
    );
    return VoiceSaved(
      txId: tx.id,
      amount: amount,
      myShare: myShare,
      merchant: tx.merchant,
      category: category,
      income: false,
      groupId: groupId,
      expenseId: saved.id,
      splitWith: d.splitWith,
      owed: d.shares,
      cardId: accountId,
      cardLabel: cardLabel,
      note: d.note,
      newPeople: newPeople,
      currency: d.currency,
    );
  }

  // Someone else paid: my share becomes my own spending (the split engine
  // records it), filed under what was said.
  final payerId = memberIds[d.paidBy!.toLowerCase()]!;
  final saved = await repo.addSplitExpense(
    groupId,
    SplitExpense(
      id: 'voice${AppClock.now().microsecondsSinceEpoch}',
      title: merchant,
      paidBy: payerId,
      amount: amount,
      participants: participants,
      date: date ?? AppClock.now(),
      shares: shares,
    ),
  );
  await repo.splitGroups();
  final shareTx = splitShareTxId(saved.id);
  if (category.id != SpendCategory.other.id) {
    try {
      await repo.recategorise(shareTx, category);
    } on Object {
      // The share is saved either way; it shows under Other.
    }
  }
  return VoiceSaved(
    txId: shareTx,
    amount: amount,
    myShare: myShare,
    merchant: merchant,
    category: category,
    income: false,
    groupId: groupId,
    expenseId: saved.id,
    splitWith: d.splitWith,
    paidBy: d.paidBy,
    owed: d.shares,
    note: d.note,
    newPeople: newPeople,
    currency: d.currency,
  );
}

/// Takes a spoken payment back: the split and the ledger row.
Future<void> undoVoiceSaved(PulseRepository repo, VoiceSaved s) async {
  if (s.groupId != null && s.expenseId != null && repo is SplitLedger) {
    await (repo as SplitLedger).deleteSplitExpense(s.groupId!, s.expenseId!);
  }
  await repo.deleteTransaction(s.txId);
}

SpendCategory _category(VoiceDraft d, List<SpendCategory> custom) {
  final id = d.categoryId;
  if (id != null) {
    for (final c in [...SpendCategory.defaults, ...custom]) {
      if (c.id == id) return c;
    }
  }
  // Money a person gave back is not pay, even before the categories load.
  if (id == 'other_income') {
    return const SpendCategory(
      'other_income',
      'Other Income',
      kind: CategoryKind.income,
    );
  }
  return d.income ? SpendCategory.salary : SpendCategory.other;
}

/// Noon (Dubai) [daysAgo] days back; null for today (saved as "now").
DateTime? _date(int daysAgo) {
  if (daysAgo <= 0) return null;
  final today = toDubaiDate(AppClock.now()).toUtcMidnight();
  final d = today.subtract(Duration(days: daysAgo));
  return DateTime.utc(d.year, d.month, d.day, 12).subtract(dubaiOffset);
}

/// The group a split with [names] goes into, and each name's member id
/// (keyed lower-case). One person: the pair you already split with, else a
/// new pair. Several: a group with exactly those people, else a new one.
Future<(String, Map<String, String>)> _groupFor(
  PulseRepository repo,
  List<SplitGroup> groups,
  List<String> names,
) async {
  if (names.length == 1) {
    final name = names.single;
    final known = splitPeople(groups)
        .where((p) => p.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    final person = known ?? await addSplitPerson(repo, name);
    return (person.groupId, {name.toLowerCase(): person.memberId});
  }
  final want = {for (final n in names) n.toLowerCase()};
  for (final g in groups) {
    final others = [
      for (final m in g.members)
        if (m.id != 'me') m,
    ];
    final have = {for (final m in others) m.name.trim().toLowerCase()};
    if (have.length == want.length && have.containsAll(want)) {
      return (
        g.id,
        {for (final m in others) m.name.trim().toLowerCase(): m.id},
      );
    }
  }
  final g = await repo.createSplitGroup(
    name: names.join(', '),
    emoji: '🙂',
    members: [for (final n in names) NewGroupMember(name: n)],
  );
  return (
    g.id,
    {
      for (final m in g.members)
        if (m.id != 'me') m.name.trim().toLowerCase(): m.id,
    },
  );
}

/// The words left over as the note ("Her birthday"), then the words as
/// heard, kept on the payment so a mishear can be seen later.
String? _said(VoiceDraft d) {
  final t = d.transcript.trim();
  final n = d.note?.trim() ?? '';
  final note = n.isEmpty ? null : '${n[0].toUpperCase()}${n.substring(1)}';
  if (t.isEmpty) return note;
  final low = t.toLowerCase();
  final said = 'Said: “${low[0].toUpperCase()}${low.substring(1)}”';
  return note == null ? said : '$note · $said';
}
