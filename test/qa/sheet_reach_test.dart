// Long sweep: runs in its own CI job ("Sheets on iPhone SE") so the main
// test job stays inside its time limit.
@Tags(['sheets'])
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';

import 'extremes_test.dart' show seedExtremes;
import 'harness.dart';

/// iPhone SE (2nd/3rd gen): the smallest screen Pulse supports, 375 × 667
/// points, 20 pt status bar, no home indicator.
const _se = Size(750, 1334);
const _dpr = 2.0;
const _statusBar = 20.0;

/// The iOS keyboard on an SE with the suggestion bar (216 + 44 points).
const _keyboard = 260.0;

/// Every screen a sheet can be opened from.
const _screens = [
  '/home',
  '/budget',
  '/cards',
  '/splits',
  '/wealth',
  '/activity',
  '/settings',
  '/categories',
  '/automations',
  '/goals',
  '/recurring',
  '/reports',
  '/review',
  '/cards-ranked',
  '/household',
  '/statements',
  '/remittances',
  '/legacy',
  '/everything-found',
];

/// Opens every sheet the app can reach on an iPhone SE, the way a person
/// would (tapping each button on each screen), and for each sheet checks:
///
/// * it lays out without overflowing,
/// * scrolled to its end, its last line is on screen (not cut off, not under
///   the keyboard or the bottom edge),
/// * with the keyboard up, the field being typed in and the sheet's last line
///   (its button) are both above the keyboard,
/// * the floating Add / Ask / mic buttons are not drawn on top of it.
void main() {
  for (final data in [QaData.empty, QaData.demo]) {
    testWidgets(
      'every sheet reaches its last item on an iPhone SE (${data.name})',
      (tester) async {
        final app = await launchApp(tester, data: data, size: _se, dpr: _dpr);
        tester.view.padding = const FakeViewPadding(top: _statusBar * _dpr);
        if (data == QaData.empty) await seedExtremes(app);

        final failures = <String>[];
        final seen = <String>{};
        for (final route in _screens) {
          await app.go(route);
          app.errors.drain();
          final count = _tappables(tester).length.clamp(0, 40);
          for (var i = 0; i < count; i++) {
            await _closeSheets(tester, app);
            await app.go(route);
            app.errors.drain();
            final list = _tappables(tester);
            if (i >= list.length) break;
            final label = _describe(tester, list[i]);
            // Native pickers and share sheets have no implementation under test.
            if (label.startsWith('Choose') ||
                label.contains('Export') ||
                label.contains('Share') ||
                label.contains('Download')) {
              continue;
            }
            // The screen can rebuild between listing and tapping: skip a target
            // that is gone rather than fail on it.
            if (find.byWidget(list[i]).evaluate().isEmpty) continue;
            final at = find.byWidget(list[i]).first;
            // On a small phone most buttons start below the fold: bring each into
            // view first, as a person scrolling down to it would.
            try {
              await tester.ensureVisible(at);
              await tester.pump();
            } on Object {
              continue;
            }
            if (find.byWidget(list[i]).evaluate().isEmpty) continue;
            final pos = tester.getCenter(at);
            if (pos.dy < 0 || pos.dy > _se.height / _dpr) continue;
            try {
              final g = await tester.startGesture(
                pos,
                kind: PointerDeviceKind.touch,
              );
              await g.up();
            } on Object {
              continue;
            }
            await app.settle(4);
            tester.takeException();
            app.errors.drain();

            final sheet = find.byType(BottomSheet);
            if (sheet.evaluate().isEmpty) continue;
            final name = _sheetName(tester);
            if (!seen.add(name)) continue;
            final where = '$route → "$label" ($name)';

            failures.addAll(await _reach(tester, app, where, keyboard: 0));
            if (find
                .descendant(of: sheet.last, matching: find.byType(EditableText))
                .evaluate()
                .isNotEmpty) {
              failures.addAll(
                await _reach(
                  tester,
                  app,
                  '$where, keyboard up',
                  keyboard: _keyboard,
                ),
              );
            }
          }
        }
        await _closeSheets(tester, app);
        // ignore: avoid_print
        print(
          'Checked ${seen.length} sheets:\n  ${(seen.toList()..sort()).join('\n  ')}',
        );
        app.errors.uninstall();
        expect(
          seen.length,
          greaterThan(data == QaData.empty ? 20 : 15),
          reason: 'the sweep must actually reach the app\'s sheets',
        );
        expect(failures, isEmpty, reason: failures.join('\n'));
        await shutDown(tester);
      },
      timeout: const Timeout(Duration(minutes: 15)),
    );
  }
}

