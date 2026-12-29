// The five intro film scenes (#673, #674), each on its own: the finished
// frame shows the right figures and words, in light and dark, in every mood;
// everything has landed well before the chapter ends, so the frame a
// reduced-motion viewer sees is the one the film rests on; and at no moment
// of a chapter do two visible pieces of text sit on each other, does text
// on a card face lose its contrast, or does anything leave the stage.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/forest_card.dart';
import 'package:pulse/features/film/film_kit.dart';
import 'package:pulse/features/film/scenes/capture_scene.dart';
import 'package:pulse/features/film/scenes/cards_scene.dart';
import 'package:pulse/features/film/scenes/film_demo.dart';
import 'package:pulse/features/film/scenes/pocket_scene.dart';
import 'package:pulse/features/film/scenes/privacy_scene.dart';
import 'package:pulse/features/film/scenes/right_card_scene.dart';
import 'package:pulse/features/home/home_pocket.dart';

import '../qa/harness.dart' show loadRealFonts;

typedef _Scene = Widget Function(Animation<double> progress, bool settled);

final _scenes = <String, _Scene>{
  'capture': (p, s) => CaptureScene(progress: p, settled: s),
  'cards': (p, s) => CardsScene(progress: p, settled: s),
  'pocket': (p, s) => PocketScene(progress: p, settled: s),
  'right card': (p, s) => RightCardScene(progress: p, settled: s),
  'privacy': (p, s) => PrivacyScene(progress: p, settled: s),
};

// One theme object per mood: a fresh ThemeData on every pump would start
// the app's AnimatedTheme.
final _themes = <PulseColors, ThemeData>{};
ThemeData _theme(PulseColors c) => _themes[c] ??= PulseTheme.build(c);

const _palettes = {
  'sage light': PulseColors.sageLight,
  'sage dark': PulseColors.sageDark,
  'stone light': PulseColors.stoneLight,
  'stone dark': PulseColors.stoneDark,
};

/// Opacity this element is painted with: the product of every Opacity above.
double _opacity(Element e) {
  var o = 1.0;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity) o *= w.opacity;
    return true;
  });
  return o;
}

bool _inside<T>(Element e) {
  var found = false;
  e.visitAncestorElements((a) {
    if (a.widget is T) found = true;
    return !found;
  });
  return found;
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Every piece of text that can be seen now, with where it is painted.
/// Icons are drawn as text too; they are pictures, and may sit on each
/// other by design (a lock badge on a phone), so they are left out.
List<(String, Rect, Element)> _visibleText(WidgetTester tester) => [
  for (final e in find.byType(RichText).evaluate())
    if (_opacity(e) > 0.05 && !_inside<Icon>(e))
      (
        (e.widget as RichText).text.toPlainText(),
        tester.getRect(find.byElementPredicate((x) => x == e)),
        e,
      ),
];

/// Texts drawn fully opaque: what the finished frame reads.
Set<String> _landedText(WidgetTester tester) => {
  for (final (text, _, e) in _visibleText(tester))
    if (_opacity(e) > 0.99) text,
};

Future<void> _fonts(WidgetTester tester) async {
  await tester.runAsync(loadRealFonts);
  PulseTheme.useGoogleFonts = false;
  PulseTheme.testFontFamily = 'PulseInter';
  addTearDown(() => PulseTheme.testFontFamily = null);
}

/// Pumps [scene] on a phone at [t], or settled when [t] is null.
Future<ValueNotifier<double>> _pump(
  WidgetTester tester,
  _Scene scene, {
  PulseColors colors = PulseColors.sageLight,
  double? t,
}) async {
  tester.view.physicalSize = const Size(393, 852) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final progress = ValueNotifier<double>(t ?? 1);
  addTearDown(progress.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: _theme(colors),
      home: Scaffold(
        body: Center(child: scene(_NotifierAnimation(progress), t == null)),
      ),
    ),
  );
  await tester.pump();
  return progress;
}

/// A [ValueNotifier] seen as the chapter's progress.
class _NotifierAnimation extends Animation<double>
    with AnimationLocalListenersMixin, AnimationLocalStatusListenersMixin {
  _NotifierAnimation(this._n) {
    _n.addListener(notifyListeners);
  }
  final ValueNotifier<double> _n;
  @override
  double get value => _n.value;
  @override
  AnimationStatus get status => AnimationStatus.forward;
  @override
  void didRegisterListener() {}
  @override
  void didUnregisterListener() {}
}

Finder _text(String s) => find.text(s, findRichText: true);

