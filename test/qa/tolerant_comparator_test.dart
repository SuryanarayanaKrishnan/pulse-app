import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'tolerant_comparator.dart';

/// Regression for #456: golden mismatches must FAIL the test, not be
/// swallowed by the QA harness ErrorLog.
void main() {
  final comparator = TolerantGoldenComparator(
    Uri.file('${Directory.current.path}/test/qa/screens_golden_test.dart'),
    0.01,
  );
  final home = File('test/qa/screens/home_light.png').readAsBytesSync();

  test('identical image passes', () async {
    expect(
      await comparator.compare(home, Uri.parse('screens/home_light.png')),
      isTrue,
    );
  });

  test('mismatch beyond tolerance throws TestFailure', () async {
    final other = File('test/qa/screens/budget_light.png').readAsBytesSync();
    await expectLater(
      comparator.compare(other, Uri.parse('screens/home_light.png')),
      throwsA(isA<TestFailure>()),
    );
  });
}
