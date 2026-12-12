import 'dart:io';

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;
import '../support/quick_actions.dart';

/// The first run, through the real screens: a new install opens on the demo
/// household with nothing asked, a real action asks to "Make it yours", and
/// after that the tapped feature opens on the person's own (empty) ledger.
Future<PulseDatabase> _demo() async {
  final db = await openDemoHousehold(
    open: () => PulseDatabase(NativeDatabase.memory()),
    bundledCatalog: () async =>
        File('assets/catalog/cards.json').readAsStringSync(),
  );
  DemoGate.db = db;
  return db;
}

void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() {
      AppClock.source = prev;
      DemoGate.db = null;
    });
  });

  testWidgets(
    'demo opens with nothing asked; Build my budget leads to my own budget setup',
    (tester) async {
      final session = SessionController(
        demo: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      );
      final app = await launchApp(
        tester,
        data: QaData.empty,
        session: session,
        demo: _demo,
      );
      await qaGuard(app, () async {
        expect(
          find.byKey(const Key('demo_start')),
          findsOneWidget,
          reason: 'the way out is always on screen',
        );
        expect(find.text('Set up Pulse'), findsNothing);
        expect(find.textContaining('Sign in'), findsNothing);

        await app.go('/budget-setup');
        expect(
          find.text('Build your own budget'),
          findsOneWidget,
          reason: 'a real action asks to make it yours first',
        );
        await tester.tap(find.byKey(const Key('make_it_yours_start')));
        await app.settle(10);

        expect(session.demo, isFalse);
        expect(DemoGate.db, isNull);
        expect(find.byKey(const Key('demo_start')), findsNothing);
        expect(
          find.text('Set up Pulse'),
          findsOneWidget,
          reason: 'setup always comes first on the person\'s own money',
        );
        await tester.tap(find.byKey(const Key('setup-later')));
        await app.settle(10);
        expect(
          find.byKey(const Key('setup_income')),
          findsOneWidget,
          reason: 'after setup, the tapped feature opens',
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );

  testWidgets(
    'with a backend: Start with my money asks to sign in, with a way back',
    (tester) async {
      final session = SessionController(
        demo: true,
        requireSignIn: true,
        store: MemoryKvStore(),
      );
      final app = await launchApp(
        tester,
        data: QaData.empty,
        session: session,
        demo: _demo,
      );
      await qaGuard(app, () async {
        await tester.tap(find.byKey(const Key('demo_start')));
        await app.settle(10);
        expect(find.text('Now make it\nyours'), findsOneWidget);
        expect(find.byKey(const Key('sign_in_back_to_demo')), findsOneWidget);

        await tester.tap(find.byKey(const Key('sign_in_not_now')));
        await app.settle(10);
        expect(
          find.text('Set up Pulse'),
          findsOneWidget,
          reason: 'after sign-in comes the setup list',
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );

  testWidgets(
    'in the demo, voice logging asks to make it yours and never listens',
    (tester) async {
      final session = SessionController(
        demo: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      );
      final mic = FakeVoiceRecognizer();
      final app = await launchApp(
        tester,
        data: QaData.empty,
        session: session,
        demo: _demo,
        overrides: [voiceRecognizerProvider.overrideWithValue(mic)],
      );
      await qaGuard(app, () async {
        final before = await app.real(
          () => (DemoGate.db! as PulseDatabase)
              .select((DemoGate.db! as PulseDatabase).transactions)
              .get(),
        );
        await tapQuickAction(tester, 'quick_voice');
        await app.settle(8);
        expect(find.text('Log your own payments'), findsOneWidget);
        expect(find.byKey(const Key('voice_listening')), findsNothing);
        expect(mic.listens, 0, reason: 'no microphone in the demo');

        // The app icon / Siri door lands the same way.
        await app.go('/home');
        await app.go('pulse://voice');
        await app.settle(8);
        expect(mic.listens, 0);
        final after = await app.real(
          () => (DemoGate.db! as PulseDatabase)
              .select((DemoGate.db! as PulseDatabase).transactions)
              .get(),
        );
        expect(
          after.length,
          before.length,
          reason: 'the demo ledger is untouched',
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );
}
