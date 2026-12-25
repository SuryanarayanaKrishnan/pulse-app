#!/usr/bin/env python3
"""Thirteenth fresh held-out corpus for Pulse's mail readers (Dec 24 2026).

Writes test/fixtures/fresh_heldout_13/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt, evidence.json}. Deterministic (seed 130261224).

Written without reading the readers, their tests, any earlier held-out
generator or any earlier held-out mail text. Only batch 12's harness shape,
label field names and the enum wire values were reused.

Everything is synthetic: person names, policy, deposit and account numbers,
addresses and phone numbers are made up. Insurer, bank and broker brand
names are public brands used only as the sender of a synthetic mail.

Label rules (same field meanings as batch 12):
* insurance `source` is the mail kind for positives, `neg_*` for negatives;
  deposit `source` is the advice kind (`renewal_notice` is labelled kind
  `renewed` with kind_alt `matured`), `fneg_*` for negatives.
* A field is labelled only where the mail states it. A missing label means
  "not stated", never "the reader may say anything".
* insurer: the insurance company carrying the policy, never the broker,
  aggregator, TPA or bank that sent the mail.
* policy_kind: only where the mail's own words name the cover (health,
  motor (car, bike, two wheeler, vehicle), term life, savings or unit
  linked life, travel, home); a pet policy is `other`.
* renews_on: the renewal or premium due date, or the stated expiry or end
  of the policy period for an issued policy, or a life policy's stated next
  premium due date. A health instalment's next instalment date is not
  labelled (batch 12 decision).
  A payment confirmation that also states the new policy period labels its
  start and end (start_on / renews_on) and accepts policy_issued as
  kind_alt; a renewal confirmation is policy_issued with kind_alt
  premium_paid. A single trip travel policy's last travel date is its end.
* start_on: the stated start of the policy period / risk commencement.
* paid_on: the date the mail says the premium was paid or received.
* premium: the amount payable or paid, including VAT/GST when the mail
  gives the total. A takaful contribution is a premium.
* sum_insured: the stated sum insured / sum assured / IDV / agreed vehicle
  value / annual limit, only when in the same currency as the premium.
* currency: the currency of the labelled money fields.
* policy_last4: the last four characters of the policy or certificate
  number (numbers are built so the last four never span a separator).
* claim_amount: amount paid for paid, approved amount for approved, the
  claimed amount for submitted / info_requested / rejected when stated.
* end_reason: cancelled (incl. free look, sold vehicle), surrendered,
  lapsed; a policy that simply expired, or a maturity payout, has none.
* deposits: principal is the deposit amount of the (new) term; rate in
  basis points (expected profit rate for Islamic deposits); start_on is the
  deposit / value / renewal date; matures_on the stated maturity date;
  maturity_amount the stated maturity value or maturity proceeds; last4 the
  last four digits of the deposit number (not of the payout account). A
  premature closure's payout is not a maturity amount and is not labelled.
* CAS: holdings are the debt rows (corporate bonds incl. NCDs and
  perpetuals, government incl. G-secs, SDLs, T-bills, FRBs, and SGBs) in the
  holding section; coupon / face value / maturity date / maturity year are
  labelled only where printed (name-coded figures like "7.69 NCD 31MR33"
  or "FV RS1LAC" count as printed).

LABEL_FIXES (labels found wrong after the first run, each checked against
its own mail text, never changed to match a reader) are applied at the end.
The first-run miss audit found none.
"""

import datetime as dt
import json
import os
import random
import re

SEED = 130261224
R = random.Random(SEED)
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'test', 'fixtures', 'fresh_heldout_13')

D = dt.date


def ch(xs):
    return R.choice(xs)


def ri(a, b):
    return R.randint(a, b)


def coin(p=0.5):
    return R.random() < p


MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']
WDAY = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
        'Sunday']


def ordn(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f'{n}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


DATE_STYLES = ['dmy-', 'dmy/', 'dmy.', 'dMy-', 'dMy ', 'dMMy', 'Mdy',
               'Mdy3', 'ord', 'iso', 'dMy2', 'DMY', 'wd']


def fdate(d, style=None):
    s = style or ch(DATE_STYLES)
    if s == 'dmy-':
        return f'{d.day:02d}-{d.month:02d}-{d.year}'
    if s == 'dmy/':
        return f'{d.day:02d}/{d.month:02d}/{d.year}'
    if s == 'dmy.':
        return f'{d.day:02d}.{d.month:02d}.{d.year}'
    if s == 'dMy-':
        return f'{d.day:02d}-{MON[d.month-1]}-{d.year}'
    if s == 'dMy ':
        return f'{d.day} {MON[d.month-1]} {d.year}'
    if s == 'dMMy':
        return f'{d.day} {MONTH[d.month-1]} {d.year}'
    if s == 'Mdy':
        return f'{MONTH[d.month-1]} {d.day}, {d.year}'
    if s == 'Mdy3':
        return f'{MON[d.month-1]} {d.day}, {d.year}'
    if s == 'ord':
        return f'{ordn(d.day)} {MON[d.month-1]} {d.year}'
    if s == 'iso':
        return d.isoformat()
    if s == 'dMy2':
        return f'{d.day:02d}-{MON[d.month-1]}-{d.year % 100:02d}'
    if s == 'DMY':
        return f'{d.day:02d}-{MON[d.month-1].upper()}-{d.year}'
    if s == 'wd':
        return f'{WDAY[d.weekday()]}, {d.day} {MONTH[d.month-1]} {d.year}'
    if s == 'dmy2/':
        return f'{d.day:02d}/{d.month:02d}/{d.year % 100:02d}'
    raise ValueError(s)


def grp_in(n):
    s = str(n)
    if len(s) <= 3:
        return s
    head, tail = s[:-3], s[-3:]
    parts = []
    while len(head) > 2:
        parts.insert(0, head[-2:])
        head = head[:-2]
    if head:
        parts.insert(0, head)
    return ','.join(parts) + ',' + tail


def grp_w(n):
    return f'{n:,}'


def num(minor, grouping='in', dec=None):
    """Number text for an amount in minor units."""
    whole, frac = divmod(minor, 100)
    g = grp_in(whole) if grouping == 'in' else (
        grp_w(whole) if grouping == 'w' else str(whole))
    if dec is None:
        dec = frac != 0 or coin(0.6)
    if frac != 0:
        dec = True
    return g + (f'.{frac:02d}' if dec else '')


INR_STYLES = ['sym', 'sym_sp', 'rs', 'rs_nodot', 'rs_dash', 'inr', 'inr_w',
              'inr_plain']
AED_STYLES = ['aed', 'aed_tight', 'dhs', 'aed_after', 'aed_plain', 'dh']


def money(minor, cur, style=None):
    if cur == 'INR':
        s = style or ch(INR_STYLES)
        if s == 'sym':
            return '₹' + num(minor)
        if s == 'sym_sp':
            return '₹ ' + num(minor)
        if s == 'rs':
            return 'Rs. ' + num(minor, dec=True)
        if s == 'rs_nodot':
            return 'Rs ' + num(minor)
        if s == 'rs_dash':
            return 'Rs.' + num(minor, dec=False) + '/-' if minor % 100 == 0 \
                else 'Rs.' + num(minor)
        if s == 'inr':
            return 'INR ' + num(minor, dec=True)
        if s == 'inr_w':
            return 'INR ' + num(minor, 'w')
        if s == 'inr_plain':
            return 'INR ' + num(minor, 'none')
    if cur == 'AED':
        s = style or ch(AED_STYLES)
        if s == 'aed':
            return 'AED ' + num(minor, 'w', dec=True)
        if s == 'aed_tight':
            return 'AED' + num(minor, 'w')
        if s == 'dhs':
            return 'Dhs. ' + num(minor, 'w')
        if s == 'aed_after':
            return num(minor, 'w', dec=True) + ' AED'
        if s == 'aed_plain':
            return 'AED ' + num(minor, 'none')
        if s == 'dh':
            return 'DH ' + num(minor, 'w', dec=True)
    if cur == 'USD':
        s = style or ch(['usd', 'dollar', 'usd_after'])
        if s == 'usd':
            return 'USD ' + num(minor, 'w', dec=True)
        if s == 'dollar':
            return 'US$ ' + num(minor, 'w')
        return num(minor, 'w', dec=True) + ' USD'
    if cur == 'GBP':
        return '£' + num(minor, 'w', dec=True)
    if cur == 'EUR':
        return 'EUR ' + num(minor, 'w', dec=True)
    raise ValueError(cur)


def lakh_words(minor):
    """'5 Lakh' / '1 Crore' style for round sums (only exact values)."""
    rupees = minor // 100
    if rupees % 10000000 == 0:
        n = rupees // 10000000
        return f'{n} Crore'
    if rupees % 100000 == 0:
        n = rupees // 100000
        return f'{n} Lakh' if n < 100 else None
    if rupees % 10000 == 0 and rupees < 10000000:
        return f'{rupees / 100000:g} Lakh'
    return None


FIRST_IN = ['Aarav', 'Vihaan', 'Ishita', 'Meera', 'Rohan', 'Kavya', 'Nikhil',
            'Ananya', 'Siddharth', 'Pooja', 'Arjun', 'Divya', 'Rahul', 'Sneha',
            'Karthik', 'Lakshmi', 'Varun', 'Neha', 'Aditya', 'Priyanka',
            'Harish', 'Deepa', 'Manoj', 'Revathi', 'Faizal', 'Sreeja']
LAST_IN = ['Menon', 'Iyer', 'Kulkarni', 'Bhatia', 'Reddy', 'Nair', 'Sharma',
           'Chatterjee', 'Pillai', 'Joshi', 'Banerjee', 'Desai', 'Rao',
           'Varghese', 'Kapoor', 'Mathew', 'Gupta', 'Shetty', 'Kurian',
           'Ahluwalia', 'Thampi', 'Saxena']
FIRST_AE = ['Omar', 'Layla', 'Hassan', 'Mariam', 'Yousef', 'Noura', 'Khalid',
            'Fatima', 'Daniel', 'Sophie', 'Ravi', 'Anjali', 'Tariq', 'Huda',
            'Marco', 'Elena', 'Samir', 'Aisha', 'George', 'Priya']
LAST_AE = ['Al Mansoori', 'Haddad', 'Khoury', 'Al Suwaidi', 'Fernandes',
           'Rahman', 'Nasser', 'Thomas', "D'Souza", 'Saleh', 'Mehta',
           'Al Hashimi', 'Qureshi', 'Barakat', 'Pereira', 'Aziz']


def person(country):
    if country == 'IN':
        return f'{ch(FIRST_IN)} {ch(LAST_IN)}'
    return f'{ch(FIRST_AE)} {ch(LAST_AE)}'


def digits(n):
    return ''.join(str(ri(0, 9)) for _ in range(n))


def upl(n):
    return ''.join(ch('ABCDEFGHJKLMNPQRSTUVWXYZ') for _ in range(n))


def rand_recv(country):
    base = D(2026, 10, 1) + dt.timedelta(days=ri(0, 83))
    off = '+05:30' if country == 'IN' else '+04:00'
    return base, f'{base.isoformat()}T{ri(6, 23):02d}:{ri(0, 59):02d}:{ri(0, 59):02d}{off}'


def add(d, days):
    return d + dt.timedelta(days=days)


def add_years(d, y):
    try:
        return d.replace(year=d.year + y)
    except ValueError:
        return d.replace(year=d.year + y, day=28)


def add_months(d, m):
    y, mo = divmod(d.month - 1 + m, 12)
    day = min(d.day, [31, 29 if (d.year + y) % 4 == 0 else 28, 31, 30, 31,
                      30, 31, 31, 30, 31, 30, 31][mo])
    return D(d.year + y, mo + 1, day)


def round_to(minor, step):
    return (minor // step) * step


# --------------------------------------------------------------- noise
DISCLAIMER_IN = [
    'Insurance is the subject matter of solicitation. IRDAI Regn. No. {reg}. '
    'CIN: U66010MH20{y}PLC{c}.',
    'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS / FRAUDULENT OFFERS. IRDAI '
    'is not involved in activities like selling insurance policies, '
    'announcing bonus or investment of premiums. Public receiving such phone '
    'calls are requested to lodge a police complaint.',
    'This is a system generated e-mail. Please do not reply to this e-mail '
    'id as it is not monitored.',
    'Trade logo displayed above belongs to the respective owner and is used '
    'under licence.',
    'For any grievance write to care@example-insurer.in or call 1800 {t1} '
    '{t2} (toll free, 8 am to 8 pm).',
]
DISCLAIMER_AE = [
    'This e-mail and any attachments are confidential and intended solely '
    'for the addressee. If you are not the intended recipient please delete '
    'it.',
    'Licensed by the Central Bank of the UAE. Registration No. {reg}.',
    'Please consider the environment before printing this e-mail.',
    'Customer care: 800 {t1} | Monday to Friday 8:00 to 18:00 (UAE time).',
    'هذه الرسالة سرية ومخصصة فقط للمرسل إليه.',
]


def footer(country, n=None):
    pool = DISCLAIMER_IN if country == 'IN' else DISCLAIMER_AE
    picks = R.sample(pool, n if n is not None else ri(1, 3))
    return '\n\n'.join(p.format(reg=ri(100, 199), y=ri(10, 23), c=digits(6),
                                t1=digits(3), t2=digits(4)) for p in picks)


def forward_wrap(body, frm, subject, recv_date, country, tags):
    tags.append('forward')
    who = person(country)
    note = ch([
        'Pls check and pay before due date.',
        'FYI. Can you handle this one?',
        'Forwarding for our records.',
        'See below, is this the one we discussed?',
        'Sending this so you have it in the shared folder.',
        '',
    ])
    return (f'{note}\n\n---------- Forwarded message ---------\n'
            f'From: {frm}\nDate: {fdate(recv_date, "wd")}\n'
            f'Subject: {subject}\nTo: {who.split()[0].lower()}'
            f'{digits(2)}@gmail.com\n\n{body}'), \
        f'{who} <{who.split()[0].lower()}.{who.split()[-1].lower().replace(" ", "").replace(chr(39), "")}@gmail.com>', \
        'Fwd: ' + subject


def reply_wrap(body, comment, frm_name, recv_date, tags):
    tags.append('reply')
    quoted = '\n'.join('> ' + ln if ln else '>' for ln in body.split('\n'))
    return (f'{comment}\n\nOn {fdate(recv_date, "Mdy3")} at {ri(9, 11)}:'
            f'{ri(10, 59)} AM, {frm_name} wrote:\n{quoted}')


def html_table(rows, title=None, intro=None, outro=None):
    """Raw HTML mail with a two column table."""
    trs = ''.join(
        f'<tr><td style="padding:4px 8px;color:#555">{k}</td>'
        f'<td style="padding:4px 8px"><b>{v}</b></td></tr>' for k, v in rows)
    parts = ['<html><body style="font-family:Arial">']
    if title:
        parts.append(f'<h2 style="color:#0a4">{title}</h2>')
    if intro:
        parts.append(''.join(f'<p>{p}</p>' for p in intro.split('\n\n')))
    parts.append(f'<table border="0" cellspacing="0">{trs}</table>')
    if outro:
        parts.append(''.join(f'<p>{p}</p>' for p in outro.split('\n\n')))
    parts.append('</body></html>')
    return ''.join(parts)


def kv_block(rows, style=None):
    s = style or ch(['colon', 'pad', 'dash', 'pipe'])
    if s == 'colon':
        return '\n'.join(f'{k}: {v}' for k, v in rows)
    if s == 'pad':
        w = max(len(k) for k, _ in rows) + 2
        return '\n'.join(f'{k.ljust(w)}: {v}' for k, v in rows)
    if s == 'dash':
        return '\n'.join(f'- {k} - {v}' for k, v in rows)
    return '\n'.join(f'| {k} | {v} |' for k, v in rows)


# ----------------------------------------------------------- catalogues
def I(name, aliases, domain, country, sender=None):
    return dict(name=name, aliases=aliases, domain=domain, country=country,
                sender=sender or name)


IN_HEALTH = [
    I('Star Health', ['star health', 'star health and allied insurance'],
      'starhealth.in', 'IN', 'Star Health Insurance'),
    I('Niva Bupa', ['niva bupa'], 'nivabupa.com', 'IN'),
    I('Care Health Insurance', ['care health', 'care health insurance',
                                'care insurance'], 'careinsurance.com', 'IN'),
    I('ManipalCigna', ['manipalcigna', 'manipal cigna'],
      'manipalcigna.com', 'IN', 'ManipalCigna Health Insurance'),
    I('Aditya Birla Health Insurance', ['aditya birla health',
                                        'aditya birla health insurance',
                                        'abhicl'],
      'adityabirlacapital.com', 'IN'),
]
IN_GENERAL = [
    I('HDFC ERGO', ['hdfc ergo'], 'hdfcergo.com', 'IN',
      'HDFC ERGO General Insurance'),
    I('ICICI Lombard', ['icici lombard'], 'icicilombard.com', 'IN'),
    I('Bajaj Allianz General', ['bajaj allianz', 'bajaj general',
                                'bajaj allianz general'],
      'bajajallianz.co.in', 'IN', 'Bajaj Allianz General Insurance'),
    I('Tata AIG', ['tata aig'], 'tataaig.com', 'IN',
      'Tata AIG General Insurance'),
    I('Go Digit', ['digit', 'go digit', 'digit insurance'], 'godigit.com',
      'IN', 'Digit Insurance'),
    I('Acko', ['acko', 'acko general'], 'acko.com', 'IN', 'ACKO'),
    I('New India Assurance', ['new india assurance', 'new india'],
      'newindia.co.in', 'IN', 'The New India Assurance Co. Ltd.'),
    I('Royal Sundaram', ['royal sundaram'], 'royalsundaram.in', 'IN',
      'Royal Sundaram General Insurance'),
    I('IFFCO Tokio', ['iffco tokio', 'iffco-tokio'], 'iffcotokio.co.in',
      'IN', 'IFFCO-TOKIO General Insurance'),
    I('SBI General', ['sbi general', 'sbi general insurance'],
      'sbigeneral.in', 'IN', 'SBI General Insurance'),
    I('Cholamandalam MS', ['cholamandalam', 'chola ms',
                           'cholamandalam ms'],
      'cholainsurance.com', 'IN', 'Cholamandalam MS General Insurance'),
    I('Zurich Kotak General', ['zurich kotak', 'kotak general',
                               'zurich kotak general'],
      'zurichkotak.com', 'IN', 'Zurich Kotak General Insurance'),
]
IN_LIFE = [
    I('LIC', ['lic', 'life insurance corporation',
              'life insurance corporation of india'], 'licindia.in', 'IN',
      'LIC of India'),
    I('HDFC Life', ['hdfc life'], 'hdfclife.com', 'IN'),
    I('SBI Life', ['sbi life'], 'sbilife.co.in', 'IN',
      'SBI Life Insurance'),
    I('Axis Max Life', ['axis max life', 'max life'], 'axismaxlife.com',
      'IN', 'Axis Max Life Insurance'),
    I('ICICI Prudential Life', ['icici prudential', 'icici pru',
                                'icici prudential life'],
      'iciciprulife.com', 'IN', 'ICICI Prudential Life Insurance'),
    I('Tata AIA Life', ['tata aia', 'tata aia life'], 'tataaia.com', 'IN',
      'Tata AIA Life Insurance'),
    I('Bajaj Allianz Life', ['bajaj allianz life', 'bajaj life'],
      'bajajallianzlife.com', 'IN', 'Bajaj Allianz Life Insurance'),
    I('PNB MetLife', ['pnb metlife'], 'pnbmetlife.com', 'IN'),
    I('Kotak Life', ['kotak life', 'kotak mahindra life'],
      'kotaklife.com', 'IN', 'Kotak Life Insurance'),
]
AE_GENERAL = [
    I('Sukoon Insurance', ['sukoon', 'sukoon insurance'], 'sukoon.com',
      'AE'),
    I('Orient Insurance', ['orient insurance', 'orient'],
      'insuranceuae.com', 'AE'),
    I('GIG Gulf', ['gig gulf', 'gig'], 'giggulf.ae', 'AE'),
    I('ADNIC', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'AE',
      'ADNIC'),
    I('RSA Insurance', ['rsa', 'rsa insurance'], 'rsadirect.ae', 'AE',
      'RSA Middle East'),
    I('Tokio Marine', ['tokio marine'], 'tokiomarine.ae', 'AE',
      'Tokio Marine & Nichido Fire Insurance'),
    I('Al Sagr National Insurance', ['al sagr', 'al sagr national'],
      'alsagrins.ae', 'AE'),
    I('Dubai Insurance', ['dubai insurance'], 'dubins.ae', 'AE',
      'Dubai Insurance Company'),
    I('Emirates Insurance', ['emirates insurance'], 'eminsco.com', 'AE',
      'Emirates Insurance Company'),
    I('Fidelity United', ['fidelity united'], 'fidelityunited.ae', 'AE'),
    I('Liva Insurance', ['liva', 'liva insurance'], 'livainsurance.ae', 'AE'),
]
AE_HEALTH = [
    I('Daman', ['daman', 'national health insurance company'],
      'damanhealth.ae', 'AE', 'Daman Health'),
    I('ADNIC', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'AE'),
    I('Sukoon Insurance', ['sukoon', 'sukoon insurance'], 'sukoon.com',
      'AE'),
    I('GIG Gulf', ['gig gulf', 'gig'], 'giggulf.ae', 'AE'),
    I('Bupa Global', ['bupa global', 'bupa'], 'bupaglobal.com', 'AE'),
    I('Cigna', ['cigna', 'cigna healthcare'], 'cignaglobal.com', 'AE',
      'Cigna Healthcare'),
    I('Now Health International', ['now health', 'now health international'],
      'now-health.com', 'AE'),
]
AE_TAKAFUL = [
    I('Watania Takaful', ['watania', 'watania takaful'], 'watania.ae', 'AE'),
    I('Salama', ['salama', 'islamic arab insurance'], 'salama.ae', 'AE',
      'Salama Islamic Arab Insurance'),
    I('Abu Dhabi National Takaful', ['abu dhabi national takaful', 'adnt'],
      'takaful.ae', 'AE'),
    I('Takaful Emarat', ['takaful emarat'], 'takafulemarat.com', 'AE'),
    I('Dubai Islamic Insurance', ['dubai islamic insurance', 'aman'],
      'aman.ae', 'AE', 'Aman (Dubai Islamic Insurance & Reinsurance)'),
]
AE_LIFE = [
    I('MetLife', ['metlife', 'metlife gulf'], 'metlife.ae', 'AE',
      'MetLife Gulf'),
    I('Zurich International Life', ['zurich', 'zurich international life'],
      'zurich.ae', 'AE'),
    I('Friends Provident International', ['friends provident',
                                          'friends provident international',
                                          'fpi'], 'fpinternational.ae', 'AE'),
]
TPA_IN = ['Medi Assist', 'Paramount Health Services', 'Vidal Health TPA',
          'MDIndia Healthcare', 'Raksha Health Insurance TPA']
TPA_AE = ['NextCare', 'NAS Administration Services', 'Mednet UAE',
          'FMC Network', 'Neuron', 'Inayah TPA']
BROKER_IN = [('Policybazaar', 'policybazaar.com'),
             ('InsuranceDekho', 'insurancedekho.com'),
             ('Turtlemint', 'turtlemint.com'), ('RenewBuy', 'renewbuy.com'),
             ('Ditto Insurance', 'joinditto.in')]
BROKER_AE = [('Policybazaar.ae', 'policybazaar.ae'),
             ('InsuranceMarket.ae', 'insurancemarket.ae'),
             ('Yallacompare', 'yallacompare.com'), ('Shory', 'shory.com')]

CARS_IN = ['Hyundai Creta SX', 'Maruti Suzuki Baleno Zeta', 'Tata Nexon EV',
           'Honda City ZX', 'Mahindra XUV700 AX5', 'Kia Seltos HTX',
           'Toyota Innova Crysta']
BIKES_IN = ['Honda Activa 6G', 'Royal Enfield Classic 350', 'TVS Jupiter',
            'Bajaj Pulsar NS200', 'Ather 450X', 'Hero Splendor Plus']
CARS_AE = ['Toyota Land Cruiser GXR 2022', 'Nissan Patrol LE 2021',
           'Mitsubishi Pajero 2020', 'Honda Accord 2023', 'Kia Sportage 2024',
           'Tesla Model Y Long Range 2025', 'Lexus ES 350 2022',
           'Hyundai Tucson 2023']


def reg_in():
    st = ch(['KA', 'MH', 'DL', 'TN', 'KL', 'TS', 'GJ', 'HR'])
    return f'{st}{ri(1, 60):02d}{upl(2)}{ri(1000, 9999)}' if coin() else \
        f'{st}-{ri(1, 60):02d}-{upl(2)}-{ri(1000, 9999)}'


def reg_ae():
    return ch([f'Dubai {upl(1)} {ri(10000, 99999)}',
               f'Abu Dhabi {ri(1, 17)} {ri(10000, 99999)}',
               f'Sharjah {ri(1, 3)} {ri(1000, 99999)}',
               f'DXB {upl(2)} {ri(1000, 99999)}'])


def polno(style):
    if style == 'slash':
        return f'{digits(4)}/{digits(8)}/{digits(2)}/{digits(4)}'
    if style == 'dash':
        return f'P{digits(3)}-{digits(10)}'
    if style == 'plain':
        return str(ri(1, 9)) + digits(ri(8, 11))
    if style == 'alpha':
        return f'{upl(2)}{digits(10)}'
    if style == 'uae':
        return f'P/{ri(1, 9):02d}/2026/{digits(6)}'
    if style == 'uae2':
        return f'{upl(3)}-{ch(["DXB", "AUH", "SHJ"])}-2026-{digits(7)}'
    if style == 'mixed':
        return f'{digits(5)}{upl(1)}{digits(5)}{upl(2)}{digits(2)}'
    if style == 'og':
        return f'OG-27-{digits(4)}-{digits(4)}-{digits(8)}'
    if style == 'cert':
        return f'TKF{digits(2)}-{digits(9)}'
    raise ValueError(style)


def last4(p):
    return re.sub('[^A-Za-z0-9]', '', p)[-4:].upper()


# --------------------------------------------------------------- items
INS, DEP = [], []
EVID = {}


def item(store, source, country, frm, subject, body, recv_iso, tags,
         template, expect=None, ev=None):
    store.append(dict(source=source, country=country, frm=frm,
                      subject=subject, body=body, received_at=recv_iso,
                      tags=list(dict.fromkeys(tags)), template=template,
                      expect=expect, ev=ev or {}))


def E(kind, ins, **kw):
    e = dict(kind=kind, insurer=ins['name'], insurer_aliases=ins['aliases'])
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


def mail_from(ins, local=None):
    local = local or ch(['noreply', 'customercare', 'policyservice',
                         'renewals', 'no-reply', 'alerts', 'care'])
    return f'{ins["sender"]} <{local}@{ins["domain"]}>'


def sms_from(tag):
    return f'{ch(["AD", "VM", "JD", "BZ", "AX", "VK"])}-{tag}'


def finish(store, src, country, frm, subject, body, recv, recv_iso, tags,
           tmpl, e, ev, fwd_p=0.0, sms=False):
    """Apply generic noise (forward) and store."""
    if not sms and coin(fwd_p):
        body, frm, subject = forward_wrap(body, frm, subject, recv, country,
                                          tags)
    tags.append('sms' if sms else ('html' if body.lstrip().startswith('<html')
                                   else 'plain'))
    item(store, src, country, frm, subject, body, recv_iso, tags, tmpl, e, ev)


# ================================================== insurance: renewal_due
HEALTH_PLANS = ['Family Health Optima', 'ReAssure 2.0', 'Care Supreme',
                'Optima Secure', 'Activ One Max', 'Health Companion',
                'ProHealth Prime', 'Young Star Gold', 'Medicare Premier']


def r_health_table():
    ins = ch(IN_HEALTH + IN_GENERAL[:2])
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, ri(6, 40))
    prem = ri(900000, 4800000) // 100 * 100 + ch([0, 0, 0, 50, 37])
    si = ch([5, 10, 15, 25, 50]) * 100000 * 100
    cb = si // ch([2, 4, 1])
    pn = polno(ch(['slash', 'plain', 'dash', 'alpha']))
    name = person(c)
    plan = ch(HEALTH_PLANS)
    ds = fdate(due)
    ps = money(prem, 'INR')
    ss = money(si, 'INR')
    tags = ['table']
    rows = [('Policy No.', pn), ('Product', f'{plan} (Health Insurance)'),
            ('Proposer', name),
            ('Insured members', ', '.join(f'{person(c).split()[0]} ({ri(4, 70)})'
                                          for _ in range(ri(1, 4)))),
            ('Sum Insured', ss),
            ('Cumulative Bonus', money(cb, 'INR')),
            ('Policy Expiry Date', ds),
            ('Renewal Premium', ps)]
    intro = (f'Dear {name},\n\nYour health insurance policy is due for '
             f'renewal. Renew before the expiry date to keep your waiting '
             f'period benefits and bonus intact.')
    outro = ('Premium shown is inclusive of applicable taxes. Renew online '
             'in 2 minutes or reply to this mail for a call back.\n\n'
             + footer(c))
    if coin(0.5):
        body = html_table(rows, 'Renewal reminder', intro, outro)
    else:
        body = intro + '\n\n' + kv_block(rows) + '\n\n' + outro
    subj = ch([f'Renewal reminder: Policy {pn} expires on {ds}',
               f'{name.split()[0]}, your {plan} policy is due for renewal',
               'Action required: renew your health insurance',
               f'Renewal notice - {plan}'])
    e = E('renewal_due', ins, policy_kind='health', renews_on=due.isoformat(),
          premium_minor=prem, currency='INR', sum_insured_minor=si,
          policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', renews_on=ds, premium_minor=ps,
              sum_insured_minor=ss, policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins, 'renewals'), subj, body,
           recv, iso, tags, 'r_health_table', e, ev, fwd_p=0.15)


