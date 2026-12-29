/// Reads a spoken sentence into units: numbers, currencies, days, and the
/// names of people, shops, cards, accounts and screens, in English, Hinglish,
/// Hindi and Arabic. What the sentence wants is decided in
/// `voice_understand.dart`.
library;

import 'dart:math' as math;

import 'voice_command.dart';
import 'voice_entry.dart' show VoiceCardOption;
import 'voice_lexicon.dart';

// ---- letters ----------------------------------------------------------------

const _letterMap = <String, String>{
  'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ة': 'ه', 'ؤ': 'و', 'ئ': 'ي', //
  'ى': 'ي', 'ی': 'ي', 'ک': 'ك', 'گ': 'ك', 'پ': 'ب', 'چ': 'ج', 'ڤ': 'ف',
  'ँ': 'ं', '\u0958': 'क', '\u0959': 'ख', '\u095A': 'ग', '\u095B': 'ज',
  '\u095C': 'ड', '\u095D': 'ढ', '\u095E': 'फ', '\u095F': 'य',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'á': 'a', 'à': 'a', 'â': 'a',
  'ä': 'a', 'ã': 'a', 'å': 'a', 'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ú': 'u', 'ù': 'u',
  'û': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c',
  '&': ' and ', '%': ' percent ', r'$': ' usd ', '₹': ' inr ', //
  '€': ' eur ', '£': ' gbp ', '٫': '.', '٬': ',',
};

bool _dropped(int o) =>
    o == 0x640 ||
    (o >= 0x200B && o <= 0x200F) ||
    o == 0x93C ||
    o == 0xFEFF ||
    o == 0x670 ||
    (o >= 0x64B && o <= 0x652) ||
    o == 0x27 ||
    o == 0x2019 ||
    o == 0x2018 ||
    o == 0x60 ||
    o == 0xB4;

/// 0 gap, 1 digit, 2 letter.
int _kind(int o) {
  if (o >= 48 && o <= 57) return 1;
  if (o >= 97 && o <= 122) return 2;
  if (o >= 0x900 && o <= 0x97F && o != 0x964 && o != 0x965) return 2;
  if (o >= 0x621 && o <= 0x6D3) return 2;
  return 0;
}

const _ordinalEnds = {'st', 'nd', 'rd', 'th'};
final _dayHalf = RegExp(r'\b([apAP])\.[mM]\b\.?');
final _alaWord = RegExp('(^|[\\s.,؟?!])على(?=\$|[\\s.,؟?!])');

/// Lower-case words and numbers, one spelling for each letter, no marks.
List<String> voiceTokens(String text) {
  if (text.contains('.m') || text.contains('.M')) {
    text = text.replaceAllMapped(_dayHalf, (m) => '${m[1]}m ');
  }
  // "على" (on) stays apart from the name "علي".
  final t = text.replaceAllMapped(_alaWord, (m) => '${m[1]}علا');
  final b = StringBuffer();
  for (final o in t.runes) {
    if (o >= 65 && o <= 90) {
      b.writeCharCode(o + 32);
    } else if (o >= 0x660 && o <= 0x669) {
      b.writeCharCode(48 + o - 0x660);
    } else if (o >= 0x6F0 && o <= 0x6F9) {
      b.writeCharCode(48 + o - 0x6F0);
    } else if (o >= 0x966 && o <= 0x96F) {
      b.writeCharCode(48 + o - 0x966);
    } else if (!_dropped(o)) {
      final c = String.fromCharCode(o);
      b.write(_letterMap[c] ?? c);
    }
  }
  final s = b.toString();
  final out = <String>[];
  var cur = StringBuffer();
  var kind = 0;
  void flush() {
    if (cur.isNotEmpty) out.add(cur.toString());
    cur = StringBuffer();
  }

  for (var i = 0; i < s.length; i++) {
    final o = s.codeUnitAt(i);
    final k = _kind(o);
    if ((o == 46 || o == 44) &&
        kind == 1 &&
        i + 1 < s.length &&
        _kind(s.codeUnitAt(i + 1)) == 1) {
      if (o == 46 && !cur.toString().contains('.')) cur.write('.');
      continue;
    }
    if (k == 0) {
      flush();
      kind = 0;
      continue;
    }
    if (kind != 0 && k != kind) flush();
    cur.writeCharCode(o);
    kind = k;
  }
  flush();
  final joined = <String>[];
  for (final w in out) {
    if (_ordinalEnds.contains(w) &&
        joined.isNotEmpty &&
        joined.last.length <= 2 &&
        int.tryParse(joined.last) != null) {
      joined.last += w;
    } else {
      joined.add(w);
    }
  }
  _englishNumbers(joined);
  return joined.any((w) => w.startsWith('عال') || _dual.containsKey(w))
      ? _apart(joined)
      : joined;
}

/// "بدرهمين" is two dirhams, "عالمشرق" is "على المشرق".
List<String> _apart(List<String> t) {
  final out = <String>[];
  for (final (i, w) in t.indexed) {
    final two = _dual[w];
    // "عشرين درهمين" is never said; "خمسين بدرهم" is.
    if (two != null && !(i > 0 && _numWord(t[i - 1]) != null)) {
      out.addAll(two);
    } else if (w.length > 5 && w.startsWith('عال') && !_highWords.contains(w)) {
      out
        ..add('علا')
        ..add(w.substring(1));
    } else {
      out.add(w);
    }
  }
  return out;
}

const _dual = {
  'درهمين': ['اثنين', 'درهم'],
  'بدرهمين': ['باثنين', 'درهم'],
  'بدرهم': ['بواحد', 'درهم'],
  'ريالين': ['اثنين', 'ريال'],
  'بريالين': ['باثنين', 'ريال'],
  'بريال': ['بواحد', 'ريال'],
  'دينارين': ['اثنين', 'دينار'],
  'بدينارين': ['باثنين', 'دينار'],
  'دولارين': ['اثنين', 'دولار'],
  'بدولارين': ['باثنين', 'دولار'],
};
const _highWords = {
  'عالميه', 'عالمنا', 'عالقه', 'عالقين', 'عالجت', 'عالجني', 'عالجنا', //
  'عالمين', 'عالاقل', 'عالمكم', 'عالجته',
};

/// "ट्वेंटी फाइव" is "twenty five": some recognisers write English in Hindi
/// letters. "टू" and "फॉर" are "to" and "for" unless a number is beside them.
void _englishNumbers(List<String> t) {
  for (var i = 0; i < t.length; i++) {
    if (t[i].codeUnitAt(0) < 0x900) continue;
    final e = vxHiEn[t[i]];
    if (e == null) continue;
    if (t[i] == 'टू' || t[i] == 'फॉर') {
      final next = i + 1 < t.length ? vxHiEn[t[i + 1]] : null;
      final number =
          i > 0 && vxEn.containsKey(t[i - 1]) ||
          next != null && (t[i + 1] != 'टू' && t[i + 1] != 'फॉर');
      t[i] = number ? e : (t[i] == 'टू' ? 'to' : 'for');
    } else {
      t[i] = e;
    }
  }
}

String voiceKey(String s) => voiceTokens(s).join(' ');

// ---- numbers ----------------------------------------------------------------

Map<String, double> _numMap(Map<String, num> m) => {
  for (final e in m.entries) voiceKey(e.key): e.value.toDouble(),
};
final _en = _numMap(vxEn), _hi = _numMap(vxHi);
final _ar = _numMap(vxAr), _arH = _numMap(vxArHundreds);
final _arT = _numMap(vxArThousands), _arF = _numMap(vxArParts);
final _mul = _numMap(vxTimes), _hiF = _numMap(vxHiParts);
final _hiM = _numMap(vxHiMore);

/// Number words that are also everyday words: numbers only beside another
/// number word or a unit.
final _weak =
    'do ek so saat sat che bis tin char das dus teen tera bara sola asi sath '
            'saath tees bees bais एक दो aadh panj chhe nau cheh छे chappan '
            'pone ded ست عشر واحد ربع نص نصف سته a an bawan sattar bavan choda '
            'chauda bas to for won aat unnis satra satt dass واحده وحده ثمن تمن '
            'ثلث ميت'
        .split(' ')
        .map(voiceKey)
        .toSet();
