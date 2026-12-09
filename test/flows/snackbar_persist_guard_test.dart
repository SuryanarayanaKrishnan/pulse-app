import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A SnackBar with an action (Undo, Open...) stays up until someone closes it
/// unless it says `persist: false`, and every later note waits behind it.
/// Release QA found "Accepted 4 · Undo" still on screen minutes later, hiding
/// "That statement is already in Pulse." (2026-12-09).
void main() {
  test('every SnackBar with an action goes away on its own', () {
    final offenders = <String>[];
    final start = RegExp(r'\bSnackBar\(');
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final s = f.readAsStringSync();
      for (final m in start.allMatches(s)) {
        var depth = 1;
        var j = m.end;
        while (depth > 0 && j < s.length) {
          final c = s[j];
          if (c == '(') depth++;
          if (c == ')') depth--;
          j++;
        }
        final body = s.substring(m.end, j);
        if (body.contains('SnackBarAction') && !body.contains('persist:')) {
          final line = '\n'.allMatches(s.substring(0, m.start)).length + 1;
          offenders.add('${f.path}:$line');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'add persist: false to these');
  });
}
