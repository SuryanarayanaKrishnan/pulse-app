#!/usr/bin/env python3
"""Eleventh fresh held-out corpus for the wealth/insurance mail readers.

Writes test/fixtures/fresh_heldout_11/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}. Written from scratch for batch 11 without
reading the readers, their tests, any earlier held-out generator or any
earlier held-out mail text; only the label field names and enum wire values
were taken from batch 10's labels and harness.

Every person, policy number, account number, amount and holding is made up.
Labels describe only what each mail's own words say (see the label
decisions in test/accuracy/fresh_heldout_11_test.dart).

Run from the repo root:  python3 tool/gen_fresh_heldout_11.py
"""

import datetime as dt
import json
import os
import random
import re

SEED = 110261223
R = random.Random(SEED)
OUT = 'test/fixtures/fresh_heldout_11'
META = {
    'generator': 'tool/gen_fresh_heldout_11.py',
    'seed': SEED,
    'note': (
        'Eleventh fresh held-out batch. Frozen before the first run. Do not '
        'tune the readers against it. All people, numbers and holdings are '
        "made up. Labels describe only what each mail's own words say."
    ),
}

# Label errors found after the first run, applied here so the mail text
# never changes: {case id: {field: new value or None to drop}}.
LABEL_FIXES = {}

# --------------------------------------------------------------- helpers


def pick(xs):
    return R.choice(xs)


def digits(n, first_nonzero=True):
    s = ''.join(R.choice('0123456789') for _ in range(n))
    if first_nonzero and s[0] == '0':
        s = str(R.randint(1, 9)) + s[1:]
    return s


def letters(n):
    return ''.join(R.choice('ABCDEFGHJKLMNPRSTUVWXYZ') for _ in range(n))


def last4(ref):
    return re.sub('[^A-Za-z0-9]', '', ref)[-4:].upper()


def money(lo, hi, paise=True, step=1):
    """Random amount in minor units between lo and hi major units."""
    major = R.randrange(lo, hi + 1, step)
    minor = R.choice([0, 0, 0, 50, R.randint(1, 99)]) if paise else 0
    return major * 100 + minor


def _group_west(n):
    return f'{n:,}'


def _group_ind(n):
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


def num(minor, ind=False, dec=True, group=True):
    major, frac = divmod(minor, 100)
    if group:
        s = _group_ind(major) if ind else _group_west(major)
    else:
        s = str(major)
    if dec:
        s += f'.{frac:02d}'
    elif frac:
        raise ValueError('amount with paise printed without decimals')
    return s


# One currency style per mail: set before each template runs (see _styled).
STYLE = {'inr': 'Rs.', 'aed': 'AED '}


def inr(minor, style=None):
    style = style or STYLE['inr']
    dec = minor % 100 != 0 or R.random() < 0.5
    body = num(minor, ind=True, dec=dec)
    if style in ('Rs.', '₹', 'INR'):
        sep = '' if style != 'INR' else ' '
        return f'{style}{sep}{body}'
    return f'{style.strip()} {body}'


def aed(minor, style=None):
    style = style or STYLE['aed']
    dec = minor % 100 != 0 or R.random() < 0.7
    return f'{style}{num(minor, dec=dec)}'


def usd(minor):
    return f'USD {num(minor)}'


MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']


def ordinal(n):
    if 11 <= n % 100 <= 13:
        return f'{n}th'
    return f'{n}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


def fdate(d, style=None):
    style = style or pick(['dmy-', 'dmy/', 'dMonY', 'd Mon Y', 'long',
                           'DMONY', 'MonDY', 'ord'])
    if style == 'dmy-':
        return f'{d.day:02d}-{d.month:02d}-{d.year}'
    if style == 'dmy/':
        return f'{d.day:02d}/{d.month:02d}/{d.year}'
    if style == 'dot':
        return f'{d.day:02d}.{d.month:02d}.{d.year}'
    if style == 'dMonY':
        return f'{d.day:02d}-{MON[d.month - 1]}-{d.year}'
    if style == 'DMONY':
        return f'{d.day:02d}-{MON[d.month - 1].upper()}-{d.year}'
    if style == 'd Mon Y':
        return f'{d.day:02d} {MON[d.month - 1]} {d.year}'
    if style == 'dMonYY':
        return f'{d.day:02d}-{MON[d.month - 1]}-{d.year % 100:02d}'
    if style == 'long':
        return f'{d.day} {MONTH[d.month - 1]} {d.year}'
    if style == 'ord':
        return f'{ordinal(d.day)} {MONTH[d.month - 1]} {d.year}'
    if style == 'MonDY':
        return f'{MONTH[d.month - 1]} {d.day}, {d.year}'
    if style == 'iso':
        return d.isoformat()
    raise ValueError(style)


def iso(d):
    return d.isoformat()


def day(y, m, dd):
    return dt.date(y, m, dd)


def dec_day(lo=1, hi=22):
    return day(2026, 12, R.randint(lo, hi))


def ahead(base, lo, hi):
    return base + dt.timedelta(days=R.randint(lo, hi))


def back(base, lo, hi):
    return base - dt.timedelta(days=R.randint(lo, hi))


def add_years(d, n):
    try:
        return d.replace(year=d.year + n)
    except ValueError:
        return d.replace(year=d.year + n, day=28)


def add_months(d, n):
    m = d.month - 1 + n
    y = d.year + m // 12
    m = m % 12 + 1
    dd = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31,
                     30, 31, 30, 31][m - 1])
    return dt.date(y, m, dd)


def rcv(d, country):
    off = '+05:30' if country == 'IN' else '+04:00'
    return f'{iso(d)}T{R.randint(6, 22):02d}:{R.randint(0, 59):02d}:00{off}'


IN_FIRST = ['Aarav', 'Meenakshi', 'Harpreet', 'Sandeep', 'Lavanya',
            'Kunal', 'Divya', 'Rakesh', 'Shalini', 'Vivek', 'Anjali',
            'Prakash', 'Nandini', 'Tarun', 'Ishita', 'Gopal', 'Reshma',
            'Manoj', 'Pooja', 'Siddharth', 'Bhavana', 'Irfan', 'Kavya',
            'Deepak', 'Sneha', 'Arjun', 'Farah', 'Naveen', 'Tanvi', 'Joseph']
IN_LAST = ['Raghavan', 'Kulkarni', 'Sethi', 'Iyengar', 'Bhattacharya',
           'Menon', 'Chawla', 'Nair', 'Deshpande', 'Reddy', 'Pillai',
           'Saxena', 'Gill', 'Mukherjee', 'Thomas', 'Varghese', 'Rao',
           'Joshi', 'Malhotra', 'Shetty', 'Qureshi', 'Banerjee', 'Hegde']
AE_FIRST = ['Khalid', 'Mariam', 'Omar', 'Fatima', 'Rashid', 'Noura',
            'Hamdan', 'Aisha', 'Yousef', 'Latifa', 'Saeed', 'Hessa',
            'Daniel', 'Priya', 'Mohammed', 'Grace', 'Ahmed', 'Sara',
            'Imran', 'Elena', 'Faisal', 'Rania', 'Thomas', 'Leila']
AE_LAST = ['Al Marri', 'Al Suwaidi', 'Haddad', 'Al Hashemi', 'Fernandes',
           'Al Ketbi', 'Mansour', 'Pereira', 'Al Nuaimi', 'Kapoor',
           'Al Falasi', 'Rahman', 'Odhiambo', 'Al Zaabi', 'Siddiqui',
           'Novak', 'Al Shamsi', 'Abdullah', 'Kowalski', 'DSouza']


def person(country):
    if country == 'IN':
        return f'{pick(IN_FIRST)} {pick(IN_LAST)}'
    return f'{pick(AE_FIRST)} {pick(AE_LAST)}'


def first(name):
    return name.split()[0]


def honor(name):
    return name if R.random() < 0.8 else f'Dr. {name}'


def mobile_mask(country):
    if country == 'IN':
        return f'+91 9XXXXXX{digits(3, False)}'
    return f'+971 5X XXX {digits(4, False)}'


def acct_mask(n=4):
    tail = digits(n, False)
    return pick([f'XXXXXXXX{tail}', f'xxxx{tail}', f'****{tail}',
                 f'XX{tail}', f'A/c no. ending {tail}']), tail


def E(kind, insurer, aliases, **f):
    e = {'kind': kind, 'insurer': insurer, 'insurer_aliases': aliases}
    for k, v in f.items():
        if v is not None:
            e[k] = v
    return e


def D(kind, bank, aliases, **f):
    e = {'kind': kind, 'bank': bank, 'bank_aliases': aliases}
    for k, v in f.items():
        if v is not None:
            e[k] = v
    return e


INS = []
DEP = []


def ins_case(tpl, source, country, frm, subject, body, expect, tags, recv):
    INS.append({
        'template': tpl, 'source': source, 'country': country, 'from': frm,
        'subject': subject, 'body': body.strip('\n') + '\n',
        'received_at': recv, 'tags': tags, 'expect': expect,
    })


def dep_case(tpl, source, country, frm, subject, body, expect, tags, recv):
    DEP.append({
        'template': tpl, 'source': source, 'country': country, 'from': frm,
        'subject': subject, 'body': body.strip('\n') + '\n',
        'received_at': recv, 'tags': tags, 'expect': expect,
    })


INS_POS = []  # (fn, count)
INS_NEG = []
DEP_POS = []
DEP_NEG = []


def _styled(fn):
    def run():
        STYLE['inr'] = pick(['Rs.', 'Rs', 'INR', '₹', '₹ ', 'Rs. '])
        STYLE['aed'] = pick(['AED ', 'AED ', 'AED ', 'AED', 'Dhs '])
        return fn()
    run.__name__ = fn.__name__
    return run


def ip(n):
    def wrap(fn):
        INS_POS.append((_styled(fn), n))
        return fn
    return wrap


def ineg(n):
    def wrap(fn):
        INS_NEG.append((_styled(fn), n))
        return fn
    return wrap


def dpos(n):
    def wrap(fn):
        DEP_POS.append((_styled(fn), n))
        return fn
    return wrap


def dneg(n):
    def wrap(fn):
        DEP_NEG.append((_styled(fn), n))
        return fn
    return wrap


def footer_in(company, irdai=None):
    lines = [
        '',
        '-' * 60,
        f'{company}',
    ]
    if irdai:
        lines.append(f'IRDAI Regn. No. {irdai} | CIN: U{digits(5)}MH{R.randint(1998, 2012)}PLC{digits(6)}')
    lines += [
        'This is a system generated e-mail. Please do not reply to this e-mail.',
        'Insurance is the subject matter of solicitation.',
    ]
    return '\n'.join(lines)


def footer_ae(company):
    return '\n'.join([
        '',
        '_' * 50,
        f'{company}',
        'Regulated by the Central Bank of the UAE.',
        'This e-mail and any attachments are confidential and intended solely '
        'for the addressee. If you have received it in error, please delete it.',
    ])


# --------------------------------------------------------------- insurers
# key: (legal name, aliases, sender domain)
IN_HEALTH = {
    'star': ('Star Health and Allied Insurance Co. Ltd.', ['star health'],
             'starhealth.in', 'Family Health Optima Insurance Plan',
             lambda: f'P/{digits(6)}/01/2026/{digits(6, False)}'),
    'care': ('Care Health Insurance Limited', ['care health'],
             'careinsurance.com', 'Care Supreme',
             lambda: digits(8)),
    'niva': ('Niva Bupa Health Insurance Company Limited',
             ['niva bupa', 'niva'], 'nivabupa.com', 'ReAssure 2.0',
             lambda: f'30{digits(9, False)}'),
    'manipal': ('ManipalCigna Health Insurance Company Limited',
                ['manipalcigna', 'manipal cigna'], 'manipalcigna.com',
                'ProHealth Prime Advantage',
                lambda: f'PROHLR{digits(9)}'),
    'abhi': ('Aditya Birla Health Insurance Co. Limited',
             ['aditya birla health', 'aditya birla'], 'adityabirlacapital.com',
             'Activ One Maxx', lambda: f'31-26-{digits(7)}-00'),
    'hdfcergo': ('HDFC ERGO General Insurance Company Limited',
                 ['hdfc ergo'], 'hdfcergo.com', 'Optima Secure',
                 lambda: f'2856 2067 {digits(4)} {digits(4)} 000'),
}

IN_LIFE = {
    'hdfclife': ('HDFC Life Insurance Company Limited', ['hdfc life'],
                 'hdfclife.com'),
    'icicipru': ('ICICI Prudential Life Insurance Company Limited',
                 ['icici prudential', 'icici pru'], 'iciciprulife.com'),
    'maxlife': ('Axis Max Life Insurance Limited',
                ['axis max life', 'max life'], 'axismaxlife.com'),
    'tataaia': ('Tata AIA Life Insurance Company Limited', ['tata aia'],
                'tataaia.com'),
    'sbilife': ('SBI Life Insurance Company Limited', ['sbi life'],
                'sbilife.co.in'),
    'kotaklife': ('Kotak Mahindra Life Insurance Company Limited',
                  ['kotak life', 'kotak mahindra life'], 'kotaklife.com'),
    'bajajlife': ('Bajaj Allianz Life Insurance Company Limited',
                  ['bajaj allianz life', 'bajaj allianz'], 'bajajallianzlife.co.in'),
    'pnbmet': ('PNB MetLife India Insurance Company Limited',
               ['pnb metlife'], 'pnbmetlife.com'),
    'canara': ('Canara HSBC Life Insurance Company Limited',
               ['canara hsbc life', 'canara hsbc'], 'canarahsbclife.com'),
    'absli': ('Aditya Birla Sun Life Insurance Company Limited',
              ['aditya birla sun life', 'absli'], 'adityabirlacapital.com'),
    'edelweiss': ('Edelweiss Life Insurance Company Limited',
                  ['edelweiss life', 'edelweiss'], 'edelweisslife.in'),
}
LIC = ('Life Insurance Corporation of India',
       ['lic', 'life insurance corporation'])

IN_GENERAL = {
    'icicilom': ('ICICI Lombard General Insurance Company Limited',
                 ['icici lombard'], 'icicilombard.com'),
    'bajajgen': ('Bajaj Allianz General Insurance Company Limited',
                 ['bajaj allianz'], 'bajajallianz.co.in'),
    'hdfcergo': ('HDFC ERGO General Insurance Company Limited',
                 ['hdfc ergo'], 'hdfcergo.com'),
    'tataaig': ('Tata AIG General Insurance Company Limited',
                ['tata aig'], 'tataaig.com'),
    'digit': ('Go Digit General Insurance Limited',
              ['go digit', 'digit'], 'godigit.com'),
    'acko': ('ACKO General Insurance Limited', ['acko'], 'acko.com'),
    'royal': ('Royal Sundaram General Insurance Co. Limited',
              ['royal sundaram'], 'royalsundaram.in'),
    'chola': ('Cholamandalam MS General Insurance Company Limited',
              ['cholamandalam', 'chola ms'], 'cholainsurance.com'),
    'iffco': ('IFFCO-TOKIO General Insurance Company Limited',
              ['iffco tokio', 'iffco-tokio'], 'iffcotokio.co.in'),
    'sbigen': ('SBI General Insurance Company Limited', ['sbi general'],
               'sbigeneral.in'),
    'reliance': ('Reliance General Insurance Company Limited',
                 ['reliance general'], 'reliancegeneral.co.in'),
    'zuno': ('Zuno General Insurance Limited', ['zuno'], 'hizuno.com'),
    'future': ('Future Generali India Insurance Company Limited',
               ['future generali'], 'futuregenerali.in'),
}
IN_PSU = {
    'newindia': ('The New India Assurance Co. Ltd.', ['new india'],
                 'newindia.co.in'),
    'oriental': ('The Oriental Insurance Company Limited',
                 ['oriental insurance'], 'orientalinsurance.co.in'),
    'national': ('National Insurance Company Limited',
                 ['national insurance'], 'nationalinsurance.nic.co.in'),
    'united': ('United India Insurance Company Limited', ['united india'],
               'uiic.co.in'),
}
AE_INS = {
    'orient': ('Orient Insurance PJSC', ['orient insurance', 'orient'],
               'alfuttaim.com'),
    'sukoon': ('Sukoon Insurance PJSC', ['sukoon'], 'sukoon.com'),
    'gig': ('GIG Gulf', ['gig gulf', 'gig'], 'gig-gulf.com'),
    'dubaiins': ('Dubai Insurance Company PSC', ['dubai insurance'],
                 'dubins.ae'),
    'adnic': ('Abu Dhabi National Insurance Company',
              ['adnic', 'abu dhabi national insurance'], 'adnic.ae'),
    'alsagr': ('Al Sagr National Insurance Company', ['al sagr'],
               'alsagrins.ae'),
    'liva': ('Liva Insurance', ['liva'], 'livainsurance.com'),
    'daman': ('National Health Insurance Company - Daman', ['daman'],
              'damanhealth.ae'),
    'union': ('Union Insurance Company PJSC', ['union insurance'],
              'unioninsuranceuae.com'),
    'emirates': ('Emirates Insurance Company PSC', ['emirates insurance'],
                 'eminsco.com'),
    'dni': ('Dubai National Insurance & Reinsurance PSC',
            ['dubai national insurance', 'dni'], 'dnirc.com'),
    'fidelity': ('Fidelity United Insurance Company PSC', ['fidelity united'],
                 'fidelityunited.ae'),
    'alain': ('Al Ain Ahlia Insurance Company', ['al ain ahlia'],
              'alainahlia.com'),
}
AE_TAKAFUL = {
    'salama': ('Salama Islamic Arab Insurance Company', ['salama'],
               'salama.ae'),
    'emarat': ('Takaful Emarat Insurance PSC', ['takaful emarat'],
               'takafulemarat.com'),
    'aman': ('Dubai Islamic Insurance & Reinsurance Co. (AMAN)',
             ['aman', 'dubai islamic insurance'], 'aman.ae'),
    'adnt': ('Abu Dhabi National Takaful Co. PSC',
             ['abu dhabi national takaful', 'adnt'], 'takaful.ae'),
    'methaq': ('Methaq Takaful Insurance Company PSC', ['methaq'],
               'methaq.ae'),
}


def short(name):
    """Display name without the legal suffix."""
    for suf in [' Co. Ltd.', ' Co. Limited', ' Company Limited', ' Company PSC',
                ' Company PJSC', ' Limited', ' Ltd.', ' PJSC', ' PSC',
                ' Company', ' Co.']:
        if name.endswith(suf):
            return short(name[:-len(suf)])
    return name


def ins_from(display, domain, local=None):
    local = local or pick(['noreply', 'no-reply', 'customercare', 'renewals',
                           'care', 'alerts', 'service'])
    return f'{display} <{local}@{domain}>'


def reg_in():
    st = pick(['MH', 'KA', 'TN', 'DL', 'KL', 'TS', 'GJ', 'HR', 'UP', 'WB'])
    return f'{st}{R.randint(1, 50):02d}{letters(2)}{digits(4)}'


def car_in():
    return pick(['Hyundai Creta SX', 'Maruti Suzuki Baleno Zeta',
                 'Tata Nexon XZ+', 'Honda City VX', 'Kia Seltos HTX',
                 'Mahindra XUV700 AX5', 'Toyota Innova Crysta GX'])


def car_ae():
    return pick(['Toyota Corolla 2022', 'Nissan Patrol 2021',
                 'Mitsubishi Pajero 2020', 'Honda Accord 2023',
                 'Kia Sportage 2024', 'Hyundai Tucson 2023',
                 'Tesla Model 3 2024', 'Lexus ES 350 2022', 'MG ZS 2023'])


def plate_ae():
    return f"{pick(['Dubai', 'Abu Dhabi', 'Sharjah', 'Ajman'])} {pick('ABCDEFGHIJKLMNOPQRSTUVWXYZ')} {digits(5)}"


# ============================================================ renewals


@ip(3)
def ren_health_table():
    k = pick(list(IN_HEALTH))
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 18)
    due = ahead(sent, 12, 40)
    si = pick([500000, 1000000, 1500000, 2500000, 5000000]) * 100
    prem = money(14000, 46000)
    members = pick(['Self, Spouse', 'Self, Spouse, Son, Daughter',
                    'Self', 'Self, Father, Mother'])
    prem_s = inr(prem)
    if R.random() < 0.3:
        prem_s = f"Rs. {num(prem - prem % 100, ind=True, dec=False)}/-"
        prem = prem - prem % 100
    body = f"""
Dear {who},

Greetings from {name.split(' Co')[0].split(' Limited')[0]}!

Your health insurance policy is due for renewal. Please find the details below.

| Policy Number      | {pno} |
| Plan Name          | {plan} |
| Insured Member(s)  | {members} |
| Sum Insured        | {inr(si)} |
| Policy Expiry Date | {fdate(due)} |
| Renewal Premium    | {prem_s} (inclusive of GST) |

Renew on or before the expiry date to continue enjoying uninterrupted cover,
your accumulated No Claim Bonus and the waiting periods already served.

Renew Now: https://www.{dom}/renew?ref={digits(10)}

You can also pay through UPI, net banking or by calling us on 1800 {digits(3)} {digits(4)}.

Warm regards,
Renewals Team
{footer_in(name, digits(3))}
"""
    ins_case('ren_health_table', 'renewal_due', 'IN',
             ins_from(short(name), dom),
             pick([f'Renewal reminder for policy {pno}',
                   f'Your {plan} policy expires on {fdate(due, "d Mon Y")}',
                   'Your health insurance renewal is due']),
             body,
             E('renewal_due', name, al, policy_kind='health',
               renews_on=iso(due), premium_minor=prem, currency='INR',
               sum_insured_minor=si, policy_last4=last4(pno)),
             ['health', 'table', 'si_words'], rcv(sent, 'IN'))


@ip(3)
def ren_lic_sms():
    sent = dec_day(1, 20)
    due = ahead(sent, 3, 30)
    pol = digits(9)
    prem = money(2500, 36000, paise=False) + pick([0, 0, 50])
    v = R.randint(0, 2)
    if v == 0:
        body = (f"Dear Customer, Premium of Rs.{num(prem, ind=True)} under Policy "
                f"No.{pol} is due on {fdate(due, 'dmy/')}. Pay online at "
                "licindia.in or through the LIC Digital app. Please ignore if "
                "already paid. -LIC of India")
        tags = ['sms_style', 'lic']
    elif v == 1:
        body = (f"प्रिय पॉलिसीधारक, पॉलिसी सं. {pol} की प्रीमियम राशि रु.{num(prem, ind=True)} "
                f"दिनांक {fdate(due, 'dmy/')} को देय है। Dear Policyholder, premium of "
                f"Rs.{num(prem, ind=True)} for Policy {pol} falls due on "
                f"{fdate(due, 'dmy/')}. -LIC")
        tags = ['sms_style', 'lic', 'bilingual']
    else:
        body = (f"LIC: Policy {pol} - next premium Rs {num(prem, ind=True, dec=prem % 100 != 0)} due {fdate(due, 'dMonY')}. "
                "Avoid late fee, pay before grace period ends. Pay via UPI/Net "
                "Banking on LIC Pay Direct. T&C apply")
        tags = ['sms_style', 'lic', 'grace']
    ins_case('ren_lic_sms', 'renewal_due', 'IN',
             pick(['JD-LICIND', 'VM-LICIND', 'AX-LICIND-S']), '', body,
             E('renewal_due', *LIC, renews_on=iso(due), premium_minor=prem,
               currency='INR', policy_last4=pol[-4:]),
             tags, rcv(sent, 'IN'))


@ip(2)
def ren_motor_in():
    k = pick(['icicilom', 'bajajgen', 'tataaig', 'royal', 'sbigen'])
    name, al, dom = IN_GENERAL[k]
    pno = {'icicilom': lambda: f'3001/{digits(9)}/{digits(2, False)}/{digits(3, False)}',
           'bajajgen': lambda: f'OG-27-{digits(4)}-1801-{digits(8, False)}',
           'tataaig': lambda: f'{digits(10)}',
           'royal': lambda: f'VPC{digits(10)}',
           'sbigen': lambda: f'POMMPCV{digits(8)}-01'}[k]()
    who = person('IN')
    sent = dec_day(1, 20)
    exp = ahead(sent, 8, 35)
    idv = money(300000, 1100000, paise=False, step=1000)
    prem = money(7000, 26000)
    ncb = pick([20, 25, 35, 45, 50])
    car = car_in()
    reg = reg_in()
    si_line = f'IDV                       : {inr(idv)}'
    labelled_si = None
    if R.random() < 0.4:
        si_line = f'IDV / Sum Insured         : {inr(idv)}'
        labelled_si = idv
    body = f"""
Dear {who},

Your Car Insurance policy for {car} ({reg}) will expire on {fdate(exp)}.
Renew today and retain your {ncb}% No Claim Bonus.

Policy No.                : {pno}
Vehicle                   : {car}
Registration No.          : {reg}
{si_line}
Own Damage Premium        : {inr(prem * 6 // 10)}
Third Party Premium       : {inr(prem - prem * 6 // 10 - prem * 15 // 100)}
GST @18%                  : {inr(prem * 15 // 100)}
Total Renewal Premium     : {inr(prem)}

Driving without valid insurance is an offence under the Motor Vehicles Act.

Renew in 2 minutes: https://www.{dom}/motor/renewal

Regards,
Team {name.split(' General')[0]}
{footer_in(name, digits(3))}
"""
    ins_case('ren_motor_in', 'renewal_due', 'IN', ins_from(name.split(' General')[0], dom),
             pick([f'Renew your car insurance - {reg}',
                   f'Your car insurance expires on {fdate(exp, "d Mon Y")}',
                   f'Policy {pno} renewal notice']),
             body,
             E('renewal_due', name, al, policy_kind='motor',
               renews_on=iso(exp), premium_minor=prem, currency='INR',
               sum_insured_minor=labelled_si, policy_last4=last4(pno)),
             ['motor', 'premium_breakup'] + (['si_words'] if labelled_si else ['idv_bare']),
             rcv(sent, 'IN'))


@ip(3)
def ren_motor_ae():
    k = pick(['orient', 'sukoon', 'gig', 'dubaiins', 'adnic', 'alsagr', 'liva',
              'union', 'dni'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 20)
    exp = ahead(sent, 7, 30)
    pno = pick([f'P/01/MO/2025/{digits(6, False)}', f'MOT-{digits(8)}',
                f'{digits(2)}/{digits(4)}/12/2025/{digits(5)}',
                f'DXB-MC-{digits(7)}'])
    net = money(1100, 4200, paise=False, step=5)
    vat = net * 5 // 100
    total = net + vat
    val = money(35000, 190000, paise=False, step=500)
    car = car_ae()
    si_label = None
    val_line = f'Vehicle Value     : {aed(val)}'
    if R.random() < 0.5:
        val_line = f'Sum Insured       : {aed(val)}'
        si_label = val
    v = R.randint(0, 1)
    if v == 0:
        body = f"""
Dear {honor(who)},

Your Motor Comprehensive Insurance is due for renewal

We value your association with {name} and would like to remind you that
your motor insurance policy expires on {fdate(exp)}.

Policy Number     : {pno}
Vehicle           : {car}
Plate Number      : {plate_ae()}
{val_line}
Cover             : Comprehensive with agency repair
Net Premium       : {aed(net)}
VAT (5%)          : {aed(vat)}
Total Payable     : {aed(total)}

To renew, simply reply to this e-mail or pay securely online. Please ensure
your Mulkiya and Emirates ID copies are valid.

Kind regards,
Motor Renewals Team
{footer_ae(name)}
"""
    else:
        body = f"""
Dear {first(who)},

Renewal quotation for your motor policy {pno}

Your current policy will expire on {fdate(exp)}. Your renewal terms are:

Vehicle: {car}
{val_line.replace('  ', '')}
Premium: {aed(net)} + 5% VAT {aed(vat)}
Total renewal premium (incl. VAT): {aed(total)}

Benefits include roadside assistance, rent a car for 7 days and Oman cover.

Should you have any queries, call our 24x7 helpline on 800 {digits(4)}.

Best regards,
{name}
"""
    ins_case('ren_motor_ae', 'renewal_due', 'AE', ins_from(name, dom),
             pick([f'Motor insurance renewal - {pno}',
                   'Your motor insurance is expiring soon',
                   f'Renewal Notice: Policy {pno}']),
             body,
             E('renewal_due', name, al, policy_kind='motor',
               renews_on=iso(exp), premium_minor=total,
               currency='AED', sum_insured_minor=si_label,
               policy_last4=last4(pno)),
             ['uae', 'motor', 'vat_total'] + (['si_words'] if si_label else []),
             rcv(sent, 'AE'))


@ip(1)
def ren_motor_sms_ae():
    k = pick(['orient', 'union', 'alain', 'fidelity'])
    name, al, dom = AE_INS[k]
    sent = dec_day(5, 21)
    exp = ahead(sent, 5, 20)
    pno = f'P/{digits(2)}/{digits(4)}/{digits(5)}'
    total = money(900, 3500, paise=False, step=5)
    body = (f"Dear Customer, your motor policy {pno} with {short(name)} expires on "
            f"{fdate(exp, 'dmy/')}. Renew now for {aed(total, 'AED ')} incl. VAT. "
            f"Reply YES or call 800{digits(4)}.\n"
            f"عزيزي العميل، تنتهي وثيقة تأمين مركبتك رقم {pno} بتاريخ "
            f"{fdate(exp, 'dmy/')}. جدد الآن بمبلغ {num(total)} درهم شاملة الضريبة.")
    ins_case('ren_motor_sms_ae', 'renewal_due', 'AE',
             {'orient': 'AD-ORIENT', 'union': 'UNIONINS', 'alain': 'ALAINAHLIA',
              'fidelity': 'FIDELITYUTD'}[k], '', body,
             E('renewal_due', name, al, policy_kind='motor', renews_on=iso(exp),
               premium_minor=total, currency='AED', policy_last4=last4(pno)),
             ['uae', 'motor', 'sms_style', 'bilingual'], rcv(sent, 'AE'))


@ip(2)
def ren_takaful_motor():
    k = pick(list(AE_TAKAFUL))
    name, al, dom = AE_TAKAFUL[k]
    who = person('AE')
    sent = dec_day(1, 20)
    exp = ahead(sent, 10, 35)
    cert = pick([f'MT-{digits(2)}-{digits(6)}', f'TKM/{digits(7)}/2025',
                 f'{digits(3)}-MOT-{digits(6)}'])
    contrib = money(1200, 3900)
    body = f"""
Assalamu Alaikum {honor(who)},

This is a gentle reminder that your Motor Takaful certificate {cert} is due
for renewal on {fdate(exp)}.

Your renewal takaful contribution is {aed(contrib)} (inclusive of VAT), covering
your {car_ae()} on a comprehensive basis with agency repairs.

Under the Wakala model, any surplus in the participants' fund may be
distributed to eligible participants as declared by the Shari'a Supervisory Board.

To renew, log in to the customer portal or visit any of our branches.

Jazakum Allahu khairan,
Customer Care
{footer_ae(name)}
"""
    ins_case('ren_takaful_motor', 'renewal_due', 'AE', ins_from(short(name), dom),
             pick(['Motor Takaful renewal reminder', f'Renewal due: certificate {cert}']),
             body,
             E('renewal_due', name, al, policy_kind='motor', renews_on=iso(exp),
               premium_minor=contrib, currency='AED', policy_last4=last4(cert)),
             ['uae', 'motor', 'takaful'], rcv(sent, 'AE'))


@ip(2)
def ren_term_grace():
    k = pick(['hdfclife', 'icicipru', 'tataaia', 'maxlife', 'pnbmet', 'edelweiss'])
    name, al, dom = IN_LIFE[k]
    plan = {'hdfclife': 'HDFC Life Click 2 Protect Supreme',
            'icicipru': 'ICICI Pru iProtect Smart Plus',
            'tataaia': 'Tata AIA Sampoorna Raksha Promise',
            'maxlife': 'Axis Max Life Smart Term Plan Plus',
            'pnbmet': 'PNB MetLife Mera Term Plan Plus',
            'edelweiss': 'Edelweiss Life Zindagi Protect Plus'}[k]
    who = person('IN')
    sent = dec_day(1, 20)
    due = ahead(sent, -6, 20)
    grace_end = due + dt.timedelta(days=30)
    pol = pick([digits(8), f'C{digits(9)}', f'{digits(3)}{letters(1)}{digits(6)}'])
    prem = money(9000, 42000)
    sa = pick([5000000, 10000000, 15000000, 20000000]) * 100
    sa_words = {500000000: 'Rs. 50 Lakh', 1000000000: 'Rs. 1 Crore',
                1500000000: 'Rs. 1.5 Crore', 2000000000: 'Rs. 2 Crore'}[sa]
    print_sa = R.random() < 0.5
    body = f"""
Dear {honor(who)},

Your term insurance premium is due

Policy Number        : {pol}
Plan                 : {plan}
Mode of Payment      : Annual
Premium Due Date     : {fdate(due)}
Grace Period Up To   : {fdate(grace_end)}
Premium Amount       : {inr(prem)}
{"Sum Assured          : " + sa_words if print_sa else ""}

Pay your premium before the end of the grace period to keep your family's
protection active. If the premium is not paid within the grace period the
policy will lapse and the risk cover will cease.

Pay now: https://www.{dom}/pay-premium

Thank you for choosing {short(name)}.
{footer_in(name, digits(3))}
"""
    ins_case('ren_term_grace', 'renewal_due', 'IN', ins_from(short(name), dom),
             pick([f'Premium due for your term plan - Policy {pol}',
                   'Reminder: premium due for your term insurance',
                   f'Policy No. {pol} | Premium due reminder']),
             body,
             E('renewal_due', name, al, policy_kind='life_term',
               renews_on=iso(due), premium_minor=prem, currency='INR',
               sum_insured_minor=sa if print_sa else None, policy_last4=last4(pol)),
             ['life', 'term', 'grace'] + (['si_words'] if print_sa else []),
             rcv(sent, 'IN'))


@ip(2)
def ren_savings_nach():
    k = pick(['maxlife', 'bajajlife', 'kotaklife', 'absli', 'canara', 'sbilife'])
    name, al, dom = IN_LIFE[k]
    who = person('IN')
    sent = dec_day(1, 18)
    deb = ahead(sent, 4, 25)
    pol = digits(pick([8, 9, 10]))
    prem = pick([2500000, 5000000, 10000000, 15000000, 6000000, 3600000]) + pick([0, 0, 12500])
    bank = pick(['HDFC Bank', 'ICICI Bank', 'State Bank of India', 'Axis Bank', 'Kotak Mahindra Bank'])
    acct, _ = acct_mask()
    plan_word = pick(['savings plan', 'endowment plan'])
    body = f"""
Dear {who},

Advance intimation of premium debit

This is to inform you that the renewal premium for your {plan_word}, policy
number {pol}, will be collected through NACH auto-debit as per the mandate
registered with us.

Premium amount  : {inr(prem)}
Debit date      : {fdate(deb)}
Bank account    : {bank} {acct}

Please keep sufficient balance in your account on the debit date to avoid
mandate return charges levied by your bank.

Warm regards,
{short(name)}
{footer_in(name, digits(3))}
"""
    ins_case('ren_savings_nach', 'renewal_due', 'IN', ins_from(short(name), dom),
             pick([f'Premium debit intimation - Policy {pol}',
                   'Advance intimation: renewal premium auto-debit']),
             body,
             E('renewal_due', name, al, policy_kind='life_savings',
               renews_on=iso(deb), premium_minor=prem, currency='INR',
               policy_last4=last4(pol)),
             ['life', 'savings', 'auto_debit'], rcv(sent, 'IN'))


@ip(1)
def ren_fwd_health():
    k = pick(['niva', 'care', 'star'])
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    fwd = person('IN')
    who = person('IN')
    sent = dec_day(3, 21)
    orig = back(sent, 1, 4)
    due = ahead(sent, 10, 30)
    lacs = pick([5, 10, 15, 25])
    prem = money(12000, 39000, paise=False)
    body = f"""
Pls check and renew this, the link is below. I'll transfer you my half.

---------- Forwarded message ---------
From: {short(name)} <renewals@{dom}>
Date: {fdate(orig, 'd Mon Y')}
Subject: Renewal due for Policy No. {pno}
To: {fwd.lower().replace(' ', '.')}@gmail.com

Dear {fwd},

Your {plan} health insurance policy is up for renewal.

Policy No: {pno}
Sum Insured: {lacs} Lacs
Renewal Premium: Rs. {num(prem, ind=True, dec=False)}
Due Date: {fdate(due, 'dmy/')}

Thank you,
{short(name)}
"""
    ins_case('ren_fwd_health', 'renewal_due', 'IN',
             f'{fwd} <{fwd.lower().replace(" ", ".")}@gmail.com>',
             f'Fwd: Renewal due for Policy No. {pno}', body,
             E('renewal_due', name, al, policy_kind='health', renews_on=iso(due),
               premium_minor=prem, currency='INR',
               sum_insured_minor=lacs * 100000 * 100, policy_last4=last4(pno)),
             ['health', 'forward', 'si_words'], rcv(sent, 'IN'))


@ip(2)
def ren_broker_compare():
    broker, bdom = pick([('Policybazaar', 'policybazaar.com'),
                         ('InsuranceDekho', 'insurancedekho.com'),
                         ('Turtlemint', 'turtlemint.com')])
    k = pick(['hdfcergo', 'niva', 'care', 'star', 'manipal'])
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 20)
    exp = ahead(sent, 10, 30)
    prem = money(15000, 42000, paise=False)
    others = [x for x in IN_HEALTH if x != k]
    R.shuffle(others)
    alt = '\n'.join(f'  {short(IN_HEALTH[o][0])} {IN_HEALTH[o][3]}: Rs {num(money(13000, 45000, paise=False), ind=True, dec=False)}'
                    for o in others[:3])
    body = f"""
Hi {first(who)},

Your health insurance policy bought through {broker} is expiring on {fdate(exp)}.

Current insurer : {short(name)}
Plan            : {plan}
Policy number   : {pno}
Renewal premium with your current insurer: Rs {num(prem, ind=True, dec=False)}

Thinking of switching? Here is what similar cover costs elsewhere:
{alt}

Switching keeps your waiting period credit under IRDAI portability rules.

Renew with {short(name)} | Compare plans

Your relationship manager,
{person('IN')}
{broker} Insurance Brokers Pvt. Ltd. | IRDAI Broker Licence No. {digits(3)}
"""
    ins_case('ren_broker_compare', 'renewal_due', 'IN',
             f'{broker} <renewals@{bdom}>',
             pick([f'Your health insurance expires on {fdate(exp, "d Mon Y")}',
                   'Time to renew your health insurance']),
             body,
             E('renewal_due', name, al, policy_kind='health', renews_on=iso(exp),
               premium_minor=prem, currency='INR', policy_last4=last4(pno)),
             ['health', 'broker', 'other_insurers_listed'], rcv(sent, 'IN'))


