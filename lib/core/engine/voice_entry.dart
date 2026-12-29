/// Turns one spoken sentence into a payment, with rules only (no model, no
/// network). "50 aed in carrefour" -> AED 50, Carrefour, Groceries.
/// "100 at vox split with kp equally" -> AED 100, VOX Cinemas, Entertainment,
/// split half and half with KP.
///
/// The recogniser hands over plain text; everything here is pure Dart so it
/// is tested phrase by phrase (test/engine/voice_entry_test.dart).
library;

import 'types.dart' show Direction;
import '../utils/app_clock.dart';
import 'dates.dart';
import 'merchants.dart';
import 'sheet_import.dart' show matchCategory;

/// One of this person's cards, as spoken about: "my Mashreq Cashback",
/// "the ENBD card", "card ending 1234", a nickname ("groceries card").
class VoiceCardOption {
  const VoiceCardOption({
    required this.id,
    required this.issuer,
    required this.name,
    this.last4 = '',
    this.nickname,
  });

  final String id;
  final String issuer;
  final String name;
  final String last4;
  final String? nickname;
}

/// What was understood from one sentence.
class VoiceDraft {
  const VoiceDraft({
    required this.transcript,
    this.amount,
    this.currency = 'AED',
    this.homeCurrency = 'AED',
    this.merchant,
    this.categoryId,
    this.categoryFromWords = false,
    this.income = false,
    this.daysAgo = 0,
    this.splitWith = const [],
    this.paidBy,
    this.cardHint,
    this.cardId,
    this.cardCandidates = const [],
    this.paidCash = false,
    this.repaidBy,
    this.shares = const {},
    this.note,
    this.newPeople = const [],
  });

  final String transcript;

  /// Words said that are not the amount, the shop, the category, the
  /// people or the day ("for her birthday", "idc"): kept as the payment's
  /// note so nothing said is lost. Null when nothing was left over.
  final String? note;

  /// People in [splitWith] who are not in Splits yet: saving adds them, and
  /// the result says so (one tap to undo).
  final List<String> newPeople;

  /// Null when no amount was heard: nothing is saved then.
  final double? amount;

  /// ISO code. The home currency, and AED or INR said out loud ("500
  /// rupees", #633), save straight away in that currency; any other
  /// currency opens the form so the amount can be checked.
  final String currency;

  /// The person's home currency (ISO code): what an amount said with no
  /// currency is in, and the one that saves straight away (#580).
  final String homeCurrency;

  /// Display name ("Carrefour", "VOX Cinemas"), or null when only a category
  /// was said ("30 on coffee").
  final String? merchant;

  /// Default category id, or null when nothing said which.
  final String? categoryId;

  /// True when the category came from a word the person said ("for
  /// groceries"), which beats anything remembered about the merchant.
  final bool categoryFromWords;

  final bool income;

  /// 0 today, 1 yesterday, ...
  final int daysAgo;

  /// The other people sharing it equally with me, as heard (matched to a
  /// known name where one fits).
  final List<String> splitWith;

  /// Someone in [splitWith] who paid instead of me; null when I paid.
  final String? paidBy;

  /// How the card was said ("mashreq cashback", "ending 1234", "tabby"),
  /// or null when no card was mentioned.
  final String? cardHint;

  /// The one owned card the words point at, when exactly one fits.
  final String? cardId;

  /// Owned cards the words could mean, when more than one fits ("my
  /// Mashreq card" with two Mashreq cards): ask with one-tap chips,
  /// never guess and never make the person say it again.
  final List<String> cardCandidates;

  /// Cash was said outright: save as cash, do not ask which card.
  final bool paidCash;

  /// A card still needs choosing by tap (not said, or ambiguous).
  bool get needsCardTap => !income && !paidCash && cardId == null;

  /// A person who gave me money ("got 200 back from Omar", "Omar paid me
  /// back 150"). The draft is money in, filed as Other Income; when saved,
  /// the app offers it against an open split with them, and only then is it
  /// a split payback instead of income.
  final String? repaidBy;

  bool get isSplit => splitWith.isNotEmpty;

  /// What each person in [splitWith] owes, when it was said unequally
  /// ("split 70 30 with kp", "kp owes me 30"). Empty for an equal split.
  final Map<String, double> shares;

  /// Saved straight away, no form: an amount in the home currency was heard,
  /// or one said in AED or INR (#633), kept in that currency. A split said
  /// in another currency than the home one still gets a look first: splits
  /// are kept in the home currency.
  bool get ready =>
      amount != null &&
      amount! > 0 &&
      (currency == homeCurrency ||
          (voiceSavedCurrencies.contains(currency) && !isSplit));

  /// My part of [amount].
  double? get myShare => amount == null
      ? null
      : !isSplit
      ? amount
      : shares.isNotEmpty
      ? amount! - shares.values.fold(0.0, (a, b) => a + b)
      : amount! / (splitWith.length + 1);

  VoiceDraft copyWith({String? categoryId, bool? categoryFromWords}) =>
      VoiceDraft(
        transcript: transcript,
        amount: amount,
        currency: currency,
        homeCurrency: homeCurrency,
        merchant: merchant,
        categoryId: categoryId ?? this.categoryId,
        categoryFromWords: categoryFromWords ?? this.categoryFromWords,
        income: income,
        daysAgo: daysAgo,
        splitWith: splitWith,
        paidBy: paidBy,
        cardHint: cardHint,
        cardId: cardId,
        cardCandidates: cardCandidates,
        paidCash: paidCash,
        repaidBy: repaidBy,
        shares: shares,
        note: note,
        newPeople: newPeople,
      );

  @override
  String toString() =>
      'VoiceDraft($amount $currency, $merchant, $categoryId, income=$income, '
      'daysAgo=$daysAgo, split=$splitWith, paidBy=$paidBy, card=$cardId, '
      'hint=$cardHint, cash=$paidCash'
      '${repaidBy == null ? '' : ', repaidBy=$repaidBy'}'
      '${shares.isEmpty ? '' : ', shares=$shares'}'
      '${note == null ? '' : ', note=$note'})';
}

// ---- money back from a person ----------------------------------------------

final _backFrom = RegExp(
  r'\b(?:got|get|getting|received|receive|recieved|had|took)\b(?: [a-z]+){0,2}? '
  r'back from ([a-z]+(?: [a-z]+){0,3})',
);
final _receivedFrom = RegExp(
  r'\b(?:received|recieved|got|receive)(?: aed| usd)? from ([a-z]+(?: [a-z]+){0,3})',
);

/// "rent share from flatmate", "my half from sara", "dinner share from
/// omar": someone's part of a shared cost, coming in.
final _shareFrom = RegExp(
  r'\b(?:share|shares|part|portion|half|cut|contribution)'
  r'(?: of (?:the )?[a-z]+)? from ([a-z]+(?: [a-z]+){0,3})',
);
final _theyPaidMe = RegExp(
  r'\b([a-z]+(?: [a-z]+)?) (?:paid|sent|gave|transferred|returned|repaid)'
  r' (?:me back|back|me)\b',
);

/// Who is giving money back, when the words say so; null otherwise. A shop,
/// an employer or a refund is not a person.
String? _repaidBy(String rest) {
  final t = ' ${rest.replaceAll(_ws, ' ').trim()} ';
  final m =
      _backFrom.firstMatch(t) ??
      _receivedFrom.firstMatch(t) ??
      _shareFrom.firstMatch(t);
  var raw = m?[1];
  if (raw == null) {
    final p = _theyPaidMe.firstMatch(t);
    if (p != null) {
      // "omar paid me back": the last word before the verb is the name
      // ("my friend omar", "i got omar"); never "i" or "we".
      raw = p[1]!.split(' ').last;
    }
  }
  if (raw == null) return null;
  raw = raw.replaceFirst(RegExp(r'^(?:my|our|the) '), '');
  final names = _names(raw);
  final n = names.firstOrNull?.trim();
  if (n == null || n.isEmpty || n.length < 2) return null;
  if (_notPeople.contains(n.split(' ').first)) return null;
  if (_filler.hasMatch(n) && n.split(' ').length == 1) return null;
  // A shop or service ("got 50 back from noon") is a refund, not a person.
  if (matchEntry(n.toUpperCase()) != null) return null;
  return n;
}

const _notPeople = {
  'work',
  'office',
  'company',
  'employer',
  'client',
  'clients',
  'job',
  'salary',
  'bank',
  'refund',
  'cashback',
  'insurance',
  'government',
  'tax',
  'atm',
  'account',
  'savings',
  'card',
  'store',
  'shop',
  'airline',
  'hotel',
  'i',
  'we',
  'you',
  'they',
  'he',
  'she',
  'it',
  'someone',
  'friend',
  'my',
};

// ---- numbers ------------------------------------------------------------------------

const _units = {
  'zero': 0,
  'a': 1,
  'an': 1,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
};
const _tens = {
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fourty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
};

/// Tens as the model sometimes writes them ("sixtie", "thirdi", "ady").
final _numberSoundsLike = <RegExp, String>{
  RegExp(
    r'\bwon(?= (?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand)\b)',
  ): 'one',
  RegExp(r'\b(?:twendy|twenny|twenti)\b'): 'twenty',
  RegExp(r'\b(?:thirdi|thirdy|thirtie|therty|thurty)\b'): 'thirty',
  RegExp(r'\b(?:furi|foori|fori|foree|fordy|fordi|forti|fortie|porty)\b'):
      'forty',
  RegExp(r'\b(?:fiftied|fifti|fifdy|fiftie)\b'): 'fifty',
  RegExp(r'\b(?:sixtie|sixdy|sixti)\b'): 'sixty',
  RegExp(r'\b(?:seventie|sevendy|seventi)\b'): 'seventy',
  RegExp(r'\b(?:ady|eighdy|eity|eightie|eighti)\b'): 'eighty',
  RegExp(r'\b(?:nindy|ninedy|ninetie|nineti)\b'): 'ninety',
};

const _numberNames = [
  ['five', 'guys'],
  ['seven', 'eleven'],
  ['twenty', 'four', 'seven'],
  ['one', 'life'],
];

/// "two hundred fifty" -> "250", "one thousand two hundred" -> "1200",
/// "twelve point five" -> "12.5". "a"/"an" count only before hundred or
/// thousand ("a hundred"), so "an apple" stays words.
String _wordsToDigits(String s) {
  final words = s.split(' ');
  final out = <String>[];
  // Indexes in [out] of numbers said as plain words ("one", "fifty",
  // "forty five"): no hundred, thousand or point.
  final plain = <int>{};
  var i = 0;
  while (i < words.length) {
    // Names with a number in them stay words: "five guys", "seven eleven".
    final name = _numberNames
        .where((n) => words.skip(i).take(n.length).join(' ') == n.join(' '))
        .firstOrNull;
    if (name != null) {
      out.addAll(name);
      i += name.length;
      continue;
    }
    var j = i;
    var total = 0, current = 0;
    var any = false;
    var simple = true;
    while (j < words.length) {
      final w = words[j];
      if ((w == 'a' || w == 'an') &&
          !(j + 1 < words.length &&
              (words[j + 1] == 'hundred' || words[j + 1] == 'thousand'))) {
        break;
      }
      final low = current % 100;
      if (_units.containsKey(w)) {
        // "five five" or "fifteen five" are two numbers.
        if (low % 10 != 0 || (low >= 10 && low < 20)) break;
        current += _units[w]!;
      } else if (_tens.containsKey(w)) {
        // "fifty fifty" is two numbers.
        if (low != 0) break;
        current += _tens[w]!;
      } else if (w == 'hundred') {
        // "hundred and twenty" is a hundred and twenty; "5 hundred" 500.
        if (!any && out.isNotEmpty) {
          final n = int.tryParse(out.last);
          if (n != null && n >= 1 && n <= 99) {
            current = n;
            out.removeLast();
            plain.remove(out.length);
          }
        }
        current = (current == 0 ? 1 : current) * 100;
        simple = false;
      } else if (w == 'thousand' && any) {
        simple = false;
        total += (current == 0 ? 1 : current) * 1000;
        current = 0;
      } else if (w == 'and' &&
          any &&
          j + 1 < words.length &&
          (_units.containsKey(words[j + 1]) ||
              _tens.containsKey(words[j + 1]))) {
        // "two hundred and fifty"
      } else {
        break;
      }
      any = true;
      j++;
    }
    if (!any) {
      out.add(words[i]);
      i++;
      continue;
    }
    var number = '${total + current}';
    // "twelve point five"
    if (j + 1 < words.length && words[j] == 'point') {
      final d = _units[words[j + 1]];
      if (d != null && d < 10) {
        number = '$number.$d';
        j += 2;
        simple = false;
      }
    }
    // Prices said in two parts: "one fifty" is 150, "two ninety nine" 299;
    // "forty five fifty" is 45.50, "nineteen ninety nine" 19.99.
    // "fifty fifty" is a way to split, not a price.
    final value = total + current;
    final prev = out.length - 1;
    if (simple &&
        plain.contains(prev) &&
        value >= 10 &&
        value <= 99 &&
        !(value == 50 && out[prev] == '50')) {
      final head = int.parse(out[prev]);
      if (head >= 1 && head <= 9) {
        out[prev] = '${head * 100 + value}';
      } else {
        out[prev] = '$head.${value.toString().padLeft(2, '0')}';
      }
      plain.remove(prev);
      i = j;
      continue;
    }
    if (simple) plain.add(out.length);
    out.add(number);
    i = j;
  }
  return out.join(' ');
}

