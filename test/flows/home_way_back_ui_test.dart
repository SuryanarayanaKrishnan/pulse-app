import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/transactions/tx_tile.dart';

import '../qa/harness.dart';
import '../qa/seed.dart';

/// Issue #211: on Home (build 37) a payment opened from Home logged
/// "type 'ParentData' is not a subtype of type 'FlexParentData'" over and over
/// and the person could not get back. The payment sheet's "Original text" row
/// (shown when the bank's wording differs from the shop name) put a Flexible
/// inside ListRow's trailing slot, which ListRow wraps in a FittedBox: in a
/// release build that cast fails on every layout and the sheet never lays out.
/// Fixed on main by #227 (4de3d96), which made the bank wording a subtitle.
/// These checks keep it fixed, and keep a way back from everything Home opens.
void main() {
  String where(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byType(Navigator).first)).state.uri.path;

  Future<QaApp> home(WidgetTester tester) async {
    final app = await launchApp(tester, data: QaData.empty);
    await seedTypical(app);
    // A bank text whose wording is not the shop name: the case that shows the
    // "Original text" row on the payment sheet.
    await app.real(
      () => app.db!.customStatement(
        "UPDATE transactions SET source = 'sms', merchant_raw = "
        "'POS 4821 ' || upper(merchant_normalized) || ' CITY CENTRE DUBAI AE'",
      ),
    );
    app.container.invalidate(repositoryProvider);
    await app.go('/home');
    app.errors.drain();
    return app;
  }

  testWidgets('a payment from Home with its bank wording opens, lays out '
      'without a Flexible error, and closes back to Home', (tester) async {
    final app = await home(tester);
    await qaGuard(app, () async {
      final row = find.byType(TxTile);
      for (var i = 0; i < 12 && row.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -300));
        await app.settle(2);
      }
      await tester.ensureVisible(row.first);
      await app.settle(2);
      await tester.tap(row.first);
      await app.settle(6);

      expect(
        find.text('Original text'),
        findsOneWidget,
        reason: 'the payment sheet shows the bank wording row',
      );
      expect(
        find.textContaining('CITY CENTRE DUBAI AE'),
        findsOneWidget,
        reason: 'and the bank wording itself can be read',
      );
      expect(
        app.errors.drain(),
        isEmpty,
        reason: 'no Expanded/Flexible outside a Row, Column or Flex',
      );

      // Back (the system back, or the swipe on iPhone) closes the sheet.
      await tester.binding.handlePopRoute();
      await app.settle(4);
      expect(find.text('Original text'), findsNothing);
      expect(where(tester), '/home');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets(
    'every page Home opens has a Back or Close button, and back returns '
    'to Home',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await home(tester);
      await qaGuard(app, () async {
        final router = GoRouter.of(
          tester.element(find.byType(Navigator).first),
        );
        // Pushed from Home's tiles and rows (home_extras.dart,
        // dashboard_tiles.dart, the setup card).
        for (final page in [
          '/review',
          '/household',
          '/statements',
          '/activity',
          '/goals',
          '/setup',
        ]) {
          for (final how in ['back button', 'system back']) {
            router.push(page);
            await app.settle(6);
            expect(
              where(tester),
              page,
              reason: app.visibleText.take(12).join(' | '),
            );
            // A back arrow or a Close button: by its tooltip, its label, its
            // words, or the arrow itself (some back arrows carry no label yet).
            final label = RegExp(r'^(Back|Close)$');
            final back =
                [
                  find.byTooltip(label),
                  find.bySemanticsLabel(label),
                  find.text('Close'),
                  find.byIcon(Icons.arrow_back_ios_new_rounded),
                ].firstWhere(
                  (f) => f.evaluate().isNotEmpty,
                  orElse: () => find.byTooltip(label),
                );
            expect(back, findsWidgets, reason: '$page shows no way back');
            if (how == 'back button') {
              await tester.tap(back.first);
            } else {
              await tester.binding.handlePopRoute();
            }
            await app.settle(6);
            expect(where(tester), '/home', reason: '$page: $how');
          }
        }
        // The tabs Home switches to: back goes to Home first.
        for (final tab in ['/budget', '/cards', '/splits', '/wealth']) {
          router.go(tab);
          await app.settle(6);
          await tester.binding.handlePopRoute();
          await app.settle(6);
          expect(where(tester), '/home', reason: 'back from $tab');
        }
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
      semantics.dispose();
    },
  );
}
