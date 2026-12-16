import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/splits_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/splits/quick_split.dart';

/// People are separate from groups: one person, one balance, however many
/// groups they are in; a split with no group sits with the person.
void main() {
  late LocalPulseRepository repo;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
    );
    final pipeline = IngestPipeline(db);
    addTearDown(pipeline.dispose);
    repo = LocalPulseRepository(db: db, catalog: catalog, pipeline: pipeline);
  });

  Future<SplitExpense> spend(
    String groupId,
    String title,
    double amount, {
    String paidBy = 'me',
    required List<String> participants,
    Map<String, double>? shares,
  }) => repo.addSplitExpense(
    groupId,
    SplitExpense(
      id: '',
      title: title,
      paidBy: paidBy,
      amount: amount,
      participants: participants,
      shares: shares,
      date: DateTime(2026, 12, 16),
    ),
  );

  test('the same person in two groups is one person with one balance', () async {
    final trip = await repo.createSplitGroup(
      name: 'Dubai trip',
      members: const [
        NewGroupMember(name: 'Ali'),
        NewGroupMember(name: 'Sara'),
      ],
    );
    final flat = await repo.createSplitGroup(
      name: 'Flat',
      members: const [NewGroupMember(name: 'ali ')],
    );
    final aliTrip = trip.members.firstWhere((m) => m.name == 'Ali');
    final aliFlat = flat.members.firstWhere((m) => m.id != 'me');
    expect(aliTrip.personId, isNotNull);
    expect(aliFlat.personId, aliTrip.personId);

    // Trip: I paid 90 for 3 (Ali owes 30). Flat: Ali paid 40 for 2 (I owe 20).
    await spend(
      trip.id,
      'Dinner',
      90,
      participants: [
        'me',
        aliTrip.id,
        trip.members.firstWhere((m) => m.name == 'Sara').id,
      ],
    );
    await spend(
      flat.id,
      'Water',
      40,
      paidBy: aliFlat.id,
      participants: ['me', aliFlat.id],
    );

    final groups = await repo.splitGroups();
    final friends = await repo.splitFriends();
    final people = peopleSummary(groups, friends: friends);
    final ali = people.firstWhere((p) => p.member.name == 'Ali');
    expect(ali.total, 10); // 30 - 20
    expect(ali.byGroup.length, 2);
    expect(people.where((p) => p.member.name.toLowerCase() == 'ali').length, 1);
  });

  test('pairwise: what Sara owes never shows up as owed by Ali', () async {
    final g = await repo.createSplitGroup(
      name: 'Trip',
      members: const [
        NewGroupMember(name: 'Ali'),
        NewGroupMember(name: 'Sara'),
      ],
    );
    final ali = g.members.firstWhere((m) => m.name == 'Ali');
    final sara = g.members.firstWhere((m) => m.name == 'Sara');
    // Ali paid 60 for Sara and Ali only. I am not in it.
    await spend(
      g.id,
      'Taxi',
      60,
      paidBy: ali.id,
      participants: [ali.id, sara.id],
    );
    // I paid 30 for all three.
    await spend(g.id, 'Coffee', 30, participants: ['me', ali.id, sara.id]);
    final groups = await repo.splitGroups();
    final people = peopleSummary(groups);
    expect(people.firstWhere((p) => p.member.name == 'Ali').total, 10);
    expect(people.firstWhere((p) => p.member.name == 'Sara').total, 10);
  });

  test(
    'a split with no group goes to the person, not a made-up group',
    () async {
      final friend = await repo.addSplitFriend('Bo', phone: '+971500000001');
      final t = await resolveSplitInto(
        repo,
        groups: await repo.splitGroups(),
        people: [SplitPick('Bo', personId: friend.id)],
      );
      expect(t.group.isDirect, isTrue);
      expect(t.group.title, 'Bo');
      await spend(t.group.id, 'Lunch', 50, participants: ['me', t.idOf('bo')]);

      // The same person again reuses it.
      final again = await repo.directSplitWith([friend.id]);
      expect(again.id, t.group.id);

      final groups = await repo.splitGroups();
      final bo = peopleSummary(groups).single;
      expect(bo.total, 25);
      expect(expensesWithPerson(groups, bo.key).single.$2.title, 'Lunch');
    },
  );

  test('putting a person into a group keeps them one person', () async {
    final bo = await repo.addSplitFriend('Bo');
    final g = await repo.createSplitGroup(name: 'Padel');
    final m = await repo.addFriendToGroup(g.id, bo.id);
    expect(m.personId, bo.id);
    // Twice is still once.
    final m2 = await repo.addFriendToGroup(g.id, bo.id);
    expect(m2.id, m.id);
    final friends = await repo.splitFriends();
    expect(friends.where((f) => f.name == 'Bo').length, 1);
  });

  test('renaming a person changes it in every group', () async {
    final a = await repo.createSplitGroup(
      name: 'A',
      members: const [NewGroupMember(name: 'Mo')],
    );
    final b = await repo.createSplitGroup(
      name: 'B',
      members: const [NewGroupMember(name: 'Mo')],
    );
    final pid = a.members.firstWhere((m) => m.id != 'me').personId!;
    await repo.renameSplitFriend(pid, 'Mohammed');
    final groups = await repo.splitGroups();
    for (final g in groups.where((g) => g.id == a.id || g.id == b.id)) {
      expect(g.members.firstWhere((m) => m.id != 'me').name, 'Mohammed');
    }
  });

  test('settle up with a person settles each group pair by pair', () async {
    final trip = await repo.createSplitGroup(
      name: 'Trip',
      members: const [
        NewGroupMember(name: 'Ali'),
        NewGroupMember(name: 'Sara'),
      ],
    );
    final flat = await repo.createSplitGroup(
      name: 'Flat',
      members: const [NewGroupMember(name: 'Ali')],
    );
    final aliT = trip.members.firstWhere((m) => m.name == 'Ali');
    final saraT = trip.members.firstWhere((m) => m.name == 'Sara');
    final aliF = flat.members.firstWhere((m) => m.id != 'me');
    await spend(trip.id, 'Dinner', 90, participants: ['me', aliT.id, saraT.id]);
    await spend(
      flat.id,
      'Water',
      40,
      paidBy: aliF.id,
      participants: ['me', aliF.id],
    );
    var groups = await repo.splitGroups();
    final key = personKeyOf(aliT);
    final plan = settleUpWith(groups, 'Ali', key: key);
    expect(plan.length, 2);
    for (final (gid, s) in plan) {
      final r = await repo.markSettlementPaid(
        gid,
        from: s.from,
        to: s.to,
        amount: s.amount,
      );
      await repo.confirmSettlement(gid, r.id);
    }
    groups = await repo.splitGroups();
    final people = peopleSummary(groups);
    expect(people.firstWhere((p) => p.key == key).settled, isTrue);
    // Sara still owes her 30.
    expect(people.firstWhere((p) => p.member.name == 'Sara').total, 30);
  });

  test('shares: 2 shares pays twice what 1 does, and it adds up', () {
    final r = sharesFrom(SplitMode.shares, 100, {'': '1', 'a': '2', 'b': '0'});
    expect(r.problem, isNull);
    expect(r.shares!['']! + r.shares!['a']! + (r.shares!['b'] ?? 0), 100);
    expect(r.shares!['a'], closeTo(66.67, 0.01));
    expect(r.shares!['b'] ?? 0, 0);
    expect(
      sharesFrom(SplitMode.shares, 100, {'': '0', 'a': ''}).problem,
      isNotNull,
    );
  });

  test('the title of a split with no group names the other people', () {
    const c = Color(0xFF000000);
    final g = SplitGroup(
      id: 'g',
      name: 'whatever',
      emoji: '🙂',
      kind: SplitGroupKind.direct,
      members: const [
        Member('me', 'You', c),
        Member('a', 'Ali', c),
        Member('b', 'Bo', c),
        Member('s', 'Sara', c),
      ],
      expenses: const [],
    );
    expect(g.title, 'Ali, Bo & Sara');
  });
}
