import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The paid plan is called Pro in everything people see (#709). Code keeps
/// the internal name Plus. This scans every string literal under lib/ for
/// the old name, outside brand names and the screens another piece of work
/// is rewriting.
void main() {
  // Rewritten by the intros/films work, which uses "Pro" (#709).
  const owned = {
    'lib/features/onboarding/welcome_screen.dart',
    'lib/features/plus/plus_screens.dart',
  };
  // Real names that contain "Plus": brands and a demo shop.
  final brand = RegExp(r'DISNEY|OSN|Disney|Grocer Plus', caseSensitive: true);
  final literal = RegExp(
    "r?'(?:[^'\\\\\\n]|\\\\.)*'"
    r'|r?"(?:[^"\\\n]|\\.)*"',
  );
  final oldName = RegExp(r'\bPlus\b|(?<![A-Za-z])PLUS(?![A-Za-z])');

  test('no user-facing "Plus" is left', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      if (owned.contains(path) || path.endsWith('.g.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (line.startsWith('//')) continue;
        for (final m in literal.allMatches(lines[i])) {
          final s = m.group(0)!;
          if (oldName.hasMatch(s) && !brand.hasMatch(s)) {
            hits.add('$path:${i + 1}: $s');
          }
        }
      }
    }
    expect(hits, isEmpty, reason: 'Say "Pro", not "Plus" (#709)');
  });
}
