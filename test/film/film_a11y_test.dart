// The film player for everyone (#672): what a screen reader hears and in
// which order, 48dp targets, large text from 1x to 3.1x without overflow,
// light and dark, and a player that fits a hero area as well as a screen.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/features/film/film_kit.dart';
import 'package:pulse/features/film/film_player.dart';

import '../qa/harness.dart' show loadRealFonts;
import 'demo_film.dart';

const _phone = Size(393, 852);

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _pump(
  WidgetTester tester, {
  Size size = _phone,
  double textScale = 1,
  bool screenReader = false,
  bool reduceMotion = false,
  ThemeMode mode = ThemeMode.light,
  double? embedHeight,
}) async {
  _size(tester, size);
  final player = FilmPlayer(chapters: demoFilm(), onSkip: () {});
  await tester.pumpWidget(
    filmHost(
      embedHeight == null
          ? player
          : Column(
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Welcome to Pulse'),
                ),
                SizedBox(height: embedHeight, child: player),
              ],
            ),
      textScale: textScale,
      screenReader: screenReader,
      reduceMotion: reduceMotion,
      mode: mode,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Labels in the order a screen reader moves through them.
List<String> _readingOrder(WidgetTester tester) {
  final out = <String>[];
  void walk(SemanticsNode n) {
    if (n.label.isNotEmpty) out.add(n.label);
    for (final c in n.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      walk(c);
    }
  }

  walk(tester.getSemantics(find.byType(FilmPlayer)));
  return out;
}

bool _captionsOnly() =>
    find.byKey(const Key('film_captions_only')).evaluate().isNotEmpty;

double _scaleOf(WidgetTester tester, Finder text) =>
    tester.renderObject<RenderParagraph>(text).textScaler.scale(1);

void main() {
  // The app's own fonts, so text measures as on a phone, not as test boxes.
  setUpAll(() async {
    PulseTheme.useGoogleFonts = false;
    await loadRealFonts();
    PulseTheme.testFontFamily = 'PulseInter';
  });
  tearDownAll(() => PulseTheme.testFontFamily = null);

  group('screen reader', () {
    testWidgets('reads title, caption, picture, then the controls', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, screenReader: true);
      expect(_readingOrder(tester), [
        demoTitles[0],
        demoCaptions[0],
        demoDescriptions[0],
        'Chapter 1 of 3',
        'Next',
        'Pause',
        'Skip',
      ]);
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // The leaving chapter is never read; Back joins before Next.
      expect(_readingOrder(tester), [
        demoTitles[1],
        demoCaptions[1],
        demoDescriptions[1],
        'Chapter 2 of 3',
        'Back',
        'Next',
        'Pause',
        'Skip',
      ]);
      handle.dispose();
    });

    testWidgets('mid-swap only the arriving chapter is read', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, screenReader: true);
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      // Both titles are painted while they cross-fade.
      expect(find.text(demoTitles[0]), findsOneWidget);
      final order = _readingOrder(tester);
      expect(order, isNot(contains(demoTitles[0])));
      expect(order.where((l) => l == demoTitles[1]).length, 1);
      handle.dispose();
    });

    testWidgets('autoplay reads the same order without Next', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester);
      expect(_readingOrder(tester), [
        demoTitles[0],
        demoCaptions[0],
        demoDescriptions[0],
        'Chapter 1 of 3',
        'Pause',
        'Skip',
      ]);
      handle.dispose();
    });

    testWidgets('the buttons say what they do, once', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, screenReader: true);
      expect(
        tester.getSemantics(find.byKey(const Key('film_skip'))),
        matchesSemantics(label: 'Skip', isButton: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('film_play_pause'))),
        matchesSemantics(label: 'Pause', isButton: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Next')),
        matchesSemantics(label: 'Next', isButton: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(demoDescriptions[0])),
        matchesSemantics(label: demoDescriptions[0], isImage: true),
      );
      handle.dispose();
    });
  });

  group('targets and contrast', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final reader in [false, true]) {
        testWidgets('${mode.name}, screen reader $reader', (tester) async {
          final handle = tester.ensureSemantics();
          await _pump(tester, mode: mode, screenReader: reader);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        });
      }
    }

    testWidgets('every control is at least 48 x 48', (tester) async {
      await _pump(tester, screenReader: true);
      await tester.tap(find.text('Next'));
      await tester.pump();
      for (final key in ['film_skip', 'film_play_pause', 'film_back']) {
        final s = tester.getSize(find.byKey(Key(key)));
        expect(s.width, greaterThanOrEqualTo(48), reason: key);
        expect(s.height, greaterThanOrEqualTo(48), reason: key);
      }
      expect(
        tester.getSize(find.byKey(const Key('film_next'))).height,
        greaterThanOrEqualTo(48),
      );
    });
  });

  group('large text', () {
    for (final scale in [1.0, 2.0, 3.1]) {
      for (final reader in [false, true]) {
        testWidgets('text at ${scale}x, screen reader $reader: no overflow', (
          tester,
        ) async {
          await _pump(tester, textScale: scale, screenReader: reader);
          expect(tester.takeException(), isNull);
          // Captions grow with the system text, all the way.
          expect(
            _scaleOf(tester, find.byKey(const Key('film_caption'))),
            scale,
          );
          expect(_scaleOf(tester, find.byKey(const Key('film_title'))), scale);
          // Controls grow to 2x, then hold.
          expect(
            _scaleOf(
              tester,
              find.descendant(
                of: find.byKey(const Key('film_skip')),
                matching: find.text('Skip'),
              ),
            ),
            scale > 2 ? 2 : scale,
          );
          expect(_captionsOnly(), scale > 2, reason: 'captions only');
          final body = tester.getRect(find.byType(FilmPlayer));
          for (final key in ['film_title', 'film_caption', 'film_skip']) {
            final r = tester.getRect(find.byKey(Key(key)));
            expect(r.left, greaterThanOrEqualTo(body.left), reason: key);
            expect(r.right, lessThanOrEqualTo(body.right), reason: key);
          }
          if (scale <= 2) {
            // The picture keeps its shape and is never cramped.
            final stage = find.descendant(
              of: find.byType(FilmStage),
              matching: find.byType(FittedBox),
            );
            final s = tester.getSize(stage);
            expect(s.width / s.height, closeTo(300 / 320, .01));
            expect(s.height, greaterThanOrEqualTo(160));
            // The words under it are whole, not cut.
            final caption = tester.getRect(
              find.byKey(const Key('film_caption')),
            );
            expect(caption.bottom, lessThanOrEqualTo(body.bottom));
            expect(
              tester.getRect(stage).bottom,
              lessThanOrEqualTo(
                tester.getRect(find.byKey(const Key('film_title'))).top,
              ),
            );
          }
        });
      }
    }

    testWidgets('at 3.1x long captions scroll instead of overflowing', (
      tester,
    ) async {
      await _pump(tester, size: const Size(320, 568), textScale: 3.1);
      expect(tester.takeException(), isNull);
      expect(_captionsOnly(), isTrue);
      final scroll = find.byKey(const Key('film_captions_only'));
      await tester.drag(scroll, const Offset(0, -400));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the picture drops out when it would be under 160pt', (
      tester,
    ) async {
      await _pump(tester, embedHeight: 300);
      expect(tester.takeException(), isNull);
      expect(_captionsOnly(), isTrue);
      expect(find.byType(FilmPlaceholderScene), findsNothing);
      // The description goes with the picture: nothing describes what is
      // not shown.
      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel(demoDescriptions[0]), findsNothing);
      handle.dispose();
    });
  });

  group('embedded and full screen', () {
    for (final scale in [1.0, 2.0, 3.1]) {
      testWidgets('fills a 420pt hero area at ${scale}x', (tester) async {
        await _pump(tester, embedHeight: 420, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(FilmPlayer)), const Size(393, 420));
        if (scale == 1.0) {
          expect(find.byType(FilmPlaceholderScene), findsOneWidget);
        }
      });
    }

    testWidgets('fills the screen inside the safe area', (tester) async {
      _size(tester, _phone);
      tester.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
      addTearDown(tester.view.resetPadding);
      await tester.pumpWidget(
        MaterialApp(
          theme: PulseTheme.light,
          home: FilmScreen(chapters: demoFilm(), onSkip: () {}),
        ),
      );
      await tester.pump();
      final r = tester.getRect(find.byType(FilmPlayer));
      expect(r.top, 59);
      expect(r.bottom, _phone.height - 34);
      // Skip sits under the progress bar, inside the safe area.
      expect(tester.getRect(find.byKey(const Key('film_skip'))).top, 79);
    });

    testWidgets('in a list it takes a sensible height', (tester) async {
      _size(tester, _phone);
      await tester.pumpWidget(
        filmHost(
          ListView(
            children: [
              const SizedBox(height: 40),
              FilmPlayer(chapters: demoFilm(), onSkip: () {}),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(FilmPlayer)).height,
        FilmPlayer.unboundedHeight,
      );
    });

    testWidgets('a small phone at 1x still shows the picture', (tester) async {
      await _pump(tester, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      expect(find.byType(FilmPlaceholderScene), findsOneWidget);
    });
  });

  group('light and dark', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('${mode.name}: colours come from the theme', (tester) async {
        await _pump(tester, mode: mode);
        final c = mode == ThemeMode.dark ? PulseColors.dark : PulseColors.light;
        final theme = mode == ThemeMode.dark
            ? PulseTheme.dark
            : PulseTheme.light;
        final title = tester.widget<Text>(find.byKey(const Key('film_title')));
        expect(title.style!.color, theme.textTheme.headlineSmall!.color);
        final caption = tester.widget<Text>(
          find.byKey(const Key('film_caption')),
        );
        expect(caption.style!.color, c.textSecondary);
        final bar = find.descendant(
          of: find.byKey(const Key('film_progress')),
          matching: find.byType(CustomPaint),
        );
        expect(
          tester.renderObject(bar),
          paints
            ..rrect()
            ..rrect(color: c.accent)
            ..circle(color: kBrandCoral),
        );
      });
    }
  });
}
