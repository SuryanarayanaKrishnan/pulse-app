// The intro film's first five chapters (#673, #674) as the player plays
// them: the words the issues give, a description for every picture, honest
// privacy wording, and no overflow from the smallest phone to the largest
// text, in light and dark, played through or stepped through.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/film/film_chapter.dart';
import 'package:pulse/features/film/film_player.dart';
import 'package:pulse/features/film/intro_chapters.dart';
import 'package:pulse/features/film/scenes/capture_scene.dart';
import 'package:pulse/features/film/scenes/cards_scene.dart';
import 'package:pulse/features/film/scenes/pocket_scene.dart';
import 'package:pulse/features/film/scenes/privacy_scene.dart';
import 'package:pulse/features/film/scenes/right_card_scene.dart';
import 'package:pulse/features/home/home_pocket.dart';

import '../qa/harness.dart' show loadRealFonts;
import 'demo_film.dart' show filmHost;

/// The chapters, built the way a screen builds them: from a context.
Future<List<FilmChapter>> _chapters(WidgetTester tester) async {
  late List<FilmChapter> out;
  await tester.pumpWidget(
    Builder(
      builder: (context) {
        out = introChapters(context);
        return const SizedBox();
      },
    ),
  );
  return out;
}

const _sceneTypes = [
  CaptureScene,
  CardsScene,
  PocketScene,
  RightCardScene,
  PrivacyScene,
];

const _phone = Size(393, 852);
const _small = Size(320, 568);

Future<void> _pumpPlayer(
  WidgetTester tester, {
  Size size = _phone,
  double textScale = 1,
  ThemeMode mode = ThemeMode.light,
  bool reduceMotion = false,
  bool screenReader = false,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    filmHost(
      Builder(
        builder: (context) =>
            FilmPlayer(chapters: introChapters(context), onSkip: () {}),
      ),
      textScale: textScale,
      mode: mode,
      reduceMotion: reduceMotion,
      screenReader: screenReader,
    ),
  );
  await tester.pump();
}

/// Lets a chapter change finish its cross-fade.
Future<void> _swap(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 300));
}

bool _captionsOnly() =>
    find.byKey(const Key('film_captions_only')).evaluate().isNotEmpty;