final _numberUnits = <String>{
  for (final v in vxCurrency.values)
    for (final w in v.split('|'))
      if (voiceTokens(w).length == 1) voiceKey(w),
  for (final w in vxDayUnits.keys) voiceKey(w),
  ...'percent rupiya ka ki का की baje fils log logon'.split(' ').map(voiceKey),
};

bool _digits(String t) {
  final c = t.codeUnitAt(0);
  return c >= 48 &&
      c <= 57 &&
      !_ordinalEnds.any((e) => t.endsWith(e) && t.length > 2);
}

/// v below 100, d digits, m multiplier, f dhai/dedh, o sava/sadhe, h Arabic
/// hundreds, r Arabic half or quarter; [and] when joined by a "wa".
typedef _Num = ({String k, double v, bool and});

_Num? _numWord(String t) {
  _Num n(String k, double v, [bool and = false]) => (k: k, v: v, and: and);
  if (_digits(t)) return n('d', double.parse(t));
  final e = _en[t];
  if (e != null) return n('v', e);
  final h = _hi[t] ?? _looseHindi(t);
  if (h != null) return n('v', h);
  final m = _mul[t];
  if (m != null) return n('m', m);
  final f = _hiF[t];
  if (f != null) return n('f', f);
  final o = _hiM[t];
  if (o != null) return n('o', o);
  var w = t, and = false;
  if (t.startsWith('و') && t.length > 2 && !_ar.containsKey(t)) {
    w = t.substring(1);
    and = true;
  }
  // "الخمسة والخمسين": the fifty five.
  if (w.startsWith('ال') &&
      w.length > 4 &&
      ((_ar[w.substring(2)] ?? 0) >= 5 || _arH.containsKey(w.substring(2)))) {
    w = w.substring(2);
  }
  final a = _ar[w];
  if (a != null) return n('v', a, and);
  final ah = _arH[w];
  if (ah != null) return n('h', ah, and);
  final at = _arT[w];
  if (at != null) {
    return n(at == 1000 || at == 1000000 ? 'm' : 'h', at, and);
  }
  final af = _arF[w];
  if (af != null) return n('r', af, and);
  return null;
}

/// Hindi numbers are spelt many ways in Latin letters: "atthara", "athaara".
double? _looseHindi(String t) =>
    t.length < 6 || t.codeUnitAt(0) > 128 || _cueWords.contains(t)
    ? null
    : _hiSpelt[_spelt(t)];
String _spelt(String w) => w
    .replaceAll('ee', 'i')
    .replaceAll('oo', 'u')
    .replaceAll('w', 'v')
    .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!)
    .replaceAll('y', 'i')
    .replaceAll(RegExp(r'h$'), '');
final _hiSpelt = () {
  final m = <String, double>{};
  final twice = <String>{};
  for (final e in _hi.entries) {
    if (e.key.length < 5 || e.key.codeUnitAt(0) > 128) continue;
    final k = _spelt(e.key);
    if ((m[k] ??= e.value) != e.value) twice.add(k);
  }
  return m..removeWhere((k, _) => twice.contains(k));
}();

/// Small Hindi numbers that are also other words; in a Hinglish sentence
/// with no other number they are the amount.
const _hiSmall = {
  'das', 'dus', 'bees', 'tees', 'teen', 'char', 'chhe', 'saat', 'aath', //
  'nau', 'sattar', 'bawan', 'bais', 'unnis',
};
const _hiMarks = {
  'mein', 'ka', 'ki', 'ke', 'ko', 'se', 'ne', 'pe', 'diye', 'diya', 'lage', //
  'gaye', 'liya', 'liye', 'wala', 'kal', 'aaj', 'daala', 'daal', 'kar', 'aur',
};

double _round2(double v) => (v * 100).roundToDouble() / 100;

