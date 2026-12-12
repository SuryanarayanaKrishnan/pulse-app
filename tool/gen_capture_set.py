#!/usr/bin/env python3
"""Synthetic capture accuracy set: bank SMS, bank alert emails, Wallet taps,
voice entries and cross-source duplicates, for test/accuracy/.

Every template comes from public research (web-formats-research.md and
uae-email-formats.md in the project's test-data folder): bank pages,
the Masareef per-bank alert pages and the open-source PennyWise parser.
Only templates marked verbatim or paraphrased there are used as positives;
"inferred" wordings only appear as things that must NOT be booked.

All amounts, card digits, merchants and dates are generated here. Nothing is
taken from anyone's real messages. The answer for each case is known because
this script filled the template.

Run: python3 tool/gen_capture_set.py   (writes test/fixtures/accuracy/capture.json)
"""
import json
import random
from datetime import datetime, timedelta

R = random.Random(20261212)
OUT = 'test/fixtures/accuracy/capture.json'

MERCHANTS = [
    ('CARREFOUR', 'MALL OF EMIRATES'), ('NOON.COM', 'DUBAI'),
    ('TALABAT', 'DUBAI'), ('ENOC 1043', 'AL QUOZ'), ('SPINNEYS', 'JUMEIRAH'),
    ('IKEA', 'FESTIVAL CITY'), ('CAREEM', 'DUBAI'), ('STARBUCKS', 'MARINA'),
    ('LULU HYPERMARKET', 'AL BARSHA'), ('VOX CINEMAS', 'DEIRA'),
    ('DU TELECOM', 'DUBAI'), ('AMAZON.AE', 'DUBAI'), ('SHARAF DG', 'DEIRA'),
    ('KFC', 'KARAMA'), ('DEPARTMENT 5 STORE', 'JLT'),
]
FOREIGN = [('EUR', 'SPOTIFY STOCKHOLM'), ('USD', 'APPLE.COM/BILL'),
           ('GBP', 'AIRBNB LONDON'), ('THB', 'WWW.GRAB.COM')]
MON = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT',
       'NOV', 'DEC']
BASE = datetime(2026, 11, 1, 9, 0)


def amount(lo=5, hi=4000):
    v = round(R.uniform(lo, hi), 2)
    return v


def fmt(v, comma=True):
    return f'{v:,.2f}' if comma else f'{v:.2f}'


def minor(v):
    return int(round(v * 100))


def when():
    return BASE + timedelta(days=R.randint(0, 40), minutes=R.randint(0, 800))


def l4():
    return f'{R.randint(0, 9999):04d}'


def merchant():
    return R.choice(MERCHANTS)


def first_word(m):
    return m.split()[0].split('.')[0].lower()


def case(source, issuer, text, expect, *, sender=None, subject=None,
         tmpl='', at=None):
    c = {'source': source, 'issuer': issuer, 'text': text, 'expect': expect,
         'template': tmpl}
    if sender:
        c['sender'] = sender
    if subject is not None:
        c['subject'] = subject
    if at:
        c['at'] = at.isoformat() + 'Z'
    return c


def book(v, cur='AED', d='debit', card=None, m=None):
    e = {'outcome': 'log', 'amt': minor(v), 'cur': cur, 'dir': d}
    if card:
        e['l4'] = card
    if m:
        e['merchant'] = first_word(m)
    return e


SKIP = {'outcome': 'skip'}

# ---------------------------------------------------------------- SMS

