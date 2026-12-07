import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/sync/sync_state.dart';
import 'package:pulse/core/sync/sync_transport.dart';
import 'package:pulse/data/household_service.dart' show ClearableStateStore;
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/data/split_share_service.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/share/split_share_providers.dart';

import 'flow_harness.dart';

/// Builds the transport for one phone (a memory server, or the real relay
/// signed in as that phone's own user).
typedef TransportFor = SyncTransport Function(String channel, List<int> key);

class _State implements ClearableStateStore {
  final _m = MemorySyncStateStore();
  @override
  Future<SyncState?> load() => _m.load();
  @override
  Future<void> save(SyncState s) => _m.save(s);
  @override
  Future<void> clear() async => _m.json = null;
}

/// One person's phone with group sharing switched on.
class SharePhone {
  SharePhone._(this.f);
  final Flow f;

  static Future<SharePhone> open(TransportFor transport) async {
    final states = <String, _State>{};
    final f = await Flow.open(
      now: dubai(2026, 12, 3, 10),
      payday: 1,
      overrides: [
        splitShareTransportProvider.overrideWithValue(transport),
        splitShareStateProvider.overrideWithValue(
          (id) => states.putIfAbsent(id, _State.new),
        ),
      ],
    );
    return SharePhone._(f);
  }

  SplitShareService get svc => f.c.read(splitShareServiceProvider)!;

  /// What the Splits screens show (they watch [splitGroupsProvider]; a
  /// provider nobody listens to is paused, so listen as a screen does).
  Future<SplitGroup> group(String id) =>
      _read(splitGroupsProvider)
          .then((all) => all.firstWhere((g) => g.id == id));

  Future<T> _read<T>(FutureProvider<T> p) async {
    final sub = f.c.listen(p, (_, _) {});
    try {
      f.c.invalidate(p);
      return await f.c.read(p.future);
    } finally {
      sub.close();
    }
  }

  Future<List<Transaction>> txs() => _read(transactionsProvider);

  Future<double> spent() async {
    f.refresh();
    return (await _read(budgetProvider)).spent;
  }
}

