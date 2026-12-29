import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/home/dashboard/dashboard_tiles.dart';

/// #723: when the number cannot be worked out, Home says so and offers a way
/// back, at normal and at large text.
void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'a failed number says why and can be tried again (text $scale)',
      (tester) async {
        var reads = 0;
        await tester.binding.setSurfaceSize(const Size(375, 667));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              safeToSpendProvider.overrideWith((_) async {
                reads++;
                throw StateError('no number');
              }),
            ],
            child: MaterialApp(
              theme: PulseTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(375, 667),
                  textScaler: TextScaler.linear(scale),
                ),
                child: const Scaffold(
                  body: SingleChildScrollView(child: SafeToSpendTile()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('safe-error')), findsOneWidget);
        expect(find.text("Couldn't work out today's number"), findsOneWidget);
        expect(reads, 1);

        await tester.tap(find.byKey(const Key('safe-retry')));
        await tester.pumpAndSettle();
        expect(reads, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
