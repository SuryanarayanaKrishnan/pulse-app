import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/confirm_dialog.dart';
import 'package:pulse/core/widgets/screen_header.dart' show RoundIconButton;
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_service.dart' show UpcomingItem;
import 'package:pulse/features/wealth/wealth_sections.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// The fixed moment every journey runs at: Tuesday 22 Dec 2026, 10:00 in
/// Dubai. Date pickers, valuations, Upcoming and reminders all read it.
final journeyNow = dubai(2026, 12, 22, 10);
const journeyToday = CalDate(2026, 12, 22);

/// The real app at /wealth over an empty in-memory ledger, the clock pinned
/// to [journeyNow] and reminders recorded instead of scheduled.
class Journey {
  Journey._(this.tester, this.app, this.reminders);
  final WidgetTester tester;
  final QaApp app;
  final RecordingReminders reminders;

  static Future<Journey> open(
    WidgetTester tester, {
    bool dark = false,
    double textScale = 1,
    List<Override> overrides = const [],
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => journeyNow;
    addTearDown(() => AppClock.source = prev);
    final reminders = RecordingReminders();
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/wealth',
      dark: dark,
      textScale: textScale,
      overrides: [remindersProvider.overrideWithValue(reminders), ...overrides],
    );
    return Journey._(tester, app, reminders);
  }

  Future<void> settle([int frames = 6]) => app.settle(frames);

  /// Net worth as the hero reads it, in AED.
  Future<double> total() async {
    app.container.invalidate(netWorthProvider);
    final nw = await app.real(
      () => app.container.read(netWorthProvider.future),
    );
    return nw.total;
  }

  Future<List<Asset>> assets() async {
    app.container.invalidate(assetsProvider);
    return app.real(() => app.container.read(assetsProvider.future));
  }

  /// The stored holdings of [kind] (vehicle, fd, bond, retirement).
  Future<List<ManualHolding>> holdings(String kind) => app.real(
    () => app.container.read(holdingStoreProvider).holdings(kind: kind),
  );

  /// What Upcoming lists on Wealth.
  Future<List<UpcomingItem>> upcoming() =>
      app.real(() => app.container.read(wealthUpcomingProvider.future));

  /// Scrolls [f] to the middle of its list, then taps it.
  Future<void> tap(Finder f) async {
    if (f.evaluate().isEmpty) await reveal(f);
    expect(f, findsWidgets, reason: 'nothing to tap: $f');
    final target = f.first;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      unawaited(
        Scrollable.ensureVisible(tester.element(target), alignment: 0.5),
      );
    }
    await settle(2);
    await tester.tap(target, warnIfMissed: false);
    await settle();
  }

  /// Scrolls the top page's list until [f] is built (a lazy list leaves
  /// rows far below unbuilt).
  Future<void> reveal(Finder f, {bool up = false}) async {
    final lists = find.descendant(
      of: find.byType(Scaffold).last,
      matching: find.byType(Scrollable),
    );
    if (lists.evaluate().isEmpty) return;
    for (var i = 0; i < 30 && f.evaluate().isEmpty; i++) {
      await tester.drag(
        lists.first,
        const Offset(0, -300),
        warnIfMissed: false,
      );
      await settle(1);
    }
  }

  /// Jumps the top page's list back to its start.
  Future<void> scrollToTop() async {
    final lists = find.descendant(
      of: find.byType(Scaffold).last,
      matching: find.byType(Scrollable),
    );
    for (final e in lists.evaluate()) {
      final s = (e as StatefulElement).state as ScrollableState;
      if (s.position.axis == Axis.vertical) s.position.jumpTo(0);
    }
    await settle(2);
  }

  Future<void> tapKey(String key) => tap(find.byKey(Key(key)));

  Future<void> type(String key, String text) async {
    final f = find.byKey(Key(key));
    expect(f, findsOneWidget, reason: 'no field $key');
    await tester.enterText(f, text);
    await settle(1);
  }

  /// Opens "Add to Wealth" from the plus in the Wealth header and picks
  /// the entry [key] (vehicle, deposit, bond, retirement, gratuity, policy).
  Future<void> addFromWealth(String key) async {
    await addFromWealthMenu();
    await tap(find.byKey(Key('wealth-add-$key')));
  }

  /// Opens "Add to Wealth" from the plus in the Wealth header.
  Future<void> addFromWealthMenu() async {
    await app.go('/wealth');
    final plus = find.ancestor(
      of: find.byIcon(Icons.add_rounded),
      matching: find.byType(RoundIconButton),
    );
    if (plus.evaluate().isEmpty) await scrollToTop();
    await tap(plus);
    expect(find.text('Add to Wealth'), findsWidgets);
  }

  /// Picks [d] in the open date picker by typing it.
  Future<void> pickDate(CalDate d) async {
    final dialog = find.byType(DatePickerDialog);
    expect(dialog, findsOneWidget, reason: 'no date picker open');
    await tester.tap(
      find.descendant(of: dialog, matching: find.byIcon(Icons.edit_outlined)),
    );
    await settle(2);
    String two(int n) => n.toString().padLeft(2, '0');
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      '${two(d.month)}/${two(d.day)}/${d.year}',
    );
    await settle(1);
    await tester.tap(find.descendant(of: dialog, matching: find.text('OK')));
    await settle(2);
  }

  /// Accepts the date picker's own suggestion (today).
  Future<void> pickToday() async {
    await tester.tap(find.text('OK'));
    await settle(2);
  }

  /// Presses [label] in the confirm dialog.
  Future<void> confirm(String label) async {
    final b = find.descendant(
      of: find.byType(ConfirmDialog),
      matching: find.text(label),
    );
    expect(b, findsOneWidget, reason: 'no "$label" in the dialog');
    await tester.tap(b);
    await settle(8);
  }

  /// Back from a pushed page.
  Future<void> back() async {
    await tester.tap(find.byTooltip('Back').last);
    await settle();
  }

  /// Opens the Wealth tile of [kind] (the page behind it).
  Future<void> openTile(AssetKind kind) async {
    await app.go('/wealth');
    await tap(find.byKey(Key('wealth-tile-${kind.name}')));
    expect(find.byType(AppBar), findsWidgets);
  }

  /// The Upcoming list on the Wealth tab, after a fresh open of /wealth.
  Future<Finder> upcomingOnWealth() async {
    await app.go('/wealth');
    final f = find.byType(UpcomingSection);
    expect(f, findsOneWidget);
    return f;
  }

  /// Every framework error so far (overflow, build), cleared. A plugin the
  /// test machine does not have (connectivity) is not the app's error.
  List<String> errors() => [
    for (final e in app.errors.drain())
      if (!e.contains('MissingPluginException')) e,
  ];
}

/// Runs a journey with the error hook put back and the app torn down.
Future<void> journey(
  WidgetTester tester,
  Future<void> Function(Journey j) body, {
  bool dark = false,
  double textScale = 1,
}) async {
  final j = await Journey.open(tester, dark: dark, textScale: textScale);
  await qaGuard(j.app, () async {
    await body(j);
    expect(j.errors(), isEmpty);
  });
  await shutDown(tester);
}

/// Money compared to the fil.
Matcher aedClose(double v) => closeTo(v, 0.006);
