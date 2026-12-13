// Issue #205: on the second step of the first-run tour two pieces of text sat
// on top of each other and could not be read (iPhone 14 Pro, dark theme).
//
// The right-card moment cross-faded the old card into the new one, so for
// most of a second both card names were drawn over each other, and in dark
// the new card was the pale accent with white text on it. These tests walk
// every tour moment through its whole loop and check that no two visible
// pieces of text overlap, that text on a card can be read, and that the
// tour page itself never overflows or puts its words under its controls on
// an iPhone 14 Pro, an iPhone SE and with larger text.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/tour/moments.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/tour/tour_screen.dart';

import '../qa/harness.dart' show loadRealFonts;

/// Opacity this element is painted with: the product of every Opacity above it.
double _opacity(Element e) {
  var o = 1.0;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity) o *= w.opacity;
    return true;
  });
  return o;
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Every piece of text that can be seen right now, with where it is painted.
List<(String, Rect, Element)> _visibleText(WidgetTester tester) => [
  for (final e in find.byType(RichText).evaluate())
    if (_opacity(e) > 0.05)
      (
        (e.widget as RichText).text.toPlainText(),
        tester.getRect(find.byElementPredicate((x) => x == e)),
        e,
      ),
];

const _palettes = {
  'sage light': PulseColors.sageLight,
  'sage dark': PulseColors.sageDark,
  'stone light': PulseColors.stoneLight,
  'stone dark': PulseColors.stoneDark,
};

final _moments = <String, Widget Function(double t)>{
  'safe to spend': (t) => SafeToSpendMoment(t: t),
  'ask pulse': (t) => AskPulseMoment(t: t),
  'right card': (t) => RightCardMoment(t: t),
  'auto capture': (t) => AutoCaptureMoment(t: t),
  'net worth': (t) => NetWorthMoment(t: t),
};

Future<void> _fonts(WidgetTester tester) async {
  await tester.runAsync(loadRealFonts);
  PulseTheme.useGoogleFonts = false;
  PulseTheme.testFontFamily = 'PulseInter';
  addTearDown(() => PulseTheme.testFontFamily = null);
}

void main() {
  for (final MapEntry(key: name, value: build) in _moments.entries) {
    for (final MapEntry(key: palette, value: colors) in _palettes.entries) {
      testWidgets('tour moment "$name" ($palette): no visible text overlaps '
          'at any point of the loop, and text on a card can be read', (
        tester,
      ) async {
        await _fonts(tester);
        tester.view.physicalSize = const Size(393, 852) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final t = ValueNotifier<double>(0);
        await tester.pumpWidget(
          MaterialApp(
            theme: PulseTheme.build(colors),
            home: Scaffold(
              body: Center(
                child: ValueListenableBuilder<double>(
                  valueListenable: t,
                  builder: (_, v, _) => build(v),
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i <= 100; i++) {
          t.value = i / 100;
          await tester.pump();
          final texts = _visibleText(tester);
          for (var a = 0; a < texts.length; a++) {
            for (var b = a + 1; b < texts.length; b++) {
              final overlap = texts[a].$2
                  .deflate(1)
                  .intersect(texts[b].$2.deflate(1));
              expect(
                overlap.width > 0 && overlap.height > 0,
                isFalse,
                reason:
                    'at t=${t.value}: "${texts[a].$1}" ${texts[a].$2} '
                    'overlaps "${texts[b].$1}" ${texts[b].$2}',
              );
            }
          }
          // White text on a card face: every colour of the card behind it
          // must give at least 4.5:1, in every mood and theme.
          for (final (label, _, e) in texts) {
            final color = (e.widget as RichText).text.style?.color;
            if (color == null || color.a < 0.99) continue;
            e.visitAncestorElements((a) {
              final w = a.widget;
              final deco = w is Container ? w.decoration : null;
              if (deco is BoxDecoration && deco.gradient is LinearGradient) {
                for (final bg in (deco.gradient! as LinearGradient).colors) {
                  expect(
                    _contrast(color, bg),
                    greaterThanOrEqualTo(4.5),
                    reason: '"$label" on the card is hard to read',
                  );
                }
                return false;
              }
              return true;
            });
          }
        }
      });
    }
  }

  const screens = {
    'iPhone 14 Pro': (Size(393, 852), EdgeInsets.only(top: 59, bottom: 34)),
    'iPhone SE': (Size(375, 667), EdgeInsets.only(top: 20)),
  };
  for (final MapEntry(key: phone, value: (size, insets)) in screens.entries) {
    for (final scale in [1.0, 1.3]) {
      for (final dark in [false, true]) {
        testWidgets('tour page on $phone, text x$scale, '
            '${dark ? 'dark' : 'light'}: no overflow, text clear of the notch, '
            'the home bar and the controls', (tester) async {
          await _fonts(tester);
          tester.view.physicalSize = size * 3;
          tester.view.devicePixelRatio = 3;
          tester.view.padding = FakeViewPadding(
            top: insets.top * 3,
            bottom: insets.bottom * 3,
          );
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                tourKvProvider.overrideWithValue(MemoryKvStore()),
                analyticsProvider.overrideWithValue(NoopAnalytics()),
                sessionProvider.overrideWith((ref) => SessionController()),
              ],
              child: MaterialApp(
                theme: PulseTheme.light,
                darkTheme: PulseTheme.dark,
                themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                builder: (c, child) => MediaQuery(
                  data: MediaQuery.of(c).copyWith(disableAnimations: true),
                  child: child!,
                ),
                home: TourScreen(onFinished: (_) {}),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          final safe = Rect.fromLTRB(
            0,
            insets.top,
            size.width,
            size.height - insets.bottom,
          );
          for (var step = 0; step < 5; step++) {
            expect(tester.takeException(), isNull, reason: 'step $step');
            final page = find.byType(PageView);
            final pageRect = tester.getRect(page);
            final words = [
              for (final e
                  in find
                      .descendant(of: page, matching: find.byType(RichText))
                      .evaluate())
                if (_opacity(e) > 0.05)
                  tester.getRect(find.byElementPredicate((x) => x == e)),
            ].where((r) => r.overlaps(pageRect)).toList();
            final moment = tester.getRect(find.byType(LoopingMoment).last);
            final controls = [
              tester.getRect(find.text('Skip')),
              if (find.text('Next').evaluate().isNotEmpty)
                tester.getRect(find.text('Next')),
              if (find.text('Get started').evaluate().isNotEmpty)
                tester.getRect(find.text('Get started')),
            ];
            for (final w in words) {
              expect(
                safe.contains(w.topLeft) && safe.contains(w.bottomRight),
                isTrue,
                reason: 'step $step: text at $w is under the notch or home bar',
              );
              for (final ctl in controls) {
                expect(
                  w.overlaps(ctl),
                  isFalse,
                  reason: 'step $step: text at $w is under a control at $ctl',
                );
              }
            }
            // Headline and line sit below the picture, never on it.
            for (final w in words.where((r) => r.top >= moment.bottom - 1)) {
              expect(w.overlaps(moment.deflate(1)), isFalse);
            }
            await tester.tapAt(Offset(size.width / 2, insets.top + 120));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 600));
          }
        });
      }
    }
  }
}