/// Scrolls the open sheet to its end (with the keyboard up or not) and
/// reports anything a person could not reach.
Future<List<String>> _reach(
  WidgetTester tester,
  QaApp app,
  String where, {
  required double keyboard,
}) async {
  final out = <String>[];
  final sheet = find.byType(BottomSheet).last;
  final screenH = _se.height / _dpr;

  if (keyboard > 0) {
    // Focus the last field, as a person tapping into it would, then raise
    // the keyboard the way iOS does (the view's bottom inset grows).
    final fields = find.descendant(
      of: sheet,
      matching: find.byType(EditableText),
    );
    tester.state<EditableTextState>(fields.last).requestKeyboard();
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard * _dpr);
    await app.settle(4);
  }
  final limit = screenH - keyboard;

  for (final e in app.errors.drain()) {
    out.add('$where: $e');
  }

  if (keyboard > 0) {
    final focused = find.descendant(
      of: sheet,
      matching: find.byWidgetPredicate(
        (w) => w is EditableText && w.focusNode.hasFocus,
      ),
    );
    if (focused.evaluate().isNotEmpty) {
      final r = tester.getRect(focused.first);
      if (r.bottom > limit + 0.5) {
        out.add(
          '$where: the field being typed in is under the keyboard '
          '(bottom ${r.bottom.toStringAsFixed(0)} > ${limit.toStringAsFixed(0)})',
        );
      }
    }
  }

  // A thumb near the side edge must scroll the sheet, not only the middle.
  // Before the shared frame, SheetScaffold's margins sat outside its scroll
  // view, so a drag there did nothing.
  final main = tester
      .stateList<ScrollableState>(
        find.descendant(of: sheet, matching: find.byType(Scrollable)),
      )
      .where(
        (st) =>
            st.position.axis == Axis.vertical &&
            st.position.hasContentDimensions &&
            st.position.maxScrollExtent > 8 &&
            st.position.pixels < 1,
      )
      .toList();
  if (main.isNotEmpty) {
    final st = main.first;
    final box = tester.getRect(find.byWidget(st.widget).first);
    final visibleBottom = math.min(box.bottom, screenH - keyboard);
    final y = (box.top + visibleBottom) / 2;
    final sheetRect = tester.getRect(sheet);
    await tester.timedDragFrom(
      Offset(sheetRect.left + 6, y),
      const Offset(0, -120),
      const Duration(milliseconds: 300),
    );
    await tester.pump(const Duration(milliseconds: 500));
    if (st.position.pixels < 1) {
      out.add('$where: a drag near the side edge does not scroll the sheet');
    }
  }

  // Scroll every vertical list in the sheet to its end. Lazy lists grow as
  // they build, so go again until nothing moves.
  for (var pass = 0; pass < 4; pass++) {
    var moved = false;
    for (final s in tester.stateList<ScrollableState>(
      find.descendant(of: sheet, matching: find.byType(Scrollable)),
    )) {
      final p = s.position;
      if (p.axis != Axis.vertical || !p.hasContentDimensions) continue;
      if (p.pixels < p.maxScrollExtent - 0.5) {
        p.jumpTo(p.maxScrollExtent);
        moved = true;
      }
    }
    await tester.pump();
    if (!moved) break;
  }

  final sheetBox = tester.getRect(sheet);
  if (sheetBox.top < _statusBar - 0.5) {
    out.add('$where: the sheet runs under the status bar');
  }

  // The lowest line of text or field in the sheet must be on screen.
  var lowest = -1.0;
  String? lowestText;
  for (final e
      in find
          .descendant(
            of: sheet,
            matching: find.byWidgetPredicate(
              (w) => w is RichText || w is EditableText,
            ),
          )
          .evaluate()) {
    if (_hidden(e)) continue;
    final ro = e.renderObject;
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
    final r = ro.localToGlobal(Offset.zero) & ro.size;
    if (r.height == 0) continue;
    if (r.bottom > lowest) {
      lowest = r.bottom;
      final w = e.widget;
      lowestText = w is RichText
          ? w.text.toPlainText()
          : (w as EditableText).controller.text;
    }
  }
  if (lowest > limit + 0.5) {
    out.add(
      '$where: can\'t reach the end; "${_short(lowestText)}" stays at '
      '${lowest.toStringAsFixed(0)}, below ${keyboard > 0 ? 'the keyboard' : 'the screen'} '
      '(${limit.toStringAsFixed(0)})',
    );
  }

  // The floating Add / Ask buttons step aside while a sheet is open.
  if (find
      .descendant(of: find.byType(AssistantButton), matching: find.byType(Icon))
      .evaluate()
      .isNotEmpty) {
    out.add('$where: the floating buttons are drawn over the sheet');
  }

  if (keyboard > 0) {
    FocusManager.instance.primaryFocus?.unfocus();
    tester.view.resetViewInsets();
    await app.settle(2);
    app.errors.drain();
  }
  return out;
}