// ---- currency -----------------------------------------------------------------------

/// Currencies a spoken payment is saved in as said (#633), not only the
/// home one: the two a typed payment can switch between.
const voiceSavedCurrencies = {'AED', 'INR'};

/// Spoken currency words, normalised to a code token the rest reads.
final _currencyWords = <RegExp, String>{
  RegExp(
    r'\b(?:aed|a\.?e\.?d\.?|a e d|dhs?|dirhams?|derhams?|durhams?|dirhans?|'
    r'durams?|dirams?|darams?|derems?|dhirams?|dirhems?|bucks)\b',
  ): ' aed ',
  RegExp(r'\b(?:usd|dollars?|us dollars?)\b'): ' usd ',
  RegExp(r'\$\s*'): ' usd ',
  RegExp(r'\b(?:eur|euros?)\b|€\s*'): ' eur ',
  RegExp(r'\b(?:gbp|pounds?|quid)\b|£\s*'): ' gbp ',
  RegExp(r'\b(?:inr|rupees?|rs\.?)(?=\s|\d|$)|₹\s*'): ' inr ',
  RegExp(r'\b(?:sar|riyals?)\b'): ' sar ',
};

/// What a recogniser makes of a spoken "AED" or "at" right after a number,
/// put back: "64 a ed", "78 aid", "15 aedt" are AED; "128 ed" is
/// "120 AED" (the "A" was heard as "eight"); "108 set al sham" with no
/// currency and no "at" is "100 at set al sham".
String _fixSpokenAed(String s, {required bool spoken}) {
  var t = ' $s ';
  // "640a ed", "75a eb": a letter stuck to the number.
  t = t.replaceAllMapped(
    RegExp(r'(?<=\s)(\d+)(a{1,2}|e)(?=\s+(?:ed|eb|e d|d|edt|dt)\b)'),
    (m) => '${m[1]} a',
  );
  t = t.replaceAllMapped(
    RegExp(r'(?<=\s)(\d+)(aid|aad|ad|oed|aedt|aeb|ed)(?=\s)'),
    (m) => '${m[1]} ${m[2]}',
  );
  // The "A" of AED heard as "eight": "120 aed" -> "128 ed".
  t = t.replaceAllMapped(
    RegExp(
      r'(?<=\s)(\d+)8 (?:ed|e d|eb|e b|d|edt|e dt|dt|u b|ub|ep|in d|u)(?=\s)',
    ),
    (m) => _roundPlusEight(m[1]!) != null
        ? ' ${_roundPlusEight(m[1]!)} aed '
        : m[0]!,
  );
  // "two hundred AED" heard as "two hundred eighty d".
  t = t.replaceAllMapped(RegExp(r'(?<=\s)(\d+) (?:d|ed|e d)(?=\s)'), (m) {
    final n = int.parse(m[1]!);
    return n >= 180 && n % 100 == 80 ? ' ${n - 80} aed ' : m[0]!;
  });
  // The rest of the mangled AED forms, only straight after a number.
  t = t.replaceAllMapped(
    RegExp(
      r'(?<=\s)(\d+(?:\.\d+)?) (?:(?:and|at) )?(?:a ed|a e d|a d|ae d|a i d|'
      r'aid|aad|ad|aeb|aedt|a edt|aed t|ed|e d|eb|oed|a eb|a dt|edt|aede|'
      r'aedee|a a d|ae v|i ed t|i ed|iedt|i e d|aeb|a e b|ah ed|aeding|'
      r'a e did|aedp)(?=\s)',
    ),
    (m) => ' ${m[1]} aed ',
  );
  // "dirhams" as the model sometimes writes it, straight after a number:
  // "durans", "durand", "derams", "durahams", "their arms", "de rums".
  t = t.replaceAllMapped(
    RegExp(
      r'(?<=\s)(\d+(?:\.\d+)?) (?:their arms|there arms|der arms|de rums|'
      r'da rums|de rams?|da rams?|the rams|the rums|du runs|delims|derloms|'
      r'durumps|rums|arms|gurums|'
      r'durnams|khrams|(?:d|dh|th)[aeiu]{0,2}r{1,2}[aeiou]?h?[aeiou]{0,2}'
      r'(?:m|n|nd|nce|b|ng)s?i?)(?=\s)',
    ),
    (m) => ' ${m[1]} aed ',
  );
  // "2 k" is 2,000.
  t = t.replaceAllMapped(
    RegExp(r'(?<=\s)(\d+) k(?= (?!p\b))'),
    (m) => ' ${int.parse(m[1]!) * 1000} ',
  );
  final hasCcy = RegExp(r'\b(?:aed|usd|eur|gbp|inr|sar)\b').hasMatch(t);
  final saidAt = RegExp(r' (?:at|in|from) ').hasMatch(t);
  if (!hasCcy) {
    // "at" heard as "had", "it", "et", "add": "100 had set al sham".
    t = t.replaceAllMapped(
      RegExp(r'(?<=\s)(\d+) (?:had|it|et|add|that)(?= [a-z])'),
      (m) => ' ${m[1]} at',
    );
    // "100 at" heard as "108": a round number plus 8, straight before a
    // place, with no currency and no "at" said anywhere.
    t = t.replaceAllMapped(
      RegExp(
        r'(?<=\s)(\d+)8 (?!(?:at|in|on|for|from|to|and|with|split|'
        r'paid|yesterday|today|times|people)\b)(?=[a-z])',
      ),
      (m) {
        final base = _roundPlusEight(m[1]!);
        // Only well-rounded amounts (50, 100, 150...): "38 carrefour" is
        // left alone.
        // Typed text ("208 spinneys") says what it means: this is only a
        // guess at what a recogniser misheard.
        return spoken && base != null && int.parse(base) % 50 == 0 && !saidAt
            ? ' $base at '
            : m[0]!;
      },
    );
  }
  return t.replaceAll(_ws, ' ').trim();
}

/// For a number said as [head] then "8" ("10" + "8" = 108): the round
/// number it was before the 8 (100), or null when it was not round.
String? _roundPlusEight(String head) {
  final n = int.tryParse('${head}8');
  if (n == null) return null;
  final base = n - 8;
  // "18" is "eighteen", never "ten AED".
  if (base < 20 || base % 10 != 0) return null;
  return '$base';
}

// ---- dates --------------------------------------------------------------------------

const _weekdays = {
  'monday': DateTime.monday,
  'tuesday': DateTime.tuesday,
  'wednesday': DateTime.wednesday,
  'thursday': DateTime.thursday,
  'friday': DateTime.friday,
  'saturday': DateTime.saturday,
  'sunday': DateTime.sunday,
};

DateTime _today() {
  final d = toDubaiDate(AppClock.now());
  return DateTime.utc(d.year, d.month, d.day);
}

/// "third" -> "3rd", "twenty first" -> "21st": ordinals said as words.
String _ordinalWords(String s) {
  const units = {
    'first': 1,
    'second': 2,
    'third': 3,
    'fourth': 4,
    'fifth': 5,
    'sixth': 6,
    'seventh': 7,
    'eighth': 8,
    'ninth': 9,
  };
  const teens = {
    'tenth': 10,
    'eleventh': 11,
    'twelfth': 12,
    'thirteenth': 13,
    'fourteenth': 14,
    'fifteenth': 15,
    'sixteenth': 16,
    'seventeenth': 17,
    'eighteenth': 18,
    'nineteenth': 19,
    'twentieth': 20,
    'thirtieth': 30,
  };
  String suf(int n) => n % 10 == 1 && n != 11
      ? 'st'
      : n % 10 == 2 && n != 12
      ? 'nd'
      : n % 10 == 3 && n != 13
      ? 'rd'
      : 'th';
  return s.replaceAllMapped(
    RegExp(
      '\\b(?:(twenty|thirty|20|30)[ -])?(${[...units.keys, ...teens.keys].join('|')})\\b',
    ),
    (m) {
      final base = units[m[2]] ?? teens[m[2]]!;
      final n =
          (m[1] == 'twenty'
              ? 20
              : m[1] == 'thirty'
              ? 30
              : 0) +
          base;
      if (n > 31 || (m[1] != null && base >= 10)) return m[0]!;
      return '$n${suf(n)}';
    },
  );
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};
const _monthRe =
    r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|'
    r'aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';
const _ordinal = r'(\d{1,2})(?: ?(?:st|nd|rd|th))?';

/// When it happened, said in any of the usual ways, as days before today
/// (Dubai), and the transcript without those words. Runs before the amount
/// is read, so the numbers in "2 days ago" or "on the 3rd" are never taken
/// for the price. A date in the future, or one more than a year back, is
/// not a date (it was probably part of a name): it is left in.
({int daysAgo, String rest})? spokenDate(String s, DateTime today) {
  final t = DateTime.utc(today.year, today.month, today.day);
  int back(DateTime d) =>
      t.difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  ({int daysAgo, String rest})? hit(RegExpMatch m, int days) =>
      days < 0 || days > 366
      ? null
      : (daysAgo: days, rest: s.replaceRange(m.start, m.end, ' '));
  DateTime? dayOf(int day, int? month) {
    if (day < 1 || day > 31) return null;
    if (month != null) {
      if (month < 1 || month > 12) return null;
      var d = DateTime.utc(t.year, month, day);
      if (d.month != month) return null;
      if (d.isAfter(t)) d = DateTime.utc(t.year - 1, month, day);
      return d;
    }
    // "on the 3rd": this month, or last month when that day has not come.
    var y = t.year, mo = t.month;
    if (day > t.day) {
      mo -= 1;
      if (mo == 0) {
        mo = 12;
        y -= 1;
      }
    }
    final d = DateTime.utc(y, mo, day);
    return d.month == mo ? d : null;
  }

  s = s.replaceAllMapped(
    RegExp(
      r'\b(on (?:the )?|the )([a-z]+(?:[ -][a-z]+)?)(?= of| ' +
          _monthRe +
          r'\b|\b)',
    ),
    (m) {
      final o = _ordinalWords(m[2]!);
      return o == m[2] ? m[0]! : '${m[1]}$o';
    },
  );
  RegExpMatch? m;
  if ((m = RegExp(r'\b(?:the )?day before yesterday\b').firstMatch(s)) !=
      null) {
    return hit(m!, 2);
  }
  if ((m = RegExp(r'\b(?:yesterday|last night|yday|ystrdy)\b').firstMatch(s)) !=
      null) {
    return hit(m!, 1);
  }
  if ((m = RegExp(
        r'\b(?:today|tonight|(?:this|in the) (?:morning|afternoon|evening))\b',
      ).firstMatch(s)) !=
      null) {
    return hit(m!, 0);
  }
  // "2 days ago", "a day ago", "3 weeks back", "a week ago".
  m = RegExp(
    r'\b(\d{1,3}|a|an|one|a couple of|couple of) (day|week)s? (?:ago|back|before)\b',
  ).firstMatch(s);
  if (m != null) {
    final n = int.tryParse(m[1]!) ?? (m[1]!.contains('couple') ? 2 : 1);
    return hit(m, n * (m[2] == 'week' ? 7 : 1));
  }
  if ((m = RegExp(r'\blast week\b').firstMatch(s)) != null) return hit(m!, 7);
  // "last friday", "on friday", "friday".
  m = RegExp(
    r'\b(?:on |last |this past |past )?(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b',
  ).firstMatch(s);
  if (m != null) {
    var days = (t.weekday - _weekdays[m[1]]!) % 7;
    if (days == 0) days = 7;
    return hit(m, days);
  }
  // "3 december", "on the 3rd of december", "december 3rd".
  m = RegExp('\\b(?:on )?(?:the )?$_ordinal(?: of)? $_monthRe\\b')
      .firstMatch(s);
  if (m != null) {
    final d = dayOf(int.parse(m[1]!), _months[m[2]!.substring(0, 3)]);
    if (d != null) return hit(m, back(d));
  }
  m = RegExp('\\b(?:on )?$_monthRe (?:the )?$_ordinal\\b').firstMatch(s);
  if (m != null) {
    final d = dayOf(int.parse(m[2]!), _months[m[1]!.substring(0, 3)]);
    if (d != null) return hit(m, back(d));
  }
  // "on 3/12", "on 03-12-2026": day first, as in the UAE.
  m = RegExp(r'\b(?:on )?(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?\b')
      .firstMatch(s);
  if (m != null) {
    final d = dayOf(int.parse(m[1]!), int.parse(m[2]!));
    if (d != null) return hit(m, back(d));
  }
  // "on the 3rd", "on the 15th", "on 3rd".
  m = RegExp(r'\bon (?:the )?(\d{1,2}) ?(?:st|nd|rd|th)\b|\bon the (\d{1,2})\b')
      .firstMatch(s);
  if (m != null) {
    final d = dayOf(int.parse(m[1] ?? m[2]!), null);
    if (d != null) return hit(m, back(d));
  }
  return null;
}

