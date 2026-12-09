// Every phrase in the voice phrase set, read word-perfect, saves right: the
// parser's half of "voice logging works". The audio half is
// offline_model_clips_test.dart and tool/voice_eval.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';

import 'phrase_set.dart';

void main() {
  test('every phrase in the set saves right, first use (no history)', () {
    final fails = <String>[];
    for (final p in loadPhrases()) {
      final d = parseVoiceEntry(p.text, knownPeople: phrasePeople);
      final bad = p.check(d);
      if (bad != null) fails.add('${p.id} "${p.text}": $bad');
    }
    expect(fails, isEmpty, reason: fails.join('\n'));
  });
}
