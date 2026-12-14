import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Golden comparator with a small tolerated diff area (dates in headers move
/// with the calendar; a changed layout must still fail).
///
/// A mismatch beyond [tolerance] throws [TestFailure], NOT FlutterError:
/// the golden matcher only converts TestFailure into a test failure, while
/// a FlutterError is routed to FlutterError.onError — which the QA harness
/// replaces with a collecting ErrorLog, so the mismatch would be silently
/// swallowed and stale masters would pass forever (#456).
class TolerantGoldenComparator extends LocalFileComparator {
  TolerantGoldenComparator(super.testFile, this.tolerance);
  final double tolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final r = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!r.passed && r.diffPercent <= tolerance) return true;
    if (!r.passed) {
      throw TestFailure(await generateFailureOutput(r, golden, basedir));
    }
    return true;
  }
}