// ---- the parser ---------------------------------------------------------------------

final _ws = RegExp(r'\s+');

/// Words that only frame the sentence, dropped before the merchant is read.
final _filler = RegExp(
  r'\b(?:i|i ve|ive|i just|just|spent|spend|paid|pay|bought|buy|got|for|on|'
  r'at|in|from|to|the|a|an|my|of|some|worth|this|that|it|was|is|and|with|'
  r'today|tonight|now|please|log|add|record|expense|payment|cash|by card|'
  r'card|aed|usd|eur|gbp|inr|sar|me|we|us|total|about|around|like|um|uh)\b',
);

/// Says money came in.
final _incomeWords = RegExp(
  r'\b(?:received|receive|got paid|earned|earn|salary|income|bonus|'
  r'credited|refund(?:ed)?|back(?= from\b))\b',
);

/// How it was paid: "on my mashreq card", "with the enbd credit card",
/// "using apple pay", "paid with cash", "on tabby".
final _paidWith = RegExp(
  r'\b(?:(?:i )?paid )?(?:on|with|using|via|through|by) (?:my |the |our )?'
  r'(?:(?:(?:emirates nbd|enbd|mashreq|neo|fab|first abu dhabi|adcb|adib|dib|'
  r'rakbank|rak|cbd|hsbc|citi|citibank|sib|ajman|ei|emirates islamic|'
  r'standard chartered|wio|liv|al hilal|hilal|mbank|amex|american express|'
  r'visa|mastercard|master card|noon|tabby|tamara|cashback|platinum|gold|'
  r'infinite|signature)(?: bank)? )*(?:(?:credit|debit|prepaid) )?cards?|'
  r'(?:emirates nbd|enbd|mashreq|fab|adcb|adib|rakbank|hsbc|sib|wio|liv|'
  r'noon|tabby) car|'
  r'tabby|tamara|cash|apple pay|google pay|samsung pay|apple wallet|'
  r'(?:emirates nbd|enbd|mashreq|fab|adcb|adib|rakbank|hsbc|sib|wio|liv) '
  r'(?:account|bank))\b',
);

/// Spoken fragments that mean "split it".
final _splitWord = RegExp(
  r'\b(?:split(?:ting)?|shared?|sharing|divide[ds]?|dividing|go(?:ing)? halves|'
  r'half and half|fifty fifty|50 50)\b',
);

/// Ends a list of names.
final _nameStop = RegExp(
  r'\b(?:equally|evenly|equal|half|halves|50 50|fifty fifty|at|in|on|for|'
  r'from|yesterday|today|last|paid|who|he|she|they|split|aed|usd|eur|gbp|'
  r'inr|sar)\b|\d',
);

/// Words that are never a person.
const _notNames = {
  'me',
  'myself',
  'i',
  'us',
  'everyone',
  'all',
  'the',
  'a',
  'my',
  'it',
  'friends',
  'friend',
  'them',
  'him',
  'her',
  'equally',
  'evenly',
  'and',
};

/// Letter names a recogniser writes for spoken initials ("kay pee" = KP).
const _letterNames = {
  'ay': 'a',
  'bee': 'b',
  'be': 'b',
  'see': 'c',
  'cee': 'c',
  'dee': 'd',
  'ee': 'e',
  'eff': 'f',
  'gee': 'g',
  'aitch': 'h',
  'jay': 'j',
  'kay': 'k',
  'kei': 'k',
  'el': 'l',
  'em': 'm',
  'en': 'n',
  'oh': 'o',
  'pee': 'p',
  'pea': 'p',
  'pe': 'p',
  'cue': 'q',
  'queue': 'q',
  'ar': 'r',
  'are': 'r',
  'es': 's',
  'tee': 't',
  'tea': 't',
  'you': 'u',
  'vee': 'v',
  'ex': 'x',
  'why': 'y',
  'zed': 'z',
  'zee': 'z',
};

/// Spoken issuer names beyond the printed one, and Arabic issuer names.
/// Keyed by a word in the printed issuer.
const _issuerAliases = <String, List<String>>{
  'emirates nbd': ['enbd', 'emirates nbd', 'nbd'],
  'mashreq': ['mashreq', 'neo'],
  'emirates islamic': ['emirates islamic', 'ei'],
  'adcb': ['adcb', 'abu dhabi commercial'],
  'fab': ['fab', 'first abu dhabi'],
  'dubai first': ['dubai first'],
  'adib': ['adib', 'abu dhabi islamic'],
  'dib': ['dib', 'dubai islamic'],
  'rakbank': ['rakbank', 'rak'],
  'sharjah islamic': ['sharjah islamic', 'sib'],
  'al hilal': ['al hilal', 'hilal'],
  'cbd': ['cbd', 'commercial bank of dubai'],
  'hsbc': ['hsbc'],
  'wio': ['wio'],
  'liv': ['liv'],
  'noon': ['noon'],
  'tabby': ['tabby'],
  'tamara': ['tamara'],
  'amex': ['amex', 'american express'],
};

const _issuerArabic = <String, List<String>>{
  'mashreq': ['المشرق'],
  'emirates nbd': ['الإمارات دبي الوطني', 'الامارات دبي الوطني'],
  'adcb': ['أبوظبي التجاري', 'ابوظبي التجاري'],
  'emirates islamic': ['الإمارات الإسلامي', 'الامارات الاسلامي'],
  'fab': ['أبوظبي الأول', 'ابوظبي الاول'],
  'dubai islamic': ['دبي الإسلامي', 'دبي الاسلامي'],
  'sharjah islamic': ['الشارقة الإسلامي', 'الشارقه الاسلامي'],
  'al hilal': ['الهلال'],
  'rakbank': ['رأس الخيمة', 'راس الخيمه'],
};

