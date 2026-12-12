import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/disclosure.dart';
import 'package:pulse/core/widgets/rows.dart';

Widget _host(Widget child, {ThemeData? theme, double scale = 1}) => MaterialApp(
  theme: theme ?? PulseTheme.light,
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Scaffold(body: child),
  ),
);

/// The disclosure's header row: the one labelled, tappable node.
final _header = find
    .ancestor(
      of: find.text('More preferences'),
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.button == true,
      ),
    )
    .first;

void main() {
  setUp(() {
    PulseTheme.useGoogleFonts = false;
    PulseTheme.testFontFamily = null;
    PulseTheme.testDisplayFamily = null;
  });

  group('font tokens (#342)', () {
    test('one sans for display and UI; serif is not the display face', () {
      for (final theme in [PulseTheme.light, PulseTheme.dark]) {
        final t = theme.textTheme;
        for (final s in [
          t.displayLarge,
          t.displayMedium,
          t.headlineMedium,
          t.headlineSmall,
          t.titleLarge,
          t.titleMedium,
          t.bodyLarge,
          t.bodyMedium,
          t.labelSmall,
        ]) {
          expect(s!.fontFamily, isNot(PulseTheme.displayFamily));
          expect(
            s.fontFeatures,
            contains(const FontFeature.tabularFigures()),
            reason: 'tabular figures on every style, hero included',
          );
          expect(s.fontFamilyFallback, PulseType.fallback);
        }
      }
    });

    test('fallback chain covers Arabic after Latin', () {
      expect(PulseType.fallback.first, 'Inter');
      expect(PulseType.fallback, contains('Noto Sans Arabic'));
      expect(PulseType.uiFamily, 'PulseSans');
    });

    test('hero amounts are tabular sans, list amounts too', () {
      for (final size in [13.0, 17.0, 32.0, 40.0]) {
        final s = PulseTheme.amount(Colors.black, size: size);
        expect(s.fontFamily, isNot(PulseTheme.displayFamily), reason: '$size');
        expect(
          s.fontFeatures,
          contains(const FontFeature.tabularFigures()),
          reason: '$size',
        );
        expect(s.fontFamilyFallback, PulseType.fallback, reason: '$size');
      }
    });

    test('display tracking tightens with size, weight clamps to 500/600', () {
      final big = PulseTheme.display(Colors.black, size: 40);
      final small = PulseTheme.display(
        Colors.black,
        size: 21,
        weight: FontWeight.w400,
      );
      expect(big.letterSpacing, lessThan(small.letterSpacing!));
      expect(big.fontWeight, FontWeight.w600);
      expect(small.fontWeight, FontWeight.w500);
    });
  });

  group('progressive disclosure (#342)', () {
    Widget section() => const DisclosureSection(
      key: Key('disc'),
      title: 'More preferences',
      summary: 'AED · Due dates and budgets · Face ID on',
      leading: IconWell(Icons.tune_rounded),
      children: [
        ListRow(dense: true, title: 'Currency'),
        ListRow(dense: true, title: 'Notifications'),
        ListRow(dense: true, title: 'Face ID'),
      ],
    );

    testWidgets('default surface is one summary row; depth is one tap', (
      tester,
    ) async {
      await tester.pumpWidget(_host(section()));
      // Summary carries the current values: findable without opening.
      expect(find.text('More preferences'), findsOneWidget);
      expect(find.textContaining('Face ID on'), findsOneWidget);
      expect(find.text('Currency'), findsNothing);

      await tester.tap(find.text('More preferences'));
      await tester.pumpAndSettle();
      expect(find.text('Currency'), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Face ID'), findsOneWidget);

      // Reversible in one more tap.
      await tester.tap(find.text('More preferences'));
      await tester.pumpAndSettle();
      expect(find.text('Currency'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('header target is at least 44pt, fits at 2x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_host(section(), scale: 2));
      final size = tester.getSize(_header);
      expect(size.height, greaterThanOrEqualTo(44));
      await tester.tap(find.text('More preferences'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('expanded state is announced to assistive tech', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(section()));
      expect(
        tester.getSemantics(_header),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasExpandedState: true,
          isExpanded: false,
          label: 'More preferences. AED · Due dates and budgets · Face ID on',
        ),
      );
      await tester.tap(find.text('More preferences'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(_header),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasExpandedState: true,
          isExpanded: true,
          label: 'More preferences. AED · Due dates and budgets · Face ID on',
        ),
      );
      handle.dispose();
    });
  });
}
