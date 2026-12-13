import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/ai_settings.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

import 'ai_providers_test.dart' show FakeRuntime, big, tiny;

Future<ProviderContainer> open(
  WidgetTester tester,
  DeviceProfile p, {
  bool plus = true,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final rt = FakeRuntime();
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        canUseProvider(PlusFeature.aiSummaries).overrideWithValue(plus),
        modelRuntimeProvider.overrideWithValue(rt),
        deviceProfileProvider.overrideWith((ref) async => p),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return const PulseApp(initialLocation: '/settings/ai');
        },
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 2));
  return container;
}

void main() {
  testWidgets(
    'weak phone: says so, offers no download, rules still work in the try box',
    (tester) async {
      await open(tester, tiny);
      expect(find.text('On-device AI'), findsWidgets);
      expect(find.textContaining('rules only'), findsWidgets);
      expect(find.byKey(const Key('ai_download_qwen2.5-0.5b')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('ai_try_text')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const Key('ai_try_text')),
        'Card 1234 was used for AED 45.00 at CARREFOUR',
      );
      await tester.ensureVisible(find.byKey(const Key('ai_try_button')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('ai_try_button')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Rules read it'), findsOneWidget);
    },
  );

  testWidgets('capable phone: download, then the switch turns it off', (
    tester,
  ) async {
    final c = await open(tester, big);
    expect(find.byKey(const Key('ai_download_qwen2.5-1.5b')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ai_download_qwen2.5-0.5b')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('ai_model_installed')), findsOneWidget);
    expect(c.read(aiAllowedProvider), isTrue);

    await tester.tap(find.byKey(const Key('ai_switch')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.read(aiPreferenceProvider), AiPreference.off);
    expect(c.read(aiAllowedProvider), isFalse);
    expect(find.byKey(const Key('ai_model_installed')), findsNothing);
  });

  testWidgets('without Plus: no download, a way to Plus instead', (
    tester,
  ) async {
    final c = await open(tester, big, plus: false);
    expect(find.byKey(const Key('ai_needs_plus')), findsOneWidget);
    expect(find.byKey(const Key('ai_see_plus')), findsOneWidget);
    expect(find.byKey(const Key('ai_download_qwen2.5-1.5b')), findsNothing);
    expect(find.byKey(const Key('ai_download_qwen2.5-0.5b')), findsNothing);
    expect(c.read(aiAllowedProvider), isFalse);
  });
}