/// The longest number starting at [i]: where it ends and its value.
(int, double)? voiceNumberAt(List<String> t, int i) {
  final n = t.length;
  // "Make the last one thirty two": the last one, 32.
  if (t[i] == 'one' &&
      i > 0 &&
      i + 1 < n &&
      const {'last', 'this', 'that', 'previous', 'latest'}.contains(t[i - 1]) &&
      (_en[t[i + 1]] ?? 0) > 0) {
    return null;
  }
  // Digits one by one: "one two three four" is 1234.
  var k = i;
  var ds = '';
  while (k < n) {
    // "one oh four".
    final zero = k > i && k + 1 < n && const {'oh', 'o'}.contains(t[k]);
    if (!zero && (_en[t[k]] ?? 10) >= 10) break;
    if (zero && (_en[t[k + 1]] ?? 10) >= 10) break;
    ds += zero ? '0' : '${_en[t[k]]!.round()}';
    k++;
  }
  if (ds.length >= 3) return (k, double.parse(ds));
  // "Half a lakh", "half a million".
  if (const {'half', 'aadha', 'adha', 'आधा'}.contains(t[i])) {
    final a = i + 1 < n && const {'a', 'ek', 'एक'}.contains(t[i + 1]) ? 2 : 1;
    final m = i + a < n ? _mul[t[i + a]] : null;
    if (m != null && m >= 1000) return (i + a + 1, m / 2);
  }
  final article = t[i] == 'a' || t[i] == 'an';
  _Num? first = _numWord(t[i]);
  if (article) {
    if (i + 1 < n &&
        const {
          'hundred',
          'thousand',
          'lakh',
          'million',
          'grand',
        }.contains(t[i + 1])) {
      first = (k: 'v', v: 1, and: false);
    } else {
      return null;
    }
  }
  if (first == null) return null;
  if (!article && _weak.contains(t[i])) {
    final nx = i + 1 < n ? t[i + 1] : '';
    final w = nx.isEmpty ? null : _numWord(nx);
    final either =
        const {'ya', 'या', 'or', 'او', 'ولا'}.contains(nx) &&
        i + 2 < n &&
        _numWord(t[i + 2]) != null;
    final ok =
        first.k != 'r' &&
        nx.isNotEmpty &&
        (either ||
            nx == 'عشر' && first.v < 10 ||
            _numberUnits.contains(nx) ||
            (w != null && 'mhfv'.contains(w.k) && !_weak.contains(nx)));
    // "Saath ya sattar": the second of two.
    final second =
        i > 1 &&
        first.v >= 10 &&
        const {'ya', 'या', 'or', 'او', 'ولا'}.contains(t[i - 1]) &&
        _numWord(t[i - 2]) != null;
    if (!ok && !second) return null;
  }
  if (first.k == 'm' &&
      !const {100, 1000, 100000, 1000000}.contains(first.v.round())) {
    return null;
  }
  if (first.k == 'm' && const {'k', 'grand'}.contains(t[i])) return null;
  if (first.and) return null;
  var total = 0.0, mod = 0.0;
  double? cur;
  var lastAdd = 1000000000, simple = true, isFirst = true;
  final digitsFirst = first.k == 'd';
  var j = i;
  loop:
  while (j < n) {
    final w = t[j];
    // "63 and a half".
    if (w == 'and' &&
        cur != null &&
        total == 0 &&
        cur % 100 != 0 &&
        j + 2 < n &&
        t[j + 1] == 'a' &&
        t[j + 2] == 'half') {
      final m = j + 3 < n ? _mul[t[j + 3]] : null;
      return m == null ? (j + 3, cur + .5) : (j + 4, _round2((cur + .5) * m));
    }
    if (w == 'and' && !isFirst && j + 1 < n && cur != null && cur % 100 == 0) {
      final nx = _numWord(t[j + 1]);
      if (nx != null && 'vd'.contains(nx.k) && nx.v < 100 && !simple) {
        j++;
        continue;
      }
      if (t[j + 1] == 'a' && j + 2 < n && t[j + 2] == 'half') {
        // "two and a half thousand", "a thousand and a half", "63 and a half".
        final m = j + 3 < n ? _mul[t[j + 3]] : null;
        if (total == 0 && m != null && m >= 100) {
          return (j + 4, _round2((cur + .5) * m));
        }
        return (
          j + 3,
          _round2(total + cur + (total > 0 && cur == 0 ? 500 : .5)),
        );
      }
      break;
    }
    final x = (w == 'a' || w == 'an') && isFirst ? first : _numWord(w);
    if (x == null) break;
    final v = x.v;
    switch (x.k) {
      case 'o':
        if (!isFirst) break loop;
        mod = v;
        final nx = j + 1 < n ? _numWord(t[j + 1]) : null;
        if (nx == null || !'vmd'.contains(nx.k)) return null;
        if (nx.k == 'm') cur = 1;
        j++;
        isFirst = false;
        simple = false;
        continue;
      case 'd':
        if (cur == null && mod == 0) {
          cur = v;
        } else if (cur == null) {
          cur = v + mod;
          mod = 0;
        } else if (!simple && cur == 0 && v < 1000) {
          cur = v;
        } else if (!simple && cur > 0 && cur % 100 == 0 && v < 100) {
          cur += v;
        } else {
          break loop;
        }
        lastAdd = v % 10 != 0 || v < 10 ? 1 : 10;
      case 'v':
        if (cur == null) {
          cur = v;
        } else if (x.and) {
          if ((cur < 10 && v >= 20 && v % 10 == 0) ||
              cur % 100 == 0 ||
              (cur >= 100 && cur % 100 < 10 && v >= 20)) {
            cur += v;
          } else {
            break loop;
          }
        } else if (cur == 0 && !simple) {
          cur = v;
        } else if (cur % 100 == 0 && !simple) {
          cur += v;
        } else if (total > 0 &&
            cur < 10 &&
            v >= 10 &&
            _en.containsKey(w) &&
            _en.containsKey(t[j - 1])) {
          // "eight thousand two fifty" is 8250.
          cur = cur * 100 + v;
        } else if (_en.containsKey(w) &&
            v < 10 &&
            cur % 10 == 0 &&
            cur % 100 >= 20 &&
            lastAdd == 10) {
          cur += v;
        } else if (_ar.containsKey(w) && v == 10 && cur % 100 < 10) {
          cur += 10;
        } else {
          break loop;
        }
        if (mod != 0) {
          cur += mod;
          mod = 0;
        }
        lastAdd = _en.containsKey(w) && v >= 20 && v % 10 == 0 ? 10 : 1;
      case 'f':
        if (cur != null) break loop;
        cur = v;
        final nx = j + 1 < n ? t[j + 1] : '';
        if (nx.isEmpty ||
            (_numWord(nx)?.k != 'm' && !_numberUnits.contains(nx))) {
          return null;
        }
        simple = false;
      case 'h':
        if (cur == null) {
          cur = v;
        } else if (v == 100 && !x.and && cur >= 3 && cur < 10) {
          // "خمس ميه", in two words.
          cur *= 100;
        } else if (x.and || cur == 0) {
          cur += v;
        } else {
          break loop;
        }
        simple = false;
        lastAdd = 1;
      case 'm':
        cur ??= 1;
        if (cur == 0) break loop;
        if (mod != 0) {
          cur += mod;
          mod = 0;
        }
        if (v == 100) {
          if (cur % 100 == 0 && cur >= 100) break loop;
          final hi = cur >= 100 ? cur - cur % 100 : 0.0;
          cur = x.and ? cur + 100 : hi + (cur - hi) * 100;
        } else if (x.and) {
          total += cur + v;
          cur = 0;
        } else {
          total += cur * v;
          cur = 0;
        }
        simple = false;
        lastAdd = 1;
      case 'r':
        if (x.and && cur != null) {
          // "ثلاثة آلاف ونص" is 3500.
          cur += total > 0 && cur == 0 || cur >= 1000 && cur % 1000 == 0
              ? v * 1000
              : v;
          j++;
          simple = false;
        }
        break loop;
    }
    j++;
    isFirst = false;
    if (j < n && const {'point', 'पॉइंट', 'فاصله', 'dot'}.contains(t[j])) {
      var p = '';
      var q = j + 1;
      while (q < n && p.length < 2) {
        final y = _numWord(t[q]);
        if (y == null ||
            !'vd'.contains(y.k) ||
            y.v != y.v.roundToDouble() ||
            y.v >= 100 ||
            (p.isNotEmpty && y.v >= 10)) {
          break;
        }
        p += '${y.v.round()}';
        q++;
      }
      if (p.isNotEmpty) {
        cur = cur! + double.parse('0.$p');
        j = q;
        simple = false;
        if (j < n && _mul.containsKey(t[j])) continue;
      }
      break;
    }
  }
  if (cur == null || j == i) return null;
  final val = total + cur;
  // Prices in two parts: "one fifty" is 150, "forty five fifty" 45.50.
  // "Not fifty, forty five" are two.
  if (simple &&
      !digitsFirst &&
      !(i > 0 && t[i - 1] == 'not') &&
      _en.containsKey(t[i]) &&
      j < n &&
      (_en[t[j]] ?? 0) >= 10 &&
      val >= 1) {
    var r = j + 1;
    var v = _en[t[j]]!;
    if (v >= 20 && v % 10 == 0 && r < n) {
      final u = _en[t[r]] ?? 0;
      if (u > 0 && u < 10) {
        v += u;
        r++;
      }
    }
    final after = r < n ? t[r] : '';
    if (!(v == 50 && val == 50) && after != 'hundred' && after != 'thousand') {
      return (r, _round2(val <= 9 ? val * 100 + v : val + v / 100));
    }
  }
  return val <= 0 ? null : (j, _round2(val));
}

// ---- names across scripts ---------------------------------------------------

final _outline = () {
  const hi = 'कखगघङचछजझञटठडढणतथदधनपफबभमयरलवशषसहळ';
  const hiTo = 'kkggnccjjnttddnttddnpfbbmyrlwssshl';
  const ar = 'بتثجحخدذرزسشصضطظغفقكلمنهوي';
  const arTo = 'btsjhkdzrzsssdtzgfkklmnhwy';
  return {
    for (var i = 0; i < hi.length; i++) hi[i]: hiTo[i],
    for (var i = 0; i < ar.length; i++) ar[i]: arTo[i],
  };
}();

/// The consonants of a name, the same for its Latin, Hindi and Arabic
/// spellings: "Rahul", "राहुल" and "راهول" are all "rhl".
String voiceOutline(String w) {
  final r = <String>[];
  for (var i = 0; i < w.length; i++) {
    final c = w[i];
    final o = c.codeUnitAt(0);
    if (o >= 97 && o <= 122) {
      final prev = i > 0 ? w[i - 1] : '';
      if ('aeiou'.contains(c)) {
        if (i == 0) r.add('a');
      } else if (c == 'h') {
        if (prev == 'p') {
          r.last = 'f';
        } else if (i != w.length - 1 && (i == 0 || 'aeiou'.contains(prev))) {
          r.add('h');
        }
      } else if (c == 'x') {
        r.add('ks');
      } else if (c == 'y') {
        if (i == 0) r.add('y');
      } else {
        r.add(const {'p': 'b', 'q': 'k', 'v': 'w', 'c': 'k'}[c] ?? c);
      }
    } else if (_outline.containsKey(c)) {
      var x = _outline[c]!;
      if (x == 'p') x = 'b';
      if (x == 'c') x = 'k';
      if (i > 0 && (c == 'ي' || c == 'و' || c == 'य')) x = '';
      if (c == 'ه' && i == w.length - 1) x = '';
      if (x.isNotEmpty) r.add(x);
    } else if (i == 0) {
      r.add('a');
    }
  }
  final s = r.join();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i == 0 || s[i] != s[i - 1]) b.write(s[i]);
  }
  return b.toString();
}

// ---- how names sound ---------------------------------------------------------