String _normPhrase(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
    .replaceAll(_ws, ' ')
    .trim();

/// Reads which card was said, if any, and takes those words out of [s] so
/// they never become the shop ("card ending 1234" is not a merchant).
/// Exactly one fitting card resolves; a tie stays candidates for one-tap
/// chips. Cash said outright means no card question at all.
(String, String?, String?, List<String>, bool) _readCard(
  String s,
  String transcript,
  List<VoiceCardOption> cards,
) {
  var t = ' $s ';
  final cash = RegExp(r'\bcash\b').hasMatch(t);
  String? hint;
  final scores = <String, int>{};
  final phrases = <String>[];
  void score(String id, int v, String phrase) {
    if (v > (scores[id] ?? 0)) scores[id] = v;
    phrases.add(phrase);
  }

  bool inContext(String phrase, {bool anywhere = false}) {
    final i = t.indexOf(' $phrase ');
    if (i < 0) return false;
    if (anywhere) return true;
    final before = t.substring(0, i).trim().split(' ');
    final after = t.substring(i + phrase.length + 2).trim().split(' ');
    const prep = {'on', 'with', 'using', 'via', 'through', 'by', 'paid'};
    if (before.reversed.take(3).any(prep.contains)) return true;
    return after.isNotEmpty &&
        (after.first == 'card' || after.first == 'cards');
  }

  // "ending 1234", "ending in 5678", "my 9012 card", "card 1234".
  final last4 = RegExp(r'\b(?:ending(?: in)?|card) (\d{4})\b|\b(\d{4}) card\b')
      .firstMatch(t);
  if (last4 != null) {
    final digits = last4[1] ?? last4[2]!;
    hint = 'ending $digits';
    for (final c in cards) {
      if (c.last4 == digits) score(c.id, 100, last4[0]!.trim());
    }
    phrases.add(last4[0]!.trim());
  }

  for (final c in cards) {
    final issuer = _normPhrase(c.issuer);
    final name = _normPhrase(c.name);
    final nick = c.nickname == null ? null : _normPhrase(c.nickname!);
    final aliases = [
      for (final e in _issuerAliases.entries)
        if (issuer.contains(e.key)) ...e.value,
      if (issuer.isNotEmpty) issuer,
    ];
    // Nickname and issuer+product are unmistakable wherever they land.
    if (nick != null && nick.isNotEmpty && t.contains(' $nick ')) {
      hint ??= nick;
      score(c.id, 85, nick);
    }
    for (final a in aliases) {
      final full = '$a $name'.trim();
      if (name.isNotEmpty &&
          t.contains(' $full ') &&
          inContext(full, anywhere: true)) {
        hint ??= full;
        score(c.id, 80, full);
      }
      // "adcb 365": issuer plus the first word of the product name.
      final first = name.split(' ').first;
      final short = '$a $first';
      if (first.length >= 2 && t.contains(' $short ') && inContext(short)) {
        hint ??= short;
        score(c.id, 75, short);
      }
      if (t.contains(' $a ') && inContext(a)) {
        hint ??= a;
        score(c.id, 40, a);
      }
    }
    if (name.isNotEmpty && t.contains(' $name ') && inContext(name)) {
      hint ??= name;
      score(c.id, 60, name);
    }
    final first = name.split(' ').first;
    if (first.length >= 3 && t.contains(' $first ') && inContext(first)) {
      hint ??= first;
      score(c.id, 55, first);
    }
    // Arabic issuer (the Latin pipeline above has already dropped it).
    for (final e in _issuerArabic.entries) {
      if (!issuer.contains(e.key)) continue;
      for (final ar in e.value) {
        if (!transcript.contains(ar)) continue;
        final cashbackAr =
            transcript.contains('كاش باك') || transcript.contains('كاشباك');
        hint ??= ar;
        score(c.id, cashbackAr && name.contains('cashback') ? 80 : 40, ar);
      }
    }
  }

  // A way of paying that is not one of the owned cards by name: still a
  // hint, still one tap to place it, never a re-speak.
  final generic = RegExp(
    r'\b(tabby|tamara|apple pay|google pay|samsung pay|apple wallet)\b',
  ).firstMatch(t);
  if (generic != null && scores.isEmpty) hint ??= generic[1];
  if (hint == null && RegExp(r'\bcards?\b').hasMatch(t)) hint = 'card';

  String? id;
  var candidates = <String>[];
  if (scores.isNotEmpty) {
    final top = scores.values.reduce((a, b) => a > b ? a : b);
    final best = [
      for (final c in cards)
        if (scores[c.id] == top) c.id,
    ];
    if (best.length == 1) {
      id = best.single;
    } else {
      candidates = best;
    }
  }

  // Take the card words out: prep + phrase + "card", longest first.
  phrases.sort((a, b) => b.length.compareTo(a.length));
  for (final p in phrases.toSet()) {
    if (p.isEmpty || RegExp(r'[^\x00-\x7F]').hasMatch(p)) continue;
    t = t.replaceAll(
      RegExp(
        '\\b(?:(?:i )?paid )?(?:on|with|using|via|through|by|in)? ?'
        '(?:my |the |our )?${RegExp.escape(p)}'
        '(?: (?:credit|debit|prepaid))?(?: cards?)?\\b',
      ),
      ' ',
    );
  }
  t = t.replaceAll(
    RegExp(r'\b(?:ending(?: in)?|card) \d{4}\b|\b\d{4} card\b'),
    ' ',
  );
  // Even with no owned cards loaded, "on my groceries card" is how it was
  // paid, not the shop. Nol/Salik/gift cards are things bought, kept.
  t = t.replaceAllMapped(
    RegExp(
      r'\b(?:on|with|using|via) (?:my|the|our) '
      r'((?:[a-z0-9]+ ){0,2}[a-z0-9]+) cards?\b',
    ),
    (m) {
      final words = m[1]!;
      if (RegExp(r'\b(?:nol|salik|gift)\b').hasMatch(words)) return m[0]!;
      if (hint == null || hint == 'card') hint = words;
      return ' ';
    },
  );
  return (
    t.replaceAll(_ws, ' ').trim(),
    hint,
    id,
    candidates,
    cash && id == null,
  );
}

/// Reads [text]. [knownPeople] are the names already in Splits, so "kp",
/// "k p" and "kay pee" all land on the "KP" you split with before.
/// [knownMerchants] are names from this person's own payments: a misheard
/// place ("carrefore") snaps to the closest one. [rememberedCategory]
/// returns the category this person last chose for a merchant (the learning
/// memory), or null. [knownCards] are this person's cards, so saying the
/// card ("on my Mashreq card", "ending 1234") lands the payment on it.
/// "50 at Carrefour and 30 at VOX": one payment for each part, but only
/// when every part on its own is a whole payment (an amount, and where or
/// what for). Otherwise the one reading of the whole sentence, so "Marks and
/// Spencer" or "split with KP and Omar" stay one payment.
List<VoiceDraft> parseVoiceEntries(
  String text, {
  List<String> knownPeople = const [],
  List<String> knownMerchants = const [],
  String? Function(String merchant)? rememberedCategory,
  List<VoiceCardOption> knownCards = const [],
  bool spoken = false,
  String homeCurrency = 'AED',
}) {
  VoiceDraft read(String t) => parseVoiceEntry(
    t,
    knownPeople: knownPeople,
    knownMerchants: knownMerchants,
    rememberedCategory: rememberedCategory,
    knownCards: knownCards,
    spoken: spoken,
    homeCurrency: homeCurrency,
  );
  final whole = read(text);
  final parts = text
      .split(
        RegExp(
          r'\s*[,;.]?\s+\b(?:and then|and also|and|also|plus|then)\s+',
          caseSensitive: false,
        ),
      )
      .where((p) => p.trim().isNotEmpty)
      .toList();
  if (parts.length < 2 || parts.length > 6) return [whole];
  final drafts = [for (final p in parts) read(p)];
  final allWhole = drafts.every(
    (d) => d.ready && (d.merchant != null || d.categoryId != null),
  );
  return allWhole ? drafts : [whole];
}

VoiceDraft parseVoiceEntry(
  String text, {
  List<String> knownPeople = const [],
  List<String> knownMerchants = const [],
  String? Function(String merchant)? rememberedCategory,
  List<VoiceCardOption> knownCards = const [],
  // True for what a speech recogniser heard; false for typed text.
  bool spoken = false,
  // What an amount said with no currency is in (#580): AED or INR.
  String homeCurrency = 'AED',
}) {
  final home = homeCurrency.trim().isEmpty
      ? 'AED'
      : homeCurrency.trim().toUpperCase();
  final transcript = text.trim();
  // "٥٠", "۱٫۵k", "١٢٠ درهم كارفور": Arabic-Indic digits, the Arabic decimal
  // and thousands marks, dirhams and well-known shops in Arabic, read as
  // their Latin forms before anything else.
  final latin = _latinForms(transcript);
  // Names written with a capital ("with Sam and Ali"): people, when typed
  // or when the recogniser capitalised them.
  final capitalised = _capitalisedWords(latin);
  var s = ' ${latin.toLowerCase()} ';
  // Punctuation the recogniser adds, and thousands separators.
  s = s.replaceAllMapped(RegExp(r'(\d),(\d{3})\b'), (m) => '${m[1]}${m[2]}');
  s = s.replaceAll('%', ' percent ');
  // "9/12" and "09-12-2026" are dates, day first as in the UAE: written
  // out ("9 dec") before punctuation goes.
  s = s.replaceAllMapped(
    RegExp(r'\b(\d{1,2})[/-](\d{1,2})(?:[/-](?:\d{4}|\d{2}))?\b'),
    (m) {
      final d = int.parse(m[1]!), mo = int.parse(m[2]!);
      if (d < 1 || d > 31 || mo < 1 || mo > 12) return m[0]!;
      return ' $d ${_months.keys.elementAt(mo - 1)} ';
    },
  );
  s = s.replaceAll(RegExp(r"[^a-z0-9.$€£₹' ]"), ' ');
  s = s.replaceAll(RegExp(r"'s\b"), 's').replaceAll("'", ' ');
  s = s.replaceAll(RegExp(r'\.(?!\d)'), ' ');
  s = _fixSpokenMerchants(' ${s.replaceAll(_ws, ' ').trim()} ');
  // "2k", "2.5k": thousands.
  s = s.replaceAllMapped(
    RegExp(r'\b(\d+(?:\.\d+)?)k\b'),
    (m) => _thousands(m[1]!),
  );
  for (final e in _currencyWords.entries) {
    s = s.replaceAll(e.key, e.value);
  }
  // "aed50" -> "aed 50"
  s = s.replaceAllMapped(
    RegExp(r'\b(aed|usd|eur|gbp|inr|sar)(\d)'),
    (m) => '${m[1]} ${m[2]}',
  );
  s = s.replaceAllMapped(
    RegExp(r'(\d)(aed|usd|eur|gbp|inr|sar)\b'),
    (m) => '${m[1]} ${m[2]}',
  );
  s = s.replaceAll(_ws, ' ').trim();
  for (final e in _numberSoundsLike.entries) {
    s = s.replaceAll(e.key, e.value);
  }
  s = s
      .replaceAll(RegExp(r'\bfill?s(?:et|it|at)\b'), 'fils at')
      .replaceAll(_ws, ' ')
      .trim();
  s = _wordsToDigits(s);
  // "one point five thousand", "1.5 thousand", "two point five k".
  s = s.replaceAllMapped(
    RegExp(r'\b(\d+(?:\.\d+)?) (?:thousand|k)\b'),
    (m) => _thousands(m[1]!),
  );
  s = _fixSpokenAed(s, spoken: spoken);
  // "45 dirhams 50 fils" is 45.50.
  s = s.replaceAllMapped(
    RegExp(r'\b(\d+) aed (?:and )?(\d{1,2}) (?:fils|fills|phils|fil)\b'),
    (m) => '${m[1]}.${m[2]!.padLeft(2, '0')} aed',
  );
  // Which card was said ("on my Mashreq card", "ending 1234", a nickname):
  // resolved against this person's cards, or left for one-tap chips.
  final (afterCard, cardHint, cardId, cardCandidates, paidCash) = _readCard(
    s,
    transcript,
    knownCards,
  );
  s = afterCard;
  // How it was paid ("on my mashreq card", "with cash", "using apple pay")
  // is not the shop, nor someone to split with.
  s = s.replaceAll(_paidWith, ' ').replaceAll(_ws, ' ').trim();

  // When: read first, so a date's numbers are never the amount.
  var daysAgo = 0;
  final when = spokenDate(' $s ', _today());
  if (when != null) {
    daysAgo = when.daysAgo;
    s = when.rest.replaceAll(_ws, ' ').trim();
  }

  // "50 at carrefour no wait 60": the corrected amount, said last, wins.
  s = _corrected(s);

  // "split 70 30 with kp": the parts, me first. Read before the amount so
  // they are never taken for it.
  var splitParts = <double>[];
  final parts = RegExp(
    r'\bsplit(?: it)?(?: (?:as|like|by|into))? (\d+(?:\.\d+)?)(?: ?(?:percent|%))?'
    r'((?: (?:and |by |to )?\d+(?:\.\d+)?(?: ?(?:percent|%))?)+)\b',
  ).firstMatch(s);
  if (parts != null) {
    splitParts = [
      for (final n in RegExp(r'\d+(?:\.\d+)?').allMatches(parts[0]!))
        double.parse(n[0]!),
    ];
    s = s.replaceRange(parts.start, parts.end, 'split').trim();
  }

  // Amount: the number next to a currency word wins; else the first number.
  double? amount;
  var currency = home;
  String? amountText;
  var amountAt = 0;
  final withCcy = RegExp(
    r'\b(aed|usd|eur|gbp|inr|sar) (\d+(?:\.\d+)?)\b|\b(\d+(?:\.\d+)?) (aed|usd|eur|gbp|inr|sar)\b',
  ).firstMatch(s);
  if (withCcy != null) {
    final n = withCcy[2] ?? withCcy[3]!;
    amount = double.tryParse(n);
    currency = (withCcy[1] ?? withCcy[4]!).toUpperCase();
    amountText = withCcy[0];
    amountAt = withCcy.start;
  } else {
    // The first number, unless it counts things ("2 shirts for 120").
    final all = RegExp(r'\b(\d+(?:\.\d+)?)\b( [a-z]+)?').allMatches(s).toList();
    bool counts(RegExpMatch m) {
      final w = m[2]?.trim() ?? '';
      return w.length > 3 &&
          w.endsWith('s') &&
          !const {'dirhams', 'bucks', 'plus', 'this', 'was'}.contains(w);
    }

    final bare = all.length > 1
        ? all.firstWhere((m) => !counts(m), orElse: () => all.first)
        : all.firstOrNull;
    if (bare != null) {
      amount = double.tryParse(bare[1]!);
      amountText = bare[1];
      amountAt = bare.start;
    }
  }
  if (amount != null && (!amount.isFinite || amount <= 0)) amount = null;
  var rest = amountText == null
      ? s
      : s.replaceRange(amountAt, amountAt + amountText.length, ' ');

  // Money a person gave me: "got 200 back from omar", "omar paid me back
  // 150", "received 50 from sara". Money in, never a split of my own and
  // never salary.
  final repaid = _repaidBy(rest);
  if (repaid != null) {
    final who = _matchPerson(repaid, knownPeople);
    return VoiceDraft(
      transcript: transcript,
      amount: amount,
      currency: currency,
      homeCurrency: home,
      merchant: who,
      categoryId: 'other_income',
      income: true,
      daysAgo: daysAgo,
      repaidBy: who,
    );
  }

  // Words that are none of the fields, kept as the note ("idc", "for her
  // birthday").
  final noteParts = <String>[];

  // Someone you split with: a name in Splits, initials ("kp", "jd"), or a
  // name written with a capital that is not a shop or a category.
  bool looksLikePerson(String n) {
    final k = _key(n);
    if (k.isEmpty || _notNames.contains(n) || _notPeople.contains(n)) {
      return false;
    }
    if (_filler.hasMatch(n) && !n.contains(' ')) return false;
    final m = _matchPerson(n, knownPeople);
    if (knownPeople.contains(m)) return true;
    if (k.length <= 3 && !RegExp('[aeiou]').hasMatch(k)) return true;
    final words = n.split(' ');
    return words.every(capitalised.contains) &&
        matchEntry(n.toUpperCase()) == null &&
        _voiceCategory(n) == null &&
        matchCategory(n) == null;
  }

  // Split: "split with kp equally", "split equally between kp and ali",
  // "kp paid 100 at vox split".
  var splitWith = <String>[];
  String? paidBy;
  final hasSplit = _splitWord.hasMatch(rest);
  final paidByMatch =
      RegExp(r'\bpaid by ([a-z]+(?: [a-z]+)?)').firstMatch(rest) ??
      // "carrefour paid with cash" is how I paid, not who.
      RegExp(
        r'\b(?!got\b|get\b|getting\b)([a-z]+) paid\b(?! (?:with|using|on|in|via|through|by card)\b)',
      ).firstMatch(rest);
  if (hasSplit || paidByMatch != null) {
    final listMatch =
        RegExp(
          r'\b(?:with|between|among|amongst) (.+)$',
        ).firstMatch(rest.substring(_splitWord.firstMatch(rest)?.start ?? 0)) ??
        RegExp(r'\b(?:with|between) (.+)$').firstMatch(rest);
    if (listMatch != null) {
      splitWith = _names(listMatch[1]!);
      // "split with kp idc": KP, and "idc" is the note, not a surname.
      final last = splitWith.lastOrNull;
      final ws = last?.split(' ') ?? const <String>[];
      if (ws.length > 1 &&
          !knownPeople.contains(_matchPerson(last!, knownPeople)) &&
          looksLikePerson(ws.first) &&
          !ws.every(looksLikePerson)) {
        var n = 1;
        while (n < ws.length && looksLikePerson(ws[n])) {
          n++;
        }
        splitWith = [
          ...splitWith.take(splitWith.length - 1),
          ws.take(n).join(' '),
        ];
        final tail = _noteWords(_tidy(ws.skip(n).join(' ')));
        if (_plainNote(tail)) noteParts.add(tail);
      }
      final idx = rest.indexOf(listMatch[0]!);
      if (idx >= 0) {
        final cut = _nameStop.firstMatch(listMatch[1]!);
        final namesPart = cut == null
            ? listMatch[0]!
            : listMatch[0]!.substring(
                0,
                listMatch[0]!.length - listMatch[1]!.length + cut.start,
              );
        rest = rest.replaceFirst(namesPart, ' ');
      }
    }
    if (paidByMatch != null) {
      bool framing(String w) =>
          _notNames.contains(w) || _filler.hasMatch(w) || w == 'already';
      final words = paidByMatch[1]!.trim().split(' ');
      // "paid by kp at vox" -> "kp"; "i just paid" -> nobody.
      final byForm = paidByMatch[0]!.startsWith('paid by');
      final who = byForm
          ? words.takeWhile((w) => !framing(w)).join(' ')
          : (words.any(framing) ? '' : words.join(' '));
      if (who.isNotEmpty) {
        final names = _names(who);
        if (names.isNotEmpty) {
          paidBy = names.first;
          if (!splitWith.any((n) => _key(n) == _key(paidBy!))) {
            splitWith = [paidBy, ...splitWith];
          }
        }
      }
      rest = rest.replaceFirst(paidByMatch[0]!, ' ');
    }
    rest = rest.replaceAll(_splitWord, ' ');
    rest = rest.replaceAll(
      RegExp(r'\b(?:equally|evenly|equal|half|halves|it|each|between us)\b'),
      ' ',
    );
  }
  // "50 at din tai fung with kp": a person you split with, or initials, after
  // "with" is a split even without the word "split". "coffee with milk"
  // is not: milk is not a person.
  if (!hasSplit && paidByMatch == null) {
    final w = RegExp(r'\bwith ((?:[a-z]+)(?:(?: and | |, ?)[a-z]+){0,5})$')
        .firstMatch(rest.trim());
    if (w != null) {
      final names = _names(w[1]!);
      // Initials ("kp", "k p", "jd"), a name in Splits, or a capitalised
      // name.
      if (names.isNotEmpty && names.every(looksLikePerson)) {
        splitWith = names;
        // Only the names go: "for her birthday" after them is still said.
        final r = rest.trim();
        final cut = _nameStop.firstMatch(w[1]!);
        rest = r.replaceRange(
          w.start,
          w.start + 'with '.length + (cut?.start ?? w[1]!.length),
          ' ',
        );
      }
    }
    // "lunch with ali 60 at al safadi": people you split with, anywhere.
    if (splitWith.isEmpty) {
      bool known(String n) =>
          knownPeople.contains(_matchPerson(n, knownPeople));
      for (final m in RegExp(
        r'\bwith ([a-z]+(?:(?: and | |, ?)[a-z]+)*)',
      ).allMatches(rest)) {
        final words = m[1]!.split(RegExp(r' and |, ?| '));
        final names = <String>[];
        var used = 0;
        for (final w in words) {
          if (w.isEmpty || !known(w)) break;
          names.add(w);
          used++;
        }
        // Spoken initials ("with k p at vox") as one person.
        if (names.isEmpty) continue;
        final take = RegExp(
          '^with ${words.take(used).map(RegExp.escape).join(r'(?: and | |, ?)')}',
        ).firstMatch(m[0]!);
        splitWith = names;
        rest = rest.replaceFirst(take?[0] ?? m[0]!, ' ');
        break;
      }
    }
    // "50 at din tai fung with kp idc": the people right after "with",
    // and whatever follows them is the note.
    if (splitWith.isEmpty) {
      final (names, span, tail) = _peopleAfterWith(rest, looksLikePerson);
      if (names.isNotEmpty) {
        splitWith = names;
        if (_plainNote(tail)) {
          rest = rest.replaceRange(span.$1, rest.length, ' ');
          final w = _noteWords(_tidy(tail));
          if (w.isNotEmpty) noteParts.add(w);
        } else {
          rest = rest.replaceRange(span.$1, span.$2, ' ');
        }
      }
    }
  }
  if (splitWith.isNotEmpty) {
    rest = rest.replaceAll(
      RegExp(
        r'\b(?:equally|evenly|equal|half and half|halves|50 50|fifty fifty|'
        r'between us)\b',
      ),
      ' ',
    );
  }
  // "between rahul sara and kp": names said without "and" between them;
  // "kp analy": "and ali" run together.
  String? knownOne(String w) {
    for (final c in [
      w,
      if (w.startsWith('and')) w.substring(3),
      if (w.startsWith('an')) w.substring(2),
    ]) {
      if (c.length < 2) continue;
      final m = _matchPerson(c, knownPeople);
      if (knownPeople.contains(m)) return m;
      // "aly" for Ali once "and" is taken off.
      if (c != w && c.length >= 3) {
        for (final p in knownPeople) {
          final pk = _key(p);
          if (pk[0] == c[0] && _soundKey(pk) == _soundKey(c)) return p;
        }
      }
    }
    return null;
  }

  splitWith = [
    for (final n in splitWith)
      if (n.contains(' ') && n.split(' ').every((w) => knownOne(w) != null))
        ...n.split(' ').map((w) => knownOne(w)!)
      else
        n,
  ];
  splitWith = [for (final n in splitWith) _matchPerson(n, knownPeople)];
  if (paidBy != null) paidBy = _matchPerson(paidBy, knownPeople);
  // One name once.
  final seen = <String>{};
  splitWith = [
    for (final n in splitWith)
      if (seen.add(_key(n))) n,
  ];

  // "kp owes me 30": I paid and all of it is theirs. "I owe kp 30": they
  // paid and all of it is mine.
  var shares = <String, double>{};
  final owesMe = RegExp(r'\b([a-z]+(?: [a-z]+)?) owes? me\b').firstMatch(rest);
  final iOwe = RegExp(r'\bi owe ([a-z]+(?: [a-z]+)?)\b').firstMatch(rest);
  if (splitWith.isEmpty && amount != null && (owesMe != null || iOwe != null)) {
    final m = (owesMe ?? iOwe)!;
    final words = m[1]!.split(' ');
    final who = _matchPerson(
      words.takeWhile((w) => !_notNames.contains(w)).join(' '),
      knownPeople,
    );
    if (who.isNotEmpty) {
      splitWith = [who];
      if (owesMe != null) {
        shares = {who: amount};
      } else {
        paidBy = who;
        shares = {who: 0};
      }
      rest = rest.replaceRange(m.start, m.end, ' ');
    }
  }
  // Unequal parts said with the split, me first, then each name in order:
  // amounts when they add up to the total, percentages when they add up to
  // 100, the total itself when no other amount was said.
  if (splitParts.length == splitWith.length + 1 && splitWith.isNotEmpty) {
    final sum = splitParts.fold(0.0, (a, b) => a + b);
    final equal = splitParts.every((p) => p == splitParts.first);
    List<double>? owed;
    if (amount == null) {
      amount = sum;
      owed = splitParts;
    } else if ((sum - amount).abs() < 0.01) {
      owed = splitParts;
    } else if ((sum - 100).abs() < 0.01) {
      owed = [for (final p in splitParts) (amount * p).roundToDouble() / 100];
    }
    if (owed != null && !equal) {
      shares = {
        for (var i = 0; i < splitWith.length; i++) splitWith[i]: owed[i + 1],
      };
    }
  }

  final income = _incomeWords.hasMatch(rest);
  final refund = RegExp(r'\b(?:refund(?:ed)?|back)\b').hasMatch(rest);
  if (income) rest = rest.replaceAll(_incomeWords, ' ');

  // Merchant: the words after at/in/from/to, else whatever is left.
  rest = rest.replaceAll(_ws, ' ').trim();
  String? place;
  final at = RegExp(r'\b(?:at|in|from|to|@)\s+(.+?)(?=\s+\b(?:for|on)\b|$)')
      .firstMatch(rest);
  if (at != null) place = _clean(at[1]!);
  var placeFromLead = false;
  final whereTo = at != null && at[0]!.startsWith('to ');
  // "uber to the airport": the merchant said first wins over where to.
  if (place != null && matchEntry(place.toUpperCase()) == null) {
    final lead = _clean(rest.substring(0, at!.start)).split(' ');
    for (var n = lead.length < 2 ? lead.length : 2; n >= 1; n--) {
      final w = lead.take(n).join(' ');
      if (w.length >= 3 && matchEntry(w.toUpperCase()) != null) {
        if (whereTo && place!.isNotEmpty) noteParts.add('to $place');
        place = w;
        placeFromLead = true;
        break;
      }
    }
    // "taxi 32 to office": a ride said first, then where it went.
    final ride = _clean(rest.substring(0, at.start));
    if (!placeFromLead &&
        whereTo &&
        ride.isNotEmpty &&
        ride.split(' ').length <= 2 &&
        _voiceCategory(ride) == 'transport') {
      if (place!.isNotEmpty) noteParts.add('to $place');
      place = ride;
      placeFromLead = true;
    }
  }
  final leftover = _clean(rest);
  place = (place == null || place.isEmpty) ? null : place;
  if (place != null && !placeFromLead) {
    // "new lamp 200 at ikea": words before the place that are not only a
    // category ("coffee 18 at starbucks") are the note. A "for ..." part is
    // read below.
    final lead = _noteWords(
      _clean(
        rest
            .substring(0, at!.start)
            .replaceAll(RegExp(r'\b(?:for|on)\s.*$'), ' '),
      ),
    );
    if (lead.isNotEmpty && !_onlyCategory(lead)) noteParts.add(lead);
    // "50 at din tai fung for her birthday": what it was for, when that
    // is not a category.
    final f = RegExp(r'\b(?:for|on)\s+(.+?)(?=\s+\b(?:at|in|from|@)\b|$)')
        .firstMatch(rest);
    if (f != null) {
      final w = _noteWords(_tidy(f[1]!));
      if (w.isNotEmpty && !_onlyCategory(w)) noteParts.add(w);
    }
  }

  // Category: a word the person said ("for groceries", "movies") wins; then
  // what they chose for this merchant before; then the merchant dictionary.
  String? categoryId;
  var fromWords = false;
  final forWhat = RegExp(r'\b(?:for|on)\s+(.+)$').firstMatch(rest);
  final saidWords = [
    if (forWhat != null) _clean(forWhat[1]!),
    if (place == null) leftover,
  ];
  for (final w in saidWords) {
    if (w.isEmpty) continue;
    final m = matchCategory(w, income: income)?.id ?? _voiceCategory(w);
    if (m != null) {
      categoryId = m;
      fromWords = true;
      break;
    }
  }

  // "din tai fung idc", "starbucks team meeting", "lunch idc": the shop
  // or the thing bought first, the words after it are the note.
  var said = place ?? (leftover.isEmpty ? null : leftover);
  if (said != null) {
    final (head, tail) = _shopHead(
      said,
      knownMerchants,
      generic: place == null,
    );
    if (tail.isNotEmpty) {
      said = head;
      final w = _noteWords(tail);
      final people = _names(w);
      // "50 aed din tai fung sam": someone in Splits, said after the shop.
      if (splitWith.isEmpty &&
          !income &&
          people.isNotEmpty &&
          people.every(
            (n) => knownPeople.contains(_matchPerson(n, knownPeople)),
          )) {
        splitWith = [for (final n in people) _matchPerson(n, knownPeople)];
      } else if (w.isNotEmpty) {
        noteParts.add(w);
      }
    }
  }
  final merchantRaw = _snapMerchant(said, knownMerchants);
  String? merchant;
  if (merchantRaw != null) {
    final entry = matchEntry(
      merchantRaw.toUpperCase(),
      income ? Direction.credit : Direction.debit,
    );
    // One of this person's own merchants keeps the spelling they use.
    final own = knownMerchants
        .where((k) => _key(k) == _key(merchantRaw))
        .firstOrNull;
    merchant = entry?.name ?? own ?? _title(merchantRaw);
    if (!fromWords) {
      categoryId =
          rememberedCategory?.call(merchant) ??
          entry?.category ??
          (income
              ? null
              : _voiceCategory(merchantRaw) ??
                    _voiceCategory(merchant.toLowerCase()));
    }
  }
  // Last: any category word said anywhere ("at the top 380").
  if (categoryId == null && !income) {
    categoryId = _voiceCategory(rest.replaceAll(RegExp(r'[\d.]+'), ' '));
  }
  // Money back from a place nobody knows is not pay.
  if (income && categoryId == null) {
    categoryId = refund ? 'other_income' : 'salary';
  }
  // The note: what is left once the fields are read, once each, without
  // repeating the shop or a person.
  final taken = {
    ...?merchant?.toLowerCase().split(' '),
    for (final n in splitWith) ...n.toLowerCase().split(' '),
  };
  final noteSeen = <String>{};
  final noteText = [
    for (final part in noteParts)
      if (part
              .split(' ')
              .where((w) => w.isNotEmpty && !taken.contains(w))
              .isNotEmpty &&
          noteSeen.add(part))
        part,
  ].join(', ');
  final newPeople = [
    for (final n in splitWith)
      if (!knownPeople.any((k) => _key(k) == _key(n))) n,
  ];
  // A merchant name that is only a category word ("coffee") is fine as the
  // name; a sentence with nothing but an amount has no merchant.
  return VoiceDraft(
    transcript: transcript,
    amount: amount,
    currency: currency,
    homeCurrency: home,
    merchant: merchant,
    categoryId: categoryId,
    categoryFromWords: fromWords,
    income: income,
    daysAgo: daysAgo,
    splitWith: income ? const [] : splitWith,
    paidBy: income ? null : paidBy,
    cardHint: cardHint,
    cardId: income ? null : cardId,
    cardCandidates: income ? const [] : cardCandidates,
    paidCash: paidCash,
    shares: income ? const {} : shares,
    note: noteText.isEmpty ? null : noteText,
    newPeople: income ? const [] : newPeople,
  );
}

/// [words] for a note: no numbers, and no framing word at either end ("the
/// team meeting" -> "team meeting", "flowers for mom" stays).
String _tidy(String words) {
  const edge = {
    'the',
    'a',
    'an',
    'my',
    'our',
    'some',
    'for',
    'on',
    'with',
    'at',
    'to',
    'just',
    'and',
    'of',
    'um',
    'uh',
  };
  final ws = words
      .replaceAll(RegExp(r'\b\d+(?:\.\d+)?\b'), ' ')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  while (ws.isNotEmpty && edge.contains(ws.first)) {
    ws.removeAt(0);
  }
  while (ws.isNotEmpty && edge.contains(ws.last)) {
    ws.removeLast();
  }
  return ws.join(' ');
}

/// Words that add nothing to a note ("order", "ride", "um").
const _noteStop = {
  'order',
  'orders',
  'ordered',
  'ride',
  'rides',
  'bill',
  'bills',
  'trip',
  'purchase',
  'stuff',
  'thing',
  'things',
  'item',
  'items',
  'had',
  'grabbed',
  'also',
  'really',
  'ok',
  'okay',
  'so',
  'yeah',
  'hey',
  'pulse',
  'split',
  'splitting',
  'shared',
  'share',
  'equally',
  'evenly',
  'each',
  'went',
  'go',
  'did',
  'do',
  'note',
  'comment',
  'saying',
  'say',
  'said',
};

/// [words] without the ones that add nothing to a note.
String _noteWords(String words) => words
    .split(' ')
    .where((w) => w.isNotEmpty && !_noteStop.contains(w))
    .join(' ');

/// True when [words] only name a category ("coffee", "groceries", "ice
/// cream"), so they file the payment and need no note.
bool _onlyCategory(String words) {
  bool one(String w) =>
      _voiceWords.values.any((l) => l.contains(w)) ||
      (matchCategory(w)?.exact ?? false);
  if (one(words)) return true;
  final ws = words.split(' ').where((w) => w.isNotEmpty);
  return ws.isNotEmpty && ws.every(one);
}

/// Words that name what was bought when said first with no place ("lunch
/// idc", "taxi home"): the name, and the words after it are the note.
const _thingFirst = {
  'lunch',
  'dinner',
  'breakfast',
  'brunch',
  'snack',
  'snacks',
  'meal',
  'taxi',
  'cab',
  'metro',
  'bus',
  'tram',
  'parking',
  'petrol',
  'fuel',
  'toll',
  'rent',
  'movie',
  'movies',
  'groceries',
  'grocery',
  'medicine',
  'recharge',
  'electricity',
  'flight',
  'hotel',
  'karak',
  'tea',
};

/// [words] as the shop (or thing bought) and the words after it: "din tai
/// fung idc" -> ("din tai fung", "idc"), "ikea new lamp" -> ("ikea", "new
/// lamp"). A dictionary shop, one of this person's shops or a well-known
/// chain must start [words]; with [generic], so may a word like "lunch".
/// Otherwise all of [words] is the name and the tail is empty.
(String, String) _shopHead(
  String words,
  List<String> known, {
  required bool generic,
}) {
  final ws = words.split(' ');
  if (ws.length < 2) return (words, '');
  final entry = matchEntry(words.toUpperCase());
  if (entry != null) {
    final nameWords = entry.name.toLowerCase().split(RegExp('[^a-z0-9]+'));
    for (var n = 1; n < ws.length; n++) {
      final head = ws.take(n).join(' ');
      if (matchEntry(head.toUpperCase())?.name != entry.name) continue;
      final tail = ws.skip(n).where((w) => !nameWords.contains(w));
      return (head, tail.join(' '));
    }
    return (words, '');
  }
  for (var n = ws.length - 1; n >= 1; n--) {
    final head = ws.take(n).join(' ');
    final chain = n >= 2 && _voiceWords.values.any((l) => l.contains(head));
    if (chain || known.any((k) => _key(k) == _key(head))) {
      return (head, ws.skip(n).join(' '));
    }
  }
  if (generic && _thingFirst.contains(ws.first)) {
    return (ws.first, ws.skip(1).join(' '));
  }
  return (words, '');
}

/// The people named right after a "with" in [rest] ("with kp", "with sam
/// and ali", "with k p"): their names, where "with" and the names start
/// and end in [rest], and the words after them. No names: an empty list.
(List<String>, (int, int), String) _peopleAfterWith(
  String rest,
  bool Function(String) person,
) {
  for (final m in RegExp(r'\bwith ').allMatches(rest)) {
    final tokens = RegExp(r'\S+').allMatches(rest.substring(m.end)).toList();
    final names = <String>[];
    var end = m.end;
    var i = 0;
    while (i < tokens.length) {
      // Spoken initials: "k p", "kay pee".
      var j = i;
      final letters = StringBuffer();
      while (j < tokens.length && j - i < 3) {
        final w = tokens[j][0]!;
        final l = w.length == 1 && RegExp('[a-z]').hasMatch(w)
            ? w
            : _letterNames[w];
        if (l == null) break;
        letters.write(l);
        j++;
      }
      String? name;
      if (j - i >= 2) {
        name = letters.toString();
      } else if (person(tokens[i][0]!)) {
        name = tokens[i][0]!;
        j = i + 1;
      }
      if (name == null) break;
      names.add(name);
      end = m.end + tokens[j - 1].end;
      i = j;
      if (i < tokens.length - 1 &&
          (tokens[i][0] == 'and' || tokens[i][0] == '&')) {
        i++;
      }
    }
    if (names.isNotEmpty) {
      return (names, (m.start, end), rest.substring(end).trim());
    }
  }
  return (const <String>[], (0, 0), '');
}

/// True when [words] are only a remark ("idc", "team dinner"): no amount,
/// no place, no day and nothing about splitting.
bool _plainNote(String words) =>
    words.trim().isNotEmpty &&
    !RegExp(
      r'\d|\b(?:at|in|from|to|for|on|split|paid|owes?|owe|yesterday|today|'
      r'aed|usd|eur|gbp|inr|sar)\b|@',
    ).hasMatch(words);

final _arabicScript = RegExp('[؀-ۿ]');
final _arabicDirhams = RegExp(
  '(?<![؀-ۿ])(?:دراهم|درهما|درهم|د\\.إ|د\\. إ)(?![؀-ۿ])',
);

/// [t] with Arabic-Indic and Persian digits as 0-9, the Arabic decimal mark
/// as "." and its thousands mark as ",", and, in Arabic text, dirhams as
/// "AED" and known shops by their Latin names.
String _latinForms(String t) {
  final b = StringBuffer();
  for (final r in t.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
    } else if (r == 0x066B) {
      b.write('.');
    } else if (r == 0x066C) {
      b.write(',');
    } else {
      b.writeCharCode(r);
    }
  }
  var out = b.toString();
  if (!_arabicScript.hasMatch(out)) return out;
  out = latinBrands(out).replaceAll(_arabicDirhams, ' AED ');
  return out;
}