def sms_cases(n=12):
    out = []

    def add(issuer, sender, tmpl, fn):
        for _ in range(n):
            text, exp = fn()
            out.append(case('sms', issuer, text, exp, sender=sender,
                            tmpl=tmpl, at=when()))

    # Emirates NBD (Masareef + PennyWise, verbatim)
    def enbd_cc():
        m, city = merchant(); v = amount(); c = l4()
        return (f'Purchase of AED {fmt(v)} with Credit Card ending {c} at '
                f'{m}, {city}. Avl Cr. Limit is AED {fmt(amount(2000, 40000))}',
                book(v, card=c, m=m))
    add('enbd', 'EMIRATESNBD', 'credit card purchase', enbd_cc)

    def enbd_fx():
        cur, m = R.choice(FOREIGN); v = amount(3, 300); c = l4()
        return (f'Purchase of {cur} {fmt(v)} with Credit Card ending {c} at '
                f'{m}. Avl Cr. Limit is AED {fmt(amount(2000, 40000))}',
                book(v, cur=cur, card=c, m=m))
    add('enbd', 'ENBD', 'foreign purchase', enbd_fx)

    # Liv (same family, verbatim)
    def liv():
        m, city = merchant(); v = amount(); c = l4()
        return (f'Purchase of AED {fmt(v)} with Debit Card ending {c} at {m}, '
                f'{city}. Avl Balance is AED {fmt(amount(100, 9000))}.',
                book(v, card=c, m=m))
    add('liv', 'Liv', 'debit card purchase', liv)

    # Mashreq NEO (PennyWise verbatim, doubled "Card Card")
    def mashreq():
        m, _ = merchant(); v = amount(); c = l4(); t = when()
        h = t.strftime('%I:%M %p')
        d = f'{t.day:02d}-{MON[t.month - 1]}-{t.year}'
        return (f'Thank you for using NEO VISA Debit Card Card ending {c} for '
                f'AED {fmt(v)} at {m} on {d} {h}. Available Balance is AED '
                f'{fmt(amount(100, 9000))}', book(v, card=c, m=m))
    add('mashreq', 'MASHREQ', 'NEO debit purchase', mashreq)

    # Emirates Islamic, multi-line labelled (verbatim structure)
    def eib_cc():
        m, city = merchant(); v = amount(); c = l4(); t = when()
        return ('Credit Card Purchase\n'
                f'Card Ending: {c}\nAt: {m} - {city.title()}, Dubai\n'
                f'Amount: AED {fmt(v)}\n'
                f'Date: {t:%d/%m/%Y}, {t:%H:%M}\n'
                f'Available Limit: AED {fmt(amount(2000, 40000))}',
                book(v, card=c, m=m))
    add('eib', 'EI SMS', 'credit card purchase', eib_cc)

    def eib_pos():
        v = amount()
        return (f'AED {fmt(v)} has been deducted from your account as POS '
                'transaction.', book(v))
    add('eib', 'EI SMS', 'legacy POS', eib_pos)

    # ADCB (verbatim; no space AED85.00, double-space padding)
    def adcb():
        m, _ = merchant(); v = amount(); c = l4(); t = when()
        mon = t.strftime('%b')
        day = f'{t.day:>2}'
        hr = t.strftime('%I').lstrip('0')
        hr = f'{hr:>2}'
        return (f'Your debit card XXX{c} linked to acc. XXX{R.randint(1000, 9999)} '
                f'was used for AED{fmt(v, comma=False)} on {mon} {day} {t.year} '
                f'{hr}:{t:%M}{t:%p} at {m},AE. Avl.Bal AED '
                f'{fmt(amount(100, 9000), comma=False)}.',
                book(v, card=c, m=m))
    add('adcb', 'ADCB', 'debit card purchase', adcb)

    # FAB, multi-line unlabelled, masked balance (verbatim fragment)
    def fab_cc():
        m, city = merchant(); v = amount(); c = l4(); t = when()
        bal = R.choice(['***0.00', '**30.16', fmt(amount(100, 9000))])
        return ('Credit Card Purchase\n'
                f'Card No XXXX{c}\nAED {fmt(v)}\n{m} {city} AE\n'
                f'{t:%d/%m/%y} {t:%H:%M}\nAvailable Balance AED {bal}',
                book(v, card=c, m=m))
    add('fab', 'FAB', 'credit card purchase', fab_cc)

    def fab_fx():
        cur, m = R.choice(FOREIGN); v = amount(3, 900); c = l4(); t = when()
        return ('Credit Card Purchase\n'
                f'Card No XXXX{c}\n{cur} {fmt(v)}\n{m}\n'
                f'{t:%d/%m/%y} {t:%H:%M}\nAvailable Balance AED ***0.00',
                book(v, cur=cur, card=c, m=m))
    add('fab', 'FAB', 'foreign purchase', fab_fx)

    # RAKBANK (Masareef, paraphrased; dd/mm with no year)
    def rak():
        m, _ = merchant(); v = amount(); c = l4(); t = when()
        return (f'Hello. You have spent AED {fmt(v, comma=False)} at {m} on '
                f'your Credit Card 512345******{c} on {t:%d/%m}. Available '
                f'Balance: AED {fmt(amount(100, 9000), comma=False)}.',
                book(v, card=c, m=m))
    add('rakbank', 'RAKBANK', 'credit card purchase', rak)

    # Wio ATM (Masareef, paraphrased)
    def wio():
        v = float(R.choice([100, 200, 500, 1000])); c = l4()
        return (f'Cash withdrawal of AED {int(v)} at ENBD ATM using your Wio '
                f'Personal card ending with {c}.', book(v, card=c))
    add('wio', 'Wio', 'ATM withdrawal', wio)

    # Must not be booked
    def otp():
        return (f'{R.randint(100000, 999999)} is your OTP for a purchase of AED '
                f'{fmt(amount())} at {merchant()[0]}. Do not share it with '
                'anyone.', SKIP)
    add('any', 'ENBD', 'OTP', otp)

    def declined():
        return (f'Your transaction of AED {fmt(amount())} at {merchant()[0]} '
                'was declined due to insufficient balance.', SKIP)
    add('any', 'ADCB', 'declined', declined)

    def due():
        return (f'Your credit card payment of AED {fmt(amount(200, 9000))} is '
                f'due on {when():%d/%m/%Y}. Please pay to avoid late fees.', SKIP)
    add('any', 'MASHREQ', 'payment reminder', due)

    def emi():
        return (f'Convert your purchase of AED {fmt(amount(1000, 9000))} at '
                f'{merchant()[0]} into easy installments at 0% interest. Reply '
                'EMI to apply.', SKIP)
    add('any', 'FAB', 'installment offer', emi)
    return out