def r_life_sms():
    ins = ch(IN_LIFE)
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, ri(3, 30))
    prem = ri(250000, 6000000) // 100 * 100 + ch([0, 0, 40, 75])
    pn = polno('plain')
    tag = ins['name'].split()[0].upper()[:6]
    st = ch(['a', 'b', 'c', 'd'])
    ds = fdate(due, ch(['dmy/', 'dMy-', 'dmy-', 'dMy2']))
    if st == 'a':
        ps = 'Rs.' + num(prem, 'none', dec=True)
        body = (f'{ins["name"]}: Prem {ps} due {ds} for Pol {pn}. Pay via '
                f'app/net banking. Ignore if paid.')
    elif st == 'b':
        ps = money(prem, 'INR', 'rs_nodot')
        body = (f'Dear Customer, Renewal Premium of {ps} for Policy No {pn} '
                f'is due on {ds}. Pay now: {ins["domain"]}/pay -{ins["name"]}')
    elif st == 'c':
        ps = money(prem, 'INR', 'sym')
        body = (f'Reminder: {ps} premium for your {ins["name"]} policy '
                f'{pn[:2]}XXXX{pn[-4:]} falls due on {ds}. Keep your family '
                f'protected, pay on time. T&C')
        pn = pn[-4:]
    else:
        ps = money(prem, 'INR', 'inr_plain')
        body = (f'Policy {pn}: due date {ds}, amount {ps}. Pay by UPI to '
                f'avoid lapse. Already paid? Please ignore. {ins["name"]}')
    e = E('renewal_due', ins, renews_on=due.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn))
    ev = dict(renews_on=ds, premium_minor=ps, policy_last4=pn)
    finish(INS, 'renewal_due', c, sms_from(tag), '', body, recv, iso,
           ['life', 'sms_' + st], 'r_life_sms', e, ev, sms=True)


def r_motor_aggregator():
    ins = ch(IN_GENERAL)
    others = R.sample([x for x in IN_GENERAL if x is not ins], 2)
    br, brd = ch(BROKER_IN)
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, ri(4, 30))
    prem = ri(600000, 3200000)
    o1, o2 = prem - ri(30000, 150000), prem - ri(5000, 90000)
    idv = ri(30, 140) * 10000 * 100
    car = ch(CARS_IN)
    reg = reg_in()
    pn = polno(ch(['og', 'dash', 'alpha', 'slash']))
    ds, ps, idvs = fdate(due), money(prem, 'INR', ch(['sym', 'rs', 'inr'])), \
        money(idv, 'INR', 'sym')
    body = (f'Hi {person(c).split()[0]},\n\n'
            f'Your car insurance for {car} ({reg}) with {ins["name"]} expires '
            f'on {ds}. Policy number {pn}.\n\n'
            f'Renewal premium with {ins["name"]}: {ps}\n'
            f'Insured Declared Value (IDV): {idvs}\n'
            f'No Claim Bonus: {ch([20, 25, 35, 45, 50])}%\n\n'
            f'Want to save more? Other quotes for the same IDV:\n'
            f'  {others[0]["name"]}  {money(o1, "INR", "sym")}\n'
            f'  {others[1]["name"]}  {money(o2, "INR", "sym")}\n\n'
            f'Driving without valid insurance is punishable under the Motor '
            f'Vehicles Act. Renew today.\n\nTeam {br}\n'
            f'{br} Insurance Brokers Pvt. Ltd. | IRDAI Broking Licence No. '
            f'{ri(100, 999)} | Valid till {fdate(D(2028, ri(1, 12), ri(1, 28)))}')
    subj = ch([f'Your car insurance expires on {ds}',
               f'{reg}: renew your car insurance and keep your NCB',
               'Only a few days left to renew your car policy'])
    e = E('renewal_due', ins, policy_kind='motor', renews_on=due.isoformat(),
          premium_minor=prem, currency='INR', sum_insured_minor=idv,
          policy_last4=last4(pn))
    ev = dict(policy_kind='car insurance', renews_on=ds, premium_minor=ps,
              sum_insured_minor=idvs, policy_last4=pn)
    finish(INS, 'renewal_due', c, f'{br} <renewals@{brd}>', subj, body, recv,
           iso, ['broker', 'other_quotes'], 'r_motor_aggregator', e, ev,
           fwd_p=0.1)


def r_uae_motor():
    ins = ch(AE_GENERAL)
    c = 'AE'
    recv, iso = rand_recv(c)
    due = add(recv, ri(5, 35))
    net = ri(120000, 520000) // 100 * 100
    vat = net * 5 // 100
    tot = net + vat
    val = ri(35, 260) * 1000 * 100
    car = ch(CARS_AE)
    reg = reg_ae()
    pn = polno(ch(['uae', 'uae2']))
    ds = fdate(due, ch(['dmy/', 'dMy-', 'dMy ', 'dMMy']))
    ts = money(tot, 'AED', ch(['aed', 'aed_after', 'dh']))
    vs = money(val, 'AED', 'aed')
    cover = ch(['Comprehensive', 'Comprehensive (agency repair)',
                'Third party only'])
    ar = coin(0.4)
    body = (f'Dear {person(c)},\n\n'
            f'Your Motor Insurance policy no. {pn} for vehicle {reg} '
            f'({car}) is due to expire on {ds}.\n\n'
            f'Cover type: {cover}\n'
            + (f'Agreed vehicle value: {vs}\n' if 'Third' not in cover else '')
            + f'Renewal premium: {money(net, "AED", "aed")}\n'
            f'VAT 5%: {money(vat, "AED", "aed")}\n'
            f'Total payable: {ts}\n\n'
            f'To renew, reply YES or pay through the link in your customer '
            f'portal. Please make sure your Mulkiya and Emirates ID are '
            f'valid.\n\n'
            + ('عميلنا العزيز، وثيقة تأمين مركبتك على وشك الانتهاء. يرجى '
               'التجديد قبل تاريخ الانتهاء.\n\n' if ar else '')
            + 'Regards,\nMotor Renewals Team\n' + footer(c))
    subj = ch([f'Motor policy renewal - {reg}', f'Renewal invitation: {pn}',
               'Your car insurance is expiring soon',
               f'Reminder: Motor Insurance expiry on {ds}'])
    tp = 'Third' in cover
    e = E('renewal_due', ins, policy_kind='motor', renews_on=due.isoformat(),
          premium_minor=tot, currency='AED',
          sum_insured_minor=None if tp else val, policy_last4=last4(pn))
    ev = dict(policy_kind='Motor Insurance', renews_on=ds, premium_minor=ts,
              policy_last4=pn)
    if not tp:
        ev['sum_insured_minor'] = vs
    finish(INS, 'renewal_due', c, mail_from(ins), subj, body, recv, iso,
           ['vat_breakdown'] + (['arabic'] if ar else []), 'r_uae_motor', e,
           ev, fwd_p=0.12)


def r_uae_health():
    ins = ch(AE_HEALTH)
    c = 'AE'
    recv, iso = rand_recv(c)
    due = add(recv, ri(10, 45))
    prem = ri(180000, 2400000) // 100 * 100
    lim = ch([150000, 250000, 500000, 1000000]) * 100
    pn = polno(ch(['uae', 'uae2', 'mixed']))
    plan = ch(['Enhanced Silver', 'Premier Gold', 'Essential Plus',
               'Comprehensive Care', 'Basic (DHA EBP)'])
    ds = fdate(due, ch(['dmy/', 'dMy ', 'Mdy', 'wd']))
    ps = money(prem, 'AED')
    ls = money(lim, 'AED', 'aed')
    mem = ri(1, 5)
    rows = [('Policy number', pn), ('Plan', plan), ('Members', str(mem)),
            ('Annual limit', ls), ('Expiry date', ds),
            ('Renewal premium (incl. VAT)', ps)]
    intro = ('Your health insurance plan is coming up for renewal. Members '
             'without valid cover may face visa renewal delays and '
             'fines.')
    body = (html_table(rows, 'Time to renew your health insurance', intro,
                       footer(c)) if coin(0.5) else
            intro + '\n\n' + kv_block(rows) + '\n\n' + footer(c))
    e = E('renewal_due', ins, policy_kind='health', renews_on=due.isoformat(),
          premium_minor=prem, currency='AED', sum_insured_minor=lim,
          policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', renews_on=ds,
              premium_minor=ps, sum_insured_minor=ls, policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins), ch(
        ['Your health insurance renewal', f'Renewal of policy {pn}',
         'Renew now to stay covered']), body, recv, iso, ['table'],
        'r_uae_health', e, ev, fwd_p=0.1)


def r_life_unpaid():
    ins = ch(IN_LIFE)
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, -ri(3, 25))
    prem = ri(300000, 9000000) // 100 * 100
    pn = polno(ch(['plain', 'alpha']))
    plan = ch(['Jeevan Labh', 'Sanchay Plus', 'Smart Wealth Builder',
               'Guaranteed Income Star', 'POS Saral Jeevan'])
    ds = fdate(due)
    ps = money(prem, 'INR')
    body = (f'Dear Policyholder,\n\nWe have not yet received the premium of '
            f'{ps} that was due on {ds} under your policy {pn} ({plan}).\n\n'
            f'Your policy is now in the grace period. If the premium is not '
            f'paid within the grace period the policy will lapse and you '
            f'may lose valuable benefits. Pay online, through your bank\'s '
            f'bill pay, or at any branch.\n\nIf you have already paid, '
            f'please ignore this message.\n\nWarm regards,\nPolicy Servicing'
            f'\n{ins["sender"]}\n\n' + footer(c))
    e = E('renewal_due', ins, renews_on=due.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn))
    ev = dict(renews_on=ds, premium_minor=ps, policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins, 'service'), ch(
        [f'Premium overdue for policy {pn}', 'Your policy is in grace period',
         'Important: premium not received']), body, recv, iso,
        ['life', 'overdue'], 'r_life_unpaid', e, ev, fwd_p=0.1)


def r_bike_sms():
    ins = ch([x for x in IN_GENERAL if x['name'] in
              ('Go Digit', 'Acko', 'ICICI Lombard', 'Bajaj Allianz General',
               'Royal Sundaram')])
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, ri(2, 20))
    prem = ri(70000, 260000)
    pn = polno(ch(['alpha', 'plain']))
    reg = reg_in()
    ds = fdate(due, ch(['dMy2', 'dmy/', 'dMy-', 'dMy ']))
    ps = money(prem, 'INR', ch(['sym', 'rs_nodot', 'rs_dash']))
    word = ch(['bike insurance', 'two wheeler insurance', 'two-wheeler policy',
               'scooter insurance'])
    st = ch(['a', 'b', 'c'])
    if st == 'a':
        body = (f'Your {word} {pn} for {reg} expires on {ds}. Renew in 2 '
                f'mins at {ps}: {ins["domain"]}/r/{upl(5)} -{ins["sender"]}')
    elif st == 'b':
        body = (f'{reg} {word} renewal due {ds}. Premium {ps}. Policy '
                f'{pn}. Riding without insurance = Rs 2000 fine. '
                f'{ins["sender"]}')
    else:
        body = (f'Hi! Ur {word} (policy {pn}) ends {ds} 🛵 Renew now for '
                f'{ps} & keep ur NCB. Tap {ins["domain"]}/{upl(4).lower()}')
    kw = 'motor'
    e = E('renewal_due', ins, policy_kind=kw, renews_on=due.isoformat(),
          premium_minor=prem, currency='INR', policy_last4=last4(pn))
    ev = dict(policy_kind=word, renews_on=ds, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'renewal_due', c, sms_from(ins['name'].split()[-1].upper()[:6]),
           '', body, recv, iso, ['two_wheeler', 'sms_' + st], 'r_bike_sms', e,
           ev, sms=True)


def r_travel_annual():
    c = ch(['IN', 'AE'])
    ins = ch([IN_GENERAL[3], IN_GENERAL[2], IN_GENERAL[0]] if c == 'IN'
             else [AE_GENERAL[2], AE_GENERAL[4], AE_TAKAFUL[1]])
    recv, iso = rand_recv(c)
    due = add(recv, ri(7, 30))
    cur = 'INR' if c == 'IN' else 'AED'
    prem = ri(450000, 1800000) if c == 'IN' else ri(45000, 160000)
    pn = polno(ch(['dash', 'alpha', 'uae2']))
    ds, ps = fdate(due), money(prem, cur)
    body = (f'Hello,\n\nYour annual multi-trip travel insurance (policy '
            f'{pn}) renews on {ds}.\n\nNext year\'s premium: {ps}\nTrips '
            f'covered: unlimited, up to 45 days each\nRegion: Worldwide '
            f'excluding USA & Canada\n\nWe will renew automatically using '
            f'your saved card unless you switch off auto renewal before '
            f'{fdate(add(due, -2))}.\n\nSafe travels,\n{ins["sender"]}\n\n'
            + footer(c, 1))
    e = E('renewal_due', ins, policy_kind='travel', renews_on=due.isoformat(),
          premium_minor=prem, currency=cur, policy_last4=last4(pn))
    ev = dict(policy_kind='travel insurance', renews_on=ds, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins), ch(
        ['Your annual travel cover renews soon',
         f'Auto renewal on {ds}: travel insurance']), body, recv, iso,
        ['auto_renew', 'two_dates'], 'r_travel_annual', e, ev)


def r_uae_home():
    ins = ch(AE_GENERAL + AE_TAKAFUL[:2])
    c = 'AE'
    recv, iso = rand_recv(c)
    due = add(recv, ri(8, 40))
    prem = ri(35000, 190000)
    si = ri(8, 40) * 10000 * 100
    pb = ch([5000, 10000, 15000]) * 100
    pn = polno(ch(['uae', 'uae2']))
    ds, ps, ss = fdate(due, ch(['dmy/', 'dMMy', 'iso'])), money(prem, 'AED'), \
        money(si, 'AED', 'aed')
    body = (f'Dear {person(c)},\n\nRENEWAL INVITATION - HOME CONTENTS '
            f'INSURANCE\n\nPolicy: {pn}\nProperty: Apartment {ri(101, 2405)}, '
            f'{ch(["Marina Gate 2", "Al Reem Tower B", "Silicon Oasis Bldg 12", "Jumeirah Village Block 7"])}\n'
            f'Contents sum insured: {ss}\nPersonal belongings (worldwide): '
            f'{money(pb, "AED", "aed")}\nExpiry: {ds}\nRenewal premium incl. '
            f'VAT: {ps}\n\nNothing changed? Simply pay and your home '
            f'insurance continues for 12 months.\n\n' + footer(c, 2))
    e = E('renewal_due', ins, policy_kind='home', renews_on=due.isoformat(),
          premium_minor=prem, currency='AED', sum_insured_minor=si,
          policy_last4=last4(pn))
    ev = dict(policy_kind='home insurance', renews_on=ds, premium_minor=ps,
              sum_insured_minor=ss, policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins), 'Home insurance renewal '
           + pn, body, recv, iso, ['two_amounts'], 'r_uae_home', e, ev,
           fwd_p=0.15)


def r_pet():
    ins = ch([AE_GENERAL[0], AE_GENERAL[3], AE_GENERAL[10]])
    c = 'AE'
    recv, iso = rand_recv(c)
    due = add(recv, ri(5, 30))
    prem = ri(70000, 240000) // 100 * 100
    lim = ch([10000, 15000, 25000]) * 100
    pn = polno('uae2')
    pet = ch(['Milo (Golden Retriever)', 'Luna (British Shorthair)',
              'Coco (Shih Tzu)', 'Simba (Saluki)'])
    ds, ps, ls = fdate(due), money(prem, 'AED'), money(lim, 'AED', 'aed')
    body = (f'Hi there,\n\nYour pet insurance for {pet} renews on {ds}.\n\n'
            f'Policy: {pn}\nAnnual vet limit: {ls}\nAnnual premium: {ps}\n'
            f'Co-pay: {ch([10, 20])}%\n\nGive {pet.split()[0]} a pat from us! '
            f'\n\n{ins["sender"]} Pet Care\n' + footer(c, 1))
    e = E('renewal_due', ins, policy_kind='other', renews_on=due.isoformat(),
          premium_minor=prem, currency='AED', sum_insured_minor=lim,
          policy_last4=last4(pn))
    ev = dict(policy_kind='pet insurance', renews_on=ds, premium_minor=ps,
              sum_insured_minor=ls, policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins), f'{pet.split()[0]}\'s '
           'cover renews soon', body, recv, iso, ['pet'], 'r_pet', e, ev)


def r_hindi():
    ins = ch(IN_LIFE[:4] + IN_HEALTH[:2])
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, ri(5, 30))
    prem = ri(300000, 4000000) // 100 * 100
    pn = polno('plain')
    ds = fdate(due, 'dmy/')
    ps = money(prem, 'INR', 'sym')
    body = (f'प्रिय ग्राहक,\n\nआपकी पॉलिसी संख्या {pn} का नवीनीकरण प्रीमियम '
            f'{ps} दिनांक {ds} तक देय है। कृपया समय पर भुगतान करें ताकि '
            f'आपका बीमा सुरक्षा जारी रहे।\n\n(English) Dear Customer, the '
            f'renewal premium of {ps} for policy {pn} is due on {ds}. '
            f'Please pay on time to continue your cover.\n\nधन्यवाद,\n'
            f'{ins["sender"]}\n\n' + footer(c, 1))
    e = E('renewal_due', ins, renews_on=due.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn))
    ev = dict(renews_on=ds, premium_minor=ps, policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins), 'नवीनीकरण सूचना / Renewal '
           'notice', body, recv, iso, ['hindi'], 'r_hindi', e, ev)


def r_takaful():
    ins = ch(AE_TAKAFUL)
    c = 'AE'
    recv, iso = rand_recv(c)
    due = add(recv, ri(5, 30))
    prem = ri(150000, 900000) // 100 * 100
    pn = polno('cert')
    motor = coin(0.5)
    ds, ps = fdate(due, ch(['dmy/', 'dMy-'])), money(prem, 'AED', 'aed')
    body = ('السلام عليكم\n\nنود تذكيركم بأن موعد تجديد شهادة التكافل الخاصة '
            'بكم يقترب.\n\n'
            f'Dear Participant,\n\nThis is a reminder that your '
            + ('Motor Takaful' if motor else 'Takaful')
            + f' certificate no. {pn} is due for renewal on {ds}. Your '
            f'renewal contribution is {ps}.\n\nThe surplus distribution for '
            f'last year will be credited after the annual Sharia audit.\n\n'
            'Kind regards\n' + ins['sender'] + '\n\n' + footer(c, 1))
    e = E('renewal_due', ins, policy_kind='motor' if motor else None,
          renews_on=due.isoformat(), premium_minor=prem, currency='AED',
          policy_last4=last4(pn))
    ev = dict(renews_on=ds, premium_minor=ps, policy_last4=pn)
    if motor:
        ev['policy_kind'] = 'Motor Takaful'
    finish(INS, 'renewal_due', c, mail_from(ins), ch(
        ['Takaful renewal reminder', 'تذكير بالتجديد - Renewal reminder']),
        body, recv, iso, ['takaful', 'arabic', 'contribution'], 'r_takaful',
        e, ev)


def r_term_autodebit():
    ins = ch(IN_LIFE[1:])
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, ri(5, 25))
    prem = ri(900000, 4500000) + ch([0, 0, 18, 64])
    pn = polno(ch(['plain', 'alpha']))
    acc = digits(4)
    ds, ps = fdate(due), money(prem, 'INR')
    plan = ch(['iProtect Smart', 'Click 2 Protect Supreme', 'eShield Next',
               'Smart Term Plan Plus', 'Sampoorna Raksha'])
    body = (f'Dear {person(c)},\n\nThe annual premium of {ps} for your term '
            f'insurance plan {plan} (policy {pn}) is due on {ds}. It will be '
            f'auto-debited on the due date through your e-NACH mandate from '
            f'account XXXXXX{acc}.\n\nPlease keep sufficient balance. To '
            f'change the mandate visit the customer portal.\n\n'
            + footer(c, 2))
    e = E('renewal_due', ins, policy_kind='life_term',
          renews_on=due.isoformat(), premium_minor=prem, currency='INR',
          policy_last4=last4(pn))
    ev = dict(policy_kind='term insurance', renews_on=ds, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins), 'Upcoming premium auto '
           'debit', body, recv, iso, ['autodebit', 'account_last4'],
           'r_term_autodebit', e, ev, fwd_p=0.1)


def r_topup():
    ins = ch(IN_HEALTH[:3])
    c = 'IN'
    recv, iso = rand_recv(c)
    due = add(recv, ri(5, 30))
    prem = ri(250000, 1200000)
    si = ch([10, 15, 20, 50]) * 100000 * 100
    ded = ch([2, 3, 5]) * 100000 * 100
    pn = polno(ch(['plain', 'slash']))
    ds, ps, ss = fdate(due), money(prem, 'INR'), money(si, 'INR', 'sym')
    body = (f'Your super top-up health insurance renewal is due.\n\n'
            f'Policy number ........ {pn}\n'
            f'Sum insured .......... {ss}\n'
            f'Deductible ........... {money(ded, "INR", "sym")}\n'
            f'Renewal due date ..... {ds}\n'
            f'Premium payable ...... {ps}\n\n'
            f'Your base cover from your employer counts towards the '
            f'deductible.\n\n' + footer(c, 2))
    e = E('renewal_due', ins, policy_kind='health', renews_on=due.isoformat(),
          premium_minor=prem, currency='INR', sum_insured_minor=si,
          policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', renews_on=ds, premium_minor=ps,
              sum_insured_minor=ss, policy_last4=pn)
    finish(INS, 'renewal_due', c, mail_from(ins), 'Super top-up renewal due',
           body, recv, iso, ['dotted_leaders', 'deductible'], 'r_topup', e,
           ev, fwd_p=0.15)


def r_pdf_notice():
    ins = ch(IN_GENERAL[:4] + IN_HEALTH)
    c = 'IN'
    recv, iso = rand_recv(c)
    exp = add(recv, ri(10, 40))
    prem = ri(700000, 3600000)
    si = ch([3, 5, 7, 10]) * 100000 * 100
    pn = polno(ch(['slash', 'plain']))
    name = person(c)
    ds = fdate(exp, 'dmy/')
    ps = num(prem, 'in', dec=True)
    ss = num(si, 'in', dec=False)
    body = (f'--- attachment: RenewalNotice_{last4(pn)}.pdf (text) ---\n\n'
            f'                         RENEWAL NOTICE\n'
            f'{ins["sender"].upper()}\n'
            f'Regd. Office: {ri(10, 99)}, {ch(["Lodha Excelus", "Nariman Bhavan", "Prestige Meridian"])}, '
            f'{ch(["Mumbai 400013", "Bengaluru 560001", "Chennai 600002"])}\n\n'
            f'Policy No.            Expiry Date      Product\n'
            f'{pn:<22}{ds:<17}{ch(HEALTH_PLANS)} - Health\n\n'
            f'Insured Name          Sum Insured (Rs.)    Renewal Premium (Rs.)\n'
            f'{name:<22}{ss:<21}{ps}\n\n'
            f'Mode of payment: Online / Cheque in favour of {ins["sender"]}\n'
            f'Page 1 of 2\n\x0c\n'
            f'Important: Renewal premium shown is subject to no change in '
            f'the risk. Health insurance policies are renewable for life.\n'
            f'Page 2 of 2\n')
    e = E('renewal_due', ins, policy_kind='health', renews_on=exp.isoformat(),
          premium_minor=prem, currency='INR', sum_insured_minor=si,
          policy_last4=last4(pn))
    ev = dict(policy_kind='Health insurance', renews_on=ds, premium_minor=ps,
              sum_insured_minor=ss, policy_last4=pn, currency='Rs.')
    finish(INS, 'renewal_due', c, mail_from(ins), 'Renewal Notice - ' + pn,
           'Dear Customer,\n\nPlease find your renewal notice below.\n\n'
           + body, recv, iso, ['pdf_text', 'columns'], 'r_pdf_notice', e, ev)


# ================================================== insurance: premium_paid
def p_receipt_table_in():
    ins = ch(IN_HEALTH + IN_GENERAL[:6])
    c = 'IN'
    recv, iso = rand_recv(c)
    paid = add(recv, -ri(0, 2))
    net = ri(600000, 3800000)
    gst = net * 18 // 100
    tot = net + gst
    pn = polno(ch(['slash', 'plain', 'og', 'alpha']))
    health = ins in IN_HEALTH or coin(0.5)
    kindw = ch(['Health Insurance', 'Mediclaim']) if health else \
        ch(['Private Car Package Policy', 'Motor Insurance - Private Car'])
    rc = f'{upl(1)}{digits(9)}'
    ds, ts = fdate(paid), money(tot, 'INR', ch(['sym', 'inr', 'rs']))
    rows = [('Receipt No.', rc), ('Receipt Date', ds), ('Policy Number', pn),
            ('Product', kindw), ('Net Premium', money(net, 'INR', 'sym')),
            ('GST @18%', money(gst, 'INR', 'sym')),
            ('Total Amount Received', ts),
            ('Mode', ch(['UPI', 'Net Banking', 'Credit Card XX' + digits(4),
                         'Debit Card']))]
    intro = (f'Dear {person(c)},\n\nThank you for your payment. We have '
             f'received your premium and your policy is in force.')
    body = (html_table(rows, 'Premium Receipt', intro, footer(c))
            if coin(0.55) else intro + '\n\n' + kv_block(rows) + '\n\n'
            + footer(c))
    e = E('premium_paid', ins, policy_kind='health' if health else 'motor',
          paid_on=paid.isoformat(), premium_minor=tot, currency='INR',
          policy_last4=last4(pn))
    ev = dict(policy_kind=kindw, paid_on=ds, premium_minor=ts,
              policy_last4=pn)
    finish(INS, 'premium_paid', c, mail_from(ins, 'receipts'), ch(
        [f'Premium receipt for policy {pn}', 'Payment received - thank you',
         f'Your premium receipt {rc}']), body, recv, iso, ['gst_split'],
        'p_receipt_table_in', e, ev, fwd_p=0.12)


