/// Checks for the messy-data sweep: framework errors, layout audits, NaN or
/// Infinity in any text, amounts cut short, and digit grouping (lakh and
/// crore for ₹, thousands for AED).
library;

import 'dart:io' show Platform;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/data/home_currency_providers.dart';

import '../../qa/audit.dart';
import '../journeys/journey_kit.dart';

/// One phone setting the sweep runs in.
class MessyConfig {
  const MessyConfig(this.width, this.scale, this.dark, this.home);
  final double width;
  final double scale;
  final bool dark;
  final HomeCurrency home;

  /// A real phone height for the width (iPhone SE 1st gen, small Android,
  /// iPhone 15, iPhone Pro Max).
  double get height => switch (width) {
    320 => 568,
    360 => 780,
    390 => 844,
    _ => 932,
  };

  @override
  String toString() =>
      '${width.round()}w x$scale ${dark ? 'dark' : 'light'} ${home.code}';
}

const messyWidths = <double>[320, 360, 390, 430];
const messyScales = <double>[1.0, 1.5, 2.0];

/// Whether to run every messy-sweep setting. The plain `flutter test` (and
/// CI, which has a 35 minute limit) runs the hardest settings: the narrowest
/// and widest phones at 2x text, dark with ₹ and light with AED, one setting
/// each for the middle widths, and one of the four every-item runs.
/// Set PULSE_FULL_SWEEP=1 to run all of them, as before every merge.
final bool messyFullSweep = Platform.environment['PULSE_FULL_SWEEP'] == '1';

/// The skip reason for [cfg] in a plain run, or null when it runs.
/// [everyItem] marks matrix_full_test's runs.
String? messySkip(MessyConfig cfg, {bool everyItem = false}) {
  if (messyFullSweep) return null;
  // Dark with ₹ and light with AED cover both themes and both currencies.
  final pair =
      (cfg.dark && cfg.home == HomeCurrency.inr) ||
      (!cfg.dark && cfg.home == HomeCurrency.aed);
  final runs = everyItem
      ? cfg.dark && cfg.home == HomeCurrency.inr
      : switch (cfg.width) {
          320 || 430 => cfg.scale == 2.0 && pair,
          360 => cfg.scale == 1.5 && !cfg.dark && cfg.home == HomeCurrency.inr,
          390 => cfg.scale == 1.0 && cfg.dark && cfg.home == HomeCurrency.aed,
          _ => true,
        };
  return runs ? null : 'set PULSE_FULL_SWEEP=1 to run every setting';
}

final _money = RegExp(r'(AED|₹)\s?-?\d[\d,]*(\.\d+)?');
final _inr = RegExp(r'₹\s?-?(\d[\d,]*\d|\d)(\.\d+)?(\s?(L|Cr)\b)?');
final _aed = RegExp(r'AED\s?-?(\d[\d,]*\d|\d)(\.\d+)?(\s?[KMBT]\b)?');
final _indian = RegExp(r'^\d{1,2}(,\d{2})*,\d{3}$');
final _western = RegExp(r'^\d{1,3}(,\d{3})+$');
final _bad = RegExp(r'\bNaN\b|Infinity|∞');

/// Problems in one piece of text: NaN or Infinity, and digit grouping.
List<String> textProblems(String t) {
  final out = <String>[];
  if (_bad.hasMatch(t)) out.add('NaN/Infinity in "${clip(t)}"');
  for (final m in _inr.allMatches(t)) {
    final digits = m.group(1)!;
    final compact = m.group(3) != null;
    if (digits.contains(',')) {
      if (!_indian.hasMatch(digits)) {
        out.add(
          '₹ not in lakh/crore grouping: "${m.group(0)}" in "${clip(t)}"',
        );
      }
    } else if (digits.length > 3) {
      out.add(
        '₹ amount without grouping${compact ? ' (short form)' : ''}: "${m.group(0)}" in "${clip(t)}"',
      );
    }
  }
  for (final m in _aed.allMatches(t)) {
    final digits = m.group(1)!;
    final compact = m.group(3) != null;
    if (digits.contains(',')) {
      if (!_western.hasMatch(digits)) {
        out.add(
          'AED not in thousands grouping: "${m.group(0)}" in "${clip(t)}"',
        );
      }
    } else if (digits.length > 3) {
      out.add(
        'AED amount without grouping${compact ? ' (short form)' : ''}: "${m.group(0)}" in "${clip(t)}"',
      );
    }
  }
  return out;
}

String clip(String s) => s.length > 70 ? '${s.substring(0, 70)}…' : s;

bool _offstage(Element e) {
  var hidden = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Offstage && w.offstage) hidden = true;
    if (w is Visibility && !w.visible) hidden = true;
    return !hidden;
  });
  return hidden;
}

/// Every laid-out paragraph on the top route (the open sheet, else the top
/// page), visible or scrolled away, with its plain text. Pages under it are
/// not checked again.
Iterable<(String, RenderParagraph)> builtParagraphs(WidgetTester tester) sync* {
  for (final e in find.byType(RichText).evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderParagraph || !ro.attached || !ro.hasSize) continue;
    if (_offstage(e)) continue;
    if (!(ModalRoute.of(e)?.isCurrent ?? true)) continue;
    final t = ro.text.toPlainText();
    if (t.trim().isEmpty) continue;
    yield (t, ro);
  }
}

/// Text cut short: ellipsis, clipped or faded because it did not fit. A
/// FittedBox that scales it down keeps it whole and is fine.
bool isCut(RenderParagraph ro) {
  if (ro.didExceedMaxLines) return true;
  if (!ro.softWrap) {
    final need = ro.getMaxIntrinsicWidth(double.infinity);
    if (need > ro.size.width + 1) return true;
  }
  return false;
}

