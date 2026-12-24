import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/policy_sheet.dart'
    show policyGroup, policyGroups;
import 'package:pulse/features/wealth/allocation.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/wealth_sections.dart';

import '../journeys/journey_kit.dart';
import 'messy_kit.dart';
import 'messy_seed.dart';

/// Many things at once (#549 scale): 200 holdings, 50 policies and the
/// messy set together. Upcoming stays sorted and short, the allocation never
/// passes nine slices, lists keep their order and grouping, and /wealth
/// builds each frame in well under a second.
Future<void> _seedBulk(Journey j) async {
  await seedMessy(j);
  await seedManyHoldings(j, 200);
  await seedManyPolicies(j, 50);
  // One plain asset of every older kind too, so every slice competes.
  final repo = j.app.container.read(repositoryProvider);
  await j.app.real(() async {
    var v = 1000.0;
    for (final k in AssetKind.values) {
      if (k == AssetKind.liability) continue;
      await repo.addAsset(name: 'Example ${k.name}', kind: k, value: v *= 3);
    }
  });
  refreshAll(j);
  await j.settle(8);
}

/// Wall-clock time of each frame from a fresh open of [location] until
/// the data has loaded (real async work runs between frames, untimed).
Future<List<int>> _frames(Journey j, String location, {int count = 24}) async {
  final ctx = j.tester.element(find.byType(Navigator).first);
  GoRouter.of(ctx).go(location);
  final out = <int>[];
  for (var i = 0; i < count; i++) {
    final sw = Stopwatch()..start();
    await j.tester.pump(const Duration(milliseconds: 16));
    out.add(sw.elapsedMicroseconds);
    await j.tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  return out;
}

/// The Upcoming list on a fresh /wealth, scrolled into view.
Future<Finder> _upcoming(Journey j) async {
  await j.app.go('/wealth');
  final f = find.byType(UpcomingSection);
  await j.reveal(f);
  expect(f, findsOneWidget);
  return f;
}

String _ms(int us) => '${(us / 1000).toStringAsFixed(1)} ms';

final _numbers = <String>[];

void _note(String line) {
  _numbers.add(line);
  // ignore: avoid_print
  print('SCALE $line');
}

void main() {
  tearDownAll(() {
    Directory('build/messy').createSync(recursive: true);
    File('build/messy/scale_numbers.txt')
        .writeAsStringSync(_numbers.join('\n'));
  });

  testWidgets('200 holdings and 50 policies: /wealth builds fast enough', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await _seedBulk(j);
      final c = j.app.container;

      // Data: how long valuing everything takes off the UI thread.
      for (final (name, read) in <(String, Future<Object?> Function())>[
        ('assets', () => c.read(assetsProvider.future)),
        ('net worth', () => c.read(netWorthProvider.future)),
        ('upcoming', () => c.read(wealthUpcomingProvider.future)),
      ]) {
        c
          ..invalidate(assetsProvider)
          ..invalidate(netWorthProvider)
          ..invalidate(wealthUpcomingProvider);
        final sw = Stopwatch()..start();
        await j.app.real(read);
        _note('load $name: ${sw.elapsedMilliseconds} ms (real time)');
      }

      await j.app.go('/home');
      final open = await _frames(j, '/wealth');
      final worst = open.reduce((a, b) => a > b ? a : b);
      _note(
        'open /wealth: first frame ${_ms(open.first)}, worst ${_ms(worst)}, '
        'all ${open.length} frames ${_ms(open.fold(0, (a, b) => a + b))}',
      );
      if (worst > 1000000) {
        problems.add('/wealth: a frame took ${_ms(worst)} (over 1 s)');
      }

      // Scrolling the tab top to bottom: the worst frame.
      await j.settle(4);
      final list = find
          .descendant(
            of: find.byType(Scaffold).last,
            matching: find.byType(Scrollable),
          )
          .first;
      final state = tester.state<ScrollableState>(list);
      var worstScroll = 0;
      for (var i = 0; i < 20; i++) {
        state.position.jumpTo(
          (state.position.maxScrollExtent * i / 19).clamp(
            0,
            state.position.maxScrollExtent,
          ),
        );
        final f = Stopwatch()..start();
        await tester.pump(const Duration(milliseconds: 16));
        if (f.elapsedMicroseconds > worstScroll) {
          worstScroll = f.elapsedMicroseconds;
        }
      }
      _note(
        'scroll /wealth (${state.position.maxScrollExtent.round()} pt): '
        'worst frame ${_ms(worstScroll)}',
      );
      if (worstScroll > 1000000) {
        problems.add('/wealth scroll: a frame took ${_ms(worstScroll)}');
      }

      // Each section page with about fifty items, built at once.
      for (final id in ['vehicle', 'fixedDeposit', 'bonds', 'retirement']) {
        final f = await _frames(j, '/wealth-section/$id', count: 12);
        final w = f.reduce((a, b) => a > b ? a : b);
        _note('open /wealth-section/$id: worst frame ${_ms(w)}');
        if (w > 1000000) {
          problems.add('/wealth-section/$id: a frame took ${_ms(w)}');
        }
      }

      // The insurance list with 56 policies.
      final ins = await _frames(j, '/insurance', count: 12);
      final wi = ins.reduce((a, b) => a > b ? a : b);
      _note('open /insurance: worst frame ${_ms(wi)}');
      if (wi > 1000000) problems.add('/insurance: a frame took ${_ms(wi)}');
      expect(j.errors(), isEmpty);
    });
    final (fresh, known) = splitKnown(problems);
    // ignore: avoid_print
    if (known.isNotEmpty) print('KNOWN:\n${known.join('\n')}');
    expect(fresh, isEmpty, reason: fresh.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('Upcoming with 100+ entries: sorted, short, every row opens', (
    tester,
  ) async {
    await journey(tester, (j) async {
      await _seedBulk(j);
      final up = await j.upcoming();
      _note('upcoming entries: ${up.length}');
      expect(up.length, greaterThanOrEqualTo(100));
      for (var i = 1; i < up.length; i++) {
        expect(
          up[i].date >= up[i - 1].date,
          isTrue,
          reason: 'Upcoming out of order at $i',
        );
      }
      for (final u in up) {
        for (final t in [u.title, u.detail]) {
          expect(textProblems(t), isEmpty, reason: t);
        }
      }
      final section = await _upcoming(j);
      final rows = find.descendant(
        of: section,
        matching: find.byWidgetPredicate(
          (w) =>
              w is ListRow &&
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('upcoming-'),
        ),
      );
      final shown = rows.evaluate().length;
      _note(
        'Upcoming on Wealth shows $shown of ${up.length} rows; '
        'a way to the rest: ${find.descendant(of: section, matching: find.textContaining('See all')).evaluate().isNotEmpty}',
      );
      // Short enough to stay usable at the top of the tab.
      expect(shown, inInclusiveRange(1, 10));
      // The soonest are the ones shown.
      final firstKey =
          (tester.widget<ListRow>(rows.first).key! as ValueKey<String>).value;
      expect(firstKey, startsWith('upcoming-${up.first.kind.name}-'));
      // Each shown row opens its page.
      for (var i = 0; i < shown; i++) {
        await _upcoming(j);
        final r = find.byWidgetPredicate(
          (w) =>
              w is ListRow &&
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('upcoming-') &&
              (w.key! as ValueKey<String>).value.endsWith('-$i'),
        );
        if (tester.widget<ListRow>(r).onTap == null) continue;
        await j.tap(r);
        final sheet = find.byType(BottomSheet);
        final opened = sheet.evaluate().isNotEmpty
            ? sheet.last
            : find.byType(Scaffold).last;
        expect(
          find.byType(UpcomingSection).evaluate().isEmpty ||
              sheet.evaluate().isNotEmpty,
          isTrue,
          reason: 'Upcoming row $i opened nothing',
        );
        // Back to the tab.
        await Navigator.of(tester.element(opened)).maybePop();
        await j.settle(3);
      }
      // The rest are one tap away (#619): "See all" opens every entry.
      final section2 = await _upcoming(j);
      final seeAll = find.descendant(
        of: section2,
        matching: find.text('See all'),
      );
      expect(seeAll, findsOneWidget, reason: 'no way to the other entries');
      await j.tap(seeAll);
      expect(find.byType(UpcomingAllScreen), findsOneWidget);
      expect(find.text('${up.length} coming up'), findsOneWidget);
      // The last entry is reachable at the bottom of the full list.
      final last = up.length - 1;
      final lastRow = find.byWidgetPredicate(
        (w) =>
            w is ListRow &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('upcoming_all-') &&
            (w.key! as ValueKey<String>).value.endsWith('-$last'),
      );
      await tester.scrollUntilVisible(
        lastRow,
        2000,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('upcoming-all-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(lastRow, findsOneWidget);
      await j.back();
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('allocation stays at nine slices or fewer, adding up', (
    tester,
  ) async {
    await journey(tester, (j) async {
      await _seedBulk(j);
      final assets = await j.assets();
      final sums = <AssetKind, double>{};
      for (final a in assets) {
        if (a.isLiability) continue;
        sums[a.kind] = (sums[a.kind] ?? 0) + a.value;
      }
      final slices = wealthAllocation(sums);
      _note('allocation: ${sums.length} kinds in ${slices.length} slices');
      expect(sums.length, greaterThan(9), reason: 'needs more than 9 kinds');
      expect(slices.length, lessThanOrEqualTo(9));
      final total = sums.values.fold(0.0, (a, b) => a + b);
      final sliced = slices.fold(0.0, (a, s) => a + s.value);
      expect(sliced, closeTo(total, total * 1e-9 + 0.01));
      for (final s in slices) {
        expect(s.value.isFinite && s.value >= 0, isTrue, reason: '$s');
      }
      await j.app.go('/wealth');
      await j.reveal(find.byKey(const Key('wealth_allocation_glance')));
      final bar = tester.widget<StackedBar>(
        find.byKey(const Key('wealth_allocation_glance')),
      );
      expect(bar.slices.length, lessThanOrEqualTo(9));
      expect(
        bar.slices.map((s) => s.color).toSet(),
        hasLength(bar.slices.length),
      );
      await j.tap(find.text('Allocation'));
      final donut = tester.widget<DonutChart>(find.byType(DonutChart));
      expect(donut.slices.length, lessThanOrEqualTo(9));
      for (final (t, _) in builtParagraphs(tester)) {
        expect(textProblems(t), isEmpty, reason: t);
      }
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('lists keep their order and grouping with many items', (
    tester,
  ) async {
    await journey(tester, (j) async {
      await _seedBulk(j);
      final c = j.app.container;
      // Deposits: soonest maturity first, on the page as in the data.
      final deps = await j.app.real(() => c.read(depositsProvider.future));
      await j.app.go('/wealth-section/fixedDeposit');
      final seen = <String>[];
      final list = find
          .descendant(
            of: find.byType(Scaffold).last,
            matching: find.byType(Scrollable),
          )
          .first;
      final pos = tester.state<ScrollableState>(list).position;
      for (var i = 0; i < 200; i++) {
        for (final e
            in find
                .byWidgetPredicate(
                  (w) =>
                      w.key is ValueKey<String> &&
                      (w.key! as ValueKey<String>).value.startsWith('fd_row_'),
                )
                .evaluate()) {
          final id = (e.widget.key! as ValueKey<String>).value.substring(7);
          if (!seen.contains(id)) seen.add(id);
        }
        if (pos.pixels >= pos.maxScrollExtent - 1) break;
        pos.jumpTo(
          (pos.pixels + pos.viewportDimension * 0.7).clamp(
            0,
            pos.maxScrollExtent,
          ),
        );
        await j.settle(1);
      }
      final byMaturity = [...deps]
        ..sort((a, b) => a.meta.maturesOn.compareTo(b.meta.maturesOn));
      expect(seen, hasLength(deps.length), reason: 'every deposit row shows');
      expect(seen, [for (final d in byMaturity) d.id]);

      // Insurance: each group once, in the fixed order, each policy under
      // its own group, soonest reminder first inside a group.
      final policies = await j.app.real(() => c.read(policiesProvider.future));
      await j.app.go('/insurance');
      final headers = <String>[];
      final rowGroup = <String, String>{};
      String? current;
      final ins = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(Scaffold).last,
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      final insurers = {for (final p in policies) p.insurer: p};
      for (var i = 0; i < 300; i++) {
        // Paragraphs in paint order, top to bottom.
        final items = [
          for (final (t, ro) in builtParagraphs(tester))
            (t, ro.localToGlobal(Offset.zero).dy),
        ]..sort((a, b) => a.$2.compareTo(b.$2));
        for (final (t, _) in items) {
          if (policyGroups.contains(t)) {
            current = t;
            if (!headers.contains(t)) headers.add(t);
          } else if (current != null) {
            for (final k in insurers.keys) {
              if (t.startsWith(k) &&
                  !RegExp(r'^\d').hasMatch(t.substring(k.length))) {
                rowGroup.putIfAbsent(k, () => current!);
              }
            }
          }
        }
        if (ins.pixels >= ins.maxScrollExtent - 1) break;
        ins.jumpTo(
          (ins.pixels + ins.viewportDimension * 0.5).clamp(
            0,
            ins.maxScrollExtent,
          ),
        );
        await j.settle(1);
      }
      _note('insurance groups in order: ${headers.join(', ')}');
      expect(headers.toSet(), hasLength(headers.length));
      for (final e in rowGroup.entries) {
        expect(
          policyGroup(insurers[e.key]!.kind),
          e.value,
          reason: '${e.key} under ${e.value}',
        );
      }
      expect(rowGroup.length, greaterThan(40), reason: 'most rows were read');
      _note('insurance rows read under their group: ${rowGroup.length}');
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('net worth is what you own minus what you owe, at the extremes', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await seedMessy(j);
      final assets = await j.assets();
      var own = 0.0, owe = 0.0;
      for (final a in assets) {
        a.isLiability ? owe += a.value : own += a.value;
      }
      final total = await j.total();
      _note('extremes: own $own, owe $owe, total worth $total');
      if ((total - (own - owe)).abs() > 1) {
        problems.add(
          'net worth: Total worth reads $total but you own $own and owe $owe '
          '(a holding over about AED 92 billion is cut in the total)',
        );
      }
    });
    final (fresh, known) = splitKnown(problems);
    // ignore: avoid_print
    if (known.isNotEmpty) print('KNOWN:\n${known.join('\n')}');
    expect(fresh, isEmpty, reason: fresh.join('\n'));
  });
}