void main() {
  setUpAll(() async {
    PulseTheme.useGoogleFonts = false;
    await loadRealFonts();
    PulseTheme.testFontFamily = 'PulseInter';
  });
  tearDownAll(() => PulseTheme.testFontFamily = null);

  group('the chapters', () {
    testWidgets('chapters 1 to 5 as #673 and #674 give them', (tester) async {
      final c = await _chapters(tester);
      expect(c.map((x) => x.id), IntroChapterIds.all);
      expect(c.map((x) => x.title), [
        'Payments fill themselves in',
        'All your cards, one place',
        'Your number for today',
        'The right card, every time',
        'Private by design',
      ]);
      expect(c.map((x) => x.caption), [
        'From bank texts, emails, Wallet taps and statements. Matched up, so '
            'each payment counts once.',
        'Balances, due dates and cashback earned, card by card.',
        "Bills, card dues and goals come off first. What's left is safe to "
            'spend.',
        'Pulse names the card that earns most, and reminds you before a bill '
            'is due.',
        'Your money is kept on this phone, encrypted. Mail and statements are '
            'read here too.',
      ]);
      expect(c.map((x) => x.duration.inSeconds), [7, 6, 7, 6, 5]);
      expect(c.map((x) => x.id).toSet(), hasLength(5), reason: 'unique ids');
    });

    testWidgets('every picture has a description that says what it shows, with '
        'the figures it draws, and does not repeat the words around it', (
      tester,
    ) async {
      final c = await _chapters(tester);
      for (final x in c) {
        expect(x.description.length, greaterThan(60), reason: x.id);
        expect(x.description, isNot(contains(x.title)), reason: x.id);
        expect(x.description, isNot(contains(x.caption)), reason: x.id);
      }
      expect(c[0].description, contains('2 sources'));
      expect(c[0].description, contains('email'));
      expect(c[0].description, contains('AED 214.50'));
      for (final s in ['4821', '1093', '7710', 'AED 3,190', 'due in 3 days']) {
        expect(c[1].description, contains(s));
      }
      for (final s in ['AED 760', 'AED 4,430', 'AED 1,000', 'AED 8,610']) {
        expect(c[2].description, contains(s));
      }
      expect(c[2].description, contains('AED 615 a day'));
      for (final s in ['AED 9.30', 'AED 1.86', 'AED 3,190', '4821']) {
        expect(c[3].description, contains(s));
      }
      for (final f in privacyFacts) {
        expect(c[4].description, contains(f.title));
      }
    });

    testWidgets(
      'privacy wording: never says that nothing leaves the phone, and '
      'says what can leave and on what terms',
      (tester) async {
        final c = (await _chapters(tester))[4];
        final words = [
          c.caption,
          c.description,
          for (final f in privacyFacts) ...[f.title, f.detail],
        ].join(' ');
        for (final claim in [
          RegExp(r'(nothing|never)\b.{0,20}\bleaves?', caseSensitive: false),
          RegExp(r'only (on|in) (this|your) phone', caseSensitive: false),
          RegExp(r'\bno (server|cloud|internet)', caseSensitive: false),
          RegExp(
            r'100\s*%|fully offline|completely private',
            caseSensitive: false,
          ),
          RegExp(r'never (uploaded|sent|shared)', caseSensitive: false),
        ]) {
          expect(words, isNot(matches(claim)), reason: claim.pattern);
        }
        final cloud = privacyFacts.where((f) => f.cloud).toList();
        expect(cloud, hasLength(1));
        expect(cloud.single.title, contains('Backup'));
        expect(cloud.single.title, contains('sync'));
        expect(cloud.single.title, contains('sharing'));
        expect(cloud.single.detail, contains('turn them on'));
        expect(cloud.single.detail, contains('encrypted'));
      },
    );
  });

  group('in the player', () {
    for (final size in [_phone, _small]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        final where =
            '${size.width.toInt()}x${size.height.toInt()} '
            '${mode.name}';

        for (final scale in [1.0, 2.0]) {
          testWidgets(
            '$where, text ${scale}x, playing: every chapter shows its '
            'picture with nothing overflowing',
            (tester) async {
              final chapters = await _chapters(tester);
              await _pumpPlayer(
                tester,
                size: size,
                mode: mode,
                textScale: scale,
              );
              for (var i = 0; i < chapters.length; i++) {
                expect(tester.takeException(), isNull, reason: 'chapter $i');
                // At 2x a small phone may keep only the words; a larger one
                // keeps the picture.
                if (scale == 1 || size == _phone) {
                  expect(_captionsOnly(), isFalse, reason: 'chapter $i');
                }
                expect(
                  find.text(chapters[i].title),
                  findsOneWidget,
                  reason: 'chapter $i',
                );
                if (!_captionsOnly()) {
                  expect(
                    find.byType(_sceneTypes[i]),
                    findsOneWidget,
                    reason: 'chapter $i picture',
                  );
                  if (i == 2) expect(find.byType(HomePocket), findsOneWidget);
                }
                // Mid-chapter, then to its end and across the swap.
                await tester.pump(chapters[i].duration ~/ 2);
                expect(tester.takeException(), isNull, reason: 'mid $i');
                await tester.pump(chapters[i].duration ~/ 2);
                await _swap(tester);
              }
              expect(tester.takeException(), isNull);
            },
          );
        }

        for (final reader in [false, true]) {
          testWidgets('$where, text 3.1x, screen reader $reader: captions '
              'only, each chapter whole, nothing overflowing', (tester) async {
            final chapters = await _chapters(tester);
            await _pumpPlayer(
              tester,
              size: size,
              mode: mode,
              textScale: 3.1,
              screenReader: reader,
              reduceMotion: !reader,
            );
            for (var i = 0; i < chapters.length; i++) {
              expect(tester.takeException(), isNull, reason: 'chapter $i');
              expect(_captionsOnly(), isTrue, reason: 'chapter $i');
              expect(find.text(chapters[i].caption), findsOneWidget);
              // The long caption scrolls rather than spilling.
              final scroll = find.byKey(const Key('film_captions_only'));
              await tester.drag(scroll, const Offset(0, -600));
              await tester.pump();
              expect(tester.takeException(), isNull, reason: 'scrolled $i');
              if (i < chapters.length - 1) {
                await tester.drag(scroll, const Offset(0, 600));
                await tester.pump();
                await tester.ensureVisible(find.byKey(const Key('film_next')));
                await tester.tap(find.byKey(const Key('film_next')));
                await _swap(tester);
              }
            }
          });
        }
      }
    }

    testWidgets('reduce motion: each chapter shows its finished picture at '
        'once and holds it until Next', (tester) async {
      final chapters = await _chapters(tester);
      await _pumpPlayer(tester, reduceMotion: true);
      for (var i = 0; i < chapters.length; i++) {
        expect(find.byType(_sceneTypes[i]), findsOneWidget);
        await tester.pump(const Duration(seconds: 20));
        expect(find.text(chapters[i].title), findsOneWidget, reason: 'held');
        expect(tester.takeException(), isNull);
        if (i < chapters.length - 1) {
          await tester.tap(find.byKey(const Key('film_next')));
          await _swap(tester);
        }
      }
      // Back to the first chapter: its finished frame at once, the two
      // sightings already one row.
      for (var i = chapters.length - 1; i > 0; i--) {
        await tester.tap(find.byKey(const Key('film_back')));
        await _swap(tester);
      }
      expect(find.text(chapters[0].title), findsOneWidget);
      expect(find.text('2 sources', findRichText: true), findsOneWidget);
      expect(find.byKey(const Key('film_capture_row_email')), findsNothing);
    });

    testWidgets('screen reader: each chapter reads its title, caption and '
        'picture description', (tester) async {
      final handle = tester.ensureSemantics();
      final chapters = await _chapters(tester);
      await _pumpPlayer(tester, screenReader: true);
      for (var i = 0; i < chapters.length; i++) {
        expect(
          find.bySemanticsLabel(chapters[i].description),
          findsOneWidget,
          reason: 'chapter $i description',
        );
        expect(find.bySemanticsLabel(chapters[i].title), findsOneWidget);
        expect(find.bySemanticsLabel(chapters[i].caption), findsOneWidget);
        if (i < chapters.length - 1) {
          await tester.tap(find.byKey(const Key('film_next')));
          await _swap(tester);
        }
      }
      handle.dispose();
    });
  });
}
