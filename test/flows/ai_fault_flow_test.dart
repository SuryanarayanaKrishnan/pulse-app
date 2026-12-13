import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

import '../ai/ai_providers_test.dart' show FakeRuntime, big, json;

/// A wording even the generic rules cannot read (no verb that says which
/// way the money went, no card wording), so the Try box needs the model.
const odd =
    'Zeta Bank card ending 4821: 1,250.75 QAR, BLUE FALCON CAFE, 12-NOV-2026. Bal 9,000.00 QAR.';

/// Tester report "AI not working" / "How is this not a payment": the model
/// was downloaded but failed on the phone, and the Try box said the bank text
/// "does not look like a payment". A fault must say it is a fault, the person
/// must be able to test the AI and retry, and a good answer must still work.
void main() {
  Future<FakeRuntime> openInstalled(WidgetTester tester) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final rt = FakeRuntime(answer: json);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          kvStoreProvider.overrideWithValue(MemoryKvStore()),
          // The on-device AI comes with Plus (Dec 13).
          canUseProvider(PlusFeature.aiSummaries).overrideWithValue(true),
          modelRuntimeProvider.overrideWithValue(rt),
          deviceProfileProvider.overrideWith((ref) async => big),
          sessionProvider.overrideWith(
            (ref) => SessionController(
              onboarded: true,
              signedIn: true,
              connected: true,
            ),
          ),
        ],
        child: const PulseApp(initialLocation: '/settings/ai'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byKey(const Key('ai_download_qwen2.5-0.5b')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('ai_model_installed')), findsOneWidget);
    return rt;
  }

  Future<String> tryText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.byKey(const Key('ai_try_text')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('ai_try_text')), text);
    await tester.ensureVisible(find.byKey(const Key('ai_try_button')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('ai_try_button')));
    await tester.pump(const Duration(seconds: 1));
    return tester.widget<Text>(find.byKey(const Key('ai_try_result'))).data!;
  }

  testWidgets('model faults: Try box says the AI failed, not "not a payment"', (
    tester,
  ) async {
    final rt = await openInstalled(tester);
    rt.generateError = StateError('out of memory');
    final out = await tryText(tester, odd);
    expect(out, contains('could not run'));
    expect(out, isNot(contains('not a payment')));
  });

  testWidgets('Test the AI shows the error, then works after a retry', (
    tester,
  ) async {
    final rt = await openInstalled(tester);
    rt.generateError = StateError('out of memory');
    await tester.ensureVisible(find.byKey(const Key('ai_selftest')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('ai_selftest')));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.byKey(const Key('ai_selftest_result'))).data,
      allOf(contains('could not run'), contains('out of memory')),
    );
    rt.generateError = null;
    await tester.tap(find.byKey(const Key('ai_selftest')));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.byKey(const Key('ai_selftest_result'))).data,
      'The AI is working on this phone.',
    );
  });

  testWidgets('a good answer is read, and a "not a payment" answer says so', (
    tester,
  ) async {
    final rt = await openInstalled(tester);
    expect(await tryText(tester, odd), startsWith('The AI read it'));
    rt.answer = '{"is_transaction": false}';
    final out = await tryText(
      tester,
      'Your card 4821 reward balance is QAR 300.00 as of 5 Jan.',
    );
    expect(out, contains('not a payment'));
    expect(out, contains('The AI said'));
    // A statement notice is settled by the rules: the AI is never asked.
    final notice = await tryText(
      tester,
      'Your statement for card 4821 is ready. Min due QAR 300.00 by 5 Jan.',
    );
    expect(notice, contains('not a payment'));
    expect(notice, isNot(contains('The AI said')));
  });
}
