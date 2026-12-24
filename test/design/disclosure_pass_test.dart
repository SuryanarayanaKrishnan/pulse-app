import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/packs/card_news.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/card_news_section.dart';
import 'package:pulse/features/cards/digit_widgets.dart';
import 'package:pulse/features/settings/settings_sections.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../qa/harness.dart';

/// Disclosure pass (#399): secondary sections on Cards > Offers, Wealth and
/// Settings sit behind one summary row each. Every row inside is still
/// there, one tap away; the open state is remembered per section.
Widget _host(Widget child) => MaterialApp(
  theme: PulseTheme.light,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

/// The header row of the disclosure with [key]: the tappable target.
Finder _headerOf(Key key) => find
    .descendant(
      of: find.byKey(key),
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.button == true,
      ),
    )
    .first;

Future<void> _open(WidgetTester tester, Key key) async {
  final scrollable = find.byType(Scrollable).first;
  if (find.byKey(key).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.byKey(key),
      200,
      scrollable: scrollable,
    );
  }
  final header = _headerOf(key);
  await tester.ensureVisible(header);
  await tester.pump(const Duration(milliseconds: 300));
  expect(tester.getSize(header).height, greaterThanOrEqualTo(44));
  await tester.tap(header);
  // A frame to start the size animation, then time for it to finish.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  setUp(() {
    PulseTheme.useGoogleFonts = false;
    DisclosureSection.forgetAll();
  });

  group('remembered open state', () {
    Widget section({String key = 'test.section'}) => DisclosureSection(
      storageKey: key,
      title: 'Card news',
      summary: '2 offer changes and bonuses',
      children: const [ListRow(dense: true, title: 'Inside')],
    );

    testWidgets('opening is saved on the phone and survives a rebuild', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(_host(section()));
      expect(find.text('Inside'), findsNothing);
      await tester.tap(find.text('Card news'));
      await tester.pumpAndSettle();
      expect(find.text('Inside'), findsOneWidget);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('disclosure.test.section'), isTrue);

      // A list that rebuilds the section as it scrolls back into view
      // shows it open on the very first frame.
      await tester.pumpWidget(_host(const SizedBox()));
      await tester.pumpWidget(_host(section()));
      expect(find.text('Inside'), findsOneWidget);
    });

    testWidgets('a section opened in an earlier run opens open', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'disclosure.test.saved': true});
      await tester.pumpWidget(_host(section(key: 'test.saved')));
      await tester.pumpAndSettle();
      expect(find.text('Inside'), findsOneWidget);
      // Closing is remembered too.
      await tester.tap(find.text('Card news'));
      await tester.pumpAndSettle();
      expect(find.text('Inside'), findsNothing);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('disclosure.test.saved'), isFalse);
    });

    testWidgets('clearing the phone forgets every section', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(_host(section()));
      await tester.tap(find.text('Card news'));
      await tester.pumpAndSettle();
      DisclosureSection.forgetAll();
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(_host(const SizedBox()));
      await tester.pumpWidget(_host(section()));
      await tester.pumpAndSettle();
      expect(find.text('Inside'), findsNothing);
    });
  });

  testWidgets('Offers: card news is one summary row, every item one tap', (
    tester,
  ) async {
    final items = [
      for (final (id, day) in [('a', 10), ('b', 12), ('c', 8)])
        CardNewsItem(
          id: id,
          kind: 'offer_change',
          title: 'Title $id',
          body: 'Body $id',
          cardIds: const ['x'],
          confidence: 'corroborated',
          date: DateTime(2026, 12, day),
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cardNewsProvider.overrideWith((ref) => items)],
        child: _host(const CardNewsSection(disclosure: true)),
      ),
    );
    expect(find.text('Card news'), findsOneWidget);
    expect(
      find.text('3 offer changes and bonuses · newest 12 Dec'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('card_news_a')), findsNothing);
    await _open(tester, const Key('card_news_disclosure'));
    for (final id in ['a', 'b', 'c']) {
      expect(find.byKey(Key('card_news_$id')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('card_news_b')));
    await tester.pumpAndSettle();
    expect(find.text('Body b'), findsOneWidget);
  });

  group('Settings', () {
    testWidgets('Help: bug reports stay out, the rest one tap', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/settings/help',
      );
      await qaGuard(app, () async {
        // Primary actions on the surface. Search is one row, at the top of
        // Settings (#667), not here as well.
        expect(find.byKey(const Key('settings_all_features')), findsNothing);
        await tester.ensureVisible(
          find.byKey(const Key('settings_report_bug')),
        );
        expect(find.byKey(const Key('settings_report_bug')), findsOneWidget);
        expect(find.byKey(const Key('settings_shake_switch')), findsOneWidget);

        // Tour and tips: a summary, then every row in one tap.
        expect(find.byKey(const Key('settings_tips')), findsNothing);
        expect(
          find.text('The intro films, tips and walkthroughs'),
          findsOneWidget,
        );
        await _open(tester, const Key('settings_tour_disclosure'));
        expect(find.byKey(const Key('what_pulse_can_do')), findsNothing);
        expect(find.text('Watch the intro'), findsOneWidget);
        expect(find.text('What Plus adds'), findsOneWidget);
        // /tour plays the intro film now: one row for both.
        expect(find.text('Replay the tour'), findsNothing);
        expect(find.byKey(const Key('settings_tips')), findsOneWidget);
        // Replaced by the Tips and walkthroughs page.
        expect(find.text('Replay walkthroughs'), findsNothing);
        expect(find.text('Reset tips'), findsNothing);

        // About: the summary already names the beta and the analytics.
        await _open(tester, const Key('settings_about_disclosure'));
        expect(find.textContaining('beta · Friends & family'), findsOneWidget);
        expect(find.text('Analytics'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
      await shutDown(tester);
    });

    testWidgets('Money: skipped digits sit under Money, one tap away', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/settings/money',
      );
      await qaGuard(app, () async {
        // Nothing hidden: no extra row at all.
        expect(find.byKey(const Key('settings_hidden_skipped')), findsNothing);
        ProviderScope.containerOf(tester.element(find.byType(MoneySettings)))
            .read(dismissedDigitsProvider.notifier)
            .add('4242');
        await app.settle();
        expect(find.text('1 card digit skipped'), findsOneWidget);
        expect(find.text('Ask again about ••4242'), findsNothing);
        await _open(tester, const Key('settings_hidden_skipped'));
        expect(find.text('Ask again about ••4242'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
      await shutDown(tester);
    });
  });
}
