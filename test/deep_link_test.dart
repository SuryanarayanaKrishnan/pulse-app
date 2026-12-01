import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/ingest_queue.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/api/ingest_api.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

void main() {
  testWidgets('pulse://ingest?text= queues a whole bank text', (tester) async {
    PulseTheme.useGoogleFonts = false;
    final sent = <PendingIngest>[];
    final session = SessionController(
      onboarded: true,
      signedIn: true,
      connected: true,
    );
    final router = buildRouter(session: session, analytics: NoopAnalytics());
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          kvStoreProvider.overrideWithValue(MemoryKvStore()),
          ingestSenderProvider.overrideWithValue((item) async {
            sent.add(item);
            return SendOutcome.sent;
          }),
        ],
        child: MaterialApp.router(theme: PulseTheme.dark, routerConfig: router),
      ),
    );
    router.go(
      'pulse://ingest?sender=MASHREQ&text='
      '${Uri.encodeQueryComponent('Purchase of AED 12.00 at TEST using card ending 0000')}',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Bank text added'), findsOneWidget);
    expect(sent, hasLength(1));
    expect(sent.single.channel, IngestChannel.sms);
    expect(sent.single.payload['sender'], 'MASHREQ');
    await tester.pump(const Duration(seconds: 2));
    expect(router.state.uri.path, Routes.home);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pulse://ingest deep link is queued for apple-shortcut', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    final sent = <PendingIngest>[];
    final session = SessionController(
      onboarded: true,
      signedIn: true,
      connected: true,
    );
    final router = buildRouter(session: session, analytics: NoopAnalytics());
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          kvStoreProvider.overrideWithValue(MemoryKvStore()),
          ingestSenderProvider.overrideWithValue((item) async {
            sent.add(item);
            return SendOutcome.sent;
          }),
        ],
        child: MaterialApp.router(theme: PulseTheme.dark, routerConfig: router),
      ),
    );
    router.go(
      'pulse://ingest?amount=45.50&merchant=Starbucks&card=Visa%204821',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(router.state.uri.path, Routes.appleIngest);
    expect(find.text('Payment captured'), findsOneWidget);
    expect(sent, hasLength(1));
    expect(sent.single.channel, IngestChannel.appleShortcut);
    expect((sent.single.payload['fields']! as Map)['amount_minor'], 4550);

    // Auto-navigates home after the confirmation.
    await tester.pump(const Duration(seconds: 2));
    expect(router.state.uri.path, Routes.home);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });

  testWidgets('invalid link shows an error instead of queueing', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    final sent = <PendingIngest>[];
    final session = SessionController(
      onboarded: true,
      signedIn: true,
      connected: true,
    );
    final router = buildRouter(session: session, analytics: NoopAnalytics());
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          kvStoreProvider.overrideWithValue(MemoryKvStore()),
          ingestSenderProvider.overrideWithValue((item) async {
            sent.add(item);
            return SendOutcome.sent;
          }),
        ],
        child: MaterialApp.router(theme: PulseTheme.dark, routerConfig: router),
      ),
    );
    router.go('pulse://ingest?merchant=Nothing');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Could not read that payment'), findsOneWidget);
    expect(sent, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });

  testWidgets(
    'Apple Pay setup shows the guided steps and waits for a payment',
    (tester) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(1170, 3200);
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
        initialLocation: Routes.applePaySetup,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [kvStoreProvider.overrideWithValue(MemoryKvStore())],
          child: MaterialApp.router(
            theme: PulseTheme.dark,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('0 of 3 working'), findsOneWidget);
      expect(find.text('Apple Pay and Wallet cards'), findsOneWidget);
      expect(find.text('Guide me step by step'), findsOneWidget);
      expect(find.text('Ask after shopping apps'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
}
