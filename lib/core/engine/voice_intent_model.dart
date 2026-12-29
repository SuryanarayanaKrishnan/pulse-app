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

/// Categories of a payment, by the net's label order.
const voiceCategoryLabels = [
  'groceries',
  'dining',
  'transport',
  'shopping',
  'entertainment',
  'utilities',
  'telecom',
  'health',
  'travel',
  'education',
  'fixed_expenses',
  'other',
];

class VoiceSenseScores {
  VoiceSenseScores(
    this.sense,
    this.topic, [
    this.category = const [],
    this.several = 0,
  ]);

  /// Probability of each [VoiceSense], by index.
  final List<double> sense;

  /// Probability of each of [voiceTopics], for a question.
  final List<double> topic;

  /// Probability of each of [voiceCategoryLabels], for a payment; empty
  /// without the net.
  final List<double> category;

  /// Probability that a payment is several.
  final double several;

  /// The category the whole sentence sounds like, when it is at least [sure].
  String? likelyCategory(double sure) {
    if (category.isEmpty) return null;
    final i = _argmax(category);
    return category[i] >= sure ? voiceCategoryLabels[i] : null;
  }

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

/// One hashed net: the rows of its features summed, one hidden layer, then a
/// row of labels for each head.
class _Net {
  _Net(this.dims, this._hidden, this._scale, this._w, this._bias, this._heads);

  factory _Net.of(Map<String, dynamic> h, Uint8List bytes, int at) {
    final dims = h['dims'] as int, hidden = h['hidden'] as int;
    if (bytes.length < at + dims * hidden) {
      throw const FormatException('voice intent model cut short');
    }
    Float64List row(dynamic l) => Float64List.fromList([
      for (final x in l as List) (x as num).toDouble(),
    ]);
    return _Net(
      dims,
      hidden,
      (h['scale'] as num).toDouble(),
      Int8List.sublistView(bytes, at, at + dims * hidden),
      row(h['bias']),
      [
        for (final e in h['heads'] as List)
          (
            v: [for (final r in (e as Map)['v'] as List) row(r)],
            c: row(e['c']),
          ),
      ],
    );
  }

  final int dims, _hidden;
  final double _scale;
  final Int8List _w;
  final Float64List _bias;
  final List<({List<Float64List> v, Float64List c})> _heads;

  int get size => dims * _hidden;

  Float64List hidden(List<int> ids) {
    final acc = Int32List(_hidden);
    for (final id in ids) {
      final o = id * _hidden;
      for (var k = 0; k < _hidden; k++) {
        acc[k] += _w[o + k];
      }
    }
    final s = ids.isEmpty ? 0.0 : _scale / math.sqrt(ids.length);
    final h = Float64List(_hidden);
    for (var k = 0; k < _hidden; k++) {
      h[k] = math.max(0, acc[k] * s + _bias[k]);
    }
    return h;
  }

  /// Probabilities of head [i]'s labels.
  List<double> head(int i, Float64List h, [double temp = 1]) {
    final e = _heads[i];
    final z = Float64List(e.c.length);
    for (var l = 0; l < z.length; l++) {
      var x = e.c[l];
      final v = e.v[l];
      for (var k = 0; k < _hidden; k++) {
        x += h[k] * v[k];
      }
      z[l] = x / temp;
    }
    final m = z.reduce(math.max);
    var t = 0.0;
    for (var l = 0; l < z.length; l++) {
      t += z[l] = math.exp(z[l] - m);
    }
    return [for (final x in z) x / t];
  }
}

/// What a run of units is: a shop, a thing bought, a person, or a place that
/// is not a shop.
enum VoiceSpanKind { shop, thing, person, place }

/// Units from [at] to before [end] are one name, with probability [p].
typedef VoiceSpan = ({VoiceSpanKind kind, int at, int end, double p});

class VoiceIntentModel {
  VoiceIntentModel._(this._net, this._temp, this._tags, this._words);

  static const asset = 'assets/voice_intent/intent.bin';

  /// Reads the asset's bytes. Throws [FormatException] when they are not a
  /// model this version can read.
  factory VoiceIntentModel.fromBytes(Uint8List bytes) {
    if (bytes.length < 8 ||
        bytes[0] != 0x50 ||
        bytes[1] != 0x56 ||
        bytes[2] != 0x49 ||
        bytes[3] != 0x32) {
      throw const FormatException('not a voice intent model');
    }
    final n = ByteData.sublistView(bytes).getUint32(4, Endian.little);
    final head = jsonDecode(
      utf8.decode(bytes.sublist(8, 8 + n)),
    ) as Map<String, dynamic>;
    final senses = (head['senses'] as List).cast<String>();
    final topics = (head['topics'] as List).cast<String>();
    if (senses.join() != VoiceSense.values.map((s) => s.name).join() ||
        topics.join() != voiceTopics.join() ||
        (head['cats'] as List?)?.join() != voiceCategoryLabels.join()) {
      throw const FormatException('voice intent model of another version');
    }
    final net = _Net.of((head['intent'] as Map).cast(), bytes, 8 + n);
    final tags = _Net.of((head['tags'] as Map).cast(), bytes, 8 + n + net.size);
    return VoiceIntentModel._(net, (head['temp'] as num).toDouble(), tags, {
      ...(head['words'] as String).split(' '),
    });
  }

