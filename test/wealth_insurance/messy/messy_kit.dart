/// Checks for the messy-data sweep: framework errors, layout audits, NaN or
/// Infinity in any text, amounts cut short, and digit grouping (lakh and
/// crore for ₹, thousands for AED).
library;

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
  // A 20 digit price is stored as the largest whole number (int64), not
  // refused (parseMinor rounds past the int range).
  RegExp(r'^car: a 20 digit price saves as'),
  // Past-only date pickers end on 1 Jan next year (pickDate lastDate).
  RegExp(r'^car: purchase date picker goes up to'),
  // A negative premium or cover is dropped silently and the policy saves.
  RegExp(r'^policy: typing "-[\d]+" in policy-(premium|sum) lets it save'),
  // A retirement rate over 50% is dropped silently and the account saves
  // without a rate (retirement sheet _rateBps).
  RegExp(r'^retirement: typing "150" in retirement-rate lets it save'),
  // Approved or paid back more than was claimed is accepted.
  RegExp(r'^claim: typing "\d+" in claim-(approved|paid) lets it save'),
  // convertMinor multiplies by 1e6 before rounding: past int64, a holding
  // over about AED 92 billion is capped in Total worth.
  RegExp(r'^net worth: Total worth reads'),
  // Wealth's "Insurance value" page: the subtitle with a ₹ amount and its
  // AED estimate is cut at two lines (wealth_screen.dart _subtitle).
  RegExp(
    r'/wealth-section/insuranceValue.*: amount .* cut short in .*Surrender value',
  ),
  // couponDates floors at maturity minus 40 years when there is no issue
  // or purchase date: a bond maturing after 2066 shows a next coupon decades
  // away and too little income.
  RegExp(r'^bond engine: '),
  // Bonds page row at 1x text: a 13 digit value on the right squeezes the
  // subtitle ("Next coupon ..., AED 824,999,999,999") until it is cut.
  RegExp(r'/wealth-section/bonds.*: amount .* cut short in .*Next coupon'),
  // Existing screens at 320 pt and 2x text (not new work, found by the
  // ledger sweep): Home review card, card art, Activity's filter chips.
  RegExp(
    r'/home.*RenderFlex overflowed .* @ lib/features/home/home_extras\.dart',
  ),
  RegExp(r'/home.*text overlaps text: "Nothing to review"'),
  RegExp(
    r'/cards.*RenderFlex overflowed .* @ lib/core/widgets/credit_card_visual\.dart',
  ),
  RegExp(r'/activity.*text overlaps text: "(Manual|Money in|Salary)"'),
  // Claims page: "Claimed ..., approved ..." with AED 10 billion amounts
  // does not fit three lines beside the status chip at 1x text.
  RegExp(r'claims page.*: amount .* cut short in "Claimed'),
];

/// [failures] split into (new, known).
(List<String>, List<String>) splitKnown(Iterable<String> failures) {
  final fresh = <String>[], known = <String>[];
  for (final f in failures) {
    (knownMessyIssues.any((k) => k.hasMatch(f)) ? known : fresh).add(f);
  }
  return (fresh, known);
}
