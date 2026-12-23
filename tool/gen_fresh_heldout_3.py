#!/usr/bin/env python3
"""Third fresh held-out corpus (Dec 23 2026) for the wealth and insurance mail
readers: insurance mails, FD / term deposit advices and depository CAS text.

Written without reading the readers or any earlier fixture, and frozen
(committed) before the first measurement. Every name, number, policy, deposit
and ISIN here is made up. Brand names are used only so a mail reads like the
real thing.

Usage: python3 -I tool/gen_fresh_heldout_3.py test/fixtures/fresh_heldout_3
"""

import datetime as dt
import json
import os
import random
import re
import sys

SEED = 20261223
R = random.Random(SEED)
D = dt.date
OUT = sys.argv[1] if len(sys.argv) > 1 else 'test/fixtures/fresh_heldout_3'
USER_MAIL = 'demo.user@example.com'

# ------------------------------------------------------------------ helpers


def iso(d):
    return d.isoformat() if d else None


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th') }"


def fdate(d, style):
    return {
        'dmy_dash_b': f'{d.day:02d}-{d:%b}-{d.year}',
        'dmy_upper': f'{d.day:02d}-{d:%b}-{d.year}'.upper(),
        'dmy_slash': f'{d.day:02d}/{d.month:02d}/{d.year}',
        'd_B_Y': f'{d.day} {d:%B} {d.year}',
        'B_d_Y': f'{d:%B} {d.day}, {d.year}',
        'b_d_Y': f'{d:%b} {d.day}, {d.year}',
        'dmy_dot': f'{d.day:02d}.{d.month:02d}.{d.year}',
        'iso': d.isoformat(),
        'dmy_dash': f'{d.day:02d}-{d.month:02d}-{d.year}',
        'd_b_Y': f'{d.day:02d} {d:%b} {d.year}',
        'dmy_dash_b_yy': f'{d.day:02d}-{d:%b}-{d:%y}',
        'ordinal': f'{ordinal(d.day)} {d:%B} {d.year}',
    }[style]


UAE_DATES = ['dmy_slash', 'dmy_dash_b', 'd_B_Y', 'd_b_Y', 'B_d_Y', 'iso',
             'dmy_upper', 'dmy_slash']
IND_DATES = ['dmy_slash', 'dmy_dash', 'dmy_dash_b', 'd_B_Y', 'dmy_dot',
             'dmy_dash_b_yy', 'ordinal', 'dmy_upper', 'dmy_slash']


def group_ind(n):
    s = str(n)
    if len(s) <= 3:
        return s
    last3, rest = s[-3:], s[:-3]
    parts = []
    while len(rest) > 2:
        parts.insert(0, rest[-2:])
        rest = rest[:-2]
    if rest:
        parts.insert(0, rest)
    return ','.join(parts + [last3])


AED_STYLES = ['AED {w}{d}', 'AED {w}', '{w}{d} AED', 'Dhs {w}{d}',
              'AED{w}{d}', 'AED {w}{d}', 'AED&nbsp;{w}{d}']
INR_STYLES = ['Rs. {i}{d}', '₹{i}', '₹ {i}{d}', 'INR {w}{d}', 'Rs {i}/-',
              'Rs.{i}', 'INR {i}{d}', 'Rs. {i}/-']
USD_STYLES = ['USD {w}{d}', 'USD {w}', 'US$ {w}{d}']


def fmoney(minor, cur, html=False, style=None):
    units, frac = divmod(minor, 100)
    pool = {'AED': AED_STYLES, 'INR': INR_STYLES, 'USD': USD_STYLES}[cur]
    if not html:
        pool = [p for p in pool if '&nbsp;' not in p]
    st = style or R.choice(pool)
    if frac and ('{d}' not in st):
        st = st.replace('{w}', '{w}{d}').replace('{i}', '{i}{d}')
        if '/-' in st:
            st = st.replace('/-', '')
    return st.format(w=f'{units:,}', i=group_ind(units), d=f'.{frac:02d}')


def lakh_words(minor):
    units = minor // 100
    if units % 10000000 == 0:
        n = units // 10000000
        return f'Rs. {n} Crore' if n == 1 else f'Rs. {n} Crores'
    if units % 100000 == 0:
        n = units // 100000
        return R.choice([f'Rs. {n} Lakh', f'₹{n} Lakhs', f'INR {n} Lakh'])
    return None


def isin_check(body):
    digits = ''
    for ch in body:
        digits += str(int(ch, 36))
    total, dbl = 0, True
    for ch in reversed(digits):
        n = int(ch)
        if dbl:
            n *= 2
            if n > 9:
                n -= 9
        total += n
        dbl = not dbl
    return str((10 - total % 10) % 10)


def isin(body):
    return body + isin_check(body)


FIRST = ['Arjun', 'Meera', 'Rohan', 'Fatima', 'Kabir', 'Ananya', 'Omar',
         'Lakshmi', 'Vikram', 'Sara', 'Nikhil', 'Divya', 'Yusuf', 'Priya',
         'Imran', 'Neha', 'Rahul', 'Aisha', 'Siddharth', 'Kavya']
LAST = ['Menon', 'Iyer', 'Kapoor', 'Al Mansoori', 'Nair', 'Rao', 'Haddad',
        'Pillai', 'Shetty', 'Qureshi', 'Bose', 'Varma', 'Khan', 'Desai',
        'Joseph', 'Thomas', 'Gupta', 'Saleh', 'Krishnan', 'Das']


def person():
    return f'{R.choice(FIRST)} {R.choice(LAST)}'


def digits(n):
    return ''.join(R.choice('0123456789') for _ in range(n))


def recv(lo, hi, tz='+04:00'):
    """A received time in Nov/Dec 2026, local hour 7 to 21."""
    day = D(2026, 11, 1) + dt.timedelta(days=R.randint(lo, hi))
    h, m = R.randint(7, 21), R.randint(0, 59)
    return day, f'{day.isoformat()}T{h:02d}:{m:02d}:00{tz}'


def shown_money(body, minor):
    """Whether an amount is printed in the body (any grouping or words)."""
    b = body.replace(',', '')
    units = minor // 100
    if re.search(rf'(?<!\d){units}(?!\d)', b):
        return True
    if units % 10000000 == 0 and f'{units // 10000000} Crore' in b:
        return True
    return units % 100000 == 0 and f'{units // 100000} Lakh' in b


def prune(e, body, fd, money, dates):
    """A field is labelled only when the mail prints it: the paragraph and
    one line layouts leave some rows out."""
    for k in money:
        if e.get(k) is not None and not shown_money(body, e[k]):
            e[k] = None
    for k in dates:
        if e.get(k) is not None and fd(D.fromisoformat(e[k])) not in body:
            e[k] = None


def kind_from_words(text):
    """Label fix after the first run: policy_kind is labelled only when the
    mail's own words say it (the reader's contract: best guess from the words
    in the mail, other when unsure). Multi line insurers (Sukoon, GIG, HDFC
    ERGO...) and product names such as Jeevan Anand do not say it by
    themselves. Two families named: ambiguous, not labelled."""
    t = text.lower()
    for phrase in ('premium paying term', 'medical cost'):
        t = t.replace(phrase, ' ')
    found = set()
    if re.search(r'\bhealth\b|medical|mediclaim|hospital|clinic|patient', t):
        found.add('health')
    if re.search(r'\bterm\b', t):
        found.add('life_term')
    if re.search(r'saving|endowment|wealth|guarantee|money back|ulip', t):
        found.add('life_savings')
    return found.pop() if len(found) == 1 else None


def html_escape(s):
    return s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')


# ------------------------------------------------------------------ renderers

ARABIC_FIRST = [
    'عزيزي العميل، نود إعلامكم بتفاصيل وثيقة التأمين الخاصة بكم.',
    'عميلنا العزيز، شكراً لاختياركم خدماتنا.',
    'تحية طيبة وبعد،',
]
ARABIC_FIRST_BANK = [
    'عزيزي العميل، تم تنفيذ طلب الوديعة الثابتة الخاص بكم.',
    'عميلنا العزيز، إليكم تفاصيل الوديعة لأجل.',
]
HINDI_FIRST = [
    'प्रिय ग्राहक, आपकी पॉलिसी से संबंधित जानकारी नीचे दी गई है।',
    'प्रिय पॉलिसीधारक, नमस्कार।',
    'आदरणीय ग्राहक, कृपया नीचे दिए गए विवरण देखें।',
]
HINDI_FIRST_BANK = [
    'प्रिय ग्राहक, आपकी सावधि जमा का विवरण नीचे दिया गया है।',
    'प्रिय ग्राहक, धन्यवाद।',
]


def kv_text(rows, sep=None):
    sep = sep or R.choice([' : ', ': ', ' - ', '\t', ' :- '])
    return '\n'.join(f'{k}{sep}{v}' for k, v in rows)


def kv_html(rows, columnar=False):
    cell = 'style="padding:6px;border:1px solid #d0d7de;font-family:Arial"'
    if columnar:
        head = ''.join(f'<th {cell}>{html_escape(k)}</th>' for k, _ in rows)
        vals = ''.join(f'<td {cell}>{v}</td>' for _, v in rows)
        return (f'<table cellspacing="0" cellpadding="0" width="100%">'
                f'<tr>{head}</tr><tr>{vals}</tr></table>')
    trs = ''.join(
        f'<tr><td {cell}><b>{html_escape(k)}</b></td><td {cell}>{v}</td></tr>'
        for k, v in rows)
    return f'<table cellspacing="0" cellpadding="0">{trs}</table>'


def render(style, greet, intro, rows, closing, sign, para=None, oneline=None,
           first_lines=None, sender_name='', sender_addr='', subject='',
           sent_label='', bank=False):
    """Builds the body. Returns (body, tags-extra)."""
    hello = f'Dear {greet},'
    if style == 'html_table' or style == 'html_columnar':
        nb = lambda s: s  # values keep &nbsp; if any
        inner = (
            '<html><head><style>p{font-family:Arial;font-size:13px}</style>'
            '</head><body><div style="max-width:640px">'
            f'<img src="cid:logo" alt="{html_escape(sign.splitlines()[-1])}">'
            f'<p>{html_escape(hello)}</p><p>{html_escape(intro)}</p>'
            f'{kv_html([(k, nb(v)) for k, v in rows], style == "html_columnar")}'
            f'<p>{html_escape(closing)}</p><p>'
            + '<br>'.join(html_escape(s) for s in sign.splitlines())
            + '</p><p style="font-size:10px;color:#888">This is a system '
            'generated mail. Please do not reply. Calls may be recorded.</p>'
            '</div></body></html>')
        return inner
    plain_rows = [(k, v.replace('&nbsp;', ' ')) for k, v in rows]
    if style == 'plain_kv':
        return (f'{hello}\n\n{intro}\n\n{kv_text(plain_rows)}\n\n{closing}\n\n'
                f'{sign}')
    if style == 'paragraph':
        return f'{hello}\n\n{para}\n\n{closing}\n\n{sign}'
    if style == 'one_line':
        return oneline
    if style == 'arabic_first':
        pool = ARABIC_FIRST_BANK if bank else ARABIC_FIRST
        return (f'{R.choice(pool)}\n\n{hello}\n\n{intro}\n\n'
                f'{kv_text(plain_rows)}\n\n{closing}\n\n{sign}')
    if style == 'hindi_first':
        pool = HINDI_FIRST_BANK if bank else HINDI_FIRST
        return (f'{R.choice(pool)}\n\n{hello}\n\n{intro}\n\n'
                f'{kv_text(plain_rows)}\n\n{closing}\n\n{sign}')
    raise ValueError(style)


def forward(body, sender_name, sender_addr, subject, when):
    lead = R.choice(['FYI', 'Please keep this for our records.',
                     'Saving this here.', '', 'see below'])
    return (f'{lead}\n\n---------- Forwarded message ---------\n'
            f'From: {sender_name} <{sender_addr}>\n'
            f'Date: {when}\nSubject: {subject}\nTo: <{USER_MAIL}>\n\n{body}')


def quoted(reply_top, quoted_body, who, when):
    q = '\n'.join('> ' + l if l else '>' for l in quoted_body.splitlines())
    return f'{reply_top}\n\nOn {when}, {who} wrote:\n{q}'


# ------------------------------------------------------------------ insurers


def pol_uae_a():
    n = digits(6)
    return f'DXB/HLT/2026/{n}', n[-4:]


def pol_uae_b():
    n = digits(4)
    return f'P-{digits(4)}-{digits(4)}-{n}', n