def p_life_sms():
    ins = ch(IN_LIFE)
    c = 'IN'
    recv, iso = rand_recv(c)
    paid = add(recv, -ri(0, 1))
    prem = ri(150000, 5000000) // 100 * 100 + ch([0, 0, 25])
    nxt = add_months(paid, ch([3, 6, 12]))
    pn = polno('plain')
    st = ch(['a', 'b', 'c'])
    ds = fdate(paid, ch(['dmy/', 'dMy-', 'dmy-']))
    ns = fdate(nxt, ch(['dmy/', 'dMy-']))
    if st == 'a':
        ps = 'Rs.' + num(prem, 'none', dec=True)
        body = (f'Recd {ps} towards Pol {pn} on {ds}. Next due {ns}. Thank '
                f'you. -{ins["name"]}')
    elif st == 'b':
        ps = money(prem, 'INR', 'inr')
        body = (f'Dear Customer, premium of {ps} for policy no. {pn} has been '
                f'received on {ds}. Your next premium due date is {ns}. '
                f'{ins["sender"]}')
    else:
        ps = money(prem, 'INR', 'sym')
        body = (f'Thank you! {ps} received for policy {pn} on {ds}. Receipt '
                f'will be emailed. Next premium: {ns}. -{ins["name"]}')
    e = E('premium_paid', ins, paid_on=paid.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn), renews_on=nxt.isoformat())
    ev = dict(paid_on=ds, premium_minor=ps, policy_last4=pn, renews_on=ns)
    finish(INS, 'premium_paid', c, sms_from(ins['name'].split()[0].upper()[:6]),
           '', body, recv, iso, ['life', 'sms_' + st, 'next_due'],
           'p_life_sms', e, ev, sms=True)


def p_bank_debit():
    ins = ch(IN_LIFE + IN_HEALTH[:3])
    c = 'IN'
    recv, iso = rand_recv(c)
    paid = recv
    prem = ri(200000, 4500000)
    pn = polno('plain')
    bank = ch(['HDFC Bank', 'ICICI Bank', 'Axis Bank', 'Kotak Bank'])
    acc = digits(4)
    ds = fdate(paid, ch(['dMy-', 'dmy-', 'dmy/']))
    ps = money(prem, 'INR', ch(['inr', 'rs', 'rs_nodot']))
    body = (f'Dear Customer, {ps} has been debited from your A/c XX{acc} on '
            f'{ds} towards premium payment to {ins["sender"].upper()} for '
            f'policy {pn} via BillPay. Avl Bal: {money(ri(1000000, 90000000), "INR", "inr")}. '
            f'Not you? Call 1800{digits(7)}. -{bank}')
    e = E('premium_paid', ins, paid_on=paid.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn))
    ev = dict(paid_on=ds, premium_minor=ps, policy_last4=pn)
    finish(INS, 'premium_paid', c, sms_from(bank.split()[0].upper()[:6]), '',
           body, recv, iso, ['bank_alert', 'balance_amount'], 'p_bank_debit',
           e, ev, sms=True)


def p_uae_motor_paid():
    ins = ch(AE_GENERAL)
    c = 'AE'
    recv, iso = rand_recv(c)
    paid = recv
    net = ri(90000, 600000) // 100 * 100
    vat = net * 5 // 100
    tot = net + vat
    pn = polno(ch(['uae', 'uae2']))
    st_ = add(paid, ri(0, 3))
    en = add(add_years(st_, 1), -1)
    ds, ts = fdate(paid, ch(['dmy/', 'dMy ', 'dMMy'])), \
        money(tot, 'AED', ch(['aed', 'aed_after', 'aed_tight']))
    sts, ens = fdate(st_, 'dmy/'), fdate(en, 'dmy/')
    rows = [('Payment reference', f'PAY{digits(10)}'),
            ('Payment date', ds), ('Policy no.', pn),
            ('Line of business', 'Motor Comprehensive'),
            ('Period of insurance', f'{sts} to {ens}'),
            ('Premium', money(net, 'AED', 'aed')),
            ('VAT (5%)', money(vat, 'AED', 'aed')),
            ('Amount paid', ts)]
    body = ('Dear Customer,\n\nWe confirm receipt of your payment. Your '
            'policy documents will follow in a separate email.\n\n'
            + kv_block(rows, ch(['pad', 'colon', 'pipe'])) + '\n\n'
            + footer(c))
    e = E('premium_paid', ins, policy_kind='motor', paid_on=paid.isoformat(),
          premium_minor=tot, currency='AED', policy_last4=last4(pn),
          start_on=st_.isoformat(), renews_on=en.isoformat(),
          kind_alt='policy_issued')
    ev = dict(policy_kind='Motor', paid_on=ds, premium_minor=ts,
              policy_last4=pn, start_on=sts, renews_on=ens)
    finish(INS, 'premium_paid', c, mail_from(ins, 'payments'), ch(
        ['Payment confirmation', f'Payment received for {pn}']), body, recv,
        iso, ['vat_breakdown', 'period'], 'p_uae_motor_paid', e, ev,
        fwd_p=0.1)


def p_takaful_receipt():
    ins = ch(AE_TAKAFUL)
    c = 'AE'
    recv, iso = rand_recv(c)
    paid = add(recv, -ri(0, 3))
    tot = ri(80000, 750000) // 100 * 100 + ch([0, 50])
    pn = polno('cert')
    ds, ts = fdate(paid, ch(['dmy/', 'dMy-'])), money(tot, 'AED', 'aed')
    fam = coin(0.5)
    body = (f'Contribution Receipt / إيصال اشتراك\n\nParticipant: '
            f'{person(c)}\nCertificate No.: {pn}\nPlan: '
            + ('Family Takaful (Protection)' if fam else 'Home Takaful')
            + f'\nContribution received: {ts}\nDate of receipt: {ds}\n'
            f'Payment channel: {ch(["Card", "Bank transfer", "Cash at branch"])}\n\n'
            'Your contribution is held in the participants\' risk fund and '
            'managed under the Wakala model.\n\n' + footer(c, 2))
    e = E('premium_paid', ins, policy_kind=None if fam else 'home',
          paid_on=paid.isoformat(), premium_minor=tot, currency='AED',
          policy_last4=last4(pn))
    ev = dict(paid_on=ds, premium_minor=ts, policy_last4=pn)
    if not fam:
        ev['policy_kind'] = 'Home Takaful'
    finish(INS, 'premium_paid', c, mail_from(ins), 'Contribution receipt',
           body, recv, iso, ['takaful', 'arabic', 'contribution'],
           'p_takaful_receipt', e, ev)


def p_pdf_receipt():
    ins = ch(IN_LIFE)
    c = 'IN'
    recv, iso = rand_recv(c)
    paid = add(recv, -ri(0, 4))
    base = ri(500000, 8000000) // 100 * 100
    gst = base * ch([225, 450]) // 10000
    tot = base + gst
    pn = polno('plain')
    nxt = add_years(paid, 1)
    plan = ch(['Jeevan Anand', 'Guaranteed Wealth Plus', 'Smart Platina Assure',
               'Saral Pension', 'Fortune Guarantee Plus'])
    ds, ns = fdate(paid, 'dmy/'), fdate(nxt, 'dmy/')
    body = (f'--- attachment: PremiumReceipt_{pn}.pdf (text) ---\n'
            f'{ins["sender"].upper()}\n'
            f'RENEWAL PREMIUM RECEIPT                       (Original)\n\n'
            f'Policy No : {pn}        Plan : {plan} (Savings Life Insurance '
            f'Plan)\nName : {person(c)}\n'
            f'Mode : Yly      Next Due : {ns}\n\n'
            f'Date of Receipt   Premium     GST        Total\n'
            f'{ds:<18}{num(base, dec=True):<12}{num(gst, dec=True):<11}'
            f'{num(tot, dec=True)}\n\n'
            f'Amount in words: Rupees as above only.\n'
            f'This receipt is valid subject to realisation of the payment.\n')
    e = E('premium_paid', ins, policy_kind='life_savings',
          paid_on=paid.isoformat(), premium_minor=tot, currency='INR',
          policy_last4=last4(pn), renews_on=nxt.isoformat())
    ev = dict(policy_kind='Savings Life Insurance', paid_on=ds,
              premium_minor=num(tot, dec=True), policy_last4=pn,
              renews_on=ns, currency='Rupees')
    finish(INS, 'premium_paid', c, mail_from(ins, 'eservices'),
           'Premium receipt ' + pn, 'Dear Policyholder,\nYour renewal '
           'premium receipt is attached and copied below.\n\n' + body, recv,
           iso, ['pdf_text', 'columns', 'gst_split'], 'p_pdf_receipt', e, ev)


def p_agent_reply():
    ins = ch(IN_HEALTH + IN_LIFE[:3])
    c = 'IN'
    recv, iso = rand_recv(c)
    paid = add(recv, -1)
    prem = ri(800000, 3500000)
    pn = polno(ch(['plain', 'slash']))
    agent = person(c)
    ds, ps = fdate(paid, ch(['dMy ', 'dMMy', 'Mdy'])), money(prem, 'INR')
    inner = (f'Dear Customer,\n\nWe acknowledge receipt of {ps} on {ds} '
             f'towards renewal premium of your policy {pn}.\n\nRegards,\n'
             f'{ins["sender"]}')
    body = reply_wrap(inner, ch([
        'Sir, payment done and acknowledged by the company. Policy copy will '
        'come in 2 days. Thanks for renewing with me.',
        'Hi, see the confirmation below. All set for this year.',
        'Received. Sharing the acknowledgement for your records.']),
        ins['sender'], paid, tags := ['agent'])
    body += f'\n\n--\n{agent}\nInsurance Advisor | +91 9{digits(9)}'
    e = E('premium_paid', ins, paid_on=paid.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn))
    ev = dict(paid_on=ds, premium_minor=ps, policy_last4=pn)
    finish(INS, 'premium_paid', c,
           f'{agent} <{agent.split()[0].lower()}.advisor@gmail.com>',
           'Re: Renewal payment ' + pn, body, recv, iso, tags,
           'p_agent_reply', e, ev)


def p_broker_paid():
    ins = ch(IN_GENERAL + IN_HEALTH)
    br, brd = ch(BROKER_IN)
    c = 'IN'
    recv, iso = rand_recv(c)
    prem = ri(300000, 2600000)
    ps = money(prem, 'INR', ch(['sym', 'sym_sp', 'rs']))
    tx = upl(3) + digits(9)
    when = fdate(recv, ch(['dMy ', 'Mdy3', 'dmy/']))
    body = (f'Payment successful!\n\nHi {person(c).split()[0]},\n\nWe have '
            f'received {ps} on {when} for your {ins["name"]} '
            + ch(['health insurance', 'car insurance', 'bike insurance']) +
            f' purchase. Transaction ID: {tx}.\n\nYour policy will be issued '
            f'by {ins["name"]} shortly and sent to this email. Usually this '
            f'takes under 30 minutes.\n\nTeam {br}')
    kw = [w for w in ['health insurance', 'car insurance', 'bike insurance']
          if w in body][0]
    e = E('premium_paid', ins, policy_kind='health' if 'health' in kw
          else 'motor', paid_on=recv.isoformat(), premium_minor=prem,
          currency='INR')
    ev = dict(policy_kind=kw, paid_on=when, premium_minor=ps)
    finish(INS, 'premium_paid', c, f'{br} <payments@{brd}>', ch(
        ['Payment successful', f'We received your payment of {ps}']), body,
        recv, iso, ['broker', 'no_policy_number'], 'p_broker_paid', e, ev)


def p_malayalam():
    ins = ch(IN_LIFE[:3] + IN_HEALTH[:2])
    c = 'IN'
    recv, iso = rand_recv(c)
    paid = recv
    prem = ri(200000, 3000000) // 100 * 100
    pn = polno('plain')
    ds, ps = fdate(paid, 'dmy/'), money(prem, 'INR', 'sym')
    body = (f'പ്രിയ ഉപഭോക്താവേ,\nനിങ്ങളുടെ പോളിസി {pn} പ്രീമിയം {ps} '
            f'{ds} ന് ലഭിച്ചു. നന്ദി.\n\nDear customer, we received the '
            f'premium of {ps} for policy {pn} on {ds}. Thank you.\n\n'
            f'{ins["sender"]}\n' + footer(c, 1))
    e = E('premium_paid', ins, paid_on=paid.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn))
    ev = dict(paid_on=ds, premium_minor=ps, policy_last4=pn)
    finish(INS, 'premium_paid', c, mail_from(ins), 'പ്രീമിയം ലഭിച്ചു / '
           'Premium received', body, recv, iso, ['malayalam'], 'p_malayalam',
           e, ev)


def p_usd_savings():
    ins = ch(AE_LIFE)
    c = 'AE'
    recv, iso = rand_recv(c)
    paid = add(recv, -ri(1, 5))
    prem = ch([250, 300, 500, 750, 1000, 1500]) * 100 * 100 // 100
    pn = f'{upl(1)}{digits(7)}'
    ds = fdate(paid, ch(['dMMy', 'dMy ', 'Mdy']))
    ps = money(prem, 'USD', ch(['usd', 'usd_after']))
    body = (f'Dear {person(c)},\n\nRegular premium received\n\nPlan number: '
            f'{pn}\nPlan type: Regular Savings Plan\nPremium received: {ps}\n'
            f'Date received: {ds}\nAllocated to: {ch(["Global Equity Fund", "Managed Balanced Fund", "US Dollar Bond Fund"])}\n\n'
            'Units are bought at the next valuation point. Your annual '
            'statement shows the full history.\n\n' + footer(c, 1))
    e = E('premium_paid', ins, policy_kind='life_savings',
          paid_on=paid.isoformat(), premium_minor=prem, currency='USD',
          policy_last4=last4(pn))
    ev = dict(policy_kind='Savings Plan', paid_on=ds, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'premium_paid', c, mail_from(ins, 'service'),
           'Premium received - plan ' + pn, body, recv, iso,
           ['usd', 'offshore_plan'], 'p_usd_savings', e, ev)


def p_nach_success():
    ins = ch(IN_LIFE[1:] + IN_HEALTH)
    c = 'IN'
    recv, iso = rand_recv(c)
    paid = add(recv, -ri(0, 2))
    prem = ri(100000, 900000) + ch([0, 0, 1, 99])
    pn = polno(ch(['plain', 'alpha']))
    ds, ps = fdate(paid, ch(['dMy-', 'dmy/', 'iso'])), money(prem, 'INR')
    body = (f'Hello,\n\nYour monthly premium of {ps} for policy {pn} was '
            f'successfully collected through auto debit (NACH) on {ds}.\n\n'
            f'Status: SUCCESS\nUMRN: {upl(4)}{digits(16)}\n\nNo action is '
            f'needed from you.\n\n' + footer(c, 2))
    e = E('premium_paid', ins, paid_on=paid.isoformat(), premium_minor=prem,
          currency='INR', policy_last4=last4(pn))
    ev = dict(paid_on=ds, premium_minor=ps, policy_last4=pn)
    finish(INS, 'premium_paid', c, mail_from(ins), ch(
        ['Auto debit successful', 'Premium collected via NACH']), body, recv,
        iso, ['autodebit', 'monthly'], 'p_nach_success', e, ev, fwd_p=0.1)


def p_uae_health_instalment():
    ins = ch(AE_HEALTH)
    c = 'AE'
    recv, iso = rand_recv(c)
    paid = recv
    inst = ri(30000, 260000) // 100 * 100
    pn = polno(ch(['uae', 'mixed']))
    n = ri(2, 11)
    nxt = add_months(paid, 1)
    ds, ps = fdate(paid, ch(['dmy/', 'dMy '])), money(inst, 'AED', 'aed')
    body = (f'Dear Member,\n\nWe received instalment {n} of 12 for your health '
            f'insurance policy {pn}.\n\nAmount: {ps}\nPaid on: {ds}\nNext '
            f'instalment: {fdate(nxt, "dmy/")}\n\nThank you for staying '
            f'covered.\n' + footer(c, 1))
    e = E('premium_paid', ins, policy_kind='health', paid_on=paid.isoformat(),
          premium_minor=inst, currency='AED', policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', paid_on=ds, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'premium_paid', c, mail_from(ins), 'Instalment received',
           body, recv, iso, ['instalment', 'two_dates'],
           'p_uae_health_instalment', e, ev)


# ================================================== insurance: policy_issued
def i_health_welcome():
    ins = ch(IN_HEALTH)
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, ri(0, 2))
    en = add(add_years(st_, 1), -1)
    prem = ri(900000, 5200000)
    si = ch([5, 10, 15, 25, 100]) * 100000 * 100
    pn = polno(ch(['slash', 'plain', 'dash']))
    plan = ch(HEALTH_PLANS)
    sts, ens = fdate(st_), fdate(en)
    lw = lakh_words(si)
    ss = (f'Rs. {lw}' if lw and coin(0.5) else money(si, 'INR', 'sym'))
    ps = money(prem, 'INR')
    body = (f'Welcome to the {ins["name"]} family!\n\nDear {person(c)},\n\n'
            f'Your health insurance policy has been issued. Your policy '
            f'kit with the e-card is attached.\n\n'
            + kv_block([('Policy number', pn), ('Plan', plan),
                        ('Policy start date', sts), ('Policy end date', ens),
                        ('Sum insured', ss), ('Premium paid', ps),
                        ('Members covered', str(ri(1, 4)))])
            + '\n\nFree look period: you can review the policy for 30 days '
            'and cancel it if you are not happy.\n\n' + footer(c))
    e = E('policy_issued', ins, policy_kind='health', start_on=st_.isoformat(),
          renews_on=en.isoformat(), premium_minor=prem, currency='INR',
          sum_insured_minor=si, policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', start_on=sts, renews_on=ens,
              premium_minor=ps, sum_insured_minor=ss, policy_last4=pn)
    finish(INS, 'policy_issued', c, mail_from(ins, 'welcome'), ch(
        ['Welcome! Your policy is issued', f'Policy kit - {pn}',
         'Your health insurance policy documents']), body, recv, iso,
        ['welcome_kit'] + (['lakh_words'] if 'Lakh' in ss or 'Crore' in ss
                           else []), 'i_health_welcome', e, ev, fwd_p=0.12)


def i_motor_schedule_pdf():
    ins = ch(IN_GENERAL)
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, ri(0, 5))
    en = add(add_years(st_, 1), -1)
    od = ri(300000, 2000000)
    tp = ch([209400, 341600, 749000])
    net = od + tp
    gst = net * 18 // 100
    tot = net + gst
    idv = ri(30, 160) * 10000 * 100
    pn = polno(ch(['og', 'slash', 'plain']))
    car = ch(CARS_IN)
    reg = reg_in()
    sts = f'00:00 hrs of {fdate(st_, "dMy-")}'
    ens = f'midnight of {fdate(en, "dMy-")}'
    body = (f'--- attachment: Policy_Schedule_{last4(pn)}.pdf (text) ---\n'
            f'POLICY SCHEDULE CUM CERTIFICATE OF INSURANCE\n'
            f'Private Car Package Policy\n{ins["sender"]}\n\n'
            f'Policy No: {pn}\n'
            f'Period of Insurance: From {sts} To {ens}\n'
            f'Registration No: {reg}     Make/Model: {car}\n'
            f'Engine No: {upl(2)}{digits(8)}  Chassis No: MA{digits(1)}{upl(3)}{digits(11)}\n\n'
            f'Insured Declared Value (IDV)    {num(idv, dec=True)}\n'
            f'Own Damage Premium (A)          {num(od, dec=True)}\n'
            f'Liability Premium (B)           {num(tp, dec=True)}\n'
            f'Net Premium (A+B)               {num(net, dec=True)}\n'
            f'GST                             {num(gst, dec=True)}\n'
            f'Total Premium (Rs.)             {num(tot, dec=True)}\n\n'
            f'Limitations as to use: The policy covers use for any purpose '
            f'other than hire or reward.\n\x0c\nPage 2\nIMT endorsements '
            f'applicable: IMT 22, IMT 28\n')
    e = E('policy_issued', ins, policy_kind='motor', start_on=st_.isoformat(),
          renews_on=en.isoformat(), premium_minor=tot, currency='INR',
          sum_insured_minor=idv, policy_last4=last4(pn))
    ev = dict(policy_kind='Private Car', start_on=fdate(st_, 'dMy-'),
              renews_on=fdate(en, 'dMy-'), premium_minor=num(tot, dec=True),
              sum_insured_minor=num(idv, dec=True), policy_last4=pn,
              currency='Rs.')
    finish(INS, 'policy_issued', c, mail_from(ins, 'motorpolicy'),
           f'Your car insurance policy {pn}', 'Dear Customer,\nThank you '
           'for choosing us. Please find your policy schedule below.\n\n'
           + body, recv, iso, ['pdf_text', 'premium_breakup'],
           'i_motor_schedule_pdf', e, ev)


def i_uae_motor_cert():
    ins = ch(AE_GENERAL)
    c = 'AE'
    recv, iso = rand_recv(c)
    st_ = add(recv, ri(0, 3))
    en = add(add_years(st_, 1), -1)
    tot = ri(100000, 650000) // 100 * 100 + ch([0, 0, 25])
    val = ri(30, 300) * 1000 * 100
    pn = polno(ch(['uae', 'uae2']))
    ar = coin(0.5)
    sts, ens = fdate(st_, ch(['dmy/', 'dMy-'])), fdate(en, ch(['dmy/', 'dMy-']))
    ts, vs = money(tot, 'AED', 'aed'), money(val, 'AED', ch(['aed', 'aed_plain']))
    body = html_table(
        [('Policy No', pn), ('Insured', person(c)),
         ('Vehicle', f'{ch(CARS_AE)} | {reg_ae()}'),
         ('Cover', 'Comprehensive motor insurance'),
         ('Sum insured', vs), ('Effective from', sts), ('Expiry', ens),
         ('Total premium incl. VAT', ts)],
        'Motor insurance certificate',
        'Your policy is now active. Keep this certificate in your vehicle '
        'or on your phone for police checks.'
        + ('\n\nوثيقة التأمين سارية المفعول.' if ar else ''), footer(c, 2))
    e = E('policy_issued', ins, policy_kind='motor', start_on=st_.isoformat(),
          renews_on=en.isoformat(), premium_minor=tot, currency='AED',
          sum_insured_minor=val, policy_last4=last4(pn))
    ev = dict(policy_kind='motor insurance', start_on=sts, renews_on=ens,
              premium_minor=ts, sum_insured_minor=vs, policy_last4=pn)
    finish(INS, 'policy_issued', c, mail_from(ins, 'motor'), ch(
        ['Your motor policy is issued', 'Motor certificate ' + pn]), body,
        recv, iso, ['table'] + (['arabic'] if ar else []),
        'i_uae_motor_cert', e, ev, fwd_p=0.1)


def i_term_welcome():
    ins = ch(IN_LIFE[1:])
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(0, 4))
    nxt = add_years(st_, 1)
    prem = ri(900000, 5500000) + ch([0, 0, 47])
    sa = ch([50, 75, 100, 150, 200]) * 100000 * 100
    pn = polno(ch(['plain', 'alpha']))
    plan = ch(['iProtect Smart', 'Click 2 Protect Supreme', 'eShield Next',
               'Smart Secure Plus', 'Sampoorna Raksha Promise'])
    lw = lakh_words(sa)
    sas = f'Rs. {lw}' if lw and coin(0.6) else money(sa, 'INR', 'sym')
    sts, ns = fdate(st_), fdate(nxt)
    ps = money(prem, 'INR')
    body = (f'Dear {person(c)},\n\nCongratulations! Your term insurance '
            f'policy {plan} is now issued.\n\nPolicy number: {pn}\nDate of '
            f'commencement of risk: {sts}\nSum assured: {sas}\nAnnual '
            f'premium: {ps}\nPremium paying term: {ri(10, 40)} years\nNext '
            f'premium due date: {ns}\nNominee: {person(c)} ({ch(["Spouse", "Mother", "Father", "Son"])})\n\n'
            f'Your policy document is attached (password: your date of birth '
            f'in DDMMYYYY).\n\n' + footer(c))
    e = E('policy_issued', ins, policy_kind='life_term',
          start_on=st_.isoformat(), renews_on=nxt.isoformat(),
          premium_minor=prem, currency='INR', sum_insured_minor=sa,
          policy_last4=last4(pn))
    ev = dict(policy_kind='term insurance', start_on=sts, renews_on=ns,
              premium_minor=ps, sum_insured_minor=sas, policy_last4=pn)
    finish(INS, 'policy_issued', c, mail_from(ins, 'newbusiness'), ch(
        ['Your policy is issued - welcome', 'Policy document for ' + pn]),
        body, recv, iso, ['life', 'nominee'], 'i_term_welcome', e, ev)


def i_travel_trip():
    c = ch(['IN', 'AE'])
    ins = ch(IN_GENERAL[:6] if c == 'IN' else AE_GENERAL[:6])
    recv, iso = rand_recv(c)
    st_ = add(recv, ri(3, 40))
    en = add(st_, ri(4, 25))
    cur = 'INR' if c == 'IN' else 'AED'
    prem = ri(80000, 600000) if c == 'IN' else ri(4500, 60000)
    cov = ch([50000, 100000, 250000]) * 100
    pn = polno(ch(['dash', 'alpha', 'uae2']))
    dest = ch(['Schengen', 'United Kingdom', 'Thailand', 'Japan', 'USA',
               'Georgia'])
    sts, ens = fdate(st_), fdate(en)
    ps = money(prem, cur)
    body = (f'Bon voyage!\n\nYour travel insurance policy for {dest} is '
            f'confirmed.\n\nPolicy: {pn}\nTravel dates: {sts} - {ens}\n'
            f'Travellers: {ri(1, 4)}\nMedical cover: {money(cov, "USD", "usd")}\n'
            f'Premium paid: {ps}\n\nIn an emergency call our 24x7 assistance '
            f'partner on +{digits(2)} {digits(9)}. Show the attached '
            f'certificate at the visa centre.\n\n{ins["sender"]}\n'
            + footer(c, 1))
    e = E('policy_issued', ins, policy_kind='travel', start_on=st_.isoformat(),
          renews_on=en.isoformat(), premium_minor=prem, currency=cur,
          policy_last4=last4(pn))
    ev = dict(policy_kind='travel insurance', start_on=sts, renews_on=ens,
              premium_minor=ps, policy_last4=pn)
    finish(INS, 'policy_issued', c, mail_from(ins, 'travel'), ch(
        [f'Travel insurance confirmed: {dest}', 'Your travel certificate']),
        body, recv, iso, ['usd_cover_other_currency'], 'i_travel_trip', e, ev)


def i_renewal_confirmation():
    c = ch(['IN', 'IN', 'AE'])
    ins = ch(IN_GENERAL + IN_HEALTH if c == 'IN' else AE_GENERAL + AE_HEALTH)
    recv, iso = rand_recv(c)
    st_ = add(recv, ri(1, 10))
    en = add(add_years(st_, 1), -1)
    cur = 'INR' if c == 'IN' else 'AED'
    prem = ri(500000, 3000000) if c == 'IN' else ri(90000, 900000)
    pn = polno(ch(['slash', 'plain']) if c == 'IN' else ch(['uae', 'uae2']))
    kw = ch(['health insurance', 'car insurance', 'home insurance'])
    sts, ens = fdate(st_), fdate(en)
    ps = money(prem, cur)
    body = (f'Thank you for renewing!\n\nYour {kw} policy {pn} has been '
            f'renewed for another year.\n\nNew policy period: {sts} to '
            f'{ens}\nRenewal premium received: {ps}\n\nThe renewed policy '
            f'schedule is attached. Your previous policy ends the day before '
            f'the new period begins.\n\n' + footer(c))
    pk = {'health insurance': 'health', 'car insurance': 'motor',
          'home insurance': 'home'}[kw]
    e = E('policy_issued', ins, policy_kind=pk, start_on=st_.isoformat(),
          renews_on=en.isoformat(), premium_minor=prem, currency=cur,
          policy_last4=last4(pn), kind_alt='premium_paid')
    ev = dict(policy_kind=kw, start_on=sts, renews_on=ens, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'policy_issued', c, mail_from(ins), ch(
        ['Policy renewed successfully', f'Renewal confirmation - {pn}']),
        body, recv, iso, ['renewed'], 'i_renewal_confirmation', e, ev,
        fwd_p=0.15)


