// The Pulse Plus film (#675): built from the paid features this build has,
// ending on what stays free, with the tier's name in one constant and no
// price anywhere.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/entitlement/tier_copy.dart';
import 'package:pulse/features/film/film_chapter.dart';
import 'package:pulse/features/film/film_player.dart';
import 'package:pulse/features/film/plus_film.dart';

import 'demo_film.dart';

/// The paid features on this branch before the Gmail split (#576).
const _today = {'nicheIntel', 'aiSummaries', 'assistant'};

/// The values the Gmail split (#576) adds to [PlusFeature].
const _gmailSplit = {
  'mailFullHistory',
  'mailAnySender',
  'mailStatements',
  'secondMailbox',
  'mailReminders',
};

/// A price, or any amount of money: the Plus film shows none.
final _money = RegExp(
  r'\b(AED|INR|Rs\.?|USD|EUR|GBP|Dhs?)\s?\d|[₹$€£]\s?\d|\d\s?(AED|INR|Dhs?)\b|'
  r'/\s?(mo|month|yr|year)\b|\b(per|a)\s(month|year)\b|free trial|'
  r'\bprice|\bbuy\b|subscribe',
  caseSensitive: false,
);

void _phone(WidgetTester tester, {Size size = const Size(393, 852)}) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Every string a widget on screen draws.
Iterable<String> _shownText(WidgetTester tester) sync* {
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    final s = w.data ?? w.textSpan?.toPlainText();
    if (s != null) yield s;
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    yield w.text.toPlainText();
  }
}

