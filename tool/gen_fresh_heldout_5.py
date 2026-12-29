#!/usr/bin/env python3
"""Fifth fresh held-out corpus for the wealth/insurance mail readers.

Writes test/fixtures/fresh_heldout_5/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}. Written from scratch (own wording, layouts and
seed) without reading the readers, their tests, earlier held-out fixtures or
earlier held-out generators. Every person, policy, account, ISIN and amount is
made up. Labels only carry what each mail's own words print.

Run from the repo root:  python3 tool/gen_fresh_heldout_5.py
"""

import datetime as dt
import json
import os
import random

SEED = 50_261_223
rng = random.Random(SEED)
OUT = 'test/fixtures/fresh_heldout_5'
D = dt.date

# Label fixes after the first measurement (labels only, mail text unchanged).
# id -> {field: new value or None to drop}
LABEL_FIXES = {
    # Subject-only policy issuance mails print a bare amount ("Policy issued |
    # Policy ... | Rs.59,399.03") without saying whether it is the premium or
    # the sum insured, so premium and currency must not be labelled.
    'ins5-008': {'premium_minor': None, 'currency': None},
    'ins5-022': {'premium_minor': None, 'currency': None},
    'ins5-083': {'premium_minor': None, 'currency': None},
}

# --------------------------------------------------------------------------
# Formatting helpers
# --------------------------------------------------------------------------


def group_in(n):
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


INR_STYLES = ['rs_slash', 'inr_dot', 'rupee', 'rs_plain', 'inr_space',
              'rs_western', 'rs_dot', 'rupee_entity_free']


def inr(minor, style=None):
    style = style or rng.choice(INR_STYLES)
    r, p = divmod(minor, 100)
    dec2 = f'.{p:02d}'
    if style == 'rs_slash':
        if p:
            return f'Rs. {group_in(r)}{dec2}'
        return rng.choice([f'Rs. {group_in(r)}/-', f'Rs.{group_in(r)}/-',
                           f'Rs {group_in(r)}/-'])
    if style == 'inr_dot':
        return f'INR. {group_in(r)}{dec2}'
    if style == 'rupee':
        return f'\u20b9 {group_in(r)}{dec2 if p else ""}'
    if style == 'rupee_entity_free':
        return f'\u20b9{group_in(r)}{dec2}'
    if style == 'rs_plain':
        return f'Rs {r}{dec2}'
    if style == 'inr_space':
        return f'INR {group_in(r)}{dec2}'
    if style == 'rs_western':
        return f'Rs.{r:,}{dec2}'
    return f'Rs.{group_in(r)}{dec2}'


def lakh_words(minor):
    r = minor // 100
    if r % 10_000_000 == 0:
        c = r // 10_000_000
        return f'Rs. {c} Crore'
    l = r // 100_000
    return rng.choice([f'Rs. {l} Lakh', f'Rs. {l} Lakhs', f'INR {l} lakh',
                       f'\u20b9{l} Lakh'])


def aed(minor, style=None):
    style = style or rng.choice(['aed', 'aed_tight', 'aed_after', 'dhs',
                                 'aed_plain'])
    r, p = divmod(minor, 100)
    if style == 'aed':
        return f'AED {r:,}.{p:02d}'
    if style == 'aed_tight':
        return f'AED{r:,}.{p:02d}'
    if style == 'aed_after':
        return f'{r:,}.{p:02d} AED'
    if style == 'dhs':
        return f'Dhs. {r:,}.{p:02d}'
    return f'AED {r}.{p:02d}'


def usd(minor):
    r, p = divmod(minor, 100)
    return rng.choice([f'USD {r:,}.{p:02d}', f'US$ {r:,}.{p:02d}',
                       f'USD{r:,}.{p:02d}'])


def money(minor, cur, style=None):
    if cur == 'INR':
        return inr(minor, style)
    if cur == 'AED':
        return aed(minor, style)
    return usd(minor)


MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']
WDAY = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
        'Sunday']


def ordsfx(n):
    if 11 <= n % 100 <= 13:
        return 'th'
    return {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


DATE_STYLES = ['dmon', 'ord', 'apos', 'slash', 'long', 'iso', 'dot',
               'weekday', 'upper', 'mdy', 'dmy_sp', 'dash_num']


def fdate(d, style=None):
    style = style or rng.choice(DATE_STYLES)
    if style in ('slash', 'dot', 'dash_num') and d.day <= 12:
        style = 'dmon'  # keep numeric dates unambiguous
    m3, mf = MON[d.month - 1], MONTH[d.month - 1]
    if style == 'dmon':
        return f'{d.day:02d}-{m3}-{d.year}'
    if style == 'ord':
        return f'{m3} {d.day}{ordsfx(d.day)}, {d.year}'
    if style == 'apos':
        return f"{d.day:02d} {m3}'{d.year % 100:02d}"
    if style == 'slash':
        return f'{d.day:02d}/{d.month:02d}/{d.year}'
    if style == 'long':
        return f'{d.day} {mf} {d.year}'
    if style == 'iso':
        return d.isoformat()
    if style == 'dot':
        return f'{d.day:02d}.{d.month:02d}.{d.year}'
    if style == 'weekday':
        return f'{WDAY[d.weekday()]}, {d.day:02d} {mf} {d.year}'
    if style == 'upper':
        return f'{d.day:02d}-{m3.upper()}-{d.year}'
    if style == 'mdy':
        return f'{mf} {d.day}, {d.year}'
    if style == 'dash_num':
        return f'{d.day:02d}-{d.month:02d}-{d.year}'
    return f'{d.day:02d} {m3} {d.year}'


def iso(d):
    return d.isoformat() if d else None


def rdate(a, b):
    return a + dt.timedelta(days=rng.randint(0, (b - a).days))


def add_years(d, n):
    try:
        return d.replace(year=d.year + n)
    except ValueError:
        return d.replace(year=d.year + n, day=28)


def add_months(d, n):
    m = d.month - 1 + n
    y = d.year + m // 12
    m = m % 12 + 1
    day = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31,
                      30, 31, 30, 31][m - 1])
    return D(y, m, day)


def recv(d, hour=None):
    h = hour if hour is not None else rng.randint(6, 22)
    return f'{d.isoformat()}T{h:02d}:{rng.randint(0, 59):02d}:00+04:00'


def digits(n):
    return ''.join(rng.choice('0123456789') for _ in range(n))


def last4_digits():
    while True:
        s = digits(4)
        if s[0] != '0':
            return s


# --------------------------------------------------------------------------
# People (all fake)
# --------------------------------------------------------------------------

IN_FIRST = ['Rohan', 'Ananya', 'Vikram', 'Meera', 'Siddharth', 'Kavya', 'Arjun',
            'Priyanka', 'Nikhil', 'Deepa', 'Rahul', 'Shreya', 'Karthik',
            'Lakshmi', 'Aditya', 'Neha', 'Varun', 'Divya', 'Manoj', 'Sneha',
            'Harish', 'Anjali', 'Gautam', 'Revathi', 'Sanjay', 'Pooja']
IN_LAST = ['Kulkarni', 'Nair', 'Iyer', 'Sharma', 'Menon', 'Reddy', 'Pillai',
           'Joshi', 'Banerjee', 'Gupta', 'Rao', 'Desai', 'Varghese', 'Shetty',
           'Chatterjee', 'Krishnan', 'Bhat', 'Mehta', 'Kurian', 'Agarwal']
AE_FIRST = ['Omar', 'Layla', 'Yousef', 'Mariam', 'Khalid', 'Noura', 'Sami',
            'Hessa', 'Tariq', 'Rania', 'James', 'Sofia', 'Daniel', 'Aisha',
            'Faisal', 'Grace']
AE_LAST = ['Al Mansoori', 'Haddad', 'Al Hashimi', 'Khoury', 'Al Nuaimi',
           'Saleh', 'Fernandes', 'Al Zaabi', "D'Souza", 'Thompson', 'Rahman',
           'Al Qasimi', 'Mathew', 'Okafor']


def person(region):
    if region == 'IN' or rng.random() < 0.45:
        return f'{rng.choice(IN_FIRST)} {rng.choice(IN_LAST)}'
    return f'{rng.choice(AE_FIRST)} {rng.choice(AE_LAST)}'


def user_mail(name):
    a, b = name.lower().replace("'", '').split(' ', 1)
    b = b.replace(' ', '')
    return rng.choice([f'{a}.{b}{rng.randint(1, 99)}@example.com',
                       f'{a[0]}{b}@example.net', f'{a}{b[:3]}@example.org'])


# --------------------------------------------------------------------------
# Footers with numbers and dates that are not the mail's facts
# --------------------------------------------------------------------------


def footer_in(brand, kind='insurance'):
    reg = rng.randint(101, 199)
    cin = f'U{rng.randint(65000, 67200)}MH{rng.randint(1999, 2012)}PLC{digits(6)}'
    tf = rng.choice([f'1800-{digits(3)}-{digits(4)}',
                     f'1800 {digits(3)} {digits(4)}',
                     f'1860 {digits(3)} {digits(4)}'])
    offer_end = fdate(D(2027, rng.choice([1, 2, 3]), rng.randint(14, 28)))
    pieces = [
        f'For any assistance call our 24x7 toll free number {tf} or write to us.',
        f'{brand} | IRDAI Registration No. {reg} | CIN: {cin}',
        'Insurance is the subject matter of solicitation. For more details on '
        'risk factors, terms and conditions, please read the sales brochure '
        'carefully before concluding a sale.',
        'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS / FRAUDULENT OFFERS. '
        'IRDAI is not involved in activities like selling insurance policies, '
        'announcing bonus or investment of premiums. Public receiving such '
        'phone calls are requested to lodge a police complaint.',
        rng.choice([
            f'Super Top-up: cover of Rs. 1 Crore starting at Rs. {rng.randint(15, 29)}/day*. Offer valid till {offer_end}.',
            f'Save tax up to Rs. 75,000/- u/s 80D on health premiums*. Last date for FY 2026-27 investments: 31-Mar-2027.',
            f'Refer a friend and earn Amazon vouchers worth Rs. {rng.choice([500, 1000, 1500])}/-. T&C apply. Valid till {offer_end}.',
            f'Download our app: 4.6 rating, 1 Crore+ downloads. Policy servicing in {rng.randint(2, 5)} minutes.',
        ]),
        f'UIN: {rng.randint(101, 159)}N{rng.randint(100, 199)}V0{rng.randint(1, 4)} | '
        f'Regd. Office: {rng.randint(1, 99)}, {rng.choice(["Andheri East", "Lower Parel", "Nungambakkam", "Koramangala", "Bandra Kurla Complex"])}, '
        f'{rng.choice(["Mumbai 400069", "Mumbai 400013", "Chennai 600034", "Bengaluru 560095", "Mumbai 400051"])}.',
        f'\u00a9 2026 {brand}. All rights reserved.',
    ]
    k = rng.randint(3, len(pieces))
    return '\n'.join(pieces[:2] + rng.sample(pieces[2:], k - 2))


def footer_ae(brand):
    ph = rng.choice([f'800 {digits(4)}', f'+971 4 {digits(3)} {digits(4)}',
                     f'800-{digits(5)}', f'600 {digits(2)} {digits(4)}'])
    offer_end = fdate(D(2027, rng.choice([1, 2]), rng.randint(15, 28)))
    pieces = [
        f'Call us 24/7 on {ph} or WhatsApp +971 5{digits(1)} {digits(3)} {digits(4)}.',
        f'{brand} is licensed by the Central Bank of the UAE, registration no. {rng.randint(2, 95)}. '
        f'P.O. Box {rng.randint(1000, 99999)}, {rng.choice(["Dubai", "Abu Dhabi", "Sharjah"])}, United Arab Emirates.',
        f'Commercial Registration {digits(6)} | Paid up capital AED {rng.choice([100, 250, 462, 500])},000,000.',
        rng.choice([
            f'Renew online before {offer_end} and get {rng.choice([10, 15, 20])}% off home contents cover.',
            f'Earn up to {rng.choice([2, 3, 5])},000 Smiles points on new travel policies. Offer ends {offer_end}.',
            'Get a free car wash voucher worth AED 50 with every motor renewal through the app.',
        ]),
        'This e-mail and any attachments are confidential and intended solely '
        'for the addressee. If you have received it in error please notify the '
        'sender and delete it. E-mail transmission cannot be guaranteed to be secure.',
        '\u0647\u0630\u0647 \u0631\u0633\u0627\u0644\u0629 \u0622\u0644\u064a\u0629\u060c \u064a\u0631\u062c\u0649 \u0639\u062f\u0645 \u0627\u0644\u0631\u062f.',
    ]
    k = rng.randint(3, len(pieces))
    return '\n'.join(pieces[:1] + rng.sample(pieces[1:], k - 1))


# --------------------------------------------------------------------------
# Insurers
# --------------------------------------------------------------------------

# name, aliases, region, domain, kinds offered, policy number style
INSURERS = [
    ('Star Health and Allied Insurance Co. Ltd.', ['star health'], 'IN', 'starhealth.in', ['health'], 'star'),
    ('Niva Bupa Health Insurance', ['niva bupa', 'niva'], 'IN', 'nivabupa.com', ['health'], 'num'),
    ('Care Health Insurance Ltd', ['care health'], 'IN', 'careinsurance.com', ['health'], 'num'),
    ('HDFC ERGO General Insurance', ['hdfc ergo'], 'IN', 'hdfcergo.com', ['health', 'motor', 'home'], 'dash'),
    ('ICICI Lombard General Insurance', ['icici lombard'], 'IN', 'icicilombard.com', ['health', 'motor', 'travel', 'home'], 'slash'),
    ('Aditya Birla Health Insurance', ['aditya birla health', 'aditya birla'], 'IN', 'adityabirlacapital.com', ['health'], 'num'),
    ('Bajaj Allianz General Insurance', ['bajaj allianz', 'bajaj general'], 'IN', 'bajajallianz.co.in', ['health', 'motor', 'travel'], 'dash'),
    ('Go Digit General Insurance', ['digit', 'go digit'], 'IN', 'godigit.com', ['motor', 'health'], 'alnum'),
    ('ACKO General Insurance', ['acko'], 'IN', 'acko.com', ['motor'], 'alnum'),
    ('The New India Assurance Co. Ltd.', ['new india assurance', 'new india'], 'IN', 'newindia.co.in', ['health', 'motor'], 'slash'),
    ('Tata AIG General Insurance', ['tata aig'], 'IN', 'tataaig.com', ['travel', 'motor', 'home'], 'num'),
    ('Life Insurance Corporation of India', ['life insurance corporation', 'lic'], 'IN', 'licindia.in', ['life_savings', 'life_term'], 'lic'),
    ('HDFC Life Insurance', ['hdfc life'], 'IN', 'hdfclife.com', ['life_term', 'life_savings'], 'num'),
    ('ICICI Prudential Life Insurance', ['icici prudential', 'icici pru'], 'IN', 'iciciprulife.com', ['life_term', 'life_savings'], 'num'),
    ('SBI Life Insurance', ['sbi life'], 'IN', 'sbilife.co.in', ['life_term', 'life_savings'], 'num'),
    ('Axis Max Life Insurance', ['axis max life', 'max life'], 'IN', 'axismaxlife.com', ['life_term', 'life_savings'], 'num'),
    ('Tata AIA Life Insurance', ['tata aia'], 'IN', 'tataaia.com', ['life_term', 'life_savings'], 'alnum'),
    ('Kotak Mahindra Life Insurance', ['kotak life', 'kotak mahindra life', 'kotak'], 'IN', 'kotaklife.com', ['life_term', 'life_savings'], 'num'),
    ('Daman', ['daman', 'national health insurance'], 'AE', 'damanhealth.ae', ['health'], 'ae_card'),
    ('GIG Gulf', ['gig gulf', 'gig'], 'AE', 'gig-gulf.com', ['motor', 'home', 'health'], 'ae'),
    ('Sukoon Insurance', ['sukoon'], 'AE', 'sukoon.com', ['motor', 'home', 'health', 'travel'], 'ae'),
    ('Orient Insurance', ['orient insurance', 'orient'], 'AE', 'orientinsurance.ae', ['motor', 'home', 'travel'], 'ae'),
    ('ADNIC', ['adnic', 'abu dhabi national insurance'], 'AE', 'adnic.ae', ['motor', 'health'], 'ae'),
    ('Salama Islamic Arab Insurance', ['salama'], 'AE', 'salama.ae', ['motor'], 'ae'),
    ('MetLife Gulf', ['metlife'], 'AE', 'metlife.ae', ['life_term'], 'num'),
    ('Zurich International Life', ['zurich'], 'AE', 'zurich.ae', ['life_savings'], 'alnum'),
    ('Dubai Insurance', ['dubai insurance'], 'AE', 'dubins.ae', ['health'], 'ae_card'),
    ('Takaful Emarat', ['takaful emarat'], 'AE', 'takafulemarat.com', ['health', 'life_term'], 'ae'),
    ('Cigna Insurance Middle East', ['cigna'], 'AE', 'cigna.ae', ['health'], 'ae_card'),
]


def ins_by(region=None, pk=None):
    pool = [i for i in INSURERS if (region is None or i[2] == region)
            and (pk is None or pk in i[4])]
    return rng.choice(pool)


def policy_no(style):
    """Returns (printed policy number, last4)."""
    l4 = last4_digits()
    if style == 'star':
        s = f'P/{rng.randint(100000, 299999)}/01/{rng.choice([2025, 2026, 2027])}/00{rng.randint(1, 9)}{l4}'
    elif style == 'num':
        s = digits(rng.choice([4, 5, 6])) + l4
        if s[0] == '0':
            s = '1' + s[1:]
    elif style == 'dash':
        s = f'{digits(4)}-{digits(4)}-{digits(4)}-{l4}'
        s = s.replace('0000', '1000')
    elif style == 'slash':
        s = f'{rng.randint(3001, 4999)}/{digits(6)}/{rng.choice(["01", "02", "11"])}/{l4}'
    elif style == 'alnum':
        s = rng.choice(['U', 'C', 'D', 'Z', 'T']) + rng.choice('ABCDEFGHJK') + digits(4) + l4
    elif style == 'lic':
        s = f'{rng.randint(1, 9)}{digits(4)}{l4}'
    elif style == 'ae_card':
        s = f'{rng.choice(["DXB", "AUH", "IND"])}-{digits(2)}-{digits(3)}{l4}'
    else:  # ae
        s = f'{rng.choice(["P", "MO", "HC", "TR", "HM"])}/{rng.randint(10, 99)}/{rng.choice([2026, 2027])}/{digits(2)}{l4}'
    return s, l4


def mask(pno, l4):
    return rng.choice(['XXXXXX' + l4, '******' + l4, 'xxxx' + l4,
                       pno[:2] + 'XXXX' + l4])


PRODUCTS = {
    'health': [('Family Health Shield Gold', 'Health Insurance'),
               ('Comprehensive Health Plus', 'Health Insurance'),
               ('Optima Care Floater', 'Health Insurance Policy'),
               ('Medi Secure Individual', 'Mediclaim'),
               ('Enhanced Medical Plan', 'Health Insurance'),
               ('Essential Benefits Plan', 'Medical Insurance')],
    'motor': [('Private Car Package Policy', 'Motor Insurance'),
              ('Comprehensive Motor Cover', 'Motor Insurance'),
              ('Car Secure Plus', 'Car Insurance'),
              ('Two Wheeler Package Policy', 'Bike Insurance')],
    'travel': [('Annual Multi Trip Explorer', 'Travel Insurance'),
               ('Overseas Travel Guard', 'Travel Insurance'),
               ('Schengen Travel Plan', 'Travel Insurance')],
    'home': [('Home Contents Plus', 'Home Insurance'),
             ('Householder Comprehensive', 'Home Insurance'),
             ('Bharat Griha Raksha', 'Home Insurance')],
    'life_term': [('iSecure Term Plus', 'Term Insurance'),
                  ('Smart Protect Term Plan', 'Term Plan'),
                  ('Saral Jeevan Bima', 'Term Insurance Plan'),
                  ('Life Protect Level Term', 'Term Life')],
    'life_savings': [('Assured Wealth Saver', 'Savings Plan'),
                     ('Guaranteed Income Advantage', 'Guaranteed Savings Plan'),
                     ('New Endowment Plan', 'Endowment Plan'),
                     ('Fortune Builder ULIP', 'Unit Linked Insurance Plan'),
                     ('Money Back Plus', 'Money Back Plan')],
}

OPAQUE_PRODUCTS = {
    'health': ['Activ One Max', 'Reassure 3.0', 'Optima Restore', 'Elevate', 'Premier Gold'],
    'motor': ['Drive Smart', 'Auto Secure Gold', 'Roadside Elite'],
    'travel': ['Globe Trotter', 'Explore Plus'],
    'home': ['Griha Suvidha', 'Nest Secure'],
    'life_term': ['iProtect Elite', 'Raksha Supreme', 'Jeevan Amar'],
    'life_savings': ['Jeevan Utsav', 'Sanchay Max', 'Signature Elite', 'Vitality Plus'],
}


def product(pk, explicit=True):
    if not explicit:
        return rng.choice(OPAQUE_PRODUCTS[pk])
    name, kw = rng.choice(PRODUCTS[pk])
    if kw.split()[0].lower() in name.lower():
        return name
    return rng.choice([f'{name} ({kw})', f'{name} - {kw}', f'{kw} - {name}', f'{name} {kw}'])


def pk_word(pk):
    return {'health': 'health insurance', 'motor': 'motor insurance',
            'travel': 'travel insurance', 'home': 'home insurance',
            'life_term': 'term insurance', 'life_savings': 'savings plan'}[pk]


# --------------------------------------------------------------------------
# Body renderers. An item is (key, label, value). key names a labelled fact
# or is None for a decoy line (receipt numbers, card digits, claim numbers,
# admission dates, grace dates ...).
# --------------------------------------------------------------------------

SEP_STYLES = [' : ', ': ', '\t: ', ' - ', ' :- ', '  ']


def render_kv(items, upper=False):
    sep = rng.choice(SEP_STYLES[:5])
    pad = rng.random() < 0.5
    w = max(len(l) for _, l, _ in items) + 1
    out = []
    for _, l, v in items:
        lab = l.upper() if upper else l
        out.append(f'{lab.ljust(w) if pad else lab}{sep}{v}')
    return '\n'.join(out)


def render_bullets(items):
    b = rng.choice(['\u2022 ', '- ', '* ', '> '])
    return '\n'.join(f'{b}{l}: {v}' for _, l, v in items)


def render_pdf(items, title):
    """PDF-to-text extract: labels broken over lines, wide gaps, page marks."""
    out = [f'Page 1 of {rng.randint(2, 4)}', '', ' ' * rng.randint(10, 24) + title.upper(), '']
    for i, (_, l, v) in enumerate(items):
        words = l.split()
        r = rng.random()
        if len(words) >= 2 and r < 0.35:
            cut = rng.randint(1, len(words) - 1)
            out.append(' '.join(words[:cut]) + ' ' * rng.randint(6, 14) + ': ' + v)
            out.append(' '.join(words[cut:]))
        elif len(words) >= 2 and r < 0.55:
            out.append(' '.join(words[:1]))
            out.append(' '.join(words[1:]) + ' ' * rng.randint(4, 12) + v)
        elif r < 0.7:
            out.append(l)
            out.append(' ' * rng.randint(20, 30) + v)
        else:
            out.append(l + ' ' * rng.randint(3, 18) + v)
        if i == len(items) // 2 and rng.random() < 0.5:
            out += ['', 'This is a computer generated document and does not require signature.',
                    f'Page 2 of {rng.randint(2, 4)}', '']
    return '\n'.join(out)