def i_bike_sms():
    ins = ch([x for x in IN_GENERAL if x['name'] in
              ('Go Digit', 'Acko', 'ICICI Lombard', 'Tata AIG')])
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = recv
    en = add(add_years(st_, 1), -1)
    prem = ri(60000, 250000)
    pn = polno(ch(['alpha', 'plain']))
    reg = reg_in()
    ps = money(prem, 'INR', ch(['sym', 'rs_nodot']))
    ens = fdate(en, ch(['dMy2', 'dmy/', 'dMy-']))
    word = ch(['two wheeler policy', 'bike policy', 'two-wheeler insurance'])
    body = (f'Your {word} {pn} for {reg} is issued. Premium {ps}. Valid till '
            f'{ens}. Download: {ins["domain"]}/p/{upl(6).lower()} -{ins["sender"]}')
    e = E('policy_issued', ins, policy_kind='motor', renews_on=en.isoformat(),
          premium_minor=prem, currency='INR', policy_last4=last4(pn))
    ev = dict(policy_kind=word, renews_on=ens, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'policy_issued', c, sms_from(ins['name'].split()[-1].upper()[:6]),
           '', body, recv, iso, ['two_wheeler'], 'i_bike_sms', e, ev,
           sms=True)


def i_ulip_welcome():
    ins = ch(IN_LIFE[1:])
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(1, 6))
    prem = ri(5000000, 20000000) // 10000 * 10000
    sa = prem * 10
    pn = polno('plain')
    plan = ch(['Click 2 Wealth', 'Smart Wealth Plan', 'Fortune Pro',
               'Signature Platinum'])
    sts = fdate(st_)
    ps, sas = money(prem, 'INR'), money(sa, 'INR')
    body = (f'Dear {person(c)},\n\nWelcome aboard. Your Unit Linked '
            f'Insurance Plan {plan} has been issued.\n\n'
            f'Policy No. | {pn}\nPolicy issuance date | {sts}\n'
            f'Annualised premium | {ps}\nSum assured | {sas}\n'
            f'Fund option | {ch(["Growth Fund", "Bluechip Equity", "Balanced Fund"])} 100%\n\n'
            f'Units will be allocated at the NAV of the date of issuance. '
            f'In unit linked policies the investment risk is borne by the '
            f'policyholder.\n\n' + footer(c, 2))
    e = E('policy_issued', ins, policy_kind='life_savings',
          start_on=st_.isoformat(), premium_minor=prem, currency='INR',
          sum_insured_minor=sa, policy_last4=last4(pn))
    ev = dict(policy_kind='Unit Linked Insurance', start_on=sts,
              premium_minor=ps, sum_insured_minor=sas, policy_last4=pn)
    finish(INS, 'policy_issued', c, mail_from(ins, 'welcome'),
           f'{plan}: your policy is issued', body, recv, iso,
           ['ulip', 'pipes'], 'i_ulip_welcome', e, ev)


def i_broker_issued():
    c = ch(['IN', 'AE'])
    if c == 'IN':
        ins = ch(IN_GENERAL + IN_HEALTH)
        br, brd = ch(BROKER_IN)
        cur = 'INR'
        prem = ri(300000, 3000000)
        pn = polno(ch(['og', 'dash', 'slash']))
    else:
        ins = ch(AE_GENERAL)
        br, brd = ch(BROKER_AE)
        cur = 'AED'
        prem = ri(80000, 500000)
        pn = polno(ch(['uae', 'uae2']))
    recv, iso = rand_recv(c)
    st_ = add(recv, ri(0, 2))
    en = add(add_years(st_, 1), -1)
    kw = ch(['car insurance', 'motor insurance', 'health insurance'])
    sts, ens, ps = fdate(st_), fdate(en), money(prem, cur)
    body = (f'Hi {person(c).split()[0]},\n\nGreat news! {ins["name"]} has '
            f'issued your {kw} policy.\n\n'
            f'Insurer: {ins["name"]}\nPolicy number: {pn}\nCover starts: '
            f'{sts}\nCover ends: {ens}\nYou paid: {ps}\n\n'
            f'Download the policy PDF from your {br} account. Need help with a '
            f'claim? We are with you.\n\nCheers,\nTeam {br}\n'
            f'{br} is a licensed insurance broker. Insurance is the subject '
            f'matter of solicitation.')
    pk = 'health' if 'health' in kw else 'motor'
    e = E('policy_issued', ins, policy_kind=pk, start_on=st_.isoformat(),
          renews_on=en.isoformat(), premium_minor=prem, currency=cur,
          policy_last4=last4(pn))
    ev = dict(policy_kind=kw, start_on=sts, renews_on=ens, premium_minor=ps,
              policy_last4=pn)
    finish(INS, 'policy_issued', c, f'{br} <hello@{brd}>', ch(
        ['Your policy is ready', f'Policy issued by {ins["name"]}']), body,
        recv, iso, ['broker'], 'i_broker_issued', e, ev, fwd_p=0.1)


def i_uae_health_card():
    ins = ch(AE_HEALTH)
    tpa = ch(TPA_AE)
    c = 'AE'
    recv, iso = rand_recv(c)
    st_ = add(recv, ri(0, 7))
    en = add(add_years(st_, 1), -1)
    pn = polno(ch(['uae', 'mixed']))
    sts, ens = fdate(st_, ch(['dmy/', 'dMy '])), fdate(en, ch(['dmy/', 'dMy ']))
    body = (f'Dear Member,\n\nYour health insurance with {ins["name"]} is '
            f'active. Your digital member card is attached.\n\nPolicy '
            f'number: {pn}\nMember ID: {digits(4)}-{digits(6)}-{digits(2)}\n'
            f'Network: {ch(["Gold", "Silver", "Platinum", "Restricted Care"])}\n'
            f'Valid from {sts} to {ens}\nClaims administered by: {tpa}\n\n'
            f'Present your Emirates ID at any network clinic.\n\n'
            f'{tpa} on behalf of {ins["name"]}\n' + footer(c, 1))
    e = E('policy_issued', ins, policy_kind='health', start_on=st_.isoformat(),
          renews_on=en.isoformat(), policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', start_on=sts, renews_on=ens,
              policy_last4=pn)
    finish(INS, 'policy_issued', c,
           f'{tpa} <members@{tpa.split()[0].lower()}.ae>',
           'Your health insurance card', body, recv, iso, ['tpa', 'no_premium'],
           'i_uae_health_card', e, ev)


# ================================================== insurance: claim_update
HOSP_IN = ['Apollo Hospitals, Jubilee Hills', 'Manipal Hospital, Old Airport '
           'Road', 'Fortis Memorial Research Institute', 'Aster Medcity, '
           'Kochi', 'Kokilaben Dhirubhai Ambani Hospital', 'KIMS Health, '
           'Thiruvananthapuram', 'Narayana Health City']
HOSP_AE = ['Mediclinic City Hospital', 'Aster Clinic, Al Qusais',
           'NMC Royal Hospital', 'Cleveland Clinic Abu Dhabi',
           'King\'s College Hospital Dubai', 'Burjeel Hospital']


def clm_no(country):
    return (f'CLM{digits(8)}' if country == 'IN' and coin() else
            f'{ri(10, 99)}{digits(6)}{upl(1)}' if country == 'IN' else
            f'CL-{digits(7)}')


def c_cashless_approved():
    ins = ch(IN_HEALTH + IN_GENERAL[:3])
    tpa = ch(TPA_IN + [None, None])
    c = 'IN'
    recv, iso = rand_recv(c)
    est = ri(8000000, 60000000) // 100 * 100
    appr = est - ri(500000, 3000000) // 100 * 100
    cl = clm_no(c)
    pn = polno(ch(['slash', 'plain']))
    es, as_ = money(est, 'INR', 'rs'), money(appr, 'INR', 'rs')
    sender = tpa or ins['sender']
    body = (f'CASHLESS AUTHORISATION LETTER\n\nTo: The Medical Superintendent, '
            f'{ch(HOSP_IN)}\n\nPatient: {person(c)}\nClaim No: {cl}\n'
            f'Policy No: {pn}\nInsurer: {ins["sender"]}\n\n'
            f'Estimated amount: {es}\nAmount authorised: {as_}\n\n'
            f'Please note the amount authorised is subject to the terms of '
            f'the health insurance policy. Non-medical items are payable by '
            f'the patient.\n\n'
            + (f'{tpa} (TPA) for {ins["sender"]}' if tpa else ins['sender']))
    e = E('claim_update', ins, policy_kind='health', claim_status='approved',
          claim_amount_minor=appr, currency='INR', policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', claim_amount_minor=as_,
              policy_last4=pn)
    frm = (f'{tpa} <preauth@{tpa.split()[0].lower()}.in>' if tpa else
           mail_from(ins, 'claims'))
    finish(INS, 'claim_update', c, frm, ch(
        [f'Cashless approval - Claim {cl}', f'Pre-authorisation approved {cl}']),
        body, recv, iso, ['cashless', 'two_amounts'] + (['tpa'] if tpa else []),
        'c_cashless_approved', e, ev)


def c_reimb_paid():
    ins = ch(IN_HEALTH + IN_GENERAL[:4])
    c = 'IN'
    recv, iso = rand_recv(c)
    clm = ri(1500000, 25000000)
    paid_amt = clm - ri(0, 400000)
    cl = clm_no(c)
    pn = polno(ch(['slash', 'plain', 'alpha']))
    ps = money(paid_amt, 'INR', ch(['sym', 'inr', 'rs']))
    body = (f'Dear {person(c)},\n\nYour reimbursement claim {cl} under '
            f'policy {pn} has been settled.\n\n'
            f'Amount claimed: {money(clm, "INR", "sym")}\n'
            f'Amount paid: {ps}\n'
            f'Deductions: {money(clm - paid_amt, "INR", "sym")} '
            f'(non-payable consumables)\n'
            f'Paid by NEFT to A/c XXXX{digits(4)} on '
            f'{fdate(add(recv, -1))}, UTR {upl(4)}R{digits(15)}.\n\n'
            f'Get well soon.\n{ins["sender"]} Claims\n' + footer(c, 1))
    e = E('claim_update', ins, claim_status='paid',
          claim_amount_minor=paid_amt, currency='INR', policy_last4=last4(pn))
    ev = dict(claim_amount_minor=ps, policy_last4=pn)
    finish(INS, 'claim_update', c, mail_from(ins, 'claims'), ch(
        [f'Claim {cl} settled', 'Your claim payment has been processed']),
        body, recv, iso, ['reimbursement', 'deductions'], 'c_reimb_paid', e,
        ev, fwd_p=0.12)


def c_info_requested():
    c = ch(['IN', 'AE'])
    ins = ch(IN_HEALTH if c == 'IN' else AE_HEALTH)
    recv, iso = rand_recv(c)
    cur = 'INR' if c == 'IN' else 'AED'
    clm = ri(500000, 9000000) if c == 'IN' else ri(40000, 900000)
    cl = clm_no(c)
    docs = R.sample(['Original discharge summary', 'Final hospital bill with '
                     'break-up', 'Pharmacy bills with prescriptions',
                     'Investigation reports', 'Cancelled cheque',
                     'Doctor\'s certificate on first consultation'], 3)
    cs = money(clm, cur)
    body = (f'Dear Customer,\n\nWe are processing your claim {cl} for '
            f'{cs}. To proceed we need the following documents:\n\n'
            + '\n'.join(f'{i + 1}. {d}' for i, d in enumerate(docs)) +
            f'\n\nPlease upload them within 15 days, otherwise the claim may '
            f'be closed. Ignore if already submitted.\n\nClaims Team\n'
            f'{ins["sender"]}\n' + footer(c, 1))
    e = E('claim_update', ins, claim_status='info_requested',
          claim_amount_minor=clm, currency=cur)
    ev = dict(claim_amount_minor=cs)
    finish(INS, 'claim_update', c, mail_from(ins, 'claims'), ch(
        [f'Documents required: claim {cl}', 'Action needed on your claim',
         'Deficiency letter']), body, recv, iso, ['numbered_list'],
        'c_info_requested', e, ev)


def c_registered():
    c = ch(['IN', 'AE'])
    if c == 'IN':
        ins = ch(IN_GENERAL + IN_HEALTH)
        cur = 'INR'
        clm = ri(300000, 8000000)
        pn = polno(ch(['slash', 'plain', 'og']))
    else:
        ins = ch(AE_GENERAL + AE_HEALTH)
        cur = 'AED'
        clm = ri(30000, 1500000)
        pn = polno(ch(['uae', 'uae2']))
    recv, iso = rand_recv(c)
    cl = clm_no(c)
    kw = ch(['motor claim', 'health claim', 'home insurance claim', 'claim'])
    cs = money(clm, cur)
    body = (f'Hello,\n\nWe have registered your {kw}.\n\n'
            f'Claim reference: {cl}\nPolicy: {pn}\nClaimed amount: {cs}\n'
            f'Date of intimation: {fdate(recv)}\n\nA claims handler will '
            f'contact you within 2 working days. Track your claim in the app '
            f'using the claim reference.\n\n{ins["sender"]}')
    pk = {'motor claim': 'motor', 'health claim': 'health',
          'home insurance claim': 'home'}.get(kw)
    e = E('claim_update', ins, policy_kind=pk, claim_status='submitted',
          claim_amount_minor=clm, currency=cur, policy_last4=last4(pn))
    ev = dict(claim_amount_minor=cs, policy_last4=pn)
    if pk:
        ev['policy_kind'] = kw
    finish(INS, 'claim_update', c, mail_from(ins, 'claims'), ch(
        [f'Claim registered: {cl}', 'We have received your claim']), body,
        recv, iso, ['registered'], 'c_registered', e, ev, fwd_p=0.1)


def c_rejected():
    c = ch(['IN', 'IN', 'AE'])
    ins = ch(IN_HEALTH + IN_GENERAL[:3] if c == 'IN' else AE_HEALTH)
    recv, iso = rand_recv(c)
    cur = 'INR' if c == 'IN' else 'AED'
    clm = ri(400000, 12000000) if c == 'IN' else ri(50000, 700000)
    cl = clm_no(c)
    pn = polno(ch(['plain', 'slash']) if c == 'IN' else 'uae')
    reason = ch(['the treatment falls under the 2 year waiting period for '
                 'specified diseases', 'the condition is pre-existing and '
                 'was not declared in the proposal', 'hospitalisation was '
                 'for less than 24 hours and the procedure is not a listed '
                 'day care procedure', 'the claim was intimated after the '
                 'allowed time'])
    cs = money(clm, cur)
    body = (f'Dear {person(c)},\n\nSub: Repudiation of claim {cl} under '
            f'policy {pn}\n\nWe have carefully reviewed your claim for {cs}. '
            f'We regret to inform you that the claim is not payable because '
            f'{reason}.\n\nIf you disagree you may write to our grievance '
            f'cell within 30 days or approach the Insurance Ombudsman.\n\n'
            f'Yours faithfully,\nClaims Department\n{ins["sender"]}\n'
            + footer(c, 1))
    e = E('claim_update', ins, claim_status='rejected',
          claim_amount_minor=clm, currency=cur, policy_last4=last4(pn))
    ev = dict(claim_amount_minor=cs, policy_last4=pn)
    finish(INS, 'claim_update', c, mail_from(ins, 'claims'), ch(
        ['Claim decision', f'Claim {cl}: repudiation letter']), body, recv,
        iso, ['repudiation'], 'c_rejected', e, ev)


def c_motor_survey():
    c = ch(['IN', 'AE'])
    if c == 'IN':
        ins = ch(IN_GENERAL)
        cur, amt = 'INR', ri(1500000, 18000000)
        pn = polno(ch(['og', 'slash']))
        veh = f'{ch(CARS_IN)} ({reg_in()})'
    else:
        ins = ch(AE_GENERAL)
        cur, amt = 'AED', ri(150000, 2500000)
        pn = polno(ch(['uae', 'uae2']))
        veh = f'{ch(CARS_AE)} ({reg_ae()})'
    recv, iso = rand_recv(c)
    cl = clm_no(c)
    as_ = money(amt, cur)
    garage = ch(['Al Tayer Motors Bodyshop', 'Galadari Service Centre',
                 'Kun Hyundai, Bengaluru', 'Popular Maruti Workshop, Kochi',
                 'AutoPro Garage LLC'])
    body = (f'Dear Customer,\n\nUpdate on your motor claim {cl} for {veh}.\n\n'
            f'The survey is complete and the repair estimate has been '
            f'approved for {as_} (after depreciation and your deductible). '
            f'The garage {garage} can start work. Please collect the vehicle '
            f'after paying the excess and any non-covered parts.\n\n'
            f'Policy number: {pn}\n\n{ins["sender"]} Motor Claims')
    e = E('claim_update', ins, policy_kind='motor', claim_status='approved',
          claim_amount_minor=amt, currency=cur, policy_last4=last4(pn))
    ev = dict(policy_kind='motor claim', claim_amount_minor=as_,
              policy_last4=pn)
    finish(INS, 'claim_update', c, mail_from(ins, 'motorclaims'),
           f'Claim {cl} - estimate approved', body, recv, iso,
           ['survey', 'garage'], 'c_motor_survey', e, ev, fwd_p=0.1)


def c_uae_tpa_paid():
    ins = ch(AE_HEALTH)
    tpa = ch(TPA_AE)
    c = 'AE'
    recv, iso = rand_recv(c)
    amt = ri(15000, 900000)
    cl = clm_no(c)
    as_ = money(amt, 'AED', ch(['aed', 'aed_after', 'dhs']))
    st = ch(['tbl', 'txt'])
    rows = [('Claim no.', cl), ('Member', person(c)),
            ('Provider', ch(HOSP_AE)), ('Service date', fdate(add(recv, -ri(10, 40)))),
            ('Status', 'Paid'), ('Amount paid', as_),
            ('Payment date', fdate(recv))]
    intro = (f'Your reimbursement claim has been paid by bank transfer. '
             f'This claim is processed by {tpa} on behalf of '
             f'{ins["name"]}.')
    body = (html_table(rows, 'Claim payment advice', intro, footer(c, 1))
            if st == 'tbl' else intro + '\n\n' + kv_block(rows) + '\n\n'
            + footer(c, 1))
    e = E('claim_update', ins, claim_status='paid', claim_amount_minor=amt,
          currency='AED')
    ev = dict(claim_amount_minor=as_)
    finish(INS, 'claim_update', c,
           f'{tpa} <claims@{tpa.split()[0].lower()}.ae>',
           f'Claim {cl} paid', body, recv, iso, ['tpa', 'table'],
           'c_uae_tpa_paid', e, ev)


def c_sms_status():
    c = 'IN'
    ins = ch(IN_HEALTH + IN_GENERAL[:5])
    recv, iso = rand_recv(c)
    amt = ri(200000, 9000000)
    cl = clm_no(c)
    st = ch(['paid', 'approved', 'submitted'])
    as_ = money(amt, 'INR', ch(['rs', 'rs_nodot', 'inr']))
    if st == 'paid':
        body = (f'Claim {cl}: {as_} has been paid to your bank a/c ending '
                f'{digits(4)} via NEFT. -{ins["sender"]}')
    elif st == 'approved':
        body = (f'Good news! Your claim {cl} is approved for {as_}. Payment '
                f'will be credited in 3-5 working days. -{ins["name"]}')
    else:
        body = (f'We have received your claim {cl} for {as_}. Track status at '
                f'{ins["domain"]}/claims. -{ins["name"]}')
    e = E('claim_update', ins, claim_status=st, claim_amount_minor=amt,
          currency='INR')
    ev = dict(claim_amount_minor=as_)
    finish(INS, 'claim_update', c, sms_from(ins['name'].split()[0].upper()[:6]),
           '', body, recv, iso, ['sms_' + st], 'c_sms_status', e, ev,
           sms=True)


def c_travel_paid():
    c = ch(['IN', 'AE'])
    ins = ch(IN_GENERAL[:6] if c == 'IN' else AE_GENERAL[:6])
    recv, iso = rand_recv(c)
    cur = ch(['EUR', 'USD'])
    amt = ri(8000, 250000)
    cl = clm_no(c)
    why = ch(['baggage delay', 'trip cancellation', 'outpatient treatment '
              'abroad', 'missed connection'])
    as_ = money(amt, cur)
    body = (f'Dear {person(c)},\n\nYour travel insurance claim {cl} for '
            f'{why} has been paid.\n\nAmount paid: {as_}\nPaid to: card '
            f'ending {digits(4)}\n\nThe amount may show in your local '
            f'currency at your bank\'s exchange rate.\n\n{ins["sender"]} '
            f'Travel Claims')
    e = E('claim_update', ins, policy_kind='travel', claim_status='paid',
          claim_amount_minor=amt, currency=cur)
    ev = dict(policy_kind='travel insurance', claim_amount_minor=as_)
    finish(INS, 'claim_update', c, mail_from(ins, 'travelclaims'),
           'Travel claim paid', body, recv, iso, ['foreign_currency'],
           'c_travel_paid', e, ev)


def c_partial_reply():
    ins = ch(IN_HEALTH)
    c = 'IN'
    recv, iso = rand_recv(c)
    clm = ri(3000000, 20000000)
    appr = clm * ch([60, 70, 80, 85]) // 100 // 100 * 100
    cl = clm_no(c)
    as_ = money(appr, 'INR', 'sym')
    inner = (f'Claim {cl} has been approved for {as_} against the claimed '
             f'amount of {money(clm, "INR", "sym")}. Room rent '
             f'proportionate deduction applied as per policy terms. '
             f'Payment will be released within 7 working days.\n\n'
             f'{ins["sender"]} Claims')
    me = person(c)
    body = reply_wrap(inner, ch(['Why so much deduction?? Calling them now.',
                                 'Bhai, they cut almost 20%. Is this normal?',
                                 'Noted, thanks.']), ins['sender'], recv,
                      tags := ['partial'])
    e = E('claim_update', ins, claim_status='approved',
          claim_amount_minor=appr, currency='INR')
    ev = dict(claim_amount_minor=as_)
    finish(INS, 'claim_update', c,
           f'{me} <{me.split()[0].lower()}{digits(2)}@gmail.com>',
           f'Re: Claim {cl} approved', body, recv, iso, tags,
           'c_partial_reply', e, ev)


# ================================================== insurance: policy_ended
def e_surrender():
    ins = ch(IN_LIFE + AE_LIFE)
    c = ins['country']
    recv, iso = rand_recv(c)
    cur = 'INR' if c == 'IN' else 'USD'
    sv = ri(5000000, 90000000) if c == 'IN' else ri(500000, 4000000)
    pn = polno('plain') if c == 'IN' else f'{upl(1)}{digits(7)}'
    body = (f'Dear {person(c)},\n\nAs requested, your policy {pn} has been '
            f'surrendered with effect from {fdate(add(recv, -ri(1, 6)))}.\n\n'
            f'Surrender value paid: {money(sv, cur)}\n'
            f'Credited to your registered bank account.\n\n'
            f'All benefits under the policy have ceased. We are sorry to see '
            f'you go.\n\n' + footer(c, 1))
    e = E('policy_ended', ins, end_reason='surrendered',
          policy_last4=last4(pn))
    ev = dict(policy_last4=pn)
    finish(INS, 'policy_ended', c, mail_from(ins, 'service'), ch(
        ['Policy surrender processed', f'Surrender of policy {pn}']), body,
        recv, iso, ['surrender'], 'e_surrender', e, ev)


def e_freelook():
    c = ch(['IN', 'IN', 'AE'])
    ins = ch(IN_LIFE + IN_HEALTH if c == 'IN' else AE_LIFE + AE_HEALTH)
    recv, iso = rand_recv(c)
    cur = 'INR' if c == 'IN' else 'AED'
    ref = ri(500000, 9000000) if c == 'IN' else ri(50000, 900000)
    pn = polno('plain') if c == 'IN' else polno('uae')
    body = (f'Dear Customer,\n\nWe have received your free look cancellation '
            f'request for policy {pn}. The policy stands cancelled from '
            f'inception.\n\nRefund amount: {money(ref, cur)} (premium less '
            f'stamp duty and medical costs)\nThe refund will reach your '
            f'account within 7 working days.\n\n' + footer(c, 1))
    e = E('policy_ended', ins, end_reason='cancelled', policy_last4=last4(pn))
    ev = dict(policy_last4=pn)
    finish(INS, 'policy_ended', c, mail_from(ins), ch(
        ['Free look cancellation processed', 'Policy cancelled - refund '
         'initiated']), body, recv, iso, ['free_look', 'refund_amount'],
        'e_freelook', e, ev)


def e_lapsed():
    ins = ch(IN_LIFE)
    c = 'IN'
    recv, iso = rand_recv(c)
    pn = polno(ch(['plain', 'alpha']))
    due = add(recv, -ri(800, 1200))
    body = (f'Dear Policyholder,\n\nPolicy number {pn}\n\nThe premium due on '
            f'{fdate(due)} was not paid within the grace period and the '
            f'revival period allowed under the policy has also ended. Your policy has '
            f'lapsed and is now terminated. No benefits are payable under '
            f'this policy.\n\nTo buy a new plan, speak to your advisor.\n\n'
            + footer(c, 2))
    e = E('policy_ended', ins, end_reason='lapsed', policy_last4=last4(pn))
    ev = dict(policy_last4=pn)
    finish(INS, 'policy_ended', c, mail_from(ins, 'service'),
           'Policy terminated: lapsed', body, recv, iso, ['lapsed'],
           'e_lapsed', e, ev)


def e_motor_sold():
    c = ch(['IN', 'AE'])
    ins = ch(IN_GENERAL if c == 'IN' else AE_GENERAL)
    recv, iso = rand_recv(c)
    pn = polno(ch(['og', 'slash']) if c == 'IN' else ch(['uae', 'uae2']))
    cur = 'INR' if c == 'IN' else 'AED'
    body = (f'Dear {person(c)},\n\nFollowing the sale of your vehicle '
            f'{reg_in() if c == "IN" else reg_ae()}, your motor insurance policy {pn} '
            f'has been cancelled with effect from {fdate(add(recv, -2))}.\n\n'
            f'Pro rata refund: {money(ri(100000, 900000), cur)}\n\n'
            f'Your no claim bonus certificate is attached. You can use it '
            f'when you insure your next car.\n\n{ins["sender"]}')
    e = E('policy_ended', ins, policy_kind='motor', end_reason='cancelled',
          policy_last4=last4(pn))
    ev = dict(policy_kind='motor insurance', policy_last4=pn)
    finish(INS, 'policy_ended', c, mail_from(ins), 'Policy cancellation '
           'confirmation', body, recv, iso, ['vehicle_sold', 'ncb'],
           'e_motor_sold', e, ev, fwd_p=0.1)


def e_uae_visa_cancel():
    ins = ch(AE_HEALTH)
    c = 'AE'
    recv, iso = rand_recv(c)
    pn = polno(ch(['uae', 'mixed']))
    body = (f'Dear Policyholder,\n\nFollowing the cancellation of the '
            f'residence visa, the health insurance cover for member '
            f'{person(c)} under policy {pn} has been cancelled effective '
            f'{fdate(add(recv, -ri(1, 10)), "dmy/")}. Please return the '
            f'member card. Any unused premium will be refunded to the '
            f'sponsor as per the policy terms.\n\n' + footer(c, 1))
    e = E('policy_ended', ins, policy_kind='health', end_reason='cancelled',
          policy_last4=last4(pn))
    ev = dict(policy_kind='health insurance', policy_last4=pn)
    finish(INS, 'policy_ended', c, mail_from(ins, 'members'),
           'Member deletion and cancellation', body, recv, iso,
           ['visa_cancellation'], 'e_uae_visa_cancel', e, ev)


