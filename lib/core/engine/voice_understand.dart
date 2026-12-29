/// Works out what a spoken sentence asks for before anything is saved:
/// English, Hinglish, Hindi and Arabic, typed or as a recogniser wrote it.
/// Pure Dart, no network. See docs/VOICE_INTENT.md.
///
/// words -> units (`voice_words.dart`) -> what is wanted
/// (`voice_intent_model.dart`, or plain rules without it) -> the details,
/// read by rules here -> act, or one question when acting could be wrong.
library;

import 'dart:math' as math;

import '../utils/app_clock.dart';
import 'dates.dart';
import 'merchants.dart';
import 'types.dart' show Direction;
import 'voice_command.dart';
import 'voice_entry.dart';
import 'voice_intent_model.dart';
import 'voice_lexicon.dart';
import 'voice_words.dart';

/// Below this the sentence could mean two things: ask which.
const _sure = .5;

/// What [text] asks for. Never throws and never touches the ledger. Without
/// [model] only sentences the rules are certain about come back ready to act
/// on.
VoiceCommand understandVoice(
  String text,
  VoiceContext ctx, {
  VoiceIntentModel? model,
}) {
  final s = _Sentence(voicePlainScript(text), ctx, model);
  if (s.units.isEmpty) return _plain(VoiceIntent.none, s);
  final scores = _judge(s, model);
  final ranked = scores.ranked;
  final reader = _Reader(s, scores);
  final bare = reader.bare();
  if (bare != null) return bare;
  if (reader.vague) {
    return _withAsk(
      _plain(VoiceIntent.none, s, .5),
      VoiceAsk.intent,
      maybe: const [VoiceIntent.log, VoiceIntent.correctLast],
    );
  }
  final top = reader.meant(ranked.first);
  if (top == null) return _plain(VoiceIntent.none, s, .6);
  final p = math.max(scores.of(top), top == ranked.first ? 0.0 : .55);
  final cmd = reader.read(top, p);
  if (cmd.ask == null && reader.doubtful(top, p)) {
    final other = _intentOf(ranked[ranked.first == top ? 1 : 0]);
    return _withAsk(
      cmd,
      VoiceAsk.intent,
      maybe: [cmd.intent, other == cmd.intent ? VoiceIntent.none : other],
    );
  }
  if (cmd.ask != null || p >= _sure || !_acts(cmd.intent)) return cmd;
  // Two meanings are close. The likelier ones, as different commands.
  final maybe = <VoiceIntent>[];
  for (final r in ranked) {
    final i = _intentOf(r);
    if (scores.of(r) < .08 || maybe.length == 3) break;
    if (!maybe.contains(i)) maybe.add(i);
  }
  if (maybe.length < 2) return cmd;
  return _withAsk(cmd, VoiceAsk.intent, maybe: maybe);
}

/// Fills the gap [pending] asks about with [answer]. Nothing said before is
/// lost. When the answer does not settle it, [VoiceCommand.ask] stays set;
/// when the answer is a whole new sentence, that sentence is read instead.
VoiceCommand answerVoiceAsk(
  VoiceCommand pending,
  String answer,
  VoiceContext ctx, {
  VoiceIntentModel? model,
}) {
  final ask = pending.ask;
  if (ask == null) return pending;
  final a = _Sentence(answer, ctx, model);
  // "Uh", "hmm": still thinking.
  if (a.tokens.every(_Reader._pause.contains)) return pending;
  if (ask == VoiceAsk.intent) return _answerIntent(pending, a, ctx, model);
  final filled = _fill(pending, ask, a);
  if (filled != null) return filled;
  final scores = _judge(a, model);
  final top = scores.ranked.first;
  if (scores.of(top) < .6) return pending;
  if (top == VoiceSense.cancel) return _plain(VoiceIntent.cancel, a);
  if (a.units.length < 3 || top == VoiceSense.none) return pending;
  final fresh = _Reader(a, scores).read(top, scores.of(top));
  return fresh.ask == null ? fresh : pending;
}

/// The best command among a recogniser's readings of one sentence, its best
/// guess first. A reading counts for more when others agree with what it
/// wants, when its words are real words and when nothing in it is missing.
/// An amount two readings agree on wins; when good readings disagree on it,
/// the amount is asked. Names the person owns or a well-known shop heard in
/// another reading replace an unknown one that sounds like them.
VoiceCommand bestVoiceReading(
  List<String> readings,
  VoiceContext ctx, {
  VoiceIntentModel? model,
}) {
  final names = VoiceNames(ctx);
  readings = _mended([for (final r in readings) voicePlainScript(r)], names);
  final all = <({VoiceCommand c, double w})>[];
  final at = <String, int>{};
  // A recogniser that knows only English writes Hindi and Arabic as English
  // noise: what the other one wrote in its own letters counts for more.
  final native = readings.any(
    (t) => _ownLetters(t) && _realWords(t, names, model) >= .6,
  );
  for (final t in readings) {
    if (t.trim().isEmpty) continue;
    // Later guesses of the same recogniser differ in a word or two; two
    // recognisers that hear the same are worth more. One of them writes in
    // capitals only.
    final near = all.any(
      (x) =>
          _capitals(x.c.transcript) == _capitals(t) &&
          _alike(x.c.transcript, t),
    );
    final w =
        _realWords(t, names, model) *
        (near ? .35 : 1) *
        (native && !_ownLetters(t) ? .3 : 1);
    final same = at[voiceKey(t)];
    if (same != null) {
      all[same] = (c: all[same].c, w: all[same].w + w);
      continue;
    }
    at[voiceKey(t)] = all.length;
    all.add((c: understandVoice(t.trim(), ctx, model: model), w: w));
  }
  if (all.isEmpty) {
    return const VoiceCommand(intent: VoiceIntent.none, transcript: '');
  }
  if (all.length == 1) return all.first.c;
  final votes = <VoiceIntent, double>{};
  for (final x in all) {
    votes[x.c.intent] = (votes[x.c.intent] ?? 0) + x.c.confidence * x.w;
  }
  final total = votes.values.fold(1e-9, (a, b) => a + b);
  var best = all.first;
  var top = -1e9;
  for (final (i, x) in all.indexed) {
    final score =
        votes[x.c.intent]! / total +
        .5 * x.c.confidence +
        _wholeness(x.c) +
        1.2 * x.w.clamp(.35, 1) -
        .03 * i;
    if (score > top) (best, top) = (x, score);
  }
  final peers = [
    for (final x in all)
      if (x.c.intent == best.c.intent &&
          !identical(x.c, best.c) &&
          x.w >= best.w * .3)
        x,
  ];
  final out = _heardApart(
    _agreed(_filled(best.c, peers, ctx), best.w, peers),
    readings,
    ctx,
  );
  // Mostly noise: do not save what a few chance words seem to say.
  if (out.ask == null &&
      _acts(out.intent) &&
      _realWords(out.transcript, names, model) < _noise) {
    return _withAsk(
      out,
      VoiceAsk.intent,
      maybe: [out.intent, VoiceIntent.none],
    );
  }
  return out;
}

/// Asks who or where when only one recogniser heard a name nobody knows and
/// the other heard something that sounds nothing like it.
VoiceCommand _heardApart(
  VoiceCommand c,
  List<String> readings,
  VoiceContext ctx,
) {
  if (c.ask != null || !_acts(c.intent)) return c;
  final others = [
    for (final r in readings)
      if (r.trim().isNotEmpty &&
          !(_capitals(r) == _capitals(c.transcript) && _alike(r, c.transcript)))
        r,
  ];
  if (others.isEmpty) return c;
  bool apart(String name, double most) =>
      others.every((r) => voiceSoundWithin(name, r) > most);
  for (final p in [
    ?c.person,
    ...c.people,
    for (final d in c.drafts) ...[...d.splitWith, ?d.paidBy],
  ]) {
    final k = voiceKey(p);
    if (ctx.people.contains(p) ||
        k.split(' ').any((w) => _Reader._relation.contains(w)) ||
        voiceFirstName(k)) {
      continue;
    }
    // Out of a sound, not typed: a name that is nobody's and no first name
    // either is most often another word heard wrong ("Omdtempi").
    if (k.length < 3 || !k.contains(' ') || apart(p, .2)) {
      return _withAsk(c, VoiceAsk.person);
    }
  }
  for (final d in c.drafts) {
    final m = d.merchant;
    if (m == null || d.income || ctx.merchants.contains(m) || _wellKnown(m))
      continue;
    final letters = voiceKey(m).replaceAll(' ', '').codeUnits;
    final mixed =
        letters.any((o) => o < 0x300) && letters.any((o) => o > 0x300);
    if (mixed || apart(m, .34)) return _withAsk(c, VoiceAsk.merchant);
  }
  return c;
}

/// Shops, own people and first names that one reading has and another heard as
/// something else, put where they sound the same: "केसी" becomes KFC beside
/// "KFC", "say far in" becomes "Saif are in" beside it.
List<String> _mended(List<String> readings, VoiceNames names) {
  if (readings.length < 2) return readings;
  final all = [for (final r in readings) voiceTokens(r)];
  final units = [for (final t in all) voiceUnits(t, names)];
  bool named(VoiceUnit u) =>
      u.has(VoiceUnitKind.person) ||
      u.kind == VoiceUnitKind.shop && voiceKnownShop(u.text) != null ||
      u.kind == VoiceUnitKind.word && voiceFirstName(u.text);
  final out = <String>[];
  for (var r = 0; r < readings.length; r++) {
    var mine = all[r];
    var changed = false;
    for (var o = 0; o < readings.length; o++) {
      if (o == r || _alikeLetters(readings[o], readings[r]) && o > r && o > 1) {
        continue;
      }
      for (final u in units[o]) {
        if (!named(u) || u.text.length < 3) continue;
        final who =
            u.str(VoiceUnitKind.person) ?? u.str(VoiceUnitKind.shop) ?? u.text;
        final here = voiceUnits(mine, names);
        if (here.any(
          (x) =>
              x.text == u.text ||
              x.str(VoiceUnitKind.person) == who ||
              x.str(VoiceUnitKind.shop) == who,
        )) {
          continue;
        }
        final hit = _soundsAt(mine, here, all[o], u, names);
        if (hit == null) continue;
        mine = [...mine.take(hit.$1), ...hit.$3, ...mine.skip(hit.$2)];
        changed = true;
      }
    }
    out.add(changed ? mine.join(' ') : readings[r]);
  }
  return out;
}

bool _alikeLetters(String a, String b) => _ownLetters(a) == _ownLetters(b);

/// Where in [mine] the name [u] of the reading [other] was heard as something
/// else, and the words to put there.
(int, int, List<String>)? _soundsAt(
  List<String> mine,
  List<VoiceUnit> here,
  List<String> other,
  VoiceUnit u,
  VoiceNames names,
) {
  final said = u.text.replaceAll(' ', '');
  final sound = voiceSound(said);
  // Two plain readings: the words before it are the same.
  final before = u.start > 0 ? other[u.start - 1] : '';
  final after = u.end < other.length ? other[u.end] : '';
  (int, int, List<String>)? best;
  var gap = 9.0;
  for (var i = 0; i < mine.length; i++) {
    for (var n = 1; n < 4 && i + n <= mine.length; n++) {
      final w = mine.sublist(i, i + n);
      // A number, an amount or a name of its own stays what it is.
      if (here.any(
        (x) =>
            x.start < i + n &&
            x.end > i &&
            (x.number != null ||
                x.kind == VoiceUnitKind.currency ||
                x.kind == VoiceUnitKind.person ||
                x.kind == VoiceUnitKind.shop ||
                x.kind == VoiceUnitKind.bank ||
                x.kind == VoiceUnitKind.cardWord ||
                x.kind == VoiceUnitKind.thing),
      )) {
        continue;
      }
      final j = w.join();
      if (j.length < 3) continue;
      final spelled = n == 1 ? voiceSpelled(w.first) : null;
      if (spelled != null &&
          spelled.length > 1 &&
          spelled[0] == said[0] &&
          voiceEdits(spelled, said) <= 1) {
        return (i, i + 1, [u.text]);
      }
      final everyday = w.every(_stop.contains);
      final beside = i > 0 && before.isNotEmpty && mine[i - 1] == before;
      final next = i + n < mine.length ? mine[i + n] : '';
      final both = beside && after.isNotEmpty && next == after;
      final foreign = j.codeUnitAt(0) > 0x300;
      if (everyday && !both) continue;
      final g = voiceSoundGap(voiceSound(j), sound);
      final most = both
          ? .5
          : beside
          ? .34
          : foreign
          ? .26
          : .13;
      if (g <= most && g < gap) {
        (best, gap) = ((i, i + n, [u.text]), g);
      }
      // "Say far in" beside "Saif are in".
      if (beside && after.isNotEmpty && n > 1) {
        final h = voiceSoundGap(voiceSound(j), voiceSound('$said$after'));
        if (h <= .16 && h < gap) {
          (best, gap) = ((i, i + n, [u.text, after]), h);
        }
      }
    }
  }
  return best;
}

bool _capitals(String t) => t == t.toUpperCase() && t != t.toLowerCase();

/// Mostly Hindi or Arabic letters.
bool _ownLetters(String t) {
  final k = voiceTokens(t);
  return k.where((w) => w.codeUnitAt(0) > 0x300).length * 2 > k.length;
}

/// How much of [t] is words phrases are made of, names or numbers.
double _realWords(String t, VoiceNames names, VoiceIntentModel? model) {
  final units = voiceUnits(voiceTokens(t), names);
  if (units.isEmpty) return 0;
  var n = 0.0, good = 0.0;
  for (final u in units) {
    final size = u.end - u.start;
    n += size;
    if (u.kind != VoiceUnitKind.word ||
        _stop.contains(u.text) ||
        (model?.knows(u.text) ?? true)) {
      good += size;
    } else if (voiceFirstName(u.text)) {
      good += size * .8;
    }
  }
  return good / n;
}

/// Whether two readings are nearly the same words.
bool _alike(String a, String b) {
  final x = voiceTokens(a).toSet(), y = voiceTokens(b).toSet();
  return x.intersection(y).length >= .6 * math.max(x.length, y.length);
}

double? _amountOf(VoiceCommand c) => c.drafts.length == 1
    ? c.drafts.first.amount
    : c.amount ?? c.correction.amount;

/// [c] with the amount its [peers] agree on, or a question when they do not.
VoiceCommand _agreed(
  VoiceCommand c,
  double weight,
  List<({VoiceCommand c, double w})> peers,
) {
  if (c.drafts.length > 1) return c;
  final own = _amountOf(c);
  final by = <double, double>{?own: weight};
  for (final x in peers) {
    final v = x.c.drafts.length > 1 ? null : _amountOf(x.c);
    if (v != null) by[v] = (by[v] ?? 0) + x.w;
  }
  if (by.isEmpty || own == null && c.ask != VoiceAsk.amount) return c;
  final order = by.keys.toList()..sort((a, b) => by[b]!.compareTo(by[a]!));
  final first = order.first;
  if (order.length > 1 && by[order[1]]! >= by[first]! * _split) {
    if (c.ask != null && c.ask != VoiceAsk.amount) return c;
    if (c.intent == VoiceIntent.ask) return c;
    return _withAsk(
      c,
      VoiceAsk.amount,
      options: [for (final v in order.take(2)) _Reader._num(v)],
    );
  }
  if (first == own) return c;
  final from = peers.firstWhere((x) => _amountOf(x.c) == first).c;
  if (c.intent == VoiceIntent.correctLast) return from;
  return _withAsk(
    c,
    c.ask == VoiceAsk.amount ? null : c.ask,
    options: c.options,
    maybe: c.maybe,
    amount: c.drafts.isEmpty ? first : null,
    currency: c.drafts.isEmpty ? from.currency : null,
    drafts: [
      for (final d in c.drafts)
        _draft(
          d,
          amount: first,
          currency: d.currency == d.homeCurrency
              ? from.drafts.firstOrNull?.currency
              : null,
        ),
    ],
  );
}

/// Below this share of real words a reading is mostly noise.
const _noise = .55;

/// How near the second amount's weight may come to the first's.
const _split = .75;

/// [c] with what it lacks and its [peers] heard.
VoiceCommand _filled(
  VoiceCommand c,
  List<({VoiceCommand c, double w})> peers,
  VoiceContext ctx,
) {
  var out = c;
  T? first<T>(T? Function(VoiceCommand) f) {
    for (final x in peers) {
      final v = f(x.c);
      if (v != null && x.w > .2) return v;
    }
    return null;
  }

  switch (c.intent) {
    case VoiceIntent.log when c.drafts.length == 1:
      final d = c.drafts.first;
      String? shop, cat;
      final known = d.merchant != null && _wellKnown(d.merchant!);
      if (!known && !d.income) {
        shop = first((x) {
          final m = x.drafts.length == 1 ? x.drafts.first.merchant : null;
          if (m == null || !_wellKnown(m)) return null;
          cat = x.drafts.first.categoryId;
          return d.merchant == null || _soundAlike(m, d.merchant!) ? m : null;
        });
      }
      final who = d.splitWith.isNotEmpty
          ? null
          : first(
              (x) =>
                  x.drafts.length == 1 &&
                      x.drafts.first.splitWith.isNotEmpty &&
                      x.drafts.first.splitWith.every(
                        (n) =>
                            ctx.people.contains(n) ||
                            voiceFirstName(voiceKey(n)),
                      )
                  ? x.drafts.first.splitWith
                  : null,
            );
      final payer = who == null
          ? null
          : first((x) => x.drafts.firstOrNull?.paidBy);
      final card = d.cardId ?? first((x) => x.drafts.firstOrNull?.cardId);
      final abroad = d.currency != d.homeCurrency
          ? null
          : first((x) {
              final o = x.drafts.firstOrNull;
              return o == null || o.currency == o.homeCurrency
                  ? null
                  : o.currency;
            });
      cat ??= d.categoryId ?? first((x) => x.drafts.firstOrNull?.categoryId);
      if (shop == null &&
          who == null &&
          card == d.cardId &&
          cat == d.categoryId &&
          abroad == null) {
        return c;
      }
      out = _withAsk(
        c,
        c.ask == VoiceAsk.person && who != null ||
                c.ask == VoiceAsk.card && card != null
            ? null
            : c.ask,
        maybe: c.maybe,
        options: c.ask == VoiceAsk.card && card != null ? null : c.options,
        drafts: [
          _draft(
            d,
            merchant: shop,
            categoryId: cat,
            splitWith: who,
            paidBy: payer,
            known: ctx.people,
            cardId: card,
            currency: abroad,
          ),
        ],
      );
    case VoiceIntent.transfer:
      final from = c.fromAccountId ?? first((x) => x.fromAccountId);
      var to = c.toAccountId ?? first((x) => x.toAccountId);
      if (to == from) to = c.toAccountId;
      out = _withAsk(
        c,
        c.ask == VoiceAsk.account && to != null ? null : c.ask,
        maybe: c.maybe,
        options: c.ask == VoiceAsk.account && to != null ? null : c.options,
        fromAccountId: from == to ? c.fromAccountId : from,
        toAccountId: to,
      );
    case VoiceIntent.payCardBill:
      final card = c.cardId ?? first((x) => x.cardId);
      out = _withAsk(
        c,
        c.ask == VoiceAsk.card && card != null ? null : c.ask,
        maybe: c.maybe,
        options: c.ask == VoiceAsk.card && card != null ? null : c.options,
        cardId: card,
        fromAccountId: c.fromAccountId ?? first((x) => x.fromAccountId),
      );
    default:
      break;
  }
  return out;
}

bool _wellKnown(String shop) =>
    voiceKnownShop(shop) != null || matchEntry(shop.toUpperCase()) != null;

bool _soundAlike(String a, String b) {
  final x = voiceOutline(voiceKey(a).replaceAll(' ', ''));
  final y = voiceOutline(voiceKey(b).replaceAll(' ', ''));
  return voiceEdits(x, y) <= math.max(1, x.length ~/ 3);
}

/// How complete the details are, 0 to about .4.
double _wholeness(VoiceCommand c) {
  if (c.ask != null) return 0;
  var w = .25;
  final d = c.drafts.firstOrNull;
  if (d != null) {
    if (d.merchant != null && _wellKnown(d.merchant!)) w += .1;
    if (d.categoryId != null) w += .05;
  }
  return w;
}

VoiceIntent _intentOf(VoiceSense s) => switch (s) {
  VoiceSense.expense || VoiceSense.income => VoiceIntent.log,
  VoiceSense.settleIn || VoiceSense.settleOut => VoiceIntent.settle,
  VoiceSense.transfer => VoiceIntent.transfer,
  VoiceSense.bill => VoiceIntent.payCardBill,
  VoiceSense.split => VoiceIntent.splitLast,
  VoiceSense.correct => VoiceIntent.correctLast,
  VoiceSense.delete => VoiceIntent.deleteLast,
  VoiceSense.ask => VoiceIntent.ask,
  VoiceSense.open => VoiceIntent.open,
  VoiceSense.change => VoiceIntent.appChange,
  VoiceSense.cancel => VoiceIntent.cancel,
  VoiceSense.none => VoiceIntent.none,
};

bool _acts(VoiceIntent i) => switch (i) {
  VoiceIntent.ask ||
  VoiceIntent.open ||
  VoiceIntent.cancel ||
  VoiceIntent.none => false,
  _ => true,
};

VoiceCommand _plain(VoiceIntent i, _Sentence s, [double confidence = 1]) =>
    VoiceCommand(intent: i, transcript: s.text, confidence: confidence);

VoiceCommand _withAsk(
  VoiceCommand c,
  VoiceAsk? ask, {
  List<VoiceIntent>? maybe,
  List<String>? options,
  VoiceIntent? intent,
  List<VoiceDraft>? drafts,
  double? amount,
  String? currency,
  String? person,
  List<String>? people,
  String? fromAccountId,
  String? toAccountId,
  String? cardId,
  VoiceCorrection? correction,
  String? changeName,
}) => VoiceCommand(
  intent: intent ?? c.intent,
  transcript: c.transcript,
  confidence: c.confidence,
  ask: ask,
  maybe: maybe ?? const [],
  options: options ?? const [],
  drafts: drafts ?? c.drafts,
  amount: amount ?? c.amount,
  currency: currency ?? c.currency,
  person: person ?? c.person,
  incoming: c.incoming,
  fromAccountId: fromAccountId ?? c.fromAccountId,
  toAccountId: toAccountId ?? c.toAccountId,
  cardId: cardId ?? c.cardId,
  fullBill: c.fullBill,
  people: people ?? c.people,
  shares: c.shares,
  correction: correction ?? c.correction,
  screen: c.screen,
  topic: c.topic,
  changeWhat: c.changeWhat,
  changeName: changeName ?? c.changeName,
  merchant: c.merchant,
  categoryId: c.categoryId,
  period: c.period,
);

// ---- the sentence -----------------------------------------------------------

class _Sentence {
  _Sentence(this.text, this.ctx, [VoiceIntentModel? model])
    : tokens = voiceTokens(text) {
    units = voiceUnits(tokens, VoiceNames(ctx));
    common = model?.knows ?? (_) => false;
    final n = model?.names(units);
    spans = n?.spans ?? const [];
    shopLike = n?.shop;
    for (final c in voiceCues(tokens)) {
      cues.add(c);
      names.add(c.cue);
    }
    arabic = tokens.any(
      (t) => t.codeUnitAt(0) >= 0x600 && t.codeUnitAt(0) <= 0x6FF,
    );
    hindi = tokens.any(
      (t) => t.codeUnitAt(0) >= 0x900 && t.codeUnitAt(0) <= 0x97F,
    );
    hinglish = !arabic && !hindi && tokens.where(_hinglish.contains).isNotEmpty;
  }
  final String text;
  final VoiceContext ctx;
  final List<String> tokens;
  late final List<VoiceUnit> units;

  /// The names the net sees, and how much each unit looks like part of a
  /// shop's name; null without the net.
  late final List<VoiceSpan> spans;
  late final List<double>? shopLike;
  final cues = <({int at, int end, String cue})>[];
  final names = <String>{};
  late final bool arabic, hindi, hinglish;

  /// Hindi word order: the marker comes after the name ("Lulu mein").
  bool get after => hindi || hinglish;
  bool get english => !arabic && !after;
  late final bool Function(String) common;
  bool cue(String c) => names.contains(c);
  bool cueAt(String c, int from, [int? to]) =>
      cues.any((x) => x.cue == c && x.at >= from && x.at < (to ?? from + 1));
  bool any(Iterable<String> ws) => ws.any(tokens.contains);
  Iterable<VoiceUnit> of(VoiceUnitKind k) => units.where((u) => u.has(k));
}

const _hinglish = {
  'mein', 'pe', 'ka', 'ki', 'ke', 'ko', 'se', 'ne', 'diye', 'diya', 'kiye', //
  'kiya', 'liya', 'liye', 'hai', 'hain', 'tha', 'thi', 'nahi', 'nahin', 'karo',
  'kar', 'kharch', 'kharcha', 'kitna', 'kitne', 'kal', 'aaj', 'wala', 'wale',
  'lage', 'gaye', 'gaya', 'maine', 'par', 'aur', 'rupaye', 'likh', 'daal',
  'daalo', 'hua', 'aaya', 'aayi', 'mila', 'mile', 'wapas', 'mera', 'mere',
  'usko', 'isko', 'karna', 'lo', 'mujhe', 'kya', 'yaar', 'bhai', 'parso',
};

// ---- what is wanted ---------------------------------------------------------

VoiceSenseScores _judge(_Sentence s, VoiceIntentModel? model) =>
    model?.score(s.tokens, s.units) ?? _ruleScores(s);

/// Without the net: only what a few unmistakable words say, and never sure
/// enough to save unless a spending word, an amount and a shop or a thing are
/// all there with nothing that speaks against it.
VoiceSenseScores _ruleScores(_Sentence s) {
  final v = List<double>.filled(VoiceSense.values.length, .01);
  void put(VoiceSense k, double p) => v[k.index] = p;
  final amount = s.of(VoiceUnitKind.number).isNotEmpty;
  final person = s.of(VoiceUnitKind.person).isNotEmpty;
  final what = s.units.any(
    (u) =>
        u.has(VoiceUnitKind.shop) ||
        u.has(VoiceUnitKind.thing) ||
        u.has(VoiceUnitKind.categoryName),
  );
  final doubt = ['q', 'future', 'cond', 'neg', 'other3'].any(s.cue);
  final bank = s.of(VoiceUnitKind.bank).isNotEmpty;
  if (s.cue('howmuch') || s.cue('afford') || s.cue('when') || s.cue('which')) {
    put(VoiceSense.ask, .9);
  } else if (doubt) {
    put(VoiceSense.none, .5);
    if (s.cue('q')) put(VoiceSense.ask, .4);
  } else if (s.cue('cancel') && s.units.length <= 4) {
    put(VoiceSense.cancel, .9);
  } else if (s.cue('del') && s.cue('lastref')) {
    put(VoiceSense.delete, .9);
  } else if (s.cue('budgetw') && s.cue('set') && amount) {
    put(VoiceSense.change, .8);
  } else if (s.cue('corr') || s.cue('no')) {
    put(VoiceSense.correct, .45);
    if (amount) put(VoiceSense.expense, .3);
  } else if (s.cue('open') && s.of(VoiceUnitKind.screen).isNotEmpty) {
    put(VoiceSense.open, .9);
  } else if (bank && s.cue('bill')) {
    put(VoiceSense.bill, .7);
  } else if (bank && s.cue('move')) {
    put(VoiceSense.transfer, .7);
  } else if (person && s.cue('back')) {
    put(VoiceSense.settleIn, .4);
    put(VoiceSense.settleOut, .35);
  } else if (s.cue('split') && !amount) {
    put(VoiceSense.split, .7);
  } else if (amount && s.cue('incomen')) {
    put(VoiceSense.income, .7);
  } else if (amount && what && (s.cue('spent') || s.cue('log'))) {
    put(VoiceSense.expense, bank && !s.cue('spent') ? .45 : .8);
  } else if (amount && what) {
    put(VoiceSense.expense, .45);
    put(VoiceSense.none, .3);
  } else {
    put(VoiceSense.none, .6);
    if (what && s.cue('spent')) put(VoiceSense.expense, .7);
  }
  final t = v.fold(0.0, (a, b) => a + b);
  final topic = List<double>.filled(voiceTopics.length, 0);
  final guess = s.cue('afford')
      ? 'afford'
      : s.cue('owe')
      ? 'owed'
      : s.cue('best') || (s.cue('which') && s.cue('best'))
      ? 'best_card'
      : s.cue('budgetw') || s.cue('left')
      ? 'budget'
      : s.cue('subw')
      ? 'subscriptions'
      : s.cue('bill')
      ? 'bill_due'
      : s.cue('worth')
      ? 'net_worth'
      : s.cue('incomen')
      ? 'income'
      : 'spend';
  topic[voiceTopics.indexOf(guess)] = 1;
  return VoiceSenseScores([for (final x in v) x / t], topic);
}

