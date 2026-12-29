import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_intent_model.dart';
import 'package:pulse/core/engine/voice_understand.dart';
import 'package:pulse/core/utils/app_clock.dart';

import 'voice_intent_score.dart';

/// What the app's own model and rules make of a spoken sentence, in each
/// language, and what they ask instead of guessing. Today is Thursday
/// 24 December 2026; the people, cards and accounts are in
/// `intent/world.json`.
/// Money sent to someone or somewhere is a payment out, not a move.
const _sentAwayWords = [
  '2100 bank transfer to India',
  'transferred 500 to my brother',
  'bank transfer of 900 to Rahul',
  'transfer 700 to ravi from wio',
];

void main() {
  late VoiceIntentModel model;
  late VoiceContext ctx, fresh;

  setUpAll(() {
    AppClock.source = () => DateTime.parse('2026-12-24T08:00:00Z');
    model = VoiceIntentModel.fromBytes(
      File(VoiceIntentModel.asset).readAsBytesSync(),
    );
    final world = jsonDecode(
      File('test/voice/intent/world.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    ctx = contextOfWorld(world, hasLast: true);
    fresh = contextOfWorld(world, hasLast: false);
  });
  tearDownAll(() => AppClock.source = DateTime.now);

  VoiceCommand hear(String t) => understandVoice(t, ctx, model: model);

  String num2(double? v) => v == null
      ? '-'
      : v == v.roundToDouble()
      ? '${v.round()}'
      : v.toStringAsFixed(2);

  /// The command in one line: what is wanted, then only what was said.
  String brief(VoiceCommand c) {
    final b = <String>[intentName(c)];
    for (final d in c.drafts) {
      b.add(
        [
          num2(d.amount),
          d.currency,
          ?d.merchant,
          if (d.daysAgo > 0) '-${d.daysAgo}d',
          if (d.splitWith.isNotEmpty) 'with ${d.splitWith.join('+')}',
          if (d.paidBy != null) 'by ${d.paidBy}',
          for (final e in d.shares.entries) '${e.key}=${num2(e.value)}',
          ?d.cardId,
        ].join(' '),
      );
    }
    final k = c.correction;
    b.add(
      [
        if (c.drafts.isEmpty && c.amount != null) num2(c.amount),
        if (c.intent == VoiceIntent.settle) c.incoming ? 'in' : 'out',
        if (c.intent == VoiceIntent.settle) ?c.person,
        if (c.intent == VoiceIntent.splitLast) c.people.join('+'),
        for (final e in c.shares.entries) '${e.key}=${num2(e.value)}',
        if (c.intent == VoiceIntent.transfer)
          '${c.fromAccountId ?? '?'}>${c.toAccountId ?? '?'}',
        if (c.intent == VoiceIntent.payCardBill) ?c.cardId,
        if (c.fullBill) 'full',
        if (k.amount != null) num2(k.amount),
        ?k.merchant,
        ?k.categoryId,
        if (k.daysAgo != null) '-${k.daysAgo}d',
        ?k.cardId,
        if (c.intent == VoiceIntent.ask) ?c.topic,
        if (c.intent == VoiceIntent.ask) ?c.period,
        ?c.screen,
        ?c.changeWhat,
        ?c.changeName,
      ].join(' '),
    );
    if (c.ask != null) b.add('ask ${c.ask!.name}');
    return b.where((x) => x.isNotEmpty).join(' | ');
  }

  void says(String about, Map<String, String> cases) => group(about, () {
    for (final e in cases.entries) {
      test(e.key, () => expect(brief(hear(e.key)), e.value));
    }
  });

  says('payments', {
    'coffee 18': 'log_expense | 18 AED',
    'forty five dirhams at Lulu': 'log_expense | 45 AED Lulu',
    'taxi to work yesterday, thirty two': 'log_expense | 32 AED -1d',
    'Lunch at Comptoir 102, ninety-one': 'log_expense | 91 AED Comptoir 102',
    'Kerala Hypermarket, 64 dirhams': 'log_expense | 64 AED Kerala Hypermarket',
    'biryani two eighty, actually no she gave me a discount, two fifty':
        'log_expense | 250 AED',
    'room ka kiraya saat sau, January ka': 'log_expense | 700 AED',
    'Zepto se doodh, 212 rupees': 'log_expense | 212 INR Zepto',
    'लुलु में पचास दिरहम का सामान': 'log_expense | 50 AED Lulu',
    'دفعت خمسين درهم في كارفور': 'log_expense | 50 AED Carrefour',
    'groceries at Carrefour 120 on my Mashreq card':
        'log_expense | 120 AED Carrefour mashreq_cashback',
  });

  says('other currencies', {
    'noodles, 75 hong kong dollars': 'log_expense | 75 HKD',
    'chilli crab, 88 sing dollars': 'log_expense | 88 SGD',
    'taxi, two hundred Ghana cedis': 'log_expense | 200 GHS',
    'printouts, 45 bucks, rupees obviously': 'log_expense | 45 INR',
  });

  says('several payments', {
    'I had my nails done, 160, and lashes, 220':
        'log_expense | 160 AED | 220 AED',
    'fifty at Carrefour and thirty at VOX Cinemas':
        'log_expense | 50 AED Carrefour | 30 AED VOX Cinemas',
  });

  says('splits', {
    'dinner with Sara, ninety dirhams': 'log_expense | 90 AED with Sara',
    'pizza sixty, me and Arnel, half half': 'log_expense | 60 AED with Arnel',
    'Dinner was 560 dirhams, and Dr. Shetty will pay half':
        'log_expense | 560 AED with Dr Shetty',
    'KP paid for the taxi, forty, split it':
        'log_expense | 40 AED with KP by KP',
    'split the last one with Omar and Zayd': 'split_last | Omar+Zayd',
    'split that with them': 'split_last | ask person',
    "gift for Sara's son, ninety dirhams": 'log_expense | 90 AED',
  });

  says('paying people back', {
    'Ali paid me back fifty': 'settle | 50 in Ali',
    'I paid Deepak back a hundred': 'settle | 100 out Deepak',
    'Rahul ne mujhe 200 wapas diye': 'settle | 200 in Rahul',
    'paid Sara and Ali back': 'settle | out Sara | ask amount',
  });

  says('own money', {
    'moved five hundred from Wio to ENBD savings':
        'transfer | 500 wio>enbd_savings',
    'I put five hundred from my view to n b dee savings':
        'transfer | 500 wio>enbd_savings',
    'Half a lakh rupees moved from HDFC to SBI':
        'transfer | 50000 hdfc_nre>sbi_savings',
    'paid the Mashreq card bill in full':
        'pay_card_bill | mashreq_cashback full',
    'salary came in, nine thousand': 'log_income | 9000 AED Salary',
    'they gave me one eighty for the extra shift':
        'log_income | 180 AED Income',
    "paid the driver's salary, fifteen hundred": 'log_expense | 1500 AED',
  });

  says('the last payment', {
    'no, it was fifty not fifteen': 'correct_last | 50',
    'card Mashreq nahi noon wala tha': 'correct_last | enbd_noon',
    'Wrong card on that one. Should be the noon.': 'correct_last | enbd_noon',
    'that was yesterday': 'correct_last | -1d',
    'delete that last one': 'delete_last',
    'लास्ट वाला हटा दो': 'delete_last',
    'امسح آخر عملية': 'delete_last',
  });

  says('questions, screens and settings', {
    'how much did I spend on food this month': 'ask | spend this_month',
    'can I afford a 900 dirham chair': 'ask | 900 afford',
    'open my budget': 'open | budget',
    'मेरी सदस्यताएँ दिखाओ': 'open | subscriptions',
    'set a grocery budget of 1500': 'app_change | 1500 budget groceries',
    'never mind': 'cancel',
  });

  test('money sent away is saved as money sent, not moved', () {
    for (final w in _sentAwayWords) {
      final c = understandVoice(w, ctx, model: model);
      expect(c.intent, VoiceIntent.log, reason: w);
      expect(c.drafts.single.categoryId, 'transfer', reason: w);
      expect(c.drafts.single.income, isFalse, reason: w);
    }
    final own = understandVoice('move 500 from wio to enbd', ctx, model: model);
    expect(own.intent, VoiceIntent.transfer);
  });

  group('nothing is saved from', () {
    for (final t in const [
      'Rahul, has the generator been serviced or not? They charged us nine '
          'thousand last time',
      'Curry from downtown, ninety eight ninety five Warriors, timeout',
      'Give the patient paracetamol, 500, twice daily',
      'sister, can you check the drip in room 204',
      'aur ab sirf 999 mein, do kurti ke saath ek bilkul free, jaldi kijiye',
      'ya Rashid, the tickets are 250 each, you want or no',
      'Sir your iced latte is eighteen dirhams, cash or card',
      'وسجل سوق دبي اليوم ارتفاع خمسة وعشرين نقطة',
      'cabin crew, prepare for landing',
    ]) {
      test(t, () => expect(hear(t).intent, VoiceIntent.none));
    }
  });

  says('asks instead of guessing', {
    'snacks for the party, sixty-something': 'log_expense | - AED | ask amount',
    'fifteen or fifty at Lulu': 'log_expense | - AED Lulu | ask amount',
    'bought something at Carrefour':
        'log_expense | - AED Carrefour | ask amount',
    'Rahul 60': 'settle | 60 out Rahul | ask intent',
    'I have given Rahul one thousand': 'settle | 1000 out Rahul | ask intent',
    'عطيت رامي ٣٠٠': 'settle | 300 out رامي | ask intent',
  });

  test('a word nobody knows and a number is asked about', () {
    expect(hear('Blorptix, 60').ask, VoiceAsk.intent);
  });

  test('nothing logged yet: "split that" asks what is meant', () {
    final c = understandVoice('split that with Omar', fresh, model: model);
    expect(c.ask, VoiceAsk.target);
  });

  group('answers', () {
    VoiceCommand answer(String first, String then) =>
        answerVoiceAsk(hear(first), then, ctx, model: model);

    test('an amount', () {
      final c = answer('bought something at Carrefour', 'forty two');
      expect(brief(c), 'log_expense | 42 AED Carrefour');
    });
    test('a person', () {
      expect(
        brief(answer('split that with them', 'Omar')),
        'split_last | Omar',
      );
    });
    test('a meaning', () {
      expect(
        brief(answer('Rahul 60', 'I paid them back')),
        'settle | 60 out Rahul',
      );
    });
    test('an account', () {
      final c = answer('move five hundred from Wio', 'ENBD savings');
      expect(brief(c), 'transfer | 500 wio>enbd_savings');
    });
    test('never mind', () {
      final c = answer('bought something at Carrefour', 'never mind');
      expect(c.intent, VoiceIntent.cancel);
    });
    test('noise keeps the question', () {
      expect(answer('split that with them', 'uh').ask, VoiceAsk.person);
    });
  });

  group('several readings', () {
    VoiceCommand best(List<String> r) => bestVoiceReading(r, ctx, model: model);

    test('the amount two readings agree on wins', () {
      final c = best([
        'taxi eighteen dirhams',
        'TAXI EIGHTY DIRHAMS',
        'the taxi eighty dirhams',
      ]);
      expect(brief(c), 'log_expense | 80 AED');
    });
    test('two amounts equally likely are asked about', () {
      final c = best(['taxi eighteen dirhams', 'TAXI EIGHTY DIRHAMS']);
      expect(c.ask, VoiceAsk.amount);
      expect(c.options, unorderedEquals(['18', '80']));
    });
    test('misheard dirhams and a known shop from the other reading', () {
      final c = best([
        'Twenty two durrams at careful',
        'TWENTY TWO DURANS AT CARREFOUR',
      ]);
      expect(brief(c), 'log_expense | 22 AED Carrefour');
    });
    test('nothing heard', () {
      expect(best(['', ' ']).intent, VoiceIntent.none);
    });
  });

  test('a reading that stopped early does not cost the split', () {
    const full = 'ONE HUNDRED AED ADVANCE SPLIT WITH KP EQUALLY';
    const short = 'ONE HUNDRED AED ADVANCE';
    // KP is new here, the first time anything is split with them.
    for (final readings in [
      [full, short],
      [short, full],
    ]) {
      final d = bestVoiceReading(
        readings,
        VoiceContext(),
        model: model,
      ).drafts.single;
      expect(d.merchant, 'VOX Cinemas');
      expect(d.amount, 100);
      expect(d.splitWith, ['KP']);
    }
  });

  test('a card that pays a shop is a payment there, not a card bill', () {
    for (final said in [
      'PAID EIGHTY-NINE DURAMS ON MY MASHWORK CARD AT NOON AND',
      'paid 89 dirhams on my mashreq card at noon',
      'paid 89 dirhams with my mashreq card at noon',
    ]) {
      final c = hear(said);
      expect(c.intent, VoiceIntent.log, reason: said);
      expect(c.drafts.single.merchant, 'Noon', reason: said);
      expect(c.drafts.single.amount, 89, reason: said);
    }
    for (final said in [
      'paid 500 to my mashreq card',
      'paid 2000 on my mashreq card bill',
      'paid my mashreq card bill at noon',
    ]) {
      expect(hear(said).intent, VoiceIntent.payCardBill, reason: said);
    }
  });

  test('Carrefour, as the recogniser wrote it on a phone', () {
    final d = bestVoiceReading(
      const [
        'ONE FIFTY AT GEREFUR IN',
        'ONE FIFTY AT GEREFUR ONE',
        'ONE FIFTY AT GUARRAFUR ONE',
        'ONE FIFTY AT GEIRAFUR',
      ],
      ctx,
      model: model,
    ).drafts.single;
    expect(d.merchant, 'Carrefour');
    expect(d.amount, 150);
  });
}
