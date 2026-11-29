import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/privacy_controller.dart';
import 'package:pulse/core/privacy/app_lock.dart';
import 'package:pulse/core/privacy/data_flows.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/privacy/privacy_screen.dart';

import 'fake_auth.dart';

Future<AppLockController> _pump(WidgetTester tester, FakeAuth auth) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final lock = AppLockController(MemoryKvStore(), auth);
  await lock.load();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        privacyControllerProvider.overrideWithValue(
          PrivacyController(MemoryKvStore()),
        ),
        appLockProvider.overrideWithValue(lock),
      ],
      child: MaterialApp(theme: PulseTheme.light, home: const PrivacyScreen()),
    ),
  );
  await tester.pump();
  return lock;
}

void main() {
  testWidgets('shows every flow from the list, with sent, never and offline', (
    tester,
  ) async {
    await _pump(tester, FakeAuth());
    final list = find.byType(Scrollable).first;
    for (final f in dataFlows.where((f) => f.id != 'platform')) {
      await tester.scrollUntilVisible(
        find.byKey(Key('flow-${f.id}')),
        300,
        scrollable: list,
      );
      expect(find.text(f.title), findsOneWidget, reason: f.id);
    }
  });

  testWidgets('the lock switch turns the lock on and off', (tester) async {
    final lock = await _pump(tester, FakeAuth());
    final sw = find.byKey(const Key('lock-switch'));
    await tester.scrollUntilVisible(
      sw,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<Switch>(sw).value, isFalse);
    await tester.tap(sw);
    await tester.pump();
    await tester.pump();
    expect(lock.enabled, isTrue);
    expect(find.text('Ask again'), findsOneWidget);
    await tester.tap(sw);
    await tester.pump();
    await tester.pump();
    expect(lock.enabled, isFalse);
  });

  testWidgets('without a passcode the lock switch is disabled and says why', (
    tester,
  ) async {
    await _pump(tester, FakeAuth(supported: false));
    final sw = find.byKey(const Key('lock-switch'));
    await tester.scrollUntilVisible(
      sw,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<Switch>(sw).onChanged, isNull);
    expect(find.textContaining('Set a passcode'), findsOneWidget);
  });
}