# ---------------------------------------------------------------- email

def html(body):
    return ('<html><body><table><tr><td><p>' +
            '</p><p>'.join(body.split('\n')) +
            '</p></td></tr></table><p>This is a system generated email. '
            'Please do not reply.</p></body></html>')


def email_cases(n=12):
    out = []

    def add(issuer, sender, tmpl, fn):
        for _ in range(n):
            subject, body, exp = fn()
            out.append(case('email', issuer, html(body), exp, sender=sender,
                            subject=subject, tmpl=tmpl, at=when()))

    def a1():  # Mashreq card, foreign
        cur, m = R.choice(FOREIGN); v = amount(3, 300); c = l4(); t = when()
        d = f'{t.day:02d}-{MON[t.month - 1]}-{t.year} {t:%I:%M %p}'
        return ('Transaction Confirmation on Mashreq Card',
                'Dear Customer,\nThank you for banking with Mashreq Bank.\n'
                'Please note the details of a recent transaction on your '
                f'Mashreq Card.\nYour Mashreq Cashback Card ending with {c} was '
                f'used for a purchase of {cur} {fmt(v)} at {m} on {d}.\n'
                f'Available limit is AED {fmt(amount(2000, 40000))}',
                book(v, cur=cur, card=c, m=m))
    add('mashreq', 'MashreqAlerts@mashreq.com', 'card purchase', a1)

    def a5():  # Al Hilal, amount before currency
        m, city = merchant(); v = amount(); c = l4(); t = when()
        return ('Al Hilal Transaction Notification',
                f'Purchase of {fmt(v)} AED at {m} {city} AE on '
                f'{t:%d-%m-%Y}, {t:%H:%M:%S}, card {c}. Limit: '
                f'{fmt(amount(2000, 40000))} AED.',
                book(v, card=c, m=m))
    add('alhilal', 'noreply@alhilal.abudhabi', 'card purchase', a5)

    def a6():  # Al Hilal cashback credit
        v = amount(1, 60); c = l4()
        return ('A new transaction',
                f'A cashback amount of {fmt(v)} AED was credited to your credit '
                f'card ending with {c}. Your available limit is now '
                f'{fmt(amount(2000, 40000))} AED.',
                book(v, d='credit', card=c))
    add('alhilal', 'noreply@alhilal.abudhabi', 'cashback', a6)

    def a7():  # ENBD refund
        m, _ = merchant(); v = amount(5, 900); c = l4()
        return (f'Credit transaction alert for your Emirates NBD Credit Card '
                f'ending {c}',
                'Purchase amount has been refunded to your card account '
                f'CIF:XXX12XXX\nDear Customer,\nAmount of AED {fmt(v)} from {m} '
                f'has been credited to your card ending {c}. Available Limit '
                f'is AED {fmt(amount(2000, 40000), comma=R.random() < .5)}',
                book(v, d='credit', card=c, m=m))
    add('enbd', 'alert@emiratesnbd.com', 'refund', a7)

    def a11():  # Tabby receipt, no currency code
        m = R.choice(['SHEIN', 'NAMSHI', 'NOON', 'CENTREPOINT']); v = amount(20, 900)
        return ("Thanks! Here's your Tabby payment confirmation.",
                f"Here's your receipt for {m}.\nOrder # {R.randint(10**6, 10**7)}"
                f'\nPaid today {fmt(v)}\nTotal due {fmt(v)}',
                SKIP)
    # Pulse files a Tabby receipt against the pay-later plan (instalments
    # store), not as a new spend, so the capture parser must not book it.
    add('tabby', 'notifications@tabby.ai', 'instalment receipt (plan, not spend)',
        a11)

    def a10():
        return ('Your Credit Card Details were viewed !',
                'Dear Customer, your credit card details were viewed on '
                'Mashreq Mobile Banking. If this was not you, call us.', SKIP)
    add('mashreq', 'MashreqDigital@mashreq.com', 'security notice', a10)

    def a12():
        return ("Heads up, there's a payment coming up.",
                f'Your next payment of {fmt(amount(20, 900))} for SHEIN is due '
                f'on {when():%d %b}. We will charge your card automatically.',
                SKIP)
    add('tabby', 'notifications@tabby.ai', 'upcoming reminder', a12)
    return out

