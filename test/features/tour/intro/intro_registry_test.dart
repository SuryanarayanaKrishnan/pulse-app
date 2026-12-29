import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/event_schema.dart';
import 'package:pulse/core/router/modal_tracker.dart';
import 'package:pulse/data/providers.dart' show remoteConfigProvider;
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/core/remote_config/remote_config.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/coach/coach.dart' show coachOpen;
import 'package:pulse/features/tour/intro/intro_legacy.dart';
import 'package:pulse/features/tour/intro/intro_registry.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';

void main() {
  group('registry', () {
    test('ids are unique', () {
      final ids = [for (final i in introRegistry) i.id];
      expect(ids.toSet().length, ids.length);
      expect(
        () => buildIntroRegistry([
          const [Intro(id: 'x', surface: IntroSurface.tip)],
          const [Intro(id: 'x', surface: IntroSurface.homeCard)],
        ]),
        throwsStateError,
      );
    });

    test('every intro, and every old key\'s id, is in the analytics list', () {
      for (final i in introRegistry) {
        expect(AnalyticsSchema.introIds, contains(i.id), reason: i.id);
      }
      expect(AnalyticsSchema.introIds.toSet(), containsAll(IntroLegacy.ids));
      for (final id in AnalyticsSchema.introIds) {
        expect(id, matches(RegExp(r'^[a-z][a-z0-9_]*$')), reason: id);
        expect(id.length, lessThan(24), reason: id);
      }
      expect(
        AnalyticsSchema.introIds.toSet().length,
        AnalyticsSchema.introIds.length,
      );
    });

    test('kinds and surfaces follow the enums', () {
      expect(AnalyticsSchema.introKinds, [
        for (final k in IntroKind.values) k.key,
      ]);
      expect(AnalyticsSchema.introSurfaces, [
        for (final s in IntroSurface.values) s.key,
      ]);
    });

    test('introById', () {
      const list = [Intro(id: 'a', surface: IntroSurface.tip)];
      expect(introById('a', list)?.id, 'a');
      expect(introById('b', list), isNull);
    });

    test('only walkthroughs are blocking', () {
      for (final s in IntroSurface.values) {
        expect(
          Intro(id: 'x', surface: s).blocking,
          s == IntroSurface.walkthrough,
        );
      }
    });

    test('signals start empty: everything relevant, nothing used', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final s = c.read(introSignalsProvider);
      expect(s.used, isEmpty);
      expect(s.moments, isEmpty);
      expect(s.isRelevant('anything'), isTrue);
    });
  });

  group('the live environment', () {
    test('reads demo, setup and the remote flag from the app', () async {
      final session = SessionController(onboarded: false, demo: true);
      final cfg = RemoteConfigService(
        kv: MemoryKvStore(),
        bundled: () async =>
            '{"version":1,"flags":{"intros_off":{"enabled":true}}}',
      );
      await cfg.load();
      final c = ProviderContainer(
        overrides: [
          sessionProvider.overrideWithValue(session),
          remoteConfigProvider.overrideWithValue(cfg),
        ],
      );
      addTearDown(c.dispose);
      final env = c.read(introEnvironmentProvider);
      expect(env.demo, isTrue);
      expect(env.setUp, isFalse);
      expect(env.introsOff, isTrue);
      // No ledger in a test: sample data, so intros stay quiet.
      expect(env.sampleData, isTrue);
      session
        ..demo = false
        ..onboarded = true;
      expect(env.demo, isFalse);
      expect(env.setUp, isTrue);
    });

    test('not set up while sign-in is still owed', () {
      final session = SessionController(onboarded: true, requireSignIn: true);
      final c = ProviderContainer(
        overrides: [sessionProvider.overrideWithValue(session)],
      );
      addTearDown(c.dispose);
      final env = c.read(introEnvironmentProvider);
      expect(env.setUp, isFalse);
      session.signedIn = true;
      expect(env.setUp, isTrue);
    });

    test('intros_off is off unless the config turns it on', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(introEnvironmentProvider).introsOff, isFalse);
    });

    testWidgets('walkthroughs, sheets and the keyboard', (tester) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final env = c.read(introEnvironmentProvider);
      expect(env.walkthroughOpen, isFalse);
      coachOpen.value = 1;
      expect(env.walkthroughOpen, isTrue);
      coachOpen.value = 0;

      final tracker = ModalTracker();
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [tracker],
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => const Text('sheet'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      expect(env.sheetOpen, isFalse);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(env.sheetOpen, isTrue);
      Navigator.of(tester.element(find.text('sheet'))).pop();
      await tester.pumpAndSettle();
      expect(env.sheetOpen, isFalse);

      expect(env.keyboardOpen, isFalse);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      expect(env.keyboardOpen, isTrue);
    });
  });

  testWidgets('the live environment follows the app lifecycle', (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final seen = <AppLifecycleState>[];
    final stop = c.read(introEnvironmentProvider).listenLifecycle(seen.add);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(seen, contains(AppLifecycleState.paused));
    stop();
    final n = seen.length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(seen.length, n, reason: 'stopped');
  });

  testWidgets('a new session after 30 minutes away, from the real lifecycle', (
    tester,
  ) async {
    final c = ProviderContainer(
      overrides: [introKvProvider.overrideWithValue(MemoryKvStore())],
    );
    addTearDown(c.dispose);
    final ctl = c.read(introProvider.notifier);
    expect(ctl.session.index, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final t = DateTime.now().add(const Duration(minutes: 31));
    AppClock.source = () => t;
    addTearDown(() => AppClock.source = DateTime.now);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(ctl.session.index, 2);
  });

  group('introCovered', () {
    testWidgets('a sheet over the route covers it', (tester) async {
      late BuildContext page;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              page = context;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(introCovered(page), isFalse);
      showModalBottomSheet<void>(
        context: page,
        builder: (_) => const Text('sheet'),
      );
      await tester.pumpAndSettle();
      expect(introCovered(page), isTrue);
    });

    testWidgets('an offstage tab is covered', (tester) async {
      late BuildContext tab;
      await tester.pumpWidget(
        MaterialApp(
          home: TickerMode(
            enabled: false,
            child: Builder(
              builder: (context) {
                tab = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(introCovered(tab), isTrue);
    });

    testWidgets('a tab in a nested navigator: a root sheet covers it', (
      tester,
    ) async {
      late BuildContext tab;
      final rootKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootKey,
          home: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) {
                tab = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(introCovered(tab), isFalse);
      showModalBottomSheet<void>(
        context: rootKey.currentContext!,
        useRootNavigator: true,
        builder: (_) => const Text('sheet'),
      );
      await tester.pumpAndSettle();
      expect(introCovered(tab), isTrue);
    });
  });
}
