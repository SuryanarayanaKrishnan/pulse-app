// After paying, the on-device AI sets itself up: one line, no model names,
// and a yes before a big download on mobile data (#730).
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/ai_settings.dart';
import 'package:pulse/core/ai/ai_setup.dart';
import 'package:pulse/core/ai/ask_trial.dart';
import 'package:pulse/core/ai/model_catalog.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_providers_test.dart' show FakeRuntime, big, tiny;

/// A download that stops half way until told to finish.
class _SlowRuntime extends FakeRuntime {
  final asked = <String>[];
  late final finish = Completer<void>();
  @override
  Future<void> install(AiModelOption m, void Function(int) onProgress) async {
    asked.add(m.id);
    if (failInstall) throw StateError('offline');
    onProgress(34);
    await finish.future;
    installed.add(m.id);
  }
}

void main() {
  late _SlowRuntime rt;
  late MemoryKvStore kv;
  late bool wifi;
  setUp(() {
    rt = _SlowRuntime();
    kv = MemoryKvStore();
    wifi = true;
    SharedPreferences.setMockInitialValues({'entitlement_plan': 'plus'});
  });

  ProviderContainer make({bool plus = true, DeviceProfile phone = big}) {
    final c = ProviderContainer(
      overrides: [
        canUseProvider(PlusFeature.aiSummaries).overrideWithValue(plus),
        modelRuntimeProvider.overrideWithValue(rt),
        kvStoreProvider.overrideWithValue(kv),
        deviceProfileProvider.overrideWith((ref) async => phone),
        aiOnWifiProvider.overrideWithValue(() async => wifi),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<AiSetup> start(ProviderContainer c, {bool tapped = false}) async {
    unawaited(c.read(aiSetupProvider.notifier).start(tapped: tapped));
    await pumpEventQueue();
    return c.read(aiSetupProvider);
  }

  test('on Wi-Fi it starts, with the best model this phone carries', () async {
    expect(await start(make()), AiSetup.running);
    expect(rt.asked, [modelsFor(AiTier.standard).first.id]);
  });

  test('not on Wi-Fi: nothing until a yes', () async {
    wifi = false;
    final c = make();
    expect(await start(c), AiSetup.askFirst);
    expect(rt.asked, isEmpty);
    unawaited(
      c.read(aiSetupProvider.notifier).start(tapped: true, anyNetwork: true),
    );
    await pumpEventQueue();
    expect(rt.asked, hasLength(1));
  });

  test('never without the plan, on a weak phone, or switched off', () async {
    await start(make(plus: false));
    expect(await start(make(phone: tiny)), AiSetup.cannotRun);
    await AiSettings(kv).setPreference(AiPreference.off);
    expect(await start(make()), AiSetup.switchedOff);
    expect(rt.asked, isEmpty);
  });

  test('already on the phone: not downloaded again', () async {
    rt.installed.add(qwen05.id);
    kv.data['ai.model.id.v1'] = qwen05.id;
    final c = make();
    expect(await start(c), AiSetup.running);
    expect(rt.asked, isEmpty);
    // Removed by the person: only their tap brings it back.
    await c.read(aiModelProvider.notifier).remove();
    expect(await start(c), AiSetup.removed);
    expect(await start(make()), AiSetup.removed);
    expect(rt.asked, isEmpty);
    await start(c, tapped: true);
    expect(rt.asked, hasLength(1));
  });

  test('a failed download waits for a tap', () async {
    rt.failInstall = true;
    final c = make();
    await start(c);
    expect(c.read(aiModelProvider), isA<AiFailed>());
    await start(c);
    expect(rt.asked, hasLength(1));
    await start(c, tapped: true);
    expect(rt.asked, hasLength(2));
  });

  Future<void> settle(WidgetTester t, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<ProviderContainer> app(
    WidgetTester t,
    String at, {
    double scale = 1,
    DeviceProfile phone = big,
  }) async {
    PulseTheme.useGoogleFonts = false;
    t.view.physicalSize = const Size(750, 1334);
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          kvStoreProvider.overrideWithValue(kv),
          modelRuntimeProvider.overrideWithValue(rt),
          deviceProfileProvider.overrideWith((ref) async => phone),
          aiOnWifiProvider.overrideWithValue(() async => wifi),
          entitlementServiceProvider.overrideWithValue(
            MockEntitlementService(delay: Duration.zero),
          ),
          sessionProvider.overrideWith(
            (ref) => SessionController(
              onboarded: true,
              signedIn: true,
              connected: true,
            ),
          ),
        ],
        child: PulseApp(initialLocation: at),
      ),
    );
    await settle(t);
    t.takeException();
    return ProviderScope.containerOf(t.element(find.byType(PulseApp)));
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('paying starts it, and Ask answers meanwhile, x$scale', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final c = await app(t, '/plus/billing?offer=plus-yearly', scale: scale);
      expect(rt.asked, isEmpty);
      final pay = find.text('Confirm test purchase');
      await t.scrollUntilVisible(
        pay,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(pay);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(pay);
      await settle(t);
      expect(find.text('Pro is on'), findsOneWidget);
      expect(
        find.text('Setting up Ask Pulse: 34% of 1.6 GB. Keep Pulse open.'),
        findsOneWidget,
      );
      expect(find.textContaining('Qwen'), findsNothing);
      expect(t.takeException(), isNull);

      showAssistant(t.element(find.text('Pro is on')));
      await settle(t);
      expect(find.byKey(const Key('assistant_needs_model')), findsOneWidget);
      expect(find.byKey(const Key('ask_free_left')), findsNothing);
      await t.enterText(
        find.byKey(const Key('assistant_input')),
        'what can I spend today',
      );
      await t.testTextInput.receiveAction(TextInputAction.send);
      await settle(t);
      expect(find.byKey(const Key('assistant_answer_card')), findsOneWidget);
      expect(c.read(askTrialProvider) ?? 0, 0);
      expect(t.takeException(), isNull);

      rt.finish.complete();
      await settle(t);
      expect(find.byKey(const Key('assistant_needs_model')), findsNothing);
      expect(rt.asked, hasLength(1));
    });

    testWidgets('on mobile data it says the size and waits, x$scale', (
      t,
    ) async {
      wifi = false;
      await app(t, '/reports', scale: scale);
      showAssistant(t.element(find.byType(Scaffold).last));
      await settle(t);
      expect(
        find.textContaining('takes one download of 1.6 GB'),
        findsOneWidget,
      );
      expect(rt.asked, isEmpty);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Download 1.6 GB now'));
      await settle(t);
      expect(rt.asked, hasLength(1));
    });
  }

  testWidgets('a phone that cannot run it is told before paying', (t) async {
    SharedPreferences.setMockInitialValues({});
    await app(t, '/plus', phone: tiny);
    await t.scrollUntilVisible(
      find.byKey(const Key('plus_ai_cannot_run')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('plus_ai_cannot_run')), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the AI page says what it does, names no model, x$scale', (
      t,
    ) async {
      await app(t, '/settings/ai', scale: scale);
      expect(find.textContaining('Ask Pulse questions'), findsOneWidget);
      expect(find.textContaining('only steps in'), findsNothing);
      await t.scrollUntilVisible(
        find.byKey(const Key('ai_download_qwen2.5-0.5b')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Download the smaller one (520 MB)'), findsOneWidget);
      expect(find.textContaining('Qwen'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