const _soundOf = {
  'क': 'k', 'ख': 'k', 'ग': 'g', 'घ': 'g', 'ङ': 'n', 'च': 'c', 'छ': 'c', //
  'ज': 'j', 'झ': 'j', 'ञ': 'n', 'ट': 't', 'ठ': 't', 'ड': 'd', 'ढ': 'd',
  'ण': 'n', 'त': 't', 'थ': 't', 'द': 'd', 'ध': 'd', 'न': 'n', 'प': 'p',
  'फ': 'f', 'ब': 'b', 'भ': 'b', 'म': 'm', 'य': 'i', 'र': 'r', 'ल': 'l',
  'व': 'v', 'श': 's', 'ष': 's', 'स': 's', 'ळ': 'l', 'ं': 'n', 'ा': 'a',
  'ि': 'i', 'ी': 'i', 'े': 'i', 'ै': 'i', 'ु': 'u', 'ू': 'u', 'ो': 'u',
  'ौ': 'u', 'ॉ': 'u', 'ॅ': 'i', 'अ': 'a', 'आ': 'a', 'इ': 'i', 'ई': 'i',
  'ए': 'i', 'ऐ': 'i', 'उ': 'u', 'ऊ': 'u', 'ओ': 'u', 'औ': 'u', 'ऑ': 'u',
  'ب': 'b', 'ت': 't', 'ث': 's', 'ج': 'j', 'ح': 'h', 'خ': 'k', 'د': 'd',
  'ذ': 'z', 'ر': 'r', 'ز': 'z', 'س': 's', 'ش': 's', 'ص': 's', 'ض': 'd',
  'ط': 't', 'ظ': 'z', 'غ': 'g', 'ف': 'f', 'ق': 'k', 'ك': 'k', 'ل': 'l',
  'م': 'm', 'ن': 'n', 'و': 'u', 'ي': 'i', 'ا': 'a', 'b': 'b', 'd': 'd',
  'f': 'f', 'g': 'g', 'j': 'j', 'k': 'k', 'l': 'l', 'm': 'm', 'n': 'n',
  'p': 'p', 'q': 'k', 'r': 'r', 's': 's', 't': 't', 'v': 'v', 'w': 'v',
  'x': 'ks', 'z': 'z', 'a': 'a', 'e': 'i', 'i': 'i', 'o': 'u', 'u': 'u',
  'y': 'i',
};

/// How [w] sounds, in a few letters that are the same for every script.
String voiceSound(String w) {
  final b = StringBuffer();
  var last = '';
  for (var i = 0; i < w.length; i++) {
    final next = i + 1 < w.length ? w[i + 1] : '';
    final x = w[i] == 'c'
        ? (next == 'h' ? 'c' : ('eiy'.contains(next) && next != '' ? 's' : 'k'))
        : w[i] == 'p' && next == 'h'
        ? 'f'
        : _soundOf[w[i]] ?? '';
    if (x.isEmpty || x == last) continue;
    b.write(x);
    last = x;
  }
  return b.toString();
}

bool _isVowel(String c) => c == 'a' || c == 'i' || c == 'u';
const _nearSounds = ['bpfv', 'dtz', 'kg', 'zjsc', 'gj', 'lr', 'mn'];

/// How differently two sounds of [voiceSound] go, for each consonant: 0 the
/// same, about .3 one consonant misheard for a like one.
double voiceSoundGap(String a, String b) {
  double drop(String c) => _isVowel(c) ? .3 : .9;
  double swap(String x, String y) => x == y
      ? 0
      : _isVowel(x) != _isVowel(y)
      ? 1.2
      : _isVowel(x)
      ? .4
      : _nearSounds.any((g) => g.contains(x) && g.contains(y))
      ? .5
      : 1;
  var p = [0.0];
  for (var j = 0; j < b.length; j++) {
    p.add(p.last + drop(b[j]));
  }
  for (var i = 0; i < a.length; i++) {
    final q = [p.first + drop(a[i])];
    for (var j = 0; j < b.length; j++) {
      q.add(
        math.min(
          p[j] + swap(a[i], b[j]),
          math.min(p[j + 1] + drop(a[i]), q[j] + drop(b[j])),
        ),
      );
    }
    p = q;
  }
  return p.last / math.max(1, math.max(_solid(a), _solid(b)));
}

int _solid(String s) => s.split('').where((c) => !_isVowel(c)).length;

/// The one of [names] that [heard] sounds like, or null when none is near or
/// two are as near. Hindi and Arabic letters are only a recogniser's way of
/// writing a name, so they may be further off than Latin ones.
String? voiceSoundsLike(
  String heard,
  Iterable<String> names, {
  double? within,
}) {
  final k = voiceKey(heard).replaceAll(' ', '');
  if (k.length < 3) return null;
  final s = voiceSound(k), n = _solid(s);
  if (n < 2) return null;
  // "Swiggy" is heard as "Wiggie": an s before a consonant is easily lost.
  if (s.length > 3 && !_isVowel(s[0])) {
    for (final name in names) {
      if (voiceSound(voiceKey(name).replaceAll(' ', '')) == 's$s') return name;
    }
  }
  if (within != null && n < 3) return null;
  final most =
      within ??
      (k.codeUnits.any((o) => o > 0x300)
          ? (n > 2 ? .31 : .16)
          : (n > 2 ? .16 : .1));
  String? best;
  var gap = most + .001, second = 9.0;
  for (final name in names) {
    final o = _soundCache[name] ??= voiceSound(
      voiceKey(name).replaceAll(' ', ''),
    );
    if ((o.length - s.length).abs() > 3 || _solid(o) < 2) continue;
    final g = voiceSoundGap(s, o);
    if (g < gap) {
      if (best != null) second = gap;
      (best, gap) = (name, g);
    } else if (g < second) {
      second = g;
    }
  }
  return best != null && second - gap > .02 ? best : null;
}

final _soundCache = <String, String>{};

/// Letters to change to make [a] into [b]; 3 when it is more than that.
int voiceEdits(String a, String b) => _edits(a, b);
int _edits(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 3;
  var p = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final q = List.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      q[j] = math.min(
        math.min(p[j] + 1, q[j - 1] + 1),
        p[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      );
    }
    p = q;
  }
  return p.last;
}

// ---- phrases ----------------------------------------------------------------

/// What a unit can be. The first of [_order] that fits is its class.
enum VoiceUnitKind {
  number,
  last4,
  currency,
  person,
  account,
  card,
  goal,
  shop,
  cardName,
  bank,
  cardWord,
  cash,
  accountKind,
  accountWord,
  thing,
  categoryName,
  period,
  day,
  weekday,
  month,
  screen,
  ordinal,

  /// A shop name that is also an everyday word.
  maybeShop,
  word,
}

/// What a phrase can be, with the value of each.
typedef VoiceHit = Map<VoiceUnitKind, Object>;

/// One word or phrase of the sentence.
class VoiceUnit {
  VoiceUnit(this.text, this.can, this.start, this.end)
    : kind = _kindOf(text, can);
  final String text;

  /// Everything it can be, with the value of each: a number, an ISO code, a
  /// person's name, a category id.
  final Map<VoiceUnitKind, Object> can;
  final int start, end;
  final VoiceUnitKind kind;
  bool has(VoiceUnitKind k) => can.containsKey(k);
  String? str(VoiceUnitKind k) => can[k] as String?;
  double? get number => can[VoiceUnitKind.number] as double?;

  static VoiceUnitKind _kindOf(String text, VoiceHit can) {
    if (can.isEmpty) return VoiceUnitKind.word;
    for (final k in VoiceUnitKind.values) {
      if (can.containsKey(k)) {
        return k == VoiceUnitKind.shop && _ambiguous.contains(text)
            ? VoiceUnitKind.maybeShop
            : k;
      }
    }
    return VoiceUnitKind.word;
  }

  @override
  String toString() => '$text:${kind.name}';
}

final _ambiguous = vxAmbiguousShops.split('|').map(voiceKey).toSet();
final _dirhamHeard = vxDirhamHeard.map(voiceKey).toSet();
final _rupeeHeard = vxRupeeHeard.map(voiceKey).toSet();

/// "durans", "deerham", "durrams": what is left of "dirhams" in one word.
final _dirhamLike = RegExp(r'^d(rh?|h)[mn][sz]?$');

/// "तिरह", "डरहम", "दुरम", "دلها" after a number: dirhams, one sound off.
bool _dirhamSound(String p) {
  if (_common.contains(p) || _cueWords.contains(p) || p.length < 3) {
    return false;
  }
  final o = voiceOutline(p).replaceAll('t', 'd').replaceAll('l', 'r');
  return o.length > 1 &&
      o[0] == 'd' &&
      (o == 'drh' || o == 'dhm' || o.length > 2 && _edits(o, 'drhm') <= 1);
}

/// The currency a word straight after a number stands for when it was
/// misheard.
String? _heardCurrency(String p) => _table.containsKey(p)
    ? null
    : _dirhamHeard.contains(p) ||
          !p.contains(' ') && p.endsWith('रहम') ||
          const {'वीर हम', 'तिर हम', 'बीर हम', 'गिरह', 'دولها'}.contains(p) ||
          !p.contains(' ') &&
              p.length >= 4 &&
              _dirhamLike.hasMatch(voiceOutline(p)) ||
          !p.contains(' ') && _nonLatin(p) && _dirhamSound(p)
    ? 'AED'
    : _rupeeHeard.contains(p) || p.startsWith('rupee') && !p.contains(' ')
    ? 'INR'
    : null;

