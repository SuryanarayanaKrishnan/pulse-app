import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/ask_trial.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

import '../support/quick_actions.dart';

Future<void> _open(
  WidgetTester t, {
  required AssistantAccess access,
  MemoryKvStore? kv,
}) async {
  PulseTheme.useGoogleFonts = false;
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(kv ?? MemoryKvStore()),
        assistantAccessProvider.overrideWithValue(access),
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
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(seconds: 2));
  await tapQuickAction(t, 'assistant_button');
  await t.pump(const Duration(milliseconds: 600));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('Ask gate headlines the on-device AI, not a wall of text', (
    t,
  ) async {
    // The gate now shows once the free questions are used; without the model
    // there is no gate any more (#730, ai_setup_test).
    await _open(
      t,
      access: AssistantAccess.needsPlus,
      kv: MemoryKvStore()..data[AskTrialController.storageKey] = '3',
    );
    expect(find.text('Ask Pulse, on this phone'), findsOneWidget);
    expect(find.text('See Plus'), findsOneWidget);
    expect(
      find.text('Questions and chats stay on this phone.'),
      findsOneWidget,
    );
  });

  testWidgets('long-pressing a past chat asks before deleting it', (t) async {
    final kv = MemoryKvStore();
    await AskHistory(kv).add(
      AskChatRecord(
        id: 'synthetic-1',
        at: DateTime.now(),
        lines: const [(true, 'What is due this week?'), (false, 'AED 399.')],
      ),
    );
    await _open(t, access: AssistantAccess.ready, kv: kv);
    await t.tap(find.byKey(const Key('assistant_history')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('What is due this week?'), findsWidgets);
    await t.longPress(find.text('What is due this week?').last);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Delete this chat?'), findsOneWidget);
    await t.tap(find.text('Keep it'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('What is due this week?'), findsWidgets);
    expect((await AskHistory(kv).all()).length, 1);
  });
}
