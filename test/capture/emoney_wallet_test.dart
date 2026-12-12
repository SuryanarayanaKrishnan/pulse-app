import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/own_transfers.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// E-money wallets (e& money, Payit, Careem Pay, botim, du Pay) send their
/// own payment texts with no card number (coordinator 14:47). Synthetic
/// wordings, written for these tests. (sender, text, fils or null, d/c, shop,
/// wallet).
const cases = <(String?, String, int?, String, String?, String?)>[
  (
    'e& money',
    'Your payment of AED 45.50 made from your wallet to CARREFOUR MARINA was successful. Ref 123456.',
    4550,
    'd',
    'CARREFOUR MARINA',
    'e& money',
  ),
  (
    'eandmoney',
    'Payment of AED 120.00 made from your e& money wallet to Noon Food. Available balance AED 380.00.',
    12000,
    'd',
    'Noon Food',
    'e& money',
  ),
  (
    'e& money',
    'AED 25.00 paid from your wallet to TALABAT on 12/12/2026. Wallet balance: AED 75.00',
    2500,
    'd',
    'TALABAT',
    'e& money',
  ),
  (
    'PAYIT',
    'You have paid AED 60.00 to ADNOC STATION 112 from your payit wallet. Balance AED 940.00',
    6000,
    'd',
    'ADNOC STATION 112',
    'Payit',
  ),
  (
    'CareemPay',
    'You paid AED 32.00 to Starbucks using Careem Pay wallet.',
    3200,
    'd',
    'Starbucks',
    'Careem Pay',
  ),
  (
    'botim',
    'AED 15 sent from your wallet to Ahmed. Transaction ID 99887766',
    1500,
    'd',
    'Ahmed',
    'botim',
  ),
  (
    'e& money',
    'Wallet payment of AED 18.75 to UBER successful. Ref: 7766',
    1875,
    'd',
    'UBER',
    'e& money',
  ),
  (
    'duPay',
    '35.00 AED paid from your wallet to ENOC Al Barsha. Ref 4411',
    3500,
    'd',
    'ENOC Al Barsha',
    'du Pay',
  ),
  (
    'e& money',
    'You have received AED 50.00 in your wallet from Omar.',
    5000,
    'c',
    'Omar',
    'e& money',
  ),
  (
    'e& money',
    'AED 200.00 has been added to your wallet. Available balance AED 580.00',
    20000,
    'c',
    'Wallet top-up',
    'e& money',
  ),
  (
    'PAYIT',
    'AED 22.00 has been refunded to your payit wallet from Noon.',
    2200,
    'c',
    'Noon',
    'Payit',
  ),
  // No sender (forwarded by the iPhone Shortcut): still read.
  (
    null,
    'Payment of AED 45.50 made from your e& money wallet to CARREFOUR MARINA.',
    4550,
    'd',
    'CARREFOUR MARINA',
    'e& money',
  ),
  // Nothing moved.
  (
    'e& money',
    'Payment of AED 99.00 made from your wallet to Amazon.ae declined due to insufficient balance.',
    null,
    'd',
    null,
    null,
  ),
  (
    'e& money',
    'Your OTP for wallet payment of AED 99.00 to Amazon.ae is 482913. Do not share it.',
    null,
    'd',
    null,
    null,
  ),
  (
    'e& money',
    'Get 10% cashback when you pay with your e& money wallet at Carrefour. Offer valid till 31 Dec.',
    null,
    'd',
    null,
    null,
  ),
  // Welcome credits that only land after a first action, present tense:
  // offers, never a top-up (muse, #314 wallet surface).
  (
    'botim',
    'AED 10 credited to your botim wallet on your first transfer. Apply now, terms and conditions apply.',
    null,
    'd',
    null,
    null,
  ),
  (
    'CareemPay',
    'AED 20 credited to your Careem Pay wallet on your first order.',
    null,
    'd',
    null,
    null,
  ),
  (
    'PAYIT',
    'AED 25 added to your Payit wallet when you make your first payment.',
    null,
    'd',
    null,
    null,
  ),
  (
    'e& money',
    'AED 50 credited to your e& money wallet upon completing your first top-up.',
    null,
    'd',
    null,
    null,
  ),
  // Cashback that has landed is money earned, not an own top-up.
  (
    'CareemPay',
    'AED 15.00 cashback has been credited to your Careem Pay wallet',
    1500,
    'c',
    'Cashback',
    'Careem Pay',
  ),
  (
    'CareemPay',
    'Cashback of AED 15.00 has been credited to your Careem Pay wallet',
    1500,
    'c',
    'Cashback',
    'Careem Pay',
  ),
  (
    'PAYIT',
    'AED 15.00 has been credited to your Payit wallet as cashback',
    1500,
    'c',
    'Cashback',
    'Payit',
  ),
  // "Payment successful: AED X at M. Paid from <wallet> balance." (held-out
  // batch 6, guessed wording for every wallet).
  (
    'botim',
    'Payment successful: AED 555.67 at DUBAI MALL PARKING. Paid from botim balance.',
    55567,
    'd',
    'DUBAI MALL PARKING',
    'botim',
  ),
  (
    'duPay',
    'Payment successful: AED 15.86 at SALIK. Paid from du Pay balance.',
    1586,
    'd',
    'SALIK',
    'du Pay',
  ),
  (
    'du Pay',
    'Payment successful: AED 544.61 at ENOC 1029. Paid from du Pay balance.',
    54461,
    'd',
    'ENOC 1029',
    'du Pay',
  ),
  (
    'CareemPay',
    'Payment successful: AED 42.00 at Starbucks JLT. Paid from Careem Pay balance.',
    4200,
    'd',
    'Starbucks JLT',
    'Careem Pay',
  ),
  (
    'EANDMONEY',
    'Payment successful: AED 89.25 at Carrefour Mirdif. Paid from e& money balance.',
    8925,
    'd',
    'Carrefour Mirdif',
    'e& money',
  ),
  (
    'payit',
    'Payment successful: AED 12.50 at Costa Coffee. Paid from payit balance.',
    1250,
    'd',
    'Costa Coffee',
    'Payit',
  ),
  // Failed ones never book.
  (
    'botim',
    'Payment unsuccessful: AED 75.00 at NOON. Your botim balance was not charged.',
    null,
    'd',
    null,
    null,
  ),
  (
    'duPay',
    'Payment failed: AED 30.00 at SALIK. Insufficient du Pay balance.',
    null,
    'd',
    null,
    null,
  ),
];