def pol_uae_c():
    n = digits(8)
    return f'{R.choice(["MED", "HC", "GHI"])}{n}', n[-4:]


def pol_ind_health():
    n = digits(6)
    return f'P/{digits(6)}/01/2027/{n}', n[-4:]


def pol_ind_health2():
    n = digits(10)
    return f'{n}', n[-4:]


def pol_lic():
    n = digits(9)
    return n, n[-4:]


def pol_ind_life():
    n = digits(8)
    return n, n[-4:]


def pol_uae_life():
    n = digits(7)
    return f'L{n}', n[-4:]


INSURERS = [
    # name, aliases, region, line, domain, polgen, takaful, products
    dict(name='Daman', aliases=['daman', 'national health insurance'],
         region='uae', line='health', from_='Daman <noreply@damanhealth.ae>',
         pol=pol_uae_c, sign='Daman - National Health Insurance Company',
         products=['Enhanced Plan', 'Premier Plan', 'Basic Plan']),
    dict(name='GIG Gulf', aliases=['gig gulf', 'gig', 'axa'], region='uae',
         line='health', from_='GIG Gulf <customercare@giggulf.ae>',
         pol=pol_uae_b, sign='GIG Gulf',
         products=['Smart Medical', 'Global Health Plus']),
    dict(name='Sukoon', aliases=['sukoon', 'oman insurance'], region='uae',
         line='health', from_='Sukoon Insurance <service@sukoon.com>',
         pol=pol_uae_a, sign='Sukoon Insurance',
         products=['Sukoon Health Gold', 'Sukoon Health Silver']),
    dict(name='ADNIC', aliases=['adnic', 'abu dhabi national insurance'],
         region='uae', line='health', from_='ADNIC <e-policy@adnic.ae>',
         pol=pol_uae_b, sign='Abu Dhabi National Insurance Company (ADNIC)',
         products=['Individual Medical Plan', 'Family Health Plan']),
    dict(name='Orient Insurance', aliases=['orient'], region='uae',
         line='health', from_='Orient Insurance <care@orientinsurance.ae>',
         pol=pol_uae_a, sign='Orient Insurance PJSC',
         products=['Orient Medical Premium']),
    dict(name='Cigna', aliases=['cigna'], region='uae', line='health',
         from_='Cigna Global <noreply@cignaglobal.com>', pol=pol_uae_c,
         sign='Cigna Global Health', products=['Cigna Global Silver',
                                               'Cigna Global Gold']),
    dict(name='Allianz Care', aliases=['allianz'], region='uae',
         line='health', from_='Allianz Care <client.services@allianzcare.com>',
         pol=pol_uae_c, sign='Allianz Care', products=['Care Base Plus']),
    dict(name='Watania Takaful', aliases=['watania'], region='uae',
         line='health', from_='Watania <customerservice@watania.ae>',
         pol=pol_uae_a, sign='Watania Takaful', takaful=True,
         products=['Takaful Health Plan']),
    dict(name='MetLife', aliases=['metlife'], region='uae', line='life',
         from_='MetLife Gulf <customercare@metlife.ae>', pol=pol_uae_life,
         sign='MetLife Gulf', term=['Term Life Protect'],
         savings=['Lifetime Savings Plan']),
    dict(name='Zurich International Life',
         aliases=['zurich'], region='uae', line='life',
         from_='Zurich International Life <helpdesk@zurich.ae>',
         pol=pol_uae_life, sign='Zurich International Life',
         term=['Futura Term Cover'], savings=['Vista Savings Plan']),
    dict(name='Salama', aliases=['salama', 'islamic arab insurance'],
         region='uae', line='life', from_='Salama <care@salama.ae>',
         pol=pol_uae_life, sign='Salama Islamic Arab Insurance Company',
         takaful=True, term=['Family Takaful Term'],
         savings=['Takaful Savings Plan']),
    dict(name='Friends Provident International',
         aliases=['friends provident', 'fpi'], region='uae', line='life',
         from_='FPI <noreply@fpinternational.ae>', pol=pol_uae_life,
         sign='Friends Provident International',
         term=['Global Term Protection'], savings=['Premier Savings Plan']),
    dict(name='Star Health', aliases=['star health'], region='india',
         line='health', from_='Star Health <noreply@starhealth.in>',
         pol=pol_ind_health,
         sign='Star Health and Allied Insurance Co. Ltd.',
         products=['Family Health Optima', 'Star Comprehensive']),
    dict(name='Care Health', aliases=['care health', 'care'],
         region='india', line='health',
         from_='Care Health Insurance <customerfirst@careinsurance.in>',
         pol=pol_ind_health2, sign='Care Health Insurance Ltd.',
         products=['Care Supreme', 'Care Advantage']),
    dict(name='Niva Bupa', aliases=['niva bupa', 'niva', 'max bupa'],
         region='india', line='health', from_='Niva Bupa <care@nivabupa.in>',
         pol=pol_ind_health2, sign='Niva Bupa Health Insurance',
         products=['ReAssure 2.0', 'Health Companion']),
    dict(name='HDFC ERGO', aliases=['hdfc ergo'], region='india',
         line='health', from_='HDFC ERGO <care@hdfcergo.in>',
         pol=pol_ind_health2, sign='HDFC ERGO General Insurance',
         products=['Optima Secure', 'my:Optima Restore']),
    dict(name='ICICI Lombard', aliases=['icici lombard'], region='india',
         line='health', from_='ICICI Lombard <customersupport@icicilombard.in>',
         pol=pol_ind_health, sign='ICICI Lombard GIC Ltd.',
         products=['Elevate', 'Health AdvantEdge']),
    dict(name='Aditya Birla Health',
         aliases=['aditya birla', 'abhi', 'activ health'], region='india',
         line='health', from_='Aditya Birla Health Insurance <care@adityabirlahealth.in>',
         pol=pol_ind_health2, sign='Aditya Birla Health Insurance Co. Ltd.',
         products=['Activ One', 'Activ Health Platinum']),
    dict(name='Tata AIG', aliases=['tata aig'], region='india',
         line='health', from_='Tata AIG <customersupport@tataaig.in>',
         pol=pol_ind_health2, sign='Tata AIG General Insurance Company',
         products=['Medicare Premier']),
    dict(name='LIC', aliases=['lic', 'life insurance corporation'],
         region='india', line='life',
         from_='LIC of India <noreply@licindia.in>', pol=pol_lic,
         sign='Life Insurance Corporation of India',
         term=['Tech Term', 'Jeevan Amar'], savings=['Jeevan Anand',
                                                     'Jeevan Labh']),
    dict(name='HDFC Life', aliases=['hdfc life'], region='india',
         line='life', from_='HDFC Life <service@hdfclife.in>',
         pol=pol_ind_life, sign='HDFC Life Insurance Company Limited',
         term=['Click 2 Protect Super'], savings=['Sanchay Plus']),
    dict(name='ICICI Prudential Life',
         aliases=['icici prudential', 'icici pru'], region='india',
         line='life', from_='ICICI Prudential Life <lifeline@iciciprulife.in>',
         pol=pol_ind_life, sign='ICICI Prudential Life Insurance',
         term=['iProtect Smart'], savings=['Guaranteed Income For Tomorrow']),
    dict(name='SBI Life', aliases=['sbi life'], region='india', line='life',
         from_='SBI Life <info@sbilife.in>', pol=pol_ind_life,
         sign='SBI Life Insurance Co. Ltd.', term=['eShield Next'],
         savings=['Smart Platina Plus']),
    dict(name='Axis Max Life', aliases=['max life', 'axis max life'],
         region='india', line='life',
         from_='Axis Max Life Insurance <service.helpdesk@axismaxlife.in>',
         pol=pol_ind_life, sign='Axis Max Life Insurance Limited',
         term=['Smart Term Plan Plus'], savings=['Smart Wealth Plan']),
    dict(name='Tata AIA', aliases=['tata aia'], region='india', line='life',
         from_='Tata AIA Life <customercare@tataaia.in>', pol=pol_ind_life,
         sign='Tata AIA Life Insurance', term=['Sampoorna Raksha Promise'],
         savings=['Fortune Guarantee Plus']),
    dict(name='Kotak Life', aliases=['kotak life', 'kotak mahindra life'],
         region='india', line='life',
         from_='Kotak Life <clientservicedesk@kotaklife.in>', pol=pol_ind_life,
         sign='Kotak Mahindra Life Insurance Company Ltd.',
         term=['Kotak e-Term'], savings=['Kotak Guaranteed Savings Plan']),
]


def insurers(region, line):
    return [i for i in INSURERS if i['region'] == region and i['line'] == line]


def addr_of(from_):
    return from_.split('<')[1].rstrip('>')


def name_of(from_):
    return from_.split('<')[0].strip()


# ------------------------------------------------------------------ insurance

INS_CASES = []


def ins_case(id_, source, tags, from_, subject, body, received, expect):
    INS_CASES.append(dict(id=id_, source=source, tags=tags, **{'from': from_},
                          subject=subject, body=body, received_at=received,
                          expect=expect))


def pick_policy_kind(ins):
    """Returns (product name or None, policy_kind label or None)."""
    if ins['line'] == 'health':
        return R.choice(ins['products']), 'health'
    r = R.random()
    if r < 0.4:
        return R.choice(ins['term']), 'life_term'
    if r < 0.8:
        return R.choice(ins['savings']), 'life_savings'
    return None, None


def premium_for(ins, kind_label):
    cur = 'AED' if ins['region'] == 'uae' else 'INR'
    if cur == 'AED':
        units = R.choice([R.randint(18, 160) * 50, R.randint(900, 9900)])
        minor = units * 100 + (R.choice([0, 0, 0, 25, 50, 75]))
    else:
        units = R.choice([R.randint(60, 900) * 50, R.randint(8000, 98000)])
        minor = units * 100 + R.choice([0, 0, 0, 0, 30, 82])
    return cur, minor


def sum_insured_for(ins):
    if ins['region'] == 'uae':
        if ins['line'] == 'health':
            return R.choice([150000, 250000, 500000, 1000000]) * 100
        return R.choice([500000, 750000, 1000000, 2000000]) * 100
    if ins['line'] == 'health':
        return R.choice([300000, 500000, 1000000, 1500000, 2500000]) * 100
    return R.choice([2500000, 5000000, 10000000, 20000000]) * 100


PREM_LABELS = ['Premium', 'Premium Amount', 'Total Premium', 'Renewal Premium',
               'Amount Due', 'Premium Payable']
TAKAFUL_LABELS = ['Contribution', 'Takaful Contribution', 'Total Contribution']
POL_LABELS = ['Policy Number', 'Policy No.', 'Policy No', 'Policy #',
              'Policy Ref']
SI_LABELS_H = ['Sum Insured', 'Annual Limit', 'Cover Amount', 'Sum Insured (Base)']
SI_LABELS_L = ['Sum Assured', 'Sum Assured on Death', 'Cover Amount']
INS_STYLES = ['html_table', 'html_columnar', 'plain_kv', 'paragraph',
              'one_line', 'native_first', 'forwarded', 'quoted_reply']


def masked(polno, last4):
    r = R.random()
    if r < 0.2:
        return 'XXXXXX' + last4
    if r < 0.3:
        return '****' + last4
    return polno