# ---------------------------------------------------------------- wallet

def wallet_cases(n=12):
    out = []
    shapes = [
        lambda m, v, c: (f'Apple Pay\n{m}\nAED {fmt(v)}\nVisa •••• {c}', c),
        lambda m, v, c: (f'{fmt(v)} AED at {m}', None),
        lambda m, v, c: (f'{m} AED {fmt(v)}', None),
        lambda m, v, c: (f'Paid AED {fmt(v)} at {m} using card ending {c}', c),
    ]
    for i, s in enumerate(shapes):
        for _ in range(n):
            m, _ = merchant(); v = amount(); c = l4()
            text, card = s(m, v, c)
            out.append(case('wallet tap', 'wallet', text,
                            book(v, card=card, m=m), tmpl=f'shortcut text {i + 1}',
                            at=when()))
    for _ in range(n):
        m, _ = merchant(); v = amount(); c = l4(); t = when()
        q = (f'amount=AED%20{fmt(v, comma=False)}&merchant={m.replace(" ", "%20")}'
             f'&card=Visa%20{c}&ts={t:%Y-%m-%dT%H:%M:%S}')
        out.append(case('wallet tap', 'wallet', f'pulse://ingest?{q}',
                        book(v, card=c, m=m), tmpl='deep link', at=t))
    return out

# ---------------------------------------------------------------- voice

def voice_cases(n=12):
    out = []
    names = ['carrefour', 'talabat', 'ikea', 'spinneys', 'starbucks', 'careem',
             'lulu', 'noon']

    def add(tmpl, fn):
        for _ in range(n):
            text, exp = fn()
            out.append(case('voice', 'voice', text, exp, tmpl=tmpl))

    def v1():
        m = R.choice(names); v = R.randint(5, 900)
        return f'spent {v} dirhams at {m}', {'amt': v * 100, 'merchant': m,
                                              'income': False, 'days': 0}
    add('spent N dirhams at M', v1)

    def v2():
        m = R.choice(names); v = R.randint(5, 900) + .5
        return (f'{v:.2f} at {m} yesterday',
                {'amt': minor(v), 'merchant': m, 'income': False, 'days': 1})
    add('N.NN at M yesterday', v2)

    def v3():
        v = R.randint(3, 60) * 1000
        return (f'got {v} salary', {'amt': v * 100, 'income': True, 'days': 0})
    add('got N salary', v3)

    def v4():
        m = R.choice(names)
        words = {45: 'forty five', 120: 'one hundred and twenty',
                 30: 'thirty', 250: 'two hundred fifty', 18: 'eighteen'}
        v = R.choice(list(words))
        return (f'{words[v]} dirhams at {m}',
                {'amt': v * 100, 'merchant': m, 'income': False, 'days': 0})
    add('number words', v4)
    return out

# ---------------------------------------------------------------- dedupe

