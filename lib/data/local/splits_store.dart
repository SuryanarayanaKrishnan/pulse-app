import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/painting.dart' show Color;

import '../models.dart';
import 'database.dart';
import '../splits_util.dart' show scaleMinorShares, shareOf;
import 'ids.dart';
import '../../core/utils/app_clock.dart';

/// A person typed or picked while creating a group.
class NewGroupMember {
  const NewGroupMember({required this.name, this.phone, this.personId});
  final String name;

  /// E.164, when picked from contacts.
  final String? phone;

  /// The person this is, when picked from People. Null: found by phone or
  /// name, or a new person is made.
  final String? personId;
}

/// How names are matched to a person: ignoring case and outer spaces.
String _nameKey(String name) => name.trim().toLowerCase();

const _palette = [
  Color(0xFF5BC2A8),
  Color(0xFF7C8CF8),
  Color(0xFFF2A65A),
  Color(0xFFE56B8A),
  Color(0xFF6BB5E8),
  Color(0xFFB48CE6),
];

/// Insertion order within one timestamp.
const _rowid = CustomExpression<int>('rowid');

int _minor(double v) => (v * 100).round();
double _major(int v) => v / 100;

/// The currencies a split group can be kept in (#632).
const splitCurrencies = ['AED', 'INR'];

/// [code] as a split group currency: AED or INR, AED for anything else.
String splitCurrencyOf(String? code) {
  final c = code?.trim().toUpperCase();
  return splitCurrencies.contains(c) ? c! : 'AED';
}

/// What the others owe of one of your split payments: [minor] in
/// [currency] (the group's), out of the expense's [ofMinor]. The repository
/// puts it in the payment's own currency: as it is when the two match, in
/// proportion to the payment otherwise.
class OthersShare {
  const OthersShare(this.minor, this.currency, this.ofMinor);
  final int minor;
  final String currency;
  final int ofMinor;

  /// This share of a payment of [paymentMinor] in [paymentCurrency].
  int inPayment(int paymentMinor, String paymentCurrency) {
    if (paymentCurrency == currency) return minor;
    if (ofMinor == 0) return 0;
    return (paymentMinor * minor / ofMinor).round();
  }
}

/// The splits ledger on the on-device database: groups, members, expenses and
/// settlements work with no backend. Rows carry `synced_at` so a later sync
/// can push exactly what the server has not seen.
class LocalSplitsStore {
  LocalSplitsStore(this.db, {DateTime Function()? clock})
    : _clock = clock ?? AppClock.now;
  final PulseDatabase db;
  final DateTime Function() _clock;

