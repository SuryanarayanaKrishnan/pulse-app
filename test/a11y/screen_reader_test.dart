// What a screen reader (VoiceOver, TalkBack) hears: every control has a
// name, and each name is said once.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';

import '../qa/harness.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
  tearDown(() => AppClock.source = DateTime.now);

  Future<QaApp> open(WidgetTester tester, String route) async {
    final app = await launchApp(
      tester,
      data: QaData.demo,
      location: route,
      size: const Size(393, 2400),
      dpr: 1,
    );
    await app.settle(10);
    return app;
  }

  for (final route in ['/activity', '/settings', '/goals', '/home']) {
    testWidgets('every button on $route has a name', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await open(tester, route);
      await qaGuard(app, () async {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      });
      handle.dispose();
      await shutDown(tester);
    });
  }

  testWidgets('tabs and quick links say their name once', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await open(tester, '/budget');
    await qaGuard(app, () async {
      for (final name in ['Home', 'Splits', 'Wealth', 'All payments']) {
        final node = tester.getSemantics(find.bySemanticsLabel(name).last);
        expect(node.label, name);
      }
    });
    handle.dispose();
    await shutDown(tester);
  });
}
