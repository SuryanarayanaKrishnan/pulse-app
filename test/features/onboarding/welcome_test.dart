import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/features/auth/session.dart';

import '../../qa/harness.dart';

/// Issue #214: a new install dropped straight into the demo Home with no
/// logo and no word on what Pulse is or that the money is made up. Now the
/// launch screen hands over to a welcome page, once, and the demo follows.
Future<PulseDatabase> _demo() async {
  final db = await openDemoHousehold(
    open: () => PulseDatabase(NativeDatabase.memory()),
    bundledCatalog: () async =>
        File('assets/catalog/cards.json').readAsStringSync(),
  );
  DemoGate.db = db;
  return db;
}

final _welcome = find.byKey(const Key('welcome_title'));
final _lookAround = find.byKey(const Key('welcome_demo'));
final _start = find.byKey(const Key('welcome_start'));
final _demoBar = find.byKey(const Key('demo_start'));

Future<QaApp> _launch(
  WidgetTester tester,
  MemoryKvStore store, {
  bool backend = false,
  Size size = const Size(1179, 2556),
  bool dark = false,
  double textScale = 1,
}) async {
  final session = await SessionController.load(store, requireSignIn: backend);
  return launchApp(
    tester,
    data: QaData.empty,
    session: session,
    demo: session.demo ? _demo : null,
    size: size,
    dark: dark,
    textScale: textScale,
  );
}

