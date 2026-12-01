import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

import 'assistant_test.dart' show FakeServices;

Future<void> open(
  WidgetTester tester, {
  required AssistantAccess access,
  LocalModel? model,
  FakeServices? services,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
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
      child: const PulseApp(initialLocation: '/home'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 2));
  await tester.tap(find.byKey(const Key('assistant_button')));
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
}