/// Words written with a capital, lower-cased, leaving out the first word
/// and currency codes. Empty when small joining words are capitalised too
/// ("With", "AT"): title case or all capitals say nothing about names.
Set<String> _capitalisedWords(String t) {
  final words = RegExp(r"[A-Za-z][A-Za-z']*").allMatches(t).toList();
  final caps = <String>{};
  for (final (i, m) in words.indexed) {
    final w = m[0]!;
    if (w[0] != w[0].toUpperCase()) continue;
    final low = w.toLowerCase().replaceAll("'s", '').replaceAll("'", '');
    if (i > 0 && _joiningWords.contains(low)) return const {};
    if (i == 0) continue;
    if (RegExp(r'^(?:aed|usd|eur|gbp|inr|sar|i)$').hasMatch(low)) continue;
    caps.add(low);
  }
  return caps;
}

const _joiningWords = {
  'at',
  'with',
  'and',
  'for',
  'on',
  'in',
  'to',
  'from',
  'split',
  'the',
  'my',
};

/// "1.5" thousand as "1500"; "2.25" as "2250".
String _thousands(String n) {
  final v = double.parse(n) * 1000;
  return v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
}

/// "50 at carrefour no wait 60" -> "60 at carrefour": the amount said after
/// a correction replaces the last amount said before it.
String _corrected(String s) {
  final m = RegExp(
    r'\b(\d+(?:\.\d+)?)\b([^\d]*?) ?\b(?:no wait|wait no|no no|sorry|i mean|'
    r'actually|correction|make that|make it|scratch that|not that|no)\b'
    r'(?: (?:it was|it s|its|it is|that s|thats|it should be))?'
    r'(?: aed)? (\d+(?:\.\d+)?)\b',
  ).firstMatch(s);
  if (m == null) return s;
  return s.replaceRange(m.start, m.end, '${m[3]}${m[2]}').replaceAll(_ws, ' ');
}