/// The amounts in a cut paragraph that are not fully shown: each one that
/// ends after the last character drawn.
List<String> cutAmounts(String t, RenderParagraph ro) {
  if (!isCut(ro)) return const [];
  final shown = ro
      .getPositionForOffset(Offset(ro.size.width - 1, ro.size.height - 1))
      .offset;
  // Right-to-left text draws its end on the left; it is judged by the
  // first line's start instead (never cut there).
  final rtl = ro.textDirection == TextDirection.rtl;
  return [
    for (final m in _money.allMatches(t))
      if (!rtl && m.end > shown) m.group(0)!,
  ];
}

/// The nearest app widgets above [ro], to find which one drew it.
String _owner(RenderParagraph ro) {
  final out = <String>[];
  final e = ro.debugCreator is DebugCreator
      ? (ro.debugCreator! as DebugCreator).element
      : null;
  e?.visitAncestorElements((a) {
    final n = a.widget.runtimeType.toString();
    if (!n.startsWith('_') &&
        !const {
          'Text',
          'RichText',
          'DefaultTextStyle',
          'Padding',
          'Flexible',
          'Expanded',
          'Semantics',
          'MediaQuery',
          'Builder',
        }.contains(n)) {
      out.add(n);
    }
    return out.length < 4;
  });
  return out.join(' < ');
}

/// Runs the sweep's checks and collects failures with where they happened.
class Sweep {
  Sweep(this.j, this.config);
  final Journey j;
  final MessyConfig config;
  final failures = <String>{};

  WidgetTester get tester => j.tester;

  /// Every check on what is built now.
  void check(String where) {
    final ex = tester.takeException();
    if (ex != null) failures.add('$config $where: exception $ex');
    for (final e in j.errors()) {
      if (e.contains('No implementation found for method')) continue;
      failures.add('$config $where: $e');
    }
    for (final (t, ro) in builtParagraphs(tester)) {
      for (final p in textProblems(t)) {
        failures.add('$config $where: $p');
      }
      for (final a in cutAmounts(t, ro)) {
        failures.add(
          '$config $where: amount "$a" cut short in "${clip(t)}" (in ${_owner(ro)})',
        );
      }
    }
    if (j.app.visibleText.any((t) => t.contains('Something went wrong'))) {
      failures.add('$config $where: error state shown');
    }
    // Not duplicateBlocks: messy data repeats the same long name on
    // purpose (insurer and plan, forty identical statement rows).
    for (final p in [
      ...overlappingText(tester),
      ...textOffScreen(tester),
      ...gluedCards(tester),
      ...seeThroughSheets(tester),
    ]) {
      failures.add('$config $where: $p');
    }
  }

  /// The vertical lists of the top sheet, or of the top page.
  List<ScrollableState> _lists() {
    final sheet = find.byType(BottomSheet);
    final scope = sheet.evaluate().isNotEmpty
        ? sheet.last
        : find.byType(Scaffold).last;
    return [
      for (final e
          in find
              .descendant(of: scope, matching: find.byType(Scrollable))
              .evaluate())
        if ((e as StatefulElement).state case final ScrollableState s
            when s.position.axis == Axis.vertical &&
                s.position.maxScrollExtent > 0)
          s,
    ];
  }

  /// Checks the top page or sheet from top to bottom, a screen at a time.
  Future<void> sweep(String where, {int maxSteps = 40}) async {
    await j.settle(2);
    check(where);
    final lists = _lists();
    if (lists.isEmpty) return;
    // The outermost list scrolls the page.
    final s = lists.first;
    for (var i = 1; i <= maxSteps; i++) {
      final p = s.position;
      if (p.pixels >= p.maxScrollExtent - 1) break;
      p.jumpTo(
        (p.pixels + p.viewportDimension * 0.8).clamp(0, p.maxScrollExtent),
      );
      await j.settle(1);
      check('$where (scrolled $i)');
    }
    s.position.jumpTo(0);
    await j.settle(1);
  }

  /// The setting's home currency, set the way Settings does.
  Future<void> setHome() async {
    await j.app.real(
      () =>
          j.app.container.read(homeCurrencyProvider.notifier).set(config.home),
    );
    await j.settle(4);
  }
}

/// Problems this sweep found that are not fixed yet, each to become its own
/// issue (see the report on the branch). A failure matching one is printed
/// and kept in build/messy, not failed on; anything else fails. Remove a
/// line once its fix lands, so the sweep guards it from then on.
final knownMessyIssues = <RegExp>[
  // Fixed and enforced again (Dec 22): #609 bond schedule after 2066, #610
  // net worth overflow, #611 20 digit amounts, #612 past-only pickers, #613
  // policy negatives, #614 claim amounts, #615 retirement rate, #616 bond
  // rows, #618 claims rows, #620 Home review line and card art.
  //
  // #617 Insurance value subtitle: fixed (3 lines), enforced again.
  // Activity's filter chips at 320 pt and 2x text (#620): overlappingText
  // now cuts text to its scroll viewports, so the row text the list clips
  // under the chip strip no longer reads as an overlap. Enforced again.
];

/// [failures] split into (new, known).
(List<String>, List<String>) splitKnown(Iterable<String> failures) {
  final fresh = <String>[], known = <String>[];
  for (final f in failures) {
    (knownMessyIssues.any((k) => k.hasMatch(f)) ? known : fresh).add(f);
  }
  return (fresh, known);
}