/// First names people have, to tell a person nobody told us about.
final _firstNames = {for (final n in vxFirstNames.split(' ')) voiceKey(n)};

/// Whether [word] is a first name and nothing more common.
bool voiceFirstName(String word) =>
    _firstNames.contains(word) &&
    !_cueWords.contains(word) &&
    !_table.containsKey(word);

/// Phrases and what they can be.
typedef VoiceTable = Map<String, VoiceHit>;
void _put(VoiceTable t, String phrase, VoiceUnitKind k, Object v) {
  final key = voiceKey(phrase);
  if (key.isNotEmpty) (t[key] ??= {}).putIfAbsent(k, () => v);
}

/// Shop name to category.
final voiceShopCategory = {
  for (final r in vxShops) r.split('|')[0]: r.split('|')[1],
};

final VoiceTable _table = () {
  final t = <String, VoiceHit>{};
  void lists(Map<String, String> m, VoiceUnitKind k) {
    for (final e in m.entries) {
      for (final w in e.value.split('|')) {
        _put(t, w, k, e.key);
      }
    }
  }

  void nums(Map<String, num> m, VoiceUnitKind k) {
    for (final e in m.entries) {
      _put(t, e.key, k, e.value.toInt());
    }
  }

  for (final r in vxShops) {
    final p = r.split('|');
    _put(t, p[0], VoiceUnitKind.shop, p[0]);
    for (final a in p[2].split(',')) {
      _put(t, a, VoiceUnitKind.shop, p[0]);
    }
  }
  lists(vxThings, VoiceUnitKind.thing);
  lists(vxCategoryNames, VoiceUnitKind.categoryName);
  lists(vxCurrency, VoiceUnitKind.currency);
  lists(vxBanks, VoiceUnitKind.bank);
  lists(vxCardNames, VoiceUnitKind.cardName);
  lists(vxAccountKinds, VoiceUnitKind.accountKind);
  lists(vxPeriods, VoiceUnitKind.period);
  lists(vxScreens, VoiceUnitKind.screen);
  lists({'1': vxCardWords}, VoiceUnitKind.cardWord);
  lists({'1': vxCash}, VoiceUnitKind.cash);
  lists({'1': vxAccountWords}, VoiceUnitKind.accountWord);
  nums(vxDays, VoiceUnitKind.day);
  nums(vxWeekdays, VoiceUnitKind.weekday);
  nums(vxMonths, VoiceUnitKind.month);
  return t;
}();

/// Shops written in Hindi or Arabic letters, by their outline.
final _shopOutline = {
  for (final n in voiceShopCategory.keys)
    if (voiceTokens(n).length == 1 && voiceOutline(voiceKey(n)).length >= 4)
      voiceOutline(voiceKey(n)): n,
};

/// Long one-word shop and bank names, for one letter heard wrong.
final _longNames = [
  for (final e in _table.entries)
    if (!e.key.contains(' ') &&
        e.key.length >= 6 &&
        e.key.codeUnitAt(0) < 128 &&
        !_ambiguous.contains(e.key) &&
        (e.value.containsKey(VoiceUnitKind.shop) ||
            e.value.containsKey(VoiceUnitKind.bank)))
      e.key,
];

/// Words of the cue lists and other everyday words: never bent into a name.
final Map<String, List<String>> _cueTable = () {
  final t = <String, List<String>>{};
  for (final e in vxCues.entries) {
    for (final w in e.value.split('|')) {
      final l = t[voiceKey(w)] ??= [];
      if (!l.contains(e.key)) l.add(e.key);
    }
  }
  return t;
}();
final int _maxCue = _cueTable.keys.fold(
  0,
  (a, k) => math.max(a, k.split(' ').length),
);
final _cueWords = {for (final k in _cueTable.keys) ...k.split(' ')};
final _maxPhrase = _table.keys.fold(
  0,
  (a, k) => math.max(a, k.split(' ').length),
);
final _common =
    'اللي الي على علا الى لي له لك قال كل سعر सारा सारे सर अलग और का के की को '
            'में से पर ने लिए इस उस एक दो है हैं था थे थी मैं मेरा मेरे मेरी '
            'हम तो भी ही कर करो किया दिया दी लिया कितना कितने क्या वापस खर्च '
            'ولا او الا ال هل شو كم من في مع عن اعطي امس يوم انا ما لا هو هي '
            'फार्मेसी अलू आलू पूरे पूरा पूरी पोता पोते पोती बेटा बेटे बेटी पति पिता माता भाई '
            'برا بره شعر شعري شعره شعرها عليي هذا هذي هذه كان بعد قبل عند عندي اليوم حق وش ايش بس يا'
        .split(' ')
        .map(voiceKey)
        .toSet();
final _letters = {
  for (final e in vxLetters.entries)
    for (final w in e.value.split('|')) voiceKey(w): e.key,
};

const _everyday = {
  'delivery', 'emirate', 'emirates', 'apples', 'spleet', 'choice', 'notion', //
  'splits', 'claim', 'closed', 'boost', 'starts', 'nation', 'viral',
};

/// Words that end a shop's name, and what is sold there.
const voicePlaceEnds = <String, String?>{
  'restaurant': 'dining', 'cafeteria': 'dining', 'cafe': 'dining', //
  'bakery': 'dining', 'kitchen': 'dining', 'grill': 'dining',
  'sweets': 'dining', 'bistro': 'dining', 'dhaba': 'dining',
  'supermarket': 'groceries', 'hypermarket': 'groceries',
  'grocery': 'groceries', 'mart': 'groceries', 'textiles': 'shopping',
  'textile': 'shopping', 'electronics': 'shopping', 'jewellers': 'shopping',
  'jewellery': 'shopping', 'boutique': 'shopping', 'flowers': 'shopping',
  'florist': 'shopping', 'fashion': 'shopping', 'tailors': null,
  'tailor': null, 'stores': null, 'store': null, 'trading': null,
  'pharmacy': 'health', 'clinic': 'health', 'hospital': 'health',
  'dental': 'health', 'salon': null, 'laundry': null, 'garage': 'transport',
  'motors': 'transport', 'bookshop': 'education', 'opticals': 'health',
  'स्टोर': null, 'रेस्टोरेंट': 'dining', 'ढाबा': 'dining',
  'मेडिकल': 'health', 'मार्ट': 'groceries',
};

/// The person's own names, ready for [voiceUnits].
class VoiceNames {
  VoiceNames(VoiceContext ctx) {
    for (final p in ctx.people) {
      final t = voiceTokens(p);
      if (t.isEmpty) continue;
      _put(table, p, VoiceUnitKind.person, p);
      // "Omar's share", the mark dropped.
      if (!_nonLatin(t.last) && !t.last.endsWith('s') && t.last.length > 1) {
        _put(table, '${p}s', VoiceUnitKind.person, p);
      }
      if (t.length > 1) {
        _put(table, t.first, VoiceUnitKind.person, p);
        initials.putIfAbsent(t.map((w) => w[0]).join(), () => p);
      }
      final o = voiceOutline(t.first);
      if (o.length >= 2) outlines.putIfAbsent(o, () => p);
      if (t.first.length >= 5) long.add(t.first);
      if ((t.first.length == 2 || t.first.length == 3) &&
          !RegExp('[aeiou]').hasMatch(t.first)) {
        initials[t.first] = p;
      }
    }
    for (final g in ctx.goals) {
      _put(table, g, VoiceUnitKind.goal, g);
      final w = voiceTokens(g)
          .where(
            (x) => !const {'trip', 'fund', 'goal', 'the', 'new'}.contains(x),
          )
          .join(' ');
      if (w.isNotEmpty) _put(table, w, VoiceUnitKind.goal, g);
    }
    for (final m in ctx.merchants) {
      if (voiceKey(m).length >= 3) _put(table, m, VoiceUnitKind.shop, m);
    }
    for (final n in [
      for (final a in ctx.accounts) voiceKey(a.name),
      for (final c in ctx.cards) voiceKey(c.issuer),
    ]) {
      for (final e in _initials.entries) {
        final full = voiceKey(e.value);
        if (n.split(' ').contains(e.key) || n.contains(full)) banks.add(full);
      }
    }
    for (final a in ctx.accounts) {
      final k = voiceKey(a.name);
      if (k.split(' ').contains('wio')) hasWio = true;
      if (_table[k]?.containsKey(VoiceUnitKind.cash) ?? false) continue;
      if (_table[k]?.containsKey(VoiceUnitKind.bank) ?? false) continue;
      _put(table, a.name, VoiceUnitKind.account, a.id);
    }
    for (final VoiceCardOption c in ctx.cards) {
      if (c.nickname != null) {
        _put(table, c.nickname!, VoiceUnitKind.card, c.id);
      }
      final issuer = voiceKey(c.issuer), name = voiceKey(c.name);
      cards.add(name);
      if (issuer.isNotEmpty && !_table.containsKey(issuer)) {
        _put(table, issuer, VoiceUnitKind.bank, c.issuer);
      }
      if (!name.contains(' ') && name.length > 4 && !_nonLatin(name)) {
        cardOutlines[voiceOutline(name)] = name;
      }
      if (name.isNotEmpty && !_table.containsKey(name)) {
        _put(table, name, VoiceUnitKind.cardName, name);
      }
    }
    for (final e in ctx.categories.entries) {
      if (!_table.containsKey(voiceKey(e.value))) {
        _put(table, e.value, VoiceUnitKind.categoryName, e.key);
      }
    }
    maxPhrase = table.keys.fold(
      _maxPhrase,
      (a, k) => math.max(a, k.split(' ').length),
    );
  }
  final VoiceTable table = {};
  final outlines = <String, String>{};
  final cards = <String>{};
  final initials = <String, String>{}, cardOutlines = <String, String>{};
  final long = <String>[];
  late final int maxPhrase;