def build_ins(kind, variant, region, line, style, idx, broker=False):
    ins = R.choice(insurers(region, line))
    take = ins.get('takaful', False)
    dates = UAE_DATES if region == 'uae' else IND_DATES
    ds = R.choice(dates)
    fd = lambda d: fdate(d, ds)
    html = style.startswith('html')
    rday, received = recv(0, 52, '+04:00' if region == 'uae' else '+05:30')
    holder = person()
    polno, last4 = ins['pol']()
    shown_pol = masked(polno, last4)
    product, pk = pick_policy_kind(ins)
    cur, prem = premium_for(ins, pk)
    si = sum_insured_for(ins) if R.random() < 0.5 else None
    prem_lbl = R.choice(TAKAFUL_LABELS if take else PREM_LABELS)
    pol_lbl = R.choice(POL_LABELS)
    pw = 'contribution' if take else 'premium'
    brand = ins['sign']
    sign = R.choice(['Regards,', 'Warm regards,', 'Thanks & Regards,',
                     'Yours sincerely,']) + '\n' + R.choice(
        ['Customer Care', 'Customer Service Team', 'Team', 'Policy Servicing'])
    sign += '\n' + brand
    show_paid = False
    e = dict(kind=None, insurer=ins['name'], insurer_aliases=ins['aliases'],
             policy_kind=pk, renews_on=None, start_on=None, paid_on=None,
             premium_minor=None, currency=None, sum_insured_minor=None,
             policy_last4=last4, claim_status=None, claim_amount_minor=None,
             end_reason=None)
    rows = [(pol_lbl, shown_pol), ('Policyholder', holder)]
    if product:
        rows.append(('Plan', product))
    distract = []
    if R.random() < 0.5:
        distract.append(('Customer ID', digits(8)))
    if R.random() < 0.3:
        distract.append(('Toll free', '800 ' + digits(4) if region == 'uae'
                         else '1800 ' + digits(3) + ' ' + digits(4)))
    m = lambda v: fmoney(v, cur, html)
    prod_txt = f' {product}' if product else ''
    si_lbl = R.choice(SI_LABELS_H if line == 'health' else SI_LABELS_L)

    def si_txt(v):
        if region == 'india' and R.random() < 0.4:
            w = lakh_words(v)
            if w:
                return w
        return fmoney(v, cur, html)

    subj = ''
    para = oneline = intro = ''
    closing = R.choice([
        'For any help, call us or visit our website.',
        'We are happy to help you with any questions.',
        'Thank you for choosing us.'] + (
        ['Please ignore this mail if already paid.'] * 2
        if kind == 'renewal_due' else []))
    if kind == 'policy_issued' and not take:
        prem_lbl = R.choice(['Premium', 'Total Premium', 'Annual Premium',
                             'Premium Paid', 'Instalment Premium'])
    if kind == 'premium_paid' and not take:
        prem_lbl = 'Amount Received'

    if kind == 'renewal_due':
        e['kind'] = 'renewal_due'
        if variant == 'lapse_revive':
            due = rday - dt.timedelta(days=R.randint(35, 80))
            e['kind_alt'] = 'policy_ended'
            e['premium_minor'], e['currency'] = prem, cur
            intro = (f'Your policy has lapsed because the {pw} due on '
                     f'{fd(due)} was not paid. You can revive it by paying '
                     f'the due {pw} with late fee within the revival period.')
            rows += [('Due date of unpaid ' + pw, fd(due)),
                     (prem_lbl, m(prem)), ('Status', 'Lapsed')]
            para = (f'We regret to inform you that your{prod_txt} policy '
                    f'{shown_pol} has lapsed as the {pw} of {m(prem)} due on '
                    f'{fd(due)} remains unpaid. You may revive the policy by '
                    f'paying the arrears and late fee.')
            oneline = (f'Policy {shown_pol} lapsed: {pw} {m(prem)} due '
                       f'{fd(due)} unpaid. Revive now to restore cover. '
                       f'- {ins["name"]}')
            subj = R.choice(['Your policy has lapsed - revive now',
                             'Policy lapsed: revival option available'])
        else:
            due = rday + dt.timedelta(days=R.randint(4, 45))
            e['renews_on'] = iso(due)
            e['premium_minor'], e['currency'] = prem, cur
            due_lbl = R.choice(['Due Date', 'Renewal Date', 'Expiry Date',
                                'Premium Due Date', 'Policy Expiry',
                                'Next Due Date'])
            if variant == 'grace':
                orig = rday - dt.timedelta(days=R.randint(2, 20))
                e['renews_on'] = iso(orig)
                grace_end = due + dt.timedelta(days=30)
                intro = (f'The {pw} for your policy was due on {fd(orig)}. '
                         f'Please pay before the grace period ends on '
                         f'{fd(grace_end)} to keep your cover.')
                rows += [('Due Date', fd(orig)), (prem_lbl, m(prem)),
                         ('Grace period ends', fd(grace_end))]
                para = (f'This is a reminder that the {pw} of {m(prem)} for '
                        f'policy {shown_pol} was due on {fd(orig)}. Your policy '
                        f'stays in force in the grace period that ends on '
                        f'{fd(grace_end)}.')
                oneline = (f'Reminder: {pw} {m(prem)} for policy {shown_pol} '
                           f'was due on {fd(orig)}. Grace period till '
                           f'{fd(grace_end)}. {ins["name"]}')
                subj = 'Premium overdue: grace period running'
            elif variant == 'auto_debit':
                intro = (f'Your {pw} will be auto debited from your '
                         f'registered card on {fd(due)}.')
                rows += [('Debit Date', fd(due)), (prem_lbl, m(prem)),
                         ('Card', 'XXXX XXXX XXXX ' + digits(4))]
                para = (f'The {pw} of {m(prem)} for your{prod_txt} policy '
                        f'{shown_pol} will be debited on {fd(due)} from your '
                        f'card on file. Please keep enough balance.')
                oneline = (f'{pw.capitalize()} of {m(prem)} for policy '
                           f'{shown_pol} will be auto debited on {fd(due)}. '
                           f'- {ins["name"]}')
                subj = R.choice(['Upcoming auto debit for your policy',
                                 'Your premium will be collected soon'])
            else:
                intro = R.choice([
                    f'Your{prod_txt} policy is due for renewal. Renew before '
                    f'the due date to enjoy continuous cover.',
                    f'This is a gentle reminder that your {pw} is due.',
                    f'Your policy is about to expire. Please renew it on time.'])
                rows += [(due_lbl, fd(due)), (prem_lbl, m(prem))]
                para = (f'Your{prod_txt} policy {shown_pol} is due for renewal '
                        f'on {fd(due)}. The renewal {pw} is {m(prem)}. Renew '
                        f'online in two minutes.')
                oneline = R.choice([
                    f'Renewal due: policy {shown_pol}, {pw} {m(prem)}, due '
                    f'{fd(due)}. Pay online to stay covered. {ins["name"]}',
                    f'{ins["name"]}: {pw} of {m(prem)} for policy no. '
                    f'{shown_pol} is due on {fd(due)}.'])
                subj = R.choice([
                    'Renewal reminder for your policy',
                    'Your policy is due for renewal',
                    f'Premium due reminder - Policy {shown_pol}',
                    'Action needed: renew your health cover'
                    if line == 'health' else 'Premium due notice'])
            if si and variant == 'notice':
                e['sum_insured_minor'] = si
                rows.append((si_lbl, si_txt(si)))
        if R.random() < 0.3 and region == 'india' and variant != 'grace':
            base = round(prem / 1.18)
            gst = prem - base
            at = [k for k, _ in rows].index(prem_lbl)
            rows[at:at + 1] = [('Base premium', m(base)),
                               ('GST @18%', m(gst)),
                               ('Total ' + pw + ' (incl. GST)', m(prem))]
    elif kind == 'premium_paid':
        e['kind'] = 'premium_paid'
        paid = rday - dt.timedelta(days=R.randint(0, 3))
        e['premium_minor'], e['currency'] = prem, cur
        show_date = R.random() < 0.8
        show_paid = show_date
        e['paid_on'] = iso(paid) if show_date else iso(rday)
        rcpt = digits(10)
        rows = [('Receipt No', rcpt)] + rows
        rows += [(prem_lbl, m(prem))]
        if show_date:
            rows.append((R.choice(['Date of Payment', 'Payment Date',
                                   'Transaction Date', 'Paid On']), fd(paid)))
        mode = R.choice(['Credit card ending ' + digits(4), 'UPI', 'Net banking',
                         'Debit card XXXX' + digits(4), 'Auto debit (SI)']
                        if region == 'india' else
                        ['Credit card ending ' + digits(4), 'Bank transfer',
                         'Direct debit', 'Online payment (card XXXX'
                         + digits(4) + ')'])
        rows.append(('Payment Mode', mode))
        nxt = None
        if line == 'life' and R.random() < 0.6:
            nxt = paid + dt.timedelta(days=R.choice([91, 182, 365]))
            e['renews_on'] = iso(nxt)
            rows.append(('Next Due Date', fd(nxt)))
        when = f' on {fd(paid)}' if show_date else ''
        intro = R.choice([
            f'Thank you. We have received your {pw} payment{when}.',
            f'Your {pw} payment has been received successfully{when}.',
            f'Payment received. Your policy continues to be in force.'])
        nx = f' Your next {pw} is due on {fd(nxt)}.' if nxt else ''
        para = (f'We acknowledge receipt of {m(prem)} towards {pw} for your'
                f'{prod_txt} policy {shown_pol}{when}, via {mode}.{nx}')
        oneline = (f'Received {m(prem)} towards policy {shown_pol}{when}. '
                   f'Thank you, {ins["name"]}.{nx}')
        subj = R.choice(['Premium receipt', 'Payment received - thank you',
                         f'{pw.capitalize()} paid successfully',
                         f'Renewal premium receipt for policy {shown_pol}'])
    elif kind == 'policy_issued':
        e['kind'] = 'policy_issued'
        start = rday + dt.timedelta(days=R.randint(-12, 20))
        e['premium_minor'], e['currency'] = prem, cur
        e['start_on'] = iso(start)
        si = si or sum_insured_for(ins)
        e['sum_insured_minor'] = si
        if line == 'health':
            end = start.replace(year=start.year + 1) - dt.timedelta(days=1)
            e['renews_on'] = iso(end)
            if R.random() < 0.5:
                period = [('Period of Insurance',
                           f'{fd(start)} to {fd(end)}')]
            else:
                period = [('Policy Start Date', fd(start)),
                          ('Policy End Date', fd(end))]
            ptxt = f'from {fd(start)} to {fd(end)}'
        else:
            nxt = start + dt.timedelta(days=R.choice([365, 182]))
            mat = start.replace(year=start.year + R.choice([15, 20, 25]))
            e['renews_on'] = iso(nxt)
            period = [('Date of Commencement', fd(start)),
                      ('Next Premium Due', fd(nxt)),
                      ('Maturity Date', fd(mat)),
                      ('Premium Paying Term', f'{R.choice([10, 12, 15])} years')]
            ptxt = (f'starting {fd(start)}; your next {pw} is due on '
                    f'{fd(nxt)}')
        rows += period + [(prem_lbl, m(prem)), (si_lbl, si_txt(si))]
        if variant == 'renewed':
            intro = (f'Your policy has been renewed successfully. The renewed '
                     f'policy schedule is attached.')
            subj = R.choice(['Policy renewed successfully',
                             'Your renewed policy document'])
        else:
            intro = R.choice([
                f'Welcome! Your{prod_txt} policy has been issued. Your policy '
                f'document is attached.',
                f'Congratulations, your new policy is now active.'])
            subj = R.choice(['Your policy document', 'Welcome to ' + ins['name'],
                             'Policy issued: your e-policy is attached',
                             'Policy schedule and certificate'])
        para = (f'{intro} Policy {shown_pol} covers you {ptxt}. {pw.capitalize()}'
                f' charged: {m(prem)}. {si_lbl}: {si_txt(si)}.')
        oneline = (f'Policy {shown_pol} issued{prod_txt and " ("+product+")"}, '
                   f'cover {ptxt}, {pw} {m(prem)}, {si_lbl.lower()} '
                   f'{si_txt(si)}. {ins["name"]}')
    elif kind == 'claim_update':
        e['kind'] = 'claim_update'
        e['claim_status'] = variant
        e['currency'] = None
        e['premium_minor'] = None
        if cur == 'AED':
            amt = R.randint(150, 9000) * 100 + R.choice([0, 0, 50])
        else:
            amt = R.randint(2000, 350000) * 100
        claimno = R.choice(['CLM/2026/', 'CL-', 'CLM', 'RR-HS-']) + digits(6)
        hosp = R.choice(['Aster Clinic', 'Mediclinic City Hospital',
                         'Prime Medical Centre', 'NMC Royal Hospital'] if
                        region == 'uae' else
                        ['Apollo Hospitals', 'Fortis Hospital',
                         'Manipal Hospital', 'KIMS Hospital'])
        show_pol = R.random() < 0.75
        if not show_pol:
            e['policy_last4'] = None
        rows = [('Claim Number', claimno)]
        if show_pol:
            rows.append((pol_lbl, shown_pol))
        rows += [('Patient Name', holder), ('Provider', hosp)]
        lbl_amt = {'submitted': 'Amount Claimed', 'info_requested':
                   'Amount Claimed', 'approved': 'Approved Amount',
                   'paid': 'Amount Paid', 'rejected': 'Amount Claimed'}[variant]
        both = variant in ('approved', 'paid') and R.random() < 0.25
        if both:
            claimed = amt + R.randint(5, 60) * 100
            rows.append(('Amount Claimed', m(claimed)))
        rows.append((lbl_amt, m(amt)))
        e['claim_amount_minor'] = amt
        cday = rday - dt.timedelta(days=R.randint(1, 20))
        pol_part = f' under policy {shown_pol}' if show_pol else ''
        if variant == 'submitted':
            intro = (f'We have registered your claim. Your claim number is '
                     f'{claimno}.')
            para = (f'Your claim{pol_part} for {m(amt)} (treatment at {hosp}) '
                    f'has been registered on {fd(cday)} with claim number '
                    f'{claimno}. We will update you within 7 working days.')
            subj = R.choice(['Claim registered', 'We have received your claim',
                             f'Claim intimation acknowledged - {claimno}'])
            oneline = (f'Claim {claimno}{pol_part} for {m(amt)} registered. '
                       f'Track it in the app. {ins["name"]}')
        elif variant == 'info_requested':
            doc = R.choice(['original discharge summary', 'itemised bill',
                            'doctor prescription', 'Emirates ID copy',
                            'cancelled cheque'])
            intro = (f'We need some more documents to process your claim '
                     f'{claimno}: {doc}.')
            rows.append(('Pending document', doc))
            para = (f'To process your claim {claimno}{pol_part} for '
                    f'{m(amt)}, please share the {doc} within 15 days. Your '
                    f'claim is on hold until then.')
            subj = R.choice(['Additional documents required for your claim',
                             'Claim query raised', 'Action needed on claim'])
            oneline = (f'Claim {claimno}: please upload {doc} to continue. '
                       f'Amount claimed {m(amt)}. {ins["name"]}')
        elif variant == 'approved':
            intro = f'Good news. Your claim {claimno} has been approved.'
            para = (f'Your claim {claimno}{pol_part} has been approved for '
                    f'{m(amt)}. The amount will be paid to your registered '
                    f'bank account in 3 to 5 working days.')
            subj = R.choice(['Claim approved', 'Your claim has been approved',
                             'Cashless authorisation approved'
                             if region == 'india' else 'Claim approval letter'])
            oneline = (f'Claim {claimno} approved for {m(amt)}. Payment in 3 '
                       f'to 5 days. {ins["name"]}')
        elif variant == 'paid':
            acct = digits(4)
            rows.append(('Paid to account ending', acct))
            rows.append(('Payment date', fd(cday)))
            intro = f'Your claim {claimno} has been settled.'
            para = (f'We have settled your claim {claimno}{pol_part}. '
                    f'{m(amt)} was transferred on {fd(cday)} to your account '
                    f'ending {acct}.')
            subj = R.choice(['Claim settled', 'Claim payment processed',
                             'Your reimbursement has been paid'])
            oneline = (f'Claim {claimno} settled: {m(amt)} paid to a/c ending '
                       f'{acct} on {fd(cday)}. {ins["name"]}')
        else:
            reason = R.choice(['pre-existing condition within waiting period',
                               'treatment not covered under the plan',
                               'documents not submitted in time'])
            rows.append(('Reason', reason))
            intro = (f'We regret that your claim {claimno} could not be '
                     f'approved.')
            para = (f'After review, your claim {claimno}{pol_part} for '
                    f'{m(amt)} has been rejected. Reason: {reason}. You may '
                    f'appeal within 30 days.')
            subj = R.choice(['Claim decision', 'Claim rejected',
                             'Update on your claim: not payable'])
            oneline = (f'Claim {claimno} for {m(amt)} rejected: {reason}. '
                       f'{ins["name"]}')
        if R.random() < 0.3:
            rows.append(('Claim Date', fd(cday)))
    elif kind == 'policy_ended':
        e['kind'] = 'policy_ended'
        endday = rday - dt.timedelta(days=R.randint(0, 10))
        e['end_reason'] = {'lapsed_final': 'lapsed', 'cancelled_request':
                           'cancelled', 'cancelled_nonpayment': 'cancelled',
                           'freelook': 'cancelled',
                           'surrendered': 'surrendered'}[variant]
        refund = None
        if variant in ('cancelled_request', 'freelook', 'surrendered'):
            refund = (R.randint(200, 3000) if cur == 'AED'
                      else R.randint(5000, 250000)) * 100
        if variant == 'lapsed_final':
            intro = ('Your policy has lapsed and the revival period has '
                     'ended. The policy is terminated and no benefits are '
                     'payable.')
            rows += [('Status', 'Terminated (lapsed)'),
                     ('Date of termination', fd(endday))]
            subj = 'Policy terminated: revival period over'
        elif variant == 'cancelled_request':
            intro = 'As requested, your policy has been cancelled.'
            rows += [('Cancellation date', fd(endday)),
                     ('Refund amount', m(refund))]
            subj = R.choice(['Policy cancellation confirmation',
                             'Your policy has been cancelled'])
        elif variant == 'cancelled_nonpayment':
            intro = (f'Your policy has been cancelled because the {pw} was '
                     f'not received.')
            rows += [('Cancelled on', fd(endday)),
                     ('Reason', f'Non payment of {pw}')]
            subj = 'Notice of policy cancellation'
        elif variant == 'freelook':
            intro = ('Your free look cancellation request has been processed '
                     'and the policy is cancelled.')
            rows += [('Cancellation date', fd(endday)),
                     ('Refund (after stamp duty and medical cost)', m(refund))]
            subj = 'Free look cancellation processed'
        else:
            intro = 'Your surrender request has been processed.'
            rows += [('Surrender date', fd(endday)),
                     ('Surrender value paid', m(refund))]
            subj = 'Policy surrendered: payment processed'
        para = (f'{intro} Policy {shown_pol} is no longer in force from '
                f'{fd(endday)}.' + (f' Amount of {m(refund)} has been paid '
                                    f'to your bank account.' if refund else ''))
        oneline = (f'Policy {shown_pol} ended on {fd(endday)} '
                   f'({e["end_reason"]}).' + (f' Refund {m(refund)}.'
                                             if refund else '')
                   + f' {ins["name"]}')
    rows += distract
    from_ = ins['from_']
    insurer_name_in_body = ins['name']
    if broker:
        from_ = R.choice(['PolicyBazaar <renewals@policybazaar.com>',
                          'InsuranceMarket.ae <support@insurancemarket.ae>'
                          if region == 'uae' else
                          'Ditto Insurance <hello@joinditto.in>'])
        intro = f'Your {ins["name"]} policy needs your attention. ' + intro
        para = f'Your {ins["name"]} policy: ' + para
        oneline = f'{ins["name"]} policy: ' + oneline
        sign = f'Team {name_of(from_)} (your insurance advisor)'
        rows.insert(0, ('Insurer', ins['name']))
    elif R.random() < 0.15 and style not in ('one_line',):
        # brand only in the sender: sign off without the brand
        sign = sign.rsplit('\n', 1)[0]
    tags = [style, variant]
    inner_style = style
    if style == 'native_first':
        inner_style = 'arabic_first' if region == 'uae' else 'hindi_first'
        tags[0] = inner_style
    if style in ('forwarded', 'quoted_reply'):
        inner_style = R.choice(['plain_kv', 'paragraph'])
        tags.append(inner_style)
    body = render(inner_style, holder if R.random() < 0.7 else
                  R.choice(['Customer', 'Policyholder', 'Sir/Madam']),
                  intro, rows, closing, sign, para=para, oneline=oneline)
    if style == 'forwarded':
        when = f'{rday - dt.timedelta(days=1):%a, %d %b %Y} at 10:12'
        body = forward(body, name_of(from_), addr_of(from_), subj, when)
        subj = 'Fwd: ' + subj
        from_ = f'Demo User <{USER_MAIL}>'
    elif style == 'quoted_reply':
        q = (f'Hi,\nCan you please confirm the details for policy '
             f'{shown_pol}? I could not find them in the app.\nThanks,\n'
             f'{holder}')
        when = f'{rday - dt.timedelta(days=2):%a, %d %b %Y} at 18:40'
        body = quoted(body, q, f'{holder} <{USER_MAIL}>', when)
        subj = 'Re: ' + subj
    e['policy_kind'] = kind_from_words(subj + '\n' + body)
    if kind == 'claim_update' and line == 'life':
        # A hospital claim at a life insurer (a rider): its kind is unknown.
        e['policy_kind'] = None
    prune(e, body, fd, ['premium_minor', 'sum_insured_minor',
                        'claim_amount_minor'],
          ['renews_on', 'start_on'] + (['paid_on'] if show_paid else []))
    if e['premium_minor'] is None:
        e['currency'] = None
    src = f'{region}_{line}'
    ins_case(f'ins3-{idx:03d}', src, tags, from_, subj, body, received, e)