def dedupe_scenarios(n=8):
    """Each scenario is a list of arrivals and how many transactions the
    person should end up with."""
    out = []
    for i in range(n):
        m, city = merchant(); v = amount(10, 900); c = l4(); t = when()
        sms = (f'Purchase of AED {fmt(v)} with Credit Card ending {c} at {m}, '
               f'{city}. Avl Cr. Limit is AED {fmt(amount(2000, 40000))}')
        wallet = f'Apple Pay\n{m.title()}\nAED {fmt(v)}\nVisa •••• {c}'
        out.append({'name': 'same purchase: wallet tap, then SMS',
                    'expect': 1, 'arrivals': [
                        {'kind': 'wallet', 'text': wallet, 'at': t.isoformat() + 'Z'},
                        {'kind': 'sms', 'sender': 'EMIRATESNBD', 'text': sms,
                         'at': (t + timedelta(minutes=R.randint(0, 4))).isoformat() + 'Z'}]})
        out.append({'name': 'same SMS delivered twice', 'expect': 1,
                    'arrivals': [{'kind': 'sms', 'sender': 'EMIRATESNBD',
                                  'text': sms, 'at': t.isoformat() + 'Z'}] * 2})
        out.append({'name': 'two real purchases, same amount, hours apart',
                    'expect': 2, 'arrivals': [
                        {'kind': 'sms', 'sender': 'EMIRATESNBD', 'text': sms,
                         'at': t.isoformat() + 'Z'},
                        {'kind': 'sms', 'sender': 'EMIRATESNBD', 'text': sms,
                         'at': (t + timedelta(hours=3)).isoformat() + 'Z'}]})
        ta = when()
        d = f'{ta.day:02d}-{MON[ta.month - 1]}-{ta.year}'
        mq_sms = (f'Thank you for using NEO VISA Debit Card Card ending {c} for '
                  f'AED {fmt(v)} at {m} on {d} {ta:%I:%M %p}. Available Balance '
                  f'is AED {fmt(amount(100, 9000))}')
        mq_mail = ('Dear Customer,\nPlease note the details of a recent '
                   f'transaction on your Mashreq Card.\nYour Mashreq NEO VISA '
                   f'Debit Card ending with {c} was used for a purchase of AED '
                   f'{fmt(v)} at {m} on {d} {ta:%I:%M %p}.\nAvailable balance is '
                   f'AED {fmt(amount(100, 9000))}')
        out.append({'name': 'same purchase: SMS, then the bank email',
                    'expect': 1, 'arrivals': [
                        {'kind': 'sms', 'sender': 'MASHREQ', 'text': mq_sms,
                         'at': ta.isoformat() + 'Z'},
                        {'kind': 'email', 'sender': 'MashreqAlerts@mashreq.com',
                         'subject': 'Transaction Confirmation on Mashreq Card',
                         'text': html(mq_mail),
                         'at': (ta + timedelta(minutes=2)).isoformat() + 'Z'}]})
        refund = (f'Credit transaction alert for your Emirates NBD Credit Card '
                  f'ending {c}')
        refund_body = (f'Dear Customer,\nAmount of AED {fmt(v)} from {m} has '
                       f'been credited to your card ending {c}. Available Limit '
                       f'is AED {fmt(amount(2000, 40000))}')
        out.append({'name': 'purchase, then its refund', 'expect': 2,
                    'arrivals': [
                        {'kind': 'sms', 'sender': 'EMIRATESNBD', 'text': sms,
                         'at': t.isoformat() + 'Z'},
                        {'kind': 'email', 'sender': 'alert@emiratesnbd.com',
                         'subject': refund, 'text': html(refund_body),
                         'at': (t + timedelta(days=2)).isoformat() + 'Z'}]})
        c2 = l4()
        sms2 = sms.replace(f'ending {c}', f'ending {c2}')
        out.append({'name': 'same purchase on two different cards', 'expect': 2,
                    'arrivals': [
                        {'kind': 'sms', 'sender': 'EMIRATESNBD', 'text': sms,
                         'at': t.isoformat() + 'Z'},
                        {'kind': 'sms', 'sender': 'EMIRATESNBD', 'text': sms2,
                         'at': (t + timedelta(minutes=1)).isoformat() + 'Z'}]})
    return out


def main():
    data = {
        'note': 'Synthetic. Generated by tool/gen_capture_set.py; no real data.',
        'cases': sms_cases() + email_cases() + wallet_cases() + voice_cases(),
        'dedupe': dedupe_scenarios(),
    }
    with open(OUT, 'w') as f:
        json.dump(data, f, indent=1, ensure_ascii=False)
    print(OUT, len(data['cases']), 'cases', len(data['dedupe']), 'dedupe')


if __name__ == '__main__':
    main()