  /// The own banks, of cards and accounts.
  final banks = <String>{};

  /// Whether one of the accounts is with Wio, often misheard.
  bool hasWio = false;
}

bool _nonLatin(String t) => t.codeUnitAt(0) > 0x300;
bool _isArabic(String t) =>
    t.codeUnitAt(0) >= 0x600 && t.codeUnitAt(0) <= 0x6FF;
const _arPrefixes = [
  'وبال',
  'بال',
  'وال',
  'فال',
  'لل',
  'ال',
  'ب',
  'ل',
  'و',
  'ك',
];
const _prefixable = {
  VoiceUnitKind.shop,
  VoiceUnitKind.thing,
  VoiceUnitKind.bank,
  VoiceUnitKind.cardWord,
  VoiceUnitKind.accountWord,
  VoiceUnitKind.cash,
  VoiceUnitKind.accountKind,
  VoiceUnitKind.screen,
  VoiceUnitKind.cardName,
  VoiceUnitKind.currency,
  VoiceUnitKind.person,
  VoiceUnitKind.goal,
  VoiceUnitKind.account,
};

(int, VoiceHit)? _phraseAt(List<String> t, int i, VoiceNames names) {
  VoiceHit look(String k, {bool prefixed = false}) => {
    for (final src in [names.table[k], _table[k]])
      if (src != null)
        for (final e in src.entries)
          if (!prefixed || _prefixable.contains(e.key)) e.key: e.value,
  };

  final most = math.min(names.maxPhrase, t.length - i);
  for (var n = most; n > 0; n--) {
    final h = look(t.sublist(i, i + n).join(' '));
    if (h.isNotEmpty) return (i + n, h);
  }
  final w = t[i];
  if (_isArabic(w) && !_common.contains(w) && !_cueTable.containsKey(w)) {
    for (final p in _arPrefixes) {
      if (!w.startsWith(p) || w.length - p.length < 2) continue;
      final cut = w.substring(p.length);
      for (var n = most; n > 0; n--) {
        final tail = t.sublist(i + 1, i + n).map((x) => ' $x').join();
        for (final b in [cut, 'ال$cut']) {
          final h = look('$b$tail', prefixed: true);
          if (h.isNotEmpty) return (i + n, h);
        }
      }
    }
  }
  return null;
}

(int, String)? _personAt(List<String> t, int i, VoiceNames names) {
  var s = '';
  for (var j = i; j < t.length && j - i < 3; j++) {
    final l =
        _letters[t[j]] ??
        (j == i && t[j].length > 2 && t[j].startsWith('و')
            ? _letters[t[j].substring(1)]
            : null);
    if (l == null) break;
    s += l;
    if (s.length < 2) continue;
    for (final e in names.initials.entries) {
      // Arabic has no "p": "كي بي" is KP too.
      if (e.key == s || e.key.replaceAll('p', 'b') == s)
        return (j + 1, e.value);
    }
  }
  final w = t[i];
  if (_nonLatin(w)) {
    // "केपी", "كيبي": the letters written as one word.
    for (var k = 1; k < w.length; k++) {
      final a = _letters[w.substring(0, k)], b = _letters[w.substring(k)];
      final p = a == null || b == null ? null : names.initials['$a$b'];
      if (p != null) return (i + 1, p);
    }
    for (final c in [
      w,
      if ('وبل'.contains(w[0]) && w.length > 3) w.substring(1),
    ]) {
      if (c.length < 2) continue;
      if (_common.contains(c)) {
        // "सारा" is Sara when it is somebody: "सारा के साथ", "सारा ने".
        final next = i + 1 < t.length ? t[i + 1] : '';
        final next2 = i + 2 < t.length ? t[i + 2] : '';
        if (!const {'ने', 'को'}.contains(next) &&
            !(next == 'के' && next2 == 'साथ')) {
          continue;
        }
      } else if (_cueTable.containsKey(c) || _table.containsKey(c)) {
        continue;
      }
      final o = voiceOutline(c);
      final p = o.length >= 2 ? names.outlines[o] : null;
      if (p != null && (o.length > 2 || _sameVowels(c, voiceKey(p)))) {
        return (i + 1, p);
      }
    }
  }
  return null;
}

final _vowelMarks = RegExp('[\u0905-\u0914\u093E-\u094C]');
final _latinVowels = RegExp('[aeiou]+');

/// Two consonants are little to go by ("भर" is not "Priya"): the vowels have
/// to fit too.
bool _sameVowels(String c, String name) {
  final first = name.split(' ').first;
  if (_isArabic(c)) {
    return 'aeiouy'.contains(first[first.length - 1]) ==
        'ايوه'.contains(c[c.length - 1]);
  }
  return _vowelMarks.allMatches(c).length ==
      _latinVowels.allMatches(first).length;
}

final _mashreqLike = RegExp(r'^m[aeu]sh.*(k|q|ke|ck)$');

/// One letter heard wrong in a long name ("carrefoor", "mashrek").
String? _nearName(String w, VoiceNames names) {
  if (w.length < 5 ||
      _nonLatin(w) ||
      _cueWords.contains(w) ||
      _everyday.contains(w)) {
    return null;
  }
  for (final p in names.long) {
    if (p[0] == w[0] && _edits(p, w) <= 1) return p;
  }
  if (w.length < 6) return null;
  // "Mashwork", "meshwake": Mashreq.
  if (_mashreqLike.hasMatch(w) &&
      _edits(voiceOutline(w), voiceOutline('mashreq')) <= 1) {
    return 'mashreq';
  }
  for (final n in _longNames) {
    if (n[0] == w[0] && _edits(n, w) <= 1) return n;
  }
  return null;
}

/// "بخمسين" (for fifty), "الخمسين" (the fifty), "وثلاثين" (and thirty): the
/// number inside, when the word is nothing else.
(int, double)? _joinedNumber(List<String> t, int i, bool known) {
  final w = t[i];
  if (known || !_isArabic(w) || _common.contains(w)) return null;
  for (final p in const ['بال', 'وب', 'وال', 'ال', 'ب', 'ل', 'و', 'ف']) {
    if (!w.startsWith(p) || w.length - p.length < 2) continue;
    final cut = [w.substring(p.length), ...t.skip(i + 1)];
    if (_numWord(cut.first)?.and ?? true) continue;
    // A bare "بست" is six only beside a unit; a price said alone is a price.
    final x =
        voiceNumberAt(cut, 0) ??
        (p.startsWith('ب') || p == 'وب' ? (1, _numWord(cut.first)!.v) : null);
    if (x != null) return (i + x.$1, x.$2);
  }
  return null;
}

