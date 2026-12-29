// Numbers as they are said in Arabic (Gulf, Egyptian, Levantine), Hindi and
// Hinglish, however they are spelt.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_lexicon.dart';
import 'package:pulse/core/engine/voice_words.dart';

/// The number that is the whole of [text].
double? whole(String text) {
  final t = voiceTokens(text);
  final n = voiceNumberAt(t, 0);
  return n == null || n.$1 != t.length ? null : n.$2;
}

void all(Map<num, String> cases) {
  for (final e in cases.entries) {
    for (final w in e.value.split('|')) {
      expect(whole(w), e.key, reason: w);
    }
  }
}

void main() {
  test('Arabic teens in every accent', () {
    all({
      11: 'حداشر|احدعش|حدعشر|دعش|إحدعش|احداشر',
      12: 'اثنعش|اتناشر|اطنعش|طنعش|تناشر|اثنا عشر|اثناعشر',
      13: 'ثلاثطعش|ثلتعش|تلتاشر|تلاتاشر|تلطعش|تلتطعش|ثلاثة عشر|ثلثطعش',
      14: 'اربعتعش|أربعطعش|اربعتاشر|أربعطاشر|أربعة عشر',
      15: 'خمستعش|خمسطعش|خمستاشر|خمسطاشر|خمسة عشر|خمصطعش',
      16: 'ستعش|سطعش|ستاشر|سطاشر|ستة عشر|ستطعش',
      17: 'سبعتعش|سبعطعش|سبعتاشر|سبعطاشر|سبعة عشر',
      18: 'ثمنتعش|ثمنطعش|تمنتاشر|تمنطاشر|تمنطعش|ثمانية عشر|ثمانتعش',
      19: 'تسعتعش|تسعطعش|تسعتاشر|تسعطاشر|تسعة عشر',
    });
  });
  test('Arabic 21 to 99, joined with "and"', () {
    const ones = [
      '', 'واحد', 'اثنين', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', //
      'ثمانية', 'تسعة',
    ];
    const egyptian = [
      '', 'واحد', 'اتنين', 'تلاتة', 'أربعة', 'خمسة', 'ستة', 'سبعة', //
      'تمنية', 'تسعة',
    ];
    const tens = {
      20: 'عشرين|عشرون', 30: 'ثلاثين|تلاتين|ثلاثون', 40: 'أربعين|اربعين', //
      50: 'خمسين', 60: 'ستين', 70: 'سبعين', 80: 'ثمانين|تمانين', 90: 'تسعين',
    };
    for (final t in tens.entries) {
      for (final w in t.value.split('|')) {
        expect(whole(w), t.key, reason: w);
        for (var i = 1; i < 10; i++) {
          for (final o in [ones[i], egyptian[i]]) {
            expect(
              voiceNumberAt(voiceTokens('$o و$w درهم'), 0)?.$2,
              t.key + i,
              reason: '$o و$w',
            );
          }
        }
      }
    }
  });
  test('Arabic hundreds and thousands', () {
    all({
      100: 'مية|مئة|مائة|ميه',
      200: 'ميتين|متين|مئتين|مائتين|مئتان',
      300: 'ثلاثمية|تلتمية|ثلثمية|تلاتمية|ثلاثمئة|ثلاثمائة|ثلاث مية|تلتميت',
      400: 'أربعمية|ربعمية|اربعميت|أربع مئة|أربعمئة',
      500: 'خمسمية|خمسميت|خمسمئة|خمس مية',
      600: 'ستمية|ستميت|ستمئة|ست مية',
      700: 'سبعمية|سبعميت|سبعمئة',
      800: 'ثمنمية|تمنمية|ثمانمية|ثمانمئة|تمن مية',
      900: 'تسعمية|تسعميت|تسعمئة',
      280: 'متين وتمانين|ميتين وثمانين',
      118: 'مية وثمنتعش|مية وتمنتاشر',
      365: 'ثلاثمية وخمسة وستين|تلتمية وخمسة وستين',
      1000: 'ألف',
      2000: 'ألفين',
      1200: 'ألف وميتين|ألف ومتين',
      1500: 'ألف وخمسمية|ألف ونص',
      3000: 'ثلاثة آلاف|تلات تلاف|ثلاث تالاف|تلتلاف',
      3500: 'ثلاثة آلاف ونص|ثلاثة آلاف وخمسمية',
      5000: 'خمس تلاف|خمسة آلاف|خمستلاف',
      8000: 'تمن تلاف|ثمانية آلاف|ثمان تالاف',
      10500: 'عشرة آلاف وخمسمية',
      18000: 'ثمنتعش ألف|تمنتاشر ألف|ثمانية عشر ألف',
      25000: 'خمسة وعشرين ألف',
      100000: 'مية ألف',
      2000000: 'مليونين|اثنين مليون',
    });
    for (final w in ['بثمنتعش', 'بحداشر', 'بمتين', 'بتلتمية']) {
      final u = voiceUnits(voiceTokens('$w درهم'), noNames);
      expect(u.first.number, isNotNull, reason: w);
    }
  });
  test('Hindi 1 to 99 in every spelling the app knows', () {
    // Each spelling means one number, alone before "sau" or a currency.
    vxHi.forEach((w, v) {
      final n = voiceNumberAt(voiceTokens('$w रुपये'), 0);
      expect(n?.$2, v, reason: w);
    });
    expect(
      {for (final v in vxHi.values) v.toInt()},
      {for (var i = 1; i < 100; i++) i},
    );
  });
  test('Hindi and Hinglish as people write them', () {
    all({
      18: 'atthaarah|athaarah|अट्ठारह',
      29: 'untees|unattis|उनत्तीस',
      35: 'paintees|pentis|पैंतीस',
      39: 'untaalees|उन्तालीस|उनतालीस',
      43: 'taintaalis|tetalis|तेंतालीस',
      49: 'unchaas|unanchas|उनचास',
      55: 'pachpan|पचपन',
      66: 'chhiyaasath|chiyasath|छियासठ',
      69: 'unhattar|उनहत्तर',
      76: 'chhehattar|chhihattar|छिहत्तर|छहत्तर',
      79: 'unasi|unnasi|उन्नासी',
      89: 'navasi|nawasi|नवासी',
      99: 'ninyanve|ninyaanve|निन्यानवे|निन्यानबे',
      150: 'dedh sau|derh sau|डेढ़ सौ',
      250: 'dhai sau|dhaai sau|ढाई सौ',
      350: 'saadhe teen sau|साढ़े तीन सौ',
      125: 'sava sau|सवा सौ',
      175: 'paune do sau|पौने दो सौ',
      299: 'do sau ninyanave|दो सौ निन्यानवे',
      1400: 'chaudah sau|चौदह सौ',
      1500: 'dedh hazaar|pandrah sau|डेढ़ हज़ार',
      42000: 'bayaalis hazaar|बयालीस हज़ार',
      500000: 'paanch lakh|पाँच लाख',
      150000: 'dedh lakh|डेढ़ लाख',
    });
  });
  test('English numbers in Hindi letters', () {
    all({
      14: 'फोर्टीन',
      26: 'ट्वेंटी सिक्स',
      45: 'फोर्टी फाइव',
      64: 'सिक्सटी फोर',
      89: 'एटी नाइन',
      32: 'थर्टी टू',
      1400: 'फोर्टीन हंड्रेड',
      800: 'एट हंड्रेड',
      45000: 'फोर्टी फाइव थाउजेंड',
      200: 'टू हंड्रेड',
    });
    expect(voiceTokens('टैक्सी टू द हॉस्पिटल')[1], 'to');
  });
}

final noNames = VoiceNames(const VoiceContext());
