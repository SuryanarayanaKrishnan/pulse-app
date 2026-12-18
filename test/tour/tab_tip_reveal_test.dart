// The first-visit tab tip docks above the tab bar and the page shrinks to
// make room. On an iPhone SE at 1.3x text that pushed the thing the tip
// points at (Which card should I use, on Cards) below the fold, behind the
// tip. The marked control, and Home's number, must be in full view above
// the tip once it shows.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/tour/tab_tip.dart';
import 'package:pulse/features/tour/tour_progress.dart';

import '../qa/harness.dart';
import '../qa/seed.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 12, 18, 9));
  tearDown(() => AppClock.source = DateTime.now);

  for (final (route, tab) in [
    ('/home', TipTab.home),
    ('/budget', TipTab.budget),
    ('/cards', TipTab.cards),
    ('/splits', TipTab.splits),
    ('/wealth', TipTab.wealth),
  ]) {
    for (final (name, size, scale) in [
      ('iPhone SE 1.3x', const Size(375, 667), 1.3),
      ('iPhone 14 1.0x', const Size(390, 844), 1.0),
    ]) {
      testWidgets('$route tip on $name leaves its target in view', (
        tester,
      ) async {
        final app = await launchApp(
          tester,
          data: QaData.empty,
          location: route,
          size: size,
          dpr: 1,
          textScale: scale,
        );
        await qaGuard(app, () async {
          await seedTypical(app);
          await app.settle(10);
          final tip = find.byKey(const Key('tab_tip'));
          expect(tip, findsOneWidget, reason: 'one tip, for this tab');
          expect(find.text(tabTipCopy[tab]!), findsOneWidget);
          final tipRect = tester.getRect(tip);
          final target = tester.getRect(find.byType(TabTip).first);
          // The part the tip is about is fully on screen, above the tip.
          // Home marks its whole number card: there its top, with the
          // number, must show.
          final mark = tab == TipTab.home
              ? find.byKey(const Key('hero_band_amount'))
              : find.byType(TabTip).first;
          final r = tester.getRect(mark);
          expect(r.top, greaterThanOrEqualTo(-.5), reason: '$mark at $r');
          expect(
            r.bottom,
            lessThanOrEqualTo(tipRect.top + .5),
            reason: '$mark at $r vs tip $tipRect (target $target)',
          );
          expect(
            app.errors.drain().where((e) => !e.contains('MissingPlugin')),
            isEmpty,
          );
        });
        await shutDown(tester);
      });
    }
  }
}