def gen_insurance_positives():
    plan = []
    # (kind, variant, weight-count)
    spec = [('renewal_due', 'notice', 14), ('renewal_due', 'auto_debit', 4),
            ('renewal_due', 'grace', 4), ('renewal_due', 'lapse_revive', 3),
            ('premium_paid', 'receipt', 20),
            ('policy_issued', 'new', 9), ('policy_issued', 'renewed', 9),
            ('claim_update', 'submitted', 6),
            ('claim_update', 'info_requested', 5),
            ('claim_update', 'approved', 5), ('claim_update', 'paid', 6),
            ('claim_update', 'rejected', 4),
            ('policy_ended', 'lapsed_final', 3),
            ('policy_ended', 'cancelled_request', 3),
            ('policy_ended', 'cancelled_nonpayment', 2),
            ('policy_ended', 'freelook', 1), ('policy_ended', 'surrendered', 2)]
    for kind, var, n in spec:
        for _ in range(n):
            plan.append((kind, var))
    R.shuffle(plan)
    regions = [('uae', 'health'), ('india', 'health'), ('india', 'life'),
               ('uae', 'life')]
    for i, (kind, var) in enumerate(plan):
        region, line = regions[i % 4]
        if kind == 'claim_update' and line == 'life' and R.random() < 0.7:
            line = 'health'
        if var in ('lapse_revive', 'lapsed_final', 'surrendered', 'freelook') \
                and line == 'health':
            line = 'life'
        style = INS_STYLES[i % len(INS_STYLES)]
        broker = kind == 'renewal_due' and var == 'notice' and i % 5 == 0
        build_ins(kind, var, region, line, style, i + 1, broker=broker)


# -------------------------------------------------------- insurance negatives

NEG_ID = [0]


def neg(source, from_, subject, body, tags=None, region='uae'):
    NEG_ID[0] += 1
    _, received = recv(0, 52, '+04:00' if region == 'uae' else '+05:30')
    ins_case(f'ins3-neg-{NEG_ID[0]:03d}', source, tags or [source], from_,
             subject, body, received, None)