/// The whole journey of sharing a split group between two Pulse users, on
/// the real provider graph of two phones. [inspect] reads what the server
/// holds for a channel (to prove it is only ciphertext).
Future<void> splitShareJourney({
  required TransportFor phoneA,
  required TransportFor phoneB,
  required Future<List<List<int>>> Function(String channel, List<int> key)
  inspect,
}) async {
  final a = await SharePhone.open(phoneA);
  final b = await SharePhone.open(phoneB);

  // A pays the groceries and splits them with Ali, who is not on Pulse yet.
  final groceries = await a.f.spend(
    'Carrefour',
    300,
    'groceries',
    at: dubai(2026, 12, 3, 9),
  );
  final g = await a.f.repo.createSplitGroup(
    name: 'Flat 4B',
    members: const [NewGroupMember(name: 'Ali')],
  );
  final ali = g.members.firstWhere((m) => m.name == 'Ali').id;
  await a.f.repo.addSplitExpense(
    g.id,
    SplitExpense(
      id: 'new',
      title: 'Groceries',
      paidBy: 'me',
      amount: 300,
      participants: ['me', ali],
      date: dubai(2026, 12, 3, 9),
      transactionId: groceries.id,
    ),
  );
  expect(await a.spent(), 150.0, reason: 'only my half counts on my phone');

  // A invites Ali: one message to forward. Sharing turns on by itself.
  final inv = await a.svc.invite(g.id, ali, myName: 'Surya');
  final message =
      'Join "${g.name}" on Pulse to split bills with me.\n${inv.encode()}';
  await a.svc.sync(g.id);

  // Ali pastes the whole message on their phone.
  final joined = await b.svc.join(message);
  expect(joined.memberName, 'Ali');
  expect(joined.groupName, 'Flat 4B');
  await b.svc.sync(g.id);

  var bg = await b.group(g.id);
  expect(bg.name, 'Flat 4B');
  expect(bg.members.map((m) => m.name), containsAll(['You', 'Surya']));
  expect(
    bg.members.where((m) => m.name == 'Ali'),
    isEmpty,
    reason: 'on Ali\'s phone Ali is "You"',
  );
  final surya = bg.members.firstWhere((m) => m.name == 'Surya').id;
  final e1 = bg.expenses.single;
  expect((e1.title, e1.paidBy, e1.amount), ('Groceries', surya, 300.0));
  expect(groupBalances(bg)['me'], -150.0, reason: 'Ali owes 150');
  // A split someone else paid lands in Ali's own spending, once.
  var share = (await b.txs()).where((t) => t.id == splitShareTxId(e1.id));
  expect(share.single.amount, 150.0);
  expect(await b.spent(), 150.0);
  await b.svc.sync(g.id); // a second run changes nothing
  expect(
    (await b.txs()).where((t) => t.id == splitShareTxId(e1.id)),
    hasLength(1),
  );

  // A sees Ali joined.
  await a.svc.sync(g.id);
  var ag = await a.group(g.id);
  expect(ag.member(ali)!.onPulse, isTrue);

  // Ali pays the internet and splits it; Surya's phone gets its share.
  final du = await b.f.spend(
    'du',
    100,
    'utilities',
    at: dubai(2026, 12, 3, 9, 30),
  );
  await b.f.repo.addSplitExpense(
    g.id,
    SplitExpense(
      id: 'new',
      title: 'Internet',
      paidBy: 'me',
      amount: 100,
      participants: ['me', surya],
      date: dubai(2026, 12, 3, 9, 30),
      transactionId: du.id,
    ),
  );
  await b.svc.sync(g.id);
  await a.svc.sync(g.id);
  ag = await a.group(g.id);
  final internet = ag.expenses.firstWhere((e) => e.title == 'Internet');
  expect(internet.paidBy, ali);
  expect(groupBalances(ag)[ali], -100.0, reason: 'Ali owes 150 - 50');
  expect(
    (await a.txs())
        .where((t) => t.id == splitShareTxId(internet.id))
        .single
        .amount,
    50.0,
  );
  expect(await a.spent(), 200.0, reason: '150 groceries + 50 internet');

  // A mistaken coffee is added and taken back on Ali's phone; Surya's phone
  // drops its share too.
  final coffee = await b.f.repo.addSplitExpense(
    g.id,
    SplitExpense(
      id: 'new',
      title: 'Coffee',
      paidBy: 'me',
      amount: 20,
      participants: ['me', surya],
      date: dubai(2026, 12, 3, 9, 45),
    ),
  );
  await b.svc.sync(g.id);
  await a.svc.sync(g.id);
  expect((await a.txs()).any((t) => t.id == splitShareTxId(coffee.id)), isTrue);
  // Ali fixes the amount first (it was 30): Surya's share follows.
  await (b.f.repo as SplitLedger).updateSplitExpense(
    g.id,
    SplitExpense(
      id: coffee.id,
      title: 'Coffee',
      paidBy: 'me',
      amount: 30,
      participants: ['me', surya],
      date: coffee.date,
    ),
  );
  await b.svc.sync(g.id);
  await a.svc.sync(g.id);
  expect(
    (await a.txs())
        .where((t) => t.id == splitShareTxId(coffee.id))
        .single
        .amount,
    15.0,
    reason: 'a fixed split reaches the other phone, share and all',
  );
  await (b.f.repo as SplitLedger).deleteSplitExpense(g.id, coffee.id);
  await b.svc.sync(g.id);
  await a.svc.sync(g.id);
  expect(
    (await a.group(g.id)).expenses.any((e) => e.title == 'Coffee'),
    isFalse,
  );
  expect(
    (await a.txs()).any((t) => t.id == splitShareTxId(coffee.id)),
    isFalse,
  );

  // Ali settles up: says they paid 100; Surya confirms; both phones agree.
  final paid = await b.f.repo.markSettlementPaid(
    g.id,
    from: 'me',
    to: surya,
    amount: 100,
  );
  await b.svc.sync(g.id);
  await a.svc.sync(g.id);
  ag = await a.group(g.id);
  final pending = pendingSettlement(ag, ali, 'me');
  expect(pending?.amount, 100.0, reason: 'Surya sees "says they paid"');
  await a.f.repo.confirmSettlement(g.id, pending!.id);
  await a.svc.sync(g.id);
  await b.svc.sync(g.id);
  bg = await b.group(g.id);
  expect(
    bg.settlements.firstWhere((s) => s.id == paid.id).status,
    SettlementStatus.confirmed,
  );
  for (final grp in [await a.group(g.id), bg]) {
    for (final v in groupBalances(grp).values) {
      expect(v.abs(), lessThan(0.01), reason: 'everyone settled');
    }
  }
  // Settling never changes what was spent.
  expect(await a.spent(), 200.0);
  expect(
    await b.spent(),
    200.0,
    reason: '150 groceries share + my 50 of the internet',
  );

  // Surya renames the group; Ali's phone follows.
  await a.f.db.customStatement(
    "UPDATE split_groups SET name = 'Flat 4B (Dubai)' WHERE id = ?",
    [g.id],
  );
  await a.svc.sync(g.id);
  await b.svc.sync(g.id);
  expect((await b.group(g.id)).name, 'Flat 4B (Dubai)');

  // The server only ever held ciphertext: no name, title or amount.
  final cfg = (await a.svc.config(g.id))!;
  final blobs = await inspect(cfg.channel, cfg.key);
  expect(blobs, isNotEmpty);
  for (final blob in blobs) {
    final text = latin1.decode(blob);
    for (final secret in [
      'Flat 4B',
      'Groceries',
      'Internet',
      'Surya',
      'Ali',
      'Carrefour',
      '30000',
      ali,
      g.id,
    ]) {
      expect(text.contains(secret), isFalse, reason: 'server saw "$secret"');
    }
  }
  // Joining with the same invite again is harmless; another phone cannot
  // reuse someone else's invite on the inviter's phone.
  await b.svc.join(message);
  await expectLater(a.svc.join(message), throwsA(isA<SplitJoinError>()));
}