def e_expired():
    c = ch(['IN', 'AE'])
    ins = ch(IN_GENERAL + IN_HEALTH if c == 'IN' else AE_GENERAL)
    recv, iso = rand_recv(c)
    pn = polno(ch(['slash', 'plain']) if c == 'IN' else 'uae')
    kw = ch(['car insurance', 'health insurance', 'travel insurance'])
    body = (f'Hi,\n\nYour {kw} policy {pn} expired on '
            f'{fdate(add(recv, -ri(1, 20)))} and was not renewed. You are '
            f'no longer covered.\n\nThis policy is now closed. If you buy '
            f'cover again later it will start as a new policy.\n\n'
            f'{ins["sender"]}')
    pk = {'car insurance': 'motor', 'health insurance': 'health',
          'travel insurance': 'travel'}[kw]
    e = E('policy_ended', ins, policy_kind=pk, policy_last4=last4(pn))
    ev = dict(policy_kind=kw, policy_last4=pn)
    finish(INS, 'policy_ended', c, mail_from(ins), 'Your policy has expired',
           body, recv, iso, ['expired'], 'e_expired', e, ev)


def e_maturity_paid():
    ins = ch(IN_LIFE)
    c = 'IN'
    recv, iso = rand_recv(c)
    pn = polno('plain')
    amt = ri(20000000, 200000000)
    body = (f'Dear {person(c)},\n\nCongratulations! Your policy {pn} has '
            f'matured and the maturity claim of {money(amt, "INR")} has '
            f'been paid to your bank account through NEFT on '
            f'{fdate(add(recv, -1))}.\n\nWith this payment the policy '
            f'contract is complete. Thank you for trusting us all these '
            f'years.\n\n' + footer(c, 2))
    e = E('policy_ended', ins, policy_last4=last4(pn))
    ev = dict(policy_last4=pn)
    finish(INS, 'policy_ended', c, mail_from(ins, 'claims'), ch(
        ['Maturity claim paid', 'Your policy has matured']), body, recv, iso,
        ['maturity'], 'e_maturity_paid', e, ev)


# ================================================== insurance: negatives
def neg(store, src, country, frm, subject, body, tags, tmpl):
    recv, iso = rand_recv(country)
    tags = list(tags) + ['html' if body.lstrip().startswith('<html')
                         else ('sms' if 'sms' in tags else 'plain')]
    item(store, src, country, frm, subject, body, iso, tags, tmpl)


def n_newsletter():
    ins = ch(IN_HEALTH + AE_HEALTH)
    c = ins['country']
    cur = 'INR' if c == 'IN' else 'AED'
    body = (f'{ins["name"]} Wellness Digest | {ch(MONTH)} edition\n\n'
            f'1. Five habits for a healthy heart\n2. Did you know? Your '
            f'health insurance covers annual health check ups from the '
            f'second policy year.\n3. Renewal tip: renewing on time keeps '
            f'your waiting periods intact. Premiums start at just '
            f'{money(ri(50000, 90000), cur)} a year for a sum insured of '
            f'{money(500000 * 100, cur)}.\n4. How to file a cashless claim '
            f'in 3 steps\n\nYou are receiving this because you subscribed. '
            f'Unsubscribe.\n' + footer(c, 1))
    neg(INS, 'neg_newsletter', c, mail_from(ins, 'newsletter'),
        f'{ins["name"]} Wellness Digest', body, ['amounts', 'renewal_word'],
        'n_newsletter')


def n_quote():
    br, brd = ch(BROKER_IN + BROKER_AE)
    c = 'AE' if brd.endswith('.ae') or brd in ('shory.com', 'yallacompare.com') else 'IN'
    cur = 'AED' if c == 'AE' else 'INR'
    ins = R.sample(IN_GENERAL if c == 'IN' else AE_GENERAL, 3)
    lines = '\n'.join(f'{x["name"]}: {money(ri(90000, 900000), cur)} '
                      f'(IDV {money(ri(30, 90) * 1000 * 100 * (10 if c == "IN" else 1), cur)})'
                      for x in ins)
    body = (f'Hi {person(c).split()[0]},\n\nHere are your car insurance '
            f'quotes for {ch(CARS_IN if c == "IN" else CARS_AE)}:\n\n{lines}\n\n'
            f'Quotes are valid for 3 days. Complete your purchase to get '
            f'covered.\n\nTeam {br}')
    neg(INS, 'neg_quote_ready', c, f'{br} <quotes@{brd}>',
        'Your car insurance quotes are ready', body, ['broker', 'amounts'],
        'n_quote')


def n_otp():
    ins = ch(IN_LIFE + IN_GENERAL + AE_GENERAL)
    c = ins['country']
    body = ch([
        f'{digits(6)} is your OTP to log in to {ins["name"]} customer portal. '
        f'Valid for 10 mins. Do not share it with anyone.',
        f'Use OTP {digits(6)} to confirm your renewal premium payment for '
        f'policy {polno("plain")}. Never share your OTP.',
        f'Your one time password for e-KYC verification is {digits(6)}. '
        f'-{ins["name"]}'])
    neg(INS, 'neg_otp', c, sms_from(ins['name'].split()[0].upper()[:6]), '',
        body, ['sms', 'otp'], 'n_otp')


def n_auto_reply():
    c = ch(['IN', 'AE'])
    who = person(c)
    body = (f'Thank you for your email. I am out of office until '
            f'{fdate(D(2027, 1, ri(2, 12)))} with limited access to email. '
            f'For urgent motor or medical claim matters please contact '
            f'claims.support@example.com or call +971 4 {digits(7)}. For '
            f'policy renewals, my colleague {person(c)} will assist.\n\n'
            f'{who}\nSenior Account Manager, Corporate Insurance')
    neg(INS, 'neg_out_of_office', c,
        f'{who} <{who.split()[0].lower()}@{ch(["gulfbrokers.ae", "riskcover.in"])}>',
        'Automatic reply: Policy renewal documents', body, ['auto_reply'],
        'n_auto_reply')


def n_bank_crosssell():
    c = ch(['IN', 'AE'])
    bank = ch(['HDFC Bank', 'ICICI Bank', 'Axis Bank'] if c == 'IN' else
              ['Emirates NBD', 'Mashreq', 'ADCB', 'FAB'])
    cur = 'INR' if c == 'IN' else 'AED'
    body = (f'Dear Customer,\n\nProtect your family with a term plan from '
            f'just {money(ri(40000, 90000), cur)} per month. Get life cover '
            f'of up to {money(ch([1, 2]) * 10000000 * 100 if c == "IN" else 2000000 * 100, cur)}.\n\n'
            f'Apply in 5 minutes. Premium can be paid from your {bank} '
            f'account.\n\nInsurance is offered by our partner insurer. '
            f'{bank} acts as a corporate agent. T&C apply.')
    neg(INS, 'neg_bank_crosssell', c, f'{bank} <offers@{bank.split()[0].lower()}.com>',
        'Secure your family\'s future today', body, ['promo', 'amounts'],
        'n_bank_crosssell')


def n_loan_offer():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    lender = ch(['Bajaj Finserv', 'Tata Capital', 'Kotak Bank'] if c == 'IN'
                else ['Emirates NBD', 'RAKBANK', 'Dubai Islamic Bank'])
    body = (f'Pre-approved personal loan of {money(ri(200000, 2000000) * 100, cur)} '
            f'at {ri(10, 15)}.{ri(0, 9)}% p.a. EMI from '
            f'{money(ri(400000, 2000000), cur)}. Optional loan protection '
            f'insurance available. No documents needed. Offer valid till '
            f'{fdate(D(2027, 1, ri(1, 28)))}.')
    neg(INS, 'neg_loan_offer', c, f'{lender} <loans@{lender.split()[0].lower()}.com>',
        'You are pre-approved!', body, ['loan', 'insurance_word'],
        'n_loan_offer')


def n_card_statement():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    bank = ch(['HDFC Bank', 'SBI Card'] if c == 'IN' else
              ['Emirates NBD', 'ADCB', 'Mashreq'])
    ins = ch(IN_GENERAL + IN_LIFE if c == 'IN' else AE_GENERAL)
    rows = [(fdate(D(2026, 11, ri(1, 28)), 'dmy/'), m, money(ri(5000, 900000), cur))
            for m in ['AMAZON', 'SWIGGY' if c == 'IN' else 'CARREFOUR',
                      ins['name'].upper() + ' PREMIUM', 'UBER', 'NETFLIX']]
    body = (f'Your {bank} credit card statement for November 2026\n\n'
            f'Total amount due: {money(ri(2000000, 15000000), cur)}\n'
            f'Minimum amount due: {money(ri(100000, 500000), cur)}\n'
            f'Payment due date: {fdate(D(2026, 12, ri(10, 28)))}\n\n'
            'Recent transactions:\n'
            + '\n'.join(f'{a}  {b}  {x}' for a, b, x in rows))
    neg(INS, 'neg_card_statement', c,
        f'{bank} <statements@{bank.split()[0].lower()}.com>',
        'Your credit card statement is ready', body,
        ['card_statement', 'insurer_txn'], 'n_card_statement')


def n_car_service():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    dealer = ch(['Al-Futtaim Toyota', 'Arabian Automobiles Nissan',
                 'AGMC BMW'] if c == 'AE' else
                ['Popular Hyundai', 'Indus Motors Maruti', 'Kun Honda'])
    body = (f'Dear {person(c)},\n\nYour vehicle '
            f'{reg_in() if c == "IN" else reg_ae()} is due for its '
            f'{ch([10000, 20000, 40000])} km periodic service on '
            f'{fdate(D(2027, 1, ri(1, 28)))}. Estimated cost '
            f'{money(ri(300000, 1500000), cur)}.\n\nAlso, your motor '
            f'insurance expires soon. Renew with us at the service desk and '
            f'get free car wash.\n\n{dealer} Service')
    neg(INS, 'neg_car_service', c, f'{dealer} <service@{dealer.split()[0].lower()}.com>',
        'Service reminder', body, ['service', 'insurance_word'],
        'n_car_service')


def n_travel_booking():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    site = ch(['MakeMyTrip', 'Cleartrip', 'Emirates', 'flydubai', 'IndiGo'])
    body = (f'Booking confirmed! PNR {upl(6)}\n\n'
            f'{ch(["DXB", "COK", "BLR", "BOM"])} to {ch(["LHR", "BKK", "DEL", "TBS"])} '
            f'on {fdate(D(2027, ri(1, 3), ri(1, 28)))}\n'
            f'Fare: {money(ri(1500000, 9000000) if c == "IN" else ri(80000, 500000), cur)}\n'
            f'Travel insurance: Not opted. Add trip protection for just '
            f'{money(ri(19900, 49900) if c == "IN" else ri(2500, 9900), cur)} '
            f'per traveller before departure.\n\nHappy journey!')
    neg(INS, 'neg_travel_booking', c, f'{site} <bookings@{site.lower()}.com>',
        f'Booking confirmation {upl(6)}', body, ['travel', 'insurance_upsell'],
        'n_travel_booking')


def n_cashback():
    c = 'IN'
    app = ch(['PhonePe', 'Paytm', 'CRED', 'Amazon Pay'])
    body = (f'Yay! You earned {money(ri(5000, 50000), "INR", "sym")} '
            f'cashback on your insurance premium payment of '
            f'{money(ri(500000, 3000000), "INR", "sym")}. Cashback will be '
            f'credited to your wallet within 48 hours. Pay more bills on '
            f'{app} and win more!')
    neg(INS, 'neg_cashback_claim', c, f'{app} <rewards@{app.lower().replace(" ", "")}.com>',
        'You won cashback!', body, ['cashback', 'premium_word'], 'n_cashback')


def n_sip():
    c = 'IN'
    amc = ch(['HDFC Mutual Fund', 'SBI Mutual Fund', 'Axis Mutual Fund',
              'ICICI Prudential Mutual Fund', 'Parag Parikh Mutual Fund'])
    body = (f'Dear Investor,\n\nYour SIP of {money(ri(100000, 2500000), "INR")} '
            f'in {amc.replace(" Mutual Fund", "")} Flexi Cap Fund - Direct '
            f'Growth has been processed on {fdate(D(2026, 11, ri(1, 28)))}.\n'
            f'Units allotted: {ri(10, 400)}.{digits(3)} at NAV '
            f'{ri(20, 900)}.{digits(4)}\nFolio: {digits(8)}/{digits(2)}\n\n'
            f'Mutual fund investments are subject to market risks.')
    neg(INS, 'neg_mf_sip', c, f'{amc} <service@{amc.split()[0].lower()}mf.com>',
        'SIP processed successfully', body, ['sip'], 'n_sip')


def n_expense_tool():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    tool = ch(['Expensify', 'Zoho Expense', 'SAP Concur', 'Ramp'])
    body = (f'Your expense report "{ch(["November travel", "Client visit", "Medical reimbursement"])}" '
            f'was approved by {person(c)}.\n\nItems:\n- Health insurance '
            f'premium (reimbursable) {money(ri(500000, 3000000), cur)}\n- '
            f'Taxi {money(ri(5000, 90000), cur)}\n\nTotal reimbursement '
            f'{money(ri(600000, 3500000), cur)} will be paid with your next '
            f'salary.')
    neg(INS, 'neg_expense_claim', c, f'{tool} <notifications@{tool.split()[0].lower()}.com>',
        'Expense report approved', body, ['expense_tool', 'claim_word'],
        'n_expense_tool')


def n_proposal_pending():
    ins = ch(IN_LIFE + IN_HEALTH)
    c = 'IN'
    body = (f'Dear Applicant,\n\nYour proposal {upl(2)}{digits(8)} for '
            f'{ins["name"]} is pending. We need your medical tests and '
            f'income proof before we can issue the policy. The premium of '
            f'{money(ri(500000, 3000000), "INR")} you paid is held as '
            f'deposit and will be refunded if the proposal is declined.\n\n'
            f'{ins["sender"]} Underwriting')
    neg(INS, 'neg_proposal_pending', c, mail_from(ins, 'underwriting'),
        'Proposal pending: documents needed', body, ['proposal'],
        'n_proposal_pending')


def n_abandoned():
    br, brd = ch(BROKER_IN)
    body = (f'You left something behind!\n\nYour health insurance plan for '
            f'{person("IN").split()[0]} is waiting. Sum insured '
            f'{money(ch([5, 10]) * 100000 * 100, "INR", "sym")}, premium '
            f'{money(ri(800000, 2000000), "INR", "sym")}/year.\n\nComplete '
            f'your purchase before the price changes.\n\nTeam {br}')
    neg(INS, 'neg_abandoned_purchase', 'IN', f'{br} <care@{brd}>',
        'Complete your purchase', body, ['broker', 'cart'], 'n_abandoned')


def n_webinar():
    ins = ch(AE_GENERAL + IN_GENERAL)
    body = (f'Join our free webinar: "Understanding claim settlement and '
            f'renewal"\n\nDate: {fdate(D(2027, 1, ri(5, 28)))}\nTime: 6 pm\n'
            f'Speaker: {person(ins["country"])}, Head of Claims\n\nRegister '
            f'now. Seats are limited.')
    neg(INS, 'neg_webinar', ins['country'], mail_from(ins, 'events'),
        'Webinar invite', body, ['event'], 'n_webinar')


def n_how_to_claim():
    ins = ch(IN_HEALTH + AE_HEALTH)
    body = (f'How to make a claim\n\nStep 1: Call our helpline or use the '
            f'app to intimate the claim within 24 hours of admission.\n'
            f'Step 2: Show your e-card at the network hospital.\nStep 3: '
            f'For reimbursement, upload bills within 30 days.\n\nYour policy '
            f'number is printed on your e-card.\n\n{ins["sender"]}')
    neg(INS, 'neg_how_to_claim', ins['country'], mail_from(ins, 'help'),
        'Claims made easy', body, ['guide'], 'n_how_to_claim')


def n_tax_proof():
    body = (f'Dear Employee,\n\nPlease submit investment proofs for FY '
            f'2026-27 by {fdate(D(2027, 1, ri(10, 25)))}: life insurance '
            f'premium receipts (80C), health insurance premium receipts '
            f'(80D), rent receipts and home loan certificates. Declared '
            f'amount without proof will be taxed.\n\nPayroll Team')
    neg(INS, 'neg_tax_proof', 'IN', 'Payroll <payroll@acme-tech.in>',
        'Action required: investment proof submission', body, ['payroll'],
        'n_tax_proof')


def n_payslip():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    body = (f'Payslip for November 2026\n\nBasic: '
            f'{money(ri(5000000, 15000000), cur)}\nHRA: '
            f'{money(ri(1000000, 5000000), cur)}\nDeductions:\n  Group '
            f'health insurance premium: {money(ri(50000, 300000), cur)}\n  '
            f'Provident fund: {money(ri(180000, 900000), cur)}\nNet pay: '
            f'{money(ri(6000000, 18000000), cur)}')
    neg(INS, 'neg_payslip', c, 'HR <hr-noreply@acme-group.com>',
        'Your payslip for November 2026', body, ['payslip'], 'n_payslip')


def n_warranty():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    shop = ch(['Croma', 'Reliance Digital'] if c == 'IN' else
              ['Sharaf DG', 'Jumbo Electronics'])
    body = (f'Your extended warranty for {ch(["Samsung 55in QLED TV", "LG washing machine", "MacBook Air"])} '
            f'is registered.\nWarranty number: EW{digits(9)}\nValid till: '
            f'{fdate(D(2029, ri(1, 12), ri(1, 28)))}\nAmount paid: '
            f'{money(ri(200000, 900000), cur)}\n\nThis is a service contract '
            f'from {shop}.')
    neg(INS, 'neg_warranty', c, f'{shop} <care@{shop.split()[0].lower()}.com>',
        'Extended warranty registered', body, ['warranty'], 'n_warranty')


def n_rta():
    body = (f'Your vehicle registration (Mulkiya) for {reg_ae()} expires on '
            f'{fdate(D(2027, 1, ri(1, 28)), "dmy/")}. Renew via the RTA app. '
            f'Valid insurance and a passed vehicle test are required. Fees '
            f'{money(ri(35000, 60000), "AED")}.')
    neg(INS, 'neg_rta_renewal', 'AE', 'RTA <noreply@rta.ae>',
        'Vehicle registration renewal', body, ['government'], 'n_rta')


def n_subscription():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    svc = ch(['YouTube Premium', 'Spotify Premium', 'LinkedIn Premium'])
    body = (f'Your {svc} membership renews on '
            f'{fdate(D(2027, 1, ri(1, 28)))}. You will be charged '
            f'{money(ri(12900, 99900), cur)}. Cancel anytime in settings.')
    neg(INS, 'neg_subscription_premium', c, f'{svc.split()[0]} <no-reply@{svc.split()[0].lower()}.com>',
        f'Your {svc} renewal', body, ['subscription', 'premium_word'],
        'n_subscription')


def n_claim_survey():
    ins = ch(IN_GENERAL + AE_GENERAL)
    body = (f'How was your claim experience?\n\nYour claim '
            f'{clm_no(ins["country"])} was closed recently. Please rate us '
            f'from 1 to 10. It takes less than a minute.\n\n{ins["sender"]}')
    neg(INS, 'neg_claim_survey', ins['country'], mail_from(ins, 'feedback'),
        'Tell us about your claim experience', body, ['survey'],
        'n_claim_survey')


def n_kyc():
    ins = ch(IN_LIFE + IN_HEALTH)
    body = (f'Dear Customer,\n\nAs per IRDAI guidelines, please update your '
            f'KYC (PAN and Aadhaar) for policy {polno("plain")} to avoid '
            f'delays in future claims and maturity payouts.\n\n'
            f'{ins["sender"]}')
    neg(INS, 'neg_kyc_update', 'IN', mail_from(ins), 'Update your KYC', body,
        ['kyc'], 'n_kyc')


def n_open_enrolment():
    body = (f'Hi team,\n\nOpen enrolment for the 2027 group medical '
            f'insurance plan with {ch(AE_HEALTH)["name"]} is now open until '
            f'{fdate(D(2027, 1, ri(5, 20)))}. Add your spouse and children '
            f'in the HR portal. Dependant premium is '
            f'{money(ri(300000, 900000), "AED")} per person per year, '
            f'deducted monthly.\n\nPeople Team')
    neg(INS, 'neg_open_enrolment', 'AE', 'People Team <people@acme-gulf.ae>',
        'Medical insurance open enrolment', body, ['employer'],
        'n_open_enrolment')


def n_bonus():
    ins = ch(IN_LIFE)
    body = (f'{ins["name"]} declares a reversionary bonus of Rs. {ri(40, 60)} '
            f'per thousand sum assured for FY 2025-26 on its with-profit '
            f'plans. The bonus will be added to eligible policies. No action '
            f'is needed.')
    neg(INS, 'neg_bonus_declaration', 'IN', mail_from(ins, 'news'),
        'Bonus declaration 2025-26', body, ['bonus'], 'n_bonus')


def n_spam():
    body = (f'URGENT: Your LIC policy bonus of Rs {ri(2, 9)},{digits(2)},{digits(3)} '
            f'is ready for release. Pay processing fee of Rs 4,999 to claim '
            f'now. Contact Mr. {person("IN")} at 9{digits(9)}.')
    neg(INS, 'neg_spam', 'IN', f'Policy Desk <policydesk{digits(3)}@gmail.com>',
        'Your bonus is ready', body, ['spam'], 'n_spam')


def n_hospital_appt():
    c = ch(['IN', 'AE'])
    body = (f'Your appointment with Dr. {person(c)} at '
            f'{ch(HOSP_IN if c == "IN" else HOSP_AE)} is confirmed for '
            f'{fdate(D(2027, 1, ri(1, 28)))} at 10:30 am. Please bring your '
            f'insurance card and Emirates ID / Aadhaar.')
    neg(INS, 'neg_hospital_appointment', c, 'Appointments <noreply@hospital-mail.com>',
        'Appointment confirmed', body, ['hospital'], 'n_hospital_appt')


INS_NEG = [n_newsletter, n_quote, n_otp, n_auto_reply, n_bank_crosssell,
           n_loan_offer, n_card_statement, n_car_service, n_travel_booking,
           n_cashback, n_sip, n_expense_tool, n_proposal_pending,
           n_abandoned, n_webinar, n_how_to_claim, n_tax_proof, n_payslip,
           n_warranty, n_rta, n_subscription, n_claim_survey, n_kyc,
           n_open_enrolment, n_bonus, n_spam, n_hospital_appt]


# ================================================== deposits
BANK_FOOT_IN = [
    'Deposits are insured by DICGC up to Rs. 5 lakh per depositor per bank.',
    'Never share your OTP, PIN, CVV or passwords with anyone. Bank staff '
    'will never ask for them.',
    'This is a system generated e-mail. Please do not reply.',
    'Registered office: {r}, {c}. CIN L{d}MH19{y}PLC0{e}.',
]


def bfooter(country, n=None):
    if country != 'IN':
        return footer(country, n)
    picks = R.sample(BANK_FOOT_IN, n if n is not None else ri(1, 2))
    return '\n\n'.join(p.format(r=ri(1, 99), c=ch(['Mumbai', 'Chennai',
                                                    'Kochi', 'Bengaluru']),
                                 d=digits(5), y=ri(10, 99), e=digits(5))
                        for p in picks)

def B(name, aliases, domain, country, sender=None, sms=None):
    return dict(name=name, aliases=aliases, domain=domain, country=country,
                sender=sender or name, sms=sms or name.split()[0].upper()[:6])


IN_BANKS = [
    B('State Bank of India', ['state bank of india', 'sbi'], 'sbi.co.in',
      'IN', 'SBI', 'SBIINB'),
    B('HDFC Bank', ['hdfc bank', 'hdfc'], 'hdfcbank.net', 'IN', sms='HDFCBK'),
    B('ICICI Bank', ['icici bank', 'icici'], 'icicibank.com', 'IN',
      sms='ICICIB'),
    B('Axis Bank', ['axis bank', 'axis'], 'axisbank.com', 'IN', sms='AXISBK'),
    B('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak', 'kotak bank'],
      'kotak.com', 'IN', 'Kotak Bank', 'KOTAKB'),
    B('Bank of Baroda', ['bank of baroda', 'bob'], 'bankofbaroda.co.in',
      'IN', sms='BOBTXN'),
    B('Canara Bank', ['canara bank', 'canara'], 'canarabank.com', 'IN',
      sms='CANBNK'),
    B('Punjab National Bank', ['punjab national bank', 'pnb'], 'pnb.co.in',
      'IN', 'PNB', 'PNBSMS'),
    B('IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'],
      'idfcfirstbank.com', 'IN', sms='IDFCFB'),
    B('Federal Bank', ['federal bank'], 'federalbank.co.in', 'IN',
      sms='FEDBNK'),
    B('South Indian Bank', ['south indian bank', 'sib'],
      'southindianbank.com', 'IN', sms='SIBSMS'),
    B('IndusInd Bank', ['indusind bank', 'indusind'], 'indusind.com', 'IN',
      sms='INDUSB'),
    B('Union Bank of India', ['union bank of india', 'union bank'],
      'unionbankofindia.co.in', 'IN', sms='UBOI'),
    B('Saraswat Co-operative Bank', ['saraswat co-operative bank',
                                     'saraswat bank', 'saraswat'],
      'saraswatbank.com', 'IN', 'Saraswat Bank', 'SARBNK'),
]
IN_SFB = [
    B('AU Small Finance Bank', ['au small finance bank', 'au bank',
                                'au sfb'], 'aubank.in', 'IN', 'AU Bank',
      'AUBANK'),
    B('Unity Small Finance Bank', ['unity small finance bank', 'unity bank',
                                   'unity sfb'], 'theunitybank.com', 'IN',
      'Unity Bank', 'UNITYB'),
    B('Suryoday Small Finance Bank', ['suryoday small finance bank',
                                      'suryoday'], 'suryodaybank.com', 'IN',
      sms='SURYOD'),
    B('Equitas Small Finance Bank', ['equitas small finance bank',
                                     'equitas'], 'equitasbank.com', 'IN',
      sms='EQUTAS'),
    B('Ujjivan Small Finance Bank', ['ujjivan small finance bank',
                                     'ujjivan'], 'ujjivansfb.in', 'IN',
      sms='UJJIVN'),
    B('Utkarsh Small Finance Bank', ['utkarsh small finance bank',
                                     'utkarsh'], 'utkarsh.bank', 'IN',
      sms='UTKSFB'),
]
IN_NBFC = [
    B('Bajaj Finance', ['bajaj finance', 'bajaj finserv'],
      'bajajfinserv.in', 'IN', 'Bajaj Finance Ltd', 'BAJAJF'),
    B('Shriram Finance', ['shriram finance', 'shriram'],
      'shriramfinance.in', 'IN', 'Shriram Finance Ltd', 'SHRIRM'),
    B('Mahindra Finance', ['mahindra finance',
                           'mahindra & mahindra financial services'],
      'mahindrafinance.com', 'IN', sms='MMFSL'),
    B('ICICI Home Finance', ['icici home finance'],
      'icicihfc.com', 'IN', sms='ICIHFC'),
    B('PNB Housing Finance', ['pnb housing finance', 'pnb housing'],
      'pnbhousing.com', 'IN', sms='PNBHFL'),
    B('Sundaram Finance', ['sundaram finance'], 'sundaramfinance.in', 'IN',
      sms='SUNDFN'),
]
IN_POST = B('India Post', ['india post', 'post office', 'department of posts'],
            'indiapost.gov.in', 'IN', 'India Post', 'INDPST')
