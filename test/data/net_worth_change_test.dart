import 'package:drift/drift.dart' show InsertMode, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/net_worth_change.dart';

import '../flows/flow_harness.dart';

/// Total worth says what was added apart from what moved (#734).
void main() {
  Future<(LocalPulseRepository, Flow)> open() async {
    final f = await Flow.open(now: dubai(2026, 12, 11, 10));
    return (f.repo as LocalPulseRepository, f);
  }

  Future<void> snapshot(
    LocalPulseRepository r,
    String day,
    int net, {
    bool rebuilt = false,
  }) => r.db
      .into(r.db.netWorthSnapshots)
      .insert(
        NetWorthSnapshotsCompanion.insert(
          id: 's$day',
          snapshotDate: day,
          assetsMinor: net,
          liabilitiesMinor: 0,
          netWorthMinor: net,
          breakdown: Value(rebuilt ? '{"src":"backfill"}' : '{}'),
        ),
        mode: InsertMode.insertOrReplace,
      );

  Future<void> account(
    LocalPulseRepository r,
    double balance,
    DateTime added,
  ) async {
    final a = await r.addBankAccount(
      bank: 'Test Bank',
      name: 'Current',
      kind: BankAccountKind.current,
      balance: balance,
    );
    await (r.db.update(r.db.accounts)..where((x) => x.id.equals(a.id))).write(
      AccountsCompanion(createdAt: Value(added.toUtc())),
    );
  }

  Future<void> deposit(LocalPulseRepository r, DateTime added) async {
    await r.addAsset(
      name: 'Test deposit',
      kind: AssetKind.fixedDeposit,
      value: 32000,
    );
    await r.db
        .update(r.db.assets)
        .write(AssetsCompanion(createdAt: Value(added.toUtc())));
  }

  final nov = dubai(2026, 11, 3), dec = dubai(2026, 12, 10);

  Future<String> line(LocalPulseRepository r) async =>
      netWorthChangeLine(await r.netWorth()).text;

  test(
    '2,600 then 34,600 in the first month: added, not "No change"',
    () async {
      final (r, _) = await open();
      await account(r, 2600, dec);
      expect((await r.netWorth()).total, 2600);
      await deposit(r, dec);
      final nw = await r.netWorth();
      expect(nw.total, 34600);
      expect(nw.hasEarlier, isFalse);
      expect(netWorthChangeLine(nw), (
        text: 'AED 34,600 added this month',
        tone: 0,
      ));
    },
  );

  test('a holding added after an earlier month is not a gain', () async {
    final (r, _) = await open();
    await account(r, 2600, nov);
    await snapshot(r, '2026-11-20', 260000);
    expect(await line(r), 'No change this month');
    await deposit(r, dec);
    final nw = await r.netWorth();
    expect(nw.changePct, 0);
    expect(nw.addedAed, 32000);
    expect(await line(r), 'AED 32,000 added this month');
  });

  test('added and moved are told apart', () async {
    final (r, _) = await open();
    await account(r, 2600, nov);
    await snapshot(r, '2026-11-20', 250000);
    await deposit(r, dec);
    expect(await line(r), 'AED 32,000 added this month · the rest +4.0%');
  });

  test('days rebuilt from payments are not an earlier month', () async {
    final (r, _) = await open();
    await account(r, 2600, nov);
    await snapshot(r, '2026-11-20', 100000, rebuilt: true);
    expect(await line(r), 'No earlier month to compare with yet');
  });

  test(
    'from an earlier total of nothing there is an amount, no percent',
    () async {
      final (r, _) = await open();
      await account(r, 2600, nov);
      await snapshot(r, '2026-11-20', 0);
      expect(await line(r), '+AED 2,600 this month');
    },
  );

  test('a new loan reads as debt added', () async {
    final (r, _) = await open();
    await account(r, 9000, nov);
    await snapshot(r, '2026-11-20', 900000);
    await r.addAsset(name: 'Test loan', kind: AssetKind.liability, value: 5000);
    await r.db
        .update(r.db.liabilities)
        .write(LiabilitiesCompanion(createdAt: Value(dec.toUtc())));
    expect(await line(r), 'AED 5,000 of debt added this month');
  });
}