// ---- answers ----------------------------------------------------------------

/// The choices as the sheet words them, and short spoken forms of each.
const _meanings = <VoiceSense, List<String>>{
  VoiceSense.settleIn: ['someone paid me back', 'paid me back', 'they paid me'],
  VoiceSense.settleOut: ['i paid them back', 'paid them back', 'i paid back'],
  VoiceSense.transfer: [
    'move money between my accounts',
    'a transfer',
    'transfer',
    'moved money',
  ],
  VoiceSense.bill: ['i paid a card bill', 'card bill', 'a bill payment'],
  VoiceSense.split: ['split the last one', 'split it', 'split'],
  VoiceSense.correct: ['change the last one', 'correct it', 'change it', 'fix'],
  VoiceSense.delete: ['undo the last one', 'delete it', 'undo', 'delete'],
  VoiceSense.ask: ['it is a question', 'a question', 'question', 'asking'],
  VoiceSense.open: ['open a screen', 'open it', 'open'],
  VoiceSense.change: ['change a budget or a goal', 'budget', 'goal'],
  VoiceSense.cancel: ['never mind', 'nothing', 'cancel', 'no'],
  VoiceSense.income: ['money in', 'i received it', 'income', 'received'],
  VoiceSense.expense: [
    'record a payment',
    'i spent it',
    'spent',
    'a payment',
    'payment',
    'expense',
    'log it',
    'record it',
    'yes',
    'kharcha',
    'खर्च',
    'खर्चा',
    'مصروف',
    'صرفت',
    'دفعت',
  ],
};

VoiceCommand _answerIntent(
  VoiceCommand pending,
  _Sentence a,
  VoiceContext ctx,
  VoiceIntentModel? model,
) {
  final said = a.tokens.join(' ');
  final before = _Sentence(pending.transcript, ctx, model);
  final scores = _judge(before, model);
  VoiceSense? pick;
  for (final e in _meanings.entries) {
    if (e.value.any((w) => voiceKey(w) == said)) pick = e.key;
  }
  if (pick == null) {
    for (final e in _meanings.entries) {
      if (e.value.any((w) => ' $said '.contains(' ${voiceKey(w)} '))) {
        pick = e.key;
        break;
      }
    }
  }
  pick ??= () {
    final r = _judge(a, model);
    final t = r.ranked.first;
    return r.of(t) >= .6 && t != VoiceSense.none ? t : null;
  }();
  if (pick == null) return pending;
  // "Payment" and "paid back" can go either way: what was said first decides.
  VoiceSense closer(VoiceSense x, VoiceSense y) =>
      scores.of(x) >= scores.of(y) ? x : y;
  if (pick == VoiceSense.expense && said.contains('payment')) {
    pick = closer(VoiceSense.expense, VoiceSense.income);
  } else if (pick == VoiceSense.settleIn && said.startsWith('someone')) {
    pick = closer(VoiceSense.settleIn, VoiceSense.settleOut);
  }
  // The answer may be the whole thing said better.
  if (a.of(VoiceUnitKind.number).isNotEmpty && a.units.length >= 4) {
    return _Reader(a, _judge(a, model)).read(pick, 1);
  }
  return _Reader(before, scores).read(pick, 1);
}

VoiceCommand? _fill(VoiceCommand p, VoiceAsk ask, _Sentence a) {
  final r = _Reader(a, null);
  switch (ask) {
    case VoiceAsk.amount:
      final m = r.moneyIn(a.units, loose: true);
      if (m.isEmpty) return null;
      final got = m.last;
      if (p.intent == VoiceIntent.correctLast) {
        return _withAsk(
          p,
          null,
          correction: VoiceCorrection(
            amount: got.value,
            currency: got.currency ?? p.correction.currency,
            merchant: p.correction.merchant,
            categoryId: p.correction.categoryId,
            daysAgo: p.correction.daysAgo,
            cardId: p.correction.cardId,
          ),
        );
      }
      return _withAsk(
        p,
        null,
        amount: got.value,
        currency: got.currency,
        drafts: [
          for (final (i, d) in p.drafts.indexed)
            i == 0 || d.amount == null
                ? _draft(d, amount: got.value, currency: got.currency)
                : d,
        ],
      );
    case VoiceAsk.person:
      final who = r.people(a.units, answer: true);
      if (who.isEmpty) return null;
      return _withAsk(
        p,
        null,
        person: who.first,
        people: who,
        drafts: [
          for (final d in p.drafts)
            _draft(d, splitWith: who, known: a.ctx.people),
        ],
      );
    case VoiceAsk.card:
      final c = r.cardIn(a.units, bare: true);
      final id = c.id ?? (c.fits.length == 1 ? c.fits.single : null);
      if (id == null) return null;
      return _withAsk(
        p,
        null,
        cardId: id,
        drafts: [for (final d in p.drafts) _draft(d, cardId: id)],
      );
    case VoiceAsk.account:
      final l = r.accountsIn(a.units);
      final id = l.isEmpty ? null : l.first.id;
      if (id == null) return null;
      final to = p.toAccountId == null;
      return _withAsk(
        p,
        null,
        toAccountId: to ? id : null,
        fromAccountId: to
            ? (l.length > 1 ? l[1].id : null)
            : p.fromAccountId ?? id,
      );
    case VoiceAsk.merchant:
      final shop = r.placeIn(a.units, answer: true);
      if (shop == null) return null;
      return _withAsk(
        p,
        null,
        drafts: [
          for (final d in p.drafts)
            _draft(d, merchant: shop, categoryId: r.categoryOf(shop)),
        ],
      );
    case VoiceAsk.target || VoiceAsk.intent:
      return null;
  }
}

VoiceDraft _draft(
  VoiceDraft d, {
  double? amount,
  String? currency,
  String? merchant,
  String? categoryId,
  List<String>? splitWith,
  String? cardId,
  String? paidBy,
  List<String> known = const [],
}) => VoiceDraft(
  transcript: d.transcript,
  amount: amount ?? d.amount,
  currency: currency ?? d.currency,
  homeCurrency: d.homeCurrency,
  merchant: merchant ?? d.merchant,
  categoryId: d.categoryId ?? categoryId,
  categoryFromWords: d.categoryFromWords,
  income: d.income,
  daysAgo: d.daysAgo,
  splitWith: splitWith ?? d.splitWith,
  paidBy: paidBy ?? d.paidBy,
  cardHint: d.cardHint,
  cardId: cardId ?? d.cardId,
  cardCandidates: cardId == null ? d.cardCandidates : const [],
  paidCash: d.paidCash,
  repaidBy: d.repaidBy,
  shares: d.shares,
  note: d.note,
  newPeople: splitWith == null
      ? d.newPeople
      : [
          for (final n in splitWith)
            if (!known.contains(n)) n,
        ],
);

// ---- the details ------------------------------------------------------------

Set<String> _words(String s) => {
  for (final w in s.split(' '))
    if (w.isNotEmpty) voiceKey(w),
};

typedef _Money = ({double value, String? currency, int at, int end});

/// Little words and verbs: never part of a shop's name.
final _stop = <String>{
  for (final k in const [
    'q', 'howmuch', 'when', 'which', 'tell', 'spent', 'spendn', 'log', 'got', //
    'back', 'me', 'i', 'gaveto', 'move', 'split', 'with', 'corr', 'no', 'del',
    'lastref', 'open', 'set', 'budgetw', 'cancel', 'future', 'cond', 'neg',
    'other3', 'afford', 'left', 'please', 'their', 'owe', 'payoff', 'full',
    'to', 'from', 'time', 'subw', 'total', 'negave', 'kogave',
  ])
    for (final w in vxCues[k]!.split('|'))
      if (!w.contains(' ')) voiceKey(w),
  ..._words(
    'a an the at in on for from to of and or my our your his her was is '
    'were are it its this that some about around like just now then so '
    'ok okay um uh yeah yes well hey pulse only total each also '
    'worth cash card account money bucks more another new same day '
    'morning evening night there here by using paid i we you they he '
    'she had have has been be do did done am up out off over under '
    'expense payment payments transaction purchase bill entry amount '
    'equally evenly between among everyone both us them him thanks '
    'office home work friend friends thing things stuff few lot bit '
    'today yesterday last week month year ago back went go going gone '
    'child children kids baby car house gaari gadi gaadi gari scooty staff '
    'dukaan dukan dukandar husband wife गाड़ी स्कूटर स्कूटी स्टाफ दुकान पति पत्नी '
    'glue sticks stick xerox photocopy السياره المحل '
    'came come took take spend spending again already yet too very '
    'literally obviously honestly basically probably finally shes hes its '
    'thats theyre were im ive ill site wee fresh regrets obsessed robbery '
    'renewed eat ate visited ads changing needs fly khalas yalla habibi inshallah oya abeg waale waala waali vala '
    'vale vali cup cups plate plates darzi pichle pichla pichli pichlay '
    'पिछली पिछले पिछला प्रविष्टि एंट्री lighter urgent quickly '
    'chetta chechi bhaiya didi aunty uncle boss bro dude mate '
    'really think guess maybe sorry wait actually no not lah la ako ng '
    'sa ang po na ko lang '
    'mujhe मुझे humko हमको '
    'mein me main pe par ka ki ke ko se ne aur ya hai hain tha the thi '
    'hua hue hui gaya gaye gayi raha wala wale wali kuch kiye karo kar '
    'do lo le de liye liya diya diye tak bhi hi to toh ye yeh wo woh '
    'mera mere meri maine humne hum main aaj kal abhi paise paisa '
    'rupaye saman samaan yaar bhai arre accha haan ji na dono sab '
    'jaldi zara baaki wahan yahan phir baad pehle din raat subah shaam '
    'ghar ek '
    'में पर पे का की के को से ने और या है हैं था थी थे हुआ हुए हुई '
    'गया गए गई रहा वाला वाले वाली कुछ किए किया करो कर दो लो ले दे लिए '
    'लिया दिया दिए तक भी ही तो ये यह वो वह मेरा मेरे मेरी मैंने हमने '
    'आज कल अभी पैसे पैसा सामान यार भाई अरे अच्छा हां जी ना दोनों सब '
    'लिख एक घर बाद पहले दिन रात सुबह शाम फिर '
    'في من على علا عند عن مع الى ل ب و او هذا هذي هذه كان كانت اليوم امس '
    'الحين بعد قبل انا احنا فلوس مبلغ حساب بطاقه شي اغراض اشياء يعني '
    'طيب والله بس كل كلها حق مال عشان تقريبا حوالي يوم اللي رحت رحنا '
    'مره البيت الدوام ثم بعدين وبعدين '
    'راح وراح راحت علينا هناك فدفعت ودفعت دفعت فدفعنا واشتريت وشريت راعي '
    'سواق شوفير خذ اخذ اخد خذوا اخدوا مني العربيه عربيه عالبحر عالكورنيش '
    'عالجبل صاحب المحل نسيت ناسي ناسيه اتصلحت خربت تبعي تبع جدد اتجدد خلاص كاش '
    'jaib jeb jheb pocket जेब khul khula khuli laga lagi lagay अलग अलग से खुल गार renewal '
    'customer client ग्राहक कस्टमर العميل الزبون suno sunno सुनो सुनिए ustad ustaad',
  ),
};

final _joinWords = {
  'and', 'plus', 'also', 'then', 'aur', 'phir', 'और', 'फिर', 'و', 'ثم', //
  'بعدين', 'وبعدين', 'at',
};

DateTime _today() {
  final d = toDubaiDate(AppClock.now());
  return DateTime.utc(d.year, d.month, d.day);
}

class _Reader {
  _Reader(this.s, this.scores);
  final _Sentence s;
  final VoiceSenseScores? scores;
  VoiceContext get ctx => s.ctx;
  List<VoiceUnit> get units => s.units;

  VoiceCommand read(VoiceSense sense, double p) => switch (sense) {
    VoiceSense.expense => _expense(p),
    VoiceSense.income => _income(p),
    VoiceSense.settleIn => _settle(p, incoming: true),
    VoiceSense.settleOut => _settle(p, incoming: false),
    VoiceSense.transfer => _transfer(p),
    VoiceSense.bill => _bill(p),
    VoiceSense.split => _split(p),
    VoiceSense.correct => _correct(p),
    VoiceSense.delete => _delete(p),
    VoiceSense.ask => _ask(p),
    VoiceSense.open => _open(p),
    VoiceSense.change => _change(p),
    VoiceSense.cancel => _plain(VoiceIntent.cancel, s, p),
    VoiceSense.none => _plain(VoiceIntent.none, s, p),
  };

  /// Only a name and an amount, or only an amount: "Ali fifty", "Omar ko
  /// 500", "I gave Omar 300". Lent, repaid or spent, nobody can tell.
  VoiceCommand? bare() {
    var amounts = 0, names = 0;
    for (final u in units) {
      if (u.number != null) {
        amounts++;
      } else if (u.kind == VoiceUnitKind.person ||
          u.kind == VoiceUnitKind.word && voiceFirstName(u.text)) {
        names++;
      } else if (u.kind != VoiceUnitKind.currency &&
          !_neutral.contains(u.text)) {
        return null;
      }
    }
    if (amounts == 0 && names == 1) {
      // "Rahul", "Sara ko".
      return _withAsk(
        read(VoiceSense.settleOut, .4),
        VoiceAsk.intent,
        maybe: const [VoiceIntent.settle, VoiceIntent.none],
      );
    }
    if (amounts != 1 || names > 1) return null;
    final sense = names == 0
        ? VoiceSense.expense
        : _towardsMe.any(s.tokens.contains)
        ? VoiceSense.settleIn
        : VoiceSense.settleOut;
    final c = read(sense, .4);
    if (c.ask != null && names > 0) return c;
    return _withAsk(
      c,
      VoiceAsk.intent,
      maybe: names == 0
          ? const [VoiceIntent.log, VoiceIntent.none]
          : const [VoiceIntent.settle, VoiceIntent.log],
    );
  }

  static final _neutral = _words(
    'i a the just to give gave given paid have ive record log note add put for ko ka ke ki diye diya de maine ne okay ok um uh '
    'so and only को का के की दिए दिया दे मैंने عطيت اعطيت ل انا يعني',
  );
  static const _towardsMe = {'ne', 'ने'};

  /// "Woh kal wala kar do", "the thing with Omar, add it", "سوي هذاك الشي":
  /// something is to be done and nothing says what.
  bool get vague {
    if (units.length < 2 || units.length > 9) return false;
    var does = false, thing = false;
    for (final u in units) {
      final words = u.text.split(' ');
      if (words.every(_doIt.contains)) {
        does = true;
      } else if (words.every(_whatsit.contains)) {
        thing = true;
      } else if (!words.every(_filler.contains) &&
          !u.has(VoiceUnitKind.person) &&
          !u.has(VoiceUnitKind.day) &&
          !voiceFirstName(u.text)) {
        return false;
      }
    }
    return does && thing;
  }

  static final _doIt = _words(
    'kar karo karde kardo karna daal daalo likh likho add do sort handle log '
    'dekh dekho dekhna कर करो करना डाल डालो लिख लिखो देखो سوي سوو اعمل '
    'اعملي سجل سجلي خلص ضيف اضف حط سوها اعملها',
  );
  static final _whatsit = _words(
    'wala wali woh wo wahi thing stuff cheez kaam baat wahi jaisa वाला वाली '
    'वो वह वही चीज काम बात जैसा هذاك هاذاك الشي الحاجه موضوع الموضوع نفس زي '
    'الشغله',
  );
  static final _filler = _words(
    'bhai yaar na zara ji ek ko de do dena dijiye lo the with that it this '
    'my me for please isko usko jo bola tha kaha pichli baar kiya haan han '
    'भाई यार ना जरा को दे दो देना जो कहा था बोला पिछली बार किया हां इसको '
    'اللي قلت لك عليه المره فاتت دي ده مال حق مع لي هذا هذي',
  );

  // ---- is it for me ----

  String get _said => ' ${s.tokens.join(' ')} ';
  bool _hears(Iterable<String> phrases) {
    final t = _said;
    return phrases.any((p) => t.contains(' $p '));
  }

  static const _money = {
    VoiceSense.expense,
    VoiceSense.income,
    VoiceSense.settleIn,
    VoiceSense.settleOut,
  };

  /// What [top] becomes when plain words speak against it; null when the
  /// sentence is not for the app at all.
  VoiceSense? meant(VoiceSense top) {
    final saves = _money.contains(top);
    // "Dinner at Karachi Darbar, don't remember how much": a payment whose
    // amount has to be asked.
    if (s.of(VoiceUnitKind.number).isEmpty &&
        const {
          VoiceSense.none,
          VoiceSense.ask,
          VoiceSense.correct,
          VoiceSense.expense,
        }.contains(top) &&
        (_forgot.hasMatch(_said) ||
            _someMoney.hasMatch(_said) &&
                (top != VoiceSense.ask || s.cue('log') || s.cue('spent'))) &&
        (s.cue('spent') ||
            _someMoney.hasMatch(_said) && _handedOver.hasMatch(_said) ||
            s.cue('log') ||
            s.any(_ateOut) ||
            s.any(_gotDone) ||
            units.any(
              (u) => u.has(VoiceUnitKind.thing) || u.has(VoiceUnitKind.shop),
            ))) {
      return VoiceSense.expense;
    }
    // "Regalia ka 9,000 bharaya SBI se".
    if (top == VoiceSense.expense &&
        _cardFilled.hasMatch(_said) &&
        !units.any(
          (u) => u.has(VoiceUnitKind.thing) || u.kind == VoiceUnitKind.shop,
        )) {
      for (var i = 0; i + 1 < units.length; i++) {
        if ((units[i].has(VoiceUnitKind.cardName) ||
                units[i].has(VoiceUnitKind.card)) &&
            const {'ka', 'ke', 'का', 'के'}.contains(units[i + 1].text)) {
          return VoiceSense.bill;
        }
      }
    }
    if (top == VoiceSense.income && _ownPocket.hasMatch(_said)) {
      return VoiceSense.expense;
    }
    if (!saves &&
        const {VoiceSense.correct, VoiceSense.ask}.contains(top) &&
        s.of(VoiceUnitKind.number).isNotEmpty &&
        (_talk.hasMatch(_said) || _news.hasMatch(_said))) {
      return null;
    }
    if (saves || top == VoiceSense.change) {
      final t = _said;
      if (_mayI.hasMatch(t) || t.contains(' i swing ')) return VoiceSense.ask;
    }
    if (_smallTalk(top)) return null;
    // "New curtains, a hundred and sixty or a hundred and eighty".
    if (top == VoiceSense.none &&
        _eitherAmount(moneyIn(units)) &&
        units.any(
          (u) => u.has(VoiceUnitKind.thing) || u.kind == VoiceUnitKind.shop,
        )) {
      return VoiceSense.expense;
    }
    // "Put the maximum for shopping eight hundred".
    if (const {
          VoiceSense.expense,
          VoiceSense.none,
          VoiceSense.ask,
          VoiceSense.correct,
        }.contains(top) &&
        _limit.hasMatch(_said) &&
        !_spentIt.hasMatch(_said) &&
        !_mayI.hasMatch(_said) &&
        !s.cue('which') &&
        moneyIn(units).isNotEmpty &&
        units.any(
          (u) =>
              u.has(VoiceUnitKind.categoryName) || u.has(VoiceUnitKind.thing),
        )) {
      return VoiceSense.change;
    }
    // "Fatima has paid the ninety she was owing".
    if (const {
          VoiceSense.expense,
          VoiceSense.none,
          VoiceSense.settleOut,
          VoiceSense.settleIn,
          VoiceSense.income,
        }.contains(top) &&
        _paidOwed.hasMatch(_said) &&
        moneyIn(units).isNotEmpty) {
      return VoiceSense.settleIn;
    }
    // "Two coffees at Half Million, 44, with Sara": a payment of its own.
    if (top == VoiceSense.split &&
        moneyIn(units).length == 1 &&
        !s.cue('lastref') &&
        !s.any(_ofLast) &&
        units.any(
          (u) =>
              u.kind == VoiceUnitKind.shop ||
              u.has(VoiceUnitKind.thing) && !s.cue('split'),
        )) {
      return VoiceSense.expense;
    }
    if (!saves) return top;
    // "Nani ko teen hazaar bheje": sent to them, not earned.
    if (top == VoiceSense.income &&
        s.any(_relation) &&
        s.after &&
        _sentTo.hasMatch(_said) &&
        !s.tokens.any(const {'ne', 'ने', 'mujhe', 'मुझे'}.contains)) {
      return VoiceSense.expense;
    }
    // "Ali threw in forty for the petrol".
    if (top == VoiceSense.expense &&
        _threwIn.hasMatch(_said) &&
        moneyIn(units).length == 1) {
      return VoiceSense.settleIn;
    }
    // "Paid Deepak back 120".
    if (top == VoiceSense.expense && !s.cue('split')) {
      for (var i = 0; i + 1 < units.length; i++) {
        if ((units[i].has(VoiceUnitKind.person) ||
                voiceFirstName(units[i].text)) &&
            const {'back', 'बैक'}.contains(units[i + 1].text)) {
          return VoiceSense.settleOut;
        }
      }
    }
    if (_wasIt.hasMatch(_said)) return VoiceSense.ask;
    if (_notForMe()) return null;
    // "Priya's was forty-one, KP's was twenty".
    final named = s.of(VoiceUnitKind.person).length;
    if (top == VoiceSense.expense &&
        ctx.hasLast &&
        named > 1 &&
        named == s.of(VoiceUnitKind.number).length &&
        !units.any(
          (u) => u.has(VoiceUnitKind.thing) || u.has(VoiceUnitKind.shop),
        )) {
      return VoiceSense.split;
    }
    // "The noon card, I cleared all its debt".
    if (top == VoiceSense.settleOut &&
        named == 0 &&
        s.of(VoiceUnitKind.cardWord).isNotEmpty &&
        cardIn(units, bare: true).fits.isNotEmpty) {
      return VoiceSense.bill;
    }
    if (top == VoiceSense.expense && _cardPaid.hasMatch(_said)) {
      return VoiceSense.bill;
    }
    if (top == VoiceSense.expense &&
        s.of(VoiceUnitKind.number).isEmpty &&
        s.cue('split') &&
        s.cue('lastref')) {
      return VoiceSense.split;
    }
    // "Call Omar on speaker", "doors closing": no amount and nothing done.
    if (top == VoiceSense.expense &&
        s.of(VoiceUnitKind.number).isEmpty &&
        !const ['spent', 'i', 'log', 'spendn', 'split', 'back'].any(s.cue) &&
        !units.any((u) => u.kind == VoiceUnitKind.shop) &&
        !s.tokens.any(const {'my', 'mera', 'mere', 'got'}.contains)) {
      return null;
    }
    // "Husband ne diye do hazaar ghar kharch ke", "aaj dukaan ki sale": in.
    if (top == VoiceSense.expense && !_hears(_iPaid)) {
      if (_earned.hasMatch(_said) &&
          !_ownPocket.hasMatch(_said) &&
          !s.any(_staff))
        return VoiceSense.income;
      if (s.cue('household') &&
          s.cue('negave') &&
          (s.cue('family') || s.any(_relation))) {
        return VoiceSense.income;
      }
    }
    // "Bhai sahab ne do hazaar lautaye": paid back, not earned.
    if (top == VoiceSense.income &&
        (named > 0 || s.any(_relation)) &&
        s.of(VoiceUnitKind.shop).isEmpty &&
        !s.cue('household') &&
        _gaveBack.hasMatch(_said)) {
      return VoiceSense.settleIn;
    }
    // "أحمد سلمني الميتين".
    if (top == VoiceSense.expense &&
        (named > 0 || voiceFirstName(units.first.text)) &&
        s.of(VoiceUnitKind.shop).isEmpty &&
        _handedMe.hasMatch(_said)) {
      return VoiceSense.settleIn;
    }
    final way = _whoGave(top);
    if (way != null) return way;
    // "عطيته خمسمية", "paid 340 to him", "usko do sau diye": to whom?
    if (top == VoiceSense.expense &&
        named == 0 &&
        _toThem.hasMatch(_said) &&
        !units.any(
          (u) =>
              u.has(VoiceUnitKind.thing) ||
              u.kind == VoiceUnitKind.shop ||
              u.kind == VoiceUnitKind.cardWord ||
              _relation.contains(u.text) ||
              _staff.contains(u.text),
        )) {
      return VoiceSense.settleOut;
    }
    if (top == VoiceSense.expense &&
        !s.after &&
        !s.arabic &&
        _toMe.hasMatch(_said) &&
        !_hears(_notMoneyIn)) {
      return VoiceSense.income;
    }
    // "BigBasket ka order aaya, 1200": what was ordered came, not money.
    if (top == VoiceSense.income &&
        s.any(const {'order', 'ऑर्डर', 'आर्डर', 'الطلب'}) &&
        s.of(VoiceUnitKind.shop).isNotEmpty &&
        !s.cue('back') &&
        !s.cue('incomen')) {
      return VoiceSense.expense;
    }
    if (top == VoiceSense.income &&
        s.any(_staff) &&
        s.any(_wage) &&
        !_hears(const ['my salary', 'meri salary', 'my wages'])) {
      return VoiceSense.expense;
    }
    return top;
  }

