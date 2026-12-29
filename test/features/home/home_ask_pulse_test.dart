import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/home/home_pocket.dart' show HomePocket;

import '../../qa/harness.dart';
import '../../qa/seed.dart';

/// "Ask Pulse highlight please, AI is hidden" (#498, build 51, Home). Ask
/// Pulse has its own full-width row on Home, with the AI sparkle and one
/// line on what it is for, right under Review and on the first screen. It is not a second
/// floating button, and free users get a few questions when they open it
/// (#730).
void main() {
  Future<QaApp> open(
    WidgetTester tester, {
    bool dark = false,
    Size size = const Size(393, 852),
    double textScale = 1,
  }) async {
    AppClock.source = () => DateTime(2026, 12, 16, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      dark: dark,
      size: size,
      dpr: 1,
      textScale: textScale,
    );
    await seedTypical(app);
    await app.settle(6);
    return app;
  }

  final ask = find.byKey(const Key('home_ask_pulse'));

  for (final dark in [false, true]) {
    testWidgets('Ask Pulse has its own row under Review, on the first screen '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      final app = await open(tester, dark: dark);
      await qaGuard(app, () async {
        final errs = app.errors.drain();
        expect(
          errs,
          isEmpty,
          reason: errs.join('\n').substring(0, errs.isEmpty ? 0 : 600),
        );
        expect(ask, findsOneWidget);
        expect(find.text('Ask Pulse'), findsOneWidget);
        expect(find.text('Ask anything about your money'), findsOneWidget);
        expect(
          find.descendant(
            of: ask,
            matching: find.byIcon(Icons.auto_awesome_rounded),
          ),
          findsOneWidget,
        );
        // Under the green pocket and Review (which stay first), above the
        // Add / Which card chips, full width like the cards around it.
        final box = tester.getRect(ask);
        final review = tester.getRect(
          find.byKey(const ValueKey('review-card-home')),
        );
        expect(
          find.descendant(of: find.byType(HomePocket), matching: ask),
          findsNothing,
        );
        expect(box.top, greaterThan(review.bottom));
        expect(box.top - review.bottom, lessThan(32));
        expect(
          box.bottom,
          lessThan(tester.getRect(find.byKey(const Key('home_chip_add'))).top),
        );
        expect(box.width, closeTo(review.width, 1));
        // Visible without scrolling, and big enough to tap.
        expect(box.bottom, lessThan(852 - 120));
        expect(ask.hitTestable(), findsOneWidget);
        expect(box.height, greaterThanOrEqualTo(48));
        // One way in on Home, not a chip and a row both.
        expect(find.byKey(const Key('home_chip_ask')), findsNothing);
        expect(find.byKey(const Key('home_chip_add')), findsOneWidget);
        expect(find.byKey(const Key('home_chip_which_card')), findsOneWidget);
      });
      await shutDown(tester);
    });
  }

  testWidgets('a free user who opens it can ask at once', (tester) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await tester.tap(ask);
      await app.settle(3);
      // Three free questions first, the paid page after (#730).
      expect(find.byKey(const Key('assistant_needs_plus')), findsNothing);
      expect(find.byKey(const Key('assistant_input')), findsOneWidget);
      expect(find.text('3 free questions left'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('small iPhone at large text: no overflow', (tester) async {
    final app = await open(tester, size: const Size(375, 667), textScale: 1.3);
    await qaGuard(app, () async {
      await tester.scrollUntilVisible(
        ask,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await app.settle(2);
      expect(app.errors.drain(), isEmpty);
      expect(ask.hitTestable(), findsOneWidget);
    });
    await shutDown(tester);
  });
}
