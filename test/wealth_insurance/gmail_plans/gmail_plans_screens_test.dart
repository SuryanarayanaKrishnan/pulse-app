import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/entitlement/plus_gate.dart';
import 'package:pulse/core/network/cloud_access.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/auth/session.dart';

import 'plan_support.dart';

/// The free and Plus split of Gmail (#576) as the person sees it, through
/// the app's own routes: one quiet Plus row where each Plus part lives,
/// the paywall it opens, and the same screen once Plus is on.

class _Repo extends MockPulseRepository {
  _Repo(this.conns) : super(latency: Duration.zero);
  final List<EmailConnection> conns;
  var starts = 0;

  @override
  Future<Uri?> startGmailConnect() async {
    starts++;
    return null;
  }

  @override
  Future<List<EmailConnection>> emailConnections() async => List.of(conns);
}

/// The fill as the app would end it on the free plan, without Gmail.
class _FreeFill extends GmailFillController {
  @override
  GmailFillProgress? build() => null;

  @override
  Future<void> start({bool force = false}) async {
    await Future<void>.delayed(Duration.zero);
    mailbox = 'me@example.com';
    state = const GmailFillProgress(
      phase: GmailFillPhase.done,
      found: 12,
      read: 12,
      added: 9,
      matched: 3,
      fullHistory: false,
    );
  }
}

Future<_Repo> _pump(
  WidgetTester tester,
  String location,
  FixedEntitlementService plan, {
  List<EmailConnection> conns = const [
    EmailConnection(id: 'c1', email: 'me@example.com', status: 'active'),
  ],
  bool bigText = false,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  if (bigText) tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final repo = _Repo(List.of(conns));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        entitlementServiceProvider.overrideWithValue(plan),
        cloudAccessProvider.overrideWithValue(CloudAccess.ready),
        signedInEmailProvider.overrideWithValue('me@example.com'),
        gmailFillProvider.overrideWith(_FreeFill.new),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: PulseApp(initialLocation: location),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 2));
  return repo;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _reveal(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump(const Duration(milliseconds: 300));
}

Finder _badgeIn(String key) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(PlusBadge));

void main() {
  testWidgets('free: Connections shows one quiet Plus row for each Plus part; '
      'the second Gmail opens the paywall; buying Plus lets it be added', (
    tester,
  ) async {
    final repo = await _pump(
      tester,
      '/settings/connections',
      FixedEntitlementService(Plan.free),
    );
    expect(find.text('Gmail. Reading bank and card alerts.'), findsOneWidget);
    expect(find.text('Add a second Gmail'), findsOneWidget);
    expect(_badgeIn('connection_gmail_other'), findsOneWidget);
    expect(_badgeIn('connection_gmail_plus_history'), findsOneWidget);
    await _reveal(tester, find.byKey(const Key('settings_email_receipts')));
    expect(_badgeIn('settings_email_receipts'), findsOneWidget);
    expect(
      find.byKey(const Key('settings_email_receipts_switch')),
      findsNothing,
      reason: 'receipts from any shop are Plus, so no switch that looks on',
    );
    expect(
      find.textContaining('from your first Gmail, from the last 30 days on'),
      findsOneWidget,
    );
    expect(
      find.byType(PlusBadge),
      findsNWidgets(3),
      reason: 'one per Plus part, nothing repeated',
    );

    // The second Gmail is Plus: the paywall, and Google is never opened.
    await tester.ensureVisible(find.byKey(const Key('connection_gmail_other')));
    await tester.tap(find.byKey(const Key('connection_gmail_other')));
    await _settle(tester);
    expect(
      find.text(
        'A second Gmail is part of Plus. Budgeting, card '
        'tracking and everyday card advice stay free.',
      ),
      findsOneWidget,
    );
    expect(repo.starts, 0);
    expect(find.text('All of your email'), findsOneWidget);

    // Buy Plus (the beta's test billing).
    await tester.tap(find.text('Continue'));
    await _settle(tester);
    await tester.tap(find.text('Confirm test purchase'));
    await _settle(tester);
    expect(find.text('Plus is on'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));

    // Back on Connections: every Plus row is gone, a Gmail can be added.
    expect(find.byType(PlusBadge), findsNothing);
    expect(find.text('Use a different email'), findsOneWidget);
    expect(
      find.text('Gmail. Reading statement and alert emails.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('connection_gmail_other')));
    await _settle(tester);
    expect(repo.starts, 1, reason: 'a second Gmail is allowed on Plus');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a second Gmail kept after Plus ended shows as paused, and '
      'the history row opens the paywall', (tester) async {
    await _pump(
      tester,
      '/settings/connections',
      FixedEntitlementService(Plan.free),
      conns: const [
        EmailConnection(id: 'c1', email: 'me@example.com', status: 'active'),
        EmailConnection(id: 'c2', email: 'bank@example.com', status: 'active'),
      ],
    );
    expect(find.text('Gmail. Reading bank and card alerts.'), findsOneWidget);
    expect(
      find.text('Gmail. Paused, a second Gmail is read with Plus.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('connection_gmail_plus_history')));
    await _settle(tester);
    expect(
      find.textContaining('Your full email history is part of Plus.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Plus: no Plus rows; every Gmail read; receipts follow Gmail', (
    tester,
  ) async {
    await _pump(
      tester,
      '/settings/connections',
      FixedEntitlementService(Plan.plus),
      conns: const [
        EmailConnection(id: 'c1', email: 'me@example.com', status: 'active'),
        EmailConnection(id: 'c2', email: 'bank@example.com', status: 'active'),
      ],
    );
    expect(find.byType(PlusBadge), findsNothing);
    expect(
      find.text('Gmail. Reading statement and alert emails.'),
      findsNWidgets(2),
    );
    await _reveal(tester, find.byKey(const Key('settings_email_receipts')));
    expect(
      tester
          .widget<Switch>(
            find.byKey(const Key('settings_email_receipts_switch')),
          )
          .value,
      isTrue,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('free fill: says 30 days, one quiet Plus line opens the '
      'paywall', (tester) async {
    await _pump(
      tester,
      '/gmail-fill?status=connected',
      FixedEntitlementService(Plan.free),
    );
    await _settle(tester);
    expect(
      find.text(
        'Read 12 bank emails from the last 30 days. New ones are read each '
        'time you open Pulse.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('12 months'), findsNothing);
    expect(_badgeIn('gmail_fill_plus'), findsOneWidget);
    await tester.tap(find.byKey(const Key('gmail_fill_plus')));
    await _settle(tester);
    expect(
      find.textContaining('Your full email history is part of Plus.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('free Connections at 2x text in dark mode: nothing overflows', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await _pump(
      tester,
      '/settings/connections',
      FixedEntitlementService(Plan.free),
      bigText: true,
    );
    expect(tester.takeException(), isNull);
    await _reveal(tester, find.byKey(const Key('settings_email_receipts')));
    expect(tester.takeException(), isNull);
    expect(find.byType(PlusBadge), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
  });
}