def gen_insurance_negatives():
    for i in range(10):  # marketing from insurers
        ins = R.choice(INSURERS)
        cur = 'AED' if ins['region'] == 'uae' else 'INR'
        price = fmoney(R.randint(3, 40) * 1000, cur)
        si = fmoney(sum_insured_for(ins), cur)
        body = R.choice([
            f'Dear Customer,\n\nProtect your family with cover of {si} '
            f'starting at just {price} a month. Buy online in 5 minutes and '
            f'save 10% on the first year premium.\n\nBuy now\n\n{ins["sign"]}',
            f'<html><body><h2>Your health deserves the best</h2><p>Plans '
            f'from {price}/month. Cashless at 10,000+ hospitals. Free health '
            f'check up every year.</p><a href="#">Get a quote</a><p>'
            f'{ins["sign"]}</p><p>Unsubscribe</p></body></html>',
            f'Hi,\nSecure your child\'s future with our savings plan. '
            f'Guaranteed returns, tax benefits and life cover of {si}.\n'
            f'Premium from {price} per month. Offer ends 31 December.\n'
            f'{ins["sign"]}'])
        neg('neg_marketing', ins['from_'], R.choice([
            'Secure your family today', 'Health cover starting at a low price',
            'Year end offer: save on premium', 'New plan launch']), body,
            region=ins['region'])
    for i in range(7):  # survival benefit / maturity payouts, no premium ask
        ins = R.choice(insurers('india', 'life'))
        polno, last4 = ins['pol']()
        amt = fmoney(R.randint(10, 200) * 250000, 'INR')
        d = fdate(D(2026, 11, R.randint(1, 28)), R.choice(IND_DATES))
        body = R.choice([
            f'Dear Policyholder,\n\nSurvival Benefit of {amt} due under your '
            f'policy no. {polno} has been paid to your registered bank '
            f'account on {d} through NEFT.\n\n{ins["sign"]}',
            f'Dear Customer,\nWe are pleased to inform you that the money back '
            f'instalment of {amt} for policy {polno} has been credited to '
            f'your account on {d}.\nUTR: {digits(12)}\n{ins["sign"]}',
            f'Policy No : {polno}\nPayout type : Survival Benefit\nAmount : '
            f'{amt}\nPaid on : {d}\nMode : NEFT\n\n{ins["sign"]}'])
        neg('neg_survival_benefit', ins['from_'], R.choice([
            'Survival benefit paid', 'Payout credited to your account',
            'Money back instalment processed']), body, region='india')
    for i in range(7):  # quotes
        region = R.choice(['uae', 'india'])
        cur = 'AED' if region == 'uae' else 'INR'
        ins = R.choice(insurers(region, 'health'))
        q = fmoney(R.randint(30, 900) * 10000, cur)
        frm = R.choice([ins['from_'], 'PolicyBazaar <quotes@policybazaar.com>'
                        if region == 'india' else
                        'Yallacompare <quotes@yallacompare.com>'])
        body = (f'Dear {person()},\n\nThank you for your interest. Here is '
                f'your quote:\n\nPlan : {R.choice(ins["products"])}\n'
                f'Quoted premium : {q}\nQuote reference : Q{digits(7)}\n'
                f'Valid till : {fdate(D(2027, 1, R.randint(1, 28)), "dmy_slash")}'
                f'\n\nBuy now to get covered from tomorrow.\n\n{ins["sign"]}')
        neg('neg_quote', frm, R.choice(['Your health insurance quote',
                                        'Quote ready: compare plans',
                                        'Here is the quote you asked for']),
            body, region=region)
    for i in range(7):  # renewal offers for policies not held
        region = R.choice(['uae', 'india'])
        cur = 'AED' if region == 'uae' else 'INR'
        ins = R.choice(insurers(region, 'health'))
        body = R.choice([
            f'Is your health policy due for renewal? Switch to '
            f'{ins["name"]} at renewal and keep your waiting period credit. '
            f'Port today and get up to 20% off. Plans from '
            f'{fmoney(R.randint(5, 40) * 100000, cur)} a year.\n\n{ins["sign"]}',
            f'Dear Customer,\nYour car or health insurance renewing soon? '
            f'Compare 20+ insurers and save up to 40% on renewal premium.\n'
            f'Team InsureCompare',
            f'<p>Renewal season is here. Don\'t let your cover lapse - '
            f'compare renewal prices from top insurers in one place.</p>'
            f'<p>Get my renewal quote</p>'])
        neg('neg_offer_not_held', R.choice([
            ins['from_'], 'InsureCompare <offers@insurecompare.example>',
            'Coverfox <offers@coverfox.example>']), R.choice([
                'Renewing soon? Switch and save', 'Port your policy at renewal',
                'Your renewal could cost less']), body, region=region)
    for i in range(7):  # OTP mails
        ins = R.choice(INSURERS)
        body = R.choice([
            f'Dear Customer,\n\n{digits(6)} is your One Time Password (OTP) to '
            f'log in to your policy account. It is valid for 10 minutes. Do '
            f'not share it with anyone.\n\n{ins["sign"]}',
            f'Your OTP for premium payment of policy XXXX{digits(4)} is '
            f'{digits(6)}. Valid for 5 minutes. {ins["name"]}',
            f'Use {digits(6)} to verify your email for claim intimation. '
            f'Never share your OTP. - {ins["name"]}'])
        neg('neg_otp', ins['from_'], R.choice([
            'Your OTP', 'One Time Password for login',
            'Verification code']), body, region=ins['region'])
    for i in range(7):  # newsletters
        ins = R.choice(INSURERS)
        body = (f'<html><body><h1>{ins["name"]} Wellness Digest - December</h1>'
                f'<p>5 tips to stay healthy this winter. Walk 8,000 steps a '
                f'day to earn up to 30% of your premium back as rewards.</p>'
                f'<p>Claim settlement ratio 98.6% in FY 2025-26.</p>'
                f'<p>Read more</p><p>You get this mail because you subscribed. '
                f'Unsubscribe</p></body></html>')
        neg('neg_newsletter', ins['from_'], R.choice([
            'Your monthly wellness digest', 'Winter health tips',
            'News from us this December']), body, region=ins['region'])
    bank_mails = [
        ('Emirates NBD <alerts@emiratesnbd.example>', 'Credit card statement',
         'Your credit card statement for card ending 4421 is ready. Total due '
         'AED 3,412.50. Minimum due AED 170.60. Payment due date 18/01/2027.'),
        ('ADCB <alerts@adcb.example>', 'Salary credited',
         'AED 18,500.00 has been credited to your account XXXX7790 on '
         '25/11/2026 as salary. Available balance AED 21,032.11.'),
        ('HDFC Bank <alerts@hdfcbank.example>', 'Transaction alert',
         'Rs.2,340.00 debited from a/c **8812 on 02-12-26 to VPA '
         'shop@okaxis. Not you? Call 18002586161.'),
        ('ICICI Bank <alerts@icicibank.example>', 'Auto debit set up',
         'Standing instruction registered on your card XX1190 for '
         'NETFLIX for Rs 649 monthly.'),
        ('Mashreq <noreply@mashreq.example>', 'Your e-statement is ready',
         'Dear Customer, your account e-statement for November 2026 is now '
         'available in online banking.'),
        ('SBI <donotreply@sbi.example>', 'Loan EMI due',
         'EMI of Rs 18,230 for your home loan a/c XXXX4410 is due on '
         '05/01/2027. Keep sufficient balance.'),
        ('FAB <alerts@bankfab.example>', 'Card payment received',
         'We have received AED 2,000.00 towards your credit card ending '
         '6612 on 03/12/2026. Thank you.'),
        ('Axis Bank <alerts@axisbank.example>', 'Insurance premium debit',
         'Rs.12,400.00 debited from A/c no. XX3321 on 01-12-2026 towards '
         'NACH ACH DR. Avl bal Rs 45,120.33.'),
    ]
    for frm, subj, body in bank_mails:
        neg('neg_bank', frm, subj, f'Dear Customer,\n\n{body}\n\nRegards,\n'
            f'{name_of(frm)}')
    misc = [
        ('Emirates <noreply@emirates.example>', 'Add travel insurance',
         'Your trip to London is booked. Add travel insurance for AED 85 to '
         'cover delays and medical costs abroad.'),
        ('Star Health <noreply@starhealth.in>', 'Update your KYC',
         'As per regulations, please update your KYC details (PAN and '
         'address proof) for your policy account. It takes 2 minutes.'),
        ('Daman <noreply@damanhealth.ae>', 'How did we do?',
         'Your recent claim was closed. Please rate your experience from 1 to '
         '5. Your feedback helps us improve.'),
        ('HDFC Life <service@hdfclife.in>', 'Webinar: plan your retirement',
         'Join our free webinar on 10 January at 6 PM on planning a regular '
         'income after retirement. Register now.'),
        ('LIC of India <noreply@licindia.in>', 'Download the LIC Digital app',
         'Now pay premium, check policy status and loan eligibility on the '
         'go. Download the app today.'),
        ('Niva Bupa <care@nivabupa.in>', 'Your health check up voucher',
         'Book your free annual health check up at a partner lab near you. '
         'Voucher code HC' + digits(6) + '.'),
        ('Careem <no-reply@careem.example>', 'Your ride receipt',
         'Thanks for riding. Total AED 34.50 paid by card ending 4410. Trip '
         'covered by ride insurance at no extra cost.'),
        ('Amazon.in <order-update@amazon.example>', 'Order shipped',
         'Your order of a Philips air fryer with 1 year extended warranty '
         'protection plan (Rs 499) has shipped.'),
        ('Sukoon Insurance <service@sukoon.com>', 'Change in network hospitals',
         'From 1 January 2027 the following clinics join our network: Prime '
         'Medical Centre Barsha, Aster Clinic JLT.'),
    ]
    for frm, subj, body in misc:
        neg('neg_misc', frm, subj, f'Dear Customer,\n\n{body}\n\nThank you.')


# ------------------------------------------------------------------ deposits

DEP_CASES = []

BANKS = [
    dict(name='Emirates NBD', aliases=['emirates nbd', 'enbd'], country='AE',
         from_='Emirates NBD <noreply@emiratesnbd.com>', islamic=False),
    dict(name='ADCB', aliases=['adcb', 'abu dhabi commercial bank'],
         country='AE', from_='ADCB <alerts@adcb.com>', islamic=False),
    dict(name='First Abu Dhabi Bank', aliases=['fab', 'first abu dhabi bank'],
         country='AE', from_='FAB <noreply@bankfab.com>', islamic=False),
    dict(name='Mashreq', aliases=['mashreq'], country='AE',
         from_='Mashreq <alerts@mashreq.com>', islamic=False),
    dict(name='RAKBANK', aliases=['rakbank', 'rak bank'], country='AE',
         from_='RAKBANK <customercare@rakbank.ae>', islamic=False),
    dict(name='Dubai Islamic Bank', aliases=['dubai islamic', 'dib'],
         country='AE', from_='Dubai Islamic Bank <alerts@dib.ae>',
         islamic=True),
    dict(name='ADIB', aliases=['adib', 'abu dhabi islamic bank'],
         country='AE', from_='ADIB <noreply@adib.ae>', islamic=True),
    dict(name='Commercial Bank of Dubai', aliases=['cbd',
                                                   'commercial bank of dubai'],
         country='AE', from_='CBD <alerts@cbd.ae>', islamic=False),
    dict(name='Emirates Islamic', aliases=['emirates islamic'], country='AE',
         from_='Emirates Islamic <noreply@emiratesislamic.ae>', islamic=True),
    dict(name='HSBC', aliases=['hsbc'], country='AE',
         from_='HSBC UAE <hsbc@notification.hsbc.ae>', islamic=False),
    dict(name='SBI', aliases=['sbi', 'state bank of india'], country='IN',
         from_='SBI <donotreply.sbiintouch@alerts.sbi.co.in>', islamic=False),
    dict(name='HDFC Bank', aliases=['hdfc bank', 'hdfc'], country='IN',
         from_='HDFC Bank InstaAlerts <alerts@hdfcbank.net>', islamic=False),
    dict(name='ICICI Bank', aliases=['icici bank', 'icici'], country='IN',
         from_='ICICI Bank <customercare@icicibank.com>', islamic=False),
    dict(name='Axis Bank', aliases=['axis bank', 'axis'], country='IN',
         from_='Axis Bank <alerts@axisbank.com>', islamic=False),
    dict(name='Kotak Mahindra Bank', aliases=['kotak'], country='IN',
         from_='Kotak Bank <bankalerts@kotak.com>', islamic=False),
    dict(name='IDFC FIRST Bank', aliases=['idfc first', 'idfc'], country='IN',
         from_='IDFC FIRST Bank <noreply@idfcfirstbank.com>', islamic=False),
    dict(name='Federal Bank', aliases=['federal bank', 'federal'],
         country='IN', from_='Federal Bank <alerts@federalbank.co.in>',
         islamic=False),
    dict(name='Bank of Baroda', aliases=['bank of baroda', 'bob'],
         country='IN', from_='Bank of Baroda <alerts@bankofbaroda.co.in>',
         islamic=False),
    dict(name='Canara Bank', aliases=['canara'], country='IN',
         from_='Canara Bank <canarabank@canarabank.com>', islamic=False),
    dict(name='South Indian Bank', aliases=['south indian bank', 'sib'],
         country='IN', from_='South Indian Bank <alerts@sib.co.in>',
         islamic=False),
    dict(name='AU Small Finance Bank', aliases=['au small finance', 'au bank'],
         country='IN', from_='AU Bank <customercare@aubank.in>',
         islamic=False),
    dict(name='Bajaj Finance', aliases=['bajaj finance', 'bajaj finserv'],
         country='IN', from_='Bajaj Finance <fdcare@bajajfinserv.in>',
         islamic=False),
]


def dep_case(id_, source, tags, from_, subject, body, expect):
    DEP_CASES.append(dict(id=id_, source=source, tags=tags, **{'from': from_},
                          subject=subject, body=body,
                          received_at='2026-12-15T09:00:00+04:00',
                          expect=expect))


def add_tenure(start, months, days):
    total = start.month - 1 + months
    y = start.year + total // 12
    mth = total % 12 + 1
    import calendar
    last = calendar.monthrange(y, mth)[1]
    return D(y, mth, min(start.day, last)) + dt.timedelta(days=days)


def tenure_text(months, days):
    if days and not months:
        return R.choice([f'{days} days', f'{days} Days', f'{days}D'])
    y, mo = divmod(months, 12)
    parts = []
    st = R.choice(['long', 'short', 'months'])
    if st == 'months' and not days:
        return R.choice([f'{months} Months', f'{months} months', f'{months}M'])
    if y:
        parts.append(f'{y} Year' + ('s' if y > 1 else '') if st == 'long'
                     else f'{y} Yr')
    if mo or st == 'long':
        parts.append(f'{mo} Months' if st == 'long' else f'{mo} Mth')
    if days or st == 'long':
        parts.append(f'{days} Days' if st == 'long' else f'{days} D')
    return ' '.join(parts)


