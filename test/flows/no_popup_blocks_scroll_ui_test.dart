import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/budgets/budget_screen.dart';
import 'package:pulse/features/cards/cards_screen.dart';
import 'package:pulse/features/home/home_screen.dart';
import 'package:pulse/features/net_worth/wealth_screen.dart';
import 'package:pulse/features/splits/splits_screen.dart';
import 'package:pulse/features/tour/tour_progress.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// Issue #215 (build 40, iPhone 14 Pro): straight after setup, Cards could
/// not be scrolled. The tester had started on the demo, made it theirs,
/// connected Gmail and finished setup, then opened Cards. That path ends
/// with a one-time "Help improve Pulse?" sheet that used to open on a timer
/// over whatever screen was in front. Opening a sheet cancels the finger's
/// scroll and covers the page, so Cards stopped dead under a pop-up the
/// person never asked for.
///
/// The guard: on that same path, nothing opens by itself over a tab, and
/// every tab can be dragged to its last pixel. The usage question comes on a
/// later visit (#731), once, on Home when nothing else is going on.
Future<PulseDatabase> _demo() async {
  final db = await openDemoHousehold(
    open: () => PulseDatabase(NativeDatabase.memory()),
    bundledCatalog: () async =>
        File('assets/catalog/cards.json').readAsStringSync(),
  );
  DemoGate.db = db;
  return db;
}

/// The tab bar's own label (the lowest copy of [label] on screen).
Finder _tab(WidgetTester t, String label) {
  final all = find.text(label).evaluate().toList()
    ..sort(
      (a, b) => t
          .getCenter(find.byElementPredicate((e) => e == a))
          .dy
          .compareTo(t.getCenter(find.byElementPredicate((e) => e == b)).dy),
    );
  final e = all.last;
  return find.byElementPredicate((x) => x == e);
}

/// The tab's own page scroller: the outermost vertical one inside [screen].
ScrollableState _page(WidgetTester t, Type screen) => t
    .stateList<ScrollableState>(
      find.descendant(
        of: find.byType(screen),
        matching: find.byType(Scrollable),
      ),
    )
    .firstWhere((s) => s.position.axis == Axis.vertical);

String _what(WidgetTester t, Offset at) {
  final sheet = find.descendant(
    of: find.byType(BottomSheet),
    matching: find.byType(Text),
  );
  if (sheet.evaluate().isNotEmpty) {
    return 'a sheet: "${(sheet.evaluate().first.widget as Text).data}"';
  }
  final r = HitTestResult();
  t.binding.hitTestInView(r, at, t.view.viewId);
  return r.path.take(4).map((e) => e.target.runtimeType).join(' > ');
}

