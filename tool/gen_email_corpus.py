#!/usr/bin/env python3
"""Generates test/fixtures/capture/email_corpus.json: UAE bank alert EMAILS
for the capture harness (test/capture/email_corpus_test.dart).

Provenance (field `src`):
  mailbox-layout  the sender, subject and sentence layout of a real alert
                  email (structure only, copied by hand); EVERY value here
                  (amounts, dates, card digits, account numbers, merchants,
                  limits, references) is made up
  composed        synthetic text in a bank's known layout
No real customer message, number or name is stored.

Each case: issuer, from, subject, html (the body as the bank sends it), and
expect: outcome log | ignore. For log: dir, amt (minor units), cur, l4,
merchant (substring, optional).
"""
import json, pathlib

C = []

AR = ('<p dir="rtl">عزيزي العميل، تمت عملية شراء بقيمة {amt} درهم '
      'باستخدام بطاقتك المنتهية بـ {l4}.</p>')

def wrap(*paras, arabic=None):
    body = ''.join(f'<p>{p}</p>' for p in paras)
    if arabic:
        body += arabic
    return ('<html><head><style>p{font-family:Arial}</style></head><body>'
            '<table><tr><td><img src="cid:logo"></td></tr><tr><td>'
            f'{body}</td></tr></table>'
            '<p>This is a system generated email. Please do not reply.</p>'
            '<p>Earn AED 500 cashback when you spend AED 5,000. T&amp;C apply.</p>'
            '</body></html>')

def log(issuer, frm, subject, html, amt, cur='AED', d='debit', l4=None, m=None,
        tag='', src='mailbox-layout'):
    e = {'outcome': 'log', 'dir': d, 'amt': amt, 'cur': cur}
    if l4: e['l4'] = l4
    if m: e['merchant'] = m
    C.append({'issuer': issuer, 'from': frm, 'subject': subject, 'html': html,
              'expect': e, 'src': src, 'tag': tag})

def ign(issuer, frm, subject, html, why, src='mailbox-layout'):
    C.append({'issuer': issuer, 'from': frm, 'subject': subject, 'html': html,
              'expect': {'outcome': 'ignore', 'why': why}, 'src': src, 'tag': why})

MQ = 'MashreqAlerts@mashreq.com'
MQD = 'MashreqDigital@mashreq.com'
AH = 'noreply@alhilal.abudhabi'
NBD = 'alert@emiratesnbd.com'
TB = 'notifications@tabby.ai'

# A1 Mashreq card purchase, foreign currency, DD-MON-YYYY hh:mm PM
log('mashreq', MQ, 'Transaction Confirmation on Mashreq Card', wrap(
    'Dear Customer,', 'Thank you for banking with Mashreq Bank.',
    'Please note the details of a recent transaction on your Mashreq Card.',
    'Your Mashreq Cashback Card ending with 4821 was used for a purchase of '
    'EUR 12.50 at SPOTIFY STOCKHOLM SE on 03-NOV-2026 09:41 PM.',
    'Available limit is AED 14,230.55'), 1250, cur='EUR', l4='4821', m='spotify', tag='A1-fx')
log('mashreq', MQ, 'Transaction Confirmation on Mashreq Card', wrap(
    'Dear Customer,', 'Thank you for banking with Mashreq Bank.',
    'Please note the details of a recent transaction on your Mashreq Card.',
    'Your Mashreq Cashback Card ending with 4821 was used for a purchase of '
    'AED 86.25 at CARREFOUR CITY CENTRE DUBAI AE on 04-NOV-2026 11:05 AM.',
    'Available limit is AED 14,144.30'), 8625, l4='4821', m='carrefour', tag='A1-aed')
# A2 account debit, no merchant
log('mashreq', MQ, 'Transaction Notification', wrap(
    'Dear Customer,', 'Transaction notification on your Mashreq NEO Account',
    'Amount of AED 1300.00 has been debited from your Mashreq account no. '
    'XXXXXXXX7731 for Account to Account Transfer.'), 130000, l4='7731', tag='A2-debit')
# A3/A4 account credits, three phrasings
log('mashreq', MQ, 'Transaction Notification', wrap(
    'Dear Customer,', 'Your AC No:XXXXXXXX7731 is credited with AED 200.00 for '
    'Aani Instant Payments (Local IPP Transfer).'), 20000, d='credit', l4='7731', tag='A3-credit')
log('mashreq', MQ, 'Transaction Notification', wrap(
    'Dear Customer,', 'An amount of AED 15000.00 has been credited to your Mashreq '
    'a/c no. XXXXXXXX7731 for Inward Remittance.'), 1500000, d='credit', l4='7731', tag='A4-credit')
# A5 Al Hilal purchase, amount before currency, DD-MM-YYYY, seconds, Arabic repeat
log('alhilal', AH, 'Al Hilal Transaction Notification', wrap(
    'Dear Customer,', 'Purchase of 129.00 AED at CARREFOUR MOE Dubai AE on '
    '05-12-2026, 18:22:09, card 3390. Limit: 6,410.25 AED.',
    arabic=AR.format(amt='129.00', l4='3390')), 12900, l4='3390', m='carrefour', tag='A5-arabic')
