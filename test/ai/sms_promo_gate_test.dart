import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/sms_parser.dart';

/// The iPhone automation sends every text containing "AED", so adverts and
/// shop messages arrive all day with no sender. The rules reject them; the
/// model must never get a second say, because a small model can read
/// "AED 100 off" as a spend. Tester ask 2026-12-06: "prevent ads from going
/// through".
const promoTexts = [
  'Get AED 100 off your next order at noon! Use code SAVE100. T&Cs apply.',
  'Etisalat: Recharge AED 50 and get 10GB free this weekend. Reply STOP to unsubscribe.',
  'du: Your bill of AED 210.50 is ready. Pay now in the du app.',
  'Congratulations! You have won AED 5,000 cashback. Click here to claim.',
  'Carrefour: Spend AED 200 and win a car! Limited time only.',
  'Talabat: Free delivery on orders above AED 30 today only',
  'Your statement for card ending 1234 is ready. Total due AED 1,250.00, minimum payment AED 125.00 due on 12 Dec.',
  'Limited time offer: 0% instalments on purchases above AED 1,000 with your card. Apply now.',
];

/// Odd wordings of real bank alerts the rules may not know: these must
/// still reach the model.
const oddBankTexts = [
  'Dear customer, AED 87.25 was spent at NOON MINUTES DUBAI on your card ending 5521.',
  'AED 1,200.00 credited to a/c XXXX7781 on 06-12-2026. Ref SALARY DEC.',
  'Txn of AED 15.00 at RTA NOL TOPUP using Apple Pay ****4410 successful.',
];

void main() {
  test('no advert, shop message or bill notice reaches the model, with or without a sender', () async {
    final model = FakeLocalModel(); // throws if asked
    final ai = AiSmsFallback(
      model: model,
      store: LearnedTemplateStore(MemoryKvStore()),
    );
    for (final t in promoTexts) {
      expect(
        defaultParserRegistry.parse(t),
        isNull,
        reason: 'rules logged an ad: $t',
      );
      expect(worthAskingModel(t), isFalse, reason: t);
      expect(await ai.parse(t), isNull, reason: t);
    }
    expect(model.prompts, isEmpty);
  });

  test('odd wordings of real bank alerts still reach the model', () {
    for (final t in oddBankTexts) {
      expect(worthAskingModel(t), isTrue, reason: t);
    }
  });
}