/// Everyday spoken words the sheet-import aliases do not cover: generic
/// words ("lunch", "taxi"), food words that say a place is somewhere to eat
/// ("kitchen", "bakery", "diner"), and well-known chains.
const _voiceWords = <String, List<String>>{
  'dining': [
    'kitchen',
    'bakery',
    'bakehouse',
    'patisserie',
    'eatery',
    'cafeteria',
    'canteen',
    'steakhouse',
    'pizzeria',
    'trattoria',
    'noodles',
    'noodle',
    'ramen',
    'dumplings',
    'dumpling',
    'dim sum',
    'kebab',
    'kebabs',
    'bbq',
    'barbecue',
    'tandoor',
    'dhaba',
    'mandi',
    'wings',
    'tacos',
    'taco',
    'donuts',
    'doughnuts',
    'dessert',
    'desserts',
    'ice cream',
    'gelato',
    'juice',
    'smoothie',
    'takeaway',
    'takeout',
    'food',
    'restaurants',
    'pub',
    'shake shack',
    'tim hortons',
    'dunkin',
    'krispy kreme',
    'baskin robbins',
    'subway',
    'popeyes',
    'hardees',
    'texas chicken',
    'carluccios',
    'eataly',
    'pret',
    'wagamama',
    'chipotle',
    'taco bell',
    'black tap',
    'bait maryam',
    'logma',
    'parkers',
    'salt bae',
    'lunch',
    'dinner',
    'breakfast',
    'brunch',
    'snack',
    'snacks',
    'tea',
    'karak',
    'shawarma',
    'pizza',
    'burger',
    'meal',
    'eat',
    'eating',
    'restaurant',
    'cafe',
    'bistro',
    'grill',
    'diner',
    'sushi',
    'falafel',
    'biryani',
    'din tai fung',
    'pf changs',
    'cheesecake factory',
    'five guys',
    'texas roadhouse',
    'nandos',
    'zuma',
    'ravi',
    'al safadi',
    'allo beirut',
    'operation falafel',
    'set al sham',
    'karak house',
    'paul',
    'salt',
    'wingstop',
    'jollibee',
    'chilis',
    'applebees',
    'ihop',
    'pizza express',
    'la petite maison',
    'coya',
    'nobu',
  ],
  'groceries': [
    'grocery',
    'vegetables',
    'fruits',
    'milk',
    'bread',
    'viva',
    'emirates coop',
    'emirates co op',
    'union coop',
    'al maya',
    'grandiose',
    'kibsons',
    'west zone',
    'nesto',
    'geant',
    'choithrams',
    'spinneys',
    'waitrose',
    'lulu',
    'carrefour',
    'instashop',
    'supermarket',
    'hypermarket',
    'baqala',
    'grocery store',
  ],
  'transport': [
    'cab',
    'taxi',
    'bus',
    'metro',
    'tram',
    'toll',
    'diesel',
    'rta',
    'nol',
    'parking',
    'petrol',
    'fuel',
    'emarat',
  ],
  'entertainment': [
    'movie',
    'movies',
    'film',
    'cinema',
    'concert',
    'bowling',
    'ski dubai',
    'global village',
    'the top',
    'burj khalifa',
    'dubai parks',
    'img worlds',
    'wild wadi',
    'aquaventure',
    'dubai frame',
    'museum of the future',
    'novo',
    'roxy',
    'vox',
    'reel cinemas',
    'arcade',
    'theme park',
    'waterpark',
  ],
  'health': [
    'pharmacy',
    'medicine',
    'doctor',
    'clinic',
    'hospital',
    'gym',
    'fitness first',
    'gymnation',
    'golds gym',
    'dentist',
    'life pharmacy',
    'boots',
    'aster',
  ],
  'shopping': [
    'clothes',
    'shoes',
    'shirt',
    'shirts',
    'gift',
    'gifts',
    'flowers',
    'florist',
    'bouquet',
    'amazon',
    'noon',
    'max',
    'h m',
    'hm',
    'h and m',
    'zara',
    'splash',
    'centrepoint',
    'centerpoint',
    'namshi',
    'shein',
    'mango',
    'uniqlo',
    'nike',
    'adidas',
    'sephora',
    'daiso',
  ],
  'utilities': ['dewa', 'sewa', 'addc', 'electricity', 'water bill'],
  'telecom': [
    'recharge',
    'du',
    'etisalat',
    'e and',
    'e&',
    'virgin mobile',
    'mobile bill',
    'phone bill',
    'internet',
  ],
  'travel': ['flight', 'flights', 'fly', 'hotel', 'visa', 'airline'],
  'rent': ['rent'],
};

