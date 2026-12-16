import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/sync/sync_transport.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/data/splits_util.dart';

import 'split_share_journey.dart';
import 'flow_harness.dart';

/// A split with no group, shared between two phones: on Surya's phone it is
/// "with Ali"; on Ali's phone it is "with Surya", under People, never as a
/// group, and both see the same balance from their own side.
void main() {
  test('a split with one person reaches their phone as a person', () async {
    final channels = <String, MemorySyncTransport>{};
    MemorySyncTransport server(String ch, List<int> _) =>
        channels.putIfAbsent(ch, MemorySyncTransport.new);
    final a = await SharePhone.open(server);
    final b = await SharePhone.open(server);

    final ledger = a.f.repo as SplitPeopleLedger;
    final ali = await ledger.addSplitFriend('Ali');
    final direct = await ledger.directSplitWith([ali.id]);
    expect(direct.isDirect, isTrue);
    final aliId = direct.members.firstWhere((m) => m.id != 'me').id;
    // Ali paid 80 for both of us: I owe 40.
    await a.f.repo.addSplitExpense(
      direct.id,
      SplitExpense(
        id: 'new',
        title: 'Cinema',
        paidBy: aliId,
        amount: 80,
        participants: ['me', aliId],
        date: dubai(2026, 12, 3, 20),
      ),
    );

    final inv = await a.svc.invite(direct.id, aliId, myName: 'Surya');
    expect(inv.groupName, 'Surya', reason: 'Ali sees who it is with');
    await a.svc.sync(direct.id);
    await b.svc.join(inv.encode());
    await b.svc.sync(direct.id);

    final bg = await b.group(direct.id);
    expect(bg.isDirect, isTrue, reason: 'the kind travels with the group');
    expect(bg.title, 'Surya');
    final people = peopleSummary([bg]);
    expect(people.single.member.name, 'Surya');
    expect(people.single.total, 40, reason: 'Surya owes Ali 40');

    // Ali adds one back; Surya sees it.
    final suryaId = bg.members.firstWhere((m) => m.id != 'me').id;
    await b.f.repo.addSplitExpense(
      direct.id,
      SplitExpense(
        id: 'new',
        title: 'Snacks',
        paidBy: 'me',
        amount: 20,
        participants: ['me', suryaId],
        date: dubai(2026, 12, 3, 21),
      ),
    );
    await b.svc.sync(direct.id);
    await a.svc.sync(direct.id);
    final ag = await a.group(direct.id);
    expect(ag.expenses.map((e) => e.title), containsAll(['Cinema', 'Snacks']));
    expect(peopleSummary([ag]).single.total, -50, reason: 'I owe Ali 50');

    // Naming it makes it a group on both phones.
    await (a.f.repo as SplitLedger).updateSplitGroup(
      direct.id,
      name: 'Movie club',
      emoji: '🎬',
    );
    await a.svc.sync(direct.id);
    await b.svc.sync(direct.id);
    final named = await b.group(direct.id);
    expect(named.isDirect, isFalse);
    expect(named.title, 'Movie club');
  });
}