/// Drags the page up the way a thumb does, a little at a time with frames in
/// between (so timers fire mid-scroll, as on a phone), until it stops moving.
Future<void> _dragToEnd(QaApp app, Type screen, String name) async {
  final t = app.tester;
  final size = t.view.physicalSize / t.view.devicePixelRatio;
  // Left of centre, clear of the floating "+" and above the tab bar.
  final from = Offset(size.width * .3, size.height * .55);
  var still = 0;
  for (var i = 0; i < 60 && still < 3; i++) {
    final pos = _page(t, screen).position;
    if (pos.pixels >= pos.maxScrollExtent - 1) break;
    final before = pos.pixels;
    await t.dragFrom(from, const Offset(0, -420));
    for (var k = 0; k < 3; k++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    still = (_page(t, screen).position.pixels - before).abs() < 1
        ? still + 1
        : 0;
  }
  await app.settle(2);
  final pos = _page(t, screen).position;
  expect(
    pos.pixels,
    greaterThanOrEqualTo(pos.maxScrollExtent - 1),
    reason:
        '$name stopped at ${pos.pixels.round()} of '
        '${pos.maxScrollExtent.round()}; the finger lands on '
        '${_what(t, from)}; on screen: ${app.visibleText.take(6).join(' | ')}',
  );
  expect(
    find.byType(BottomSheet),
    findsNothing,
    reason: 'nothing may open by itself over $name',
  );
}

/// Taps through a first-visit walkthrough with its own visible buttons, as a
/// person would. Fails if one is up but cannot be reached.
Future<void> _finishWalkthrough(QaApp app) async {
  final t = app.tester;
  for (var i = 0; i < 6; i++) {
    if (find.byKey(const Key('coach_card')).evaluate().isEmpty) return;
    final skip = find.byKey(const Key('coach_skip')).hitTestable();
    final next = find.byKey(const Key('coach_next')).hitTestable();
    expect(
      skip.evaluate().isNotEmpty || next.evaluate().isNotEmpty,
      isTrue,
      reason: 'a walkthrough is up with no button the person can reach',
    );
    await t.tap(skip.evaluate().isNotEmpty ? skip : next);
    await app.settle(4);
  }
}

void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 15);
    addTearDown(() {
      AppClock.source = prev;
      DemoGate.db = null;
    });
  });

  testWidgets(
    'demo, make it yours, Gmail, setup: Cards and every tab scroll to the end',
    (tester) async {
      final session = SessionController(
        demo: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      );
      final app = await launchApp(
        tester,
        data: QaData.empty,
        session: session,
        demo: _demo,
        dark: true,
        size: const Size(1179, 2556), // iPhone 14 Pro
      );
      await qaGuard(app, () async {
        // A new install that went through the short tour: walkthroughs are
        // on, as on the tester's phone.
        app.container.read(tourProgressProvider.notifier).markTourSeen();
        await app.settle(8);

        // The demo, as in the report: every tab looked at.
        await _finishWalkthrough(app);
        for (final label in ['Cards', 'Budget', 'Splits', 'Wealth', 'Home']) {
          await tester.tap(_tab(tester, label));
          await app.settle(8);
          await _finishWalkthrough(app);
        }

        // Make it yours, then the setup list.
        await tester.tap(find.byKey(const Key('demo_start')));
        await app.settle(10);
        expect(find.text('Set up Pulse'), findsOneWidget);

        // Gmail: the browser hands back to the fill screen, then setup.
        await app.go('/gmail-fill?status=connected');
        await tester.tap(find.byKey(const Key('gmail_fill_see')));
        await app.settle(8);
        expect(find.text('Set up Pulse'), findsOneWidget);

        // Finish setup, land on Home and go straight to Cards.
        await tester.tap(find.byKey(const Key('setup-later')));
        for (var k = 0; k < 4; k++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(_tab(tester, 'Cards'));
        for (var k = 0; k < 3; k++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await _finishWalkthrough(app);
        await _dragToEnd(app, CardsScreen, 'Cards');

        for (final (label, screen) in [
          ('Budget', BudgetScreen),
          ('Splits', SplitsScreen),
          ('Wealth', WealthScreen),
        ]) {
          await tester.tap(_tab(tester, label));
          await app.settle(6);
          await _finishWalkthrough(app);
          await _dragToEnd(app, screen, label);
        }

        // Back on Home with nothing going on, still nothing opens by itself
        // in this first session (#731).
        await tester.tap(_tab(tester, 'Home'));
        await app.settle(12);
        await _finishWalkthrough(app);
        await app.settle(8);
        expect(find.text('Help improve Pulse?'), findsNothing);
        await _dragToEnd(app, HomeScreen, 'Home');

        // Back after lunch, the usage question is asked, once. Answered,
        // Home scrolls to its end too.
        for (final s in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        AppClock.source = () => dubai(2026, 12, 7, 16);
        for (final s in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        await app.settle(12);
        // A walkthrough due on this visit goes first; the question waits.
        await _finishWalkthrough(app);
        await app.settle(12);
        expect(find.text('Help improve Pulse?'), findsOneWidget);
        await tester.tap(find.text('No thanks'));
        await app.settle(8);
        expect(find.text('Help improve Pulse?'), findsNothing);
        await _dragToEnd(app, HomeScreen, 'Home');

        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );
}
