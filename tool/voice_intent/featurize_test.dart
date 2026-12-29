// Turns generated sentences into the net's features with the app's own code,
// so training and the app can never disagree. Run by train.sh.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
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
    // The words phrases are made of, spelt the way the app reads them.
    final words = {
      for (final w in ((jsonDecode(lines.first) as Map)['vocab'] as List))
        ...voiceTokens(w as String),
    };
    File('${out!}.words').writeAsStringSync((words.toList()..sort()).join(' '));
    final sink = File(out).openSync(mode: FileMode.write);
    final tags = File('$out.tags').openSync(mode: FileMode.write);
    final r0 = Random(3);
    final sw = Stopwatch()..start();
    for (final (n, l) in lines.skip(1).indexed) {
      final r = jsonDecode(l) as Map;
      final real = r['set'] != null;
      final text = r['text'] as String;
      final t = voiceTokens(text);
      final units = voiceUnits(t, names[r['w'] as int]);
      final ids = voiceFeatures(t, units, 1 << 20);
      sink.writeFromSync(
        Int32List.fromList([ids.length, ...ids]).buffer.asUint8List(),
      );
      final spans = [
        for (final s in r['spans'] as List)
          (
            at: voiceTokens(text.substring(0, (s as List)[0] as int)).length,
            end: voiceTokens(text.substring(0, s[1] as int)).length,
            label: 1 + 2 * 'STPL'.indexOf(s[2] as String),
          ),
      ];
      if (real
          ? r['tags'] != true
          : r0.nextDouble() > (spans.length > 1 ? .5 : .25)) {
        continue;
      }
      // In some sentences the word lists know no shop and no thing.
      final hide = r0.nextDouble() < .3 && r['first'] != true;
      final us = [
        for (final u in units)
          if (hide &&
              const {
                VoiceUnitKind.shop,
                VoiceUnitKind.maybeShop,
                VoiceUnitKind.thing,
              }.contains(u.kind) &&
              u.text.split(' ').length == u.end - u.start)
            for (final (i, w) in u.text.split(' ').indexed)
              VoiceUnit(w, const {}, u.start + i, u.start + i + 1)
          else
            u,
      ];
      final fs = voiceTagFeatures(us, words, 1 << 20);
      final row = <int>[];
      for (final (i, u) in us.indexed) {
        var label = 0;
        for (final s in spans) {
          if (u.start < s.at || u.start >= s.end) continue;
          final first = i == 0 || us[i - 1].start < s.at;
          label = first ? s.label : s.label + 1;
        }
        row.addAll([n, label, fs[i].length, ...fs[i]]);
      }
      tags.writeFromSync(Int32List.fromList(row).buffer.asUint8List());
    }
    sink.closeSync();
    tags.closeSync();
    stdout.writeln(
      '${lines.length - 1} sentences, ${sw.elapsedMilliseconds} ms',
    );
  }, timeout: Timeout.none);
}