void main() {
  group('tier name', () {
    test('lives in one constant, with its short form derived', () {
      expect(kPaidTierName, 'Pulse Plus');
      expect(kPaidTierShortName, 'Plus');
      expect(kPaidTierName.endsWith(kPaidTierShortName), isTrue);
    });

    test('the short always-free list matches the full one', () {
      expect(kAlwaysFreeShort, hasLength(kAlwaysFree.length));
    });
  });

  group('chapters follow the features that exist', () {
    test('before the Gmail split: Ask Pulse, card intel, then free', () {
      final ids = [for (final e in plusFilmEntriesFor(_today)) e.id];
      expect(ids, ['plus_ask', 'plus_card_intel', plusStayFreeChapterId]);
    });

    test('with the Gmail split every email chapter appears, in order', () {
      final ids = [
        for (final e in plusFilmEntriesFor({..._today, ..._gmailSplit})) e.id,
      ];
      expect(ids, [
        'plus_mail_history',
        'plus_any_sender',
        'plus_statements',
        'plus_second_mailbox',
        'plus_reminders',
        'plus_ask',
        'plus_card_intel',
        plusStayFreeChapterId,
      ]);
    });

    test('one missing value hides only its own chapter', () {
      final some = {..._today, ..._gmailSplit}..remove('mailStatements');
      final ids = [for (final e in plusFilmEntriesFor(some)) e.id];
      expect(ids, isNot(contains('plus_statements')));
      expect(ids, contains('plus_any_sender'));
    });

    test('by default it reads the PlusFeature enum of this build', () {
      final names = {for (final f in PlusFeature.values) f.name};
      expect(availablePlusFeatures, names);
      expect(
        [for (final e in plusFilmEntriesFor()) e.id],
        [for (final e in plusFilmEntriesFor(names)) e.id],
      );
      // Nothing advertises a feature this build does not have.
      for (final e in plusFilmEntriesFor()) {
        expect(names.containsAll(e.features), isTrue, reason: e.id);
      }
      if (!names.contains('mailFullHistory')) {
        expect(
          plusFilmEntriesFor().where((e) => e.id.startsWith('plus_mail')),
          isEmpty,
        );
      }
    });

    test('every chapter names real or #576 feature values (no typos)', () {
      final known = {...availablePlusFeatures, ..._gmailSplit};
      for (final e in plusFilmEntries) {
        expect(known.containsAll(e.features), isTrue, reason: e.id);
      }
    });

    test('every paid feature is explained, or left out on purpose', () {
      final explained = {for (final e in plusFilmEntries) ...e.features};
      for (final f in PlusFeature.values) {
        expect(
          explained.contains(f.name) ||
              plusFeaturesWithoutChapter.contains(f.name),
          isTrue,
          reason:
              '${f.name} needs a chapter in plus_film.dart, or a reason in '
              'plusFeaturesWithoutChapter',
        );
      }
    });

    test('the film always ends on what stays free', () {
      for (final have in [
        <String>{},
        _today,
        {..._today, ..._gmailSplit},
      ]) {
        final last = plusFilmEntriesFor(have).last;
        expect(last.id, plusStayFreeChapterId);
        expect(
          last.caption,
          'Budgeting, cards and everyday card advice stay free.',
        );
      }
    });

    test('about 40 seconds with every feature, 5 seconds a chapter', () {
      final all = plusFilmEntriesFor({..._today, ..._gmailSplit});
      final chapters = [for (final e in all) e.toChapter()];
      final total = chapters.fold(Duration.zero, (a, c) => a + c.duration);
      expect(total, const Duration(seconds: 40));
    });
  });

  group('the intro film closing chapter', () {
    testWidgets('names what this build has, with no link unless asked', (
      tester,
    ) async {
      late FilmChapter more;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            more = morePlusChapter(context, available: _today);
            return const SizedBox();
          },
        ),
      );
      expect(more.id, morePlusChapterId);
      expect(more.title, 'More with Pulse Plus');
      expect(more.caption, 'Ask Pulse and card intel.');
      expect(more.duration, const Duration(seconds: 6));
      expect(more.action, isNull);
    });

    testWidgets('with the Gmail split it reads as the issue wrote it', (
      tester,
    ) async {
      late FilmChapter more;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            more = morePlusChapter(
              context,
              available: {..._today, ..._gmailSplit},
              onSeePlus: (_) {},
            );
            return const SizedBox();
          },
        ),
      );
      expect(
        more.caption,
        'Your full email history, receipts from any shop, statements from '
        'email, and Ask Pulse.',
      );
      expect(more.action!.label, 'See what Plus adds');
    });

    testWidgets('free and Plus side by side; the link opens, no buy button', (
      tester,
    ) async {
      _phone(tester);
      var opened = 0;
      await tester.pumpWidget(
        filmHost(
          Builder(
            builder: (context) => FilmPlayer(
              chapters: [morePlusChapter(context, onSeePlus: (_) => opened++)],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Free'), findsOneWidget);
      expect(find.text('Plus'), findsOneWidget);
      expect(find.text(kAlwaysFreeShort.first), findsOneWidget);
      expect(find.text('Ask Pulse'), findsOneWidget);
      for (final s in _shownText(tester)) {
        expect(_money.hasMatch(s), isFalse, reason: s);
      }
      final link = find.byKey(const Key('film_see_plus'));
      expect(link, findsOneWidget);
      expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
      await tester.tap(link);
      await tester.pump();
      expect(opened, 1);
    });

    testWidgets('a screen reader reaches the link after the caption', (
      tester,
    ) async {
      _phone(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        filmHost(
          Builder(
            builder: (context) => FilmPlayer(
              chapters: [morePlusChapter(context, onSeePlus: (_) {})],
            ),
          ),
          screenReader: true,
        ),
      );
      await tester.pump();
      expect(
        tester.getSemantics(find.byKey(const Key('film_see_plus'))),
        matchesSemantics(
          label: 'See what Plus adds',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });
  });

  group('plays cleanly everywhere', () {
    for (final mode in ThemeMode.values.where((m) => m != ThemeMode.system)) {
      for (final scale in [1.0, 2.0, 3.0]) {
        for (final reduce in [false, true]) {
          testWidgets('every chapter, ${mode.name}, text ${scale}x, '
              'reduce motion $reduce', (tester) async {
            _phone(tester);
            late List<FilmChapter> chapters;
            await tester.pumpWidget(
              filmHost(
                Builder(
                  builder: (context) {
                    chapters = [
                      ...plusChapters(
                        context,
                        available: {..._today, ..._gmailSplit},
                      ),
                      morePlusChapter(context, onSeePlus: (_) {}),
                    ];
                    return FilmPlayer(chapters: chapters);
                  },
                ),
                mode: mode,
                textScale: scale,
                reduceMotion: reduce,
              ),
            );
            for (var i = 0; i < chapters.length; i++) {
              // Mid-chapter, then its finished frame.
              await tester.pump(const Duration(milliseconds: 1500));
              expect(tester.takeException(), isNull, reason: chapters[i].id);
              expect(find.text(chapters[i].title), findsOneWidget);
              for (final s in _shownText(tester)) {
                expect(_money.hasMatch(s), isFalse, reason: s);
              }
              if (reduce) {
                await tester.tap(find.byKey(const Key('film_next')));
              } else {
                await tester.pump(chapters[i].duration);
              }
              await tester.pump(const Duration(milliseconds: 16));
              await tester.pump(const Duration(milliseconds: 300));
              expect(tester.takeException(), isNull, reason: chapters[i].id);
            }
          });
        }
      }
    }

    testWidgets('a small phone fits every picture', (tester) async {
      _phone(tester, size: const Size(320, 568));
      late List<FilmChapter> chapters;
      await tester.pumpWidget(
        filmHost(
          Builder(
            builder: (context) {
              chapters = plusChapters(
                context,
                available: {..._today, ..._gmailSplit},
              );
              return FilmPlayer(chapters: chapters);
            },
          ),
          reduceMotion: true,
        ),
      );
      for (var i = 0; i < chapters.length; i++) {
        await tester.pump();
        expect(tester.takeException(), isNull, reason: chapters[i].id);
        await tester.tap(find.byKey(const Key('film_next')));
        await tester.pump();
      }
    });

    test('every chapter describes its picture for screen readers', () {
      for (final e in plusFilmEntries) {
        expect(e.description.length, greaterThan(40), reason: e.id);
        expect(e.description, isNot(contains(e.title)), reason: e.id);
      }
    });
  });
}