log('alhilal', AH, 'Al Hilal Transaction Notification', wrap(
    'Dear Customer,', 'Purchase of 1,045.50 AED at IKEA YAS ISLAND Abu Dhabi AE on '
    '06-12-2026, 10:02:44, card 3390. Limit: 5,364.75 AED.',
    arabic=AR.format(amt='1,045.50', l4='3390')), 104550, l4='3390', m='ikea', tag='A5-thousands')
# A6 cashback credit
log('alhilal', AH, 'A new transaction', wrap(
    'Dear Customer,', 'A cashback amount of 4.89 AED was credited to your credit card '
    'ending with 3390. Your available limit is now 5,725.80 AED.'), 489, d='credit', l4='3390', tag='A6-cashback')
# A7 ENBD refund, digits in subject
log('enbd', NBD, 'Credit transaction alert for your Emirates NBD Credit Card ending 6614', wrap(
    'Purchase amount has been refunded to your card account CIF:XXX12XXX',
    'Dear Customer,', 'Amount of AED 33.75 from NOON has been credited to your card '
    'ending 6614. Available Limit is AED 18130.12'), 3375, d='credit', l4='6614', m='noon', tag='A7-refund')
# ENBD purchase alert email (same sentence layout as its SMS)
log('enbd', NBD, 'Debit transaction alert for your Emirates NBD Credit Card ending 6614', wrap(
    'Dear Customer,', 'Purchase of AED 245.00 with Credit Card ending 6614 at '
    'NAMSHI.COM, DUBAI. Avl Cr. Limit is AED 17,885.12'), 24500, l4='6614', m='namshi',
    tag='enbd-purchase', src='composed')
# A8 card bill paid from Mashreq to an SIB card
log('mashreq', MQD, 'Your credit card payment has been initiated', wrap(
    'Dear Customer,', 'Your credit card payment has been initiated.',
    'Reference number : MPMT20261201000123456', 'Amount : AED 2,500',
    'Beneficiary nickname : MyCard', 'Card number : ****5108',
    'Bank name : SHARJAH ISLAMIC BANK'), 250000, m='sharjah islamic', tag='A8-card-bill-out')
# A11 Tabby instalment, no currency code. Not a ledger line from the parser:
# the pipeline files it on the Tabby plan (recordTabbyReceipt) before parsing,
# and the paying card's own alert logs the money once.
ign('tabby', TB, "Thanks! Here's your Tabby payment confirmation.", wrap(
    "Here's your receipt for SHEIN.", 'Order # 7731-0042', 'Paid today 52.25',
    'Total due 52.25', 'Next payment 15 Dec, 2026'), 'A11-tabby-plan')

# Non-transactions: must be ignored
ign('mashreq', MQD, 'Your Credit Card Details were viewed !', wrap(
    'Dear Customer,', 'Your credit card details for card ending 4821 were viewed on '
    'Mashreq Mobile on 05-12-2026 at 10:15 AM. If this was not you, call us.'), 'A10-security')
ign('tabby', TB, "Heads up, there's a payment coming up.", wrap(
    'Your next payment of 52.25 for SHEIN is due on 15 Dec, 2026.',
    'Make sure your card has enough balance.'), 'A12-reminder')
ign('tabby', TB, 'Your Tabby Card payment', wrap(
    'Statement period 20 Oct — 19 Nov · Due on 9 December',
    'Statement amount 1,240.00', 'Minimum payment 124.00',
    'We will collect it automatically with Apple Pay.'), 'A13-due')
ign('dewa', 'noreply@dewa.gov.ae', 'Payment of outstanding dues for Acc. 2004XXXX19', wrap(
    'Dear Customer,', 'Your DEWA bill of AED 412.30 is due on 20 Dec 2026. '
    'Pay now to avoid disconnection.'), 'A14-bill-reminder')
ign('mashreq', MQ, 'Your OTP for online purchase', wrap(
    'Your one time password is 481920 for the purchase of AED 129.00 at NOON. '
    'Do not share it with anyone.'), 'otp')
ign('mashreq', 'mashreqstatements@mashreq.com',
    'Your Mashreq Monthly Consolidated Relationship Statement', wrap(
    'Dear Customer,', 'Please find attached your consolidated statement for November 2026.',
    'Total amount due AED 3,410.00. Minimum amount due AED 170.50 by 22-Dec-2026.',
    'The attachment is protected with your date of birth (DDMMYYYY).'), 'statement-email')
ign('enbd', 'statement@emiratesnbd.com',
    'Emirates NBD statement for Skywards Infinite credit card ending with 6614', wrap(
    'Dear Customer,', 'Your credit card statement is attached.',
    'Statement balance AED 2,145.60, minimum payment AED 107.28.'), 'statement-email')
ign('enbd', NBD, 'Exclusive offer for you', wrap(
    'Get AED 200 off when you spend AED 1,000 on your Emirates NBD Credit Card ending 6614 '
    'this weekend.'), 'promo')

json.dump(C, open(pathlib.Path(__file__).parent.parent / 'test/fixtures/capture/email_corpus.json', 'w'),
          indent=1, ensure_ascii=False)
print(len(C), 'cases')
