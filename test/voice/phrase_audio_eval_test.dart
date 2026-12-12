// The voice phrase set, spoken: every phrase in test/voice/phrases in several
// voices (tool/voice_eval/gen_phrases.py), read by the app's own speech model
// with the app's own hints, then by the app's parser. Too big for CI, so it
// runs only when asked:
//
//   PHRASE_CLIPS=/tmp/clips flutter test test/voice/phrase_audio_eval_test.dart
//
// It writes what the model heard to $PHRASE_CLIPS/heard.json; with
// PHRASE_HEARD set to that file it re-scores without decoding again.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/features/voice/offline_asr.dart';

import 'phrase_set.dart';
import 'voice_clip_helpers.dart';

void main() {
  final dir = Platform.environment['PHRASE_CLIPS'];
  final heardFile = Platform.environment['PHRASE_HEARD'];
  test(
    'spoken phrase set',
    () async {
      final phrases = {for (final p in loadPhrases()) p.id: p};
      // Every reading of each clip, the hinted one first (as the app reads).
      Map<String, List<String>> heard;
      if (heardFile != null) {
        final raw = jsonDecode(File(heardFile).readAsStringSync()) as Map;
        heard = {
          for (final e in raw.entries)
            e.key as String: e.value is List
                ? (e.value as List).cast<String>()
                : [e.value as String],
        };
      } else {
        final engine = OfflineAsrEngine(libDir: await sherpaLibDir());
        await engine.prepare(
          Directory('assets/voice').absolute.path,
          voiceHints(people: phrasePeople),
        );
        heard = {};
        final files =
            Directory(dir!)
                .listSync()
                .whereType<File>()
                .where((f) => f.path.endsWith('.wav'))
                .toList()
              ..sort((a, b) => a.path.compareTo(b.path));
        for (final f in files) {
          heard[f.uri.pathSegments.last] = await engine.decodeAll(readWav(f));
        }
        File('$dir/heard.json').writeAsStringSync(jsonEncode(heard));
      }
      var right = 0;
      final byVoice = <String, List<int>>{};
      final wrong = <String>[];
      final names = heard.keys.toList()..sort();
      for (final clip in names) {
        final p = phrases[clip.split('_').first];
        if (p == null) continue;
        // The reading that makes the most whole payment, as the sheet picks.
        var d = parseVoiceEntry(
          heard[clip]!.first,
          knownPeople: phrasePeople,
          spoken: true,
        );
        for (final alt in heard[clip]!.skip(1)) {
          final a = parseVoiceEntry(
            alt,
            knownPeople: phrasePeople,
            spoken: true,
          );
          if (voiceDraftScore(a) > voiceDraftScore(d)) d = a;
        }
        final bad = p.check(d);
        final voice = clip.split('_').skip(1).join('_').replaceAll('.wav', '');
        final v = byVoice.putIfAbsent(voice, () => [0, 0]);
        v[1]++;
        if (bad == null) {
          right++;
          v[0]++;
        } else {
          wrong.add('$clip | "${p.text}" | heard ${heard[clip]} | $bad');
        }
      }
      final out = StringBuffer()
        ..writeln('Spoken phrases right: $right/${heard.length}')
        ..writeln(
          [
            for (final e in byVoice.entries)
              '${e.key} ${e.value[0]}/${e.value[1]}',
          ].join(', '),
        )
        ..writeAll(wrong, '\n');
      File('${dir ?? Directory.systemTemp.path}/score.txt')
          .writeAsStringSync(out.toString());
      // ignore: avoid_print
      print(out.toString().split('\n').take(2).join('\n'));
    },
    skip: dir == null && heardFile == null ? 'set PHRASE_CLIPS' : false,
    timeout: const Timeout(Duration(hours: 2)),
  );
}