  /// Talk with numbers that measure, date or count: "two hundred and ten
  /// centimetres", "booked until the second", "the client approved the
  /// budget", "two spoons of ghee".
  bool _smallTalk(VoiceSense top) {
    if (top == VoiceSense.none || top == VoiceSense.cancel) return false;
    final t = _said;
    final numbers = s.of(VoiceUnitKind.number).isNotEmpty;
    final cur = s.of(VoiceUnitKind.currency).isNotEmpty;
    // "Rahul still hasn't paid me the fifty": nothing has happened yet.
    if (_money.contains(top) || top == VoiceSense.bill) {
      if (_notYet.hasMatch(t)) return true;
    }
    if (!cur && _turns.hasMatch(t)) return true;
    if (numbers &&
        !cur &&
        !s.cue('spent') &&
        !units.any(
          (u) => u.has(VoiceUnitKind.thing) || u.kind == VoiceUnitKind.shop,
        ) &&
        _reading.hasMatch(t)) {
      return true;
    }
    if (numbers && top == VoiceSense.expense && _wentUp.hasMatch(t)) {
      return true;
    }
    if (!cur && _kitchen.hasMatch(t) && !s.cue('spent')) return true;
    if (numbers && !cur && !s.cue('spent') && _thereAre.hasMatch(t))
      return true;
    if (s.cue('log') && top != VoiceSense.change) return false;
    if (!numbers &&
        const {
          VoiceSense.change,
          VoiceSense.ask,
          VoiceSense.open,
          VoiceSense.expense,
        }.contains(top) &&
        !s.tokens.any(
          const {'my', 'mera', 'mere', 'मेरा', 'ميزانيتي'}.contains,
        ) &&
        _workBudget.hasMatch(t)) {
      return true;
    }
    if (cur || !numbers) return false;
    if (top == VoiceSense.ask) return false;
    if (_booked.hasMatch(t)) return true;
    if (top == VoiceSense.expense &&
        !s.cue('spent') &&
        !s.cue('i') &&
        _rate.hasMatch(t)) {
      return true;
    }
    if (top == VoiceSense.correct && !_sized.hasMatch(t)) return false;
    return _measured.hasMatch(t) &&
        !_hears(const ['ago', 'pehle', 'back', 'पहले', 'قبل']) &&
        moneyIn(units).isEmpty &&
        !s.cue('goalw') &&
        !s.cue('budgetw');
  }

  /// What a thermometer, a scale or a teacher says.
  static final _reading = RegExp(
    r' (fever|temperature|weighs|weight|height|blood pressure|heart rate|sugar level|blood sugar|bukhar|bukhaar|vajan|wazan|बुखार|तापमान|वजन|حرارته|حرارتها|الحراره|حراره|وزنه|وزني|وزنها|ضغطه) ',
  );
  static final _wentUp = RegExp(
    r' (went|gone|going|goes|go|shot|jumped) up (to|by) | (dropped|fell|gone down|went down) (to|by) ',
  );
  static final _thereAre = RegExp(
    r' (log|लोग|kitabein|किताबें|bachche|बच्चे|kamre|कमरे|bhai|भाई|behnein|बहनें) (hain|hai|the|हैं|है|थे)( |$)'
    r'| (mere paas|uske paas|मेरे पास|उसके पास) .* (hain|hai|हैं|है) $',
  );
  static final _ofLast = _words(
    'last it that pichle pichla hissa पिछले पिछला हिस्सा اخر حصته حصتها',
  );
  static final _notYet = RegExp(
    r' (hasnt|havent|has not|have not|didnt|did not|never) (yet |even |still )?(paid|pay|given|give|gave|sent|send|returned|return|settled|bought|buy|spent|received|got) (?!.* (but|so|instead|then|and) )'
    r'|( (abhi tak|ab tak|अभी तक|अब तक) (?!(maine |total )?.*(kharch|spend)).*(nahi|nahin|नहीं) (diye|diya|di|lautaye|lautaya|bheje|aaye|aaya|दिए|दिया|लौटाए|आए|आया) )'
    r'| (لسه|لسا|للحين|للان) ما (دفع|رجع|عطاني|سدد|رد|حول|دفعت|سددت)[^ ]* ',
  );
  static final _turns = RegExp(
    r' (turns|turning|turned) (\w+ )?(\w+) (on|this|next|today|tomorrow|soon|in|last)? ?',
  );
  static final _workBudget = RegExp(
    r' (budget|budgets|बजट|الميزانيه|ميزانيه|ميزانيتنا) .*(approved|approve|signed off|rejected|meeting|client|company|project|department|deck|over budget|मंजूर|पास हो|मीटिंग|कंपनी|साहब|وافق|الشركه|المشروع|المدير|اجتماع|للمدير|القسم)'
    r'| (approved|signed off|rejected|client|company|project|department|manager|boss|कंपनी|साहब|بوس|المدير|الشركه|المشروع|اجتماع|تقرير|قسم|القسم) .*(budget|बजट|الميزانيه|ميزانيه) ',
  );
  static final _kitchen = RegExp(
    r' (teaspoon|teaspoons|tablespoon|tablespoons|pinch of|cups of|chammach|चम्मच|ملعقه|ملعقتين|ملاعق|رشه) '
    r'| (chop|boil|fry|peel|stir|preheat|whisk|knead|simmer) (the |some |a |an |one |two |three |four )'
    r'| (kaat|kaato|kaatlo|ubaal|ubaalo|bhoono|bhoon|goondh|काट|काटो|उबाल|उबालो|भूनो|भून|गूंध|गूँध|फेंट|हिलाओ) (lo|le|ke|kar|lena|do|लो|के|कर|लेना|दो)? ?'
    r'| (قطع|قطعي|قشر|قشري|اسلق|اسلقي|حط|حطي) (بصل|بصله|بصلتين|شويه ملح|رشه|ملح|حبه|بيضه|بيضتين|ملعقه|ملعقتين|شوي ملح) ',
  );
  static final _booked = RegExp(
    r' (booked|reserved|full|closed|open|valid|off school|on leave|away|busy) (till|until|til) '
    r'| (moved|pushed|postponed|shifted|rescheduled) to (the )?(first|second|third|\w+th|\w+st|\d+) ',
  );
  static final _rate = RegExp(
    r' (a|per) (day|year|week|hour) (?!ago|(and|i|we) (paid|gave))',
  );
  static final _sized = RegExp(
    r' (pixels?|px|cm|centimet(re|er)s?|inch|inches|percent|points?|بكسل|सेंटीमीटर|पिक्सल) ',
  );
  static final _measured = RegExp(
    r' (pixels?|px|points?|pt|inch|inches|cm|centimet(re|er)s?|met(re|er)s?|mm|feet|foot|steps|floors|bpm|calories|pages|degrees?|seconds?|kilos?|kg|percent|minutes?|hours?|years?|runs|wickets|people|days?|weeks?|months?'
    r'|पिक्सल|डिग्री|सेंटीमीटर|मीटर|मंजिल|कदम|सीटी|मिनट|घंटे|साल|दिन|रन|लोग|manzil|kadam|seeti|minute|ghante|saal|din|run|log'
    r'|بكسل|سنتي|سنتيمتر|متر|درجه|خطوه|طابق|طوابق|دقايق|دقيقه|ساعات|ساعتين|سنه|سنين|ايام|حبات|كيلو|بالميه) ',
  );
  static final _limit = RegExp(
    r' (maximum|(a|the|my) max|max (of|for|to|on|is)|limit|cap|ceiling|at most|(no|not) more than|not above|stay (under|below)|to (under|below)|stop me at|dont let me (spend|go))(?= )'
    r'|( (keep|cap|hold) (my |the )?.* (to|at|under|below) )|( (dont|do not) want to (spend|go) (more|over|above))'
    r'| (if|when|once) .*(goes?|gets?|cross(es)?|exceeds?|hits?|passes) .*(tell|warn|alert|remind|let me know|notify|ping|shout) '
    r'| (upar|zyada|jyada|ऊपर|ज्यादा) (jaye|jaaye|ho|hua|जाए|हो) .*(batana|bata dena|bolna|alert|बताना|बता देना)'
    r'| (اذا|لو) (تجاوز|زاد|زادت|وصل|وصلت|عدي|تعدي)[^ ]* .*(نبهني|خبرني|قولي|ذكرني) '
    r'| (zyada se zyada|jyada se jyada|se (zyada|jyada|upar) (nahi|nahin|na)) | (ज्यादा से ज्यादा|से (ज्यादा|ऊपर) (नहीं|नही|ना)|लिमिट|हद) '
    r'| (اقصي (شي|حد)|الحد الاقصي|سقف|حد (لل|ال)?[^ ]*|لا يزيد|ما (ابي|ابغي|بدي|اريد|عايز|ودي) (اصرف|اتجاوز) (اكثر|اكتر)?) ',
  );
  static final _spentIt = RegExp(
    r' (spent|spend so far|paid|bought|cost|costs|was|were|kharch (kiya|kiye|hua|ho gaya)|lag gaye|diye|दिए|खर्च (किया|किए|हुआ|हो गया)|صرفت|دفعت|اشتريت) ',
  );
  static final _paidOwed = RegExp(
    r'^ (?!i |we |ive )[^ ]+ (has |have |had |just |finally )*(paid|given|gave|returned|sent|settled|cleared|repaid|transferred|bed)( me)?( back)? .*(he|she|they) (still )?(owed|owes|was owing|were owing|had owed|has owed|borrowed|was own) ?'
    r'|^ (?!i |we |ive )[^ ]+ (has |just |finally )*(paid|gave|given|returned|sent)( me)?( back)? .*i (had |have |d )?(lent|loaned|gave|paid) (him|her|them|for (him|her|them)) ',
  );
  static final _oweMe = RegExp(
    r' (he|she|they|hes|shes|theyre) (still |also )?(owes?|owing) me ',
  );

  static final _gotDone = _words(
    'karaya karayi karwaya karwayi karwai karai कराई कराया करवाई करवाया '
    'صلحت غيرت حلقت غسلت',
  );
  static final _forgot = RegExp(
    r' (dont|do not) ask (me )?(how much|what it)| ((dont|do not|cant|cannot|not|didnt) (really |exactly |quite )?(remember|recall|sure|know|check)|forgot|forget|no idea|no clue|not sure) (exactly )?(how much|the (amount|total|price|bill)|what (it|i|the)|kitna)'
    r'| (kitna|kitne|kitni) .*(yaad nahi|yaad nahin|bhool|dhyan nahi)'
    r'| (kitna|kitne|kitni) (tha|the|thi|hua|hue|diye|diya|laga|lage) .*(yaad nahi|yaad nahin|bhool|message|sms|pata nahi|pata nahin)| (yaad nahi|yaad nahin|bhool gaya|bhool gayi|pata nahi|pata nahin) .*(kitna|kitne|kitni)'
    r'| (कितना|कितने|कितनी) .*(याद नहीं|ध्यान नहीं|भूल|मैसेज|पता नहीं)| (याद नहीं|भूल गया|भूल गई|पता नहीं) .*(कितना|कितने|कितनी)'
    r'| و?(نسيت|ناسي|ناسيه|ما ادري|مدري|ما اعرف|مش عارف|مش عارفه|مش فاكر|مش فاكره|ما اذكر|ما اتذكر|ما بتذكر|وما بتذكر|مش متذكر|مش متاكد|مو متاكد|مش متاكده) .*(كم|كام|بكم|بكام|قديش|المبلغ|السعر|شقد)| (كم|كام|بكم|بكام|المبلغ) .*(مش فاكر|مش فاكره|ما اذكر|ما اذكره|ما اتذكر|ما بتذكر|مش متاكد|مو متاكد|نسيت|ناسي) ',
  );

  /// "Some amount", "the usual", "baad mein dekhta hoon", "بشوف بعدين".
  static final _someMoney = RegExp(
    r' (some|a bit of|a little|certain|small) (money|amount|cash) | (the|my) usual( amount| thing)? (?!(spend|spending))'
    r'|( (check|look|tell|see|confirm|find) .*later )|( later .*(check|look|tell|see|confirm) )'
    r'| (kuch|kuchh|thode|thoda|thodi) (paise|paisa|amount|rakam) | (amount|kitne|kitna|rakam|hisaab|hisab) .*(baad mein|baad me|batayega|batayegi|bataunga|bataungi|batata|batati|dekhta|dekhti|dekh ke) '
    r'| (कुछ|थोड़े|थोड़ा|थोडे|थोडा) (पैसे|पैसा|रकम) | (रकम|कितना|कितने|हिसाब|अमाउंट) .*(बाद में|बताएगा|बताएगी|बताऊंगा|बताऊँगा|बताता|बताती|देखता|देखूंगा|देखूँगा|देख कर|देखकर) '
    r'| (شويه|شوي|بعض) (فلوس|مصاري) | (المبلغ|كم|بكم|كام|قديش) .*(بعدين|الرساله|الايميل|الواتساب|الفاتوره عندي) | بعدين .*(المبلغ|كم|بكم) | المبلغ (المعتاد|العادي) |( (شحن|سجل|سجلي|سجله|سجلها|دفعت|دفعته) .*(المبلغ|بعدين) )',
  );
  static final _sentTo = RegExp(
    r' (ko|को) .*(bheje|bheja|bhej diye|diye|diya|de diye|भेजे|भेजा|भेज दिए|दिए|दिया) ',
  );
  static final _threwIn = RegExp(
    r'^ (?!i |we |ive )[^ ]+ (just |also |has )?(threw|chipped|pitched|put|kicked) in ',
  );
  static final _handedOver = RegExp(
    r' (gave|paid|sent|put|stick|log|add|note|write|give|got|bheje|bheja|bhej|diye|diya|di|likh|likho|भेजे|भेजा|दिए|दिया|दी|लिख|लिखो|عطيت|اعطيت|اديت|دفعت|دفعته|حولت|سجل|سجله|سجلها|سجلي|حطيت) ',
  );

  static final _cardFilled = RegExp(
    r' (bhara|bhar|bharaya|bhari|bhardiya|chukaya|chuka|भरा|भर|भराया|भरवाया|भरी|चुकाया|चुका) ',
  );
  static final _ownPocket = RegExp(
    r' (apni|apne|meri|अपनी|अपने|मेरी) (jaib|jeb|jheb|pocket|जेब) (se|से) | out of my (own )?pocket | من جيبي ',
  );
  static final _mayI = RegExp(
    r' (can|could|should) (i|we) (?!(please )?(log|add|record|note|put|set|have|tell|say|split|pay ))',
  );
  static final _cardPaid = RegExp(
    r' card (is |was |has been |bill |ka bill )?(fully )?(paid|settled|cleared) ',
  );
  static final _wasIt = RegExp(
    r'^ (have|has|did|was|were) (the|my|they|we|i|it|that) ',
  );

  /// "X ne diye the, use lauta diye" went out; "X ko jo diye the woh aa gaye"
  /// came in. The last of the two says which.
  VoiceSense? _whoGave(VoiceSense top) {
    if (top != VoiceSense.settleIn && top != VoiceSense.settleOut) return null;
    final t = _said;
    if (_gaveBackAfter.hasMatch(t)) return VoiceSense.settleOut;
    if (_inAfter.hasMatch(t)) return VoiceSense.settleIn;
    return null;
  }

  static final _gaveBackAfter = RegExp(
    r' (ne|ने) .* (the|tha|थे|था) .*(lauta|wapas|chuka|de diy|लौटा|वापस|चुका|दे दि)'
    r'| (maine|मैंने) .*(lauta|wapas kar|wapas kiye|chuka|लौटा|वापस किए|वापस कर|चुका)'
    r'| (ko|nu|को) (uske|uska|uski|unke|apne|उसके|उसका|उनके) .*(lauta|wapas|de diy|chuka|लौटा|वापस|दे दि|चुका)',
  );
  static final _inAfter = RegExp(
    r' (ko|को) .* (the|tha|थे|था) .*(aa gaye|aa gaya|mil gaye|mil gaya|आ गए|मिल गए)'
    r'| (ne|ने) (mere|mera|mujhe|मेरे|मेरा|मुझे) .*(lauta|wapas|de diy|लौटा|लौट|वापस|दे दि|दिए)',
  );
  static final _gaveBack = RegExp(
    r' (lauta|lautaye|lautaya|wapas|vapas|wapis|chuka|chukaya|udhaar|udhar|लौटा|लौटाए|लौटाया|लौट|वापस|वापिस|चुकाया|उधार|رجع|رجعلي|رجعت|رد|ردلي|سدد|سددلي|وفاني|سلفه|السلفه|الدين) ',
  );
  static final _earned = RegExp(
    r' ((dukaan|dukan|shop|store|दुकान|parlour|thele|stall) .*(sale|bikri|vikri|kamai|galla|galle|सेल|बिक्री|कमाई)|(ki|di|की) (sale|bikri|vikri|kamai|बिक्री|कमाई|सेल)|(مبيعات|المبيعات|دخل المحل|المحل دخل)|(customer|client|grahak|kirayedar|ग्राहक|किरायेदार) (ne|ने)|(الزبون|العميل|المستاجر) (دفع|حول|عطاني)) ',
  );
  static const _iPaid = [
    'maine', 'मैंने', 'khareeda', 'kharida', 'se liya', 'sale mein', //
    'sale se', 'सेल में', 'सेल से', 'liya', 'लिया', 'ख़रीदा', 'खरीदा',
  ];
  static final _toThem = RegExp(
    r' (to (him|her|them)|(gave|paid|sent) (him|her|them)|(usko|unko|unhe|unhen|use|inko|isko|उसको|उनको|उन्हें|उसे|इनको|इसको) .*(diye|diya|de diye|de diya|bheje|bhej diye|दिए|दिया|भेजे|भेज दिए)|(ا?عطيت|اديت|دفعتل|حولتل|بعتل|سلمت)(ه|ها|هم)|(دفعت|حولت|ارسلت|بعت|سلمت) (له|لها|لهم)) ',
  );
  static final _toMe = RegExp(
    r' (finally |just |already )?(paid|sent|gave|transferred|wired) me ',
  );
  static const _notMoneyIn = [
    'discount', 'me back', 'charged me', 'bill', 'me a cake', 'i paid', //
    'i spent', 'i bought', 'to buy', 'cost', 'costs',
  ];
  static final _staff = _words(
    'driver drivers maid maids cook cooks nanny nannys watchman gardener '
    'cleaner cleaners helper helpers staff staffs babysitter employee '
    'employees workers worker trainer trainers bai baai naukar kaamwali '
    'chowkidar mali ayah '
    'ड्राइवर बाई आया माली नौकर चौकीदार कामवाली रसोइया '
    'الخدامه الشغاله البشكاره السايق السواق الدريول المربيه العامل العمال',
  );
  static final _wage = _words(
    'salary salaries wage wages pay pagaar tankhwah tankha '
    'सैलरी पगार तनख्वाह वेतन راتب راتبه راتبها رواتب معاش',
  );

  /// Said to somebody else, by a shopkeeper, by an advert or on television.
  bool _notForMe() {
    final t = _said;
    final money = s.of(VoiceUnitKind.currency).isNotEmpty;
    final mine =
        s.cue('i') ||
        s.cue('log') ||
        s.tokens.any(const {'my', 'mera', 'mere', 'meri'}.contains);
    final spent = s.cue('spent') && !s.after;
    final things = s.units.any((u) => u.has(VoiceUnitKind.thing));
    if (_talk.hasMatch(t) && !s.cue('split')) return true;
    if (_hears(_seller) && !mine) return true;
    if (!money && !spent && !mine && s.any(_ward)) return true;
    final game = _hears(const ['ओवर टाइम', 'over time'])
        ? 0
        : s.tokens.where(_match.contains).length;
    if (!money && !spent && !mine && (game > 1 || !things && game > 0)) {
      return true;
    }
    if (!mine) {
      final sale = _pitch.where((w) => t.contains(' $w ')).length;
      if (sale > 1) return true;
      if (_market.hasMatch(t) || _news.hasMatch(t)) return true;
    }
    // "Rahul, has the generator been serviced?", "ya Rashid, you want?".
    var i = 0;
    while (i < units.length && _calls.contains(units[i].text)) {
      i++;
    }
    if (i + 1 < units.length && !mine) {
      final u = units[i], next = units[i + 1].text;
      final somebody =
          u.has(VoiceUnitKind.person) ||
          voiceFirstName(u.text) ||
          _called.contains(u.text);
      if (somebody &&
          (_asksYou.contains(next) ||
              s.tokens.contains('you') ||
              s.tokens.contains('your'))) {
        return true;
      }
    }
    return false;
  }

  static const _calls = {'ya', 'hey', 'oye', 'arre', 'hi', 'hello', 'yo', 'يا'};
  static const _called = {
    'sister', 'brother', 'bro', 'sir', 'madam', 'maam', 'boss', 'mama', //
    'nurse', 'doctor', 'guys', 'beta', 'bhai', 'habibi',
  };
  static const _asksYou = {
    'has', 'have', 'is', 'are', 'did', 'does', 'do', 'can', 'could', 'will', //
    'would', 'what', 'when', 'where', 'why', 'how', 'please',
  };
  static final _talk = RegExp(
    r' (can you tell (the|them|him|her|everyone)|up next|stay with us|stay tuned|after the break|you want or|do you want|would you like|did you|have you|can you check|can you bring|please bring|schedule (her|him|them)|twice daily|twice a day|times a day|three times daily|after meals'
    r'|din mein (ek|do|teen|char|chaar) (baar|bar)|(दिन में|रोज) (एक|दो|तीन|चार|1|2|3) बार|goli (subah|raat)|गोली (सुबह|रात|दिन)'
    r'|(مرات|مرتين|مره) (في اليوم|باليوم|يوميا|كل يوم)|(تلات|ثلاث) مرات|حبه (الصبح|قبل|بعد|كل)'
    r'|kaunsa (karwana|karna|chahiye|lena)|kya (karwaogi|karwaoge|karwana)|कौन सा (करवाना|करना|चाहिए|लेना)|क्या करवाना'
    r'|kam nahi (hoga|hogi)|कम नहीं (होगा|होगी|करूंगा)|(اخر|احسن) سعر|(kilo|किलो) .*(dena|de do|देना|दे दो)|dena (bhaiya|bhai)) ',
  );
  static const _seller = [
    'cash or card', 'cash ya card', 'card or cash', 'your total is', //
    'your change', 'your bill is', 'next customer', 'कैश या कार्ड',
    'كاش ولا بطاقه', 'كاش او بطاقه',
  ];
  static final _ward = _words(
    'patient patients drip dose dosage mg ml milligrams bp paracetamol '
    'injection ward मरीज المريض جرعه',
  );
  static final _match = _words(
    'warriors timeout halftime wicket wickets innings overs kickoff nil '
    'offside lakers celtics nba ipl touchdown striker goalkeeper scoreline '
    'umpire referee विकेट ओवर الشوط الهدف المباراه',
  );
  static final _market = RegExp(
    r' (index|sensex|nifty|the market|الموشر|سوق دبي|سوق ابوظبي|السوق المالي|सेंसेक्स|निफ्टी) .*(points|point|percent|نقطه|نقاط|अंक|ank) ',
  );
  static final _news = RegExp(
    r' (khabron|samachar|समाचार|खबरें|ताजा खबर|मुख्य समाचार|نشره|نشره الاخبار|اخبار الساعه|interbank|इंटरबैंक) '
    r'|(sona|sone|gold|chandi|petrol|dollar|dirham|rupaya|share|bazaar|सोना|सोने|चांदी|चाँदी|पेट्रोल|डॉलर|दिरहम|रुपया|बाजार|शेयर|الذهب|النفط|الدولار|الموشر) .*(sasta|sasti|mehnga|mehngi|mahanga|gira|girkar|badh gaya|badh gaye|band hua|ke paar|pahunch|सस्ता|सस्ती|महंगा|महंगी|गिरा|गिरावट|बढ़ गए|बढ गए|बढ गया|बंद हुआ|के पार|पहुंच) '
    r'|(ارتفع|انخفض|هبط|صعد|نزل) (سعر|الذهب|النفط|الدولار|الموشر|اسعار) ',
  );
  static const _pitch = [
    'only', 'sirf', 'free', 'muft', 'offer', 'offers', 'hurry', 'jaldi', //
    'limited', 'mega sale', 'big sale', 'discount', 'call now', 'order now',
    'buy now', 'today only', 'starting from', 'starting at', 'exclusive',
    'book now', 'get one', 'dont miss', 'kijiye', 'visit us', 'per month',
    'सिर्फ', 'मुफ्त', 'ऑफर', 'छूट', 'जल्दी', 'कीजिए', 'عرض', 'عروض', 'مجانا',
    'خصم', 'سارع', 'سارعوا', 'فقط', 'لا تفوت', 'لفتره محدوده',
  ];

  /// Whether to ask before saving: little in the words says it is a payment.
  bool doubtful(VoiceSense top, double p) {
    if (scores == null || scores!.category.isEmpty) return false;
    if (!_acts(_intentOf(top))) return false;
    // Another meaning is nearly as likely.
    if (p < .7 &&
        VoiceSense.values.any(
          (x) =>
              x != top &&
              _intentOf(x) != VoiceIntent.none &&
              scores!.of(x) >= _rival &&
              scores!.of(x) < p,
        )) {
      return true;
    }
    if (top != VoiceSense.expense && top != VoiceSense.income) return false;
    final known = units.any(
      (u) =>
          u.kind == VoiceUnitKind.shop ||
          u.kind == VoiceUnitKind.currency ||
          u.kind == VoiceUnitKind.cash ||
          u.has(VoiceUnitKind.thing) ||
          u.has(VoiceUnitKind.categoryName) ||
          u.has(VoiceUnitKind.cardWord),
    );
    if (known || s.cue('spent') || s.cue('log') || s.cue('incomen')) {
      return p < _sureKnown && scores!.of(VoiceSense.none) > .15;
    }
    // "Blah, 60": a word nobody knows and a number.
    if (units.length == 2) return true;
    return p < _sureUnknown;
  }

  static const _rival = .38, _sureKnown = .6, _sureUnknown = .75;

  // ---- amounts ----

  /// The numbers that are money: not dates, times, counts, percentages or
  /// people.
  List<_Money> moneyIn(List<VoiceUnit> us, {bool loose = false}) {
    final out = <_Money>[];
    for (var i = 0; i < us.length; i++) {
      final v = us[i].number;
      if (v == null || v <= 0) continue;
      if (!loose && _notMoney(us, i)) continue;
      final next = i + 1 < us.length ? us[i + 1] : null;
      final prev = i > 0 ? us[i - 1] : null;
      String? cur;
      var end = i + 1, at = i;
      if (next != null && next.kind == VoiceUnitKind.currency) {
        cur = next.str(VoiceUnitKind.currency);
        end = i + 2;
      } else if (prev != null &&
          prev.kind == VoiceUnitKind.currency &&
          (i < 2 || us[i - 2].number == null)) {
        cur = prev.str(VoiceUnitKind.currency);
        at = i - 1;
      }
      var value = v;
      if (cur == null && next != null && !loose) {
        final w = next.text;
        if ((v <= 31 || v >= 1900 && v <= 2100) &&
                (next.has(VoiceUnitKind.month) ||
                    (prev?.has(VoiceUnitKind.month) ?? false)) ||
            // "ميتين وخمسين، يوم الاتنين": the day, not 250 days.
            _countOf.contains(w) &&
                !(i + 2 < us.length && us[i + 2].has(VoiceUnitKind.weekday)) ||
            _clock.contains(w) ||
            (prev != null && _beforeCount.contains(prev.text))) {
          continue;
        }
        // "2 coffees", "3 shirts for 120": a count, when another number is
        // the price.
        if (v <= 12 &&
            !(s.arabic && (us[i].text.startsWith('ب') || w.startsWith('و'))) &&
            (next.has(VoiceUnitKind.thing) ||
                next.kind == VoiceUnitKind.word && next.text.endsWith('s')) &&
            us.any((u) => u.number != null && u != us[i])) {
          continue;
        }
      }
      // "Three dirhams and a half", "بدرهم ونص".
      if (cur != null &&
          value < 1000 &&
          end < us.length &&
          us[end].text == 'ونص' &&
          (end + 1 == us.length || us[end + 1].kind != VoiceUnitKind.person)) {
        value += .5;
        end++;
      }
      // "45 dirhams 50 fils", "233 and 50 fils".
      if (value == value.roundToDouble() && end + 1 < us.length) {
        var k = end;
        if (us[k].text == 'and' || us[k].text == 'و') k++;
        if (k + 1 < us.length &&
            us[k].number != null &&
            us[k].number! < 100 &&
            _fils.contains(us[k + 1].text)) {
          value += us[k].number! / 100;
          end = k + 2;
        }
      }
      // "Eleven pounds fifty".
      if (cur != null &&
          end + 1 == us.length &&
          value < 1000 &&
          value == value.roundToDouble() &&
          us[end].number != null &&
          us[end].number! >= 10 &&
          us[end].number! < 100) {
        value += us[end].number! / 100;
        end++;
      }
      out.add((value: value, currency: cur, at: at, end: end));
      i = math.max(i, end - 1);
    }
    return out;
  }