  Future<bool> hasGroup(String id) async =>
      (await (db.select(db.splitGroups)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull()) !=
      null;

  Future<List<SplitGroup>> groups() async {
    await linkPeople();
    final gs =
        await (db.select(db.splitGroups)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([
                (t) => OrderingTerm.desc(t.createdAt),
                (_) => OrderingTerm.desc(_rowid),
              ]))
            .get();
    final out = <SplitGroup>[];
    for (final g in gs) {
      out.add(await _load(g));
    }
    return out;
  }

  /// For each of your payments you split and paid for: what the others owe
  /// of it, in minor units of the group's currency (the payment less your
  /// own share), with that currency (#632).
  Future<Map<String, OthersShare>> othersShares() async {
    final rows = await (db.select(
      db.splitExpenses,
    )..where((t) => t.transactionId.isNotNull() & t.paidBy.equals('me'))).get();
    final live = {
      for (final g in await (db.select(
        db.splitGroups,
      )..where((t) => t.deletedAt.isNull())).get())
        g.id: splitCurrencyOf(g.currency),
    };
    final out = <String, OthersShare>{};
    for (final r in rows) {
      final ccy = live[r.groupId];
      if (ccy == null) continue;
      final e = _expense(r);
      final mine = _minor(shareOf(e, 'me'));
      final others = r.amountMinor - mine;
      if (others <= 0) continue;
      final prev = out[r.transactionId!];
      out[r.transactionId!] = prev == null || prev.currency != ccy
          ? OthersShare(others, ccy, r.amountMinor)
          : OthersShare(prev.minor + others, ccy, prev.ofMinor + r.amountMinor);
    }
    return out;
  }

  Future<SplitGroup> group(String id) async {
    final g = await (db.select(
      db.splitGroups,
    )..where((t) => t.id.equals(id))).getSingle();
    return _load(g);
  }

  Future<SplitGroup> _load(SplitGroupRow g) async {
    final members =
        await (db.select(db.splitMembers)
              ..where((t) => t.groupId.equals(g.id))
              ..orderBy([
                (t) => OrderingTerm.asc(t.createdAt),
                (_) => OrderingTerm.asc(_rowid),
              ]))
            .get();
    final expenses =
        await (db.select(db.splitExpenses)
              ..where((t) => t.groupId.equals(g.id))
              ..orderBy([(t) => OrderingTerm.desc(t.date)]))
            .get();
    final settlements =
        await (db.select(db.splitSettlements)
              ..where((t) => t.groupId.equals(g.id))
              ..orderBy([(t) => OrderingTerm.asc(t.date)]))
            .get();
    // "me" first, then in the order people were added.
    final ms = [
      for (final m in members)
        if (m.id == 'me') m,
      for (final m in members)
        if (m.id != 'me') m,
    ];
    return SplitGroup(
      id: g.id,
      name: g.name,
      emoji: g.emoji,
      kind: g.kind == 'direct' ? SplitGroupKind.direct : SplitGroupKind.group,
      currency: splitCurrencyOf(g.currency),
      members: [for (final m in ms) _member(m)],
      expenses: [for (final e in expenses) _expense(e)],
      settlements: [for (final s in settlements) _settlement(s)],
    );
  }

  Member _member(SplitMemberRow m) => Member(
    m.id,
    m.name,
    Color(m.colorValue),
    phone: m.phone,
    onPulse: m.onPulse,
    ibanTail: m.ibanTail,
    personId: m.personId,
  );

  SplitExpense _expense(SplitExpenseRow e) => SplitExpense(
    id: e.id,
    title: e.title,
    paidBy: e.paidBy,
    amount: _major(e.amountMinor),
    participants: [
      for (final p in jsonDecode(e.participants) as List) p as String,
    ],
    date: e.date,
    transactionId: e.transactionId,
    originalAmount: e.originalAmountMinor == null || e.originalCurrency == null
        ? null
        : _major(e.originalAmountMinor!),
    originalCurrency: e.originalAmountMinor == null ? null : e.originalCurrency,
    shares: e.shares == null
        ? null
        : {
            for (final en in (jsonDecode(e.shares!) as Map).entries)
              en.key as String: _major((en.value as num).toInt()),
          },
  );

  SettlementRecord _settlement(SplitSettlementRow s) => SettlementRecord(
    id: s.id,
    from: s.fromMember,
    to: s.toMember,
    amount: _major(s.amountMinor),
    date: s.date,
    status: s.status == 'awaitingConfirmation'
        ? SettlementStatus.awaitingConfirmation
        : SettlementStatus.confirmed,
    method: s.method,
  );

  // ---- people ---------------------------------------------------------------

  Friend _friend(SplitPersonRow p) => Friend(
    id: p.id,
    name: p.name,
    color: Color(p.colorValue),
    phone: p.phone,
  );

  /// Everyone you split with, in the order you first added them.
  Future<List<Friend>> people() async {
    await linkPeople();
    final rows =
        await (db.select(db.splitPeople)..orderBy([
              (t) => OrderingTerm.asc(t.createdAt),
              (_) => OrderingTerm.asc(_rowid),
            ]))
            .get();
    return [for (final p in rows) _friend(p)];
  }

  /// The person with [phone] (when given), else the one called [name], else
  /// a new person. Never makes a second person for the same friend.
  Future<Friend> findOrAddPerson(String name, {String? phone}) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('A person needs a name.');
    final all = await db.select(db.splitPeople).get();
    SplitPersonRow? hit;
    if (phone != null && phone.isNotEmpty) {
      hit = all.where((p) => p.phone == phone).firstOrNull;
    }
    hit ??= all
        .where(
          (p) =>
              _nameKey(p.name) == _nameKey(n) &&
              (phone == null || p.phone == null || p.phone == phone),
        )
        .firstOrNull;
    if (hit != null) {
      if (hit.phone == null && phone != null && phone.isNotEmpty) {
        await (db.update(db.splitPeople)..where((t) => t.id.equals(hit!.id)))
            .write(SplitPeopleCompanion(phone: Value(phone)));
        return _friend(hit.copyWith(phone: Value(phone)));
      }
      return _friend(hit);
    }
    final id = newId('p');
    final color = _palette[(all.length + 1) % _palette.length];
    await db
        .into(db.splitPeople)
        .insert(
          SplitPeopleCompanion.insert(
            id: id,
            name: n,
            phone: Value(phone),
            colorValue: color.toARGB32(),
            createdAt: Value(_clock()),
          ),
        );
    return Friend(id: id, name: n, color: color, phone: phone);
  }

