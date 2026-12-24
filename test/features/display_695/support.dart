import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/tour_progress.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// Shared set-ups for the #695 display checks: the same screens, data and
/// clock as the PR #645 screenshots (real app, real fonts, synthetic data,
/// 22 Dec 2026 10:00 Dubai), so a test and a screenshot see the same layout.

/// Phone sizes in points.
const phone390 = Size(390, 844);
const phone320 = Size(320, 568);

/// Pins the clock to the screenshots' moment for the rest of the test.
void pinClock() {
  final prev = AppClock.source;
  AppClock.source = () => dubai(2026, 12, 22, 10);
  addTearDown(() => AppClock.source = prev);
}

Future<QaApp> _launch(
  WidgetTester tester, {
  required String location,
  required bool dark,
  required double scale,
  required Size size,
  QaData data = QaData.empty,
  SessionController? session,
  Future<PulseDatabase> Function()? demo,
}) => launchApp(
  tester,
  data: data,
  location: location,
  dark: dark,
  size: size * 2,
  dpr: 2,
  textScale: scale,
  session: session,
  demo: demo,
);

Future<void> _homeCurrency(QaApp app, HomeCurrency c) async {
  await app.real(
    () => app.container.read(homeCurrencyProvider.notifier).set(c),
  );
  await app.settle(4);
}

/// Activity with five synthetic payments over four days, AED and INR.
Future<QaApp> launchActivity(
  WidgetTester tester, {
  bool dark = false,
  double scale = 1,
  Size size = phone390,
  HomeCurrency home = HomeCurrency.inr,
}) async {
  final app = await _launch(
    tester,
    location: '/home',
    dark: dark,
    scale: scale,
    size: size,
  );
  final repo = app.container.read(repositoryProvider);
  await app.real(() async {
    final catalog = await repo.cardCatalog();
    final card = await repo.addCard(catalogId: catalog.first.id, last4: '4021');
    final db = app.db!;
    var n = 0;
    for (final (shop, minor, cur, cat, day, hour) in [
      ('Talabat', 8900, 'AED', 'dining', 22, 9),
      ('Carrefour', 24550, 'AED', 'groceries', 21, 18),
      ('BigBasket', 125000, 'INR', 'groceries', 21, 11),
      ('Salik', 3800, 'AED', 'transport', 20, 8),
      ('Netflix India', 64900, 'INR', 'entertainment', 19, 20),
    ]) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 'tx695-${n++}',
              accountId: card.id,
              amountMinor: minor,
              currency: Value(cur),
              direction: 'debit',
              categoryId: Value(cat),
              merchantRaw: Value(shop),
              merchantNormalized: Value(shop),
              postedAt: dubai(2026, 12, day, hour),
              source: 'manual',
            ),
          );
    }
  });
  await _homeCurrency(app, home);
  app.container.invalidate(repositoryProvider);
  await app.go('/activity');
  return app;
}

/// Setup's money step with rupees picked.
Future<QaApp> launchSetupMoney(
  WidgetTester tester, {
  bool dark = false,
  double scale = 1,
  Size size = phone390,
}) async {
  final app = await _launch(
    tester,
    location: '/home',
    dark: dark,
    scale: scale,
    size: size,
  );
  await _homeCurrency(app, HomeCurrency.inr);
  await app.go('/setup/money');
  return app;
}

/// Empty Wealth, rupee home, with the intro card (#556) showing: the tab's
/// tip and walkthrough already seen, as for anyone past their first visit.
Future<QaApp> launchWealthIntro(
  WidgetTester tester, {
  bool dark = false,
  double scale = 1,
  Size size = phone390,
}) async {
  final app = await _launch(
    tester,
    location: '/home',
    dark: dark,
    scale: scale,
    size: size,
  );
  await app.real(() async {
    final tour = app.container.read(tourProgressProvider.notifier);
    await tour.markTourSeen();
    for (final t in TipTab.values) {
      await tour.markTipSeen(t);
    }
    final coach = app.container.read(coachProgressProvider.notifier);
    for (final s in CoachScreen.values) {
      await coach.markSeen(s);
    }
  });
  await _homeCurrency(app, HomeCurrency.inr);
  await app.go('/wealth');
  await app.settle(6);
  // The one-time "Tap Say it to log" coach floats over whatever is there;
  // it is closed here so the layout under it can be checked.
  final coach = find.byKey(const Key('quick_coach_dismiss'));
  if (coach.evaluate().isNotEmpty) {
    await tester.tap(coach);
    await app.settle(4);
  }
  return app;
}

/// Insurance with no policies.
Future<QaApp> launchInsuranceEmpty(
  WidgetTester tester, {
  bool dark = false,
  double scale = 1,
  Size size = phone320,
}) => _launch(
  tester,
  location: '/insurance',
  dark: dark,
  scale: scale,
  size: size,
);

Future<PulseDatabase> _demoDb() async {
  final db = await openDemoHousehold(
    open: () => PulseDatabase(NativeDatabase.memory()),
    bundledCatalog: () async =>
        File('assets/catalog/cards.json').readAsStringSync(),
  );
  DemoGate.db = db;
  addTearDown(() => DemoGate.db = null);
  return db;
}

/// The demo household on Wealth, with the demo bar on top.
Future<QaApp> launchDemoWealth(
  WidgetTester tester, {
  bool dark = false,
  double scale = 1,
  Size size = phone390,
}) => _launch(
  tester,
  location: '/wealth',
  dark: dark,
  scale: scale,
  size: size,
  session: SessionController(
    demo: true,
    requireSignIn: false,
    store: MemoryKvStore(),
  ),
  demo: _demoDb,
);

/// The laid-out paragraph of a [Text] or [RichText] found by [finder].
RenderParagraph paragraphOf(WidgetTester tester, Finder finder) {
  final e = finder.evaluate().single;
  final ro = e.renderObject;
  if (ro is RenderParagraph) return ro;
  RenderParagraph? found;
  void visit(RenderObject r) {
    if (found != null) return;
    if (r is RenderParagraph) {
      found = r;
      return;
    }
    r.visitChildren(visit);
  }

  ro!.visitChildren(visit);
  return found!;
}

/// True when [p] was cut short (an ellipsis or a line cap it did not fit).
bool isCut(RenderParagraph p) => p.didExceedMaxLines;

/// WCAG contrast ratio of two opaque colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Writes the whole app as a PNG to [path] (for looking at by eye).
Future<void> shoot(WidgetTester tester, String path) async {
  final e = find.byType(WidgetsApp).evaluate().single;
  await tester.runAsync(() async {
    final image = await captureImage(e);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes!.buffer.asUint8List());
  });
}