void main() {
  setUpAll(() => PulseTheme.useGoogleFonts = false);

  group('finished frames', () {
    for (final mode in ['light', 'dark']) {
      final colors = mode == 'light'
          ? PulseColors.sageLight
          : PulseColors.sageDark;

      testWidgets('capture ($mode): four sources, one row seen twice', (
        tester,
      ) async {
        await _pump(tester, _scenes['capture']!, colors: colors);
        for (final s in ['Bank SMS', 'Email', 'Wallet', 'Statement']) {
          expect(_text(s), findsOneWidget, reason: s);
        }
        expect(_text('Supermarket'), findsOneWidget);
        expect(_text('Groceries · SMS + Email'), findsOneWidget);
        expect(_text('−214.50'), findsOneWidget);
        expect(_text('2 sources'), findsOneWidget);
        expect(_text('Taxi'), findsOneWidget);
        expect(_text('Transport · Wallet'), findsOneWidget);
        expect(_text('−38'), findsOneWidget);
        expect(_text('Salary'), findsOneWidget);
        expect(_text('Income · Statement'), findsOneWidget);
        expect(_text('+22,000'), findsOneWidget);
        // The email's copy of the supermarket payment is gone: merged.
        expect(find.byKey(const Key('film_capture_row_email')), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('cards ($mode): owed, due and cashback, card by card', (
        tester,
      ) async {
        await _pump(tester, _scenes['cards']!, colors: colors);
        expect(find.byType(FilmMiniCard), findsNWidgets(3));
        for (final (name, last4, owed, of, due, back) in [
          (
            'Cashback card',
            '4821',
            'AED 3,190',
            '25,000',
            'Due in 3 days',
            '+AED 42.80 cashback',
          ),
          (
            'Rewards card',
            '1093',
            'AED 1,240',
            '15,000',
            'Due in 11 days',
            '+AED 16.50 cashback',
          ),
          (
            'Pay-later card',
            '7710',
            'AED 640',
            '5,000',
            'Due in 18 days',
            '+AED 6.40 cashback',
          ),
        ]) {
          expect(_text(name), findsOneWidget, reason: name);
          expect(_text('•••• $last4'), findsOneWidget, reason: last4);
          expect(_text('$owed of $of'), findsOneWidget, reason: owed);
          expect(_text(due), findsOneWidget, reason: due);
          expect(_text(back), findsOneWidget, reason: back);
        }
        // Each card ends in its own row, upright, beside its facts.
        for (var i = 0; i < 3; i++) {
          final face = tester.getRect(find.byType(FilmMiniCard).at(2 - i));
          final facts = tester.getRect(find.byKey(Key('film_cards_row_$i')));
          expect(face.right, lessThan(facts.left), reason: 'row $i');
          expect(face.center.dy, closeTo(facts.center.dy, 1), reason: '$i');
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('pocket ($mode): the real HomePocket, AED 615 a day', (
        tester,
      ) async {
        await _pump(tester, _scenes['pocket']!, colors: colors);
        expect(find.byType(HomePocket), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(HomePocket),
            matching: find.byType(ForestCard),
          ),
          findsOneWidget,
        );
        final amount = tester.widget<SplitAmount>(
          find.byKey(const Key('film_pocket_amount')),
        );
        expect(amount.value, 615);
        expect(_text('Safe pace per day'), findsOneWidget);
        expect(
          _text('AED 8,610 free until payday (14\u00A0days), after'),
          findsOneWidget,
        );
        for (final (label, value) in [
          ('Bills', 'AED 760'),
          ('Card dues', 'AED 4,430'),
          ('Goals', 'AED 1,000'),
        ]) {
          expect(_text(label), findsOneWidget, reason: label);
          expect(_text(value), findsOneWidget, reason: value);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('right card ($mode): best card, its earn, its bill', (
        tester,
      ) async {
        await _pump(tester, _scenes['right card']!, colors: colors);
        expect(_text('Supermarket · AED 186'), findsOneWidget);
        expect(_text('Pay with Cashback card ••4821'), findsOneWidget);
        expect(_text('Cashback card'), findsOneWidget);
        expect(_text('+AED 9.30'), findsOneWidget);
        expect(_text('AED 1.86'), findsOneWidget);
        expect(_text('Cashback card bill due in 3 days'), findsOneWidget);
        expect(_text('AED 3,190 · ••4821'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('privacy ($mode): what stays, and what leaves when on', (
        tester,
      ) async {
        await _pump(tester, _scenes['privacy']!, colors: colors);
        for (final f in privacyFacts) {
          expect(_text(f.title), findsOneWidget, reason: f.title);
          expect(_text(f.detail), findsOneWidget, reason: f.detail);
        }
        // A tick beside each line about what stays, none beside the cloud.
        expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the story as it plays', () {
    testWidgets('capture: the bank text and the email of one payment show '
        'as two rows, then merge into one marked 2 sources', (tester) async {
      final t = await _pump(tester, _scenes['capture']!, t: .41);
      expect(_landedText(tester), containsAll(['Groceries · from SMS']));
      expect(_landedText(tester), contains('Groceries · from Email'));
      expect(_text('Supermarket'), findsNWidgets(2));
      expect(_landedText(tester), isNot(contains('2 sources')));
      // Nothing from Wallet or the statement yet.
      expect(_landedText(tester), isNot(contains('Taxi')));

      t.value = .6;
      await tester.pump();
      expect(find.byKey(const Key('film_capture_row_email')), findsNothing);
      expect(
        _landedText(tester),
        containsAll(['Groceries · SMS + Email', '2 sources']),
      );
    });

    testWidgets('pocket: starts on the whole balance a day, then bills, card '
        'dues and goals come off in turn', (tester) async {
      final t = await _pump(tester, _scenes['pocket']!, t: 0);
      SplitAmount amount() => tester.widget<SplitAmount>(
        find.byKey(const Key('film_pocket_amount')),
      );
      expect(amount().value, (filmBalance / filmDaysLeft).round());
      var last = amount().value;
      for (final (_, end) in PocketScene.takes) {
        t.value = end;
        await tester.pump();
        expect(amount().value, lessThan(last));
        last = amount().value;
      }
      expect(last, 615);
    });

    for (final MapEntry(key: name, value: scene) in _scenes.entries) {
      testWidgets('$name: everything has landed by 86% of the chapter, '
          'so the film rests on the reduced-motion frame', (tester) async {
        await _pump(tester, scene);
        final settled = _landedText(tester);
        final t = await _pump(tester, scene, t: .86);
        expect(_landedText(tester), settled);
        t.value = 1;
        await tester.pump();
        expect(_landedText(tester), settled);
        expect(tester.hasRunningAnimations, isFalse);
      });
    }

    testWidgets('settled scenes do not listen to the clock', (tester) async {
      for (final scene in _scenes.values) {
        final t = await _pump(tester, scene);
        final before = _landedText(tester);
        t.value = 0;
        await tester.pump();
        expect(_landedText(tester), before);
      }
    });
  });

  group('every moment of every chapter', () {
    for (final MapEntry(key: name, value: scene) in _scenes.entries) {
      for (final MapEntry(key: palette, value: colors) in _palettes.entries) {
        testWidgets('$name ($palette): no text overlaps, card text reads, '
            'nothing leaves the stage', (tester) async {
          await _fonts(tester);
          final t = await _pump(tester, scene, colors: colors, t: 0);
          final stageBox = find.descendant(
            of: find.byType(FilmStage),
            matching: find.byType(SizedBox),
          );
          for (var i = 0; i <= 100; i++) {
            t.value = i / 100;
            await tester.pump();
            expect(tester.takeException(), isNull, reason: 't=${t.value}');
            final stage = tester.getRect(stageBox.first).inflate(.5);
            final texts = _visibleText(tester);
            for (var a = 0; a < texts.length; a++) {
              final ra = texts[a].$2;
              expect(
                stage.contains(ra.topLeft) && stage.contains(ra.bottomRight),
                isTrue,
                reason: 'at t=${t.value} "${texts[a].$1}" $ra leaves $stage',
              );
              for (var b = a + 1; b < texts.length; b++) {
                // Card faces in the fanning stack cover one another, as
                // real cards do: the one below is hidden, not overdrawn.
                if (_inside<FilmMiniCard>(texts[a].$3) &&
                    _inside<FilmMiniCard>(texts[b].$3)) {
                  continue;
                }
                final overlap = ra.deflate(1).intersect(texts[b].$2.deflate(1));
                expect(
                  overlap.width > 0 && overlap.height > 0,
                  isFalse,
                  reason:
                      'at t=${t.value}: "${texts[a].$1}" $ra overlaps '
                      '"${texts[b].$1}" ${texts[b].$2}',
                );
              }
            }
            // Opaque text on a card face or the forest card: every colour
            // of the face behind it gives at least 4.5:1.
            for (final (label, _, e) in texts) {
              // The colour of each run of words, as drawn.
              final colors = <Color>[];
              void collect(InlineSpan span, Color? inherited) {
                final color = span.style?.color ?? inherited;
                if (span is TextSpan) {
                  if ((span.text ?? '').trim().isNotEmpty && color != null) {
                    colors.add(color);
                  }
                  for (final child in span.children ?? const <InlineSpan>[]) {
                    collect(child, color);
                  }
                }
              }

              collect((e.widget as RichText).text, null);
              final opaque = [
                for (final c in colors)
                  if (c.a >= 0.99) c,
              ];
              if (opaque.isEmpty) continue;
              e.visitAncestorElements((a) {
                final w = a.widget;
                final deco = w is Container
                    ? w.decoration
                    : w is DecoratedBox
                    ? w.decoration
                    : null;
                if (deco is BoxDecoration && deco.gradient is LinearGradient) {
                  for (final bg in (deco.gradient! as LinearGradient).colors) {
                    for (final color in opaque) {
                      expect(
                        _contrast(color, bg),
                        greaterThanOrEqualTo(4.5),
                        reason: '"$label" at t=${t.value} is hard to read',
                      );
                    }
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
  });
}
