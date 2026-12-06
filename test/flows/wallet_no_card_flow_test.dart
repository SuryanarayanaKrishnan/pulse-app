import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

import '../capture_local_test.dart' show Rig;

/// Tester report (2 Dec): a Wallet automation test with a typed text
/// ("Test shop AED 5.00", Card left empty) said it was recorded, but nothing
/// showed in the app. A payment that names no card was parked out of sight
/// for good. Journey from the iPhone inbox, through drain, to the list:
///  * a payment with no card shows at once, on "Card not known";
///  * the bank text for the same payment merges into it and moves it onto
///    the real card, so nothing is logged twice (either order);
///  * a payment an older build parked shows after the app starts again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pulse/shortcut_inbox');
  final inbox = <Map<String, Object?>>[];

  setUp(() {
    inbox.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'peekPending':
              return [...inbox];
            case 'ackPending':
              final ids = ((call.arguments as Map)['ids'] as List)
                  .cast<String>();
              inbox.removeWhere((e) => ids.contains(e['id']));
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  });

  final at = DateTime.utc(2026, 3, 12, 8);
  int ts(int minutes) =>
      at.add(Duration(minutes: minutes)).millisecondsSinceEpoch ~/ 1000;

  Map<String, Object?> walletText(String id, String raw, int minutes) => {
    'id': id,
    'amount': '',
    'merchant': '',
    'raw': raw,
    'ts': ts(minutes),
  };

  Map<String, Object?> bankText(String id, String body, int minutes) => {
    'id': id,
    'kind': 'sms',
    'body': body,
    'ts': ts(minutes),
  };

  Future<AccountRow> accountOf(Rig r, String txId) async {
    final t = await (r.db.select(
      r.db.transactions,
    )..where((x) => x.id.equals(txId))).getSingle();
    return (r.db.select(
      r.db.accounts,
    )..where((a) => a.id.equals(t.accountId))).getSingle();
  }

  test('a typed test with no card shows at once on "Card not known"', () async {
    final r = Rig();
    await r.init(AppleInboxCapturePlatform());
    inbox.add(walletText('w1', 'Test shop AED 5.00', 0));
    await r.service.drain();

    final txs = await r.repo.transactions();
    expect(txs, hasLength(1), reason: 'never parked out of sight');
    expect(txs.single.amount, 5.0);
    expect(txs.single.merchant.toLowerCase(), contains('test shop'));
    final acct = await accountOf(r, txs.single.id);
    expect(acct.name, IngestPipeline.unknownCardName);
    expect(acct.type, IngestPipeline.unconfirmedType);
    // Not a card: no dues, not in Your cards (only the real ENBD card is).
    expect(await r.repo.myCards(), hasLength(1));

    // A second card-less payment shares the same placeholder.
    inbox.add(walletText('w2', 'Cafe AED 12.00', 30));
    await r.service.drain();
    expect(await r.repo.transactions(), hasLength(2));
    final unknown = (await r.db.select(r.db.accounts).get()).where(
      IngestPipeline.isUnknownCard,
    );
    expect(unknown, hasLength(1));
  });

  test(
    'Wallet tap with no card, then the bank text: one payment, on the card',
    () async {
      final r = Rig();
      await r.init(AppleInboxCapturePlatform());
      inbox.add(walletText('w1', 'Carrefour\nAED 45.00', 0));
      await r.service.drain();
      expect(await r.repo.transactions(), hasLength(1));

      inbox.add(
        bankText(
          's1',
          'Transaction of AED 45.00 done on your Credit Card ending 1234 '
              'at CARREFOUR.',
          2,
        ),
      );
      await r.service.drain();

      final txs = await r.repo.transactions();
      expect(txs, hasLength(1), reason: 'the bank text must not double-log');
      expect(txs.single.amount, 45.0);
      final acct = await accountOf(r, txs.single.id);
      expect(acct.last4, '1234', reason: 'moved onto the real card');
      expect(IngestPipeline.isAutoCard(acct), isFalse);
    },
  );

  test(
    'bank text first, then the Wallet tap with no card: one payment',
    () async {
      final r = Rig();
      await r.init(AppleInboxCapturePlatform());
      inbox.add(
        bankText(
          's1',
          'Transaction of AED 45.00 done on your Credit Card ending 1234 '
              'at CARREFOUR.',
          0,
        ),
      );
      await r.service.drain();
      inbox.add(walletText('w1', 'Carrefour\nAED 45.00', 1));
      await r.service.drain();

      final txs = await r.repo.transactions();
      expect(txs, hasLength(1), reason: 'the Wallet tap must not double-log');
      final acct = await accountOf(r, txs.single.id);
      expect(acct.last4, '1234');
    },
  );

  // The exact text the tester logged on 6 Dec (no card digits), with the
  // Apple Pay tap for the same payment, in both orders.
  for (final walletFirst in [true, false]) {
    test(
      'Apple Pay tap + "Aed 12 deducted from your mashreq credit card at '
      'talabat": one payment (${walletFirst ? 'tap first' : 'text first'})',
      () async {
        final r = Rig();
        await r.init(AppleInboxCapturePlatform());
        final tap = walletText(
          'w1',
          'Talabat\nAED 12.00\nMashreq Credit Card',
          0,
        );
        final text = bankText(
          's1',
          'Aed 12 deducted from your mashreq credit card at talabat',
          1,
        );
        inbox.add(walletFirst ? tap : text);
        await r.service.drain();
        inbox.add(walletFirst ? text : tap);
        await r.service.drain();
        final txs = await r.repo.transactions();
        expect(txs, hasLength(1), reason: 'logged twice: $txs');
        expect(txs.single.amount, 12.0);
      },
    );
  }

  test(
    'two real payments of the same amount at different shops stay two',
    () async {
      final r = Rig();
      await r.init(AppleInboxCapturePlatform());
      inbox.add(walletText('w1', 'Carrefour\nAED 45.00', 0));
      await r.service.drain();
      inbox.add(
        bankText(
          's1',
          'Transaction of AED 45.00 done on your Credit Card ending 1234 '
              'at ADNOC.',
          5,
        ),
      );
      await r.service.drain();
      expect(await r.repo.transactions(), hasLength(2));
    },
  );

  test(
    'a payment an older build parked shows once the app starts again',
    () async {
      final r = Rig();
      await r.init(AppleInboxCapturePlatform());
      inbox.add(walletText('w1', 'Test shop AED 5.00', 0));
      await r.service.drain();
      // What an older build left behind: the message parked, no transaction.
      final tx = (await r.db.select(r.db.transactions).get()).single;
      await (r.db.update(
        r.db.rawIngests,
      )..where((x) => x.transactionId.equals(tx.id))).write(
        const RawIngestsCompanion(
          parseStatus: Value('needs_review'),
          transactionId: Value(null),
          error: Value('no_matching_account'),
        ),
      );
      await r.db.delete(r.db.transactions).go();
      expect(await r.repo.transactions(), isEmpty);

      // App start runs this (see PulseApp.initState).
      expect(await r.pipeline.reprocessPending(), 1);
      final txs = await r.repo.transactions();
      expect(txs, hasLength(1));
      expect(txs.single.amount, 5.0);
    },
  );
}
