import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Material, MaterialApp;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/bank_sample.dart';
import 'package:pulse/capture/capture_config.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/capture/capture_service.dart';
import 'package:pulse/capture/captured_event.dart';
import 'package:pulse/capture/ingest_queue.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/capture/user_senders.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/capture/add_bank_sheet.dart';

class _Platform implements CapturePlatform {
  _Platform({this.inbox = const []});
  final List<InboxMessage> inbox;
  CaptureConfig? configured;
  int backfillDays = 0;
  @override
  bool get supported => true;
  @override
  Stream<void> get onPending => const Stream.empty();
  @override
  Future<CaptureStatus> status() async =>
      const CaptureStatus(supported: true, smsReceive: true, smsRead: true);
  @override
  Future<CaptureStatus> requestSmsPermissions() => status();
  @override
  Future<void> openNotificationAccessSettings() async {}
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> configure(CaptureConfig config) async => configured = config;
  @override
  Future<int> backfillSms({required int days}) async {
    backfillDays = days;
    return 7;
  }

  @override
  Future<List<InboxMessage>> recentMessages({int days = 30}) async => inbox;
  @override
  Future<List<CapturedEvent>> peekPending() async => const [];
  @override
  Future<void> ackPending(List<String> ids) async {}
}

const _text =
    'Purchase of AED 28.00 at BEAN & LEAF with Credit Card *1156. '
    'Avl limit AED 18,420.00';

void main() {
  group('UserSenders', () {
    test('keeps names, refuses phone numbers and junk', () {
      expect(UserSenders.clean('  WIO  Bank '), 'WIO Bank');
      expect(UserSenders.clean('+971501234567'), isNull);
      expect(UserSenders.clean('1234'), isNull);
      expect(UserSenders.clean('a'), isNull);
      expect(UserSenders.clean('bad<script>'), isNull);
    });

    test(
      'add is idempotent, case and punctuation blind; remove works',
      () async {
        final u = UserSenders(MemoryKvStore());
        expect(await u.add('NBF'), 'NBF');
        expect(await u.add('nbf'), 'nbf');
        expect(await u.add('AD-Wio'), 'AD-Wio');
        expect(await u.read(), ['NBF', 'AD-Wio']);
        await u.remove('N.B.F');
        expect(await u.read(), ['AD-Wio']);
        expect(await u.add('123'), isNull);
      },
    );

    test('unreadable storage reads as empty', () async {
      final kv = MemoryKvStore()..data[UserSenders.storageKey] = '{nope';
      expect(await UserSenders(kv).read(), isEmpty);
    });
  });

  group('readBankSample', () {
    test('reads a purchase', () {
      final r = readBankSample('NEWBANK', _text)!;
      expect(r.amount, 'AED 28.00');
      expect(r.merchant, 'BEAN & LEAF');
      expect(r.last4, '1156');
      expect(r.isIncome, isFalse);
    });

    test('one-time codes and non-payments are not readable', () {
      expect(
        readBankSample('NEWBANK', 'Your OTP is 123456, do not share'),
        isNull,
      );
      expect(readBankSample('NEWBANK', 'Happy new year from us'), isNull);
      expect(readBankSample('NEWBANK', '   '), isNull);
    });
  });

  group('CaptureService', () {
    late _Platform platform;
    late MemoryKvStore kv;
    late CaptureService service;
    setUp(() {
      platform = _Platform();
      kv = MemoryKvStore();
      service = CaptureService(
        platform: platform,
        queue: IngestQueue(store: kv, sender: (_) async => SendOutcome.sent),
        kv: kv,
        analytics: NoopAnalytics(),
        flushInterval: const Duration(days: 1),
      );
    });
    tearDown(() => service.dispose());

    test(
      'addBank saves the sender, pushes it to the filter, imports history',
      () async {
        final n = await service.addBank('NBF');
        expect(n, 7);
        expect(platform.backfillDays, 90);
        expect(platform.configured!.bankSenderIds, contains('NBF'));
        expect(platform.configured!.bankSenderIds, contains('ENBD'));
        expect(await service.addedBanks(), ['NBF']);
      },
    );

    test('a bad sender is refused and nothing changes', () async {
      expect(await service.addBank('+97150'), isNull);
      expect(platform.configured, isNull);
    });

    test('added banks are applied again when capture starts', () async {
      await service.addBank('NBF');
      platform.configured = null;
      await service.start();
      expect(platform.configured!.bankSenderIds, contains('NBF'));
    });

    test('removeBank takes it out of the filter', () async {
      await service.addBank('ZZBANK');
      await service.removeBank('ZZBANK');
      expect(platform.configured!.bankSenderIds, isNot(contains('ZZBANK')));
    });
  });

  group('Add a bank sheet', () {
    Future<_Platform> pump(
      WidgetTester t, {
      List<InboxMessage> inbox = const [],
    }) async {
      PulseTheme.useGoogleFonts = false;
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final p = _Platform(inbox: inbox);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            capturePlatformProvider.overrideWithValue(p),
            kvStoreProvider.overrideWithValue(MemoryKvStore()),
          ],
          child: MaterialApp(
            theme: PulseTheme.light,
            home: const Material(child: AddBankSheet()),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));
      return p;
    }

    testWidgets('pick a text from messages, confirm, bank is added', (t) async {
      final p = await pump(
        t,
        inbox: [
          InboxMessage(
            sender: 'NEWBANK',
            body: _text,
            at: DateTime(2026, 11, 30),
          ),
        ],
      );
      expect(find.text('NEWBANK'), findsOneWidget);
      await t.tap(find.text('NEWBANK'));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('bank-reading-amount')), findsOneWidget);
      expect(find.text('AED 28.00'), findsOneWidget);
      await t.tap(find.byKey(const Key('bank-add')));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('NEWBANK added'), findsOneWidget);
      expect(find.textContaining('Found 7 payments'), findsOneWidget);
      expect(p.configured!.bankSenderIds, contains('NEWBANK'));
    });

    testWidgets(
      'with no readable messages it starts on paste, and reads a pasted text',
      (t) async {
        await pump(t);
        expect(find.byKey(const Key('bank-sender')), findsOneWidget);
        await t.enterText(find.byKey(const Key('bank-sender')), 'NBF');
        await t.enterText(find.byKey(const Key('bank-body')), _text);
        await t.pump();
        await t.tap(find.byKey(const Key('bank-read')));
        await t.pump(const Duration(milliseconds: 50));
        expect(find.text('Yes, add NBF'), findsOneWidget);
      },
    );

    testWidgets('an unreadable text says so and offers another try', (t) async {
      await pump(t);
      await t.enterText(find.byKey(const Key('bank-sender')), 'NBF');
      await t.enterText(find.byKey(const Key('bank-body')), 'Happy new year');
      await t.pump();
      await t.tap(find.byKey(const Key('bank-read')));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Cannot read this one yet'), findsOneWidget);
      expect(find.byKey(const Key('bank-add')), findsNothing);
    });
  });
}