/// A shop's name heard as two or three words: "जो मैटो" is Zomato, "kara
/// for" Carrefour.
(int, String)? _splitShop(List<String> t, int i) {
  for (var n = 3; n > 1; n--) {
    if (i + n > t.length) continue;
    final w = t.sublist(i, i + n);
    if (w.any((x) => x.length < 2) ||
        w.any((x) => _nonLatin(x) != _nonLatin(w.first))) {
      continue;
    }
    // Everyday words side by side are only themselves.
    if (w.every((x) => _common.contains(x) || _cueWords.contains(x))) continue;
    final j = w.join();
    if (j.length < (_nonLatin(j) ? 5 : 7)) continue;
    final hit = _table[j]?[VoiceUnitKind.shop];
    if (hit is String) return (i + n, hit);
  }
  return null;
}

/// The initials of banks, by the name the lexicon gives them.
final _initials = {
  for (final e in _table.entries)
    if (e.value[VoiceUnitKind.bank] != null &&
        RegExp(r'^[a-z]{3,5}$').hasMatch(e.key) &&
        (RegExp(r'^[^aeiou]+$').hasMatch(e.key) ||
            const {'adcb', 'icici', 'adib', 'enbd', 'sbi'}.contains(e.key)))
      e.key: e.value[VoiceUnitKind.bank]! as String,
};

/// "एचजीएफसी", "s p i": an own bank's initials with one letter heard wrong.
(int, String)? _spelledBank(List<String> t, int i, VoiceNames names) {
  String? letters;
  var end = i + 1;
  final w = t[i];
  if (_nonLatin(w)) {
    letters = _spelled(w);
  } else {
    var k = i;
    while (k < t.length &&
        t[k].length == 1 &&
        !_nonLatin(t[k]) &&
        !_digits(t[k])) {
      k++;
    }
    if (k - i > 2) {
      letters = t.sublist(i, k).join();
      end = k;
    }
  }
  if (letters == null || letters.length < 3 || _table.containsKey(letters)) {
    return null;
  }
  String? hit;
  for (final e in _initials.entries) {
    if (!names.banks.contains(voiceKey(e.value)) ||
        _edits(e.key, letters) != 1) {
      continue;
    }
    if (e.key.length != letters.length && e.key.length < 4) continue;
    if (e.key.length == 3) {
      final x = [
        for (var k = 0; k < 3; k++)
          if (e.key[k] != letters[k]) '${e.key[k]}${letters[k]}',
      ].single;
      if (!const [
        'bcdegptv',
        'mn',
        'sfx',
        'ajk',
      ].any((g) => g.contains(x[0]) && g.contains(x[1]))) {
        continue;
      }
    }
    if (hit != null && hit != e.value) return null;
    hit = e.value;
  }
  return hit == null ? null : (end, hit);
}

/// English letters as Hindi and Arabic write their names.
final _letterNames = () {
  const names =
      'a:ए,ऐ,ايه b:बी,بي c:सी,سي d:डी,دي e:ई,اي f:एफ,اف g:जी,جي h:एच,हेच,اتش '
      'i:आई,اي j:जे,جيه k:के,كي,كيه l:एल,ال m:एम,ام n:एन,ان o:ओ,او p:पी q:क्यू '
      'r:आर,ار s:एस,اس t:टी,تي u:यू,يو v:वी,في x:एक्स,اكس y:वाई,واي z:जेड,زد';
  return {
    for (final e in names.split(' '))
      for (final w in e.substring(2).split(',')) voiceKey(w): e[0],
  };
}();

/// The letters a Hindi or Arabic word spells out, or null: "केएफसी" is kfc.
String? _spelled(String w) {
  if (w.isEmpty) return '';
  for (var k = math.min(4, w.length); k > 0; k--) {
    final l = _letterNames[w.substring(0, k)];
    if (l == null) continue;
    final rest = _spelled(w.substring(k));
    if (rest != null) return '$l$rest';
  }
  return null;
}

/// [spelled] for the readings of one sentence.
String? voiceSpelled(String w) => _nonLatin(w) ? _spelled(w) : null;

