import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';

import '../../qa/harness.dart';
import 'support.dart';

/// Screenshots of the #695 screens, for looking at by eye: the same screens,
/// data and clock as the PR #645 set, at 1x and 2x text, light and dark,
/// 320 and 390 pt. Only runs when PULSE_695_SHOTS names a folder to write to:
///
///   PULSE_695_SHOTS=/tmp/shots flutter test test/features/display_695/screens_695_test.dart
final _out = Platform.environment['PULSE_695_SHOTS'];

final _vertical = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

void main() {
  setUp(pinClock);

  final matrix = [
    for (final size in [phone390, phone320])
      for (final dark in [false, true])
        for (final scale in [1.0, 2.0]) (size, dark, scale),
  ];
  String tag(Size size, bool dark, double scale) =>
      '${size.width.toInt()}_${dark ? 'dark' : 'light'}_${scale.toInt()}x';

  Future<void> shot(WidgetTester tester, QaApp app, String name) async {
    try {
      await shoot(tester, '$_out/$name.png');
      app.errors.uninstall();
      expect(app.errors.drain(), isEmpty, reason: 'framework errors');
    } finally {
      await shutDown(tester);
    }
  }

  group('#695 screenshots', skip: _out == null, () {
    for (final (size, dark, scale) in matrix) {
      final t = tag(size, dark, scale);
      for (final home in [HomeCurrency.inr, HomeCurrency.aed]) {
        final cur = home == HomeCurrency.inr ? 'inr' : 'aed';
        testWidgets('activity $cur $t', (tester) async {
          final app = await launchActivity(
            tester,
            dark: dark,
            scale: scale,
            size: size,
            home: home,
          );
          await shoot(tester, '$_out/activity_${cur}_$t.png');
          await tester.scrollUntilVisible(
            find.text('Monday 21 December'),
            150,
            scrollable: _vertical,
          );
          await app.settle(4);
          await shot(tester, app, 'activity_${cur}_${t}_rows');
        });
      }
      testWidgets('setup money $t', (tester) async {
        final app = await launchSetupMoney(
          tester,
          dark: dark,
          scale: scale,
          size: size,
        );
        await shoot(tester, '$_out/setup_currency_$t.png');
        await tester.scrollUntilVisible(
          find.byKey(const Key('setup-money-save')),
          150,
          scrollable: _vertical,
        );
        await app.settle(4);
        await shot(tester, app, 'setup_currency_${t}_save');
      });
      testWidgets('wealth intro $t', (tester) async {
        final app = await launchWealthIntro(
          tester,
          dark: dark,
          scale: scale,
          size: size,
        );
        await shoot(tester, '$_out/wealth_intro_$t.png');
        final pos = tester.state<ScrollableState>(_vertical).position;
        pos.jumpTo(pos.maxScrollExtent);
        await app.settle(8);
        await shot(tester, app, 'wealth_intro_${t}_end');
      });
      testWidgets('insurance empty $t', (tester) async {
        final app = await launchInsuranceEmpty(
          tester,
          dark: dark,
          scale: scale,
          size: size,
        );
        await shot(tester, app, 'insurance_empty_$t');
      });
      testWidgets('demo bar $t', (tester) async {
        final app = await launchDemoWealth(
          tester,
          dark: dark,
          scale: scale,
          size: size,
        );
        await shot(tester, app, 'demo_bar_$t');
      });
    }
  });
}