AE_BANKS = [
    B('Emirates NBD', ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'AE',
      sms='EmiratesNBD'),
    B('ADCB', ['adcb', 'abu dhabi commercial bank'], 'adcb.com', 'AE',
      sms='ADCBAlert'),
    B('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'],
      'bankfab.com', 'AE', 'FAB', 'FAB'),
    B('Mashreq', ['mashreq', 'mashreq bank'], 'mashreq.com', 'AE',
      'Mashreq Bank', 'Mashreq'),
    B('RAKBANK', ['rakbank', 'national bank of ras al khaimah'],
      'rakbank.ae', 'AE', sms='RAKBANK'),
    B('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'],
      'cbd.ae', 'AE', 'CBD', 'CBD'),
    B('HSBC UAE', ['hsbc', 'hsbc uae'], 'hsbc.ae', 'AE', 'HSBC', 'HSBC'),
]
AE_ISLAMIC = [
    B('Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae', 'AE',
      sms='EIB'),
    B('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'dib.ae', 'AE',
      sms='DIB'),
    B('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'],
      'adib.ae', 'AE', 'ADIB', 'ADIB'),
    B('Sharjah Islamic Bank', ['sharjah islamic bank', 'sib'],
      'sib.ae', 'AE', sms='SIB'),
    B('Ajman Bank', ['ajman bank'], 'ajmanbank.ae', 'AE', sms='AjmanBank'),
]


def DE(kind, bank, **kw):
    e = dict(kind=kind, bank=bank['name'], bank_aliases=bank['aliases'],
             country=bank['country'])
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


def rate_pick(country, islamic=False):
    if country == 'IN':
        return ri(600, 905) // 5 * 5
    return ri(250, 480) // 5 * 5


def rate_text(bps, style=None):
    s = style or ch(['pct', 'pct_pa', 'pct_sp', 'pa_word'])
    r = f'{bps / 100:.2f}'
    if s == 'pct':
        return f'{r}%'
    if s == 'pct_pa':
        return f'{r}% p.a.'
    if s == 'pct_sp':
        return f'{r} %'
    return f'{r}% per annum'


def mat_value(p, bps, days, quarterly=True):
    yrs = days / 365.0
    if quarterly:
        v = p * (1 + bps / 40000.0) ** (4 * yrs)
    else:
        v = p * (1 + bps / 10000.0 * yrs)
    return int(round(v))


def tenor(country):
    if country == 'IN':
        return ch([(1, 0), (1, 0), (2, 0), (3, 0), (5, 0), (0, 444),
                   (0, 400), (0, 180), (1, 6), (0, 555)])
    return ch([(0, 0, 3), (0, 0, 6), (1, 0, 0), (0, 0, 12), (0, 0, 1)])


def term_end(start, country):
    t = tenor(country)
    if country == 'IN':
        y, d = t
        if y and d == 6:
            end = add_months(add_years(start, y), 6)
            label = f'{y} year 6 months'
        elif y:
            end = add_years(start, y)
            label = f'{y} year' + ('s' if y > 1 else '')
        else:
            end = add(start, d)
            label = f'{d} days'
    else:
        _, _, m = t
        end = add_months(start, m)
        label = f'{m} month' + ('s' if m > 1 else '')
    return end, label


def fdno(country):
    if country == 'IN':
        return ch([digits(14), digits(11), digits(16), '5' + digits(13)])
    return ch([digits(13), f'TD{digits(10)}', f'{digits(3)}-{digits(5)}-{digits(4)}'])


def amt_in():
    return ch([ri(1, 50) * 10000, ri(1, 20) * 25000, ri(100, 990) * 1000,
               ri(1, 9) * 100000, 1500000]) * 100


def amt_ae():
    return ch([ri(1, 50) * 10000, ri(2, 20) * 25000, ri(100, 990) * 1000,
               50000, 100000]) * 100


def fsms(bank):
    return f'{ch(["AD", "VM", "JD", "BZ", "AX", "VK"])}-{bank["sms"]}' \
        if bank['country'] == 'IN' else bank['sms']


def dfinish(src, bank, frm, subject, body, recv, iso, tags, tmpl, e, ev,
            fwd_p=0.0, sms=False):
    finish(DEP, src, bank['country'], frm, subject, body, recv, iso, tags,
           tmpl, e, ev, fwd_p=fwd_p, sms=sms)


def f_open_email_in():
    bank = ch(IN_BANKS)
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(0, 1))
    p = amt_in()
    bps = rate_pick(c)
    en, tl = term_end(st_, c)
    mv = mat_value(p, bps, (en - st_).days)
    no = fdno(c)
    ss, es = fdate(st_), fdate(en)
    ps, ms = money(p, 'INR'), money(mv, 'INR')
    rs = rate_text(bps)
    rows = [('Deposit Account Number', no), ('Deposit Amount', ps),
            ('Rate of Interest', rs), ('Period', tl), ('Value Date', ss),
            ('Maturity Date', es), ('Maturity Amount', ms),
            ('Interest Payout', 'On maturity (cumulative)'),
            ('Nominee', 'Registered')]
    intro = (f'Dear {person(c)},\n\nThank you for opening a Fixed Deposit '
             f'with {bank["name"]}. The details of your deposit are given '
             f'below.')
    outro = ('The deposit is insured by DICGC up to Rs. 5 lakh per '
             'depositor. Please do not reply to this mail.')
    body = (html_table(rows, 'Fixed Deposit Advice', intro, outro)
            if coin(0.5) else intro + '\n\n' + kv_block(rows) + '\n\n' + outro)
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(),
           maturity_amount_minor=mv, last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              maturity_amount_minor=ms, last4=no)
    dfinish('opened', bank, f'{bank["sender"]} <alerts@{bank["domain"]}>',
            ch(['Fixed Deposit opened successfully', 'Your FD advice',
                f'FD booked - A/c ending {no[-4:]}']), body, recv, iso,
            ['table'], 'f_open_email_in', e, ev, fwd_p=0.12)


def f_open_sms_in():
    bank = ch(IN_BANKS + IN_SFB)
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = recv
    p = amt_in()
    bps = rate_pick(c)
    en, _ = term_end(st_, c)
    no = fdno(c)
    st = ch(['a', 'b', 'c'])
    es = fdate(en, ch(['dmy/', 'dMy-', 'dMy2', 'dmy-']))
    rs = rate_text(bps, ch(['pct', 'pct_pa']))
    if st == 'a':
        ps = money(p, 'INR', 'rs')
        body = (f'FD A/c XX{no[-4:]} opened for {ps} @{rs} maturing on {es}. '
                f'Thank you for banking with us. -{bank["sender"]}')
    elif st == 'b':
        ps = money(p, 'INR', 'inr')
        body = (f'Dear Customer, your Fixed Deposit no. XXXXXX{no[-4:]} of '
                f'{ps} is booked at {rs}. Maturity date {es}. -{bank["sender"]}')
    else:
        ps = money(p, 'INR', 'sym')
        body = (f'Yay! FD of {ps} booked. Rate {rs}. Matures {es}. FD ending '
                f'{no[-4:]}. View in app. -{bank["sender"]}')
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, matures_on=es, last4=no[-4:])
    dfinish('opened', bank, fsms(bank), '', body, recv, iso, ['sms_' + st],
            'f_open_sms_in', e, ev, sms=True)


def f_open_uae():
    bank = ch(AE_BANKS)
    c = 'AE'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(0, 1))
    p = amt_ae()
    bps = rate_pick(c)
    en, tl = term_end(st_, c)
    mv = mat_value(p, bps, (en - st_).days, quarterly=False)
    no = fdno(c)
    ss, es = fdate(st_, ch(['dmy/', 'dMy ', 'dMMy'])), \
        fdate(en, ch(['dmy/', 'dMy ', 'dMMy']))
    ps = money(p, 'AED', ch(['aed', 'aed_after', 'aed_tight']))
    ms = money(mv, 'AED', 'aed')
    rs = rate_text(bps)
    with_mv = coin(0.6)
    rows = [('Deposit number', no), ('Amount', ps), ('Tenor', tl),
            ('Interest rate', rs), ('Start date', ss), ('Maturity date', es)]
    if with_mv:
        rows.append(('Amount at maturity', ms))
    rows.append(('At maturity', ch(['Renew principal and interest',
                                    'Credit to account ending ' + digits(4),
                                    'Renew principal only'])))
    body = (f'Dear {person(c)},\n\nYour Fixed Deposit has been booked '
            f'successfully.\n\n' + kv_block(rows) + '\n\nThank you for '
            f'banking with {bank["sender"]}.\n\n' + bfooter(c, 2))
    e = DE('opened', bank, currency='AED', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(),
           maturity_amount_minor=mv if with_mv else None, last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              last4=no)
    if with_mv:
        ev['maturity_amount_minor'] = ms
    dfinish('opened', bank, f'{bank["sender"]} <noreply@{bank["domain"]}>',
            ch(['Fixed Deposit confirmation', 'Your deposit is booked',
                'Term deposit booking advice']), body, recv, iso,
            ['payout_account'], 'f_open_uae', e, ev, fwd_p=0.12)


def f_islamic_open():
    bank = ch(AE_ISLAMIC)
    c = 'AE'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(0, 2))
    p = amt_ae()
    bps = rate_pick(c)
    en, tl = term_end(st_, c)
    no = fdno(c)
    prod = ch(['Wakala Deposit', 'Mudaraba Term Investment Deposit',
               'Term Investment Deposit (Wakala)', 'Murabaha Deposit'])
    ss, es = fdate(st_, ch(['dmy/', 'dMy-'])), fdate(en, ch(['dmy/', 'dMy-']))
    ps, rs = money(p, 'AED', 'aed'), rate_text(bps, ch(['pct', 'pct_pa']))
    ar = coin(0.5)
    body = (f'Dear Valued Customer,\n\nWe are pleased to confirm your '
            f'{prod}.\n\nDeposit reference: {no}\nInvestment amount: {ps}\n'
            f'Investment period: {tl}\nExpected profit rate: {rs}\n'
            f'Value date: {ss}\nMaturity date: {es}\n\nThe expected profit '
            f'rate is not guaranteed. Actual profit is distributed as per '
            f'the Sharia compliant terms and conditions.\n\n'
            + ('عزيزي العميل، تم تأكيد وديعتك الاستثمارية بنجاح.\n\n' if ar
               else '') + bfooter(c, 1))
    e = DE('opened', bank, currency='AED', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              last4=no)
    dfinish('opened', bank, f'{bank["sender"]} <notifications@{bank["domain"]}>',
            f'{prod} confirmation', body, recv, iso,
            ['islamic', 'profit_rate'] + (['arabic'] if ar else []),
            'f_islamic_open', e, ev)


def f_sfb_open():
    bank = ch(IN_SFB)
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = recv
    p = ch([ri(1, 50) * 5000, ri(1, 9) * 100000]) * 100
    bps = ri(780, 925) // 5 * 5
    en, tl = term_end(st_, c)
    mv = mat_value(p, bps, (en - st_).days)
    no = fdno(c)
    ss, es = fdate(st_, ch(['dMy ', 'Mdy3', 'dMMy'])), \
        fdate(en, ch(['dMy ', 'Mdy3', 'dMMy']))
    ps, ms = money(p, 'INR', 'sym'), money(mv, 'INR', 'sym')
    rs = rate_text(bps, ch(['pct', 'pct_pa']))
    body = (f'🎉 Your FD is live!\n\nHi {person(c).split()[0]}, your money '
            f'is now growing at {rs}.\n\n'
            f'Invested\n{ps}\n\nYou will get\n{ms}\non {es}\n\n'
            f'Booked on {ss} • Tenure {tl} • FD no. ••••{no[-4:]}\n\n'
            f'Your deposit with {bank["name"]} is insured up to ₹5 lakh by '
            f'DICGC.')
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(),
           maturity_amount_minor=mv, last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              maturity_amount_minor=ms, last4=no[-4:])
    dfinish('opened', bank, f'{bank["sender"]} <hello@{bank["domain"]}>',
            'Your FD is live 🎉', body, recv, iso, ['app_style', 'sfb'],
            'f_sfb_open', e, ev)


def f_nbfc_fdr():
    bank = ch(IN_NBFC)
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(1, 6))
    p = ch([ri(1, 20) * 25000, ri(1, 10) * 100000]) * 100
    bps = ri(700, 880) // 5 * 5
    en, tl = term_end(st_, c)
    mv = mat_value(p, bps, (en - st_).days, quarterly=False)
    no = ch([f'FDR{digits(9)}', digits(10), f'{upl(2)}{digits(8)}'])
    ss, es = fdate(st_, 'dmy/'), fdate(en, 'dmy/')
    body = (f'--- attachment: FDR_{no[-4:]}.pdf (text) ---\n'
            f'{bank["sender"].upper()}\nFIXED DEPOSIT RECEIPT\n'
            f'(Public deposit under the scheme approved by RBI)\n\n'
            f'FDR No.      Deposit Date   Maturity Date   ROI (%)   Scheme\n'
            f'{no:<13}{ss:<15}{es:<16}{bps / 100:<10.2f}Cumulative\n\n'
            f'Deposit Amount (Rs.)     Maturity Amount (Rs.)\n'
            f'{num(p, dec=True):<25}{num(mv, dec=True)}\n\n'
            f'First holder: {person(c)}\nPeriod: {tl}\n'
            f'This receipt is not transferable.\n')
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(),
           maturity_amount_minor=mv, last4=no[-4:])
    ev = dict(principal_minor=num(p, dec=True), rate_bps=f'{bps / 100:.2f}',
              start_on=ss, matures_on=es,
              maturity_amount_minor=num(mv, dec=True), last4=no)
    dfinish('opened', bank, f'{bank["sender"]} <fdservice@{bank["domain"]}>',
            'Fixed Deposit Receipt ' + no, 'Dear Investor,\nThank you for '
            'investing in our fixed deposit. Your FDR is attached and copied '
            'below.\n\n' + body, recv, iso, ['nbfc', 'pdf_text', 'columns'],
            'f_nbfc_fdr', e, ev)


def f_post_office_td():
    bank = IN_POST
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(0, 2))
    p = ri(1, 30) * 10000 * 100
    yrs = ch([1, 2, 3, 5])
    bps = {1: 690, 2: 700, 3: 710, 5: 750}[yrs]
    en = add_years(st_, yrs)
    no = digits(10)
    ss, es = fdate(st_, 'dmy-'), fdate(en, 'dmy-')
    ps = money(p, 'INR', ch(['rs', 'inr']))
    body = (f'Dear Customer,\nYour Post Office Time Deposit ({yrs} Year TD) '
            f'account {no} has been opened on {ss} for {ps}.\n'
            f'Rate of interest: {rate_text(bps, "pct_pa")}\nMaturity date: '
            f'{es}\n\nInterest is compounded quarterly and paid annually.\n'
            f'Department of Posts, India Post')
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rate_text(bps, 'pct_pa'),
              start_on=ss, matures_on=es, last4=no)
    dfinish('opened', bank, 'India Post <noreply@indiapost.gov.in>',
            'Time Deposit account opened', body, recv, iso, ['post_office'],
            'f_post_office_td', e, ev)


def f_corporate_fd():
    bank = ch(IN_NBFC[2:])
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(2, 10))
    p = ri(1, 20) * 25000 * 100
    bps = ri(720, 860) // 5 * 5
    en, tl = term_end(st_, c)
    no = digits(9)
    pay = ch(['Monthly', 'Quarterly', 'Annual'])
    ss, es = fdate(st_, ch(['dMy-', 'dmy/'])), fdate(en, ch(['dMy-', 'dmy/']))
    ps, rs = money(p, 'INR', ch(['rs', 'sym'])), rate_text(bps)
    body = (f'Dear {person(c)},\n\nWelcome to {bank["sender"]} Fixed '
            f'Deposits. We have accepted your deposit.\n\nDeposit no.: {no}\n'
            f'Amount: {ps}\nRate: {rs} ({pay} interest payout)\nDate of '
            f'deposit: {ss}\nDate of maturity: {es}\nCredit rating: '
            f'{ch(["CRISIL AAA/Stable", "[ICRA]AAA (Stable)", "CARE AA+"])}\n\n'
            f'Interest will be paid to your bank account by ECS. TDS applies '
            f'as per law.\n\nFixed Deposits Team')
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              last4=no)
    dfinish('opened', bank, f'{bank["sender"]} <fd@{bank["domain"]}>',
            'Deposit acceptance letter', body, recv, iso,
            ['corporate_fd', 'periodic_payout'], 'f_corporate_fd', e, ev)


def f_renewed_email():
    c = ch(['IN', 'IN', 'AE'])
    bank = ch(IN_BANKS if c == 'IN' else AE_BANKS + AE_ISLAMIC[:2])
    cur = 'INR' if c == 'IN' else 'AED'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(0, 2))
    old = amt_in() if c == 'IN' else amt_ae()
    p = old + ri(1000, 90000) * 100 // (1 if c == 'IN' else 10)
    bps = rate_pick(c)
    en, tl = term_end(st_, c)
    mv = mat_value(p, bps, (en - st_).days, quarterly=c == 'IN')
    no = fdno(c)
    ss, es = fdate(st_), fdate(en)
    ps, ms = money(p, cur), money(mv, cur)
    rs = rate_text(bps)
    body = (f'Dear Customer,\n\nYour Fixed Deposit {no} matured on {ss} and '
            f'has been renewed automatically as per your instructions.\n\n'
            f'Renewed deposit details\n'
            + kv_block([('Principal (incl. interest added)', ps),
                        ('Rate of interest', rs), ('Tenure', tl),
                        ('Renewal date', ss), ('New maturity date', es),
                        ('Maturity value', ms)])
            + f'\n\nPrevious principal: {money(old, cur)}\n\n'
            + bfooter(c, 1))
    e = DE('renewed', bank, currency=cur, principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(),
           maturity_amount_minor=mv, last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              maturity_amount_minor=ms, last4=no)
    dfinish('renewed', bank, f'{bank["sender"]} <alerts@{bank["domain"]}>',
            ch(['Your Fixed Deposit has been renewed', 'FD auto renewal advice',
                f'Deposit {no[-4:]} renewed']), body, recv, iso,
            ['two_principals'], 'f_renewed_email', e, ev, fwd_p=0.12)


def f_renewed_sms():
    bank = ch(IN_BANKS + IN_SFB[:3])
    c = 'IN'
    recv, iso = rand_recv(c)
    p = amt_in() + ri(100, 9000) * 100
    bps = rate_pick(c)
    en, _ = term_end(recv, c)
    no = fdno(c)
    es = fdate(en, ch(['dmy/', 'dMy-', 'dMy2']))
    ps = money(p, 'INR', ch(['rs', 'inr', 'rs_nodot']))
    rs = rate_text(bps, 'pct')
    st = ch(['a', 'b'])
    if st == 'a':
        body = (f'Your FD XX{no[-4:]} has been renewed for {ps} @ {rs} till '
                f'{es}. -{bank["sender"]}')
    else:
        body = (f'Dear Customer, Term Deposit A/c no ending {no[-4:]} auto '
                f'renewed. Amt {ps}, ROI {rs}, Mat Dt {es}. -{bank["sender"]}')
    e = DE('renewed', bank, currency='INR', principal_minor=p, rate_bps=bps,
           matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, matures_on=es, last4=no[-4:])
    dfinish('renewed', bank, fsms(bank), '', body, recv, iso, ['sms_' + st],
            'f_renewed_sms', e, ev, sms=True)


def f_renewed_uae_sms():
    bank = ch(AE_BANKS + AE_ISLAMIC)
    c = 'AE'
    recv, iso = rand_recv(c)
    p = amt_ae() + ri(100, 3000) * 100
    bps = rate_pick(c)
    en, _ = term_end(recv, c)
    no = fdno(c)
    es = fdate(en, ch(['dmy/', 'dMy-']))
    ps = money(p, 'AED', ch(['aed', 'aed_tight']))
    rs = rate_text(bps, 'pct')
    word = 'Deposit' if bank in AE_ISLAMIC else 'Fixed Deposit'
    body = (f'Your {word} ending {no[-4:]} was renewed for {ps} at {rs} '
            f'{"expected profit" if bank in AE_ISLAMIC else "p.a."} until '
            f'{es}. Call 600 54 {digits(4)} for details.')
    e = DE('renewed', bank, currency='AED', principal_minor=p, rate_bps=bps,
           matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, matures_on=es, last4=no[-4:])
    dfinish('renewed', bank, fsms(bank), '', body, recv, iso, ['sms'],
            'f_renewed_uae_sms', e, ev, sms=True)


def f_matured_email():
    c = ch(['IN', 'IN', 'AE'])
    bank = ch(IN_BANKS + IN_SFB if c == 'IN' else AE_BANKS + AE_ISLAMIC)
    cur = 'INR' if c == 'IN' else 'AED'
    recv, iso = rand_recv(c)
    en = add(recv, -ri(0, 1))
    p = amt_in() if c == 'IN' else amt_ae()
    bps = rate_pick(c)
    days = ch([365, 730, 400, 180]) if c == 'IN' else ch([91, 182, 365])
    st_ = add(en, -days)
    mv = mat_value(p, bps, days, quarterly=c == 'IN')
    no = fdno(c)
    acc = digits(4)
    ss, es = fdate(st_), fdate(en)
    ps, ms = money(p, cur), money(mv, cur)
    with_start = coin(0.5)
    rows = [('Deposit number', no), ('Principal amount', ps)]
    if with_start:
        rows.append(('Date of deposit', ss))
    rows += [('Maturity date', es), ('Maturity proceeds credited', ms),
             ('Credited to account', 'XXXX' + acc)]
    body = (f'Dear {person(c)},\n\nYour fixed deposit has matured and the '
            f'proceeds have been credited to your account.\n\n'
            + kv_block(rows) + '\n\nWe would love to help you reinvest. '
            f'Check today\'s rates in the app.\n\n' + bfooter(c, 1))
    e = DE('matured', bank, currency=cur, principal_minor=p,
           start_on=st_.isoformat() if with_start else None,
           matures_on=en.isoformat(), maturity_amount_minor=mv,
           last4=no[-4:])
    ev = dict(principal_minor=ps, matures_on=es, maturity_amount_minor=ms,
              last4=no)
    if with_start:
        ev['start_on'] = ss
    dfinish('matured', bank, f'{bank["sender"]} <alerts@{bank["domain"]}>',
            ch(['Fixed Deposit matured', 'Maturity proceeds credited',
                'Your FD has matured']), body, recv, iso,
            ['payout_account'], 'f_matured_email', e, ev, fwd_p=0.1)


def f_matured_sms():
    c = ch(['IN', 'IN', 'AE'])
    bank = ch(IN_BANKS + IN_SFB if c == 'IN' else AE_BANKS)
    cur = 'INR' if c == 'IN' else 'AED'
    recv, iso = rand_recv(c)
    mv = (amt_in() if c == 'IN' else amt_ae()) + ri(500, 50000) * 100
    no = fdno(c)
    ds = fdate(recv, ch(['dmy/', 'dMy-', 'dMy2']))
    ms = money(mv, cur, ch(['rs', 'inr']) if c == 'IN' else 'aed')
    st = ch(['a', 'b'])
    if st == 'a':
        body = (f'FD A/c XX{no[-4:]} matured on {ds}. Maturity amount {ms} '
                f'credited to your SB A/c XX{digits(4)}. -{bank["sender"]}')
    else:
        body = (f'Your deposit ending {no[-4:]} has matured. {ms} has been '
                f'credited to a/c ending {digits(4)} on {ds}. '
                f'-{bank["sender"]}')
    e = DE('matured', bank, currency=cur, matures_on=recv.isoformat(),
           maturity_amount_minor=mv, last4=no[-4:])
    ev = dict(matures_on=ds, maturity_amount_minor=ms, last4=no[-4:])
    dfinish('matured', bank, fsms(bank), '', body, recv, iso, ['sms_' + st],
            'f_matured_sms', e, ev, sms=True)


def f_closed_premature():
    c = ch(['IN', 'IN', 'AE'])
    bank = ch(IN_BANKS + IN_SFB if c == 'IN' else AE_BANKS + AE_ISLAMIC)
    cur = 'INR' if c == 'IN' else 'AED'
    recv, iso = rand_recv(c)
    p = amt_in() if c == 'IN' else amt_ae()
    no = fdno(c)
    st_ = add(recv, -ri(60, 300))
    payout = p + p * ri(1, 4) // 100
    ss = fdate(st_)
    ps = money(p, cur)
    body = (f'Dear Customer,\n\nAs requested, your fixed deposit {no} has '
            f'been closed before maturity on {fdate(recv)}.\n\n'
            f'Original deposit amount: {ps}\nDeposit date: {ss}\n'
            f'Penalty for premature withdrawal: 1.00%\n'
            f'Net amount paid: {money(payout, cur)}\n\n'
            f'The amount has been credited to your linked account.\n\n'
            + bfooter(c, 1))
    e = DE('closed', bank, currency=cur, principal_minor=p,
           start_on=st_.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, start_on=ss, last4=no)
    dfinish('closed', bank, f'{bank["sender"]} <alerts@{bank["domain"]}>',
            ch(['Fixed Deposit closed', 'Premature closure of deposit']),
            body, recv, iso, ['premature', 'penalty'], 'f_closed_premature',
            e, ev, fwd_p=0.1)


def f_closed_sms():
    bank = ch(IN_BANKS + AE_BANKS)
    c = bank['country']
    cur = 'INR' if c == 'IN' else 'AED'
    recv, iso = rand_recv(c)
    no = fdno(c)
    body = (f'Your FD A/c ending {no[-4:]} has been closed on '
            f'{fdate(recv, "dmy/")} and proceeds of '
            f'{money((amt_in() if c == "IN" else amt_ae()) + ri(10, 999) * 100, cur)} '
            f'credited to your account. -{bank["sender"]}')
    e = DE('closed', bank, currency=cur, last4=no[-4:])
    ev = dict(last4=no[-4:])
    dfinish('closed', bank, fsms(bank), '', body, recv, iso, ['sms'],
            'f_closed_sms', e, ev, sms=True)


def f_renewal_notice():
    c = ch(['IN', 'AE'])
    bank = ch(IN_BANKS + IN_SFB if c == 'IN' else AE_BANKS + AE_ISLAMIC)
    cur = 'INR' if c == 'IN' else 'AED'
    recv, iso = rand_recv(c)
    en = add(recv, ri(3, 15))
    p = amt_in() if c == 'IN' else amt_ae()
    no = fdno(c)
    es = fdate(en)
    ps = money(p, cur)
    body = (f'Dear {person(c)},\n\nYour fixed deposit {no} for {ps} will '
            f'mature on {es}. As per your standing instruction it will be '
            f'renewed for the same period at the rate applicable on the date '
            f'of renewal.\n\nWant to change this? Update your maturity '
            f'instruction in online banking at least 2 working days before '
            f'maturity.\n\n' + bfooter(c, 1))
    e = DE('renewed', bank, kind_alt='matured', currency=cur,
           principal_minor=p, matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, matures_on=es, last4=no)
    dfinish('renewal_notice', bank, f'{bank["sender"]} <alerts@{bank["domain"]}>',
            ch(['Your FD matures soon', 'Upcoming deposit maturity',
                'Maturity intimation']), body, recv, iso, ['notice'],
            'f_renewal_notice', e, ev)


def f_fcnr():
    bank = ch(IN_BANKS[:5] + IN_BANKS[9:11])
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -ri(0, 2))
    fc = coin(0.5)
    cur = 'USD' if fc else 'INR'
    p = ri(5, 100) * 1000 * 100 if fc else amt_in()
    bps = ri(420, 560) // 5 * 5 if fc else rate_pick(c)
    en = add_years(st_, ch([1, 2, 3]))
    no = fdno(c)
    ss, es = fdate(st_), fdate(en)
    ps, rs = money(p, cur), rate_text(bps)
    kind = 'FCNR (B) Deposit' if fc else 'NRE Term Deposit'
    body = (f'Dear {person(c)},\n\nGreetings from {bank["name"]} NRI '
            f'Services. Your {kind} has been opened.\n\nDeposit no: {no}\n'
            f'Currency: {cur}\nAmount: {ps}\nInterest rate: {rs}\n'
            f'Start date: {ss}\nMaturity date: {es}\n\nInterest on '
            f'{"FCNR" if fc else "NRE"} deposits is tax free in India.\n\n'
            f'NRI Services Desk')
    e = DE('opened', bank, currency=cur, principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              last4=no)
    dfinish('opened', bank, f'{bank["sender"]} NRI <nri@{bank["domain"]}>',
            f'{kind} opened', body, recv, iso,
            ['nri', 'usd' if fc else 'nre'], 'f_fcnr', e, ev)