String? _voiceCategory(String words) {
  const map = _voiceWords;
  final w = ' $words ';
  final squashed = _letters(words);
  for (final e in map.entries) {
    for (final k in e.value) {
      if (w.contains(' $k ')) return e.key;
      // A name run together or split apart ("dintai fung"): whole names only.
      if (k.contains(' ') && squashed == _letters(k)) return e.key;
    }
  }
  return null;
}

String _clean(String s) => s
    .replaceAll(_filler, ' ')
    .replaceAll(RegExp(r'\b\d+(?:\.\d+)?\b'), ' ')
    .replaceAll(_ws, ' ')
    .trim();

String _title(String s) => s
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map(
      (w) => w.length <= 2 && !RegExp('[aeiouAEIOU]').hasMatch(w)
          ? w.toUpperCase()
          : '${w[0].toUpperCase()}${w.substring(1)}',
    )
    .join(' ');

/// "kp and ali equally at vox" -> [kp, ali].
List<String> _names(String list) {
  final cut = _nameStop.firstMatch(list);
  final part = cut == null ? list : list.substring(0, cut.start);
  final out = <String>[];
  for (final raw in part.split(RegExp(r'\s*(?:,|&|\band\b)\s*'))) {
    var n = raw.trim();
    if (n.isEmpty || _notNames.contains(n)) continue;
    // Spoken initials: "kay pee" -> "kp", "k p" -> "kp".
    final ws = n.split(' ');
    if (ws.length > 1 &&
        ws.every((w) => w.length == 1 || _letterNames.containsKey(w))) {
      n = ws.map((w) => _letterNames[w] ?? w).join();
    }
    out.add(n);
  }
  return out;
}

String _key(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// The known person [heard] most likely is; else [heard] in display case
/// (short initials in capitals: "KP").
String _matchPerson(String heard, List<String> known) {
  final k = _key(heard);
  for (final p in known) {
    if (_key(p) == k) return p;
  }
  // Initials of a full name: "kp" for "Krishna Prasad".
  for (final p in known) {
    final initials = p
        .trim()
        .split(_ws)
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toLowerCase())
        .join();
    if (initials.length > 1 && initials == k) return p;
  }
  // First name of a known full name.
  for (final p in known) {
    final first = p.trim().split(_ws).first;
    if (_key(first) == k && k.length >= 3) return p;
  }
  // One letter off, for longer names ("ally" / "ali" stays different).
  if (k.length >= 4) {
    for (final p in known) {
      if (_editDistance(_key(p), k) <= 1) return p;
    }
  }
  // Sounds the same ("rawhole" is Rahul, "sarah" Sara), same first letter.
  if (k.length >= 4) {
    for (final p in known) {
      final pk = _key(p);
      if (pk.length >= 3 && pk[0] == k[0] && _soundKey(pk) == _soundKey(k)) {
        return p;
      }
    }
  }
  // Initials ("kp", "jd") in capitals; a short name ("ali") stays a name.
  if (k.length <= 2 || (k.length <= 4 && !RegExp('[aeiouy]').hasMatch(k))) {
    return k.toUpperCase();
  }
  return _title(heard);
}

int _editDistance(String a, String b) {
  if ((a.length - b.length).abs() > 1) return 2;
  final prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    var diag = prev[0];
    prev[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final tmp = prev[j];
      prev[j] = [
        prev[j] + 1,
        prev[j - 1] + 1,
        diag + (a[i - 1] == b[j - 1] ? 0 : 1),
      ].reduce((x, y) => x < y ? x : y);
      diag = tmp;
    }
  }
  return prev[b.length];
}

/// Whether [text], in small letters, holds a known way a shop is misheard
/// ("advance" for "at Vox").
bool voiceKnownMishearing(String text) =>
    _spokenAnywhere.values.any((l) => l.any((w) => ' $text '.contains(' $w ')));

// ---- what recognisers get wrong about UAE merchants --------------------------------

/// Spoken forms a recogniser writes for UAE merchants, fixed anywhere in the
/// sentence. Only forms that are never ordinary words: "career" (Careem) or
/// "karim" (a friend's name) are fixed only where a place is said, below.
const _spokenAnywhere = <String, List<String>>{
  'carrefour': [
    'k4',
    'k 4',
    'k four',
    'kay four',
    'car four',
    'car for',
    'carry four',
    'carrie four',
    'care four',
    'cara four',
    'carre four',
    'kar four',
    'carrefore',
    'carrefor',
    'kerfur',
    'carfour',
    'carrefours',
    'care for',
    'kara for',
    'karafor',
    'karafur',
    'kerafura',
    'karafool',
    'karapool',
    'karapoor',
    'karpur',
    'careful',
    'taraful',
    'californ',
    'cata for',
    'carafur',
    'carafor',
    'carefur',
    'gerefur',
    'geirafur',
    'guarrafur',
  ],
  // "at" run into the next word.
  'at carrefour': ['akara for', 'akarafur', 'akafor', 'atkarpur', 'atkarafor'],
  'at vox': ['advance', 'at varx', 'at vax', 'at vocks', 'advoc', 'advox'],
  'at din tai fung': ['adntai fung', 'add in tai fung', 'at in tai fung'],
  'at set al sham': [
    'adset al shem',
    'atset al shem',
    'had set al shem',
    'adset al sham',
    'atset al sham',
    'had set al sham',
  ],
  'set al sham': ['set al shem', 'set al shaam', 'sat al sham'],
  'at reel cinemas': ['are real cinemas', 'are reel cinemas'],
  'reel cinemas': ['real cinemas', 'real cinema', 'reel cinema'],
  'at adnoc': ['adadna', 'ad adnoc', 'at a knock', 'at a narc', 'eted knock'],
  'at nandos': ['adnandos', 'ad nandos'],
  'dewa bill': ['do a bill', 'duabil', 'do a bil', 'dewa bil'],
  'du bill': ['do bill', 'doo bill', 'due bill'],
  'e and bill': ['e in bill', 'eand bill', 'e n bill'],
  'etisalat': [
    'eddis ellot',
    'eddy zellet',
    'erizalad',
    'erizalat',
    'et is alit',
    'eddie salat',
    'etisalad',
    'etisalet',
  ],
  'salik top up': [
    'select top up',
    'sally top up',
    'salic top up',
    'saliktop up',
  ],
  'karak house': [
    'kerak house',
    'carrag house',
    'karag house',
    'carrek house',
    'carrack house',
    'karak houses',
    'carreck house',
    'garrack house',
    'kerrek house',
  ],
  'karak': [
    'kerak',
    'carrek',
    'carrack',
    'carrick',
    'carrak',
    'carret',
    'carrex',
    'carrexix',
    'karek',
  ],
  'allo beirut': [
    'allow bearoot',
    'alo beirut',
    'alobarut',
    'allo bayrut',
    'allow beirut',
  ],
  'costa': ['casta', 'caster', 'costa s', 'at cast'],
  'ravi': ['rabi', 'raavi'],
  'zuma': ['suma', 'zumar', 'zooma'],
  'nobu': ['nabu', 'naba', 'noboo'],
  'la petite maison': [
    'la petit mason',
    'lapati mason',
    'la petite mason',
    'la petit maison',
  ],
  'coya': ['koia', 'koya'],
  'chilis': ['chiles', 'chilli s', 'chillis'],
  'kibsons': ['gibsons', 'kibson', 'kibbsons'],
  'emirates coop': ['emirates go up', 'emirates co op', 'emirates cop'],
  'emarat': ['emaret', 'himarat', 'emirit', 'emarate'],
  'nol card': [
    'narl card',
    'null card',
    'nal car',
    'nile card',
    'nal card',
    'noll card',
  ],
  'rta': ['arti a', 'r t a', 'are t a'],
  'jollibee': ['jarby', 'jalibu', 'jalabi', 'jolly bee', 'jollibe'],
  'pf changs': [
    'b f chance',
    'pff chunks',
    'p f changs',
    'p f chang',
    'pf chang',
    'b f changs',
  ],
  'shake shack': ['sheik chak', 'sheikh shak', 'shake shak', 'sheikh shack'],
  'uber': ['ubert', 'oober'],
  'wingstop': ['wing stopped', 'wing stop', 'wings stop'],
  'shawarma': ['shawama', 'shwarma', 'shawarmah'],
  'recharge': ['we charge', 'richarge'],
  'on clothes': ['unclosed'],
  'today': ['to day'],
  'by card': ['bicarden', 'by carden', 'by card in'],
  'parking': ['barking'],
  'water bill': ['what are bill', 'what a bill', 'water bil'],
  'gym': ['jim'],
  'five guys': ['five guy', '5 guy'],
  'petrol at adnoc': [
    'petroleted knock',
    'petroletted knock',
    'petrol a knock',
  ],
  'at spinneys': ['ad spin', 'at spin', 'ad spinneys'],
  'flydubai': [
    'fly to by',
    'fly do by',
    'fly dubai',
    'fly two by',
    'applied you by',
  ],
  'booking com': ['hooking dot com', 'booking dot com', 'booking com'],
  'anghami': ['anhammy', 'and homi', 'and hammy', 'an hami', 'anghamy'],
  'ski dubai': ['skied to buy', 'ski to buy', 'sky dubai', 'skee dubai'],
  'dubai duty free': [
    'dubai duri free',
    'dubai durifi',
    'dubai duty fee',
    'dubai do t free',
  ],
  'operation falafel': [
    'operation falafil',
    'operation palapa',
    'operation palapo',
    'operation felafel',
  ],
  'boots': ['boot s'],
  'lulu': ['lou lou', 'lu lu', 'loo loo', 'lulu s'],
  'spinneys': ['spinnys', 'spinnies', 'spinney s', 'spinny s'],
  'choithrams': ['choith rams', 'choice rams', 'choitrams', 'choitram'],
  'talabat': ['tala bat', 'tallah bat', 'talla bat', 'talabot', 'tala but'],
  'deliveroo': ['deliver roo', 'deliveru', 'delivery roo'],
  'starbucks': ['star bucks', 'star box'],
  'mcdonalds': ['mc donalds', 'mac donalds', 'mcdonald s', 'mac donald s'],
  'kfc': ['k f c', 'kay ef see'],
  'adnoc': [
    'added noc',
    'add noc',
    'ad noc',
    'ad knock',
    'add knock',
    'adnock',
    'at knock',
    'ad nok',
    'a narc',
    'adnak',
    'adnok',
  ],
  'enoc': ['e knock', 'enock', 'ee knock', 'enoch'],
  'eppco': ['epco', 'ep co'],
  'waitrose': ['wait rose', 'weight rose', 'waitroses'],
  'ikea': ['i kia', 'eye kia', 'ikia', 'i kea'],
  'instashop': ['insta shop', 'in starshop', 'starshop', 'insta shops'],
  'union coop': ['union co op', 'union co-op', 'union cop'],
  'west zone': ['westzone', 'west zones'],
  'vox cinemas': [
    'varx',
    'vocks',
    'box cinemas',
    'box cinema',
    'fox cinemas',
    'fox cinema',
    'vox cinema',
  ],
  'zomato': ['zo mato', 'zomatoes'],
  'salik': ['salic', 'sallick', 'sali k'],
  'namshi': ['nam she', 'namshee'],
  'noon': ['noon com', 'noon dot com'],
};

/// Fixed only as the place ("at career" is Careem; "split with karim" stays
/// Karim).
const _spokenAsPlace = <String, List<String>>{
  'careem': ['career', 'kareem', 'karim', 'careen', 'car em', 'kerim'],
  'dewa': ['diva', 'deewa', 'dewar'],
  'etisalat': ['etisa lat', 'it is a lat', 'etisalaat'],
  'du': ['do', 'dew', 'due'],
  'nol': ['knoll', 'noll', 'null'],
  'vox cinemas': ['box', 'fox', 'vox', 'vaux', 'vax', 'vocks'],
  'shein': ['she in', 'shean'],
  'geant': ['jean', 'giant'],
  'nesto': ['nesto s', 'nest o'],
};

