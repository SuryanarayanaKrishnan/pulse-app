// At the largest system text on a small phone, the tab tip stays a strip
// above the tabs instead of covering the screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';

import '../qa/harness.dart';
import '../support/intro_env.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
  tearDown(() => AppClock.source = DateTime.now);

  testWidgets(
    'tab tip at 310% on iPhone SE stays under a third of the screen',
    (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        // Tips are intros on the scheduler, quiet on sample data (#664).
        overrides: introTestOverrides(),
        location: '/home',
        size: const Size(320, 568),
        dpr: 1,
        textScale: 3.1,
      );
      await app.settle(8);
      final tip = find.byKey(const Key('tab_tip'));
      expect(tip, findsOneWidget);
      expect(tester.getSize(tip).height, lessThan(568 / 3));
      await shutDown(tester);
    },
  );
}