def esc(s):
    return (s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
            .replace('\u20b9', '&#8377;'))


def html_wrap(brand, greeting, intro_html, table_html, outro, footer, colour=None):
    colour = colour or rng.choice(['#0b5394', '#c8102e', '#00704a', '#5b2c83',
                                   '#004c97', '#e35205', '#1a1a1a'])
    foot = '<br>'.join(esc(x) for x in footer.split('\n')) if footer else ''
    return (
        '<!DOCTYPE html><html><head><meta charset="utf-8"><style>td{font-family:Arial,Helvetica,sans-serif}</style></head>'
        '<body style="margin:0;padding:0;background-color:#eef1f5">'
        '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#eef1f5">'
        '<tr><td align="center" style="padding:20px 0">'
        '<table role="presentation" width="620" cellpadding="0" cellspacing="0" border="0" style="background:#ffffff;border-radius:6px">'
        f'<tr><td style="background-color:{colour};padding:18px 28px;color:#ffffff;font-size:20px;font-weight:bold">{esc(brand)}</td></tr>'
        f'<tr><td style="padding:26px 28px 8px 28px;font-size:14px;line-height:21px;color:#333333">{esc(greeting)}<br><br>{intro_html}</td></tr>'
        f'<tr><td style="padding:8px 28px">{table_html}</td></tr>'
        f'<tr><td style="padding:12px 28px 24px 28px;font-size:14px;color:#333333">{esc(outro)}</td></tr>'
        f'<tr><td style="padding:16px 28px;background:#f6f7f9;font-size:11px;line-height:16px;color:#888888">{foot}</td></tr>'
        '</table></td></tr></table></body></html>'
    )


def html_kv_table(items):
    rows = []
    for _, l, v in items:
        lab = esc(l)
        if rng.random() < 0.3:
            lab = f'<span style="font-weight:600;color:#555">{lab}</span>'
        val = esc(v)
        if rng.random() < 0.25:
            val = f'<b>{val}</b>'
        rows.append(
            '<tr><td style="padding:8px 10px;border:1px solid #e1e4e8;background:#f8f9fb;width:45%">'
            f'{lab}</td><td style="padding:8px 10px;border:1px solid #e1e4e8">{val}</td></tr>')
    inner = ('<table width="100%" cellpadding="0" cellspacing="0" style="border-collapse:collapse;font-size:13px">'
             + ''.join(rows) + '</table>')
    if rng.random() < 0.5:  # extra nesting, as mail builders do
        inner = f'<table width="100%"><tr><td><div style="border:1px solid #ccc;padding:4px">{inner}</div></td></tr></table>'
    return inner


def html_header_table(items):
    head = ''.join(f'<th style="background:#1f3b63;color:#fff;padding:6px 8px;font-size:12px;text-align:left">{esc(l)}</th>'
                   for _, l, _ in items)
    vals = ''.join(f'<td style="padding:6px 8px;border-bottom:1px solid #ddd;font-size:12px">{esc(v)}</td>'
                   for _, _, v in items)
    return ('<table cellpadding="0" cellspacing="0" width="100%" style="border-collapse:collapse">'
            f'<thead><tr>{head}</tr></thead><tbody><tr>{vals}</tr></tbody></table>')


def text_header_table(items):
    widths = [max(len(l), len(v)) + 2 for _, l, v in items]
    head = '|'.join(l.ljust(w) for (_, l, _), w in zip(items, widths))
    line = '+'.join('-' * w for w in widths)
    vals = '|'.join(v.ljust(w) for (_, _, v), w in zip(items, widths))
    return f'{head}\n{line}\n{vals}'


def forward_wrap(body, from_hdr, subject, sent, to_addr):
    if rng.random() < 0.5:
        hdr = (f'Sent from my iPhone\n\nBegin forwarded message:\n\n'
               f'From: {from_hdr}\nDate: {sent}\nSubject: {subject}\nTo: {to_addr}\n\n')
        return hdr + body
    hdr = (f'\n\n---------- Forwarded message ---------\nFrom: {from_hdr}\n'
           f'Date: {sent}\nSubject: {subject}\nTo: <{to_addr}>\n\n\n')
    note = rng.choice(['', 'Pls add this to Pulse', 'FYI', 'for records',
                       'see below', 'Keep this one'])
    tail = rng.choice(['', '\n\nSent from my Galaxy', '\n\nGet Outlook for Android'])
    return note + hdr + body + tail


def quote(body):
    return '\n'.join('> ' + l if l else '>' for l in body.split('\n'))


# --------------------------------------------------------------------------
# Assembling one mail from a spec
# --------------------------------------------------------------------------

AR_DIGITS = str.maketrans('0123456789', '\u0660\u0661\u0662\u0663\u0664\u0665\u0666\u0667\u0668\u0669')


class Spec:
    """Everything needed to render one mail in any style."""

    def __init__(self, **kw):
        self.subjects = []
        self.intro = ''
        self.outro = ''
        self.items = []
        self.prose = None        # fn(vals) -> (text, used keys)
        self.hindi = None        # fn(vals) -> text
        self.arabic = None       # fn(vals) -> text
        self.oneliner = None     # fn(vals) -> (text, keys)
        self.subject_only = None  # fn(vals) -> (subject, keys)
        self.title = 'Notice'
        self.extra_tags = []
        self.__dict__.update(kw)


def assemble(sp, style):
    """Returns (from, subject, body, printed keys, style tags)."""
    vals = {k: v for k, _, v in sp.items if k}
    brand, name = sp.brand, sp.name
    greet = rng.choice([f'Dear {name},', f'Dear Mr./Ms. {name.split()[-1]},',
                        f'Hello {name.split()[0]},', 'Dear Customer,',
                        f'Dear {name.upper()},', 'Dear Valued Customer,',
                        f'Hi {name.split()[0]}'])
    sign = rng.choice([f'Warm regards,\n{brand}', f'Regards,\nTeam {brand}',
                       f'Sincerely,\nCustomer Service\n{brand}',
                       f'Thank you for choosing {brand}' + ('' if brand.endswith('.') else '.'), f'{brand}'])
    footer = sp.footer if rng.random() < 0.8 else ''
    subject = rng.choice(sp.subjects)
    from_hdr = sp.from_hdr
    keys = {k for k, _, _ in sp.items if k}
    tags = [style]

    def text_body(core):
        parts = [greet, '', sp.intro, '', core, '', sp.outro, '', sign]
        if footer:
            parts += ['', '-' * rng.randint(20, 60), footer]
        return '\n'.join(parts)

    if style == 'text_kv':
        body = text_body(render_kv(sp.items, upper=rng.random() < 0.25))
    elif style == 'bullets':
        body = text_body(render_bullets(sp.items))
    elif style == 'text_header':
        head = sp.items[:min(len(sp.items), rng.randint(3, 5))]
        rest = sp.items[len(head):]
        core = text_header_table(head) + ('\n\n' + render_kv(rest) if rest else '')
        body = text_body(core)
    elif style == 'pdf':
        pdf = render_pdf(sp.items, sp.title)
        body = '\n'.join([rng.choice(['Please find below the details.', 'Attachment text follows.', sp.intro]),
                          '', pdf, '', sign] + (['', footer] if footer else []))
    elif style in ('html_kv', 'html_header'):
        if style == 'html_header':
            head = sp.items[:min(len(sp.items), rng.randint(3, 5))]
            rest = sp.items[len(head):]
            table = html_header_table(head) + ('<br>' + html_kv_table(rest) if rest else '')
        else:
            table = html_kv_table(sp.items)
        body = html_wrap(brand, greet, esc(sp.intro), table, sp.outro + ' ' + sign.replace('\n', ' '), footer)
    elif style == 'prose':
        text, used = sp.prose(vals)
        rest = [it for it in sp.items if it[0] not in used and (it[0] or rng.random() < 0.5)]
        core = text + ('\n\n' + rng.choice(['Details:', 'Summary', 'For your reference:', '']) + '\n' + render_kv(rest) if rest else '')
        keys = used | {k for k, _, _ in rest if k}
        body = text_body(core)
    elif style == 'hindi_mix':
        h = sp.hindi(vals)
        body = text_body(h + '\n\n' + rng.choice(['English:', 'Details / \u0935\u093f\u0935\u0930\u0923', '']) + '\n' + render_kv(sp.items))
        tags.append('hindi_first')
    elif style == 'arabic_mix':
        a = sp.arabic(vals)
        if rng.random() < 0.35:
            a = a.translate(AR_DIGITS)
            tags.append('arabic_digits')
        body = a + '\n\n' + text_body(render_kv(sp.items))
        tags.append('arabic_first')
    elif style == 'subject_only':
        subject, keys = sp.subject_only(vals)
        body = '\n'.join([rng.choice(['Dear Customer,', greet]), '',
                          rng.choice(['Please find the details in the subject line and the attached document.',
                                      'This is an automated notification. Please do not reply to this e-mail.',
                                      'Kindly refer to the attachment for complete details.',
                                      'Thank you for being with us.']),
                          '', sign] + (['', footer] if footer else []))
    elif style == 'oneliner':
        body, keys = sp.oneliner(vals)
    elif style == 'forwarded':
        inner_style = rng.choice(['text_kv', 'prose', 'bullets', 'pdf'])
        _, isub, ibody, keys, itags = assemble(sp, inner_style)
        uname = sp.user
        body = forward_wrap(ibody, sp.from_hdr, isub, fdate(sp.recv_date, 'long') + f' at {rng.randint(8, 21)}:{rng.randint(10, 59)}',
                            user_mail(uname))
        subject = rng.choice(['Fwd: ', 'FW: ', 'Fw: ']) + isub
        from_hdr = f'{uname} <{user_mail(uname)}>'
        tags = ['forwarded'] + itags
    elif style == 'quoted_reply':
        text, used = sp.prose(vals)
        rest = [it for it in sp.items if it[0] and it[0] not in used]
        reply = '\n'.join([greet, '', rng.choice(['Thank you for writing to us.', 'Greetings from ' + brand + '.',
                                                 'With reference to your e-mail below,']),
                           sp.intro + ' ' + text] + (['', render_kv(rest)] if rest else []) + ['', sign])
        q = rng.choice([
            'Hi, I have not received any update on this. Please check and revert.\nRegards',
            'Hello team, can you confirm the status? I need it for my records.\nThanks',
            'Please share the details for my policy. Thank you.',
        ])
        when = fdate(sp.recv_date - dt.timedelta(days=rng.randint(1, 4)), 'weekday')
        body = (reply + f'\n\nOn {when} at {rng.randint(8, 22)}:{rng.randint(10, 59)}, {sp.user} <{user_mail(sp.user)}> wrote:\n'
                + quote(q))
        keys = used | {k for k, _, _ in rest}
        subject = 'RE: ' + subject
        tags.append('insurer_reply' if hasattr(sp, 'ins') else 'bank_reply')
    else:
        raise ValueError(style)
    return from_hdr, subject, body, keys, tags


def check_printed(cid, subject, body, sp, keys):
    text = subject + '\n' + body
    for k, _, v in sp.items:
        if k in keys:
            vv = sp.evidence.get(k, v)
            if vv not in text and vv.translate(AR_DIGITS) not in text and esc(vv) not in text:
                raise AssertionError(f'{cid}: {k} value {vv!r} not printed')


INS_STYLES = (['text_kv'] * 6 + ['html_kv'] * 4 + ['html_header'] * 2 + ['pdf'] * 3 +
              ['prose'] * 5 + ['bullets'] * 2 + ['text_header'] * 2 + ['forwarded'] * 3 +
              ['hindi_mix'] * 3 + ['arabic_mix'] * 4 + ['subject_only'] * 3 +
              ['oneliner'] * 2 + ['quoted_reply'] * 1)


def pick_style(region, allowed=None):
    while True:
        s = rng.choice(INS_STYLES)
        if allowed and s not in allowed:
            continue
        if s == 'hindi_mix' and region != 'IN':
            continue
        if s == 'arabic_mix' and region != 'AE':
            continue
        return s


# --------------------------------------------------------------------------
# Insurance positives
# --------------------------------------------------------------------------

def amt_range(lo, hi, paise_p=0.4):
    r = rng.randint(lo, hi)
    p = rng.randint(1, 99) if rng.random() < paise_p else 0
    return r * 100 + p


PREMIUM_RANGES = {
    ('IN', 'health'): (9_500, 68_000), ('AE', 'health'): (2_600, 14_500),
    ('IN', 'motor'): (4_200, 29_000), ('AE', 'motor'): (1_350, 6_900),
    ('IN', 'travel'): (1_900, 8_800), ('AE', 'travel'): (320, 1_150),
    ('IN', 'home'): (2_400, 9_900), ('AE', 'home'): (420, 1_850),
    ('IN', 'life_term'): (9_800, 46_000), ('AE', 'life_term'): (2_400, 9_600),
    ('IN', 'life_savings'): (24_000, 2_40_000), ('AE', 'life_savings'): (6_000, 36_000),
}


def sum_insured(region, pk):
    if region == 'IN':
        if pk == 'health':
            return rng.choice([3, 5, 7, 10, 15, 20, 25, 50, 100]) * 100_000 * 100
        if pk in ('life_term',):
            return rng.choice([50, 75, 100, 150, 200, 300]) * 100_000 * 100
        if pk == 'life_savings':
            return rng.choice([5, 8, 10, 12, 15, 20, 25]) * 100_000 * 100
        if pk == 'motor':
            return rng.randint(3, 18) * 50_000 * 100
        return rng.randint(5, 40) * 100_000 * 100
    if pk == 'health':
        return rng.choice([150_000, 250_000, 500_000, 1_000_000, 5_000_000]) * 100
    if pk == 'motor':
        return rng.randint(22, 240) * 1_000 * 100
    if pk == 'life_term':
        return rng.choice([500_000, 750_000, 1_000_000, 2_000_000]) * 100
    if pk == 'life_savings':
        return rng.choice([250_000, 400_000, 600_000]) * 100
    return rng.randint(5, 30) * 10_000 * 100


