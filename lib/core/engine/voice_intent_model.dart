/// The small net that says what a spoken sentence wants. Trained by
/// `tool/voice_intent/train.py` on made-up sentences; the weights are
/// `assets/voice_intent/intent.bin`. Plain Dart and integer sums: no
/// download, no plugin, a fraction of a millisecond.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'voice_words.dart';

/// What the net tells apart. Finer than `VoiceIntent`: the direction of the
/// money is part of what was said.
enum VoiceSense {
  expense,
  income,
  settleIn,
  settleOut,
  transfer,
  bill,
  split,
  correct,
  delete,
  ask,
  open,
  change,
  cancel,
  none,
}

/// Topics of a question, by the net's label order.
const voiceTopics = [
  'spend',
  'budget',
  'bill_due',
  'best_card',
  'subscriptions',
  'goals',
  'net_worth',
  'cashback',
  'recent',
  'afford',
  'owed',
  'income',
  'other',
];

class VoiceSenseScores {
  VoiceSenseScores(this.sense, this.topic);

  /// Probability of each [VoiceSense], by index.
  final List<double> sense;

  /// Probability of each of [voiceTopics], for a question.
  final List<double> topic;

  double of(VoiceSense s) => sense[s.index];
  List<VoiceSense> get ranked =>
      [...VoiceSense.values]..sort((a, b) => of(b).compareTo(of(a)));
  String get bestTopic => voiceTopics[_argmax(topic)];
}

int _argmax(List<double> v) {
  var b = 0;
  for (var i = 1; i < v.length; i++) {
    if (v[i] > v[b]) b = i;
  }
  return b;
}

class VoiceIntentModel {
  VoiceIntentModel._(
    this._dims,
    this._hidden,
    this._scale,
    this._w,
    this._bias,
    this._heads,
    this._temp,
  );

  static const asset = 'assets/voice_intent/intent.bin';

  /// Reads the asset's bytes. Throws [FormatException] when they are not a
  /// model this version can read.
  factory VoiceIntentModel.fromBytes(Uint8List bytes) {
    if (bytes.length < 8 ||
        bytes[0] != 0x50 ||
        bytes[1] != 0x56 ||
        bytes[2] != 0x49 ||
        bytes[3] != 0x31) {
      throw const FormatException('not a voice intent model');
    }
    final n = ByteData.sublistView(bytes).getUint32(4, Endian.little);
    final head = jsonDecode(
      utf8.decode(bytes.sublist(8, 8 + n)),
    ) as Map<String, dynamic>;
    final dims = head['dims'] as int, hidden = head['hidden'] as int;
    final senses = (head['senses'] as List).cast<String>();
    final topics = (head['topics'] as List).cast<String>();
    if (bytes.length != 8 + n + dims * hidden ||
        senses.join() != VoiceSense.values.map((s) => s.name).join() ||
        topics.join() != voiceTopics.join()) {
      throw const FormatException('voice intent model of another version');
    }
    List<double> row(dynamic l) => [
      for (final x in l as List) (x as num).toDouble(),
    ];
    return VoiceIntentModel._(
      dims,
      hidden,
      (head['scale'] as num).toDouble(),
      Int8List.sublistView(bytes, 8 + n),
      row(head['bias']),
      [
        for (final h in head['heads'] as List)
          (
            v: [for (final r in (h as Map)['v'] as List) row(r)],
            c: row(h['c']),
          ),
      ],
      (head['temp'] as num).toDouble(),
    );
  }

  final int _dims, _hidden;
  final double _scale, _temp;
  final Int8List _w;
  final List<double> _bias;
  final List<({List<List<double>> v, List<double> c})> _heads;

  VoiceSenseScores score(List<String> tokens, List<VoiceUnit> units) {
    final ids = voiceFeatures(tokens, units, _dims);
    final acc = List<int>.filled(_hidden, 0);
    for (final id in ids) {
      final o = id * _hidden;
      for (var k = 0; k < _hidden; k++) {
        acc[k] += _w[o + k];
      }
    }
    final s = ids.isEmpty ? 0.0 : _scale / math.sqrt(ids.length);
    final h = [
      for (var k = 0; k < _hidden; k++) math.max(0.0, acc[k] * s + _bias[k]),
    ];
    List<double> head(int i) {
      final e = _heads[i];
      final z = [
        for (var l = 0; l < e.c.length; l++)
          () {
            var x = e.c[l];
            for (var k = 0; k < _hidden; k++) {
              x += h[k] * e.v[l][k];
            }
            return x / _temp;
          }(),
      ];
      final m = z.reduce(math.max);
      final p = [for (final x in z) math.exp(x - m)];
      final t = p.fold(0.0, (a, b) => a + b);
      return [for (final x in p) x / t];
    }

    return VoiceSenseScores(head(0), head(1));
  }
}

