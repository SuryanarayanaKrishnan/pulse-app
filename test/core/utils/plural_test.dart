import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/plural.dart';

void main() {
  test('one is singular, everything else is plural', () {
    expect(counted(0, 'day'), '0 days');
    expect(counted(1, 'day'), '1 day');
    expect(counted(2, 'day'), '2 days');
    expect(counted(1, 'category', 'categories'), '1 category');
    expect(counted(3, 'person', 'people'), '3 people');
  });

  test('no screen prints a day count beside a fixed "days"', () {
    // "1 days left" (#734). A line that already asked "is it 1?" within the
    // few lines before is fine; a window that is always long is listed.
    final count = RegExp(
      r'''\$\{?[A-Za-z_.!()]*([dD]aysLeft|[dD]aysAway|inDays|silentDays|daysToQualify)[A-Za-z_.!()]*\}? days\b''',
    );
    final asked = RegExp(r'== 1\b|\b1 =>');
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!count.hasMatch(lines[i])) continue;
        final before = lines.sublist(i < 4 ? 0 : i - 4, i + 1).join('\n');
        if (!asked.hasMatch(before)) bad.add('${f.path}:${i + 1}');
      }
    }
    expect(bad, isEmpty, reason: 'use counted(n, \'day\')');
  });
}
