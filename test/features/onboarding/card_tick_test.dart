import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/tokens.dart';

import '../../qa/harness.dart';

/// A picked card's tick sits on a page-coloured disc, so it stays visible on
/// any card art (dark, red or green cards would hide a bare accent tick).
void main() {
  for (final dark in [false, true]) {
    testWidgets('picked tick sits on the page colour (dark: $dark)', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/setup/cards',
        dark: dark,
      );
      await qaGuard(app, () async {
        final tile = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('setup-card-') &&
              w.key != const Key('setup-card-search'),
        );
        await tester.tap(tile.first);
        await tester.pump();
        final id = (tester.widget(tile.first).key! as ValueKey<String>).value
            .substring('setup-card-'.length);
        final disc = tester.widget<DecoratedBox>(
          find.byKey(Key('setup-tick-$id')),
        );
        final ctx = tester.element(tile.first);
        expect(
          (disc.decoration as BoxDecoration).color,
          Theme.of(ctx).extension<PulseColors>()!.bg,
        );
      });
    });
  }
}