DEP_STYLES = ['html_table', 'html_columnar', 'plain_kv', 'dash_rows',
              'paragraph', 'one_line', 'native_first', 'forwarded']


def build_dep(kind, variant, bank, style, idx):
    country = bank['country']
    cur = 'AED' if country == 'AE' else 'INR'
    if country == 'AE' and R.random() < 0.12 and not bank['islamic']:
        cur = 'USD'
    dates = UAE_DATES if country == 'AE' else IND_DATES
    ds = R.choice(dates)
    fd = lambda d: fdate(d, ds)
    html = style.startswith('html')
    m = lambda v: fmoney(v, cur, html)
    holder = person()
    depno = digits(R.choice([10, 12, 14]))
    last4 = depno[-4:]
    shown = R.choice([depno, 'XXXXXX' + last4, 'XXXX' + last4, '*' * 8 + last4,
                      depno])
    fund_acct = 'XXXX' + digits(4)
    if cur == 'AED':
        principal = R.choice([R.randint(10, 500) * 1000, R.randint(25, 400) * 1000
                              + 500]) * 100
    elif cur == 'USD':
        principal = R.randint(5, 100) * 1000 * 100
    else:
        principal = R.choice([R.randint(10, 500) * 1000,
                              R.randint(1, 50) * 100000,
                              R.randint(25000, 900000)]) * 100
    if country == 'AE':
        rate_bps = R.choice([325, 350, 375, 390, 400, 410, 425, 450, 475])
    else:
        rate_bps = R.choice([650, 675, 700, 710, 725, 740, 750, 775, 800, 810])
    senior = country == 'IN' and R.random() < 0.15
    if senior:
        rate_bps += 50
    months, days = R.choice([(12, 0), (6, 0), (3, 0), (24, 0), (0, 400),
                             (0, 444), (15, 0), (36, 0), (12, 15), (0, 180),
                             (0, 91)])
    tdays = months * 30.4 + days
    mat_amt = principal + round(principal * rate_bps / 10000 * tdays / 365)
    e = dict(kind=kind, bank=bank['name'], bank_aliases=bank['aliases'],
             country=country, currency=cur, principal_minor=principal,
             rate_bps=rate_bps, start_on=None, matures_on=None,
             maturity_amount_minor=None, last4=last4)
    isl = bank['islamic']
    dep_word = R.choice(['Wakala Deposit', 'Term Investment Deposit',
                         'Mudaraba Term Deposit']) if isl else R.choice(
        ['Fixed Deposit', 'Term Deposit', 'FD', 'Fixed Deposit'] if
        country == 'IN' else ['Fixed Deposit', 'Term Deposit', 'Time Deposit'])
    rate_lbl = R.choice(['Expected Profit Rate', 'Expected Profit Rate (p.a.)',
                         'Anticipated Profit Rate']) if isl else R.choice(
        ['Rate of Interest', 'Interest Rate', 'ROI', 'Rate (p.a.)',
         'Interest Rate (% p.a.)'])
    rate_txt = R.choice([f'{rate_bps / 100:.2f}% p.a.', f'{rate_bps / 100:.2f}%',
                         f'{rate_bps / 100:.2f} %', f'{rate_bps / 100:g}% per annum'])
    if senior:
        rate_txt = (f'{rate_bps / 100:.2f}% p.a. (incl. 0.50% senior citizen '
                    f'additional rate)')
    num_lbl = R.choice(['Deposit Number', 'FD Number', 'Deposit A/c No.',
                        'TD Account No', 'FD A/c No', 'Receipt Number',
                        'Deposit Reference'])
    amt_lbl = R.choice(['Investment Amount', 'Deposit Amount'] if isl else
                       ['Deposit Amount', 'Principal Amount', 'Amount',
                        'Principal', 'FD Amount'])
    rows = [(num_lbl, shown)]
    sign = R.choice(['Regards,', 'Warm Regards,', 'Sincerely,']) + '\n' + bank['name']
    intro = para = oneline = subj = ''
    closing = R.choice(['For queries, call our 24x7 helpline.',
                        'Thank you for banking with us.',
                        'Please check the details and contact us if anything '
                        'is wrong.'])
    tenure_text_used = ['\x00']
    if kind in ('opened', 'renewed'):
        ten_txt = tenure_text(months, days)
        tenure_text_used = [ten_txt]
        start = D(2026, 11, 1) + dt.timedelta(days=R.randint(0, 44))
        mat = add_tenure(start, months, days)
        e['start_on'] = iso(start)
        e['matures_on'] = iso(mat)
        show_mat = R.random() < 0.8
        show_amt = R.random() < 0.7
        if show_amt:
            e['maturity_amount_minor'] = mat_amt
        rows += [(amt_lbl, m(principal)), (rate_lbl, rate_txt),
                 (R.choice(['Value Date', 'Start Date', 'Deposit Date',
                            'Opening Date', 'Effective Date']), fd(start)),
                 ('Tenure', ten_txt)]
        if show_mat:
            rows.append((R.choice(['Maturity Date', 'Due Date',
                                   'Date of Maturity']), fd(mat)))
        if show_amt:
            rows.append((R.choice(['Maturity Amount', 'Maturity Value',
                                   'Amount on Maturity',
                                   'Expected Maturity Amount' if isl else
                                   'Maturity Amount']), m(mat_amt)))
        if R.random() < 0.5 and kind == 'opened':
            rows.append(('Debited from account', fund_acct))
        if R.random() < 0.4:
            rows.append(('Maturity instruction', R.choice([
                'Auto renew principal and interest', 'Credit to account '
                + 'XXXX' + digits(4), 'Auto renew principal only'])))
        if R.random() < 0.3:
            rows.append(('Interest payout', R.choice(['On maturity',
                                                      'Quarterly', 'Monthly'])))
        mat_part = f', maturing on {fd(mat)}' if show_mat else (
            f' for {ten_txt}')
        amt_part = (f' Maturity amount: {m(mat_amt)}.' if show_amt else '')
        if kind == 'opened':
            intro = R.choice([
                f'Your {dep_word} has been booked successfully. Details below.',
                f'Thank you for opening a {dep_word} with us.',
                f'We confirm the placement of your {dep_word}.'])
            subj = R.choice([f'{dep_word} booked successfully',
                             f'{dep_word} advice', 'Your deposit confirmation',
                             f'New {dep_word} opened - {shown}',
                             'Fixed deposit opening advice'])
            para = (f'Your {dep_word} no. {shown} of {m(principal)} has been '
                    f'opened on {fd(start)} at {rate_txt}{mat_part}.{amt_part}')
            oneline = R.choice([
                f'Your {dep_word} A/c {shown} for {m(principal)} has been '
                f'opened on {fd(start)} at {rate_txt}{mat_part}. '
                f'-{bank["name"]}',
                f'{bank["name"]}: FD {shown} booked. Amt {m(principal)}, ROI '
                f'{rate_txt}, value date {fd(start)}{mat_part}.'])
        else:
            old_mat = start
            intro = R.choice([
                f'Your {dep_word} has been renewed on maturity as per your '
                f'instructions.',
                f'Your deposit was automatically renewed for a new term.'])
            if R.random() < 0.4:
                rows.insert(1, ('Previous maturity date', fd(old_mat)))
                rows.insert(2, ('Previous rate', f'{(rate_bps + R.choice([-25, 25, 50])) / 100:.2f}%'))
            subj = R.choice(['Deposit renewed', f'{dep_word} renewal advice',
                             'Auto renewal of your fixed deposit',
                             'Your term deposit has been rolled over'])
            para = (f'Your {dep_word} no. {shown} has been renewed on '
                    f'{fd(start)} for {m(principal)} at {rate_txt}{mat_part}.'
                    f'{amt_part}')
            oneline = (f'FD {shown} renewed on {fd(start)}: {m(principal)} at '
                       f'{rate_txt}{mat_part}. -{bank["name"]}')
        if not show_mat:
            pass  # label stays the tenure date
    elif kind == 'matured':
        mat = D(2026, 11, 1) + dt.timedelta(days=R.randint(0, 44))
        start = add_tenure(mat, -months if months else 0, 0) - \
            dt.timedelta(days=days)
        e['matures_on'] = iso(mat)
        e['maturity_amount_minor'] = mat_amt
        show_p = R.random() < 0.75
        if not show_p:
            e['principal_minor'] = None
        show_rate = R.random() < 0.6
        if not show_rate:
            e['rate_bps'] = None
        show_start = R.random() < 0.5
        if show_start:
            e['start_on'] = iso(start)
            rows.append(('Deposit Date', fd(start)))
        if show_p:
            rows.append((amt_lbl, m(principal)))
        if show_rate:
            rows.append((rate_lbl, rate_txt))
        interest = mat_amt - principal
        rows += [('Maturity Date', fd(mat))]
        if show_p and R.random() < 0.6:
            rows.append(('Interest' if not isl else 'Profit', m(interest)))
        pay_acct = 'XXXX' + digits(4)
        rows += [(R.choice(['Amount Credited', 'Maturity Proceeds',
                            'Net Amount Paid', 'Maturity Amount']), m(mat_amt)),
                 ('Credited to account', pay_acct)]
        intro = R.choice([
            f'Your {dep_word} has matured and the proceeds have been credited '
            f'to your account.',
            f'Your deposit reached maturity on {fd(mat)} and has been closed.'])
        subj = R.choice(['Deposit matured', f'{dep_word} maturity advice',
                         'Maturity proceeds credited', 'FD closed on maturity'])
        ppart = f' of {m(principal)}' if show_p else ''
        para = (f'Your {dep_word} no. {shown}{ppart} matured on {fd(mat)}. '
                f'{m(mat_amt)} has been credited to your account {pay_acct}.')
        oneline = (f'FD {shown}{ppart} matured on {fd(mat)}. Proceeds '
                   f'{m(mat_amt)} credited to a/c {pay_acct}. -{bank["name"]}')
    else:  # closed early
        start = D(2026, 1, 1) + dt.timedelta(days=R.randint(0, 250))
        close = D(2026, 11, 1) + dt.timedelta(days=R.randint(0, 44))
        e['start_on'] = iso(start) if R.random() < 0.6 else None
        held = (close - start).days
        eff = rate_bps - 100
        payout = principal + round(principal * eff / 10000 * held / 365)
        e['maturity_amount_minor'] = payout
        e['rate_bps'] = None
        e['matures_on'] = None
        if e['start_on']:
            rows.append(('Deposit Date', fd(start)))
        rows += [(amt_lbl, m(principal)),
                 ('Date of premature closure', fd(close)),
                 ('Penalty rate', '1.00%'),
                 (R.choice(['Net amount paid', 'Closure proceeds',
                            'Amount credited']), m(payout)),
                 ('Credited to account', 'XXXX' + digits(4))]
        intro = R.choice([
            f'As requested, your {dep_word} has been closed before maturity.',
            f'Your {dep_word} has been prematurely withdrawn.'])
        subj = R.choice(['Premature closure of deposit',
                         'Your FD has been closed', 'Deposit withdrawal advice',
                         'Premature withdrawal processed'])
        para = (f'Your {dep_word} no. {shown} of {m(principal)} was closed '
                f'before maturity on {fd(close)}. After a penalty of 1.00%, '
                f'{m(payout)} has been credited to your account.')
        oneline = (f'FD {shown} of {m(principal)} closed prematurely on '
                   f'{fd(close)}. {m(payout)} credited. -{bank["name"]}')
    if variant == 'opened_or_renewed':
        # Short Indian bank alert: opened or rolled over, no money in it.
        e.update(principal_minor=None, rate_bps=None, start_on=None,
                 matures_on=None, maturity_amount_minor=None)
        d0 = D(2026, 11, 1) + dt.timedelta(days=R.randint(0, 44))
        oneline = R.choice([
            f'Dear Customer, your Fixed Deposit A/c no. {shown} has been '
            f'opened / renewed on {fd(d0)}. Please visit the branch or net '
            f'banking for the deposit advice. -{bank["name"]}',
            f'{bank["name"]}: Term Deposit {shown} opened/rolled over '
            f'successfully on {fd(d0)}.'])
        style = 'one_line'
        subj = R.choice(['Deposit opened / renewed', 'TD account update'])
    if R.random() < 0.4:
        rows.append(('Customer ID', digits(8)))
    tags = [style, variant]
    inner = style
    if style == 'native_first':
        inner = 'arabic_first' if country == 'AE' else 'hindi_first'
        tags[0] = inner
    if style == 'forwarded':
        inner = R.choice(['plain_kv', 'paragraph', 'dash_rows'])
        tags.append(inner)
    greet = holder if R.random() < 0.6 else R.choice(['Customer',
                                                      'Valued Customer'])
    if inner == 'dash_rows':
        body = (f'Dear {greet},\n\n{intro}\n\n'
                + '\n'.join(f'{k} - {v}' for k, v in rows)
                + f'\n\n{closing}\n\n{sign}')
    else:
        body = render(inner, greet, intro, rows, closing, sign, para=para,
                      oneline=oneline, bank=True)
    from_ = bank['from_']
    if style == 'forwarded':
        body = forward(body, name_of(from_), addr_of(from_), subj,
                       'Tue, 15 Dec 2026 at 09:30')
        subj = 'Fwd: ' + subj
        from_ = f'Demo User <{USER_MAIL}>'
    tenure_ok = e['matures_on'] is not None and e['start_on'] is not None \
        and fd(D.fromisoformat(e['start_on'])) in body \
        and tenure_text_used[0] in body
    # Label fix after the first run (see the results file): a whole number
    # rate such as 8 was kept whenever the digit 8 appeared anywhere.
    rate = e['rate_bps']
    if rate is not None and not any(
            re.search(r'(?<![\d.])' + re.escape(f'{rate / 100:{f}}') + r'\s*%',
                      body) for f in ('.2f', 'g')):
        e['rate_bps'] = None
    prune(e, body, fd, ['principal_minor', 'maturity_amount_minor'],
          ['start_on'] + ([] if tenure_ok else ['matures_on']))
    src = 'uae_fd' if country == 'AE' else 'india_fd'
    dep_case(f'dep3-{idx:03d}', src, tags, from_, subj, body, e)