  /// "That one", "four of us", "a couple of hundred".
  bool _notMoney(List<VoiceUnit> us, int i) {
    final t = us[i].text;
    String at(int j) => j >= 0 && j < us.length ? us[j].text : '';
    final unit =
        i + 1 < us.length && us[i + 1].kind == VoiceUnitKind.currency ||
        i > 0 && us[i - 1].kind == VoiceUnitKind.currency;
    if (t == 'one' && !unit && us.length > 1) return true;
    // "लिख दो, बीस था": "do" is "please", not two.
    if (const {'do', 'दो'}.contains(t) && _please.contains(at(i - 1))) {
      return true;
    }
    // "الساعة خمسة": five o'clock.
    if (!unit && at(i - 1) == 'الساعه') return true;
    // "Room 204", "gate B12", "chair two"; but "hotel room, 400".
    if (!unit &&
        i > 0 &&
        _numbered.contains(at(i - 1)) &&
        !_pausedAfter(us[i - 1]) &&
        (_place.contains(at(i - 2)) || us[i].number! < 10)) {
      return true;
    }
    if (!unit && _inName(us, i)) return true;
    if (at(i + 1) == 'of' && const {'us', 'them', 'you'}.contains(at(i + 2))) {
      return true;
    }
    return const {'hundred', 'thousand', '100', '1000'}.contains(t) &&
        (at(i - 1) == 'of' && at(i - 2) == 'couple' ||
            const {'few', 'some', 'couple', 'several'}.contains(at(i - 1)));
  }

  /// A comma or a stop straight after [u].
  bool _pausedAfter(VoiceUnit u) =>
      RegExp('${RegExp.escape(u.text.split(' ').last)}\\s*[,.;،।]')
          .hasMatch(s.text.toLowerCase());

  static const _numbered = {
    'room', 'flat', 'gate', 'bed', 'seat', 'chair', 'platform', 'floor', //
    'apartment', 'villa', 'ward', 'channel', 'episode', 'chapter', 'page',
    'terminal', 'level', 'lane', 'number', 'block', 'table', 'route', 'kamra',
    'कमरा', 'غرفه', 'بوابه', 'رقم', 'الغرفه', 'unit', 'left', 'right', 'line',
  };
  static const _place = {'in', 'at', 'to', 'from', 'of', 'the', 'في', 'upper'};

  /// "At Comptoir 102, ninety-one": the number of a shop's name, when the
  /// price follows it.
  bool _inName(List<VoiceUnit> us, int i) {
    if (i < 2 || i + 1 >= us.length) return false;
    var k = i - 1;
    while (k >= 0 &&
        us[k].kind == VoiceUnitKind.word &&
        !_stop.contains(us[k].text)) {
      k--;
    }
    if (k < 0 || k == i - 1 || !_shopBefore.contains(us[k].text)) return false;
    final next = us[i + 1];
    if (next.number == null) return false;
    return !_pausedAfter(us[i - 1]);
  }

  static final _please = _words(
    'likh bana kar daal laga bata jod hata rakh de kara karwa bhej dikha '
    'लिख बना कर डाल लगा बता जोड़ हटा रख दे करा करवा भेज दिखा नोट सेव',
  );
  static final _countOf = _words(
    'pixel pixels px points pt inch inches cm centimetre centimetres '
    'centimeter centimeters metre metres meter meters mm feet foot kph steps '
    'floors bpm calories pages degree minutes seconds second पिक्सल डिग्री '
    'सेंटीमीटर मीटर मंज़िल मंजिल क़दम कदम सीटी chammach चम्मच manzil kadam '
    'seeti pixel degree بكسل سنتي سنتيمتر متر درجه خطوه طابق طوابق ثانيه '
    'ثواني ملعقه ملاعق حبات بالميه '
    'percent points نقطه نقاط अंक mg ml tablets pills runs wickets overs '
    'degrees people days day weeks week months years km kilometers '
    'kilometres metres minutes hours times persons log logon din '
    'hafte mahine saal baar minute ghante लोग लोगों दिन हफ्ते महीने '
    'साल बार मिनट اشخاص ايام يوم اسابيع اسبوع شهور سنه سنين مرات مره '
    'دقايق دقيقه ساعات kilo kilos kg litres',
  );
  static const _clock = {'am', 'pm', 'oclock', 'baje', 'बजे'};
  static const _beforeCount = {'last', 'past', 'next', 'pichle', 'الساعه'};
  static const _fils = {
    'fils',
    'fills',
    'phils',
    'fil',
    'paise',
    'cents',
    'فلس',
    'पैसे',
    'फिल्स', //
  };

  /// "50 no wait 60": the last one said is meant.
  List<_Money> _settled(List<_Money> all) {
    if (all.length < 2) return all;
    // "190 each for the two of us, so 380": the last one is the whole.
    if (all.length == 2 && all[1].value > all[0].value) {
      final before = all[1].at > 0 ? units[all[1].at - 1].text : '';
      if (const {
            'so',
            'total',
            'toh',
            'to',
            'yaani',
            'matlab',
            'kul',
            'यानी',
            'तो',
            'कुल',
            'يعني',
            'المجموع',
          }.contains(before) &&
          (all[1].value % all[0].value).abs() < .01) {
        return [
          all[1].currency == null
              ? (
                  value: all[1].value,
                  currency: all[0].currency,
                  at: all[1].at,
                  end: all[1].end,
                )
              : all[1],
        ];
      }
    }
    final last = _final(all);
    if (last != null) return [last];
    final out = <_Money>[all.first];
    for (final m in all.skip(1)) {
      final from = units[out.last.end - 1].end, to = units[m.at].start;
      final between = s.tokens.sublist(math.min(from, to), to);
      final fixed =
          between.any(_oops.contains) ||
          _remade.any(' ${between.join(' ')} '.contains) ||
          between.isNotEmpty &&
              between.every(_pause.contains) &&
              between.any((w) => w.startsWith('h') || w.startsWith('u'));
      // "Two eighty, actually no she gave me a discount, two fifty".
      final sharp =
          between.length > 1 &&
          (between.first == 'actually' ||
              between.first == 'no' && between[1] == 'no' ||
              between.first == 'sorry' ||
              between.first == 'wait');
      final bare =
          between.length <=
              (sharp || ' ${between.join(' ')} '.contains(' make it ')
                  ? 9
                  : 5) &&
          !between.any(const {'or', 'ya', 'या', 'او', 'ولا'}.contains);
      if (fixed && bare) {
        out.last = m.currency == null && out.last.currency != null
            ? (
                value: m.value,
                currency: out.last.currency,
                at: m.at,
                end: m.end,
              )
            : m;
      } else if (m.value == out.last.value &&
          between.length <= 3 &&
          !between.any(_joinWords.contains)) {
        out.last = m.currency == null ? out.last : m;
      } else {
        out.add(m);
      }
    }
    return out;
  }

  /// "Insurance took 240, so sixty from me", "I gave one fifty so make it
  /// one fifty": what was paid in the end, when that is said.
  _Money? _final(List<_Money> all) {
    if (s.cue('split')) return null;
    final m = all.last, prev = all[all.length - 2];
    final at = units[m.at].start;
    final before = s.tokens.sublist(math.max(0, at - 4), at);
    final since = s.tokens.sublist(units[prev.end - 1].end, at);
    final cur = m.currency ?? all.map((x) => x.currency).nonNulls.firstOrNull;
    final it = (value: m.value, currency: cur, at: m.at, end: m.end);
    final glued = units[m.at].text;
    // Said once more to be written down.
    final again = all.take(all.length - 1).any((x) => x.value == m.value);
    final tail = [...since, ...s.tokens.skip(units[m.end - 1].end)];
    if (again &&
        all.first.value != m.value &&
        since.length < 7 &&
        !units
            .sublist(prev.end, m.at)
            .any(
              (u) => u.has(VoiceUnitKind.thing) || u.has(VoiceUnitKind.shop),
            ) &&
        (tail.any(_writeIt.contains) ||
            ' ${since.join(' ')} '.contains(' make it '))) {
      return it;
    }
    if (_lessened.hasMatch(_said) &&
        (m.value < all.first.value ||
            all.first.end < units.length &&
                const {
                  'off',
                  'discount',
                  'less',
                }.contains(units[all.first.end].text)) &&
        (before.any(_inTheEnd.contains) || glued.startsWith('ف'))) {
      return it;
    }
    return null;
  }

  static final _lessened = RegExp(
    r' (discount|off|coupon|voucher|insurance|covered|covers|reimbursed|डिस्काउंट|छूट|बीमा|इंश्योरेंस|chhoot|chhut|التامين|خصم|الخصم|تخفيض) ',
  );
  static final _inTheEnd = _words(
    'paid pay so me only finally final ended came total diye diya diye to toh maine '
    'दिए दिया तो मैंने دفعت فدفعت ودفعت يعني علي عليي طلع طلعت صار صارت '
    'فطلع وعلي',
  );
  static final _writeIt = _words(
    'likho likh likhna likhlo put write log record note add लिखो लिख लिखना '
    'سجل سجلها اكتب اكتبها حط حطها',
  );

  static const _remade = [
    ' make that ', ' make it ', ' scratch that ', ' or rather ', ' i mean ', //
    ' actually ',
  ];
  static final _oops = _words(
    'no nope sorry wait actually mean correction rather nahi nahin '
    'galat matlab balki नहीं नही गलत मतलब बल्कि सॉरी لا قصدي اقصد '
    'اسف عفوا غلط اقصدي',
  );

  /// Words between two amounts when the speaker is not sure of the first.
  static final _doubt = _words(
    'or was it is that maybe perhaps actually wait no hmm um uh i think could '
    'have been ke aas paas kareeb karib lagbhag around about roughly حوالي '
    'تقريبا rupaye rs dirham dirhams درهم ya या shayad شायद tha thi था थी او ولا يمكن كان كانت',
  );

  /// Sounds made while thinking of the right amount.
  static final _pause = _words(
    'hmm hm um umm uh uhh er erm i think mean make it say well let me see '
    'arre are matlab',
  );

  /// "Sixty-something", "ninety odd", "fifty-ish": not an amount to save.
  bool _vague(_Money m) {
    var e = m.end;
    if (m.currency != null && units[e - 1].number == null) e--;
    for (final j in [e, m.end]) {
      if (j < units.length &&
          _about.contains(units[j].text) &&
          !_pausedAfter(units[j - 1])) {
        return true;
      }
    }
    return false;
  }

  static final _about = _words(
    'something somethin odd ish kuch कुछ وشي وشوي وكسور somewhat',
  );

  /// "fifteen or fifty": they do not know either.
  bool _eitherAmount(List<_Money> m) {
    if (m.length < 2) return false;
    if (_notSure.hasMatch(_said)) return true;
    for (var i = 1; i < m.length; i++) {
      final from = units[m[i - 1].end - 1].end, to = units[m[i].at].start;
      if (to < from) continue;
      final between = s.tokens.sublist(from, to);
      final near =
          m[i].value > m[i - 1].value && m[i].value <= m[i - 1].value * 2 ||
          m[i - 1].value < 100 && m[i].value % 100 == 0;
      // "Between sixty and seventy", "shayad sattar assi".
      if (near &&
          (between.isEmpty && s.any(_perhaps) ||
              (between.isEmpty ||
                      between.length == 1 && _and.contains(between.first)) &&
                  s.any(const {'between', 'بين', 'beech', 'बीच'}))) {
        return true;
      }
      if (between.any(_either.contains) &&
          (between.length <= 2 ||
              between.length <= 6 && between.every(_doubt.contains))) {
        return true;
      }
    }
    return false;
  }

  static const _either = {
    'or', 'ya', 'या', 'او', 'ولا', 'maybe', 'ki', 'कि', 'يمكن', 'perhaps', //
  };
  static final _perhaps = _words(
    'shayad maybe perhaps around about like roughly shayed शायद करीब लगभग '
    'kareeb lagbhag يمكن تقريبا حوالي شي',
  );

  /// "I forget", "yaad nahi", "مش فاكر": how much it was, unless it is the
  /// card, the place or the day that is forgotten.
  static final _notSure = RegExp(
    r' (not (really |quite |too |so )?sure|(dont|do not|cant|cannot) (really |exactly |quite )?(remember|recall)|i forget|i forgot|have to count|need to count|not counted( yet)?|will check|ill check)(?! (which|where|who|when|the (card|shop|place|name|day)|to |if ))( (exactly|now|how much|what it was|the amount|later|honestly))? $'
    r'| ((yaad|dhyan|dhyaan|pakka|theek se yaad|pata) (nahi|nahin)|bhool (gaya|gayi))( (hai|hain|aa raha|ab|kitna|kitne|exactly))* $'
    r'| ((याद|ध्यान|पक्का|पता) (नहीं|नही)|भूल (गया|गई))( (है|हैं|आ रहा|अब|कितना|कितने))* $'
    r'| (ما ادري|مدري|مش فاكر|مش فاكره|مش متاكد|مش متاكده|مو متاكد|مو متاكده|نسيت|ناسي|ما اذكر|ما اتذكر|ما بتذكر|مش عارف|مش عارفه|لازم اعدهم)( (بالضبط|كم|بالزبط|كام|والله))* $',
  );

  // ---- when ----

  int? daysIn(List<VoiceUnit> us) {
    final t = _today();
    for (var i = 0; i < us.length; i++) {
      final u = us[i];
      final next = i + 1 < us.length ? us[i + 1] : null;
      // "2 days ago", "do din pehle", "قبل يومين".
      final n = u.number;
      if (n != null && n < 60 && next != null) {
        final unit = _dayUnits[next.text];
        final last = i + 2 < us.length ? us[i + 2].text : '';
        if (unit != null &&
            (_ago.contains(last) || (i > 0 && us[i - 1].text == 'قبل'))) {
          return (n * unit).round();
        }
      }
      if ((u.text == 'قبل') && next != null) {
        if (next.text == 'يومين') return 2;
        if (next.text == 'اسبوع') return 7;
        if (next.text == 'اسبوعين') return 14;
      }
      if (_dayUnits.containsKey(u.text) &&
          next != null &&
          _ago.contains(next.text) &&
          i > 0 &&
          const {'a', 'one', 'ek', 'एक'}.contains(us[i - 1].text)) {
        return _dayUnits[u.text]!;
      }
      final d = u.can[VoiceUnitKind.day];
      if (d is int) return d;
      final w = u.can[VoiceUnitKind.weekday];
      if (w is int) {
        final back = (t.weekday - w) % 7;
        return back == 0 ? 7 : back;
      }
      if (u.has(VoiceUnitKind.month)) {
        final m = u.can[VoiceUnitKind.month]! as int;
        num? day;
        for (final j in [i - 1, i + 1, i - 2, i + 2]) {
          if (j < 0 || j >= us.length) continue;
          day = us[j].number ?? us[j].can[VoiceUnitKind.ordinal] as num?;
          if (day != null) break;
        }
        if (day != null && day >= 1 && day <= 31) return _back(day.round(), m);
      }
      final o = u.can[VoiceUnitKind.ordinal];
      if (o is int &&
          i > 0 &&
          (us[i - 1].text == 'the' || us[i - 1].text == 'on')) {
        return _back(o, null);
      }
      if (u.str(VoiceUnitKind.period) == 'last_week' &&
          us.every((x) => !x.has(VoiceUnitKind.weekday))) {
        return 7;
      }
    }
    return null;
  }

  int? _back(int day, int? month) {
    final t = _today();
    var d = DateTime.utc(t.year, month ?? t.month, day);
    if (d.isAfter(t)) {
      d = month == null
          ? DateTime.utc(t.year, t.month - 1, day)
          : DateTime.utc(t.year - 1, month, day);
    }
    return t.difference(d).inDays;
  }

  static final _dayUnits = {
    for (final e in vxDayUnits.entries) voiceKey(e.key): e.value.toInt(),
  };
  static const _ago = {'ago', 'back', 'before', 'pehle', 'pahle', 'पहले'};

  // ---- cards and accounts ----

  static String _k(String t) => voiceKey(t);

  bool _sameBank(String bank, String issuer) {
    final a = _k(bank), b = _k(issuer);
    if (a == b || a.contains(b) || b.contains(a)) return true;
    final alias = vxBanks[bank];
    return alias != null &&
        alias
            .split('|')
            .any((w) => _k(w) == b || ' $b '.contains(' ${_k(w)} '));
  }

  /// The owned card the words mean, or every one that fits. [bare]: a bank
  /// alone counts ("the Mashreq one").
  ({String? id, List<String> fits, String? hint, int at}) cardIn(
    List<VoiceUnit> us, {
    bool bare = false,
  }) {
    final score = <String, int>{};
    String? hint;
    var at = -1;
    final word = us.any((u) => u.has(VoiceUnitKind.cardWord));
    for (var i = 0; i < us.length; i++) {
      final u = us[i];
      void hit(String id, int v) {
        score[id] = (score[id] ?? 0) + v;
        hint ??= u.text;
        if (at < 0) at = i;
      }

      final four =
          u.str(VoiceUnitKind.last4) ??
          (bare && u.number != null ? '${u.number!.round()}' : null);
      final bank = u.str(VoiceUnitKind.bank);
      final name = u.str(VoiceUnitKind.cardName);
      final own = u.str(VoiceUnitKind.card);
      final near =
          bare ||
          word ||
          (i > 0 && us[i - 1].has(VoiceUnitKind.bank)) ||
          !u.has(VoiceUnitKind.shop);
      for (final c in ctx.cards) {
        if (four != null && four == c.last4) hit(c.id, 20);
        if (own == c.id) hit(c.id, 12);
        if (bank != null && _sameBank(bank, c.issuer)) hit(c.id, 5);
        if (name != null && near) {
          final n = _k(c.name);
          if (n == _k(name) ||
              (' $n '.contains(' ${_k(name)} ')) ||
              n.startsWith('${u.text} ')) {
            hit(c.id, 4);
          }
        }
      }
      // A bank that is said and not owned rules out the others.
      if (bank != null &&
          !ctx.cards.any((c) => _sameBank(bank, c.issuer)) &&
          score.isEmpty) {
        hint ??= u.text;
      }
    }
    if (score.isEmpty) {
      return (id: null, fits: const [], hint: word ? hint : null, at: at);
    }
    final top = score.values.reduce(math.max);
    final fits = [
      for (final e in score.entries)
        if (e.value == top) e.key,
    ];
    return (
      id: fits.length == 1 ? fits.first : null,
      fits: fits,
      hint: hint,
      at: at,
    );
  }

  /// The card named beside the word "card" when no name is known as it was
  /// written: the own card that sounds like it, or an empty id when none
  /// does. Null when no name was said ("my card", "the credit card").
  ({String id, int at})? _cardSaid(List<VoiceUnit> us) {
    if (ctx.cards.isEmpty) return null;
    for (var i = 0; i < us.length; i++) {
      if (!us[i].has(VoiceUnitKind.cardWord)) continue;
      final w = <String>[];
      var at = i;
      var marked = false;
      bool plain(VoiceUnit u) =>
          u.number == null &&
          const {
            VoiceUnitKind.word,
            VoiceUnitKind.maybeShop,
            VoiceUnitKind.shop,
            VoiceUnitKind.person,
            VoiceUnitKind.currency,
          }.contains(u.kind);
      if (s.arabic) {
        // "بطاقة المشرك".
        for (var j = i + 1; j < us.length && w.length < 3; j++) {
          if (!plain(us[j]) || _stop.contains(us[j].text)) break;
          w.add(us[j].text);
          marked = true;
        }
      } else {
        for (var j = i - 1; j >= 0 && w.length < 4; j--) {
          final t = us[j].text;
          if (_beforeCard.contains(t)) {
            marked = true;
            // "On my a dc b card": the letters go on; "with the".
            break;
          }
          if (!plain(us[j])) {
            marked = us[j].number != null;
            break;
          }
          w.insert(0, t);
          at = j;
        }
        if (at == 0) marked = true;
      }
      if (!marked || w.isEmpty || w.every(_anyCard.contains)) continue;
      final heard = w.where((x) => !_anyCard.contains(x)).join();
      String? best;
      var gap = .36, second = 9.0;
      for (final c in ctx.cards) {
        var g = 9.0;
        for (final name in _cardNames(c)) {
          g = math.min(g, _cardGap(heard, name));
        }
        if (g < gap) {
          second = gap;
          (best, gap) = (c.id, g);
        } else {
          second = math.min(second, g);
        }
      }
      if (best != null && second - gap > .04) return (id: best, at: at);
      // One stray word that no card is called by is no name to ask about
      // when it is an everyday one ("birthday card").
      if (w.any((x) => _stop.contains(x) || s.common(x) && x.length > 3)) {
        continue;
      }
      return (id: '', at: at);
    }
    return null;
  }

  static const _beforeCard = {
    'on', 'with', 'my', 'the', 'using', 'by', 'via', 'from', 'mere', 'meri', //
    'mera', 'apne', 'apni', 'मेरे', 'अपने', 'to', 'for', 'se', 'से', 'aur',
    'और', 'and',
  };
  static final _anyCard = _words(
    'credit debit new same other old bank gift metro nol sim id black gold '
    'visa master mastercard amex company office work his her their this that '
    'which or cash birthday greeting business one a red green blue second '
    'first main own travel prepaid smart sd memory business visiting library '
    'silver platinum red green blue kisi koi naya naye purana '
    'क्रेडिट डेबिट नए नया पुराने दूसरे بنكيه ائتمان الائتمان البنك ثانيه '
    'جديده شحن',
  );

  Iterable<String> _cardNames(VoiceCardOption c) sync* {
    for (final n in [c.issuer, c.name, c.name.split(' ').first]) {
      yield voiceKey(n).replaceAll(' ', '');
    }
    final first = voiceKey(c.issuer).split(' ').first;
    if (first.length > 5) yield first;
    for (final e in vxBanks.entries) {
      if (_k(e.key) != _k(c.issuer)) continue;
      for (final w in e.value.split('|')) {
        yield voiceKey(w).replaceAll(' ', '');
      }
    }
  }

  /// How far [heard] is from a card's [name]: letters for initials ("ad",
  /// "adb"), the sound for a word ("masha").
  static double _cardGap(String heard, String name) {
    if (name.length < 3) return 9;
    if (heard == name) return 0;
    final initials =
        RegExp(r'^[a-z]{3,5}$').hasMatch(name) &&
        (!RegExp('[aeiou]').hasMatch(name.substring(1)) ||
            voiceEdits(name, 'adcb') == 0);
    if (initials) {
      if (heard.length > 1 &&
          name.startsWith(heard) &&
          heard.length * 2 >= name.length) {
        return .2;
      }
      return heard.length > 2 && voiceEdits(name, heard) <= 1 ? .15 : 9;
    }
    if (heard.length < 4) return 9;
    final a = voiceSound(heard), b = voiceSound(name);
    var g = voiceSoundGap(a, b);
    // "Masha" for Mashreq: the end is swallowed.
    if (a.length > 3 && b.length > a.length) {
      g = math.min(g, voiceSoundGap(a, b.substring(0, a.length)) + .1);
      g = math.min(g, voiceSoundGap(a, b.substring(0, a.length - 1)) + .1);
    }
    return g;
  }

  /// Accounts said, in order, each with the marker that gives its side:
  /// -1 out of it, 1 into it, 0 not said.
  List<({String? id, int side, int at})> accountsIn(List<VoiceUnit> us) {
    final out = <({String? id, int side, int at})>[];
    for (var i = 0; i < us.length; i++) {
      final u = us[i];
      final bank = u.str(VoiceUnitKind.bank);
      final kind = u.str(VoiceUnitKind.accountKind);
      final cash = u.has(VoiceUnitKind.cash) || _atm.contains(u.text);
      String? id = u.str(VoiceUnitKind.account);
      var end = i + 1, start = i;
      // "To my Wio for savings" names one account.
      if (id == null &&
          bank == null &&
          i > 0 &&
          us[i - 1].text == 'for' &&
          out.isNotEmpty) {
        continue;
      }
      if (id == null && (bank != null || kind != null)) {
        var b = bank, k = kind;
        while (end < us.length &&
            end - i < 5 &&
            (us[end].has(VoiceUnitKind.accountKind) ||
                us[end].has(VoiceUnitKind.accountWord) ||
                (b == null && us[end].has(VoiceUnitKind.bank)) ||
                const {
                      'my',
                      'the',
                      'wale',
                      'wala',
                      'ke',
                      'के',
                      'वाले',
                    }.contains(us[end].text) &&
                    end + 1 < us.length &&
                    (us[end + 1].has(VoiceUnitKind.accountWord) ||
                        us[end + 1].has(VoiceUnitKind.accountKind)))) {
          b ??= us[end].str(VoiceUnitKind.bank);
          k ??= us[end].str(VoiceUnitKind.accountKind);
          end++;
        }
        // "My ADCB card" is not the ADCB account.
        if (k == null &&
            end < us.length &&
            (us[end].has(VoiceUnitKind.cardWord) ||
                us[end].has(VoiceUnitKind.cardName))) {
          continue;
        }
        final fits = [
          for (final a in ctx.accounts)
            if ((b == null || _accountBank(b, a.name)) &&
                (k == null || _k(a.name).contains(k)))
              a.id,
        ];
        final byBank = b == null
            ? const <String>[]
            : [
                for (final a in ctx.accounts)
                  if (_accountBank(b, a.name)) a.id,
              ];
        // "My savings", with one here and one abroad: the one here.
        final home = b != null || fits.length < 2
            ? const <String>[]
            : [
                for (final a in ctx.accounts)
                  if (fits.contains(a.id) && a.currency == ctx.homeCurrency)
                    a.id,
              ];
        id = fits.length == 1
            ? fits.first
            : home.length == 1
            ? home.first
            : fits.isEmpty && byBank.length == 1
            ? byBank.first
            : null;
        if (id == null && fits.isEmpty && byBank.isEmpty) continue;
      } else if (id == null && cash) {
        for (final a in ctx.accounts) {
          if (_k(a.name) == 'cash') id = a.id;
        }
        if (id == null) continue;
      } else if (id == null) {
        continue;
      }
      while (start > 0 &&
          (us[start - 1].has(VoiceUnitKind.accountWord) ||
              const {'my', 'the', 'في', 'a'}.contains(us[start - 1].text))) {
        // "من حسابي في أبوظبي التجاري": the marker stands before "my account".
        if (us[start - 1].text == 'في' &&
            !(start > 1 && us[start - 2].has(VoiceUnitKind.accountWord))) {
          break;
        }
        start--;
      }
      // "From mmhnd savings": a bank nobody can read stands between.
      if (!s.after &&
          bank == null &&
          start > 1 &&
          us[start - 1].kind == VoiceUnitKind.word &&
          !_stop.contains(us[start - 1].text) &&
          (_outBefore.contains(us[start - 2].text) ||
              _intoBefore.contains(us[start - 2].text))) {
        start--;
      }
      final before = start > 0 ? us[start - 1].text : '';
      final after = end < us.length ? us[end].text : '';
      var side = 0;
      if (s.after && _outAfter.contains(after)) {
        side = -1;
      } else if (s.after && _intoAfter.contains(after)) {
        side = 1;
      } else if (_outBefore.contains(before)) {
        side = -1;
      } else if (_intoBefore.contains(before) ||
          start < i && us[start].text.startsWith('لحساب') ||
          (s.arabic && us[i].text.startsWith('ل') && before != 'من')) {
        side = 1;
      }
      if (cash && _atm.contains(u.text)) side = side == 0 ? -1 : side;
      out.add((id: id, side: side, at: i));
      i = end - 1;
    }
    return out;
  }

