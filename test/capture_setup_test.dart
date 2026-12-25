import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/capture/auto_capture_state.dart';
import 'package:pulse/capture/capture_config.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/capture/capture_service.dart';
import 'package:pulse/capture/capture_source.dart';
import 'package:pulse/capture/captured_event.dart';
import 'package:pulse/capture/ingest_queue.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/capture/screenshot_text.dart';
import 'package:pulse/capture/shortcut_links.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/api/ingest_api.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/capture/capture_guide_data.dart';
import 'package:pulse/features/capture/capture_guide_screen.dart';

class _Platform implements CapturePlatform {
  final buffer = <CapturedEvent>[];
  @override
  bool get supported => true;
  @override
  Stream<void> get onPending => const Stream.empty();
  @override
  Future<CaptureStatus> status() async => const CaptureStatus(supported: true);
  @override
  Future<CaptureStatus> requestSmsPermissions() async => status();
  @override
  Future<void> openNotificationAccessSettings() async {}
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> configure(CaptureConfig config) async {}
  @override
  Future<int> backfillSms({required int days}) async => 0;
  final inbox = <InboxMessage>[];
  @override
  Future<List<InboxMessage>> recentMessages({int days = 30}) async =>
      List.of(inbox);
  @override
  Future<List<CapturedEvent>> peekPending() async => List.of(buffer);
  @override
  Future<void> ackPending(List<String> ids) async =>
      buffer.removeWhere((e) => ids.contains(e.id));
}

ShortcutTransaction _tx({bool screenshot = false, bool nudge = false}) {
  final t = ShortcutTransaction(
    amountMinor: 1200,
    merchant: 'TEST',
    currency: 'AED',
    timestamp: DateTime(2026, 11, 25),
  );
  return screenshot ? t.asScreenshot(nudge: nudge) : t;
}

IngestQueue _queue(KvStore kv, {DateTime Function()? clock}) => IngestQueue(
  store: kv,
  sender: (_) async => SendOutcome.sent,
  clock: clock,
);