def gen_deposits():
    spec = [('opened', 'booked', 29), ('opened', 'opened_or_renewed', 3),
            ('renewed', 'renewed', 20), ('matured', 'matured', 17),
            ('closed', 'premature', 11)]
    plan = [(k, v) for k, v, n in spec for _ in range(n)]
    R.shuffle(plan)
    uae = [b for b in BANKS if b['country'] == 'AE']
    ind = [b for b in BANKS if b['country'] == 'IN']
    for i, (k, v) in enumerate(plan):
        bank = R.choice(uae if i % 2 == 0 else ind)
        style = DEP_STYLES[i % len(DEP_STYLES)]
        build_dep(k, v, bank, style, i + 1)


DNEG = [0]


def dneg(source, from_, subject, body):
    DNEG[0] += 1
    dep_case(f'dep3-neg-{DNEG[0]:03d}', source, [source], from_, subject,
             body, None)


def gen_deposit_negatives():
    # Interest credit notices: no booking, renewal, maturity or closure, so
    # there is no advice kind for them. Labelled negative on purpose.
    for i in range(10):
        bank = R.choice(BANKS)
        cur = 'AED' if bank['country'] == 'AE' else 'INR'
        dn = 'XXXX' + digits(4)
        intr = fmoney(R.randint(500, 40000) * 100 + R.randint(0, 99), cur)
        p = fmoney(R.randint(50, 900) * 100000, cur)
        d = fdate(D(2026, 12, R.randint(1, 20)), 'dmy_slash')
        rate = f'{R.choice([4.1, 7.1, 7.25, 6.8]):.2f}%'
        body = R.choice([
            f'Dear Customer,\n\nInterest of {intr} on your Fixed Deposit '
            f'{dn} has been credited to your savings account XXXX{digits(4)} '
            f'on {d}.\n\nRegards,\n{bank["name"]}',
            f'Quarterly interest payout\nDeposit No : {dn}\nPrincipal : {p}\n'
            f'Rate : {rate}\nInterest credited : {intr}\nCredit date : {d}\n'
            f'TDS deducted : {fmoney(R.randint(0, 900) * 100, cur)}\n\n'
            f'{bank["name"]}',
            f'{bank["name"]}: Monthly interest {intr} for FD {dn} credited '
            f'to your a/c on {d}.'])
        dneg('neg_fd_interest_credit', bank['from_'],
             R.choice(['Interest credited on your deposit',
                       'FD interest payout', 'Interest credit advice']), body)
    for i in range(10):  # FD rate promotions
        bank = R.choice(BANKS)
        cur = 'AED' if bank['country'] == 'AE' else 'INR'
        r1, r2 = (('4.25%', '4.50%') if cur == 'AED' else ('7.25%', '7.75%'))
        body = R.choice([
            f'<html><body><h2>Grow your savings with a Fixed Deposit</h2>'
            f'<table><tr><td>Tenure</td><td>Rate p.a.</td></tr><tr><td>'
            f'12 months</td><td>{r1}</td></tr><tr><td>444 days</td><td>{r2}'
            f'</td></tr></table><p>Minimum deposit {fmoney(1000000, cur)}. '
            f'Open in 2 minutes in the app.</p><p>{bank["name"]}</p>'
            f'</body></html>',
            f'Dear Customer,\n\nBook a term deposit today and earn up to {r2} '
            f'p.a. Senior citizens get an extra 0.50%. Offer valid till '
            f'31/12/2026.\n\nOpen now\n\n{bank["name"]}',
            f'Special 400 day FD: earn {r2} per annum. Lock in today\'s rate '
            f'before it changes. T&C apply. - {bank["name"]}'])
        dneg('neg_fd_promo', bank['from_'], R.choice([
            'Earn more with our Fixed Deposit', 'New FD rates are here',
            'Lock in a higher rate today', 'Special deposit offer']), body)
    for i in range(8):  # savings statements and savings interest
        bank = R.choice(BANKS)
        cur = 'AED' if bank['country'] == 'AE' else 'INR'
        body = R.choice([
            f'Dear Customer,\n\nYour savings account statement for November '
            f'2026 is attached. Opening balance {fmoney(R.randint(1, 900) * 100000, cur)}'
            f', closing balance {fmoney(R.randint(1, 900) * 100000, cur)}.'
            f'\nThe PDF is protected with your date of birth.\n\n{bank["name"]}',
            f'Interest of {fmoney(R.randint(100, 9000) * 100, cur)} has been '
            f'credited to your savings account XXXX{digits(4)} for the '
            f'quarter ended 30/11/2026 at 3.00% p.a.\n{bank["name"]}',
            f'Account summary\nAccount : XXXX{digits(4)} (Savings)\nBalance : '
            f'{fmoney(R.randint(1, 900) * 100000, cur)}\nAs on : 30/11/2026'
            f'\n\n{bank["name"]}'])
        dneg('neg_savings', bank['from_'], R.choice([
            'Your account statement', 'Savings interest credited',
            'Monthly account summary']), body)
    for i in range(9):  # loan mails
        bank = R.choice(BANKS)
        cur = 'AED' if bank['country'] == 'AE' else 'INR'
        amt = fmoney(R.randint(20, 900) * 100000, cur)
        body = R.choice([
            f'Dear Customer,\n\nYour personal loan of {amt} has been sanctioned '
            f'at 10.50% p.a. for a tenure of 36 months. Loan account '
            f'XXXX{digits(4)}. Disbursal date 05/12/2026. First EMI due on '
            f'05/01/2027.\n\n{bank["name"]}',
            f'EMI of {fmoney(R.randint(500, 9000) * 100, cur)} for loan '
            f'a/c XXXX{digits(4)} is due on 07/01/2027. Interest rate 9.25% '
            f'p.a. Outstanding principal {amt}.\n{bank["name"]}',
            f'Pre-approved loan: get {amt} at 11.99% p.a. for up to 48 '
            f'months, instant disbursal. Apply now. {bank["name"]}',
            f'Loan against your Fixed Deposit XXXX{digits(4)}: borrow up to '
            f'90% of your deposit at FD rate + 2%. Apply in the app. '
            f'{bank["name"]}'])
        dneg('neg_loan', bank['from_'], R.choice([
            'Loan sanction letter', 'EMI reminder', 'Pre-approved loan for you',
            'Overdraft against FD']), body)
    for i in range(3):  # TDS certificate on deposit interest
        bank = R.choice([b for b in BANKS if b['country'] == 'IN'])
        body = (f'Dear Customer,\n\nForm 16A for the quarter Jul-Sep 2026 is '
                f'attached. Interest paid on your deposits: '
                f'{fmoney(R.randint(1000, 90000) * 100, "INR")}. TDS deducted: '
                f'{fmoney(R.randint(100, 9000) * 100, "INR")}. Submit Form 15G/'
                f'15H to avoid TDS.\n\n{bank["name"]}')
        dneg('neg_tds', bank['from_'], 'TDS certificate (Form 16A)', body)


# ------------------------------------------------------------------ CAS

CAS_LABELS = []


def money_cas(minor):
    units, frac = divmod(minor, 100)
    return f'{group_ind(units)}.{frac:02d}'


def cas_equity_rows(n, cdsl=False):
    names = ['AURORA TEXTILES LIMITED', 'BLUEWAVE PHARMA LTD',
             'CRESTLINE AUTO COMPONENTS LTD', 'DELTA SOFTWARE LIMITED',
             'EVERGREEN FOODS LIMITED', 'FALCON POWER LTD',
             'GALAXY CEMENTS LIMITED', 'HORIZON BANK LTD']
    rows = []
    for k in range(n):
        isn = isin(f'INE{digits(3)}{R.choice("ABCDEFGHJK")}01{digits(2)}')
        qty = R.randint(5, 400)
        px = R.randint(10000, 400000)
        val = qty * px
        nm = names[k % len(names)]
        if cdsl:
            rows.append(f'{isn}  {nm}  {qty}.000  0.000  0.000  {qty}.000  '
                        f'{money_cas(px)}  {money_cas(val)}')
        else:
            rows.append(f'{isn}  {nm[:6]}  {nm}  1.00  {qty}  {money_cas(px)}  '
                        f'{money_cas(val)}')
    return rows


def cas_fund_rows(n):
    names = ['Northstar Flexi Cap Fund - Direct Growth',
             'Lotus Liquid Fund - Direct Plan Growth',
             'Pinecrest Nifty 50 Index Fund - Direct Growth',
             'Riverbend Short Duration Fund - Regular Growth',
             'Summit ELSS Tax Saver - Direct Growth']
    rows = []
    for k in range(n):
        isn = isin(f'INF{digits(3)}{R.choice("ABCDK")}01{digits(2)}')
        units = R.randint(1000, 900000) / 1000
        nav = R.randint(1000, 90000) / 100
        val = round(units * nav * 100)
        rows.append(f'{isn}  {names[k % len(names)]}  Folio {digits(8)}/{digits(2)}'
                    f'  {units:.3f}  {nav:.4f}  {money_cas(val)}')
    return rows


def corp_bond(issuer, coupon_bps, mat, face, qty, px, perpetual=False):
    isn = isin(f'INE{digits(3)}{R.choice("ABCDEFGHJK")}07{R.choice("ABCDEFGHJKLMNPQRSTUVWXYZ")}{digits(1)}')
    val = qty * px
    nm = (f'{issuer} {coupon_bps / 100:.2f}% '
          + ('PERPETUAL BOND' if perpetual else f'NCD {mat.year}'))
    lab = dict(isin=isn, security='corporateBond', units=qty, value_minor=val,
               coupon_bps=coupon_bps, face_value_minor=face)
    if perpetual:
        lab['perpetual'] = True
    else:
        lab['matures_on'] = iso(mat)
    return isn, nm, lab, val


def write_cas(i, text, label):
    fn = f'cas_{i}.txt'
    with open(os.path.join(OUT, fn), 'w', encoding='utf-8') as f:
        f.write(text + '\n')
    label['file'] = fn
    CAS_LABELS.append(label)


