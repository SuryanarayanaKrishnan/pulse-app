import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/data/local/cas_import_service.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/cas_import_screen.dart';
import 'package:pulse/features/wealth/fund_screens.dart' show AddFundSheet;

import '../../qa/harness.dart';
import '../journeys/journey_kit.dart';

/// Stands in for the PDF reader: the "PDF" is the statement's text.
class _TextPdf implements PdfTextExtractor {
  _TextPdf(this.text);
  final String text;
  @override
  Future<PdfReadResult> extract(
    Uint8List bytes,
    List<String> passwords,
  ) async => PdfReadResult(PdfReadStatus.read, text);
}

/// A demat statement (NSDL / CDSL) through the app's own statement import
/// (#555): its bonds are shown for review, saved as bond holdings on
/// confirm, and the same statement again adds none. A manual upload works
/// on the free plan.
void main() {
  testWidgets('a demat statement imports bonds once, then only updates them', (
    tester,
  ) async {
    final text = File('test/fixtures/depository_cas/cdsl_synthetic.txt')
        .readAsStringSync();
    final j = await Journey.open(
      tester,
      overrides: [
        casImportServiceProvider.overrideWith(
          (ref) => CasImportService(
            extractor: _TextPdf(text),
            amfi: ref.watch(amfiServiceProvider),
            wealth: ref.watch(wealthServiceProvider),
          ),
        ),
        casPdfPickerProvider.overrideWithValue(
          () async => (bytes: Uint8List(8), name: 'cdsl.pdf'),
        ),
      ],
    );
    await qaGuard(j.app, () async {
      Future<void> importOnce() async {
        await j.addFromWealth('fund');
        await j.tap(find.text('Import a CAMS or KFintech statement'));
        await j.tapKey('cas-have-pdf');
        await j.app.real(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await j.settle();
        expect(find.byKey(const Key('cas-demat-confirm')), findsOneWidget);
      }

      final before = await j.total();
      await importOnce();
      expect(find.textContaining('Review '), findsOneWidget);
      final rows = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('cas-demat-row-'),
      );
      final count = rows.evaluate().length;
      expect(count, greaterThanOrEqualTo(3), reason: 'bonds, NCDs, gold bonds');
      expect(find.text('New'), findsNWidgets(count));
      // Shares and the fund on the statement are not bonds.
      expect(find.textContaining('EQUITY SHARES'), findsNothing);
      await j.tapKey('cas-demat-confirm');
      expect(find.byKey(const Key('cas-done')), findsOneWidget);
      expect(find.text('$count added, 0 updated.'), findsOneWidget);
      await j.tap(find.text('Close'));
      // Back out of the fund sheet the import was opened from.
      Navigator.of(tester.element(find.byType(AddFundSheet))).pop();
      await j.settle();

      final bonds = await j.holdings(BondMeta.kind);
      expect(bonds, hasLength(count));
      expect(bonds.map((b) => b.bond!.isin), contains('INE222D07EF3'));
      expect(await j.total(), greaterThan(before));

      // The same statement again: every row updates, none is added.
      await importOnce();
      expect(find.text('Updates your existing bond'), findsNWidgets(count));
      await j.tapKey('cas-demat-confirm');
      expect(find.text('0 added, $count updated.'), findsOneWidget);
      await j.tap(find.text('Close'));
      expect(await j.holdings(BondMeta.kind), hasLength(count));
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });
}