  bool _accountBank(String bank, String name) {
    final n = ' ${_k(name)} ';
    return n.contains(' ${_k(bank)} ') ||
        (vxBanks[bank]?.split('|').any((w) => n.contains(' ${_k(w)} ')) ??
            false);
  }

  static const _atm = {'machine', 'atm', 'الصراف', 'एटीएम', 'صراف'};
  static const _outBefore = {'from', 'of', 'من', 'mula', 'galing'};
  static const _intoBefore = {
    'to',
    'into',
    'in',
    'towards',
    'toward',
    'الى',
    'الي',
    'ل',
    'لحساب',
    'في', //
    'علا', 'onto', 'sa',
  };
  static const _outAfter = {'se', 'से', 'say', 'ninnu'};
  static const _intoAfter = {
    'mein', 'me', 'main', 'ko', 'pe', 'par', 'में', 'को', 'पर', 'पे', //
    'ilekku',
  };

  // ---- people ----

  /// Known people, and names after "with". [answer]: the words are only a
  /// name.
  List<String> people(
    List<VoiceUnit> us, {
    bool answer = false,
    bool shared = false,
  }) {
    final out = <String>[];
    void add(String n) {
      if (!out.contains(n)) out.add(n);
    }

    final shops = _spans(VoiceSpanKind.shop, us).where((x) => x.p >= .5);
    for (final u in us) {
      final p = u.str(VoiceUnitKind.person);
      if (_notHim.contains(u.text)) {
        continue;
      }
      // "النص علي": half is on me, not Ali.
      if (u.text == 'علي' &&
          us.last == u &&
          us.length > 1 &&
          const {
            'النص',
            'نص',
            'الباقي',
            'نصها',
            'الحساب',
          }.contains(us[us.length - 2].text)) {
        continue;
      }
      // "الستين اللي علي": which I owe.
      if (const {'علي', 'عليي'}.contains(u.text) &&
          us.indexOf(u) > 0 &&
          const {
            'طلع', 'طلعت', 'صار', 'صارت', 'يعني', 'وقف', 'حسبها', //
            'اللي',
            'الي',
            'كان',
            'كانت',
            'عاد',
            'ما',
            'الفاتوره',
            'هالفاتوره',
            'هاي',
          }.contains(us[us.indexOf(u) - 1].text)) {
        continue;
      }
      // "علي الحلاقة": "on", written like the name; "وعلى راهول" too.
      final next = us.indexOf(u) + 1;
      final i = us.indexOf(u);
      if (u.text == 'وعلي' &&
          !(i > 0 &&
              (us[i - 1].text == 'انا' ||
                  us[i - 1].has(VoiceUnitKind.person))) &&
          !_pausedAfter(u) &&
          next < us.length &&
          !us[next].text.startsWith('و')) {
        continue;
      }
      if (u.text == 'علي' &&
          next < us.length &&
          (us[next].text.startsWith('ال') ||
              const {
                'شي',
                'فلوس',
                'دين',
                'وعلا',
                'وعلي',
              }.contains(us[next].text))) {
        continue;
      }
      if (p != null &&
          (answer ||
              !shops.any(
                (x) =>
                    x.end - x.at > 1 &&
                    u.start >= units[x.at].start &&
                    u.start < units[x.end - 1].end,
              ))) {
        add(p);
      }
    }
    if (!answer) {
      for (final x in _spans(VoiceSpanKind.person, us)) {
        final w = [
          for (final u in units.sublist(x.at, x.end))
            if (!_titles.contains(u.text)) u,
        ];
        if (w.isNotEmpty &&
            x.p >= (shared ? .4 : .6) &&
            w.length < 3 &&
            w.every(
              (u) =>
                  u.kind == VoiceUnitKind.word ||
                  u.kind == VoiceUnitKind.maybeShop ||
                  shared && u.kind == VoiceUnitKind.shop,
            ) &&
            !w.any(
              (u) =>
                  u.text.length < 2 ||
                  _stop.contains(u.text) ||
                  _noName.contains(u.text) ||
                  _lentIt.hasMatch(u.text) ||
                  _pronoun.contains(u.text) ||
                  _relation.contains(u.text),
            )) {
          final said = w.map((u) => u.text).join(' ');
          final o = voiceOutline(w.first.text);
          add(
            o.length > 1 && said.codeUnitAt(0) > 0x300
                ? ctx.people
                          .where((p) => voiceOutline(voiceKey(p)) == o)
                          .firstOrNull ??
                      _show(said)
                : _show(said),
          );
        }
      }
    }
    // Somebody not in Splits yet: "with Vikram", "Vikram ke saath".
    for (var i = 0; i < us.length; i++) {
      final marked =
          !s.after && i > 0 && _withBefore.contains(us[i - 1].text) ||
          s.after &&
              i + 2 < us.length &&
              const {'ke', 'के'}.contains(us[i + 1].text) &&
              const {'saath', 'sath', 'साथ'}.contains(us[i + 2].text);
      if (!marked && !answer) continue;
      final (n, _) = _nameAt(us, i, back: s.after && !answer);
      // "With barbing 25": the slip of a word at the start, not a person.
      if (n != null &&
          (answer ||
              !n.endsWith('ing') ||
              i > 1 ||
              voiceFirstName(us[i].text))) {
        add(n);
      }
    }
    if (!answer &&
        (shared ||
            s.arabic &&
                out.isNotEmpty &&
                us.any((u) => u.text == 'انا' || u.text == 'وانا'))) {
      _others(us, add, out);
    }
    // "Dr. Shetty" and not "Shetty"; "Jun" once and not "Jun-jun" too.
    return {for (final n in out) _titled(us, _soundsLike(_unjoined(n)))}
        .toList();
  }

  static const _notHim = {
    'عيالي', 'عيال', 'العيال', 'اهلي', 'عالي', 'والله', 'بالله', 'يالله', //
  };

  /// "لراشد", to Rashid: the name alone.
  String _unjoined(String n) {
    if (n.length < 4 || !const {'ل', 'و', 'ب'}.contains(n[0])) return n;
    return !voiceFirstName(voiceKey(n)) &&
            voiceFirstName(voiceKey(n.substring(1)))
        ? n.substring(1)
        : n;
  }

  /// "Zora" for Sara, "Dipak" for Deepak: a known person whose name differs
  /// only in its vowels.
  String _soundsLike(String n) {
    if (ctx.people.contains(n)) return n;
    // "Sarah" is Sara, "Omer" is Omar.
    for (final p in ctx.people) {
      if ('${voiceKey(p)}h' == voiceKey(n)) return p;
    }
    if (n.codeUnitAt(0) > 0x300) {
      return voiceFirstName(voiceKey(n)) || _relation.contains(voiceKey(n))
          ? n
          : voiceSoundsLike(n, ctx.people) ?? n;
    }
    final k = voiceKey(n), o = voiceOutline(k).replaceAll('z', 's');
    for (final p in ctx.people) {
      final f = voiceKey(p).split(' ').first;
      if (f.length < 4 || voiceOutline(f).replaceAll('z', 's') != o) continue;
      if (o.length > 2 || k[0] != f[0] && k.length == f.length) return p;
    }
    return n;
  }

  /// In a sentence about sharing: "me and Arnel", "Dr. Shetty will pay half",
  /// "with Zayd and Omar", "this guy Zayd", "my sister Eilidh".
  void _others(
    List<VoiceUnit> us,
    void Function(String) add,
    List<String> out,
  ) {
    bool name(int i) {
      if (i < 0 || i >= us.length) return false;
      final u = us[i];
      return (u.kind == VoiceUnitKind.word ||
              u.kind == VoiceUnitKind.maybeShop) &&
          u.text.length > 1 &&
          !_stop.contains(u.text) &&
          !_pronoun.contains(u.text) &&
          !_noName.contains(u.text) &&
          !_mine.contains(u.text) &&
          !_relation.contains(u.text) &&
          !_titles.contains(u.text) &&
          !_thingWords.contains(u.text) &&
          !_anyPlace.contains(u.text) &&
          !_spans(
            VoiceSpanKind.shop,
            us,
          ).any((x) => x.p >= .8 && units[x.at].start == u.start);
    }

    String at(int i) => i >= 0 && i < us.length ? us[i].text : '';
    bool person(int i) =>
        i >= 0 &&
        i < us.length &&
        (us[i].has(VoiceUnitKind.person) ||
            out.any((n) => voiceKey(n).split(' ').contains(us[i].text)));
    for (var i = 0; i < us.length; i++) {
      if (!name(i)) continue;
      final t = us[i].text;
      final before = at(i - 1);
      final ji = const {'ji', 'जी'}.contains(at(i + 1)) ? 1 : 0;
      final after = at(i + 1 + ji);
      final joinedBefore = _and.contains(before),
          joinedAfter = _and.contains(after);
      final sure =
          joinedBefore && _mine.contains(at(i - 2)) ||
          joinedAfter && _mine.contains(at(i + 2 + ji)) ||
          _pays.contains(after) && _pays2.contains(at(i + 2)) ||
          const {
            'owes',
            'pays',
            'covers',
            'شاركني',
            'شاركتني',
          }.contains(after) ||
          _titles.contains(before) ||
          before == 'guy' ||
          _relation.contains(before) && !_joinWords.contains(after) ||
          joinedBefore && person(i - 2) ||
          joinedAfter && person(i + 2) ||
          voiceFirstName(t);
      if (sure) add(_show(t));
      // "انا وعمر ورامي".
      if (!sure &&
          s.arabic &&
          t.startsWith('و') &&
          t.length > 3 &&
          person(i - 1) &&
          voiceFirstName(t.substring(1))) {
        add(_show(t.substring(1)));
        continue;
      }
      // "لي ولعمر", "انا ونوره".
      if (!sure &&
          s.arabic &&
          t.startsWith('و') &&
          t.length > 3 &&
          _mine.contains(before)) {
        add(_show(t.startsWith('ول') ? t.substring(2) : t.substring(1)));
      }
    }
  }

  static final _lentIt = RegExp(
    r'^(سلف|عطي|اعطي|دين|رجع|اخد|اخذ|بعت|حول)ت?(ه|ها|هم|له|لها)$',
  );
  static final _noName = _words(
    'still also just always never even already again myself himself herself couple two three four five six each people half '
    'goals chaar teen paanch dono teeno sabko lunch dinner cash card '
    'yesterday today it that this',
  );
  static const _and = {'and', 'aur', 'और', 'n', 'و'};
  static const _mine = {
    'me', 'i', 'main', 'maine', 'mein', 'मैं', 'मैंने', 'मेरे', 'انا', 'لي', //
    'myself',
  };
  static const _pays = {'will', 'should', 'has', 'is', 'to', 'can', 'need'};
  static const _pays2 = {
    'pay', 'cover', 'share', 'give', 'to', 'paying', 'covering', 'split', //
  };
  static const _titles = {
    'dr', 'doctor', 'mr', 'mrs', 'ms', 'miss', 'prof', 'professor', 'डॉक्टर', //
  };

  String _titled(List<VoiceUnit> us, String n) {
    final k = voiceKey(n);
    for (var i = 1; i < us.length; i++) {
      if (us[i].text != k || !_titles.contains(us[i - 1].text)) continue;
      final t = us[i - 1].text == 'doctor' ? 'dr' : us[i - 1].text;
      return '${t[0].toUpperCase()}${t.substring(1)} $n';
    }
    // "Sharma ji".
    for (var i = 0; i + 1 < us.length; i++) {
      if (us[i].text == k && const {'ji', 'जी'}.contains(us[i + 1].text)) {
        return '$n ${us[i + 1].text}';
      }
    }
    return n;
  }

  static const _withBefore = {'with', 'between', 'مع', 'بين'};

  /// A name that nobody told us about, or a relation ("my brother").
  (String?, int) _nameAt(List<VoiceUnit> us, int i, {bool back = false}) {
    bool ok(VoiceUnit u) =>
        u.kind == VoiceUnitKind.word &&
        !_stop.contains(u.text) &&
        !_pronoun.contains(u.text) &&
        u.text.length > 1;
    final u = us[i];
    if (_relation.contains(u.text)) {
      final next = i + 1 < us.length ? us[i + 1].text : '';
      if (_respect.contains(next))
        return ('${_asSaid(u.text)} ${_asSaid(next)}', i + 2);
      final mine =
          i > 0 &&
          const {'my', 'mere', 'mera', 'मेरे', 'मेरी'}.contains(us[i - 1].text);
      return (
        mine || !back
            ? (mine ? '${us[i - 1].text} ${u.text}' : u.text)
            : u.text,
        i + 1,
      );
    }
    if (const {'my'}.contains(u.text) &&
        i + 1 < us.length &&
        _relation.contains(us[i + 1].text)) {
      return ('my ${us[i + 1].text}', i + 2);
    }
    if (!ok(u)) return (null, i);
    return (_show(u.text), i + 1);
  }

  static const _respect = {
    'sahab',
    'saheb',
    'sahib',
    'ji',
    'साहब',
    'साहेब',
    'जी',
  };

  static final _relation = _words(
    'brother sister mom mum dad mother father wife husband cousin uncle '
    'aunt roommate flatmate colleague boss neighbour bhai behen mama nephew '
    'niece grandma grandpa tenant landlord girlfriend boyfriend partner '
    'fiance neighbor bhaiya didi behan saheli shohar biwi amma abba '
    'सहेली अम्मा अब्बा भैया दीदी बीवी شوهر سهيلي صديقتي خويي ولد '
    'bhabhi chacha chachu mama mami nana nani dada dadi saas sasur abbu ammi '
    'miyan shauhar husband भाभी चाचा मामा दादा दादी नाना नानी ससुर सास माँ मां '
    'पिताजी बेटे बेटी जीजा साले ابني بنتي اخوي زوجي ريلي جوزي بابا ماما عمي '
    'خالي جدي جدتي صاحبتي رفيجي رفيجتي '
    'papa mummy भाई बहन पापा मम्मी पत्नी पति रूममेट اخوي اختي ابوي '
    'امي زوجتي زوجي',
  );
  static final _pronoun = _words(
    'عليي علينا عليه عليها him her them they he she friend friends guys someone everyone my '
    'log logon लोग लोगों girls boys lads mates mate buddies buddy crew team '
    'flatmates roommates colleagues cousins gang class staff family group '
    'yo somebody anyone kisi koi किसी कोई احد واحد '
    'फ्लैटमेट्स रूममेट्स दोस्तो सहेलियों الشباب البنات الربع الاهل العيله '
    'the uske unke uss un usse unko usne dost doston उसके उनके उन '
    'उस दोस्त दोस्तों وياهم معاه معاها وياه معهم صديقي رفيجي صاحبي رفيقي',
  );

  // ---- places and categories ----

  String _show(String t) => t.codeUnitAt(0) < 128 ? voiceTitle(t) : _asSaid(t);