@ip(2)
def ren_ae_health():
    k = pick(['daman', 'sukoon', 'gig', 'adnic'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 20)
    ren = ahead(sent, 10, 45)
    pno = pick([f'{digits(1)}-{digits(1)}-{digits(2)}-{digits(8)}', f'HLT/{digits(6)}/2026',
                f'IND-MED-{digits(7)}'])
    prem = money(3200, 14500)
    via_broker = R.random() < 0.5
    plan = pick(['Enhanced Silver', 'Premier', 'Essential Plus', 'Gold Regional'])
    if via_broker:
        broker, bdom = pick([('InsuranceMarket.ae', 'insurancemarket.ae'),
                             ('Yallacompare', 'yallacompare.com'),
                             ('Policybazaar.ae', 'policybazaar.ae')])
        frm = f'{broker} <care@{bdom}>'
        body = f"""
Hi {first(who)},

Your medical insurance with {short(name)} renews on {fdate(ren)}.

Plan: {plan}
Policy no.: {pno}
Members: 2 adults
Renewal premium: {aed(prem)} (incl. VAT)

Reply to this mail to renew as is, or tell us if you want us to look at other
options. Note that the Dubai Health Authority requires continuous cover for
residence visa holders.

Cheers,
{person('AE')}
Customer Success, {broker}
"""
        tags = ['uae', 'health', 'broker']
    else:
        frm = ins_from(short(name), dom)
        body = f"""
Dear {honor(who)},

تجديد وثيقة التأمين الصحي | Renewal of your health insurance

Your individual health insurance policy {pno} ({plan}) will be renewed on
{fdate(ren)}. The renewal premium is {aed(prem)} including 5% VAT.

If you wish to change your plan or add dependants, please contact us before
the renewal date.

مع أطيب التحيات
Best regards,
{short(name)}
{footer_ae(name)}
"""
        tags = ['uae', 'health', 'bilingual']
    ins_case('ren_ae_health', 'renewal_due', 'AE', frm,
             pick(['Your medical insurance renewal', f'Health insurance renewal - {pno}',
                   'Renewal of your health insurance policy']),
             body,
             E('renewal_due', name, al, policy_kind='health', renews_on=iso(ren),
               premium_minor=prem, currency='AED', policy_last4=last4(pno)),
             tags, rcv(sent, 'AE'))


@ip(1)
def ren_twowheeler_sms():
    k = pick(['digit', 'acko', 'bajajgen'])
    name, al, dom = IN_GENERAL[k]
    sent = dec_day(5, 21)
    exp = ahead(sent, 3, 15)
    pno = f'D{digits(9)}' if k == 'digit' else f'{digits(12)}'
    prem = money(800, 2600, paise=False)
    word = pick(['two wheeler insurance', 'bike insurance'])
    body = (f"{ {'digit': 'Digit', 'acko': 'ACKO', 'bajajgen': 'Bajaj Allianz'}[k]}: Your {word} policy {pno} for "
            f"{reg_in()} expires on {fdate(exp, 'dMonY')}. Renew at Rs.{num(prem, ind=True, dec=False)} "
            f"in 1 min: https://{dom}/r/{letters(5).lower()}")
    ins_case('ren_twowheeler_sms', 'renewal_due', 'IN',
             {'digit': 'VK-GODIGT', 'acko': 'AX-ACKOIN', 'bajajgen': 'JM-BAJAJA'}[k], '', body,
             E('renewal_due', name, al, policy_kind='motor', renews_on=iso(exp),
               premium_minor=prem, currency='INR', policy_last4=last4(pno)),
             ['motor', 'sms_style', 'two_wheeler'], rcv(sent, 'IN'))


@ip(1)
def ren_travel_annual():
    k = pick(['tataaig', 'icicilom', 'bajajgen'])
    name, al, dom = IN_GENERAL[k]
    who = person('IN')
    sent = dec_day(1, 20)
    exp = ahead(sent, 12, 35)
    pno = f'{digits(4)}/{digits(6)}/00/000' if k != 'bajajgen' else f'OG-27-{digits(4)}-9910-{digits(8)}'
    prem = money(4500, 12500)
    body = f"""
Dear {who},

Your annual multi-trip travel insurance policy {pno} expires on {fdate(exp)}.

Renewal premium: {inr(prem)} (incl. GST)
Coverage: Worldwide excluding USA/Canada, 45 days per trip
Medical expenses: USD 250,000

Renew now so your next trip is protected from day one.

Regards,
{short(name)}
"""
    ins_case('ren_travel_annual', 'renewal_due', 'IN', ins_from(short(name), dom),
             'Renew your annual travel insurance', body,
             E('renewal_due', name, al, policy_kind='travel', renews_on=iso(exp),
               premium_minor=prem, currency='INR', policy_last4=last4(pno)),
             ['travel', 'two_currencies'], rcv(sent, 'IN'))


@ip(1)
def ren_home_ae():
    k = pick(['gig', 'orient', 'emirates', 'dubaiins'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 20)
    ren = ahead(sent, 12, 35)
    pno = f'HC-{digits(7)}'
    prem = money(380, 1400)
    si = money(60000, 350000, paise=False, step=5000)
    body = f"""
Dear {first(who)},

Your Home Contents Insurance renews soon

Policy number: {pno}
Property: Apartment {R.randint(101, 2409)}, {pick(['Jumeirah Village Circle', 'Dubai Marina', 'Al Barsha', 'Al Reem Island', 'Mirdif'])}
Sum insured (contents): {aed(si)}
Renewal date: {fdate(ren)}
Renewal premium: {aed(prem)} inclusive of VAT

Your policy will auto renew on the card ending {digits(4, False)} unless you tell us otherwise.

Thank you,
{short(name)} Home Insurance
"""
    ins_case('ren_home_ae', 'renewal_due', 'AE', ins_from(short(name), dom),
             'Your home insurance renewal', body,
             E('renewal_due', name, al, policy_kind='home', renews_on=iso(ren),
               premium_minor=prem, currency='AED', sum_insured_minor=si,
               policy_last4=last4(pno)),
             ['uae', 'home', 'si_words', 'auto_renew'], rcv(sent, 'AE'))


@ip(2)
def ren_lapse_revival():
    k = pick(['kotaklife', 'hdfclife', 'bajajlife', 'absli', 'sbilife'])
    name, al, dom = IN_LIFE[k]
    who = person('IN')
    sent = dec_day(1, 20)
    lapsed_due = back(sent, 70, 160)
    pol = digits(8)
    kind_word = pick(['term plan', 'savings plan', None])
    pk = {'term plan': 'life_term', 'savings plan': 'life_savings', None: None}[kind_word]
    body = f"""
Dear {honor(who)},

Your policy {pol} has lapsed

We regret to inform you that your {kind_word or 'policy'} has lapsed as the premium due on
{fdate(lapsed_due)} was not received within the grace period. Your life cover is
no longer active.

Good news: you can revive your policy within 5 years from the date of the first
unpaid premium by paying the outstanding premiums with interest. A declaration
of good health may be required.

Outstanding premium(s): 1
Revival interest rate: 9.5% p.a.

Revive now: https://www.{dom}/revival

Regards,
Customer Service Team
{short(name)}
"""
    ins_case('ren_lapse_revival', 'renewal_due', 'IN', ins_from(short(name), dom),
             pick([f'Policy {pol}: revive your lapsed policy', 'Your policy has lapsed - revive now']),
             body,
             E('renewal_due', name, al, policy_kind=pk, policy_last4=last4(pol),
               kind_alt='policy_ended'),
             ['life', 'lapse_revival'], rcv(sent, 'IN'))


@ip(2)
def ren_psu_letter():
    k = pick(list(IN_PSU))
    name, al, dom = IN_PSU[k]
    who = person('IN')
    sent = dec_day(1, 20)
    exp = ahead(sent, 10, 40)
    office = f'{digits(6)}'
    pno = f'{office}{digits(2)}{digits(2)}{R.choice(["34", "48", "28"])}{digits(8, False)}'
    prem = money(9000, 32000, paise=False)
    si = pick([300000, 500000, 800000, 1000000]) * 100
    body = f"""
Divisional Office No. {digits(2)}, {pick(['Pune', 'Chennai', 'Kochi', 'Lucknow', 'Bhopal', 'Coimbatore'])}

Ref: DO/{digits(3)}/MED/REN/2026-27
Date: {fdate(sent, 'dmy-')}

To,
{who}
{R.randint(1, 99)}, {pick(['Shanti Nagar', 'MG Road', 'Lake View Colony', 'Sector 21'])}

Sub: Renewal of your Mediclaim (health insurance) Policy No. {pno}

Dear Sir/Madam,

We thank you for insuring with us. We wish to inform you that the above policy
will expire at midnight on {fdate(exp, 'dmy-')}. You are requested to renew the policy on
or before the due date to avail continuity benefits.

Sum Insured      : Rs. {num(si, ind=True, dec=False)}/-
Renewal Premium  : Rs. {num(prem, ind=True, dec=False)}/- (including GST)

The premium may be remitted online through our portal or at the nearest branch.
Please note that there is no grace period for renewal of health insurance
beyond 30 days and coverage will not be available during the break period.

Yours faithfully,

Senior Divisional Manager
{name}
"""
    ins_case('ren_psu_letter', 'renewal_due', 'IN',
             f'{short(name)} <do{digits(6)}@{dom}>',
             f'Renewal Notice - Policy No. {pno}', body,
             E('renewal_due', name, al, policy_kind='health', renews_on=iso(exp),
               premium_minor=prem, currency='INR', sum_insured_minor=si,
               policy_last4=last4(pno)),
             ['health', 'psu', 'formal_letter', 'si_words'], rcv(sent, 'IN'))


@ip(1)
def ren_usd_life():
    name, al, dom = pick([('Zurich International Life Limited',
                           ['zurich international life', 'zurich international'],
                           'zurich.ae'),
                          ('Friends Provident International Limited',
                           ['friends provident international', 'friends provident'],
                           'fpinternational.com')])
    who = person('AE')
    sent = dec_day(1, 20)
    due = ahead(sent, 5, 30)
    pol = f'{letters(2)}{digits(7)}'
    prem = money(800, 4200)
    body = f"""
Dear {honor(who)},

Premium reminder - term life insurance

Policy number: {pol}
Premium due: {usd(prem)}
Due date: {fdate(due)}
Payment method: Credit card on file

If your card details have changed, please update them through your adviser or
the online portal before the due date so your cover continues without interruption.

Yours sincerely,
Policy Administration
{name}
Dubai International Financial Centre
"""
    ins_case('ren_usd_life', 'renewal_due', 'AE', ins_from(short(name), dom),
             f'Premium reminder for policy {pol}', body,
             E('renewal_due', name, al, policy_kind='life_term', renews_on=iso(due),
               premium_minor=prem, currency='USD', policy_last4=last4(pol)),
             ['uae', 'life', 'term', 'usd'], rcv(sent, 'AE'))


# ============================================================ issued


@ip(2)
def iss_motor_in():
    k = pick(['hdfcergo', 'icicilom', 'iffco', 'chola', 'reliance', 'future'])
    name, al, dom = IN_GENERAL[k]
    who = person('IN')
    sent = dec_day(1, 21)
    start = ahead(sent, 0, 6)
    end = add_years(start, 1) - dt.timedelta(days=1)
    pno = pick([f'{digits(4)} {digits(4)} {digits(4)} {digits(4)} 000',
                f'{digits(10)}', f'2{digits(3)}/{digits(8)}/{digits(5)}/000'])
    prem = money(6500, 28000)
    car = car_in()
    word = pick(['car insurance', 'Private Car Package Policy'])
    body = f"""
Dear {who},

Thank you for choosing {short(name)}. We have received your premium and your
{word} has been issued. The policy schedule is attached (Policy_{last4(pno)}.pdf).

Policy Number   : {pno}
Vehicle         : {car}, {reg_in()}
Period of Cover : {fdate(start, 'dmy/')} 00:00 hrs to {fdate(end, 'dmy/')} midnight
Total Premium   : {inr(prem)} (incl. GST)

Download our app to report a claim, get roadside assistance or track cashless garages.

Drive safe,
{short(name)}
{footer_in(name, digits(3))}
"""
    pk = 'motor' if word == 'car insurance' else None
    ins_case('iss_motor_in', 'policy_issued', 'IN', ins_from(short(name), dom),
             pick([f'Your policy {pno} is issued', 'Policy issued: your car is insured',
                   'Welcome! Your motor policy documents']),
             body,
             E('policy_issued', name, al, policy_kind=pk, start_on=iso(start),
               premium_minor=prem, currency='INR', policy_last4=last4(pno),
               kind_alt='premium_paid'),
             ['motor', 'period', 'attachment_name'], rcv(sent, 'IN'))


@ip(2)
def iss_health_welcome():
    k = pick(list(IN_HEALTH))
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 21)
    start = ahead(sent, 0, 3)
    si = pick([500000, 1000000, 2000000, 2500000]) * 100
    prem = money(11000, 52000)
    body = f"""
Dear {who},

Welcome to the {short(name)} family!

Your health insurance policy is now active. Here are your policy details:

Policy No.            {pno}
Plan                  {plan}
Policy Start Date     {fdate(start)}
Sum Insured           {inr(si)}
Premium Paid          {inr(prem)}
Members Covered       {pick(['2 Adults', '2 Adults + 1 Child', '1 Adult'])}

Your e-health cards and policy wording are attached. Keep your policy number
handy for cashless treatment at any of our 14,000+ network hospitals.

Initial waiting period: 30 days (except accidents)
Pre-existing diseases: covered after 36 months

Stay healthy,
{short(name)}
"""
    ins_case('iss_health_welcome', 'policy_issued', 'IN', ins_from(short(name), dom, 'welcome'),
             pick([f'Welcome to {short(name)} - Policy {pno}',
                   'Your health insurance policy is active']),
             body,
             E('policy_issued', name, al, policy_kind='health', start_on=iso(start),
               premium_minor=prem, currency='INR', sum_insured_minor=si,
               policy_last4=last4(pno), kind_alt='premium_paid'),
             ['health', 'welcome', 'si_words'], rcv(sent, 'IN'))


@ip(2)
def iss_motor_ae_bilingual():
    k = pick(['dubaiins', 'adnic', 'alsagr', 'emirates', 'alain', 'fidelity'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 21)
    start = ahead(sent, 0, 2)
    end = add_years(start, 1) - dt.timedelta(days=1)
    pno = pick([f'MCP/{digits(6)}/2026', f'{digits(2)}-{digits(2)}-{digits(6)}-26',
                f'MV{digits(9)}'])
    total = money(1300, 4800)
    body = f"""
عزيزنا العميل / Dear Valued Customer,

تم إصدار وثيقة تأمين المركبة الخاصة بكم
Your motor insurance policy has been issued.

رقم الوثيقة / Policy No.: {pno}
اسم المؤمن له / Insured: {who}
المركبة / Vehicle: {car_ae()}
فترة التأمين / Period of Insurance: From {fdate(start, 'dmy/')} To {fdate(end, 'dmy/')}
إجمالي القسط شامل ضريبة القيمة المضافة / Total Premium incl. VAT: {aed(total)}

Please find your policy schedule and tax invoice attached. Your policy has
been linked to the RTA system electronically.

شكراً لاختياركم {short(name)}
Thank you for choosing {short(name)}.
"""
    ins_case('iss_motor_ae_bilingual', 'policy_issued', 'AE', ins_from(short(name), dom),
             f'Policy Issued - {pno} | تم إصدار الوثيقة', body,
             E('policy_issued', name, al, policy_kind='motor', start_on=iso(start),
               premium_minor=total, currency='AED', policy_last4=last4(pno)),
             ['uae', 'motor', 'bilingual', 'period', 'vat_total'], rcv(sent, 'AE'))


@ip(1)
def iss_employer_group_ae():
    k = pick(['daman', 'sukoon', 'gig'])
    name, al, dom = AE_INS[k]
    company = pick(['Falcon Ridge Logistics LLC', 'Bluewave Hospitality FZ-LLC',
                    'Crescent Data Systems DMCC', 'Sandstone Engineering LLC'])
    cdom = company.split()[0].lower() + '.ae'
    hr = person('AE')
    sent = dec_day(1, 20)
    start = day(2027, 1, 1)
    pno = f'GRP-{digits(6)}-{R.randint(1, 9)}'
    tpa = pick(['NAS', 'Nextcare', 'MedNet'])
    body = f"""
Dear Team,

Medical insurance for 2027

We are pleased to share that the company's group health insurance has been
placed with {short(name)} for the coming policy year. Cover starts on
{fdate(start)} for all employees and registered dependants.

Insurer: {name}
Group policy number: {pno}
TPA: {tpa}
Network: {pick(['Comprehensive', 'General Plus', 'Restricted Plus'])}
Annual limit: AED 1,000,000 per member

New member cards will be available in the {tpa} app from 1 January. Please do
not use your old cards after 31 December.

For questions, reach out to the HR team.

Regards,
{hr}
People & Culture, {company}
"""
    ins_case('iss_employer_group_ae', 'policy_issued', 'AE', f'{hr} <hr@{cdom}>',
             'Group medical insurance 2027 - new insurer and cards', body,
             E('policy_issued', name, al, policy_kind='health', start_on=iso(start),
               policy_last4=last4(pno)),
             ['uae', 'health', 'group_health', 'employer', 'work'], rcv(sent, 'AE'))


@ip(1)
def iss_employer_gmc_in():
    k = pick(['icicilom', 'hdfcergo', 'tataaig', 'future'])
    name, al, dom = IN_GENERAL[k]
    company = pick(['Nimbus Softworks Pvt Ltd', 'Riverbend Analytics LLP',
                    'Kestrel Pharma Ltd', 'Orbitline Technologies Pvt Ltd'])
    cdom = company.split()[0].lower() + '.in'
    hr = person('IN')
    sent = dec_day(1, 20)
    start = day(2027, 1, 1)
    pno = f'4016/{digits(8)}/00/000'
    si = pick([300000, 500000, 700000]) * 100
    body = f"""
Hi all,

Group Mediclaim Policy renewed for 2027

Our group health insurance (GMC) has been renewed with {short(name)}.

Policy number: {pno}
Policy period: {fdate(start)} to 31 December 2027
Sum insured: Rs. {num(si, ind=True, dec=False)} family floater (employee, spouse, 2 children)
Parental cover: optional, at employee cost, enrolment window closes 10 January

E-cards will be shared by the TPA (Medi Assist) next week. Please check the
details of your dependants on the HRMS portal.

Thanks,
{hr}
HR Operations | {company}
"""
    ins_case('iss_employer_gmc_in', 'policy_issued', 'IN', f'{hr} <hr.ops@{cdom}>',
             'GMC renewal 2027 - group health insurance details', body,
             E('policy_issued', name, al, policy_kind='health', start_on=iso(start),
               sum_insured_minor=si, currency='INR', policy_last4=last4(pno)),
             ['health', 'group_health', 'employer', 'work', 'si_words'], rcv(sent, 'IN'))


@ip(2)
def iss_term_policy():
    k = pick(['tataaia', 'hdfclife', 'icicipru', 'maxlife', 'canara'])
    name, al, dom = IN_LIFE[k]
    who = person('IN')
    sent = dec_day(1, 21)
    comm = back(sent, 0, 6)
    next_due = add_years(comm, 1)
    pol = pick([f'U{digits(9)}', digits(8), f'{digits(2)}{letters(1)}{digits(7)}'])
    sa = pick([5000000, 7500000, 10000000, 20000000]) * 100
    prem = money(9000, 38000)
    show_next = R.random() < 0.6
    body = f"""
Dear {honor(who)},

Congratulations! Your term insurance policy has been issued.

Policy Number            : {pol}
Life Assured             : {who}
Date of Commencement     : {fdate(comm)}
Sum Assured              : {inr(sa)}
Policy Term              : {pick([30, 35, 40])} years
Annual Premium           : {inr(prem)} (incl. GST)
{"Next Premium Due Date    : " + fdate(next_due) if show_next else "Premium Payment Term     : Regular pay"}

Your policy document is attached and is also available in your e-insurance
account. You have a free look period of 30 days from the date of receipt of the
policy document to review the terms and conditions.

Sincerely,
{short(name)}
{footer_in(name, digits(3))}
"""
    ins_case('iss_term_policy', 'policy_issued', 'IN', ins_from(short(name), dom),
             pick([f'Policy issued: {pol}', 'Your term insurance policy document',
                   'Welcome aboard - your policy is issued']),
             body,
             E('policy_issued', name, al, policy_kind='life_term', start_on=iso(comm),
               renews_on=iso(next_due) if show_next else None,
               premium_minor=prem, currency='INR', sum_insured_minor=sa,
               policy_last4=last4(pol)),
             ['life', 'term', 'si_words'] + (['next_due'] if show_next else []),
             rcv(sent, 'IN'))


@ip(1)
def iss_travel_ae():
    k = pick(['gig', 'orient', 'sukoon', 'liva'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 18)
    go = ahead(sent, 2, 12)
    ret = go + dt.timedelta(days=R.randint(5, 16))
    pno = f'TRV{digits(8)}'
    prem = money(45, 260)
    body = f"""
Hello {first(who)},

Your travel insurance is confirmed. Have a great trip!

Policy number: {pno}
Destination: {pick(['Schengen', 'Worldwide excl. USA', 'Asia', 'United Kingdom'])}
Travel dates: {fdate(go, 'd Mon Y')} to {fdate(ret, 'd Mon Y')}
Travellers: {R.randint(1, 4)}
Amount paid: {aed(prem)}

Keep this e-mail and the attached certificate with you while travelling. For
medical emergencies abroad call the assistance number on your certificate.

{short(name)} Travel
"""
    ins_case('iss_travel_ae', 'policy_issued', 'AE', ins_from(short(name), dom),
             'Your travel insurance certificate', body,
             E('policy_issued', name, al, policy_kind='travel', start_on=iso(go),
               premium_minor=prem, currency='AED', policy_last4=last4(pno),
               kind_alt='premium_paid'),
             ['uae', 'travel', 'period'], rcv(sent, 'AE'))


@ip(2)
def iss_renewed_schedule():
    k = pick(list(IN_HEALTH))
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 21)
    start = ahead(sent, 1, 20)
    end = add_years(start, 1) - dt.timedelta(days=1)
    prem = money(13000, 48000)
    si = pick([500000, 1000000, 1500000]) * 100
    bonus = si // 10
    body = f"""
Dear {who},

Thank you for renewing your health insurance policy with us. Your renewed
policy schedule is attached.

Policy No.          : {pno}
Policy Period       : {fdate(start, 'dMonY')} to {fdate(end, 'dMonY')}
Base Sum Insured    : {inr(si)}
Cumulative Bonus    : {inr(bonus)}
Premium (incl. GST) : {inr(prem)}

Tax benefit: the premium is eligible for deduction under Section 80D of the
Income Tax Act, subject to limits.

Regards,
{short(name)}
"""
    ins_case('iss_renewed_schedule', 'policy_issued', 'IN', ins_from(short(name), dom),
             pick([f'Renewed policy schedule - {pno}', 'Your policy has been renewed']),
             body,
             E('policy_issued', name, al, policy_kind='health', start_on=iso(start),
               premium_minor=prem, currency='INR', policy_last4=last4(pno),
               kind_alt='premium_paid'),
             ['health', 'renewed', 'period', 'base_si'], rcv(sent, 'IN'))


@ip(1)
def iss_savings_policy():
    name, al, dom = IN_LIFE[pick(['pnbmet', 'bajajlife', 'absli'])]
    who = person('IN')
    sent = dec_day(1, 21)
    comm = back(sent, 0, 5)
    pol = digits(8)
    prem = pick([5000000, 10000000, 7500000, 12000000]) + pick([0, 0, 22500])
    sa = prem * 11
    body = f"""
Dear {who},

Your policy is issued - Guaranteed Income Savings Plan

Policy number: {pol}
Commencement date: {fdate(comm)}
Annualised premium: {inr(prem)}
Sum assured on death: {inr(sa)}
Premium payment term: 10 years | Policy term: 20 years

This savings plan gives you a guaranteed income from the end of year 11. The
benefit illustration is attached.

Regards,
{short(name)}
"""
    ins_case('iss_savings_policy', 'policy_issued', 'IN', ins_from(short(name), dom),
             f'Welcome kit for policy {pol}', body,
             E('policy_issued', name, al, policy_kind='life_savings', start_on=iso(comm),
               premium_minor=prem, currency='INR', sum_insured_minor=sa,
               policy_last4=last4(pol)),
             ['life', 'savings', 'si_words'], rcv(sent, 'IN'))


@ip(1)
def iss_home_in():
    k = pick(['bajajgen', 'hdfcergo', 'sbigen'])
    name, al, dom = IN_GENERAL[k]
    who = person('IN')
    sent = dec_day(1, 21)
    start = ahead(sent, 0, 3)
    pno = f'OG-27-{digits(4)}-4001-{digits(8)}' if k == 'bajajgen' else f'HH{digits(10)}'
    prem = money(1800, 9500)
    si = money(1500000, 9000000, paise=False, step=100000)
    body = f"""
Dear {who},

Your home insurance policy has been issued.

Policy number: {pno}
Risk location: Flat {R.randint(101, 1504)}, {pick(['Prestige Shantiniketan', 'Lodha Amara', 'Sobha City', 'DLF Garden City'])}
Structure sum insured: {inr(si)}
Policy start date: {fdate(start)}
Premium: {inr(prem)}

The policy covers fire, burglary, natural calamities and accidental damage to
the building structure.

{short(name)}
"""
    ins_case('iss_home_in', 'policy_issued', 'IN', ins_from(short(name), dom),
             'Home insurance policy issued', body,
             E('policy_issued', name, al, policy_kind='home', start_on=iso(start),
               premium_minor=prem, currency='INR', sum_insured_minor=si,
               policy_last4=last4(pno)),
             ['home', 'si_words'], rcv(sent, 'IN'))


@ip(1)
def iss_takaful_motor():
    name, al, dom = AE_TAKAFUL[pick(['salama', 'methaq', 'emarat'])]
    who = person('AE')
    sent = dec_day(1, 21)
    start = ahead(sent, 0, 3)
    end = add_years(start, 1) - dt.timedelta(days=1)
    cert = f'MTC/{digits(6)}/26'
    contrib = money(1100, 3600)
    body = f"""
Dear {who},

Motor Takaful Certificate issued

Certificate no.: {cert}
Period of cover: {fdate(start, 'dmy/')} - {fdate(end, 'dmy/')}
Vehicle: {car_ae()}
Takaful contribution (incl. VAT): {aed(contrib)}

Your certificate is attached and has been uploaded to the RTA system.

{short(name)}
"""
    ins_case('iss_takaful_motor', 'policy_issued', 'AE', ins_from(short(name), dom),
             f'Your Motor Takaful Certificate {cert}', body,
             E('policy_issued', name, al, policy_kind='motor', start_on=iso(start),
               premium_minor=contrib, currency='AED', policy_last4=last4(cert)),
             ['uae', 'motor', 'takaful', 'period'], rcv(sent, 'AE'))


@ip(1)
def iss_lic_bond():
    who = person('IN')
    sent = dec_day(1, 21)
    comm = back(sent, 3, 15)
    pol = digits(9)
    sa = pick([200000, 500000, 1000000]) * 100
    inst = money(1800, 9800, paise=False)
    gst = inst * 45 // 1000
    total = inst + gst
    nxt = add_months(comm, pick([1, 3, 6]))
    body = f"""
Dear {who},

Your policy bond for LIC's New Jeevan Anand (Plan 915) has been dispatched.
This is an endowment plan with whole life cover.

Policy No.             : {pol}
Date of Commencement   : {fdate(comm, 'dmy/')}
Sum Assured            : Rs. {num(sa, ind=True, dec=False)}
Instalment Premium     : Rs. {num(inst, ind=True)}
GST                    : Rs. {num(gst, ind=True)}
Total Premium          : Rs. {num(total, ind=True)}
Next Due Date          : {fdate(nxt, 'dmy/')}

Register on the LIC customer portal to view your policy status, pay premiums
and download premium paid certificates.

Branch Manager
Life Insurance Corporation of India, Branch {digits(3)}{letters(1)}
"""
    ins_case('iss_lic_bond', 'policy_issued', 'IN', 'LIC of India <noreply@licindia.com>',
             f'Policy bond dispatched - Policy No. {pol}', body,
             E('policy_issued', *LIC, policy_kind='life_savings', start_on=iso(comm),
               renews_on=iso(nxt), premium_minor=total, currency='INR',
               sum_insured_minor=sa, policy_last4=pol[-4:]),
             ['life', 'lic', 'savings', 'next_due', 'gst_breakup'], rcv(sent, 'IN'))


@ip(1)
def iss_acko_car():
    name, al, dom = IN_GENERAL['acko']
    who = person('IN')
    sent = dec_day(1, 21)
    start = sent
    pno = f'DCCR{digits(8)}{letters(2)}'
    prem = money(4500, 16000)
    body = f"""
Hey {first(who)},

You're covered! Your car insurance is live.

Policy: {pno}
Car: {car_in()} | {reg_in()}
Cover starts: {fdate(start, 'd Mon Y')}
Paid: ₹{num(prem, ind=True)}

Everything you need is in the ACKO app. Raise a claim in 2 taps.

Team ACKO
"""
    ins_case('iss_acko_car', 'policy_issued', 'IN', ins_from('ACKO', dom, 'hello'),
             "You're covered! Car insurance policy details", body,
             E('policy_issued', name, al, policy_kind='motor', start_on=iso(start),
               premium_minor=prem, currency='INR', policy_last4=last4(pno),
               kind_alt='premium_paid'),
             ['motor', 'short', 'casual'], rcv(sent, 'IN'))


@ip(1)
def iss_intl_health_usd():
    name, al, dom = pick([('Cigna Global Health Options', ['cigna'], 'cignaglobal.com'),
                          ('Bupa Global', ['bupa global', 'bupa'], 'bupaglobal.com'),
                          ('Allianz Care', ['allianz care', 'allianz'], 'allianzcare.com')])
    who = person('AE')
    sent = dec_day(1, 21)
    start = ahead(sent, 1, 10)
    pno = f'{digits(9)}'
    prem = money(2800, 9800)
    body = f"""
Dear {first(who)},

Your international health insurance certificate

Membership/policy number: {pno}
Area of cover: Worldwide excluding USA
Start date: {fdate(start)}
Annual premium: {usd(prem)}
Payment frequency: Annually

Your certificate of insurance and member guide are attached. You can find a
doctor or hospital and submit claims in the app.

Kind regards,
{name} Member Services
"""
    ins_case('iss_intl_health_usd', 'policy_issued', 'AE', ins_from(name, dom),
             'Your certificate of insurance', body,
             E('policy_issued', name, al, policy_kind='health', start_on=iso(start),
               premium_minor=prem, currency='USD', policy_last4=last4(pno)),
             ['uae', 'usd', 'intl_health'], rcv(sent, 'AE'))


# ============================================================ premium paid


@ip(2)
def paid_lic_receipt():
    who = person('IN')
    paid = dec_day(1, 21)
    pol = digits(9)
    inst = money(2200, 26000, paise=False)
    gst = inst * 45 // 1000 if R.random() < 0.7 else inst * 225 // 10000
    total = inst + gst
    months = pick([3, 6, 12])
    nxt = add_months(paid, months)
    mode = {3: 'Qly', 6: 'Hly', 12: 'Yly'}[months]
    rno = f'{digits(4)}{letters(1)}{digits(6)}'
    body = f"""
Dear {who},

Thank you for your premium payment. Please find the e-receipt below.

PREMIUM RECEIPT
Receipt No          : {rno}
Policy No           : {pol}
Date of Payment     : {fdate(paid, 'dmy/')}
Mode                : {mode}
Instalment Premium  : {num(inst, ind=True)}
GST                 : {num(gst, ind=True)}
Late Fee            : 0.00
Total Amount        : {num(total, ind=True)}
Next Due            : {fdate(nxt, 'dmy/')}

(All amounts in Rs.)

This is a computer generated receipt and does not require signature.
Life Insurance Corporation of India
"""
    ins_case('paid_lic_receipt', 'premium_paid', 'IN',
             'LIC Pay Direct <premiumreceipt@licindia.com>',
             f'Premium receipt for Policy {pol}', body,
             E('premium_paid', *LIC, paid_on=iso(paid), renews_on=iso(nxt),
               premium_minor=total, currency='INR', policy_last4=pol[-4:]),
             ['life', 'lic', 'receipt', 'next_due', 'gst_breakup', 'rs_note'],
             rcv(paid, 'IN'))


@ip(2)
def paid_billpay():
    bank, bdom = pick([('HDFC Bank', 'hdfcbank.net'), ('ICICI Bank', 'icicibank.com'),
                       ('Axis Bank', 'axisbank.com'), ('Kotak Mahindra Bank', 'kotak.com')])
    k = pick(['star', 'care', 'niva', 'hdfcergo'])
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    biller = {'star': 'Star Health and Allied Insurance', 'care': 'Care Health Insurance Ltd',
              'niva': 'Niva Bupa Health Insurance', 'hdfcergo': 'HDFC ERGO General Insurance'}[k]
    pno = pno_f()
    who = person('IN')
    paid = dec_day(1, 21)
    amt = money(9000, 45000)
    ref = f'HD{digits(10)}' if bank == 'HDFC Bank' else digits(12)
    acct, _ = acct_mask()
    body = f"""
Dear Customer,

Your bill payment has been processed successfully.

Biller Name          : {biller}
Policy Number        : {pno}
Amount               : INR {num(amt)}
Payment Date         : {fdate(paid, 'dMonY')}
Debited From         : {acct}
Transaction Ref. No. : {ref}

The biller may take up to 3 working days to update the payment in their records.

Warm Regards,
{bank}
"""
    ins_case('paid_billpay', 'premium_paid', 'IN', f'{bank} <alerts@{bdom}>',
             pick(['BillPay: payment successful', f'Payment of INR {num(amt)} to {biller} successful']),
             body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='INR', policy_last4=last4(pno)),
             ['bank', 'insurer_merchant', 'billpay'], rcv(paid, 'IN'))


@ip(2)
def paid_gateway():
    gw = pick(['Razorpay', 'PayU', 'BillDesk', 'Paytm'])
    k = pick(['icicilom', 'tataaig', 'digit', 'bajajgen', 'reliance'])
    name, al, dom = IN_GENERAL[k]
    merch = {'icicilom': 'ICICI Lombard GIC Ltd', 'tataaig': 'Tata AIG General Insurance Co',
             'digit': 'Go Digit General Insurance', 'bajajgen': 'Bajaj Allianz General Insurance',
             'reliance': 'Reliance General Insurance'}[k]
    pno = f'{digits(4)}/{digits(9)}' if k != 'digit' else f'D{digits(9)}'
    paid = dec_day(1, 21)
    amt = money(1500, 30000)
    body = f"""
Payment successful

₹{num(amt, ind=True)}
Paid to {merch}

Date: {fdate(paid, 'd Mon Y')}, {R.randint(1, 12)}:{R.randint(0, 59):02d} {pick(['AM', 'PM'])}
Payment ID: pay_{letters(6)}{digits(8)}
Method: {pick(['UPI', 'Card', 'Netbanking'])}
Description: Premium for policy no. {pno}

For any queries regarding this payment, please contact {merch} directly.

Powered by {gw}
"""
    ins_case('paid_gateway', 'premium_paid', 'IN',
             f'{gw} <no-reply@{gw.lower()}.com>',
             f'Payment receipt from {merch}', body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='INR', policy_last4=last4(pno)),
             ['insurer_merchant', 'gateway'], rcv(paid, 'IN'))


