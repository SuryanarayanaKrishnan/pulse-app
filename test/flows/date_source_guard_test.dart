import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The two slips behind this app's period bugs, caught at the source:
///
///  * "today" read from the system clock inside data code, so one screen and
///    the repository can disagree about what day it is (and tests cannot pin
///    it). Data code asks `AppClock.now()`.
///  * a calendar day taken from a phone-local DateTime, which is the wrong
///    day for a traveller or a late-night payment. Dates are Dubai's:
///    `toDubaiDate(dt)`.
///
/// If this fails you added one of them. Use the helper, or, if it is truly an
/// instant (a deletedAt stamp, a notification delay), say so on the line with
/// `// instant`.
void main() {
  Iterable<File> dartFiles(String dir) =>
      Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));

  bool skip(String path) =>
      path.contains('mock_repository') ||
      path.contains('/api/') ||
      path.contains('demo_') ||
      path.endsWith('app_clock.dart');

  test('data code reads today from AppClock, not the system clock', () {
    final bad = <String>[];
    final instant = RegExp(
      r'(toUtc\(\)|\.add\(|microsecondsSinceEpoch|millisecondsSinceEpoch|// instant)',
    );
    for (final f in dartFiles('lib/data')) {
      if (skip(f.path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('DateTime.now()') &&
            !instant.hasMatch(lines[i]) &&
            !lines[i].trimLeft().startsWith('//')) {
          bad.add('${f.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(bad, isEmpty, reason: 'use AppClock.now()\n${bad.join('\n')}');
  });

  test('calendar days come from Dubai, not the phone zone', () {
    final bad = <String>[];
    final local = RegExp(r'CalDate\((\w+)\.year, \1\.month, \1\.day\)');
    for (final dir in ['lib/data', 'lib/features', 'lib/core']) {
      for (final f in dartFiles(dir)) {
        if (skip(f.path) || f.path.endsWith('engine/dates.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (local.hasMatch(lines[i]) && !lines[i].contains('// local')) {
            bad.add('${f.path}:${i + 1}: ${lines[i].trim()}');
          }
        }
      }
    }
    // Known, reviewed: dates typed by the person or parsed out of a document
    // are already calendar days, not instants.
    const reviewed = [
      'lib/features/wealth/wealth_widgets.dart',
      'lib/data/local/tabby_instalments_store.dart',
      'lib/core/engine/tabby_schedule_parser.dart',
      'lib/data/local/statement_service.dart',
      'lib/core/engine/statement_import.dart',
    ];
    final fresh = [
      for (final b in bad)
        if (!reviewed.any(b.startsWith)) b,
    ];
    expect(fresh, isEmpty, reason: 'use toDubaiDate(dt)\n${fresh.join('\n')}');
  });

  test('a limit is never filed under the calendar month directly', () {
    // setBudget once did `_monthKey(today.year, today.month)`, filing the
    // limit where no screen with a payday looks. Limits go under the budget
    // month: payCycleOn(...).key.
    final src = File('lib/data/local/local_repository.dart').readAsStringSync();
    final writes = RegExp(r'_monthKey\(today\.year, today\.month\)')
        .allMatches(src)
        .length;
    // One use remains, to *read* the calendar key for the carry-back check.
    expect(writes, lessThanOrEqualTo(1));
  });
}