  /// Hindi and Arabic letters as they were said, before they were evened out.
  String _asSaid(String t) {
    final words = t.split(' ');
    final all = s.text
        .split(RegExp(r'[\s,.،؟?!؛]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final keys = [for (final w in all) voiceKey(w)];
    for (var i = 0; i + words.length <= keys.length; i++) {
      if (keys.sublist(i, i + words.length).join(' ') == t) {
        return all.sublist(i, i + words.length).join(' ');
      }
    }
    return t;
  }

  /// The shop: a known one, else the words where a shop's name goes.
  String? placeIn(List<VoiceUnit> us, {bool answer = false}) {
    final p = _placeSaid(us, answer: answer);
    if (answer) return p;
    if (p == null) return _heardShop(us);
    // "Amy's medicines" are not bought at Amy's; "insurance" is no shop.
    final k = voiceKey(p);
    if (s.arabic && k.split(' ').skip(1).any(_andThen.contains)) {
      // "السوق وما بتذكر بكم": the name ends where the next words begin.
      final w = k.split(' ');
      final cut = w.sublist(0, w.indexWhere(_andThen.contains, 1));
      return cut.every((x) => _anyPlace.contains(x) || _message.contains(x))
          ? null
          : _known(cut.join(' '));
    }
    if (!ctx.merchants.contains(p) && voiceKnownShop(p) == null) {
      if (!k.contains(' ') &&
          k.endsWith('s') &&
          voiceFirstName(k.substring(0, k.length - 1))) {
        final i = us.indexWhere((u) => u.text == k);
        if (i >= 0 && i + 1 < us.length && us[i + 1].has(VoiceUnitKind.thing)) {
          return null;
        }
      }
      if (k.split(' ').every(_plainThing.contains) || _noShop(k, us)) {
        return _heardShop(us);
      }
    }
    // "At the Irish Village".
    return p.startsWith('The ') &&
            p.length > 7 &&
            _hears(['at ${voiceKey(p)}', 'from ${voiceKey(p)}'])
        ? p.substring(4)
        : p;
  }

  /// Whether the unknown name [k] is only what was done, bought or said:
  /// "stitching", "bought panset and lumpier", "chechi's birthday cake",
  /// "Abu Dhabi bus", "الأوضة" after the rent.
  bool _noShop(String k, List<VoiceUnit> us) {
    final w = k.split(' ');
    final i = us.indexWhere((u) => u.text.split(' ').first == w.first);
    if (i < 0) return false;
    final placed = _placed(us, i);
    if (w.every((x) => _trip.contains(x) || _city.contains(x))) return true;
    if (w.every(_message.contains)) return true;
    if (w.last.length > 5 &&
        w.last.endsWith('ing') &&
        !placed &&
        w.length < 3) {
      return true;
    }
    final before = i > 0 ? us[i - 1] : null;
    final end = i + w.length;
    final next = end < us.length ? us[end] : null;
    // "Print outs", "हॉल का किराया".
    if (w.length == 1 && _leftover.contains(k)) return true;
    if (s.arabic &&
        before != null &&
        _roomOf.contains(before.text) &&
        (k.startsWith('ال') || _city.contains(k))) {
      return true;
    }
    if (placed || s.after || s.arabic) return false;
    // "Chechi's birthday cake", "my sister's gift".
    if (w.length == 1 &&
        k.endsWith('s') &&
        next != null &&
        (_occasion.contains(next.text.split(' ').first) ||
            RegExp(
                  "${k.substring(0, k.length - 1)}['’]s",
                  caseSensitive: false,
                ).hasMatch(s.text) &&
                next.has(VoiceUnitKind.thing))) {
      return true;
    }
    // "Two things, daw haircut".
    if (w.length == 1 &&
        k.length < 4 &&
        next != null &&
        next.number == null &&
        i > 0) {
      return true;
    }
    // "Bought pancit and lumpia for the party".
    var j = i - 1;
    while (j >= 0 &&
        j > i - 5 &&
        (us[j].kind == VoiceUnitKind.word || us[j].has(VoiceUnitKind.thing)) &&
        !_bought.contains(us[j].text) &&
        !_shopBefore.contains(us[j].text)) {
      j--;
    }
    return j >= 0 && _bought.contains(us[j].text);
  }

  static final _andThen = _words(
    'ما وما كم بكم بس وبس لكن ونسيت نسيت مش مو يعني حطها حطه سجلها سجله '
    'دفعت ودفعت والمبلغ المبلغ بقديش قديش وكان كان',
  );
  static final _trip = _words(
    'bus metro train taxi cab tram ferry flight abra boat airport station '
    'ride trip باص مترو تاكسي قطار',
  );
  static final _city = _words(
    'dubai sharjah ajman abu dhabi al ain fujairah rak khaimah ras quwain '
    'umm deira marina barsha mumbai delhi bangalore chennai riyadh jeddah '
    'doha muscat دبي الشارقه عجمان ابوظبي العين الرياض جده الدوحه مسقط '
    'الدمام مكه المدينه القاهره عمان بيروت دुबई शारजाह दिल्ली मुंबई',
  );
  static final _message = _words(
    'message email mail sms whatsapp screenshot receipt invoice الرساله رساله '
    'الايميل الواتساب الفاتوره الوصل मैसेज रसीद',
  );
  static final _leftover = _words(
    'outs out uniform stitching alteration alterations tailoring haircut '
    'आउट्स आउट आउटस सिलाई stamp mending',
  );
  static final _roomOf = _words(
    'ايجار اجار فندق رسوم الايجار تصليح صيانه تنظيف',
  );
  static const _occasion = {
    'birthday',
    'wedding',
    'party',
    'anniversary',
    'gift',
    'school',
    'farewell', //
  };
  static const _bought = {
    'bought', 'bore', 'brought', 'ate', 'had', 'made', 'cooked', 'grabbed', //
  };

  static final _plainThing = _words(
    'insurance renewal rent bill fees ticket tickets service repair recharge '
    'بيمه बीमा التامين تامين',
  );

  /// Nothing is said to be the shop: one everybody knows that was heard a
  /// little wrong ("Wiggie, 430 rupees"), a "Careem to school".
  String? _heardShop(List<VoiceUnit> us) {
    for (var i = 0; i < us.length; i++) {
      final u = us[i];
      final next = i + 1 < us.length ? us[i + 1] : null;
      if (u.text == 'كريم' &&
          i < 2 &&
          next != null &&
          (next.text.startsWith('لل') || next.number != null)) {
        return 'Careem';
      }
      // "Moon se charger mangaya".
      if (const {'moon', 'मून', 'लून', 'मूंन'}.contains(u.text) &&
          next != null &&
          const {'se', 'pe', 'से', 'पे'}.contains(next.text) &&
          s.any(_ordered)) {
        return 'noon';
      }
      if (u.kind != VoiceUnitKind.word ||
          u.text.length < (u.text.codeUnitAt(0) > 0x300 ? 3 : 5) ||
          _stop.contains(u.text) ||
          _relation.contains(u.text) ||
          _pronoun.contains(u.text) ||
          _generic2(u.text) ||
          // A Hindi or Arabic verb sounds like some shop soon enough.
          u.text.codeUnitAt(0) > 0x300 && !_placed(us, i)) {
        continue;
      }
      final hit = voiceSoundsLike(u.text, [
        ...ctx.merchants,
        ...voiceShopCategory.keys,
      ], within: s.common(u.text) ? 0 : .14);
      if (hit != null) return hit;
    }
    return null;
  }

  static final _ordered = _words(
    'mangaya mangayi mangwaya mangaye order liya kharida मंगाया मंगाई मंगवाया '
    'मंगाए ऑर्डर आर्डर लिया खरीदा',
  );

  String? _placeSaid(List<VoiceUnit> us, {bool answer = false}) {
    if (!answer) {
      // "Al Meera... no, it is Al Safeer".
      final said = [
        for (final (i, u) in us.indexed)
          if (u.kind == VoiceUnitKind.shop) i,
      ];
      if (said.length > 1) {
        final a = said[said.length - 2], b = said.last;
        final between = [for (final u in us.sublist(a + 1, b)) u.text];
        if (between.isNotEmpty &&
            between.length < 5 &&
            between.every(
              (w) => w
                  .split(' ')
                  .every((x) => _oops.contains(x) || _stop.contains(x)),
            ) &&
            between.any((w) => w.split(' ').any(_oops.contains))) {
          return us[b].str(VoiceUnitKind.shop);
        }
      }
      final venue = _venue(us);
      if (venue != null) return venue;
      final seen = _seenShop(us);
      if (seen != null) return seen;
    }
    VoiceUnit? shop;
    for (var i = 0; i < us.length; i++) {
      final u = us[i];
      if (!u.has(VoiceUnitKind.shop)) continue;
      if (_asCard(us, i) || _headedFor(us, i)) continue;
      if (u.kind == VoiceUnitKind.maybeShop && !answer && !_placed(us, i)) {
        continue;
      }
      if (u.has(VoiceUnitKind.person) && !_placed(us, i)) continue;
      shop ??= u;
      if (_placed(us, i)) {
        shop = u;
        break;
      }
    }
    if (shop != null) return shop.str(VoiceUnitKind.shop);
    // Unknown names: after "at", before "mein", after "في"; else what is left.
    String? run(int from, int step) {
      final w = <VoiceUnit>[];
      for (var i = from; i >= 0 && i < us.length && w.length < 4; i += step) {
        final u = us[i];
        final name =
            (u.kind == VoiceUnitKind.word ||
                u.kind == VoiceUnitKind.maybeShop ||
                (w.isNotEmpty || step > 0) &&
                    const {
                      VoiceUnitKind.thing,
                      VoiceUnitKind.categoryName,
                      VoiceUnitKind.screen,
                    }.contains(u.kind)) &&
            (!_stop.contains(u.text) ||
                w.isNotEmpty && const {'and', 'the', 'of'}.contains(u.text) ||
                step < 0 &&
                    w.isNotEmpty &&
                    const {
                      'ki',
                      'ji',
                      'की',
                      'जी',
                      'wale',
                      'वाले',
                    }.contains(u.text)) &&
            !_relation.contains(u.text);
        if (!name) break;
        w.add(u);
      }
      while (w.isNotEmpty &&
          _stop.contains(w.last.text) &&
          !const {'ji', 'जी'}.contains(w.last.text)) {
        w.removeLast();
      }
      if (w.isEmpty ||
          w.every((u) => u.text.split(' ').every(_anyPlace.contains)) ||
          w.every(
            (u) =>
                u.has(VoiceUnitKind.thing) ||
                u.has(VoiceUnitKind.categoryName) ||
                u.has(VoiceUnitKind.screen),
          )) {
        return null;
      }
      return (step < 0 ? w.reversed : w).map((u) => u.text).join(' ');
    }

    for (var i = 0; i < us.length; i++) {
      final t = us[i].text;
      if (t == 'to' && _headedFor(us, i + 1)) continue;
      final r = s.after
          ? (_shopAfter.contains(t) ? run(i - 1, -1) : null)
          : (_shopBefore.contains(t)
                ? run(
                    i + 2 < us.length &&
                            us[i + 1].text == 'the' &&
                            us[i + 2].kind == VoiceUnitKind.word
                        ? i + 2
                        : i + 1,
                    1,
                  )
                : null);
      if (r != null && r.length > 1 && (answer || _maybeShop(r))) {
        return _known(r);
      }
    }
    if (!answer) {
      final r = _likelyShop(us);
      if (r != null) return r;
    }
    if (answer) {
      final r = us
          .where((u) => !_stop.contains(u.text) && u.number == null)
          .map((u) => u.text)
          .join(' ');
      if (r.isNotEmpty) return _known(r);
    }
    return null;
  }

  /// "Murugan Idli Shop", "Kerala Hypermarket", "Anjaneya Temple": a name
  /// that ends in what the place is. "A yarn shop" is no name.
  String? _venue(List<VoiceUnit> us) {
    if (s.after || s.arabic) return null;
    for (var i = 1; i < us.length; i++) {
      final end = us[i].text.split(' ').last;
      if (!_venueEnds.contains(end)) continue;
      var j = i;
      while (j > 0 &&
          i - j < 3 &&
          us[j - 1].number == null &&
          us[j - 1].kind != VoiceUnitKind.currency &&
          us[j - 1].kind != VoiceUnitKind.person &&
          !_shopBefore.contains(us[j - 1].text) &&
          !_stop.contains(us[j - 1].text) &&
          !_pausedAfter(us[j - 1])) {
        j--;
      }
      if (j == i || j > 0 && _article.contains(us[j - 1].text)) continue;
      final strong = _bigVenue.contains(end);
      final named = us
          .sublist(j, i)
          .any(
            (u) =>
                u.kind == VoiceUnitKind.shop ||
                u.kind == VoiceUnitKind.maybeShop ||
                u.text
                    .split(' ')
                    .any(
                      (w) =>
                          !_thingWords.contains(w) &&
                          !_kindOfShop.contains(w) &&
                          (strong || !_anyPlace.contains(w)),
                    ),
          );
      if (!named) continue;
      final name = us.sublist(j, i + 1).map((u) => u.text).join(' ');
      final known = voiceKnownShop(name);
      return known ?? voiceTitle(name);
    }
    return null;
  }

  static const _venueEnds = {
    'shop', 'store', 'hypermarket', 'supermarket', 'temple', 'opera', //
    'barbers', 'house', 'restaurant', 'cafeteria', 'bakery', 'textiles',
    'garments', 'pharmacy', 'clinic', 'salon', 'room',
  };
  static const _bigVenue = {'hypermarket', 'supermarket', 'opera'};
  static const _article = {'a', 'an', 'that', 'this', 'some', 'my', 'our'};
  static final _kindOfShop = _words(
    'corner coffee gift yarn barber pet book toy phone shoe medicine flower '
    'big small old local nearby same hardware furniture mobile guest full '
    'open boat tree ware green hotel meeting living class waiting changing '
    'full bed fresh trim nice good best nearest indian pakistani arabic '
    'chinese thai italian lebanese dinner lunch breakfast clean paid week',
  );

  /// The spans of one kind that begin among [us].
  Iterable<VoiceSpan> _spans(VoiceSpanKind k, List<VoiceUnit> us) => us.isEmpty
      ? const []
      : s.spans.where(
          (x) =>
              x.kind == k &&
              units[x.at].start >= us.first.start &&
              units[x.at].start < us.last.end,
        );

  /// "قصيت", "حاسبت": an Arabic sentence begins with what I did.
  bool _iDid(VoiceUnit u) =>
      s.arabic &&
      u.start == 0 &&
      u.kind == VoiceUnitKind.word &&
      u.text.length > 3 &&
      (u.text.endsWith('ت') || u.text.endsWith('نا'));

  /// The shop the net sees among [us].
  String? _seenShop(List<VoiceUnit> us) {
    VoiceSpan? best;
    var top = 0.0;
    for (final x in _spans(VoiceSpanKind.shop, us)) {
      if (x.p < .5 || x.end - x.at == 1 && _iDid(units[x.at])) continue;
      final v = units.sublist(x.at, x.end);
      final i = us.indexOf(v.first);
      if (i >= 0 && _headedFor(us, i)) continue;
      final placed = i >= 0 && _placed(us, s.after ? i + v.length - 1 : i);
      final known = v.any((u) => u.kind == VoiceUnitKind.shop);
      if (!known && !placed && _generic(v)) continue;
      final score =
          x.p +
          (known ? .3 : 0) +
          (placed ? .2 : 0) +
          (v.length > 1 && _anyPlace.contains(v.last.text) ? .1 : 0);
      if (score > top) (best, top) = (x, score);
    }
    if (best != null &&
        top < 1.15 &&
        !units
            .sublist(best.at, best.end)
            .any((u) => u.has(VoiceUnitKind.shop))) {
      // A shop everybody knows beats a guess.
      for (final (i, u) in us.indexed) {
        if (u.kind == VoiceUnitKind.shop &&
            !u.has(VoiceUnitKind.thing) &&
            !_asCard(us, i) &&
            !_headedFor(us, i)) {
          return u.str(VoiceUnitKind.shop);
        }
      }
    }
    if (best == null) return null;
    var w = units.sublist(best.at, best.end);
    // Known places and little words around the name are not the name.
    bool loose(VoiceUnit u) =>
        u.number != null ||
        u.kind == VoiceUnitKind.currency ||
        _shopBefore.contains(u.text) ||
        s.after && _shopAfter.contains(u.text);
    while (w.isNotEmpty && loose(w.first)) {
      w = w.sublist(1);
    }
    while (w.isNotEmpty && loose(w.last)) {
      w = w.sublist(0, w.length - 1);
    }
    if (w.isEmpty) return null;
    final known = w.where((u) => u.has(VoiceUnitKind.shop)).toList();
    if (known.length == 1 &&
        (w.length == 1 ||
            w.every(
              (u) =>
                  u == known.first ||
                  u.text
                      .split(' ')
                      .every(
                        (t) =>
                            _anyPlace.contains(t) ||
                            _stop.contains(t) ||
                            t.startsWith('لل') &&
                                _anyPlace.contains('ال${t.substring(2)}'),
                      ),
            ))) {
      return known.first.str(VoiceUnitKind.shop);
    }
    if (w.every(
          (u) => u.text
              .split(' ')
              .every((t) => _anyPlace.contains(t) || _stop.contains(t)),
        ) ||
        w.length == 1 && w.first.kind != VoiceUnitKind.word) {
      return null;
    }
    return _known(w.map((u) => u.text).join(' '));
  }

  /// "Uber to Cyber Hub", "cab to ADNOC headquarters": where the ride went.
  bool _headedFor(List<VoiceUnit> us, int i) {
    if (i < 2 || us[i - 1].text != 'to') return false;
    return us
        .take(i - 1)
        .any(
          (u) =>
              _rides.contains(u.str(VoiceUnitKind.shop)) ||
              u.str(VoiceUnitKind.thing) == 'transport' ||
              u.str(VoiceUnitKind.thing) == 'travel',
        );
  }

  static const _rides = {
    'Uber', 'Careem', 'Ola', 'Rapido', 'Yango', 'Bolt', 'Hala', 'RTA', //
    'Lyft',
  };

  /// Only words for things and places: "piano class", "chennai house".
  static bool _generic(List<VoiceUnit> w) => w.every(
    (u) => u.text
        .split(' ')
        .every(
          (t) =>
              _thingWords.contains(t) ||
              _anyPlace.contains(t) ||
              _stop.contains(t),
        ),
  );
  static final _thingWords = {
    for (final l in [...vxThings.values, ...vxCategoryNames.values])
      for (final x in l.split('|')) ...voiceTokens(x),
  };

  /// The unknown words that look most like a shop's name, when nothing else
  /// does.
  String? _likelyShop(List<VoiceUnit> us) {
    final like = s.shopLike;
    if (like == null || us.isEmpty) return null;
    var best = <VoiceUnit>[], run = <VoiceUnit>[];
    var top = 0.0, sum = 0.0;
    void close() {
      if (run.isNotEmpty && run.length < 5 && sum / run.length > top) {
        top = sum / run.length;
        best = run;
      }
      run = [];
      sum = 0;
    }

    for (final (i, u) in units.indexed) {
      if (u.start < us.first.start || u.start >= us.last.end) continue;
      if (u.kind == VoiceUnitKind.word &&
          like[i] >= .25 &&
          !_stop.contains(u.text) &&
          !_iDid(u) &&
          !_relation.contains(u.text)) {
        run.add(u);
        sum += like[i];
      } else {
        close();
      }
    }
    close();
    if (top < .3 ||
        _generic(best) ||
        best.every((u) => _anyPlace.contains(u.text) || u.text.length < 3)) {
      return null;
    }
    return _known(best.map((u) => u.text).join(' '));
  }

  /// Whether the net leaves room for [name] being a shop's.
  bool _maybeShop(String name) {
    final like = s.shopLike;
    if (like == null) return true;
    final k = voiceTokens(name).toSet();
    var top = 0.0;
    for (final (i, u) in units.indexed) {
      if (u.text.split(' ').any(k.contains)) top = math.max(top, like[i]);
    }
    return top >= .2;
  }

  /// Places that are not a shop's name.
  static final _anyPlace = _words(
    'सैलून पार्लर क्लिनिक अस्पताल जिम कैफे कैंटीन स्कूल कॉलेज मंडी मंदिर पंप '
    'नाई parlour parlor saloon mandi الصالون صالون الحلاق الجيم المخبز المغسله '
    'club golf gym pool clinic hospital pharmacy salon barber tailor bakery '
    'cafeteria canteen garage mechanic dentist doctor temple mosque church '
    'school college university bank atm counter street road building tower '
    'corner bar pub lounge pump van '
    'mall market shop store shops city town airport station beach park hotel '
    'court food restaurant cafe supermarket online internet website app web '
    'place downtown marina jumeirah deira karama barsha jvc jlt dubai sharjah '
    'ajman abu dhabi uae india mumbai delhi bangalore chennai kerala kochi '
    'al naif quoz satwa nahda ain qusais rigga garhoud mirdif jebel musaffah '
    'rolla union business bay oasis silicon discovery gardens mirdif bur '
    'hyderabad pune london paris rome istanbul tbilisi baku bali bangkok '
    'singapore doha riyadh muscat oman qatar japan tokyo europe georgia '
    'dukaan dukan bazaar bazar दुकान बाजार मॉल मार्केट होटल रेस्टोरेंट दुबई '
    'शहर एयरपोर्ट السوق المول المطعم المحل البقاله المطار دبي الشارقه الهند '
    'المدينه المقهى الكافيه مول محل مطعم سوق العين عجمان ياس البحر الكورنيش '
    'صلاله النادي الرياضي الكراج الصيدليه الدكتور المستشفى',
  );

  static final _shopBefore = {
    'at',
    'from',
    'off',
    'في',
    'من',
    'عند',
    'to',
    '@',
    'sa',
  };
  static final _shopAfter = {
    'mein', 'me', 'main', 'pe', 'par', 'se', 'ko', 'में', 'पर', 'पे', 'से', //
    'को',
  };

  /// The marker that makes a word a place stands beside it.
  bool _placed(List<VoiceUnit> us, int i) => s.after
      ? i + 1 < us.length &&
            (_shopAfter.contains(us[i + 1].text) ||
                const {'ka', 'ki', 'का', 'की'}.contains(us[i + 1].text))
      : i > 0 && _shopBefore.contains(us[i - 1].text) ||
            i > 1 &&
                us[i - 1].text == 'the' &&
                _shopBefore.contains(us[i - 2].text) ||
            s.arabic && us[i].text.startsWith('ب');

  /// "noon" in "my noon card" is the card.
  bool _asCard(List<VoiceUnit> us, int i) {
    if (!us[i].has(VoiceUnitKind.cardName)) return false;
    final next = i + 1 < us.length ? us[i + 1] : null;
    final prev = i > 0 ? us[i - 1] : null;
    bool card(VoiceUnit? u) =>
        u != null &&
        (u.has(VoiceUnitKind.cardWord) || u.has(VoiceUnitKind.bank));
    return card(next) && !(prev != null && _shopBefore.contains(prev.text)) ||
        card(prev) ||
        next != null &&
            const {'wale', 'wala', 'वाले', 'वाला'}.contains(next.text) &&
            i + 2 < us.length &&
            card(us[i + 2]);
  }

  String _known(String r) {
    // The start of "लूलू" swallowed.
    if (r == 'लू' || r == 'लू लू') return 'Lulu';
    for (final m in ctx.merchants) {
      if (voiceKey(m) == voiceKey(r)) return m;
    }
    // The dictionary knows card slips, which are cut short; a spoken name has
    // to look like the shop ("domain" is not Domino's).
    final hit = matchEntry(r.toUpperCase(), Direction.debit)?.name;
    if (hit == null) {
      return voiceKnownShop(r) == null && !_generic2(r)
          ? voiceSoundsLike(r, [...ctx.merchants, ...voiceShopCategory.keys]) ??
                _show(r)
          : _show(r);
    }
    if (r.codeUnitAt(0) > 0x300) return hit;
    final a = voiceKey(hit).replaceAll(' ', ''), b = r.replaceAll(' ', '');
    return a.contains(b) || b.contains(a) ? hit : _show(r);
  }

  /// Whether any word of [r] is an everyday one: then it is no misheard name.
  bool _generic2(String r) => r
      .split(' ')
      .any(
        (w) =>
            _stop.contains(w) ||
            _anyPlace.contains(w) ||
            voicePlaceEnds.containsKey(w) ||
            voiceKnownThing(w) != null ||
            voiceFirstName(w),
      );

  static const _soldAt = {
    'barbeque': 'dining', 'bbq': 'dining', 'tandoor': 'dining', //
    'punjabi': 'dining', 'chowpatty': 'dining', 'bawarchi': 'dining',
    'bhavan': 'dining', 'bhojnalaya': 'dining', 'darbar': 'dining',
    'spice': 'dining', 'canteen': 'dining', 'diner': 'dining',
    'roasters': 'dining', 'roastery': 'dining', 'eatery': 'dining',
    'house': null, 'zoo': 'entertainment', 'cinema': 'entertainment',
    'cinemas': 'entertainment', 'museum': 'entertainment',
    'aquarium': 'entertainment', 'waterpark': 'entertainment',
    'school': 'education', 'academy': 'education', 'institute': 'education',
    'college': 'education', 'nursery': 'education', 'medicals': 'health',
    'optics': 'health', 'optical': 'health', 'dentist': 'health',
    'kirana': 'groceries', 'dairy': 'groceries', 'butchery': 'groceries',
    'travels': 'travel', 'tours': 'travel', 'airways': 'travel',
    'airlines': 'travel', 'tyres': 'transport', 'petroleum': 'transport',
  };

  /// What a shop sells, going by a word of its name.
  static String? _sells(String shop) {
    for (final w in voiceKey(shop).split(' ').reversed) {
      final c = _soldAt[w] ?? voiceKnownThing(w);
      if (c != null) return c;
    }
    return null;
  }

  String? categoryOf(String shop) =>
      ctx.rememberedCategory?.call(shop) ??
      voiceShopCategory[shop] ??
      voicePlaceEnds[voiceKey(shop).split(' ').last] ??
      matchEntry(shop.toUpperCase(), Direction.debit)?.category ??
      _sells(shop);

  /// Words for a thing that say less than the shop does: "an Uber trip".
  static final _weakThing = _words(
    'trip ride fare bill order delivery recharge service kiraya किराया fees',
  );

  String? _thing(List<VoiceUnit> us, {bool weak = true}) {
    for (final (i, u) in us.indexed) {
      if (!weak && _weakThing.contains(u.text)) continue;
      // "Tees dirham" is thirty, not T-shirts.
      if (u.number != null || s.after && u.text == 'tees') continue;
      // "Daal diye" is "put in", not lentils.
      if (u.text == 'daal' &&
          i + 1 < us.length &&
          const {
            'diye',
            'diya',
            'di',
            'do',
            'dena',
            'dijiye',
          }.contains(us[i + 1].text)) {
        continue;
      }
      final c = u.str(VoiceUnitKind.thing) ?? u.str(VoiceUnitKind.categoryName);
      if (c != null && !u.has(VoiceUnitKind.shop)) return c;
    }
    return null;
  }

  // ---- payments ----

  /// "2500 lag gaye, rupaye mein": the currency said apart from the amount.
  List<_Money> _inCurrency(List<_Money> all) {
    // "45 bucks, rupees obviously".
    if (all.length == 1 &&
        all.first.currency != null &&
        all.first.end < units.length &&
        units[all.first.end].kind == VoiceUnitKind.currency) {
      final m = all.first;
      return [
        (
          value: m.value,
          currency: units[m.end].str(VoiceUnitKind.currency),
          at: m.at,
          end: m.end + 1,
        ),
      ];
    }
    if (all.length == 1 && all.first.currency != null) {
      // "Fifty rupees, no, dirhams".
      for (var i = all.first.end; i < units.length; i++) {
        final u = units[i];
        if (u.kind != VoiceUnitKind.currency) continue;
        final before = [
          for (final x in units.sublist(all.first.end, i)) x.text,
        ];
        if (before.isEmpty ||
            before.length > 5 ||
            !_oops.contains(before.last) && !before.any(_oops.contains)) {
          break;
        }
        final m = all.first;
        return [
          (
            value: m.value,
            currency: u.str(VoiceUnitKind.currency),
            at: m.at,
            end: m.end,
          ),
        ];
      }
    }
    if (all.isEmpty || all.any((m) => m.currency != null)) return all;
    final said = {
      for (final (i, u) in units.indexed)
        if (u.kind == VoiceUnitKind.currency && !_isNegated(i))
          u.str(VoiceUnitKind.currency),
    };
    if (said.length != 1) return all;
    return [
      for (final m in all)
        (value: m.value, currency: said.first, at: m.at, end: m.end),
    ];
  }

  /// "Three coffees at eleven dirhams each".
  _Money? _each(_Money? m) {
    if (m == null) return m;
    final said = ' ${s.tokens.join(' ')} ';
    // "Chhe chhe dirham wale": six each.
    final twice =
        m.at > 0 &&
        s.after &&
        units[m.at].number != null &&
        units[m.at - 1].text == units[m.at].text;
    if (!twice &&
            !const [
              ' each ',
              ' apiece ',
              ' a piece ',
              ' per piece ',
            ].any(said.contains) ||
        said.contains(' not each ') ||
        s.cue('total')) {
      return m;
    }
    for (var i = 0; i + 1 < units.length; i++) {
      final n = units[i].number;
      if (n != null &&
          n > 1 &&
          n <= 20 &&
          i != m.at &&
          (!twice || i != m.at - 1) &&
          n == n.roundToDouble() &&
          (units[i + 1].kind == VoiceUnitKind.word ||
              units[i + 1].has(VoiceUnitKind.thing))) {
        return (value: m.value * n, currency: m.currency, at: m.at, end: m.end);
      }
    }
    return m;
  }

  /// "Sixteen forty" of a bill or a salary is 1640, not 16.40.
  _Money? _large(_Money? m) {
    if (m == null || m.value >= 100 || m.value == m.value.roundToDouble()) {
      return m;
    }
    final u = units[m.at];
    if (u.number != m.value || RegExp('[0-9]').hasMatch(u.text)) return m;
    if (s.tokens.any(const {'point', 'dot'}.contains)) return m;
    return (
      value: (m.value * 100).roundToDouble(),
      currency: m.currency,
      at: m.at,
      end: m.end,
    );
  }

  VoiceCommand _expense(double p) {
    final all = _inCurrency(_settled(moneyIn(units)));
    final days = daysIn(units);
    final later = _collect.hasMatch(_said) || _oweMe.hasMatch(_said);
    final split =
        later ||
        s.cue('split') ||
        s.cue('owe') && s.of(VoiceUnitKind.person).isNotEmpty;
    final names = [
      for (final n in people(units, shared: split))
        if (split || _takesPart(n)) n,
    ];
    // "In Zara with my wife": nothing is shared, she was only there.
    if (!split) {
      names.removeWhere(
        (n) =>
            voiceKey(n)
                .split(' ')
                .every((w) => _relation.contains(w) || _ownWord.contains(w)),
      );
    }
    // "A gift for Fatima, me and Omar are doing it together".
    if (names.length > 1 && s.english) {
      names.removeWhere(
        (n) =>
            _said.contains(' for ${voiceKey(n)} ') &&
            !_said.contains(' for ${voiceKey(n)} and ') &&
            RegExp(r' (me and|and me|and i|with) ').hasMatch(_said) &&
            !_said.contains(' and ${voiceKey(n)} '),
      );
    }
    final vague = all.length == 1 && _vague(all.first);
    final unsure = vague || _eitherAmount(all);
    var parts = split || unsure ? null : _paired(all) ?? _parts(all);
    // "Tickets ninety and popcorn thirty three, me and Priya".
    if (names.isNotEmpty &&
        (parts?.any(
              (x) => !x.$1.any(
                (u) => u.has(VoiceUnitKind.thing) || u.has(VoiceUnitKind.shop),
              ),
            ) ??
            false)) {
      parts = null;
    }
    if (parts != null) {
      return VoiceCommand(
        intent: VoiceIntent.log,
        transcript: s.text,
        confidence: p,
        drafts: [
          for (final (us, m) in parts)
            _payment(us, m, daysIn(us) ?? days ?? 0, names),
        ],
      );
    }
    var m = unsure ? null : _each(_price(all));
    // "Priya's share is 55 out of the 130 we paid".
    if (m != null && names.isNotEmpty && all.length == 2 && split) {
      final big = all[0].value >= all[1].value ? all[0] : all[1];
      if (_shareOf(all, big) != null) m = big;
    }
    if (names.isEmpty && split) {
      // "Half is my cousin's".
      for (var i = 1; i < units.length; i++) {
        final w = units[i].text;
        final one = w.length > 4 && w.endsWith('s') && s.english
            ? w.substring(0, w.length - 1)
            : w;
        final before = i > 1 ? units[i - 2].text : '';
        if (_relation.contains(one) &&
            const {
              'my',
              'mere',
              'meri',
              'मेरे',
              'मेरी',
            }.contains(units[i - 1].text) &&
            !const {'for', 'of'}.contains(before)) {
          names.add('${units[i - 1].text} $one');
          break;
        }
      }
    }
    final d = _payment(units, m, days ?? 0, names, amounts: all, split: split);
    VoiceAsk? ask;
    if (m == null) {
      ask = VoiceAsk.amount;
    } else if (d.splitWith.isEmpty &&
        (later ||
            split && _someone() ||
            _hears(const ['me and him', 'me and her', 'him and me']) ||
            s.any(_withThem) ||
            _theirHalf())) {
      ask = VoiceAsk.person;
    } else if (d.cardId == null && d.cardCandidates.isEmpty) {
      // "With the masha card": a card was said and none of theirs fits.
      if (_cardSaid(units)?.id == '') ask = VoiceAsk.card;
    }
    return VoiceCommand(
      intent: VoiceIntent.log,
      transcript: s.text,
      confidence: p,
      ask: ask,
      options: [
        if (unsure)
          for (final x in all.take(2)) _num(x.value),
        if (ask == VoiceAsk.card)
          for (final c in ctx.cards) c.id,
      ],
      drafts: [d],
    );
  }

  static const _ownWord = {
    'my', 'our', 'the', 'mere', 'mera', 'meri', 'apni', 'apne', 'मेरे', //
    'मेरी', 'मेरा', 'अपनी', 'अपने',
  };

  /// "Baad mein lena hai unse", "I'll get it back from them".
  static final _collect = RegExp(
    r' (lena|lene|leni|lunga|lungi|loonga|le lunga|lenge|लेना|लेने|लेनी|लूंगा|लूंगी|ले लूंगा|लेंगे) (hai |hain |है |हैं )?(unse|usse|us se|un se|in se|inse|उनसे|उससे|इनसे|सबसे|sabse) '
    r'| (unse|usse|un se|us se|उनसे|उससे|sabse|सबसे) (baad mein |बाद में )?(lena|lene|leni|lunga|lungi|le lunga|लेना|लेने|लेनी|लूंगा|लूंगी|ले लूंगा) '
    r'| (get|take|collect) (it|that|the money|their share) (back )?(from|off) (them|him|her) | (باخذ|اخذ|باخد|هاخد|باخذها|اخذها|باخدها) (منهم|منه|منها) ',
  );

  /// "Sara's son's gift", "for Omar's football ticket": named, but no part of
  /// the payment.
  bool _takesPart(String n) {
    final k = voiceKey(n);
    var i = units.indexWhere(
      (u) => u.str(VoiceUnitKind.person) == n || k.contains(u.text),
    );
    if (i < 0) return true;
    final u = units[i];
    if (u.text == '${k}s' ||
        RegExp("$n['’]s", caseSensitive: false).hasMatch(s.text)) {
      return s.cue('owe') || s.any(_halves);
    }
    final next = i + 1 < units.length ? units[i + 1].text : '';
    final next2 = i + 2 < units.length ? units[i + 2].text : '';
    if (s.after &&
        const {'ka', 'ki', 'ke', 'का', 'की', 'के'}.contains(next) &&
        !const {'saath', 'sath', 'साथ', 'beech', 'बीच'}.contains(next2)) {
      return false;
    }
    if (i > 0 && units[i - 1].text == 'sorted' && next == 'out') return false;
    return true;
  }

  /// "Half is theirs", "aadha uska hai", "النص عليه".
  bool _theirHalf() {
    for (var i = 0; i < s.tokens.length; i++) {
      if (!_halves.contains(s.tokens[i])) continue;
      for (var j = i + 1; j < s.tokens.length && j <= i + 3; j++) {
        if (_theirs.contains(s.tokens[j])) return true;
      }
    }
    return false;
  }

  static final _halves = _words(
    'والنص ونص ونصها half aadha aadhe adha आधा आधे نص النص نصه نصها',
  );
  static final _theirs = _words(
    'theirs hers his uska uske uski unka unke unki उसका उसके उनका उनके عليه '
    'عليها عليهم',
  );
  static final _withThem = _words('وياهم وياه معاهم وياها');

  /// "Split it with them": somebody, but not who.
  bool _someone() =>
      s.any(_pronoun.where((w) => w != 'my' && w != 'the')) ||
      s.cue('with') ||
      s.tokens.any((t) => t.startsWith('ويا') || t.startsWith('معا'));

  static String _num(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

  /// The one amount of a single payment: with a currency, else the first.
  _Money? _price(List<_Money> all) {
    if (all.isEmpty) return null;
    final said = all.where((m) => m.currency != null);
    if (said.isEmpty) {
      return all.length > 1 && s.cue('total')
          ? all.reduce((a, b) => a.value >= b.value ? a : b)
          : all.first;
    }
    return said.first;
  }

  /// "Room rent and water, 650 and 80": things first, then their amounts.
  List<(List<VoiceUnit>, _Money)>? _paired(List<_Money> all) {
    if (all.length < 2) return null;
    for (var i = 1; i < all.length; i++) {
      for (var j = all[i - 1].end; j < all[i].at; j++) {
        if (!_joinWords.contains(units[j].text)) return null;
      }
    }
    final things = [
      for (final (i, u) in units.indexed)
        if (i < all.first.at &&
            (u.has(VoiceUnitKind.thing) || u.has(VoiceUnitKind.shop)))
          i,
    ];
    if (things.length != all.length) return null;
    return [
      for (final (k, m) in all.indexed) ([units[things[k]]], m),
    ];
  }

  /// "Nails, 160, and lashes, 220", "900 home, and the fee is 22": each with
  /// words of its own.
  bool _twoThings(List<_Money> all) {
    if (all.length != 2 || all[1].end < units.length) return false;
    // "Chai twelve, bus twenty".
    bool bought(VoiceUnit u) =>
        u.has(VoiceUnitKind.thing) || u.kind == VoiceUnitKind.shop;
    if (all[0].at == 1 &&
        all[1].at == all[0].end + 1 &&
        bought(units.first) &&
        bought(units[all[0].end])) {
      return true;
    }
    bool own(VoiceUnit u) =>
        (u.kind == VoiceUnitKind.word || u.has(VoiceUnitKind.thing)) &&
            !_stop.contains(u.text) ||
        const {'bhi', 'भी'}.contains(u.text);
    final a = units.sublist(0, all[0].at);
    final b = units.sublist(all[0].end, all[1].at);
    return a.any(own) &&
        b.length < 7 &&
        b.any(own) &&
        !b.any((u) => _oops.contains(u.text) || _about.contains(u.text)) &&
        (_joinWords.contains(b.first.text) ||
            const {'bhi', 'भी'}.contains(b.last.text));
  }

  /// "50 at Carrefour and 30 at VOX": the units of each payment, or null when
  /// it is one.
  List<(List<VoiceUnit>, _Money)>? _parts(List<_Money> all) {
    if (all.length < 2) return null;
    // "Boots 199, with socks 214 altogether": the last is the whole.
    if (all.every((m) => m.value <= all.last.value) &&
        s.tokens
            .skip(units[all.last.end - 1].end)
            .take(3)
            .any(_inAll.contains)) {
      return null;
    }
    bool what(VoiceUnit u) =>
        s.spans.any(
          (x) =>
              (x.kind == VoiceSpanKind.shop || x.kind == VoiceSpanKind.thing) &&
              x.p >= .5 &&
              units[x.at].start == u.start,
        ) ||
        u.has(VoiceUnitKind.shop) ||
        u.has(VoiceUnitKind.thing) ||
        u.has(VoiceUnitKind.categoryName);
    final many = _twoThings(all) ? .8 : scores?.several ?? 0;
    // Shopkeepers' lists aside, one payment can hold two numbers.
    if (scores != null && scores!.category.isNotEmpty && many < .08) {
      return null;
    }
    final first = units.indexWhere(what);
    final amountFirst = first < 0 || all.first.at < first;
    List<int> cuts(bool joined, bool before) {
      final c = <int>[0];
      for (var i = 1; i < all.length; i++) {
        final lo = all[i - 1].end, hi = all[i].at;
        var cut = -1;
        for (var j = lo; joined && j < hi; j++) {
          if (units[j].text != 'at' && _joinWords.contains(units[j].text)) {
            cut = j;
          }
        }
        c.add(cut >= 0 ? cut : (before ? hi : lo));
      }
      return c..add(units.length);
    }

    // The first way of cutting that leaves something bought in every part.
    List<(List<VoiceUnit>, _Money)>? out;
    var some = false;
    for (final (joined, before) in [
      (true, amountFirst),
      (false, amountFirst),
      (true, !amountFirst),
    ]) {
      final c = cuts(joined, before);
      final parts = <(List<VoiceUnit>, _Money)>[];
      var good = true, any = false;
      for (var i = 0; good && i < all.length; i++) {
        final us = units.sublist(c[i], c[i + 1]);
        if (us.isEmpty) {
          good = false;
        } else if (us.any(what) || placeIn(us) != null) {
          any = true;
        } else {
          good = us.any(
            (u) => u.kind == VoiceUnitKind.word && !_stop.contains(u.text),
          );
        }
        parts.add((us, all[i]));
      }
      if (good && (any || many >= .7)) {
        out = parts;
        some = true;
        break;
      }
    }
    // "Two charges at Costa, 19 and 23.50": one shop for both.
    if (out == null && many >= .7 && first >= 0 && first < all.first.at) {
      final head = units.sublist(0, all.first.at);
      some = true;
      out = [
        for (final (i, m) in all.indexed)
          (
            i == 0
                ? units.sublist(0, m.end)
                : [...units.sublist(all[i - 1].end, m.end), ...head],
            m,
          ),
      ];
    }
    if (out == null) return null;
    if (!some) return null;
    // One currency said once is meant for all.
    final cur = {for (final m in all) ?m.currency};
    return [
      for (final (us, m) in out)
        (
          us,
          m.currency != null || cur.length != 1
              ? m
              : (value: m.value, currency: cur.first, at: m.at, end: m.end),
        ),
    ];
  }

  static final _inAll = _words(
    'altogether total together overall kul milakar milake कुल मिलाकर '
    'المجموع كلهم الكل',
  );

  VoiceDraft _payment(
    List<VoiceUnit> us,
    _Money? m,
    int days,
    List<String> names, {
    List<_Money> amounts = const [],
    bool split = false,
  }) {
    final whole = us.length == units.length;
    // English keeps the payment rules it was tuned on, for the name of the
    // shop, the note and the split.
    final old = s.english
        ? parseVoiceEntry(
            whole ? s.text : us.map((u) => u.text).join(' '),
            knownPeople: ctx.people,
            knownMerchants: ctx.merchants,
            knownCards: ctx.cards,
            rememberedCategory: ctx.rememberedCategory,
            homeCurrency: ctx.homeCurrency,
            spoken: true,
          )
        : null;
    final shop = placeIn(us);
    var merchant = shop ?? _oldShop(old, us);
    if (merchant != null &&
        names.any((n) => voiceKey(n) == voiceKey(merchant!))) {
      merchant = null;
    }
    if (merchant != null &&
        voiceKey(merchant).split(' ').every(_plainThing.contains)) {
      merchant = null;
    }
    final thing = _thing(us);
    final sold = merchant == null ? null : categoryOf(merchant);
    // Popcorn at the cinema is the cinema.
    var cat =
        (sold == 'entertainment' ||
                _rides.contains(merchant) ||
                // "Pan a doll from the pharmacy" is no toy.
                sold == 'health' && thing == 'shopping'
            ? sold
            : null) ??
        _thing(us, weak: merchant == null) ??
        sold ??
        thing ??
        (old != null && !old.income ? old.categoryId : null) ??
        (whole ? scores?.likelyCategory(.5) : null);
    // "شحنت الموبايل": credit for the phone, not a new one.
    if (cat == 'shopping' && _credit.hasMatch(_said)) cat = 'telecom';
    // Fish they ate is a meal, not shopping for the kitchen.
    if (cat == 'groceries' && sold == null && s.any(_ateOut)) cat = 'dining';
    final card = cardIn([
      for (final u in us)
        // "The ADCB card, not the noon one".
        if (s.after || !_isNegated(units.indexOf(u))) u,
    ]);
    final sounded = card.fits.isEmpty && card.hint == null
        ? _cardSaid(us)
        : null;
    final carded =
        _paidWithCard(us, card.at) ||
        // "Zepto order, 340, HDFC Regalia": a bank beside a whole payment.
        card.fits.isNotEmpty &&
            card.at >= 0 &&
            (merchant != null || thing != null) &&
            !us[card.at].has(VoiceUnitKind.shop);
    final who = names.isNotEmpty
        ? names
        : [
            for (final n in old?.splitWith ?? const <String>[])
              if (split && !_stop.contains(voiceKey(n))) n,
          ];
    final payer = _payer(us, who);
    final shares = <String, double>{};
    final part = m == null || who.isEmpty || payer != null
        ? null
        : _shareOf(amounts, m);
    if (part != null) {
      for (final n in _each2 ? who : who.take(1)) {
        shares[n] = part;
      }
    } else if (split && who.length == 1 && amounts.length > 1 && m != null) {
      // "Deepak owes 30 of it".
      final part = amounts.where((x) => x != m && x.value < m.value);
      if (part.length == 1 && payer == null)
        shares[who.first] = part.single.value;
    } else if (old != null && old.shares.isNotEmpty && old.amount == m?.value) {
      shares.addAll(old.shares);
    }
    return VoiceDraft(
      transcript: s.text,
      amount: m?.value,
      currency:
          m?.currency ??
          (_indian(merchant, carded ? card.id : _named(sounded))
              ? 'INR'
              : ctx.homeCurrency),
      homeCurrency: ctx.homeCurrency,
      merchant: merchant,
      categoryId: cat,
      categoryFromWords: thing != null,
      daysAgo: days,
      splitWith: who,
      paidBy: payer,
      cardHint: carded ? card.hint : null,
      cardId: carded ? card.id : _named(sounded),
      cardCandidates: carded && card.id == null ? card.fits : const [],
      paidCash: us.any((u) => u.has(VoiceUnitKind.cash)),
      shares: shares,
      note: old?.note,
      newPeople: [
        for (final n in who)
          if (!ctx.people.contains(n)) n,
      ],
    );
  }

  static final _credit = RegExp(
    r' (recharged?|topped up|top up|recharge) (my |the )?(phone|mobile|sim)|(phone|mobile|mobail|sim) (ka |mein |me )?(recharge|top up)|(मोबाइल|फोन) (का |में )?(रिचार्ज|रीचार्ज)| (شحنت|شحن|عبيت|رصيد) (ال)?(موبايل|جوال|تلفون|رصيد|خط) ',
  );
  static String? _named(({String id, int at})? c) =>
      c == null || c.id.isEmpty ? null : c.id;

  static final _ateOut = _words(
    'ate khaya khaye khayi खाया खाए खाई اكلت اكلنا كليت كلينا تغديت تغدينا '
    'اتغديت اتغدينا تعشيت تعشينا اتعشينا فطرت فطرنا واكلنا وكلينا',
  );

  bool get _each2 => s.tokens.contains('each');

  /// "They owe me a hundred ten each", "Fatima 80 degi": what the others pay
  /// of [price].
  double? _shareOf(List<_Money> all, _Money price) {
    for (final x in all) {
      if (x == price || x.value >= price.value) continue;
      final near = [
        for (final u in units.sublist(
          math.max(0, x.at - 4),
          math.min(units.length, x.end + 2),
        ))
          u.text,
      ];
      if (near.any(_partWords.contains)) return x.value;
    }
    return null;
  }

  static final _partWords = _words(
    'share owe owes each back part hissa degi dega denge देगी देगा देंगे '
    'his her hers عليه عليها حصته حصتها',
  );

  /// A shop or a card that only charges rupees: 1,800 at DMart is not AED.
  bool _indian(String? shop, String? cardId) =>
      shop != null && _indianShops.contains(shop) ||
      ctx.cards.any(
        (c) =>
            c.id == cardId &&
            _indianBanks.any((b) => voiceKey(c.issuer).startsWith(b)),
      );
  static const _indianBanks = {'hdfc', 'sbi', 'icici', 'axis', 'kotak'};
  static const _indianShops = {
    'DMart', 'BigBasket', 'Blinkit', 'Zepto', 'Reliance Fresh', 'Swiggy', //
    'Flipkart', 'Myntra', 'Ajio', 'Meesho', 'Nykaa', 'Croma', 'Tanishq',
    'Pantaloons', 'Westside', 'PVR', 'INOX', 'BookMyShow', 'Hotstar', 'IRCTC',
    'Ola', 'Rapido', 'Indian Oil', 'HP Petrol', 'FASTag', 'BESCOM',
    'Adani Electricity', 'Jio', 'Airtel', 'Vi', 'Cafe Coffee Day',
    'Apollo Pharmacy', 'Cult.fit', 'MakeMyTrip', 'Haldiram\'s',
  };

  String? _oldShop(VoiceDraft? old, List<VoiceUnit> us) {
    final m = old?.merchant;
    if (m == null || old!.income) return null;
    final k = voiceTokens(m);
    // Only a real name: not the thing bought, a verb, a bank or a person.
    if (k.isEmpty || k.every(_stop.contains)) return null;
    // Said beside a thing with no "at": part of what was bought.
    final known =
        matchEntry(m.toUpperCase()) != null || ctx.merchants.contains(m);
    // A guess from words that look like no shop and stand where none
    // would: "a domain name".
    final said = {for (final x in us) x.text};
    if (s.shopLike != null &&
        !k.any((w) => said.any((x) => ' $x '.contains(' $w '))) &&
        !_spans(VoiceSpanKind.shop, us).any((x) => x.p >= .3) &&
        !voiceKnownMishearing(s.tokens.join(' '))) {
      return null;
    }
    if (!known && us.any((x) => x.has(VoiceUnitKind.thing))) return null;
    if (k.every(_anyPlace.contains)) return null;
    final u = {for (final x in us) x.text: x};
    if (k.every((w) {
      final x = u[w];
      return _stop.contains(w) ||
          x != null &&
              x.kind != VoiceUnitKind.word &&
              x.kind != VoiceUnitKind.shop &&
              x.kind != VoiceUnitKind.maybeShop;
    })) {
      return null;
    }
    final whole = u[k.join(' ')];
    if (whole != null &&
        whole.kind != VoiceUnitKind.word &&
        !whole.has(VoiceUnitKind.shop)) {
      return null;
    }
    // Without "at" or "from" only a name the dictionary knows.
    if (!known && (k.length > 3 || k.any(_stop.contains))) {
      return null;
    }
    return known || _maybeShop(m) ? m : null;
  }

  /// A bank said as the way it was paid, not as the shop.
  bool _paidWithCard(List<VoiceUnit> us, int at) {
    if (at < 0) return false;
    if (us.any(
      (u) => u.has(VoiceUnitKind.cardWord) || u.has(VoiceUnitKind.last4),
    )) {
      return true;
    }
    final before = at > 0 ? us[at - 1].text : '';
    final before2 = at > 1 ? us[at - 2].text : '';
    const by = {'on', 'with', 'using', 'via', 'by', 'from', 'من', 'ب', 'علا'};
    var end = at + 1;
    while (end < us.length && us[end].has(VoiceUnitKind.cardName)) {
      end++;
    }
    final after = end < us.length ? us[end].text : '';
    return by.contains(before) ||
        by.contains(before2) && const {'my', 'the'}.contains(before) ||
        s.after && const {'se', 'से', 'pe', 'पे', 'say'}.contains(after) ||
        s.arabic && us[at].text.startsWith('ب') ||
        us[at].has(VoiceUnitKind.card);
  }

  /// Who paid, when it was one of [who] and not me.
  String? _payer(List<VoiceUnit> us, List<String> who) {
    if (_hears(_iDidPay)) return null;
    for (var i = 0; i < us.length; i++) {
      final n =
          us[i].str(VoiceUnitKind.person) ??
          who.where((x) => voiceKey(x) == us[i].text).firstOrNull;
      if (n == null || !who.contains(n)) continue;
      final next = i + 1 < us.length ? us[i + 1].text : '';
      final next2 = i + 2 < us.length ? us[i + 2].text : '';
      // "KP ne 100 dena hai" is what KP owes; "me and Deepak got momos" is
      // both of us.
      if (us
          .skip(i + 1)
          .take(6)
          .any(
            (u) => const {
              'dena', 'dega', 'degi', 'denge', 'देना', 'देगा', 'देगी', //
            }.contains(u.text),
          )) {
        continue;
      }
      // "ويا عمر وعلي، دفعت": the speaker paid. A woman's name alone before
      // it, "سارة دفعت", is she.
      if (next == 'دفعت' || next == 'حاسبت') {
        final she =
            RegExp(r'[ahه]$').hasMatch(voiceKey(n)) || us[i].text.endsWith('ا');
        if (!she ||
            who.length > 1 ||
            units
                .take(units.indexOf(us[i]))
                .any((u) => _together.contains(u.text))) {
          continue;
        }
      }
      // "Hum aur Rahul ne sabzi mangai": both of us did.
      if (const {'ne', 'ने'}.contains(next) &&
          i > 1 &&
          _and.contains(us[i - 1].text) &&
          const {
            'hum', 'ham', 'main', 'mein', 'maine', 'हम', 'मैं', 'मैंने', //
          }.contains(us[i - 2].text)) {
        continue;
      }
      if (const {'got', 'bought'}.contains(next) &&
          i > 0 &&
          const {'and', 'me'}.contains(us[i - 1].text)) {
        continue;
      }
      if (const {
            'paid', 'covered', 'ne', 'ने', 'دفع', 'دفعت', 'دافع', 'حاسب', //
            'حاسبت', 'nay', 'treated', 'got', 'bought',
          }.contains(next) ||
          next == 'picked' && next2 == 'up' ||
          i > 1 && us[i - 1].text == 'by' && us[i - 2].text == 'paid' ||
          s.arabic && i > 0 && us[i - 1].text == 'دفع') {
        return n;
      }
    }
    if (who.length == 1) {
      final said = ' ${us.map((u) => u.text).join(' ')} ';
      if (_theyPaid.any((w) => said.contains(' $w ')) ||
          _theirCard.hasMatch(said)) {
        return who.first;
      }
    }
    return null;
  }

  static const _together = {'مع', 'ويا', 'وياي', 'انا', 'معاي'};
  static const _theyPaid = [
    'he paid', 'she paid', 'he covered', 'she covered', 'usne diye', //
    'usne diya', 'usne pay', 'उसने दिए', 'उसने दिया', 'هو دفع', 'هي دفعت',
    'us ne diye', 'us ne diya', 'usi ne diye', 'usi ne diya', 'unhone diye',
    'उसी ने दिए', 'उस ने दिए', 'उन्होंने दिए', 'وهو اللي دفع', 'وهي اللي دفعت',
  ];
  static final _theirCard = RegExp(
    r' (he|she) (put|paid|got|covered|charged) .*(on|with|by) (his|her) (own )?card | (went|goes|was) on (his|her) card '
    r'| (apne|uske|unke|अपने|उसके) (card|कार्ड) (se|से|pe|पे) .*(diye|diya|kiya|दिए|दिया|किया) | (ببطاقته|ببطاقتها|علا بطاقته|علا بطاقتها) ',
  );
  static const _iDidPay = [
    'paise maine diye', 'paise maine diya', 'paise main ne diye', //
    'maine pay kiya', 'maine hi diye', 'पैसे मैंने दिए', 'पैसे मैंने दिया',
    'मैंने पे किया', 'انا اللي دفعت', 'انا دفعت',
  ];

  static const _sources = <String, String>{
    'cashback': 'cashback|cash back|कैशबैक|कैश बैक|كاش باك|كاشباك',
    'allowance': 'allowance|allowances|per diem|अलाउंस|भत्ता|بدل',
    'pension': 'pension|पेंशन|تقاعد',
    'tips': 'tip|tips|tipped|baksheesh|bakshish|बख्शीश|बख़्शीश|टिप|بقشيش|البقشيش|اكراميه',
    'incentive': 'incentive|incentives|इंसेंटिव',
    'sale': 'sold|bikri|vikri|dukaan ki sale|galla|galle|مبيعات|المبيعات|بعنا|सेल|गल्ला|गल्ले|takings|बिक्री|selling|sale|offloaded|becha|bech|bechi|bechke|bik|bika|biki|बेचा|बेच|बेची|बेचके|बिक|بعت|بيع|بعته|بعتها',
    'overtime': 'overtime|over time|ओवरटाइम|اوفرتايم',
    'expenses': 'expenses|reimbursement|reimbursed|reimburse|تعويض',
    'freelance': 'freelance|freelancing|logo|website|design|small job|design job|logo job|gig|tutored|repaired|التصميم|تصميم|اللوجو|لوجو|شعار|डिज़ाइन|लोगो|client|gig|project|consulting|side|फ्रीलांस|क्लाइंट|प्रोजेक्ट|العميل|عميل|فريلانس|مشروع|حر|tutoring|tuition',
    'commission': 'commission|कमीशन|عموله|كوميشن',
    'customer': 'customer|ग्राहक|grahak|زبون|الزبون',
    'landlord': 'landlord|makaan malik|मकान मालिक',
    'refund': 'refund|refunded|return|reversal|wapas|रिफंड|रिफ़ंड|वापस|استرداد|استرجاع|رجعلي|رجعوا|رجعولي|ردولي|ريفند|رجع|استرجعت|استرديت',
    'bonus': 'bonus|बोनस|بونص|بونس|مكافاه',
    'dividend': 'dividend|dividends|डिविडेंड|ارباح',
    'interest': 'interest|byaaj|byaj|biyaj|byaz|profit|ब्याज|फायदा|فايده|فوائد',
    'gift': 'gift|gifted|rakhi|राखी|bhaiya|भैया|shohar|husband|birthday|eidi|shagun|pocket|lifafa|dad|father|mom|mum|mother|uncle|aunt|grandma|papa|mummy|mama|nani|dadi|chacha|गिफ्ट|ईदी|शगुन|पापा|मम्मी|नानी|दादी|चाचा|मामा|हदيه|هديه|عيديه|ابوي|امي|جدي|جدتي|عمي|خالي',
    'rent': 'rent|tenant|rental|kiraya|kirayedar|किराया|किरायेदार|ايجار|الايجار|المستاجر|مستاجر',
    'salary': 'salary|paycheck|pay|payday|wages|paid|stipend|tankhwah|tankha|pagaar|सैलरी|सेलरी|तनख्वाह|पगार|वेतन|راتب|الراتب|راتبي|معاش|المعاش|معاشي|مرتب|المرتب|مرتبي|sweldo|sahod|shambalam|celery',
  };
  static final _sourceKeys = {
    for (final e in _sources.entries)
      e.key: [for (final w in e.value.split('|')) voiceKey(w)],
  };

  VoiceCommand _income(double p) {
    final all = _inCurrency(_settled(moneyIn(units)));
    final m = _eitherAmount(all) || all.length == 1 && _vague(all.first)
        ? null
        : _large(_price(all));
    final said = ' ${s.tokens.join(' ')} ';
    String? source;
    // The salary words are the weakest ("got paid by a client"): last.
    for (final e in _sourceKeys.entries) {
      if (e.value.any((w) => said.contains(' $w '))) {
        source = e.key;
        break;
      }
    }
    final shop = placeIn(units);
    final known = shop != null && voiceShopCategory.containsKey(shop);
    if (source == null && known) source = 'refund';
    final salary = source == 'salary' || source == 'bonus';
    final d = VoiceDraft(
      transcript: s.text,
      amount: m?.value,
      currency: m?.currency ?? ctx.homeCurrency,
      homeCurrency: ctx.homeCurrency,
      merchant: known ? shop : _show(source ?? 'income'),
      categoryId: salary ? 'salary' : 'other_income',
      categoryFromWords: source != null,
      income: true,
      daysAgo: daysIn(units) ?? 0,
      note: known && source != null
          ? source
          : (source == null ? _what() : null),
    );
    return VoiceCommand(
      intent: VoiceIntent.log,
      transcript: s.text,
      confidence: p,
      ask: m == null ? VoiceAsk.amount : null,
      drafts: [d],
    );
  }

  /// What the money was for, when no word for it is known: "extra shift".
  String? _what() {
    var best = <String>[], run = <String>[];
    for (final u in units) {
      final fits =
          (u.kind == VoiceUnitKind.word ||
              u.has(VoiceUnitKind.thing) ||
              u.has(VoiceUnitKind.person)) &&
          !_stop.contains(u.text) &&
          !_pronoun.contains(u.text) &&
          !const {
            'finally',
            'received',
            'they',
            'job',
            'today',
          }.contains(u.text);
      if (fits) {
        run.add(u.text);
      } else {
        if (run.length > best.length) best = run;
        run = [];
      }
    }
    if (run.length > best.length) best = run;
    return best.isEmpty ? null : best.take(3).join(' ');
  }

  // ---- people and accounts ----

  VoiceCommand _settle(double p, {required bool incoming}) {
    final all = _settled(moneyIn(units));
    final m = _eitherAmount(all) || all.length == 1 && _vague(all.first)
        ? null
        : _price(all);
    var who = people(units, shared: true);
    if (who.isEmpty) {
      // "Zora", "Zara" for Sara: nobody else could be meant.
      for (final u in units) {
        if (u.text.length < 4 || u.has(VoiceUnitKind.thing)) continue;
        for (final p in ctx.people) {
          final k = voiceKey(p).split(' ').first;
          if (k.length > 3 &&
              !_stop.contains(u.text) &&
              (voiceEdits(k, u.text) <= 1 ||
                  k.length > 4 && voiceOutline(k) == voiceOutline(u.text)) &&
              !who.contains(p)) {
            who = [p];
          }
        }
      }
    }
    if (who.isEmpty) {
      // "Dukaan wale ko".
      for (var i = 1; i + 1 < units.length; i++) {
        if (const {
              'wale',
              'wala',
              'wali',
              'वाले',
              'वाला',
              'वाली',
            }.contains(units[i].text) &&
            const {
              'ko',
              'ne',
              'se',
              'को',
              'ने',
              'से',
            }.contains(units[i + 1].text)) {
          who = ['${units[i - 1].text} ${units[i].text}'];
        }
      }
    }
    if (who.isEmpty) {
      for (var i = 0; i < units.length && who.isEmpty; i++) {
        final next = i + 1 < units.length ? units[i + 1] : null;
        final prev = i > 0 ? units[i - 1].text : '';
        final slot = s.after
            ? next != null &&
                  const {
                    'ne',
                    'ko',
                    'se',
                    'ka',
                    'ने',
                    'को',
                    'से',
                    'का',
                  }.contains(next.text)
            : i == 0 ||
                  const {
                    'paid',
                    'from',
                    'to',
                    'من',
                    'ل',
                    'with',
                    'gave',
                    'sent',
                  }.contains(prev) ||
                  _relation.contains(units[i].text) ||
                  next != null && _paidMe.contains(next.text);
        final joined =
            s.arabic &&
            units[i].text.startsWith('ل') &&
            _unjoined(units[i].text) != units[i].text;
        if (!slot && !joined) continue;
        // "جابلي الخمسين": he brought me, no name.
        if (s.arabic && i == 0 && _broughtMe.hasMatch(units[i].text)) continue;
        if (_iDid(units[i])) continue;
        final (n, _) = _nameAt(units, i);
        if (n != null) who = [_unjoined(n)];
      }
    }
    // "Ran into her and gave her back the 500": who "her" is, nobody said.
    if (_onlyThem.hasMatch(_said) &&
        who.every(
          (n) =>
              !ctx.people.contains(n) &&
              !voiceKey(n)
                  .split(' ')
                  .any(
                    (w) =>
                        voiceFirstName(w) ||
                        _relation.contains(w) ||
                        _titles.contains(w) ||
                        _wales.contains(w),
                  ),
        )) {
      who = const [];
    }
    return VoiceCommand(
      intent: VoiceIntent.settle,
      transcript: s.text,
      confidence: p,
      ask: who.isEmpty
          ? VoiceAsk.person
          // "Sent some cash to Deepak", against "Priya has squared up".
          : m == null &&
                (who.length > 1 ||
                    !s.cue('full') &&
                        !units.any(
                          (u) =>
                              !u.has(VoiceUnitKind.person) &&
                              u.text.split(' ').any(_allOfIt.contains),
                        ))
          ? VoiceAsk.amount
          : null,
      amount: m?.value,
      currency: m?.currency ?? (m == null ? null : ctx.homeCurrency),
      person: who.firstOrNull,
      incoming: incoming,
    );
  }

  static final _broughtMe = RegExp(r'^.{2,}(لي|لنا|تني|اني|مني|ولي|وني)$');
  static final _handedMe = RegExp(
    r' (سلمني|سلمتني|عطاني|عطتني|اعطاني|اعطتني|اداني|ادتني|جابلي|جابتلي|بعتلي|بعتتلي|حولي|حولتلي|حوللي|سددني|سددتني|ردلي|ردتلي|رجعلي|رجعتلي) ',
  );
  static const _wales = {'wale', 'wala', 'wali', 'वाले', 'वाला', 'वाली'};
  static final _onlyThem = RegExp(
    r' (him|her|them|he|she|they|theyve|hes|shes|usko|unko|unhe|unhen|usne|unhone|unhonne|isko|inko|isne|inhone|use|उसको|उसे|उनको|उन्हें|उसने|उन्होंने|इसको|इनको|इसने|उससे|उनसे'
    r'|ا?عطيت(ه|ها|هم)|اديت(ه|ها|هم)|رديت(ه|ها|هم)|(رجعت|رديت|دفعت|حولت|سددت|بعت|اديت)ل(ه|ها|هم)|(رجعت|رديت|دفعت|حولت|سددت|بعت) (له|لها|لهم)|هو|هي|هم) ',
  );
  static final _allOfIt = _words(
    'पूरे पूरी all everything lot rest settled squared square even clear cleared owed '
    'owe hisaab hisab poora pura saara sara sab barabar jitna udhaar udhar '
    'सारा सब हिसाब पूरा बराबर उधार जितना كل كله كلها الكل الحساب حسابه '
    'حسابها الدين دينه دينها الباقي خالصين',
  );
  static final _partOfIt = _words(
    'some part bit little kuch thoda thode कुछ थोड़ा थोड़े شوي جزء بعض',
  );

  static const _paidMe = {'paid', 'sent', 'gave', 'returned', 'transferred'};

  VoiceCommand _transfer(double p) {
    final all = _inCurrency(_settled(moneyIn(units)));
    final m = _eitherAmount(all) ? null : _large(_price(all));
    final l = accountsIn(units);
    String? from, to;
    for (final a in l) {
      if (a.side < 0) from ??= a.id;
      if (a.side > 0 && a.id != from) to ??= a.id;
    }
    for (final a in l) {
      if (a.side != 0 || a.id == from || a.id == to) continue;
      if (from == null && (l.length > 1 && to != null || l.length > 1)) {
        from = a.id;
      } else {
        to ??= a.id;
      }
    }
    // Out of a machine or "took out": it is cash now.
    final cash = ctx.accounts
        .where((a) => voiceKey(a.name) == 'cash')
        .firstOrNull
        ?.id;
    final out =
        s.any(_atm) ||
        s.any(_withdrew) ||
        s.tokens.contains('took') && s.of(VoiceUnitKind.cash).isNotEmpty;
    if (out &&
        cash != null &&
        (s.any(_atm) ||
            _hears(const ['took out', 'taken out', 'a t m']) ||
            s.any(_withdrew) && l.any((a) => a.id == cash) ||
            to == null ||
            from == null)) {
      if (from == cash) from = null;
      to = cash;
      for (final a in l) {
        if (a.id != cash) from ??= a.id;
      }
    }
    // "Wio mein jo pada hai, usmein se 300 ADCB mein": out of the first.
    if (from == null && l.length == 2 && _outOfIt.hasMatch(_said)) {
      from = l.first.id;
      to = l.last.id;
    }
    // "Put 1000 in savings", with two savings accounts and nothing else said.
    final unclear =
        from == null &&
        l.length == 1 &&
        s.of(VoiceUnitKind.bank).isEmpty &&
        s.of(VoiceUnitKind.account).isEmpty &&
        units.any((u) {
          final k = u.str(VoiceUnitKind.accountKind);
          return k != null &&
              ctx.accounts.where((a) => _k(a.name).contains(k)).length > 1;
        });
    if (unclear) to = null;
    final ask = m == null
        ? VoiceAsk.amount
        : to == null || from == null && _outOfIt.hasMatch(_said)
        ? VoiceAsk.account
        : null;
    return VoiceCommand(
      intent: VoiceIntent.transfer,
      transcript: s.text,
      confidence: p,
      ask: ask,
      options: ask == VoiceAsk.account
          ? [for (final a in ctx.accounts) a.id]
          : const [],
      amount: m?.value,
      currency: m?.currency ?? ctx.homeCurrency,
      fromAccountId: from,
      toAccountId: to,
    );
  }

  static final _outOfIt = RegExp(
    r' (usme|usmein|us mein|us me|uss mein|usi mein|उसमें|उस में|उसी में) (se|से) | (منه|منها) ',
  );
  static final _withdrew = _words(
    'withdrew withdraw withdrawn withdrawal nikaale nikale nikala nikaal निकाले निकाला سحبت وسحبت',
  );

  VoiceCommand _bill(double p) {
    final m = _large(_price(_inCurrency(_settled(moneyIn(units)))));
    // The card stands by "bill" or "card"; the account by "from".
    final froms = accountsIn(units).where((a) => a.side < 0).toList();
    var us = units;
    String? from;
    if (froms.isNotEmpty) {
      final rest = [
        for (final (i, u) in units.indexed)
          if (!froms.any((a) => i >= a.at && i <= a.at)) u,
      ];
      final c = cardIn(rest, bare: true);
      if (c.fits.isNotEmpty) {
        us = rest;
        from = froms.first.id;
      }
    }
    final c = cardIn(us, bare: true);
    final id =
        c.id ??
        (c.fits.isEmpty && c.hint == null ? _named(_cardSaid(us)) : null) ??
        (ctx.cards.length == 1 ? ctx.cards.single.id : null);
    final part = m == null && s.any(_partOfIt);
    final full = m == null && !part && (s.cue('full') || s.any(_allOfIt));
    return VoiceCommand(
      intent: VoiceIntent.payCardBill,
      transcript: s.text,
      confidence: p,
      ask: id == null
          ? VoiceAsk.card
          : part
          ? VoiceAsk.amount
          : null,
      options: id == null
          ? (c.fits.isEmpty ? [for (final x in ctx.cards) x.id] : c.fits)
          : const [],
      amount: m?.value,
      currency: m?.currency ?? ctx.homeCurrency,
      cardId: id,
      fullBill: full,
      fromAccountId: from,
    );
  }

  // ---- the last payment ----

  VoiceCommand _split(double p) {
    final who = people(units, shared: true);
    final m = moneyIn(units);
    return VoiceCommand(
      intent: VoiceIntent.splitLast,
      transcript: s.text,
      confidence: p,
      ask: !ctx.hasLast
          ? VoiceAsk.target
          : who.isEmpty
          ? VoiceAsk.person
          : null,
      people: who,
      shares: who.isNotEmpty && who.length == m.length
          ? {for (final (i, n) in who.indexed) n: m[i].value}
          : const {},
    );
  }

  VoiceCommand _delete(double p) {
    if (!ctx.hasLast && s.cue('cancel')) {
      return _plain(VoiceIntent.cancel, s, p);
    }
    return VoiceCommand(
      intent: VoiceIntent.deleteLast,
      transcript: s.text,
      confidence: p,
      // "Delete the one from Tuesday" is not about the last one.
      ask: ctx.hasLast && (daysIn(units) ?? 0) == 0 ? null : VoiceAsk.target,
    );
  }

  static final _negate = _words(
    'not wasnt isnt مو مش مب موب مهو وليس ليس instead_of بدل',
  );
  static const _negateAfter = {'nahi', 'nahin', 'नहीं', 'नही', 'nhi', 'alla'};

  /// Of the units that [test] picks, the one that is meant: "58 not 85",
  /// "85 nahi 58", "مو 85، 58"; the last when none is ruled out.
  int? _meant(bool Function(VoiceUnit) test) {
    final at = [
      for (final (i, u) in units.indexed)
        if (test(u)) i,
    ];
    if (at.isEmpty) return null;
    if (at.length == 1) {
      // "not Carrefour": only what it is not.
      return s.after || !_isNegated(at.first) ? at.first : null;
    }
    final kept = [
      for (final (k, i) in at.indexed)
        if (!(s.after
            ? _ruledOutAfter(i, k + 1 < at.length ? at[k + 1] : units.length)
            : _isNegated(i)))
          i,
    ];
    if (kept.isEmpty) return at.last;
    // "58 tha 85 nahi", "it was 58 instead of 85".
    return kept.last;
  }

  bool _isNegated(int i) {
    for (var j = i - 1; j >= 0 && j >= i - 3; j--) {
      final t = units[j].text;
      if (_negate.contains(t)) return true;
      if (t == 'of' && j > 0 && units[j - 1].text == 'instead') return true;
      if (units[j].kind != VoiceUnitKind.word &&
          units[j].kind != VoiceUnitKind.currency) {
        break;
      }
      if (!const {'the', 'my', 'at', 'in', 'from', 'في', 'من'}.contains(t) &&
          units[j].kind == VoiceUnitKind.word) {
        break;
      }
    }
    return false;
  }

  bool _ruledOutAfter(int i, int next) {
    for (var j = i + 1; j < next && j <= i + 4; j++) {
      if (_negateAfter.contains(units[j].text)) return true;
      if (next == units.length &&
          j <= i + 2 &&
          const {'galat', 'गलत', 'wrong'}.contains(units[j].text)) {
        return true;
      }
    }
    return false;
  }

  VoiceCommand _correct(double p) {
    double? amount;
    String? currency, merchant, category, cardId;
    int? days;
    final a = _meant(
      (u) => u.number != null && !_notMoney(units, units.indexOf(u)),
    );
    final when = daysIn(units);
    if (a != null) {
      final m = moneyIn(units, loose: true);
      for (final x in m) {
        if (a >= x.at && a < x.end) {
          amount = x.value;
          currency = x.currency;
        }
      }
      // "It was two days ago", "on 12 December".
      final near = a + 1 < units.length ? units[a + 1] : null;
      if (when != null &&
          currency == null &&
          near != null &&
          (_dayUnits.containsKey(near.text) ||
              near.has(VoiceUnitKind.month) ||
              (a > 0 && units[a - 1].has(VoiceUnitKind.month)))) {
        amount = null;
      }
    } else {
      final c = _meant((u) => u.kind == VoiceUnitKind.currency);
      if (c != null) currency = units[c].str(VoiceUnitKind.currency);
    }
    // "Wrong card on that one. Should be the noon."
    final cardTalk = s.of(VoiceUnitKind.cardWord).isNotEmpty;
    final card = _meant(
      (u) =>
          u.has(VoiceUnitKind.bank) ||
          u.has(VoiceUnitKind.last4) ||
          u.has(VoiceUnitKind.card) ||
          u.kind == VoiceUnitKind.cardName ||
          _asCard(units, units.indexOf(u)) ||
          cardTalk && u.has(VoiceUnitKind.cardName),
    );
    if (card != null) {
      final from = math.max(0, card - 2);
      cardId = cardIn([units[card]], bare: true).id;
      cardId ??= cardIn(
        units.sublist(from, math.min(units.length, card + 3)),
        bare: true,
      ).id;
      if (amount != null &&
          amount == amount.roundToDouble() &&
          ctx.cards.any((c) => c.last4 == '${amount!.round()}')) {
        amount = null;
      }
    }
    final shop = _meant(
      (u) =>
          u.has(VoiceUnitKind.shop) &&
          !_asCard(units, units.indexOf(u)) &&
          !(cardId != null && u.has(VoiceUnitKind.cardName)),
    );
    if (shop != null) merchant = units[shop].str(VoiceUnitKind.shop);
    final cat = _meant(
      (u) =>
          (u.has(VoiceUnitKind.thing) || u.has(VoiceUnitKind.categoryName)) &&
          !u.has(VoiceUnitKind.shop) &&
          // "Daal do" is "put it", not lentils.
          !const {'daal', 'dal', 'डाल'}.contains(u.text),
    );
    if (cat != null) {
      category =
          units[cat].str(VoiceUnitKind.categoryName) ??
          units[cat].str(VoiceUnitKind.thing);
    }
    // "Put it in other", "it's not dining, it's other".
    for (var i = 1; i < units.length; i++) {
      if (_restWords.contains(units[i].text) &&
          (i + 1 == units.length ||
              const {
                'mein',
                'me',
                'में',
                'category',
              }.contains(units[i + 1].text)) &&
          (s.after ||
              const {
                'in',
                'under',
                'to',
                'as',
                'its',
                'is',
              }.contains(units[i - 1].text))) {
        category = 'other';
      }
    }
    merchant = _renamed() ?? merchant;
    if (merchant == null &&
        category == null &&
        cardId == null &&
        amount == null &&
        when == null) {
      merchant = placeIn(units);
    }
    final day = _meant(
      (u) =>
          u.has(VoiceUnitKind.day) ||
          u.has(VoiceUnitKind.weekday) ||
          u.has(VoiceUnitKind.month) ||
          _dayUnits.containsKey(u.text),
    );
    if (day != null) {
      days =
          units[day].has(VoiceUnitKind.day) ||
              units[day].has(VoiceUnitKind.weekday)
          ? daysIn([units[day]])
          : when;
    }
    // The day a shop or an amount was at is not itself a correction when it
    // is only "today".
    if (days == 0 && (amount != null || merchant != null)) days = null;
    final fix = VoiceCorrection(
      amount: amount,
      currency: currency,
      merchant: merchant,
      categoryId: category,
      daysAgo: days,
      cardId: cardId,
    );
    final onlyAmount = s.any(_amountWords);
    // "Make it 58 nor 85": which of the two?
    final two = a == null ? const <_Money>[] : moneyIn(units, loose: true);
    if (ctx.hasLast && two.length == 2 && two[0].value != two[1].value) {
      final from = units[two[0].end - 1].end, to = units[two[1].at].start;
      final between = from < to ? s.tokens.sublist(from, to) : const <String>[];
      if (between.length < 4 && between.any(_eitherOf.contains)) {
        return VoiceCommand(
          intent: VoiceIntent.correctLast,
          transcript: s.text,
          confidence: p,
          ask: VoiceAsk.amount,
          options: [_num(two[0].value), _num(two[1].value)],
        );
      }
    }
    return VoiceCommand(
      intent: VoiceIntent.correctLast,
      transcript: s.text,
      confidence: p,
      ask: !ctx.hasLast
          ? VoiceAsk.target
          : fix.isEmpty
          ? (onlyAmount ? VoiceAsk.amount : VoiceAsk.target)
          : null,
      correction: fix,
    );
  }

  static const _eitherOf = {'nor', 'or', 'ya', 'या', 'او', 'ولا', 'maybe'};
  static const _restWords = {'other', 'others', 'misc', 'miscellaneous'};

  /// "Change the shop's name to Spencer's", "नाम बदलकर स्पेंसर्स कर दीजिए".
  String? _renamed() {
    final t = [for (final u in units) u.text];
    final name = t.indexWhere(
      const {
        'name', 'naam', 'नाम', 'shop', 'store', 'merchant', 'dukaan', //
        'दुकान', 'اسم', 'المحل',
      }.contains,
    );
    if (name < 0) return null;
    var from = -1;
    for (var i = name + 1; i < t.length; i++) {
      if (const {
        'to', 'badalkar', 'badalke', 'badal', 'बदलकर', 'बदल', 'बदलके', 'الى', //
      }.contains(t[i])) {
        from = i + 1;
      }
    }
    if (from < 0) return null;
    while (from < t.length &&
        const {'ke', 'kar', 'के', 'कर'}.contains(t[from])) {
      from++;
    }
    final us = units
        .skip(from)
        .takeWhile(
          (u) =>
              !const {
                'kar',
                'karo',
                'kar do',
                'कर',
                'करो',
                'please',
              }.contains(u.text) &&
              u.number == null,
        )
        .toList();
    if (us.isEmpty || us.length > 4) return null;
    return us.length == 1 && us.first.has(VoiceUnitKind.shop)
        ? us.first.str(VoiceUnitKind.shop)
        : _known(us.map((u) => u.text).join(' '));
  }

  static final _amountWords = _words(
    'amount price total number rakam amount paisa अमाउंट रकम المبلغ السعر الرقم',
  );

  // ---- questions, screens, settings ----

  static const _weekdayNames = [
    'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', //
    'sunday',
  ];

  /// "Kitne paise bache hain", "how much is left to spend".
  bool get _leftToSpend =>
      const {
        'owed',
        'spend',
        'net_worth',
        'other',
      }.contains(scores?.bestTopic) &&
      s.of(VoiceUnitKind.person).isEmpty &&
      s.of(VoiceUnitKind.account).isEmpty &&
      s.of(VoiceUnitKind.bank).isEmpty &&
      _left.hasMatch(_said);
  static final _left = RegExp(
    r' (paise|paisa|kitna|kitne|पैसे|कितना|कितने) .*(bache|bacha|bachi|bache hain|reh gaye|बचे|बचा|बची|रह गए) '
    r'|(left|hand|remaining) to spend |(باقي|باجي|فاضل|ظل) لي .*(اصرف|الشهر|الميزانيه) ',
  );

  VoiceCommand _ask(double p) {
    String? period, merchant, category;
    for (final u in units) {
      final x = u.str(VoiceUnitKind.period);
      if (x != null) period ??= x;
    }
    // "For the month of November".
    if (period == 'this_month' && s.of(VoiceUnitKind.month).isNotEmpty) {
      period = null;
    }
    if (period == null) {
      for (final u in units) {
        if (u.has(VoiceUnitKind.month)) {
          final n = u.can[VoiceUnitKind.month]! as int;
          period = vxMonths.entries
              .firstWhere(
                (e) =>
                    e.value == n && e.key.length > 3 ||
                    e.key == 'may' && n == 5,
              )
              .key;
        } else if (u.has(VoiceUnitKind.day)) {
          final d = u.can[VoiceUnitKind.day]! as int;
          if (d < 2) period ??= d == 0 ? 'today' : 'yesterday';
        } else if (u.has(VoiceUnitKind.weekday)) {
          period ??= _weekdayNames[(u.can[VoiceUnitKind.weekday]! as int) - 1];
        }
      }
    }
    if (period == 'january' &&
        _today().month != 1 &&
        s.tokens.any(const {'since', 'se', 'से', 'من'}.contains)) {
      period = 'this_year';
    }
    merchant = placeIn(units);
    if (merchant != null &&
        !voiceShopCategory.containsKey(merchant) &&
        !ctx.merchants.contains(merchant) &&
        matchEntry(merchant.toUpperCase()) == null) {
      merchant = null;
    }
    // "Which card should I use at kara for": Carrefour.
    if (merchant == null && s.cue('which')) {
      final at = s.tokens.lastIndexWhere(const {'at', 'use'}.contains) + 1;
      final rest = [
        for (final w in s.tokens.skip(at))
          if (w != 'a' && w != 'the') w,
      ];
      if (at > 0 && rest.isNotEmpty && rest.length < 4) {
        merchant = voiceSoundsLike(rest.join(), [
          ...ctx.merchants,
          ...voiceShopCategory.keys,
        ]);
      }
    }
    if (merchant == null) category = _thing(units);
    final owned = cardIn(units);
    final card =
        owned.id ?? (owned.fits.isEmpty ? _named(_cardSaid(units)) : null);
    return VoiceCommand(
      intent: VoiceIntent.ask,
      transcript: s.text,
      confidence: p,
      topic: _mayI.hasMatch(_said) && s.of(VoiceUnitKind.number).isNotEmpty
          ? 'afford'
          : _leftToSpend
          ? 'budget'
          : card != null && _dueOn.hasMatch(_said)
          ? 'bill_due'
          : scores?.bestTopic ?? 'other',
      merchant: merchant,
      categoryId: category,
      period: period,
      amount: _price(moneyIn(units))?.value,
      person: s.of(VoiceUnitKind.person).firstOrNull?.str(VoiceUnitKind.person),
      cardId: card,
    );
  }

  static final _dueOn = RegExp(
    r' (due|dues|(have|need|got) to pay|must pay|should (i )?pay|to pay (on|for)|i owe|pending|bharna|dena hai|dena|deni|भरना|देना|ادفع|ادفعه|المطلوب|مستحق|علي في|علي علا|سداد) ',
  );

  VoiceCommand _open(double p) {
    String? screen;
    for (final u in units) {
      final x = u.str(VoiceUnitKind.screen);
      if (x == null) continue;
      // "Take me home", "show my budget": the last one named.
      if (screen == null || x != 'home') screen = x;
    }
    if (screen == null && s.any(_subWords)) screen = 'subscriptions';
    screen ??= s.cue('bill') ? 'cards' : null;
    if (screen == null) {
      final t = s.of(VoiceUnitKind.cardWord).isNotEmpty ? 'cards' : null;
      screen = t ?? (s.cue('spendn') ? 'activity' : null);
    }
    return VoiceCommand(
      intent: VoiceIntent.open,
      transcript: s.text,
      confidence: p,
      ask: screen == null ? VoiceAsk.target : null,
      screen: screen,
    );
  }

  VoiceCommand _change(double p) {
    final m = _price(_settled(moneyIn(units)));
    final rule = s.any(_alwaysWords);
    final shop = placeIn(units);
    final cat = _thing(units);
    String what;
    String? name;
    if (s.cue('goalw') && !s.cue('budgetw') ||
        s.of(VoiceUnitKind.goal).isNotEmpty) {
      what = 'goal';
      name = _goalName();
    } else if (rule && shop != null && !s.cue('budgetw')) {
      what = 'rule';
      name = shop;
    } else if (rule && m == null && cat != null && !s.cue('budgetw')) {
      what = 'rule';
      name = _show(_what() ?? '');
      if (name.isEmpty) name = null;
    } else if (s.any(_subWords)) {
      what = 'subscription';
      name = shop ?? _thingSaid() ?? _madeUpName(_subWords);
      final words = [
        for (final w in (name ?? '').split(' '))
          if (!_subWords.contains(voiceKey(w))) w,
      ];
      if (words.isNotEmpty) name = words.join(' ');
    } else if (m != null &&
        !s.cue('budgetw') &&
        !s.cue('set') &&
        !s.any(_saveWords) &&
        (shop != null || cat != null) &&
        !s.any(_ceiling) &&
        _monthly.any((w) => ' ${s.tokens.join(' ')} '.contains(' $w '))) {
      what = 'subscription';
      name = shop ?? _thingSaid();
    } else if (s.any(_categoryWords) && m == null) {
      what = 'category';
      name = _madeUpName(_categoryWords);
    } else if (m != null && s.any(_saveWords) && !s.cue('budgetw')) {
      what = 'goal';
      name = _goalName();
    } else if (s.cue('budgetw') || m != null) {
      what = 'budget';
      name = cat ?? (s.any(_totalWords) || m != null ? 'total' : null);
    } else if (shop != null && cat != null) {
      what = 'rule';
      name = shop;
    } else {
      what = 'other';
    }
    final needsAmount = (what == 'budget' || what == 'goal') && m == null;
    return VoiceCommand(
      intent: VoiceIntent.appChange,
      transcript: s.text,
      confidence: p,
      ask: needsAmount
          ? VoiceAsk.amount
          : name == null && what != 'other'
          ? VoiceAsk.target
          : null,
      amount: m?.value,
      currency: m == null ? null : m.currency ?? ctx.homeCurrency,
      changeWhat: what,
      changeName: name,
      categoryId: what == 'rule' ? cat : null,
    );
  }

  static const _ceiling = {
    'over', 'under', 'below', 'limit', 'cap', 'max', 'maximum', 'let', //
    'zyada', 'jyada', 'ज्यादा', 'اكثر', 'حد',
  };
  static const _monthly = [
    'every month',
    'each month',
    'har mahine',
    'हर महीने',
    'كل شهر',
    'monthly',
  ];

  /// The thing named, in its own words: "gym".
  String? _thingSaid() {
    final u = units
        .where(
          (u) =>
              u.has(VoiceUnitKind.thing) || u.has(VoiceUnitKind.categoryName),
        )
        .firstOrNull;
    return u == null ? null : _show(u.text);
  }

  static final _alwaysWords = _words(
    'always every everything anything whenever rule payments hamesha har aage '
    'हमेशा हर रूल नियम आगे دايما دايم دائما كل قاعده طول',
  );
  static final _subWords = _words(
    'subscription subscriptions recurring सब्सक्रिप्शन اشتراك',
  );
  static final _categoryWords = _words(
    'category categories tag कैटेगरी कैटेगिरी श्रेणी فئه تصنيف',
  );
  static final _saveWords = _words(
    'save saving bachana bachane jodna jodne jama बचाना बचाने जोड़ना जोड़ने जमा '
    'اوفر اجمع ادخر احوش',
  );
  static final _totalWords = _words(
    'total overall monthly mahine month whole महीने मंथली टोटल कुल الشهر الشهريه '
    'الميزانيه ميزانيتي',
  );
  static final _nameStop = {
    ..._stop,
    ..._words(
      'goal goals target savings bachat बचत ki का की गोल called named create make add start set fund put '
      'for towards want need would like help trying create category banao bana '
      'banado naam naam naya nayi lakshya target ke liye ka ki को गोल लक्ष्य '
      'बनाओ बना नाम नया नई के लिए टारगेट '
      'هدف جديد جديده اسمه اسمها باسم فئه تصنيف حق سوي حط اضف ضيف انشئ اعمل '
      'توفير ابي ابغى اريد ابا اوفر اجمع ادخر احوش عشان عايز عايزه عاوز '
      'عاوزه بدي ودي نفسي علشان احوشلي اعملي سويلي يكون '
      'suno suniye sunno yaar bhai arre are sun सुनो सुनिए यार भाई अरे सुन',
    ),
    ..._categoryWords,
  };

  String? _goalName() {
    final own = s.of(VoiceUnitKind.goal).firstOrNull;
    if (own != null) return own.str(VoiceUnitKind.goal);
    final name = _madeUpName(const {});
    if (name != null || !s.after) return name;
    // "घर के लिए": a word too common to be a name by itself.
    for (var i = 1; i + 1 < s.tokens.length; i++) {
      if (const {'ke', 'के'}.contains(s.tokens[i]) &&
          const {'liye', 'लिए'}.contains(s.tokens[i + 1])) {
        return _show(s.tokens[i - 1]);
      }
    }
    return null;
  }

  /// "A category called school stuff", "call it baby stuff", "a goal for a
  /// new car": all of the name, small words too.
  String? _calledName() {
    if (s.after || s.arabic) return null;
    final t = [for (final u in units) u.text];
    var at = t.lastIndexWhere(
      const {'called', 'named', 'call', 'name'}.contains,
    );
    if (at < 0) at = t.indexOf('for');
    if (at < 0) return null;
    at++;
    const skip = {
      'it',
      'a',
      'an',
      'my',
      'the',
      'our',
      'is',
      'goal',
      'category',
    };
    while (at < t.length && skip.contains(t[at])) {
      at++;
    }
    final out = <String>[];
    for (; at < t.length; at++) {
      if (units[at].number != null ||
          units[at].kind == VoiceUnitKind.currency ||
          const {
            'please', 'with', 'at', 'of', 'by', 'thanks', 'target', 'in', //
            'would', 'to', 'i', 'me', 'expenses', 'maybe', 'start', //
            'starting', 'yes', 'so', 'around', 'about', 'and',
          }.contains(t[at])) {
        break;
      }
      out.add(t[at]);
    }
    if (out.isEmpty || out.length > 4) return null;
    return _show(out.join(' '));
  }

  static final _ownL = _words('لندن لابتوب لبنان لوحه لعبه لعب ليله لباس');

  /// The longest run of words that are not the asking or the amount.
  String? _madeUpName(Set<String> beside) {
    final called = _calledName();
    if (called != null) return called;
    var best = <String>[], run = <String>[];
    var whose = false;
    void close([bool forWhom = false]) {
      while (run.isNotEmpty && _stop.contains(run.last)) {
        run.removeLast();
      }
      // "Bacche ke liye goal banao, college fund": the fund is the name.
      if (run.length > best.length || run.isNotEmpty && whose) {
        best = run;
        whose = forWhom && run.length == 1;
      }
      run = [];
    }

    for (final u in units) {
      final plain =
          u.number == null &&
          u.kind != VoiceUnitKind.currency &&
          (!_nameStop.contains(u.text) ||
              run.isNotEmpty && const {'and', 'down', 'fund'}.contains(u.text));
      if (plain) {
        run.addAll(u.text.split(' '));
      } else {
        final next = u.end < s.tokens.length ? s.tokens[u.end] : '';
        close(
          const {'ke', 'के'}.contains(u.text) &&
                  const {'liye', 'लिए'}.contains(next) ||
              const {'ke liye', 'के लिए'}.contains(u.text),
        );
      }
    }
    close();
    if (best.isEmpty) return null;
    final name = _show(best.join(' '));
    // "للعربية", for the car: the goal is "العربية".
    if (name.length > 4 && name.startsWith('لل')) {
      return 'ال${name.substring(2)}';
    }
    // "أحوش لموبايل جديد".
    final first = voiceKey(name).split(' ').first;
    return s.arabic &&
            name.length > 4 &&
            name.startsWith('ل') &&
            !_ownL.contains(first) &&
            (voiceKnownThing(first.substring(1)) != null ||
                s.common(first.substring(1)))
        ? name.substring(1)
        : name;
  }
}