  /// Gives every group member who is not yet a person one: the person with
  /// their phone, else their name, else a new one. Runs on load, so members
  /// from older builds and from friends' phones join People by themselves.
  Future<void> linkPeople() async {
    final loose = await (db.select(
      db.splitMembers,
    )..where((t) => t.personId.isNull() & t.id.equals('me').not())).get();
    if (loose.isEmpty) return;
    await db.transaction(() async {
      for (final m in loose) {
        final p = await findOrAddPerson(m.name, phone: m.phone);
        await (db.update(db.splitMembers)
              ..where((t) => t.groupId.equals(m.groupId) & t.id.equals(m.id)))
            .write(SplitMembersCompanion(personId: Value(p.id)));
      }
    });
  }

  /// Renames a person everywhere: People and every group they are in.
  Future<void> renamePerson(String personId, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('A person needs a name.');
    await db.transaction(() async {
      await (db.update(db.splitPeople)..where((t) => t.id.equals(personId)))
          .write(SplitPeopleCompanion(name: Value(clean)));
      await (db.update(db.splitMembers)
            ..where((t) => t.personId.equals(personId)))
          .write(SplitMembersCompanion(name: Value(clean)));
    });
  }

  /// The hidden holder of splits with exactly [personIds] outside any group
  /// (one per set of people), made the first time it is needed.
  ///
  /// A new one is kept in [currency] (the home currency); one that already
  /// exists keeps its own.
  Future<SplitGroup> directGroupFor(
    List<String> personIds, {
    String currency = 'AED',
  }) async {
    final want = personIds.toSet();
    if (want.isEmpty) throw ArgumentError('Pick someone to split with.');
    final direct = await (db.select(
      db.splitGroups,
    )..where((t) => t.kind.equals('direct') & t.deletedAt.isNull())).get();
    for (final g in direct) {
      final have = {
        for (final m
            in await (db.select(db.splitMembers)..where(
                  (t) => t.groupId.equals(g.id) & t.id.equals('me').not(),
                ))
                .get())
          m.personId,
      };
      if (have.length == want.length && have.containsAll(want)) {
        return _load(g);
      }
    }
    final people = {
      for (final p in await (db.select(
        db.splitPeople,
      )..where((t) => t.id.isIn(want))).get())
        p.id: p,
    };
    final ordered = [
      for (final id in personIds)
        if (people[id] != null) people[id]!,
    ];
    if (ordered.length != want.length) {
      throw ArgumentError('That person is not in People any more.');
    }
    final names = [for (final p in ordered) p.name];
    return createGroup(
      name: names.length == 1
          ? names.single
          : '${names.sublist(0, names.length - 1).join(', ')} & ${names.last}',
      emoji: '🙂',
      kind: SplitGroupKind.direct,
      currency: currency,
      members: [
        for (final p in ordered)
          NewGroupMember(name: p.name, phone: p.phone, personId: p.id),
      ],
    );
  }

