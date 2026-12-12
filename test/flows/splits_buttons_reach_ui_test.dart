import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach.dart';
import 'package:pulse/features/splits/group_screen.dart';
import 'package:pulse/features/splits/splits_screen.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// "I can't interact with a button" on Splits (issue #189, build 33, iPhone
/// 14 Pro, dark). That build added the floating Add and Ask buttons, which
/// sat above every route: during Splits' first-visit walkthrough they floated
/// over its dimmed layer, and a tap on one opened a sheet underneath it that
/// nothing could reach. Fixed in #190 (they hide while a walkthrough is up).
///
/// These checks keep it that way on iPhone-sized screens: every button on
/// Splits and on each group can be scrolled to and a tap at its centre
/// reaches it (not the floating +, not the tab bar), and the walkthrough's
/// own buttons are never covered.
const _phones = [
  // iPhone 14 Pro: 393 x 852 points, Dynamic Island, home indicator.
  ('iPhone 14 Pro', Size(1179, 2556), 3.0, 59.0, 34.0),
  // iPhone SE: 375 x 667 points, 20 pt status bar, no home indicator.
  ('iPhone SE', Size(750, 1334), 2.0, 20.0, 0.0),
];

void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 12, 9);
    addTearDown(() {
      AppClock.source = prev;
      DemoGate.db = null;
    });
  });

  /// The demo household a new install opens on, with two more groups so
  /// the page is longer than the screen and its last rows sit down by the
  /// floating + and the tab bar.
  Future<PulseDatabase> demo() async {
    final db = await openDemoHousehold(
      open: () => PulseDatabase(NativeDatabase.memory()),
      bundledCatalog: () async =>
          File('assets/catalog/cards.json').readAsStringSync(),
    );
    final c = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
      ],
    );
    final repo = c.read(repositoryProvider);
    final now = AppClock.now();
    for (final (name, people) in [
      ('Friday brunch', ['Ahmed', 'Sara']),
      ('Oman road trip', ['Lina', 'Karim', 'Sara']),
    ]) {
      final g = await repo.createSplitGroup(
        name: name,
        members: [for (final p in people) NewGroupMember(name: p)],
      );
      final others = [
        for (final m in g.members)
          if (m.id != 'me') m.id,
      ];
      for (var i = 0; i < 6; i++) {
        await repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: '${g.id}-$i',
            title: 'Expense ${i + 1}',
            // Brunch: they paid, I owe ("I paid", "Settle"). The trip:
            // turns, so most owe me ("They paid", "Remind").
            paidBy: name == 'Friday brunch' || i.isOdd
                ? others[i % others.length]
                : 'me',
            amount: 100.0 + 37 * i,
            participants: ['me', ...others],
            date: now.subtract(Duration(days: i + 1)),
          ),
        );
      }
    }
    c.dispose();
    DemoGate.db = db;
    return db;
  }

  Future<QaApp> open(
    WidgetTester tester,
    (String, Size, double, double, double) phone,
  ) async {
    final (_, size, dpr, top, bottom) = phone;
    final app = await launchApp(
      tester,
      data: QaData.empty,
      session: SessionController(
        demo: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      ),
      demo: demo,
      location: '/splits',
      size: size,
      dpr: dpr,
      dark: true,
    );
    tester.view.padding = FakeViewPadding(top: top * dpr, bottom: bottom * dpr);
    await app.settle(8);
    return app;
  }

  for (final phone in _phones) {
    testWidgets('every button on Splits and its groups can be tapped '
        '(${phone.$1})', (tester) async {
      final app = await open(tester, phone);
      await qaGuard(app, () async {
        final missed = <String>[];
        var checked = await _checkAll(
          tester,
          app,
          find.byType(SplitsScreen),
          'Splits',
          missed,
        );
        // The floating + stays usable too.
        if (!_reaches(tester, find.byKey(const Key('quick_add')))) {
          missed.add('Splits: the floating +');
        }
        final groups = await app.real(
          () => app.container.read(repositoryProvider).splitGroups(),
        );
        expect(groups, hasLength(3));
        for (final g in groups) {
          final id = g.id;
          await app.go('/group/$id');
          checked += await _checkAll(
            tester,
            app,
            find.byType(GroupScreen),
            'group $id',
            missed,
          );
        }
        expect(checked, greaterThan(20), reason: 'found the buttons');
        expect(missed, isEmpty, reason: missed.join('\n'));
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('the Splits walkthrough is never covered by the floating + '
        '(${phone.$1})', (tester) async {
      final app = await open(tester, phone);
      await qaGuard(app, () async {
        final add = find.byKey(const Key('quick_add'));
        expect(add.hitTestable(), findsOneWidget);

        // First visit: the walkthrough opens over the page.
        final ctx = tester.element(find.byType(RoundIconButton).first);
        expect(CoachHost.replay(ctx), isTrue);
        await app.settle(4);
        expect(find.byKey(const Key('coach_card')), findsOneWidget);

        var steps = 0;
        while (find.byKey(const Key('coach_card')).evaluate().isNotEmpty) {
          // Nothing floats over it: the + is gone, Next is reachable.
          expect(add.hitTestable(), findsNothing, reason: 'step $steps');
          final next = find.byKey(const Key('coach_next'));
          expect(_reaches(tester, next), isTrue, reason: 'Next, step $steps');
          final skip = find.byKey(const Key('coach_skip'));
          if (skip.evaluate().isNotEmpty) {
            expect(_reaches(tester, skip), isTrue, reason: 'Skip, step $steps');
          }
          await tester.tap(next);
          await app.settle(4);
          steps++;
          if (steps > 6) fail('walkthrough never ended');
        }
        expect(steps, greaterThanOrEqualTo(2));
        // Walkthrough over: the page and the + work again.
        expect(add.hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(const Key('splits-add-expense')));
        await app.settle(4);
        expect(find.byKey(const Key('split-save')), findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }
}

/// Everything on [screen] a person can tap.
List<Element> _tappables(Finder screen) => find
    .descendant(
      of: screen,
      matching: find.byWidgetPredicate(
        (w) =>
            (w is Pressable && w.onTap != null) ||
            (w is InkWell && w.onTap != null) ||
            (w is IconButton && w.onPressed != null),
      ),
    )
    .evaluate()
    .toList();

/// A tap at the centre of [f] lands on it, not on something drawn on top.
bool _reaches(WidgetTester tester, Finder f) {
  final e = f.evaluate().firstOrNull;
  final ro = e?.renderObject;
  if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
  final centre = ro.localToGlobal(ro.size.center(Offset.zero));
  final view = tester.view;
  final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  if (!screen.contains(centre)) return false;
  final hit = tester.hitTestOnBinding(centre);
  return hit.path.any((h) => identical(h.target, ro));
}

String _label(WidgetTester tester, Element e) {
  final texts = find.descendant(
    of: find.byElementPredicate((x) => identical(x, e)),
    matching: find.byType(Text),
  );
  final t = [for (final x in tester.widgetList<Text>(texts)) x.data]
      .whereType<String>()
      .take(2)
      .join(' / ');
  if (t.isNotEmpty) return t;
  final w = e.widget;
  if (w is IconButton) return 'IconButton ${w.tooltip ?? ''}';
  return w.key?.toString() ?? w.runtimeType.toString();
}

/// Where [e] sits on its page: its place in the scrolled content (so it
/// stays the same while the page scrolls) and its label.
String _signature(WidgetTester tester, Element e) {
  final ro = e.renderObject! as RenderBox;
  final at = ro.localToGlobal(Offset.zero);
  final scrolled = Scrollable.maybeOf(e)?.position.pixels ?? 0;
  return '${_label(tester, e)} @${at.dx.round()},${(at.dy + scrolled).round()}';
}

/// Scrolls each button on [screen] into view as a person would (as far as
/// the page goes) and checks a tap at its centre reaches it. A long list
/// builds rows only as they scroll in, so buttons are found as it goes.
Future<int> _checkAll(
  WidgetTester tester,
  QaApp app,
  Finder screen,
  String where,
  List<String> missed,
) async {
  final page = find.descendant(of: screen, matching: find.byType(Scrollable));
  ScrollPosition? position() => page.evaluate().isEmpty
      ? null
      : tester.state<ScrollableState>(page.first).position;
  position()?.jumpTo(0);
  await app.settle(3);
  final checked = <String>{};
  for (var guard = 0; guard < 200; guard++) {
    final pending = [
      for (final e in _tappables(screen))
        if (!checked.contains(_signature(tester, e))) e,
    ];
    if (pending.isEmpty) {
      // Everything built so far is done: scroll on for more, or stop.
      final p = position();
      if (p == null || p.pixels >= p.maxScrollExtent) break;
      p.jumpTo(
        (p.pixels + p.viewportDimension / 2).clamp(0, p.maxScrollExtent),
      );
      await app.settle(3);
      continue;
    }
    final e = pending.first;
    final label = _label(tester, e);
    checked.add(_signature(tester, e));
    if (Scrollable.maybeOf(e) != null) {
      await Scrollable.ensureVisible(e, alignment: .5);
      // Let the floating + come back after the scroll stops.
      await app.settle(3);
    }
    if (!e.mounted ||
        !_reaches(tester, find.byElementPredicate((x) => identical(x, e)))) {
      missed.add('$where: "$label" can\'t be tapped');
    }
  }
  return checked.length;
}
