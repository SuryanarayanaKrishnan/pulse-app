// The walkthrough card for everyone (#665): large text, screen readers,
// Android back, reduce motion and dark mode.
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach.dart';
import 'package:pulse/features/tour/tour_progress.dart';

import '../support/intro_env.dart';

final _card = find.byKey(const Key('coach_card'));
final _next = find.byKey(const Key('coach_next'));
final _skip = find.byKey(const Key('coach_skip'));

Future<void> _pump(
  WidgetTester tester,
  MemoryKvStore kv, {
  Size size = const Size(390, 844),
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
  }
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(kv),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        // Walkthroughs and tips are intros on the scheduler, quiet on sample
        // data (#664): this app runs on the person's own ledger.
        ...introTestOverrides(),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: const PulseApp(),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The step the card is showing, read from its title.
CoachStep _showing(WidgetTester tester, CoachScreen screen) {
  for (final s in coachSteps[screen]!) {
    if (find
        .descendant(of: _card, matching: find.text(s.title))
        .evaluate()
        .isNotEmpty) {
      return s;
    }
  }
  fail('the card shows none of the ${screen.key} steps');
}

/// The lit window the overlay draws this frame.
Rect _lit(WidgetTester tester) {
  final paint = find.byWidgetPredicate(
    (w) =>
        w is CustomPaint && w.painter.runtimeType.toString() == '_ScrimPainter',
  );
  expect(paint, findsOneWidget);
  return (tester.widget<CustomPaint>(paint).painter! as dynamic).rect as Rect;
}

/// Where the target of [step] is on screen.
Rect _target(WidgetTester tester, CoachStep step) {
  final target = find.byWidgetPredicate(
    (w) => w is CoachTarget && w.id == step.id,
  );
  expect(target, findsOneWidget, reason: 'target ${step.id} is on screen');
  return tester.getRect(target);
}

void main() {
  testWidgets(
    '320 x 568 phone at 2x text: every card stays on screen and off its target',
    (tester) async {
      const screen = Size(320, 568);
      final kv = MemoryKvStore()..data['tour.seen'] = '1';
      await _pump(tester, kv, size: screen, textScale: 2);
      expect(_card, findsOneWidget);

      final seen = <String>{};
      for (var guard = 0; guard < 6 && _card.evaluate().isNotEmpty; guard++) {
        final step = _showing(tester, CoachScreen.home);
        seen.add(step.id);
        final card = tester.getRect(_card);
        final window = _lit(tester);
        // The overlay keeps its window 8 from the sides and 4 from the top
        // and bottom (no system insets in a test).
        final target = _target(
          tester,
          step,
        ).intersect(Rect.fromLTRB(8, 4, screen.width - 8, screen.height - 4));
        // The lit window is on the target and shows its top (its heading),
        // even when the target is taller than the screen allows.
        expect(window.overlaps(target), isTrue, reason: step.id);
        expect(window.top, lessThanOrEqualTo(target.top), reason: step.id);
        expect(
          (Offset.zero & screen).contains(card.topLeft) &&
              (Offset.zero & screen).contains(card.bottomRight - Offset(1, 1)),
          isTrue,
          reason: 'card $card is on the $screen screen (${step.id})',
        );
        expect(
          card.overlaps(window),
          isFalse,
          reason: 'card $card covers the lit target $window (${step.id})',
        );
        // The buttons stay reachable and at least 48 x 48.
        final next = tester.getRect(_next);
        expect(card.contains(next.center), isTrue);
        expect(next.height, greaterThanOrEqualTo(48));
        expect(next.width, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
        await tester.tap(_next);
        await _settle(tester, 10);
      }
      expect(_card, findsNothing, reason: 'the last step closes it');
      expect(seen, contains('safe'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tablet: the window and card line up with the centred app', (
    tester,
  ) async {
    const screen = Size(1024, 1366);
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv, size: screen);
    expect(_card, findsOneWidget);
    // The app is a 600-wide column in the middle (PhoneWidth); the overlay
    // draws in that column's coordinates.
    const side = (1024 - 600) / 2;
    const column = Rect.fromLTRB(side, 0, side + 600, 1366);
    for (var guard = 0; guard < 6 && _card.evaluate().isNotEmpty; guard++) {
      final step = _showing(tester, CoachScreen.home);
      final target = _target(tester, step);
      final lit = _lit(tester).shift(const Offset(side, 0));
      final reason = '${step.id}: lit $lit, target $target';
      expect(lit.contains(target.center), isTrue, reason: reason);
      // The window hugs the target (8 around it), within the column.
      final hug = target.inflate(8).intersect(column.deflate(8));
      expect(lit.left, closeTo(hug.left, .01), reason: reason);
      expect(lit.right, closeTo(hug.right, .01), reason: reason);
      final card = tester.getRect(_card);
      expect(card.left, closeTo(side + Space.gutter, .01));
      expect(card.right, closeTo(side + 600 - Space.gutter, .01));
      expect(card.overlaps(lit), isFalse, reason: reason);
      await tester.tap(_next);
      await _settle(tester, 10);
    }
    expect(_card, findsNothing);
  });

  testWidgets('text grows only to 1.6x inside the card', (tester) async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv, textScale: 3);
    expect(_card, findsOneWidget);
    final title = find.descendant(
      of: _card,
      matching: find.text('Your number for today'),
    );
    final scaler = MediaQuery.textScalerOf(tester.element(title));
    expect(scaler.scale(10), closeTo(16, .001));
  });

  testWidgets('long text scrolls inside a capped card instead of overflowing', (
    tester,
  ) async {
    const screen = Size(320, 568);
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv, size: screen, textScale: 3);
    expect(_card, findsOneWidget);
    expect(
      find.descendant(
        of: _card,
        matching: find.byKey(const Key('coach_card_scroll')),
      ),
      findsOneWidget,
    );
    final card = tester.getRect(_card);
    expect(card.top, greaterThanOrEqualTo(0));
    expect(card.bottom, lessThanOrEqualTo(screen.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('screen readers hear Skip and Next as buttons, not the page', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv);
    expect(_card, findsOneWidget);
    // Steps whose target is not on screen are skipped, so count the dots.
    final n = find
        .descendant(
          of: find.byKey(const Key('coach_dots')),
          matching: find.byType(AnimatedContainer),
        )
        .evaluate()
        .length;
    expect(n, greaterThanOrEqualTo(2));

    expect(
      tester.getSemantics(_skip),
      matchesSemantics(
        label: 'Skip',
        hint: 'Closes the walkthrough',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(_next),
      matchesSemantics(
        label: 'Next',
        hint: 'Step 2 of $n',
        isButton: true,
        hasTapAction: true,
      ),
    );
    // The card says where you are and what this step is.
    expect(find.semantics.byLabel('Walkthrough, step 1 of $n'), findsOne);
    expect(find.semantics.byLabel(RegExp('Your number for today')), findsOne);
    // The dimmed page underneath is out of the semantics tree: its tab bar
    // cannot be reached while the walkthrough is open.
    expect(find.semantics.byLabel(RegExp(r'\bBudget\b')), findsNothing);
    // Nor is the dimmed layer itself offered as a control.
    expect(find.semantics.byAction(SemanticsAction.tap).evaluate().length, 2);

    await tester.tap(_skip);
    await _settle(tester, 10);
    expect(_card, findsNothing);
    expect(find.semantics.byLabel(RegExp(r'\bBudget\b')), findsWidgets);
    handle.dispose();
  });

  testWidgets('the last step announces Got it as the button that closes it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv);
    for (var guard = 0; guard < 4 && _skip.evaluate().isNotEmpty; guard++) {
      await tester.tap(_next);
      await _settle(tester, 10);
    }
    expect(_card, findsOneWidget);
    expect(
      tester.getSemantics(_next),
      matchesSemantics(
        label: 'Got it',
        hint: 'Closes the walkthrough',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('Android back on Home closes the walkthrough, not the app', (
    tester,
  ) async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv);
    expect(_card, findsOneWidget);

    final handled = await tester.binding.handlePopRoute();
    await _settle(tester, 10);
    expect(handled, isTrue, reason: 'the system must not close the app');
    expect(_card, findsNothing);
    expect(kv.data['coach.seen.home'], '1');
    // Still on Home, and the next back is the screen's own again.
    expect(find.byKey(const Key('glass_nav_bar')), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testWidgets('Android back on another tab closes the walkthrough and stays', (
    tester,
  ) async {
    final kv = MemoryKvStore()
      ..data['tour.seen'] = '1'
      ..data['coach.seen.home'] = '1';
    await _pump(tester, kv);
    expect(_card, findsNothing);
    await tester.tap(find.text('Budget').last);
    await _settle(tester);
    expect(_card, findsOneWidget);
    expect(_showing(tester, CoachScreen.budget).id, isNotEmpty);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await _settle(tester, 10);
    expect(_card, findsNothing);
    // Back closed only the walkthrough: Budget is still the screen.
    expect(kv.data['coach.seen.budget'], '1');
    expect(find.byWidgetPredicate((w) => w is CoachHost), findsWidgets);
    final host = tester.widgetList<CoachHost>(find.byType(CoachHost)).first;
    expect(host.screen, CoachScreen.budget);
  });

  testWidgets('reduce motion: no fade, no gliding, no pulsing, no dot slide', (
    tester,
  ) async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv, reduceMotion: true);
    expect(_card, findsOneWidget);

    // Fully shown at once: every fade above the card is at full opacity.
    double opacity() => tester
        .widgetList<FadeTransition>(
          find.ancestor(of: _card, matching: find.byType(FadeTransition)),
        )
        .fold(1.0, (o, f) => o * f.opacity.value);
    expect(opacity(), 1);

    // Nothing keeps ticking: the ring's pulse is stopped.
    expect(tester.binding.hasScheduledFrame, isFalse);

    // The next step lands in one frame: the card and dots are final at once.
    await tester.tap(_next);
    await tester.pump();
    await tester.pump();
    expect(opacity(), 1);
    final dots = tester.widgetList<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const Key('coach_dots')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(dots, isNotEmpty);
    for (final d in dots) {
      expect(d.duration, Duration.zero);
    }
    await _settle(tester, 2);
    expect(tester.binding.hasScheduledFrame, isFalse);

    // Closing does not fade out either.
    await tester.tap(_skip.evaluate().isNotEmpty ? _skip : _next);
    await tester.pump();
    await tester.pump();
    expect(_card, findsNothing);
  });

  testWidgets('dark mode: the card uses the dark surface and stays readable', (
    tester,
  ) async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv, brightness: Brightness.dark);
    expect(_card, findsOneWidget);
    final c = tester.element(_card).pc;
    expect(c.isDark, isTrue);
    final box = tester.widget<Container>(_card).decoration! as BoxDecoration;
    expect(box.color, c.surfaceElevated);
    final title = tester.widget<Text>(
      find.descendant(of: _card, matching: find.text('Your number for today')),
    );
    expect(title.style!.color, c.textPrimary);
    expect(tester.takeException(), isNull);

    // And light mode keeps the inverted card.
    await tester.pumpWidget(const SizedBox());
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    final kv2 = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv2);
    final light = tester.element(_card).pc;
    expect(light.isDark, isFalse);
    final lightBox =
        tester.widget<Container>(_card).decoration! as BoxDecoration;
    expect(lightBox.color, light.textPrimary);
  });
}