def f_marketplace():
    bank = ch(IN_SFB + IN_NBFC[:2])
    c = 'IN'
    app = ch([('Stable Money', 'stablemoney.in'), ('Upswing', 'upswing.one'),
              ('Groww', 'groww.in'), ('Jupiter', 'jupiter.money')])
    recv, iso = rand_recv(c)
    st_ = recv
    p = ri(1, 40) * 5000 * 100
    bps = ri(800, 925) // 5 * 5
    en, tl = term_end(st_, c)
    mv = mat_value(p, bps, (en - st_).days)
    ss, es = fdate(st_, 'dMy '), fdate(en, 'dMy ')
    ps, ms, rs = money(p, 'INR', 'sym'), money(mv, 'INR', 'sym'), \
        rate_text(bps, 'pct_pa')
    body = (f'Your FD with {bank["name"]} is confirmed ✅\n\n'
            f'Amount: {ps}\nInterest: {rs}\nTenure: {tl}\nBooked on: {ss}\n'
            f'Maturity: {es}\nMaturity amount: {ms}\n\n'
            f'{app[0]} is a technology platform. The FD is held directly '
            f'with {bank["name"]}.')
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(),
           maturity_amount_minor=mv)
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              maturity_amount_minor=ms)
    dfinish('opened', bank, f'{app[0]} <fd@{app[1]}>', 'FD booked with '
            + bank['name'], body, recv, iso, ['marketplace', 'no_fd_number'],
            'f_marketplace', e, ev)


def f_malayalam_sms():
    bank = ch([IN_BANKS[9], IN_BANKS[10], IN_BANKS[0]])
    c = 'IN'
    recv, iso = rand_recv(c)
    p = amt_in()
    bps = rate_pick(c)
    en, _ = term_end(recv, c)
    no = fdno(c)
    es = fdate(en, 'dmy/')
    ps, rs = money(p, 'INR', 'rs'), rate_text(bps, 'pct')
    body = (f'നിങ്ങളുടെ സ്ഥിരനിക്ഷേപം XX{no[-4:]} {ps} {rs} പലിശയിൽ ആരംഭിച്ചു. '
            f'കാലാവധി {es}. / Your FD XX{no[-4:]} for {ps} at {rs} opened, '
            f'maturity {es}. -{bank["sender"]}')
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, matures_on=es, last4=no[-4:])
    dfinish('opened', bank, fsms(bank), '', body, recv, iso,
            ['malayalam', 'bilingual'], 'f_malayalam_sms', e, ev, sms=True)


def f_arabic_matured():
    bank = ch(AE_BANKS + AE_ISLAMIC)
    c = 'AE'
    recv, iso = rand_recv(c)
    mv = amt_ae() + ri(100, 9000) * 100
    no = fdno(c)
    ds = fdate(recv, 'dmy/')
    ms = money(mv, 'AED', 'aed')
    body = (f'عميلنا العزيز، استحقت وديعتك رقم {no} بتاريخ {ds} وتم إيداع '
            f'مبلغ {ms} في حسابك.\n\nDear Customer, your deposit {no} '
            f'matured on {ds} and {ms} has been credited to your account.\n\n'
            + bfooter(c, 1))
    e = DE('matured', bank, currency='AED', matures_on=recv.isoformat(),
           maturity_amount_minor=mv, last4=no[-4:])
    ev = dict(matures_on=ds, maturity_amount_minor=ms, last4=no)
    dfinish('matured', bank, f'{bank["sender"]} <noreply@{bank["domain"]}>',
            'استحقاق الوديعة / Deposit maturity', body, recv, iso,
            ['arabic', 'bilingual'], 'f_arabic_matured', e, ev)


def f_coop_reply():
    bank = IN_BANKS[13]
    c = 'IN'
    recv, iso = rand_recv(c)
    st_ = add(recv, -1)
    p = amt_in()
    bps = rate_pick(c)
    en, tl = term_end(st_, c)
    no = fdno(c)
    ss, es, ps, rs = fdate(st_, 'dmy.'), fdate(en, 'dmy.'), \
        money(p, 'INR', 'rs_dash'), rate_text(bps, 'pct_pa')
    inner = (f'Dear Sir/Madam,\nWe confirm placement of Term Deposit No. {no} '
             f'for {ps} for {tl} at {rs} from {ss}, maturing on {es}.\n'
             f'Branch Manager\n{bank["name"]}, {ch(["Dadar", "Vile Parle", "Pune Camp"])} Branch')
    me = person(c)
    body = reply_wrap(inner, ch(['Thanks, received the receipt as well.',
                                 'Noted. Please send the physical receipt '
                                 'by post.']), bank['name'], recv,
                      tags := ['cooperative'])
    e = DE('opened', bank, currency='INR', principal_minor=p, rate_bps=bps,
           start_on=st_.isoformat(), matures_on=en.isoformat(), last4=no[-4:])
    ev = dict(principal_minor=ps, rate_bps=rs, start_on=ss, matures_on=es,
              last4=no)
    dfinish('opened', bank, f'{me} <{me.split()[0].lower()}{digits(2)}@gmail.com>',
            'Re: Term deposit placement', body, recv, iso, tags,
            'f_coop_reply', e, ev)


# ================================================== deposit negatives
def dneg(src, c, frm, subj, body, tags, tmpl):
    neg(DEP, src, c, frm, subj, body, tags, tmpl)


def bank_any(c=None):
    pool = (IN_BANKS + IN_SFB) if c == 'IN' else AE_BANKS if c == 'AE' else \
        IN_BANKS + AE_BANKS
    return ch(pool)


def bfrom(b, local='alerts'):
    return f'{b["sender"]} <{local}@{b["domain"]}>'


def m_rd():
    b = bank_any('IN')
    dneg('fneg_rd', 'IN', fsms(b), '',
         f'RD instalment of {money(ri(100, 200) * 5000, "INR", "rs")} for '
         f'Recurring Deposit A/c XX{digits(4)} debited on '
         f'{fdate(D(2026, 11, ri(1, 28)), "dmy/")}. Instalments paid '
         f'{ri(2, 30)}/{ch([12, 24, 36])}. -{b["sender"]}', ['sms', 'rd'],
         'm_rd')


def m_rate_card():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    rows = '\n'.join(f'{t}: {rate_text(rate_pick(c), "pct_pa")}' for t in
                     (['7 days to 45 days', '1 year', '444 days', '2 years',
                       '5 years'] if c == 'IN' else
                      ['1 month', '3 months', '6 months', '12 months']))
    dneg('fneg_rate_card', c, bfrom(b, 'offers'),
         'New fixed deposit rates effective today',
         f'Dear Customer,\n\nWe have revised our fixed deposit rates with '
         f'effect from {fdate(D(2026, 12, ri(1, 20)))}:\n\n{rows}\n\nSenior '
         f'citizens get an additional 0.50%. Book an FD in 2 minutes on the '
         f'app.', ['rate_card'], 'm_rate_card')


def m_interest_payout():
    b = bank_any('IN')
    dneg('fneg_fd_interest_payout', 'IN', fsms(b), '',
         f'Interest of {money(ri(100000, 900000), "INR", "rs")} on your FD '
         f'XX{digits(4)} has been credited to SB A/c XX{digits(4)} on '
         f'{fdate(D(2026, 11, ri(1, 28)), "dMy-")}. -{b["sender"]}',
         ['sms', 'monthly_interest'], 'm_interest_payout')


def m_tds_cert():
    b = bank_any('IN')
    dneg('fneg_tds_cert', 'IN', bfrom(b, 'tax'),
         'Form 16A - TDS certificate for Q2 FY 2026-27',
         f'Dear Customer,\n\nPlease find attached the TDS certificate (Form '
         f'16A) for interest paid on your deposits for July to September '
         f'2026.\n\nInterest paid: {money(ri(1000000, 9000000), "INR")}\nTDS '
         f'deducted: {money(ri(100000, 900000), "INR")}\nPAN: '
         f'{upl(5)}{digits(4)}{upl(1)}', ['tax'], 'm_tds_cert')


def m_loan_against_fd():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_loan_against_fd', c, bfrom(b, 'offers'),
         'Need funds? Don\'t break your FD',
         f'Get an instant overdraft of up to 90% of your fixed deposit '
         f'value, up to {money(ri(10, 90) * 100000 * 100 if c == "IN" else ri(50, 500) * 1000 * 100, cur)}, '
         f'at just 1% above your FD rate. Your FD keeps earning interest. '
         f'Apply now.', ['offer'], 'm_loan_against_fd')


def m_cash_deposit():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_cash_deposit', c, fsms(b), '',
         f'Cash deposit of {money(ri(500, 9000) * 1000, cur)} in your A/c '
         f'XX{digits(4)} at CDM {upl(3)}{digits(4)} on '
         f'{fdate(D(2026, 11, ri(1, 28)), "dmy/")}. Avl bal '
         f'{money(ri(1000000, 90000000), cur)}.', ['sms', 'cash'],
         'm_cash_deposit')


def m_cheque_deposit():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_cheque_deposit', c, bfrom(b),
         'Cheque deposited',
         f'Dear Customer,\n\nCheque no. {digits(6)} for '
         f'{money(ri(100000, 9000000), cur)} deposited on '
         f'{fdate(D(2026, 11, ri(1, 28)))} has been sent for clearing. '
         f'Funds will be available within 2 working days.', ['cheque'],
         'm_cheque_deposit')


def m_security_deposit():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_security_deposit', c, f'{person(c)} <landlord{digits(2)}@gmail.com>',
         'Security deposit refund',
         f'Hi,\n\nI have transferred your security deposit of '
         f'{money(ri(20, 200) * 1000 * 100, cur)} after deducting '
         f'{money(ri(500, 5000) * 100, cur)} for painting. The flat handover '
         f'was on {fdate(D(2026, 11, ri(1, 28)))}. Thanks for being a good '
         f'tenant.', ['rent'], 'm_security_deposit')


def m_hotel_deposit():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    hotel = ch(['Jumeirah Beach Hotel', 'Taj Malabar Resort', 'Atlantis The '
                'Palm', 'ITC Gardenia'])
    dneg('fneg_hotel_deposit', c, f'{hotel} <reservations@hotel-mail.com>',
         'Reservation confirmed',
         f'Your reservation at {hotel} is confirmed for '
         f'{fdate(D(2027, 1, ri(1, 25)))}. A refundable deposit of '
         f'{money(ri(500, 2000) * 100, cur)} will be held on your card at '
         f'check in and released within 14 days of check out.',
         ['hotel'], 'm_hotel_deposit')


def m_otp():
    b = bank_any()
    dneg('fneg_otp', b['country'], fsms(b), '',
         f'OTP {digits(6)} to book Fixed Deposit of '
         f'{money(amt_in() if b["country"] == "IN" else amt_ae(), "INR" if b["country"] == "IN" else "AED")} '
         f'from A/c XX{digits(4)}. Valid 5 mins. Do not share. '
         f'-{b["sender"]}', ['sms', 'otp'], 'm_otp')


def m_booking_failed():
    b = bank_any('IN')
    dneg('fneg_booking_failed', 'IN', bfrom(b),
         'Fixed deposit request could not be processed',
         f'Dear Customer,\n\nYour request to open a fixed deposit of '
         f'{money(amt_in(), "INR")} could not be processed due to a '
         f'technical error. The amount, if debited, will be reversed to your '
         f'account within 3 working days. Please try again.', ['failed'],
         'm_booking_failed')


def m_15g():
    b = bank_any('IN')
    dneg('fneg_15g', 'IN', bfrom(b, 'service'),
         'Submit Form 15G/15H to avoid TDS',
         'Dear Customer,\n\nIf your total income is below the taxable limit, '
         'submit Form 15G (or 15H if you are a senior citizen) for FY '
         '2027-28 so that no TDS is deducted on your fixed deposit interest. '
         'You can submit it online in 2 minutes.', ['tax'], 'm_15g')


def m_salary():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_salary_credit', c, fsms(b), '',
         f'Salary of {money(ri(50000, 400000) * 100, cur)} credited to your '
         f'A/c XX{digits(4)} on {fdate(D(2026, 11, ri(25, 30)), "dmy/")} by '
         f'ACME TECH. Tip: park idle funds in a fixed deposit and earn up to '
         f'{rate_text(rate_pick(c), "pct")}.', ['sms', 'salary'], 'm_salary')


def m_sb_interest():
    b = bank_any()
    cur = 'INR' if b['country'] == 'IN' else 'AED'
    dneg('fneg_sb_interest', b['country'], fsms(b), '',
         f'Interest of {money(ri(1000, 900000), cur)} credited to your '
         f'savings A/c XX{digits(4)} for the quarter. -{b["sender"]}',
         ['sms', 'savings'], 'm_sb_interest')


def m_calculator():
    b = bank_any('IN')
    p = amt_in()
    dneg('fneg_calculator', 'IN', bfrom(b, 'offers'),
         'Your FD calculation',
         f'Here is the calculation you asked for:\n\nDeposit: '
         f'{money(p, "INR")}\nTenure: 2 years\nRate: '
         f'{rate_text(rate_pick("IN"))}\nEstimated maturity value: '
         f'{money(p * 115 // 100, "INR")}\n\nThis is only an illustration. '
         f'Open your FD now to lock in this rate.', ['calculator'],
         'm_calculator')


def m_corporate_ad():
    b = ch(IN_NBFC)
    dneg('fneg_corporate_fd_ad', 'IN', bfrom(b, 'offers'),
         'Earn up to 8.60% on our fixed deposits',
         f'{b["name"]} Fixed Deposits: earn up to 8.60% p.a. with AAA safety. '
         f'Minimum deposit Rs 15,000. Senior citizens get 0.25% extra. '
         f'Invest online in 5 minutes.', ['promo'], 'm_corporate_ad')


def m_debt_fund():
    amc = ch(['HDFC Mutual Fund', 'ICICI Prudential Mutual Fund',
              'Aditya Birla Sun Life Mutual Fund'])
    dneg('fneg_debt_fund', 'IN', f'{amc} <service@amc-mail.in>',
         'Purchase confirmation',
         f'Dear Investor,\n\nYour purchase of {money(amt_in(), "INR")} in '
         f'{amc.split(" Mutual")[0]} Corporate Bond Fund - Direct Growth is '
         f'confirmed. Units: {ri(1000, 90000)}.{digits(3)} at NAV '
         f'{ri(10, 40)}.{digits(4)}. Folio {digits(9)}.\n\nA better '
         f'alternative to fixed deposits.', ['mutual_fund'], 'm_debt_fund')


def m_ppf():
    b = bank_any('IN')
    dneg('fneg_ppf', 'IN', fsms(b), '',
         f'{money(ri(10, 150) * 1000 * 100, "INR", "rs")} deposited in PPF '
         f'A/c XX{digits(4)} on {fdate(D(2026, 11, ri(1, 28)), "dmy/")}. '
         f'Balance {money(ri(100000, 3000000) * 100, "INR", "rs")}.',
         ['sms', 'ppf'], 'm_ppf')


def m_nsc():
    dneg('fneg_nsc', 'IN', 'India Post <noreply@indiapost.gov.in>',
         'NSC purchased',
         f'Dear Customer,\nNational Savings Certificate (VIII Issue) for '
         f'{money(ri(1, 50) * 1000 * 100, "INR")} purchased on '
         f'{fdate(D(2026, 11, ri(1, 28)))}. Certificate no. {digits(10)}. '
         f'Matures after 5 years.', ['small_savings'], 'm_nsc')


def m_sukuk():
    b = ch(AE_ISLAMIC)
    dneg('fneg_sukuk', 'AE', bfrom(b, 'wealth'),
         'Sukuk order executed',
         f'Your order to buy {ri(1, 20) * 10000} nominal of '
         f'{ch(["DIB Sukuk 2029", "Sharjah Sukuk 2031", "Emaar Sukuk 2030"])} at '
         f'{ri(96, 103)}.{digits(2)} has been executed. Settlement: '
         f'{fdate(D(2026, 12, ri(1, 20)))}. Profit rate '
         f'{ri(4, 6)}.{digits(3)}% payable semi-annually.', ['wealth'],
         'm_sukuk')


def m_gold():
    app = ch(['PhonePe', 'Paytm', 'Google Pay'])
    dneg('fneg_gold_deposit', 'IN', f'{app} <noreply@{app.lower().replace(" ", "")}.com>',
         'Digital gold purchase',
         f'You bought {ri(1, 20)}.{digits(4)} g of 24K gold for '
         f'{money(ri(5000, 200000) * 100, "INR", "sym")}. Your gold is '
         f'stored in an insured vault.', ['gold'], 'm_gold')


def m_dicgc():
    b = bank_any('IN')
    dneg('fneg_dicgc', 'IN', bfrom(b, 'info'),
         'Your deposits are insured',
         'Dear Customer,\n\nAll deposits such as savings, fixed, current and '
         'recurring deposits are insured by DICGC up to Rs. 5,00,000 per '
         'depositor per bank, including principal and interest.',
         ['info'], 'm_dicgc')


def m_crypto():
    ex = ch(['Binance', 'CoinDCX', 'Rain', 'BitOasis'])
    c = 'AE' if ex in ('Rain', 'BitOasis') else 'IN'
    dneg('fneg_crypto_deposit', c, f'{ex} <no-reply@{ex.lower()}.com>',
         'Deposit successful',
         f'Your deposit of {ri(1, 900)}.{digits(2)} USDT has arrived. Earn '
         f'up to {ri(4, 12)}% APR with Flexible Savings.', ['crypto'],
         'm_crypto')


def m_interest_cert():
    b = bank_any('IN')
    dneg('fneg_interest_cert', 'IN', bfrom(b, 'service'),
         'Interest certificate FY 2025-26',
         f'Dear Customer,\n\nAttached is your interest certificate for FY '
         f'2025-26 for all deposit accounts. Total interest: '
         f'{money(ri(1000000, 9000000), "INR")}. Password: first 4 letters '
         f'of your name and date of birth.', ['tax'], 'm_interest_cert')


def m_bank_promo():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_bank_promo', c, bfrom(b, 'offers'),
         'Upgrade to Priority banking',
         f'Maintain {money(ri(10, 50) * 100000 * 100 if c == "IN" else 150000 * 100, cur)} '
         f'across savings, fixed deposits and investments and enjoy airport '
         f'lounge access, a dedicated relationship manager and preferential '
         f'FD rates.', ['promo'], 'm_bank_promo')


def m_loan_offer():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_loan', c, bfrom(b, 'loans'),
         'Your car loan is approved',
         f'Congratulations! Your car loan of {money(ri(5, 40) * 100000 * 100 if c == "IN" else ri(50, 300) * 1000 * 100, cur)} '
         f'is approved at {rate_text(ri(800, 1100) // 5 * 5 if c == "IN" else ri(250, 450) // 5 * 5)} '
         f'for {ch([36, 48, 60])} months. First EMI on '
         f'{fdate(D(2027, 1, ri(1, 28)))}.', ['loan'], 'm_loan_offer')


def m_expense():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    tool = ch(['Zoho Expense', 'Expensify', 'Pluto', 'Ramp'])
    dneg('fneg_expense', c, f'{tool} <notify@{tool.split()[0].lower()}.com>',
         'Advance settled',
         f'Your travel advance of {money(ri(500, 5000) * 100, cur)} has been '
         f'settled against report EXP-{digits(5)}. A refundable deposit '
         f'of {money(ri(100, 900) * 100, cur)} for the hotel was marked as '
         f'receivable.', ['expense_tool'], 'm_expense')


def m_auto_reply():
    c = ch(['IN', 'AE'])
    rm = person(c)
    dneg('fneg_auto_reply', c, f'{rm} <{rm.split()[0].lower()}.rm@'
         f'{bank_any(c)["domain"]}>', 'Out of office: FD renewal query',
         f'I am on leave until {fdate(D(2027, 1, ri(2, 10)))}. For fixed '
         f'deposit bookings, renewals or closures please contact the branch '
         f'or call the 24x7 helpline. Regards, {rm}, Relationship Manager',
         ['auto_reply'], 'm_auto_reply')


def m_sip():
    amc = ch(['Nippon India Mutual Fund', 'Kotak Mutual Fund',
              'Mirae Asset Mutual Fund'])
    dneg('fneg_sip', 'IN', f'{amc} <alerts@amc-mail.in>',
         'SIP instalment processed',
         f'Your SIP of {money(ri(10, 250) * 1000 * 100, "INR")} in '
         f'{amc.split(" Mutual")[0]} Liquid Fund was processed on '
         f'{fdate(D(2026, 11, ri(1, 28)))}. Units allotted '
         f'{ri(1, 90)}.{digits(3)}.', ['sip'], 'm_sip')


def m_card_statement():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_card_statement', c, bfrom(b, 'statements'),
         'Credit card e-statement',
         f'Statement date: {fdate(D(2026, 11, ri(15, 28)))}\nTotal due: '
         f'{money(ri(100000, 9000000), cur)}\nMinimum due: '
         f'{money(ri(10000, 300000), cur)}\nDue date: '
         f'{fdate(D(2026, 12, ri(10, 28)))}\n\nConvert big spends to EMI. '
         f'Book an FD and get a secured card.', ['card_statement'],
         'm_card_statement')


def m_cashback():
    c = ch(['IN', 'AE'])
    cur = 'INR' if c == 'IN' else 'AED'
    app = ch(['CRED', 'Amazon Pay', 'Careem Pay', 'Noon'])
    dneg('fneg_cashback', c, f'{app} <rewards@{app.lower().replace(" ", "")}.com>',
         'Cashback credited',
         f'{money(ri(1000, 50000), cur)} cashback has been deposited to your '
         f'wallet for your recent payment. Valid till '
         f'{fdate(D(2027, 3, ri(1, 28)))}.', ['cashback'], 'm_cashback')


def m_statement_summary():
    c = ch(['IN', 'AE'])
    b = bank_any(c)
    cur = 'INR' if c == 'IN' else 'AED'
    dneg('fneg_statement_summary', c, bfrom(b, 'estatement'),
         'Your consolidated account statement for November 2026',
         f'Relationship summary as on 30-Nov-2026\n\nSavings: '
         f'{money(ri(100000, 9000000), cur)}\nFixed deposits (3): '
         f'{money(ri(1000000, 90000000), cur)}\nLoans: '
         f'{money(ri(0, 9000000), cur)}\n\nThe detailed statement is '
         f'attached as a password protected PDF.', ['summary'],
         'm_statement_summary')


DEP_NEG = [m_rd, m_rate_card, m_interest_payout, m_tds_cert,
           m_loan_against_fd, m_cash_deposit, m_cheque_deposit,
           m_security_deposit, m_hotel_deposit, m_otp, m_booking_failed,
           m_15g, m_salary, m_sb_interest, m_calculator, m_corporate_ad,
           m_debt_fund, m_ppf, m_nsc, m_sukuk, m_gold, m_dicgc, m_crypto,
           m_interest_cert, m_bank_promo, m_loan_offer, m_expense,
           m_auto_reply, m_sip, m_card_statement, m_cashback,
           m_statement_summary]


# ================================================== depository CAS
USED_ISIN = set()


def _uniq(f):
    while True:
        s = f()
        if s not in USED_ISIN:
            USED_ISIN.add(s)
            return s


def alnum(n):
    return ''.join(ch('0123456789ABCDEFGHJKLMNPQRSTUVWXYZ') for _ in range(n))


def isin_corp(code='07'):
    return _uniq(lambda: f'INE{digits(3)}{upl(1)}{code}{alnum(2)}{digits(1)}')


def isin_mf():
    return _uniq(lambda: f'INF{digits(3)}{upl(1)}01{alnum(2)}{digits(1)}')


def isin_gsec(yy):
    return _uniq(lambda: f'IN002{yy % 100:02d}{digits(5)}')


def isin_sdl(yy):
    return _uniq(lambda: f'IN{ri(10, 38)}{yy % 100:02d}{digits(6)}')


def isin_sgb(yy):
    return _uniq(lambda: f'IN0020{yy % 100:02d}{digits(4)}')


EQUITIES = ['RELIANCE INDUSTRIES LTD', 'INFOSYS LIMITED', 'HDFC BANK LIMITED',
            'TATA CONSULTANCY SERVICES LTD', 'ITC LIMITED',
            'LARSEN AND TOUBRO LIMITED', 'ASIAN PAINTS LIMITED',
            'BHARTI AIRTEL LIMITED', 'MARUTI SUZUKI INDIA LTD',
            'TITAN COMPANY LIMITED', 'COAL INDIA LTD', 'NTPC LIMITED',
            'AVENUE SUPERMARTS LIMITED', 'POLYCAB INDIA LIMITED']
FUNDS = ['PARAG PARIKH FLEXI CAP FUND - DIRECT GROWTH',
         'HDFC INDEX FUND NIFTY 50 PLAN - DIRECT GROWTH',
         'SBI SMALL CAP FUND - DIRECT PLAN - GROWTH',
         'NIPPON INDIA ETF GOLD BEES', 'ICICI PRUDENTIAL LIQUID FUND - DIRECT',
         'MIRAE ASSET LARGE CAP FUND - DIRECT GROWTH',
         'BHARAT BOND ETF - APRIL 2030']
ISSUERS = [('REC LIMITED', 'REC'), ('POWER FINANCE CORPORATION LTD', 'PFC'),
           ('INDIAN RAILWAY FINANCE CORPORATION', 'IRFC'),
           ('NATIONAL HIGHWAYS AUTHORITY OF INDIA', 'NHAI'),
           ('HOUSING AND URBAN DEVELOPMENT CORP', 'HUDCO'),
           ('NABARD', 'NABARD'), ('BAJAJ FINANCE LIMITED', 'BAJFIN'),
           ('TATA CAPITAL LIMITED', 'TATACAP'),
           ('MUTHOOT FINANCE LIMITED', 'MUTHOOT'),
           ('SHRIRAM FINANCE LIMITED', 'SHRIRAM'),
           ('L&T FINANCE LIMITED', 'LTFIN'),
           ('INDIABULLS HOUSING FINANCE', 'IBHFL')]
PERP_BANKS = ['STATE BANK OF INDIA', 'BANK OF BARODA', 'CANARA BANK',
              'UNION BANK OF INDIA']
STATES = ['MAHARASHTRA', 'KARNATAKA', 'TAMIL NADU', 'KERALA', 'GUJARAT',
          'UTTAR PRADESH', 'RAJASTHAN']
NSDL_MON = {2: 'FB', 3: 'MR', 4: 'AP', 5: 'MY', 7: 'JL', 8: 'AG', 9: 'SP',
            11: 'NV', 12: 'DC'}
ROMAN = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X']