void main() {
  group('wallet texts', () {
    for (final (sender, text, minor, dc, shop, wallet) in cases) {
      test(text, () {
        final p = defaultParserRegistry.parse(
          text,
          sender: sender,
          receivedAt: DateTime.utc(2026, 12, 12, 9),
        );
        if (minor == null) {
          expect(p, isNull);
          return;
        }
        expect(p, isNotNull);
        expect(p!.amountMinor, minor);
        expect(p.currency, 'AED');
        expect(p.direction, dc == 'c' ? Direction.credit : Direction.debit);
        expect(p.merchantRaw, shop);
        expect(p.last4, isNull);
        expect(p.institution, wallet);
      });
    }

    test('a wallet sender is not a stranger', () {
      for (final s in ['e& money', 'PAYIT', 'CareemPay', 'botim', 'duPay']) {
        expect(defaultParserRegistry.isStrangerSender(s), isFalse, reason: s);
      }
    });
  });

  group('wallet payments in the app', () {
    late PulseDatabase db;
    late IngestPipeline pipe;
    final at = DateTime.utc(2026, 12, 12, 9);
    var n = 0;
    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      pipe = IngestPipeline(db, clock: () => at);
      addTearDown(pipe.dispose);
    });
    Future<IngestOutcome> say(String? sender, String text, Duration after) =>
        pipe.ingest(
          IngestInput(
            channel: TxnSource.sms,
            externalId: 'w${n++}',
            rawText: text,
            sender: sender,
            receivedAt: at.add(after),
          ),
        );
    Future<List<TxRow>> live() =>
        (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
    Future<AccountRow> accountOf(TxRow t) => (db.select(
      db.accounts,
    )..where((a) => a.id.equals(t.accountId))).getSingle();
    List<String> tagsOf(TxRow t) => [
      for (final x in jsonDecode(t.tags) as List) '$x',
    ];

    test('a payment lands on the wallet\'s own account as spending', () async {
      final o = await say(
        'e& money',
        'Your payment of AED 45.50 made from your wallet to CARREFOUR MARINA was successful. Ref 123456.',
        Duration.zero,
      );
      expect(o.status, IngestStatus.stored);
      final t = (await live()).single;
      expect(t.direction, 'debit');
      expect(t.amountMinor, 4550);
      expect(t.excludeFromBudget, isFalse);
      final a = await accountOf(t);
      expect(a.type, 'wallet');
      expect(a.name, 'e& money wallet');
    });

    test('two payments share the one wallet account', () async {
      await say(
        'e& money',
        'Your payment of AED 45.50 made from your wallet to CARREFOUR MARINA was successful.',
        Duration.zero,
      );
      await say(
        'e& money',
        'Wallet payment of AED 18.75 to UBER successful. Ref: 7766',
        const Duration(hours: 2),
      );
      // A forwarded text that names no wallet goes to the one the person has.
      await say(
        null,
        'AED 9.00 paid from your wallet to SPINNEYS. Ref 5512',
        const Duration(hours: 3),
      );
      final rows = await live();
      expect(rows, hasLength(3));
      expect({for (final r in rows) r.accountId}, hasLength(1));
      expect(await db.select(db.accounts).get(), hasLength(1));
    });

    test(
      'a top-up from a card is money moving, not spending or income',
      () async {
        await say(
          'ENBD',
          'Purchase of AED 200.00 with Credit Card ending 1234 at E& MONEY TOP UP, Dubai. Avl Cr. Limit is AED 9,800.00',
          Duration.zero,
        );
        await say(
          'e& money',
          'AED 200.00 has been added to your wallet. Available balance AED 580.00',
          const Duration(minutes: 1),
        );
        final rows = await live();
        expect(rows, hasLength(2));
        for (final r in rows) {
          expect(r.excludeFromBudget, isTrue);
          expect(tagsOf(r), containsAll([ownTransferTag, ownAccountTag]));
        }
        final debit = rows.singleWhere((r) => r.direction == 'debit');
        final credit = rows.singleWhere((r) => r.direction == 'credit');
        expect(tagsOf(debit), contains('$linkTagPrefix${credit.id}'));
      },
    );
  });
}