  final _Net _net, _tags;
  final double _temp;

  /// The words that phrases are made of; any other word may be a name.
  final Set<String> _words;

  /// Whether [word] is one of the words phrases are made of.
  bool knows(String word) => _words.contains(word);

  VoiceSenseScores score(List<String> tokens, List<VoiceUnit> units) {
    final h = _net.hidden(voiceFeatures(tokens, units, _net.dims));
    return VoiceSenseScores(
      _net.head(0, h, _temp),
      _net.head(1, h),
      _net.head(2, h),
      _net.head(3, h).last,
    );
  }

  /// How much each unit looks like part of a shop's name.
  static double _shopOf(List<double> p) => p[1] + p[2];

  /// The names in a sentence. Label 0 is "no name"; then a first and a
  /// further unit for each [VoiceSpanKind].
  ({List<VoiceSpan> spans, List<double> shop}) names(List<VoiceUnit> units) {
    if (units.isEmpty) return (spans: const [], shop: const []);
    const labels = 9;
    final p = [
      for (final f in voiceTagFeatures(units, _words, _tags.dims))
        _tags.head(0, _tags.hidden(f)),
    ];
    // The likeliest row of labels in which nothing goes on that never began.
    var best = [
      for (var l = 0; l < labels; l++)
        l > 0 && l.isEven ? -1e9 : math.log(p[0][l] + 1e-9),
    ];
    final from = <List<int>>[];
    for (var i = 1; i < units.length; i++) {
      var any = 0;
      for (var l = 1; l < labels; l++) {
        if (best[l] > best[any]) any = l;
      }
      final row = List.filled(labels, any), next = List.filled(labels, 0.0);
      for (var l = 0; l < labels; l++) {
        if (l > 0 && l.isEven) row[l] = best[l] > best[l - 1] ? l : l - 1;
        next[l] = best[row[l]] + math.log(p[i][l] + 1e-9);
      }
      from.add(row);
      best = next;
    }
    final tag = List.filled(units.length, _argmax(best));
    for (var i = units.length - 1; i > 0; i--) {
      tag[i - 1] = from[i - 1][tag[i]];
    }
    final out = <VoiceSpan>[];
    for (var i = 0; i < tag.length; i++) {
      if (tag[i] == 0) continue;
      final k = (tag[i] - 1) ~/ 2;
      double at(int j) => p[j][2 * k + 1] + p[j][2 * k + 2];
      var end = i + 1, sum = at(i);
      while (end < tag.length && tag[end] == 2 * k + 2) {
        sum += at(end++);
      }
      out.add((
        kind: VoiceSpanKind.values[k],
        at: i,
        end: end,
        p: sum / (end - i),
      ));
      i = end - 1;
    }
    return (spans: out, shop: [for (final x in p) _shopOf(x)]);
  }
}

/// For each unit, what stands in it and around it, as ids below [dims].
/// [words] are the ones phrases are made of; the rest only show their shape.
List<List<int>> voiceTagFeatures(
  List<VoiceUnit> units,
  Set<String> words,
  int dims,
) {
  final n = units.length;
  final m = [
    for (final u in units)
      u.kind == VoiceUnitKind.word || u.kind == VoiceUnitKind.maybeShop
          ? (words.contains(u.text) ? u.text : '<?>')
          : _slotMarks[u.kind] ?? '<${u.kind.name}>',
  ];
  String at(int i) => i < 0
      ? (i == -1 ? '^' : '')
      : i < n
      ? m[i]
      : i == n
      ? r'$'
      : '';
  final all = {
    for (final u in units)
      if (u.kind != VoiceUnitKind.word) u.kind.name,
  };
  final firstNumber = units.indexWhere((u) => u.number != null);
  return [
    for (final (i, u) in units.indexed)
      () {
        final f = <String>[
          for (var j = -4; j <= 4; j++) 'w$j ${at(i + j)}',
          'a${at(i - 1)} ${at(i)}',
          'b${at(i)} ${at(i + 1)}',
          'c${at(i - 2)} ${at(i - 1)}',
          'd${at(i + 1)} ${at(i + 2)}',
          'e${at(i - 1)} ${at(i + 1)}',
          'f${at(i - 1)} ${at(i)} ${at(i + 1)}',
          'h${at(i - 2)} ${at(i - 1)} ${at(i)}',
          'i${at(i)} ${at(i + 1)} ${at(i + 2)}',
          'n${firstNumber < 0 ? 0 : (firstNumber - i).sign}',
          'l${math.min(6, n ~/ 2)}',
          for (final k in u.can.keys) 'k${k.name}',
          for (final k in all) 'o$k ${u.kind == VoiceUnitKind.word}',
          't${u.text}',
        ];
        for (final w in u.text.split(' ')) {
          final x = '_${w}_';
          for (final g in const [3, 4, 5]) {
            for (var j = 0; j + g <= x.length; j++) {
              f.add('g${x.substring(j, j + g)}');
            }
          }
        }
        return {for (final x in f) _hash(x) & (dims - 1)}.toList()..sort();
      }(),
  ];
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