def sum_fmt(minor, cur):
    if cur == 'INR' and rng.random() < 0.4 and (minor // 100) % 100_000 == 0:
        return lakh_words(minor)
    return money(minor, cur)


VEHICLES = ['Toyota Land Cruiser 2023', 'Nissan Patrol 2022', 'Hyundai Creta 2024',
            'Maruti Suzuki Baleno 2021', 'Tesla Model Y 2025', 'Honda City 2022',
            'Mitsubishi Pajero 2020', 'Kia Seltos 2023', 'Toyota Camry 2024']


def plate(region):
    if region == 'AE':
        return f'{rng.choice(["Dubai", "Abu Dhabi", "Sharjah"])} {rng.choice("ABCDKLMNOPQRS")} {rng.randint(10000, 99999)}'
    return f'{rng.choice(["MH", "KA", "KL", "TN", "DL"])}{rng.randint(1, 50):02d}{rng.choice(["AB", "CK", "EZ", "MN"])}{rng.randint(1000, 9999)}'


def base_spec(ins, region, pk):
    name, aliases, _, domain, _, pstyle = ins
    brand = name
    cur = 'INR' if region == 'IN' else ('USD' if 'zurich' in aliases else 'AED')
    user = person(region)
    sp = Spec(brand=brand, ins=ins, region=region, pk=pk, cur=cur, name=user, user=user,
              evidence={})
    local = rng.choice(['noreply', 'customercare', 'renewals', 'policyservice',
                        'alerts', 'care', 'donotreply', 'claims', 'service'])
    sp.from_hdr = rng.choice([f'{brand} <{local}@{domain}>', f'{local}@{domain}',
                              f'"{brand} Customer Care" <{local}@mail.{domain}>'])
    sp.footer = footer_in(brand) if region == 'IN' else footer_ae(brand)
    pno, l4 = policy_no(pstyle)
    sp.pno, sp.l4 = pno, l4
    sp.pno_print = pno if rng.random() < 0.75 else mask(pno, l4)
    return sp


def tax_word(cur):
    return 'GST' if cur == 'INR' else 'VAT'


def add_premium_items(sp, total, label_total, two_amounts):
    cur = sp.cur
    if two_amounts:
        rate = 18 if cur == 'INR' else 5
        base = round(total / (1 + rate / 100))
        tax = total - base
        sp.items.append((None, rng.choice(['Basic Premium', 'Net Premium', 'Premium (excl. tax)']), money(base, cur)))
        sp.items.append((None, f'{tax_word(cur)} @ {rate}%', money(tax, cur)))
        sp.items.append(('premium', label_total, money(total, cur)))
        sp.extra_tags.append('two_amounts')
    else:
        sp.items.append(('premium', label_total, money(total, cur)))


def build_renewal(sub, region):
    pk = {'health': 'health', 'motor': 'motor', 'travel': 'travel', 'home': 'home'}.get(sub)
    if sub in ('life_due', 'grace', 'revival'):
        pk = rng.choice(['life_term', 'life_savings'])
    ins = ins_by(region, pk)
    sp = base_spec(ins, region, pk)
    cur = sp.cur
    r = rdate(D(2026, 11, 14), D(2026, 12, 22))
    sp.recv_date = r
    explicit = rng.random() < (0.85 if pk in ('health', 'motor', 'travel', 'home') else 0.7)
    prod = product(pk, explicit)
    labels = {'kind': 'renewal_due'}
    lo, hi = PREMIUM_RANGES[(region, pk)]
    total = amt_range(lo, hi)
    sp.items.append(('pk' if explicit else None, rng.choice(['Plan Name', 'Product', 'Policy Type', 'Plan']), prod))
    if rng.random() < 0.92:
        sp.items.append(('policy', rng.choice(['Policy Number', 'Policy No.', 'Policy No', 'Certificate No.']), sp.pno_print))
    sp.items.append((None, rng.choice(['Policy Holder', 'Proposer Name', 'Insured', 'Name of Life Assured']), sp.name.upper() if rng.random() < 0.4 else sp.name))
    if sub in ('health', 'motor', 'travel', 'home'):
        due = r + dt.timedelta(days=rng.randint(6, 45))
        lab = rng.choice(['Policy Expiry Date', 'Renewal Due Date', 'Due Date', 'Expires on',
                          'Renew by', 'Expiry Date', 'Renewal Date'])
        if sub == 'motor':
            sp.items.append((None, 'Vehicle', rng.choice(VEHICLES)))
            sp.items.append((None, rng.choice(['Registration No.', 'Plate No.']), plate(region)))
        if rng.random() < 0.75 and sub != 'travel':
            si = sum_insured(region, pk)
            sl = {'motor': rng.choice(['Insured Declared Value (IDV)', 'Sum Insured (Vehicle Value)', 'Sum Insured']),
                  'home': 'Contents Sum Insured'}.get(sub, rng.choice(['Sum Insured', 'Sum Insured / Annual Limit', 'Base Sum Insured']))
            v = sum_fmt(si, cur)
            sp.items.append(('sum', sl, v))
            labels['sum_insured_minor'] = si
        if sub == 'health' and rng.random() < 0.35:
            sp.items.append((None, rng.choice(['Cumulative Bonus', 'No Claim Bonus']), money(rng.choice([50_000, 100_000, 250_000]) * 100, cur)))
        if sub == 'motor' and rng.random() < 0.5:
            sp.items.append((None, 'No Claim Bonus', f'{rng.choice([20, 25, 35, 45, 50])}%'))
        if sub == 'travel':
            sp.items.append((None, 'Medical cover', rng.choice(['USD 50,000', 'USD 100,000', 'EUR 30,000'])))
        if rng.random() < 0.3:
            sp.items.append((None, rng.choice(["Last Year's Premium", 'Previous Premium', 'Expiring premium']),
                             money(round(total * rng.uniform(0.78, 0.95)), cur)))
        sp.items.append(('renews', lab, fdate(due)))
        add_premium_items(sp, total, rng.choice(['Renewal Premium (incl. ' + tax_word(cur) + ')', 'Total Premium Payable',
                                                 'Renewal Premium', 'Amount Payable', 'Premium Payable']),
                          rng.random() < 0.3)
        labels['renews_on'] = iso(due)
        labels['premium_minor'] = total
        verb = rng.choice(['expires on', 'is due for renewal on', 'will expire on', 'comes up for renewal on'])
        sp.intro = rng.choice([
            f'Your {pk_word(pk)} policy is due for renewal. Renew on time to keep your cover and benefits intact.',
            f'This is a gentle reminder that your {pk_word(pk)} policy with us is about to expire.',
            'Your policy is expiring soon. Please find the renewal details below.',
            f'Thank you for trusting {sp.brand}. It is time to renew your policy.',
        ])
        sp.subjects = [f'Renewal reminder for your {pk_word(pk)} policy', 'Your policy is expiring soon',
                       f'Action required: renew your {sp.brand} policy', 'Renewal Notice',
                       f'Policy {sp.pno_print} - Renewal Notice', 'Don\'t let your cover lapse - renew today']
    else:
        if sub == 'revival':
            labels['kind_alt'] = 'policy_ended'
            lapsed_due = r - dt.timedelta(days=rng.randint(70, 400))
            sp.items.append((None, rng.choice(['Due date of first unpaid premium (FUP)', 'Premium unpaid since']), fdate(lapsed_due)))
            sp.items.append((None, 'Policy Status', rng.choice(['Lapsed', 'LAPSED - eligible for revival'])))
            sp.items.append((None, rng.choice(['Revival amount (incl. interest)', 'Amount required to revive']), money(total + rng.randint(500, 9000) * 100, cur)))
            sp.items.append((None, 'Revival scheme open till', fdate(D(2027, 3, 31))))
            sp.intro = rng.choice([
                'Your policy has lapsed as the premium was not received. You can still revive it and restore your life cover.',
                'We noticed your policy is in lapsed condition. Revive it now under our special revival campaign with a concession on late fee.',
            ])
            sp.subjects = ['Revive your lapsed policy', 'Special revival campaign - restore your cover',
                           'Your policy has lapsed - revive now']
            # A lapse notice with a revival offer: no renews_on and no premium labelled.
        else:
            if sub == 'grace':
                due = r - dt.timedelta(days=rng.randint(5, 25))
                grace_end = due + dt.timedelta(days=30)
            else:
                due = r + dt.timedelta(days=rng.randint(5, 40))
                grace_end = due + dt.timedelta(days=rng.choice([15, 30]))
            sp.items.append((None, 'Mode of Payment', rng.choice(['Yearly', 'Half-Yearly', 'Quarterly', 'Annual'])))
            if rng.random() < 0.5:
                si = sum_insured(region, pk)
                sp.items.append(('sum', 'Sum Assured', sum_fmt(si, cur)))
                labels['sum_insured_minor'] = si
            sp.items.append(('renews', rng.choice(['Premium Due Date', 'Due Date', 'Due date of premium', 'Next Due Date']), fdate(due)))
            add_premium_items(sp, total, rng.choice(['Installment Premium', 'Premium Amount', 'Premium Due', 'Amount Due (incl. GST)' if cur == 'INR' else 'Amount Due']),
                              rng.random() < 0.15)
            sp.items.append((None, rng.choice(['Grace Period Ends', 'Last date without late fee', 'Grace period up to']), fdate(grace_end)))
            labels['renews_on'] = iso(due)
            labels['premium_minor'] = total
            if sub == 'grace':
                sp.intro = rng.choice([
                    'The premium for your policy has not been received yet. Your policy is now in the grace period. Please pay before the grace period ends to keep the policy in force.',
                    'We have not received your renewal premium. Pay within the grace period to avoid lapse of your policy and loss of benefits.',
                ])
                sp.subjects = ['Premium overdue - policy in grace period', 'Grace period reminder',
                               'Urgent: premium not received']
            else:
                sp.intro = rng.choice([
                    'Your next premium is due shortly. Paying on time keeps your family protected.',
                    'This is a reminder for your upcoming premium payment.',
                    'Kindly pay the premium on or before the due date to enjoy continuous benefits.',
                ])
                sp.subjects = ['Premium due reminder', 'Your premium is due', 'Premium Payment Reminder',
                               f'Premium due for policy {sp.pno_print}']
    sp.outro = rng.choice([
        'Pay online through our website, mobile app, UPI or net banking. Ignore if already paid.' if cur == 'INR' else
        'Renew online in under 2 minutes, or reply to this e-mail to speak to an advisor. Please ignore if already renewed.',
        'Please ignore this mail if you have already paid.',
        'Renew today for uninterrupted protection.',
    ])
    sp.title = 'Renewal Notice'
    if explicit:
        labels['policy_kind'] = pk
    if any(k == 'policy' for k, _, _ in sp.items):
        labels['policy_last4'] = sp.l4
    if 'premium_minor' in labels or 'sum_insured_minor' in labels:
        labels['currency'] = cur

    def prose(v):
        used = set()
        s = []
        pol = v.get('policy')
        what = f"your {v['pk']} policy" if 'pk' in v else 'your policy'
        if 'pk' in v:
            used.add('pk')
        if pol:
            what += f' no. {pol}'
            used.add('policy')
        if 'renews' in v:
            s.append(rng.choice([f'{what[0].upper() + what[1:]} {rng.choice(["is due for renewal on", "expires on", "has a premium due on"])} {v["renews"]}.',
                                 f'We would like to remind you that {what} is due on {v["renews"]}.']))
            used.add('renews')
        else:
            s.append(f'{what[0].upper() + what[1:]} has lapsed due to non-payment of premium.')
        if 'premium' in v:
            s.append(rng.choice([f'The amount payable is {v["premium"]}.', f'Your renewal premium is {v["premium"]} (inclusive of taxes).',
                                 f'Please pay {v["premium"]} to continue your cover.']))
            used.add('premium')
        if 'sum' in v:
            s.append(f'Your cover of {v["sum"]} continues once the payment is received.')
            used.add('sum')
        return ' '.join(s), used

    def hindi(v):
        parts = ['\u092a\u094d\u0930\u093f\u092f \u0917\u094d\u0930\u093e\u0939\u0915,']
        if 'renews' in v:
            parts.append(f"\u0906\u092a\u0915\u0940 \u092a\u0949\u0932\u093f\u0938\u0940 {v.get('policy', '')} \u0915\u093e \u092a\u094d\u0930\u0940\u092e\u093f\u092f\u092e \u0926\u093f\u0928\u093e\u0902\u0915 {v['renews']} \u0915\u094b \u0926\u0947\u092f \u0939\u0948\u0964")
        else:
            parts.append('\u0906\u092a\u0915\u0940 \u092a\u0949\u0932\u093f\u0938\u0940 \u0935\u094d\u092f\u092a\u0917\u0924 \u0939\u094b \u0917\u0908 \u0939\u0948\u0964 \u0915\u0943\u092a\u092f\u093e \u0907\u0938\u0947 \u092a\u0941\u0928\u0930\u094d\u091c\u0940\u0935\u093f\u0924 \u0915\u0930\u0947\u0902\u0964')
        if 'premium' in v:
            parts.append(f"\u0926\u0947\u092f \u0930\u093e\u0936\u093f: {v['premium']}\u0964 \u0915\u0943\u092a\u092f\u093e \u0938\u092e\u092f \u092a\u0930 \u092d\u0941\u0917\u0924\u093e\u0928 \u0915\u0930\u0947\u0902\u0964")
        return ' '.join(parts)

    def arabic(v):
        parts = ['\u0639\u0645\u064a\u0644\u0646\u0627 \u0627\u0644\u0639\u0632\u064a\u0632\u060c']
        if 'renews' in v:
            parts.append(f"\u062a\u0646\u062a\u0647\u064a \u0648\u062b\u064a\u0642\u0629 \u0627\u0644\u062a\u0623\u0645\u064a\u0646 \u0627\u0644\u062e\u0627\u0635\u0629 \u0628\u0643\u0645 \u0628\u062a\u0627\u0631\u064a\u062e {v['renews']}.")
        if 'premium' in v:
            parts.append(f"\u0642\u0633\u0637 \u0627\u0644\u062a\u062c\u062f\u064a\u062f {v['premium']} \u0634\u0627\u0645\u0644\u0627\u064b \u0636\u0631\u064a\u0628\u0629 \u0627\u0644\u0642\u064a\u0645\u0629 \u0627\u0644\u0645\u0636\u0627\u0641\u0629.")
        parts.append('\u064a\u0631\u062c\u0649 \u0627\u0644\u062a\u062c\u062f\u064a\u062f \u0642\u0628\u0644 \u062a\u0627\u0631\u064a\u062e \u0627\u0644\u0627\u0646\u062a\u0647\u0627\u0621.')
        return ' '.join(parts)

    def oneliner(v):
        keys = set()
        bits = [f'Dear Customer, your {sp.brand} policy']
        if 'policy' in v:
            bits.append(v['policy'])
            keys.add('policy')
        if 'renews' in v:
            bits.append(f"is due on {v['renews']}.")
            keys.add('renews')
        else:
            bits.append('has lapsed. Revive now.')
        if 'premium' in v:
            bits.append(f"Premium: {v['premium']}.")
            keys.add('premium')
        ph = f'1800-{digits(3)}-{digits(4)}' if cur == 'INR' else f'800 {digits(4)}'
        bits.append(f'Pay via app or call {ph}. Ignore if paid.')
        return ' '.join(bits), keys

    def subject_only(v):
        keys = set()
        s = 'Renewal reminder:'
        if 'policy' in v:
            s += f" Policy {v['policy']}"
            keys.add('policy')
        if 'renews' in v:
            s += f" due on {v['renews']}"
            keys.add('renews')
        if 'premium' in v:
            s += f" | Premium {v['premium']}"
            keys.add('premium')
        return s, keys

    sp.prose, sp.hindi, sp.arabic, sp.oneliner, sp.subject_only = prose, hindi, arabic, oneliner, subject_only
    sp.extra_tags.append(sub)
    return sp, labels


PAY_MODES_IN = ['UPI', 'Net Banking', 'NEFT', 'Debit Card', 'Credit Card', 'NACH', 'Cheque']


def pay_mode_decoy(cur):
    if cur == 'INR':
        return rng.choice([
            f'UPI (Ref No. {digits(12)})', f'Credit Card XXXX XXXX XXXX {last4_digits()}',
            f'Net Banking - {rng.choice(["HDFC Bank", "SBI", "Axis Bank", "Federal Bank"])}',
            f'NACH Debit from A/c XXXXXX{last4_digits()}', f'Cheque No. {digits(6)}',
            f'Debit Card ending {last4_digits()}'])
    return rng.choice([f'Credit card ending {last4_digits()}', f'Apple Pay (card \u2022\u2022{last4_digits()})',
                       f'Direct debit - account ending {last4_digits()}', 'Bank transfer', f'Visa ****{last4_digits()}'])


def generic_fns(sp, kind_phrase, sub_hint):
    """prose/hindi/arabic/oneliner/subject_only built from item values."""
    order = ['pk', 'policy', 'premium', 'paid', 'start', 'renews', 'sum', 'claim']

    def phrase(k, v):
        return {
            'pk': f'Plan: {v}.',
            'policy': f'Policy number {v}.',
            'premium': f'Amount: {v}.',
            'paid': f'Date: {v}.',
            'start': f'Cover starts on {v}.',
            'renews': f'Next premium due on {v}.',
            'sum': f'Sum insured: {v}.',
            'claim': f'Claim amount: {v}.',
        }[k]

    def prose(v):
        s, used = sp.prose_core(v)
        return s, used

    def hindi(v):
        bits = ['\u092a\u094d\u0930\u093f\u092f \u0917\u094d\u0930\u093e\u0939\u0915,', sp.hindi_core]
        if 'premium' in v:
            bits.append(f"\u0930\u093e\u0936\u093f {v['premium']}")
        if 'paid' in v:
            bits.append(f"\u0926\u093f\u0928\u093e\u0902\u0915 {v['paid']}")
        if 'claim' in v:
            bits.append(f"\u0926\u093e\u0935\u093e \u0930\u093e\u0936\u093f {v['claim']}")
        bits.append('\u0927\u0928\u094d\u092f\u0935\u093e\u0926\u0964')
        return ' '.join(bits)

    def arabic(v):
        bits = ['\u0639\u0645\u064a\u0644\u0646\u0627 \u0627\u0644\u0639\u0632\u064a\u0632\u060c', sp.arabic_core]
        if 'premium' in v:
            bits.append(f"\u0627\u0644\u0645\u0628\u0644\u063a: {v['premium']}.")
        if 'claim' in v:
            bits.append(f"\u0645\u0628\u0644\u063a \u0627\u0644\u0645\u0637\u0627\u0644\u0628\u0629: {v['claim']}.")
        bits.append('\u0634\u0643\u0631\u0627\u064b \u0644\u0627\u062e\u062a\u064a\u0627\u0631\u0643\u0645 ' + sp.brand + '.')
        return ' '.join(bits)

    def oneliner(v):
        keys = set()
        bits = [sp.one_head]
        for k in ['premium', 'claim', 'policy', 'paid', 'start', 'renews']:
            if k in v and rng.random() < 0.85 and ' to ' not in v[k]:
                bits.append(phrase(k, v[k]))
                keys.add(k)
        bits.append(f'- {sp.brand}')
        return ' '.join(bits), keys

    def subject_only(v):
        keys = set()
        s = sp.subj_head
        for k in ['policy', 'premium', 'claim', 'paid', 'start']:
            if k in v and rng.random() < 0.85 and ' to ' not in v[k]:
                s += {'policy': f' | Policy {v[k]}', 'premium': f' | {v[k]}', 'claim': f' | {v[k]}',
                      'paid': f' on {v[k]}', 'start': f' | effective {v[k]}'}[k]
                keys.add(k)
        return s, keys

    sp.prose, sp.hindi, sp.arabic, sp.oneliner, sp.subject_only = prose, hindi, arabic, oneliner, subject_only


def build_paid(sub, region):
    pk = rng.choice(['life_term', 'life_savings', 'health', 'life_savings'] if region == 'IN'
                    else ['health', 'motor', 'life_term', 'life_savings', 'home'])
    if sub == 'autodebit' and region == 'IN':
        pk = rng.choice(['life_term', 'life_savings', 'health'])
    ins = ins_by(region, pk)
    sp = base_spec(ins, region, pk)
    cur = sp.cur
    paid = rdate(D(2026, 11, 10), D(2026, 12, 21))
    sp.recv_date = paid + dt.timedelta(days=rng.choice([0, 0, 1, 2]))
    explicit = rng.random() < 0.7
    labels = {'kind': 'premium_paid'}
    lo, hi = PREMIUM_RANGES[(region, pk)]
    total = amt_range(lo, hi)
    if sub == 'installment':
        total = amt_range(lo // 12, hi // 12)
    rcpt = rng.choice([f'R{digits(9)}', f'RCPT/{paid.year}/{digits(7)}', f'{digits(10)}', f'TXN{digits(11)}'])
    sp.items.append((None, rng.choice(['Receipt No.', 'Receipt Number', 'Transaction ID', 'Acknowledgement No.']), rcpt))
    if rng.random() < 0.93:
        sp.items.append(('policy', rng.choice(['Policy Number', 'Policy No.', 'Policy/Contract No.', 'Policy']), sp.pno_print))
        labels['policy_last4'] = sp.l4
    sp.items.append(('pk' if explicit else None, rng.choice(['Plan Name', 'Product', 'Plan']), product(pk, explicit)))
    if explicit:
        labels['policy_kind'] = pk
    sp.items.append((None, rng.choice(['Policy Holder', 'Received from', 'Payer Name', 'Life Assured']), sp.name))
    lab_amt = rng.choice(['Premium Amount', 'Amount Received', 'Total Amount Paid', 'Premium Received',
                          'Amount Debited', 'Amount'])
    add_premium_items(sp, total, lab_amt, rng.random() < 0.2)
    labels['premium_minor'] = total
    labels['currency'] = cur
    sp.items.append(('paid', rng.choice(['Payment Date', 'Date of Receipt', 'Transaction Date', 'Paid on',
                                         'Debit Date', 'Realisation Date', 'Date of Payment']), fdate(paid)))
    labels['paid_on'] = iso(paid)
    sp.items.append((None, rng.choice(['Payment Mode', 'Mode', 'Paid via', 'Instrument']), pay_mode_decoy(cur)))
    if sub == 'installment':
        sp.items.append((None, 'Premium Frequency', 'Monthly'))
    if pk.startswith('life') or sub == 'installment':
        if rng.random() < 0.55:
            nxt = add_months(paid, rng.choice([1, 3, 6, 12]) if sub != 'installment' else 1)
            sp.items.append(('renews', rng.choice(['Next Due Date', 'Next Premium Due', 'Next installment due on']), fdate(nxt)))
            labels['renews_on'] = iso(nxt)
    if rng.random() < 0.25:
        si = sum_insured(region, pk)
        sp.items.append(('sum', 'Sum Assured' if pk.startswith('life') else 'Sum Insured', sum_fmt(si, cur)))
        labels['sum_insured_minor'] = si
    if sub == 'autodebit':
        sp.intro = rng.choice([
            'Your premium has been successfully collected through auto debit. No action is needed from your side.',
            f'We have debited your registered bank account towards the premium of your policy through {"NACH/e-mandate" if cur == "INR" else "direct debit"}.',
            'The standing instruction for your policy was processed successfully.'])
        sp.subjects = ['Premium auto debit successful', 'Auto-debit confirmation', 'Your premium was collected',
                       'e-Mandate debit successful']
    else:
        sp.intro = rng.choice([
            'Thank you for your premium payment. We acknowledge receipt of the amount towards your policy.',
            'We have received your payment. Your policy continues to be in force.',
            'This is to confirm that your premium has been received and credited to your policy.',
            'Your renewal premium payment was successful. The premium paid receipt is attached for your records.'])
        sp.subjects = ['Premium Receipt', 'Payment received - thank you', 'Premium paid acknowledgement',
                       f'Receipt for policy {sp.pno_print}', 'Your payment was successful',
                       'Premium payment confirmation']
    sp.outro = rng.choice(['You can download the premium paid certificate for tax purposes from our website.',
                           'Please keep this receipt for your records.', 'This receipt is valid subject to realisation of the payment.',
                           ''])
    sp.title = 'Premium Receipt'
    sp.hindi_core = '\u0906\u092a\u0915\u093e \u092a\u094d\u0930\u0940\u092e\u093f\u092f\u092e \u092d\u0941\u0917\u0924\u093e\u0928 \u092a\u094d\u0930\u093e\u092a\u094d\u0924 \u0939\u094b \u0917\u092f\u093e \u0939\u0948\u0964'
    sp.arabic_core = '\u062a\u0645 \u0627\u0633\u062a\u0644\u0627\u0645 \u062f\u0641\u0639\u0629 \u0627\u0644\u0642\u0633\u0637 \u0627\u0644\u062e\u0627\u0635\u0629 \u0628\u0648\u062b\u064a\u0642\u062a\u0643\u0645.'
    sp.one_head = rng.choice(['Premium received.', 'Payment successful!', 'Thank you for your payment.'])
    sp.subj_head = rng.choice(['Premium received', 'Payment confirmation', 'Premium paid'])

    def prose_core(v):
        used = set()
        s = rng.choice(['We have received', 'Thank you! We received', 'This is to acknowledge receipt of'])
        if 'premium' in v:
            s += f" {v['premium']}"
            used.add('premium')
        else:
            s += ' your premium'
        if 'paid' in v:
            s += f" on {v['paid']}"
            used.add('paid')
        if 'policy' in v:
            s += f" towards policy {v['policy']}"
            used.add('policy')
        s += '.'
        if 'renews' in v:
            s += f" Your next premium falls due on {v['renews']}."
            used.add('renews')
        return s, used

    sp.prose_core = prose_core
    generic_fns(sp, 'premium', sub)
    sp.extra_tags.append(sub)
    return sp, labels


def build_issued(sub, region):
    pk = {'health': 'health', 'term': 'life_term', 'savings': 'life_savings', 'motor': 'motor',
          'travel': 'travel', 'home': 'home'}.get(sub) or rng.choice(['health', 'motor'])
    ins = ins_by(region, pk)
    sp = base_spec(ins, region, pk)
    cur = sp.cur
    r = rdate(D(2026, 11, 12), D(2026, 12, 22))
    sp.recv_date = r
    start = r + dt.timedelta(days=rng.choice([0, 0, 1, 3, 10, 20])) if sub != 'renewed' else r + dt.timedelta(days=rng.randint(1, 20))
    explicit = rng.random() < 0.85
    labels = {'kind': 'policy_issued'}
    if sub == 'renewed':
        labels['kind_alt'] = 'premium_paid'
    lo, hi = PREMIUM_RANGES[(region, pk)]
    total = amt_range(lo, hi)
    sp.items.append(('policy', rng.choice(['Policy Number', 'Policy No.', 'Certificate of Insurance No.', 'Policy No']), sp.pno_print))
    labels['policy_last4'] = sp.l4
    sp.items.append(('pk' if explicit else None, rng.choice(['Product Name', 'Plan', 'Cover Type', 'Product']), product(pk, explicit)))
    if explicit:
        labels['policy_kind'] = pk
    sp.items.append((None, rng.choice(['Proposer', 'Policyholder', 'Insured Name']), sp.name))
    if pk in ('health', 'motor', 'home', 'travel'):
        end = add_years(start, 1) - dt.timedelta(days=1) if pk != 'travel' else start + dt.timedelta(days=rng.randint(6, 25))
        if rng.random() < 0.5:
            ds = rng.choice(DATE_STYLES)
            v = f'{fdate(start, ds)} to {fdate(end, ds)}'
            sp.items.append(('start', rng.choice(['Period of Insurance', 'Policy Period', 'Cover Period']), v))
            sp.evidence['start'] = v
        else:
            sp.items.append(('start', rng.choice(['Policy Start Date', 'Risk Start Date', 'Cover starts on', 'Inception Date'] if pk != 'travel' else ['Trip Start Date', 'Coverage Start Date']), fdate(start)))
            sp.items.append((None, rng.choice(['Policy End Date', 'Expiry Date'] if pk != 'travel' else ['Trip End Date', 'Coverage End Date']), fdate(end)))
    else:
        sp.items.append(('start', rng.choice(['Date of Commencement', 'Risk Commencement Date', 'Policy Issue Date', 'Commencement Date']), fdate(start)))
        sp.items.append((None, rng.choice(['Maturity Date', 'Policy Term']), fdate(add_years(start, rng.choice([10, 15, 20, 25]))) if rng.random() < 0.6 else f'{rng.choice([10, 15, 20, 30])} years'))
        sp.items.append((None, 'Premium Paying Term', f'{rng.choice([5, 7, 10, 12])} years'))
    labels['start_on'] = iso(start)
    if pk == 'motor':
        sp.items.append((None, 'Vehicle', rng.choice(VEHICLES)))
        sp.items.append((None, 'Registration No.', plate(region)))
    if pk != 'travel' and rng.random() < 0.8:
        si = sum_insured(region, pk)
        sp.items.append(('sum', {'motor': 'Insured Value', 'home': 'Sum Insured (Contents)'}.get(pk, 'Sum Assured' if pk.startswith('life') else 'Sum Insured'), sum_fmt(si, cur)))
        labels['sum_insured_minor'] = si
    if pk == 'travel':
        sp.items.append((None, 'Medical expenses cover', rng.choice(['USD 100,000', 'EUR 50,000', 'USD 250,000'])))
        sp.items.append((None, 'Destination', rng.choice(['Schengen', 'Worldwide excl. USA/Canada', 'Asia', 'United Kingdom'])))
    if rng.random() < 0.85:
        add_premium_items(sp, total, rng.choice(['Total Premium', 'Premium Paid', 'Annual Premium', 'Premium (incl. taxes)',
                                                 'Gross Premium']), rng.random() < 0.25)
        labels['premium_minor'] = total
    if sub == 'renewed' and rng.random() < 0.6:
        pdd = r - dt.timedelta(days=rng.randint(0, 3))
        sp.items.append(('paid', 'Premium received on', fdate(pdd)))
        labels['paid_on'] = iso(pdd)
    if pk.startswith('life') and rng.random() < 0.6:
        nxt = add_years(start, 1)
        sp.items.append(('renews', rng.choice(['Next Premium Due Date', 'Next Due Date']), fdate(nxt)))
        labels['renews_on'] = iso(nxt)
    if pk.startswith('life'):
        sp.items.append((None, 'Nominee', f'{rng.choice(IN_FIRST)} {sp.name.split()[-1]} (Spouse)'))
    if 'premium_minor' in labels or 'sum_insured_minor' in labels:
        labels['currency'] = cur
    if sub == 'renewed':
        sp.intro = rng.choice([
            'Your policy has been renewed successfully. We have received your premium and your renewed policy schedule is attached.',
            'Congratulations, your renewal is complete. Please find the renewed policy document attached.'])
        sp.subjects = ['Policy renewed successfully', 'Your renewed policy document', 'Renewal confirmation and policy schedule']
    else:
        sp.intro = rng.choice([
            f'Welcome to the {sp.brand} family! Your policy has been issued and the policy documents are attached.',
            'Thank you for buying your policy with us. Your e-policy is attached with this e-mail.',
            'We are pleased to confirm that your policy has been issued. Please review the schedule and let us know if any detail needs correction within the free look period.',
            'Your policy kit is ready. Key details of your cover are below.'])
        sp.subjects = ['Your policy document', 'Welcome! Your policy is issued', 'Policy Issuance Confirmation',
                       f'Policy {sp.pno_print} issued', 'Your e-policy is here', 'Policy Schedule - Soft Copy']
    sp.outro = rng.choice(['Please read the policy wording carefully. You have a free look period of 30 days from the date of receipt.',
                           'Save this e-mail for future reference.', 'Your e-card is attached. Show it at network hospitals for cashless treatment.' if pk == 'health' else 'Drive safe.',
                           ''])
    sp.title = 'Policy Schedule'
    sp.hindi_core = '\u0906\u092a\u0915\u0940 \u092a\u0949\u0932\u093f\u0938\u0940 \u091c\u093e\u0930\u0940 \u0915\u0930 \u0926\u0940 \u0917\u0908 \u0939\u0948\u0964'
    sp.arabic_core = '\u062a\u0645 \u0625\u0635\u062f\u0627\u0631 \u0648\u062b\u064a\u0642\u0629 \u0627\u0644\u062a\u0623\u0645\u064a\u0646 \u0627\u0644\u062e\u0627\u0635\u0629 \u0628\u0643\u0645.'
    sp.one_head = rng.choice(['Your policy is issued.', 'Policy issued successfully.'])
    sp.subj_head = rng.choice(['Policy issued', 'Your new policy'])

    def prose_core(v):
        used = set()
        s = 'Your'
        if 'pk' in v:
            s += f" {v['pk']}"
            used.add('pk')
        s += ' policy'
        if 'policy' in v:
            s += f" {v['policy']}"
            used.add('policy')
        s += ' has been issued'
        if 'start' in v and ' to ' not in v['start']:
            s += f" with cover starting {v['start']}"
            used.add('start')
        s += '.'
        if 'premium' in v and rng.random() < 0.6:
            s += f" Premium paid: {v['premium']}."
            used.add('premium')
        return s, used

    sp.prose_core = prose_core
    generic_fns(sp, 'issued', sub)
    sp.extra_tags.append(sub)
    return sp, labels


HOSPITALS_IN = ['Apollo Hospitals, Greams Road', 'Manipal Hospital, Old Airport Road', 'Fortis Hospital, Mulund',
                'Aster Medcity, Kochi', 'KIMS Hospital, Trivandrum', 'Kokilaben Dhirubhai Ambani Hospital']
HOSPITALS_AE = ['Mediclinic City Hospital', 'Aster Clinic, Al Qusais', 'NMC Royal Hospital', 'Saudi German Hospital Dubai',
                'King\'s College Hospital Dubai', 'Burjeel Hospital']


def build_claim(status, region):
    pk = 'health' if rng.random() < 0.8 else 'motor'
    ins = ins_by(region, pk)
    sp = base_spec(ins, region, pk)
    cur = sp.cur
    r = rdate(D(2026, 11, 14), D(2026, 12, 22))
    sp.recv_date = r
    labels = {'kind': 'claim_update', 'claim_status': status}
    claimed = amt_range(*( (8_000, 3_80_000) if cur == 'INR' else (350, 48_000)), paise_p=0.5) if pk == 'health' else amt_range(*((12_000, 1_60_000) if cur == 'INR' else (1_800, 22_000)))
    approved = round(claimed * rng.uniform(0.62, 0.97))
    paid_amt = approved if rng.random() < 0.6 else round(approved * 0.9)
    cno = rng.choice([f'CLM{digits(9)}', f'{digits(2)}/{digits(6)}/{r.year}', f'CL-{r.year}-{digits(6)}', f'RR-{digits(8)}'])
    sp.items.append((None, rng.choice(['Claim Number', 'Claim No.', 'Claim Reference', 'Claim ID']), cno))
    if rng.random() < 0.7:
        sp.items.append(('policy', rng.choice(['Policy Number', 'Policy No.', 'Policy No']), sp.pno_print))
        labels['policy_last4'] = sp.l4
    if pk == 'health':
        sp.items.append((None, rng.choice(['Patient Name', 'Member Name', 'Insured Member']), person(region)))
        sp.items.append((None, rng.choice(['Hospital', 'Provider', 'Hospital Name']), rng.choice(HOSPITALS_IN if region == 'IN' else HOSPITALS_AE)))
        adm = r - dt.timedelta(days=rng.randint(3, 40))
        sp.items.append((None, rng.choice(['Date of Admission', 'Date of Service', 'Treatment Date']), fdate(adm)))
    else:
        sp.items.append((None, 'Vehicle', plate(region)))
        sp.items.append((None, 'Date of Loss', fdate(r - dt.timedelta(days=rng.randint(4, 30)))))
        sp.items.append((None, 'Garage', rng.choice(['Al Futtaim Auto Centre', 'Galadari Motors Workshop', 'Maruti Authorised Workshop, Pune'])))
    claimed_lab = rng.choice(['Claimed Amount', 'Amount Claimed', 'Claim Amount', 'Billed Amount'])
    if status in ('submitted', 'info_requested', 'rejected'):
        if rng.random() < 0.88:
            sp.items.append(('claim', claimed_lab, money(claimed, cur)))
            labels['claim_amount_minor'] = claimed
    elif status == 'approved':
        if rng.random() < 0.7:
            sp.items.append((None, claimed_lab, money(claimed, cur)))
        sp.items.append(('claim', rng.choice(['Approved Amount', 'Amount Approved', 'Sanctioned Amount', 'Authorised Amount']), money(approved, cur)))
        labels['claim_amount_minor'] = approved
        if rng.random() < 0.5:
            sp.items.append((None, rng.choice(['Non-payable items', 'Deductions', 'Disallowed Amount']), money(claimed - approved, cur)))
        sp.extra_tags.append('two_amounts')
    else:  # paid
        if rng.random() < 0.6:
            sp.items.append((None, claimed_lab, money(claimed, cur)))
        if paid_amt != approved:
            sp.items.append((None, 'Approved Amount', money(approved, cur)))
            sp.items.append((None, 'Co-payment (10%)', money(approved - paid_amt, cur)))
        sp.items.append(('claim', rng.choice(['Settled Amount', 'Amount Paid', 'Net Amount Transferred', 'Amount Reimbursed']), money(paid_amt, cur)))
        labels['claim_amount_minor'] = paid_amt
        sp.items.append((None, rng.choice(['UTR No.', 'NEFT Reference', 'Payment Reference']), f'{rng.choice(["N", "SBIN", "HDFC", "UTIB"])}{digits(14)}'))
        sp.items.append((None, rng.choice(['Payment Date', 'Date of Transfer']), fdate(r - dt.timedelta(days=rng.randint(0, 2)))))
        sp.items.append((None, 'Credited to', f'A/c XXXXXX{last4_digits()}'))
    if 'claim_amount_minor' in labels:
        labels['currency'] = cur
    if status == 'info_requested':
        sp.items.append((None, 'Documents Pending', rng.choice([
            'Original discharge summary; Final hospital bill with break-up; Pharmacy bills',
            'Investigation reports; Doctor prescription; Cancelled cheque',
            'FIR copy; Driving licence copy; Repair estimate', 'Indoor case papers; KYC documents'])))
        sp.items.append((None, rng.choice(['Submit by', 'Reply within']), rng.choice(['15 days', '30 days', fdate(r + dt.timedelta(days=15))])))
    if status == 'rejected':
        sp.items.append((None, rng.choice(['Reason', 'Reason for repudiation', 'Remarks']), rng.choice([
            'Pre-existing disease not disclosed at proposal stage (Exclusion 4.1)',
            'Treatment falls under waiting period of 24 months',
            'Hospitalisation less than 24 hours; OPD treatment not covered',
            'Damage not consistent with reported cause of loss'])))
    words = {
        'submitted': (['Your claim has been registered successfully. Our team will review it and update you.',
                       'We have received your claim intimation. Please keep the claim number for future reference.',
                       'Your reimbursement claim was submitted successfully and is under review.'],
                      ['Claim registered', 'Claim intimation received', 'Your claim has been submitted', 'Claim Acknowledgement']),
        'info_requested': (['We need a few more documents to process your claim. Please upload them at the earliest to avoid delay.',
                            'Your claim is on hold pending the documents listed below (query raised).',
                            'Deficiency letter: the claim cannot be processed until the following documents are received.'],
                           ['Additional documents required for your claim', 'Query on your claim', 'Claim pending - documents required',
                            'Deficiency Letter']),
        'approved': (['Good news! Your claim has been approved.', 'The cashless authorisation request has been approved.',
                      'Your claim has been approved and will be paid shortly.'],
                     ['Claim approved', 'Cashless Authorization Letter - Approved', 'Your claim is approved',
                      'Pre-authorization approval']),
        'paid': (['Your claim has been settled and the amount transferred to your registered bank account.',
                  'We are happy to inform you that your claim has been paid.',
                  'Reimbursement processed: the claim amount was credited via NEFT.'],
                 ['Claim settled', 'Claim payment processed', 'Your claim amount has been credited', 'Claim Settlement Letter']),
        'rejected': (['We regret to inform you that your claim could not be admitted.',
                      'After careful review, your claim has been repudiated for the reason given below.',
                      'Your claim has been declined as it is not payable under the policy terms.'],
                     ['Claim rejected', 'Repudiation of claim', 'Update on your claim - not admissible', 'Claim Decision']),
    }[status]
    sp.intro = rng.choice(words[0])
    sp.subjects = words[1]
    sp.outro = rng.choice(['For grievances, write to our grievance officer within 15 days.' if status == 'rejected' else '',
                           'Track your claim anytime on our app.', 'Please quote the claim number in all future correspondence.'])
    sp.title = 'Claim Letter'
    sp.hindi_core = {'submitted': '\u0906\u092a\u0915\u093e \u0926\u093e\u0935\u093e \u0926\u0930\u094d\u091c \u0915\u0930 \u0932\u093f\u092f\u093e \u0917\u092f\u093e \u0939\u0948\u0964',
                     'info_requested': '\u0906\u092a\u0915\u0947 \u0926\u093e\u0935\u0947 \u0915\u0947 \u0932\u093f\u090f \u0905\u0924\u093f\u0930\u093f\u0915\u094d\u0924 \u0926\u0938\u094d\u0924\u093e\u0935\u0947\u091c\u093c \u0906\u0935\u0936\u094d\u092f\u0915 \u0939\u0948\u0902\u0964',
                     'approved': '\u0906\u092a\u0915\u093e \u0926\u093e\u0935\u093e \u0938\u094d\u0935\u0940\u0915\u0943\u0924 \u0939\u094b \u0917\u092f\u093e \u0939\u0948\u0964',
                     'paid': '\u0906\u092a\u0915\u0947 \u0926\u093e\u0935\u0947 \u0915\u093e \u092d\u0941\u0917\u0924\u093e\u0928 \u0915\u0930 \u0926\u093f\u092f\u093e \u0917\u092f\u093e \u0939\u0948\u0964',
                     'rejected': '\u0916\u0947\u0926 \u0939\u0948, \u0906\u092a\u0915\u093e \u0926\u093e\u0935\u093e \u0905\u0938\u094d\u0935\u0940\u0915\u093e\u0930 \u0915\u0930 \u0926\u093f\u092f\u093e \u0917\u092f\u093e \u0939\u0948\u0964'}[status]
    sp.arabic_core = {'submitted': '\u062a\u0645 \u062a\u0633\u062c\u064a\u0644 \u0645\u0637\u0627\u0644\u0628\u062a\u0643\u0645 \u0628\u0646\u062c\u0627\u062d.',
                      'info_requested': '\u0646\u062d\u062a\u0627\u062c \u0625\u0644\u0649 \u0645\u0633\u062a\u0646\u062f\u0627\u062a \u0625\u0636\u0627\u0641\u064a\u0629 \u0644\u0645\u0639\u0627\u0644\u062c\u0629 \u0627\u0644\u0645\u0637\u0627\u0644\u0628\u0629.',
                      'approved': '\u062a\u0645\u062a \u0627\u0644\u0645\u0648\u0627\u0641\u0642\u0629 \u0639\u0644\u0649 \u0645\u0637\u0627\u0644\u0628\u062a\u0643\u0645.',
                      'paid': '\u062a\u0645 \u062f\u0641\u0639 \u0645\u0628\u0644\u063a \u0627\u0644\u0645\u0637\u0627\u0644\u0628\u0629 \u0625\u0644\u0649 \u062d\u0633\u0627\u0628\u0643\u0645.',
                      'rejected': '\u0646\u0623\u0633\u0641 \u0644\u0625\u0628\u0644\u0627\u063a\u0643\u0645 \u0628\u0631\u0641\u0636 \u0627\u0644\u0645\u0637\u0627\u0644\u0628\u0629.'}[status]
    sp.one_head = {'submitted': 'Claim registered.', 'info_requested': 'Documents needed for your claim.',
                   'approved': 'Claim approved.', 'paid': 'Claim settled.', 'rejected': 'Claim not admissible.'}[status]
    sp.subj_head = sp.subjects[0]

    def prose_core(v):
        used = set()
        s = rng.choice(['Status update on your claim.', 'Please see the claim decision below.', 'Here is the latest on your claim.'])
        if 'claim' in v:
            s += {'submitted': f" The amount claimed is {v['claim']}.", 'info_requested': f" Claimed amount: {v['claim']}.",
                  'rejected': f" The claim for {v['claim']} is therefore closed.", 'approved': f" Approved amount: {v['claim']}.",
                  'paid': f" Amount of {v['claim']} has been paid."}[status]
            used.add('claim')
        if 'policy' in v:
            s += f" (Policy {v['policy']})"
            used.add('policy')
        return s, used

    sp.prose_core = prose_core
    generic_fns(sp, 'claim', status)
    sp.extra_tags.append(status)
    return sp, labels


def build_ended(reason_sub, region):
    if reason_sub == 'surrendered':
        pk = 'life_savings'
    elif reason_sub == 'cancel_sold':
        pk = 'motor'
    elif reason_sub == 'freelook':
        pk = rng.choice(['life_term', 'life_savings', 'health'])
    elif reason_sub == 'cancel_request':
        pk = rng.choice(['health', 'home', 'motor'])
    else:
        pk = rng.choice(['life_term', 'life_savings'])
    ins = ins_by(region, pk)
    sp = base_spec(ins, region, pk)
    cur = sp.cur
    r = rdate(D(2026, 11, 14), D(2026, 12, 22))
    sp.recv_date = r
    explicit = rng.random() < 0.75
    reason = {'surrendered': 'surrendered', 'cancel_sold': 'cancelled', 'freelook': 'cancelled',
              'cancel_request': 'cancelled', 'lapsed': 'lapsed'}[reason_sub]
    labels = {'kind': 'policy_ended', 'end_reason': reason}
    sp.items.append(('policy', rng.choice(['Policy Number', 'Policy No.']), sp.pno_print))
    labels['policy_last4'] = sp.l4
    sp.items.append(('pk' if explicit else None, rng.choice(['Plan', 'Product']), product(pk, explicit)))
    if explicit:
        labels['policy_kind'] = pk
    sp.items.append((None, 'Policyholder', sp.name))
    eff = r - dt.timedelta(days=rng.randint(0, 10))
    if reason_sub == 'surrendered':
        sp.items.append((None, 'Date of Surrender', fdate(eff)))
        sp.items.append((None, rng.choice(['Surrender Value Paid', 'Net Surrender Value']), money(amt_range(80_000, 9_50_000) if cur == 'INR' else amt_range(9_000, 90_000), cur)))
        sp.items.append((None, 'TDS deducted', money(amt_range(500, 9_000), cur) if cur == 'INR' else 'Not applicable'))
        sp.intro = rng.choice(['As requested, your policy has been surrendered and the surrender value has been paid to your bank account. The policy stands terminated and no further benefits are payable.',
                               'We have processed your surrender request. Your policy is now closed.'])
        sp.subjects = ['Surrender request processed', 'Policy surrendered - payout confirmation', 'Your policy has been surrendered']
    elif reason_sub == 'lapsed':
        sp.items.append((None, 'Policy Status', 'Lapsed / Terminated'))
        sp.items.append((None, 'Last premium paid for', fdate(eff - dt.timedelta(days=rng.randint(200, 500)))))
        sp.intro = rng.choice(['As the premium was not paid within the grace period and the revival period has ended, your policy has lapsed and stands terminated. No benefits are payable under the policy.',
                               'Your policy has lapsed due to non-payment of premiums and has been terminated without any value.'])
        sp.subjects = ['Policy lapsed and terminated', 'Your policy has lapsed', 'Policy status: Lapsed']
    else:
        sp.items.append((None, rng.choice(['Cancellation Date', 'Effective Date of Cancellation']), fdate(eff)))
        sp.items.append((None, rng.choice(['Refund Amount', 'Premium Refund']), money(amt_range(400, 40_000) if cur == 'INR' else amt_range(80, 2_400), cur)))
        why = {'cancel_sold': 'following the sale of your vehicle', 'freelook': 'under the free look provision',
               'cancel_request': 'as per your request'}[reason_sub]
        sp.intro = f'Your policy has been cancelled {why}. The refund, if any, will be credited to your original payment method within 7 working days.'
        sp.subjects = ['Policy cancellation confirmation', 'Your policy has been cancelled', 'Free look cancellation processed' if reason_sub == 'freelook' else 'Cancellation of policy']
    sp.outro = rng.choice(['We are sorry to see you go.', 'Thank you for being our customer.', ''])
    sp.title = 'Policy Status Letter'
    sp.hindi_core = '\u0906\u092a\u0915\u0940 \u092a\u0949\u0932\u093f\u0938\u0940 \u092c\u0902\u0926 \u0915\u0930 \u0926\u0940 \u0917\u0908 \u0939\u0948\u0964'
    sp.arabic_core = '\u062a\u0645 \u0625\u0644\u063a\u0627\u0621 \u0648\u062b\u064a\u0642\u0629 \u0627\u0644\u062a\u0623\u0645\u064a\u0646 \u0627\u0644\u062e\u0627\u0635\u0629 \u0628\u0643\u0645.'
    sp.one_head = sp.intro.split('.')[0] + '.'
    sp.subj_head = sp.subjects[0]

    def prose_core(v):
        used = set()
        s = rng.choice(['Please note the change in the status of your policy.', 'Kindly note the following.'])
        if 'policy' in v:
            s += f" Policy number: {v['policy']}."
            used.add('policy')
        return s, used

    sp.prose_core = prose_core
    generic_fns(sp, 'ended', reason_sub)
    sp.extra_tags.append(reason_sub)
    return sp, labels


def build_multi_case(cid, kind, region):
    """One mail covering two policies as a table with one row per policy.
    Labels follow the first row."""
    while True:
        ins = ins_by(region)
        if len(ins[4]) >= 2 or ins[4][0].startswith('life') or ins[4][0] == 'health':
            break
    pks = [rng.choice(ins[4]), rng.choice(ins[4])]
    sp = base_spec(ins, region, pks[0])
    cur = sp.cur
    r = rdate(D(2026, 11, 14), D(2026, 12, 20))
    sp.recv_date = r
    rows = []
    explicit0 = rng.random() < 0.7
    for j, pk in enumerate(pks):
        pno, l4 = (sp.pno_print, sp.l4) if j == 0 else policy_no(ins[5])
        lo, hi = PREMIUM_RANGES[(region, pk)]
        amt = amt_range(lo, hi)
        if kind == 'renewal_due':
            d = r + dt.timedelta(days=rng.randint(8, 30) if j == 0 else rng.randint(31, 80))
        else:
            d = r - dt.timedelta(days=rng.choice([0, 1]))
        rows.append({'pno': pno, 'l4': l4, 'plan': product(pk, explicit0 if j == 0 else True), 'pk': pk,
                     'date': d, 'amt': amt})
    ds = rng.choice(DATE_STYLES)
    head = ['Policy No.', 'Plan', 'Due Date' if kind == 'renewal_due' else 'Paid on',
            'Premium (incl. ' + tax_word(cur) + ')' if kind == 'renewal_due' else 'Amount']
    trows = [[x['pno'], x['plan'], fdate(x['date'], ds), money(x['amt'], cur)] for x in rows]
    total = sum(x['amt'] for x in rows)
    greet = rng.choice([f'Dear {sp.name},', 'Dear Customer,', f'Hello {sp.name.split()[0]},'])
    intro = ('You have more than one policy due for renewal. Please renew them on time to keep your cover continuous.'
             if kind == 'renewal_due' else 'Thank you. We have received your premium for the policies below.')
    if rng.random() < 0.5:
        widths = [max(len(head[c]), *(len(t[c]) for t in trows)) + 2 for c in range(4)]
        table = '\n'.join(['|'.join(h.ljust(w) for h, w in zip(head, widths)),
                           '+'.join('-' * w for w in widths)] +
                          ['|'.join(v.ljust(w) for v, w in zip(t, widths)) for t in trows])
        body = '\n'.join([greet, '', intro, '', table, '', f'Total: {money(total, cur)}', '',
                          f'Regards,\n{sp.brand}', '', sp.footer])
        style = 'text_header'
    else:
        th = ''.join(f'<th style="padding:6px;background:#eee;text-align:left">{esc(h)}</th>' for h in head)
        tr = ''.join('<tr>' + ''.join(f'<td style="padding:6px;border-top:1px solid #ddd">{esc(v)}</td>' for v in t) + '</tr>' for t in trows)
        tr += f'<tr><td colspan="3" style="padding:6px;text-align:right"><b>Total</b></td><td style="padding:6px"><b>{esc(money(total, cur))}</b></td></tr>'
        table = f'<table cellspacing="0" cellpadding="0" width="100%" style="border-collapse:collapse;font-size:13px"><tr>{th}</tr>{tr}</table>'
        body = html_wrap(sp.brand, greet, esc(intro), table, 'Pay online or through our app.', sp.footer)
        style = 'html_header'
    f0 = rows[0]
    exp = {'kind': kind, 'insurer': ins[0], 'insurer_aliases': ins[1]}
    if explicit0:
        exp['policy_kind'] = f0['pk']
    if kind == 'renewal_due':
        exp['renews_on'] = iso(f0['date'])
    else:
        exp['paid_on'] = iso(f0['date'])
    exp['premium_minor'] = f0['amt']
    exp['currency'] = cur
    exp['policy_last4'] = f0['l4']
    subject = ('Renewal reminder: 2 policies due' if kind == 'renewal_due' else 'Premium receipt for your policies')
    return {'id': cid, 'source': kind, 'country': region, 'tags': [style, 'multi_policy'], 'from': sp.from_hdr,
            'subject': subject, 'body': body, 'received_at': recv(r), 'expect': exp}


KEYMAP = {'policy': 'policy_last4', 'premium': 'premium_minor', 'sum': 'sum_insured_minor',
          'renews': 'renews_on', 'start': 'start_on', 'paid': 'paid_on', 'claim': 'claim_amount_minor',
          'pk': 'policy_kind'}


def finish_ins(cid, sp, labels, style):
    frm, subj, body, keys, tags = assemble(sp, style)
    check_printed(cid, subj, body, sp, keys)
    exp = dict(labels)
    for k, f in KEYMAP.items():
        if k not in keys:
            exp.pop(f, None)
    if not any(f in exp for f in ('premium_minor', 'sum_insured_minor', 'claim_amount_minor')):
        exp.pop('currency', None)
    ins = sp.ins
    exp['insurer'] = ins[0]
    exp['insurer_aliases'] = ins[1]
    order = ['kind', 'kind_alt', 'insurer', 'insurer_aliases', 'policy_kind', 'renews_on', 'start_on',
             'paid_on', 'premium_minor', 'currency', 'sum_insured_minor', 'policy_last4', 'claim_status',
             'claim_amount_minor', 'end_reason']
    exp = {k: exp[k] for k in order if k in exp}
    return {
        'id': cid, 'source': labels['kind'], 'country': sp.region,
        'tags': tags + sp.extra_tags, 'from': frm, 'subject': subj, 'body': body,
        'received_at': recv(sp.recv_date), 'expect': exp,
    }


def gen_insurance_positives():
    plan = []
    for sub, region, n in [('health', 'IN', 7), ('health', 'AE', 3), ('motor', 'AE', 4), ('motor', 'IN', 3),
                           ('life_due', 'IN', 4), ('life_due', 'AE', 1), ('grace', 'IN', 2), ('revival', 'IN', 2),
                           ('home', 'AE', 1), ('travel', 'AE', 1)]:
        plan += [('renewal_due', sub, region)] * n
    for sub, region, n in [('receipt', 'IN', 11), ('autodebit', 'IN', 4), ('receipt', 'AE', 5), ('autodebit', 'AE', 1),
                           ('installment', 'IN', 2), ('installment', 'AE', 1)]:
        plan += [('premium_paid', sub, region)] * n
    for sub, region, n in [('health', 'IN', 5), ('term', 'IN', 2), ('term', 'AE', 1), ('savings', 'IN', 2),
                           ('motor', 'AE', 3), ('motor', 'IN', 2), ('travel', 'AE', 1), ('travel', 'IN', 1),
                           ('home', 'AE', 1), ('renewed', 'IN', 1), ('renewed', 'AE', 1)]:
        plan += [('policy_issued', sub, region)] * n
    for sub, region, n in [('submitted', 'IN', 2), ('submitted', 'AE', 2), ('info_requested', 'IN', 3),
                           ('info_requested', 'AE', 1), ('approved', 'IN', 2), ('approved', 'AE', 2),
                           ('paid', 'IN', 3), ('paid', 'AE', 2), ('rejected', 'IN', 2), ('rejected', 'AE', 1)]:
        plan += [('claim_update', sub, region)] * n
    for sub, region, n in [('surrendered', 'IN', 3), ('freelook', 'IN', 1), ('cancel_sold', 'AE', 2),
                           ('cancel_request', 'AE', 1), ('lapsed', 'IN', 3)]:
        plan += [('policy_ended', sub, region)] * n
    plan += [('multi', 'renewal_due', 'IN'), ('multi', 'renewal_due', 'AE'), ('multi', 'premium_paid', 'IN'),
             ('multi', 'premium_paid', 'AE')]
    rng.shuffle(plan)
    cases = []
    for i, (kind, sub, region) in enumerate(plan, 1):
        cid = f'ins5-{i:03d}'
        if kind == 'multi':
            cases.append(build_multi_case(cid, sub, region))
            continue
        sp, labels = {'renewal_due': build_renewal, 'premium_paid': build_paid, 'policy_issued': build_issued,
                      'claim_update': build_claim, 'policy_ended': build_ended}[kind](sub, region)
        allowed = None
        if kind == 'policy_ended':
            allowed = [s for s in INS_STYLES if s not in ('subject_only', 'oneliner')]
        style = pick_style(region, allowed)
        cases.append(finish_ins(cid, sp, labels, style))
    return cases


# --------------------------------------------------------------------------
# Insurance hard negatives
# --------------------------------------------------------------------------

def neg(source, frm, subject, body, rdate_, tags=None, country=None):
    c = {'source': source, 'tags': (tags or []) + [source[4:]], 'from': frm, 'subject': subject,
         'body': body, 'received_at': recv(rdate_), 'expect': None}
    if country:
        c['country'] = country
    return c


def R():
    return rdate(D(2026, 11, 14), D(2026, 12, 22))


def ins_negatives():
    out = []
    for _ in range(2):  # quotes
        ins = ins_by('AE', 'motor')
        q = amt_range(1_400, 5_200)
        v = rng.choice(VEHICLES)
        out.append(neg('neg_quote', f'{ins[0]} <quotes@{ins[3]}>', f'Your motor insurance quote: {aed(q)}',
                       f'Hi {person("AE").split()[0]},\n\nThanks for requesting a quote for your {v}.\n\nQuote reference: Q-{digits(8)}\n'
                       f'Comprehensive cover: {aed(q)} (incl. VAT)\nThird party only: {aed(round(q * 0.45))}\nSum insured: {aed(rng.randint(40, 200) * 100_000)}\n'
                       f'This quote is valid until {fdate(R() + dt.timedelta(days=30))}. Buy now to start your cover from tomorrow.\n\n{footer_ae(ins[0])}', R(), country='AE'))
        ins = ins_by('IN', 'health')
        out.append(neg('neg_quote', f'{ins[0]} <sales@{ins[3]}>', 'Your health insurance quote is ready',
                       f'Dear Customer,\n\nBased on the details shared, here is your personalised quote:\n\n'
                       + render_kv([(None, 'Plan', product('health')), (None, 'Members', '2 Adults + 1 Child'),
                                    (None, 'Sum Insured', lakh_words(rng.choice([10, 15, 25]) * 100_000 * 100)),
                                    (None, '1 year premium', inr(amt_range(14_000, 32_000))),
                                    (None, '2 year premium (save 7.5%)', inr(amt_range(26_000, 60_000))),
                                    (None, 'Quote valid till', fdate(R() + dt.timedelta(days=15)))])
                       + f'\n\nComplete your purchase in 3 easy steps.\n\n{footer_in(ins[0])}', R(), country='IN'))
    for _ in range(2):  # promos
        ins = ins_by('IN', 'health')
        out.append(neg('neg_promo', f'{ins[0]} <offers@{ins[3]}>', rng.choice(['Upgrade your cover to Rs. 1 Crore today!', 'Last chance: 20% off on Super Top-up']),
                       html_wrap(ins[0], 'Dear Customer,', 'Medical inflation is rising at 14% a year. Is your cover enough?',
                                 html_kv_table([(None, 'Cover', 'Rs. 1 Crore'), (None, 'Premium starting', f'Rs. {rng.randint(599, 999)}/month*'),
                                                (None, 'Offer valid till', fdate(D(2027, 1, 31)))]), 'Buy now.', footer_in(ins[0])), R(), country='IN'))
        ins = ins_by('AE')
        out.append(neg('neg_promo', f'{ins[0]} <marketing@{ins[3]}>', 'Travelling this winter? Get covered from AED 39',
                       f'Winter holidays are here!\nAnnual multi-trip cover from AED 299 a year, single trip from AED 39.\nMedical cover up to USD 500,000. COVID-19 cover included.\n'
                       f'Use code WINTER26 before {fdate(D(2027, 1, 15))}.\n\n{footer_ae(ins[0])}', R(), country='AE'))
    for _ in range(2):  # hospital / pharmacy bills
        r = R()
        out.append(neg('neg_hospital_bill', 'Aster Pharmacy <ereceipt@asterpharmacy.ae>', 'Your Aster e-receipt',
                       f'Invoice No: AP{digits(9)}\nDate: {fdate(r)}\nPatient: {person("AE")}\nInsurance: {rng.choice(["Daman", "GIG Gulf", "Sukoon"])} - Member ID {digits(12)}\n\n'
                       f'Gross amount: AED {rng.randint(150, 900)}.00\nCovered by insurance: AED {rng.randint(100, 600)}.00\nCo-pay paid by patient: AED {rng.randint(10, 80)}.00\n\nGet well soon!', r, country='AE'))
        out.append(neg('neg_hospital_bill', 'Manipal Hospitals <billing@manipalhospitals.com>', 'Final bill - IP No ' + digits(7),
                       f'Dear Patient,\nPlease find your final inpatient bill.\nTotal bill: {inr(amt_range(40_000, 2_00_000))}\nTPA / Insurer: {ins_by("IN", "health")[0]}\n'
                       f'Amount approved by TPA (cashless): {inr(amt_range(30_000, 1_50_000))}\nAmount payable by patient: {inr(amt_range(2_000, 30_000))}\nDate of discharge: {fdate(R())}\n', r, country='IN'))
    for _ in range(2):  # otp
        ins = ins_by()
        out.append(neg('neg_otp', f'{ins[0]} <otp@{ins[3]}>', 'One Time Password for login',
                       f'{digits(6)} is your OTP to log in to the {ins[0]} customer portal. It is valid for 10 minutes. Do not share it with anyone, including our employees. Policy servicing helpline: {"1800-" + digits(3) + "-" + digits(4) if ins[2] == "IN" else "800 " + digits(4)}.', R()))
    for _ in range(2):  # kyc
        ins = ins_by('IN')
        out.append(neg('neg_kyc', f'{ins[0]} <service@{ins[3]}>', 'Update your KYC to avoid service disruption',
                       f'Dear Policyholder,\n\nAs per IRDAI guidelines, please update your KYC and CKYC number for your policy {mask(*policy_no(ins[5]))}.\nUpload PAN and Aadhaar before {fdate(D(2027, 1, 31))}.\nPayouts above Rs. 50,000/- require updated KYC.\n\n{footer_in(ins[0])}', R(), country='IN'))
    for _ in range(2):  # network update
        ins = ins_by(None, 'health')
        out.append(neg('neg_network_update', f'{ins[0]} <updates@{ins[3]}>', 'Changes to our network hospitals',
                       f'Dear Member,\nWith effect from {fdate(D(2027, 1, 1))} the following providers will be added to / removed from the cashless network for your plan:\n'
                       + '\n'.join(f'- {h}' for h in rng.sample(HOSPITALS_IN + HOSPITALS_AE, 3))
                       + f'\nFor queries call {"1800 " + digits(3) + " " + digits(4) if ins[2] == "IN" else "800 " + digits(4)}.', R(), country=ins[2]))
    for _ in range(2):  # newsletter
        ins = ins_by()
        out.append(neg('neg_newsletter', f'{ins[0]} <newsletter@{ins[3]}>', rng.choice(['Your December wellness newsletter', '5 ways to stay healthy this winter']),
                       f'In this issue:\n1. Why a Rs. 10 lakh cover is no longer enough\n2. Diabetes: know your numbers (HbA1c below 5.7%)\n3. Claim settlement ratio of 98.6% in FY 2025-26\n'
                       f'4. Walk 10,000 steps and earn up to 15% renewal discount\n\nUnsubscribe | Privacy policy', R()))
    for _ in range(2):  # card statement with an insurance line
        r = R()
        out.append(neg('neg_card_statement', rng.choice(['HDFC Bank Credit Cards <emailstatements.cards@hdfcbank.net>', 'Emirates NBD <statements@emiratesnbd.com>']),
                       f'Your credit card statement for {MONTH[r.month - 1]} {r.year}',
                       f'Statement date: {fdate(r)}\nPayment due date: {fdate(r + dt.timedelta(days=20))}\nTotal amount due: {rng.choice([inr(amt_range(20_000, 90_000)), aed(amt_range(2_000, 9_000))])}\n\n'
                       f'Transactions:\n{fdate(r - dt.timedelta(days=12), "dmon")}  {rng.choice(["STAR HEALTH INSURANCE CHENNAI", "SUKOON INSURANCE DUBAI", "HDFC LIFE PREMIUM"])}  {rng.randint(3, 40)},{rng.randint(100, 999)}.00\n'
                       f'{fdate(r - dt.timedelta(days=9), "dmon")}  AMAZON  1,249.00\n{fdate(r - dt.timedelta(days=4), "dmon")}  CARREFOUR  312.50', r))
    for _ in range(2):  # loan EMI with insurer-like brand
        r = R()
        out.append(neg('neg_loan_emi', 'LIC Housing Finance <emi@lichousing.com>', 'EMI due reminder',
                       f'Dear Customer,\nYour home loan EMI of {inr(amt_range(18_000, 65_000))} for loan account {digits(10)} is due on {fdate(r + dt.timedelta(days=5))}.\nPlease keep sufficient balance in your account.\nOutstanding principal: {inr(amt_range(12_00_000, 60_00_000))}', r, country='IN'))
        out.append(neg('neg_loan_emi', 'Bajaj Finserv <noreply@bajajfinserv.in>', 'EMI paid successfully',
                       f'Your EMI of {inr(amt_range(2_000, 12_000))} for loan {digits(12)} has been received on {fdate(r)}. Next EMI due: {fdate(add_months(r, 1))}.', r, country='IN'))
    for _ in range(2):  # sip
        r = R()
        out.append(neg('neg_sip', 'ICICI Prudential Mutual Fund <service@icicipruamc.com>', 'SIP instalment processed',
                       f'Dear Investor,\nYour SIP of {inr(amt_range(2_000, 25_000))} in ICICI Prudential Bluechip Fund - Direct Growth (Folio {digits(8)}/{digits(2)}) has been processed on {fdate(r)}.\nUnits allotted: {rng.randint(20, 400)}.{digits(3)} at NAV {rng.randint(60, 120)}.{digits(4)}.\nNext instalment: {fdate(add_months(r, 1))}.', r, country='IN'))
    for _ in range(2):  # HR enrolment
        r = R()
        out.append(neg('neg_hr_enrolment', 'People Team <hr@example-employer.com>', 'Action needed: group medical insurance enrolment 2027',
                       f'Hi all,\n\nOur group medical plan with {ins_by(None, "health")[0]} renews on {fdate(D(2027, 1, 1))}. The enrolment window closes on {fdate(D(2026, 12, 31))}.\n'
                       f'Add dependants in the portal. Employee premium is fully paid by the company; dependant top-up costs {rng.choice(["Rs. 4,500/- per year", "AED 1,850 per year"])}.\nSum insured remains {rng.choice(["Rs. 5 Lakh", "AED 1,000,000"])} per family.\n\nThanks,\nPeople Team', r))
    for _ in range(2):  # survey
        ins = ins_by()
        out.append(neg('neg_survey', f'{ins[0]} <feedback@{ins[3]}>', 'How was your claim experience?',
                       f'Dear Customer,\nYour recent interaction with us is now closed. On a scale of 0 to 10, how likely are you to recommend {ins[0]}?\n[0] [1] [2] [3] [4] [5] [6] [7] [8] [9] [10]\nIt takes only 2 minutes. Survey closes on {fdate(R() + dt.timedelta(days=10))}.', R()))
    for _ in range(2):  # travel upsell from airline / booking
        r = R()
        out.append(neg('neg_travel_upsell', 'Emirates <do-not-reply@emirates.email>', 'Your booking is confirmed - add travel insurance',
                       f'Booking reference {"".join(rng.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(6))}\nDubai (DXB) to Kochi (COK) on {fdate(r + dt.timedelta(days=20))}\nTotal fare: {aed(amt_range(1_400, 3_800))}\n\n'
                       f'Protect your trip: add travel insurance for just AED {rng.randint(45, 120)}. Covers medical expenses up to USD 150,000.', r, country='AE'))
    for _ in range(2):  # benefit illustration (proposal stage)
        ins = ins_by('IN', 'life_savings')
        out.append(neg('neg_illustration', f'{ins[0]} <advisor@{ins[3]}>', 'Benefit illustration for your proposal',
                       f'Dear {person("IN")},\nAs discussed, please find the benefit illustration for {product("life_savings")}.\n\nAnnual premium: {inr(amt_range(50_000, 2_00_000))}\nPremium paying term: 10 years\nSum assured: {lakh_words(rng.choice([10, 15, 20]) * 100_000 * 100)}\n'
                       f'Illustrative maturity value @8%: {inr(amt_range(15_00_000, 40_00_000))}\nIllustrative maturity value @4%: {inr(amt_range(9_00_000, 20_00_000))}\n\nThese are not guaranteed. Proposal not yet submitted.\n\n{footer_in(ins[0])}', R(), country='IN'))
    for _ in range(2):  # event / webinar
        ins = ins_by()
        out.append(neg('neg_event', f'{ins[0]} <events@{ins[3]}>', 'Webinar: Planning for your child\'s future',
                       f'Join our free webinar on {fdate(R() + dt.timedelta(days=12), "weekday")} at 7:30 PM.\nSpeakers: certified financial planners.\nLearn how a Rs. 50 lakh goal needs only Rs. 12,500/- a month.\nRegister now - limited to 500 seats.', R()))
    for _ in range(2):  # recruitment
        out.append(neg('neg_recruit', 'LIC Agency Recruitment <agency@licagent-careers.in>', 'Become an insurance advisor - earn Rs. 50,000/month',
                       f'Work part time and earn commissions on every policy and renewal premium you bring in.\nAttend our orientation on {fdate(R() + dt.timedelta(days=7))}. IRDAI exam fee Rs. 750/- reimbursed.', R(), country='IN'))
    for _ in range(2):  # annual statement info
        ins = ins_by('IN', 'life_savings')
        out.append(neg('neg_annual_statement_info', f'{ins[0]} <statements@{ins[3]}>', 'Your annual policy statement is available',
                       f'Dear Customer,\nYour annual statement for the financial year 2025-26 for policy {mask(*policy_no(ins[5]))} is now available in your account.\nLog in to view fund value, units and premium paid certificate under section 80C.\n\n{footer_in(ins[0])}', R(), country='IN'))
    for _ in range(2):  # other renewals
        r = R()
        out.append(neg('neg_other_renewal', rng.choice(['GoDaddy <renewals@godaddy.com>', 'Gold\'s Gym JLT <members@goldsgym.ae>']),
                       rng.choice(['Your domain renews soon', 'Membership renewal reminder']),
                       f'Your {rng.choice(["domain example-family.com", "annual gym membership"])} expires on {fdate(r + dt.timedelta(days=14))}.\nRenewal price: {rng.choice([aed(amt_range(1_500, 4_800)), "USD 21.99"])}.\nAuto renewal is ON. Card ending {last4_digits()} will be charged.', r))
        out.append(neg('neg_other_renewal', 'RTA Dubai <noreply@rta.ae>', 'Vehicle registration renewal reminder',
                       f'Dear Customer,\nThe registration of vehicle {plate("AE")} expires on {fdate(r + dt.timedelta(days=21))}.\nPlease make sure the vehicle has a valid insurance policy and passed technical inspection before renewing.\nRenewal fees: AED 400. Pay via the RTA app.', r, country='AE'))
    for _ in range(2):  # aggregators
        out.append(neg('neg_aggregator', 'Policybazaar <noreply@policybazaar.com>', 'Compare and save up to 25% on your car insurance renewal',
                       f'Your car insurance with your current insurer may be expiring soon. Compare 20+ insurers.\n'
                       + render_kv([(None, 'Insurer A', inr(amt_range(6_000, 9_000))), (None, 'Insurer B', inr(amt_range(6_000, 9_000))), (None, 'Insurer C', inr(amt_range(6_000, 9_000)))])
                       + f'\nPrices valid till {fdate(R() + dt.timedelta(days=7))}. Call 1800-208-8787.', R(), country='IN'))
    for _ in range(2):  # bancassurance pitch
        out.append(neg('neg_bank_bancassurance', rng.choice(['Axis Bank <offers@axisbank.com>', 'Mashreq <offers@mashreqbank.com>']), 'Pre-approved life cover for you',
                       f'Dear Customer,\nYou are pre-approved for a term life cover of {rng.choice(["Rs. 1 Crore", "AED 1,000,000"])} with no medicals.\nPremium as low as {rng.choice(["Rs. 490/month", "AED 95/month"])}. Apply in net banking before {fdate(D(2027, 1, 31))}.\nInsurance is underwritten by the partner insurer.', R()))
    for _ in range(2):  # appointments / health checks
        ins = ins_by(None, 'health')
        out.append(neg('neg_appointment', f'{ins[0]} <wellness@{ins[3]}>', 'Your free annual health check-up is scheduled',
                       f'Dear Member,\nYour complimentary health check-up is booked at {rng.choice(HOSPITALS_IN + HOSPITALS_AE)} on {fdate(R() + dt.timedelta(days=6))} at 8:30 AM.\nPlease fast for 10-12 hours. Appointment ID: HC{digits(8)}.', R()))
    for _ in range(2):  # warranty / device protection
        r = R()
        out.append(neg('neg_warranty', 'Sharaf DG <care@sharafdg.com>', 'Your extended warranty is registered',
                       f'Thank you for purchasing Sharaf DG Protect for your iPhone 17 Pro.\nWarranty ID: W{digits(9)}\nCoverage: {fdate(r)} to {fdate(add_years(r, 2))}\nPlan price: {aed(amt_range(299, 899))}\nTo make a repair claim, visit any store.', r, country='AE'))
    for _ in range(2):  # flight delay compensation / airline claim
        r = R()
        out.append(neg('neg_airline_claim', 'IndiGo Customer Care <noreply@goindigo.in>', 'Your refund claim has been processed',
                       f'Dear Customer,\nYour refund claim for PNR {"".join(rng.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(6))} has been approved.\nRefund amount: {inr(amt_range(2_000, 9_000))} will be credited in 7 working days.\nClaim reference: {digits(9)}', r, country='IN'))
    for _ in range(2):  # tax saving reminder
        out.append(neg('neg_tax_reminder', 'ClearTax <hello@cleartax.in>', 'Save up to Rs. 46,800 in tax before 31 March',
                       f'Invest under section 80C (up to Rs. 1,50,000/-) and 80D (health insurance premium up to Rs. 25,000/- or Rs. 50,000/- for senior citizens).\nDeadline: {fdate(D(2027, 3, 31))}. File your ITR with us.', R(), country='IN'))
    for _ in range(2):  # rewards / wellness points
        ins = ins_by('IN', 'health')
        out.append(neg('neg_rewards', f'{ins[0]} <rewards@{ins[3]}>', 'You earned wellness points!',
                       f'Congratulations! {rng.randint(200, 1500)} wellness points have been credited for walking {rng.randint(150, 400)},000 steps in November.\nPoints balance: {rng.randint(1500, 9000)}. Redeem points for up to 30% discount on your next renewal premium.', R(), country='IN'))
    for _ in range(2):  # utility bill / telco (renewal-looking)
        r = R()
        out.append(neg('neg_utility', rng.choice(['DEWA <noreply@dewa.gov.ae>', 'du <billing@du.ae>']), 'Your bill is ready',
                       f'Account number: {digits(10)}\nBill date: {fdate(r)}\nAmount due: {aed(amt_range(180, 1_400))}\nDue date: {fdate(r + dt.timedelta(days=15))}\nPay via the app to avoid disconnection.', r, country='AE'))
    for _ in range(2):  # proposal underwriting / medical test appointment
        ins = ins_by('IN', 'life_term')
        out.append(neg('neg_proposal_pending', f'{ins[0]} <newbusiness@{ins[3]}>', 'Medical test scheduled for your proposal',
                       f'Dear Customer,\nThank you for choosing {product("life_term")}. Your proposal no. {digits(10)} is under underwriting.\nA home medical test is scheduled on {fdate(R() + dt.timedelta(days=4))} between 7 AM and 9 AM.\nOnce underwriting is complete, we will issue your policy.', R(), country='IN'))
    for _ in range(2):  # credit shield statement from bank
        out.append(neg('neg_credit_shield', 'ADCB <alerts@adcb.com>', 'Credit Shield charge on your card',
                       f'Dear Customer,\nA Credit Shield fee of {aed(amt_range(20, 160))} has been charged to your card ending {last4_digits()} on {fdate(R())}. Credit Shield covers your outstanding balance up to AED 250,000 in case of death or disability.', R(), country='AE'))
    for _ in range(2):  # mixed language marketing
        ins = ins_by('IN', 'health')
        out.append(neg('neg_promo', f'{ins[0]} <offers@{ins[3]}>', '\u0938\u094d\u0935\u093e\u0938\u094d\u0925\u094d\u092f \u092c\u0940\u092e\u093e - special offer',
                       '\u092a\u094d\u0930\u093f\u092f \u0917\u094d\u0930\u093e\u0939\u0915, \u0938\u093f\u0930\u094d\u092b Rs. 699/- \u092a\u094d\u0930\u0924\u093f \u092e\u093e\u0939 \u092e\u0947\u0902 Rs. 10 Lakh \u0915\u093e \u0915\u0935\u0930\u0964 '
                       f'Buy a new family floater before {fdate(D(2027, 1, 31))} and get 10% off. Sum insured up to Rs. 1 Crore.\n\n{footer_in(ins[0])}', R(), tags=['hindi_first'], country='IN'))
        ins = ins_by('AE', 'motor')
        out.append(neg('neg_promo', f'{ins[0]} <offers@{ins[3]}>', '\u0639\u0631\u0636 \u062e\u0627\u0635 | Special motor offer',
                       '\u0627\u062d\u0635\u0644 \u0639\u0644\u0649 \u062e\u0635\u0645 20% \u0639\u0644\u0649 \u062a\u0623\u0645\u064a\u0646 \u0627\u0644\u0633\u064a\u0627\u0631\u0627\u062a \u0627\u0644\u062c\u062f\u064a\u062f. '
                       f'Get 20% off a new motor policy from AED 1,250. Offer ends {fdate(D(2027, 1, 20))}.\n\n{footer_ae(ins[0])}', R(), tags=['arabic_first'], country='AE'))
    for _ in range(2):  # insurer blog / explainer
        ins = ins_by()
        out.append(neg('neg_explainer', f'{ins[0]} <learn@{ins[3]}>', 'What is a sum insured? A simple guide',
                       'Sum insured is the maximum amount your insurer pays in a policy year. Example: with a Rs. 5 lakh sum insured and a hospital bill of Rs. 6,20,000/-, you pay Rs. 1,20,000/-. '
                       f'Renewal premium usually rises at ages 36, 41 and 46. Grace period for renewal is 30 days.\n\nRead more on our blog.', R()))
    return out


# --------------------------------------------------------------------------
# FD advices
# --------------------------------------------------------------------------

# name, aliases, country (None = only when the mail says), domain, sender local parts
BANKS = [
    ('State Bank of India', ['state bank of india', 'sbi'], 'IN', 'sbi.co.in'),
    ('HDFC Bank', ['hdfc bank', 'hdfc'], 'IN', 'hdfcbank.net'),
    ('ICICI Bank', ['icici bank', 'icici'], 'IN', 'icicibank.com'),
    ('Axis Bank', ['axis bank', 'axis'], 'IN', 'axisbank.com'),
    ('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'IN', 'kotak.com'),
    ('IDFC FIRST Bank', ['idfc first', 'idfc'], 'IN', 'idfcfirstbank.com'),
    ('Federal Bank', ['federal bank', 'federal'], 'IN', 'federalbank.co.in'),
    ('South Indian Bank', ['south indian bank'], 'IN', 'sib.co.in'),
    ('Bank of Baroda', ['bank of baroda', 'baroda'], 'IN', 'bankofbaroda.co.in'),
    ('Canara Bank', ['canara bank', 'canara'], 'IN', 'canarabank.com'),
    ('IndusInd Bank', ['indusind bank', 'indusind'], 'IN', 'indusind.com'),
    ('AU Small Finance Bank', ['au small finance', 'au bank'], 'IN', 'aubank.in'),
    ('Punjab National Bank', ['punjab national bank', 'pnb'], 'IN', 'pnb.co.in'),
    ('Emirates NBD', ['emirates nbd', 'enbd'], 'AE', 'emiratesnbd.com'),
    ('Abu Dhabi Commercial Bank', ['abu dhabi commercial bank', 'adcb'], 'AE', 'adcb.com'),
    ('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'AE', 'bankfab.com'),
    ('Mashreq', ['mashreq'], 'AE', 'mashreq.com'),
    ('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'AE', 'dib.ae'),
    ('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'AE', 'adib.ae'),
    ('RAKBANK', ['rakbank', 'rak bank'], 'AE', 'rakbank.ae'),
    ('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'AE', 'cbd.ae'),
    ('Emirates Islamic', ['emirates islamic'], 'AE', 'emiratesislamic.ae'),
    ('HSBC', ['hsbc'], None, 'hsbc.ae'),
    ('Standard Chartered', ['standard chartered'], None, 'sc.com'),
]
ISLAMIC = {'Dubai Islamic Bank', 'Abu Dhabi Islamic Bank', 'Emirates Islamic'}


def fd_footer(bank, country):
    if country == 'IN':
        pieces = [
            f'Deposits are insured by DICGC up to Rs. 5,00,000/- per depositor per bank.',
            f'For assistance call 1800 {digits(3)} {digits(4)} (toll free) or {rng.choice(["022", "044", "080"])}-{digits(8)}.',
            f'Senior citizens get an additional 0.50% p.a. FD rates up to {rng.choice(["7.40", "7.75", "7.90", "8.05"])}% p.a. for {rng.choice([400, 444, 555, 777])} days* - book now in net banking.',
            'TDS at 10% applies if interest exceeds Rs. 50,000 in a financial year (Rs. 1,00,000 for senior citizens). Submit Form 15G/15H if eligible.',
            'Never share your OTP, PIN, CVV or password with anyone. The bank never asks for these.',
            f'{bank} | CIN: L{rng.randint(65000, 65999)}MH{rng.randint(1990, 2005)}PLC{digits(6)} | \u00a9 2026',
        ]
    else:
        pieces = [
            f'{bank} is licensed by the Central Bank of the UAE.',
            f'Call us on 600 {digits(2)} {digits(4)} or +971 4 {digits(3)} {digits(4)} from abroad.',
            f'Fixed deposit rates up to {rng.choice(["4.25", "4.50", "4.75", "5.00"])}% p.a. on new money for {rng.choice([6, 12, 13])} months. Terms apply.',
            'Profit rates are indicative and subject to change. Islamic products are approved by the Internal Sharia Supervision Committee.',
            'Beware of fraud: we will never ask for your card PIN, OTP or online banking password.',
            '\u0644\u0644\u0627\u0633\u062a\u0641\u0633\u0627\u0631\u0627\u062a \u064a\u0631\u062c\u0649 \u0627\u0644\u0627\u062a\u0635\u0627\u0644 \u0628\u0645\u0631\u0643\u0632 \u0627\u0644\u0627\u062a\u0635\u0627\u0644.',
        ]
    return '\n'.join(rng.sample(pieces, rng.randint(3, len(pieces))))


def fd_rate(country, cur, islamic=False, senior=False):
    if cur == 'USD':
        r = rng.randint(80, 108) * 5
    elif country == 'IN':
        r = rng.randint(125, 162) * 5
    else:
        r = rng.randint(65, 102) * 5
    if senior:
        r += 50
    return r


def rate_txt(bps):
    whole, frac = divmod(bps, 100)
    s = rng.choice([f'{whole}.{frac:02d}', f'{bps / 100:g}' if bps % 10 == 0 else f'{whole}.{frac:02d}'])
    return rng.choice([f'{s}% p.a.', f'{s} %', f'{s}% per annum', f'{s}%', f'{s} % p.a.'])


def fd_maturity(principal, bps, days, country, cumulative=True):
    if country == 'IN' and cumulative:
        q = days / 91.25
        return int(round(principal * (1 + bps / 40000) ** q / 100)) * 100
    return int(round(principal * (1 + bps / 10000 * days / 365) / 100)) * 100 if country == 'IN' else \
        int(round(principal * (1 + bps / 10000 * days / 365)))


def deposit_no(country):
    l4 = last4_digits()
    style = rng.random()
    if style < 0.35:
        s = 'XXXXXXXX' + l4 if country == 'IN' else 'XXXXXX' + l4
    elif style < 0.55:
        s = '*' * rng.randint(6, 9) + l4
    elif style < 0.8:
        s = str(rng.randint(1, 9)) + digits(rng.randint(9, 12)) + l4
    else:
        s = 'XX' + l4
    return s, l4


def fd_spec(kind, sub):
    if sub in ('nre', 'fcnr', 'tax_saver', 'senior', 'in', 'corp'):
        country = 'IN'
    else:
        country = 'AE'
    pool = [b for b in BANKS if (b[2] == country) or (b[2] is None and country == 'AE' and sub == 'global')]
    if sub == 'islamic':
        pool = [b for b in BANKS if b[0] in ISLAMIC]
    elif sub == 'global':
        pool = [b for b in BANKS if b[2] is None]
    elif country == 'AE':
        pool = [b for b in BANKS if b[2] == 'AE' and b[0] not in ISLAMIC]
    bank = rng.choice(pool)
    cur = 'USD' if sub in ('fcnr', 'usd') else ('INR' if country == 'IN' else 'AED')
    if sub == 'global':
        cur = rng.choice(['AED', 'USD'])
    label_country = bank[2] is not None
    brand = bank[0]
    if sub == 'global' and rng.random() < 0.5:
        brand = bank[0] + rng.choice([' UAE', ' Bank Middle East Limited, UAE'])
        label_country = True
    user = person(country)
    sp = Spec(brand=brand, region=country, name=user, user=user, evidence={}, cur=cur, bank=bank)
    local = rng.choice(['alerts', 'noreply', 'customercare', 'deposits', 'estatement', 'donotreply', 'info'])
    sp.from_hdr = rng.choice([f'{brand} <{local}@{bank[3]}>', f'{local}@{bank[3]}', f'"{bank[0]} Alerts" <{local}@{bank[3]}>'])
    sp.footer = fd_footer(brand, country)
    islamic = bank[0] in ISLAMIC
    senior = sub == 'senior'
    if cur == 'INR':
        principal = rng.choice([rng.randint(25, 999) * 1000, rng.randint(1, 50) * 100_000, rng.randint(10_000, 4_00_000)]) * 100
    elif cur == 'AED':
        principal = rng.choice([rng.randint(10, 500) * 1000, rng.randint(25_000, 900_000)]) * 100
    else:
        principal = rng.choice([rng.randint(5, 250) * 1000, rng.randint(5_000, 120_000)]) * 100
    bps = fd_rate(country, cur, islamic, senior)
    days = rng.choice([91, 180, 181, 270, 365, 366, 390, 400, 444, 555, 730, 1095, 1825]) if sub != 'tax_saver' else 1826
    if country == 'AE':
        days = rng.choice([30, 90, 91, 180, 182, 365, 366, 730])
    cumulative = rng.random() < 0.6
    sp.extra_tags.append(sub)
    return sp, country, cur, principal, bps, days, cumulative, islamic, label_country


def build_fd(kind, sub):
    sp, country, cur, principal, bps, days, cumulative, islamic, label_country = fd_spec(kind, sub)
    senior = sub == 'senior'
    bank = sp.bank
    labels = {'kind': {'renewal_notice': 'renewed'}.get(kind, kind)}
    if kind == 'renewal_notice':
        labels['kind_alt'] = 'matured'
    r = rdate(D(2026, 11, 12), D(2026, 12, 22))
    sp.recv_date = r
    dno, l4 = deposit_no(country)
    dword = rng.choice(['Wakala Deposit', 'Islamic Term Deposit', 'Mudaraba Term Deposit']) if islamic else \
        {'nre': 'NRE Fixed Deposit', 'fcnr': 'FCNR(B) Deposit', 'tax_saver': 'Tax Saver Fixed Deposit (5 year lock-in)',
         'senior': 'Senior Citizen Fixed Deposit'}.get(sub, rng.choice(['Fixed Deposit', 'Term Deposit', 'Fixed Deposit (Cumulative)' if cumulative else 'Fixed Deposit (Quarterly payout)', 'FD']))
    rate_lab = rng.choice(['Expected Profit Rate', 'Anticipated Profit Rate (p.a.)']) if islamic else rng.choice(
        ['Rate of Interest', 'Interest Rate (p.a.)', 'ROI', 'Rate of Interest (% p.a.)', 'Interest rate'])
    dno_lab = rng.choice(['Deposit Account No.', 'FD Account Number', 'Deposit No.', 'FD No.', 'Term Deposit Account', 'TDR No.' if bank[0] == 'State Bank of India' else 'Deposit Number'])
    mat_lab = rng.choice(['Maturity Date', 'Date of Maturity', 'Matures on', 'Due Date'])
    amt_lab_mat = rng.choice(['Maturity Amount', 'Maturity Value', 'Amount on Maturity', 'Expected maturity amount' if islamic else 'Maturity Proceeds'])
    if kind == 'opened':
        start = r - dt.timedelta(days=rng.randint(0, 2))
        mat = start + dt.timedelta(days=days)
        mamt = fd_maturity(principal, bps, days, country, cumulative)
        sp.items += [('last4', dno_lab, dno), (None, 'Deposit Type', dword),
                     ('principal', rng.choice(['Deposit Amount', 'Principal Amount', 'Amount', 'Principal']), money(principal, cur)),
                     ('rate', rate_lab, rate_txt(bps)),
                     ('start', rng.choice(['Value Date', 'Date of Deposit', 'Start Date', 'Opening Date', 'Booking Date']), fdate(start)),
                     (None, 'Tenure', rng.choice([f'{days} days', f'{days} Days', f'{days // 365} Year(s) {days % 365} Day(s)'])),
                     ('matures', mat_lab, fdate(mat))]
        labels.update(principal_minor=principal, rate_bps=bps, start_on=iso(start), matures_on=iso(mat), last4=l4)
        if rng.random() < 0.75:
            sp.items.append(('mat_amt', amt_lab_mat, money(mamt, cur)))
            labels['maturity_amount_minor'] = mamt
        if not cumulative and country == 'IN':
            sp.items.append((None, 'Interest Payout', rng.choice(['Quarterly', 'Monthly'])))
        if senior:
            sp.items.append((None, 'Additional rate for senior citizen', '0.50% (included above)'))
        sp.items.append((None, rng.choice(['Maturity Instruction', 'On maturity']), rng.choice(['Auto renew principal and interest', 'Credit to linked account', 'Renew principal, pay interest'])))
        sp.items.append((None, rng.choice(['Linked Account', 'Debited from A/c', 'Operative account']), 'XXXXXX' + last4_digits()))
        if rng.random() < 0.4:
            sp.items.append((None, 'Nominee', f'{rng.choice(IN_FIRST)} {sp.name.split()[-1]}'))
        sp.intro = rng.choice([f'Thank you for opening a {dword} with us. Your deposit has been booked successfully.',
                               'Your fixed deposit is now active. Here is your deposit advice.',
                               'We are pleased to confirm the booking of your deposit as per the details below.',
                               'Congratulations! Your new deposit has been placed.'])
        sp.subjects = ['Fixed Deposit booking confirmation', 'Your deposit advice', 'FD opened successfully',
                       f'{dword} - Confirmation of booking', 'Term Deposit Confirmation', 'Deposit Advice']
        sp.one_head = rng.choice(['FD opened:', 'Deposit booked.', 'Your deposit is booked.'])
    elif kind == 'renewed':
        start = r - dt.timedelta(days=rng.randint(0, 3))
        mat = start + dt.timedelta(days=days)
        old_bps = bps + rng.choice([-50, -25, 25, 40, 60])
        mamt = fd_maturity(principal, bps, days, country, cumulative)
        sp.items += [('last4', dno_lab, dno), (None, 'Deposit Type', dword),
                     ('principal', rng.choice(['Renewed Amount', 'Renewal Amount', 'Principal (after renewal)', 'Deposit Amount']), money(principal, cur)),
                     (None, rng.choice(['Previous Rate', 'Old rate of interest']), rate_txt(old_bps)),
                     ('rate', rng.choice(['New Rate of Interest', 'Applicable Rate', 'Renewal Rate']) if not islamic else 'Expected Profit Rate', rate_txt(bps)),
                     ('start', rng.choice(['Renewal Date', 'Renewed on', 'Effective Date']), fdate(start)),
                     ('matures', rng.choice(['New Maturity Date', 'Maturity Date', 'Next Maturity']), fdate(mat))]
        labels.update(principal_minor=principal, rate_bps=bps, start_on=iso(start), matures_on=iso(mat), last4=l4)
        if rng.random() < 0.6:
            sp.items.append(('mat_amt', amt_lab_mat, money(mamt, cur)))
            labels['maturity_amount_minor'] = mamt
        if rng.random() < 0.5:
            sp.items.append((None, 'Interest earned in previous term', money(round(principal * 0.06), cur)))
        sp.intro = rng.choice(['Your fixed deposit has been renewed automatically as per your maturity instruction.',
                               'Your deposit matured and has been renewed for a further period.',
                               'This is to confirm the renewal of your term deposit.'])
        sp.subjects = ['Fixed Deposit renewed', 'Auto renewal of your deposit', 'Deposit renewal advice', 'Your FD has been renewed']
        sp.one_head = rng.choice(['FD renewed:', 'Your deposit was renewed.'])
    elif kind == 'matured':
        mat = r - dt.timedelta(days=rng.randint(0, 2))
        start = mat - dt.timedelta(days=days)
        mamt = fd_maturity(principal, bps, days, country, cumulative)
        sp.items += [('last4', dno_lab, dno), ('principal', rng.choice(['Principal Amount', 'Original Deposit', 'Deposit Amount']), money(principal, cur))]
        labels.update(principal_minor=principal, matures_on=iso(mat), maturity_amount_minor=mamt, last4=l4)
        if rng.random() < 0.5:
            sp.items.append(('rate', rate_lab, rate_txt(bps)))
            labels['rate_bps'] = bps
        if rng.random() < 0.4:
            sp.items.append(('start', 'Date of Deposit', fdate(start)))
            labels['start_on'] = iso(start)
        sp.items += [('matures', mat_lab, fdate(mat)),
                     (None, rng.choice(['Interest Earned', 'Gross Interest', 'Profit Earned' if islamic else 'Interest Amount']), money(mamt - principal, cur))]
        if country == 'IN' and rng.random() < 0.5:
            sp.items.append((None, 'TDS Deducted', money(round((mamt - principal) * 0.1), cur)))
        sp.items += [('mat_amt', rng.choice(['Maturity Amount Credited', 'Maturity Proceeds', 'Amount Credited', 'Maturity Value']), money(mamt, cur)),
                     (None, rng.choice(['Credited to', 'Proceeds credited to A/c']), 'XXXXXXXX' + last4_digits())]
        sp.intro = rng.choice(['Your fixed deposit has matured and the proceeds have been credited to your account.',
                               'Your term deposit reached maturity today. As per your instruction, the deposit has been closed and paid out.',
                               'We wish to inform you that your deposit has matured.'])
        sp.subjects = ['Fixed Deposit matured', 'Maturity of your deposit', 'Deposit maturity advice', 'Your FD has matured - proceeds credited']
        sp.one_head = rng.choice(['FD matured.', 'Deposit matured:'])
    elif kind == 'closed':
        start = r - dt.timedelta(days=rng.randint(60, 300))
        mat = start + dt.timedelta(days=max(days, 365))
        close = r - dt.timedelta(days=rng.randint(0, 2))
        sp.items += [('last4', dno_lab, dno), ('principal', rng.choice(['Principal Amount', 'Deposit Amount', 'Original Principal']), money(principal, cur))]
        labels.update(principal_minor=principal, last4=l4)
        if rng.random() < 0.6:
            sp.items.append(('start', rng.choice(['Date of Opening', 'Deposit Date', 'Value Date']), fdate(start)))
            labels['start_on'] = iso(start)
        if rng.random() < 0.4:
            sp.items.append(('matures', 'Original Maturity Date', fdate(mat)))
            labels['matures_on'] = iso(mat)
        if rng.random() < 0.5:
            sp.items.append(('rate', rng.choice(['Contracted Rate', 'Booked Rate of Interest', 'Rate of Interest']), rate_txt(bps)))
            labels['rate_bps'] = bps
        else:
            sp.items.append((None, 'Rate applied after premature penalty', rate_txt(bps - 100)))
            sp.items.append((None, 'Penalty', '1.00%'))
            sp.extra_tags.append('penalty_rate')
        sp.items += [(None, rng.choice(['Closure Date', 'Date of Premature Closure', 'Closed on']), fdate(close)),
                     (None, rng.choice(['Amount Paid', 'Net Proceeds', 'Closure Proceeds']), money(principal + round(principal * 0.02), cur)),
                     (None, 'Credited to', 'XXXXXX' + last4_digits())]
        sp.intro = rng.choice(['As requested, your fixed deposit has been closed before maturity and the proceeds credited to your account.',
                               'Your premature withdrawal request has been processed. The deposit is now closed.',
                               'Your deposit has been closed. Premature closure charges were applied as per the terms.'])
        sp.subjects = ['Premature closure of Fixed Deposit', 'Deposit closed', 'FD closure confirmation', 'Your deposit has been closed']
        sp.one_head = rng.choice(['FD closed:', 'Deposit closed prematurely.'])
    else:  # renewal_notice
        mat = r + dt.timedelta(days=rng.randint(3, 21))
        start = mat - dt.timedelta(days=days)
        mamt = fd_maturity(principal, bps, days, country, cumulative)
        sp.items += [('last4', dno_lab, dno), ('principal', rng.choice(['Deposit Amount', 'Principal', 'Amount']), money(principal, cur))]
        labels.update(principal_minor=principal, matures_on=iso(mat), last4=l4)
        if rng.random() < 0.5:
            sp.items.append(('start', 'Date of Deposit', fdate(start)))
            labels['start_on'] = iso(start)
        if rng.random() < 0.6:
            sp.items.append(('rate', rng.choice(['Current Rate', 'Rate of Interest', 'Existing ROI']) if not islamic else 'Expected Profit Rate', rate_txt(bps)))
            labels['rate_bps'] = bps
        sp.items.append(('matures', mat_lab, fdate(mat)))
        if rng.random() < 0.6:
            sp.items.append(('mat_amt', amt_lab_mat, money(mamt, cur)))
            labels['maturity_amount_minor'] = mamt
        sp.items.append((None, 'Maturity Instruction', rng.choice(['Auto renewal for the same tenure at the prevailing rate',
                                                                   'Renew principal and interest for same period', 'Automatic rollover'])))
        sp.intro = rng.choice(['Your deposit is maturing soon and will be renewed automatically for the same period at the rate applicable on the date of maturity.',
                               'This is an advance intimation that your fixed deposit will mature shortly and will be auto-renewed as per your standing instruction.',
                               'Your term deposit will roll over on maturity. If you wish to change the instruction, contact us at least 2 working days before maturity.'])
        sp.subjects = ['Your FD is maturing soon', 'Advance intimation: maturity and auto renewal of deposit', 'Deposit maturity reminder',
                       'Upcoming auto-renewal of your term deposit']
        sp.one_head = rng.choice(['FD maturing soon:', 'Advance maturity intimation.'])
    labels['currency'] = cur
    if label_country:
        labels['country'] = sp.region
    labels['bank'] = sp.bank[0]
    labels['bank_aliases'] = sp.bank[1]
    sp.outro = rng.choice(['Please contact your branch for any discrepancy within 15 days.', 'This is a system generated advice and does not require a signature.',
                           'Thank you for banking with us.', ''])
    sp.title = 'Deposit Advice'

    def prose(v):
        used = set()
        s = rng.choice(['Key details:', 'In brief:', 'Summary of your deposit:'])
        bits = []
        for k, t in [('last4', 'Deposit no. {}'), ('principal', 'amount {}'), ('rate', 'rate {}'), ('start', 'from {}'),
                     ('matures', 'maturing on {}'), ('mat_amt', 'maturity amount {}')]:
            if k in v and rng.random() < 0.8:
                bits.append(t.format(v[k]))
                used.add(k)
        return s + ' ' + ', '.join(bits) + '.', used

    def hindi(v):
        return ('\u092a\u094d\u0930\u093f\u092f \u0917\u094d\u0930\u093e\u0939\u0915, \u0906\u092a\u0915\u0940 \u0938\u093e\u0935\u0927\u093f \u091c\u092e\u093e (FD) \u0915\u093e \u0935\u093f\u0935\u0930\u0923 \u0928\u0940\u091a\u0947 \u0926\u093f\u092f\u093e \u0917\u092f\u093e \u0939\u0948\u0964 '
                + (f"\u0930\u093e\u0936\u093f {v['principal']}" if 'principal' in v else '')
                + (f", \u092a\u0930\u093f\u092a\u0915\u094d\u0935\u0924\u093e \u0924\u093f\u0925\u093f {v['matures']}" if 'matures' in v else '') + '\u0964')

    def arabic(v):
        return ('\u0639\u0645\u064a\u0644\u0646\u0627 \u0627\u0644\u0639\u0632\u064a\u0632\u060c \u0625\u0644\u064a\u0643\u0645 \u062a\u0641\u0627\u0635\u064a\u0644 \u0627\u0644\u0648\u062f\u064a\u0639\u0629 \u0644\u0623\u062c\u0644. '
                + (f"\u0627\u0644\u0645\u0628\u0644\u063a {v['principal']}" if 'principal' in v else '')
                + (f" \u062a\u0627\u0631\u064a\u062e \u0627\u0644\u0627\u0633\u062a\u062d\u0642\u0627\u0642 {v['matures']}" if 'matures' in v else '') + '.')

    def oneliner(v):
        keys = set()
        s = f'Dear Customer, {sp.one_head}'
        for k, t in [('last4', ' A/c {}'), ('principal', ' for {}'), ('rate', ' @ {}'), ('start', ' w.e.f. {}'),
                     ('matures', '. Maturity date {}'), ('mat_amt', ', maturity amount {}')]:
            if k in v and (k in ('last4', 'principal') or rng.random() < 0.8):
                s += t.format(v[k])
                keys.add(k)
        return s + f'. -{sp.bank[0]}', keys

    def subject_only(v):
        keys = set()
        s = sp.one_head
        for k, t in [('last4', ' {}'), ('principal', ' {}'), ('rate', ' @ {}'), ('matures', ' maturing {}')]:
            if k in v:
                s += t.format(v[k])
                keys.add(k)
        return s, keys

    sp.prose, sp.hindi, sp.arabic, sp.oneliner, sp.subject_only = prose, hindi, arabic, oneliner, subject_only
    return sp, labels


FD_KEYMAP = {'principal': 'principal_minor', 'rate': 'rate_bps', 'start': 'start_on', 'matures': 'matures_on',
             'mat_amt': 'maturity_amount_minor', 'last4': 'last4'}


def gen_fd_positives():
    plan = []
    for kind, subs in [('opened', ['in'] * 8 + ['nre'] * 3 + ['tax_saver', 'senior', 'senior', 'fcnr', 'ae', 'ae', 'ae', 'ae', 'islamic', 'islamic', 'usd', 'global', 'global']),
                       ('renewed', ['in'] * 5 + ['nre', 'ae', 'ae', 'ae', 'islamic', 'usd', 'global', 'fcnr', 'senior']),
                       ('matured', ['in'] * 5 + ['nre', 'tax_saver', 'ae', 'ae', 'ae', 'islamic', 'global', 'usd', 'senior']),
                       ('closed', ['in'] * 5 + ['nre', 'ae', 'ae', 'islamic', 'global', 'senior']),
                       ('renewal_notice', ['in'] * 6 + ['nre', 'fcnr', 'ae', 'ae', 'ae', 'islamic', 'islamic', 'usd', 'global', 'senior'])]:
        plan += [(kind, s) for s in subs]
    rng.shuffle(plan)
    cases = []
    for i, (kind, sub) in enumerate(plan, 1):
        cid = f'dep5-{i:03d}'
        sp, labels = build_fd(kind, sub)
        style = rng.choice(['text_kv'] * 6 + ['html_kv'] * 4 + ['html_header'] * 2 + ['pdf'] * 2 + ['prose'] * 3 +
                           ['bullets', 'text_header', 'forwarded', 'forwarded', 'oneliner', 'oneliner', 'subject_only',
                            'quoted_reply'] + (['hindi_mix'] if sp.region == 'IN' else ['arabic_mix']))
        frm, subj, body, keys, tags = assemble(sp, style)
        check_printed(cid, subj, body, sp, keys)
        exp = dict(labels)
        for k, f in FD_KEYMAP.items():
            if k not in keys:
                exp.pop(f, None)
        if not any(f in exp for f in ('principal_minor', 'maturity_amount_minor')):
            exp.pop('currency', None)
        if 'country' in exp and sp.bank[2] is None and 'UAE' not in (frm + subj + body):
            exp.pop('country')
        order = ['kind', 'kind_alt', 'bank', 'bank_aliases', 'country', 'currency', 'principal_minor', 'rate_bps',
                 'start_on', 'matures_on', 'maturity_amount_minor', 'last4']
        exp = {k: exp[k] for k in order if k in exp}
        cases.append({'id': cid, 'source': kind, 'tags': tags + sp.extra_tags, 'from': frm, 'subject': subj,
                      'body': body, 'received_at': recv(sp.recv_date), 'expect': exp})
    return cases


def fd_negatives():
    out = []
    INB = [b for b in BANKS if b[2] == 'IN']
    AEB = [b for b in BANKS if b[2] == 'AE']

    def b_in():
        return rng.choice(INB)

    def b_ae():
        return rng.choice(AEB)

    for _ in range(3):  # interest credit
        b = b_in()
        r = R()
        out.append(neg('neg_interest_credit', f'{b[0]} <alerts@{b[3]}>', 'Interest credited to your account',
                       f'Dear Customer, quarterly interest of {inr(amt_range(800, 40_000))} on your Fixed Deposit XXXX{last4_digits()} has been credited to your Savings A/c XXXX{last4_digits()} on {fdate(r)}. TDS deducted: {inr(amt_range(0, 2_000))}. Deposit continues till {fdate(r + dt.timedelta(days=rng.randint(100, 600)))}.', r, country='IN'))
    for _ in range(3):  # recurring deposit
        b = rng.choice(INB + AEB)
        r = R()
        cur = 'INR' if b[2] == 'IN' else 'AED'
        out.append(neg('neg_recurring_deposit', f'{b[0]} <alerts@{b[3]}>', rng.choice(['Recurring Deposit opened', 'RD instalment debited']),
                       f'Dear Customer,\nYour Recurring Deposit account XXXXXX{last4_digits()} has been {rng.choice(["opened", "debited for the monthly instalment"])}.\n'
                       + render_kv([(None, 'Monthly instalment', money(amt_range(1_000, 25_000) if cur == 'INR' else amt_range(500, 5_000), cur)),
                                    (None, 'Rate of interest', rate_txt(fd_rate(b[2], cur))), (None, 'Tenure', f'{rng.choice([12, 24, 36, 60])} months'),
                                    (None, 'Maturity date', fdate(add_months(r, rng.choice([12, 24, 36])))),
                                    (None, 'Maturity value', money(amt_range(15_000, 9_00_000) if cur == 'INR' else amt_range(6_000, 200_000), cur))]), r, country=b[2]))
    for _ in range(3):  # rate promo
        b = rng.choice(INB + AEB)
        cur = 'INR' if b[2] == 'IN' else 'AED'
        out.append(neg('neg_rate_promo', f'{b[0]} <offers@{b[3]}>', rng.choice(['Earn up to 8.05% p.a. on Fixed Deposits', 'Special FD rates for you', 'Lock in high rates before they fall']),
                       html_wrap(b[0], 'Dear Customer,', 'Grow your savings with our special tenure deposit.',
                                 html_header_table([(None, 'Tenure', '444 days'), (None, 'Regular', rate_txt(fd_rate(b[2], cur))),
                                                    (None, 'Senior citizen', rate_txt(fd_rate(b[2], cur, senior=True))),
                                                    (None, 'Min. deposit', money(10_000_00 if cur == 'INR' else 25_000_00, cur))]),
                                 f'Offer valid till {fdate(D(2027, 1, 31))}. Book in 2 minutes on the app.', fd_footer(b[0], b[2])), R(), country=b[2]))
    for _ in range(2):  # rate revision
        b = rng.choice(INB + AEB)
        out.append(neg('neg_rate_revision', f'{b[0]} <info@{b[3]}>', 'Revision in deposit interest rates',
                       f'Dear Customer,\nWith effect from {fdate(R() + dt.timedelta(days=3))} the interest rates on fixed deposits below Rs. 3 crore are revised:\n'
                       f'7 to 45 days: 3.50%\n1 year to 15 months: 6.70%\n2 to 3 years: 7.00%\n5 years and above: 6.50%\nExisting deposits are not affected and continue at the contracted rate till maturity.', R(), country=b[2]))
    for _ in range(2):  # TDS certificate
        b = b_in()
        out.append(neg('neg_tds_certificate', f'{b[0]} <tds@{b[3]}>', 'Form 16A - TDS certificate for Q2 FY 2026-27',
                       f'Dear Customer,\nPlease find attached the TDS certificate (Form 16A) for interest on your deposits for July to September 2026.\nTotal interest paid/credited: {inr(amt_range(20_000, 3_00_000))}\nTDS deducted: {inr(amt_range(2_000, 30_000))}\nPAN: XXXXX{digits(4)}X\nThe password is your PAN in capital letters followed by your date of birth.', R(), country='IN'))
    for _ in range(2):  # form 15G
        b = b_in()
        out.append(neg('neg_form15g', f'{b[0]} <alerts@{b[3]}>', 'Submit Form 15G/15H to avoid TDS',
                       f'Dear Customer,\nIf your total income is below the taxable limit, submit Form 15G (or 15H for senior citizens) for FY 2026-27 before {fdate(D(2027, 1, 15))} to avoid TDS on fixed deposit interest above Rs. 50,000/-.\nSubmit through net banking in 2 minutes.', R(), country='IN'))
    for _ in range(2):  # lien marked
        b = rng.choice(INB + AEB)
        cur = 'INR' if b[2] == 'IN' else 'AED'
        out.append(neg('neg_lien_marked', f'{b[0]} <alerts@{b[3]}>', 'Lien marked on your deposit',
                       f'Dear Customer, a lien of {money(amt_range(50_000, 5_00_000) if cur == "INR" else amt_range(10_000, 200_000), cur)} has been marked on your deposit XXXX{last4_digits()} on {fdate(R())} against your credit card / overdraft facility. The deposit cannot be withdrawn till the lien is removed.', R(), country=b[2]))
    for _ in range(2):  # loan / OD against FD
        b = b_in()
        out.append(neg('neg_loan_against_fd', f'{b[0]} <loans@{b[3]}>', 'Overdraft against Fixed Deposit sanctioned',
                       f'Dear Customer,\nYour overdraft limit of {inr(amt_range(50_000, 9_00_000))} against FD XXXXXXXX{last4_digits()} is now active.\nInterest on OD: 2% above the FD rate (i.e. {rate_txt(fd_rate("IN", "INR") + 200)}).\nLimit valid till {fdate(R() + dt.timedelta(days=300))}.', R(), country='IN'))
    for _ in range(2):  # booking failed
        b = rng.choice(INB + AEB)
        cur = 'INR' if b[2] == 'IN' else 'AED'
        out.append(neg('neg_booking_failed', f'{b[0]} <alerts@{b[3]}>', 'Fixed deposit request could not be processed',
                       f'Dear Customer, your request to open a fixed deposit of {money(amt_range(25_000, 5_00_000) if cur == "INR" else amt_range(10_000, 200_000), cur)} on {fdate(R())} could not be completed due to insufficient balance. No amount has been debited. Please try again.', R(), country=b[2]))
    for _ in range(2):  # bond allotment
        r = R()
        out.append(neg('neg_bond_allotment', 'RBI Retail Direct <noreply@rbiretaildirect.org.in>', 'Allotment of Government Security',
                       f'Dear Investor,\nYou have been allotted {rng.randint(10, 200)} units of 7.18% GS 2037 (ISIN IN0020240{digits(3)}) in the auction dated {fdate(r)}.\nAmount debited: {inr(amt_range(10_000, 2_00_000))}\nCoupon is paid half-yearly. Maturity: 2037.', r, country='IN'))
    for _ in range(2):  # corporate FD ad
        out.append(neg('neg_corporate_fd_ad', rng.choice(['Bajaj Finance <fd@bajajfinserv.in>', 'Shriram Finance <deposits@shriramfinance.in>']), 'Earn 8.60% p.a. on Fixed Deposits - rated AAA',
                       f'Invest from Rs. 15,000. Tenures 12 to 60 months. Senior citizens earn up to 0.40% extra.\nIllustration: Rs. 5,00,000 for 3 years at 8.60% grows to Rs. 6,40,875/-.\nOffer valid till {fdate(D(2027, 1, 31))}. Apply online.', R(), country='IN'))
    for _ in range(2):  # statement
        b = rng.choice(INB + AEB)
        cur = 'INR' if b[2] == 'IN' else 'AED'
        r = R()
        out.append(neg('neg_statement', f'{b[0]} <estatement@{b[3]}>', f'Your account statement for {MONTH[(r.month - 2) % 12]} {r.year}',
                       f'Dear Customer,\nYour monthly statement is attached. Password: first 4 letters of your name + DDMM of birth.\n\nRelationship summary as on {fdate(r)}:\nSavings: {money(amt_range(5_000, 9_00_000), cur)}\nFixed Deposits (3): {money(amt_range(1_00_000, 40_00_000), cur)}\nLoans: {money(0, cur)}', r, country=b[2]))
    for _ in range(2):  # salary
        b = b_ae()
        r = R()
        out.append(neg('neg_salary', f'{b[0]} <alerts@{b[3]}>', 'Salary credited',
                       f'Your account XXXX{last4_digits()} has been credited with AED {rng.randint(9, 60)},{rng.randint(100, 999)}.00 on {fdate(r)}. Ref: SALARY DEC 2026. Available balance AED {rng.randint(10, 90)},{rng.randint(100, 999)}.50. Earn 4.25% p.a. on a fixed deposit - book now.', r, country='AE'))
    for _ in range(2):  # otp
        b = rng.choice(INB + AEB)
        out.append(neg('neg_otp', f'{b[0]} <otp@{b[3]}>', 'OTP for fixed deposit booking',
                       f'{digits(6)} is the OTP to confirm your fixed deposit booking of {rng.choice([inr(amt_range(10_000, 5_00_000)), aed(amt_range(10_000, 200_000))])}. Valid for 5 minutes. Do not share it with anyone.', R(), country=b[2]))
    for _ in range(2):  # instruction change
        b = rng.choice(INB + AEB)
        out.append(neg('neg_instruction_change', f'{b[0]} <alerts@{b[3]}>', 'Maturity instruction updated',
                       f'Dear Customer, the maturity instruction for your deposit XXXXXX{last4_digits()} has been changed to "{rng.choice(["Close and credit to savings", "Renew principal only", "Auto renew principal and interest"])}" on {fdate(R())}. If you did not request this, call us immediately.', R(), country=b[2]))
    for _ in range(2):  # nomination
        b = b_in()
        out.append(neg('neg_nomination', f'{b[0]} <alerts@{b[3]}>', 'Nomination registered for your deposit',
                       f'Dear Customer, nomination in favour of {rng.choice(IN_FIRST)} (relationship: {rng.choice(["Spouse", "Mother", "Son"])}) has been registered for your Fixed Deposit XXXX{last4_digits()} on {fdate(R())}.', R(), country='IN'))
    for _ in range(2):  # FMP maturity (mutual fund)
        r = R()
        out.append(neg('neg_fmp_maturity', 'HDFC Mutual Fund <service@hdfcfund.com>', 'Maturity of HDFC FMP 1124D Series 46',
                       f'Dear Investor,\nThe scheme HDFC Fixed Maturity Plan 1124D Series 46 matured on {fdate(r)}.\nRedemption proceeds of {inr(amt_range(50_000, 9_00_000))} for {rng.randint(1000, 90000)}.{digits(3)} units (NAV {rng.randint(10, 14)}.{digits(4)}) have been paid to your bank account.\nFolio: {digits(8)}', r, country='IN'))
    for _ in range(2):  # NCD redemption
        r = R()
        out.append(neg('neg_ncd_redemption', 'NSDL e-Services <alerts@nsdl.co.in>', 'Redemption of debentures credited',
                       f'Dear Investor,\nRedemption amount of {inr(amt_range(10_000, 2_00_000))} for 9.25% Muthoot Fincorp NCD (ISIN INE549K07{digits(3)}) maturing on {fdate(r)} has been credited to your bank account. Final interest also paid.', r, country='IN'))
    for _ in range(2):  # secured card against FD
        b = b_in()
        out.append(neg('neg_fd_card', f'{b[0]} <cards@{b[3]}>', 'Your FD-backed credit card is approved',
                       f'Congratulations! Your secured credit card with a limit of {inr(amt_range(20_000, 2_00_000))} (90% of your fixed deposit) is approved. Card ending {last4_digits()} will be delivered in 7 days. The FD continues to earn interest at {rate_txt(fd_rate("IN", "INR"))}.', R(), country='IN'))
    for _ in range(2):  # PPF / small savings
        out.append(neg('neg_ppf', 'India Post <noreply@indiapost.gov.in>', 'PPF account maturity reminder',
                       f'Dear Customer, your PPF account {digits(10)} completes 15 years on {fdate(R() + dt.timedelta(days=60))}. You may close it or extend in blocks of 5 years. Current rate: 7.1% p.a. compounded yearly. Balance: {inr(amt_range(5_00_000, 40_00_000))}.', R(), country='IN'))
    for _ in range(2):  # sukuk profit
        b = rng.choice([x for x in AEB])
        out.append(neg('neg_sukuk_profit', f'{b[0]} <wealth@{b[3]}>', 'Profit distribution on your sukuk holding',
                       f'Dear Client, a periodic profit of USD {rng.randint(200, 4000)}.{digits(2)} on DIB Sukuk 5.25% 2029 (ISIN XS2{digits(9)}) was credited to your account on {fdate(R())}. Next distribution date: {fdate(D(2027, 6, 15))}.', R(), country='AE'))
    for _ in range(2):  # calculator result
        b = rng.choice(INB + AEB)
        cur = 'INR' if b[2] == 'IN' else 'AED'
        p = amt_range(50_000, 10_00_000, 0) if cur == 'INR' else amt_range(10_000, 300_000, 0)
        out.append(neg('neg_fd_calculator', f'{b[0]} <noreply@{b[3]}>', 'Your FD calculator results',
                       f'Here is what you asked for:\nIf you invest {money(p, cur)} for 1 year at {rate_txt(fd_rate(b[2], cur))}, your estimated maturity amount will be {money(round(p * 1.07), cur)}.\nThis is an illustration only. Open your FD now.', R(), country=b[2]))
    for _ in range(2):  # savings rate change
        b = rng.choice(INB + AEB)
        out.append(neg('neg_savings_rate', f'{b[0]} <info@{b[3]}>', 'Change in savings account interest rate',
                       f'Dear Customer, effective {fdate(D(2027, 1, 1))} the interest rate on savings balances above {rng.choice(["Rs. 10 lakh", "AED 100,000"])} will be {rate_txt(rng.choice([250, 300, 325, 350]))}. Fixed deposit rates remain unchanged.', R(), country=b[2]))
    return out


# --------------------------------------------------------------------------
# Depository CAS texts (synthetic NSDL / CDSL layouts)
# --------------------------------------------------------------------------

def isin_check(body11):
    s = ''.join(str(int(c, 36)) for c in body11)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
        total += d // 10 + d % 10
    return str((10 - total % 10) % 10)


def make_isin(prefix, typ):
    """prefix: 'INE' corporate, 'INF' fund, 'IN00' GoI, 'IN15'.. state; typ: security type digits."""
    while True:
        if prefix == 'INE':
            body = 'INE' + ''.join(rng.choice('0123456789') for _ in range(3)) + rng.choice('ABCDEFGHJK') + typ + \
                rng.choice('0123456789ABCDE') + rng.choice('0123456789')
        elif prefix == 'INF':
            body = 'INF' + ''.join(rng.choice('0123456789') for _ in range(3)) + rng.choice('ABCKMN') + '01' + \
                rng.choice('0123456789ABCDEFGH') + rng.choice('ABCDEFGHJKLMNPQRSTUVWXYZ')
        else:
            body = prefix + '20' + str(rng.randint(15, 26)) + digits(3)
        if len(body) == 11:
            return body + isin_check(body)


def rupees(minor, grouping='in'):
    r, p = divmod(minor, 100)
    return (group_in(r) if grouping == 'in' else f'{r:,}') + f'.{p:02d}'


def val(units, price_minor):
    return int(round(units * price_minor))


EQUITY_NAMES = ['KAVERI TEXTILE MILLS LIMITED', 'SAHYADRI AGRO FOODS LTD', 'TRIVENI CABLES LIMITED',
                'NORTHSTAR PHARMA LIMITED', 'MALABAR LOGISTICS LTD', 'DECCAN AUTO COMPONENTS LTD',
                'ARAVALLI CEMENT LIMITED', 'COROMANDEL SOFTWARE LTD', 'VINDHYA POWER LTD']


def eq(name):
    return {'isin': make_isin('INE', '01'), 'name': name, 'units': rng.randint(5, 600),
            'price': rng.randint(40, 4800) * 100 + rng.choice([0, 25, 50, 75, 5, 85]), 'fv': rng.choice([1, 2, 5, 10]) * 100}


def mf(name):
    return {'isin': make_isin('INF', '01'), 'name': name, 'units': round(rng.uniform(40, 9000), 3),
            'price': rng.randint(10, 380) * 100 + rng.randint(0, 99)}


def bond(sec, name, units, price, coupon, fv=None, mat=None, myear=None, perpetual=False):
    isin = {'corporateBond': lambda: make_isin('INE', rng.choice(['07', '08'])),
            'government': lambda: make_isin(rng.choice(['IN00', 'IN15', 'IN19', 'IN22']) if 'SDL' in name else 'IN00', ''),
            'goldBond': lambda: make_isin('IN00', '')}[sec]()
    h = {'isin': isin, 'security': sec, 'name': name, 'units': units, 'price': price,
         'value_minor': val(units, price), 'coupon_bps': coupon}
    if fv is not None:
        h['face_value_minor'] = fv
    if mat is not None:
        h['matures_on'] = iso(mat)
    if myear is not None:
        h['maturity_year'] = myear
    if perpetual:
        h['perpetual'] = True
    return h


def label_of(h):
    out = {k: h[k] for k in ('isin', 'security', 'units', 'value_minor', 'coupon_bps', 'face_value_minor',
                             'matures_on', 'maturity_year', 'perpetual') if k in h}
    return out


def nsdl_header(name, start, end, cas_id):
    return [
        'NSDL',
        'National Securities Depository Limited',
        'CONSOLIDATED ACCOUNT STATEMENT',
        f'CAS ID : {cas_id}',
        f'Statement for the period from {fdate(start, "dmon")} to {fdate(end, "dmon")}',
        '',
        name.upper(),
        f'FLAT NO {rng.randint(101, 1804)}, {rng.choice(["SOBHA DAFFODIL", "PRESTIGE SHANTINIKETAN", "LODHA PALAVA", "EMAAR CREEK"])}',
        f'{rng.choice(["BENGALURU 560102", "MUMBAI 421204", "KOCHI 682030", "DUBAI UAE"])}',
        f'PAN : XXXXX{digits(4)}X   Mobile : +91 XXXXXX{digits(4)}   Email : x****@example.com',
        '',
        'This statement is sent to you as you hold demat account(s) with NSDL / CDSL depository participants and / or mutual fund folios.',
        'In case of any discrepancy, please contact your Depository Participant within 30 days.',
        '',
    ]


def cdsl_header(name, end, start):
    return [
        'Central Depository Services (India) Limited',
        'CDSL',
        'CONSOLIDATED ACCOUNT STATEMENT (CAS)',
        f'FOR THE PERIOD {start.strftime("%d-%m-%Y")} TO {end.strftime("%d-%m-%Y")}',
        '',
        f'Name : {name.upper()}',
        f'PAN  : XXXXX{digits(4)}X',
        f'Address : {rng.randint(1, 99)}, {rng.choice(["MG ROAD", "ANNA SALAI", "LINKING ROAD", "AL BARSHA 1"])}, {rng.choice(["PUNE 411001", "CHENNAI 600002", "MUMBAI 400050", "DUBAI"])}',
        '',
        'Dear Investor, the consolidated statement below lists your holdings and transactions across depositories and mutual funds.',
        '',
    ]


def gen_cas():
    samples = []
    files = {}

    # 1. NSDL with sections, pipes ------------------------------------------------
    name = person('IN')
    start, end = D(2026, 11, 1), D(2026, 11, 30)
    eqs = [eq(n) for n in rng.sample(EQUITY_NAMES, 3)]
    mfs = [mf('BLUECREST CORPORATE BOND FUND - DIRECT PLAN - GROWTH'), mf('ASHOKA GILT FUND - DIRECT - IDCW')]
    b1 = bond('corporateBond', '8.45% SAHYADRI HOUSING FINANCE LIMITED SR-III NCD', 40, 101_235, 845, 100_000, D(2029, 3, 15))
    b2 = bond('corporateBond', '9.10% PRAGATI BANK LTD BASEL III AT1 PERPETUAL BOND', 2, 1_00_412_00, 910, 1_00_00_000, perpetual=True)
    g1 = bond('government', '7.18% GOVERNMENT OF INDIA 2034', 300, 10_142, 718, 10_000, myear=2034)
    g2 = bond('government', '7.32% KARNATAKA SDL 2036', 150, 10_088, 732, 10_000, D(2036, 8, 24))
    s1 = bond('goldBond', 'SOVEREIGN GOLD BOND 2.50% 2023-24 SR-IV', 12, 7_684_50, 250, mat=D(2032, 2, 20))
    L = nsdl_header(name, start, end, f'AB{digits(8)}')
    total = sum(val(e['units'], e['price']) for e in eqs) + sum(h['value_minor'] for h in [b1, b2, g1, g2, s1])
    L += ['Summary of value of holdings', f'As on {fdate(end, "dmon")}',
          'Account Type | Account Details | No. of ISINs | Value in \u20b9',
          f'NSDL Demat Account | DP ID: IN30{digits(4)} Client ID: {digits(8)} | {len(eqs) + 5} | {rupees(total)}',
          f'Mutual Fund Folios | {len(mfs)} folios | {len(mfs)} | {rupees(sum(val(m["units"], m["price"]) for m in mfs))}',
          f'Grand Total | | | {rupees(total + sum(val(m["units"], m["price"]) for m in mfs))}', '',
          f'NSDL Demat Account   DP Name : {rng.choice(["ZERODHA BROKING LTD", "HDFC SECURITIES LTD", "ICICI SECURITIES LTD"])}', '',
          'Equities (E)',
          'ISIN | Stock Symbol | Company Name | Face Value (\u20b9) | No. of Shares | Market Price (\u20b9) | Value (\u20b9)']
    for e in eqs:
        L.append(f"{e['isin']} | {e['name'].split()[0][:8]} | {e['name']} | {rupees(e['fv'])} | {e['units']} | {rupees(e['price'])} | {rupees(val(e['units'], e['price']))}")
    L += [f'Sub Total | | | | | | {rupees(sum(val(e["units"], e["price"]) for e in eqs))}', '',
          'Corporate Bonds (CB)',
          'ISIN | ISIN Description | Coupon Rate | Maturity Date | Face Value per bond (\u20b9) | No. of Bonds | Market Price (\u20b9) | Value (\u20b9)',
          f"{b1['isin']} | {b1['name']} | 8.45% | 15-Mar-2029 | {rupees(100_000)} | {b1['units']} | {rupees(b1['price'])} | {rupees(b1['value_minor'])}",
          f"{b2['isin']} | {b2['name']} | 9.10% | Perpetual (call date 22-Dec-2028) | {rupees(1_00_00_000)} | {b2['units']} | {rupees(b2['price'])} | {rupees(b2['value_minor'])}",
          '',
          'Government Securities (GS)',
          'ISIN | Security Name | Coupon | Maturity | Face Value (\u20b9) | No. of Units | Market Price (\u20b9) | Value (\u20b9)',
          f"{g1['isin']} | {g1['name']} | 7.18 | 2034 | 100.00 | {g1['units']} | {rupees(g1['price'])} | {rupees(g1['value_minor'])}",
          f"{g2['isin']} | {g2['name']} | 7.32 | 24-Aug-2036 | 100.00 | {g2['units']} | {rupees(g2['price'])} | {rupees(g2['value_minor'])}",
          f"{s1['isin']} | {s1['name']} | 2.50 | 20-Feb-2032 | - | {s1['units']} (grams) | {rupees(s1['price'])} | {rupees(s1['value_minor'])}",
          '',
          'Mutual Fund Folios (F)',
          'Scheme Name | ISIN | Folio No. | Closing Units | NAV (\u20b9) | Value (\u20b9)']
    for m in mfs:
        L.append(f"{m['name']} | {m['isin']} | {digits(8)}/{digits(2)} | {m['units']:.3f} | {rupees(m['price'])} | {rupees(val(m['units'], m['price']))}")
    L += ['', 'Notes: Market prices are as on the last trading day of the month. Values of bonds not traded are at face value.',
          'NSDL does not guarantee the accuracy of prices. Toll free: 1800 1020 990.', 'Page 4 of 4']
    files['cas5_01_nsdl_sections.txt'] = '\n'.join(L)
    samples.append({'id': 'cas5_01_nsdl_sections', 'depository': 'nsdl', 'statement_date': iso(end),
                    'holdings': [label_of(h) for h in [b1, b2, g1, g2, s1]], 'equities': len(eqs), 'funds': len(mfs),
                    'tags': ['nsdl', 'pipes', 'perpetual', 'sdl', 'sgb', 'bond_fund_skipped'], 'file': 'cas/cas5_01_nsdl_sections.txt'})

    # 2. CDSL holding statement, fixed width, wrapped names --------------------------
    name = person('IN')
    start, end = D(2026, 10, 1), D(2026, 10, 31)
    eqs = [eq(n) for n in rng.sample(EQUITY_NAMES, 2)]
    c1 = bond('corporateBond', '8.75% SHRINIVAS FINANCE LTD NCD SERIES II 15-MAR-2029', 25, 1_012_40, 875, None, D(2029, 3, 15))
    c2 = bond('government', '7.38% GOI 2027', 500, 100_95, 738, myear=2027)
    c3 = bond('goldBond', 'SGB 2.50% MAR 2030', 8, 7_702_00, 250, myear=2030)
    L = cdsl_header(name, end, start)
    L += [f'HOLDING STATEMENT AS ON {end.strftime("%d-%m-%Y")}',
          f'BO ID : 1208{digits(4)}{digits(8)}     DP : {rng.choice(["ANGEL ONE LTD", "UPSTOX SECURITIES", "KOTAK SECURITIES LTD"])}',
          '',
          'ISIN          SECURITY                                  CURRENT BAL   FREE BAL   PLEDGE BAL   MARKET PRICE / FACE VALUE        VALUE',
          '-' * 130]
    def fw(isin, sec, units, price, value):
        if len(sec) > 40:
            cut = sec.rfind(' ', 0, 40)
            first, rest = sec[:cut], sec[cut + 1:]
        else:
            first, rest = sec, None
        row = f'{isin}  {first:<40}  {units:>12}  {units:>9}  {"0.000":>11}  {price:>28}  {value:>12}'
        return [row] + ([f'{"":14}{rest}'] if rest else [])
    for e in eqs:
        L += fw(e['isin'], 'EQ - ' + e['name'], f"{e['units']:.3f}", rupees(e['price'], 'w'), rupees(val(e['units'], e['price']), 'w'))
    for h in [c1, c2, c3]:
        u = f"{h['units']:.3f}"
        L += fw(h['isin'], h['name'], u, rupees(h['price'], 'w'), rupees(h['value_minor'], 'w'))
    L += ['-' * 130, f'{"PORTFOLIO VALUE":<90}{rupees(sum(val(e["units"], e["price"]) for e in eqs) + sum(h["value_minor"] for h in [c1, c2, c3]), "w"):>40}',
          '', 'TRANSACTION STATEMENT', '07-10-2026  BY CA-SGB INTEREST CREDIT  2.50%   AMOUNT 770.20',
          'Page 1 of 3', '', 'CDSL: Convenient * Dependable * Secure. Call 1800-22-5533.']
    c1_label = label_of(c1)
    files['cas5_02_cdsl_fixed_width.txt'] = '\n'.join(L)
    samples.append({'id': 'cas5_02_cdsl_fixed_width', 'depository': 'cdsl', 'statement_date': iso(end),
                    'holdings': [c1_label, label_of(c2), label_of(c3)], 'equities': len(eqs), 'funds': 0,
                    'tags': ['cdsl', 'fixed_width', 'wrapped_names', 'sgb_year'], 'file': 'cas/cas5_02_cdsl_fixed_width.txt'})

    # 3. NSDL equity only -----------------------------------------------------------
    name = person('IN')
    start, end = D(2026, 11, 1), D(2026, 11, 30)
    eqs = [eq(n) for n in rng.sample(EQUITY_NAMES, 4)]
    mfs = [mf('PRUDENT BANKING & PSU DEBT FUND - REGULAR GROWTH'), mf('SURAKSHA SHORT DURATION DEBT FUND - DIRECT'),
           mf('BHARATI BOND ETF - APRIL 2031')]
    L = nsdl_header(name, start, end, f'CD{digits(8)}')
    L += ['NSDL Demat Account', f'DP ID : IN30{digits(4)}   Client ID : {digits(8)}', '',
          'Equities (E)', 'ISIN | Company Name | Face Value | No. of Shares | Market Price | Value']
    for e in eqs:
        L.append(f"{e['isin']} | {e['name']} | {rupees(e['fv'])} | {e['units']} | {rupees(e['price'])} | {rupees(val(e['units'], e['price']))}")
    L += ['', 'Corporate Bonds (CB)', 'No holdings', '', 'Government Securities (GS)', 'No holdings', '',
          'Mutual Fund Units held in demat (MF)', 'ISIN | Scheme Name | Units | NAV | Value']
    for m in mfs:
        L.append(f"{m['isin']} | {m['name']} | {m['units']:.3f} | {rupees(m['price'])} | {rupees(val(m['units'], m['price']))}")
    L += ['', 'Debt instruments: Nil.', 'Page 2 of 2']
    files['cas5_03_nsdl_equity_only.txt'] = '\n'.join(L)
    samples.append({'id': 'cas5_03_nsdl_equity_only', 'depository': 'nsdl', 'statement_date': iso(end), 'holdings': [],
                    'equities': len(eqs), 'funds': len(mfs), 'tags': ['nsdl', 'equity_only', 'debt_fund_names', 'bond_etf'],
                    'file': 'cas/cas5_03_nsdl_equity_only.txt'})

    # 4. CDSL: equities whose names say BOND / DEBT / GILT -------------------------
    name = person('IN')
    start, end = D(2026, 11, 1), D(2026, 11, 30)
    eqs = [eq('GILT EDGE BONDS LIMITED'), eq('NATIONAL DEBT RECOVERY SERVICES LTD'), eq('BONDWELL POLYMERS LTD'),
           eq(rng.choice(EQUITY_NAMES))]
    mfs = [mf('SAFEHARBOR CORPORATE BOND FUND - DIRECT PLAN - GROWTH')]
    d1 = bond('corporateBond', '7.95% NORTHSTAR INFRA DEBT FUND LTD NCD 2031', 10, 1_003_10, 795, 100_000, D(2031, 6, 30))
    L = cdsl_header(name, end, start)
    L += [f'HOLDING STATEMENT AS ON {end.strftime("%d-%m-%Y")}', f'BO ID : 1301{digits(12)}', '',
          'ISIN | Security Name | Type | Quantity | Rate (Rs) | Value (Rs)']
    for e in eqs:
        L.append(f"{e['isin']} | {e['name']} | EQUITY SHARES | {e['units']} | {rupees(e['price'], 'w')} | {rupees(val(e['units'], e['price']), 'w')}")
    L.append(f"{d1['isin']} | {d1['name']} | DEBENTURES (NCD) FV 1000 MAT 30-06-2031 | {d1['units']} | {rupees(d1['price'], 'w')} | {rupees(d1['value_minor'], 'w')}")
    L += ['', 'MUTUAL FUND HOLDINGS', 'Scheme | ISIN | Units | NAV | Value']
    for m in mfs:
        L.append(f"{m['name']} | {m['isin']} | {m['units']:.3f} | {rupees(m['price'], 'w')} | {rupees(val(m['units'], m['price']), 'w')}")
    L += ['', 'Note: GILT EDGE BONDS LIMITED and BONDWELL POLYMERS LTD are equity shares listed on NSE.', 'Page 1 of 2']
    files['cas5_04_cdsl_bond_named_equity.txt'] = '\n'.join(L)
    samples.append({'id': 'cas5_04_cdsl_bond_named_equity', 'depository': 'cdsl', 'statement_date': iso(end),
                    'holdings': [label_of(d1)], 'equities': len(eqs), 'funds': len(mfs),
                    'tags': ['cdsl', 'bond_named_equity', 'debt_named_equity', 'bond_fund_skipped'], 'file': 'cas/cas5_04_cdsl_bond_named_equity.txt'})

    # 5. NSDL, PDF-to-text with broken lines and page breaks ----------------------
    name = person('IN')
    start, end = D(2026, 11, 1), D(2026, 11, 30)
    eqs = [eq(n) for n in rng.sample(EQUITY_NAMES, 2)]
    p1 = bond('corporateBond', '8.60% UNITED COOPERATIVE BANK PERPETUAL BONDS', 3, 99_850_00, 860, 1_00_00_000, perpetual=True)
    p2 = bond('government', '6.98% MAHARASHTRA SDL 2035', 220, 9_874, 698, 10_000, D(2035, 11, 12))
    p3 = bond('goldBond', 'SGB 2.50% 2021-22 SERIES VIII', 5, 7_655_00, 250, mat=D(2029, 11, 29))
    p4 = bond('goldBond', 'SGB 2.50% 2022-23 SERIES III', 10, 7_655_00, 250, mat=D(2030, 9, 26))
    p5 = bond('corporateBond', '9.25% KAVERI FINCORP NCD TRANCHE IV', 60, 1_018_75, 925, 100_000, D(2028, 1, 9))
    L = nsdl_header(name, start, end, f'EF{digits(8)}')
    L += ['NSDL Demat Account', f'DP ID:IN30{digits(4)} Client ID:{digits(8)}', '',
          'Equities (E)', 'ISIN        Company Name                    Face     No. of     Market      Value',
          '                                            Value    Shares     Price       (\u20b9)']
    for e in eqs:
        L.append(f"{e['isin']}  {e['name'][:30]:<30}  {rupees(e['fv']):>7}  {e['units']:>8}  {rupees(e['price']):>10}  {rupees(val(e['units'], e['price'])):>14}")
    L += ['', 'Corporate Bonds (CB)', 'ISIN        ISIN Description                       Coupon   Maturity     Face Value   No. of   Market       Value',
          '                                                   Rate     Date         per bond     Bonds    Price        (\u20b9)']
    L.append(f"{p1['isin']}  8.60% UNITED COOPERATIVE BANK          8.60%    Perpetual    {rupees(1_00_00_000)}  {p1['units']:>5}   {rupees(p1['price'])}  {rupees(p1['value_minor'])}")
    L.append('            PERPETUAL BONDS')
    L += ['', 'Page 2 of 5', '', 'NSDL Consolidated Account Statement - ' + name.upper(), '',
          'Corporate Bonds (CB) (continued)']
    L.append(f"{p5['isin']}  9.25% KAVERI FINCORP NCD               9.25%    09-Jan-2028  {rupees(100_000)}    {p5['units']:>5}   {rupees(p5['price'])}    {rupees(p5['value_minor'])}")
    L.append('            TRANCHE IV')
    L += ['', 'Government Securities (GS)', 'ISIN        Security                                Coupon   Maturity     Face Value   Units    Market       Value']
    L.append(f"{p2['isin']}  6.98% MAHARASHTRA SDL 2035              6.98%    12-Nov-2035  100.00       {p2['units']:>5}   {rupees(p2['price'])}       {rupees(p2['value_minor'])}")
    L += ['', 'Sovereign Gold Bonds (SGB)', 'ISIN        Description                             Coupon   Maturity     Units(g)  Price/g      Value']
    L.append(f"{p3['isin']}  SGB 2.50% 2021-22 SERIES VIII           2.50%    29-Nov-2029  {p3['units']:>6}    {rupees(p3['price'])}   {rupees(p3['value_minor'])}")
    L.append(f"{p4['isin']}  SGB 2.50% 2022-23 SERIES III            2.50%    26-Sep-2030  {p4['units']:>6}    {rupees(p4['price'])}   {rupees(p4['value_minor'])}")
    L += ['', 'Mutual Fund Folios (F)', 'No folios linked to this PAN.', '', 'Page 3 of 5']
    files['cas5_05_nsdl_pdf_broken.txt'] = '\n'.join(L)
    samples.append({'id': 'cas5_05_nsdl_pdf_broken', 'depository': 'nsdl', 'statement_date': iso(end),
                    'holdings': [label_of(h) for h in [p1, p5, p2, p3, p4]], 'equities': len(eqs), 'funds': 0,
                    'tags': ['nsdl', 'pdf_columns', 'page_break', 'wrapped_names', 'perpetual', 'two_sgb'], 'file': 'cas/cas5_05_nsdl_pdf_broken.txt'})

    # 6. CDSL two BO accounts, Indian grouping, face value 1 lakh bonds -------------
    name = person('IN')
    start, end = D(2026, 11, 1), D(2026, 11, 30)
    eqs1 = [eq(n) for n in rng.sample(EQUITY_NAMES, 2)]
    eqs2 = [eq(rng.choice(EQUITY_NAMES))]
    mfs = [mf('VAIGAI LIQUID FUND - DIRECT GROWTH')]
    q1 = bond('corporateBond', '7.70% ARAVALLI POWER CORPORATION LTD 2033 BONDS', 2, 1_01_725_00, 770, 1_00_00_000, myear=2033)
    q2 = bond('government', '7.10% GOI 2034 GS', 1000, 101_05, 710, 10_000, myear=2034)
    q3 = bond('corporateBond', '8.05% MALABAR HOUSING FIN NCD 2027', 15, 1_004_00, 805, 100_000, D(2027, 12, 5))
    L = cdsl_header(name, end, start)
    L += [f'HOLDING STATEMENT AS ON {end.strftime("%d-%m-%Y")}', '',
          f'BO ID : 1204{digits(12)}   (Sole holder)', 'ISIN | Security | Face Value | Balance | Price | Value']
    for e in eqs1:
        L.append(f"{e['isin']} | {e['name']} - EQ | {rupees(e['fv'])} | {e['units']}.000 | {rupees(e['price'])} | {rupees(val(e['units'], e['price']))}")
    L.append(f"{q1['isin']} | {q1['name']} | {rupees(1_00_00_000)} | {q1['units']}.000 | {rupees(q1['price'])} | {rupees(q1['value_minor'])}")
    L.append(f"{q2['isin']} | {q2['name']} | 100.00 | {q2['units']}.000 | {rupees(q2['price'])} | {rupees(q2['value_minor'])}")
    L += ['', f'BO ID : 1208{digits(12)}   (Joint with {person("IN").upper()})', 'ISIN | Security | Face Value | Balance | Price | Value']
    for e in eqs2:
        L.append(f"{e['isin']} | {e['name']} - EQ | {rupees(e['fv'])} | {e['units']}.000 | {rupees(e['price'])} | {rupees(val(e['units'], e['price']))}")
    L.append(f"{q3['isin']} | {q3['name']} (MAT 05-12-2027) | {rupees(100_000)} | {q3['units']}.000 | {rupees(q3['price'])} | {rupees(q3['value_minor'])}")
    L += ['', 'MUTUAL FUND FOLIOS', 'Scheme | Folio | Units | NAV | Value']
    for m in mfs:
        L.append(f"{m['name']} ({m['isin']}) | {digits(9)} | {m['units']:.3f} | {rupees(m['price'])} | {rupees(val(m['units'], m['price']))}")
    L += ['', 'Page 2 of 4', 'Grievances: complaints@cdslindia.com | 1800 22 5533']
    files['cas5_06_cdsl_two_accounts.txt'] = '\n'.join(L)
    samples.append({'id': 'cas5_06_cdsl_two_accounts', 'depository': 'cdsl', 'statement_date': iso(end),
                    'holdings': [label_of(h) for h in [q1, q2, q3]], 'equities': len(eqs1) + len(eqs2), 'funds': len(mfs),
                    'tags': ['cdsl', 'two_bo_accounts', 'face_value_lakh', 'indian_grouping'], 'file': 'cas/cas5_06_cdsl_two_accounts.txt'})
    return samples, files


# --------------------------------------------------------------------------

def apply_fixes(cases):
    for c in cases:
        fx = LABEL_FIXES.get(c['id'])
        if not fx or c['expect'] is None:
            continue
        for k, v in fx.items():
            if v is None:
                c['expect'].pop(k, None)
            else:
                c['expect'][k] = v


def main():
    os.makedirs(f'{OUT}/cas', exist_ok=True)
    meta = {'generator': 'tool/gen_fresh_heldout_5.py', 'seed': SEED,
            'note': 'Fifth fresh held-out batch. Frozen before the first run. Do not tune the readers against it. '
                    'Multi-policy mails (tag multi_policy) are labelled with the first policy only.'}
    ins = gen_insurance_positives()
    negs = ins_negatives()
    rng.shuffle(negs)
    for i, c in enumerate(negs, 1):
        c['id'] = f'ins5-n{i:03d}'
    ins_all = ins + negs
    dep = gen_fd_positives()
    dnegs = fd_negatives()
    rng.shuffle(dnegs)
    for i, c in enumerate(dnegs, 1):
        c['id'] = f'dep5-n{i:03d}'
    dep_all = dep + dnegs
    key_order = ['id', 'source', 'country', 'tags', 'from', 'subject', 'body', 'received_at', 'expect']
    ins_all = [{k: c[k] for k in key_order if k in c} for c in ins_all]
    dep_all = [{k: c[k] for k in key_order if k in c} for c in dep_all]
    apply_fixes(ins_all)
    apply_fixes(dep_all)
    samples, files = gen_cas()
    for name, text in files.items():
        with open(f'{OUT}/cas/{name}', 'w') as f:
            f.write(text + '\n')
    for name, obj in [('insurance.json', {'meta': meta, 'cases': ins_all}),
                      ('deposit.json', {'meta': meta, 'cases': dep_all}),
                      ('cas_labels.json', {'meta': meta, 'samples': samples})]:
        with open(f'{OUT}/{name}', 'w') as f:
            json.dump(obj, f, indent=1, ensure_ascii=False)
            f.write('\n')
    print(f'insurance: {len(ins)} positives, {len(negs)} negatives; '
          f'deposit: {len(dep)} positives, {len(dnegs)} negatives; cas: {len(samples)} samples')


if __name__ == '__main__':
    main()