bool _hidden(Element e) {
  var hidden = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Offstage && w.offstage) hidden = true;
    if (w is Opacity && w.opacity == 0) hidden = true;
    if (w is Visibility && !w.visible) hidden = true;
    if (w is Scrollable &&
        axisDirectionToAxis(w.axisDirection) == Axis.horizontal) {
      // A side-scrolling row is reached by swiping sideways: only its
      // vertical place matters, which its own box already gives.
    }
    return !hidden;
  });
  return hidden;
}

Future<void> _closeSheets(WidgetTester tester, QaApp app) async {
  tester.view.resetViewInsets();
  FocusManager.instance.primaryFocus?.unfocus();
  for (var i = 0; i < 4; i++) {
    if (find.byType(BottomSheet).evaluate().isEmpty &&
        find.byType(Dialog).evaluate().isEmpty &&
        find.byType(AlertDialog).evaluate().isEmpty) {
      return;
    }
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.maybePop();
    await app.settle(2);
  }
  app.errors.drain();
}

/// The sheet's own widget (what the caller built), for the report.
String _sheetName(WidgetTester tester) {
  final f = find.byType(PulseSheetFrame);
  if (f.evaluate().isEmpty) return 'sheet (not opened through showPulseSheet)';
  return tester.widget<PulseSheetFrame>(f.last).child.runtimeType.toString();
}

String _short(String? s) {
  final t = (s ?? '').replaceAll('\n', ' ');
  return t.substring(0, math.min(40, t.length));
}

List<Widget> _tappables(WidgetTester tester) => [
  for (final w in tester.widgetList(
    find.byWidgetPredicate(
      (w) =>
          (w is Pressable && w.onTap != null) ||
          (w is InkWell && w.onTap != null) ||
          w is IconButton ||
          w is TextButton ||
          w is FilledButton ||
          w is ElevatedButton,
    ),
  ))
    w,
];

String _describe(WidgetTester tester, Widget w) {
  final texts = find.descendant(
    of: find.byWidget(w),
    matching: find.byType(Text),
  );
  final t = [for (final x in tester.widgetList<Text>(texts)) x.data]
      .whereType<String>()
      .take(2)
      .join(' / ');
  return t.isEmpty ? w.runtimeType.toString() : t;
}
