// Home ("Green pocket") at 1.3x system text on an iPhone SE (375x667) and
// an iPhone 14 (390x844): nothing overflows, no word breaks in the middle
// ("Carrefou / r") and no amount is split from its currency ("AED" on one
// line, "11,760" on the next). Scrolls the whole page so every row is built.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/home/home_screen.dart';

import '../qa/harness.dart';
import '../qa/seed.dart';

/// Ranges in [text] that must sit on one line: every word, and every
/// "AED 1,234" amount with its currency.
Iterable<(int, int)> _keepTogether(String text) sync* {
  for (final m in RegExp(r'[^\s\uFFFC]+').allMatches(text)) {
    yield (m.start, m.end);
  }
  for (final m in RegExp(r'[-+−]?AED[ \u00A0][\d,.]+').allMatches(text)) {
    yield (m.start, m.end);
  }
}

/// Every text on Home that splits something which must stay whole.
List<String> _splits(WidgetTester tester) {
  final out = <String>[];
  final home = find.byType(HomeScreen);
  for (final e
      in find
          .descendant(of: home, matching: find.byType(RichText))
          .evaluate()) {
    final rp = e.renderObject;
    if (rp is! RenderParagraph || !rp.attached || !rp.hasSize) continue;
    final text = rp.text.toPlainText(includeSemanticsLabels: false);
    for (final (s, t) in _keepTogether(text)) {
      final boxes = rp.getBoxesForSelection(
        TextSelection(baseOffset: s, extentOffset: t),
      );
      // Boxes on one line overlap vertically, even when a big number sits
      // beside a small "AED"; a box that starts below the last one ends is
      // on the next line.
      final sorted = [...boxes]..sort((a, b) => a.top.compareTo(b.top));
      var lines = sorted.isEmpty ? 0 : 1;
      var bottom = sorted.isEmpty ? 0.0 : sorted.first.bottom;
      for (final b in sorted.skip(1)) {
        if (b.top >= bottom - 1) lines++;
        if (b.bottom > bottom) bottom = b.bottom;
      }
      if (lines > 1) {
        out.add('"${text.substring(s, t)}" in "$text"');
      }
    }
  }
  return out;
}

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 12, 18, 9));
  tearDown(() => AppClock.source = DateTime.now);

  for (final (name, size) in [
    ('iPhone SE 375x667', const Size(375, 667)),
    ('iPhone 14 390x844', const Size(390, 844)),
  ]) {
    for (final data in QaData.values) {
      testWidgets('Home at 1.3x text, $name, ${data.name} data', (
        tester,
      ) async {
        final app = await launchApp(
          tester,
          data: data,
          location: '/home',
          size: size,
          dpr: 1,
          textScale: 1.3,
        );
        await qaGuard(app, () async {
          if (data == QaData.empty) await seedTypical(app);
          await app.settle(8);
          final problems = <String>{};
          final list = find
              .descendant(
                of: find.byType(HomeScreen),
                matching: find.byType(Scrollable),
              )
              .first;
          // Page down until the end, checking each screenful.
          for (var i = 0; i < 30; i++) {
            problems.addAll(_splits(tester));
            final pos = tester.state<ScrollableState>(list).position;
            if (pos.pixels >= pos.maxScrollExtent) break;
            pos.jumpTo(
              (pos.pixels + size.height / 2).clamp(0, pos.maxScrollExtent),
            );
            await app.settle(2);
          }
          // Any overflow (RenderFlex overflowed by N pixels) or layout
          // error anywhere on the way down fails the test.
          expect(
            app.errors.drain().where((e) => !e.contains('MissingPlugin')),
            isEmpty,
          );
          expect(problems, isEmpty);
        });
        await shutDown(tester);
      });
    }
  }
}
