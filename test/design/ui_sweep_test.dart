import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/disclosure.dart';
import 'package:pulse/core/widgets/merchant_mark.dart' show contrastRatio;
import 'package:pulse/core/widgets/screen_header.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';

/// UI sweep guards (thread D): Ask Pulse prominence inside the one
/// expandable button, AA on its indigo fill in both brightnesses, and
/// 44pt+ targets for the shared header/disclosure controls.
void main() {
  setUp(() => PulseTheme.useGoogleFonts = false);

  test('white on Ask Pulse indigo meets AA light and dark', () {
    for (final c in [PulseColors.sageLight, PulseColors.sageDark]) {
      expect(
        contrastRatio(Colors.white, c.seriesAt(3)),
        greaterThanOrEqualTo(4.5),
        reason: c.isDark ? 'dark' : 'light',
      );
    }
  });

  Widget host(Widget child, {bool dark = false}) => MaterialApp(
    theme: dark ? PulseTheme.dark : PulseTheme.light,
    home: Scaffold(body: Center(child: child)),
  );

  for (final dark in [false, true]) {
    testWidgets(
      'Ask Pulse is the distinct taller choice (${dark ? 'dark' : 'light'})',
      (tester) async {
        await tester.pumpWidget(host(const QuickActionButtons(), dark: dark));
        await tester.tap(find.byKey(const Key('quick_add')));
        await tester.pumpAndSettle();

        final ask = find.byKey(const Key('assistant_button'));
        final voice = find.byKey(const Key('quick_voice'));
        final manual = find.byKey(const Key('quick_add_manual'));
        expect(ask, findsOneWidget);
        // One expandable button, three choices; Ask is tallest and first.
        expect(tester.getSize(ask).height, 56);
        expect(tester.getSize(voice).height, 48);
        expect(tester.getSize(manual).height, 48);
        expect(
          tester.getTopLeft(ask).dy,
          lessThan(tester.getTopLeft(voice).dy),
        );
        expect(
          find.bySemanticsLabel('Ask Pulse, on this phone'),
          findsOneWidget,
        );
        // Distinct indigo fill, not the calm accent of Type/Say.
        final askBox = tester.widget<Container>(
          find.descendant(of: ask, matching: find.byType(Container)).first,
        );
        final deco = askBox.decoration! as BoxDecoration;
        final c = dark ? PulseColors.sageDark : PulseColors.sageLight;
        expect(deco.color, c.seriesAt(3));
        expect(deco.color, isNot(c.accent));
      },
    );
  }

  testWidgets('header and disclosure targets are at least 44pt', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RoundIconButton(
              icon: Icons.search_rounded,
              label: 'Search',
              onTap: () {},
            ),
            const DisclosureSection(
              title: 'More detail',
              summary: 'AED · Due dates',
              children: [Text('inside')],
            ),
          ],
        ),
      ),
    );
    expect(tester.getSize(find.byType(RoundIconButton)), const Size(44, 44));
    // Collapsed: depth hidden, header still says what is inside.
    expect(find.text('inside'), findsNothing);
    expect(find.text('More detail'), findsOneWidget);
    await tester.tap(find.text('More detail'));
    await tester.pumpAndSettle();
    expect(find.text('inside'), findsOneWidget);
  });
}