String _fixSpokenMerchants(String s) {
  for (final e in _spokenAnywhere.entries) {
    for (final v in e.value) {
      s = s.replaceAll(' $v ', ' ${e.key} ');
    }
  }
  return s;
}

/// Letters only, for comparing spellings.
String _letters(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z]'), '');

/// A wider list for the recogniser's second reading of a sentence (see
/// OfflineAsrEngine.decodeAll): UAE places beyond the first hint list and
/// the words of a payment, leaned on more gently.
const voiceSecondPassHints = [
  'VOX',
  'DIRHAM',
  'FILS',
  ..._voiceNames,
  'ZARA',
  'BOOKING',
  'RENT',
  'PARKING',
  'GROCERIES',
  'DINNER',
  'LUNCH',
  'YESTERDAY',
  'CARD',
  'CASH',
  'FORTY',
  'EIGHTY',
  'THIRTY',
];

/// How sure a reading is that it is a whole payment: an amount matters
/// most, then a category, then a place. Used to pick among the readings of
/// one sentence.
int voiceDraftScore(VoiceDraft d) =>
    (d.amount != null ? 4 : 0) +
    (d.categoryId != null ? 2 : 0) +
    (d.merchant != null ? 1 : 0);

/// [voiceDraftScore], with a tie broken toward a reading that splits only
/// with people already in Splits: "KP paid 100 at VOX" over "Gay B paid 100
/// at VOX" when KP is a known friend (both are equally whole payments).
int voiceDraftScoreFor(VoiceDraft d, List<String> knownPeople) {
  final known = {for (final p in knownPeople) p.trim().toLowerCase()};
  final allKnown =
      d.isSplit &&
      d.splitWith.every((p) => known.contains(p.trim().toLowerCase()));
  return voiceDraftScore(d) * 2 + (allKnown ? 1 : 0);
}

/// Places people say that the card-statement dictionary does not name, so
/// a misheard "jolibit" or "operation falafa" can still find them.
const _voiceNames = [
  'Jollibee',
  'Wingstop',
  'Operation Falafel',
  'Karak House',
  'Allo Beirut',
  'Al Safadi',
  'Set Al Sham',
  'Din Tai Fung',
  'Zuma',
  'Nobu',
  'Coya',
  'La Petite Maison',
  'PF Changs',
  'Five Guys',
  'Kibsons',
  'Instashop',
  'Emarat',
  'ENOC',
  'Anghami',
  'Shahid',
  'Boots',
  'Costa',
  'Ravi',
  'Spinneys',
  'Carrefour',
  'Choithrams',
  'Talabat',
  'Deliveroo',
  'Reel Cinemas',
  'VOX Cinemas',
  'Sharaf DG',
  'Fitness First',
  'Life Pharmacy',
  'Aster Pharmacy',
  'Shake Shack',
  'Tim Hortons',
  'Starbucks',
  'Pizza Express',
  'Cheesecake Factory',
  'Texas Roadhouse',
  'Virgin Megastore',
  'Home Centre',
  'Global Village',
  'Ski Dubai',
  'Dubai Duty Free',
  'Emirates Coop',
  'Union Coop',
];

/// Spoken names of dictionary merchants whose card name differs
/// ("e&" is said "etisalat").
const _spokenNames = [
  'etisalat',
  'emirates nbd',
  'nandos',
  'mcdonalds',
  'dominos',
  'dunkin donuts',
  'amazon',
  'aster pharmacy',
  'vox',
  'reel cinemas',
  'home centre',
  'jumbo',
  'sharaf dg',
];

/// A rough sound key: what is left of a name once vowels and the letters
/// that sound alike are folded together, so "talibat" and "talabat",
/// "karim" and "careem", "edisalet" and "etisalat" share a key.
String _soundKey(String s) {
  var t = _letters(s);
  if (t.isEmpty) return t;
  t = t
      .replaceAll('ph', 'f')
      .replaceAll('th', 't')
      .replaceAll('ch', 'j')
      .replaceAll('sh', 'j')
      .replaceAll('ck', 'k')
      .replaceAll('gh', 'k')
      .replaceAll('x', 'ks');
  const fold = {
    'b': 'p',
    'd': 't',
    'g': 'k',
    'c': 'k',
    'q': 'k',
    'v': 'f',
    'w': '',
    'h': '',
    'y': '',
    'z': 's',
  };
  final first = t[0];
  final out = StringBuffer();
  // A leading vowel is kept ("uber", "aster", "union").
  if ('aeiou'.contains(first)) out.write('a');
  String? last;
  for (final ch in t.split('')) {
    if ('aeiou'.contains(ch)) {
      last = null;
      continue;
    }
    final f = fold[ch] ?? ch;
    if (f.isEmpty || f == last) continue;
    out.write(f);
    last = f;
  }
  return out.toString();
}

/// Words that are never part of a merchant name.
final _notPlace = RegExp(
  r'^(?:bill|order|ride|top|up|membership|tickets?|groceries|grocery|'
  r'dinner|lunch|breakfast|coffee|medicine|petrol|fuel|parking|credit|card|'
  r'shoes|sofa|rent|haircut|airport|the|for|on|at|in|ed|d)$',
);

/// The place as said, or the merchant it most likely is: a place-only
/// alias, then the closest of this person's own merchants or the built-in
/// UAE list, by spelling (one or two letters off) or by sound ("talibat",
/// "edisalet", "choy rams"). Only one to three words of the place are
/// compared, so "kareem ride" finds Careem and "etisalat bill" Etisalat.
String? _snapMerchant(String? raw, List<String> known) {
  if (raw == null) return null;
  for (final e in _spokenAsPlace.entries) {
    if (e.value.contains(raw)) return e.key;
  }
  // Already a known merchant: keep it.
  if (matchEntry(raw.toUpperCase()) != null) return raw;
  final candidates = <String>{
    ...known,
    for (final e in merchantDictionary) e.name,
    ..._spokenNames,
    ..._voiceNames,
  }.where((n) => _letters(n).length >= 3).toList();

  var words = raw.split(' ').where((w) => w.isNotEmpty).toList();
  // "at" run into the name: "atset al shem", "adset al shem" are
  // "set al shem".
  if (words.isNotEmpty &&
      words.first.length > 4 &&
      RegExp('^(?:at|ad|et|ar|ak|a)').hasMatch(words.first) &&
      matchEntry(words.first.toUpperCase()) == null) {
    final drop = RegExp('^(?:at|ad|et|ar|ak|a)').firstMatch(words.first)![0]!;
    final cut = [words.first.substring(drop.length), ...words.skip(1)];
    final again = _snapMerchant(cut.join(' '), known);
    if (again != null && again != cut.join(' ')) return again;
  }
  String? best;
  var bestScore = 1.0;
  for (var len = words.length < 3 ? words.length : 3; len >= 1; len--) {
    // From the first word only: "blue moon store" is not "store".
    for (var i = 0; i + len <= words.length && i < 1; i++) {
      final part = words.sublist(i, i + len);
      // The words after the name must be ones like "bill" or "ride".
      if (!words.sublist(i + len).every(_notPlace.hasMatch)) continue;
      if (part.every(_notPlace.hasMatch)) continue;
      if (_notPlace.hasMatch(part.first) || _notPlace.hasMatch(part.last)) {
        continue;
      }
      final window = part.join(' ');
      final key = _letters(window);
      if (key.length < 4) continue;
      final sound = _soundKey(window);
      for (final name in candidates) {
        final k = _letters(name);
        // By spelling.
        if (k.length >= 5 && (k.length - key.length).abs() <= 2) {
          final d = _editDistanceAny(k, key);
          final score = d / k.length;
          if (d <= 2 && score <= 0.25 && score < bestScore) {
            bestScore = score;
            best = name;
          }
        }
        // By sound: same key, or one sound off for longer keys.
        final ks = _soundKey(name);
        if (ks.length < 3 || (ks.length - sound.length).abs() > 1) continue;
        final d = _editDistanceAny(ks, sound);
        final ok =
            d == 0 ||
            (d == 1 &&
                ks.length >= 4 &&
                sound.length >= 4 &&
                ks[0] == sound[0]);
        if (!ok) continue;
        // And still spelt roughly alike: "operation" is not "uber eats".
        final spelt =
            _editDistanceAny(k, key) /
            (k.length > key.length ? k.length : key.length);
        if (spelt > (d == 0 ? 0.7 : 0.5)) continue;
        final score = 0.1 + d * 0.2;
        if (score < bestScore) {
          bestScore = score;
          best = name;
        }
      }
    }
  }
  return best ?? raw;
}

int _editDistanceAny(String a, String b) {
  final prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    var diag = prev[0];
    prev[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final tmp = prev[j];
      final sub = diag + (a[i - 1] == b[j - 1] ? 0 : 1);
      final ins = prev[j - 1] + 1;
      final del = prev[j] + 1;
      prev[j] = sub < ins ? (sub < del ? sub : del) : (ins < del ? ins : del);
      diag = tmp;
    }
  }
  return prev[b.length];
}

// ---- when the person has finished -------------------------------------------------

/// Words a sentence never ends on: the person is still talking.
final _danglingEnd = RegExp(
  r'\b(?:at|in|on|for|with|and|split|splitting|between|paid|by|from|to|the|a|'
  r'an|of|aed|dirhams?|dhs?|point|hundred|thousand|share|shared|among|me)$',
);

/// True when [text] already reads as a whole payment ("50 at Carrefour",
/// "100 at VOX split with KP equally") and does not end mid-phrase, so a
/// short pause can end listening. Anything else gets a longer pause.
bool voiceSentenceComplete(String text, {List<String> knownPeople = const []}) {
  final t = text
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(_ws, ' ')
      .trim();
  if (t.isEmpty || _danglingEnd.hasMatch(t)) return false;
  final d = parseVoiceEntry(text, knownPeople: knownPeople, spoken: true);
  if (d.amount == null) return false;
  if (d.merchant == null && d.categoryId == null) return false;
  // "split" said but nobody named yet.
  if (_splitWord.hasMatch(t) && d.splitWith.isEmpty) return false;
  return true;
}

// ---- hints for the recogniser -----------------------------------------------------

/// UAE merchants people say most, so the recogniser spells them right.
const voiceMerchantHints = [
  'Carrefour',
  'Lulu',
  'Spinneys',
  'Choithrams',
  'Waitrose',
  'Union Coop',
  'Talabat',
  'Deliveroo',
  'Careem',
  'Noon',
  'Amazon',
  'VOX Cinemas',
  'Starbucks',
  'ADNOC',
  'ENOC',
  'Salik',
  'DEWA',
  'Etisalat',
  'du',
  'IKEA',
  'Instashop',
  'Zomato',
  'Uber',
  'Nol',
  'Namshi',
  'Shein',
  'Tabby',
  'Tamara',
  'McDonalds',
  'KFC',
  'Nandos',
  'Shake Shack',
  'Costa',
  'Tim Hortons',
  'Emirates',
  'flydubai',
  'Dubai Mall',
  'Mall of the Emirates',
  'Ace',
  'West Zone',
  'Nesto',
  'Geant',
  'Al Maya',
  'Viva',
  'Apple',
  'Sharaf DG',
  'Emax',
  'Jumbo',
  'Daiso',
  'Max',
  'Centrepoint',
  'Home Centre',
  'Pharmacy',
];

/// What the recogniser is told to expect: the people you split with and
/// your own merchants first (they matter most), then the UAE list and the
/// words of a payment.
List<String> voiceHints({
  List<String> people = const [],
  List<String> merchants = const [],
  List<String> cards = const [],
}) {
  final out = <String>[];
  final seen = <String>{};
  for (final h in [
    ...people,
    ...cards,
    ...merchants,
    'AED',
    'dirhams',
    'split',
    'split with',
    'equally',
    'paid',
    ...voiceMerchantHints,
  ]) {
    final k = h.trim().toLowerCase();
    if (k.isNotEmpty && seen.add(k)) out.add(h.trim());
  }
  return out.take(100).toList();
}

/// This person's merchants, most used first (at most [limit]).
List<String> frequentMerchants(Iterable<String> names, {int limit = 40}) {
  final count = <String, int>{};
  final display = <String, String>{};
  for (final n in names) {
    final k = n.trim().toLowerCase();
    if (k.isEmpty) continue;
    count[k] = (count[k] ?? 0) + 1;
    display.putIfAbsent(k, () => n.trim());
  }
  final keys = count.keys.toList()
    ..sort((a, b) => count[b]!.compareTo(count[a]!));
  return [for (final k in keys.take(limit)) display[k]!];
}