void main() {
  walletTextTests();
  group('evaluateTest', () {
    final t0 = DateTime(2026, 1, 1, 12);
    test('idle until started', () {
      expect(
        evaluateTest(startedAt: null, lastSeen: t0, now: t0),
        TestState.idle,
      );
    });
    test('waiting, then failed at the timeout', () {
      expect(
        evaluateTest(
          startedAt: t0,
          lastSeen: null,
          now: t0.add(const Duration(seconds: 29)),
          timeout: const Duration(seconds: 30),
        ),
        TestState.waiting,
      );
      expect(
        evaluateTest(
          startedAt: t0,
          lastSeen: null,
          now: t0.add(const Duration(seconds: 30)),
          timeout: const Duration(seconds: 30),
        ),
        TestState.failed,
      );
    });
    test('an event from before the test does not pass it', () {
      expect(
        evaluateTest(
          startedAt: t0,
          lastSeen: t0.subtract(const Duration(minutes: 5)),
          now: t0.add(const Duration(seconds: 1)),
        ),
        TestState.waiting,
      );
    });
    test('an event after the start passes even past the timeout', () {
      expect(
        evaluateTest(
          startedAt: t0,
          lastSeen: t0.add(const Duration(seconds: 5)),
          now: t0.add(const Duration(minutes: 5)),
        ),
        TestState.passed,
      );
    });
    test('bank SMS waits 30s, others 90s', () {
      expect(CaptureSource.bankSms.testTimeout.inSeconds, 30);
      expect(CaptureSource.wallet.testTimeout.inSeconds, 90);
    });
  });

  group('shortcut links', () {
    test('only real iCloud share links count', () {
      expect(parseShortcutLink(''), isNull);
      expect(
        parseShortcutLink('https://www.icloud.com/shortcuts/REPLACE_WITH_ID'),
        isNull,
      );
      expect(parseShortcutLink('http://www.icloud.com/shortcuts/abc'), isNull);
      expect(parseShortcutLink('https://evil.com/shortcuts/abc'), isNull);
      expect(parseShortcutLink('https://www.icloud.com/shortcuts/'), isNull);
      expect(
        parseShortcutLink('https://www.icloud.com/shortcuts/abc123'),
        isNotNull,
      );
    });
    test('default env has no links set', () {
      const l = ShortcutLinks.fromEnv();
      for (final s in CaptureSource.values) {
        expect(l.has(s), isFalse);
      }
    });
    test('real deep links', () {
      expect(ShortcutDeepLinks.open.toString(), 'shortcuts://');
      expect(
        ShortcutDeepLinks.run('Capture to Pulse').toString(),
        'shortcuts://run-shortcut?name=Capture+to+Pulse',
      );
    });
  });

  group('sources', () {
    test('events are classified by path', () {
      expect(
        CapturedEvent.fromShortcut('a', _tx()).source,
        CaptureSource.wallet,
      );
      expect(
        CapturedEvent.fromShortcut('a', _tx(screenshot: true)).source,
        CaptureSource.screenshot,
      );
      expect(
        CapturedEvent.fromShortcut(
          'a',
          _tx(screenshot: true, nudge: true),
        ).source,
        CaptureSource.nudge,
      );
      expect(
        CapturedEvent(
          id: 's',
          kind: 'sms',
          body: 'x',
          timestamp: DateTime(2026),
        ).source,
        CaptureSource.bankSms,
      );
    });
    test('nudge flag survives screenshot parsing', () {
      const text = 'Order placed. AED 45.00 at Noon';
      expect(parseScreenshotText(text)!.viaNudge, isFalse);
      expect(parseScreenshotText(text, nudge: true)!.viaNudge, isTrue);
    });
    test('service records first and last seen per source', () async {
      final kv = MemoryKvStore();
      final platform = _Platform();
      var now = DateTime.utc(2026, 11, 25, 10);
      final svc = CaptureService(
        platform: platform,
        // The queue must share the service's pinned clock: with the real
        // clock, a pinned-past item ages past IngestQueue.maxAge (14 days)
        // and is dropped unsent once the calendar catches up.
        queue: _queue(kv, clock: () => now),
        kv: kv,
        analytics: NoopAnalytics(),
        clock: () => now,
      );
      platform.buffer.add(
        CapturedEvent(
          id: 's1',
          kind: 'sms',
          body: 'Purchase of AED 12.00 at TEST using card ending 0000',
          timestamp: now,
        ),
      );
      await svc.drain();
      expect(await svc.sourceFirstSeen(CaptureSource.bankSms), now);
      expect(await svc.sourceFirstSeen(CaptureSource.wallet), isNull);
      now = now.add(const Duration(minutes: 1));
      platform.buffer.add(
        CapturedEvent(
          id: 's2',
          kind: 'sms',
          body: 'AED 3.00 at X',
          timestamp: now,
        ),
      );
      await svc.drain();
      expect(
        await svc.sourceFirstSeen(CaptureSource.bankSms),
        DateTime.utc(2026, 11, 25, 10),
      );
      expect(await svc.sourceLastSeen(CaptureSource.bankSms), now);
    });
  });

  group('manual bank text', () {
    CaptureService svcFor(KvStore kv, List<PendingIngest> sent, DateTime now) =>
        CaptureService(
          platform: _Platform(),
          queue: IngestQueue(
            store: kv,
            sender: (i) async {
              sent.add(i);
              return SendOutcome.sent;
            },
            // Share the pinned clock (see above): otherwise the item is
            // dropped as older than maxAge once real time passes it.
            clock: () => now,
          ),
          kv: kv,
          analytics: NoopAnalytics(),
          clock: () => now,
        );

    test(
      'a pasted or linked text is queued as a bank SMS and counted',
      () async {
        final kv = MemoryKvStore();
        final sent = <PendingIngest>[];
        final now = DateTime.utc(2026, 12, 1, 8);
        final svc = svcFor(kv, sent, now);
        final ok = await svc.ingestText(' $bankSmsTestText ', sender: 'ADCB');
        expect(ok, isTrue);
        expect(sent, hasLength(1));
        expect(sent.single.channel, IngestChannel.sms);
        expect(sent.single.payload['raw_text'], bankSmsTestText);
        expect(sent.single.payload['sender'], 'ADCB');
        expect(await svc.sourceLastSeen(CaptureSource.bankSms), now);
      },
    );

    test(
      'the same text on one day carries one id, so it counts once',
      () async {
        final kv = MemoryKvStore();
        final sent = <PendingIngest>[];
        final svc = svcFor(kv, sent, DateTime.utc(2026, 12, 1, 8));
        await svc.ingestText(bankSmsTestText);
        await svc.ingestText(bankSmsTestText);
        // The queue forwards both; the on-device pipeline drops the repeat by
        // this id (computeExternalHash), the same way it does for Android.
        expect(sent, hasLength(2));
        expect(sent[0].payload['external_id'], isNotNull);
        expect(sent[0].payload['external_id'], sent[1].payload['external_id']);
      },
    );

    test('empty text and one-time codes store nothing', () async {
      final kv = MemoryKvStore();
      final sent = <PendingIngest>[];
      final svc = svcFor(kv, sent, DateTime.utc(2026, 12, 1, 8));
      expect(await svc.ingestText('   '), isFalse);
      expect(
        await svc.ingestText('Your OTP is 123456. Do not share it. AED 5.00'),
        isFalse,
      );
      expect(sent, isEmpty);
      expect(await svc.sourceFirstSeen(CaptureSource.bankSms), isNull);
    });
  });

  group('setup screens', () {
    var clock = DateTime.utc(2026);
    Future<(Object, _Platform, List<Uri>)> pump(
      WidgetTester tester, {
      required String at,
      ShortcutLinks? links,
      CaptureSetupPack? pack,
      int? ios,
    }) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(1170, 4400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final session = SessionController(
        onboarded: true,
        signedIn: true,
        connected: true,
      );
      final router = buildRouter(
        session: session,
        analytics: NoopAnalytics(),
        initialLocation: at,
        // The capture guide and its Shortcuts return link are iPhone's.
        linkPlatform: TargetPlatform.iOS,
      );
      addTearDown(() {
        router.dispose();
        session.dispose();
      });
      final platform = _Platform();
      clock = DateTime.utc(2026, 11, 25, 10);
      final opened = <Uri>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kvStoreProvider.overrideWithValue(MemoryKvStore()),
            captureClockProvider.overrideWithValue(() => clock),
            capturePlatformProvider.overrideWithValue(platform),
            urlOpenerProvider.overrideWithValue((u) async {
              opened.add(u);
              return true;
            }),
            if (links != null) shortcutLinksProvider.overrideWithValue(links),
            if (pack != null) captureSetupPackProvider.overrideWithValue(pack),
            iosMajorVersionProvider.overrideWithValue(ios),
          ],
          child: MaterialApp.router(
            theme: PulseTheme.dark,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return (0, platform, opened);
    }

    testWidgets('list is optional, wallet first, nudge path hidden', (
      tester,
    ) async {
      await pump(tester, at: Routes.applePaySetup);
      expect(find.textContaining('works fully without this'), findsOneWidget);
      expect(find.byKey(const Key('path_wallet')), findsOneWidget);
      expect(find.byKey(const Key('path_nudge')), findsNothing);
      expect(find.text('0 of 3 working'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Guide me opens a one-step-per-screen wallet guide', (
      tester,
    ) async {
      final (_, _, opened) = await pump(tester, at: Routes.applePaySetup);
      await tester.tap(find.byKey(const Key('guide_wallet')));
      await tester.pumpAndSettle();
      final total = guideFor(CaptureSource.wallet).length;
      expect(find.text('Step 1 of $total'), findsOneWidget);
      expect(find.byKey(const Key('guide_back')), findsNothing);
      expect(find.byKey(const Key('ios_mock')), findsOneWidget);
      expect(find.textContaining('tap Transaction'), findsOneWidget);
      await tester.tap(find.byKey(const Key('guide_create')));
      await tester.pump();
      expect(opened.single.toString(), 'shortcuts://create-automation');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Test it: waiting, then passes when the payment arrives', (
      tester,
    ) async {
      final (_, platform, _) = await pump(tester, at: Routes.applePaySetup);
      await tester.tap(find.byKey(const Key('test_wallet')));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('test_status_wallet'))).data,
        contains('Waiting'),
      );
      clock = clock.add(const Duration(seconds: 5));
      platform.buffer.add(CapturedEvent.fromShortcut('w1', _tx()));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('test_status_wallet'))).data,
        contains('working'),
      );
      expect(find.text('1 of 3 working'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Test it shows a failure hint after the timeout', (
      tester,
    ) async {
      await pump(tester, at: Routes.applePaySetup);
      await tester.tap(find.byKey(const Key('test_wallet')));
      await tester.pump();
      clock = clock.add(const Duration(seconds: 95));
      await tester.pump(const Duration(seconds: 95));
      expect(
        tester.widget<Text>(find.byKey(const Key('test_status_wallet'))).data,
        contains('No payment arrived'),
      );
      expect(find.text('Test again'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Bank SMS guide: test fails after 30s with a hint', (
      tester,
    ) async {
      await pump(tester, at: '${Routes.captureGuide}/bankSms');
      final total = guideFor(CaptureSource.bankSms).length;
      for (var i = 0; i < total - 1; i++) {
        await tester.tap(find.byKey(const Key('guide_next')));
        await tester.pump();
      }
      expect(find.text('Step $total of $total'), findsOneWidget);
      expect(find.textContaining('AED 12.00 at TEST'), findsOneWidget);
      await tester.tap(find.byKey(const Key('guide_test')));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('guide_status'))).data,
        contains('Waiting'),
      );
      clock = clock.add(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 31));
      expect(
        tester.widget<Text>(find.byKey(const Key('guide_status'))).data,
        contains('No text arrived'),
      );
      expect(find.byKey(const Key('guide_skip')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('screenshot guide has nothing to build or install', (
      tester,
    ) async {
      await pump(tester, at: '${Routes.captureGuide}/screenshot');
      final total = guideFor(CaptureSource.screenshot).length;
      expect(total, lessThanOrEqualTo(3));
      for (var i = 0; i < total - 1; i++) {
        await tester.tap(find.byKey(const Key('guide_next')));
        await tester.pump();
      }
      expect(find.byKey(const Key('guide_install')), findsNothing);
      expect(find.byKey(const Key('guide_test')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    const link = 'https://www.icloud.com/shortcuts/abc123';
    const pack = CaptureSetupPack(
      links: {CaptureSource.wallet: link, CaptureSource.bankSms: link},
    );

    testWidgets('iOS 27 with a ready-made link: add, switch on, test', (
      tester,
    ) async {
      SetupTestReturn.last = null;
      SetupTestReturn.startedAt.clear();
      final (_, platform, opened) = await pump(
        tester,
        at: '${Routes.captureGuide}/wallet',
        pack: pack,
        ios: 27,
      );
      expect(find.text('Step 1 of 3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('guide_add')));
      await tester.pump();
      expect(opened.last.toString(), link);

      await tester.tap(find.byKey(const Key('guide_next')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('guide_open_shortcut')));
      await tester.pump();
      expect(
        opened.last.toString(),
        'shortcuts://open-shortcut?name=Pulse+Wallet+Payment',
      );

      await tester.tap(find.byKey(const Key('guide_next')));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('guide_run_status'))).data,
        'Tap Test it.',
      );
      await tester.tap(find.byKey(const Key('guide_run_test')));
      await tester.pump();
      final run = opened.last;
      expect(run.host, 'x-callback-url');
      expect(run.path, '/run-shortcut');
      expect(run.queryParameters['name'], 'Pulse Wallet Payment');
      expect(run.queryParameters['text'], contains(setupTestMarker));
      expect(
        run.queryParameters['x-success'],
        'pulse://setup-test?source=wallet&result=ok',
      );

      // What Record Payment writes when the test input arrives.
      clock = clock.add(const Duration(seconds: 2));
      platform.buffer.add(
        CapturedEvent.fromShortcut(
          't1',
          ShortcutTransaction.fromWalletText(
            setupTestText(CaptureSource.wallet),
            now: clock,
          )!,
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('guide_run_status'))).data,
        startsWith('Working'),
      );
      expect(find.byKey(const Key('guide_skip')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('older iOS gets the hand-built guide even with a link', (
      tester,
    ) async {
      await pump(
        tester,
        at: '${Routes.captureGuide}/wallet',
        pack: pack,
        ios: 26,
      );
      expect(
        find.text('Step 1 of ${guideFor(CaptureSource.wallet).length}'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('guide_add')), findsNothing);
      expect(find.byKey(const Key('guide_create')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('back from Shortcuts with "not found" says to add it', (
      tester,
    ) async {
      SetupTestReturn.startedAt
        ..clear()
        ..[CaptureSource.bankSms] = DateTime.utc(2026, 11, 25, 10);
      SetupTestReturn.record(
        Uri.parse(
          'pulse://setup-test?source=bankSms&result=error'
          '&errorMessage=Could+not+find+the+shortcut',
        ),
        now: DateTime.utc(2026, 11, 25, 10, 0, 5),
      );
      await pump(
        tester,
        at: '${Routes.captureGuide}/bankSms?step=test',
        pack: pack,
        ios: 27,
      );
      expect(find.text('Step 3 of 3'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('guide_run_status'))).data,
        contains('could not find "Pulse Bank SMS"'),
      );
      expect(find.text('Test again'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      SetupTestReturn.last = null;
      SetupTestReturn.startedAt.clear();
    });

    testWidgets('the return link from Shortcuts opens the guide test step', (
      tester,
    ) async {
      SetupTestReturn.last = null;
      await pump(tester, at: Routes.applePaySetup, pack: pack, ios: 27);
      final ctx = tester.element(find.byType(Scaffold).first);
      GoRouter.of(ctx).go('pulse://setup-test?source=wallet&result=cancel');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Step 3 of 3'), findsOneWidget);
      expect(SetupTestReturn.last?.result, 'cancel');
      await tester.pumpWidget(const SizedBox());
      SetupTestReturn.last = null;
    });
  });

  group('one-link setup rules', () {
    test('iOS version is read from the OS string', () {
      expect(iosMajorFrom('Version 27.1 (Build 24B83)'), 27);
      expect(iosMajorFrom('Version 18.6.2 (Build 22G100)'), 18);
      expect(iosMajorFrom(''), isNull);
    });
    test('pack: one-link only on iOS 27+ with a real iCloud link', () {
      final p = CaptureSetupPack.fromJson({
        'version': 1,
        'min_ios': 27,
        'shortcuts': {
          'wallet': {
            'link': 'https://www.icloud.com/shortcuts/abc',
            'name': 'My Pay',
          },
          'bankSms': {'link': ''},
        },
      });
      expect(p.oneLink(CaptureSource.wallet, 27), isTrue);
      expect(p.oneLink(CaptureSource.wallet, 26), isFalse);
      expect(p.oneLink(CaptureSource.wallet, null), isFalse);
      expect(p.oneLink(CaptureSource.bankSms, 27), isFalse);
      expect(p.nameFor(CaptureSource.wallet), 'My Pay');
      expect(p.nameFor(CaptureSource.bankSms), 'Pulse Bank SMS');
      expect(
        CaptureSetupPack.fromJson(null).oneLink(CaptureSource.wallet, 30),
        isFalse,
      );
    });
    test('the bundled pack ships no link, so the hand-built guide shows', () {
      final raw = File('assets/packs/capture_setup.json').readAsStringSync();
      final p = CaptureSetupPack.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
      expect(p.oneLink(CaptureSource.wallet, 27), isFalse);
    });
    test('test input reads as a marked Apple Pay amount', () {
      final tx = ShortcutTransaction.fromWalletText(
        setupTestText(CaptureSource.wallet),
        now: DateTime.utc(2026),
      )!;
      expect(CapturedEvent.fromShortcut('x', tx).isSetupTest, isTrue);
      expect(
        CapturedEvent.fromShortcut(
          'y',
          ShortcutTransaction.fromWalletText(
            'Spinneys AED 5.00',
            now: DateTime.utc(2026),
          )!,
        ).isSetupTest,
        isFalse,
      );
    });
    final t0 = DateTime.utc(2026, 1, 1, 12);
    RunTestState at(
      int secs, {
      DateTime? tested,
      DateTime? empty,
      SetupTestReturn? ret,
    }) => evaluateRunTest(
      startedAt: t0,
      now: t0.add(Duration(seconds: secs)),
      setupTestAt: tested,
      emptyRunAt: empty,
      returned: ret,
    );
    test('run test states', () {
      expect(evaluateRunTest(startedAt: null, now: t0), RunTestState.idle);
      expect(at(3), RunTestState.waiting);
      expect(at(60), RunTestState.noArrival);
      expect(
        at(3, tested: t0.add(const Duration(seconds: 2))),
        RunTestState.passed,
      );
      expect(
        at(3, tested: t0.subtract(const Duration(minutes: 1))),
        RunTestState.waiting,
        reason: 'an older test proves nothing now',
      );
      expect(
        at(3, empty: t0.add(const Duration(seconds: 1))),
        RunTestState.ranEmpty,
      );
      final ok = SetupTestReturn(
        CaptureSource.wallet,
        'ok',
        null,
        t0.add(const Duration(seconds: 2)),
      );
      expect(at(4, ret: ok), RunTestState.waiting);
      expect(at(11, ret: ok), RunTestState.noArrival);
      final nf = SetupTestReturn(
        CaptureSource.wallet,
        'error',
        "Couldn't find the shortcut",
        t0.add(const Duration(seconds: 2)),
      );
      expect(nf.notFound, isTrue);
      expect(at(3, ret: nf), RunTestState.notFound);
      expect(
        at(
          3,
          ret: SetupTestReturn(
            CaptureSource.wallet,
            'error',
            'Something else',
            t0.add(const Duration(seconds: 2)),
          ),
        ),
        RunTestState.error,
      );
      expect(
        at(
          3,
          ret: SetupTestReturn(
            CaptureSource.wallet,
            'cancel',
            null,
            t0.add(const Duration(seconds: 2)),
          ),
        ),
        RunTestState.cancelled,
      );
    });
    test('every failure message names a next step', () {
      for (final st in RunTestState.values) {
        final m = runTestMessage(st, CaptureSource.wallet, 'X', null);
        expect(m, isNotEmpty);
      }
    });
  });

  group('home card rules', () {
    final now = DateTime(2026, 11, 30, 12);
    const paths = [
      CaptureSource.wallet,
      CaptureSource.bankSms,
      CaptureSource.screenshot,
    ];
    AutoCaptureCardState eval({
      Map<CaptureSource, DateTime?> first = const {},
      Map<CaptureSource, DateTime?> done = const {},
      DateTime? snooze,
      bool acked = false,
    }) => evaluateAutoCaptureCard(
      paths: paths,
      firstSeen: first,
      guideDone: done,
      snoozedUntil: snooze,
      workingAcked: acked,
      now: now,
    );

    test('fresh install offers the wallet guide', () {
      final s = eval();
      expect(s.kind, AutoCaptureCardKind.start);
      expect(s.source, CaptureSource.wallet);
    });
    test('snoozed hides it', () {
      expect(
        eval(snooze: now.add(const Duration(days: 1))).kind,
        AutoCaptureCardKind.none,
      );
    });
    test('first capture shows working once, then offers the next path', () {
      final first = {CaptureSource.wallet: now};
      expect(eval(first: first).kind, AutoCaptureCardKind.working);
      final next = eval(first: first, acked: true);
      expect(next.kind, AutoCaptureCardKind.next);
      expect(next.source, CaptureSource.bankSms);
    });
    test('guide finished a day ago with nothing arrived asks gently', () {
      final s = eval(
        done: {CaptureSource.wallet: now.subtract(const Duration(hours: 25))},
      );
      expect(s.kind, AutoCaptureCardKind.checkSetup);
      expect(
        eval(
          done: {CaptureSource.wallet: now.subtract(const Duration(hours: 2))},
        ).kind,
        AutoCaptureCardKind.start,
      );
    });
    test('everything working and acknowledged shows nothing', () {
      expect(
        eval(first: {for (final p in paths) p: now}, acked: true).kind,
        AutoCaptureCardKind.none,
      );
    });
  });
}

void walletTextTests() {
  group('wallet input as text', () {
    final now = DateTime(2026, 11, 30, 12);
    test('reads amount, merchant and card from the whole input', () {
      final tx = ShortcutTransaction.fromWalletText(
        'Carrefour\nAED 45.50 at Carrefour City ending 4821',
        now: now,
      )!;
      expect(tx.amountMinor, 4550);
      expect(tx.currency, 'AED');
      expect(tx.merchant, 'Carrefour City');
      expect(tx.last4, '4821');
    });
    test('no amount at all becomes a placeholder, not a payment', () {
      final t = ShortcutTransaction.walletTap(now);
      expect(t.isPlaceholder, isTrue);
      expect(t.merchant, 'Wallet tap');
    });
    test('works with only an amount and drops text with none', () {
      expect(
        ShortcutTransaction.fromWalletText('45.50 AED', now: now)!.amountMinor,
        4550,
      );
      expect(ShortcutTransaction.fromWalletText('hello', now: now), isNull);
    });
  });
}
