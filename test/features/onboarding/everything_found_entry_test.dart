import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/data/everything_found_providers.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/data/statements.dart' show EmailConnection;
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/demo/make_it_yours_screen.dart';
import 'package:pulse/features/onboarding/everything_found_screen.dart';
import 'package:pulse/features/plus/plus_screens.dart';

import '../../qa/harness.dart';
import 'found_fixture.dart';

/// Synthetic only. Where "Everything found" is reached from, and the
/// paywall never coming before the person's own setup (#337, #339).
class _DoneFill extends GmailFillController {
  @override
  GmailFillProgress? build() => const GmailFillProgress(
    phase: GmailFillPhase.done,
    found: 12,
    read: 12,
    added: 9,
    matched: 3,
  );

  @override
  Future<void> start({bool force = false}) async {}
}

Future<QaApp> _launch(
  WidgetTester tester, {
  String location = '/home',
  List<Transaction>? txs,
  MemoryKvStore? kv,
  SessionController? session,
  List<EmailConnection> mail = const [],
  bool gmailDone = false,
  QaData data = QaData.empty,
}) => launchApp(
  tester,
  data: data,
  location: location,
  session: session,
  size: const Size(393, 1400),
  dpr: 1,
  overrides: [
    if (data != QaData.demo) ...[
      transactionsProvider.overrideWith((ref) async => txs ?? foundFixture()),
      recurringTodayProvider.overrideWithValue(foundToday),
      kvStoreProvider.overrideWithValue(kv ?? _filledToday()),
      emailConnectionsProvider.overrideWith((ref) async => mail),
    ],
    if (gmailDone) gmailFillProvider.overrideWith(_DoneFill.new),
  ],
);

/// History was brought in today.
MemoryKvStore _filledToday() =>
    MemoryKvStore()..data[foundSinceKey] = foundToday.toIso();

SessionController _settingUp() =>
    SessionController(onboarded: true, signedIn: true, connected: false);