void main() {
  tearDown(() => DemoGate.db = null);

  testWidgets('a fresh install shows the welcome page before the demo Home, '
      'and a returning launch does not show it again', (tester) async {
    final store = MemoryKvStore();
    var app = await _launch(tester, store);
    await qaGuard(app, () async {
      expect(_welcome, findsOneWidget, reason: 'first launch: welcome first');
      expect(find.textContaining('made-up sample money'), findsOneWidget);
      expect(find.byKey(const Key('welcome_start')), findsOneWidget);
      expect(_demoBar, findsNothing, reason: 'the demo starts after it');
      expect(find.text('Safe pace per day'), findsNothing);
      expect(find.byKey(const Key('quick_add')), findsNothing);
      expect(
        find.byKey(const Key('welcome_sign_in')),
        findsNothing,
        reason: 'no backend, no account to sign in to',
      );

      await tester.tap(_lookAround);
      await app.settle(8);
      expect(_welcome, findsNothing);
      expect(_demoBar, findsOneWidget, reason: 'the demo, labelled as such');
      expect(find.text('Safe pace per day'), findsOneWidget);
      expect(store.data['session.welcomed'], '1');
      expect(store.data['session.demo'], '1', reason: 'still in the demo');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);

    // The next launch, same phone: straight into the demo.
    app = await _launch(tester, store);
    await qaGuard(app, () async {
      expect(_welcome, findsNothing);
      expect(_demoBar, findsOneWidget);
      expect(find.text('Safe pace per day'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('the main button starts with my own money: setup opens, '
      'with past months first on the page and the demo as the second '
      'choice (#426)', (tester) async {
    final store = MemoryKvStore();
    final app = await _launch(tester, store);
    await qaGuard(app, () async {
      expect(_start, findsOneWidget);
      expect(
        tester.getRect(_start).top,
        lessThan(tester.getRect(_lookAround).top),
        reason: 'my own money is the first choice, the demo the second',
      );
      expect(find.byKey(const Key('welcome_history_note')), findsOneWidget);
      expect(find.byKey(const Key('welcome_ai_note')), findsOneWidget);
      expect(find.textContaining('runs on this phone'), findsOneWidget);

      await tester.tap(_start);
      await app.settle(10);
      expect(_welcome, findsNothing);
      expect(_demoBar, findsNothing, reason: 'not the demo');
      expect(find.text('Set up Pulse'), findsOneWidget);
      expect(store.data['session.demo'], '0');
      expect(store.data['session.welcomed'], '1');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('the main button starts with my own money: setup opens, '
      'with past months first on the page and the demo as the second '
      'choice (#426)', (tester) async {
    final store = MemoryKvStore();
    final app = await _launch(tester, store);
    await qaGuard(app, () async {
      expect(_start, findsOneWidget);
      expect(
        tester.getRect(_start).top,
        lessThan(tester.getRect(_lookAround).top),
        reason: 'my own money is the first choice, the demo the second',
      );
      expect(find.byKey(const Key('welcome_history_note')), findsOneWidget);
      expect(find.byKey(const Key('welcome_ai_note')), findsOneWidget);
      expect(find.textContaining('runs on this phone'), findsOneWidget);

      await tester.tap(_start);
      await app.settle(10);
      expect(_welcome, findsNothing);
      expect(_demoBar, findsNothing, reason: 'not the demo');
      expect(find.text('Set up Pulse'), findsOneWidget);
      expect(store.data['session.demo'], '0');
      expect(store.data['session.welcomed'], '1');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('closed on the welcome page: it shows again next launch', (
    tester,
  ) async {
    final store = MemoryKvStore();
    var app = await _launch(tester, store);
    await qaGuard(app, () async => expect(_welcome, findsOneWidget));
    await shutDown(tester);
    expect(store.data['session.welcomed'], '0');
    app = await _launch(tester, store);
    await qaGuard(app, () async => expect(_welcome, findsOneWidget));
    await shutDown(tester);
  });

  testWidgets('someone already in the demo before the welcome page existed '
      'is not shown it', (tester) async {
    final store = MemoryKvStore()..data['session.demo'] = '1';
    final app = await _launch(tester, store);
    await qaGuard(app, () async {
      expect(_welcome, findsNothing);
      expect(_demoBar, findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('a set-up returning person never sees it', (tester) async {
    final store = MemoryKvStore()
      ..data['session.onboarded'] = '1'
      ..data['session.connected'] = '1'
      ..data['session.demo'] = '0';
    final app = await _launch(tester, store);
    await qaGuard(app, () async {
      expect(_welcome, findsNothing);
      expect(_demoBar, findsNothing);
      expect(find.text('Safe pace per day'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('with a backend, people with an account can skip to sign-in, '
      'with a way back to the demo', (tester) async {
    final store = MemoryKvStore();
    final app = await _launch(tester, store, backend: true);
    await qaGuard(app, () async {
      expect(_welcome, findsOneWidget);
      await tester.tap(find.byKey(const Key('welcome_sign_in')));
      await app.settle(10);
      expect(find.text('Email me a code'), findsOneWidget);
      expect(find.byKey(const Key('sign_in_back_to_demo')), findsOneWidget);
      expect(store.data['session.welcomed'], '1');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  const phones = {'iPhone 14 Pro': Size(393, 852), 'iPhone SE': Size(375, 667)};
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final scale in [1.0, 1.3]) {
      for (final dark in [false, true]) {
        testWidgets('welcome page fits on $phone, text x$scale, '
            '${dark ? 'dark' : 'light'}', (tester) async {
          final app = await _launch(
            tester,
            MemoryKvStore(),
            backend: true,
            size: size * 3,
            dark: dark,
            textScale: scale,
          );
          await qaGuard(app, () async {
            expect(app.errors.drain(), isEmpty, reason: 'no overflow');
            await tester.ensureVisible(_lookAround);
            await app.settle(2);
            final button = tester.getRect(_lookAround);
            expect(button.bottom, lessThanOrEqualTo(size.height));
            expect(
              tester.getRect(_start).bottom,
              lessThanOrEqualTo(button.top),
            );
            final words = [
              _welcome,
              find.byKey(const Key('welcome_history_note')),
              find.byKey(const Key('welcome_ai_note')),
              find.byKey(const Key('welcome_demo_note')),
            ];
            for (final w in words) {
              expect(
                tester.getRect(w).overlaps(tester.getRect(_start)),
                isFalse,
                reason: 'the start button covers text',
              );
              expect(
                tester.getRect(w).overlaps(button),
                isFalse,
                reason: 'the button covers text',
              );
            }
            await tester.tap(_lookAround);
            await app.settle(8);
            expect(_demoBar, findsOneWidget);
          });
          await shutDown(tester);
        });
      }
    }
  }
}
