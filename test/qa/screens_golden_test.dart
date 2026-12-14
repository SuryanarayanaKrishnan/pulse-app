import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pulse/core/utils/app_clock.dart';

import 'harness.dart';
import 'seed.dart';
import 'screen_matrix_test.dart' show routes;

/// A screenshot of every screen, light and dark, on a fresh install (the data
/// a new tester sees), drawn with real typefaces so a reviewer - or a diff -
/// can actually read it. Plus the five tabs on the smallest iPhone and at
/// large text, where layouts break first.
///
/// A change that moves pixels fails the test; look at test/qa/failures/ and
/// either fix the screen or refresh on purpose:
///   flutter test test/qa/screens_golden_test.dart --update-goldens
///
/// Dates in headers move with the calendar, so a small area of difference is
/// tolerated; a changed layout is not.
///
/// Masters under screens/ are stored as base64 text (still named .png):
/// the team's GitHub tooling can only push UTF-8 files, so binary masters
/// could never be refreshed through it and silently went stale (#456).
/// Reading accepts a raw PNG too, so a master pushed by plain git keeps
/// working; --update-goldens always writes the base64 form. Decode one
/// with: base64 -d screens/home_light.png > /tmp/home_light.png
class _Tolerant extends LocalFileComparator {
  _Tolerant(super.testFile, this.tolerance);
  final double tolerance;
  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final r = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!r.passed && r.diffPercent <= tolerance) return true;
    if (!r.passed) {
      // TestFailure, not FlutterError: the golden matcher only converts
      // TestFailure into a test failure. A FlutterError is routed to
      // FlutterError.onError, which the QA harness replaces with a
      // collecting ErrorLog, so the mismatch was silently swallowed and
      // this suite could never fail (#456).
      throw TestFailure(await generateFailureOutput(r, golden, basedir));
    }
    return true;
  }

  File _masterFile(Uri golden) =>
      File('${basedir.toFilePath()}${golden.path}');

  @override
  Future<List<int>> getGoldenBytes(Uri golden) async {
    final file = _masterFile(golden);
    if (!file.existsSync()) {
      fail('Could not be compared against non-existent file: "$golden"');
    }
    final bytes = await file.readAsBytes();
    // Raw PNG (magic bytes) passes through; anything else is the base64
    // text form written by update().
    if (bytes.length > 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return bytes;
    }
    return base64Decode(utf8.decode(bytes).replaceAll(RegExp(r'\s'), ''));
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async {
    final file = _masterFile(golden);
    await file.parent.create(recursive: true);
    final encoded = base64Encode(imageBytes);
    final wrapped = [
      for (var i = 0; i < encoded.length; i += 100)
        encoded.substring(i, i + 100 > encoded.length ? encoded.length : i + 100),
    ].join('\n');
    await file.writeAsString('$wrapped\n', flush: true);
  }
}

String _slug(String route) =>
    route == '/' ? 'root' : route.substring(1).replaceAll('/', '_');

void main() {
  final base = goldenFileComparator as LocalFileComparator;
  // Pin the date and time of day so a picture never depends on when it is taken.
  setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
  tearDown(() => AppClock.source = DateTime.now);
  setUpAll(
    () => goldenFileComparator = _Tolerant(
      base.basedir.resolve('screens_golden_test.dart'),
      0.01,
    ),
  );
  tearDownAll(() => goldenFileComparator = base);

  Future<void> shoot(
    WidgetTester tester,
    String route,
    String file, {
    required bool dark,
    required Size size,
    double scale = 1.0,
    bool typical = false,
  }) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: route,
      dark: dark,
      size: size,
      dpr: 1,
      textScale: scale,
    );
    if (typical) await seedTypical(app);
    await app.settle(10);
    // Framework errors collected while the screen built (overflow, layout)
    // must fail the golden, not vanish into the harness ErrorLog.
    final frameworkErrors = app.errors.drain();
    // Restore the binding's FlutterError.onError before asserting: while
    // the harness ErrorLog is installed it swallows the golden failure
    // (and an expect failure then trips the binding's onError assertion
    // and hangs the run instead of reporting the diff). shutDown runs in
    // finally so a failing golden still unmounts cleanly.
    app.errors.uninstall();
    try {
      expect(
        frameworkErrors,
        isEmpty,
        reason: 'framework errors while rendering $file',
      );
      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('screens/$file.png'),
      );
    } finally {
      await shutDown(tester);
    }
  }

  for (final dark in [false, true]) {
    for (final route in routes) {
      testWidgets('golden ${_slug(route)} ${dark ? "dark" : "light"}', (
        tester,
      ) async {
        await shoot(
          tester,
          route,
          '${_slug(route)}_${dark ? "dark" : "light"}',
          dark: dark,
          size: const Size(393, 852),
        );
      });
    }
  }
  for (final dark in [false, true]) {
    for (final tab in [
      'home',
      'budget',
      'cards',
      'splits',
      'wealth',
      'activity',
    ]) {
      testWidgets('golden $tab typical ${dark ? "dark" : "light"}', (
        tester,
      ) async {
        await shoot(
          tester,
          '/$tab',
          'typical_${tab}_${dark ? "dark" : "light"}',
          dark: dark,
          size: const Size(393, 852),
          typical: true,
        );
      });
    }
  }
  for (final tab in ['home', 'budget', 'cards', 'splits', 'wealth']) {
    testWidgets('golden $tab small phone', (tester) async {
      await shoot(
        tester,
        '/$tab',
        '${tab}_se',
        dark: false,
        size: const Size(375, 667),
      );
    });
    testWidgets('golden $tab large text', (tester) async {
      await shoot(
        tester,
        '/$tab',
        '${tab}_large_text',
        dark: false,
        size: const Size(393, 852),
        scale: 1.6,
      );
    });
  }
}