def gen_cas():
    # 1. NSDL, corporate bonds + G-sec (year only) + equities + MF
    sd = D(2026, 11, 30)
    eq = cas_equity_rows(4)
    mf = cas_fund_rows(3)
    holdings, lines = [], []
    for issuer, c, mat, qty, px in [
            ('SHRIRAM ALPHA FINANCE LTD', 925, D(2028, 3, 15), 50, 101250),
            ('KESTREL HOUSING FINANCE LTD', 880, D(2029, 9, 30), 20, 99875),
            ('MERIDIAN CAPITAL LTD', 1010, D(2027, 6, 18), 100, 100420)]:
        isn, nm, lab, val = corp_bond(issuer, c, mat, 100000, qty, px)
        holdings.append(lab)
        lines.append(f'{isn}  {nm}  {c / 100:.2f}  {fdate(mat, "dmy_dash_b")}  '
                     f'1,000.00  {qty}  {money_cas(px)}  {money_cas(val)}')
    g_isn = isin('IN0020230' + digits(2))
    g_qty, g_px = 300, 10215
    holdings.append(dict(isin=g_isn, security='government', units=g_qty,
                         value_minor=g_qty * g_px, coupon_bps=718,
                         face_value_minor=10000, maturity_year=2033))
    text = '\n'.join([
        'NSDL',
        'National Securities Depository Limited',
        'Consolidated Account Statement',
        'CAS ID : NX' + digits(7),
        f'Statement for the period from 01-Nov-2026 to {fdate(sd, "dmy_dash_b")}',
        '',
        'DEMO INVESTOR A',
        'FLAT 12, SAMPLE TOWERS, PUNE 411001',
        'PAN : XXXXX' + digits(4) + 'X',
        '',
        f'Summary of value of holdings as on {fdate(sd, "dmy_dash_b")}',
        'NSDL Demat Account   ' + money_cas(
            sum(h['value_minor'] for h in holdings)
            + sum(int(r.rsplit('  ', 1)[1].replace(',', '').replace('.', ''))
                  for r in eq)),
        'Mutual Fund Folios   ' + money_cas(
            sum(int(r.rsplit('  ', 1)[1].replace(',', '').replace('.', ''))
                for r in mf)),
        '',
        'NSDL Demat Account',
        'DP Name : SAMPLE BROKING LIMITED  DP ID : IN30' + digits(4)
        + '  Client ID : ' + digits(8),
        '',
        'Equities (E)',
        'ISIN  Stock Symbol  Company Name  Face Value  No. of Shares  '
        'Market Price (Rs.)  Value (Rs.)',
        *eq,
        '',
        'Corporate Bonds',
        'ISIN  Bond Name  Coupon Rate (%)  Maturity Date  Face Value (Rs.)  '
        'No. of Bonds  Market Price (Rs.)  Value (Rs.)',
        *lines,
        '',
        'Government Securities',
        'ISIN  Security Name  Face Value (Rs.)  Quantity  Market Price (Rs.)  '
        'Value (Rs.)',
        f'{g_isn}  GOI 7.18% 2033  100.00  {g_qty}  {money_cas(g_px)}  '
        f'{money_cas(g_qty * g_px)}',
        '',
        'Mutual Fund Folios (F)',
        'ISIN  Scheme Name  Folio No.  No. of Units  NAV (Rs.)  Value (Rs.)',
        *mf,
        '',
        'Notes: Market prices are as on the last trading day of the month.',
    ])
    write_cas(1, text, dict(id='cas3-1', depository='nsdl',
                            statement_date=iso(sd), holdings=holdings,
                            equities=4, funds=3))

    # 2. CDSL, NCDs + equities
    sd = D(2026, 10, 31)
    eq = cas_equity_rows(5, cdsl=True)
    holdings, lines = [], []
    for issuer, c, mat, qty, px in [
            ('ORBIT FINCORP LIMITED', 975, D(2027, 12, 20), 75, 100150),
            ('NILGIRI LEASING AND FINANCE LTD', 1050, D(2028, 5, 1), 40, 98990)]:
        isn, nm, lab, val = corp_bond(issuer, c, mat, 100000, qty, px)
        holdings.append(lab)
        lines.append(f'{isn}  {nm}  {qty}.000  0.000  0.000  {qty}.000  '
                     f'{money_cas(px)}  {money_cas(val)}  Coupon {c / 100:.2f}%'
                     f'  Maturity {fdate(mat, "dmy_slash")}  FV 1000.00')
    text = '\n'.join([
        'Central Depository Services (India) Limited',
        'CDSL Consolidated Account Statement',
        f'Statement for the period 01-10-2026 to {fdate(sd, "dmy_dash")}',
        '',
        'DEMO INVESTOR B',
        'PAN: XXXXX' + digits(4) + 'X',
        '',
        'CDSL DEMAT ACCOUNT',
        'DP Name: EXAMPLE SECURITIES LTD  BO ID: 12' + digits(14),
        '',
        'HOLDING STATEMENT AS ON ' + fdate(sd, 'dmy_dash'),
        'Equity Shares',
        'ISIN  Security Name  Current Bal  Frozen Bal  Pledge Bal  Free Bal  '
        'Market Price  Value',
        *eq,
        '',
        'Debentures',
        'ISIN  Security Name  Current Bal  Frozen Bal  Pledge Bal  Free Bal  '
        'Market Price  Value',
        *lines,
        '',
        'Portfolio value: ' + money_cas(sum(h['value_minor'] for h in holdings)),
    ])
    write_cas(2, text, dict(id='cas3-2', depository='cdsl',
                            statement_date=iso(sd), holdings=holdings,
                            equities=5, funds=0))

    # 3. NSDL, SGBs + perpetual bond + G-sec with date
    sd = D(2026, 11, 30)
    holdings = []
    s_isn = isin('IN0020210' + digits(2))
    s_qty, s_px = 24, 712050
    holdings.append(dict(isin=s_isn, security='goldBond', units=s_qty,
                         value_minor=s_qty * s_px, coupon_bps=250,
                         matures_on='2029-08-17'))
    p_isn, p_nm, p_lab, p_val = corp_bond('NORTHERN STATE BANK', 755, None,
                                          1000000, 3, 1002500, perpetual=True)
    holdings.append(p_lab)
    g_isn = isin('IN0020240' + digits(2))
    g_qty, g_px = 500, 10088
    holdings.append(dict(isin=g_isn, security='government', units=g_qty,
                         value_minor=g_qty * g_px, coupon_bps=710,
                         face_value_minor=10000, matures_on='2034-04-08'))
    text = '\n'.join([
        'NSDL Consolidated Account Statement',
        f'For the period 01-Nov-2026 to {fdate(sd, "dmy_dash_b")}',
        'DEMO INVESTOR C',
        '',
        'NSDL Demat Account',
        'DP Name : SAMPLE BANK LTD  DP ID : IN30' + digits(4)
        + '  Client ID : ' + digits(8),
        '',
        'Sovereign Gold Bonds',
        'ISIN  Security Name  Coupon Rate (%)  Maturity Date  No. of Units  '
        'Market Price (Rs.)  Value (Rs.)',
        f'{s_isn}  SGB 2021-22 SERIES V  2.50  17-Aug-2029  {s_qty}  '
        f'{money_cas(s_px)}  {money_cas(s_qty * s_px)}',
        '',
        'Corporate Bonds',
        'ISIN  Bond Name  Coupon Rate (%)  Maturity Date  Face Value (Rs.)  '
        'No. of Bonds  Market Price (Rs.)  Value (Rs.)',
        f'{p_isn}  {p_nm}  7.55  Perpetual  10,000.00  3  '
        f'{money_cas(1002500)}  {money_cas(p_val)}',
        '',
        'Government Securities',
        'ISIN  Security Name  Coupon Rate (%)  Maturity Date  Face Value (Rs.)  '
        'Quantity  Market Price (Rs.)  Value (Rs.)',
        f'{g_isn}  7.10% GS 2034  7.10  08-Apr-2034  100.00  {g_qty}  '
        f'{money_cas(g_px)}  {money_cas(g_qty * g_px)}',
        '',
        f'Total value as on {fdate(sd, "dmy_dash_b")} : '
        + money_cas(sum(h['value_minor'] for h in holdings)),
    ])
    write_cas(3, text, dict(id='cas3-3', depository='nsdl',
                            statement_date=iso(sd), holdings=holdings,
                            equities=0, funds=0))

    # 4. CDSL MF-only
    sd = D(2026, 11, 30)
    mf = cas_fund_rows(5)
    text = '\n'.join([
        'CDSL Consolidated Account Statement',
        f'Statement period: 01-11-2026 to {fdate(sd, "dmy_dash")}',
        'DEMO INVESTOR D',
        '',
        'You do not hold a demat account with any depository participant.',
        '',
        'Mutual Fund Units Held',
        'ISIN  Scheme Name  Folio  Closing Units  NAV  Value (Rs.)',
        *mf,
        '',
        'Total mutual fund value as on ' + fdate(sd, 'dmy_dash') + ' : '
        + money_cas(sum(int(r.rsplit('  ', 1)[1].replace(',', '').replace('.', ''))
                        for r in mf)),
    ])
    write_cas(4, text, dict(id='cas3-4', depository='cdsl',
                            statement_date=iso(sd), holdings=[], equities=0,
                            funds=5))

    # 5. CDSL equities-only
    sd = D(2026, 9, 30)
    eq = cas_equity_rows(6, cdsl=True)
    text = '\n'.join([
        'Central Depository Services (India) Limited',
        'Consolidated Account Statement (CAS)',
        f'For the period 01-09-2026 to {fdate(sd, "dmy_dash")}',
        'DEMO INVESTOR E',
        '',
        'CDSL DEMAT ACCOUNT',
        'BO ID: 13' + digits(14),
        'HOLDING STATEMENT AS ON ' + fdate(sd, 'dmy_dash'),
        'Equity Shares',
        'ISIN  Security Name  Current Bal  Frozen Bal  Pledge Bal  Free Bal  '
        'Market Price  Value',
        *eq,
        '',
        'No transactions during the period.',
    ])
    write_cas(5, text, dict(id='cas3-5', depository='cdsl',
                            statement_date=iso(sd), holdings=[], equities=6,
                            funds=0))

    # 6. NSDL, high face value bonds + equities + MF
    sd = D(2026, 12, 15)
    eq = cas_equity_rows(2)
    mf = cas_fund_rows(2)
    holdings, lines = [], []
    for issuer, c, mat, qty, px in [
            ('INDIGO RAILWAY FINANCE CORPORATION LTD', 745, D(2031, 11, 12), 2,
             10218000),
            ('SAFFRON POWER GRID LTD', 790, D(2030, 2, 28), 5, 10045000)]:
        isn, nm, lab, val = corp_bond(issuer, c, mat, 10000000, qty, px)
        holdings.append(lab)
        lines.append(f'{isn}  {nm}  {c / 100:.2f}  {fdate(mat, "dmy_dash_b")}  '
                     f'1,00,000.00  {qty}  {money_cas(px)}  {money_cas(val)}')
    text = '\n'.join([
        'NSDL',
        'Consolidated Account Statement',
        f'Statement for the period from 16-Nov-2026 to {fdate(sd, "dmy_dash_b")}',
        'DEMO INVESTOR F',
        '',
        'NSDL Demat Account',
        'DP Name : DEMO CAPITAL LTD  DP ID : IN30' + digits(4)
        + '  Client ID : ' + digits(8),
        'Equities (E)',
        'ISIN  Stock Symbol  Company Name  Face Value  No. of Shares  '
        'Market Price (Rs.)  Value (Rs.)',
        *eq,
        '',
        'Corporate Bonds',
        'ISIN  Bond Name  Coupon Rate (%)  Maturity Date  Face Value (Rs.)  '
        'No. of Bonds  Market Price (Rs.)  Value (Rs.)',
        *lines,
        '',
        'Mutual Fund Folios (F)',
        'ISIN  Scheme Name  Folio No.  No. of Units  NAV (Rs.)  Value (Rs.)',
        *mf,
    ])
    write_cas(6, text, dict(id='cas3-6', depository='nsdl',
                            statement_date=iso(sd), holdings=holdings,
                            equities=2, funds=2))


# ------------------------------------------------------------------ main


def main():
    os.makedirs(OUT, exist_ok=True)
    gen_insurance_positives()
    gen_insurance_negatives()
    gen_deposits()
    gen_deposit_negatives()
    gen_cas()
    meta = dict(generator='tool/gen_fresh_heldout_3.py', seed=SEED,
                frozen='2026-12-23')
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(meta, cases=INS_CASES), f, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(meta, cases=DEP_CASES), f, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(meta, samples=CAS_LABELS), f, ensure_ascii=False,
                  indent=1)
    pos_i = sum(1 for c in INS_CASES if c['expect'])
    pos_d = sum(1 for c in DEP_CASES if c['expect'])
    print(f'insurance {pos_i} positives, {len(INS_CASES) - pos_i} negatives; '
          f'deposit {pos_d} positives, {len(DEP_CASES) - pos_d} negatives; '
          f'cas {len(CAS_LABELS)}')


if __name__ == '__main__':
    main()
