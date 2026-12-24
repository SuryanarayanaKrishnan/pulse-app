// Scores the understanding step on a labelled file:
//   VOICE_SET=<jsonl> flutter test test/voice/voice_intent_eval_test.dart
// Also: VOICE_HEARD=<json {id: [readings]}> scores what a recogniser heard;
// VOICE_MODE=baseline scores the old behaviour (every ready payment is
// saved), VOICE_MODE=rules the step without the net; VOICE_OUT=<file> gets
// the failures; VOICE_WORLD=<json> replaces test/voice/intent/world.json;
// VOICE_MODEL=<bin> replaces the app's model.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/engine/voice_intent_model.dart';
import 'package:pulse/core/engine/voice_understand.dart';
import 'package:pulse/core/utils/app_clock.dart';

import 'voice_intent_score.dart';

void main() {
  final env = Platform.environment;
  final set = env['VOICE_SET'];
  test('voice intent score', skip: set == null ? 'set VOICE_SET' : false, () {
    final world = jsonDecode(
      File(env['VOICE_WORLD'] ?? 'test/voice/intent/world.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    AppClock.source = () => DateTime.parse('${world['today']}T08:00:00Z');
    addTearDown(() => AppClock.source = DateTime.now);
    final heard = env['VOICE_HEARD'] == null
        ? null
        : (jsonDecode(File(env['VOICE_HEARD']!).readAsStringSync()) as Map)
              .cast<String, dynamic>();
    final mode = env['VOICE_MODE'] ?? 'new';
    final model = mode == 'new'
        ? VoiceIntentModel.fromBytes(
            File(
              env['VOICE_MODEL'] ?? VoiceIntentModel.asset,
            ).readAsBytesSync(),
          )
        : null;
    final rows = [
      for (final l in File(set!).readAsLinesSync())
        if (l.trim().isNotEmpty) jsonDecode(l) as Map<String, dynamic>,
    ];
    final tally = VoiceTally();
    final sw = Stopwatch();
    for (final r in rows) {
      final ctx = contextOfWorld(world, hasLast: r['has_last'] == true);
      final h = heard?[r['id']];
      if (heard != null && h == null) continue;
      final readings = [
        for (final x in h is List ? h : [h ?? r['text']]) '$x',
      ];
      sw.start();
      final cmd = switch (mode) {
        'baseline' => _old(readings.first, ctx),
        _ when readings.length == 1 => understandVoice(
          readings.first,
          ctx,
          model: model,
        ),
        _ => bestVoiceReading(readings, ctx, model: model),
      };
      sw.stop();
      tally.add(r, cmd, readings);
    }
    stdout.writeln(
      '${tally.table()}\n'
      '${(sw.elapsedMicroseconds / 1000 / rows.length).toStringAsFixed(2)} ms '
      'a sentence, mode $mode',
    );
    final out = env['VOICE_OUT'];
    if (out != null) {
      File(out).writeAsStringSync('${tally.failures.join('\n')}\n');
    }
  }, timeout: Timeout.none);
}

/// What voice did before: any sentence with an amount is saved.
VoiceCommand _old(String t, VoiceContext ctx) {
  final d = parseVoiceEntries(
    t,
    knownPeople: ctx.people,
    knownCards: ctx.cards,
    spoken: true,
    homeCurrency: ctx.homeCurrency,
  );
  return VoiceCommand(
    intent: d.first.ready ? VoiceIntent.log : VoiceIntent.none,
    transcript: t,
    drafts: d,
  );
}
