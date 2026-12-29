import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/rows.dart';

import 'harness.dart';
import '../support/intro_env.dart';

/// UI audit thread A (Home/Budget/Activity/Wealth, main 1c2a568): the
/// first-visit tip lifted the floating pill across amounts, empty Activity
/// pointed at a menu that does not exist, empty Wealth explained gold
/// prices under "AED 0", and large text truncated row subtitles.
void main() {
  testWidgets('tip reserves a band so the pill never lifts over amounts', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.demo,
      // Tips are intros on the scheduler, quiet on sample data (#664).
      overrides: introTestOverrides(),
      location: '/budget',
      size: const Size(393, 852),
      dpr: 1,
    );
    await qaGuard(app, () async {
      await app.settle(10);
      final tip = find.byKey(const Key('tab_tip'));
      expect(tip, findsOneWidget, reason: 'first-visit tip should show');
      final add = find.byKey(const Key('quick_add'));
      expect(add, findsOneWidget, reason: 'Add stays usable during a tip');
      expect(
        find.byKey(const Key('quick_coach')),
        findsNothing,
        reason: 'one teaching card at a time, never stacked',
      );
      expect(
        tester.getRect(add).overlaps(tester.getRect(tip)),
        isFalse,
        reason: 'pill sits in its reserved band below the tip card',
      );
      await tester.tap(tip);
      await app.settle(8);
      expect(tip, findsNothing);
      expect(find.byKey(const Key('quick_add')), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('empty Activity has no dead chrome and honest copy', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/activity',
      size: const Size(393, 852),
      dpr: 1,
    );
    await qaGuard(app, () async {
      await app.settle(10);
      expect(find.text('Your spending will show up here'), findsOneWidget);
      expect(find.text('Select'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('All'), findsNothing);
      expect(find.text('Manual'), findsNothing);
      expect(
        find.textContaining('Add button on Home or Budget'),
        findsOneWidget,
      );
      expect(find.textContaining('menu at the top'), findsNothing);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('empty Wealth shows no gold-price line under AED 0', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/wealth',
      size: const Size(393, 852),
      dpr: 1,
    );
    await qaGuard(app, () async {
      await app.settle(10);
      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(find.byKey(const Key('price-status')), findsNothing);
      expect(find.text('Over time'), findsNothing);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('large text wraps row subtitles instead of truncating', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: const Scaffold(
            body: ListRow(
              title: 'Safe to spend today',
              subtitle:
                  'One number for today, counted to payday. Needs your '
                  'salary and payday.',
            ),
          ),
        ),
      ),
    );
    final subtitle = tester.widget<Text>(
      find.textContaining('One number for today'),
    );
    expect(subtitle.maxLines, isNull);
    expect(subtitle.overflow, TextOverflow.visible);
  });
}