void main() {
  group('Home', () {
    testWidgets('first 30 days: a way back to what was found, with Hide', (
      tester,
    ) async {
      final kv = _filledToday();
      final app = await _launch(tester, kv: kv);
      await qaGuard(app, () async {
        expect(find.byKey(const Key('home-found-link')), findsOneWidget);
        expect(
          find.text('13 payments in the last 30 days · 2 to look at'),
          findsOneWidget,
        );

        await tester.tap(find.text('See everything found'));
        await app.settle(6);
        expect(find.byType(EverythingFoundScreen), findsOneWidget);
        await tester.tap(find.byKey(const Key('found-continue')));
        await app.settle(6);

        await tester.tap(find.byKey(const Key('home-found-hide')));
        await app.settle(4);
        expect(find.byKey(const Key('home-found-link')), findsNothing);
        expect(kv.data[foundHomeHiddenKey], '1');
      });
      await shutDown(tester);
    });

    testWidgets('no history brought in yet: no link', (tester) async {
      final app = await _launch(tester, kv: MemoryKvStore());
      await qaGuard(app, () async {
        expect(find.byKey(const Key('home-found-link')), findsNothing);
      });
      await shutDown(tester);
    });

    testWidgets('seeing what was found starts the 30 days', (tester) async {
      final kv = MemoryKvStore();
      final app = await _launch(tester, kv: kv, location: '/everything-found');
      await qaGuard(app, () async {
        expect(find.byType(EverythingFoundScreen), findsOneWidget);
        expect(kv.data[foundSinceKey], foundToday.toIso());
        await tester.tap(find.byKey(const Key('found-continue')));
        await app.settle(6);
        expect(find.byKey(const Key('home-found-link')), findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('after 30 days it is gone', (tester) async {
      final kv = MemoryKvStore()
        ..data[foundSinceKey] = foundToday.addDays(-30).toIso();
      final app = await _launch(tester, kv: kv);
      await qaGuard(app, () async {
        expect(find.byKey(const Key('home-found-link')), findsNothing);
      });
      await shutDown(tester);
    });

    testWidgets('only typed-in payments: nothing to offer', (tester) async {
      final app = await _launch(
        tester,
        txs: [
          foundTx(
            'm',
            'Starbucks',
            24,
            SpendCategory.dining,
            1,
            sources: ['manual'],
            source: TxSource.manual,
          ),
        ],
      );
      await qaGuard(app, () async {
        expect(find.byKey(const Key('home-found-link')), findsNothing);
      });
      await shutDown(tester);
    });
  });

  group('Setup', () {
    testWidgets('the setup list leads to Everything found and back', (
      tester,
    ) async {
      final session = _settingUp();
      final app = await _launch(tester, location: '/connect', session: session);
      await qaGuard(app, () async {
        expect(find.text('Set up Pulse'), findsOneWidget);
        expect(find.byKey(const Key('setup-found-link')), findsOneWidget);
        await tester.tap(find.byKey(const Key('setup-found-link')));
        await app.settle(6);
        expect(
          find.byType(EverythingFoundScreen),
          findsOneWidget,
          reason: 'reachable while setup is still going',
        );
        await tester.tap(find.byKey(const Key('found-continue')));
        await app.settle(6);
        expect(find.text('Set up Pulse'), findsOneWidget);
        expect(session.connected, isFalse);
      });
      await shutDown(tester);
    });

    testWidgets('"Add another email" shows only once a Gmail is in', (
      tester,
    ) async {
      Future<void> openHistory(QaApp app) async {
        await tester.tap(find.byKey(const Key('setup-step-history')));
        await app.settle(6);
        expect(find.text('Fill past months?'), findsOneWidget);
      }

      var app = await _launch(
        tester,
        location: '/connect',
        session: _settingUp(),
      );
      await qaGuard(app, () async {
        await openHistory(app);
        expect(find.byKey(const Key('setup-gmail')), findsOneWidget);
        expect(find.byKey(const Key('setup-gmail-another')), findsNothing);
      });
      await shutDown(tester);

      app = await _launch(
        tester,
        location: '/connect',
        session: _settingUp(),
        mail: const [
          EmailConnection(
            id: 'g1',
            email: 'test@example.com',
            status: 'active',
          ),
        ],
      );
      await qaGuard(app, () async {
        await openHistory(app);
        expect(find.byKey(const Key('setup-gmail-another')), findsOneWidget);
        expect(find.text('Add another email'), findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('after a Gmail fill: straight to what was found', (
      tester,
    ) async {
      final app = await _launch(
        tester,
        location: '/gmail-fill?status=connected',
        session: _settingUp(),
        gmailDone: true,
      );
      await qaGuard(app, () async {
        expect(find.text('See what Pulse found'), findsOneWidget);
        expect(
          find.byKey(const Key('gmail_fill_all')),
          findsOneWidget,
          reason: 'the full list is still one tap away',
        );
        await tester.tap(find.byKey(const Key('gmail_fill_see')));
        await app.settle(8);
        expect(find.byType(EverythingFoundScreen), findsOneWidget);
        expect(find.text('Needs a look · 2'), findsOneWidget);
      });
      await shutDown(tester);
    });
  });

  group('Paywall after value', () {
    testWidgets('never during setup: the paywall route goes back to setup', (
      tester,
    ) async {
      final app = await _launch(
        tester,
        location: '/plus',
        session: _settingUp(),
      );
      await qaGuard(app, () async {
        expect(find.byType(PlusPaywallScreen), findsNothing);
        expect(find.text('Set up Pulse'), findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('never in the demo: it asks to make Pulse yours first', (
      tester,
    ) async {
      final app = await _launch(
        tester,
        data: QaData.demo,
        location: '/plus',
        session: SessionController(
          onboarded: true,
          signedIn: false,
          connected: false,
          demo: true,
        ),
      );
      await qaGuard(app, () async {
        expect(find.byType(PlusPaywallScreen), findsNothing);
        expect(find.byType(MakeItYoursScreen), findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('once set up, Plus opens as before', (tester) async {
      final app = await _launch(tester, location: '/plus');
      await qaGuard(app, () async {
        expect(find.byType(PlusPaywallScreen), findsOneWidget);
      });
      await shutDown(tester);
    });
  });
}
