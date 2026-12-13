import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/sync/sync_transport.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/repository.dart' show SplitLedger;
import 'package:pulse/data/split_share_service.dart';
import 'package:pulse/data/splits_util.dart';

import 'flow_harness.dart';
import 'split_share_journey.dart' show SharePhone, TransportFor;

/// A shared split group: anyone can leave it, and that touches nobody else's
/// records; only whoever made it can delete it for everyone (surya,
/// 2026-12-13: "Leave group" for members, full delete for the maker).
void main() {
  late DateTime now;
  late Map<String, MemorySyncTransport> channels;
  late TransportFor server;

  setUp(() {
    now = dubai(2026, 12, 3, 10);
    channels = {};
    server = (ch, _) => channels.putIfAbsent(ch, MemorySyncTransport.new);
  });

  /// Surya (phone A) makes "Flat 4B", pays 300 for groceries split with Ali,
  /// and invites Ali (phone B), who joins.
  Future<(SharePhone, SharePhone, String)> shared() async {
    final a = await SharePhone.open(server);
    final b = await SharePhone.open(server);
    final prev = AppClock.source;
    AppClock.source = () => now;
    addTearDown(() => AppClock.source = prev);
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
      ),
    );
    final inv = await a.svc.invite(g.id, ali, myName: 'Surya');
    await a.svc.sync(g.id);
    await b.svc.join(inv.encode());
    await b.svc.sync(g.id);
    await a.svc.sync(g.id);
    return (a, b, g.id);
  }

  Future<bool> listed(SharePhone p, String id) async {
    final all = await p.f.repo.splitGroups();
    return all.any((g) => g.id == id);
  }

  test(
    'only the phone that made the group may delete it for everyone',
    () async {
      final (a, b, id) = await shared();
      expect((await a.svc.config(id))!.made, isTrue);
      expect((await b.svc.config(id))!.made, isFalse);
      await expectLater(b.svc.deleteForEveryone(id), throwsStateError);
      expect(await listed(a, id), isTrue);
      expect(await listed(b, id), isTrue);
    },
  );

  test('leaving takes the group off my phone only; Undo brings it back as '
      'it was; the others keep every record', () async {
    final (a, b, id) = await shared();

    await (b.f.repo as SplitLedger).leaveSplitGroup(id);
    expect(await listed(b, id), isFalse);
    // Inside the Undo window the group is still shared, ready to come back.
    await b.svc.sync(id);
    expect(await b.svc.config(id), isNotNull);
    await (b.f.repo as SplitLedger).restoreSplitGroup(id);
    expect(await listed(b, id), isTrue);
    await b.svc.sync(id);
    final back = await b.group(id);
    expect(back.expenses.single.amount, 300.0);
    expect(groupBalances(back)['me'], -150.0, reason: 'Ali still owes 150');

    // Leave for good: once the window has passed, the phone stops sharing.
    await (b.f.repo as SplitLedger).leaveSplitGroup(id);
    now = now.add(SplitShareService.leaveUndoWindow);
    await b.svc.sync(id);
    expect(await b.svc.config(id), isNull);
    expect(await listed(b, id), isFalse);

    // Surya's phone: nothing about the group changed.
    await a.svc.sync(id);
    final ag = await a.group(id);
    expect(ag.name, 'Flat 4B');
    expect(ag.members, hasLength(2));
    expect(ag.expenses.single.amount, 300.0);
    final ali = ag.members.firstWhere((m) => m.id != 'me').id;
    expect(groupBalances(ag)[ali], -150.0, reason: 'what Ali owes stays');
  });

  test('the maker deletes it for everyone: it goes from both phones', () async {
    final (a, b, id) = await shared();
    final spent = await a.f.spend(
      'Carrefour',
      40,
      'groceries',
      at: dubai(2026, 12, 3, 9, 30),
    );

    await a.svc.deleteForEveryone(id);
    expect(await listed(a, id), isFalse);
    expect(await a.svc.config(id), isNull);
    // Surya's own payments stay.
    expect((await a.txs()).any((t) => t.id == spent.id), isTrue);

    await b.svc.sync(id);
    expect(await listed(b, id), isFalse, reason: 'gone from Ali too');
    expect(await b.svc.config(id), isNull, reason: 'Ali stops syncing it');
  });

  test('offline: deleting for everyone deletes nothing and says so', () async {
    final (a, b, id) = await shared();
    final cfg = (await a.svc.config(id))!;
    final relay = channels[cfg.channel]!;
    relay.failReads = Exception('offline');
    relay.failWrites = Exception('offline');
    await expectLater(a.svc.deleteForEveryone(id), throwsA(anything));
    expect(await listed(a, id), isTrue);
    expect(await a.svc.config(id), isNotNull);
    relay.failReads = null;
    relay.failWrites = null;
    await b.svc.sync(id);
    expect(await listed(b, id), isTrue);
  });
}
