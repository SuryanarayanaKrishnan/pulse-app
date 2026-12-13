import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/capture_source.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/everything_found_providers.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/data/statements.dart' show EmailConnection;
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/budgets/budget_import_screen.dart';
import 'package:pulse/features/capture/capture_guide_data.dart';
import 'package:pulse/features/onboarding/everything_found_screen.dart';
import 'package:pulse/features/onboarding/setup_steps.dart';

import '../../qa/harness.dart';
import 'found_fixture.dart';

/// Synthetic only. Onboarding wiring (#337): every action gives an immediate
/// visible result, and sources that cannot read the past say so up front.
Future<QaApp> _launch(
  WidgetTester tester, {
  String location = '/everything-found',
  List<Transaction>? txs,
  MemoryKvStore? kv,
  SessionController? session,
  List<EmailConnection> mail = const [],
  bool importSheet = false,
}) => launchApp(
  tester,
  data: QaData.empty,
  location: location,
  session: session,
  size: const Size(393, 1400),
  dpr: 1,
  overrides: [
    if (txs != null) transactionsProvider.overrideWith((ref) async => txs),
    recurringTodayProvider.overrideWithValue(
      importSheet ? const CalDate(2026, 9, 15) : foundToday,
    ),
    kvStoreProvider.overrideWithValue(kv ?? MemoryKvStore()),
    emailConnectionsProvider.overrideWith((ref) async => mail),
    if (importSheet)
      sheetFetcherProvider.overrideWithValue(
        (_) async =>
            File('test/fixtures/sheets/google_export.xlsx').readAsBytesSync(),
      ),
  ],
);

void main() {
  group('Honest from-now', () {
    test('wallet and bank-text guides say past cannot be read back', () {
      for (final source in [CaptureSource.wallet, CaptureSource.bankSms]) {
        for (final oneLink in [true, false]) {
          final first = guideFor(source, oneLink: oneLink).first;
          expect(
            first.body,
            contains('from now on'),
            reason: '$source oneLink=$oneLink first step',
          );
          expect(first.body, contains('statement or Gmail'));
        }
      }
    });

    test('setup steps say from now on, not every payment ever', () {
      expect(SetupStep.walletTaps.why, contains('from now on'));
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(SetupStep.bankTexts.why, contains('from now on'));
      // Android reads the last 90 days of bank texts once.
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(SetupStep.bankTexts.why, contains('last 90 days'));
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('Everything found, nothing yet', () {
    testWidgets('no dead end: statement and Gmail actions are right there', (
      tester,
    ) async {
      final app = await _launch(tester, txs: const []);
      await qaGuard(app, () async {
        expect(find.byKey(const Key('found-empty')), findsOneWidget);
        expect(
          find.textContaining('only log from when you set them up'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('found-empty-statement')), findsOneWidget);
        expect(find.text('Connect Gmail'), findsOneWidget);
        // Tapping Gmail answers at once (sign-in sheet on this build),
        // never a silent nothing.
        await tester.tap(find.byKey(const Key('found-empty-gmail')));
        await app.settle(6);
        expect(find.textContaining('bank emails'), findsWidgets);
      });
      await shutDown(tester);
    });

    testWidgets('one mailbox in: the offer is a second email', (tester) async {
      final app = await _launch(
        tester,
        txs: const [],
        mail: const [
          EmailConnection(
            id: 'g1',
            email: 'test@example.com',
            status: 'active',
          ),
        ],
      );
      await qaGuard(app, () async {
        expect(find.text('Add another email'), findsOneWidget);
        expect(find.text('Connect Gmail'), findsNothing);
      });
      await shutDown(tester);
    });
  });

  group('Sheet import in setup', () {
    testWidgets('imported payments land straight on Everything found', (
      tester,
    ) async {
      final kv = MemoryKvStore();
      final app = await _launch(
        tester,
        location: '/connect',
        kv: kv,
        session: SessionController(
          onboarded: true,
          signedIn: true,
          connected: false,
        ),
        importSheet: true,
      );
      await qaGuard(app, () async {
        await tester.tap(find.byKey(const Key('setup-step-history')));
        await app.settle(6);
        await tester.tap(find.byKey(const Key('setup-import')));
        await app.settle(6);
        await tester.enterText(
          find.byKey(const Key('import_link')),
          'https://docs.google.com/spreadsheets/d/'
          '1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit',
        );
        await tester.tap(find.text('Read the sheet'));
        await app.settle(10);
        final apply = find.byKey(const Key('import_apply'));
        await tester.scrollUntilVisible(apply, 200);
        await tester.tap(apply);
        await app.settle(12);
        expect(
          find.byType(EverythingFoundScreen),
          findsOneWidget,
          reason: 'like a statement or Gmail, import shows what it found',
        );
        expect(find.byKey(const Key('found-count')), findsOneWidget);
        expect(
          kv.data[foundSinceKey],
          '2026-09-15',
          reason: 'the 30-day way back starts from the import',
        );
      });
      await shutDown(tester);
    });
  });
}
