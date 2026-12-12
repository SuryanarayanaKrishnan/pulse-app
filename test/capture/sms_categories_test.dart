import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';

/// Every kind of text a UAE bank sends, for each issuer the app reads:
/// purchases, refunds and reversals, ATM, transfers out and in, card and
/// bill payments, salary, standing orders, direct debits, cheques, fees,
/// and the ones that move no money and must never book (OTP, declined,
/// failed, scheduled, cancelled, bounced cheques, adverts, statements, a
/// card receipt that only confirms a payment already reported as a debit).
/// Synthetic texts in each bank's public house style; no real data.
///
/// (sender, text, amount in fils or null when it must not book, d/c)
const _cases = <(String?, String, int?, String)>[
  // Emirates Islamic labelled blocks
  (
    'EI SMS',
    'Payment towards Credit Card\nFrom Account: 12345XXXXX123\nAmount: AED 1,250.00\nDate: 05/12/2026',
    125000,
    'd',
  ),
  (
    'EI SMS',
    'Payment towards Credit Card ending 4521 From Account: 0123XXXX789 Amount: AED 300.00',
    30000,
    'd',
  ),
  (
    'EI SMS',
    'Telegraphic Transfer Deducted\nAccount: 12345XXXXX123\nAmount: AED 5,000.00\nBeneficiary: RAVI KUMAR',
    500000,
    'd',
  ),
  (
    'EI SMS',
    'Telegraphic Transfer Received\nAccount: 12345XXXXX123\nAmount: AED 2,000.00',
    200000,
    'c',
  ),
  (
    'EI SMS',
    'Salary Deposited\nAccount: 12345XXXXX123\nAmount: AED 15,500.00',
    1550000,
    'c',
  ),
  ('EI SMS', 'Good News. Your Salary has been deposited today.', null, 'c'),
  (
    'EI SMS',
    'Fund Transfer Deducted\nAccount: 12345XXXXX123\nAmount: AED 750.00\nTo: AHMED ALI',
    75000,
    'd',
  ),
  (
    'EI SMS',
    'Standing Order Executed\nAccount: 12345XXXXX123\nAmount: AED 2,100.00',
    210000,
    'd',
  ),
  (
    'EI SMS',
    'Cheque Paid\nAccount: 12345XXXXX123\nCheque No: 000123\nAmount: AED 4,000.00',
    400000,
    'd',
  ),
  (
    'EI SMS',
    'Cheque Deposited\nAccount: 12345XXXXX123\nAmount: AED 3,000.00',
    300000,
    'c',
  ),
  (
    'EI SMS',
    'Cheque Returned\nAccount: 12345XXXXX123\nCheque No: 000123\nAmount: AED 4,000.00',
    null,
    'd',
  ),
  (
    'EI SMS',
    'Charges Deducted\nAccount: 12345XXXXX123\nAmount: AED 26.25\nDescription: Minimum balance fee',
    2625,
    'd',
  ),
  (
    'EI SMS',
    'Utility Bill Payment\nAccount: 12345XXXXX123\nAmount: AED 412.50\nBiller: DEWA',
    41250,
    'd',
  ),
  (
    'EI SMS',
    'Cash Deposit\nAccount: 12345XXXXX123\nAmount: AED 1,000.00',
    100000,
    'c',
  ),
  (
    'EI SMS',
    'Dear Customer, we confirm receipt of your payment of AED 1,250.00 towards your credit card ending 4521.',
    125000,
    'c',
  ),
  (
    'EI SMS',
    'Purchase Reversal\nCard: XXXX7179\nAmount: AED 89.00\nMerchant: NOON.COM',
    8900,
    'c',
  ),
  // ENBD
  (
    'EmiratesNBD',
    'AED 2,500.00 has been transferred from your account 101XXXX5678 to AE07XXXX1234 on 05/12/26. Ref 1234.',
    250000,
    'd',
  ),
  (
    'EmiratesNBD',
    'Your Salary of AED 18,000.00 has been credited to your account 101XXXX5678 on 30/11/2026.',
    1800000,
    'c',
  ),
  (
    'EmiratesNBD',
    'Payment of AED 3,456.78 for your Credit Card ending 1234 has been received. Thank you.',
    345678,
    'c',
  ),
  (
    'EmiratesNBD',
    'Your DEWA bill payment of AED 380.00 from account 101XXXX5678 was successful.',
    38000,
    'd',
  ),
  (
    'EmiratesNBD',
    'Refund of AED 120.00 from AMAZON has been credited to your Credit Card ending 1234.',
    12000,
    'c',
  ),
  (
    'EmiratesNBD',
    'Annual fee of AED 315.00 has been charged to your Credit Card ending 1234.',
    31500,
    'd',
  ),
  (
    'EmiratesNBD',
    'Get 10% cashback on dining with your Emirates NBD card this weekend. T&Cs apply.',
    null,
    'd',
  ),
  // ADCB
  (
    'ADCBAlert',
    'AED500.00 withdrawn from acc XXX5678 at ADCB ATM AL WAHDA on 05-12-2026 14:22. Avl bal AED3,214.10',
    50000,
    'd',
  ),
  (
    'ADCBAlert',
    'An amount of AED1,200.00 has been debited from your account XXX5678 towards Funds Transfer to MOHAMMED. Avl bal AED2,014.10',
    120000,
    'd',
  ),
  (
    'ADCBAlert',
    'AED15,000.00 Salary credited to your account XXX5678 on 28-11-2026. Avl bal AED17,014.10',
    1500000,
    'c',
  ),
  (
    'ADCBAlert',
    'Your payment of AED2,000.00 towards ADCB Credit Card XXX4321 has been processed from account XXX5678.',
    200000,
    'd',
  ),
  (
    'ADCBAlert',
    'Inward Remittance of AED 900.00 credited to your account XXX5678.',
    90000,
    'c',
  ),
  (
    'ADCBAlert',
    'Reversal of AED 45.00 for transaction at CARREFOUR has been credited to your card XXX4321.',
    4500,
    'c',
  ),
  // FAB
  (
    'FAB',
    'Outward Remittance\nAED 3,000.00 debited from your account XXXX5678\nBeneficiary: PRIYA SHARMA\n05/12/26 10:15',
    300000,
    'd',
  ),
  (
    'FAB',
    'Cash Deposit of AED 2,500.00 has been credited to your FAB account XXXX5678.',
    250000,
    'c',
  ),
  (
    'FAB',
    'Your funds transfer request of AED 650.00 to IBAN AE07XXXX0001 has been processed successfully from your account XXXX5678.',
    65000,
    'd',
  ),
  (
    'FAB',
    'Cheque Credited\nAED 7,000.00 credited to your account XXXX5678',
    700000,
    'c',
  ),
  (
    'FAB',
    'Your unsuccessful transaction of AED 210.00 has been credited to your account XXXX5678.',
    21000,
    'c',
  ),
  // Mashreq
  (
    'Mashreq',
    'Your Mashreq account XXXX5678 has been debited with AED 1,100.00 for standing order to ETISALAT on 01-Dec-2026.',
    110000,
    'd',
  ),
  (
    'Mashreq',
    'AED 6,000.00 has been sent from your account XXXX5678 to SARA via Mashreq Neo.',
    600000,
    'd',
  ),
  (
    'Mashreq',
    'Thank you. We have received your payment of AED 4,500.00 towards your Mashreq credit card ending 9988.',
    450000,
    'c',
  ),
  // DIB / ADIB / RAK / CBD / HSBC / SIB
  (
    'DIB',
    'Your A/C XXXX5678 has been debited by AED 250.00 for Etisalat bill payment on 05/12/2026.',
    25000,
    'd',
  ),
  (
    'ADIB',
    'AED 10,000.00 transferred to beneficiary YOUSEF from your account XXXX5678 on 05/12/2026.',
    1000000,
    'd',
  ),
  (
    'RAKBANK',
    'AED 500.00 has been credited in your a/c XXXX5678 by transfer from OMAR.',
    50000,
    'c',
  ),
  (
    'CBD',
    'Your CBD account XXXX5678 has been charged AED 52.50 as service charges.',
    5250,
    'd',
  ),
  (
    'HSBC',
    'HSBC: Your account ending 5678 was credited with AED 12,000.00 SALARY on 30Nov.',
    1200000,
    'c',
  ),
  (
    'SIB',
    'Dear Customer, AED 300.00 has been debited from your account XXXX5678 for card payment.',
    30000,
    'd',
  ),
  (
    'Wio',
    'You sent AED 400.00 to Fatima from your Wio Personal account.',
    40000,
    'd',
  ),
  (
    'Wio',
    'You received AED 1,000.00 from John Smith in your Wio Personal account.',
    100000,
    'c',
  ),

  // batch 2: other wordings
  (
    'LIV',
    'You transferred AED 250.00 to Hamza from your Liv account. Ref 88231.',
    25000,
    'd',
  ),
  (
    'LIV',
    'AED 3,000.00 received in your Liv account from SALMAN TRADING LLC.',
    300000,
    'c',
  ),
  (
    'AlHilal',
    'Dear customer, AED 1,800.00 was debited from your account ending 4410 for Credit Card payment.',
    180000,
    'd',
  ),
  (
    'AlHilal',
    'Your Al Hilal account ending 4410 was credited with AED 9,500.00 (Salary).',
    950000,
    'c',
  ),
  (
    'DubaiFirst',
    'Thank you for your payment of AED 750.00 to your Dubai First card ending 3301. Your available limit is AED 12,250.00.',
    75000,
    'c',
  ),
  (
    'StanChart',
    'AED 2,345.00 debited from your StanChart account XX6612 via Online Transfer to NAIR on 06-12-26.',
    234500,
    'd',
  ),
  (
    'StanChart',
    'StanChart: AED 99.00 Annual fee charged to your credit card XX7781.',
    9900,
    'd',
  ),
  (
    'Citibank',
    'Citi Alert: A payment of AED 2,000.00 has been posted to your card ending 5543.',
    200000,
    'c',
  ),
  (
    'CBD',
    'AED 1,000.00 has been withdrawn from your CBD account XXXX5678 at ATM CBD BRANCH DEIRA.',
    100000,
    'd',
  ),
  (
    'RAKBANK',
    'Your RAKBANK a/c XXXX5678 is debited with AED 3,750.00 towards Standing Instruction - RENT.',
    375000,
    'd',
  ),
  (
    'RAKBANK',
    'RAKBANK: Cheque no 000452 for AED 6,000.00 has been cleared from your a/c XXXX5678.',
    600000,
    'd',
  ),
  (
    'DIB',
    'An amount of AED 120.00 has been reversed to your card ending 7712 by AMAZON.',
    12000,
    'c',
  ),
  (
    'DIB',
    'Your DIB Covered Card ending 7712 has been used for AED 67.50 at ZOMATO on 06/12.',
    6750,
    'd',
  ),
  (
    'ADIB',
    'ADIB: Inward transfer of AED 4,200.00 received in your account XXXX5678 from ABC LLC.',
    420000,
    'c',
  ),
  (
    'ADIB',
    'ADIB: Your payment of AED 410.00 to DEWA from account XXXX5678 was successful.',
    41000,
    'd',
  ),
  (
    'HSBC',
    'HSBC: AED 210.00 VAT and service charges debited from account ending 5678.',
    21000,
    'd',
  ),
  (
    'HSBC',
    'Your HSBC credit card ending 4402 payment of AED 5,000.00 has been received.',
    500000,
    'c',
  ),
  (
    'Mashreq',
    'Dear Customer, your Mashreq account XXXX5678 is credited with AED 22,000.00 on 30-Nov-2026. Description: SALARY NOV 2026',
    2200000,
    'c',
  ),
  (
    'Mashreq',
    'AED 1,500.00 has been paid to your Mashreq Credit Card ending 9988 from account XXXX5678.',
    150000,
    'd',
  ),
  (
    'FAB',
    'Your FAB debit card XXXX1234 was used for AED 600.00 cash withdrawal at FAB ATM KHALIDIYA.',
    60000,
    'd',
  ),
  (
    'FAB',
    'Refund: AED 75.00 from CAREEM credited to your FAB credit card XXXX4321.',
    7500,
    'c',
  ),
  (
    'EmiratesNBD',
    'AED 450.00 has been debited from account 101XXXX5678 for Salik recharge.',
    45000,
    'd',
  ),
  (
    'EmiratesNBD',
    'Your account 101XXXX5678 has been credited with AED 1,250.00 via IPP from AHMED ALI.',
    125000,
    'c',
  ),
  (
    'EmiratesNBD',
    'Dear Customer, AED 15.75 fee has been charged to your account 101XXXX5678 for Cheque Book request.',
    1575,
    'd',
  ),
  (
    'EI SMS',
    'Fund Transfer Received\nAccount: 12345XXXXX123\nAmount: AED 600.00\nFrom: KHALID',
    60000,
    'c',
  ),
  (
    'EI SMS',
    'ATM Withdrawal\nCard Ending: 7179\nAmount: AED 300.00\nLocation: EI ATM JLT',
    30000,
    'd',
  ),
  (
    'EI SMS',
    'Internet Banking Transfer\nFrom Account: 12345XXXXX123\nTo Account: 9876XXXX4321\nAmount: AED 1,000.00',
    100000,
    'd',
  ),
  (
    'EI SMS',
    'Bill Payment Successful\nBiller: Etisalat\nAmount: AED 349.00\nAccount: 12345XXXXX123',
    34900,
    'd',
  ),
  (
    'Wio',
    'AED 82.00 refunded to your Wio card ending 0309 by Noon.',
    8200,
    'c',
  ),
  // skips batch 2
  (
    'EmiratesNBD',
    'Your request to transfer AED 900.00 to OMAR could not be processed.',
    null,
    'd',
  ),
  (
    'FAB',
    'Cheque no 000452 for AED 6,000.00 has been returned unpaid. Reason: insufficient funds.',
    null,
    'd',
  ),
  (
    'Mashreq',
    'Pay your Mashreq credit card bill of AED 2,300.00 by 15 Dec to avoid charges.',
    null,
    'd',
  ),
  (
    'ADCB',
    'Earn up to AED 500 when you transfer your salary to ADCB. Apply now.',
    null,
    'd',
  ),
  (
    'EI SMS',
    'Use 552901 to confirm the transfer of AED 1,000.00. Never share this code.',
    null,
    'd',
  ),
  (
    'RAKBANK',
    'Your standing order for AED 3,750.00 to RENT has been cancelled.',
    null,
    'd',
  ),
  // must skip
  (
    'EmiratesNBD',
    'Your transfer of AED 500.00 to AHMED has been scheduled for 10/12/2026.',
    null,
    'd',
  ),
  ('EmiratesNBD', 'Your transaction of AED 99.00 at NOON failed.', null, 'd'),
  (
    'Mashreq',
    'Standing order of AED 1,100.00 will be executed on 01/01/2027.',
    null,
    'd',
  ),
  (
    'ADCBAlert',
    '384920 is your one time password for transfer of AED 500.00. Do not share.',
    null,
    'd',
  ),

  (
    'ENBD',
    'Funds transfer of AED 1,100.00 from a/c 101XXXX5678 to MOHAMED SAEED completed on 07/12/2026.',
    110000,
    'd',
  ),
  (
    'ENBD',
    'You have received AED 640.00 from FATIMA via Aani in account 101XXXX5678.',
    64000,
    'c',
  ),
  (
    'ADCB',
    'Your ADCB account XXX5678 has been debited AED 2,000.00 for ADCB Credit Card XXX4321 payment.',
    200000,
    'd',
  ),
  (
    'ADCB',
    'Payment of AED2,000.00 received for your ADCB Credit Card XXX4321. Thank you.',
    200000,
    'c',
  ),
  (
    'FAB',
    'Salary credit of AED 21,400.00 received in your FAB account XXXX5678 on 29/11/2026.',
    2140000,
    'c',
  ),
  (
    'FAB',
    'AED 55.00 reversed to your FAB debit card XXXX1234 for TALABAT.',
    5500,
    'c',
  ),
  (
    'Mashreq',
    'Mashreq: Outward remittance of AED 4,000.00 to INDIA from a/c XXXX5678 processed. Ref MQ1234.',
    400000,
    'd',
  ),
  (
    'Mashreq',
    'Your direct debit of AED 299.00 to DU has been processed from a/c XXXX5678.',
    29900,
    'd',
  ),
  (
    'EI SMS',
    'Payment towards Credit Card\nCard: XXXX4521\nFrom Account: 0712XXXXX345\nAmount: AED 2,750.00',
    275000,
    'd',
  ),
  (
    'EI SMS',
    'Telegraphic Transfer Deducted\nAccount: 0712XXXXX345\nAmount: USD 1,200.00\nBeneficiary: JOHN DOE',
    120000,
    'd',
  ),
  (
    'EI SMS',
    'Salary Deposited\nAccount: 0712XXXXX345\nAmount: AED 9,800.00\nEmployer: XYZ LLC',
    980000,
    'c',
  ),
  (
    'EI SMS',
    'Standing Instruction Executed\nAccount: 0712XXXXX345\nAmount: AED 1,650.00\nBeneficiary: LANDLORD',
    165000,
    'd',
  ),
  (
    'EI SMS',
    'Card Payment Received\nCard: XXXX4521\nAmount: AED 2,750.00',
    275000,
    'c',
  ),
  (
    'DIB',
    'DIB: AED 85.00 charged to your card ending 7712 at CARREFOUR MOE on 07/12/2026 19:44.',
    8500,
    'd',
  ),
  (
    'DIB',
    'DIB: AED 2,500.00 deposited via cash deposit machine to a/c XXXX5678.',
    250000,
    'c',
  ),
  (
    'RAKBANK',
    'RAKBANK: Transfer of AED 700.00 to SAMIR from a/c XXXX5678 is successful.',
    70000,
    'd',
  ),
  (
    'ADIB',
    'ADIB: AED 45.00 Late payment fee charged to your covered card XXXX9910.',
    4500,
    'd',
  ),
  (
    'HSBC',
    'HSBC: You have paid AED 310.00 to ETISALAT from account ending 5678.',
    31000,
    'd',
  ),
  (
    'Wio',
    'You moved AED 2,000.00 from your Wio Personal account to your Saving Space.',
    null,
    'd',
  ),
  (
    'Wio',
    'Cash withdrawal of AED 200 at FAB ATM using your Wio Personal card ending with 0309.',
    20000,
    'd',
  ),
  (
    'CBD',
    'CBD: Your Credit Card ending 6633 payment of AED 1,000.00 has been credited.',
    100000,
    'c',
  ),
  (
    null,
    'AED 1,100.00 debited from your account XXXX5678 for transfer to AHMED on 07-12-26.',
    110000,
    'd',
  ),
  (
    null,
    'AED 12,500.00 salary credited to your account XXXX5678.',
    1250000,
    'c',
  ),
  (
    'ENBD',
    'Your scheduled transfer of AED 500.00 to OMAR will be processed on 10/12/2026.',
    null,
    'd',
  ),
  (
    'ADCB',
    'Transaction of AED 1,200.00 at EMAX on card XXX4321 was declined. Insufficient credit limit.',
    null,
    'd',
  ),
  (
    'FAB',
    'Your e-statement for card XXXX4321 is ready. Total due AED 3,410.00.',
    null,
    'd',
  ),
  (
    'Mashreq',
    'Get a personal loan up to AED 500,000 at 4.99%. Apply now in Mashreq app.',
    null,
    'd',
  ),
  (
    'EI SMS',
    'Dear Customer, we acknowledge receipt of your payment of AED 2,750.00 for card ending 4521.',
    275000,
    'c',
  ),
  (
    'FAB',
    'Your FAB debit card XXXX1234 has been credited with AED 50.00.',
    5000,
    'c',
  ),
  (
    'ENBD',
    'Debit card ending 4410: AED 30.00 cashback has been credited.',
    3000,
    'c',
  ),
];

void main() {
  for (final (sender, text, amount, dir) in _cases) {
    final name = '${sender ?? 'no sender'}: ${text.replaceAll('\n', ' / ')}';
    test(name.length > 100 ? name.substring(0, 100) : name, () {
      final p = defaultParserRegistry.parse(
        text,
        sender: sender,
        receivedAt: DateTime.utc(2026, 12, 7),
      );
      if (amount == null) {
        expect(p, isNull);
        return;
      }
      expect(p, isNotNull);
      expect(p!.amountMinor, amount);
      expect(p.direction, dir == 'c' ? Direction.credit : Direction.debit);
    });
  }
}
