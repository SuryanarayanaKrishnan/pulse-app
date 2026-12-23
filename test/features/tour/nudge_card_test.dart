// The Home card on screen, on the intro scheduler (#663): it stays put once
// shown, gives its slot back while Home is covered, says when its feature is
// part of Pulse Plus, and goes once that feature is used.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';
import 'package:pulse/features/tour/nudges.dart';

import 'home_card_harness.dart';

/// Seen the opening tour; with [beforeAsk], every queue card ahead of Ask
/// was already tapped, so Ask is next.
MemoryKvStore _store({bool beforeAsk = false}) {
  final kv = MemoryKvStore()..data['tour.seen'] = '1';
  if (beforeAsk) {
    for (final id in [
      'statements',
      'review',
      'recurring',
      'goals',
      'reports',
      'household',
    ]) {
      kv.data['nudge.rec.$id'] = '{"n":1,"t":1,"a":0}';
    }
  }
  return kv;
}

const _screens = [
  Routes.plus,
  Routes.ai,
  Routes.statements,
  Routes.review,
  Routes.recurring,
];

GoRouter _router() => GoRouter(
  initialLocation: Routes.home,
  routes: [
    GoRoute(
      path: Routes.home,
      builder: (_, _) =>
          Scaffold(body: ListView(children: const [NudgeCard()])),
    ),
    for (final p in _screens)
      GoRoute(
        path: p,
        builder: (_, _) => Scaffold(body: Text('screen $p')),
      ),
  ],
);

class _Host {
  _Host(this.tester, this.router, this.container);
  final WidgetTester tester;
  final GoRouter router;
  final ProviderContainer container;

  IntroController get intros => container.read(introProvider.notifier);
  NudgeStore get store => container.read(nudgeProvider);

  /// Lets the stores load, the card show and the scheduler publish.
  Future<void> settleIn() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
}

Future<_Host> _pump(
  WidgetTester tester,
  MemoryKvStore kv, {
  CardEnv? env,
  LiveFacts? facts,
  EventSink? sink,
  bool plus = false,
  bool dark = false,
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  final router = _router();
  addTearDown(router.dispose);
  final overrides = <Override>[
    ...homeCardOverrides(kv, env: env, facts: facts, analytics: sink),
    canUseProvider(PlusFeature.assistant).overrideWithValue(plus),
  ];
  final container = ProviderContainer(overrides: overrides);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  final h = _Host(tester, router, container);
  await h.settleIn();
  return h;
}

final _card = find.byKey(const Key('nudge_card'));

void main() {
  testWidgets('a card shown stays on Home, counted once', (tester) async {
    final sink = EventSink();
    final h = await _pump(tester, _store(), sink: sink);
    expect(find.byKey(const Key('nudge_statements')), findsOneWidget);
    // Marking it shown changes the scheduler; the card must not go.
    await h.settleIn();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('nudge_statements')), findsOneWidget);
    expect(h.store.records['statements']?.shows, 1);
    expect(h.intros.lock.introId, 'card_statements');
    expect(h.intros.lock.shown, isTrue);
    expect(sink.names, ['intro_shown']);
    // Long past the 30 s an unshown grant is kept: still there.
    await tester.pump(const Duration(seconds: 40));
    expect(find.byKey(const Key('nudge_statements')), findsOneWidget);
  });

  testWidgets('never on sample data', (tester) async {
    await _pump(tester, _store(), env: CardEnv()..sampleData = true);
    expect(_card, findsNothing);
  });

  testWidgets('covered by another screen: the slot is let go, and taken '
      'back on return', (tester) async {
    final h = await _pump(tester, _store());
    expect(find.byKey(const Key('nudge_statements')), findsOneWidget);
    h.router.push(Routes.review);
    await h.settleIn();
    expect(find.text('screen ${Routes.review}'), findsOneWidget);
    expect(h.intros.lock.introUp, isFalse);
    h.router.pop();
    await h.settleIn();
    expect(find.byKey(const Key('nudge_statements')), findsOneWidget);
    expect(h.intros.lock.introId, 'card_statements');
    expect(h.store.records['statements']?.shows, 1);
  });

  testWidgets('tapping opens the feature and the card never returns', (
    tester,
  ) async {
    final h = await _pump(tester, _store());
    await tester.tap(find.byKey(const Key('nudge_open')));
    await h.settleIn();
    expect(find.text('screen ${Routes.statements}'), findsOneWidget);
    expect(h.store.records['statements']?.tapped, isTrue);
    expect(h.intros.lock.introUp, isFalse);
    h.router.pop();
    await h.settleIn();
    expect(_card, findsNothing);
  });

  testWidgets('the X puts it away for this session', (tester) async {
    final h = await _pump(tester, _store());
    await tester.tap(find.byKey(const Key('nudge_dismiss')));
    await h.settleIn();
    expect(_card, findsNothing);
    expect(h.store.records['statements']?.dismissStreak, 1);
    expect(h.intros.lock.introUp, isFalse);
  });

  group('the Ask card', () {
    testWidgets('says it is part of Pulse Plus and opens Plus for a free '
        'person', (tester) async {
      final h = await _pump(tester, _store(beforeAsk: true));
      expect(find.byKey(const Key('nudge_ask_pulse')), findsOneWidget);
      expect(find.text('Part of Pulse Plus'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nudge_open')));
      await h.settleIn();
      expect(find.text('screen ${Routes.plus}'), findsOneWidget);
    });

    testWidgets('with Plus: no note, opens Ask', (tester) async {
      final h = await _pump(tester, _store(beforeAsk: true), plus: true);
      expect(find.byKey(const Key('nudge_ask_pulse')), findsOneWidget);
      expect(find.textContaining('Pulse Plus'), findsNothing);
      await tester.tap(find.byKey(const Key('nudge_open')));
      await h.settleIn();
      expect(find.text('screen ${Routes.ai}'), findsOneWidget);
    });

    testWidgets('goes as soon as Ask is used', (tester) async {
      final facts = LiveFacts({});
      final sink = EventSink();
      final h = await _pump(
        tester,
        _store(beforeAsk: true),
        facts: facts,
        sink: sink,
      );
      expect(find.byKey(const Key('nudge_ask_pulse')), findsOneWidget);
      // Asked from the + sheet.
      facts.value = {IntroFact.askedPulse};
      await h.settleIn();
      expect(_card, findsNothing);
      expect(h.store.records['ask_pulse']?.used, isTrue);
      expect(sink.names, ['intro_shown', 'intro_used']);
      expect(h.intros.lock.introUp, isFalse);
    });
  });

  for (final dark in [false, true]) {
    testWidgets('large text (2x) fits, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await _pump(tester, _store(beforeAsk: true), textScale: 2, dark: dark);
      expect(find.text('Part of Pulse Plus'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final x = tester.getSize(find.byKey(const Key('nudge_dismiss')));
      expect(x.width, greaterThanOrEqualTo(48));
      expect(x.height, greaterThanOrEqualTo(48));
    });
  }

  testWidgets('screen readers: one button to open, one to dismiss', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _store(beforeAsk: true));
    expect(
      tester.getSemantics(find.byKey(const Key('nudge_open'))),
      matchesSemantics(
        isButton: true,
        label:
            'Part of Pulse Plus\nAsk Pulse\n'
            'Tap Ask Pulse on Home, or the arrow on the button at the bottom '
            'right, and ask in your own words.',
      ),
    );
    expect(find.bySemanticsLabel('Dismiss'), findsOneWidget);
    handle.dispose();
  });
}