@ip(2)
def paid_life_next_due():
    k = pick(['sbilife', 'hdfclife', 'icicipru', 'tataaia', 'pnbmet'])
    name, al, dom = IN_LIFE[k]
    who = person('IN')
    paid = dec_day(1, 21)
    pol = digits(pick([8, 10, 11]))
    amt = money(6000, 60000)
    nxt = add_months(paid, pick([6, 12]))
    word, pk = pick([('term plan', 'life_term'), ('savings plan', 'life_savings'),
                     ('policy', None)])
    body = f"""
Dear {honor(who)},

Premium acknowledgement

We acknowledge receipt of {inr(amt)} towards the renewal premium of your {word}
(Policy No. {pol}) on {fdate(paid)}.

Next premium due date: {fdate(nxt)}

The premium receipt can be downloaded from the customer portal. Thank you for
staying protected with {short(name)}.

Regards,
{short(name)}
"""
    ins_case('paid_life_next_due', 'premium_paid', 'IN', ins_from(short(name), dom),
             pick([f'Premium received - Policy No. {pol}', 'Thank you for your premium payment']),
             body,
             E('premium_paid', name, al, policy_kind=pk, paid_on=iso(paid),
               renews_on=iso(nxt), premium_minor=amt, currency='INR',
               policy_last4=last4(pol)),
             ['life', 'next_due', 'paid'], rcv(paid, 'IN'))


@ip(1)
def paid_autodebit_renewed_doc():
    k = pick(['kotaklife', 'maxlife', 'canara'])
    name, al, dom = IN_LIFE[k]
    who = person('IN')
    paid = dec_day(1, 21)
    pol = digits(9)
    amt = money(12000, 80000)
    body = f"""
Dear {who},

Auto debit successful

The renewal premium of {inr(amt)} for policy {pol} was successfully debited
from your bank account on {fdate(paid)} through your e-mandate.

Your renewed policy document will reach you shortly. No action is needed from you.

Regards,
{short(name)}
"""
    ins_case('paid_autodebit_renewed_doc', 'premium_paid', 'IN', ins_from(short(name), dom),
             'Renewal premium auto debit successful', body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='INR', policy_last4=last4(pol)),
             ['life', 'auto_debit', 'paid'], rcv(paid, 'IN'))


@ip(1)
def paid_ae_health_instalment():
    k = pick(['daman', 'sukoon', 'adnic'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    paid = dec_day(1, 21)
    pno = f'{digits(1)}-{digits(1)}-{digits(2)}-{digits(8)}'
    amt = money(600, 3500)
    n = R.randint(2, 4)
    body = f"""
Dear {first(who)},

We have received your payment of {aed(amt)} on {fdate(paid)} towards instalment
{n} of 4 for your health insurance policy {pno}.

Thank you for your payment.

Customer Service
{short(name)}
"""
    ins_case('paid_ae_health_instalment', 'premium_paid', 'AE', ins_from(short(name), dom),
             'Payment received - thank you', body,
             E('premium_paid', name, al, policy_kind='health', paid_on=iso(paid),
               premium_minor=amt, currency='AED', policy_last4=last4(pno)),
             ['uae', 'health', 'instalment', 'paid'], rcv(paid, 'AE'))


@ip(2)
def paid_ae_motor_tax_invoice():
    k = pick(['alsagr', 'union', 'dni', 'orient', 'adnic', 'emirates'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    paid = dec_day(1, 21)
    pno = pick([f'P/{digits(2)}/MO/2026/{digits(6)}', f'MOT/{digits(7)}'])
    net = money(1000, 4000, paise=False, step=5)
    vat = net * 5 // 100
    total = net + vat
    trn = f'100{digits(12, False)}'
    body = f"""
TAX INVOICE / فاتورة ضريبية

{name}
TRN: {trn}

Invoice No.   : INV-{digits(8)}
Invoice Date  : {fdate(paid, 'dmy/')}
Customer      : {who}
Policy No.    : {pno}
Description   : Motor insurance premium - comprehensive

+------------------------------+--------------+
| Item                         | Amount (AED) |
+------------------------------+--------------+
| Premium                      | {num(net):>12} |
| VAT 5%                       | {num(vat):>12} |
| Total                        | {num(total):>12} |
+------------------------------+--------------+

Payment received with thanks by credit card on {fdate(paid, 'dmy/')}.
"""
    ins_case('paid_ae_motor_tax_invoice', 'premium_paid', 'AE',
             ins_from(short(name), dom, 'einvoice'),
             f'Tax invoice for policy {pno}', body,
             E('premium_paid', name, al, policy_kind='motor', paid_on=iso(paid),
               premium_minor=total, currency='AED', policy_last4=last4(pno)),
             ['uae', 'motor', 'tax_invoice', 'vat_total', 'table'], rcv(paid, 'AE'))


@ip(1)
def paid_lic_sms():
    paid = dec_day(1, 21)
    pol = digits(9)
    amt = money(2000, 30000, paise=False)
    nxt = add_months(paid, pick([3, 6, 12]))
    v = R.randint(0, 1)
    if v == 0:
        body = (f"LIC: Received Rs.{num(amt, ind=True)} towards Policy {pol} on "
                f"{fdate(paid, 'dmy/')}. Next due {fdate(nxt, 'dmy/')}. Thank you. -LICIND")
        tags = ['sms_style', 'lic', 'next_due']
    else:
        body = (f"पॉलिसी {pol} हेतु रु.{num(amt, ind=True)} की प्रीमियम दिनांक {fdate(paid, 'dmy/')} को प्राप्त हुई। "
                f"Premium Rs.{num(amt, ind=True)} received for policy {pol} on {fdate(paid, 'dmy/')}. "
                f"Next due {fdate(nxt, 'dmy/')}. -LIC")
        tags = ['sms_style', 'lic', 'bilingual', 'next_due']
    ins_case('paid_lic_sms', 'premium_paid', 'IN', pick(['AD-LICIND', 'BP-LICIND']), '', body,
             E('premium_paid', *LIC, paid_on=iso(paid), renews_on=iso(nxt),
               premium_minor=amt, currency='INR', policy_last4=pol[-4:]),
             tags, rcv(paid, 'IN'))


@ip(1)
def paid_upi_autopay():
    bank, sender = pick([('HDFC Bank', 'VM-HDFCBK'), ('SBI', 'JD-SBIUPI'),
                         ('ICICI Bank', 'AX-ICICIT')])
    name, al, dom = IN_LIFE['canara'] if R.random() < 0.5 else IN_LIFE['edelweiss']
    merch = 'CANARA HSBC LIFE INSURANCE' if 'Canara' in name else 'EDELWEISS LIFE INSURANCE'
    paid = dec_day(1, 21)
    pol = digits(8)
    amt = money(1500, 12000)
    body = (f"UPI AutoPay of Rs.{num(amt, ind=True)} to {merch} executed on "
            f"{fdate(paid, 'dmy-')} for policy {pol}. UPI Ref {digits(12)}. "
            f"Not you? Call 1800{digits(7)} -{bank}")
    ins_case('paid_upi_autopay', 'premium_paid', 'IN', sender, '', body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='INR', policy_last4=pol[-4:]),
             ['bank', 'sms_style', 'insurer_merchant', 'upi'], rcv(paid, 'IN'))


@ip(1)
def paid_usd_life():
    name, al, dom = ('Zurich International Life Limited',
                     ['zurich international life', 'zurich international'], 'zurich.ae')
    who = person('AE')
    paid = dec_day(1, 21)
    pol = f'{letters(2)}{digits(7)}'
    amt = money(600, 3800)
    body = f"""
Dear {honor(who)},

Thank you - premium received

We have received your regular premium of {usd(amt)} for policy {pol} on
{fdate(paid)}. Your plan remains fully in force.

Yours sincerely,
Customer Services
{name}
"""
    ins_case('paid_usd_life', 'premium_paid', 'AE', ins_from('Zurich International Life', dom),
             f'Premium received - policy {pol}', body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='USD', policy_last4=last4(pol)),
             ['uae', 'usd', 'life', 'paid'], rcv(paid, 'AE'))


@ip(1)
def paid_takaful_receipt():
    name, al, dom = AE_TAKAFUL[pick(['aman', 'adnt', 'salama'])]
    who = person('AE')
    paid = dec_day(1, 21)
    cert = f'FT-{digits(7)}'
    amt = money(900, 6500)
    body = f"""
Dear {who},

Receipt of contribution

We confirm receipt of your family takaful contribution of {aed(amt)} for
certificate {cert}, paid on {fdate(paid)}.

May Allah bless you and your family.

{short(name)}
"""
    ins_case('paid_takaful_receipt', 'premium_paid', 'AE', ins_from(short(name), dom),
             'Contribution received', body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='AED', policy_last4=last4(cert)),
             ['uae', 'takaful', 'family_takaful', 'paid'], rcv(paid, 'AE'))


@ip(1)
def paid_psu_receipt():
    name, al, dom = IN_PSU[pick(list(IN_PSU))]
    who = person('IN')
    paid = dec_day(1, 21)
    pno = f'{digits(6)}{digits(2)}{digits(2)}{digits(10, False)}'
    amt = money(6000, 32000, paise=False)
    body = f"""
PREMIUM RECEIPT

Received with thanks from {who} a sum of Rs. {num(amt, ind=True)}
towards premium for Policy No. {pno} on {fdate(paid, 'dmy-')} through
online payment.

Receipt No: {digits(16)}

For {name}
Authorised Signatory
"""
    ins_case('paid_psu_receipt', 'premium_paid', 'IN', f'{short(name)} <portal@{dom}>',
             'Premium Receipt', body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='INR', policy_last4=last4(pno)),
             ['psu', 'receipt', 'formal'], rcv(paid, 'IN'))


@ip(1)
def paid_ecs_sms():
    k = pick(['edelweiss', 'absli', 'bajajlife'])
    name, al, dom = IN_LIFE[k]
    paid = dec_day(1, 21)
    pol = digits(9)
    amt = money(1800, 15000)
    body = (f"Dear Customer, premium of Rs {num(amt, ind=True)} for policy no {pol} has been "
            f"successfully collected via ECS on {fdate(paid, 'dMonY')}. - {short(name)}")
    ins_case('paid_ecs_sms', 'premium_paid', 'IN',
             {'edelweiss': 'VM-EDLWLF', 'absli': 'AX-ABSLIC', 'bajajlife': 'JM-BALICL'}[k], '',
             body,
             E('premium_paid', name, al, paid_on=iso(paid), premium_minor=amt,
               currency='INR', policy_last4=pol[-4:]),
             ['life', 'sms_style', 'ecs'], rcv(paid, 'IN'))


@ip(1)
def paid_reply_thread():
    k = pick(['orient', 'gig', 'sukoon'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    agent = person('AE')
    paid = dec_day(3, 21)
    pno = f'P/{digits(2)}/HM/2026/{digits(5)}'
    amt = money(400, 1500)
    body = f"""
Dear {first(who)},

Thank you, we confirm receipt of your payment of {aed(amt)} on {fdate(paid)} for
your home insurance policy {pno}. The receipt is attached.

Best regards,
{agent}
Personal Lines Underwriting | {short(name)}

-----Original Message-----
From: {who} <{who.lower().replace(' ', '')}@outlook.com>
Sent: {fdate(paid, 'long')}
To: {agent.lower().replace(' ', '.')}@{dom}
Subject: RE: Home policy renewal

Hi, I have paid the renewal online just now, please confirm. Thanks.
"""
    ins_case('paid_reply_thread', 'premium_paid', 'AE',
             f'{agent} <{agent.lower().replace(" ", ".")}@{dom}>',
             'RE: Home policy renewal', body,
             E('premium_paid', name, al, policy_kind='home', paid_on=iso(paid),
               premium_minor=amt, currency='AED', policy_last4=last4(pno)),
             ['uae', 'home', 'reply_thread', 'paid'], rcv(paid, 'AE'))


# ============================================================ claims

TPAS_IN = [('Medi Assist Insurance TPA Pvt. Ltd.', 'mediassist.in'),
           ('MDIndia Health Insurance TPA Pvt. Ltd.', 'mdindia.com'),
           ('Paramount Health Services & Insurance TPA Pvt. Ltd.', 'paramounttpa.com'),
           ('Family Health Plan Insurance TPA Ltd.', 'fhpl.net'),
           ('Raksha Health Insurance TPA Pvt. Ltd.', 'rakshatpa.com'),
           ('Vidal Health Insurance TPA Pvt. Ltd.', 'vidalhealthtpa.com')]
TPA_SHORT = {'Medi Assist Insurance TPA Pvt. Ltd.': 'Medi Assist',
             'MDIndia Health Insurance TPA Pvt. Ltd.': 'MDIndia',
             'Paramount Health Services & Insurance TPA Pvt. Ltd.': 'Paramount TPA',
             'Family Health Plan Insurance TPA Ltd.': 'FHPL',
             'Raksha Health Insurance TPA Pvt. Ltd.': 'Raksha TPA',
             'Vidal Health Insurance TPA Pvt. Ltd.': 'Vidal Health TPA'}


def hospital_in():
    return pick(['Apollo Hospitals, Greams Road', 'Manipal Hospital, Old Airport Road',
                 'Fortis Hospital, Mulund', 'Aster Medcity, Kochi',
                 'Kokilaben Dhirubhai Ambani Hospital', 'Max Super Speciality Hospital, Saket',
                 'Ruby Hall Clinic, Pune', 'KIMS Hospital, Secunderabad'])


@ip(2)
def clm_tpa_cashless():
    tpa, tdom = pick(TPAS_IN)
    pool = {**{k: v[:3] for k, v in IN_PSU.items()},
            **{k: IN_GENERAL[k] for k in ['icicilom', 'tataaig', 'future', 'iffco']}}
    k = pick(list(pool))
    name, al, dom = pool[k]
    patient = person('IN')
    sent = dec_day(1, 21)
    claimed = money(60000, 420000, paise=False)
    approved = claimed - money(2000, 40000, paise=False)
    has_pol = R.random() < 0.6
    pno = f'{digits(6)}{digits(2)}{digits(2)}{digits(10, False)}' if has_pol else None
    body = f"""
CASHLESS AUTHORIZATION LETTER

Date: {fdate(sent, 'dmy-')}
To: The Medical Superintendent, {hospital_in()}

Claim ID          : {letters(2)}{digits(8)}
Patient Name      : {patient}
Insurer           : {name}
{"Policy No.        : " + pno if has_pol else "Member ID         : " + letters(3) + digits(9)}
Employee ID       : {digits(6)}
Diagnosis         : {pick(['Acute appendicitis', 'Fracture of left radius', 'Dengue fever', 'Cholelithiasis'])}
Amount Requested  : Rs. {num(claimed, ind=True, dec=False)}
Amount Authorized : Rs. {num(approved, ind=True, dec=False)}
Status            : Approved

We hereby authorize cashless facility for the above patient for the amount
mentioned. Non-medical expenses and co-payment, if any, are to be collected
from the patient at the time of discharge.

For {tpa}
(Authorised Signatory)
"""
    ins_case('clm_tpa_cashless', 'claim_update', 'IN', f'{TPA_SHORT[tpa]} <preauth@{tdom}>',
             pick(['Cashless authorization approved', 'Pre-authorization approval - ' + patient]),
             body,
             E('claim_update', name, al, claim_status='approved',
               claim_amount_minor=approved, currency='INR',
               policy_last4=last4(pno) if pno else None),
             ['tpa', 'health', 'approved', 'formal'] + ([] if has_pol else ['member_id_only']),
             rcv(sent, 'IN'))


@ip(2)
def clm_settled_neft():
    k = pick(['star', 'care', 'niva', 'abhi', 'manipal'])
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 21)
    claimed = money(25000, 260000, paise=False)
    ded = money(800, 18000, paise=False)
    paid = claimed - ded
    acct, _ = acct_mask()
    body = f"""
Dear {who},

We are happy to inform you that your reimbursement claim has been settled.

Claim Number       : CLI/{digits(4)}/{digits(6)}/{digits(7)}
Policy Number      : {pno}
Claimed Amount     : {inr(claimed)}
Disallowed Amount  : {inr(ded)} (non-payable items, see attached settlement letter)
Settled Amount     : {inr(paid)}
Payment Mode       : NEFT to {acct}
UTR Number         : {letters(4)}R{digits(15)}

The amount should reflect in your bank account within 2 working days.

Wishing you good health,
Claims Department, {short(name)}
"""
    ins_case('clm_settled_neft', 'claim_update', 'IN', ins_from(short(name), dom, 'claims'),
             pick(['Your claim has been settled', f'Claim settlement - Policy {pno}']),
             body,
             E('claim_update', name, al, claim_status='paid', claim_amount_minor=paid,
               currency='INR', policy_last4=last4(pno)),
             ['health', 'paid', 'deductions'], rcv(sent, 'IN'))


@ip(2)
def clm_info_requested():
    k = pick(['niva', 'abhi', 'care', 'hdfcergo'])
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 21)
    claimed = money(18000, 190000, paise=False)
    docs = pick([['Discharge summary', 'Final hospital bill with break-up'],
                 ['Investigation reports', 'Pharmacy bills with prescriptions'],
                 ['Cancelled cheque', 'Indoor case papers', 'Implant sticker/invoice']])
    body = f"""
Dear {who},

Additional documents required for your claim

Claim No.     : {digits(10)}
Policy No.    : {pno}
Claimed amount: {inr(claimed)}

To process your claim further we need the following:
""" + '\n'.join(f'  {i + 1}. {d}' for i, d in enumerate(docs)) + f"""

Please upload the documents within 15 days at https://www.{dom}/claims/upload
or reply to this e-mail. If we do not receive them, we may have to close the
claim as per policy terms.

Regards,
Claims Team, {short(name)}
"""
    ins_case('clm_info_requested', 'claim_update', 'IN', ins_from(short(name), dom, 'claims'),
             pick(['Documents pending for your claim', f'Query raised on claim - Policy {pno}']),
             body,
             E('claim_update', name, al, claim_status='info_requested',
               claim_amount_minor=claimed, currency='INR', policy_last4=last4(pno)),
             ['health', 'info_requested', 'list'], rcv(sent, 'IN'))


@ip(2)
def clm_rejected():
    k = pick(['star', 'care', 'niva', 'hdfcergo'])
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 21)
    claimed = money(15000, 240000, paise=False)
    reason = pick(['the ailment falls under the 24 month waiting period for specific diseases (Clause 4.2)',
                   'hospitalisation was primarily for investigation and evaluation (Exclusion 7)',
                   'non-disclosure of pre-existing diabetes at the time of proposal'])
    body = f"""
Dear {who},

Ref: Repudiation of claim no. {digits(4)}{letters(2)}{digits(5)} under policy {pno}

We have carefully reviewed your claim for {inr(claimed)} for hospitalisation at
{hospital_in()}. We regret to inform you that the claim is not payable as
{reason}.

If you are not satisfied with our decision, you may write to our Grievance
Redressal Officer within 15 days, or approach the Insurance Ombudsman.

Yours sincerely,
Chief Manager - Claims
{name}
"""
    ins_case('clm_rejected', 'claim_update', 'IN', ins_from(short(name), dom, 'claims'),
             f'Claim decision - Policy {pno}', body,
             E('claim_update', name, al, claim_status='rejected',
               claim_amount_minor=claimed, currency='INR', policy_last4=last4(pno)),
             ['health', 'rejected', 'formal'], rcv(sent, 'IN'))


@ip(2)
def clm_auto_registered():
    k = pick(['hdfcergo', 'icicilom', 'bajajgen', 'tataaig', 'digit'])
    name, al, dom = IN_GENERAL[k]
    who = person('IN')
    sent = dec_day(1, 21)
    pno = f'{digits(4)}/{digits(9)}/00/000' if k != 'digit' else f'D{digits(9)}'
    claimed = money(8000, 160000, paise=False)
    typ, pk = pick([('motor claim', 'motor'), ('health claim', None),
                    ('travel insurance claim', 'travel')])
    body = f"""
*** This is an auto-generated mail. Please do not reply. ***

Dear {who},

Your {typ} has been registered successfully.

Claim Reference No.  : {digits(2)}{letters(1)}{digits(8)}
Policy No.           : {pno}
Date of Intimation   : {fdate(sent, 'dmy/')}
Estimated Loss       : {inr(claimed)}
Status               : Registered

A claims executive will get in touch with you within 24 hours. You can track
the status of your claim on our app.

{short(name)}
"""
    ins_case('clm_auto_registered', 'claim_update', 'IN', ins_from(short(name), dom, 'claims.noreply'),
             pick(['Claim registered successfully', f'Claim intimation acknowledgement - {pno}']),
             body,
             E('claim_update', name, al, policy_kind=pk, claim_status='submitted',
               claim_amount_minor=claimed, currency='INR', policy_last4=last4(pno)),
             ['auto_ack', 'submitted'], rcv(sent, 'IN'))


