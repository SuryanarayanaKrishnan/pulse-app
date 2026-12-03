import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/capture/capture_source.dart';
import 'package:pulse/capture/shortcut_links.dart';

import '../capture_local_test.dart' show Rig;

/// surya (2 Dec): five days to set up iPhone capture. On iOS 27 Pulse ships
/// the automation itself as a shared shortcut; the guide's "Test it" runs it
/// with test input. Journey from the inbox the Pulse actions write to,
/// through drain:
///  * the test input proves the shortcut works and is never a transaction;
///  * a real payment after it is stored as usual;
///  * the test clears an earlier "ran empty" state.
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

  final ts = DateTime.utc(2026, 12, 3, 8).millisecondsSinceEpoch ~/ 1000;

  test('Apple Pay test input: marked as tested, nothing stored', () async {
    final r = Rig();
    await r.init(AppleInboxCapturePlatform());
    // Exactly what Record Payment writes when "Test it" runs the shortcut
    // with text input mapped to Payment.
    inbox.add({
      'id': 't1',
      'amount': '',
      'merchant': '',
      'raw': setupTestText(CaptureSource.wallet),
      'ts': ts,
    });
    await r.service.drain();
    expect(inbox, isEmpty);
    expect(await r.repo.transactions(), isEmpty);
    expect(await r.service.sourceSetupTestAt(CaptureSource.wallet), isNotNull);
    // A test is not a real payment: "working" waits for the first real one.
    expect(await r.service.sourceFirstSeen(CaptureSource.wallet), isNull);

    inbox.add({
      'id': 'w1',
      'amount': '',
      'merchant': '',
      'raw': 'Spinneys\nAED 45.50\nEmirates NBD •• 1234',
      'ts': ts + 60,
    });
    await r.service.drain();
    final txs = await r.repo.transactions();
    expect(txs, hasLength(1));
    expect(txs.single.amount, 45.5);
    expect(await r.service.sourceFirstSeen(CaptureSource.wallet), isNotNull);
  });

  test('bank text test input: marked as tested, nothing stored', () async {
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
    expect(await r.service.sourceEmptyRunAt(CaptureSource.bankSms), isNotNull);

    inbox.add({
      'id': 's1',
      'kind': 'sms',
      'body': setupTestText(CaptureSource.bankSms),
      'ts': ts + 30,
    });
    await r.service.drain();
    expect(await r.repo.transactions(), isEmpty);
    expect(await r.service.sourceSetupTestAt(CaptureSource.bankSms), isNotNull);
    expect(
      await r.service.sourceEmptyRunAt(CaptureSource.bankSms),
      isNull,
      reason: 'a passing test clears the "ran empty" fix card',
    );
  });
}
