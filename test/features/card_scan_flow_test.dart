import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/local/attachments.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/ocr_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wallet/add_sheets.dart';

/// Add card by scan (#394): synthetic OCR text in, catalogue match on
/// screen with its bank logo, and nothing but the catalogue card and the
/// last 4 digits ever reaches the database or the logs.

// A well-known test number, never a real card.
const _pan = '4111 1111 1111 1111';
const _front =
    'Emirates NBD\nSkywards\nInfinite\n$_pan\nVALID THRU 08/29\n'
    'SYNTHETIC CARDHOLDER\nVISA';

/// A photo picker that writes a throwaway file, so the test can prove the
/// sheet deletes it after reading.
class _TempPicker implements PhotoPicker {
  _TempPicker(this.dir);
  final Directory dir;
  final picked = <String>[];
  @override
  Future<String?> pick(PhotoSource source) async {
    final f = File('${dir.path}/front_${picked.length}.jpg')
      ..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
    picked.add(f.path);
    return f.path;
  }
}

void main() {
  late PulseDatabase db;
  late LocalPulseRepository repo;
  late Directory tmp;

  Future<void> boot(WidgetTester tester) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await tester.runAsync(() async {
      tmp = Directory.systemTemp.createTempSync('cardscan');
      addTearDown(() => tmp.deleteSync(recursive: true));
      db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalog = CatalogService(
        db: db,
        bundled: () async =>
            File('assets/catalog/cards.json').readAsStringSync(),
      );
      await catalog.loadBundled();
      final pipeline = IngestPipeline(db, clock: DateTime.now);
      addTearDown(pipeline.dispose);
      repo = LocalPulseRepository(
        db: db,
        catalog: catalog,
        pipeline: pipeline,
        clock: DateTime.now,
      );
    });
  }

  Future<void> pumpFor(WidgetTester tester, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<_TempPicker> open(WidgetTester tester, String ocrText) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final picker = _TempPicker(tmp);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          ocrServiceProvider.overrideWithValue(FakeOcr(ocrText)),
          photoPickerProvider.overrideWithValue(picker),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showPulseSheet<void>(
                  context,
                  builder: (_) => const AddCardSheet(),
                  full: true,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await pumpFor(tester);
    return picker;
  }

  Future<String> everyRow() async {
    final tables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%'",
        )
        .get();
    final out = StringBuffer();
    for (final t in tables) {
      final name = t.read<String>('name');
      for (final row in await db.customSelect('SELECT * FROM "$name"').get()) {
        out.writeln('$name ${row.data}');
      }
    }
    return out.toString();
  }

  testWidgets('scan: exact match with bank logo, saved without PAN, expiry '
      'or name; photo deleted; nothing logged', (tester) async {
    await boot(tester);
    final logs = <String>[];
    final oldDebugPrint = debugPrint;
    debugPrint = (m, {wrapWidth}) => logs.add('$m');
    addTearDown(() => debugPrint = oldDebugPrint);

    await runZoned(
      () async {
        final picker = await open(tester, _front);
        expect(find.byKey(const Key('scan_card_privacy')), findsOneWidget);
        await tester.tap(find.byKey(const Key('scan_card_photo')));
        await pumpFor(tester);

        // Confirm screen: the catalogue card, its bank mark, last 4 filled.
        expect(find.byKey(const Key('scan_match')), findsOneWidget);
        expect(find.text('Emirates NBD Skywards Infinite'), findsWidgets);
        expect(find.widgetWithText(TextField, '1111'), findsOneWidget);
        expect(find.textContaining('08/29'), findsNothing);
        expect(find.textContaining('SYNTHETIC'), findsNothing);

        // The photo is gone from disk once read.
        expect(picker.picked, hasLength(1));
        expect(File(picker.picked.single).existsSync(), isFalse);

        await tester.ensureVisible(find.byKey(const Key('add_card_save')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('add_card_save')));
        await pumpFor(tester);
        expect(find.byKey(const Key('add_card_error')), findsNothing);
        expect(find.byKey(const Key('add_card_save')), findsNothing);
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => logs.add(line),
      ),
    );

    final cards = (await tester.runAsync(repo.myCards))!;
    expect(cards.single.name, 'Skywards Infinite');
    expect(cards.single.last4, '1111');
    expect(cards.single.expiryMonth, isNull);
    expect(cards.single.expiryYear, isNull);

    final stored = (await tester.runAsync(everyRow))!;
    final everything = '$stored\n${logs.join('\n')}';
    expect(stored, contains('1111'), reason: 'the dump really holds rows');
    for (final secret in [
      _pan,
      _pan.replaceAll(' ', ''),
      '4111 1111',
      '08/29',
      'SYNTHETIC',
      'CARDHOLDER',
      'VALID THRU',
    ]) {
      expect(everything, isNot(contains(secret)), reason: secret);
    }
  });

  testWidgets('wrong match: pick another from the scan in one tap', (
    tester,
  ) async {
    await boot(tester);
    // Bank and tier read, network not: two catalogue cards fit equally.
    await open(tester, 'Emirates NBD\nPLATINUM\n**** 4242');
    await tester.tap(find.byKey(const Key('scan_card_photo')));
    await pumpFor(tester);

    expect(find.byKey(const Key('scan_match')), findsNothing);
    expect(find.text('Closest matches'), findsOneWidget);
    final alt = find.byKey(const Key('scan_alt_enbd-visa-platinum'));
    expect(alt, findsOneWidget);
    expect(
      find.byKey(const Key('scan_alt_enbd-mastercard-platinum')),
      findsOneWidget,
    );
    await tester.ensureVisible(alt);
    await tester.tap(alt);
    await pumpFor(tester, 3);

    expect(find.byKey(const Key('scan_match')), findsOneWidget);
    expect(find.widgetWithText(TextField, '4242'), findsOneWidget);
    // The other fit stays one tap away.
    expect(find.text('Not this card?'), findsOneWidget);
    expect(
      find.byKey(const Key('scan_alt_enbd-mastercard-platinum')),
      findsOneWidget,
    );
  });

  testWidgets('unreadable front: the manual list stays one tap away', (
    tester,
  ) async {
    await boot(tester);
    await open(tester, 'blurry');
    await tester.tap(find.byKey(const Key('scan_card_photo')));
    await pumpFor(tester);
    expect(find.textContaining("Couldn't read that card"), findsOneWidget);
    expect(find.byKey(const Key('scan_match')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('cant_find_card')),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const Key('cant_find_card')), findsOneWidget);
  });
}
