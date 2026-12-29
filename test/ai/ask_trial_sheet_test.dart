// Ask Pulse without the paid plan: three free questions, then the paid page
// (#730).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ask_trial.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/plus/plus_screens.dart' show PlusPaywallScreen;

import 'assistant_test.dart' show FakeServices;

const _input = Key('assistant_input');
const _q = 'what can I spend today';

Future<void> _settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 300));
  }
}

Future<ProviderContainer> _open(
  WidgetTester t, {
  int used = 0,
  double scale = 1,
  MemoryKvStore? store,
}) async {
  PulseTheme.useGoogleFonts = false;
  t.view.physicalSize = const Size(750, 1334);
  t.view.devicePixelRatio = 2;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  final kv = store ?? MemoryKvStore();
  if (used > 0) kv.data[AskTrialController.storageKey] = '$used';
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(kv),
        assistantAccessProvider.overrideWithValue(AssistantAccess.needsPlus),
        assistantServicesProvider.overrideWithValue(FakeServices()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: const PulseApp(initialLocation: '/reports'),
    ),
  );
  await _settle(t);
  // Whatever the screen behind it does at this size is not this test's.
  t.takeException();
  showAssistant(t.element(find.byType(Scaffold).last));
  await _settle(t);
  return ProviderScope.containerOf(t.element(find.byType(PulseApp)));
}

Future<void> _ask(WidgetTester t, String q) async {
  await t.enterText(find.byKey(_input), q);
  await t.testTextInput.receiveAction(TextInputAction.send);
  await _settle(t);
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('three answers, the last one stays, then the paid page, '
        'x$scale', (t) async {
      await _open(t, scale: scale);
      expect(find.byKey(const Key('ask_start')), findsOneWidget);
      expect(find.text('3 free questions left'), findsOneWidget);
      await _ask(t, _q);
      expect(find.text('2 free questions left'), findsOneWidget);
      await _ask(t, 'write me a poem about camels');
      expect(find.text('2 free questions left'), findsOneWidget);
      await _ask(t, _q);
      expect(find.text('1 free question left'), findsOneWidget);
      await _ask(t, _q);
      expect(find.byKey(_input), findsNothing);
      expect(find.byKey(const Key('ask_free_used')), findsOneWidget);
      expect(
        find.byKey(const Key('assistant_answer_card'), skipOffstage: false),
        findsWidgets,
      );
      expect(t.takeException(), isNull);
      await t.tap(find.text('See Plus'));
      await _settle(t);
      expect(find.byType(PlusPaywallScreen), findsOneWidget);
    });

    testWidgets('none left: opens on the gate, x$scale', (t) async {
      await _open(t, used: freeAskQuestions, scale: scale);
      expect(find.byKey(const Key('assistant_needs_plus')), findsOneWidget);
      expect(find.text('You have used your 3 free questions.'), findsOneWidget);
      expect(find.byKey(_input), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a change asked for with the last question can be confirmed', (
    t,
  ) async {
    final c = await _open(t, used: freeAskQuestions - 1);
    await _ask(t, 'add 50 at Carrefour');
    expect(find.byKey(const Key('ask_free_used')), findsOneWidget);
    await t.tap(find.byKey(const Key('assistant_confirm')));
    await _settle(t);
    expect(c.read(assistantChatProvider).lines.last.text, 'Done.');
  });
}