@ip(2)
def clm_ae_motor_lpo():
    k = pick(['orient', 'sukoon', 'adnic', 'alsagr', 'dubaiins', 'union'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 21)
    pno = pick([f'P/01/MO/2026/{digits(6)}', f'MOT-{digits(8)}'])
    lpo = money(1500, 24000, paise=False, step=5)
    excess = pick([25000, 35000, 50000, 75000])
    garage = pick(['Al Futtaim Auto Centre, Jebel Ali', 'Arabian Automobiles Service Centre, Al Quoz',
                   'Galadari Motors Workshop, Ras Al Khor', 'Al Masaood Service Centre, Mussafah'])
    body = f"""
Dear {honor(who)},

Motor claim approval - Claim No. MC{digits(9)}

We are pleased to inform you that your motor claim under policy {pno} has been
approved. A Local Purchase Order (LPO) for {aed(lpo)} has been issued to
{garage} for the repair of your vehicle.

Please note that a deductible (excess) of {aed(excess)} is payable by you
directly to the garage at the time of vehicle delivery.

Estimated repair time: {R.randint(5, 14)} working days.

Motor Claims Department
{name}
"""
    ins_case('clm_ae_motor_lpo', 'claim_update', 'AE', ins_from(short(name), dom, 'motorclaims'),
             pick(['Motor claim approved - LPO issued', f'Claim approval for policy {pno}']),
             body,
             E('claim_update', name, al, policy_kind='motor', claim_status='approved',
               claim_amount_minor=lpo, currency='AED', policy_last4=last4(pno)),
             ['uae', 'motor', 'approved', 'lpo', 'excess'], rcv(sent, 'AE'))


@ip(2)
def clm_ae_reimb_paid():
    tpa, tdom = pick([('Nextcare', 'nextcarehealth.com'), ('NAS', 'nas.ae'),
                      ('MedNet', 'mednet-uae.com'), ('Neuron', 'neuron.ae')])
    k = pick(['daman', 'sukoon', 'gig', 'adnic', 'union'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 21)
    claimed = money(250, 4200)
    paid = claimed - money(20, 200) if R.random() < 0.6 else claimed
    paid = max(paid, 5000)
    card = f'{digits(3)}-{digits(3)}-{digits(6)}'
    has_pol = R.random() < 0.5
    pno = f'POL-{digits(7)}' if has_pol else None
    body = f"""
Dear Member,

Your reimbursement claim has been processed and payment released.

Member name       : {who}
Card number       : {card}
Insurance company : {short(name)}
{"Policy number     : " + pno if has_pol else ""}
Claim reference   : RC{digits(9)}
Claimed amount    : {aed(claimed)}
Paid amount       : {aed(paid)}
Payment           : Bank transfer, IBAN ending {digits(4, False)}

Co-insurance of 20% has been applied where applicable as per your table of benefits.

Regards,
Claims Team, {tpa}
"""
    ins_case('clm_ae_reimb_paid', 'claim_update', 'AE', f'{tpa} Claims <claims@{tdom}>',
             'Reimbursement claim paid', body,
             E('claim_update', name, al, claim_status='paid', claim_amount_minor=paid,
               currency='AED', policy_last4=last4(pno) if pno else None),
             ['uae', 'tpa', 'health', 'paid'] + ([] if has_pol else ['card_only']),
             rcv(sent, 'AE'))


@ip(1)
def clm_ae_info():
    name, al, dom = AE_INS[pick(['daman', 'sukoon', 'gig'])]
    who = person('AE')
    sent = dec_day(1, 21)
    claimed = money(300, 2500)
    body = f"""
Dear {first(who)},

We need a little more information about your claim

Claim ref: RC{digits(9)}
Insurer: {short(name)}
Amount claimed: {aed(claimed)}

Please send us the itemised invoice from the clinic and the doctor's
prescription for the medicines. You can reply to this e-mail with the documents.

Thank you,
NAS Administration Services, on behalf of {short(name)}
"""
    ins_case('clm_ae_info', 'claim_update', 'AE', 'NAS Claims <reimbursement@nas.ae>',
             'Claim on hold - additional information required', body,
             E('claim_update', name, al, claim_status='info_requested',
               claim_amount_minor=claimed, currency='AED'),
             ['uae', 'tpa', 'info_requested', 'claim_ref_only'], rcv(sent, 'AE'))


@ip(1)
def clm_travel_rejected():
    name, al, dom = IN_GENERAL[pick(['tataaig', 'bajajgen', 'reliance'])]
    who = person('IN')
    sent = dec_day(1, 21)
    pno = f'{digits(4)}/{digits(6)}/00/000'
    claimed = money(200, 1500, paise=False)
    body = f"""
Dear {who},

Travel insurance claim - baggage delay

Policy: {pno}
Claim amount: {usd(claimed)}

We regret that we are unable to accept your claim, as the baggage was delayed
for 9 hours, which is less than the 12 hour minimum delay required under
Section 11 of your policy wording.

Claims Team
{short(name)}
"""
    ins_case('clm_travel_rejected', 'claim_update', 'IN', ins_from(short(name), dom, 'travelclaims'),
             'Your travel insurance claim', body,
             E('claim_update', name, al, policy_kind='travel', claim_status='rejected',
               claim_amount_minor=claimed, currency='USD', policy_last4=last4(pno)),
             ['travel', 'rejected', 'usd'], rcv(sent, 'IN'))


@ip(1)
def clm_bike_approved():
    name, al, dom = IN_GENERAL[pick(['digit', 'acko', 'zuno'])]
    who = person('IN')
    sent = dec_day(1, 21)
    pno = f'{letters(1)}{digits(9)}'
    amt = money(3000, 28000, paise=False)
    body = f"""
Hi {first(who)},

Good news! Your bike insurance claim is approved.

Policy: {pno}
Approved amount: Rs. {num(amt, ind=True, dec=False)}
Garage: {pick(['Speed Motors, Whitefield', 'Shree Ganesh Auto, Kothrud', 'Royal Two Wheelers, Anna Nagar'])}

You can pick up your bike once the garage informs you. Please pay the
compulsory deductible of Rs. 100 at the garage.

Team {short(name).replace(' General Insurance', '')}
"""
    ins_case('clm_bike_approved', 'claim_update', 'IN', ins_from(short(name), dom, 'claims'),
             'Your claim is approved', body,
             E('claim_update', name, al, policy_kind='motor', claim_status='approved',
               claim_amount_minor=amt, currency='INR', policy_last4=last4(pno)),
             ['motor', 'two_wheeler', 'approved', 'casual'], rcv(sent, 'IN'))


@ip(1)
def clm_takaful_rejected():
    name, al, dom = AE_TAKAFUL[pick(['aman', 'adnt', 'methaq'])]
    who = person('AE')
    sent = dec_day(1, 21)
    cert = f'HT/{digits(6)}/2026'
    claimed = money(400, 6000)
    body = f"""
Dear {honor(who)},

Health takaful claim - decision

Certificate no.: {cert}
Amount claimed: {aed(claimed)}

After review by our medical team, the claim has been declined as dental
treatment is not covered under your table of benefits.

If you have further information, you may submit an appeal within 30 days.

{short(name)} Claims
"""
    ins_case('clm_takaful_rejected', 'claim_update', 'AE', ins_from(short(name), dom, 'claims'),
             'Claim declined', body,
             E('claim_update', name, al, claim_status='rejected', claim_amount_minor=claimed,
               currency='AED', policy_last4=last4(cert)),
             ['uae', 'takaful', 'rejected', 'year_suffix'], rcv(sent, 'AE'))


@ip(1)
def clm_hr_fwd_paid():
    k = pick(['icicilom', 'future', 'tataaig'])
    name, al, dom = IN_GENERAL[k]
    tpa, tdom = pick(TPAS_IN)
    hr = person('IN')
    emp = person('IN')
    sent = dec_day(3, 21)
    pno = f'{digits(4)}/{digits(8)}/00/000'
    amt = money(9000, 95000, paise=False)
    body = f"""
Hi {first(emp)},

Please see below, your claim is settled. Let me know if you don't see the credit.

Thanks,
{hr}

From: {TPA_SHORT[tpa]} <claims@{tdom}>
Sent: {fdate(back(sent, 0, 2), 'long')}
To: hr.benefits@{pick(['nimbussoft', 'kestrelpharma', 'riverbend'])}.in
Subject: Claim settled - {emp}

Claim of {emp} under group policy {pno} ({short(name)}) has been settled for
Rs. {num(amt, ind=True, dec=False)} by NEFT on {fdate(back(sent, 0, 2), 'dmy/')}.
"""
    ins_case('clm_hr_fwd_paid', 'claim_update', 'IN',
             f'{hr} <{hr.lower().replace(" ", ".")}@nimbussoft.in>',
             f'FW: Claim settled - {emp}', body,
             E('claim_update', name, al, claim_status='paid', claim_amount_minor=amt,
               currency='INR', policy_last4=last4(pno)),
             ['forward', 'work', 'tpa', 'paid', 'group_health'], rcv(sent, 'IN'))


# ============================================================ policy ended


@ip(2)
def end_cancel_sold_ae():
    k = pick(['orient', 'gig', 'sukoon', 'dni', 'liva'])
    name, al, dom = AE_INS[k]
    who = person('AE')
    sent = dec_day(1, 21)
    eff = back(sent, 0, 5)
    pno = pick([f'P/01/MO/2026/{digits(6)}', f'MOT-{digits(8)}'])
    refund = money(200, 1500)
    body = f"""
Dear {honor(who)},

Cancellation of motor policy {pno}

As requested, and following the transfer of ownership of your vehicle, your
motor insurance policy has been cancelled with effect from {fdate(eff)}.

A pro-rata premium refund of {aed(refund)} will be credited to your original
mode of payment within 14 working days.

Thank you for having been with us.
Customer Service, {short(name)}
"""
    ins_case('end_cancel_sold_ae', 'policy_ended', 'AE', ins_from(short(name), dom),
             f'Policy cancellation confirmation - {pno}', body,
             E('policy_ended', name, al, policy_kind='motor', end_reason='cancelled',
               policy_last4=last4(pno)),
             ['uae', 'motor', 'cancelled', 'refund'], rcv(sent, 'AE'))


@ip(1)
def end_lic_surrender():
    who = person('IN')
    sent = dec_day(1, 21)
    pol = digits(9)
    sv = money(40000, 400000, paise=False)
    body = f"""
Dear {who},

Your request for surrender of Policy No. {pol} has been processed. The
surrender value of Rs. {num(sv, ind=True)} has been credited to your bank
account through NEFT on {fdate(sent, 'dmy/')}. The policy stands terminated.

Branch Manager
Life Insurance Corporation of India
"""
    ins_case('end_lic_surrender', 'policy_ended', 'IN', 'LIC of India <bo_{0}@licindia.com>'.format(digits(3)),
             f'Surrender of Policy No. {pol}', body,
             E('policy_ended', *LIC, end_reason='surrendered', policy_last4=pol[-4:]),
             ['life', 'lic', 'surrendered', 'payout'], rcv(sent, 'IN'))


@ip(1)
def end_free_look():
    name, al, dom = IN_LIFE[pick(['hdfclife', 'icicipru', 'tataaia', 'maxlife'])]
    who = person('IN')
    sent = dec_day(1, 21)
    pol = digits(8)
    refund = money(8000, 60000)
    body = f"""
Dear {who},

Free look cancellation processed

As per your request received within the free look period, policy {pol} has
been cancelled. A refund of {inr(refund)}, after deducting stamp duty and
medical examination charges, has been initiated to your registered bank account.

We are sorry to see you go.
{short(name)}
"""
    ins_case('end_free_look', 'policy_ended', 'IN', ins_from(short(name), dom),
             'Free look cancellation - refund initiated', body,
             E('policy_ended', name, al, end_reason='cancelled', policy_last4=last4(pol)),
             ['life', 'cancelled', 'free_look', 'refund'], rcv(sent, 'IN'))


@ip(1)
def end_lapsed_terminated():
    name, al, dom = IN_LIFE[pick(['pnbmet', 'edelweiss', 'icicipru'])]
    who = person('IN')
    sent = dec_day(1, 21)
    pol = digits(8)
    body = f"""
Dear {who},

Termination of policy {pol}

Your term insurance policy lapsed as the premium was not paid within the grace
period, and the revival period has now ended. The policy stands terminated
without any value and no benefits are payable.

You may contact us to explore a new plan.

{short(name)}
"""
    ins_case('end_lapsed_terminated', 'policy_ended', 'IN', ins_from(short(name), dom),
             f'Policy {pol} terminated', body,
             E('policy_ended', name, al, policy_kind='life_term', end_reason='lapsed',
               policy_last4=last4(pol)),
             ['life', 'term', 'lapsed'], rcv(sent, 'IN'))


@ip(2)
def end_maturity_private():
    name, al, dom = IN_LIFE[pick(['sbilife', 'hdfclife', 'bajajlife', 'kotaklife', 'absli'])]
    who = person('IN')
    sent = dec_day(1, 21)
    pol = digits(pick([8, 10]))
    amt = money(150000, 1800000, paise=True)
    mat = back(sent, 0, 7)
    body = f"""
Dear {who},

Maturity benefit paid

Congratulations! Your policy {pol} matured on {fdate(mat)}. The maturity benefit
of {inr(amt)} has been credited to your bank account.

With this payout, your policy contract comes to an end. Thank you for trusting
us with your savings.

{short(name)}
"""
    ins_case('end_maturity_private', 'policy_ended', 'IN', ins_from(short(name), dom),
             pick(['Maturity benefit credited', f'Policy {pol} - maturity payout']),
             body,
             E('policy_ended', name, al, policy_last4=last4(pol)),
             ['life', 'maturity', 'payout'], rcv(sent, 'IN'))


@ip(1)
def end_usd_surrender():
    name, al, dom = ('Friends Provident International Limited',
                     ['friends provident international', 'friends provident'],
                     'fpinternational.com')
    who = person('AE')
    sent = dec_day(1, 21)
    pol = f'{letters(1)}{digits(8)}'
    amt = money(9000, 85000)
    body = f"""
Dear {honor(who)},

Full surrender of your plan {pol}

We confirm that your plan has been fully surrendered at your request. The
surrender value of {usd(amt)} has been paid to your nominated bank account.
As the plan has been surrendered in full, all cover and benefits have ceased.

Yours sincerely,
Client Services
{name}
"""
    ins_case('end_usd_surrender', 'policy_ended', 'AE', ins_from('Friends Provident International', dom),
             f'Surrender confirmation - plan {pol}', body,
             E('policy_ended', name, al, end_reason='surrendered', policy_last4=last4(pol)),
             ['uae', 'usd', 'surrendered', 'payout'], rcv(sent, 'AE'))


@ip(1)
def end_health_ported():
    k = pick(['star', 'care', 'manipal'])
    name, al, dom, plan, pno_f = IN_HEALTH[k]
    pno = pno_f()
    who = person('IN')
    sent = dec_day(1, 21)
    body = f"""
Dear {who},

As requested, your health insurance policy {pno} has been cancelled because you
have ported your cover to another insurer. Your continuity details have been
shared with the new insurer through the IRDAI portal.

There is no refund as the cancellation is effective on the renewal date.

Regards,
{short(name)}
"""
    ins_case('end_health_ported', 'policy_ended', 'IN', ins_from(short(name), dom),
             'Policy cancelled - portability', body,
             E('policy_ended', name, al, policy_kind='health', end_reason='cancelled',
               policy_last4=last4(pno)),
             ['health', 'cancelled', 'portability'], rcv(sent, 'IN'))


@ip(1)
def end_cheque_bounce_ae():
    name, al, dom = AE_INS[pick(['alsagr', 'union', 'alain'])]
    who = person('AE')
    sent = dec_day(1, 21)
    pno = f'P/{digits(2)}/MO/2026/{digits(6)}'
    body = f"""
Dear {who},

Notice of cancellation

The cheque submitted towards the premium of your motor insurance policy {pno}
has been returned unpaid by your bank. As the premium remains outstanding, the
policy is cancelled from inception. The RTA has been informed accordingly.

Please do not drive the vehicle without valid insurance.

Credit Control Department
{name}
"""
    ins_case('end_cheque_bounce_ae', 'policy_ended', 'AE', ins_from(short(name), dom, 'creditcontrol'),
             f'Notice of cancellation - {pno}', body,
             E('policy_ended', name, al, policy_kind='motor', end_reason='cancelled',
               policy_last4=last4(pno)),
             ['uae', 'motor', 'cancelled', 'non_payment'], rcv(sent, 'AE'))


@ip(1)
def end_lic_maturity_claim():
    who = person('IN')
    sent = dec_day(1, 21)
    pol = digits(9)
    amt = money(120000, 900000, paise=False)
    body = f"""
LIC: Maturity claim of Rs.{num(amt, ind=True)} for Policy {pol} paid by NEFT
on {fdate(sent, 'dmy/')} to your bank a/c. Thank you for being with LIC.
"""
    ins_case('end_lic_maturity_claim', 'policy_ended', 'IN', 'JK-LICIND', '', body,
             E('policy_ended', *LIC, policy_last4=pol[-4:], kind_alt='claim_update'),
             ['life', 'lic', 'maturity', 'sms_style'], rcv(sent, 'IN'))


# ============================================================ insurance negatives


def neg(tpl, source, country, frm, subject, body, tags, sent):
    ins_case(tpl, source, country, frm, subject, body, None, tags, rcv(sent, country))


@ineg(2)
def n_insurer_otp():
    name, al, dom = IN_LIFE[pick(['hdfclife', 'icicipru', 'sbilife'])] if R.random() < 0.5 else IN_GENERAL[pick(['icicilom', 'hdfcergo'])]
    sent = dec_day()
    pol = digits(8)
    amt = money(5000, 40000)
    otp = digits(6)
    body = pick([
        f"{otp} is your OTP for payment of Rs.{num(amt, ind=True)} towards policy {pol}. Valid for 10 minutes. Do not share it with anyone. -{short(name)}",
        f"""Dear Customer,

Your One Time Password (OTP) to complete the renewal premium payment of
{inr(amt)} for policy number {pol} is {otp}.

This OTP is valid for 5 minutes. {short(name)} will never ask you for your OTP
over a call.

Regards,
{short(name)}""",
    ])
    neg('n_insurer_otp', 'neg_otp', 'IN', ins_from(short(name), dom, 'otp'),
        '' if len(body) < 200 else 'OTP for premium payment', body, ['otp', 'insurer'], sent)


@ineg(2)
def n_bank_otp_merchant():
    if R.random() < 0.5:
        bank, frm = pick([('Emirates NBD', 'EmiratesNBD'), ('ADCB', 'ADCBAlert'), ('Mashreq', 'MASHREQ')])
        merch = pick(['SUKOON INSURANCE', 'ORIENT INSURANCE PJSC', 'GIG GULF ONLINE', 'DAMAN HEALTH'])
        body = (f"{digits(6)} is your OTP for the transaction of AED {num(money(500, 6000))} at {merch} "
                f"on your card ending {digits(4, False)}. Do not share this OTP. -{bank}")
        neg('n_bank_otp_merchant', 'neg_bank_otp', 'AE', frm, '', body, ['otp', 'bank', 'insurer_merchant', 'uae'], dec_day())
    else:
        bank, frm = pick([('HDFC Bank', 'VM-HDFCBK'), ('ICICI Bank', 'AD-ICICIB'), ('SBI Card', 'JD-SBICRD')])
        merch = pick(['ICICI LOMBARD', 'STAR HEALTH INSURANCE', 'TATA AIA LIFE', 'NIVA BUPA'])
        body = (f"OTP is {digits(6)} for txn of INR {num(money(3000, 45000))} at {merch} on card "
                f"XX{digits(4, False)}. Valid till {R.randint(10, 23)}:{R.randint(10, 59)}. Do not share OTP for security reasons -{bank}")
        neg('n_bank_otp_merchant', 'neg_bank_otp', 'IN', frm, '', body, ['otp', 'bank', 'insurer_merchant'], dec_day())


@ineg(2)
def n_out_of_office():
    country = pick(['IN', 'AE'])
    agent = person(country)
    cust = person(country)
    name, al, dom = AE_INS[pick(['orient', 'sukoon', 'adnic'])] if country == 'AE' else IN_GENERAL[pick(['icicilom', 'bajajgen'])]
    sent = dec_day()
    back_on = ahead(sent, 3, 12)
    pol = f'P/01/MO/2025/{digits(6)}' if country == 'AE' else f'{digits(4)}/{digits(9)}'
    amt = aed(money(1200, 3500)) if country == 'AE' else inr(money(8000, 22000))
    body = f"""
Thank you for your e-mail. I am out of the office until {fdate(back_on)} with limited
access to e-mail. For urgent renewal or claim matters please contact our call
centre or my colleague {person(country)}.

Best regards,
{agent}
{short(name)}

> From: {cust}
> Subject: Renewal of policy {pol}
> Hi, my policy {pol} is due for renewal next week and I got a quote of {amt}.
> Can you check if there is any discount for no claims? Thanks.
"""
    neg('n_out_of_office', 'neg_out_of_office', country,
        f'{agent} <{agent.lower().replace(" ", ".")}@{dom}>',
        f'Automatic reply: Renewal of policy {pol}', body,
        ['out_of_office', 'quotes_renewal'] + (['uae'] if country == 'AE' else []), sent)


@ineg(2)
def n_ticket_autoreply():
    country = pick(['IN', 'AE'])
    if country == 'AE':
        name, al, dom = AE_INS[pick(['sukoon', 'daman', 'gig'])]
    else:
        name, al, dom = IN_HEALTH[pick(['niva', 'care', 'star'])][:3]
    sent = dec_day()
    tk = digits(8)
    body = f"""
Dear Customer,

Thank you for contacting {short(name)}. Your request has been registered under
reference number {tk}. Our team will respond within 2 working days.

Please quote this reference number in all future correspondence about this
request.

This is an automated acknowledgement. Please do not reply to this e-mail.

{short(name)} Customer Care
"""
    neg('n_ticket_autoreply', 'neg_auto_reply', country, ins_from(short(name), dom, 'support'),
        f'[Ref:{tk}] We have received your request', body,
        ['auto_reply'] + (['uae'] if country == 'AE' else []), sent)


@ineg(2)
def n_term_offer():
    name, al, dom = IN_LIFE[pick(['icicipru', 'maxlife', 'hdfclife', 'tataaia', 'bajajlife'])]
    sent = dec_day()
    body = f"""
Secure your family's future for just ₹{R.choice([449, 490, 517, 563])}/month*

Get ₹1 Crore term insurance cover with {short(name)}.
  - Claim settlement ratio 99.{R.randint(1, 6)}%
  - Covers 64 critical illnesses with an add-on
  - Tax benefits up to ₹46,800 under Section 80C and 80D**

Buy online in 10 minutes. No medicals for eligible customers.

[Check your premium]

*For a 25 year old non-smoker male, cover till 60 years. **As per prevailing tax laws.
To unsubscribe, click here.
"""
    neg('n_term_offer', 'neg_term_offer', 'IN', ins_from(short(name), dom, 'offers'),
        pick(['₹1 Cr cover for less than your daily coffee', 'Protect what matters most']),
        body, ['marketing', 'not_held', 'term'], sent)


@ineg(1)
def n_topup_ad():
    bank, dom = pick([('Axis Bank', 'axisbank.com'), ('ICICI Bank', 'icicibank.com')])
    sent = dec_day()
    body = f"""
Is your health cover enough?

Boost your existing health insurance with a Super Top-up plan from
{pick(['ICICI Lombard', 'HDFC ERGO', 'Niva Bupa'])}. Get Rs 20 lakh extra cover at
premiums starting Rs 1,999 per year.

Offered by {bank} as a corporate agent. Insurance is the subject matter of
solicitation. The bank does not underwrite the risk.
"""
    neg('n_topup_ad', 'neg_topup_ad', 'IN', f'{bank} <offers@{dom}>',
        'Rs 20 lakh extra health cover from Rs 1,999', body,
        ['marketing', 'bank', 'not_held', 'si_words'], sent)


@ineg(2)
def n_newsletter():
    country = pick(['IN', 'AE'])
    name, al, dom = (AE_INS[pick(['sukoon', 'daman', 'adnic'])] if country == 'AE'
                     else IN_HEALTH[pick(['star', 'niva', 'abhi'])][:3])
    sent = dec_day()
    body = f"""
{short(name)} | Wellness Digest - December 2026

5 ways to stay healthy this winter
1. Get your flu shot - most plans cover vaccination at network clinics.
2. Keep moving: 7,000 steps a day lowers cardiovascular risk.
3. Hydrate even when it's cool outside.
4. Sleep 7 hours.
5. Book your annual health check.

Did you know? You can now renew your policy, download your e-card and track
claims from our app.

You are receiving this because you subscribed to our newsletter. Unsubscribe.
"""
    neg('n_newsletter', 'neg_newsletter', country, ins_from(short(name), dom, 'newsletter'),
        'Wellness Digest: 5 ways to stay healthy this winter', body,
        ['newsletter', 'mentions_insurance'] + (['uae'] if country == 'AE' else []), sent)


@ineg(2)
def n_motor_quote_ae():
    site, dom = pick([('Yallacompare', 'yallacompare.com'), ('Policybazaar.ae', 'policybazaar.ae'),
                      ('InsuranceMarket.ae', 'insurancemarket.ae')])
    who = person('AE')
    sent = dec_day()
    rows = '\n'.join(f'  {short(AE_INS[k][0])}: {aed(money(900, 3200))} (agency repair: {pick(["yes", "no"])})'
                     for k in R.sample(['orient', 'gig', 'adnic', 'alsagr', 'union', 'dni'], 4))
    body = f"""
Hi {first(who)},

Your car insurance quotes are ready for your {car_ae()}:

{rows}

Prices include VAT. Quotes are valid for 7 days. Buy online and get your
policy instantly.

Quote reference: Q{digits(8)}
{site}
"""
    neg('n_motor_quote_ae', 'neg_motor_quote', 'AE', f'{site} <quotes@{dom}>',
        'Your car insurance quotes are ready', body, ['quote', 'uae', 'motor'], sent)


@ineg(1)
def n_travel_quote():
    sent = dec_day()
    body = f"""
Your travel insurance quote

Trip: Dubai to Tbilisi, {fdate(ahead(sent, 10, 30), 'd Mon Y')}, 6 days, 2 travellers
Plan: Essential | Price: AED {num(money(60, 140))}
Plan: Premium   | Price: AED {num(money(150, 260))}

This is a quote only. Your cover begins once payment is completed.
"""
    neg('n_travel_quote', 'neg_travel_quote', 'AE', 'GIG Gulf Travel <travel@gig-gulf.com>',
        'Your travel insurance quote', body, ['quote', 'uae', 'travel'], sent)


@ineg(1)
def n_abandoned():
    name, al, dom = IN_HEALTH[pick(['care', 'niva', 'manipal'])][:3]
    sent = dec_day()
    body = f"""
Hi there,

You were just one step away from securing your family with {short(name)}.

Plan: {pick(['Care Supreme', 'ReAssure 2.0', 'ProHealth Prime'])}
Sum insured: Rs 10 lakh
Premium: Rs {num(money(14000, 30000, paise=False), ind=True, dec=False)}

Complete your purchase now - your proposal number {digits(10)} is saved for 3 days.
"""
    neg('n_abandoned', 'neg_abandoned_purchase', 'IN', ins_from(short(name), dom, 'hello'),
        'You left something behind', body, ['marketing', 'not_held', 'proposal'], sent)


@ineg(2)
def n_tax_cert():
    name, al, dom = IN_LIFE[pick(['hdfclife', 'absli', 'sbilife', 'tataaia'])] if R.random() < 0.6 else IN_HEALTH[pick(['star', 'niva'])][:3]
    who = person('IN')
    sent = dec_day()
    pol = digits(8)
    amt = money(10000, 90000)
    body = f"""
Dear {who},

Premium paid certificate for FY 2025-26

Please find attached the premium paid certificate for policy {pol} for the
financial year 01-Apr-2025 to 31-Mar-2026. Total premium paid during the year:
{inr(amt)}.

You may submit this certificate to your employer for tax deduction under
Section {pick(['80C', '80D'])} of the Income Tax Act, 1961.

{short(name)}
"""
    neg('n_tax_cert', 'neg_tax_proof', 'IN', ins_from(short(name), dom),
        'Premium paid certificate - FY 2025-26', body, ['tax', 'premium_word', 'statement'], sent)


@ineg(1)
def n_bonus_declaration():
    name, al, dom = IN_LIFE[pick(['hdfclife', 'sbilife', 'maxlife'])]
    sent = dec_day()
    body = f"""
Dear Policyholder,

We are pleased to announce a bonus of Rs. {num(money(9000, 48000, paise=False), ind=True, dec=False)}
crore for participating policyholders for FY 2025-26, our highest ever.

Reversionary bonus rates for your plan category range from Rs 35 to Rs 52 per
Rs 1,000 sum assured. The bonus will be added to eligible policies.

{short(name)}
"""
    neg('n_bonus_declaration', 'neg_bonus_declaration', 'IN', ins_from(short(name), dom),
        'Bonus declared for FY 2025-26', body, ['life', 'mentions_insurance'], sent)


@ineg(1)
def n_ulip_statement():
    name, al, dom = IN_LIFE[pick(['icicipru', 'hdfclife', 'bajajlife'])]
    who = person('IN')
    sent = dec_day()
    body = f"""
Dear {who},

Your unit statement as on {fdate(back(sent, 1, 10), 'dMonY')}

Policy No.: {digits(8)}
Fund: Equity Growth Fund II
Units: {R.randint(1000, 9000)}.{digits(4, False)}
NAV: {R.randint(40, 120)}.{digits(4, False)}
Fund value: Rs. {num(money(150000, 1800000, paise=True), ind=True)}

Switches made this year: 0 of 4 free switches used.

{short(name)}
"""
    neg('n_ulip_statement', 'neg_ulip_statement', 'IN', ins_from(short(name), dom, 'statements'),
        'Your ULIP unit statement', body, ['life', 'statement'], sent)


@ineg(1)
def n_policy_loan_offer():
    sent = dec_day()
    pol = digits(9)
    body = f"""
Dear Policyholder, you are eligible for a loan of up to Rs. {num(money(50000, 400000, paise=False), ind=True, dec=False)}
against your Policy No. {pol} at 9% p.a. Apply on the LIC customer portal. -LIC
"""
    neg('n_policy_loan_offer', 'neg_policy_loan_offer', 'IN', 'AX-LICIND', '', body,
        ['life', 'lic', 'loan', 'sms_style'], sent)


@ineg(1)
def n_payslip():
    who = person('IN')
    company = pick(['Nimbus Softworks Pvt Ltd', 'Kestrel Pharma Ltd'])
    sent = dec_day(1, 3)
    body = f"""
Payslip for the month of November 2026

Employee: {who} | Emp ID: {digits(5)}

Earnings                        Deductions
Basic          {num(money(60000, 120000), ind=True):>12}   Provident Fund         {num(money(7000, 14000), ind=True):>10}
HRA            {num(money(25000, 50000), ind=True):>12}   Professional Tax          200.00
Special Allow. {num(money(20000, 60000), ind=True):>12}   GMC Parental Premium   {num(money(900, 2500), ind=True):>10}
                                Income Tax             {num(money(8000, 30000), ind=True):>10}

Net pay credited to your salary account.
{company}
"""
    neg('n_payslip', 'neg_payslip', 'IN', f'Payroll <payroll@{company.split()[0].lower()}.in>',
        'Payslip for November 2026', body, ['work', 'premium_word'], sent)


@ineg(2)
def n_subscription_premium():
    svc, dom, cur = pick([('Spotify', 'spotify.com', 'AED'), ('YouTube', 'youtube.com', 'INR'),
                          ('LinkedIn', 'linkedin.com', 'AED'), ('Tinder', 'gotinder.com', 'INR')])
    country = 'AE' if cur == 'AED' else 'IN'
    sent = dec_day()
    amt = aed(money(20, 70)) if cur == 'AED' else inr(money(129, 299, paise=False))
    body = f"""
Your {svc} Premium subscription has been renewed.

Plan: {svc} Premium {pick(['Individual', 'Family', 'Career'])}
Amount charged: {amt}
Next renewal: {fdate(add_months(sent, 1), 'MonDY')}
Payment method: Visa ending in {digits(4, False)}

You can cancel any time in your account settings.
"""
    neg('n_subscription_premium', 'neg_subscription_premium', country, f'{svc} <no-reply@{dom}>',
        f'Your {svc} Premium receipt', body, ['subscription', 'premium_word', 'renewal_word'], sent)


@ineg(1)
def n_privacy_policy():
    name, al, dom = AE_INS['sukoon'] if R.random() < 0.5 else IN_GENERAL['tataaig']
    sent = dec_day()
    body = f"""
Dear Customer,

We have updated our Privacy Policy to reflect the latest data protection
regulations. The changes explain how we collect and use your personal data when
you buy or renew a policy or make a claim. The updated policy takes effect on
{fdate(ahead(sent, 10, 30))}. No action is required from you.

{short(name)}
"""
    neg('n_privacy_policy', 'neg_privacy_policy', 'AE' if 'Sukoon' in name else 'IN',
        ins_from(short(name), dom, 'privacy'), 'Update to our Privacy Policy', body,
        ['policy_word', 'mentions_insurance'], sent)


@ineg(1)
def n_expense_claim():
    who = person('AE')
    sent = dec_day()
    body = f"""
Expense report EXP-{digits(6)} has been approved

Submitted by: {who}
Report: Client visit - Abu Dhabi
Total claim: {aed(money(120, 1800))}
Approved by: {person('AE')}

Reimbursement will be included in the next payroll run.
SAP Concur
"""
    neg('n_expense_claim', 'neg_expense_claim', 'AE', 'SAP Concur <autonotification@concursolutions.com>',
        'Your expense claim has been approved', body, ['claim_word', 'work', 'approved'], sent)


@ineg(1)
def n_cashback_claim():
    sent = dec_day()
    body = f"""
Your cashback claim of AED {num(money(25, 300))} for spends at Carrefour has been
approved and will be credited to your card account within 5 working days.
-{pick(['ADCB TouchPoints', 'Mashreq Cashback', 'FAB Rewards'])}
"""
    neg('n_cashback_claim', 'neg_cashback_claim', 'AE', 'Rewards <rewards@bankmail.ae>',
        'Cashback claim approved', body, ['claim_word', 'bank', 'uae'], sent)


@ineg(1)
def n_flight_refund():
    sent = dec_day()
    body = f"""
Dear Passenger,

Your refund claim for booking ref {letters(6)} has been processed. An amount of
INR {num(money(4000, 26000))} will be refunded to your original payment method within
7 to 10 working days.

IndiGo Customer Care
"""
    neg('n_flight_refund', 'neg_flight_refund', 'IN', 'IndiGo <refunds@goindigo.in>',
        'Refund claim processed', body, ['claim_word', 'refund'], sent)


@ineg(2)
def n_warranty():
    if R.random() < 0.5:
        body = f"""
Thank you for purchasing Sharaf DG Protect.

Product: {pick(['iPhone 16 Pro 256GB', 'Samsung 65" QLED TV', 'Dyson V15 Detect'])}
Protection plan: 2 years accidental damage cover
Plan number: SDGP{digits(9)}
Amount paid: AED {num(money(150, 900))}
Start date: {fdate(dec_day())}

To raise a claim, visit any Sharaf DG store with your invoice.
"""
        neg('n_warranty', 'neg_warranty', 'AE', 'Sharaf DG <care@sharafdg.com>',
            'Your Sharaf DG Protect plan', body, ['warranty', 'uae', 'claim_word'], dec_day())
    else:
        body = f"""
Your Extended Warranty is now active.

Product: {pick(['LG 1.5 Ton Inverter AC', 'Whirlpool 265L Refrigerator', 'Sony Bravia 55 inch'])}
Plan: Croma ZipCare Extended Warranty, 3 years
Certificate no: ZC{digits(10)}
Amount paid: Rs. {num(money(1200, 6500, paise=False), ind=True, dec=False)}
Warranty start date: {fdate(dec_day())}
"""
        neg('n_warranty', 'neg_warranty', 'IN', 'Croma <noreply@croma.com>',
            'Extended warranty certificate', body, ['warranty', 'premium_word'], dec_day())


@ineg(1)
def n_gym_renewal():
    sent = dec_day()
    body = f"""
Hi {first(person('AE'))},

Your membership at {pick(['Fitness First Dubai Marina', 'GymNation Al Barsha', 'Gold\'s Gym JLT'])}
renews on {fdate(ahead(sent, 5, 20))}. Your card will be charged AED {num(money(150, 450))}.

Renewal policy: cancel 7 days before the renewal date to avoid being charged.
"""
    neg('n_gym_renewal', 'neg_membership_renewal', 'AE', 'Membership <members@fitnessclub.ae>',
        'Your membership renews soon', body, ['renewal_word', 'policy_word', 'uae'], sent)


@ineg(1)
def n_rta_registration():
    sent = dec_day()
    body = f"""
Dear Customer,

The registration of your vehicle with plate number {plate_ae()} will expire on
{fdate(ahead(sent, 10, 30))}. Please renew it through the RTA app or any
registration centre. A valid insurance policy and passed technical inspection
are required for renewal.

Roads and Transport Authority
"""
    neg('n_rta_registration', 'neg_rta_renewal', 'AE', 'RTA <noreply@rta.ae>',
        'Vehicle registration renewal reminder', body, ['renewal_word', 'mentions_insurance', 'uae', 'motor'], sent)


@ineg(1)
def n_car_service():
    sent = dec_day()
    body = f"""
Dear {first(person('IN'))},

Your {car_in()} ({reg_in()}) is due for its 30,000 km periodic service.
Book a slot at {pick(['Hyundai Motor Service, Baner', 'Maruti Arena Workshop, Velachery'])}.
Insurance renewal assistance is also available at the workshop.
"""
    neg('n_car_service', 'neg_car_service', 'IN', 'Service Reminder <service@dealer-mail.in>',
        'Your car is due for service', body, ['motor', 'mentions_insurance'], sent)


@ineg(1)
def n_hospital_appointment():
    sent = dec_day()
    body = f"""
Appointment confirmed

Doctor: Dr. {person('AE')} (Orthopaedics)
Date: {fdate(ahead(sent, 1, 7))} at 4:30 PM
Location: {pick(['Mediclinic City Hospital', 'Aster Clinic Al Barsha', 'King\'s College Hospital Dubai'])}

Please bring your Emirates ID and insurance card. Approval from your insurer may
be required for some procedures.
"""
    neg('n_hospital_appointment', 'neg_hospital_appointment', 'AE', 'Appointments <noreply@clinicmail.ae>',
        'Appointment confirmation', body, ['health', 'mentions_insurance', 'uae'], sent)


@ineg(1)
def n_card_statement():
    sent = dec_day(1, 6)
    body = f"""
Your credit card statement for November 2026

Statement date: {fdate(sent)}
Total amount due: AED {num(money(2500, 12000))}
Minimum amount due: AED {num(money(100, 600))}
Payment due date: {fdate(ahead(sent, 20, 25))}

Recent transactions
  {fdate(back(sent, 5, 20), 'd Mon Y')}  SUKOON INSURANCE PJSC DUBAI     2,184.00
  {fdate(back(sent, 5, 20), 'd Mon Y')}  CARREFOUR MOE                    312.45
  {fdate(back(sent, 5, 20), 'd Mon Y')}  ENOC 1093                        150.00
"""
    neg('n_card_statement', 'neg_card_statement', 'AE', 'Emirates NBD <statements@emiratesnbd.com>',
        'Your Emirates NBD credit card statement', body, ['statement', 'bank', 'insurer_merchant', 'uae'], sent)


@ineg(1)
def n_loan_emi():
    sent = dec_day()
    body = f"""
Dear Customer,

EMI of Rs. {num(money(18000, 65000), ind=True)} for your home loan account {digits(12)} is due on
{fdate(ahead(sent, 3, 10), 'dmy/')}. The EMI includes the monthly premium for the
loan protection insurance you opted for. Please maintain sufficient balance.

{pick(['LIC Housing Finance', 'PNB Housing Finance', 'Bajaj Housing Finance'])}
"""
    neg('n_loan_emi', 'neg_loan_emi', 'IN', 'Loan Services <loanservices@hfc-mail.in>',
        'EMI due reminder', body, ['loan', 'premium_word'], sent)


@ineg(1)
def n_kyc():
    name, al, dom = IN_LIFE[pick(['sbilife', 'kotaklife'])]
    sent = dec_day()
    body = f"""
Dear Policyholder,

As per IRDAI guidelines, please update your KYC details (PAN, Aadhaar and
address proof) for policy {digits(8)} to avoid any delay in future payouts.

Update online: https://www.{dom}/kyc

{short(name)}
"""
    neg('n_kyc', 'neg_kyc_update', 'IN', ins_from(short(name), dom), 'Update your KYC', body,
        ['kyc', 'life'], sent)


@ineg(1)
def n_regulator():
    sent = dec_day()
    body = """
Beware of spurious calls offering bonus or refunds on your insurance policy.
IRDAI does not sell insurance or announce bonuses. Register grievances at
Bima Bharosa (bimabharosa.irdai.gov.in) or call toll free 155255.
- Issued in public interest by IRDAI
"""
    neg('n_regulator', 'neg_regulator', 'IN', 'IRDAI <awareness@irdai.gov.in>',
        'Insurance awareness', body, ['regulator', 'mentions_insurance'], sent)


@ineg(1)
def n_agent_greeting():
    agent = person('IN')
    sent = dec_day(20, 22)
    body = f"""
Dear Sir/Madam,

Wishing you and your family a very happy and prosperous New Year 2027!
Thank you for your continued trust. For any policy renewals, claims or new
plans, I am always a call away.

Warm regards,
{agent}
LIC Agent | Club Member | Code {digits(7)}
"""
    neg('n_agent_greeting', 'neg_agent_greeting', 'IN',
        f'{agent} <{agent.lower().replace(" ", "")}.lic@gmail.com>',
        'Happy New Year 2027', body, ['agent', 'mentions_insurance'], sent)


@ineg(1)
def n_network_change():
    name, al, dom = AE_INS['daman'] if R.random() < 0.5 else IN_HEALTH['star'][:3]
    sent = dec_day()
    body = f"""
Important update to your provider network

From {fdate(ahead(sent, 10, 30))}, {pick(['Al Zahra Hospital', 'Saudi German Hospital', 'Columbia Asia Hospital'])}
will no longer be part of the cashless network for your plan. Planned
treatments there after this date will be on a reimbursement basis.

{short(name)}
"""
    neg('n_network_change', 'neg_network_change', 'AE' if 'Daman' in name else 'IN',
        ins_from(short(name), dom), 'Network update', body, ['health', 'mentions_insurance'], sent)


@ineg(1)
def n_open_enrolment():
    sent = dec_day()
    body = f"""
Hi,

Benefits open enrolment for 2027 is now live on the Benefits Hub. Choose your
medical plan tier, add dependants and opt in to life and dental cover by
{fdate(ahead(sent, 5, 12))}. If you do nothing, you stay on your current plan.

Total Rewards Team
"""
    neg('n_open_enrolment', 'neg_open_enrolment', 'AE', 'Total Rewards <benefits@crescentdata.ae>',
        'Open enrolment 2027 is live', body, ['work', 'employer', 'mentions_insurance', 'uae'], sent)


@ineg(1)
def n_claim_survey():
    name, al, dom = IN_GENERAL[pick(['icicilom', 'hdfcergo', 'tataaig'])]
    sent = dec_day()
    body = f"""
Hi,

Your recent claim {digits(10)} was closed. How was your experience?

Rate us from 1 to 10. It takes less than a minute.

{short(name)}
"""
    neg('n_claim_survey', 'neg_claim_survey', 'IN', ins_from(short(name), dom, 'feedback'),
        'How was your claim experience?', body, ['claim_word', 'survey'], sent)


@ineg(1)
def n_courier_insurance():
    sent = dec_day()
    body = f"""
Shipment booked: AWB {digits(11)}
From: Dubai, UAE  To: Kochi, India
Declared value: AED {num(money(400, 2500))}
Shipment insurance (1%): AED {num(money(4, 25))}
Total charges: AED {num(money(90, 280))}
"""
    neg('n_courier_insurance', 'neg_courier_insurance', 'AE', 'Aramex <noreply@aramex.com>',
        'Shipment booking confirmation', body, ['mentions_insurance', 'uae'], sent)


@ineg(1)
def n_rental_cdw():
    sent = dec_day()
    body = f"""
Booking confirmed: {pick(['Toyota Yaris', 'Nissan Sunny', 'Kia Pegas'])}
Pick-up: Dubai Airport T3, {fdate(ahead(sent, 2, 15))}
Full collision damage waiver (CDW): AED {num(money(25, 60))} per day
Total: AED {num(money(300, 1100))}
"""
    neg('n_rental_cdw', 'neg_rental_cdw', 'AE', 'Car Rental <bookings@rentalmail.ae>',
        'Your car rental booking', body, ['mentions_insurance', 'uae'], sent)


@ineg(1)
def n_pet_offer():
    sent = dec_day()
    body = """
Because pets are family too.

Insure your cat or dog against accidents, illness and third party liability
from AED 59 a month. 10% off for the first year when you buy before 31 December.
"""
    neg('n_pet_offer', 'neg_pet_offer', 'AE', 'GIG Gulf <offers@gig-gulf.com>',
        'Pet insurance - 10% off', body, ['marketing', 'not_held', 'uae'], sent)


@ineg(1)
def n_webinar():
    sent = dec_day()
    body = f"""
Join our free webinar: "Health insurance claims - what every family should know"
{fdate(ahead(sent, 3, 10), 'long')}, 7 PM IST on Zoom.
Speakers from the claims team will explain cashless, reimbursement and co-pay.
"""
    neg('n_webinar', 'neg_webinar', 'IN', 'Ditto Insurance <events@joinditto.in>',
        'Webinar invite: health insurance claims', body, ['marketing', 'claim_word'], sent)


@ineg(1)
def n_job_alert():
    sent = dec_day()
    body = """
New jobs matching your profile:
  Claims Manager - Health Insurance, Bengaluru (8-12 yrs)
  Senior Underwriter - Motor, Mumbai
  Policy Servicing Executive, Pune
View all jobs on Naukri.
"""
    neg('n_job_alert', 'neg_job_alert', 'IN', 'Naukri <jobalerts@naukri.com>',
        '3 new jobs: Claims Manager - Health Insurance', body, ['job', 'claim_word'], sent)


@ineg(1)
def n_card_benefit():
    sent = dec_day()
    body = """
Your Infinite card comes with complimentary travel insurance of up to
USD 500,000 when you book flights with the card, plus air accident cover of
AED 1,000,000. See the full terms of cover on our website.
"""
    neg('n_card_benefit', 'neg_card_benefit', 'AE', 'FAB Cards <cards@bankfab.com>',
        'Your card benefits', body, ['bank', 'mentions_insurance', 'uae', 'si_words'], sent)


@ineg(1)
def n_wellness_reward():
    sent = dec_day()
    body = f"""
Congratulations! You earned {R.randint(2, 9)}% HealthReturns this month for staying
active. Your HealthReturns balance is Rs. {num(money(400, 4800), ind=True)}, which can
be used to pay your next renewal premium.
- Activ Health by Aditya Birla Health Insurance
"""
    neg('n_wellness_reward', 'neg_wellness', 'IN', 'Activ Health <activhealth@adityabirlacapital.com>',
        'You earned HealthReturns this month', body, ['health', 'premium_word', 'renewal_word'], sent)


@ineg(1)
def n_nominee_update():
    name, al, dom = IN_LIFE[pick(['hdfclife', 'maxlife', 'tataaia'])]
    sent = dec_day()
    body = f"""
Dear Customer,

Your request for change of nominee under policy {digits(8)} has been processed.
New nominee: {person('IN')} (Spouse), 100%.

If you did not make this request, call us immediately.
{short(name)}
"""
    neg('n_nominee_update', 'neg_nominee_update', 'IN', ins_from(short(name), dom),
        'Nominee change processed', body, ['servicing', 'life'], sent)


@ineg(1)
def n_eia():
    sent = dec_day()
    body = f"""
Dear Customer,

Your e-Insurance Account (eIA) number {digits(13)} has been opened with CAMS
Insurance Repository. You can now hold your life, health and motor policies in
electronic form and view them in one place.
"""
    neg('n_eia', 'neg_eia', 'IN', 'CAMS Insurance Repository <eia@camsrepository.com>',
        'Your e-Insurance Account is open', body, ['repository', 'mentions_insurance'], sent)


@ineg(1)
def n_health_checkup():
    name, al, dom = IN_HEALTH[pick(['niva', 'care', 'star'])][:3]
    sent = dec_day()
    body = f"""
Your free annual health check-up is waiting!

As a valued policyholder you are entitled to one free preventive health
check-up this policy year. Book at any partner diagnostic centre using voucher
code HC{digits(6)}. Valid till {fdate(ahead(sent, 40, 90))}.

{short(name)}
"""
    neg('n_health_checkup', 'neg_health_checkup', 'IN', ins_from(short(name), dom, 'wellness'),
        'Book your free health check-up', body, ['health', 'servicing'], sent)


@ineg(1)
def n_proposal_medical():
    name, al, dom = IN_LIFE[pick(['icicipru', 'hdfclife', 'maxlife'])]
    sent = dec_day()
    body = f"""
Dear Applicant,

Thank you for applying for {short(name)} term insurance (application
{digits(10)}). Your medical tests are scheduled at {pick(['Thyrocare, Andheri', 'Dr Lal PathLabs, Indiranagar'])}
on {fdate(ahead(sent, 2, 6))}, 8 AM. Please come fasting.

Your policy will be issued after underwriting review.
"""
    neg('n_proposal_medical', 'neg_proposal_pending', 'IN', ins_from(short(name), dom, 'newbusiness'),
        'Medical test scheduled for your application', body, ['proposal', 'term', 'not_held'], sent)


@ineg(1)
def n_mf_statement():
    sent = dec_day(1, 8)
    body = f"""
Consolidated Account Statement for November 2026

Folio {digits(8)}/{digits(2)} | ICICI Prudential Bluechip Fund - Growth
Units: {R.randint(200, 3000)}.{digits(3, False)} | NAV: {R.randint(80, 120)}.{digits(4, False)}
Folio {digits(8)} | HDFC Balanced Advantage Fund - Growth
Units: {R.randint(100, 900)}.{digits(3, False)} | NAV: {R.randint(400, 520)}.{digits(4, False)}
"""
    neg('n_mf_statement', 'neg_mf_statement', 'IN', 'CAMS <donotreply@camsonline.com>',
        'CAS for November 2026', body, ['statement', 'mf'], sent)


@ineg(1)
def n_shareholder():
    sent = dec_day()
    body = f"""
Notice of Postal Ballot

Dear Shareholder,

{pick(['ICICI Lombard General Insurance Company Limited', 'Star Health and Allied Insurance Company Limited'])}
seeks the approval of members by postal ballot for the appointment of an
independent director. E-voting is open from {fdate(ahead(sent, 1, 5))} for 30 days.
DP ID/Client ID: IN30{digits(4)}/{digits(8)}
"""
    neg('n_shareholder', 'neg_insurer_shareholder', 'IN', 'KFin Technologies <evoting@kfintech.com>',
        'Postal ballot notice', body, ['shareholder', 'insurer_name'], sent)


@ineg(1)
def n_life_quote_ae():
    sent = dec_day()
    who = person('AE')
    body = f"""
Dear {first(who)},

As discussed, please find below the life insurance quotes for a 20 year term:

  MetLife: USD {num(money(500, 900))} per year for USD 500,000 cover
  Zurich: USD {num(money(500, 900))} per year for USD 500,000 cover

Let me know if you'd like to go ahead and I will send the application forms.

{person('AE')}
Senior Consultant, Nexus Insurance Brokers
"""
    neg('n_life_quote_ae', 'neg_quote_ready', 'AE', 'Nexus Insurance Brokers <advice@nexusadvice.com>',
        'Life insurance quotes', body, ['quote', 'uae', 'life', 'usd'], sent)


@ineg(1)
def n_switch_offer():
    sent = dec_day()
    body = """
Is your car insurance renewal coming up? Switch to Zuno and get up to 50% off
on own damage premium, plus keep your no claim bonus. Get a quote in 30 seconds.
"""
    neg('n_switch_offer', 'neg_switch_offer', 'IN', 'Zuno <offers@hizuno.com>',
        'Renewing your car insurance? Switch and save', body, ['marketing', 'renewal_word', 'motor'], sent)


@ineg(1)
def n_how_to_claim():
    sent = dec_day()
    body = """
How to make a motor claim in 3 steps

1. Report the accident to the police and get a police report.
2. Upload photos, your driving licence and Mulkiya in our app.
3. Choose a garage and we'll issue the repair order.

Keep this guide handy. Drive safe.
"""
    neg('n_how_to_claim', 'neg_how_to_claim', 'AE', 'Orient Insurance <info@alfuttaim.com>',
        'How to make a motor claim', body, ['claim_word', 'uae', 'motor'], sent)


@ineg(1)
def n_bank_crosssell():
    rm = person('IN')
    sent = dec_day()
    body = f"""
Dear Sir,

Hope you are well. As your relationship manager I wanted to share a guaranteed
savings plan from our insurance partner that gives 6.8% IRR, ideal for your
child's education goal. Premium can be Rs 1 lakh a year for 10 years.

Shall I block 15 minutes this week to walk you through it?

{rm}
Relationship Manager, Imperia, HDFC Bank
"""
    neg('n_bank_crosssell', 'neg_bank_crosssell', 'IN', f'{rm} <{rm.lower().replace(" ", ".")}@hdfcbank.com>',
        'Savings plan for your child', body, ['bank', 'not_held', 'marketing'], sent)


@ineg(1)
def n_proposal_declined():
    name, al, dom = IN_LIFE[pick(['tataaia', 'pnbmet', 'canara'])]
    sent = dec_day()
    body = f"""
Dear Applicant,

We regret to inform you that we are unable to offer insurance cover on your
application {digits(10)} based on the medical reports. The premium deposit of
{inr(money(9000, 30000))} will be refunded within 7 working days.

{short(name)}
"""
    neg('n_proposal_declined', 'neg_proposal_declined', 'IN', ins_from(short(name), dom, 'newbusiness'),
        'Update on your application', body, ['proposal', 'refund', 'not_held'], sent)


@ineg(1)
def n_premium_calculator():
    sent = dec_day()
    body = f"""
Your premium estimate

Age: 34 | Cover: Rs 1 Cr | Term: 30 years
Estimated annual premium: Rs {num(money(11000, 16000, paise=False), ind=True, dec=False)} (incl. GST)

This is only an estimate. The final premium depends on underwriting.
"""
    neg('n_premium_calculator', 'neg_premium_estimate', 'IN', 'Policybazaar <noreply@policybazaar.com>',
        'Your term insurance premium estimate', body, ['quote', 'term', 'premium_word'], sent)


@ineg(1)
def n_motor_renewal_forwarded_ad():
    sent = dec_day()
    body = """
Fwd from the building WhatsApp group:

Car insurance renewal camp this Saturday at the clubhouse, 10am-2pm. Agents
from three insurers will be there with quotes. Bring your RC and old policy.
"""
    neg('n_motor_renewal_forwarded_ad', 'neg_community_ad', 'IN', 'Society Office <office@greenmeadows-society.in>',
        'Fwd: Car insurance renewal camp', body, ['forward', 'renewal_word', 'motor'], sent)


@ineg(1)
def n_motor_quote_in():
    sent = dec_day()
    rows = '\n'.join(f'  {short(IN_GENERAL[k][0])}: Rs {num(money(6000, 19000, paise=False), ind=True, dec=False)}'
                     for k in R.sample(['icicilom', 'bajajgen', 'digit', 'acko', 'tataaig'], 3))
    body = f"""
Hi {first(person('IN'))},

Here are the best car insurance quotes for {reg_in()}:

{rows}

IDV Rs {num(money(400000, 900000, paise=False, step=1000), ind=True, dec=False)}. Quotes valid till today midnight.
"""
    neg('n_motor_quote_in', 'neg_motor_quote', 'IN', 'InsuranceDekho <quotes@insurancedekho.com>',
        'Car insurance quotes for your car', body, ['quote', 'motor'], sent)


@ineg(1)
def n_domain_renewal():
    sent = dec_day()
    body = f"""
Your domain {pick(['kulkarni-family.in', 'pixelhaus.ae', 'mytravelnotes.com'])} will auto-renew on
{fdate(ahead(sent, 5, 25))} for USD {num(money(12, 40))}. Renewal policy and pricing are on
your account page.
"""
    neg('n_domain_renewal', 'neg_domain_renewal', 'AE', 'GoDaddy <renewals@godaddy.com>',
        'Your domain renews soon', body, ['renewal_word', 'policy_word'], sent)


@ineg(1)
def n_hr_claims_deadline():
    sent = dec_day()
    body = """
Hi all,

Reminder: reimbursement claims under the 2026 medical policy must be submitted
to the TPA by 31 January 2027. Claims received after that date cannot be
processed by the insurer.

HR Team
"""
    neg('n_hr_claims_deadline', 'neg_hr_reminder', 'AE', 'HR Team <hr@falconridge.ae>',
        'Submit 2026 medical claims by 31 January', body, ['work', 'claim_word', 'uae'], sent)


@ineg(1)
def n_wording_update():
    name, al, dom = IN_HEALTH[pick(['niva', 'manipal', 'abhi'])][:3]
    sent = dec_day()
    body = f"""
Dear Customer,

Changes to the policy wording of your plan

Following IRDAI approval, the following changes will apply from your next
renewal: the moratorium period reduces from 8 years to 5 years, and AYUSH
treatment is covered up to the sum insured. The revised policy wording is
available on our website.

{short(name)}
"""
    neg('n_wording_update', 'neg_wording_update', 'IN', ins_from(short(name), dom),
        'Important changes to your policy wording', body, ['servicing', 'health', 'renewal_word'], sent)


@ineg(1)
def n_lic_new_plan():
    sent = dec_day()
    body = """
LIC launches Jeevan Utsav Single Premium - guaranteed lifelong income from
year 5. Contact your agent or visit licindia.in. -LIC
"""
    neg('n_lic_new_plan', 'neg_plan_launch', 'IN', 'VK-LICIND', '', body,
        ['marketing', 'lic', 'sms_style', 'not_held'], sent)


@ineg(1)
def n_otp_login():
    name, al, dom = AE_INS[pick(['sukoon', 'gig', 'adnic'])]
    sent = dec_day()
    body = f"""
Your verification code for the {short(name)} customer portal is {digits(6)}.
It expires in 10 minutes. If you did not try to sign in, please ignore this e-mail.
"""
    neg('n_otp_login', 'neg_otp', 'AE', ins_from(short(name), dom, 'verify'),
        'Your verification code', body, ['otp', 'uae'], sent)


@ineg(1)
def n_spam_bonus():
    sent = dec_day()
    body = f"""
Dear Policy Holder your pending bonus of Rs.{num(money(30000, 90000, paise=False), ind=True, dec=False)}
is ready for release. Call {pick(['9XXXX', '8XXXX'])}{digits(5, False)} to claim before 31st Dec. Insurance Claim Dept.
"""
    neg('n_spam_bonus', 'neg_spam', 'IN', '+91 7XXXX{0}'.format(digits(5, False)), '', body,
        ['spam', 'claim_word', 'sms_style'], sent)


# ============================================================ banks

# key: (name, aliases, domain, sms header, country or None for global)
BANKS = {
    'sbi': ('State Bank of India', ['sbi', 'state bank of india', 'state bank'], 'sbi.co.in', 'SBIINB', 'IN'),
    'hdfc': ('HDFC Bank', ['hdfc bank'], 'hdfcbank.net', 'HDFCBK', 'IN'),
    'icici': ('ICICI Bank', ['icici bank', 'icici'], 'icicibank.com', 'ICICIT', 'IN'),
    'axis': ('Axis Bank', ['axis bank', 'axis'], 'axisbank.com', 'AXISBK', 'IN'),
    'kotak': ('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'kotak.com', 'KOTAKB', 'IN'),
    'pnb': ('Punjab National Bank', ['punjab national bank', 'pnb'], 'pnb.co.in', 'PNBSMS', 'IN'),
    'bob': ('Bank of Baroda', ['bank of baroda', 'bob'], 'bankofbaroda.com', 'BOBTXN', 'IN'),
    'canara': ('Canara Bank', ['canara bank', 'canara'], 'canarabank.com', 'CANBNK', 'IN'),
    'union': ('Union Bank of India', ['union bank of india', 'union bank'], 'unionbankofindia.bank', 'UBININ', 'IN'),
    'indian': ('Indian Bank', ['indian bank'], 'indianbank.co.in', 'INDBNK', 'IN'),
    'boi': ('Bank of India', ['bank of india'], 'bankofindia.co.in', 'BOIIND', 'IN'),
    'central': ('Central Bank of India', ['central bank of india', 'central bank'], 'centralbank.co.in', 'CBOIMS', 'IN'),
    'iob': ('Indian Overseas Bank', ['indian overseas bank', 'iob'], 'iob.in', 'IOBCHN', 'IN'),
    'uco': ('UCO Bank', ['uco bank', 'uco'], 'ucobank.in', 'UCOBNK', 'IN'),
    'mahabank': ('Bank of Maharashtra', ['bank of maharashtra', 'mahabank'], 'bankofmaharashtra.in', 'MAHABK', 'IN'),
    'idfc': ('IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'], 'idfcfirstbank.com', 'IDFCFB', 'IN'),
    'indusind': ('IndusInd Bank', ['indusind bank', 'indusind'], 'indusind.com', 'INDUSB', 'IN'),
    'yes': ('Yes Bank', ['yes bank'], 'yesbank.in', 'YESBNK', 'IN'),
    'federal': ('Federal Bank', ['federal bank'], 'federalbank.co.in', 'FEDBNK', 'IN'),
    'sib': ('South Indian Bank', ['south indian bank'], 'sib.bank.in', 'SIBSMS', 'IN'),
    'kvb': ('Karur Vysya Bank', ['karur vysya bank', 'kvb'], 'kvb.co.in', 'KVBANK', 'IN'),
    'rbl': ('RBL Bank', ['rbl bank', 'rbl'], 'rblbank.com', 'RBLBNK', 'IN'),
    'au': ('AU Small Finance Bank', ['au small finance bank', 'au bank', 'au sfb'], 'aubank.in', 'AUBANK', 'IN'),
    'equitas': ('Equitas Small Finance Bank', ['equitas'], 'equitasbank.com', 'EQUTAS', 'IN'),
    'ujjivan': ('Ujjivan Small Finance Bank', ['ujjivan'], 'ujjivansfb.in', 'UJJIVN', 'IN'),
    'suryoday': ('Suryoday Small Finance Bank', ['suryoday'], 'suryodaybank.com', 'SURYDY', 'IN'),
    'unity': ('Unity Small Finance Bank', ['unity small finance bank', 'unity bank', 'unity'], 'theunitybank.com', 'UNTYSF', 'IN'),
    'utkarsh': ('Utkarsh Small Finance Bank', ['utkarsh'], 'utkarsh.bank', 'UTKSFB', 'IN'),
    'jana': ('Jana Small Finance Bank', ['jana small finance bank', 'jana'], 'janabank.com', 'JANABK', 'IN'),
    'saraswat': ('Saraswat Co-operative Bank Ltd.', ['saraswat'], 'saraswatbank.com', 'SARASW', 'IN'),
    'cosmos': ('The Cosmos Co-operative Bank Ltd.', ['cosmos'], 'cosmosbank.com', 'COSMOS', 'IN'),
    'svc': ('SVC Co-operative Bank Ltd.', ['svc'], 'svcbank.com', 'SVCBNK', 'IN'),
    'bajajfin': ('Bajaj Finance Limited', ['bajaj finance'], 'bajajfinserv.in', 'BAJFIN', 'IN'),
    'shriram': ('Shriram Finance Limited', ['shriram finance', 'shriram'], 'shriramfinance.in', 'SHRIRM', 'IN'),
    'mahfin': ('Mahindra & Mahindra Financial Services Limited', ['mahindra finance', 'mahindra'], 'mahindrafinance.com', 'MMFSL', 'IN'),
    'sundaram': ('Sundaram Finance Limited', ['sundaram finance'], 'sundaramfinance.in', 'SUNFIN', 'IN'),
    'pnbhfl': ('PNB Housing Finance Limited', ['pnb housing'], 'pnbhousing.com', 'PNBHFL', 'IN'),
    'lichfl': ('LIC Housing Finance Limited', ['lic housing finance', 'lic hfl'], 'lichousing.com', 'LICHFL', 'IN'),
    'enbd': ('Emirates NBD', ['emirates nbd'], 'emiratesnbd.com', 'EmiratesNBD', 'AE'),
    'fab': ('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'bankfab.com', 'FAB', 'AE'),
    'adcb': ('Abu Dhabi Commercial Bank', ['adcb', 'abu dhabi commercial bank'], 'adcb.com', 'ADCBAlert', 'AE'),
    'mashreq': ('Mashreq Bank', ['mashreq'], 'mashreq.com', 'MASHREQ', 'AE'),
    'dib': ('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'dib.ae', 'DIB', 'AE'),
    'adib': ('Abu Dhabi Islamic Bank', ['adib', 'abu dhabi islamic bank'], 'adib.ae', 'ADIB', 'AE'),
    'ei': ('Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae', 'EI', 'AE'),
    'rak': ('RAKBANK', ['rakbank', 'rak bank', 'national bank of ras al khaimah'], 'rakbank.ae', 'RAKBANK', 'AE'),
    'cbd': ('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'cbd.ae', 'CBD', 'AE'),
    'nbf': ('National Bank of Fujairah', ['national bank of fujairah', 'nbf'], 'nbf.ae', 'NBF', 'AE'),
    'shib': ('Sharjah Islamic Bank', ['sharjah islamic bank'], 'sib.ae', 'SIB', 'AE'),
    'ajman': ('Ajman Bank', ['ajman bank'], 'ajmanbank.ae', 'AjmanBank', 'AE'),
    'wio': ('Wio Bank', ['wio'], 'wio.io', 'Wio', 'AE'),
    'hsbc': ('HSBC', ['hsbc'], 'hsbc.ae', 'HSBC', None),
    'citi': ('Citibank', ['citibank', 'citi'], 'citi.com', 'Citi', None),
    'scb': ('Standard Chartered', ['standard chartered'], 'sc.com', 'StanChart', None),
}


SIGN = {'SBIINB': 'SBI', 'HDFCBK': 'HDFC Bank', 'ICICIT': 'ICICI Bank', 'AXISBK': 'Axis Bank',
        'KOTAKB': 'Kotak Bank', 'PNBSMS': 'PNB', 'BOBTXN': 'Bank of Baroda', 'CANBNK': 'Canara Bank',
        'UBININ': 'Union Bank of India', 'INDBNK': 'Indian Bank', 'BOIIND': 'Bank of India',
        'CBOIMS': 'Central Bank of India', 'IOBCHN': 'IOB', 'UCOBNK': 'UCO Bank',
        'MAHABK': 'Bank of Maharashtra', 'AUBANK': 'AU Bank', 'FEDBNK': 'Federal Bank',
        'YESBNK': 'Yes Bank', 'INDUSB': 'IndusInd Bank', 'IDFCFB': 'IDFC FIRST Bank',
        'EQUTAS': 'Equitas SFB', 'UJJIVN': 'Ujjivan SFB', 'SURYDY': 'Suryoday SFB'}


def bank(k):
    return BANKS[k]


def sign(hdr):
    return SIGN.get(hdr, hdr)


def maturity_value(principal, rate_bps, days, payout='cumulative'):
    """Quarterly compounding, Indian bank convention; rounded to the rupee."""
    if payout != 'cumulative':
        return principal
    r = rate_bps / 10000
    q = days / 91.25
    v = principal * (1 + r / 4) ** q
    return int(round(v / 100)) * 100


def simple_value(principal, rate_bps, days):
    v = principal * (1 + rate_bps / 10000 * days / 365)
    return int(round(v))


def pct(bps, style=None):
    style = style or pick(['%', '% p.a.', ' % p.a.', '%p.a.', '% per annum'])
    s = f'{bps / 100:.2f}'
    if R.random() < 0.3 and s.endswith('0'):
        s = s[:-1]
    return s + style


def tenure_days():
    return pick([(91, '91 days'), (180, '180 days'), (365, '1 year'), (400, '400 days'),
                 (444, '444 days'), (555, '555 days'), (730, '2 years'),
                 (1095, '3 years'), (1825, '5 years'), (390, '1 year 25 days'),
                 (456, '15 months')])


def fd_no(n=None):
    n = n or pick([11, 12, 14, 15, 16])
    return digits(n)


def dep_from(k, local=None):
    name, al, dom, hdr, c = bank(k)
    local = local or pick(['alerts', 'noreply', 'customercare', 'deposits', 'e-advice'])
    return f'{name} <{local}@{dom}>'


def inr_rate():
    return pick([600, 625, 650, 670, 675, 700, 710, 725, 740, 750, 760, 775, 790, 800, 825, 850, 875, 900])


def aed_rate():
    return pick([250, 275, 300, 325, 350, 375, 390, 400, 410, 425, 450])


def usd_rate():
    return pick([375, 400, 425, 450, 475, 500, 515])


# ============================================================ FD opened


def dlab(kind, k, country_says_uae=False, **f):
    name, al, dom, hdr, c = bank(k)
    country = c if c else ('AE' if country_says_uae else None)
    return D(kind, name, al, country=country, **f)


@dpos(2)
def o_sbi_etdr():
    who = person('IN')
    start = dec_day()
    days, ten = tenure_days()
    mat = start + dt.timedelta(days=days)
    p = money(50000, 1500000, paise=False, step=1000)
    rate = inr_rate()
    mv = maturity_value(p, rate, days)
    no = fd_no(11)
    acct, _ = acct_mask()
    body = f"""
Dear {who},

You have successfully opened an e-TDR through SBI Online.

Account Type      : TERM DEPOSIT (e-TDR)
Account Number    : {'X' * 7}{no[-4:]}
Date of Deposit   : {fdate(start, 'dmy/')}
Deposit Amount    : INR {num(p)}
Rate of Interest  : {pct(rate, '%')}
Period            : {ten}
Maturity Date     : {fdate(mat, 'dmy/')}
Maturity Value    : INR {num(mv)}
Debit Account     : {acct}

The e-receipt is available under e-TDR/e-STDR > Print/View in Internet Banking.

Regards,
State Bank of India
"""
    dep_case('o_sbi_etdr', 'opened', 'IN', 'SBI Online <donotreply.sbionline@sbi.co.in>',
             'e-TDR opened successfully', body,
             dlab('opened', 'sbi', currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['psu', 'table', 'masked'], rcv(start, 'IN'))


@dpos(2)
def o_hdfc_booking():
    who = person('IN')
    start = dec_day()
    days, ten = tenure_days()
    mat = start + dt.timedelta(days=days)
    p = money(25000, 900000, paise=False, step=500)
    rate = inr_rate()
    mv = maturity_value(p, rate, days)
    no = fd_no(14)
    body = f"""
Dear {who},

Thank you for booking a Fixed Deposit with HDFC Bank. Your deposit details are:

Fixed Deposit No.      : {no[:4]}XXXXXX{no[-4:]}
Deposit Amount         : Rs. {num(p, ind=True)}
Value Date             : {fdate(start, 'dMonY')}
Tenure                 : {ten}
Interest Rate          : {pct(rate)}
Maturity Date          : {fdate(mat, 'dMonY')}
Maturity Amount        : Rs. {num(mv, ind=True)}
Interest Payout        : On maturity (reinvestment)
Maturity Instruction   : {pick(['Auto renew principal and interest', 'Credit to savings account'])}

Interest on your Fixed Deposit is subject to TDS as per the Income Tax Act. Submit
Form 15G/15H if eligible.

Warm Regards,
HDFC Bank
"""
    dep_case('o_hdfc_booking', 'opened', 'IN', dep_from('hdfc', 'alerts'),
             pick(['Fixed Deposit booked successfully', f'Your FD No. XXXXXX{no[-4:]} is booked']),
             body,
             dlab('opened', 'hdfc', currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['private', 'table'], rcv(start, 'IN'))


@dpos(2)
def o_icici_axis_advice():
    k = pick(['icici', 'axis', 'kotak', 'idfc', 'indusind', 'yes', 'rbl'])
    name = bank(k)[0]
    who = person('IN')
    start = dec_day()
    days, ten = tenure_days()
    mat = start + dt.timedelta(days=days)
    p = money(10000, 600000, paise=False, step=1000)
    rate = inr_rate()
    mv = maturity_value(p, rate, days)
    no = fd_no(12)
    body = f"""
Dear Customer,

Fixed Deposit Advice

We are pleased to confirm the opening of your fixed deposit as per details below.

Customer name: {who}
Deposit account no.: ********{no[-4:]}
Principal: INR {num(p, ind=True)}
Start date: {fdate(start, 'd Mon Y')}
Period: {ten}
ROI: {pct(rate, '% p.a.')}
Maturity date: {fdate(mat, 'd Mon Y')}
Maturity value: INR {num(mv, ind=True)}

Note: Premature withdrawal is subject to a penalty as per the bank's policy.

Sincerely,
{name}
"""
    dep_case('o_icici_axis_advice', 'opened', 'IN', dep_from(k),
             pick(['Fixed Deposit Advice', f'FD opened in your {name} account']), body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['private', 'advice'], rcv(start, 'IN'))


@dpos(3)
def o_psu_sms():
    k = pick(['pnb', 'bob', 'canara', 'union', 'indian', 'boi', 'central', 'uco', 'mahabank'])
    name, al, dom, hdr, c = bank(k)
    start = dec_day()
    days, ten = tenure_days()
    mat = start + dt.timedelta(days=days)
    p = money(10000, 800000, paise=False, step=1000)
    rate = inr_rate()
    no = fd_no(14)
    sb = digits(4, False)
    v = R.randint(0, 2)
    word = pick(['TDR', 'STDR', 'FD', 'Term Deposit'])
    if v == 0:
        body = (f"Dear Customer, {word} A/c XX{no[-4:]} opened for Rs.{num(p, ind=True)} on "
                f"{fdate(start, 'dmy-')} @ {pct(rate, '%')} by debit to SB A/c XX{sb}. "
                f"Maturity date {fdate(mat, 'dmy-')}. -{sign(hdr)}")
        tags = ['psu', 'sms_style', 'two_accounts']
        lab = dict(principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat))
    elif v == 1:
        body = (f"प्रिय ग्राहक, आपका सावधि जमा खाता XX{no[-4:]} रु.{num(p, ind=True)} से "
                f"दिनांक {fdate(start, 'dmy/')} को खोला गया। Dear Customer, your Term Deposit "
                f"A/c XX{no[-4:]} for Rs.{num(p, ind=True)} opened on {fdate(start, 'dmy/')}, "
                f"ROI {pct(rate, '%')}, maturity {fdate(mat, 'dmy/')}. -{sign(hdr)}")
        tags = ['psu', 'sms_style', 'bilingual']
        lab = dict(principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat))
    else:
        mv = maturity_value(p, rate, days)
        body = (f"{name}: Deposit a/c ending {no[-4:]} created. Amt Rs {num(p, ind=True)}, "
                f"Int {pct(rate, '%')}, Mat dt {fdate(mat, 'dMonY')}, Mat amt Rs {num(mv, ind=True)}.")
        tags = ['psu', 'sms_style', 'terse']
        lab = dict(principal_minor=p, rate_bps=rate, matures_on=iso(mat), maturity_amount_minor=mv)
    dep_case('o_psu_sms', 'opened', 'IN', f'{pick(["AD", "VM", "JD", "BZ"])}-{hdr}', '', body,
             dlab('opened', k, currency='INR', last4=no[-4:], **lab),
             tags, rcv(start, 'IN'))


@dpos(2)
def o_sfb_sms():
    k = pick(['au', 'equitas', 'ujjivan', 'suryoday', 'unity', 'utkarsh', 'jana'])
    name, al, dom, hdr, c = bank(k)
    start = dec_day()
    days, ten = tenure_days()
    mat = start + dt.timedelta(days=days)
    p = money(10000, 500000, paise=False, step=1000)
    rate = pick([775, 800, 825, 850, 875, 900, 910, 925])
    no = fd_no(12)
    body = (f"Your FD of Rs {num(p, ind=True, dec=False)} with {name} is booked. FD No: XXXX{no[-4:]}, "
            f"Rate: {pct(rate, '%')} p.a., Tenure: {ten}, Maturity on {fdate(mat, 'd Mon Y')}. "
            f"Deposits are insured by DICGC up to Rs 5 lakh.")
    dep_case('o_sfb_sms', 'opened', 'IN', f'VK-{hdr}', '', body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  matures_on=iso(mat), last4=no[-4:]),
             ['sfb', 'sms_style', 'dicgc_line'], rcv(start, 'IN'))


@dpos(1)
def o_senior():
    k = pick(['sbi', 'bob', 'canara', 'kotak', 'icici'])
    name = bank(k)[0]
    who = person('IN')
    start = dec_day()
    days, ten = pick([(730, '2 years'), (1095, '3 years'), (1825, '5 years')])
    mat = start + dt.timedelta(days=days)
    p = money(200000, 1500000, paise=False, step=5000)
    base = inr_rate()
    eff = base + 50
    mv = maturity_value(p, eff, days)
    no = fd_no(12)
    body = f"""
Dear {who},

Senior Citizen Fixed Deposit - opening confirmation

Deposit number          : ......{no[-4:]}
Amount                  : Rs. {num(p, ind=True)}
Date of deposit         : {fdate(start)}
Card rate               : {pct(base, '% p.a.')}
Additional senior citizen rate : 0.50% p.a.
Effective rate          : {pct(eff, '% p.a.')}
Maturity date           : {fdate(mat)}
Maturity amount         : Rs. {num(mv, ind=True)}

{name}
"""
    dep_case('o_senior', 'opened', 'IN', dep_from(k), 'Senior Citizen FD opened', body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=eff,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['senior_citizen', 'two_rates'], rcv(start, 'IN'))


@dpos(1)
def o_tax_saver():
    k = pick(['hdfc', 'axis', 'sbi', 'federal'])
    name = bank(k)[0]
    start = dec_day()
    mat = add_years(start, 5)
    p = pick([5000000, 10000000, 15000000, 7500000])
    rate = pick([650, 675, 700, 725])
    no = fd_no(13)
    body = f"""
Dear Customer,

Your Tax Saver Fixed Deposit has been opened. This deposit has a lock-in period
of 5 years and qualifies for deduction under Section 80C.

Deposit No: XXXXXXXXX{no[-4:]}
Amount: INR {num(p, ind=True)}
Opened on: {fdate(start)}
Interest rate: {pct(rate)}
Maturity date: {fdate(mat)}

{name}
"""
    dep_case('o_tax_saver', 'opened', 'IN', dep_from(k), 'Tax Saver FD opened', body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['tax_saver', '80c_words'], rcv(start, 'IN'))


@dpos(2)
def o_nbfc_fdr():
    k = pick(['bajajfin', 'shriram', 'mahfin', 'sundaram', 'pnbhfl', 'lichfl'])
    name = bank(k)[0]
    who = person('IN')
    start = dec_day()
    months = pick([12, 18, 24, 36, 44, 60])
    mat = add_months(start, months)
    p = money(25000, 1000000, paise=False, step=5000)
    rate = pick([725, 750, 770, 785, 805, 820, 840, 860])
    mv = maturity_value(p, rate, (mat - start).days)
    no = f'{letters(2)}{digits(9)}'
    body = f"""
Dear {who},

Fixed Deposit Receipt (FDR) - Cumulative Scheme

FDR Number            : {no}
Name of Depositor     : {who}
Amount Deposited      : ₹ {num(p, ind=True)}
Date of Deposit       : {fdate(start, 'dmy-')}
Period                : {months} months
Rate of Interest      : {pct(rate, '% p.a.')} (compounded annually)
Date of Maturity      : {fdate(mat, 'dmy-')}
Maturity Amount       : ₹ {num(mv, ind=True)}

Deposits with NBFCs are not insured by DICGC. The company is rated
{pick(['CRISIL AAA/Stable', 'ICRA AA+ (Stable)', '[ICRA]AAA(Stable)'])} for its fixed deposit programme.

{name}
"""
    dep_case('o_nbfc_fdr', 'opened', 'IN', dep_from(k, 'fd.services'),
             pick(['Your Fixed Deposit Receipt', f'FDR {no} issued']), body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=last4(no)),
             ['nbfc', 'fdr', 'rating_line'], rcv(start, 'IN'))


@dpos(2)
def o_marketplace():
    app, adom = pick([('Stable Money', 'stablemoney.in'), ('Upswing', 'upswing.one'),
                      ('Groww', 'groww.in')])
    k = pick(['suryoday', 'unity', 'utkarsh', 'shriram', 'jana', 'equitas'])
    name = bank(k)[0]
    start = dec_day()
    days, ten = pick([(365, '12 months'), (540, '18 months'), (730, '24 months'), (1095, '36 months')])
    mat = start + dt.timedelta(days=days)
    p = money(10000, 300000, paise=False, step=1000)
    rate = pick([825, 850, 875, 900, 910, 925, 950])
    mv = maturity_value(p, rate, days)
    no = fd_no(12)
    body = f"""
Hi {first(person('IN'))},

Your FD is booked!

Bank: {name}
Amount: ₹{num(p, ind=True, dec=False)}
Interest: {pct(rate, '% p.a.')}
Tenure: {ten}
Booked on: {fdate(start, 'd Mon Y')}
Matures on: {fdate(mat, 'd Mon Y')}
Maturity amount: ₹{num(mv, ind=True, dec=False)}
FD account no.: XXXX{no[-4:]}

Your money is held directly with {name} and insured up to ₹5 lakh by DICGC.
{app} is a distribution platform and does not hold your funds.

Earn up to 9.50% on your next FD with our partner banks.

Team {app}
"""
    dep_case('o_marketplace', 'opened', 'IN', f'{app} <hello@{adom}>',
             pick(['Your FD is booked', f'FD booked with {name}']), body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['marketplace', 'upsell_rate', 'sfb'], rcv(start, 'IN'))


@dpos(1)
def o_coop():
    k = pick(['saraswat', 'cosmos', 'svc'])
    name = bank(k)[0]
    who = person('IN')
    start = dec_day()
    days, ten = tenure_days()
    mat = start + dt.timedelta(days=days)
    p = money(25000, 500000, paise=False, step=1000)
    rate = inr_rate()
    no = fd_no(15)
    body = f"""
Dear Member,

We confirm the opening of your Fixed Deposit with {name}.

Name          : {who}
FD A/c No.    : {no[:3]}XXXXXXXX{no[-4:]}
Amount        : Rs. {num(p, ind=True)}
Date          : {fdate(start, 'dmy/')}
Rate          : {pct(rate, '%')}
Due Date      : {fdate(mat, 'dmy/')}

Branch: {pick(['Dadar (W)', 'Shivajinagar', 'Malleshwaram', 'Thane (W)'])}
"""
    dep_case('o_coop', 'opened', 'IN', dep_from(k), 'Fixed deposit opened', body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['coop', 'due_date_word'], rcv(start, 'IN'))


@dpos(2)
def o_enbd():
    k = pick(['enbd', 'fab', 'cbd', 'nbf'])
    name = bank(k)[0]
    who = person('AE')
    start = dec_day()
    months = pick([1, 3, 6, 12])
    mat = add_months(start, months)
    p = money(10000, 600000, paise=False, step=1000)
    rate = aed_rate()
    interest = simple_value(p, rate, (mat - start).days) - p
    no = fd_no(13)
    body = f"""
Dear {who},

Your Fixed Deposit has been booked successfully.

Deposit number      : {no[:3]}XXXXXX{no[-4:]}
Currency            : AED
Amount              : {num(p)}
Interest rate       : {pct(rate, '% p.a.')}
Tenor               : {months} month{'s' if months > 1 else ''}
Value date          : {fdate(start)}
Maturity date       : {fdate(mat)}
Interest at maturity: AED {num(interest)}

Thank you for banking with us.
{name}
"""
    dep_case('o_enbd', 'opened', 'AE', dep_from(k),
             pick(['Fixed Deposit confirmation', 'Your deposit has been booked']), body,
             dlab('opened', k, currency='AED', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['uae', 'currency_row', 'interest_only'], rcv(start, 'AE'))


@dpos(2)
def o_islamic_ae():
    k = pick(['dib', 'adib', 'ei', 'shib', 'ajman'])
    name = bank(k)[0]
    who = person('AE')
    start = dec_day()
    months = pick([3, 6, 12, 24])
    mat = add_months(start, months)
    p = money(20000, 800000, paise=False, step=5000)
    rate = aed_rate()
    product = pick(['Wakala Deposit', 'Mudaraba Term Investment Deposit', 'Term Investment Account'])
    no = fd_no(12)
    body = f"""
Dear {who},

{product} - confirmation

We confirm the booking of your {product} with {name}.

Deposit reference   : ******{no[-4:]}
Investment amount   : {aed(p, 'AED ')}
Investment period   : {months} months
Start date          : {fdate(start)}
Maturity date       : {fdate(mat)}
Expected profit rate: {pct(rate, '% p.a.')}

The expected profit rate is indicative and not guaranteed. Actual profit will be
distributed at maturity as per the Shari'a principles.

{name}
"""
    dep_case('o_islamic_ae', 'opened', 'AE', dep_from(k),
             f'{product} booked', body,
             dlab('opened', k, currency='AED', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['uae', 'islamic', 'expected_profit'], rcv(start, 'AE'))


@dpos(2)
def o_ae_sms():
    k = pick(['mashreq', 'adcb', 'rak', 'wio', 'enbd'])
    name, al, dom, hdr, c = bank(k)
    start = dec_day()
    months = pick([3, 6, 12])
    mat = add_months(start, months)
    p = money(5000, 300000, paise=False, step=500)
    rate = aed_rate()
    no = fd_no(12)
    body = (f"Your Fixed Deposit no. XXX{no[-4:]} of AED {num(p)} has been booked at "
            f"{pct(rate, '% p.a.')} maturing on {fdate(mat, 'd Mon Y')}. -{short(name)}")
    dep_case('o_ae_sms', 'opened', 'AE', hdr, '', body,
             dlab('opened', k, currency='AED', principal_minor=p, rate_bps=rate,
                  matures_on=iso(mat), last4=no[-4:]),
             ['uae', 'sms_style'], rcv(start, 'AE'))


@dpos(2)
def o_global_bank():
    k = pick(['hsbc', 'citi', 'scb'])
    name = bank(k)[0]
    who = person('AE')
    start = dec_day()
    months = pick([3, 6, 12])
    mat = add_months(start, months)
    p = money(20000, 500000, paise=False, step=1000)
    rate = aed_rate()
    says = R.random() < 0.5
    no = fd_no(12)
    body = f"""
Dear {who},

Time deposit placement confirmation

Account: Time Deposit ****{no[-4:]}
Principal: AED {num(p)}
Rate: {pct(rate, '% p.a.')}
Start date: {fdate(start)}
Maturity date: {fdate(mat)}

{name}{' UAE' if says else ''}
{"Issued by " + name + " Middle East Limited, U.A.E branch, regulated by the Central Bank of the UAE." if says else "Please do not reply to this e-mail."}
"""
    dep_case('o_global_bank', 'opened', 'AE', dep_from(k),
             'Time deposit placement confirmation', body,
             dlab('opened', k, country_says_uae=says, currency='AED', principal_minor=p,
                  rate_bps=rate, start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['global_bank', 'uae_word' if says else 'no_country_word'], rcv(start, 'AE'))


@dpos(1)
def o_fcnr():
    k = pick(['sbi', 'icici', 'hdfc', 'federal', 'sib'])
    name = bank(k)[0]
    who = person('AE')
    start = dec_day()
    years = pick([1, 2, 3])
    mat = add_years(start, years)
    p = money(10000, 120000, paise=False, step=500)
    rate = usd_rate()
    no = fd_no(14)
    body = f"""
Dear {who},

Your FCNR (B) deposit has been opened.

Deposit No.: XXXXXXXXXX{no[-4:]}
Currency: USD
Amount: USD {num(p)}
Rate of interest: {pct(rate, '% p.a.')}
Period: {years} year{'s' if years > 1 else ''}
Date of deposit: {fdate(start, 'dmy/')}
Maturity date: {fdate(mat, 'dmy/')}

Interest on FCNR (B) deposits is exempt from income tax in India for NRIs.

NRI Services, {name}
"""
    dep_case('o_fcnr', 'opened', 'IN', dep_from(k, 'nri.services'), 'FCNR (B) deposit opened',
             body,
             dlab('opened', k, currency='USD', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['nri', 'fcnr', 'usd'], rcv(start, 'AE'))


@dpos(1)
def o_fab_usd():
    k = pick(['fab', 'enbd', 'adcb'])
    name = bank(k)[0]
    start = dec_day()
    months = pick([3, 6, 12])
    mat = add_months(start, months)
    p = money(5000, 200000, paise=False, step=500)
    rate = usd_rate()
    no = fd_no(12)
    body = f"""
Dear Customer,

Your USD fixed deposit is confirmed.

Deposit no.: ...{no[-4:]}
Amount: USD {num(p)}
Interest rate: {pct(rate, '% p.a.')}
Value date: {fdate(start)}
Maturity date: {fdate(mat)}

{name}
"""
    dep_case('o_fab_usd', 'opened', 'AE', dep_from(k), 'USD fixed deposit confirmation', body,
             dlab('opened', k, currency='USD', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['uae', 'usd'], rcv(start, 'AE'))


@dpos(1)
def o_nre():
    k = pick(['federal', 'sib', 'kvb', 'indusind'])
    name = bank(k)[0]
    start = dec_day()
    days, ten = pick([(365, '1 year'), (730, '2 years'), (1095, '3 years')])
    mat = start + dt.timedelta(days=days)
    p = money(100000, 2500000, paise=False, step=1000)
    rate = inr_rate()
    no = fd_no(14)
    body = f"""
Dear Customer,

NRE Fixed Deposit opened

Your NRE term deposit account {no[:4]}XXXXXX{no[-4:]} has been opened for INR {num(p, ind=True)} by
transfer from your NRE savings account, at {pct(rate)} for {ten}. Date of
deposit {fdate(start, 'dMonY')}, maturing on {fdate(mat, 'dMonY')}.

Interest on NRE deposits is tax free in India.

{name} - NR Services
"""
    dep_case('o_nre', 'opened', 'IN', dep_from(k), 'NRE Fixed Deposit opened', body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['nri', 'nre', 'prose'], rcv(start, 'AE'))


@dpos(1)
def o_monthly_payout():
    k = pick(['sbi', 'pnb', 'bob', 'kotak', 'axis'])
    name = bank(k)[0]
    start = dec_day()
    days, ten = pick([(730, '2 years'), (1095, '3 years'), (1825, '5 years')])
    mat = start + dt.timedelta(days=days)
    p = money(300000, 2000000, paise=False, step=10000)
    rate = inr_rate()
    monthly = int(round(p * rate / 10000 / 12 / 100)) * 100
    no = fd_no(12)
    body = f"""
Dear Customer,

Your Fixed Deposit (monthly interest payout) has been opened.

FD No.: XXXX{no[-4:]}
Principal: Rs. {num(p, ind=True)}
Rate: {pct(rate)}
Monthly interest: Rs. {num(monthly, ind=True)} (credited to your savings account)
Opened on: {fdate(start)}
Maturity date: {fdate(mat)}
Maturity amount: Rs. {num(p, ind=True)}

{name}
"""
    dep_case('o_monthly_payout', 'opened', 'IN', dep_from(k), 'FD opened - monthly payout', body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=p,
                  last4=no[-4:]),
             ['monthly_payout'], rcv(start, 'IN'))


@dpos(1)
def o_forwarded():
    k = pick(['hdfc', 'icici', 'sbi', 'canara'])
    name = bank(k)[0]
    fwd = person('IN')
    start = dec_day(1, 18)
    days, ten = tenure_days()
    mat = start + dt.timedelta(days=days)
    p = money(100000, 1000000, paise=False, step=5000)
    rate = inr_rate()
    no = fd_no(12)
    body = f"""
Beta, this is the FD I made today, please add it in the app for me.

-------- Original Message --------
From: {name} <{pick(['alerts', 'noreply'])}@{bank(k)[2]}>
Subject: Fixed Deposit opened
Date: {fdate(start, 'MonDY')}

Dear Customer, your fixed deposit no. XXXXXXXX{no[-4:]} has been opened for Rs. {num(p, ind=True)}
on {fdate(start, 'dmy/')} at {pct(rate)} for {ten}. Maturity date: {fdate(mat, 'dmy/')}.
"""
    dep_case('o_forwarded', 'opened', 'IN', f'{fwd} <{fwd.lower().replace(" ", "")}@yahoo.co.in>',
             'Fwd: Fixed Deposit opened', body,
             dlab('opened', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), last4=no[-4:]),
             ['forward', 'family'], rcv(start, 'IN'))


# ============================================================ FD matured


@dpos(2)
def m_sbi_proceeds():
    k = pick(['sbi', 'canara', 'bob', 'union', 'indian'])
    name = bank(k)[0]
    who = person('IN')
    mat = dec_day()
    days, ten = tenure_days()
    start = mat - dt.timedelta(days=days)
    p = money(50000, 1200000, paise=False, step=1000)
    rate = inr_rate()
    gross = maturity_value(p, rate, days)
    tds = (gross - p) // 10
    net = gross - tds
    no = fd_no(11)
    sb = digits(4, False)
    body = f"""
Dear {who},

Maturity of Term Deposit

Your Term Deposit account XXXXXXX{no[-4:]} has matured on {fdate(mat, 'dmy/')} and the
proceeds have been credited to your Savings Account XXXXXXX{sb}.

Principal Amount        : INR {num(p, ind=True)}
Date of Deposit         : {fdate(start, 'dmy/')}
Gross Maturity Amount   : INR {num(gross, ind=True)}
TDS Deducted            : INR {num(tds, ind=True)}
Net Amount Credited     : INR {num(net, ind=True)}

Regards,
{name}
"""
    dep_case('m_sbi_proceeds', 'matured', 'IN', dep_from(k), 'Maturity of Term Deposit', body,
             dlab('matured', k, currency='INR', principal_minor=p, start_on=iso(start),
                  matures_on=iso(mat), maturity_amount_minor=gross, last4=no[-4:]),
             ['psu', 'tds', 'net_vs_gross', 'two_accounts'], rcv(mat, 'IN'))


@dpos(2)
def m_psu_sms_closed_on_maturity():
    k = pick(['pnb', 'boi', 'central', 'uco', 'mahabank', 'canara'])
    name, al, dom, hdr, c = bank(k)
    mat = dec_day()
    p = money(20000, 600000, paise=False, step=1000)
    rate = inr_rate()
    days, ten = tenure_days()
    mv = maturity_value(p, rate, days)
    no = fd_no(14)
    v = R.randint(0, 1)
    if v == 0:
        body = (f"Your TD A/c XX{no[-4:]} is closed on maturity on {fdate(mat, 'dmy-')}. "
                f"Maturity value Rs.{num(mv, ind=True)} credited to your SB A/c. -{sign(hdr)}")
        tags = ['psu', 'sms_style', 'closed_on_maturity']
    else:
        body = (f"आपका सावधि जमा खाता XX{no[-4:]} दिनांक {fdate(mat, 'dmy/')} को परिपक्व हो गया है। "
                f"Your deposit A/c XX{no[-4:]} matured on {fdate(mat, 'dmy/')}, maturity amount "
                f"Rs.{num(mv, ind=True)} credited to SB A/c. -{sign(hdr)}")
        tags = ['psu', 'sms_style', 'bilingual']
    dep_case('m_psu_sms_closed_on_maturity', 'matured', 'IN', f'JD-{hdr}', '', body,
             dlab('matured', k, currency='INR', matures_on=iso(mat),
                  maturity_amount_minor=mv, last4=no[-4:]),
             tags, rcv(mat, 'IN'))


@dpos(1)
def m_paid_to_sb():
    k = pick(['iob', 'indian', 'uco'])
    name, al, dom, hdr, c = bank(k)
    mat = dec_day()
    amt = money(30000, 500000, paise=True)
    no = fd_no(15)
    body = (f"Dear Customer, Deposit A/c ...{no[-4:]} matured on {fdate(mat, 'dMonY')}. Amount "
            f"Rs {num(amt, ind=True)} paid to SB a/c ...{digits(4, False)}. -{short(name)}")
    dep_case('m_paid_to_sb', 'matured', 'IN', f'AD-{hdr}', '', body,
             dlab('matured', k, currency='INR', matures_on=iso(mat),
                  maturity_amount_minor=amt, last4=no[-4:]),
             ['psu', 'sms_style', 'paid_to_sb'], rcv(mat, 'IN'))


@dpos(2)
def m_enbd_credited():
    k = pick(['enbd', 'fab', 'adcb', 'cbd', 'nbf', 'mashreq'])
    name = bank(k)[0]
    who = person('AE')
    mat = dec_day()
    months = pick([3, 6, 12])
    start = add_months(mat, -months)
    p = money(10000, 500000, paise=False, step=1000)
    rate = aed_rate()
    interest = simple_value(p, rate, (mat - start).days) - p
    total = p + interest
    no = fd_no(13)
    body = f"""
Dear {who},

Your fixed deposit has matured

Deposit number: XXXXXXXXX{no[-4:]}
Principal: AED {num(p)}
Interest: AED {num(interest)}
Total credited: AED {num(total)}
Maturity date: {fdate(mat)}
Credited to account: XXXXXXXX{digits(4, False)}

Book a new deposit in the app and enjoy our latest rates.

{name}
"""
    dep_case('m_enbd_credited', 'matured', 'AE', dep_from(k), 'Your fixed deposit has matured', body,
             dlab('matured', k, currency='AED', principal_minor=p, matures_on=iso(mat),
                  maturity_amount_minor=total, last4=no[-4:]),
             ['uae', 'interest_breakup'], rcv(mat, 'AE'))


@dpos(1)
def m_islamic():
    k = pick(['dib', 'adib', 'ei'])
    name = bank(k)[0]
    who = person('AE')
    mat = dec_day()
    months = pick([6, 12])
    p = money(30000, 600000, paise=False, step=5000)
    exp = aed_rate()
    act = exp - pick([5, 10, 15, 0])
    profit = simple_value(p, act, months * 30) - p
    total = p + profit
    no = fd_no(12)
    body = f"""
Dear {who},

Maturity of your Mudaraba deposit ******{no[-4:]}

Investment amount: AED {num(p)}
Expected profit rate: {pct(exp, '%')}
Actual profit rate: {pct(act, '%')}
Actual profit: AED {num(profit)}
Total amount (investment + actual profit): AED {num(total)}
Maturity date: {fdate(mat)}

The amount has been credited to your current account.

{name}
"""
    dep_case('m_islamic', 'matured', 'AE', dep_from(k), 'Mudaraba deposit matured', body,
             dlab('matured', k, currency='AED', principal_minor=p, matures_on=iso(mat),
                  maturity_amount_minor=total, last4=no[-4:]),
             ['uae', 'islamic', 'two_rates'], rcv(mat, 'AE'))


@dpos(1)
def m_nbfc():
    k = pick(['bajajfin', 'shriram', 'sundaram', 'mahfin'])
    name = bank(k)[0]
    who = person('IN')
    mat = dec_day()
    p = money(50000, 800000, paise=False, step=5000)
    rate = pick([750, 785, 805, 830])
    gross = maturity_value(p, rate, 1095)
    no = f'{digits(10)}'
    body = f"""
Dear {who},

Your Fixed Deposit {no} has matured on {fdate(mat)}. The maturity amount of
₹{num(gross, ind=True)} (principal ₹{num(p, ind=True)} plus interest) has been transferred to your
registered bank account by NEFT.

Reinvest now and earn up to 8.60% p.a.

{name}
"""
    dep_case('m_nbfc', 'matured', 'IN', dep_from(k), 'Fixed Deposit matured - amount transferred', body,
             dlab('matured', k, currency='INR', principal_minor=p, matures_on=iso(mat),
                  maturity_amount_minor=gross, last4=no[-4:]),
             ['nbfc', 'upsell_rate'], rcv(mat, 'IN'))


@dpos(1)
def m_unclaimed():
    k = pick(['canara', 'bob', 'pnb', 'iob'])
    name = bank(k)[0]
    who = person('IN')
    sent = dec_day()
    mat = back(sent, 60, 300)
    amt = money(20000, 300000, paise=True)
    no = fd_no(14)
    body = f"""
Dear {who},

Matured deposit lying unclaimed

Our records show that your term deposit account XXXXXXXXXX{no[-4:]} matured on
{fdate(mat, 'dmy-')} and the maturity proceeds of Rs. {num(amt, ind=True)} are lying unclaimed with
the bank. Matured deposits earn interest only at the savings bank rate.

Please visit your home branch with KYC documents to claim the amount or renew
the deposit.

Branch Manager, {name}
"""
    dep_case('m_unclaimed', 'matured', 'IN', dep_from(k), 'Unclaimed matured deposit', body,
             dlab('matured', k, currency='INR', matures_on=iso(mat),
                  maturity_amount_minor=amt, last4=no[-4:]),
             ['psu', 'unclaimed'], rcv(sent, 'IN'))


@dpos(2)
def m_private_email():
    k = pick(['kotak', 'icici', 'axis', 'yes', 'idfc', 'rbl', 'federal'])
    name = bank(k)[0]
    who = person('IN')
    mat = dec_day()
    days, ten = tenure_days()
    start = mat - dt.timedelta(days=days)
    p = money(25000, 900000, paise=False, step=1000)
    rate = inr_rate()
    gross = maturity_value(p, rate, days)
    no = fd_no(12)
    body = f"""
Hi {first(who)},

Your Fixed Deposit has matured

FD number: ********{no[-4:]}
Deposit amount: ₹{num(p, ind=True)}
Interest rate: {pct(rate)}
Opened on: {fdate(start, 'd Mon Y')}
Matured on: {fdate(mat, 'd Mon Y')}
Maturity amount: ₹{num(gross, ind=True)}

The maturity amount, net of applicable TDS, has been credited to your savings account.

{name}
"""
    dep_case('m_private_email', 'matured', 'IN', dep_from(k), 'Your FD has matured', body,
             dlab('matured', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=gross,
                  last4=no[-4:]),
             ['private', 'tds_mention'], rcv(mat, 'IN'))


@dpos(1)
def m_sfb_sms():
    k = pick(['au', 'equitas', 'ujjivan', 'suryoday'])
    name, al, dom, hdr, c = bank(k)
    mat = dec_day()
    amt = money(10000, 400000, paise=True)
    no = fd_no(12)
    body = (f"FD XXXX{no[-4:]} with {name} has matured on {fdate(mat, 'd Mon Y')}. Maturity "
            f"amount of Rs {num(amt, ind=True)} has been credited to your account.")
    dep_case('m_sfb_sms', 'matured', 'IN', f'BZ-{hdr}', '', body,
             dlab('matured', k, currency='INR', matures_on=iso(mat),
                  maturity_amount_minor=amt, last4=no[-4:]),
             ['sfb', 'sms_style'], rcv(mat, 'IN'))


@dpos(1)
def m_ae_sms():
    k = pick(['rak', 'mashreq', 'adcb'])
    name, al, dom, hdr, c = bank(k)
    mat = dec_day()
    amt = money(5000, 300000)
    no = fd_no(12)
    body = (f"Your deposit XXX{no[-4:]} matured on {fdate(mat, 'dmy/')}. AED {num(amt)} credited "
            f"to your account. -{short(name)}")
    dep_case('m_ae_sms', 'matured', 'AE', hdr, '', body,
             dlab('matured', k, currency='AED', matures_on=iso(mat),
                  maturity_amount_minor=amt, last4=no[-4:]),
             ['uae', 'sms_style'], rcv(mat, 'AE'))


@dpos(1)
def m_usd():
    k = pick(['icici', 'sbi', 'fab', 'enbd'])
    name, al, dom, hdr, c = bank(k)
    who = person('AE')
    mat = dec_day()
    p = money(10000, 90000, paise=False, step=500)
    rate = usd_rate()
    total = simple_value(p, rate, 365)
    no = fd_no(14)
    fcnr = c == 'IN'
    body = f"""
Dear {who},

Your {'FCNR (B) ' if fcnr else 'USD '}deposit XXXXXXXXXX{no[-4:]} matured on {fdate(mat)}.

Principal: USD {num(p)}
Maturity amount: USD {num(total)}

The proceeds have been credited to your {'NRE' if fcnr else 'USD current'} account.

{name}
"""
    dep_case('m_usd', 'matured', c, dep_from(k), 'Deposit maturity advice', body,
             dlab('matured', k, currency='USD', principal_minor=p, matures_on=iso(mat),
                  maturity_amount_minor=total, last4=no[-4:]),
             ['usd'] + (['fcnr', 'nri'] if fcnr else ['uae']), rcv(mat, 'AE'))


@dpos(1)
def m_coop_letter():
    k = pick(['saraswat', 'cosmos', 'svc'])
    name = bank(k)[0]
    who = person('IN')
    mat = dec_day()
    p = money(50000, 500000, paise=False, step=1000)
    rate = inr_rate()
    mv = maturity_value(p, rate, 730)
    no = fd_no(15)
    body = f"""
To,
{who}

Sub: Payment of matured Fixed Deposit No. ...{no[-4:]}

Dear Member,

The above deposit of Rs. {num(p, ind=True)} matured on {fdate(mat, 'dmy/')}. The maturity
amount of Rs. {num(mv, ind=True)} has been credited to your Savings Account as per your
standing instructions.

Yours faithfully,
Manager, {name}
"""
    dep_case('m_coop_letter', 'matured', 'IN', dep_from(k), 'Payment of matured Fixed Deposit', body,
             dlab('matured', k, currency='INR', principal_minor=p, matures_on=iso(mat),
                  maturity_amount_minor=mv, last4=no[-4:]),
             ['coop', 'formal_letter'], rcv(mat, 'IN'))


@dpos(2)
def m_hdfc_table():
    k = pick(['hdfc', 'kotak', 'indusind', 'axis'])
    name = bank(k)[0]
    mat = dec_day()
    p = money(20000, 700000, paise=False, step=1000)
    rate = inr_rate()
    days, ten = tenure_days()
    gross = maturity_value(p, rate, days)
    tds = (gross - p) // 10
    no = fd_no(14)
    body = f"""
Dear Customer,

FIXED DEPOSIT MATURITY ADVICE

+----------------------+---------------------+
| FD Number            | XXXXXXXXXX{no[-4:]}      |
| Principal            | {num(p, ind=True):>19} |
| Maturity Date        | {fdate(mat, 'dmy/'):>19} |
| Maturity Amount      | {num(gross, ind=True):>19} |
| TDS                  | {num(tds, ind=True):>19} |
| Amount Paid          | {num(gross - tds, ind=True):>19} |
+----------------------+---------------------+
All amounts in INR.

{name}
"""
    dep_case('m_hdfc_table', 'matured', 'IN', dep_from(k), 'Fixed Deposit Maturity Advice', body,
             dlab('matured', k, currency='INR', principal_minor=p, matures_on=iso(mat),
                  maturity_amount_minor=gross, last4=no[-4:]),
             ['private', 'ascii_table', 'net_vs_gross'], rcv(mat, 'IN'))


@dpos(1)
def m_boi_letter():
    k = 'boi'
    name = bank(k)[0]
    who = person('IN')
    mat = dec_day()
    p = money(100000, 900000, paise=False, step=1000)
    rate = inr_rate()
    mv = maturity_value(p, rate, 1095)
    no = fd_no(15)
    body = f"""
Dear {who},

This is to inform you that your Star Fixed Deposit account no. {no[:5]}XXXXXX{no[-4:]} for
Rs. {num(p, ind=True)} opened at {pct(rate)} has matured on {fdate(mat, 'long')}. As there was no
renewal instruction on record, the maturity value of Rs. {num(mv, ind=True)} has been
transferred to your linked savings account.

{name}
"""
    dep_case('m_boi_letter', 'matured', 'IN', dep_from(k), 'Your deposit has matured', body,
             dlab('matured', k, currency='INR', principal_minor=p, rate_bps=rate,
                  matures_on=iso(mat), maturity_amount_minor=mv, last4=no[-4:]),
             ['psu', 'prose'], rcv(mat, 'IN'))


# ============================================================ FD renewed


@dpos(2)
def r_sbi_auto():
    k = pick(['sbi', 'bob', 'canara', 'pnb', 'union'])
    name = bank(k)[0]
    who = person('IN')
    ren = dec_day()
    days, ten = tenure_days()
    mat = ren + dt.timedelta(days=days)
    p = money(50000, 1500000, paise=False, step=100)
    rate = inr_rate()
    mv = maturity_value(p, rate, days)
    no = fd_no(11)
    body = f"""
Dear {who},

Your Term Deposit has been auto renewed as per your standing instructions.

Account No.          : XXXXXXX{no[-4:]}
Renewed Amount       : INR {num(p, ind=True)}
Date of Renewal      : {fdate(ren, 'dmy/')}
Period               : {ten}
Rate of Interest     : {pct(rate, '%')}
New Maturity Date    : {fdate(mat, 'dmy/')}
Maturity Value       : INR {num(mv, ind=True)}

Regards,
{name}
"""
    dep_case('r_sbi_auto', 'renewed', 'IN', dep_from(k), 'Auto renewal of Term Deposit', body,
             dlab('renewed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(ren), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['psu', 'auto_renewed'], rcv(ren, 'IN'))


@dpos(2)
def r_private_sms():
    k = pick(['hdfc', 'icici', 'axis', 'kotak', 'yes', 'indusind'])
    name, al, dom, hdr, c = bank(k)
    ren = dec_day()
    days, ten = tenure_days()
    mat = ren + dt.timedelta(days=days)
    p = money(20000, 800000, paise=True)
    rate = inr_rate()
    no = fd_no(14)
    body = (f"Your FD XX{no[-4:]} has been renewed for Rs.{num(p, ind=True)} at {pct(rate, '%')} for "
            f"{ten}, new maturity date {fdate(mat, 'dMonY')}. -{name}")
    dep_case('r_private_sms', 'renewed', 'IN', f'VM-{hdr}', '', body,
             dlab('renewed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  matures_on=iso(mat), last4=no[-4:]),
             ['private', 'sms_style'], rcv(ren, 'IN'))


@dpos(2)
def r_enbd_rollover():
    k = pick(['enbd', 'fab', 'mashreq', 'adcb', 'rak'])
    name = bank(k)[0]
    who = person('AE')
    ren = dec_day()
    months = pick([1, 3, 6, 12])
    mat = add_months(ren, months)
    p = money(10000, 600000, paise=True)
    rate = aed_rate()
    no = fd_no(13)
    body = f"""
Dear {who},

Your fixed deposit has been rolled over

Deposit number: XXXXXXXXX{no[-4:]}
Rolled over amount (principal + interest): AED {num(p)}
New interest rate: {pct(rate, '% p.a.')}
New tenor: {months} month{'s' if months > 1 else ''}
Rollover date: {fdate(ren)}
New maturity date: {fdate(mat)}

{name}
"""
    dep_case('r_enbd_rollover', 'renewed', 'AE', dep_from(k), 'Fixed deposit rolled over', body,
             dlab('renewed', k, currency='AED', principal_minor=p, rate_bps=rate,
                  start_on=iso(ren), matures_on=iso(mat), last4=no[-4:]),
             ['uae', 'rollover'], rcv(ren, 'AE'))


@dpos(1)
def r_islamic():
    k = pick(['adib', 'dib', 'shib'])
    name = bank(k)[0]
    ren = dec_day()
    months = pick([3, 6, 12])
    mat = add_months(ren, months)
    p = money(20000, 400000, paise=True)
    rate = aed_rate()
    no = fd_no(12)
    body = f"""
Dear Customer,

Your Wakala deposit ******{no[-4:]} has been renewed for another {months} months.

Renewed investment amount: AED {num(p)}
Expected profit rate: {pct(rate, '%')}
Renewal date: {fdate(ren)}
Maturity date: {fdate(mat)}

{name}
"""
    dep_case('r_islamic', 'renewed', 'AE', dep_from(k), 'Wakala deposit renewed', body,
             dlab('renewed', k, currency='AED', principal_minor=p, rate_bps=rate,
                  start_on=iso(ren), matures_on=iso(mat), last4=no[-4:]),
             ['uae', 'islamic', 'expected_profit'], rcv(ren, 'AE'))


@dpos(1)
def r_nbfc():
    k = pick(['bajajfin', 'shriram', 'lichfl'])
    name = bank(k)[0]
    who = person('IN')
    ren = dec_day()
    months = pick([12, 24, 36])
    mat = add_months(ren, months)
    p = money(50000, 600000, paise=False)
    rate = pick([760, 780, 805, 825])
    mv = maturity_value(p, rate, (mat - ren).days)
    no = f'{digits(10)}'
    body = f"""
Dear {who},

Your FD {no} has been renewed.

Renewal amount: ₹{num(p, ind=True)}
Rate: {pct(rate)}
Tenure: {months} months
Renewal date: {fdate(ren, 'dmy-')}
Maturity date: {fdate(mat, 'dmy-')}
Maturity amount: ₹{num(mv, ind=True)}

{name}
"""
    dep_case('r_nbfc', 'renewed', 'IN', dep_from(k), 'FD renewal confirmation', body,
             dlab('renewed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(ren), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['nbfc'], rcv(ren, 'IN'))


@dpos(1)
def r_principal_only():
    k = pick(['icici', 'hdfc', 'sbi', 'federal'])
    name = bank(k)[0]
    ren = dec_day()
    days, ten = tenure_days()
    mat = ren + dt.timedelta(days=days)
    p = money(100000, 1000000, paise=False, step=5000)
    interest = money(5000, 70000)
    rate = inr_rate()
    no = fd_no(12)
    body = f"""
Dear Customer,

Your Fixed Deposit XXXX{no[-4:]} matured today and has been renewed for the principal
amount of Rs. {num(p, ind=True)} as per your instruction. Interest of Rs. {num(interest, ind=True)}
has been credited to your savings account.

New rate of interest: {pct(rate)}
New maturity date: {fdate(mat)}

{name}
"""
    dep_case('r_principal_only', 'renewed', 'IN', dep_from(k), 'FD renewed - principal only', body,
             dlab('renewed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  matures_on=iso(mat), last4=no[-4:], kind_alt='matured'),
             ['principal_only', 'interest_credit'], rcv(ren, 'IN'))


@dpos(2)
def r_psu_bilingual():
    k = pick(['pnb', 'bob', 'canara', 'union', 'indian', 'central'])
    name, al, dom, hdr, c = bank(k)
    ren = dec_day()
    days, ten = tenure_days()
    mat = ren + dt.timedelta(days=days)
    p = money(20000, 700000, paise=True)
    rate = inr_rate()
    no = fd_no(14)
    body = (f"आपकी सावधि जमा XX{no[-4:]} का नवीनीकरण किया गया। Your Term Deposit XX{no[-4:]} "
            f"renewed on {fdate(ren, 'dmy/')} for Rs.{num(p, ind=True)} @ {pct(rate, '%')}, "
            f"maturing on {fdate(mat, 'dmy/')}. -{sign(hdr)}")
    dep_case('r_psu_bilingual', 'renewed', 'IN', f'AD-{hdr}', '', body,
             dlab('renewed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(ren), matures_on=iso(mat), last4=no[-4:]),
             ['psu', 'sms_style', 'bilingual'], rcv(ren, 'IN'))


@dpos(1)
def r_axis_email():
    k = pick(['axis', 'idfc', 'rbl'])
    name = bank(k)[0]
    ren = dec_day()
    days, ten = tenure_days()
    mat = ren + dt.timedelta(days=days)
    p = money(30000, 900000, paise=True)
    rate = inr_rate()
    mv = maturity_value(p, rate, days)
    no = fd_no(15)
    body = f"""
Dear Customer,

FD Renewal Advice

Your fixed deposit ending {no[-4:]} has been renewed with the following details:

  Principal           ₹ {num(p, ind=True)}
  Rate of interest    {pct(rate, '% p.a.')}
  Effective from      {fdate(ren, 'd Mon Y')}
  Maturity date       {fdate(mat, 'd Mon Y')}
  Maturity amount     ₹ {num(mv, ind=True)}

{name}
"""
    dep_case('r_axis_email', 'renewed', 'IN', dep_from(k), 'FD Renewal Advice', body,
             dlab('renewed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  start_on=iso(ren), matures_on=iso(mat), maturity_amount_minor=mv,
                  last4=no[-4:]),
             ['private', 'aligned'], rcv(ren, 'IN'))


@dpos(1)
def r_citi_uae():
    k = pick(['citi', 'hsbc', 'scb'])
    name = bank(k)[0]
    ren = dec_day()
    months = pick([3, 6])
    mat = add_months(ren, months)
    p = money(30000, 500000, paise=True)
    rate = aed_rate()
    no = fd_no(12)
    body = f"""
Dear Client,

Your time deposit ****{no[-4:]} has been renewed.

Amount: AED {num(p)}
Rate: {pct(rate, '% p.a.')}
New maturity date: {fdate(mat)}

{name} UAE
"""
    dep_case('r_citi_uae', 'renewed', 'AE', dep_from(k), 'Time deposit renewed', body,
             dlab('renewed', k, country_says_uae=True, currency='AED', principal_minor=p,
                  rate_bps=rate, matures_on=iso(mat), last4=no[-4:]),
             ['global_bank', 'uae_word'], rcv(ren, 'AE'))


# ============================================================ FD closed (premature)


@dpos(2)
def c_premature_two_rates():
    k = pick(['sbi', 'hdfc', 'icici', 'kotak', 'pnb', 'bob'])
    name = bank(k)[0]
    who = person('IN')
    cl = dec_day()
    start = back(cl, 100, 500)
    p = money(50000, 900000, paise=False, step=1000)
    contracted = inr_rate()
    applied = contracted - pick([100, 125, 150])
    paid = simple_value(p, applied - 100, (cl - start).days)
    no = fd_no(12)
    body = f"""
Dear {who},

Premature closure of Fixed Deposit

As requested, your Fixed Deposit XXXX{no[-4:]} has been closed before maturity on
{fdate(cl)}.

Principal amount: Rs. {num(p, ind=True)}
Date of deposit: {fdate(start)}
Contracted rate: {pct(contracted, '%')}
Applicable rate for the period run: {pct(applied, '%')}
Premature closure penalty: 1.00%
Amount credited: Rs. {num(paid, ind=True)}

{name}
"""
    dep_case('c_premature_two_rates', 'closed', 'IN', dep_from(k),
             'Premature closure of Fixed Deposit', body,
             dlab('closed', k, currency='INR', principal_minor=p, start_on=iso(start),
                  last4=no[-4:]),
             ['premature', 'two_rates', 'penalty'], rcv(cl, 'IN'))


@dpos(1)
def c_premature_one_rate():
    k = pick(['axis', 'yes', 'idfc', 'canara'])
    name = bank(k)[0]
    cl = dec_day()
    p = money(20000, 500000, paise=False, step=1000)
    rate = inr_rate()
    no = fd_no(14)
    body = f"""
Dear Customer,

Your fixed deposit no. XXXXXXXXXX{no[-4:]} of Rs. {num(p, ind=True)} booked at {pct(rate)} has
been prematurely closed on {fdate(cl)} at your request. The proceeds, after
applicable penalty, have been credited to your savings account.

{name}
"""
    dep_case('c_premature_one_rate', 'closed', 'IN', dep_from(k), 'Fixed deposit closed', body,
             dlab('closed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  last4=no[-4:]),
             ['premature', 'one_rate'], rcv(cl, 'IN'))


@dpos(2)
def c_netbanking_sms():
    k = pick(['hdfc', 'icici', 'sbi', 'kotak', 'au', 'federal'])
    name, al, dom, hdr, c = bank(k)
    cl = dec_day()
    amt = money(10000, 600000, paise=True)
    no = fd_no(14)
    body = (f"FD A/c XX{no[-4:]} closed prematurely via NetBanking on {fdate(cl, 'dmy-')}. "
            f"Rs.{num(amt, ind=True)} credited to A/c XX{digits(4, False)}. Not you? Call 1800{digits(6)} -{sign(hdr)}")
    dep_case('c_netbanking_sms', 'closed', 'IN', f'JM-{hdr}', '', body,
             dlab('closed', k, currency='INR', last4=no[-4:]),
             ['sms_style', 'premature', 'proceeds_only'], rcv(cl, 'IN'))


@dpos(2)
def c_ae_broken():
    k = pick(['enbd', 'mashreq', 'adcb', 'fab', 'rak'])
    name = bank(k)[0]
    who = person('AE')
    cl = dec_day()
    p = money(10000, 500000, paise=False, step=1000)
    no = fd_no(13)
    body = f"""
Dear {who},

Fixed deposit early withdrawal

Your fixed deposit XXXXXXXXX{no[-4:]} of AED {num(p)} has been withdrawn before
maturity on {fdate(cl)}. As per the terms, interest for the broken period has been
forfeited and the principal has been credited to your account.

{name}
"""
    dep_case('c_ae_broken', 'closed', 'AE', dep_from(k), 'Fixed deposit early withdrawal', body,
             dlab('closed', k, currency='AED', principal_minor=p, last4=no[-4:]),
             ['uae', 'premature', 'interest_forfeited'], rcv(cl, 'AE'))


@dpos(1)
def c_nbfc_premature():
    k = pick(['bajajfin', 'shriram', 'pnbhfl'])
    name = bank(k)[0]
    cl = dec_day()
    p = money(50000, 600000, paise=False, step=5000)
    no = f'{digits(10)}'
    body = f"""
Dear Customer,

Your request for premature withdrawal of Fixed Deposit {no} (deposit amount
₹{num(p, ind=True)}) has been processed on {fdate(cl, 'dmy-')}. The amount, after the
reduced rate of interest as per RBI directions for NBFC deposits, will be credited
to your bank account within 3 working days.

{name}
"""
    dep_case('c_nbfc_premature', 'closed', 'IN', dep_from(k), 'Premature withdrawal processed', body,
             dlab('closed', k, currency='INR', principal_minor=p, last4=no[-4:]),
             ['nbfc', 'premature'], rcv(cl, 'IN'))


@dpos(1)
def c_sfb_closed():
    k = pick(['ujjivan', 'equitas', 'jana', 'unity'])
    name = bank(k)[0]
    cl = dec_day()
    p = money(10000, 300000, paise=False, step=1000)
    rate = pick([800, 825, 850, 875])
    no = fd_no(12)
    body = f"""
Hello,

Your FD XXXX{no[-4:]} (₹{num(p, ind=True, dec=False)} @ {pct(rate, '%')}) has been closed before maturity on
{fdate(cl, 'd Mon Y')}. The payout has been sent to your linked account.

{name}
"""
    dep_case('c_sfb_closed', 'closed', 'IN', dep_from(k), 'FD closed', body,
             dlab('closed', k, currency='INR', principal_minor=p, rate_bps=rate,
                  last4=no[-4:]),
             ['sfb', 'premature', 'one_rate'], rcv(cl, 'IN'))


@dpos(1)
def c_rm_reply():
    k = pick(['icici', 'hdfc', 'axis'])
    name, al, dom, hdr, c = bank(k)
    rm = person('IN')
    who = person('IN')
    cl = dec_day()
    p = money(200000, 1500000, paise=False, step=10000)
    no = fd_no(12)
    body = f"""
Dear {first(who)} ji,

Done. Your FD ending {no[-4:]} for Rs. {num(p, ind=True)} has been closed today ({fdate(cl, 'dmy/')})
and the proceeds are credited to your savings account. Please check and confirm.

Regards,
{rm}
Relationship Manager | {name}

On {fdate(cl, 'MonDY')}, {who} wrote:
> Please break my FD ending {no[-4:]}, I need the funds for the flat payment.
"""
    dep_case('c_rm_reply', 'closed', 'IN', f'{rm} <{rm.lower().replace(" ", ".")}@{dom}>',
             'RE: FD closure', body,
             dlab('closed', k, currency='INR', principal_minor=p, last4=no[-4:]),
             ['reply_thread', 'rm', 'premature'], rcv(cl, 'IN'))


# ============================================================ FD renewal notices


@dpos(2)
def rn_auto_renew_notice():
    k = pick(['icici', 'hdfc', 'kotak', 'sbi', 'axis'])
    name = bank(k)[0]
    who = person('IN')
    sent = dec_day()
    mat = ahead(sent, 5, 20)
    p = money(30000, 900000, paise=True)
    no = fd_no(12)
    body = f"""
Dear {who},

Your Fixed Deposit XXXX{no[-4:]} for Rs. {num(p, ind=True)} is due for maturity on {fdate(mat)}.
As per your instructions, it will be automatically renewed for the same period at
the rate of interest applicable on the date of renewal.

If you wish to change the maturity instruction, please do so before the maturity
date through net banking.

{name}
"""
    dep_case('rn_auto_renew_notice', 'renewal_notice', 'IN', dep_from(k),
             'Your FD is due for maturity', body,
             dlab('renewed', k, currency='INR', principal_minor=p, matures_on=iso(mat),
                  last4=no[-4:], kind_alt='matured'),
             ['notice', 'auto_renew'], rcv(sent, 'IN'))


@dpos(2)
def rn_ae_rate_notice():
    k = pick(['enbd', 'adcb', 'fab', 'cbd'])
    name = bank(k)[0]
    who = person('AE')
    sent = dec_day()
    mat = ahead(sent, 3, 14)
    p = money(10000, 500000, paise=True)
    rate = aed_rate()
    months = pick([3, 6, 12])
    no = fd_no(13)
    body = f"""
Dear {who},

Your fixed deposit XXXXXXXXX{no[-4:]} of AED {num(p)} matures on {fdate(mat)} and will be
renewed automatically for {months} months at the prevailing rate, currently
{pct(rate, '%')} per annum.

To withdraw or change the tenor, visit the app before the maturity date.

{name}
"""
    dep_case('rn_ae_rate_notice', 'renewal_notice', 'AE', dep_from(k),
             'Your fixed deposit matures soon', body,
             dlab('renewed', k, currency='AED', principal_minor=p, rate_bps=rate,
                  matures_on=iso(mat), last4=no[-4:], kind_alt='matured'),
             ['uae', 'notice', 'current_rate'], rcv(sent, 'AE'))


@dpos(1)
def rn_sms():
    k = pick(['sbi', 'canara', 'bob'])
    name, al, dom, hdr, c = bank(k)
    sent = dec_day()
    mat = ahead(sent, 3, 10)
    no = fd_no(11)
    body = (f"Your TDR A/c XX{no[-4:]} matures on {fdate(mat, 'dmy/')} and will be auto renewed "
            f"for the same period. To change, visit branch or INB. -{sign(hdr)}")
    dep_case('rn_sms', 'renewal_notice', 'IN', f'BP-{hdr}', '', body,
             dlab('renewed', k, currency=None, matures_on=iso(mat), last4=no[-4:],
                  kind_alt='matured'),
             ['notice', 'sms_style', 'psu'], rcv(sent, 'IN'))


# ============================================================ FD negatives


def fneg(tpl, source, country, frm, subject, body, tags, sent):
    dep_case(tpl, source, country, frm, subject, body, None, tags, rcv(sent, country))


@dneg(2)
def fn_otp():
    k = pick(['hdfc', 'icici', 'sbi', 'enbd', 'mashreq'])
    name, al, dom, hdr, c = bank(k)
    sent = dec_day()
    amt = inr(money(10000, 500000, paise=False)) if c == 'IN' else aed(money(5000, 200000, paise=False))
    action = pick(['booking a Fixed Deposit of', 'premature closure of FD XX' + digits(4, False) + ' for',
                   'opening a term deposit of'])
    body = (f"{digits(6)} is your OTP for {action} {amt}. Valid for 5 mins. Never share your OTP "
            f"with anyone. -{short(name)}")
    fneg('fn_otp', 'fneg_otp', c, hdr, '', body, ['otp', 'sms_style'], sent)


@dneg(2)
def fn_rate_card():
    k = pick(['sbi', 'hdfc', 'canara', 'enbd', 'adcb'])
    name, al, dom, hdr, c = bank(k)
    sent = dec_day()
    if c == 'IN':
        gen = sorted(R.sample([300, 450, 600, 625, 650, 675, 700, 710, 725, 740, 750], 5))
        rows = '\n'.join(f'  {t:<22} {gen[i] / 100:>7.2f}%   {(gen[i] + 50) / 100:>7.2f}%'
                         for i, t in enumerate(['7 days to 45 days', '180 days to 1 year', '1 year to 2 years',
                                                '444 days (special)', '3 years to 5 years']))
        hdr_line = '  Tenor                  General   Senior citizen'
    else:
        rows = '\n'.join(f'  {t:<22} {pct(aed_rate(), "%"):>8}' for t in ['1 month', '3 months', '6 months', '12 months'])
        hdr_line = '  Tenor                  AED rate'
    body = f"""
Revised interest rates on fixed deposits (below Rs 3 crore / AED 1 million)
w.e.f. {fdate(sent)}

{hdr_line}
{rows}

Rates are subject to change without notice.
{name}
"""
    fneg('fn_rate_card', 'fneg_rate_card', c, dep_from(k, 'info'),
         'Revised fixed deposit interest rates', body, ['rate_card', 'table'], sent)


@dneg(2)
def fn_fd_marketing():
    k = pick(['au', 'idfc', 'yes', 'bajajfin', 'rak', 'ajman'])
    name, al, dom, hdr, c = bank(k)
    sent = dec_day()
    cur = 'Rs' if c == 'IN' else 'AED'
    body = f"""
Lock in {pct(pick([800, 825, 850, 450, 475]), '% p.a.')} before rates fall!

Open a fixed deposit with {name} in 3 minutes on the app. Minimum deposit
{cur} {pick(['1,000', '5,000', '10,000'])}. Senior citizens earn an extra 0.50%.

Open FD now. T&C apply. Unsubscribe.
"""
    fneg('fn_fd_marketing', 'fneg_fd_marketing', c, dep_from(k, 'offers'),
         'Lock in high FD rates today', body, ['marketing', 'rate_word'], sent)


@dneg(2)
def fn_15g():
    k = pick(['sbi', 'pnb', 'hdfc', 'bajajfin'])
    name = bank(k)[0]
    sent = dec_day()
    body = f"""
Dear Customer,

If your total income is below the taxable limit, please submit Form 15G (or Form
15H if you are a senior citizen) for FY 2026-27 to avoid TDS on interest from your
fixed deposits. You can submit it online through net banking.

{name}
"""
    fneg('fn_15g', 'fneg_15g', 'IN', dep_from(k), 'Submit Form 15G/15H to avoid TDS', body,
         ['tax', 'fd_word'], sent)


@dneg(2)
def fn_interest_cert():
    k = pick(['sbi', 'icici', 'kotak', 'canara', 'federal'])
    name = bank(k)[0]
    sent = dec_day()
    rows = '\n'.join(f'  XXXX{digits(4, False)}   {num(money(20000, 400000, paise=False), ind=True):>14}   {num(money(1000, 30000), ind=True):>10}   {num(money(100, 3000), ind=True):>8}'
                     for _ in range(R.randint(2, 4)))
    body = f"""
Interest Certificate for the period 01-04-2025 to 31-03-2026

Customer: {person('IN')}

  Deposit A/c     Principal (Rs)   Interest   TDS
{rows}

This certificate is issued for income tax purposes.
{name}
"""
    fneg('fn_interest_cert', 'fneg_interest_cert', 'IN', dep_from(k, 'certificates'),
         'Interest certificate FY 2025-26', body, ['certificate', 'table', 'statement'], sent)


@dneg(1)
def fn_tds_cert():
    sent = dec_day()
    body = f"""
Form 16A - TDS certificate for Q2 FY 2026-27

Deductor: {pick(['HDFC Bank Ltd', 'Bajaj Finance Ltd', 'State Bank of India'])}
TAN: {letters(4)}{digits(5)}{letters(1)}
Amount paid/credited (interest on deposits): Rs. {num(money(5000, 60000), ind=True)}
Tax deducted: Rs. {num(money(500, 6000), ind=True)}
"""
    fneg('fn_tds_cert', 'fneg_tds_cert', 'IN', 'TRACES <noreply@tdscpc.gov.in>',
         'Form 16A for Q2 FY 2026-27', body, ['tax', 'certificate'], sent)


@dneg(2)
def fn_interest_payout():
    k = pick(['sbi', 'pnb', 'hdfc', 'kotak', 'bob'])
    name, al, dom, hdr, c = bank(k)
    sent = dec_day()
    amt = money(800, 15000)
    body = (f"Quarterly interest of Rs.{num(amt, ind=True)} on FD A/c XX{digits(4, False)} credited to "
            f"SB A/c XX{digits(4, False)} on {fdate(sent, 'dmy/')}. TDS Rs.0.00. -{sign(hdr)}")
    fneg('fn_interest_payout', 'fneg_fd_interest_payout', 'IN', f'VM-{hdr}', '', body,
         ['sms_style', 'interest_credit', 'fd_word'], sent)


@dneg(2)
def fn_rd():
    k = pick(['sbi', 'icici', 'post', 'axis'])
    sent = dec_day()
    if k == 'post':
        body = f"""
Dear Customer, your Recurring Deposit account {digits(10)} has been opened at
{pick(['Andheri East HO', 'Kakkanad SO', 'Jayanagar HO'])} with monthly deposit Rs. {num(money(500, 10000, paise=False), ind=True)}.
Maturity after 60 months. -India Post
"""
        fneg('fn_rd', 'fneg_rd', 'IN', 'India Post <ippb@indiapost.gov.in>', 'RD account opened', body,
             ['rd', 'maturity_word'], sent)
        return
    name, al, dom, hdr, c = bank(k)
    p = money(1000, 25000, paise=False, step=500)
    mat = add_months(sent, pick([12, 24, 36]))
    body = f"""
Dear Customer,

Your Recurring Deposit has been opened.

RD Account No.: XXXXXXXX{digits(4, False)}
Monthly instalment: Rs. {num(p, ind=True)}
Rate of interest: {pct(inr_rate())}
Maturity date: {fdate(mat)}
Maturity amount: Rs. {num(p * 13, ind=True)}

{name}
"""
    fneg('fn_rd', 'fneg_rd', 'IN', dep_from(k), 'Recurring Deposit opened', body,
         ['rd', 'maturity_word', 'rate_word'], sent)


@dneg(1)
def fn_ppf():
    sent = dec_day()
    body = (f"Rs.{num(money(5000, 150000, paise=False), ind=True)} deposited in your PPF A/c XX{digits(4, False)} on "
            f"{fdate(sent, 'dmy/')}. Total deposit this FY Rs.{num(money(50000, 150000, paise=False), ind=True)}. -SBI")
    fneg('fn_ppf', 'fneg_ppf', 'IN', 'AD-SBIINB', '', body, ['ppf', 'sms_style', 'deposit_word'], sent)


@dneg(1)
def fn_nsc():
    sent = dec_day()
    body = f"""
National Savings Certificate (VIII Issue) purchased

Certificate no.: {digits(2)}{letters(2)}{digits(6)}
Amount: Rs. {num(money(10000, 200000, paise=False), ind=True)}
Interest rate: 7.7% compounded annually
Maturity date: {fdate(add_years(sent, 5))}
-Department of Posts
"""
    fneg('fn_nsc', 'fneg_nsc', 'IN', 'India Post <dop@indiapost.gov.in>', 'NSC purchase confirmation',
         body, ['small_savings', 'maturity_word', 'rate_word'], sent)


@dneg(1)
def fn_kvp():
    sent = dec_day()
    body = (f"Kisan Vikas Patra of Rs.{num(money(10000, 200000, paise=False), ind=True)} issued on "
            f"{fdate(sent, 'dmy/')}. Amount doubles in 115 months. Certificate {digits(10)}. -India Post")
    fneg('fn_kvp', 'fneg_kvp', 'IN', 'VM-INPOST', '', body, ['small_savings', 'sms_style'], sent)


@dneg(1)
def fn_scss():
    sent = dec_day()
    body = f"""
Dear Customer,

Your Senior Citizens' Savings Scheme account has been opened with a deposit of
Rs. {num(money(100000, 3000000, paise=False, step=1000), ind=True)} at 8.2% p.a. Interest will be credited quarterly.
Account no. XXXXXX{digits(4, False)}. Maturity date: {fdate(add_years(sent, 5))}.

{pick(['State Bank of India', 'Bank of Baroda', 'Canara Bank'])}
"""
    fneg('fn_scss', 'fneg_scss', 'IN', 'Bank Alerts <alerts@psubank-mail.in>', 'SCSS account opened',
         body, ['small_savings', 'deposit_word', 'maturity_word'], sent)


@dneg(1)
def fn_ssy():
    sent = dec_day()
    body = (f"Rs.{num(money(1000, 150000, paise=False), ind=True)} credited to Sukanya Samriddhi A/c XX{digits(4, False)} "
            f"on {fdate(sent, 'dmy/')}. -Post Office")
    fneg('fn_ssy', 'fneg_ssy', 'IN', 'AD-INPOST', '', body, ['small_savings', 'sms_style'], sent)


@dneg(1)
def fn_tsukuk():
    sent = dec_day()
    body = f"""
Dear Investor,

Your subscription to the UAE Ministry of Finance Treasury Sukuk (T-Sukuk), 3-year
tenor, has been allotted.

Nominal amount: AED {num(money(10000, 500000, paise=False, step=1000))}
Profit rate: 4.10%
Settlement date: {fdate(sent)}
Maturity date: {fdate(add_years(sent, 3))}

Emirates NBD Securities
"""
    fneg('fn_tsukuk', 'fneg_sukuk', 'AE', 'Emirates NBD Securities <securities@emiratesnbd.com>',
         'T-Sukuk allotment', body, ['sukuk', 'uae', 'maturity_word', 'rate_word'], sent)


@dneg(1)
def fn_tbill():
    sent = dec_day()
    body = f"""
Your bid in the 182-day T-Bill auction via RBI Retail Direct has been allotted.
Face value: Rs. {num(money(25000, 500000, paise=False, step=25000), ind=True)}
Cut-off yield: 6.58%
Maturity date: {fdate(sent + dt.timedelta(days=182))}
"""
    fneg('fn_tbill', 'fneg_tbill', 'IN', 'RBI Retail Direct <rbiretaildirect@rbi.org.in>',
         'T-Bill allotment', body, ['gsec', 'maturity_word'], sent)


@dneg(1)
def fn_ncd():
    sent = dec_day()
    body = f"""
Allotment advice - Secured Redeemable Non-Convertible Debentures

Issuer: {pick(['Muthoot Finance Ltd', 'IIFL Finance Ltd', 'Shriram Finance Ltd'])}
Series: IV (cumulative)
NCDs allotted: {R.randint(10, 200)}
Face value: Rs 1,000 each
Coupon: {pct(pick([875, 900, 925, 950]), '% p.a.')}
Deemed date of allotment: {fdate(sent)}
Redemption date: {fdate(add_months(sent, 60))}
Credited to demat account IN30{digits(4)}{digits(8)}
"""
    fneg('fn_ncd', 'fneg_ncd', 'IN', 'KFintech <einward@kfintech.com>', 'NCD allotment advice',
         body, ['ncd', 'maturity_word', 'rate_word'], sent)


@dneg(1)
def fn_gold_monetisation():
    sent = dec_day()
    body = f"""
Dear Customer,

Your deposit under the Gold Monetisation Scheme (medium term) has been accepted.
Gold deposited: {R.randint(20, 150)}.{digits(2, False)} grams (995 fineness)
Interest: 2.25% p.a.
Deposit certificate: GMS{digits(8)}

{pick(['State Bank of India', 'Bank of Baroda'])}
"""
    fneg('fn_gold_monetisation', 'fneg_gold_deposit', 'IN', 'Bank <gms@psubank-mail.in>',
         'Gold Monetisation Scheme deposit', body, ['gold', 'deposit_word'], sent)


@dneg(2)
def fn_security_deposit():
    sent = dec_day()
    if R.random() < 0.5:
        body = f"""
Dear Customer,

Your security deposit of AED {num(money(1000, 4000, paise=False))} for premise number {digits(9)} has
been received. Your DEWA account {digits(10)} is now active.
"""
        fneg('fn_security_deposit', 'fneg_security_deposit', 'AE', 'DEWA <noreply@dewa.gov.ae>',
             'Security deposit received', body, ['utility', 'deposit_word', 'uae'], sent)
    else:
        body = f"""
Hi,

As agreed, we have refunded your rental security deposit of AED {num(money(4000, 15000, paise=False))} by
bank transfer today, less AED {num(money(200, 900, paise=False))} for repainting.

Regards,
{person('AE')}
{pick(['Betterhomes', 'Allsopp & Allsopp', 'Haus & Haus'])} Property Management
"""
        fneg('fn_security_deposit', 'fneg_security_deposit', 'AE', 'Property Management <leasing@propertymail.ae>',
             'Security deposit refund', body, ['rent', 'deposit_word', 'uae'], sent)


@dneg(1)
def fn_cash_deposit():
    sent = dec_day()
    body = (f"Cash deposit of AED {num(money(500, 20000, paise=False))} at CDM {pick(['Deira City Centre', 'Al Wahda Mall'])} "
            f"credited to your account XXX{digits(4, False)} on {fdate(sent, 'dmy/')}. -ADCB")
    fneg('fn_cash_deposit', 'fneg_cash_deposit', 'AE', 'ADCBAlert', '', body,
         ['sms_style', 'deposit_word', 'uae'], sent)


@dneg(1)
def fn_cheque_deposit():
    sent = dec_day()
    body = (f"Cheque no. {digits(6)} for Rs.{num(money(5000, 300000), ind=True)} deposited in A/c XX{digits(4, False)} "
            f"has been sent for clearing. -Canara Bank")
    fneg('fn_cheque_deposit', 'fneg_cheque_deposit', 'IN', 'CP-CANBNK', '', body,
         ['sms_style', 'deposit_word'], sent)


@dneg(1)
def fn_salary_credit():
    sent = day(2026, 11, 28)
    body = (f"Your a/c XX{digits(4, False)} is credited with AED {num(money(9000, 40000))} on {fdate(sent, 'd Mon Y')} "
            f"(SALARY {pick(['FALCON RIDGE LOGISTICS', 'CRESCENT DATA SYSTEMS'])}). Avl bal AED {num(money(10000, 90000))}. -Emirates NBD")
    fneg('fn_salary_credit', 'fneg_salary_credit', 'AE', 'EmiratesNBD', '', body,
         ['sms_style', 'credit', 'uae'], sent)


@dneg(1)
def fn_hotel_deposit():
    sent = dec_day()
    body = f"""
Reservation confirmed - {pick(['Atlantis The Palm', 'Rixos Premium JBR', 'Address Downtown'])}

Check-in: {fdate(ahead(sent, 5, 30))}
A refundable deposit of AED 500 per night will be held on your card at check-in.
"""
    fneg('fn_hotel_deposit', 'fneg_hotel_deposit', 'AE', 'Reservations <reservations@hotelmail.ae>',
         'Reservation confirmation', body, ['travel', 'deposit_word', 'uae'], sent)


@dneg(1)
def fn_crypto_deposit():
    sent = dec_day()
    body = f"""
Deposit successful

Your deposit of {R.randint(1, 9)}.{digits(4, False)} USDT has been credited to your spot wallet.
Network: TRC20
Time: {fdate(sent, 'iso')} {R.randint(0, 23):02d}:{R.randint(0, 59):02d} UTC
"""
    fneg('fn_crypto_deposit', 'fneg_crypto_deposit', 'AE', 'Binance <do-not-reply@binance.com>',
         '[Binance] Deposit successful', body, ['crypto', 'deposit_word'], sent)


@dneg(1)
def fn_broker_funds():
    sent = dec_day()
    body = (f"Funds of Rs.{num(money(5000, 300000, paise=False), ind=True)} added to your trading account "
            f"{letters(2)}{digits(4)} on {fdate(sent, 'dmy/')} via UPI. -Zerodha")
    fneg('fn_broker_funds', 'fneg_broker_funds', 'IN', 'Zerodha <no-reply@zerodha.net>',
         'Funds added', body, ['broker', 'credit'], sent)


@dneg(1)
def fn_loan_against_fd():
    sent = dec_day()
    body = f"""
Dear Customer,

Your overdraft against Fixed Deposit has been sanctioned.

Overdraft limit: Rs. {num(money(50000, 800000, paise=False, step=1000), ind=True)} (90% of deposit value)
Interest: deposit rate + 2.00%
Linked FD: XXXXXX{digits(4, False)}
Validity: till maturity of the linked FD

{pick(['ICICI Bank', 'HDFC Bank', 'Axis Bank'])}
"""
    fneg('fn_loan_against_fd', 'fneg_loan_against_fd', 'IN', 'Loans <loans@bankmail.in>',
         'Overdraft against FD sanctioned', body, ['loan', 'fd_word'], sent)


@dneg(1)
def fn_lien():
    sent = dec_day()
    body = (f"Lien of AED {num(money(10000, 200000, paise=False))} marked on your deposit XXX{digits(4, False)} "
            f"against credit card limit. -Mashreq")
    fneg('fn_lien', 'fneg_lien', 'AE', 'MASHREQ', '', body, ['lien', 'sms_style', 'uae'], sent)


@dneg(1)
def fn_dicgc():
    sent = dec_day()
    body = """
Deposits held by you with the bank (savings, current, fixed and recurring) are
insured by the Deposit Insurance and Credit Guarantee Corporation (DICGC) up to
Rs 5 lakh per depositor. Know more at dicgc.org.in.
"""
    fneg('fn_dicgc', 'fneg_dicgc', 'IN', 'Ujjivan Small Finance Bank <info@ujjivansfb.in>',
         'Your deposits are insured', body, ['regulatory', 'fd_word'], sent)


@dneg(1)
def fn_nomination():
    sent = dec_day()
    body = (f"Nomination registered for your FD A/c XX{digits(4, False)}. Nominee: {person('IN')}. "
            f"If not done by you, call 1800{digits(7)}. -Kotak Bank")
    fneg('fn_nomination', 'fneg_nomination', 'IN', 'VM-KOTAKB', '', body, ['servicing', 'sms_style', 'fd_word'], sent)


@dneg(1)
def fn_rekyc():
    sent = dec_day()
    body = """
Dear Customer, your KYC is due for periodic update. Please update it to continue
uninterrupted operations in your savings and deposit accounts. -Bank of India
"""
    fneg('fn_rekyc', 'fneg_kyc', 'IN', 'BZ-BOIIND', '', body, ['kyc', 'sms_style'], sent)


@dneg(1)
def fn_sb_interest():
    sent = dec_day()
    body = (f"Savings interest of AED {num(money(5, 400))} credited to your account XXX{digits(4, False)} "
            f"for November. -Wio")
    fneg('fn_sb_interest', 'fneg_sb_interest', 'AE', 'Wio', '', body, ['interest_credit', 'sms_style', 'uae'], sent)


@dneg(1)
def fn_statement_summary():
    sent = dec_day(1, 6)
    body = f"""
Your consolidated statement for November 2026

Savings account XXXX{digits(4, False)}     Balance  Rs. {num(money(20000, 400000), ind=True)}
Fixed deposits (3)            Balance  Rs. {num(money(200000, 2000000), ind=True)}
Recurring deposit (1)         Balance  Rs. {num(money(10000, 100000), ind=True)}

The detailed statement is attached (password: your date of birth).
IDFC FIRST Bank
"""
    fneg('fn_statement_summary', 'fneg_statement_summary', 'IN', 'IDFC FIRST Bank <estatement@idfcfirstbank.com>',
         'Your November statement', body, ['statement', 'fd_word'], sent)


@dneg(1)
def fn_calculator():
    sent = dec_day()
    p = money(100000, 1000000, paise=False, step=10000)
    body = f"""
Your FD calculation

Deposit: Rs. {num(p, ind=True)}
Tenure: 2 years
Rate: 7.25%
Estimated maturity value: Rs. {num(maturity_value(p, 725, 730), ind=True)}

Open this FD now in the app.
"""
    fneg('fn_calculator', 'fneg_calculator', 'IN', 'Groww <noreply@groww.in>', 'Your FD calculation',
         body, ['calculator', 'maturity_word', 'rate_word'], sent)


@dneg(1)
def fn_booking_failed():
    sent = dec_day()
    body = f"""
Dear Customer,

Your request to open a Fixed Deposit of Rs. {num(money(10000, 300000, paise=False), ind=True)} could not be
completed due to a technical error. The amount debited, if any, will be reversed to
your account within 3 working days. Ref: {digits(12)}.

AU Small Finance Bank
"""
    fneg('fn_booking_failed', 'fneg_booking_failed', 'IN', 'AU Small Finance Bank <customercare@aubank.in>',
         'FD booking unsuccessful', body, ['failed', 'fd_word'], sent)


@dneg(1)
def fn_booking_pending():
    sent = dec_day()
    body = f"""
We have received your request to book a fixed deposit of ₹{num(money(10000, 200000, paise=False), ind=True, dec=False)} with
Suryoday Small Finance Bank. The bank will confirm the booking within 1 working
day and share the FD advice with you.

Team Stable Money
"""
    fneg('fn_booking_pending', 'fneg_booking_pending', 'IN', 'Stable Money <hello@stablemoney.in>',
         'FD request received', body, ['pending', 'marketplace'], sent)


@dneg(1)
def fn_sweep_promo():
    sent = dec_day()
    body = """
Make your idle savings earn FD-like returns with Auto Sweep. Balances above
Rs 50,000 automatically move into a fixed deposit and sweep back when you need
them. Activate on the app.
"""
    fneg('fn_sweep_promo', 'fneg_sweep_promo', 'IN', 'Federal Bank <offers@federalbank.co.in>',
         'Your savings can earn more', body, ['marketing', 'fd_word'], sent)


@dneg(1)
def fn_corporate_fd_ad():
    sent = dec_day()
    body = """
Shriram Finance Fixed Deposit - up to 8.65% p.a. for 60 months.
CRISIL AA+/Stable rated. Senior citizens get 0.50% extra. Invest online today.
"""
    fneg('fn_corporate_fd_ad', 'fneg_corporate_fd_ad', 'IN', 'Shriram Finance <fd@shriramfinance.in>',
         'Earn up to 8.65% p.a.', body, ['marketing', 'rate_word'], sent)


@dneg(1)
def fn_debt_fund():
    sent = dec_day()
    body = f"""
Purchase confirmation

Scheme: {pick(['HDFC Corporate Bond Fund - Direct Growth', 'ICICI Prudential Short Term Fund - Direct Growth'])}
Amount: Rs. {num(money(10000, 500000, paise=False), ind=True)}
NAV date: {fdate(sent)}
Units allotted: {R.randint(100, 9000)}.{digits(3, False)}
"""
    fneg('fn_debt_fund', 'fneg_debt_fund', 'IN', 'CAMS <donotreply@camsonline.com>',
         'Purchase confirmation', body, ['mf', 'debt'], sent)


@dneg(1)
def fn_fmp_maturity():
    sent = dec_day()
    body = f"""
Your investment in {pick(['Aditya Birla SL Fixed Term Plan Series UZ', 'SBI Fixed Maturity Plan Series 64'])}
has matured on {fdate(sent)}. Redemption proceeds of Rs. {num(money(50000, 800000), ind=True)} will be
credited to your registered bank account.
"""
    fneg('fn_fmp_maturity', 'fneg_fmp', 'IN', 'KFintech <service@kfintech.com>', 'FMP maturity',
         body, ['mf', 'maturity_word'], sent)


@dneg(1)
def fn_secured_card():
    sent = dec_day()
    body = f"""
Congratulations! Your credit card against fixed deposit is approved with a limit
of Rs. {num(money(20000, 200000, paise=False, step=1000), ind=True)}. Your FD continues to earn interest.
"""
    fneg('fn_secured_card', 'fneg_secured_card', 'IN', 'OneCard <hello@getonecard.app>',
         'Your card is approved', body, ['card', 'fd_word'], sent)


@dneg(1)
def fn_savings_profit():
    sent = dec_day()
    body = (f"Profit of AED {num(money(10, 500))} for November has been credited to your Al Islami "
            f"savings account XXX{digits(4, False)}. Expected profit rate 1.25%. -DIB")
    fneg('fn_savings_profit', 'fneg_savings_profit', 'AE', 'DIB', '', body,
         ['islamic', 'sms_style', 'uae', 'rate_word'], sent)


@dneg(1)
def fn_card_statement():
    sent = dec_day(1, 6)
    body = f"""
Credit card statement - November 2026
Total due: Rs. {num(money(5000, 90000), ind=True)}
Minimum due: Rs. {num(money(500, 5000), ind=True)}
Due date: {fdate(ahead(sent, 15, 20))}
"""
    fneg('fn_card_statement', 'fneg_card_statement', 'IN', 'HDFC Bank Credit Cards <emailstatements.cards@hdfcbank.net>',
         'Your credit card statement', body, ['statement', 'card'], sent)


@dneg(1)
def fn_loan_emi():
    sent = dec_day()
    body = (f"EMI of AED {num(money(1200, 4500))} for your auto loan {digits(10)} will be debited on "
            f"{fdate(ahead(sent, 2, 10), 'dmy/')}. -RAKBANK")
    fneg('fn_loan_emi', 'fneg_loan', 'AE', 'RAKBANK', '', body, ['loan', 'sms_style', 'uae'], sent)


@dneg(1)
def fn_maturity_instruction():
    sent = dec_day()
    body = (f"Maturity instruction for your FD XX{digits(4, False)} changed to 'Credit to savings account' "
            f"as requested on {fdate(sent, 'dmy/')}. -ICICI Bank")
    fneg('fn_maturity_instruction', 'fneg_instruction_change', 'IN', 'AX-ICICIT', '', body,
         ['servicing', 'sms_style', 'maturity_word'], sent)


@dneg(1)
def fn_earnest_money():
    sent = dec_day()
    body = f"""
Dear {first(person('IN'))},

We acknowledge receipt of your booking deposit of Rs. {num(money(100000, 500000, paise=False, step=10000), ind=True)} for
Unit {R.randint(101, 2201)}, Tower {pick('ABCD')}, {pick(['Prestige Lakeside Habitat', 'Godrej Woods', 'Sobha Neopolis'])}.

Sales Team
"""
    fneg('fn_earnest_money', 'fneg_booking_deposit', 'IN', 'Sales <sales@developer-mail.in>',
         'Booking deposit received', body, ['property', 'deposit_word'], sent)


@dneg(1)
def fn_bond_coupon():
    sent = dec_day()
    body = (f"Interest of Rs.{num(money(1000, 30000), ind=True)} on {pick(['7.35% NHAI Tax Free Bonds', '8.75% Muthoot NCD'])} "
            f"credited to your bank a/c XX{digits(4, False)} on {fdate(sent, 'dmy/')}.")
    fneg('fn_bond_coupon', 'fneg_bond_coupon', 'IN', 'KFintech <service@kfintech.com>',
         'Interest payment', body, ['bond', 'interest_credit'], sent)


# ============================================================ CAS statements


def isin_check(body11):
    s = ''.join(str(int(ch, 36)) for ch in body11)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return body11 + str((10 - total % 10) % 10)


def _alnum(n):
    return ''.join(R.choice('0123456789ABCDEFGHJKLMNPQRSTUVWXYZ') for _ in range(n))


def isin_equity():
    return isin_check(f'INE{digits(3, False)}{R.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ")}01{digits(2, False)}')


def isin_ncd(sec='07'):
    return isin_check(f'INE{digits(3, False)}{R.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ")}{sec}{_alnum(2)}')


def isin_gsec(yy):
    return isin_check(f'IN0020{yy:02d}{digits(3, False)}')


def isin_sdl(state, yy):
    return isin_check(f'IN{state:02d}20{yy:02d}{digits(3, False)}')


def isin_tbill(year):
    return isin_check(f'IN00{year}X{digits(2, False)}')


def isin_fund():
    return isin_check(f'INF{digits(3)}{R.choice("ABCDEFGHJKLMNPRSTUVWXYZ")}01{R.choice("ABCDEFGHJKLMNPRSTUVWXYZ")}{R.choice("0123456789ABCDEFGHJKLMNPRSTUVWXYZ")}')


CODE_MON = ['JA', 'FB', 'MR', 'AP', 'MY', 'JN', 'JL', 'AG', 'SP', 'OC', 'NV', 'DC']


def code_date(d):
    return f'{d.day:02d}{CODE_MON[d.month - 1]}{d.year % 100:02d}'


def money_ind(minor):
    return num(minor, ind=True)


def val(units, price_minor):
    return int(round(units * price_minor))


def rand_date(y0, y1):
    return day(R.randint(y0, y1), R.randint(1, 12), R.randint(1, 28))


EQ_NAMES = ['ASIAN PAINTS LIMITED', 'INFOSYS LIMITED', 'HDFC BANK LIMITED',
            'TATA CONSULTANCY SERVICES LTD', 'LARSEN AND TOUBRO LIMITED',
            'ITC LIMITED', 'BAJAJ FINANCE LIMITED', 'TITAN COMPANY LIMITED',
            'NESTLE INDIA LIMITED', 'SUN PHARMACEUTICAL INDUSTRIES LTD',
            'MARUTI SUZUKI INDIA LIMITED', 'DIVIS LABORATORIES LIMITED',
            'POLYCAB INDIA LIMITED', 'PIDILITE INDUSTRIES LIMITED']


def eq_rows(n, names=None):
    names = names or R.sample(EQ_NAMES, n)
    rows = []
    for nm in names[:n]:
        units = R.randint(5, 400)
        price = money(80, 6500)
        rows.append({'isin': isin_equity(), 'name': nm, 'units': units, 'price': price,
                     'fv': pick([100, 200, 500, 1000]), 'value': val(units, price)})
    return rows


CAS = []


def cas_sample(sid, depository, stmt, equities, funds, tags, text, holdings):
    CAS.append({'id': sid, 'depository': depository, 'statement_date': iso(stmt),
                'equities': equities, 'funds': funds, 'tags': tags,
                'file': f'cas/{sid}.txt', 'holdings': holdings, '_text': text})


def h(isin, security, units, value, coupon=None, fv=None, matures=None, year=None, perpetual=False):
    x = {'isin': isin, 'security': security, 'units': units, 'value_minor': value}
    if coupon is not None:
        x['coupon_bps'] = coupon
    if fv is not None:
        x['face_value_minor'] = fv
    if matures is not None:
        x['matures_on'] = iso(matures)
    elif year is not None:
        x['maturity_year'] = year
    if perpetual:
        x['perpetual'] = True
    return x


def cas1_nsdl_summary_sections():
    stmt = day(2026, 11, 30)
    who = person('IN')
    eqs = eq_rows(4)
    # corporate bonds with coupon and full maturity date in columns
    ncd1 = dict(isin=isin_ncd('07'), name='SATYAM HOUSING FINANCE LTD SERIES III SECURED NCD',
                coupon=pick([885, 910, 935]), mat=rand_date(2028, 2031), units=R.randint(20, 150),
                price=money(985, 1035), fv=100000)
    ncd2 = dict(isin=isin_ncd('08'), name='KAVERI INFRA CREDIT LIMITED UNSECURED SUBORDINATED BONDS',
                coupon=pick([960, 990, 1015]), mat=rand_date(2029, 2033), units=R.randint(10, 60),
                price=money(990, 1040), fv=100000)
    gs_year = R.randint(2033, 2039)
    gs = dict(isin=isin_gsec(R.randint(23, 25)), name=f'{pick(["7.10", "7.18", "6.92", "7.26"])}% GOVT. STOCK {gs_year}',
              units=pick([200, 300, 500]), price=money(98, 104))
    gs['coupon'] = int(round(float(gs['name'].split('%')[0]) * 100))
    sdl_mat = rand_date(2031, 2036)
    sdl_state = pick([('TAMIL NADU', 32), ('MAHARASHTRA', 22), ('KERALA', 18), ('GUJARAT', 15)])
    sdl_c = pick([716, 728, 742, 755])
    sdl = dict(isin=isin_sdl(sdl_state[1], R.randint(22, 25)),
               name=f'{sdl_c / 100:.2f}% {sdl_state[0]} SDL {fdate(sdl_mat, "dmy-")}',
               units=pick([100, 250, 400]), price=money(99, 103))
    sgb = dict(isin=isin_gsec(R.randint(19, 23)), name=f'SGB {pick(["2020-21 SERIES VIII", "2021-22 SERIES IV", "2022-23 SERIES II"])} 2.50%',
               units=R.randint(4, 40), price=money(7200, 8100))
    fund1 = (isin_fund(), 'PARAG PARIKH FLEXI CAP FUND - DIRECT PLAN GROWTH')
    fund2 = (isin_fund(), 'HDFC SHORT TERM DEBT FUND - DIRECT GROWTH')
    for b in (ncd1, ncd2):
        b['value'] = val(b['units'], b['price'])
    for b in (gs, sdl, sgb):
        b['value'] = val(b['units'], b['price'])
    eq_total = sum(e['value'] for e in eqs)
    debt_total = ncd1['value'] + ncd2['value'] + gs['value'] + sdl['value'] + sgb['value']
    mf1 = money(80000, 400000)
    mf2 = money(50000, 250000)
    total = eq_total + debt_total + mf1 + mf2
    lines = [
        'NSDL',
        'Consolidated Account Statement',
        f'CAS ID: NSDLCAS{digits(9)}',
        'Statement for the period from 01-Nov-2026 to 30-Nov-2026',
        '',
        who.upper(),
        f'{R.randint(10, 99)} {pick(["LINK ROAD", "MG ROAD", "NEHRU NAGAR"])}, {pick(["PUNE", "BENGALURU", "KOCHI"])}',
        f'PAN: {letters(5)}XXXX{letters(1)}',
        '',
        'YOUR CONSOLIDATED PORTFOLIO VALUE',
        f'₹ {money_ind(total)}',
        '',
        'Summary of value of holdings across accounts',
        'Account Type            Account Details                    Value in ₹',
        f'NSDL Demat Account      DP ID: IN30{digits(4)}  Client ID: {digits(8)}   {money_ind(eq_total + debt_total)}',
        f'Mutual Fund Folios      2 Folios                           {money_ind(mf1 + mf2)}',
        '',
        'Asset Class Allocation',
        f'Equities                {money_ind(eq_total)}',
        f'Corporate Bonds         {money_ind(ncd1["value"] + ncd2["value"])}',
        f'Government Securities   {money_ind(gs["value"] + sdl["value"] + sgb["value"])}',
        f'Mutual Funds            {money_ind(mf1 + mf2)}',
        '',
        '-' * 78,
        'NSDL Demat Account',
        f'{pick(["ZERODHA BROKING LIMITED", "HDFC SECURITIES LIMITED", "ICICI SECURITIES LIMITED"])}',
        f'DP ID: IN30{digits(4)}    Client ID: {digits(8)}',
        'Holdings as on 30-Nov-2026',
        '',
        'Equities (E)',
        'ISIN           Company Name                         Face Value  No. of Shares  Market Price   Value',
    ]
    for e in eqs:
        lines.append(f'{e["isin"]}   {e["name"]:<36} {num(e["fv"]):>10}  {e["units"]:>13}  {num(e["price"], ind=True):>12}  {money_ind(e["value"]):>14}')
    lines += [f'{"Sub Total":<89}{money_ind(eq_total):>14}', '',
              'Corporate Bonds (CB)',
              'ISIN           Security Name                                       Coupon   Maturity Date  Face Value  Quantity  Market Price  Value']
    for b in (ncd1, ncd2):
        lines.append(f'{b["isin"]}   {b["name"]:<51} {b["coupon"] / 100:.2f}%   {fdate(b["mat"], "dMonY")}    {num(b["fv"]):>9}  {b["units"]:>8}  {num(b["price"], ind=True):>12}  {money_ind(b["value"]):>12}')
    lines += [f'{"Sub Total":<128}{money_ind(ncd1["value"] + ncd2["value"]):>12}', '',
              'Government Securities (GS)',
              'ISIN           Security Name                          Face Value  Quantity  Market Price  Value']
    for b in (gs, sdl):
        lines.append(f'{b["isin"]}   {b["name"]:<38} {num(10000):>10}  {b["units"]:>8}  {num(b["price"], ind=True):>12}  {money_ind(b["value"]):>12}')
    lines += ['',
              'Sovereign Gold Bonds (SGB)',
              'ISIN           Security Name                          Units (grams)  Market Price  Value',
              f'{sgb["isin"]}   {sgb["name"]:<38} {sgb["units"]:>13}  {num(sgb["price"], ind=True):>12}  {money_ind(sgb["value"]):>12}',
              '',
              '-' * 78,
              'Mutual Fund Folios (F)',
              'ISIN           Scheme Name                                         Folio No.      Units        NAV        Value',
              f'{fund1[0]}   {fund1[1]:<51} {digits(8)}/{digits(2)}  {R.randint(500, 4000)}.{digits(3, False)}  {R.randint(60, 90)}.{digits(4, False)}  {money_ind(mf1)}',
              f'{fund2[0]}   {fund2[1]:<51} {digits(8)}     {R.randint(1000, 9000)}.{digits(3, False)}  {R.randint(28, 34)}.{digits(4, False)}  {money_ind(mf2)}',
              '',
              'Note: Market value of debt securities is indicative and based on the last traded or valuation price.',
              'NSDL - National Securities Depository Limited']
    holdings = [
        h(ncd1['isin'], 'corporateBond', ncd1['units'], ncd1['value'], ncd1['coupon'], ncd1['fv'], ncd1['mat']),
        h(ncd2['isin'], 'corporateBond', ncd2['units'], ncd2['value'], ncd2['coupon'], ncd2['fv'], ncd2['mat']),
        h(gs['isin'], 'government', gs['units'], gs['value'], gs['coupon'], 10000, year=gs_year),
        h(sdl['isin'], 'government', sdl['units'], sdl['value'], sdl_c, 10000, sdl_mat),
        h(sgb['isin'], 'goldBond', sgb['units'], sgb['value'], 250),
    ]
    cas_sample('cas11_01_nsdl_summary_sections', 'nsdl', stmt, len(eqs), 2,
               ['nsdl', 'summary_first', 'asset_allocation', 'subordinated_bond',
                'sdl_full_date', 'gsec_year_only', 'sgb_coupon_in_name', 'debt_mf_folio'],
               '\n'.join(lines) + '\n', holdings)


def cdsl_header(who, bo, stmt_from, stmt_to):
    return [
        'CDSL',
        'Central Depository Services (India) Limited',
        'CONSOLIDATED ACCOUNT STATEMENT (CAS)',
        f'STATEMENT FOR THE PERIOD FROM {stmt_from} TO {stmt_to}',
        '',
        f'CAS ID : {digits(10)}',
        who.upper(),
        f'FLAT {R.randint(101, 1204)}, {pick(["SKYLINE TOWERS", "GREEN ACRES", "PALM GROVE"])}',
        f'{pick(["MUMBAI 400076", "HYDERABAD 500081", "CHENNAI 600041"])}',
        f'PAN : {letters(5)}XXXX{letters(1)}',
        '',
        f'BO ID : {bo}',
        f'DP NAME : {pick(["ANGEL ONE LIMITED", "KOTAK SECURITIES LIMITED", "UPSTOX SECURITIES PRIVATE LIMITED"])}',
    ]


def cas2_cdsl_coded():
    stmt = day(2026, 11, 30)
    who = person('IN')
    bo = f'120{digits(13, False)}'
    eqs = eq_rows(3)
    ncd1_m = rand_date(2028, 2031)
    ncd1 = dict(isin=isin_ncd('07'), coupon=pick([900, 925, 950]), mat=ncd1_m, fv=100000,
                units=R.randint(30, 200), price=money(995, 1030))
    ncd1['name'] = f'NAVBHARAT CAP FIN LTD SR IV {ncd1["coupon"] / 100:.2f} NCD {code_date(ncd1_m)} FVRS1000'
    tf_m = rand_date(2029, 2035)
    tf = dict(isin=isin_ncd('07'), coupon=pick([700, 728, 735, 750]), mat=tf_m, fv=100000,
              units=R.randint(50, 400), price=money(1040, 1120))
    tf['name'] = f'NATL HIGHWAYS AUTH OF IND {tf["coupon"] / 100:.2f} TAX FREE BD {code_date(tf_m)} FVRS1000'
    lac_m = rand_date(2027, 2030)
    lac = dict(isin=isin_ncd('07'), coupon=pick([840, 865, 880]), mat=lac_m, fv=10000000,
               units=R.randint(1, 3), price=money(99500, 101800, step=10))
    lac['name'] = f'VARDHAN HOUSING FIN LTD {lac["coupon"] / 100:.2f}% NCD {code_date(lac_m)} FVRS1LAC'
    pledged = R.randint(5, ncd1['units'] // 2)
    gs_year = R.randint(2030, 2034)
    gs_c = pick([638, 654, 679, 718])
    gs = dict(isin=isin_gsec(R.randint(20, 24)), name=f'GOI LOAN {gs_c / 100:.2f}% {gs_year}',
              units=pick([100, 200, 400]), price=money(97, 103))
    etf = (isin_fund(), 'NIPPON INDIA ETF NIFTY BEES', R.randint(50, 500), money(250, 300))
    for b in (ncd1, tf, lac, gs):
        b['value'] = val(b['units'], b['price'])
    lines = cdsl_header(who, bo, '01-11-2026', '30-11-2026') + [
        '',
        'HOLDING STATEMENT AS ON 30-11-2026',
        '',
        f'{"ISIN":<13} {"ISIN NAME":<58} {"CURR. BAL":>10} {"FREE BAL":>10} {"PLEDGE BAL":>10} {"RATE":>12} {"VALUE (RS.)":>16}',
    ]
    allrows = []
    for e in eqs:
        allrows.append((e['isin'], e['name'], e['units'], e['units'], 0, e['price'], e['value']))
    allrows.append((ncd1['isin'], ncd1['name'], ncd1['units'], ncd1['units'] - pledged, pledged, ncd1['price'], ncd1['value']))
    allrows.append((tf['isin'], tf['name'], tf['units'], tf['units'], 0, tf['price'], tf['value']))
    allrows.append((lac['isin'], lac['name'], lac['units'], lac['units'], 0, lac['price'], lac['value']))
    allrows.append((gs['isin'], gs['name'], gs['units'], gs['units'], 0, gs['price'], gs['value']))
    allrows.append((etf[0], etf[1], etf[2], etf[2], 0, etf[3], val(etf[2], etf[3])))
    R.shuffle(allrows)
    for r in allrows:
        lines.append(f'{r[0]:<13} {r[1]:<58} {r[2]:>10.3f} {r[3]:>10.3f} {r[4]:>10.3f} {num(r[5], ind=True):>12} {money_ind(r[6]):>16}')
    total = sum(r[6] for r in allrows)
    lines += [
        f'{"PORTFOLIO VALUE":<106}{money_ind(total):>16}',
        '',
        'NOTE: Pledged balances are included in the current balance. Rate shown is the closing price or',
        'the valuation price for unlisted debt securities as on the statement date.',
        '',
        'TRANSACTIONS FOR THE PERIOD 01-11-2026 TO 30-11-2026',
        'NO TRANSACTIONS DURING THE PERIOD',
    ]
    holdings = [
        h(ncd1['isin'], 'corporateBond', ncd1['units'], ncd1['value'], ncd1['coupon'], 100000, ncd1_m),
        h(tf['isin'], 'corporateBond', tf['units'], tf['value'], tf['coupon'], 100000, tf_m),
        h(lac['isin'], 'corporateBond', lac['units'], lac['value'], lac['coupon'], 10000000, lac_m),
        h(gs['isin'], 'government', gs['units'], gs['value'], gs_c, year=gs_year),
    ]
    cas_sample('cas11_02_cdsl_coded_fixed', 'cdsl', stmt, len(eqs), 1,
               ['cdsl', 'coded_names', 'pledged_balance', 'tax_free_bond', 'fvrs1lac',
                'goi_loan_year_only', 'shuffled_rows', 'decimal_units', 'etf_skipped'],
               '\n'.join(lines) + '\n', holdings)


def cas3_cdsl_equity_only():
    stmt = day(2026, 10, 31)
    who = person('AE')
    bo = f'130{digits(13, False)}'
    eqs = eq_rows(5)
    funds = [
        (isin_fund(), 'BHARAT BOND ETF - APRIL 2032', R.randint(100, 2000), money(1150, 1350)),
        (isin_fund(), 'SBI ETF 10 YEAR GILT', R.randint(500, 3000), money(240, 270)),
        (isin_fund(), 'NIPPON INDIA ETF GOLD BEES', R.randint(500, 5000), money(70, 95)),
        (isin_fund(), 'ICICI PRUDENTIAL CORPORATE BOND FUND - DIRECT PLAN - GROWTH', R.randint(1000, 9000) + R.randint(0, 999) / 1000, money(30, 34)),
    ]
    lines = cdsl_header(who, bo, '01-10-2026', '31-10-2026') + [
        'NRI - REPATRIABLE',
        '',
        'HOLDING STATEMENT AS ON 31-10-2026',
        '| ISIN | Security | Current Bal | Free Bal | Lock-in Bal | Closing Price (Rs.) | Value (Rs.) |',
        '|---|---|---|---|---|---|---|',
    ]
    total = 0
    for e in eqs:
        lines.append(f'| {e["isin"]} | {e["name"]} | {e["units"]} | {e["units"]} | 0 | {num(e["price"], ind=True)} | {money_ind(e["value"])} |')
        total += e['value']
    lines += ['', 'MUTUAL FUND UNITS HELD IN DEMAT / ETFs',
              '| ISIN | Scheme | Units | NAV / Price (Rs.) | Value (Rs.) |', '|---|---|---|---|---|']
    for f in funds:
        v = val(f[2], f[3])
        total += v
        lines.append(f'| {f[0]} | {f[1]} | {f[2]} | {num(f[3], ind=True)} | {money_ind(v)} |')
    lines += ['', f'TOTAL PORTFOLIO VALUE : {money_ind(total)}', '',
              'This statement does not contain any debt securities held in your demat account.']
    cas_sample('cas11_03_cdsl_equity_only', 'cdsl', stmt, len(eqs), len(funds),
               ['cdsl', 'equity_only', 'pipe_table', 'bharat_bond_etf', 'gilt_etf',
                'corporate_bond_fund', 'nri'],
               '\n'.join(lines) + '\n', [])


def cas4_nsdl_debt_named_equities():
    stmt = day(2026, 11, 30)
    who = person('IN')
    names = ['SOVEREIGN SPECIALITY CHEMICALS LIMITED', 'BOND STREET HOSPITALITY LTD',
             'DEBENTURE MILLS INDIA LIMITED', 'GILT EDGE REALTY LIMITED',
             'TREASURY TOWERS INFRA LTD', 'COUPON KART RETAIL LIMITED',
             'SECURED LOGISTICS (INDIA) LIMITED', 'TAX FREE ZONE PARKS LIMITED',
             'NCD MOTORS LIMITED', 'MISSION 2035 POWER LIMITED']
    eqs = eq_rows(8, R.sample(names, 8))
    for e in eqs:
        e['fv'] = pick([100, 200, 1000])
    ncd_m = rand_date(2029, 2032)
    ncd = dict(isin=isin_ncd('07'), coupon=pick([875, 900, 920]), mat=ncd_m, units=R.randint(25, 120),
               price=money(990, 1025), fv=100000)
    ncd['name'] = f'{ncd["coupon"] / 100:.2f}% ARAVALLI FINCORP LTD SECURED NCD'
    sdl_year = R.randint(2034, 2038)
    sdl_c = pick([704, 719, 733])
    sdl = dict(isin=isin_sdl(pick([19, 27, 29]), R.randint(23, 25)),
               name=f'{sdl_c / 100:.2f}% {pick(["KARNATAKA", "RAJASTHAN", "WEST BENGAL"])} SDL {sdl_year}',
               units=pick([200, 300]), price=money(98, 102))
    gilt_etf = (isin_fund(), 'NIPPON INDIA ETF NIFTY 5 YR BENCHMARK G-SEC', R.randint(500, 4000), money(52, 60))
    liquid_etf = (isin_fund(), 'DSP LIQUID ETF', R.randint(5, 40), money(99900, 100100, step=1))
    for b in (ncd, sdl):
        b['value'] = val(b['units'], b['price'])
    lines = [
        'National Securities Depository Limited',
        'CONSOLIDATED ACCOUNT STATEMENT',
        'For the period 01-Nov-2026 to 30-Nov-2026',
        '',
        f'Name: {who.upper()}',
        f'NSDL ID: IN30{digits(4)}{digits(8)}',
        '',
        'HOLDINGS AS ON 30-Nov-2026',
        '',
        'EQUITY SHARES',
        f'{"ISIN":<14}{"Company":<44}{"Face Value":>11}{"Shares":>9}{"Price":>12}{"Value":>15}',
    ]
    for e in eqs:
        lines.append(f'{e["isin"]:<14}{e["name"]:<44}{num(e["fv"]):>11}{e["units"]:>9}{num(e["price"], ind=True):>12}{money_ind(e["value"]):>15}')
    lines += ['', 'DEBT SECURITIES',
              f'{"ISIN":<14}{"Description":<44}{"Coupon":>8}{"Maturity":>13}{"Face Value":>12}{"Qty":>6}{"Price":>11}{"Value":>14}',
              f'{ncd["isin"]:<14}{ncd["name"]:<44}{ncd["coupon"] / 100:>7.2f}%{fdate(ncd_m, "dmy/"):>13}{num(ncd["fv"]):>12}{ncd["units"]:>6}{num(ncd["price"], ind=True):>11}{money_ind(ncd["value"]):>14}',
              f'{sdl["isin"]:<14}{sdl["name"]:<44}{sdl_c / 100:>7.2f}%{sdl_year:>13}{num(10000):>12}{sdl["units"]:>6}{num(sdl["price"], ind=True):>11}{money_ind(sdl["value"]):>14}',
              '', 'EXCHANGE TRADED FUNDS',
              f'{"ISIN":<14}{"Scheme":<44}{"Units":>9}{"Price":>12}{"Value":>15}']
    for f in (gilt_etf, liquid_etf):
        lines.append(f'{f[0]:<14}{f[1]:<44}{f[2]:>9}{num(f[3], ind=True):>12}{money_ind(val(f[2], f[3])):>15}')
    lines += ['', 'End of statement']
    holdings = [
        h(ncd['isin'], 'corporateBond', ncd['units'], ncd['value'], ncd['coupon'], 100000, ncd_m),
        h(sdl['isin'], 'government', sdl['units'], sdl['value'], sdl_c, 10000, year=sdl_year),
    ]
    cas_sample('cas11_04_nsdl_debt_named_equities', 'nsdl', stmt, len(eqs), 2,
               ['nsdl', 'debt_sounding_equity_names', 'year_in_equity_name', 'gilt_etf',
                'liquid_etf', 'sdl_year_only', 'coupon_in_column'],
               '\n'.join(lines) + '\n', holdings)


def cas5_cdsl_two_bo_pages():
    stmt = day(2026, 11, 30)
    who = person('IN')
    bo1 = f'120{digits(13, False)}'
    bo2 = f'130{digits(13, False)}'
    names = R.sample(EQ_NAMES, 3)
    eq1 = eq_rows(2, names[:2])
    eq2 = eq_rows(1, names[2:])
    perp = dict(isin=isin_ncd('08'), coupon=pick([755, 790, 810]), units=1,
                price=money(9950000, 10150000, step=100), fv=1000000000)
    perp['name'] = f'BHARAT UNION BANK SR-II {perp["coupon"] / 100:.2f} BD PERPETUAL FVRS1CR'
    mld_m = rand_date(2027, 2029)
    mld = dict(isin=isin_ncd('07'), mat=mld_m, units=R.randint(1, 5), price=money(104000, 118000, step=5), fv=10000000)
    mld['name'] = f'SAHYADRI FIN SERV LTD SR 42 MKT LINKED NCD {code_date(mld_m)} FVRS1LAC'
    tb_m = day(2027, R.randint(3, 10), R.randint(1, 28))
    tb = dict(isin=isin_tbill(2026), mat=tb_m, units=pick([500, 1000, 2000]), price=money(96, 99))
    tb['name'] = f'GOI TBILL 364D {code_date(tb_m)}'
    wrap_m = rand_date(2030, 2034)
    wrap = dict(isin=isin_ncd('08'), coupon=pick([830, 845, 860]), mat=wrap_m, units=R.randint(1, 4),
                price=money(99800, 102500, step=5), fv=10000000)
    wrap_lines = ['KONKAN COASTAL POWER TRANSMISSION LIMITED',
                  f'SR-B UNSEC TIER II {wrap["coupon"] / 100:.2f} BD',
                  f'{code_date(wrap_m)} FVRS1LAC']
    for b in (perp, mld, tb, wrap):
        b['value'] = val(b['units'], b['price'])
    hdr_cols = f'{"ISIN":<13} {"SECURITY":<46} {"CURR. BAL":>10} {"PLEDGED":>8} {"MKT PRICE/FV":>14} {"VALUE (RS.)":>16}'

    def row(isin, name, units, price, value, pledged=0):
        return f'{isin:<13} {name:<46} {units:>10} {pledged:>8} {num(price, ind=True):>14} {money_ind(value):>16}'

    page = [1]

    def page_break(lines):
        page[0] += 1
        lines += ['', f'Page {page[0]} of 5', '\x0c', 'CDSL CONSOLIDATED ACCOUNT STATEMENT', f'Statement Period: 01-11-2026 to 30-11-2026', '']

    lines = cdsl_header(who, bo1, '01-11-2026', '30-11-2026')
    lines += ['', 'ACCOUNT 1 OF 2', f'BO ID : {bo1}', 'HOLDINGS AS ON 30-11-2026', hdr_cols]
    for e in eq1:
        lines.append(row(e['isin'], e['name'], e['units'], e['price'], e['value']))
    lines.append(row(perp['isin'], perp['name'], perp['units'], perp['price'], perp['value']))
    page_break(lines)
    lines.append(hdr_cols + '  (contd.)')
    lines.append(row(mld['isin'], mld['name'], mld['units'], mld['price'], mld['value']))
    lines.append(row(tb['isin'], tb['name'], tb['units'], tb['price'], tb['value']))
    lines += ['', 'ACCOUNT 2 OF 2', f'BO ID : {bo2}',
              f'DP NAME : {pick(["HDFC BANK LIMITED", "AXIS BANK LIMITED", "SBICAP SECURITIES LIMITED"])}',
              'HOLDINGS AS ON 30-11-2026', hdr_cols]
    for e in eq2:
        lines.append(row(e['isin'], e['name'], e['units'], e['price'], e['value']))
    lines.append(row(wrap['isin'], wrap_lines[0], wrap['units'], wrap['price'], wrap['value']))
    lines.append(' ' * 14 + wrap_lines[1])
    lines.append(' ' * 14 + wrap_lines[2])
    page_break(lines)
    lines += ['TRANSACTION DETAILS', 'DATE        ISIN          DESCRIPTION                         DEBIT    CREDIT   BALANCE',
              f'{fdate(day(2026, 11, R.randint(3, 25)), "dmy-")}  {tb["isin"]}  BY ALLOTMENT RBI AUCTION            0  {tb["units"]:>8}  {tb["units"]:>8}',
              '', 'NOTE: For market linked debentures the value shown is the valuation price published by the issuer.']
    holdings = [
        h(perp['isin'], 'corporateBond', perp['units'], perp['value'], perp['coupon'], perp['fv'], perpetual=True),
        h(mld['isin'], 'corporateBond', mld['units'], mld['value'], None, mld['fv'], mld_m),
        h(tb['isin'], 'government', tb['units'], tb['value'], None, None, tb_m),
        h(wrap['isin'], 'corporateBond', wrap['units'], wrap['value'], wrap['coupon'], wrap['fv'], wrap_m),
    ]
    cas_sample('cas11_05_cdsl_two_bo_pages', 'cdsl', stmt, len(eq1) + len(eq2), 0,
               ['cdsl', 'two_bo_accounts', 'page_breaks', 'form_feed', 'repeated_headers',
                'perpetual_at1', 'fvrs1cr', 'mld_no_coupon', 'tbill', 'wrapped_name_3_lines',
                'transactions_after'],
               '\n'.join(lines) + '\n', holdings)


def cas6_nsdl_rs_partial_redemption():
    stmt = day(2026, 10, 31)
    who = person('IN')
    eqs = eq_rows(3)
    part_m = rand_date(2028, 2030)
    part = dict(isin=isin_ncd('07'), coupon=pick([950, 975, 1000]), mat=part_m, units=R.randint(40, 200),
                fv=75000, price=money(750, 770))
    part['name'] = f'MALABAR GOLD LOANS LTD {part["coupon"] / 100:.2f}% NCD (PARTLY REDEEMED)'
    frb_year = R.randint(2031, 2035)
    frb = dict(isin=isin_gsec(R.randint(20, 24)), name=f'GOI FLOATING RATE BOND {frb_year}',
               units=pick([200, 500]), price=money(99, 102))
    sgb_m = rand_date(2028, 2032)
    sgb = dict(isin=isin_gsec(R.randint(20, 24)), units=R.randint(5, 30), price=money(7300, 8200))
    sgb['name'] = 'SOVEREIGN GOLD BOND 2.50%'
    ncd_m = rand_date(2027, 2029)
    ncd = dict(isin=isin_ncd('07'), coupon=pick([805, 830, 855]), mat=ncd_m, units=R.randint(50, 300),
               fv=100000, price=money(995, 1012))
    ncd['name'] = 'DECCAN HOUSING FINANCE LIMITED SERIES 7 NCD'
    for b in (part, frb, sgb, ncd):
        b['value'] = val(b['units'], b['price'])
    fund = (isin_fund(), 'AXIS BANKING & PSU DEBT FUND - DIRECT GROWTH', R.randint(20, 300) + 0.512, money(2400, 2600))
    lines = [
        'NSDL e-CAS',
        'Consolidated Account Statement for the month of October 2026',
        f'Statement Date: 31/10/2026',
        '',
        f'Dear {who},',
        'Below are the holdings in your demat account(s) and mutual fund folio(s) as on 31/10/2026.',
        '',
        f'Demat Account: NSDL | DP: {pick(["ICICI BANK LTD", "KOTAK MAHINDRA BANK LTD"])} | DP ID IN30{digits(4)} | Client ID {digits(8)}',
        '',
        '1. Equity Shares',
        'ISIN | Name | Qty | Rate (Rs.) | Value (Rs.)',
    ]
    for e in eqs:
        lines.append(f'{e["isin"]} | {e["name"]} | {e["units"]} | {num(e["price"], ind=True)} | {money_ind(e["value"])}')
    lines += ['', '2. Bonds and Debentures',
              'ISIN | Name | Coupon | Maturity | Face Value (Rs.) | Qty | Rate (Rs.) | Value (Rs.)',
              f'{part["isin"]} | {part["name"]} | {part["coupon"] / 100:.2f}% | {fdate(part_m, "dmy/")} | {num(part["fv"])} | {part["units"]} | {num(part["price"], ind=True)} | {money_ind(part["value"])}',
              f'{ncd["isin"]} | {ncd["name"]} | {ncd["coupon"] / 100:.2f}% | {fdate(ncd_m, "dmy/")} | {num(ncd["fv"])} | {ncd["units"]} | {num(ncd["price"], ind=True)} | {money_ind(ncd["value"])}',
              '', '3. Government Securities',
              'ISIN | Name | Maturity | Face Value (Rs.) | Qty | Rate (Rs.) | Value (Rs.)',
              f'{frb["isin"]} | {frb["name"]} | {frb_year} | {num(10000)} | {frb["units"]} | {num(frb["price"], ind=True)} | {money_ind(frb["value"])}',
              f'{sgb["isin"]} | {sgb["name"]} | {fdate(sgb_m, "dmy/")} | - | {sgb["units"]} | {num(sgb["price"], ind=True)} | {money_ind(sgb["value"])}',
              '', '4. Mutual Fund Units (demat)',
              'ISIN | Scheme | Units | NAV (Rs.) | Value (Rs.)',
              f'{fund[0]} | {fund[1]} | {fund[2]:.3f} | {num(fund[3], ind=True)} | {money_ind(val(fund[2], fund[3]))}',
              '', 'Face value of partly redeemed debentures is shown net of redemptions.',
              'This is a system generated statement.']
    holdings = [
        h(part['isin'], 'corporateBond', part['units'], part['value'], part['coupon'], 75000, part_m),
        h(ncd['isin'], 'corporateBond', ncd['units'], ncd['value'], ncd['coupon'], 100000, ncd_m),
        h(frb['isin'], 'government', frb['units'], frb['value'], None, 10000, year=frb_year),
        h(sgb['isin'], 'goldBond', sgb['units'], sgb['value'], 250, None, sgb_m),
    ]
    cas_sample('cas11_06_nsdl_pipes_partly_redeemed', 'nsdl', stmt, len(eqs), 1,
               ['nsdl', 'pipe_rows', 'partly_redeemed_fv', 'frb_no_coupon', 'sgb_with_date',
                'debt_fund_skipped', 'dmy_slash_dates'],
               '\n'.join(lines) + '\n', holdings)


# ============================================================ main


def assign_ids(cases, prefix):
    R.shuffle(cases)
    for i, c in enumerate(cases, 1):
        c['id'] = f'{prefix}-{i:03d}'
    ordered = []
    for c in cases:
        ordered.append({k: c[k] for k in ['id', 'source', 'template', 'country', 'from',
                                          'subject', 'received_at', 'tags', 'body', 'expect']})
    return ordered


def apply_fixes(cases):
    for c in cases:
        fix = LABEL_FIXES.get(c['id'])
        if not fix:
            continue
        for k, v in fix.items():
            if v is None:
                c['expect'].pop(k, None)
            else:
                c['expect'][k] = v


def main():
    for fn, n in INS_POS + INS_NEG:
        for _ in range(n):
            fn()
    for fn, n in DEP_POS + DEP_NEG:
        for _ in range(n):
            fn()
    for fn in (cas1_nsdl_summary_sections, cas2_cdsl_coded, cas3_cdsl_equity_only,
               cas4_nsdl_debt_named_equities, cas5_cdsl_two_bo_pages,
               cas6_nsdl_rs_partial_redemption):
        fn()
    ins = assign_ids(INS, 'ins11')
    dep = assign_ids(DEP, 'dep11')
    apply_fixes(ins)
    apply_fixes(dep)
    os.makedirs(f'{OUT}/cas', exist_ok=True)
    with open(f'{OUT}/insurance.json', 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'cases': ins}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    with open(f'{OUT}/deposit.json', 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'cases': dep}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    samples = []
    for s in CAS:
        with open(f'{OUT}/{s["file"]}', 'w', encoding='utf-8') as f:
            f.write(s['_text'])
        samples.append({k: v for k, v in s.items() if k != '_text'})
    with open(f'{OUT}/cas_labels.json', 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'samples': samples}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    npos = sum(1 for c in ins if c['expect'])
    dpos_ = sum(1 for c in dep if c['expect'])
    print(f'insurance: {npos} positives, {len(ins) - npos} negatives')
    print(f'deposit: {dpos_} positives, {len(dep) - dpos_} negatives')
    print(f'cas: {len(samples)} statements, '
          f'{sum(len(s["holdings"]) for s in samples)} debt holdings')


if __name__ == '__main__':
    main()
