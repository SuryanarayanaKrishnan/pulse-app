import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/coach/coach.dart' show coachOpen;
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';

import 'assistant_test.dart' show FakeServices;
import '../support/quick_actions.dart';

Future<void> open(
  WidgetTester tester, {
  required AssistantAccess access,
  LocalModel? model,
  FakeServices? services,
  MockPulseRepository? repo,
  bool openSheet = true,
  String location = '/home',
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          repo ?? MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        assistantAccessProvider.overrideWithValue(access),
        if (model != null) aiLocalModelProvider.overrideWithValue(model),
        if (services != null)
          assistantServicesProvider.overrideWithValue(services),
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
  if (!openSheet) return;
  await tapQuickAction(tester, 'assistant_button');
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('without Plus the sheet says so and points to Plus', (t) async {
    await open(t, access: AssistantAccess.needsPlus);
    expect(find.byKey(const Key('assistant_needs_plus')), findsOneWidget);
    expect(find.byKey(const Key('assistant_input')), findsNothing);
  });

  testWidgets('without the model it points to on-device AI settings', (
    t,
  ) async {
    await open(t, access: AssistantAccess.needsModel);
    expect(find.byKey(const Key('assistant_needs_model')), findsOneWidget);
  });

  testWidgets('ask, see the proposal, change only after Do it', (t) async {
    final services = FakeServices();
    final model = FakeLocalModel([
      '{"tool":"set_subscription","args":{"name":"netflix","status":"ignored"}}',
      '{"say":"ok"}',
    ]);
    await open(
      t,
      access: AssistantAccess.ready,
      model: model,
      services: services,
    );
    await t.enterText(
      find.byKey(const Key('assistant_input')),
      'netflix is not a subscription',
    );
    await t.tap(find.byKey(const Key('assistant_send')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Stop treating Netflix'), findsOneWidget);
    expect(services.log, isEmpty);

    await t.tap(find.byKey(const Key('assistant_confirm')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(services.log, ['sub netflix ignored']);
    expect(find.text('Done.'), findsOneWidget);
  });

  testWidgets('Not now changes nothing', (t) async {
    final services = FakeServices();
    final model = FakeLocalModel([
      '{"tool":"delete_invest_rule","args":{"plan":"VOO"}}',
      '{"say":"ok"}',
    ]);
    await open(
      t,
      access: AssistantAccess.ready,
      model: model,
      services: services,
    );
    await t.enterText(find.byKey(const Key('assistant_input')), 'delete VOO');
    await t.tap(find.byKey(const Key('assistant_send')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('assistant_cancel')));
    await t.pump(const Duration(milliseconds: 300));
    expect(services.log, isEmpty);
    expect(find.text('Okay, nothing changed.'), findsOneWidget);
  });

  testWidgets(
    '"+" logs a payment by hand, and the buttons step aside meanwhile',
    (t) async {
      final repo = MockPulseRepository(latency: Duration.zero);
      await open(
        t,
        access: AssistantAccess.ready,
        repo: repo,
        openSheet: false,
      );
      expect(find.byKey(const Key('quick_add')), findsOneWidget);
      // The choices wait behind the "+" until it is tapped.
      expect(find.byKey(const Key('assistant_button')), findsNothing);
      await openQuickActions(t);
      expect(find.byKey(const Key('assistant_button')), findsOneWidget);
      expect(find.byKey(const Key('quick_voice')), findsOneWidget);

      await t.tap(find.byKey(const Key('quick_add_manual')));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(AddManualTxSheet), findsOneWidget);

      final before = (await repo.transactionsPage(limit: 500)).items.length;
      await t.enterText(find.byType(TextField).first, '45');
      await t.enterText(find.byType(TextField).at(1), 'Corner Shop');
      await t.pump(const Duration(milliseconds: 300));
      await t.ensureVisible(find.text('Save'));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Save'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(seconds: 1));
      final after = (await repo.transactionsPage(limit: 500)).items;
      expect(after.length, before + 1);
      expect(after.any((x) => x.merchant == 'Corner Shop'), isTrue);

      // Sheet closed: the "+" is back, closed again.
      expect(find.byType(AddManualTxSheet), findsNothing);
      expect(find.byKey(const Key('quick_add')), findsOneWidget);
      expect(find.byKey(const Key('assistant_button')), findsNothing);
    },
  );

  testWidgets('Ask Pulse is a labelled one-tap pill beside Add (#302)', (
    t,
  ) async {
    await open(t, access: AssistantAccess.ready, openSheet: false);
    // No menu to open first: the pill is already there, 48pt tall, and
    // Type it / Say it still wait behind the "+".
    final pill = find.byKey(const Key('ask_pulse_pill'));
    expect(pill, findsOneWidget);
    expect(t.getSize(pill).height, greaterThanOrEqualTo(44));
    expect(find.byKey(const Key('quick_voice')), findsNothing);
    expect(find.byKey(const Key('quick_add')), findsOneWidget);
    await t.tap(pill);
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('assistant_input')), findsOneWidget);
  });

  testWidgets('a sheet hides Add and Ask; drill-down screens have none', (
    t,
  ) async {
    await open(
      t,
      access: AssistantAccess.ready,
      openSheet: false,
      location: '/home',
    );
    await tapQuickAction(t, 'quick_add_manual');
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(AddManualTxSheet), findsOneWidget);
    expect(find.byKey(const Key('quick_add')), findsNothing);
    expect(find.byKey(const Key('assistant_button')), findsNothing);
    expect(find.byKey(const Key('ask_pulse_pill')), findsNothing);

    await open(
      t,
      access: AssistantAccess.ready,
      openSheet: false,
      location: '/activity',
    );
    expect(find.byKey(const Key('quick_add')), findsNothing);
    expect(find.byKey(const Key('ask_pulse_pill')), findsNothing);
  });

  testWidgets('on every tab Add and Ask float bottom right, above the bar', (
    t,
  ) async {
    for (final tab in ['/home', '/budget', '/cards', '/splits', '/wealth']) {
      await open(
        t,
        access: AssistantAccess.ready,
        openSheet: false,
        location: tab,
      );
      final add = t.getRect(find.byKey(const Key('quick_add')));
      final home = t.getRect(find.text('Home'));
      expect(add.center.dx, greaterThan(300), reason: '$tab: right side');
      expect(add.bottom, lessThan(home.top), reason: '$tab: above the tab bar');
      expect(find.text('Add'), findsWidgets);
      await openQuickActions(t);
      final ask = t.getRect(find.byKey(const Key('assistant_button')));
      final say = t.getRect(find.byKey(const Key('quick_voice')));
      final type = t.getRect(find.byKey(const Key('quick_add_manual')));
      expect(ask.bottom, lessThan(say.top), reason: '$tab: Ask on top');
      expect(say.bottom, lessThan(type.top), reason: '$tab: Say it next');
      expect(type.bottom, lessThan(add.top), reason: '$tab: above the "+"');
      expect(
        ask.top,
        greaterThan(t.view.physicalSize.height / t.view.devicePixelRatio / 3),
        reason: '$tab: the open stack stays in the lower part',
      );
      expect(
        add.height,
        greaterThan(ask.height),
        reason: '$tab: "+" is bigger',
      );
      for (final w in ['Ask Pulse', 'Say it', 'Type it']) {
        expect(find.text(w), findsOneWidget, reason: '$tab: $w');
      }
      // A second tap on the "+" closes the choices.
      await t.tap(find.byKey(const Key('quick_add')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('quick_voice')), findsNothing);
    }
  });

  testWidgets('at very large text sizes the "+" stays clear of the tab bar', (
    t,
  ) async {
    for (final scale in [1.0, 1.3, 2.0, 3.1]) {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await open(t, access: AssistantAccess.ready, openSheet: false);
      final add = t.getRect(find.byKey(const Key('quick_add')));
      final screen = t.view.physicalSize.height / t.view.devicePixelRatio;
      final barTop = screen - 56 * scale.clamp(1.0, 1.3);
      expect(add.bottom, lessThan(barTop), reason: 'text x$scale');
      expect(
        add.bottom,
        lessThan(t.getRect(find.text('Home')).top),
        reason: 'text x$scale: above the labels',
      );
    }
  });

  testWidgets(
    'the "+" hides while the page scrolls and comes back when it stops',
    (t) async {
      await open(
        t,
        access: AssistantAccess.ready,
        openSheet: false,
        location: '/home',
      );
      await openQuickActions(t);
      expect(find.byKey(const Key('quick_voice')), findsOneWidget);
      // With the choices open, a veil covers the page: a drag on it closes
      // the choices without scrolling or pressing what sits underneath.
      final veil = await t.startGesture(
        t.getCenter(find.byType(Scrollable).first),
      );
      await veil.moveBy(const Offset(0, -40));
      await veil.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const Key('quick_voice')),
        findsNothing,
        reason: 'a drag on the veil closes the choices',
      );
      final ignoring = find.ancestor(
        of: find.byKey(const Key('quick_add')),
        matching: find.byType(IgnorePointer),
      );
      bool away() =>
          t.widgetList<IgnorePointer>(ignoring).any((w) => w.ignoring);
      final g = await t.startGesture(
        t.getCenter(find.byType(Scrollable).first),
      );
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(0, -40));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(away(), isTrue, reason: 'slid away while scrolling down');
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(0, 40));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(away(), isTrue, reason: 'scrolling up hides it too');
      await g.up();
      await t.pump(const Duration(milliseconds: 100));
      expect(away(), isTrue, reason: 'still resting for a moment');
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 300));
      expect(away(), isFalse, reason: 'back once scrolling stopped');
    },
  );

  testWidgets('Add and Ask come back on a new tab after scrolling one down', (
    t,
  ) async {
    await open(
      t,
      access: AssistantAccess.ready,
      openSheet: false,
      location: '/home',
    );
    final g = await t.startGesture(t.getCenter(find.byType(Scrollable).first));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(0, -50));
      await t.pump(const Duration(milliseconds: 16));
    }
    final ignoring = find.ancestor(
      of: find.byKey(const Key('quick_add')),
      matching: find.byType(IgnorePointer),
    );
    expect(
      t.widgetList<IgnorePointer>(ignoring).any((w) => w.ignoring),
      isTrue,
      reason: 'slid away while scrolling Home down',
    );
    await g.cancel();
    // Splits is often too short to scroll: the buttons must be back anyway.
    await t.tap(find.text('Splits').last);
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(seconds: 1));
    expect(
      t.widgetList<IgnorePointer>(ignoring).any((w) => w.ignoring),
      isFalse,
    );
    await tapQuickAction(t, 'quick_add_manual');
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(AddManualTxSheet), findsOneWidget);
  });

  testWidgets('a walkthrough on screen hides Add and Ask', (t) async {
    await open(
      t,
      access: AssistantAccess.ready,
      openSheet: false,
      location: '/splits',
    );
    expect(find.byKey(const Key('quick_add')), findsOneWidget);
    coachOpen.value++;
    addTearDown(() => coachOpen.value = 0);
    await t.pump();
    expect(find.byKey(const Key('quick_add')), findsNothing);
    expect(find.byKey(const Key('assistant_button')), findsNothing);
    coachOpen.value--;
    await t.pump();
    expect(find.byKey(const Key('quick_add')), findsOneWidget);
  });

  // Simulator run (9 Dec): "Open budget" left the sheet open with no answer.
  testWidgets('"Open budget" closes the sheet and shows Budget', (t) async {
    await open(
      t,
      access: AssistantAccess.ready,
      model: FakeLocalModel(const []),
    );
    await t.enterText(find.byKey(const Key('assistant_input')), 'Open budget');
    await t.tap(find.byKey(const Key('assistant_send')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const Key('assistant_input')), findsNothing);
    expect(
      GoRouter.of(t.element(find.text('Home').last))
          .routeInformationProvider
          .value
          .uri
          .path,
      '/budget',
    );
  });
}
