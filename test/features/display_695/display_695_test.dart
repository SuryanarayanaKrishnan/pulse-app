import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/widgets.dart';

import '../../qa/harness.dart';
import 'support.dart';

/// #695: what the PR #645 screenshots showed cut or covered, although
/// nothing overflowed. Each check runs the real app with real fonts at the
/// size and text scale where it went wrong.

/// Runs [body] on [app], then restores Flutter's error hook, reports any
/// framework error (overflow, layout) and unmounts.
Future<void> _check(
  WidgetTester tester,
  QaApp app,
  Future<void> Function() body,
) async {
  try {
    try {
      await body();
    } finally {
      app.errors.uninstall();
    }
    expect(app.errors.drain(), isEmpty, reason: 'framework errors');
  } finally {
    await shutDown(tester);
  }
}

final _vertical = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

/// Rect of the floating quick button ("Say it" and its chevron).
Rect _fab(WidgetTester tester) => tester
    .getRect(find.byKey(const Key('quick_shortcut')))
    .expandToInclude(tester.getRect(find.byKey(const Key('quick_add'))));

void main() {
  setUp(pinClock);

  group('1 Activity day headers wrap at 2x instead of "Monday 21 D..."', () {
    for (final (name, size, home) in [
      ('320 pt, INR', const Size(320, 2000), HomeCurrency.inr),
      ('320 pt, AED', const Size(320, 2000), HomeCurrency.aed),
      ('390 pt, INR', const Size(390, 2000), HomeCurrency.inr),
    ]) {
      testWidgets(name, (tester) async {
        // A tall phone of the same width: every day is laid out at once,
        // and wrapping depends only on the width.
        final app = await launchActivity(
          tester,
          scale: 2,
          size: size,
          home: home,
        );
        await _check(tester, app, () async {
          final headers = find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_DayHeader',
          );
          expect(headers, findsNWidgets(4), reason: 'four days of payments');
          for (final h in headers.evaluate()) {
            final label = find.descendant(
              of: find.byWidget(h.widget),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Text && !('${w.key}'.contains('activity_day_total_')),
              ),
            );
            final p = paragraphOf(tester, label);
            final text = p.text.toPlainText();
            expect(
              isCut(p),
              isFalse,
              reason: '"$text" is cut short in its header',
            );
            expect(p.overflow, isNot(TextOverflow.ellipsis), reason: text);
            // Wrapped between words, never inside one ("Yesterda y").
            for (final m in RegExp(r'\S+').allMatches(text)) {
              final boxes = p.getBoxesForSelection(
                TextSelection(baseOffset: m.start, extentOffset: m.end),
              );
              expect(
                boxes.map((b) => b.top).toSet(),
                hasLength(1),
                reason: '"${m[0]}" is split across lines in "$text"',
              );
            }
            // The day's total reads whole, beside or under the date.
            final total = find.descendant(
              of: find.byWidget(h.widget),
              matching: find.byWidgetPredicate(
                (w) => w is Text && '${w.key}'.contains('activity_day_total_'),
              ),
            );
            expect(isCut(paragraphOf(tester, total)), isFalse);
            expect(tester.getRect(total).right, lessThanOrEqualTo(size.width));
          }
          // The long date and its total both show, without touching.
          final monday = find.text('Monday 21 December');
          expect(monday, findsOneWidget);
          final mondayTotal = find.byKey(
            const Key('activity_day_total_Monday 21 December'),
          );
          expect(
            tester.getRect(mondayTotal).overlaps(tester.getRect(monday)),
            isFalse,
          );
        });
      });
    }
  });

  group('2 Activity "Select" scales with the title', () {
    for (final size in [phone390, phone320]) {
      testWidgets('2x, ${size.width.toInt()} pt', (tester) async {
        final app = await launchActivity(tester, scale: 2, size: size);
        await _check(tester, app, () async {
          final bar = find.byType(AppBar);
          final title = paragraphOf(
            tester,
            find.descendant(of: bar, matching: find.text('Activity')),
          );
          final select = paragraphOf(
            tester,
            find.descendant(of: bar, matching: find.text('Select')),
          );
          expect(
            select.textScaler.scale(10),
            closeTo(title.textScaler.scale(10), 0.01),
            reason: '"Select" grows exactly as far as the title',
          );
          final selectRect = tester.getRect(
            find.descendant(of: bar, matching: find.text('Select')),
          );
          final titleRect = tester.getRect(
            find.descendant(of: bar, matching: find.text('Activity')),
          );
          expect(isCut(select), isFalse);
          expect(selectRect.overlaps(titleRect), isFalse);
          expect(
            selectRect.right,
            lessThanOrEqualTo(size.width - Space.sm),
            reason: 'clear of the right edge, as at 1x',
          );
        });
      });
    }
  });

  group('3 Demo bar line is not capped once the button has its own row', () {
    for (final (size, scale) in [
      (phone390, 2.0),
      (phone320, 2.0),
      (phone390, 1.0),
      (phone320, 1.0),
    ]) {
      testWidgets('${size.width.toInt()} pt, ${scale}x', (tester) async {
        final app = await launchDemoWealth(tester, scale: scale, size: size);
        await _check(tester, app, () async {
          final line = find.byKey(const Key('demo_bar_line'));
          expect(line, findsOneWidget);
          final p = paragraphOf(tester, line);
          expect(
            isCut(p),
            isFalse,
            reason: '"${p.text.toPlainText()}" is cut short',
          );
          final start = tester.getRect(find.byKey(const Key('demo_start')));
          expect(
            start.right,
            lessThanOrEqualTo(size.width),
            reason: 'the way out stays on screen',
          );
        });
      });
    }
  });

  group('4 Setup salary hint wraps at 2x', () {
    for (final size in [phone390, phone320]) {
      testWidgets('2x, ${size.width.toInt()} pt', (tester) async {
        final app = await launchSetupMoney(tester, scale: 2, size: size);
        await _check(tester, app, () async {
          for (final hint in [
            'After deductions, as it lands',
            'Roughly is fine',
          ]) {
            await tester.scrollUntilVisible(
              find.text(hint),
              200,
              scrollable: _vertical,
            );
            final p = paragraphOf(tester, find.text(hint));
            expect(isCut(p), isFalse, reason: '"$hint" is cut short');
          }
        });
      });
    }
  });

  group('4b Setup "Save and build my budget" reads whole at 2x', () {
    // Seen while checking item 4 at 320 pt: the waiting button's label was
    // cut to "Save and build my bu..." at two lines.
    for (final (size, dark) in [(phone320, false), (phone320, true)]) {
      testWidgets('2x, ${size.width.toInt()} pt, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final app = await launchSetupMoney(
          tester,
          scale: 2,
          size: size,
          dark: dark,
        );
        await _check(tester, app, () async {
          final save = find.byKey(const Key('setup-money-save'));
          final p = paragraphOf(
            tester,
            find.descendant(
              of: save,
              matching: find.text('Save and build my budget'),
            ),
          );
          expect(isCut(p), isFalse, reason: 'the label reads in full');
          expect(tester.getRect(save).right, lessThanOrEqualTo(size.width));
        });
      });
    }
  });

  group('5 Empty Wealth: "Add to Wealth" clear of the "Say it" button', () {
    for (final dark in [false, true]) {
      testWidgets(
        'first view, 390 pt, 1x, intro card showing, ${dark ? 'dark' : 'light'}',
        (tester) async {
          final app = await launchWealthIntro(tester, dark: dark);
          await _check(tester, app, () async {
            expect(find.byKey(const Key('wealth_intro')), findsOneWidget);
            final add = find.ancestor(
              of: find.text('Add to Wealth'),
              matching: find.byType(PrimaryButton),
            );
            final button = tester.getRect(add);
            final fab = _fab(tester);
            expect(
              button.overlaps(fab),
              isFalse,
              reason: 'button $button under the floating button $fab',
            );
            expect(
              button.bottom,
              lessThanOrEqualTo(fab.top - Space.sm),
              reason: 'a visible gap above the floating button',
            );
          });
        },
      );
    }
    for (final (size, scale) in [(phone320, 2.0), (phone390, 2.0)]) {
      testWidgets(
        'scrolled to the end, ${size.width.toInt()} pt, ${scale}x: the button '
        'and the last row sit above the floating button',
        (tester) async {
          final app = await launchWealthIntro(tester, scale: scale, size: size);
          await _check(tester, app, () async {
            final pos = tester.state<ScrollableState>(_vertical).position;
            // Bring the button up into the lower part of the screen, the
            // way a thumb would, then to the very end.
            await tester.scrollUntilVisible(
              find.text('Add to Wealth'),
              150,
              scrollable: _vertical,
            );
            await app.settle(4);
            pos.jumpTo(pos.maxScrollExtent);
            await app.settle(12);
            final fab = _fab(tester);
            final add = find.ancestor(
              of: find.text('Add to Wealth'),
              matching: find.byType(PrimaryButton),
            );
            if (add.evaluate().isNotEmpty) {
              expect(tester.getRect(add).overlaps(fab), isFalse);
            }
            // The lowest thing in the list ends above the floating button.
            final viewport = tester.getRect(_vertical);
            var lowest = 0.0;
            for (final e
                in find
                    .descendant(of: _vertical, matching: find.byType(RichText))
                    .evaluate()) {
              final r = tester.getRect(find.byWidget(e.widget));
              if (r.top < viewport.bottom && r.bottom > lowest) {
                lowest = r.bottom;
              }
            }
            expect(
              lowest,
              lessThanOrEqualTo(fab.top),
              reason: 'the end of the list scrolls clear of the button',
            );
          });
        },
      );
    }
  });

  group('6 Intro card: one gap above the hero, same side margins', () {
    for (final (scale, dark) in [(1.0, false), (2.0, true)]) {
      testWidgets('${scale}x ${dark ? 'dark' : 'light'}', (tester) async {
        final app = await launchWealthIntro(tester, scale: scale, dark: dark);
        await _check(tester, app, () async {
          final intro = tester.getRect(find.byKey(const Key('wealth_intro')));
          // The card itself, inside the hero's side margin.
          final hero = tester.getRect(
            find
                .descendant(
                  of: find.byKey(const Key('wealth_hero')),
                  matching: find.byType(Container),
                )
                .first,
          );
          expect(intro.left, hero.left, reason: 'left edges line up');
          expect(intro.right, hero.right, reason: 'right edges line up');
          expect(
            hero.top - intro.bottom,
            Space.md,
            reason: 'one spacing token between the intro card and the hero',
          );
        });
      });
    }
  });

  group('7 Disabled primary button reads at 4.5:1 or more', () {
    for (final dark in [true, false]) {
      testWidgets('Save and build my budget, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final app = await launchSetupMoney(tester, dark: dark);
        await _check(tester, app, () async {
          final save = find.byKey(const Key('setup-money-save'));
          expect(
            tester.widget<PrimaryButton>(save).onPressed,
            isNull,
            reason: 'nothing filled in yet: the button waits',
          );
          final page = Theme.of(tester.element(save)).scaffoldBackgroundColor;
          final opacity = tester
              .widget<AnimatedOpacity>(
                find.descendant(
                  of: save,
                  matching: find.byType(AnimatedOpacity),
                ),
              )
              .opacity;
          final box = tester.widget<Container>(
            find.descendant(of: save, matching: find.byType(Container)).first,
          );
          final fill = (box.decoration! as BoxDecoration).color!;
          final label = paragraphOf(
            tester,
            find.descendant(
              of: save,
              matching: find.text('Save and build my budget'),
            ),
          );
          final ink = label.text.style!.color!;
          // What the eye sees: each colour faded by the button's opacity
          // over what is behind it.
          final seenFill = Color.alphaBlend(
            fill.withValues(alpha: fill.a * opacity),
            page,
          );
          final seenInk = Color.alphaBlend(
            ink.withValues(alpha: ink.a * opacity),
            seenFill,
          );
          expect(
            contrast(seenInk, seenFill),
            greaterThanOrEqualTo(4.5),
            reason: 'label on the disabled button',
          );
        });
      });
    }
  });

  group('8 A wrapped button label keeps its icon by the first word', () {
    for (final (size, scale) in [
      (phone320, 2.0),
      (phone390, 2.0),
      (phone320, 1.0),
    ]) {
      testWidgets('Add a policy, ${size.width.toInt()} pt, ${scale}x', (
        tester,
      ) async {
        final app = await launchInsuranceEmpty(
          tester,
          scale: scale,
          size: size,
        );
        await _check(tester, app, () async {
          final button = find.byKey(const Key('insurance-empty-add'));
          final icon = tester.getRect(
            find.descendant(
              of: button,
              matching: find.byIcon(Icons.add_rounded),
            ),
          );
          final rich = find.descendant(
            of: button,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is RichText &&
                  w.text.toPlainText().contains('Add a policy'),
            ),
          );
          final p = paragraphOf(tester, rich);
          expect(isCut(p), isFalse, reason: 'the label reads in full');
          final at = p.text.toPlainText().indexOf('Add');
          final box = p
              .getBoxesForSelection(
                TextSelection(baseOffset: at, extentOffset: at + 3),
              )
              .first;
          final word = Rect.fromPoints(
            p.localToGlobal(Offset(box.left, box.top)),
            p.localToGlobal(Offset(box.right, box.bottom)),
          );
          expect(
            icon.center.dy,
            inInclusiveRange(word.top, word.bottom),
            reason: 'icon $icon level with the first word $word',
          );
          final gap = word.left - icon.right;
          expect(
            gap,
            inInclusiveRange(0, Space.sm * scale + 4),
            reason: 'icon right before the first word (gap $gap)',
          );
        });
      });
    }
  });
}