/// Russian and Greek letters some recognisers mix in, written in Latin, and
/// no other stray script: such letters never reach the ledger.
String voicePlainScript(String t) {
  if (!t.codeUnits.any(_stray)) return t;
  final b = StringBuffer();
  for (final c in t.split('')) {
    final x = _strayMap[c.toLowerCase()];
    if (x != null) {
      b.write(x);
    } else if (!_stray(c.codeUnitAt(0))) {
      b.write(c);
    }
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _stray(int o) =>
    o >= 0x370 && o <= 0x52F ||
    o >= 0x980 && o <= 0x1FFF ||
    o >= 0x2E80 && o <= 0xD7FF;
final _strayMap = () {
  const ru = 'абвгдежзийклмнопрстуфхцчшщъыьэюя';
  const to =
      'a b v g d e zh z i y k l m n o p r s t u f h ts ch sh sh _ y _ e yu ya';
  final l = to.split(' ');
  return {
    for (var i = 0; i < ru.length; i++) ru[i]: l[i] == '_' ? '' : l[i],
    'ё': 'yo', 'і': 'i', 'є': 'e', 'ї': 'i', //
  };
}();

/// How near [name] comes to sounding like some part of [reading], 0 the same.
double voiceSoundWithin(String name, String reading) {
  final a = voiceSound(voiceKey(name).replaceAll(' ', ''));
  final b = voiceSound(voiceTokens(reading).join());
  if (a.isEmpty || b.isEmpty) return 9;
  var best = 9.0;
  for (var i = 0; i < b.length; i++) {
    for (var n = math.max(1, a.length - 1); n <= a.length + 1; n++) {
      if (i + n > b.length) break;
      best = math.min(best, voiceSoundGap(a, b.substring(i, i + n)));
    }
  }
  return best;
}

/// [tokens] as units, longest known phrase first.
List<VoiceUnit> voiceUnits(List<String> t, VoiceNames names) {
  final out = <VoiceUnit>[];
  final n = t.length;
  var i = 0;
  void add(int end, VoiceHit can) {
    out.add(VoiceUnit(t.sublist(i, end).join(' '), can, i, end));
    i = end;
  }

  while (i < n) {
    var hit = _phraseAt(t, i, names);
    // "off noon, one thirty nine": the "one" belongs to the price.
    if (hit != null &&
        hit.$1 - i == 2 &&
        hit.$1 < n &&
        t[i + 1] == 'one' &&
        (_en[t[hit.$1]] ?? 0) >= 10) {
      hit = _phraseAt([t[i]], 0, names);
      if (hit != null) hit = (i + 1, hit.$2);
    }
    final num = voiceNumberAt(t, i) ?? _joinedNumber(t, i, hit != null);
    if (num != null &&
        (hit == null ||
            !(hit.$1 > num.$1 ||
                (hit.$1 == num.$1 &&
                    (hit.$2.containsKey(VoiceUnitKind.shop) ||
                        hit.$2.containsKey(VoiceUnitKind.card)))))) {
      final v = num.$2;
      final prev = out.lastOrNull;
      final next = num.$1 < n ? t[num.$1] : '';
      final nextCard =
          _table[next]?.containsKey(VoiceUnitKind.cardWord) ?? false;
      VoiceHit can = {VoiceUnitKind.number: v};
      final own = names.cards.contains('${v.round()}');
      if ((v == 365 || own) &&
          (nextCard ||
              (prev?.has(VoiceUnitKind.bank) ?? false) ||
              own &&
                  (const {'the', 'my'}.contains(prev?.text) ||
                      const {
                        'bill', 'wala', 'wale', 'ka', 'ke', 'ki', 'का', //
                        'के', 'की', 'वाले', 'वाला', 'one', 'statement',
                      }.contains(next)))) {
        can = {VoiceUnitKind.cardName: '${v.round()}'};
      } else if (v >= 1000 && v <= 9999 && v == v.roundToDouble()) {
        final before = out.reversed.take(2).map((u) => u.text).toList();
        const ends = {
          'ending', 'ends', 'last', 'khatam', 'digits', 'xx', 'end', //
          'اخره', 'اخرها', 'تنتهي', 'ينتهي', 'रुकने',
        };
        const link = {'in', 'with', 'four', 'ب', 'digits'};
        if ((before.isNotEmpty && ends.contains(before[0])) ||
            (before.length > 1 &&
                link.contains(before[0]) &&
                ends.contains(before[1])) ||
            nextCard) {
          can = {VoiceUnitKind.last4: '${v.round()}'};
        }
      }
      add(num.$1, can);
      if (can.containsKey(VoiceUnitKind.number)) {
        // "AED" as it was misheard, straight after a number.
        for (var k = 3; k > 0; k--) {
          if (i + k > n) continue;
          final p = t.sublist(i, i + k).join(' ');
          final cur = _heardCurrency(p);
          if (cur == null) continue;
          if (p == 'ad' && i + k < n && t[i + k] == 'cb') continue;
          if (p == 'd' && i + k < n && t[i + k].length == 1) continue;
          add(i + k, {VoiceUnitKind.currency: cur});
          break;
        }
      }
      continue;
    }
    final per = _personAt(t, i, names);
    if (per != null &&
        !(hit != null &&
            (hit.$1 > per.$1 ||
                hit.$2.containsKey(VoiceUnitKind.person) ||
                _isArabic(t[i]) && hit.$2.containsKey(VoiceUnitKind.shop)))) {
      add(per.$1, {VoiceUnitKind.person: per.$2});
      continue;
    }
    // "Al Meera" is a shop, whoever Meera is.
    if (hit != null &&
        t[i] == 'al' &&
        hit.$2.length == 1 &&
        hit.$2.containsKey(VoiceUnitKind.person)) {
      hit = null;
    }
    // "Deepak Textiles", "Al Madina Cafeteria": the whole of it is the shop.
    if (hit != null &&
        hit.$1 < n &&
        voicePlaceEnds.containsKey(t[hit.$1]) &&
        (hit.$2.containsKey(VoiceUnitKind.person) ||
            hit.$2.containsKey(VoiceUnitKind.shop))) {
      final name = t.sublist(i, hit.$1 + 1).join(' ');
      add(hit.$1 + 1, {VoiceUnitKind.shop: voiceTitle(name)});
      continue;
    }
    if (hit != null) {
      add(hit.$1, hit.$2);
      continue;
    }
    final split = _splitShop(t, i);
    if (split != null) {
      add(split.$1, {VoiceUnitKind.shop: split.$2});
      continue;
    }
    final bank = _spelledBank(t, i, names);
    if (bank != null) {
      add(bank.$1, {VoiceUnitKind.bank: bank.$2});
      continue;
    }
    final w = t[i];
    if (_digits(w) == false && w.codeUnitAt(0) >= 48 && w.codeUnitAt(0) <= 57) {
      add(i + 1, {
        VoiceUnitKind.ordinal: int.parse(w.replaceAll(RegExp('[a-z]'), '')),
      });
      continue;
    }
    if (_nonLatin(w) && !_common.contains(w) && !_cueWords.contains(w)) {
      final card = names.cardOutlines[voiceOutline(w)];
      if (card != null) {
        add(i + 1, {VoiceUnitKind.cardName: card});
        continue;
      }
      final shop = _shopOutline[voiceOutline(w)];
      if (shop != null) {
        add(i + 1, {VoiceUnitKind.shop: shop});
        continue;
      }
    }
    // "Al Meera" is a shop, whoever Meera is.
    final near = out.lastOrNull?.text == 'al' ? null : _nearName(w, names);
    if (near != null) {
      add(i + 1, {...?names.table[near], ...?_table[near]});
      continue;
    }
    add(i + 1, {});
  }
  _heardAccounts(out, names);
  if (out.every((u) => u.number == null) && t.any(_hiMarks.contains)) {
    final at = [
      for (final (k, u) in out.indexed)
        if (u.kind == VoiceUnitKind.word && _hiSmall.contains(u.text)) k,
    ];
    if (at.length == 1) {
      final u = out[at.single];
      out[at.single] = VoiceUnit(
        u.text,
        {VoiceUnitKind.number: _hi[u.text]!},
        u.start,
        u.end,
      );
    }
  }
  return out;
}

/// "From my view into savings": Wio as recognisers write it, only where an
/// own account goes in a sentence that moves money.
void _heardAccounts(List<VoiceUnit> us, VoiceNames names) {
  for (var i = 0; i + 1 < us.length; i++) {
    if (_noonHeard.contains(us[i].text) &&
        us[i + 1].has(VoiceUnitKind.cardWord) &&
        names.cards.any((c) => c.startsWith('noon'))) {
      us[i] = VoiceUnit(
        us[i].text,
        {VoiceUnitKind.cardName: 'noon one'},
        us[i].start,
        us[i].end,
      );
    }
  }
  if (!names.hasWio || !us.any((u) => _movers.contains(u.text))) return;
  for (var i = 0; i + 1 < us.length; i++) {
    if (_wioHindi.contains(us[i].text) &&
        const {'से', 'में', 'को'}.contains(us[i + 1].text)) {
      us[i] = VoiceUnit(
        us[i].text,
        {VoiceUnitKind.bank: 'Wio'},
        us[i].start,
        us[i].end,
      );
    }
  }
  for (var i = 1; i < us.length; i++) {
    final u = us[i];
    if (!_wioHeard.contains(u.text) || u.has(VoiceUnitKind.bank)) continue;
    var k = i - 1;
    while (k > 0 && const {'my', 'the', 'inter'}.contains(us[k].text)) {
      k--;
    }
    if (const {'from', 'to', 'into', 'in', 'of', 'two'}.contains(us[k].text) ||
        us[i - 1].text == 'my') {
      us[i] = VoiceUnit(u.text, {VoiceUnitKind.bank: 'Wio'}, u.start, u.end);
    }
  }
}

const _wioHeard = {
  'wheel', 'view', 'meal', 'mule', 'veal', 'vo', 'mio', 'wii', 'video', //
  'vivo', 'rio', 'leo', 'we', 'wheels', 'views', 'wire', 'theo',
};
const _wioHindi = {'व्यू', 'वीं', 'विव', 'दियों', 'लियो', 'वीडियो', 'व्हील'};
const _noonHeard = {'जून', 'लून', 'मून', 'june', 'moon', 'known', 'none'};
const _movers = {
  'डाल', 'डाले', 'भेजे', 'भेज', 'भेजा', 'ट्रांसफर', //
  'move', 'moved', 'transfer', 'transferred', 'shift', 'shifted', 'put', //
  'send', 'sent', 'moving', 'topped', 'savings',
};

/// "al madina" as "Al Madina", "kfc" as "KFC".
String voiceTitle(String t) => t
    .split(' ')
    .map(
      (w) => w.isEmpty
          ? w
          : w.length <= 3 && !RegExp('[aeiouy]').hasMatch(w)
          ? w.toUpperCase()
          : '${w[0].toUpperCase()}${w.substring(1)}',
    )
    .join(' ');

/// The well-known shop a name stands for, whatever the spelling or script.
String? voiceKnownShop(String name) =>
    _table[voiceKey(name)]?[VoiceUnitKind.shop] as String?;

/// The category of a thing by its everyday word, "biryani" or "zoo".
String? voiceKnownThing(String word) =>
    _table[voiceKey(word)]?[VoiceUnitKind.thing] as String?;

/// The cues in [t]: where each starts and which ideas it carries, longest
/// phrase first for each idea.
List<({int at, int end, String cue})> voiceCues(List<String> t) {
  final out = <({int at, int end, String cue})>[];
  final until = <String, int>{};
  for (var i = 0; i < t.length; i++) {
    for (var n = math.min(_maxCue, t.length - i); n > 0; n--) {
      final k = t.sublist(i, i + n).join(' ');
      final hit = _cueTable[k] ?? (n == 1 ? _looseCues[_loose(k)] : null);
      if (hit == null) continue;
      for (final c in hit) {
        if ((until[c] ?? 0) > i) continue;
        until[c] = i + n;
        out.add((at: i, end: i + n, cue: c));
      }
    }
  }
  return out;
}

/// Hinglish has no fixed spelling: "kharcha", "kharch", "karcha";
/// "kitnaa", "kitna".
String _loose(String w) {
  if (w.length < 4 || _nonLatin(w)) return '#$w';
  return w
      .replaceAll(RegExp('a+'), 'a')
      .replaceAll(RegExp('ee+|ii+'), 'i')
      .replaceAll(RegExp('oo+|uu+'), 'u')
      .replaceAll('kh', 'k')
      .replaceAll('chh', 'ch')
      .replaceAll('w', 'v')
      .replaceAll('z', 'j')
      .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
}

final _looseCues = {
  for (final e in _cueTable.entries)
    if (!e.key.contains(' ')) _loose(e.key): e.value,
};
