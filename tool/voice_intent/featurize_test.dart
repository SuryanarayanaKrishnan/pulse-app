// Turns generated sentences into the net's features with the app's own code,
// so training and the app can never disagree. Run by train.sh.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/engine/voice_intent_model.dart';
import 'package:pulse/core/engine/voice_words.dart';

VoiceContext contextOf(Map<String, dynamic> w) => VoiceContext(
  people: (w['people'] as List).cast(),
  goals: (w['goals'] as List).cast(),
  cards: [
    for (final c in (w['cards'] as List).cast<Map<String, dynamic>>())
      VoiceCardOption(
        id: c['id'] as String,
        issuer: c['issuer'] as String,
        name: c['name'] as String,
        last4: c['last4'] as String,
      ),
  ],
  accounts: [
    for (final a in (w['accounts'] as List).cast<Map<String, dynamic>>())
      VoiceAccountOption(
        id: a['id'] as String,
        name: a['name'] as String,
        currency: a['currency'] as String,
      ),
  ],
);

void main() {
  final src = Platform.environment['VOICE_SENTENCES'];
  final out = Platform.environment['VOICE_FEATURES'];
  test('features', skip: src == null || out == null, () {
    final lines = File(src!).readAsLinesSync();
    final names = [
      for (final w in (jsonDecode(lines.first) as Map)['worlds'] as List)
        VoiceNames(contextOf((w as Map).cast())),
    ];
    final sink = File(out!).openSync(mode: FileMode.write);
    final sw = Stopwatch()..start();
    for (final l in lines.skip(1)) {
      final r = jsonDecode(l) as Map;
      final t = voiceTokens(r['text'] as String);
      final ids = voiceFeatures(
        t,
        voiceUnits(t, names[r['w'] as int]),
        1 << 20,
      );
      sink.writeFromSync(
        Int32List.fromList([ids.length, ...ids]).buffer.asUint8List(),
      );
    }
    sink.closeSync();
    stdout.writeln('${lines.length - 1} sentences, ${sw.elapsedMilliseconds} ms');
  }, timeout: Timeout.none);
}