const _slotMarks = {
  VoiceUnitKind.number: '<n>',
  VoiceUnitKind.last4: '<4>',
  VoiceUnitKind.person: '<p>',
  VoiceUnitKind.shop: '<s>',
  VoiceUnitKind.bank: '<b>',
  VoiceUnitKind.cardName: '<c>',
  VoiceUnitKind.card: '<c>',
  VoiceUnitKind.account: '<a>',
  VoiceUnitKind.ordinal: '<o>',
  VoiceUnitKind.weekday: '<d>',
  VoiceUnitKind.currency: r'<$>',
  VoiceUnitKind.goal: '<g>',
};

/// FNV-1a over the letters, in steps that stay exact on the web too.
int _hash(String s) {
  var h = 2166136261;
  void mix(int b) {
    h = (h ^ b) & 0xFFFFFFFF;
    h = (h * 403 + (h & 0xFF) * 16777216) % 4294967296;
  }

  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    mix(c & 0xFF);
    if (c > 0xFF) mix(c >> 8);
  }
  return h ^ (h >> 15);
}

/// The features of a sentence as ids below [dims] (a power of two): its words
/// with names swapped for marks, their neighbours, letter groups, and the
/// order of the ideas in it ([voiceCues]).
List<int> voiceFeatures(List<String> tokens, List<VoiceUnit> units, int dims) {
  final f = <String>{};
  final a = [for (final u in units) _slotMarks[u.kind] ?? u.text];
  final b = ['^', ...a, r'$'];
  for (final x in a) {
    f.add('u$x');
  }
  for (var i = 0; i + 1 < b.length; i++) {
    f.add('b${b[i]} ${b[i + 1]}');
    if (i + 2 < b.length) {
      f.add('t${b[i]} ${b[i + 1]} ${b[i + 2]}');
      f.add('s${b[i]} ${b[i + 2]}');
    }
  }
  // The sentence as a row of ideas and names, plain words left out.
  final cues = voiceCues(tokens);
  final row = <(int, String)>[
    for (final c in cues) (c.at, c.cue),
    for (final u in units)
      if (u.kind != VoiceUnitKind.word)
        (u.start, _slotMarks[u.kind] ?? '<${u.kind.name}>'),
  ]..sort((x, y) => x.$1 != y.$1 ? x.$1 - y.$1 : x.$2.compareTo(y.$2));
  final r = ['^', for (final e in row) e.$2, r'$'];
  final names = r.toSet().toList();
  for (final x in names) {
    f.add('i$x');
  }
  for (var i = 0; i + 1 < r.length; i++) {
    f.add('j${r[i]} ${r[i + 1]}');
    if (i + 2 < r.length) f.add('k${r[i]} ${r[i + 1]} ${r[i + 2]}');
  }
  names.sort();
  for (var i = 0; i < names.length; i++) {
    for (var j = i + 1; j < names.length; j++) {
      f.add('p${names[i]} ${names[j]}');
    }
  }
  // The ideas alone, in order.
  final only = [
    '^',
    ...{for (final c in cues) c.cue},
    r'$',
  ];
  for (var i = 0; i + 1 < only.length; i++) {
    f.add('q${only[i]} ${only[i + 1]}');
  }
  final numbers = units.where((u) => u.kind == VoiceUnitKind.number).length;
  f
    ..add('m${math.min(3, numbers)}')
    ..add('l${math.min(7, units.length ~/ 2)}');
  const plain = {
    VoiceUnitKind.word,
    VoiceUnitKind.thing,
    VoiceUnitKind.categoryName,
    VoiceUnitKind.screen,
    VoiceUnitKind.period,
    VoiceUnitKind.day,
    VoiceUnitKind.maybeShop,
  };
  for (final u in units) {
    if (!plain.contains(u.kind)) continue;
    for (final w in u.text.split(' ')) {
      final x = '_${w}_';
      for (final n in const [3, 4]) {
        for (var i = 0; i + n <= x.length; i++) {
          f.add('g${x.substring(i, i + n)}');
        }
      }
    }
  }
  final ids = {for (final x in f) _hash(x) & (dims - 1)}.toList()..sort();
  return ids;
}