def mk_debt(kind, layout):
    """One debt holding: dict with label fields and how its name reads."""
    h = dict(perpetual=False, coupon=None, face=None, mat=None, myear=None,
             name_has=set())
    if kind == 'corp':
        full, short = ch(ISSUERS)
        cp = ri(680, 1050) // 5 * 5
        face = ch([100000, 1000000, 10000000]) if coin(0.6) else 10000000
        mat = D(ri(2027, 2036), ch(list(NSDL_MON)), ch([15, 28, 1, 20, 5, 11]))
        style = ch(['full', 'year', 'nsdl', 'none'])
        if style == 'full':
            name = (f'{cp / 100:.2f}% {full} SEC NCD '
                    f'{mat.day:02d}{MON[mat.month - 1].upper()}{mat.year}')
            h['name_has'] |= {'coupon', 'mat'}
        elif style == 'year':
            name = f'{full} {cp / 100:.2f}% {mat.year} SR-{ri(1, 12)}'
            h['name_has'] |= {'coupon', 'year'}
        elif style == 'nsdl':
            name = (f'{cp / 100:g} {short} NCD '
                    f'{mat.day:02d}{NSDL_MON[mat.month]}{mat.year % 100:02d}')
            h['name_has'] |= {'coupon', 'mat'}
        else:
            name = f'{full} SR {upl(1)}{ri(1, 30)} NCD TAXABLE'
        h.update(isin=isin_corp(ch(['07', '08'])), name=name,
                 security='corporateBond', coupon=cp, face=face, mat=mat)
        units = ri(1, 20) if face >= 10000000 else ri(5, 300)
        price = face * ri(960, 1040) // 1000
    elif kind == 'perp':
        bank = ch(PERP_BANKS)
        cp = ri(760, 940) // 5 * 5
        face = 1000000 * 100 // 100
        name = f'{cp / 100:.2f}% {bank} PERPETUAL BOND BASEL III AT1 SR {ri(1, 9)}'
        h['name_has'] |= {'coupon'}
        h.update(isin=isin_corp('08'), name=name, security='corporateBond',
                 coupon=cp, face=10000000, perpetual=True)
        units = ri(1, 10)
        price = 10000000 * ri(970, 1030) // 1000
    elif kind == 'gsec':
        cp = ri(620, 760) // 1 * 1
        yr = ri(2028, 2064)
        mat = D(yr, ri(1, 12), ri(1, 28))
        h['name_has'] |= {'coupon', 'year'}
        name = ch([f'GOI {cp / 100:.2f}% {yr}', f'{cp / 100:.2f}% GS {yr}',
                   f'GOVT. STOCK {cp / 100:.2f}% {yr}'])
        h.update(isin=isin_gsec(yr), name=name, security='government',
                 coupon=cp, face=10000, mat=mat)
        units = ri(1, 50) * 100
        price = 10000 * ri(950, 1060) // 1000
    elif kind == 'sdl':
        cp = ri(680, 780)
        yr = ri(2028, 2040)
        mat = D(yr, ri(1, 12), ri(1, 28))
        h['name_has'] |= {'coupon', 'year'}
        name = f'{cp / 100:.2f}% {ch(STATES)} SDL {yr}'
        h.update(isin=isin_sdl(yr), name=name, security='government',
                 coupon=cp, face=10000, mat=mat)
        units = ri(1, 30) * 100
        price = 10000 * ri(970, 1040) // 1000
    elif kind == 'tbill':
        mat = D(2027, ri(1, 9), ri(1, 28))
        name = (f'{ch([91, 182, 364])} DTB '
                f'{mat.day:02d}{MON[mat.month - 1].upper()}{mat.year % 100:02d}')
        h['name_has'] |= {'mat'}
        h.update(isin=isin_gsec(mat.year), name=name, security='government',
                 face=10000, mat=mat)
        units = ri(1, 50) * 100
        price = 10000 * ri(960, 995) // 1000
    elif kind == 'frb':
        yr = ri(2028, 2035)
        mat = D(yr, ri(1, 12), ri(1, 28))
        name = f'GOI FRB {yr}'
        h['name_has'] |= {'year'}
        h.update(isin=isin_gsec(yr), name=name, security='government',
                 face=10000, mat=mat)
        units = ri(1, 30) * 100
        price = 10000 * ri(990, 1030) // 1000
    else:  # sgb
        iss = ri(2019, 2024)
        yr = iss + 8
        cp = 250 if iss >= 2019 else 275
        name = ch([f'SGB {cp / 100:.2f}% {yr} SR-{ch(ROMAN)}',
                   f'{cp / 100:.2f}% SOVEREIGN GOLD BOND {yr} SR {ch(ROMAN)}',
                   f'SGB {MON[ri(0, 11)].upper()} {yr} {cp / 100:.2f}%'])
        h['name_has'] |= {'coupon', 'year'}
        mat = D(yr, ri(1, 12), ri(1, 28))
        h.update(isin=isin_sgb(iss), name=name, security='goldBond',
                 coupon=cp, mat=mat)
        units = ri(1, 60)
        price = ri(1150000, 1450000)
    h['units'] = units
    h['price'] = price
    h['value'] = units * price
    return h


def mk_eq():
    return dict(isin=isin_corp('01'), name=ch(EQUITIES), units=ri(1, 900),
                price=ri(15000, 450000))


def mk_mf():
    return dict(isin=isin_mf(), name=ch(FUNDS),
                units=round(R.uniform(5, 9000), 3),
                price=ri(1000, 250000))


def mval(minor, sep='in', dec=True):
    return num(minor, sep, dec=dec)


def cas_label(h, printed):
    """Label from what the layout printed for this row."""
    lab = dict(isin=h['isin'], security=h['security'], units=h['units'],
               value_minor=h['value'])
    if h['coupon'] is not None and ('coupon' in printed or
                                    'coupon' in h['name_has']):
        lab['coupon_bps'] = h['coupon']
    if h['face'] is not None and 'face' in printed:
        lab['face_value_minor'] = h['face']
    if h['perpetual']:
        lab['perpetual'] = True
    elif h['mat'] is not None and ('mat' in printed or 'mat' in h['name_has']):
        lab['matures_on'] = h['mat'].isoformat()
    elif h['mat'] is not None and 'year' in h['name_has']:
        lab['maturity_year'] = h['mat'].year
    return lab


def cas_header_cdsl(as_on, name):
    first = as_on.replace(day=1)
    return (f'          CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED\n'
            f'           CONSOLIDATED ACCOUNT STATEMENT (CAS)\n'
            f'   Statement for the period from {fdate(first, "dmy-")} to '
            f'{fdate(as_on, "dmy-")}\n\nCAS ID: {upl(2)}{digits(8)}\n'
            f'{name.upper()}\nPAN: {upl(5)}XXXX{upl(1)}\n'
            f'FLAT {ri(101, 1202)}, {ch(["SUNRISE APTS", "LAKE VIEW TOWERS", "GREEN MEADOWS"])}, '
            f'{ch(["PUNE 411045", "KOCHI 682024", "BENGALURU 560102"])}\n\n')


def cas_header_nsdl(as_on, name):
    return (f'NATIONAL SECURITIES DEPOSITORY LIMITED\n'
            f'Consolidated Account Statement\n'
            f'For the period {fdate(as_on.replace(day=1), "dMy ")} to '
            f'{fdate(as_on, "dMy ")}\n\n{name}\n'
            f'{ri(1, 99)} {ch(["MG ROAD", "LINKING ROAD", "PANAMPILLY NAGAR"])}\n\n'
            f'Summary of value of holdings as on {fdate(as_on, "Mdy")}\n')


def cas_cdsl(sid, as_on, debts, eqs, mfs, wrapped=False):
    name = person('IN')
    out = [cas_header_cdsl(as_on, name)]
    tot = sum(x['value'] for x in debts + eqs) + sum(
        int(round(m['units'] * m['price'])) for m in mfs)
    out.append(f'Portfolio value as on {fdate(as_on, "dMy-")}: '
               f'Rs. {mval(tot)}\n\n')
    out.append(f'DP Name : {ch(["ZERODHA BROKING LIMITED", "ICICI SECURITIES LIMITED", "HDFC SECURITIES LIMITED"])}\n'
               f'BO ID : 1208{digits(12)}\n\n'
               f'HOLDING STATEMENT AS ON {fdate(as_on, "dmy-")}\n')
    hdr = (f'{"ISIN":<14}{"Security":<46}{"Current Bal":>12}{"Free Bal":>12}'
           f'{"Pledged":>9}{"Market Price":>14}{"Value (Rs.)":>16}\n')
    out.append(hdr + '-' * 123 + '\n')
    rows = [('d', x) for x in debts] + [('e', x) for x in eqs]
    rows.sort(key=lambda r: r[1]['isin'])
    labels = []
    for i, (t, x) in enumerate(rows):
        u = f'{x["units"]:.3f}'
        nm = x['name']
        if wrapped and len(nm) > 40:
            cut = nm.rfind(' ', 0, 40)
            first, rest = nm[:cut], nm[cut + 1:]
        else:
            first, rest = nm, ''
        out.append(f'{x["isin"]:<14}{first:<46}{u:>12}{u:>12}{"0.000":>9}'
                   f'{mval(x["price"]):>14}{mval(x["value"]):>16}\n')
        if rest:
            out.append(f'{"":<14}{rest}\n')
        if t == 'd':
            labels.append(cas_label(x, set()))
        if wrapped and i == len(rows) // 2:
            out.append(f'\x0c\nPage 2 of 3            CDSL CAS   '
                       f'{fdate(as_on, "dmy-")}\n' + hdr + '-' * 123 + '\n')
    out.append('\nMUTUAL FUND UNITS HELD AS ON ' + fdate(as_on, 'dmy-') + '\n')
    out.append(f'{"Scheme Name":<48}{"ISIN":<14}{"Folio No":<14}'
               f'{"Closing Bal (Units)":>20}{"NAV":>12}{"Value (Rs.)":>16}\n')
    for m in mfs:
        v = int(round(m['units'] * m['price']))
        out.append(f'{m["name"]:<48}{m["isin"]:<14}{digits(8) + "/" + digits(2):<14}'
                   f'{m["units"]:>20.3f}{mval(m["price"]):>12}{mval(v):>16}\n')
    out.append('\nNote: Market value is based on the closing price on the last '
               'trading day. Debt securities without a traded price are '
               'valued at face value.\n')
    return ''.join(out), labels, name


def cas_nsdl(sid, as_on, debts, eqs, mfs):
    name = person('IN')
    out = [cas_header_nsdl(as_on, name)]
    out.append(f'NSDL Demat Account\nDP Name: {ch(["KOTAK SECURITIES LTD", "AXIS BANK LTD", "SBICAP SECURITIES"])} '
               f'DP ID: IN30{digits(4)} Client ID: {digits(8)}\n\n')
    labels = []
    if eqs:
        out.append('Equities (E)\nISIN          Company Name                        '
                   'No. of Shares   Market Price     Value (Rs.)\n')
        for x in eqs:
            out.append(f'{x["isin"]:<14}{x["name"]:<36}{x["units"]:>13}'
                       f'{mval(x["price"]):>15}{mval(x["value"]):>16}\n')
        out.append(f'Sub Total{mval(sum(x["value"] for x in eqs)):>94}\n\n')
    groups = [('Corporate Bonds (B)', [d for d in debts
                                       if d['security'] == 'corporateBond']),
              ('Government Securities (G)', [d for d in debts
                                             if d['security'] == 'government']),
              ('Sovereign Gold Bonds (SGB)', [d for d in debts
                                              if d['security'] == 'goldBond'])]
    for title, rows in groups:
        if not rows:
            continue
        sgb = 'Gold' in title
        out.append(title + '\n')
        if sgb:
            out.append(f'{"ISIN":<14}{"ISIN Description":<44}{"Units (gm)":>11}'
                       f'{"Market Price":>14}{"Value (Rs.)":>16}\n')
        else:
            out.append(f'{"ISIN":<14}{"ISIN Description":<46}{"Coupon Rate":>12}'
                       f'{"Maturity Date":>15}{"Face Value":>14}{"No. of Bonds":>14}'
                       f'{"Market Price":>14}{"Value (Rs.)":>16}\n')
        for x in rows:
            if sgb:
                out.append(f'{x["isin"]:<14}{x["name"]:<44}{x["units"]:>11}'
                           f'{mval(x["price"]):>14}{mval(x["value"]):>16}\n')
                labels.append(cas_label(x, set()))
                continue
            cp = f'{x["coupon"] / 100:.2f}' if x['coupon'] else '-'
            md = fdate(x['mat'], 'dMy-') if x['mat'] else 'Perpetual'
            out.append(f'{x["isin"]:<14}{x["name"][:45]:<46}{cp:>12}{md:>15}'
                       f'{mval(x["face"]):>14}{x["units"]:>14}'
                       f'{mval(x["price"]):>14}{mval(x["value"]):>16}\n')
            pr = {'face', 'mat'} | ({'coupon'} if x['coupon'] else set())
            if len(x['name']) > 45:
                pr = pr | set()
            labels.append(cas_label(x, pr))
        out.append('\n')
    if mfs:
        out.append('Mutual Fund Folios (F)\n')
        for m in mfs:
            v = int(round(m['units'] * m['price']))
            out.append(f'{m["isin"]}  {m["name"]}  Folio {digits(9)}  Units '
                       f'{m["units"]:.3f}  NAV {mval(m["price"])}  Value '
                       f'{mval(v)}\n')
    out.append('\nAbout NSDL: ... This statement is generated for the '
               'holdings in your NSDL and CDSL accounts.\n')
    return ''.join(out), labels, name


def cas_pipe(sid, as_on, debts, eqs, mfs, dep):
    name = person('IN')
    out = [f'{"CDSL" if dep == "cdsl" else "NSDL"} CAS - holdings export\n'
           f'Investor: {name}\nHoldings as on: {fdate(as_on, "dMy-")}\n\n'
           'ISIN|Security Name|Type|Coupon %|Maturity|Face Value|Quantity|'
           'Price|Market Value\n']
    labels = []
    rows = [('d', x) for x in debts] + [('e', x) for x in eqs] + \
        [('m', x) for x in mfs]
    R.shuffle(rows)
    for t, x in rows:
        if t == 'e':
            out.append(f'{x["isin"]}|{x["name"]}|EQ|||{mval(1000, "none")}|'
                       f'{x["units"]}|{mval(x["price"], "none")}|'
                       f'{mval(x["value"], "none")}\n')
        elif t == 'm':
            v = int(round(x['units'] * x['price']))
            out.append(f'{x["isin"]}|{x["name"]}|MF|||||{x["units"]:.3f}|'
                       f'{mval(x["price"], "none")}|{mval(v, "none")}\n')
        else:
            typ = {'corporateBond': 'BOND', 'government': 'GSEC',
                   'goldBond': 'SGB'}[x['security']]
            cp = f'{x["coupon"] / 100:.2f}' if x['coupon'] else ''
            md = x['mat'].isoformat() if x['mat'] and not x['perpetual'] else \
                ('PERPETUAL' if x['perpetual'] else '')
            fv = mval(x['face'], 'none') if x['face'] else ''
            out.append(f'{x["isin"]}|{x["name"]}|{typ}|{cp}|{md}|{fv}|'
                       f'{x["units"]}|{mval(x["price"], "none")}|'
                       f'{mval(x["value"], "none")}\n')
            pr = set()
            if cp:
                pr.add('coupon')
            if md and not x['perpetual']:
                pr.add('mat')
            if fv:
                pr.add('face')
            labels.append(cas_label(x, pr))
    out.append(f'\nRecords: {len(rows)}\n')
    return ''.join(out), labels, name


CAS = []


def gen_cas(n):
    plans = ['cdsl', 'nsdl', 'pipe', 'cdsl_wrap'] * 5
    for i in range(n):
        lay = plans[i]
        dep = {'cdsl': 'cdsl', 'cdsl_wrap': 'cdsl', 'nsdl': 'nsdl'}.get(
            lay, ch(['cdsl', 'nsdl']))
        as_on = ch([D(2026, 9, 30), D(2026, 10, 31), D(2026, 11, 30)])
        kinds = R.sample(['corp', 'corp', 'perp', 'gsec', 'sdl', 'tbill',
                          'frb', 'sgb', 'sgb', 'corp'], ri(2, 6))
        debts = [mk_debt(k, lay) for k in kinds]
        eqs = [mk_eq() for _ in range(ri(0, 6))]
        for e_, nm in zip(eqs, R.sample(EQUITIES, len(eqs))):
            e_['name'] = nm
        mfs = [mk_mf() for _ in range(ri(0, 4))]
        for m_, nm in zip(mfs, R.sample(FUNDS, len(mfs))):
            m_['name'] = nm
        for e_ in eqs:
            e_['value'] = e_['units'] * e_['price']
        tags = [lay]
        if lay in ('cdsl', 'cdsl_wrap'):
            text, labels, _ = cas_cdsl(f'{i}', as_on, debts, eqs, mfs,
                                       wrapped=lay == 'cdsl_wrap')
            if lay == 'cdsl_wrap':
                tags += ['page_break', 'wrapped_names']
        elif lay == 'nsdl':
            text, labels, _ = cas_nsdl(f'{i}', as_on, debts, eqs, mfs)
        else:
            text, labels, _ = cas_pipe(f'{i}', as_on, debts, eqs, mfs, dep)
        tags += sorted({d['security'] for d in debts})
        if any(d['perpetual'] for d in debts):
            tags.append('perpetual')
        sid = f'cas13_{i + 1:02d}_{dep}_{lay}'
        CAS.append(dict(id=sid, depository=dep,
                        statement_date=as_on.isoformat(),
                        equities=len(eqs), funds=len(mfs), tags=tags,
                        file=f'cas/{sid}.txt', holdings=labels, text=text,
                        debts=debts))


# ================================================== build + self check
RENEWAL = [r_health_table, r_life_sms, r_motor_aggregator, r_uae_motor,
           r_uae_health, r_life_unpaid, r_bike_sms, r_travel_annual,
           r_uae_home, r_pet, r_hindi, r_takaful, r_term_autodebit, r_topup,
           r_pdf_notice]
PAID = [p_receipt_table_in, p_life_sms, p_bank_debit, p_uae_motor_paid,
        p_takaful_receipt, p_pdf_receipt, p_agent_reply, p_broker_paid,
        p_malayalam, p_usd_savings, p_nach_success, p_uae_health_instalment]
ISSUED = [i_health_welcome, i_motor_schedule_pdf, i_uae_motor_cert,
          i_term_welcome, i_travel_trip, i_renewal_confirmation, i_bike_sms,
          i_ulip_welcome, i_broker_issued, i_uae_health_card]
CLAIM = [c_cashless_approved, c_reimb_paid, c_info_requested, c_registered,
         c_rejected, c_motor_survey, c_uae_tpa_paid, c_sms_status,
         c_travel_paid, c_partial_reply]
ENDED = [e_surrender, e_freelook, e_lapsed, e_motor_sold, e_uae_visa_cancel,
         e_expired, e_maturity_paid]
F_OPEN = [f_open_email_in, f_open_sms_in, f_open_uae, f_islamic_open,
          f_sfb_open, f_nbfc_fdr, f_post_office_td, f_corporate_fd, f_fcnr,
          f_marketplace, f_malayalam_sms, f_coop_reply]
F_RENEW = [f_renewed_email, f_renewed_sms, f_renewed_uae_sms]
F_MAT = [f_matured_email, f_matured_sms, f_arabic_matured]
F_CLOSE = [f_closed_premature, f_closed_sms]
F_NOTICE = [f_renewal_notice]


def run(templates, n):
    for t in templates:
        t()
    for _ in range(n - len(templates)):
        ch(templates)()


# Labels found wrong after the first measurement, each checked against its
# own mail text (never changed to match a reader). id -> {field: new value
# or None to drop}.
LABEL_FIXES = {}


KIND_WORDS = [('pet', 'other'), ('unit linked', 'life_savings'),
              ('savings', 'life_savings'), ('term', 'life_term'),
              ('travel', 'travel'), ('home', 'home'), ('health', 'health'),
              ('mediclaim', 'health'), ('motor', 'motor'), ('car', 'motor'),
              ('bike', 'motor'), ('scooter', 'motor'), ('two wheeler', 'motor'),
              ('two-wheeler', 'motor'), ('vehicle', 'motor')]


def kind_of(word):
    w = word.lower()
    for k, v in KIND_WORDS:
        if re.search(r'(?<![a-z])' + re.escape(k) + r'(?![a-z])', w):
            return v
    return None


DATE_FMTS = ['%d-%m-%Y', '%d/%m/%Y', '%d.%m.%Y', '%d-%b-%Y', '%d %b %Y',
             '%d %B %Y', '%B %d, %Y', '%b %d, %Y', '%Y-%m-%d', '%d-%b-%y',
             '%A, %d %B %Y', '%d/%m/%y']


def parse_date(s):
    s2 = re.sub(r'^(\d+)(st|nd|rd|th)\b', r'\1', s.strip())
    for f in DATE_FMTS:
        try:
            return dt.datetime.strptime(s2, f).date().isoformat()
        except ValueError:
            pass
    raise ValueError('date? ' + s)


def parse_money(s):
    t = s
    mult = 1
    if 'Lakh' in t:
        mult, t = 100000, t.replace('Lakh', '')
    if 'Crore' in t:
        mult, t = 10000000, t.replace('Crore', '')
    t = re.sub(r'US\$|Rs\.?|INR|AED|Dhs\.?|DH|USD|EUR|₹|£|/-', '', t)
    t = t.replace(',', '').strip()
    if not re.fullmatch(r'\d+(\.\d+)?', t):
        raise ValueError('money? ' + s)
    return int(round(float(t) * mult * 100))


def has(text, s, left=True):
    pat = (r'(?<![A-Za-z0-9])' if left else '') + re.escape(s) + \
        r'(?![A-Za-z0-9])'
    return re.search(pat, text) is not None


ALL_INS = (IN_HEALTH + IN_GENERAL + IN_LIFE + AE_GENERAL + AE_HEALTH +
           AE_TAKAFUL + AE_LIFE)
DATE_F = {'renews_on', 'start_on', 'paid_on', 'matures_on'}
MONEY_F = {'premium_minor', 'sum_insured_minor', 'claim_amount_minor',
           'principal_minor', 'maturity_amount_minor'}
META_F = {'kind', 'kind_alt', 'insurer', 'insurer_aliases', 'bank',
          'bank_aliases', 'country', 'currency', 'claim_status',
          'end_reason'}
CUR_MARK = {'INR': ['₹', 'Rs', 'INR', 'Rupees'], 'AED': ['AED', 'Dhs', 'DH'],
            'USD': ['USD', 'US$'], 'EUR': ['EUR'], 'GBP': ['£']}


def self_check(cases, name_key):
    errors = []
    for c in cases:
        e = c['expect']
        if e is None:
            continue
        ev = c['ev']
        text = f'{c["frm"]}\n{c["subject"]}\n{c["body"]}'
        low = text.lower()
        cid = c['id']
        if not any(has(low, a) for a in e[name_key + '_aliases']):
            errors.append(f'{cid}: no {name_key} alias in mail')
        for f, v in e.items():
            if f in META_F:
                continue
            if f not in ev:
                errors.append(f'{cid}: {f} labelled without evidence')
                continue
            s = ev[f]
            last = f in ('policy_last4', 'last4')
            if not has(text, s, left=not last):
                errors.append(f'{cid}: {f} evidence {s!r} not in mail')
                continue
            try:
                if f in DATE_F:
                    ok = parse_date(s) == v
                elif f in MONEY_F:
                    ok = parse_money(s) == v
                elif f == 'rate_bps':
                    ok = round(float(re.search(r'\d+\.\d+|\d+', s).group()) * 100) == v
                elif last:
                    ok = re.sub('[^A-Za-z0-9]', '', s)[-4:].upper() == v.upper()
                elif f == 'policy_kind':
                    ok = kind_of(s) == v
                else:
                    ok = True
            except ValueError as x:
                ok = False
                errors.append(f'{cid}: {f}: {x}')
            if not ok:
                errors.append(f'{cid}: {f} label {v!r} vs evidence {s!r}')
        if 'currency' in e and not any(m in text for m in
                                       CUR_MARK[e['currency']]):
            errors.append(f'{cid}: currency {e["currency"]} not marked')
        # A policy kind is labelled only where the mail names one.
        if name_key == 'insurer' and 'policy_kind' not in e:
            # Brand names ("Star Health Insurance") name no cover.
            for cat in ALL_INS:
                for nm in [cat['sender'], cat['name']] + cat['aliases']:
                    low = low.replace(nm.lower(), ' ')
            for k, v in KIND_WORDS:
                if k in ('car', 'term', 'home', 'savings', 'vehicle'):
                    continue
                if has(low, k + ' insurance') or has(low, k + ' policy'):
                    errors.append(f'{cid}: names "{k}" cover but no kind')
    return errors


def cas_check(samples):
    errors = []
    for s in samples:
        t = s['text']
        for h in s['holdings']:
            if h['isin'] not in t:
                errors.append(f'{s["id"]}: {h["isin"]} missing')
            vs = [num(h['value_minor'], g, dec=True) for g in ('in', 'none')]
            if not any(has(t, v) for v in vs):
                errors.append(f'{s["id"]}: value of {h["isin"]} missing')
        isins = re.findall(r'\bIN[A-Z0-9]{10}\b', t)
        lab = {h['isin'] for h in s['holdings']}
        debt = {d['isin'] for d in s['debts']}
        if lab != debt:
            errors.append(f'{s["id"]}: labels do not cover every debt row')
        if len(set(isins)) != len(lab) + s['equities'] + s['funds']:
            errors.append(f'{s["id"]}: isin count mismatch')
    return errors


def main():
    run(RENEWAL, 24)
    run(PAID, 24)
    run(ISSUED, 24)
    run(CLAIM, 26)
    run(ENDED, 22)
    for _ in range(45 - len(INS_NEG)):
        INS_NEG.append(ch(INS_NEG[:27]))
    for f in INS_NEG:
        f()
    run(F_OPEN, 34)
    run(F_RENEW, 16)
    run(F_MAT, 14)
    run(F_CLOSE, 8)
    run(F_NOTICE, 8)
    extra = [ch(DEP_NEG) for _ in range(35 - len(DEP_NEG))]
    for f in DEP_NEG + extra:
        f()
    gen_cas(20)

    for i, c in enumerate(INS):
        c['id'] = f'ins13_{i + 1:03d}'
    for i, c in enumerate(DEP):
        c['id'] = f'dep13_{i + 1:03d}'
    for store in (INS, DEP):
        for c in store:
            for f, v in LABEL_FIXES.get(c['id'], {}).items():
                if v is None:
                    c['expect'].pop(f, None)
                else:
                    c['expect'][f] = v
    errs = self_check(INS, 'insurer') + self_check(DEP, 'bank') + \
        cas_check(CAS)
    for x in errs:
        print('SELF-CHECK:', x)
    if errs:
        raise SystemExit(f'{len(errs)} self-check errors')

    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    meta = dict(generator='tool/gen_fresh_heldout_13.py', seed=SEED,
                note='Thirteenth fresh held-out batch. Frozen before the '
                'first run. Do not tune the readers against it. All people, '
                'numbers and holdings are made up. Labels describe only what '
                'each mail\'s own words say.')

    def dump(store):
        return [dict(id=c['id'], source=c['source'], template=c['template'],
                     country=c['country'], **{'from': c['frm']},
                     subject=c['subject'], received_at=c['received_at'],
                     tags=c['tags'], body=c['body'], expect=c['expect'])
                for c in store]

    def write(name, obj):
        with open(os.path.join(OUT, name), 'w', encoding='utf-8') as fh:
            json.dump(obj, fh, ensure_ascii=False, indent=1)
            fh.write('\n')

    write('insurance.json', dict(meta=meta, cases=dump(INS)))
    write('deposit.json', dict(meta=meta, cases=dump(DEP)))
    write('cas_labels.json', dict(meta=meta, samples=[
        {k: s[k] for k in ('id', 'depository', 'statement_date', 'equities',
                           'funds', 'tags', 'file', 'holdings')}
        for s in CAS]))
    for s in CAS:
        with open(os.path.join(OUT, s['file']), 'w', encoding='utf-8') as fh:
            fh.write(s['text'])
    write('evidence.json', {c['id']: c['ev'] for c in INS + DEP
                            if c['expect'] is not None})
    pos_i = sum(1 for c in INS if c['expect'])
    pos_d = sum(1 for c in DEP if c['expect'])
    print(f'insurance {pos_i} positives, {len(INS) - pos_i} negatives; '
          f'deposit {pos_d} positives, {len(DEP) - pos_d} negatives; '
          f'{len(CAS)} CAS statements, '
          f'{sum(len(s["holdings"]) for s in CAS)} debt holdings')


if __name__ == '__main__':
    main()
