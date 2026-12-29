import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, SnackBar, SnackBarAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/app.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/onboarding/start_choice.dart';
import 'package:pulse/features/tour/tour_progress.dart';

/// Pumps the real app root in on-device mode (no backend). The tour is
/// already seen, so the intro is what a first launch lands on.
Future<void> _pump(
  WidgetTester tester, {
  required SessionController session,
  MemoryKvStore? kv,
  Size size = const Size(390, 844),
  double dpr = 3,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  PulseTheme.useGoogleFonts = false;
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final store = kv ?? (MemoryKvStore()..data['tour.seen'] = '1');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(store),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        sessionProvider.overrideWith((ref) => session),
      ],
      child: const PulseApp(),
    ),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Setup asks for the country first (#725): the suggested one, then the list.
Future<void> _answerCountry(WidgetTester tester) async {
  expect(find.byKey(const Key('setup-country-title')), findsOneWidget);
  await tester.tap(find.byKey(const Key('setup-country-next')));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  final signInText = find.textContaining(
    RegExp('Continue with (Apple|Google)|Email me a code'),
  );

  testWidgets('on-device: one choice, no sign-in, no restore question', (
    tester,
  ) async {
    final store = MemoryKvStore();
    await _pump(
      tester,
      session: SessionController(requireSignIn: false, store: store),
    );
    expect(find.byKey(const Key('start-fresh')), findsOneWidget);
    expect(find.byKey(const Key('try-sample')), findsOneWidget);
    expect(signInText, findsNothing);
    expect(find.text('Restore from backup'), findsNothing);
  });

  testWidgets('sample data goes straight home and is remembered', (
    tester,
  ) async {
    final store = MemoryKvStore();
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(
      tester,
      kv: kv,
      session: SessionController(requireSignIn: false, store: store),
    );
    await tester.tap(find.byKey(const Key('try-sample')));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Safe pace per day'), findsOneWidget);
    expect(signInText, findsNothing);
    expect(kv.data[startChoiceKey], 'sample');
    expect(store.data['session.onboarded'], '1');
    expect(store.data['session.connected'], '1');
  });

  testWidgets('start fresh goes to connect, never to sign-in', (tester) async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(
      tester,
      kv: kv,
      session: SessionController(requireSignIn: false),
    );
    await tester.tap(find.byKey(const Key('start-fresh')));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await _answerCountry(tester);
    expect(find.text('Set up Pulse'), findsOneWidget);
    expect(signInText, findsNothing);
    expect(kv.data[startChoiceKey], 'fresh');
  });

  testWidgets('a returning person is never asked again', (tester) async {
    final store = MemoryKvStore()
      ..data['session.onboarded'] = '1'
      ..data['session.connected'] = '1';
    final session = await SessionController.load(store, requireSignIn: false);
    await _pump(tester, session: session);
    expect(find.text('Safe pace per day'), findsOneWidget);
    expect(find.byKey(const Key('start-fresh')), findsNothing);
    expect(signInText, findsNothing);
  });

  testWidgets('a feature that needs an account can still ask for sign-in', (
    tester,
  ) async {
    final session = SessionController(
      onboarded: true,
      connected: true,
      requireSignIn: false,
    );
    await _pump(tester, session: session);
    expect(find.text('Safe pace per day'), findsOneWidget);
    session.requestSignIn();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Email me a code'), findsOneWidget);
  });

  testWidgets('with a backend, sign-in still comes after the intro', (
    tester,
  ) async {
    await _pump(tester, session: SessionController(requireSignIn: true));
    await tester.tap(find.byKey(const Key('start-fresh')));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Email me a code'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'intro fits 360px at text scale 1.5 (${dark ? 'dark' : 'light'})',
      (tester) async {
        await _pump(
          tester,
          session: SessionController(requireSignIn: false),
          size: const Size(360, 640),
          dpr: 2,
          textScale: 1.5,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        expect(tester.takeException(), isNull);
        // Both choices stay reachable by scrolling.
        await tester.ensureVisible(find.byKey(const Key('try-sample')));
        expect(find.byKey(const Key('try-sample')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  group('setup list', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<SessionController> toSetup(WidgetTester tester) async {
      final session = SessionController(onboarded: true, requireSignIn: false);
      await _pump(tester, session: session);
      await _answerCountry(tester);
      return session;
    }

    testWidgets('a statement note never covers the next step', (tester) async {
      await toSetup(tester);
      await settle(tester);
      final next = find.byKey(const Key('setup-next'));
      expect(next, findsOneWidget);
      // What reading a statement shows: a note with "Start fresh" on it.
      ScaffoldMessenger.of(tester.element(next)).showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 8),
          content: const Text('Added 7 payments from the statement.'),
          action: SnackBarAction(label: 'Start fresh', onPressed: () {}),
        ),
      );
      await settle(tester);
      expect(find.text('Start fresh'), findsOneWidget);
      expect(
        next.hitTestable(),
        findsOneWidget,
        reason: 'the note sits on top of the next step',
      );
      expect(find.byKey(const Key('setup-skip')).hitTestable(), findsOneWidget);
    });

    testWidgets('one list of the basics; Later goes home', (tester) async {
      final session = await toSetup(tester);
      expect(find.text('Set up Pulse'), findsOneWidget);
      // History is the first row (#426); the seeded sample already has
      // history and cards, so salary is the next step here.
      expect(
        tester.getRect(find.byKey(const Key('setup-step-history'))).top,
        lessThan(tester.getRect(find.byKey(const Key('setup-step-cards'))).top),
      );
      expect(find.text('Start: Your salary and payday'), findsOneWidget);
      for (final s in [
        'Log a payment by voice',
        'Your budget and categories',
        'Your cards',
        'See your last month',
      ]) {
        await tester.ensureVisible(find.text(s));
        expect(find.text(s), findsOneWidget);
      }
      expect(session.connected, isFalse);
      await tester.tap(find.byKey(const Key('setup-later')));
      await settle(tester);
      expect(session.connected, isTrue);
      expect(find.text('Safe pace per day'), findsOneWidget);
      // Setup ends by redirect: Add and Ask must still learn they are Home
      // (they only show on the five tabs).
      expect(
        tester.widget<AssistantButton>(find.byType(AssistantButton)).location,
        '/home',
        reason: 'Add and Ask still think setup is on screen',
      );
    });

    testWidgets('the card step shows every card with its name', (tester) async {
      await toSetup(tester);
      await tester.ensureVisible(find.byKey(const Key('setup-step-cards')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('setup-step-cards')));
      await settle(tester);
      expect(find.text('Which cards do you hold?'), findsOneWidget);
      final names = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('setup-name-'),
      );
      expect(names, findsWidgets);
    });

    for (final dark in [false, true]) {
      testWidgets(
        'setup fits 360px at text scale 1.5 (${dark ? 'dark' : 'light'})',
        (tester) async {
          await _pump(
            tester,
            session: SessionController(onboarded: true, requireSignIn: false),
            size: const Size(360, 640),
            dpr: 2,
            textScale: 1.5,
            brightness: dark ? Brightness.dark : Brightness.light,
          );
          expect(tester.takeException(), isNull);
          await _answerCountry(tester);
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('setup-next')), findsOneWidget);
          // History is the first step (#426): its sheet must fit too.
          // (Seeded sample already has history, so open it by its row.)
          await settle(tester);
          await tester.scrollUntilVisible(
            find.byKey(const Key('setup-step-history')),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await settle(tester);
          await tester.tap(find.byKey(const Key('setup-step-history')));
          await settle(tester);
          expect(tester.takeException(), isNull);
          expect(find.text('Fill past months?'), findsOneWidget);
          await tester.ensureVisible(
            find.byKey(const Key('setup-start-fresh')),
          );
          await settle(tester);
          await tester.tap(find.byKey(const Key('setup-start-fresh')));
          await settle(tester);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const Key('setup-next')));
          await settle(tester);
          expect(tester.takeException(), isNull);
          expect(find.text('Your salary and payday'), findsOneWidget);
          // The seeded history holds salary credits, so setup asks to
          // confirm them first (#337); saying no shows the typed
          // questions. Both states must fit.
          expect(find.byKey(const Key('setup-money-found')), findsOneWidget);
          await tester.ensureVisible(
            find.byKey(const Key('setup-money-found-no')),
          );
          await settle(tester);
          await tester.tap(find.byKey(const Key('setup-money-found-no')));
          await settle(tester);
          expect(tester.takeException(), isNull);
          // Back to the top: the typed questions start at 1.
          await tester.drag(
            find.byKey(const Key('setup-money-list')),
            const Offset(0, 800),
          );
          await settle(tester);
          expect(find.text('1. Your monthly salary'), findsOneWidget);
        },
      );
    }
  });
}