  /// Creates a group with you as `me` plus [members], in one transaction.
  Future<SplitGroup> createGroup({
    required String name,
    String emoji = '👥',
    List<NewGroupMember> members = const [],
    SplitGroupKind kind = SplitGroupKind.group,
    String currency = 'AED',
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Give the group a name.');
    final id = newId('g');
    final now = _clock();
    await db.transaction(() async {
      await db
          .into(db.splitGroups)
          .insert(
            SplitGroupsCompanion.insert(
              id: id,
              name: clean,
              emoji: Value(emoji),
              kind: Value(kind.name),
              currency: Value(splitCurrencyOf(currency)),
              createdAt: Value(now),
            ),
          );
      await db
          .into(db.splitMembers)
          .insert(
            SplitMembersCompanion.insert(
              groupId: id,
              id: 'me',
              name: 'You',
              colorValue: _palette.first.toARGB32(),
              onPulse: const Value(true),
              createdAt: Value(now),
            ),
          );
      for (final m in members) {
        await _insertMember(id, m.name, m.phone, now, personId: m.personId);
      }
    });
    return group(id);
  }

  Future<Member> _insertMember(
    String groupId,
    String name,
    String? phone,
    DateTime now, {
    String? personId,
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('A member needs a name.');
    final pid = personId ?? (await findOrAddPerson(n, phone: phone)).id;
    final count = await (db.select(
      db.splitMembers,
    )..where((t) => t.groupId.equals(groupId))).get();
    final color = _palette[count.length % _palette.length];
    final id = newId('m');
    await db
        .into(db.splitMembers)
        .insert(
          SplitMembersCompanion.insert(
            groupId: groupId,
            id: id,
            name: n,
            colorValue: color.toARGB32(),
            phone: Value(phone),
            personId: Value(pid),
            createdAt: Value(now),
          ),
        );
    return Member(id, n, color, phone: phone, personId: pid);
  }

  Future<Member> addMember(
    String groupId, {
    required String name,
    String? phone,
    String? personId,
  }) => _insertMember(groupId, name, phone, _clock(), personId: personId);

  Future<SplitExpense> addExpense(String groupId, SplitExpense e) async {
    final id = e.id.startsWith('new') || e.id.isEmpty ? newId('e') : e.id;
    await db
        .into(db.splitExpenses)
        .insert(
          SplitExpensesCompanion.insert(
            id: id,
            groupId: groupId,
            title: e.title,
            paidBy: e.paidBy,
            amountMinor: _minor(e.amount),
            participants: jsonEncode(e.participants),
            shares: Value(
              e.shares == null
                  ? null
                  : jsonEncode({
                      for (final en in e.shares!.entries)
                        en.key: _minor(en.value),
                    }),
            ),
            date: e.date,
            transactionId: Value(e.transactionId),
            originalAmountMinor: Value(_originalMinor(e)),
            originalCurrency: Value(
              _originalMinor(e) == null ? null : e.originalCurrency,
            ),
          ),
        );
    return SplitExpense(
      id: id,
      title: e.title,
      paidBy: e.paidBy,
      amount: _major(_minor(e.amount)),
      participants: e.participants,
      date: e.date,
      shares: e.shares,
      transactionId: e.transactionId,
      originalAmount: e.originalAmount,
      originalCurrency: e.originalCurrency,
    );
  }

  Future<SettlementRecord> markPaid(
    String groupId, {
    required String from,
    required String to,
    required double amount,
  }) async {
    final rec = SettlementRecord(
      id: newId('s'),
      from: from,
      to: to,
      amount: _major(_minor(amount)),
      date: _clock(),
      status: SettlementStatus.awaitingConfirmation,
    );
    await db
        .into(db.splitSettlements)
        .insert(
          SplitSettlementsCompanion.insert(
            id: rec.id,
            groupId: groupId,
            fromMember: from,
            toMember: to,
            amountMinor: _minor(amount),
            date: rec.date,
            status: const Value('awaitingConfirmation'),
          ),
        );
    return rec;
  }

  Future<SettlementRecord> confirm(String groupId, String settlementId) async {
    await (db.update(db.splitSettlements)
          ..where((t) => t.id.equals(settlementId) & t.groupId.equals(groupId)))
        .write(const SplitSettlementsCompanion(status: Value('confirmed')));
    final row = await (db.select(
      db.splitSettlements,
    )..where((t) => t.id.equals(settlementId))).getSingle();
    return _settlement(row);
  }

  Future<void> undo(String groupId, String settlementId) => (db.delete(
    db.splitSettlements,
  )..where((t) => t.id.equals(settlementId) & t.groupId.equals(groupId))).go();

  /// Rewrites expense [e] (same id) in [groupId]: what it was for, the
  /// amount, who paid and who is in it. Returns false when there is no such
  /// expense.
  Future<bool> updateExpense(String groupId, SplitExpense e) async {
    final n =
        await (db.update(
          db.splitExpenses,
        )..where((t) => t.id.equals(e.id) & t.groupId.equals(groupId))).write(
          SplitExpensesCompanion(
            title: Value(e.title),
            paidBy: Value(e.paidBy),
            amountMinor: Value(_minor(e.amount)),
            participants: Value(jsonEncode(e.participants)),
            shares: Value(
              e.shares == null
                  ? null
                  : jsonEncode({
                      for (final en in e.shares!.entries)
                        en.key: _minor(en.value),
                    }),
            ),
            date: Value(e.date),
            transactionId: Value(e.transactionId),
            originalAmountMinor: Value(_originalMinor(e)),
            originalCurrency: Value(
              _originalMinor(e) == null ? null : e.originalCurrency,
            ),
          ),
        );
    return n > 0;
  }

  /// The original amount of [e] to store: only for one paid in another
  /// currency, with both the amount and the currency given.
  static int? _originalMinor(SplitExpense e) =>
      e.originalAmount == null || e.originalCurrency == null
      ? null
      : _minor(e.originalAmount!);

  Future<void> deleteExpense(String groupId, String expenseId) => (db.delete(
    db.splitExpenses,
  )..where((t) => t.id.equals(expenseId) & t.groupId.equals(groupId))).go();

  // ---- editing groups and people ---------------------------------------------

  /// Renames [groupId] and sets its emoji.
  Future<void> updateGroup(
    String groupId, {
    required String name,
    required String emoji,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Give the group a name.');
    final row = await (db.select(
      db.splitGroups,
    )..where((t) => t.id.equals(groupId))).getSingleOrNull();
    // Naming a split with no group makes it a group of its own.
    final named = row?.kind == SplitGroupKind.direct.name && row?.name != clean;
    await (db.update(db.splitGroups)..where((t) => t.id.equals(groupId))).write(
      SplitGroupsCompanion(
        name: Value(clean),
        emoji: Value(emoji.trim().isEmpty ? '👥' : emoji.trim()),
        kind: named ? Value(SplitGroupKind.group.name) : const Value.absent(),
      ),
    );
  }

  /// Puts [groupId] in [currency] (#632). With [rate] (units of the new
  /// currency per unit of the old) every expense and payment is converted
  /// at it, each expense keeping what it was paid in as its original; with
  /// no rate only the label changes (amounts were already in [currency]).
  /// Returns what to hand [restoreGroupAmounts] to put it all back.
  Future<GroupAmounts> setGroupCurrency(
    String groupId,
    String currency, {
    double? rate,
  }) async {
    final to = splitCurrencyOf(currency);
    final before = await groupAmounts(groupId);
    await db.transaction(() async {
      await (db.update(db.splitGroups)..where((t) => t.id.equals(groupId)))
          .write(SplitGroupsCompanion(currency: Value(to)));
      if (rate == null || before.currency == to) return;
      for (final e in before.expenses) {
        final shares = e.shares == null
            ? null
            : scaleMinorShares(
                (jsonDecode(e.shares!) as Map).map(
                  (k, v) => MapEntry(k as String, (v as num).toInt()),
                ),
                (e.amountMinor * rate).round(),
              );
        // Paid in the new currency to begin with: back to that exact amount.
        final backHome =
            e.originalCurrency == to && e.originalAmountMinor != null;
        final amount = backHome
            ? e.originalAmountMinor!
            : (e.amountMinor * rate).round();
        await (db.update(
          db.splitExpenses,
        )..where((t) => t.id.equals(e.id))).write(
          SplitExpensesCompanion(
            amountMinor: Value(amount),
            shares: Value(
              shares == null
                  ? null
                  : jsonEncode(
                      backHome ? scaleMinorShares(shares, amount) : shares,
                    ),
            ),
            originalAmountMinor: Value(
              backHome ? null : (e.originalAmountMinor ?? e.amountMinor),
            ),
            originalCurrency: Value(
              backHome ? null : (e.originalCurrency ?? before.currency),
            ),
          ),
        );
      }
      for (final st in before.settlements) {
        await (db.update(
          db.splitSettlements,
        )..where((t) => t.id.equals(st.id))).write(
          SplitSettlementsCompanion(
            amountMinor: Value((st.amountMinor * rate).round()),
          ),
        );
      }
    });
    return before;
  }

  /// Every amount of [groupId] as stored, for [setGroupCurrency]'s undo.
  Future<GroupAmounts> groupAmounts(String groupId) async {
    final g = await (db.select(
      db.splitGroups,
    )..where((t) => t.id.equals(groupId))).getSingle();
    return GroupAmounts(
      groupId: groupId,
      currency: splitCurrencyOf(g.currency),
      expenses: await (db.select(
        db.splitExpenses,
      )..where((t) => t.groupId.equals(groupId))).get(),
      settlements: await (db.select(
        db.splitSettlements,
      )..where((t) => t.groupId.equals(groupId))).get(),
    );
  }

  /// Puts back the currency and amounts [setGroupCurrency] changed.
  Future<void> restoreGroupAmounts(GroupAmounts a) => db.transaction(() async {
    await (db.update(db.splitGroups)..where((t) => t.id.equals(a.groupId)))
        .write(SplitGroupsCompanion(currency: Value(a.currency)));
    for (final e in a.expenses) {
      await (db.update(
        db.splitExpenses,
      )..where((t) => t.id.equals(e.id))).write(
        SplitExpensesCompanion(
          amountMinor: Value(e.amountMinor),
          shares: Value(e.shares),
          originalAmountMinor: Value(e.originalAmountMinor),
          originalCurrency: Value(e.originalCurrency),
        ),
      );
    }
    for (final st in a.settlements) {
      await (db.update(db.splitSettlements)..where((t) => t.id.equals(st.id)))
          .write(SplitSettlementsCompanion(amountMinor: Value(st.amountMinor)));
    }
  });

  /// Takes [groupId] off the list; [restoreGroup] brings it back as it was.
  Future<void> deleteGroup(String groupId) =>
      (db.update(db.splitGroups)..where((t) => t.id.equals(groupId))).write(
        SplitGroupsCompanion(deletedAt: Value(_clock().toUtc())),
      );

  Future<void> restoreGroup(String groupId) =>
      (db.update(db.splitGroups)..where((t) => t.id.equals(groupId))).write(
        const SplitGroupsCompanion(deletedAt: Value(null)),
      );

  /// Renames a person in a group. You stay "You".
  Future<void> renameMember(
    String groupId,
    String memberId,
    String name,
  ) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('A member needs a name.');
    if (memberId == 'me') throw ArgumentError('You are always "You" here.');
    final row =
        await (db.select(db.splitMembers)
              ..where((t) => t.groupId.equals(groupId) & t.id.equals(memberId)))
            .getSingleOrNull();
    // One person, one name: renaming them here renames them everywhere.
    if (row?.personId != null) return renamePerson(row!.personId!, clean);
    await (db.update(db.splitMembers)
          ..where((t) => t.groupId.equals(groupId) & t.id.equals(memberId)))
        .write(SplitMembersCompanion(name: Value(clean)));
  }

  /// How many expenses and payments of [groupId] name [memberId] (paid,
  /// shared in, paid or was paid back).
  Future<int> memberUses(String groupId, String memberId) async {
    var n = 0;
    for (final e in await (db.select(
      db.splitExpenses,
    )..where((t) => t.groupId.equals(groupId))).get()) {
      final inIt =
          e.paidBy == memberId ||
          (jsonDecode(e.participants) as List).contains(memberId) ||
          (e.shares != null &&
              (jsonDecode(e.shares!) as Map).containsKey(memberId));
      if (inIt) n++;
    }
    for (final s in await (db.select(
      db.splitSettlements,
    )..where((t) => t.groupId.equals(groupId))).get()) {
      if (s.fromMember == memberId || s.toMember == memberId) n++;
    }
    return n;
  }

  /// Takes a person out of a group. Only someone no expense or payment names
  /// can go, so every past split still adds up.
  Future<void> removeMember(String groupId, String memberId) async {
    if (memberId == 'me') throw ArgumentError('You cannot leave this way.');
    await (db.delete(
      db.splitMembers,
    )..where((t) => t.groupId.equals(groupId) & t.id.equals(memberId))).go();
  }
}

/// A group's currency and amounts as stored, to undo a currency change.
class GroupAmounts {
  const GroupAmounts({
    required this.groupId,
    required this.currency,
    required this.expenses,
    required this.settlements,
  });
  final String groupId;
  final String currency;
  final List<SplitExpenseRow> expenses;
  final List<SplitSettlementRow> settlements;
}
