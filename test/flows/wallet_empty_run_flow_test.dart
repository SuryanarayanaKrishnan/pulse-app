import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/capture/auto_capture_state.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/capture/capture_source.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/capture/capture_paths.dart';

import '../capture_local_test.dart' show Rig;

/// Tester report (2 Dec): the Apple Pay automation popped up "Pulse got no
/// payment details" on every tap, and the action had no field to fix it,
/// because it had been picked from the app list. Journey from the iPhone
/// inbox the Record Payment action writes to, through drain, to Home:
///  * an empty run stores nothing, is not "working", and Home shows the fix;
///  * a real run stores the payment and clears the fix card.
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

  final ts = DateTime.utc(2026, 3, 12, 8).millisecondsSinceEpoch ~/ 1000;

  Future<AutoCaptureCardState> homeCard(Rig r) async {
    final first = <CaptureSource, DateTime?>{};
    final empty = <CaptureSource, DateTime?>{};
    for (final s in CapturePath.guided) {
      first[s] = await r.service.sourceFirstSeen(s);
      empty[s] = await r.service.sourceEmptyRunAt(s);
    }
    return evaluateAutoCaptureCard(
      paths: CapturePath.guided,
      firstSeen: first,
      guideDone: const {},
      snoozedUntil: null,
      workingAcked: false,
      now: DateTime.utc(2026, 3, 12, 9),
      emptyRun: empty,
    );
  }

  test(
    'empty Apple Pay run: nothing stored, not "working", Home shows the fix',
    () async {
      final r = Rig();
      await r.init(AppleInboxCapturePlatform());
      // Exactly what Record Payment writes when nothing is mapped.
      inbox.add({
        'id': 'e1',
        'amount': '',
        'merchant': '',
        'ts': ts,
        'diag': 'payment_unset;amount_unset',
      });
      await r.service.drain();
      expect(inbox, isEmpty, reason: 'the marker is cleared from the inbox');
      expect(await r.repo.transactions(), isEmpty);
      expect(await r.service.sourceFirstSeen(CaptureSource.wallet), isNull);
      final card = await homeCard(r);
      expect(card.kind, AutoCaptureCardKind.fixInput);
      expect(card.source, CaptureSource.wallet);
    },
  );

  test(
    'a real Apple Pay run after the fix stores the payment and clears the card',
    () async {
      final r = Rig();
      await r.init(AppleInboxCapturePlatform());
      inbox.add({'id': 'e1', 'amount': '', 'merchant': '', 'ts': ts});
      await r.service.drain();
      expect((await homeCard(r)).kind, AutoCaptureCardKind.fixInput);

      // Payment mapped to Shortcut Input: the Wallet transaction as text.
      inbox.add({
        'id': 'w1',
        'amount': '',
        'merchant': '',
        'raw': 'Spinneys\nAED 45.50\nEmirates NBD •• 1234',
        'ts': ts,
      });
      await r.service.drain();
      final txs = await r.repo.transactions();
      expect(txs, hasLength(1));
      expect(txs.single.amount, 45.5);
      expect(txs.single.source, TxSource.applePayShortcut);
      expect(await r.service.sourceEmptyRunAt(CaptureSource.wallet), isNull);
      expect((await homeCard(r)).kind, isNot(AutoCaptureCardKind.fixInput));
    },
  );

  // surya, 8 Dec: "this wallet automation is not working". With Shortcut
  // Input in the action, iOS passes the Wallet transaction as only its name.
  test('only the shop name arrives: nothing stored, Home shows the Amount fix', () async {
    final r = Rig();
    await r.init(AppleInboxCapturePlatform());
    // What Record Payment now writes when only the name came.
    inbox.add({
      'id': 'n1',
      'amount': '',
      'merchant': '',
      'ts': ts,
      'diag': 'payment_name_only;amount_unset',
    });
    await r.service.drain();
    expect(await r.repo.transactions(), isEmpty);
    final card = await homeCard(r);
    expect(card.kind, AutoCaptureCardKind.fixInput);
    expect(card.source, CaptureSource.wallet);

    // After the fix: Amount mapped, Merchant left alone; the name is the shop.
    inbox.add({
      'id': 'n2',
      'amount': 'AED 25.00',
      'merchant': '',
      'raw': 'Carrefour',
      'ts': ts,
    });
    await r.service.drain();
    final txs = await r.repo.transactions();
    expect(txs, hasLength(1));
    expect(txs.single.amount, 25.0);
    expect(txs.single.merchant, contains('Carrefour'));
    expect((await homeCard(r)).kind, isNot(AutoCaptureCardKind.fixInput));
  });

  test('empty bank-text run: Home shows the bank text fix', () async {
    final r = Rig();
    await r.init(AppleInboxCapturePlatform());
    inbox.add({
      'id': 's0',
      'kind': 'sms',
      'body': '',
      'ts': ts,
      'diag': 'message_unset',
    });
    await r.service.drain();
    expect(await r.repo.transactions(), isEmpty);
    final card = await homeCard(r);
    expect(card.kind, AutoCaptureCardKind.fixInput);
    expect(card.source, CaptureSource.bankSms);
  });

  test(
    'a test run with a typed text ("Test Shop AED 5.00") reads shop and amount',
    () {
      final now = DateTime.utc(2026, 12, 2);
      for (final t in [
        'Test Shop AED 5.00',
        'AED 5.00 Test Shop',
        'Test Shop\nAED 5.00',
      ]) {
        final r = ShortcutTransaction.fromWalletText(t, now: now)!;
        expect(r.amountMinor, 500, reason: t);
        expect(r.merchant, 'Test Shop', reason: t);
      }
    },
  );
}
