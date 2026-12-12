import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/coach/coach.dart' show coachOpen;

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;
import '../support/quick_actions.dart';

/// Home's first-visit walkthrough scrolls the page to show each part. That
/// read as "scrolled down" and slid Add, Ask and the mic away, so the first
/// Home after setup had no buttons until the person happened to scroll up
/// (setup video, 2026-12-09). When the walkthrough ends they must be back.
void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 9, 9);
    addTearDown(() => AppClock.source = prev);
  });

  testWidgets('Add, Ask and the mic come back when a walkthrough ends', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.demo);
    await qaGuard(app, () async {
      final add = find.byKey(const Key('quick_add'));
      expect(add.hitTestable(), findsOneWidget);

      // A walkthrough opens and scrolls Home down to its next part.
      coachOpen.value++;
      await app.settle();
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, -400),
        warnIfMissed: false,
      );
      await app.settle(8);
      // The walkthrough ends.
      coachOpen.value--;
      await app.settle(8);

      expect(
        add.hitTestable(),
        findsOneWidget,
        reason: app.visibleText.join(' | '),
      );
      await openQuickActions(tester);
      expect(
        find.byKey(const Key('quick_voice')).hitTestable(),
        findsOneWidget,
      );
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });
}
