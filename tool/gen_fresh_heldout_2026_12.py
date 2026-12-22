#!/usr/bin/env python3
"""Fresh held-out corpus (Dec 2026) for the insurance mail reader, the fixed
deposit advice reader and the depository (NSDL / CDSL) CAS parser.

Written WITHOUT looking at the readers' code, their own generators or their
own fixtures, so the readers have never been tuned against it. Formats follow
public descriptions of real mails and statements (insurer renewal notices,
premium receipts, claim letters; bank FD advices; NSDL / CDSL CAS tables),
with every name, number, policy and account SYNTHETIC.

Deterministic: fixed seed. Run from the repo root:

    python3 tool/gen_fresh_heldout_2026_12.py

Writes:
    test/fixtures/fresh_heldout/insurance.json
    test/fixtures/fresh_heldout/deposit.json
    test/fixtures/fresh_heldout/cas/*.txt and cas_labels.json

Label conventions (match the readers' documented result fields):
  insurance: kind (renewal_due | policy_issued | premium_paid | claim_update),
    kind_alt (another kind also accepted when the mail is genuinely both),
    insurer_aliases, policy_kind, renews_on, start_on, paid_on, premium_minor,
    currency, sum_insured_minor, policy_last4, claim_status, claim_amount_minor.
  deposit: kind (opened | renewed | matured | closed), bank_aliases, country,
    currency, principal_minor, rate_bps, start_on, matures_on (printed, or
    start plus printed tenure), maturity_amount_minor, last4.
  A field that is null was not printed in the mail and is not scored.
"""

import calendar
import datetime as dt
import html
import json
import os
import random

R = random.Random(20261222)
OUT = 'test/fixtures/fresh_heldout'
TODAY = dt.date(2026, 12, 22)


def pick(xs):
    return R.choice(xs)


def wpick(pairs):
    tot = sum(w for _, w in pairs)
    x = R.uniform(0, tot)
    for v, w in pairs:
        x -= w
        if x <= 0:
            return v
    return pairs[-1][0]


# ---------------------------------------------------------------- dates

def ordinal(n):
    if 10 <= n % 100 <= 20:
        s = 'th'
    else:
        s = {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')
    return f'{n}{s}'


DATE_FMTS = [
    (lambda d: d.strftime('%d/%m/%Y'), 6),
    (lambda d: d.strftime('%d-%b-%Y'), 5),
    (lambda d: d.strftime('%d-%m-%Y'), 4),
    (lambda d: d.strftime('%d.%m.%Y'), 2),
    (lambda d: f"{d.day} {d.strftime('%B %Y')}", 3),
    (lambda d: f"{d.strftime('%B')} {d.day}, {d.year}", 2),
    (lambda d: f"{ordinal(d.day)} {d.strftime('%b %Y')}", 2),
    (lambda d: d.strftime('%Y-%m-%d'), 1),
    (lambda d: d.strftime('%d %b %Y').upper(), 2),
    (lambda d: d.strftime('%d-%b-%y').upper(), 1),
    (lambda d: d.strftime('%d/%m/%y'), 1),
    (lambda d: f"{d.strftime('%a')}, {d.day} {d.strftime('%b')} {d.year}", 1),
]


def fdate(d):
    return wpick(DATE_FMTS)(d)


def iso(d):
    return None if d is None else d.isoformat()


def add_months(d, m, days=0):
    t = d.month - 1 + m
    y = d.year + t // 12
    mo = t % 12 + 1
    last = calendar.monthrange(y, mo)[1]
    return dt.date(y, mo, min(d.day, last)) + dt.timedelta(days=days)


def rand_date(a_days, b_days):
    return TODAY + dt.timedelta(days=R.randint(a_days, b_days))


# ---------------------------------------------------------------- money

def intl(n):
    return f'{n:,}'


def lakh(n):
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


def fmoney(minor, cur, allow_words=False):
    major, frac = divmod(minor, 100)
    dec = f'.{frac:02d}'
    if cur == 'INR':
        opts = [
            (f'Rs. {lakh(major)}{dec}', 4),
            (f'Rs.{lakh(major)}/-' if frac == 0 else f'Rs.{lakh(major)}{dec}', 2),
            (f'INR {lakh(major)}{dec}', 3),
            (f'₹{lakh(major)}' + (dec if frac else ''), 3),
            (f'₹ {intl(major)}{dec}', 2),
            (f'Rs {intl(major)}{dec}', 2),
            (f'INR {major}{dec}', 1),
            (f'{lakh(major)}{dec} INR', 1),
        ]
        if allow_words and frac == 0 and major % 100000 == 0 and major >= 100000:
            n = major // 100000
            if n % 100 == 0:
                c = n // 100
                opts.append((f'Rs. {c} Crore' if c == 1 else f'₹{c} Crore', 4))
            else:
                opts.append((f'Rs. {n} Lakh' if n == 1 else f'INR {n} Lakhs', 3))
                opts.append((f'₹{n} lakh', 2))
        return wpick(opts)
    if cur == 'AED':
        return wpick([
            (f'AED {intl(major)}{dec}', 6),
            (f'AED{major}{dec}', 1),
            (f'Dhs. {intl(major)}{dec}', 2),
            (f'Dh {intl(major)}{dec}', 1),
            (f'{intl(major)}{dec} AED', 2),
            (f'AED {intl(major)}' + (dec if frac else ''), 2),
            (f'Dhs {intl(major)}', 1) if frac == 0 else (f'Dhs {intl(major)}{dec}', 1),
        ])
    return f'{cur} {intl(major)}{dec}'


def rnd_minor(lo, hi, cents=True, step=1):
    v = R.randint(lo // step, hi // step) * step
    c = R.choice([0, 0, 0, 50, R.randint(1, 99)]) if cents else 0
    return v * 100 + c


# ---------------------------------------------------------------- synthetic people

FIRST = ['Arjun', 'Meera', 'Rahul', 'Fatima', 'Omar', 'Priya', 'Kiran', 'Sana',
         'Vikram', 'Aisha', 'Rohan', 'Layla', 'Dev', 'Nisha', 'Hamad', 'Tara',
         'Zain', 'Anita', 'Faisal', 'Leena']
LAST = ['Testkumar', 'Sampleton', 'Demorao', 'Fixturewala', 'Exampleman',
        'Mockerjee', 'Placeholder', 'Dummynair', 'Synthetica', 'Fakhri']


def person():
    return f'{pick(FIRST)} {pick(LAST)}'


def greet(region):
    name = person()
    g = pick([f'Dear {name},', f'Dear Mr./Ms. {name.split()[1]},',
              'Dear Customer,', 'Dear Valued Customer,', f'Hi {name.split()[0]},',
              f'Dear {name.upper()},', 'Dear Policyholder,'])
    extra = ''
    if region == 'AE' and R.random() < 0.2:
        extra = pick(['عزيزي العميل،', 'عميلنا العزيز،']) + '\n'
    if region == 'IN' and R.random() < 0.15:
        extra = pick(['प्रिय ग्राहक,', 'प्रिय पॉलिसीधारक,']) + '\n'
    return extra + g


def forward_wrap(frm, subject, body, sent):
    hdr = pick([
        '---------- Forwarded message ---------',
        'Begin forwarded message:',
        '-----Original Message-----',
    ])
    lines = [hdr, f'From: {frm}', f"Date: {sent.strftime('%a, %d %b %Y at %H:%M')}",
             f'Subject: {subject}', 'To: synthetic.user@example.com', '', body]
    if R.random() < 0.5:
        lines.insert(0, pick(['FYI', 'Please save this', 'see below', '']))
    return '\n'.join(lines)


FWD_FROM = ['Synthetic User <synthetic.user@example.com>',
            'test.person.pulse@example.com', 'Demo Owner <owner.demo@example.org>']


# ---------------------------------------------------------------- body styles

def render_fields(fields, style):
    """fields: list of (label, value). style: colon | flat | html | pipe | tab."""
    if style == 'colon':
        return '\n'.join(f'{k}: {v}' for k, v in fields)
    if style == 'colon2':
        return '\n'.join(f'{k} : {v}' for k, v in fields)
    if style == 'flat':
        return '\n'.join(f'{k}\n{v}' for k, v in fields)
    if style == 'pipe':
        return '\n'.join(f'| {k} | {v} |' for k, v in fields)
    if style == 'tab':
        return '\n'.join(f'{k}\t{v}' for k, v in fields)
    if style == 'dash':
        return '\n'.join(f'- {k} - {v}' for k, v in fields)
    raise ValueError(style)


def as_html(pre_lines, fields, post_lines, title=None):
    rows = ''.join(
        f'<tr><td style="padding:4px;color:#555">{html.escape(k)}</td>'
        f'<td style="padding:4px"><b>{html.escape(str(v))}</b></td></tr>'
        for k, v in fields)
    pre = ''.join(f'<p>{html.escape(l)}</p>' for l in pre_lines if l)
    post = ''.join(f'<p style="font-size:11px">{html.escape(l)}</p>' for l in post_lines if l)
    t = f'<h2>{html.escape(title)}</h2>' if title else ''
    return ('<html><head><style>td{font-family:Arial}</style></head><body>'
            f'<div class="wrap">{t}{pre}<table border="0" cellspacing="0">{rows}</table>'
            f'{post}</div></body></html>')


def build_body(pre, fields, post, title=None, html_p=0.25):
    if fields and R.random() < html_p:
        return as_html(pre, fields, post, title), 'html'
    style = wpick([('colon', 5), ('colon2', 2), ('flat', 3), ('pipe', 1), ('tab', 1), ('dash', 1)])
    parts = [l for l in pre if l is not None]
    if title and R.random() < 0.5:
        parts.insert(0, title)
    if fields:
        parts.append(render_fields(fields, style))
    parts += [l for l in post if l is not None]
    return '\n\n'.join(parts) if R.random() < 0.5 else '\n'.join(parts), style


# ================================================================ INSURANCE

H, MOT, LT, LS, HOME, TRV = 'health', 'motor', 'life_term', 'life_savings', 'home', 'travel'

INSURERS = [
    # name, aliases, domains, region, kinds, seen_in_brief
    ('Daman', ['daman', 'national health insurance'], ['damanhealth.ae'], 'AE', [H, H, H, TRV]),
    ('GIG Gulf', ['gig', 'axa', 'gulf insurance group'], ['gig-gulf.com', 'axa-gulf.com'], 'AE', [MOT, H, HOME, TRV, LT]),
    ('Sukoon', ['sukoon', 'oman insurance'], ['sukoon.com'], 'AE', [MOT, H, HOME, LT]),
    ('Orient Insurance', ['orient'], ['orientinsurance.com'], 'AE', [MOT, H, HOME, TRV]),
    ('ADNIC', ['adnic', 'abu dhabi national insurance'], ['adnic.ae'], 'AE', [MOT, H, HOME, TRV]),
    ('Watania', ['watania'], ['watania.ae'], 'AE', [MOT, H, HOME]),
    ('Tokio Marine', ['tokio marine'], ['tokiomarine.ae'], 'AE', [MOT, HOME, TRV]),
    ('RSA', ['rsa', 'liva'], ['rsadirect.ae', 'livainsurance.com'], 'AE', [MOT, HOME, TRV]),
    ('Takaful Emarat', ['takaful emarat'], ['takafulemarat.com'], 'AE', [H, LT]),
    ('Union Insurance', ['union insurance'], ['unioninsurance.ae'], 'AE', [MOT, H, HOME]),
    ('Dubai Insurance', ['dubai insurance'], ['dubins.ae'], 'AE', [MOT, H, HOME]),
    ('Salama', ['salama', 'islamic arab insurance'], ['salama.ae'], 'AE', [MOT, H, LT]),
    ('Al Wathba', ['wathba', 'awnic'], ['awnic.com'], 'AE', [MOT, H, HOME]),
    ('Abu Dhabi National Takaful', ['national takaful', 'adnt'], ['takaful.ae'], 'AE', [MOT, H]),
    ('Qatar Insurance', ['qatar insurance', 'qic'], ['qic.online'], 'AE', [MOT, HOME, TRV]),
    ('LIC', ['lic', 'life insurance corporation'], ['licindia.com', 'licindia.in'], 'IN', [LS, LS, LT]),
    ('HDFC ERGO', ['hdfc ergo'], ['hdfcergo.com'], 'IN', [H, MOT, HOME, TRV]),
    ('ICICI Lombard', ['icici lombard'], ['icicilombard.com'], 'IN', [H, MOT, HOME, TRV]),
    ('Star Health', ['star health'], ['starhealth.in'], 'IN', [H]),
    ('Niva Bupa', ['niva bupa', 'niva'], ['nivabupa.com'], 'IN', [H]),
    ('Bajaj Allianz', ['bajaj allianz', 'bajaj general'], ['bajajallianz.co.in', 'bajajgeneral.com'], 'IN', [H, MOT, TRV]),
    ('Tata AIG', ['tata aig'], ['tataaig.com'], 'IN', [MOT, H, TRV, HOME]),
    ('SBI General', ['sbi general'], ['sbigeneral.in'], 'IN', [H, MOT, HOME]),
    ('Care Health', ['care health', 'care insurance'], ['careinsurance.com', 'careinsurance.in'], 'IN', [H]),
    ('Go Digit', ['digit'], ['godigit.com'], 'IN', [MOT, H, TRV]),
    ('Acko', ['acko'], ['acko.com'], 'IN', [MOT, H]),
    ('ManipalCigna', ['manipalcigna', 'manipal cigna'], ['manipalcigna.com'], 'IN', [H]),
    ('Aditya Birla Health', ['aditya birla'], ['adityabirlacapital.com'], 'IN', [H]),
    ('Axis Max Life', ['max life', 'axis max life'], ['axismaxlife.com', 'maxlifeinsurance.com'], 'IN', [LT, LS]),
    ('HDFC Life', ['hdfc life'], ['hdfclife.com'], 'IN', [LT, LS]),
    ('SBI Life', ['sbi life'], ['sbilife.co.in'], 'IN', [LT, LS]),
    ('ICICI Prudential Life', ['icici pru', 'icici prudential'], ['iciciprulife.com'], 'IN', [LT, LS]),
    ('New India Assurance', ['new india'], ['newindia.co.in'], 'IN', [H, MOT, HOME]),
    ('IFFCO Tokio', ['iffco tokio', 'iffco-tokio'], ['iffcotokio.co.in'], 'IN', [MOT, H]),
    ('Royal Sundaram', ['royal sundaram'], ['royalsundaram.in'], 'IN', [MOT, H]),
]
BRIEF_NAMED = {'Daman', 'GIG Gulf', 'Sukoon', 'Orient Insurance', 'ADNIC', 'Watania',
               'Tokio Marine', 'RSA', 'Takaful Emarat', 'LIC', 'HDFC ERGO', 'ICICI Lombard',
               'Star Health', 'Niva Bupa', 'Bajaj Allianz', 'Tata AIG', 'SBI General',
               'Care Health'}

BROKERS = {'AE': [('InsuranceMarket.ae', 'insurancemarket.ae'), ('Policybazaar.ae', 'policybazaar.ae'),
                  ('Yallacompare', 'yallacompare.com')],
           'IN': [('Policybazaar', 'policybazaar.com'), ('InsuranceDekho', 'insurancedekho.com'),
                  ('Turtlemint', 'turtlemint.com')]}

PRODUCTS = {
    ('IN', H): ['Optima Secure', 'Family Health Optima', 'Health Companion', 'Arogya Sanjeevani Policy',
                'Care Supreme', 'ReAssure 2.0', 'Health Guard', 'Mediclaim Policy', 'Family Floater Health Plan',
                'Activ One', 'ProHealth Prime', 'Elevate'],
    ('AE', H): ['Enhanced Health Plan', 'Medical Insurance', 'Health Insurance - Silver Network',
                'Essential Benefits Plan', 'Premier Health Plan', 'Family Medical Plan'],
    ('IN', MOT): ['Private Car Package Policy', 'Two Wheeler Package Policy', 'Comprehensive Car Insurance',
                  'Car Secure', 'Standalone Own Damage Policy'],
    ('AE', MOT): ['Comprehensive Motor Insurance', 'Motor Insurance (Comprehensive)', 'Third Party Liability Motor',
                  'Car Insurance - Agency Repair', 'Private Vehicle Insurance'],
    ('IN', LT): ['iProtect Smart', 'Click 2 Protect Supreme', 'Saral Jeevan Bima', 'eShield Next',
                 'Smart Secure Plus Term Plan', 'Tech Term'],
    ('AE', LT): ['Term Life Protect', 'Life Insurance - Term Cover', 'Family Takaful Term Plan'],
    ('IN', LS): ["Jeevan Anand", 'New Endowment Plan', 'Sanchay Plus', 'Guaranteed Income Plan',
                 'Smart Wealth Builder ULIP', 'Jeevan Labh', 'Bima Jyoti', 'Savings Advantage Plan'],
    ('AE', LS): ['Savings Takaful Plan', 'Education Savings Plan'],
    ('IN', HOME): ['Bharat Griha Raksha', 'Home Shield', 'Home Insurance Policy', 'Householders Package'],
    ('AE', HOME): ['Home Contents Insurance', 'Home Insurance', 'Home and Contents Cover'],
    ('IN', TRV): ['Overseas Travel Insurance', 'Travel Elite', 'Explore Asia', 'Student Travel Plan'],
    ('AE', TRV): ['Travel Insurance', 'Travel Plus Worldwide', 'Schengen Travel Cover'],
}

KIND_WORDS = {
    H: ['Health Insurance', 'Medical Insurance', 'Mediclaim', 'health policy', 'Health Plan'],
    MOT: ['Motor Insurance', 'Car Insurance', 'Vehicle Insurance', 'motor policy'],
    LT: ['Term Insurance', 'Term Life', 'Life Insurance', 'term plan'],
    LS: ['Life Insurance', 'Endowment Policy', 'savings plan', 'life policy'],
    HOME: ['Home Insurance', 'Home Contents', 'Householders Policy'],
    TRV: ['Travel Insurance', 'Travel Policy'],
}


def premium_for(region, pk):
    if region == 'IN':
        return {H: rnd_minor(6000, 65000), MOT: rnd_minor(2500, 28000), LT: rnd_minor(8000, 40000),
                LS: rnd_minor(12000, 150000), HOME: rnd_minor(1500, 9000), TRV: rnd_minor(450, 6000)}[pk]
    return {H: rnd_minor(700, 14000), MOT: rnd_minor(850, 6500), LT: rnd_minor(1200, 9000),
            LS: rnd_minor(6000, 30000), HOME: rnd_minor(250, 2200), TRV: rnd_minor(45, 950)}[pk]


def sum_insured_for(region, pk):
    if region == 'IN':
        if pk == H:
            return pick([3, 5, 5, 10, 10, 15, 25, 50, 100]) * 100000 * 100
        if pk == MOT:
            return R.randint(180, 1500) * 1000 * 100
        if pk in (LT,):
            return pick([50, 75, 100, 150, 200]) * 100000 * 100
        if pk == LS:
            return pick([2, 3, 5, 10, 15, 25]) * 100000 * 100
        if pk == HOME:
            return pick([10, 20, 25, 50]) * 100000 * 100
        return None
    if pk == MOT:
        return R.randint(25, 250) * 1000 * 100
    if pk == HOME:
        return pick([50, 100, 150, 250]) * 1000 * 100
    if pk == LT:
        return pick([500, 1000, 1500, 2000]) * 1000 * 100
    return None


def si_label(region, pk):
    if pk == MOT and region == 'IN':
        return pick(['IDV', 'Insured Declared Value (IDV)', 'Vehicle IDV'])
    if pk == MOT:
        return pick(['Sum Insured', 'Insured Value', 'Vehicle Value (Sum Insured)'])
    if pk in (LT, LS):
        return pick(['Sum Assured', 'Basic Sum Assured', 'Sum Assured on Death'])
    return pick(['Sum Insured', 'Sum insured', 'Base Sum Insured', 'Total Sum Insured'])


def policy_ref(name, region, pk):
    d = lambda n: ''.join(str(R.randint(0, 9)) for _ in range(n))
    if name == 'LIC':
        return d(9)
    styles_in = [
        lambda: f'{d(4)}/{d(8)}/{d(2)}/{d(3)}',
        lambda: f'P/{d(6)}/01/{pick(["2026", "2027"])}/{d(6)}',
        lambda: f'{d(16)}',
        lambda: f'{pick(["OG", "PL", "HL"])}-{pick(["26", "27"])}-{d(4)}-{d(4)}-{d(8)}',
        lambda: f'{d(10)}',
        lambda: f'{pick(["3001", "2311", "4128"])}/{d(9)}/00/000',
        lambda: f'{pick(["D", "C", "S"])}{d(9)}',
    ]
    styles_ae = [
        lambda: f'{pick(["DXB", "AUH", "SHJ"])}-{pick(["MOT", "MED", "HOM", "TRV"])}-{pick(["2026", "2027"])}-{d(6)}',
        lambda: f'{pick(["P", "POL", "OH"])}{d(8)}',
        lambda: f'{d(2)}/{d(4)}/{d(2)}/{d(6)}',
        lambda: f'{pick(["M", "H", "T"])}{d(2)}-{d(7)}',
        lambda: f'{d(12)}',
        lambda: f'{pick(["01", "02"])}-{pick(["PMV", "MED"])}-{d(5)}{pick(["A", "B", "X", "K"])}',
    ]
    return pick(styles_in if region == 'IN' else styles_ae)()


def last4_of(ref):
    al = ''.join(c for c in ref if c.isalnum())
    return al[-4:].upper()


def mask_ref(ref):
    al = ''.join(c for c in ref if c.isalnum())
    return pick(['X' * (len(al) - 4) + al[-4:], '*' * 6 + al[-4:], 'XXXX' + al[-4:], '•••• ' + al[-4:]])


def show_ref(ref):
    return mask_ref(ref) if R.random() < 0.15 else ref


def claim_ref(region):
    d = lambda n: ''.join(str(R.randint(0, 9)) for _ in range(n))
    return pick([f'CLM-{pick(["2026", "26"])}-{d(6)}', f'{d(2)}/{pick(["AUH", "DXB"])}/H/{d(7)}',
                 f'RR-HS{d(2)}-{d(8)}', f'{d(8)}', f'CL{d(10)}', f'{d(4)}{pick(["C", "R"])}{d(6)}'])


def sender(name, domains, region):
    local = pick(['noreply', 'no-reply', 'customercare', 'renewals', 'policyservice', 'care',
                  'donotreply', 'alerts', 'claims', 'service', 'info'])
    disp = pick([name, f'{name} Insurance' if 'Insurance' not in name else name, f'{name} Customer Care', ''])
    addr = f'{local}@{pick(domains)}'
    if R.random() < 0.15:
        addr = f'{local}@mailer.{pick(domains)}'
    return f'{disp} <{addr}>' if disp else addr


FOOTERS_IN = [
    'IRDAI Registration No. {n}. CIN: U66010MH{y}PLC{c}.',
    'Insurance is the subject matter of solicitation. For more details on risk factors, terms and conditions please read the sales brochure carefully before concluding a sale.',
    'Toll free: 1800 {a} {b} | Visit us at www.example-insurer.in',
    'Trade logo displayed above belongs to the respective owner and is used under licence.',
    'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS / FRAUDULENT OFFERS. IRDAI is not involved in activities like selling insurance policies.',
    'Tax benefits under Section 80D are subject to changes in tax laws.',
]
FOOTERS_AE = [
    'Regulated by the Central Bank of the UAE, registration no. {n}.',
    'This is a system generated email, please do not reply.',
    'Call us 800 {a}{b} (toll free within the UAE) or +971 4 {a}{b}{a}.',
    'هذه رسالة آلية، يرجى عدم الرد عليها.',
    'Disclaimer: This e-mail and any attachments are confidential and intended solely for the addressee.',
]
PROMO_TAIL = [
    'Did you know? You can now buy travel insurance in 2 minutes on our app. Get 15% off with code TRAVEL15.',
    'Upgrade your cover! Plans with sum insured up to Rs. 1 Crore now available at special prices.',
    'Refer a friend and get AED 100 off your next renewal.',
    'Download our app to manage your policies, claims and renewals on the go.',
]


def footer(region, promo=False):
    pool = FOOTERS_IN if region == 'IN' else FOOTERS_AE
    out = []
    for f in R.sample(pool, R.randint(1, 3)):
        out.append(f.format(n=R.randint(100, 199), y=R.randint(1999, 2008), c=R.randint(100000, 999999),
                            a=R.randint(100, 999), b=R.randint(1000, 9999)))
    if promo:
        out.insert(0, pick(PROMO_TAIL))
    out.append(pick(['Regards,', 'Warm regards,', 'Thanks & Regards,', 'Sincerely,']))
    out.append(pick(['Customer Service Team', 'Team Customer Care', 'Policy Servicing', 'Renewals Team']))
    return out


def ins_positive(src, kind, idx):
    name, aliases, domains, region, kinds = src
    cur = 'INR' if region == 'IN' else 'AED'
    pk = pick(kinds)
    product = pick(PRODUCTS.get((region, pk)) or PRODUCTS[('IN', pk)])
    kw = pick(KIND_WORDS[pk])
    ref = policy_ref(name, region, pk)
    shown_ref = show_ref(ref)
    premium = premium_for(region, pk)
    si = sum_insured_for(region, pk) if R.random() < 0.6 else None
    received = dt.datetime.combine(TODAY - dt.timedelta(days=R.randint(0, 40)),
                                   dt.time(R.choice([4, 6, 9, 13, 17, 21]), R.randint(0, 59)))
    exp = dict(kind=kind, kind_alt=None, insurer=name, insurer_aliases=aliases, policy_kind=pk,
               renews_on=None, start_on=None, paid_on=None, premium_minor=None, currency=None,
               sum_insured_minor=None, policy_last4=last4_of(ref), claim_status=None,
               claim_amount_minor=None)
    pre, fields, post, title = [greet(region)], [], [], None
    subj = ''
    variant = ''
    tax_split = R.random() < 0.3

    def add_premium(label, total):
        if tax_split:
            base = round(total / (1.18 if region == 'IN' else 1.05))
            tax = total - base
            fields.append((pick(['Net Premium', 'Basic Premium', 'Premium']), fmoney(base, cur)))
            fields.append(('GST @18%' if region == 'IN' else 'VAT (5%)', fmoney(tax, cur)))
            fields.append((pick(['Total Premium', 'Total Premium Payable', 'Gross Premium (incl. taxes)']),
                           fmoney(total, cur)))
        else:
            fields.append((label, fmoney(total, cur)))

    if kind == 'renewal_due':
        end = rand_date(5, 60)
        exp['renews_on'] = iso(end)
        exp['premium_minor'] = premium
        exp['currency'] = cur
        variant = pick(['notice', 'notice', 'lapse', 'short', 'prose', 'lic' if name == 'LIC' else 'notice',
                        'motor_plate' if pk == MOT else 'notice'])
        subj = pick([f'Renewal Notice - Policy No. {shown_ref}',
                     f'Your {kw} is due for renewal',
                     f'Reminder: {product} expires on {fdate(end)}',
                     f'Action required: renew your {name} policy',
                     f'Policy {shown_ref} - Renewal Due',
                     f'Don’t let your cover lapse – renew before {fdate(end)}',
                     f'RENEWAL REMINDER: {kw.upper()}'])
        if variant == 'lic':
            subj = pick(['Premium Due Notice', f'LIC Premium Due - Policy {ref}', 'Premium Due Reminder from LIC'])
            mode = pick(['YLY', 'HLY', 'QLY', 'MLY'])
            pre.append(pick(['This is to remind you that the premium under the following policy is due.',
                             'Premium for your policy is falling due. Kindly pay before the end of grace period to keep the policy in force.']))
            fields += [('Policy No', ref), ('Plan/Term', f'{pick(["914", "936", "945", "733"])}-{pick([15, 20, 21, 25])}'),
                       ('Mode', mode), ('Due Date', fdate(end)), ('Instalment Premium', fmoney(premium, cur)),
                       ('Grace period upto', fdate(end + dt.timedelta(days=30 if mode != 'MLY' else 15)))]
            if R.random() < 0.4:
                fields.append(('Late fee if paid after grace', fmoney(R.randint(50, 400) * 100, cur)))
        elif variant == 'motor_plate':
            plate = (f'{pick(["Dubai", "Abu Dhabi", "Sharjah"])} {pick("ABCDHJKLMNPQRSTU")} {R.randint(10000, 99999)}'
                     if region == 'AE' else f'{pick(["MH", "KA", "DL", "TN", "KL"])}{R.randint(1, 50):02d}{pick(["AB", "CK", "MZ"])}{R.randint(1000, 9999)}')
            pre.append(f'Your motor insurance for vehicle {plate} ({pick(["Toyota Corolla", "Nissan Patrol", "Hyundai Creta", "Tesla Model 3", "Honda City"])}) '
                       f'expires on {fdate(end)}. Renew now to stay protected and avoid fines.')
            fields += [('Policy number', shown_ref), ('Expiry date', fdate(end))]
            add_premium('Renewal premium', premium)
            if si:
                fields.append((si_label(region, pk), fmoney(si, cur)))
                exp['sum_insured_minor'] = si
        elif variant == 'lapse':
            grace = end
            pre.append(pick([
                f'Your premium of {fmoney(premium, cur)} for policy {shown_ref} remains unpaid. The grace period ends on {fdate(grace)}, after which the policy will lapse and all benefits will cease.',
                f'We have not received the renewal premium for your {kw}. To avoid a break in cover, please pay {fmoney(premium, cur)} on or before {fdate(grace)}.',
            ]))
            fields = []
        elif variant == 'short':
            fields += [('Policy', shown_ref), ('Product', product), ('Renewal date', fdate(end)),
                       ('Amount due', fmoney(premium, cur))]
        elif variant == 'prose':
            pre.append(pick([
                f'Your {product} policy no. {shown_ref} is due for renewal on {fdate(end)}. The renewal premium is {fmoney(premium, cur)} (inclusive of taxes).',
                f'We wish to remind you that your {kw} ({shown_ref}) will expire on {fdate(end)}. Renew it for {fmoney(premium, cur)} to keep enjoying uninterrupted cover.',
                f'Your cover under policy {shown_ref} ends on {fdate(end)}. Pay {fmoney(premium, cur)} before then to renew for another year.',
            ]))
            if si and R.random() < 0.5:
                pre.append(f'{si_label(region, pk)}: {fmoney(si, cur, allow_words=True)}')
                exp['sum_insured_minor'] = si
        else:  # notice
            start_old = add_months(end, -12, 1)
            pre.append(pick(['Your policy is due for renewal. Please renew before the due date to enjoy continuous cover and retain your benefits.',
                             'Thank you for choosing us. Your policy details for renewal are below.',
                             'We value your association with us. Please find the renewal details of your policy.']))
            fields += [('Policy No.', shown_ref), ('Product Name', product)]
            if R.random() < 0.4:
                fields.append(('Current Policy Period', f'{fdate(start_old)} to {fdate(end)}'))
            fields.append((pick(['Due date for renewal', 'Policy Expiry Date', 'Renewal Due Date', 'Expiry Date']), fdate(end)))
            if si:
                fields.append((si_label(region, pk), fmoney(si, cur, allow_words=(region == 'IN'))))
                exp['sum_insured_minor'] = si
            add_premium(pick(['Total Renewal Premium (incl. GST)' if region == 'IN' else 'Renewal Premium (incl. VAT)',
                              'Renewal Premium', 'Premium Payable']), premium)
            if R.random() < 0.3 and si:
                post.append('Higher sum insured options (premium including tax):')
                for mult in (1.5, 2):
                    post.append(f'SI {fmoney(int(si * mult), cur)} - Premium {fmoney(int(premium * (mult * 0.8)), cur)}')
        post += footer(region, promo=R.random() < 0.2)

    elif kind == 'policy_issued':
        start = rand_date(-25, 20)
        end = add_months(start, 12, -1) if pk not in (LT, LS) else None
        variant = pick(['schedule', 'welcome', 'renewed', 'ecard' if pk == H else 'schedule',
                        'certificate' if pk == MOT else 'welcome'])
        if pk in (LT, LS):
            variant = pick(['life_issued', 'welcome_life'])
        exp['premium_minor'] = premium
        exp['currency'] = cur
        if variant == 'schedule':
            subj = pick([f'Policy Schedule - {product}', f'Your {name} policy documents', f'Policy issued: {shown_ref}',
                         f'Policy Document for Policy No {shown_ref}', f'Your {kw} is now active'])
            pre.append(pick(['Thank you for choosing us. Please find attached your policy schedule and terms & conditions.',
                             'Your policy has been issued. The key details are given below; the policy document is attached.']))
            fields += [('Policy Number', shown_ref), ('Plan', product),
                       ('Period of Insurance', pick([f'From {fdate(start)} 00:00 hrs To {fdate(end)} Midnight',
                                                     f'{fdate(start)} to {fdate(end)}',
                                                     f'{fdate(start)} - {fdate(end)}']))]
            exp['start_on'], exp['renews_on'] = iso(start), iso(end)
            if si:
                fields.append((si_label(region, pk), fmoney(si, cur, allow_words=(region == 'IN'))))
                exp['sum_insured_minor'] = si
            add_premium(pick(['Total Premium', 'Premium Paid', 'Total Premium Payable']), premium)
        elif variant == 'welcome':
            subj = pick([f'Welcome to {name}!', f'Welcome to the {name} family', f'Your {kw} policy {shown_ref} is confirmed'])
            pre.append(f'Welcome aboard! Your {product} policy is now active. Here is a quick summary of your cover.')
            fields += [('Policy no', shown_ref), ('Cover starts', fdate(start)), ('Cover ends', fdate(end))]
            exp['start_on'], exp['renews_on'] = iso(start), iso(end)
            add_premium('Premium', premium)
        elif variant == 'renewed':
            subj = pick([f'Policy renewed successfully - {shown_ref}', 'Your policy has been renewed',
                         f'Renewal confirmation: {product}', 'Thank you for renewing with us'])
            exp['kind_alt'] = 'premium_paid'
            pre.append(pick([
                f'Thank you for renewing your {kw}. We have received your premium and your policy has been renewed for the period {fdate(start)} to {fdate(end)}.',
                f'Good news! Your policy {shown_ref} has been renewed. Your renewed policy is valid from {fdate(start)} till {fdate(end)}.',
            ]))
            exp['start_on'], exp['renews_on'] = iso(start), iso(end)
            fields += [('Policy Number', shown_ref)]
            add_premium('Premium received', premium)
        elif variant == 'ecard':
            subj = pick(['Your health e-card is ready', f'E-Card for policy {shown_ref}', 'Member card issued'])
            pre.append('Your health card has been issued. Show it at any network hospital for cashless treatment.')
            fields += [('Policy No', shown_ref), ('Member ID', f'{R.randint(10000000, 99999999)}-01'),
                       ('Valid From', fdate(start)), ('Valid To', fdate(end))]
            exp['start_on'], exp['renews_on'] = iso(start), iso(end)
            exp['premium_minor'] = None
            exp['currency'] = None
        elif variant == 'certificate':
            subj = pick(['Certificate of Insurance - Motor', f'Motor policy issued {shown_ref}', 'Your car insurance certificate'])
            pre.append('Please find your certificate of motor insurance. Keep a copy in your vehicle.')
            fields += [('Certificate / Policy No', shown_ref), ('Effective from', fdate(start)), ('Expiry', fdate(end))]
            exp['start_on'], exp['renews_on'] = iso(start), iso(end)
            if si:
                fields.append((si_label(region, pk), fmoney(si, cur)))
                exp['sum_insured_minor'] = si
            add_premium('Premium charged', premium)
        else:  # life
            due = add_months(start, pick([1, 3, 6, 12]))
            subj = pick([f'Your {product} policy has been issued', f'Policy Bond - {product}',
                         f'Welcome to {name} - Policy {shown_ref}', 'Policy issuance confirmation'])
            pre.append(pick(['We are pleased to inform you that your policy has been issued.',
                             'Congratulations! Your life cover is now in force.']))
            fields += [('Policy Number', shown_ref), ('Plan Name', product), ('Date of Commencement', fdate(start)),
                       ('Policy Term', f'{pick([15, 20, 25, 30, 40])} years'),
                       ('Premium Paying Frequency', pick(['Yearly', 'Half-yearly', 'Quarterly', 'Monthly']))]
            if si:
                fields.append((si_label(region, pk), fmoney(si, cur, allow_words=(region == 'IN'))))
                exp['sum_insured_minor'] = si
            fields.append(('Modal Premium', fmoney(premium, cur)))
            fields.append(('Next Premium Due Date', fdate(due)))
            exp['start_on'], exp['renews_on'] = iso(start), iso(due)
        post += footer(region, promo=R.random() < 0.15)

    elif kind == 'premium_paid':
        paid = (TODAY - dt.timedelta(days=R.randint(0, 30)))
        received = dt.datetime.combine(paid, dt.time(R.choice([5, 8, 12, 16]), R.randint(0, 59)))
        exp['premium_minor'] = premium
        exp['currency'] = cur
        variant = pick(['receipt', 'thanks', 'autodebit', 'lic_ack' if name == 'LIC' else 'receipt', 'nodate'])
        if variant == 'receipt':
            subj = pick([f'Premium Receipt - Policy {shown_ref}', 'Payment Receipt', f'Receipt for your premium payment',
                         f'Premium paid acknowledgement {shown_ref}'])
            pre.append('We acknowledge receipt of the following premium payment. Thank you.')
            fields += [('Receipt No', f'{pick(["RCP", "R", "1000"])}{R.randint(1000000, 9999999)}'),
                       ('Receipt Date', fdate(paid)), ('Policy No', shown_ref),
                       ('Amount Received', fmoney(premium, cur)),
                       ('Payment Mode', pick(['UPI', 'Credit Card', 'Net Banking', 'Debit Card', 'Online', 'Apple Pay']))]
            exp['paid_on'] = iso(paid)
        elif variant == 'thanks':
            subj = pick(['Thank you for your payment', 'Payment successful', f'We received your payment for {kw}'])
            pre.append(pick([f'Thank you for your payment of {fmoney(premium, cur)} towards policy {shown_ref} on {fdate(paid)}.',
                             f'We have successfully received {fmoney(premium, cur)} on {fdate(paid)} for your {product} policy {shown_ref}.']))
            exp['paid_on'] = iso(paid)
        elif variant == 'autodebit':
            nxt = add_months(paid, pick([1, 3, 12]))
            subj = pick(['Premium auto-debit successful', 'Your premium has been collected', 'Auto-pay: premium paid'])
            mech = 'UPI AutoPay / NACH' if region == 'IN' else 'direct debit'
            pre.append(f'Your premium of {fmoney(premium, cur)} for policy {shown_ref} has been successfully debited on {fdate(paid)} via {mech}.')
            if R.random() < 0.6:
                pre.append(f'Your next premium is due on {fdate(nxt)}.')
                exp['renews_on'] = iso(nxt)
            exp['paid_on'] = iso(paid)
        elif variant == 'lic_ack':
            nxt = add_months(paid, pick([3, 6, 12]))
            subj = pick(['Premium Paid Acknowledgement', 'Premium Receipt from LIC of India', 'LIC premium payment confirmation'])
            fields += [('Policy No', ref), ('Date of Payment', fdate(paid)), ('Premium Amount', fmoney(premium, cur)),
                       ('Late Fee', fmoney(0, cur)), ('Next Due Date', fdate(nxt))]
            exp['paid_on'], exp['renews_on'] = iso(paid), iso(nxt)
        else:  # nodate: paid on = day the mail came (Dubai time)
            received = dt.datetime.combine(paid, dt.time(pick([3, 10, 20, 21]), R.randint(0, 59)))
            subj = pick(['Payment received', 'Premium payment confirmation', f'Payment confirmed - {shown_ref}'])
            pre.append(f'Your payment of {fmoney(premium, cur)} for policy {shown_ref} has been received. Your cover continues without interruption.')
            dubai = (received + dt.timedelta(hours=4)).date()
            exp['paid_on'] = iso(dubai)
        if variant in ('receipt', 'thanks', 'nodate') and pk not in (LT, LS):
            pass
        post += footer(region)

    else:  # claim_update
        status = pick(['submitted', 'info_requested', 'approved', 'paid', 'rejected'])
        cref = claim_ref(region)
        claimed = {H: rnd_minor(800, 250000) if region == 'IN' else rnd_minor(150, 25000),
                   MOT: rnd_minor(3000, 150000) if region == 'IN' else rnd_minor(500, 18000),
                   HOME: rnd_minor(2000, 80000) if region == 'IN' else rnd_minor(300, 9000),
                   TRV: rnd_minor(1000, 60000) if region == 'IN' else rnd_minor(200, 6000),
                   LT: rnd_minor(100000, 500000), LS: rnd_minor(50000, 300000)}[pk]
        approved = int(claimed * pick([1, 1, 0.9, 0.8, 0.75]))
        exp['claim_status'] = status
        exp['premium_minor'] = None
        variant = status
        if status == 'submitted':
            subj = pick([f'Claim registered - Claim No. {cref}', 'Your claim has been registered', 'Claim intimation received',
                         f'We have received your claim {cref}'])
            pre.append(pick(['We have registered your claim. Our team will review it and update you shortly.',
                             'Thank you for submitting your claim. Your claim has been registered successfully.']))
            fields += [('Claim No', cref), ('Policy No', shown_ref), ('Claimed Amount', fmoney(claimed, cur)),
                       ('Date of Intimation', fdate(TODAY - dt.timedelta(days=R.randint(0, 10)))), ('Status', 'Registered')]
            exp['claim_amount_minor'] = claimed
        elif status == 'info_requested':
            subj = pick([f'Documents required for claim {cref}', 'Action needed: pending documents for your claim',
                         f'Claim {cref} - Deficiency letter', 'Query raised on your claim'])
            pre.append(pick(['To process your claim we require the following documents:',
                             'Your claim is on hold as the following requirements are pending:']))
            pre.append('1. Original discharge summary\n2. Final bill with break-up\n3. Cancelled cheque / IBAN letter' if region == 'IN' or R.random() < 0.5
                       else '1. Medical report signed by the treating doctor\n2. Itemised invoice\n3. Copy of Emirates ID')
            fields += [('Claim Reference', cref), ('Policy Number', shown_ref)]
            pre.append(f'Please submit within {pick([7, 15, 30])} days to avoid closure of the claim.')
        elif status == 'approved':
            subj = pick([f'Claim approved - {cref}', 'Cashless authorisation approved', 'Good news: your claim is approved',
                         f'Pre-authorisation approved for claim {cref}'])
            pre.append(pick([f'We are pleased to inform you that your claim has been approved for {fmoney(approved, cur)}.',
                             'Your cashless request has been authorised. Details below.']))
            fields += [('Claim No', cref), ('Policy No', shown_ref), ('Amount Claimed', fmoney(claimed, cur)),
                       ('Approved Amount', fmoney(approved, cur))]
            exp['claim_amount_minor'] = approved
        elif status == 'paid':
            subj = pick([f'Claim settled - {cref}', 'Your claim payment has been processed', 'Claim payment advice',
                         f'Reimbursement credited for claim {cref}'])
            acct = f'XXXX{R.randint(1000, 9999)}'
            pre.append(pick([f'Your claim {cref} has been settled and {fmoney(approved, cur)} has been transferred to your bank account {acct}.',
                             f'We have processed your reimbursement. An amount of {fmoney(approved, cur)} was credited to account ending {acct[-4:]} on {fdate(TODAY - dt.timedelta(days=R.randint(0, 5)))}.']))
            fields += [('Claim Number', cref), ('Policy Number', shown_ref), ('Claimed', fmoney(claimed, cur)),
                       ('Settled Amount', fmoney(approved, cur)), ('UTR / Reference', f'UTR{R.randint(10**11, 10**12 - 1)}')]
            exp['claim_amount_minor'] = approved
        else:
            subj = pick([f'Claim {cref} - Repudiation letter', 'Update on your claim', 'Your claim could not be approved',
                         f'Claim rejected: {cref}'])
            pre.append(pick(['After careful review we regret to inform you that your claim has been repudiated as the condition is excluded under the policy.',
                             'We regret that your claim has been declined because the treatment falls under a waiting period exclusion.',
                             'Your claim has been rejected as the policy was not in force on the date of loss.']))
            fields += [('Claim No', cref), ('Policy No', shown_ref)]
        post += footer(region)

    body, style = build_body(pre, fields, post, title)
    text = (subj + '\n' + body).lower()
    evident = (product.lower() in text or any(w.lower() in text for w in KIND_WORDS[pk])
               or (pk == MOT and ('idv' in text or 'vehicle' in text)))
    if not evident:
        exp['policy_kind'] = None  # the mail never says what kind of cover: not scored
    frm = sender(name, domains, region)
    tags = [variant, style]
    broker = None
    if kind == 'renewal_due' and R.random() < 0.12:
        bname, bdom = pick(BROKERS[region])
        frm = f'{bname} <renewals@{bdom}>'
        body = (f'Your {name} {kw} is up for renewal.\n' + body)
        broker = bname
        tags.append('broker')
    if R.random() < 0.1:
        body = forward_wrap(frm, subj, body, received)
        frm = pick(FWD_FROM)
        subj = pick(['Fwd: ', 'FW: ', 'Fw: ']) + subj
        tags.append('forwarded')
    return dict(id=f'ins-{name.lower().replace(" ", "_")}-{idx:02d}', source=name, region=region,
                fresh_brand=name not in BRIEF_NAMED, tags=tags, broker=broker,
                **{'from': frm}, subject=subj, body=body,
                received_at=received.replace(tzinfo=dt.timezone.utc).isoformat().replace('+00:00', 'Z'),
                expect=exp)


INS_NEG_CLASSES = [
    'promo', 'quote', 'newsletter', 'otp', 'kyc', 'survey', 'hr_group', 'card_ad_bank', 'airline_travel_offer',
    'comparison_offer', 'claim_howto', 'bank_statement', 'dealer_service', 'premium_hike_article', 'abandoned_cart',
    'policy_loan_offer', 'tax_cert', 'webinar', 'lead_form', 'utility_bill',
]


def ins_negative(cls, idx):
    region = pick(['AE', 'IN'])
    cur = 'INR' if region == 'IN' else 'AED'
    src = pick([s for s in INSURERS if s[3] == region])
    name, aliases, domains, _, kinds = src
    pk = pick(kinds)
    kw = pick(KIND_WORDS[pk])
    amt = premium_for(region, pk)
    d = rand_date(3, 45)
    frm = sender(name, domains, region)
    if cls == 'promo':
        subj = pick([f'Save up to 25% on {kw}!', f'Last chance: {kw} from just {fmoney(amt, cur)}',
                     'Protect your family this new year', f'Exclusive offer on {kw} – ends {fdate(d)}'])
        body = (f'{greet(region)}\nGet comprehensive {kw} starting at {fmoney(amt, cur)} per year. '
                f'Sum insured up to {fmoney(pick([50, 100]) * 100000 * 100, "INR", True) if region == "IN" else fmoney(1000000 * 100, "AED")}. '
                f'Offer valid till {fdate(d)}. Buy now in 2 minutes!\nT&C apply. Unsubscribe')
    elif cls == 'quote':
        q = f'Q{R.randint(10**7, 10**8 - 1)}'
        subj = pick([f'Your {kw} quote {q}', 'Here is the quote you requested', f'Quote ready: {kw}'])
        body = (f'{greet(region)}\nThank you for your interest. Your quotation {q} for {kw}:\n'
                f'Premium: {fmoney(amt, cur)}\nQuote valid until: {fdate(d)}\n'
                'This is a quotation only and not a policy. Cover starts only after payment and issuance.\nBuy now')
    elif cls == 'newsletter':
        subj = pick(['Your monthly wellness newsletter', '5 tips to lower your car insurance premium',
                     'Health matters: December edition', 'Understanding co-payment and deductibles'])
        body = ('In this edition: how waiting periods work, what a no-claim bonus is, and why your premium can change at renewal. '
                f'Example: a family floater of {fmoney(1000000 * 100, "INR", True) if region == "IN" else fmoney(150000 * 100, "AED")} may cost {fmoney(amt, cur)} a year. Read more on our blog.')
    elif cls == 'otp':
        subj = pick(['OTP for login', 'Your one time password', 'Verification code'])
        body = f'{R.randint(100000, 999999)} is your OTP to log in to your {name} account. Valid for 10 minutes. Do not share it with anyone.'
    elif cls == 'kyc':
        subj = pick(['Update your KYC details', 'Action needed: update your Emirates ID', 'CKYC update request'])
        body = f'{greet(region)}\nAs per regulatory guidelines, please update your KYC documents. Your policy servicing may be affected if not updated by {fdate(d)}.'
    elif cls == 'survey':
        subj = pick(['How was your claim experience?', 'Rate us', 'We value your feedback'])
        body = 'Your claim was closed recently. Please take 2 minutes to rate your experience on a scale of 1 to 10. Your feedback helps us serve you better.'
    elif cls == 'hr_group':
        frm = pick(['HR Team <hr@example-employer.com>', 'People Ops <people@demo-corp.ae>'])
        subj = pick(['Group medical insurance enrolment window open', 'Add dependants to group health cover by Friday'])
        body = (f'Hi all,\nThe annual enrolment for group medical insurance with {name} is open until {fdate(d)}. '
                f'Dependant premium is {fmoney(amt, cur)} per member per year, deducted from payroll. Reply with the form.')
    elif cls == 'card_ad_bank':
        frm = pick(['Emirates NBD <offers@emiratesnbd.com>', 'HDFC Bank <offers@hdfcbank.net>',
                    'ADCB <noreply@adcb.com>', 'ICICI Bank <offers@icicibank.com>'])
        subj = pick(['Free travel insurance with your card', 'Insure your purchases with Card Protect',
                     'Get life cover at AED 30 a month'])
        body = f'Activate Card Protect for just {fmoney(rnd_minor(20, 99), cur)} a month and get insurance cover on your purchases. Policy issued by {name}. T&C apply.'
    elif cls == 'airline_travel_offer':
        frm = pick(['Emirates <do-not-reply@emirates.example>', 'IndiGo <offers@goindigo.example>'])
        subj = 'Add travel insurance to your trip'
        body = f'Your booking PNR {R.randint(100000, 999999)} is confirmed. Add travel insurance from {fmoney(amt, cur)} powered by {name}. Booking reference only; no insurance purchased yet.'
    elif cls == 'comparison_offer':
        bname, bdom = pick(BROKERS[region])
        frm = f'{bname} <offers@{bdom}>'
        subj = pick(['Compare 40+ insurers and save', 'Your car insurance could be cheaper', 'Term plan for Rs 490/month'])
        body = f'Compare plans from {name} and others. Premiums starting {fmoney(amt, cur)}. Get instant quotes. Not a renewal notice.'
    elif cls == 'claim_howto':
        subj = pick(['How to file a claim in 3 easy steps', 'Know your claim process'])
        body = 'Step 1: intimate the claim within 24 hours. Step 2: submit documents. Step 3: track your claim status in the app. Claim settlement ratio 98.6%.'
    elif cls == 'bank_statement':
        frm = pick(['Emirates NBD <statements@emiratesnbd.com>', 'Axis Bank <statements@axisbank.com>'])
        subj = 'Your credit card statement'
        body = (f'Statement date {fdate(TODAY)}\nTotal amount due {fmoney(rnd_minor(1000, 20000), cur)}\n'
                f'{fdate(TODAY - dt.timedelta(days=4))} {name.upper()} PREMIUM {fmoney(amt, cur)}\nMinimum due {fmoney(rnd_minor(100, 900), cur)}')
    elif cls == 'dealer_service':
        frm = pick(['Al Futtaim Toyota <service@toyota.example.ae>', 'Maruti Service <service@dealer.example.in>'])
        subj = 'Your vehicle service is due'
        body = f'Your car is due for its 20,000 km service on {fdate(d)}. Book now. Tip: renew your motor insurance with us and get free car wash.'
    elif cls == 'premium_hike_article':
        frm = 'Money Weekly <news@moneyweekly.example>'
        subj = 'Health insurance premiums set to rise 15% next year'
        body = f'Insurers including {name} plan to raise premiums at renewal. A typical policy now costs {fmoney(amt, cur)}. Here is how to prepare.'
    elif cls == 'abandoned_cart':
        subj = pick(['You left something behind', 'Complete your purchase', 'Your policy is just one step away'])
        body = f'You were close to buying {kw} for {fmoney(amt, cur)}. Complete your payment before {fdate(d)} to lock this price. No policy has been issued yet.'
    elif cls == 'policy_loan_offer':
        subj = 'Pre-approved loan against your policy'
        body = f'You are eligible for a loan of up to {fmoney(rnd_minor(50000, 500000, cents=False), cur)} against your policy at attractive interest. Apply now.'
    elif cls == 'tax_cert':
        subj = pick(['Premium paid certificate for FY 2025-26', 'Your 80D tax certificate'])
        body = f'Please find attached the premium paid certificate for the financial year 2025-26 for income tax purposes. Total premium for the year: {fmoney(amt, cur)}.'
    elif cls == 'webinar':
        subj = 'Join our free webinar on retirement planning'
        body = f'Register for our webinar on {fdate(d)} at 6 PM. Learn how life insurance fits your financial plan.'
    elif cls == 'lead_form':
        subj = 'Thanks for your enquiry'
        body = f'Our advisor will call you shortly about {kw}. Reference {R.randint(10**6, 10**7)}. Indicative premium {fmoney(amt, cur)}.'
    else:  # utility_bill
        frm = pick(['DEWA <noreply@dewa.example.ae>', 'BESCOM <bills@bescom.example.in>'])
        subj = 'Your bill is ready'
        body = f'Bill amount {fmoney(rnd_minor(150, 900), cur)} due on {fdate(d)}. Account {R.randint(10**9, 10**10)}.'
    if R.random() < 0.25:
        body = as_html([l for l in body.split('\n')], [], [])
    rec = dt.datetime.combine(TODAY - dt.timedelta(days=R.randint(0, 30)), dt.time(9, 0))
    return dict(id=f'insneg-{cls}-{idx:02d}', source=f'negative:{cls}', region=region, fresh_brand=False,
                tags=[cls], broker=None, **{'from': frm}, subject=subj, body=body,
                received_at=rec.isoformat() + 'Z', expect=None)


# ================================================================ DEPOSITS

BANKS = [
    # name, aliases, domains, country, currencies, islamic
    ('Emirates NBD', ['emirates nbd', 'enbd'], ['emiratesnbd.com'], 'AE', ['AED', 'AED', 'USD'], False),
    ('ADCB', ['adcb', 'abu dhabi commercial'], ['adcb.com'], 'AE', ['AED', 'AED', 'USD'], False),
    ('FAB', ['fab', 'first abu dhabi'], ['bankfab.com'], 'AE', ['AED', 'AED', 'USD'], False),
    ('Mashreq', ['mashreq'], ['mashreq.com', 'mashreqneo.com'], 'AE', ['AED', 'AED', 'USD'], False),
    ('Dubai Islamic Bank', ['dubai islamic', 'dib'], ['dib.ae'], 'AE', ['AED'], True),
    ('RAKBANK', ['rakbank', 'rak bank', 'national bank of ras al khaimah'], ['rakbank.ae'], 'AE', ['AED'], False),
    ('CBD', ['cbd', 'commercial bank of dubai'], ['cbd.ae'], 'AE', ['AED'], False),
    ('HSBC UAE', ['hsbc'], ['hsbc.ae', 'mail.hsbc.ae'], 'AE', ['AED', 'USD'], False),
    ('Emirates Islamic', ['emirates islamic'], ['emiratesislamic.ae'], 'AE', ['AED'], True),
    ('ADIB', ['adib', 'abu dhabi islamic'], ['adib.ae'], 'AE', ['AED'], True),
    ('National Bank of Fujairah', ['fujairah', 'nbf'], ['nbf.ae'], 'AE', ['AED'], False),
    ('Ajman Bank', ['ajman bank'], ['ajmanbank.ae'], 'AE', ['AED'], True),
    ('Wio Bank', ['wio'], ['wio.io'], 'AE', ['AED'], False),
    ('Sharjah Islamic Bank', ['sharjah islamic', 'sib'], ['sib.ae'], 'AE', ['AED'], True),
    ('SBI', ['sbi', 'state bank of india'], ['sbi.co.in', 'alerts.sbi.co.in', 'sbi.bank.in'], 'IN', ['INR'], False),
    ('HDFC Bank', ['hdfc bank', 'hdfc'], ['hdfcbank.net', 'hdfcbank.com', 'hdfc.bank.in'], 'IN', ['INR'], False),
    ('ICICI Bank', ['icici'], ['icicibank.com', 'icici.bank.in'], 'IN', ['INR'], False),
    ('Axis Bank', ['axis'], ['axisbank.com', 'axis.bank.in'], 'IN', ['INR'], False),
    ('Kotak Mahindra Bank', ['kotak'], ['kotak.com', 'kotak.bank.in'], 'IN', ['INR'], False),
    ('Punjab National Bank', ['punjab national', 'pnb'], ['pnb.co.in', 'pnb.bank.in'], 'IN', ['INR'], False),
    ('Bank of Baroda', ['bank of baroda', 'baroda', 'bob'], ['bankofbaroda.com', 'bankofbaroda.bank.in'], 'IN', ['INR'], False),
    ('IDFC FIRST Bank', ['idfc'], ['idfcfirstbank.com'], 'IN', ['INR'], False),
    ('Yes Bank', ['yes bank'], ['yesbank.in'], 'IN', ['INR'], False),
    ('IndusInd Bank', ['indusind'], ['indusind.com'], 'IN', ['INR'], False),
    ('Bajaj Finance', ['bajaj finance', 'bajaj finserv'], ['bajajfinserv.in'], 'IN', ['INR'], False),
    ('Canara Bank', ['canara'], ['canarabank.com', 'canarabank.bank.in'], 'IN', ['INR'], False),
    ('Union Bank of India', ['union bank'], ['unionbankofindia.co.in'], 'IN', ['INR'], False),
    ('AU Small Finance Bank', ['au small finance', 'au bank'], ['aubank.in'], 'IN', ['INR'], False),
    ('Federal Bank', ['federal'], ['federalbank.co.in'], 'IN', ['INR'], False),
    ('Shriram Finance', ['shriram'], ['shriramfinance.in'], 'IN', ['INR'], False),
    ('Ujjivan Small Finance Bank', ['ujjivan'], ['ujjivansfb.in'], 'IN', ['INR'], False),
    ('Bank of India', ['bank of india'], ['bankofindia.co.in'], 'IN', ['INR'], False),
    ('IDBI Bank', ['idbi'], ['idbibank.co.in'], 'IN', ['INR'], False),
    ('South Indian Bank', ['south indian'], ['southindianbank.com'], 'IN', ['INR'], False),
    ('Equitas Small Finance Bank', ['equitas'], ['equitasbank.com'], 'IN', ['INR'], False),
    ('Indian Overseas Bank', ['indian overseas', 'iob'], ['iob.in'], 'IN', ['INR'], False),
]
BANKS_IN_BRIEF = {'Emirates NBD', 'ADCB', 'FAB', 'Mashreq', 'Dubai Islamic Bank', 'RAKBANK', 'CBD', 'HSBC UAE',
                  'SBI', 'HDFC Bank', 'ICICI Bank', 'Axis Bank', 'Kotak Mahindra Bank', 'Punjab National Bank',
                  'Bank of Baroda', 'IDFC FIRST Bank', 'Yes Bank', 'IndusInd Bank', 'Bajaj Finance'}


def bank_sender(b):
    name, _, domains, country, _, _ = b
    local = pick(['alerts', 'noreply', 'no-reply', 'customercare', 'deposits', 'donotreply', 'information',
                  'ebanking', 'notifications', 'e-statements'])
    disp = pick([name, f'{name} Alerts', '', f'{name} Customer Care'])
    a = f'{local}@{pick(domains)}'
    return f'{disp} <{a}>' if disp else a


def tenure_text(months, days):
    y, m = divmod(months, 12)
    opts = []
    if days == 0 and months:
        if m == 0:
            opts += [f'{y} Year' + ('s' if y > 1 else ''), f'{y} Yrs', f'{months} Months', f'{y}Y']
        else:
            opts += [f'{y} Year {m} Months' if y else f'{m} Months', f'{months} Months', f'{months} M 0 D',
                     f'{y}Y {m}M' if y else f'{m}M']
    elif months == 0:
        opts += [f'{days} Days', f'{days} days', f'0 Months {days} Days', f'{days}D']
    else:
        opts += [f'{months} Months {days} Days', f'{y} Year(s) {m} Month(s) {days} Day(s)' if y else f'{m} Months {days} Days',
                 f'{months}M {days}D']
    return pick(opts)


def fd_number(country):
    d = lambda n: ''.join(str(R.randint(0, 9)) for _ in range(n))
    full = pick([d(14), d(12), d(11), d(16), f'{d(4)}{d(3)}{d(6)}', f'0{d(3)}-{d(6)}-{d(3)}'])
    al = ''.join(c for c in full if c.isdigit())
    shown = wpick([(full, 3), ('X' * (len(al) - 4) + al[-4:], 4), ('****' + al[-4:], 2),
                   ('xxxxxxxx' + al[-4:], 1), (f'ending {al[-4:]}', 1)])
    return shown, al[-4:]


def rate_text(bps):
    p = bps / 100
    s = f'{p:.2f}'.rstrip('0').rstrip('.') if R.random() < 0.4 else f'{p:.2f}'
    return pick([f'{s}%', f'{s}% p.a.', f'{s} % per annum', f'{s}% p.a', f'{s}%p.a.'])


def dep_amount(country, cur):
    if cur == 'INR':
        return pick([R.randint(10, 500) * 1000, R.randint(1, 50) * 100000, R.randint(5000, 99999)]) * 100
    if cur == 'USD':
        return R.randint(5, 200) * 1000 * 100
    return pick([R.randint(10, 500) * 1000, R.randint(10000, 99999)]) * 100


def interest(principal, bps, months, days, cur):
    years = (months * 30.4167 + days) / 365
    if cur == 'INR':
        return int(principal * ((1 + bps / 40000) ** (4 * years) - 1))
    return int(principal * bps / 10000 * years)


def dep_positive(b, kind, idx):
    name, aliases, domains, country, curs, islamic = b
    cur = pick(curs)
    principal = dep_amount(country, cur)
    bps = (R.randint(550, 830) if cur == 'INR' else R.randint(250, 520)) + pick([0, 0, 5, 10, 25, 50])
    if R.random() < 0.3:
        months, days = 0, pick([91, 181, 222, 333, 400, 444, 555])
    elif R.random() < 0.2:
        months, days = pick([12, 15, 18, 24]), pick([1, 10, 15])
    else:
        months, days = pick([3, 6, 9, 12, 12, 13, 15, 18, 24, 36, 60]), 0
    start = rand_date(-20, 0) if kind in ('opened', 'renewed') else rand_date(-800, -60)
    mat = add_months(start, months, days)
    shown_no, last4 = fd_number(country)
    show_no = R.random() < 0.92
    intr = interest(principal, bps, months, days, cur)
    mat_amt = principal + intr
    rate_word = pick(['Expected Profit Rate', 'Profit Rate', 'Anticipated Profit Rate']) if islamic else \
        pick(['Rate of Interest', 'Interest Rate', 'ROI', 'Rate'])
    dep_word = pick(['Wakala Deposit', 'Investment Deposit', 'Mudaraba Term Deposit', 'Term Deposit']) if islamic else \
        (pick(['Fixed Deposit', 'Term Deposit', 'FD']) if country == 'IN' else pick(['Fixed Deposit', 'Term Deposit', 'Time Deposit', 'Fixed Deposit']))
    exp = dict(kind=kind, bank=name, bank_aliases=aliases, country=country, currency=cur, principal_minor=principal,
               rate_bps=None, start_on=None, matures_on=None, maturity_amount_minor=None, last4=last4 if show_no else None)
    pre, fields, post = [greet(country)], [], []
    title = None
    variant = kind
    savings = f'XXXXXXXX{R.randint(1000, 9999)}'
    if kind == 'opened':
        variant = pick(['table', 'table', 'prose', 'sbi_etdr' if name == 'SBI' else 'table', 'nbfc' if name in ('Bajaj Finance', 'Shriram Finance') else 'prose'])
        subj = pick([f'Your {dep_word} has been booked', f'{dep_word} Confirmation', f'{dep_word} Advice',
                     f'Confirmation of {dep_word} opening', f'New {dep_word} opened successfully', f'{dep_word} booking confirmation - {shown_no if show_no else ""}'.strip(' -'),
                     'Your deposit is now active'])
        if variant == 'sbi_etdr':
            subj = pick(['e-TDR / e-STDR Advice', 'Fixed Deposit Advice - State Bank of India'])
            pre.append('Your e-TDR has been opened successfully through Internet Banking. Details are as under:')
            fields = [('Account No', shown_no), ('Amount', fmoney(principal, cur)), ('Date of Deposit', fdate(start)),
                      ('Period', tenure_text(months, days)), ('Rate of Interest', rate_text(bps)),
                      ('Date of Maturity', fdate(mat)), ('Maturity Value', fmoney(mat_amt, cur)),
                      ('Debit Account', savings)]
            exp.update(rate_bps=bps, start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mat_amt, last4=last4)
        elif variant == 'nbfc':
            subj = pick(['Fixed Deposit Receipt (FDR) issued', 'Your FD with us is confirmed', 'Welcome! Your Fixed Deposit is booked'])
            pre.append('Thank you for investing in our Fixed Deposit. Your FD Receipt is attached.')
            fields = [('FD Number', shown_no), ('Deposit Amount', fmoney(principal, cur)), ('Scheme', pick(['Cumulative', 'Non-Cumulative - Monthly'])),
                      ('Interest Rate', rate_text(bps)), ('Tenor', tenure_text(months, days)), ('Investment Date', fdate(start)),
                      ('Maturity Date', fdate(mat)), ('Maturity Amount', fmoney(mat_amt, cur))]
            exp.update(rate_bps=bps, start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mat_amt, last4=last4)
        elif variant == 'prose':
            pre.append(pick([
                f'Your {dep_word} {"no. " + shown_no + " " if show_no else ""}for {fmoney(principal, cur)} has been booked on {fdate(start)} for {tenure_text(months, days)} at {rate_text(bps)}. It will mature on {fdate(mat)}.',
                f'We are pleased to confirm that a {dep_word} of {fmoney(principal, cur)} has been opened {"(" + shown_no + ") " if show_no else ""}with a {rate_word.lower()} of {rate_text(bps)}. Maturity date: {fdate(mat)}.',
            ]))
            exp.update(rate_bps=bps, matures_on=iso(mat))
            if 'booked on' in pre[-1]:
                exp['start_on'] = iso(start)
            if R.random() < 0.5:
                pre.append(f'Amount payable on maturity: {fmoney(mat_amt, cur)}.')
                exp['maturity_amount_minor'] = mat_amt
            pre.append(f'The amount has been debited from your account {savings}.')
        else:
            pre.append(pick(['Thank you for banking with us. Your deposit has been booked with the following details:',
                             f'Your {dep_word} request has been processed successfully.',
                             'Please find below the details of your new deposit.']))
            fields = []
            if show_no:
                fields.append((pick(['Deposit Number', 'FD Account No.', 'Deposit Account', 'Deposit No', 'Reference Number']), shown_no))
            fields += [(pick(['Principal Amount', 'Deposit Amount', 'Amount', 'Principal']), fmoney(principal, cur)),
                       (rate_word, rate_text(bps))]
            show_start = R.random() < 0.85
            show_mat = R.random() < 0.85 or not show_start
            if show_start:
                fields.append((pick(['Value Date', 'Start Date', 'Deposit Date', 'Date of Opening', 'Booking Date']), fdate(start)))
                exp['start_on'] = iso(start)
            fields.append((pick(['Tenure', 'Tenor', 'Period', 'Term']), tenure_text(months, days)))
            if show_mat:
                fields.append(('Maturity Date', fdate(mat)))
                exp['matures_on'] = iso(mat)
            elif show_start:
                exp['matures_on'] = iso(mat)  # derivable from start + tenure
            if R.random() < 0.7:
                fields.append((pick(['Maturity Amount', 'Maturity Value', 'Amount at Maturity', 'Expected maturity amount']), fmoney(mat_amt, cur)))
                exp['maturity_amount_minor'] = mat_amt
            if R.random() < 0.5:
                fields.append((pick(['Interest Payout', 'Interest Payment', 'Profit Distribution']), pick(['On Maturity', 'Monthly', 'Quarterly', 'Reinvest'])))
            if R.random() < 0.5:
                fields.append((pick(['Maturity Instruction', 'Auto Renewal', 'Renewal Instruction']),
                               pick(['Auto renew principal and interest', 'Yes', 'No - credit to account', 'Renew principal only'])))
            fields.append((pick(['Debit Account', 'Funded from', 'Linked Account']), savings))
            exp['rate_bps'] = bps
            if country == 'IN' and R.random() < 0.3:
                fields.append(('Nominee', 'Registered'))
    elif kind == 'renewed':
        subj = pick([f'Your {dep_word} has been renewed', f'{dep_word} Renewal Advice', f'Auto renewal of {dep_word}',
                     'Deposit rollover confirmation', f'Renewal confirmation for {dep_word} {shown_no if show_no else ""}'.strip()])
        pre.append(pick([
            f'Your {dep_word} {shown_no + " " if show_no else ""}matured and has been automatically renewed as per your instructions.',
            f'As instructed, your deposit has been rolled over for a further period of {tenure_text(months, days)}.',
        ]))
        fields = []
        if show_no:
            fields.append((pick(['Deposit No', 'FD Number', 'Account Number']), shown_no))
        fields += [(pick(['Renewed Amount', 'Principal Amount', 'New Principal', 'Renewal Amount']), fmoney(principal, cur)),
                   (pick(['Renewal Date', 'New Start Date', 'Effective Date', 'Value Date']), fdate(start)),
                   (pick(['New Maturity Date', 'Maturity Date', 'Revised Maturity Date']), fdate(mat)),
                   (pick([rate_word, 'Applicable Rate', 'Renewal Rate']), rate_text(bps)),
                   (pick(['Tenure', 'Period']), tenure_text(months, days))]
        exp.update(rate_bps=bps, start_on=iso(start), matures_on=iso(mat))
        if R.random() < 0.6:
            fields.append(('Maturity Amount', fmoney(mat_amt, cur)))
            exp['maturity_amount_minor'] = mat_amt
        if R.random() < 0.4:
            old_p = int(principal / (1 + bps / 10000 * 0.9))
            post.append(f'Previous deposit amount: {fmoney(old_p, cur)}. Interest of {fmoney(principal - old_p, cur)} was added to the principal.')
    elif kind == 'matured':
        paid = mat
        subj = pick([f'Your {dep_word} has matured', f'{dep_word} Maturity Advice', 'Maturity proceeds credited',
                     f'{dep_word} {shown_no if show_no else ""} matured and closed'.replace('  ', ' ')])
        pre.append(pick([
            f'Your {dep_word} {shown_no + " " if show_no else ""}has matured on {fdate(mat)} and the maturity proceeds of {fmoney(mat_amt, cur)} have been credited to your account {savings}.',
            f'We wish to inform you that your deposit {"no. " + shown_no + " " if show_no else ""}reached maturity on {fdate(mat)}. {fmoney(mat_amt, cur)} has been credited to account ending {savings[-4:]}.',
        ]))
        fields = [(pick(['Principal', 'Principal Amount', 'Deposit Amount']), fmoney(principal, cur)),
                  (pick(['Interest Earned', 'Interest Paid', 'Profit Paid' if islamic else 'Interest']), fmoney(intr, cur))]
        if R.random() < 0.4:
            fields.append(('TDS Deducted', fmoney(0, cur)) if country == 'IN' else ('Deposit Opened On', fdate(start)))
        if fields[-1][0] == 'Deposit Opened On':
            exp['start_on'] = iso(start)
        exp.update(matures_on=iso(mat), maturity_amount_minor=mat_amt)
        if R.random() < 0.5:
            fields.append((rate_word, rate_text(bps)))
            exp['rate_bps'] = bps
    else:  # closed early
        close = add_months(start, max(1, months // 2), 0)
        pen_bps = bps - 100
        paid_int = interest(principal, pen_bps, max(1, months // 2), 0, cur)
        payout = principal + paid_int
        subj = pick([f'Premature closure of {dep_word}', f'{dep_word} closed', 'Deposit closure confirmation',
                     f'Your {dep_word} has been closed before maturity', 'Pre-mature withdrawal processed'])
        pre.append(pick([
            f'As requested, your {dep_word} {shown_no + " " if show_no else ""}has been closed prematurely on {fdate(close)}. The net amount of {fmoney(payout, cur)} has been credited to {savings}.',
            f'Your request for premature withdrawal of deposit {shown_no if show_no else ""} has been processed. Penalty of 1% has been applied on the contracted rate.',
        ]))
        fields = [(pick(['Principal Amount', 'Deposit Amount']), fmoney(principal, cur)),
                  (pick(['Interest paid (after penalty)', 'Interest Paid', 'Net Interest']), fmoney(paid_int, cur)),
                  (pick(['Net Amount Credited', 'Total Amount Paid', 'Closure Proceeds']), fmoney(payout, cur)),
                  (pick(['Closure Date', 'Date of Closure']), fdate(close))]
        if R.random() < 0.4:
            fields.append(('Original Maturity Date', fdate(mat)))
        exp.update(maturity_amount_minor=payout)
    post += [pick(['For any queries please call our 24x7 helpline.', 'This is an auto-generated mail. Please do not reply.',
                   'Deposits are insured by DICGC up to Rs. 5 lakh per depositor.' if country == 'IN' else 'Call 600 54 0000 for assistance.']),
             pick(['Regards,', 'Warm Regards,', 'Yours sincerely,']), name]
    if R.random() < 0.15:
        post.insert(0, pick(['Special offer: book a 444 day FD at 7.50% p.a. today!' if country == 'IN' else 'New: earn up to 5.25% on 12 month deposits. Book now in the app.',
                             'Pre-approved personal loan up to Rs. 10,00,000 available.' if country == 'IN' else 'Get a credit card with 0% instalments.']))
    body, style = build_body(pre, fields, post, title)
    frm = bank_sender(b)
    received = dt.datetime.combine(TODAY - dt.timedelta(days=R.randint(0, 20)), dt.time(R.randint(3, 18), R.randint(0, 59)))
    tags = [variant, style]
    if R.random() < 0.1:
        body = forward_wrap(frm, subj, body, received)
        frm = pick(FWD_FROM)
        subj = 'Fwd: ' + subj
        tags.append('forwarded')
        exp['country'] = None  # sender is the user; country not scored
    return dict(id=f'dep-{name.lower().replace(" ", "_")}-{idx:02d}', source=name, region=country,
                fresh_brand=name not in BANKS_IN_BRIEF, tags=tags, **{'from': frm}, subject=subj, body=body,
                received_at=received.isoformat() + 'Z', expect=exp)


DEP_NEG_CLASSES = ['rate_card', 'promo', 'maturity_reminder', 'interest_credit', 'interest_cert', 'statement',
                   'loan_offer', 'cash_deposit', 'cheque_deposit', 'security_deposit', 'rd_booking', 'dicgc',
                   'loan_against_fd', 'insurance_cross', 'salary_credit', 'fd_request_failed', 'tds_notice',
                   'card_statement', 'nre_rate', 'mutual_fund_sip']


def dep_negative(cls, idx):
    b = pick(BANKS)
    name, aliases, domains, country, curs, islamic = b
    cur = pick(curs)
    frm = bank_sender(b)
    amt = dep_amount(country, cur)
    bps = (R.randint(600, 850) if cur == 'INR' else R.randint(300, 525))
    d = rand_date(3, 40)
    no, _ = fd_number(country)
    if cls == 'rate_card':
        subj = pick(['Revised Fixed Deposit interest rates', 'New FD rates effective today', 'Term deposit rate sheet'])
        rows = '\n'.join(f'{t}\t{rate_text(bps - R.randint(0, 120))}\t{rate_text(bps - R.randint(0, 80) + 50)}'
                         for t in ['7 - 45 days', '46 - 179 days', '180 days - < 1 year', '1 year', '444 days', '2 - 3 years'])
        body = f'Effective {fdate(TODAY)}, the following rates apply for deposits below {fmoney(3 * 10**7 * 100, "INR") if cur == "INR" else fmoney(1000000 * 100, cur)}:\nTenure\tGeneral\tSenior Citizen\n{rows}'
    elif cls == 'promo':
        subj = pick([f'Earn {rate_text(bps)} on your savings!', 'Lock in high FD rates before they drop', 'Grow your money with a Fixed Deposit'])
        body = f'Book a Fixed Deposit of {fmoney(amt, cur)} for 444 days and earn {rate_text(bps)}. Maturity value up to {fmoney(int(amt * 1.09), cur)}. Open instantly in the app. T&C apply.'
    elif cls == 'maturity_reminder':
        subj = pick(['Your Fixed Deposit will mature soon', 'FD maturing in 7 days', 'Reminder: deposit maturity'])
        body = f'{greet(country)}\nYour Fixed Deposit {no} of {fmoney(amt, cur)} will mature on {fdate(d)}. Renew now at {rate_text(bps)} or update your maturity instructions.'
    elif cls == 'interest_credit':
        subj = 'Interest credited to your account'
        body = f'Interest of {fmoney(rnd_minor(100, 9000), cur)} on deposit {no} has been credited to your savings account {fd_number(country)[0]} on {fdate(TODAY)}.'
    elif cls == 'interest_cert':
        subj = pick(['Interest certificate for FY 2025-26', 'TDS certificate (Form 16A)'])
        body = f'Please find attached the interest certificate for FY 2025-26. Total interest paid on deposits: {fmoney(rnd_minor(1000, 90000), cur)}. TDS deducted: {fmoney(rnd_minor(0, 9000), cur)}.'
    elif cls == 'statement':
        subj = pick(['Your account statement for November 2026', 'e-Statement'])
        body = f'Opening balance {fmoney(amt, cur)}\n{fdate(TODAY - dt.timedelta(days=9))} TRF TO FD {no} {fmoney(amt // 2, cur)} DR\nClosing balance {fmoney(amt // 2, cur)}'
    elif cls == 'loan_offer':
        subj = pick(['Pre-approved personal loan for you', 'Home loan at attractive rates'])
        body = f'You are pre-approved for a loan of {fmoney(amt * 3, cur)} at {rate_text(bps + 300)} for {pick([12, 24, 60])} months. Apply now.'
    elif cls == 'cash_deposit':
        subj = pick(['Cash deposit successful', 'Deposit received in your account', 'CDM deposit confirmation'])
        body = f'Cash deposit of {fmoney(rnd_minor(500, 20000), cur)} into account {fd_number(country)[0]} at CDM on {fdate(TODAY)} was successful. Available balance {fmoney(amt, cur)}.'
    elif cls == 'cheque_deposit':
        subj = 'Cheque deposited'
        body = f'Cheque no. {R.randint(100000, 999999)} for {fmoney(rnd_minor(1000, 50000), cur)} deposited on {fdate(TODAY)} is under clearing. Expected credit on {fdate(TODAY + dt.timedelta(days=2))}.'
    elif cls == 'security_deposit':
        frm = pick(['DEWA <noreply@dewa.example.ae>', 'Landlord Properties <leasing@example-realty.ae>', 'Tata Power <billing@tatapower.example.in>'])
        subj = 'Security deposit refund'
        body = f'Your security deposit of {fmoney(rnd_minor(1000, 10000), cur)} has been refunded on {fdate(TODAY)}. Reference {R.randint(10**7, 10**8)}.'
    elif cls == 'rd_booking':
        subj = pick(['Recurring Deposit opened', 'Your RD has been booked'])
        body = f'Your Recurring Deposit {no} is open. Monthly instalment: {fmoney(rnd_minor(1000, 20000, cents=False), cur)}. Rate of interest: {rate_text(bps)}. Tenure: 24 Months. Maturity date: {fdate(add_months(TODAY, 24))}. First instalment debited today.'
    elif cls == 'dicgc':
        subj = 'Deposit insurance cover information'
        body = 'Your deposits with the bank are insured by DICGC up to Rs. 5,00,000 per depositor, covering savings, fixed, recurring and current deposits.'
    elif cls == 'loan_against_fd':
        subj = 'Instant loan against your Fixed Deposit'
        body = f'Get an overdraft of up to 90% of your FD value. Your FD {no} of {fmoney(amt, cur)} is eligible. Interest just 2% above the FD rate.'
    elif cls == 'insurance_cross':
        src = pick(INSURERS)
        frm = sender(src[0], src[2], src[3])
        subj = 'Policy renewal due'
        c2 = 'INR' if src[3] == 'IN' else 'AED'
        body = f'Policy No {policy_ref(src[0], src[3], H)}\nRenewal premium {fmoney(premium_for(src[3], H), c2)}\nDue date {fdate(d)}\nMaturity benefit {fmoney(rnd_minor(100000, 900000), c2)}'
    elif cls == 'salary_credit':
        subj = 'Salary credited'
        body = f'Your account {fd_number(country)[0]} has been credited with {fmoney(rnd_minor(8000, 60000), cur)} on {fdate(TODAY)} (SALARY). Available balance {fmoney(amt, cur)}.'
    elif cls == 'fd_request_failed':
        subj = 'Fixed Deposit request could not be processed'
        body = f'Your request to open a Fixed Deposit of {fmoney(amt, cur)} could not be processed due to insufficient balance. No deposit was booked. Please try again.'
    elif cls == 'tds_notice':
        subj = 'Submit Form 15G/15H to avoid TDS on deposit interest'
        body = f'Interest on your deposits may attract TDS. Submit Form 15G/15H before {fdate(d)}. Deposits worth {fmoney(amt, cur)} are linked to your customer ID.'
    elif cls == 'card_statement':
        subj = 'Credit card statement'
        body = f'Total due {fmoney(rnd_minor(1000, 30000), cur)} by {fdate(d)}. Minimum due {fmoney(rnd_minor(100, 1000), cur)}.'
    elif cls == 'nre_rate':
        subj = 'NRE / FCNR deposit rates for NRIs'
        body = f'Earn up to {rate_text(bps)} on NRE term deposits for 1 year. FCNR (USD) at {rate_text(bps - 200)}. Remit and book online.'
    else:
        subj = 'SIP registered successfully'
        body = f'Your SIP of {fmoney(rnd_minor(1000, 20000, cents=False), cur)} in Example Flexi Cap Fund is registered. First instalment on {fdate(d)}.'
    if R.random() < 0.25:
        body = as_html(body.split('\n'), [], [])
    rec = dt.datetime.combine(TODAY - dt.timedelta(days=R.randint(0, 30)), dt.time(9, 0))
    return dict(id=f'depneg-{cls}-{idx:02d}', source=f'negative:{cls}', region=country, fresh_brand=False, tags=[cls],
                **{'from': frm}, subject=subj, body=body, received_at=rec.isoformat() + 'Z', expect=None)


# ================================================================ CAS

def isin_check(base11):
    digits = ''.join(str(int(c, 36)) for c in base11)
    total = 0
    for i, ch in enumerate(reversed(digits)):
        n = int(ch)
        if i % 2 == 0:
            n *= 2
            if n > 9:
                n -= 9
        total += n
    return str((10 - total % 10) % 10)


def mk_isin(prefix):
    alnum = '0123456789ABCDEFGHJKLMNPQRSTUVWXYZ'
    if prefix == 'corp':
        base = f'INE{R.randint(100, 999)}{pick("ABCDEFGHJKLMNPQRSTUVWXYZ")}{pick(["07", "08"])}{pick(alnum)}{pick(alnum)}{R.randint(0, 9)}'
    elif prefix == 'eq':
        base = f'INE{R.randint(100, 999)}{pick("ABCDEFGHJK")}01{R.randint(0, 9)}{R.randint(0, 9)}{R.randint(0, 9)}'
    elif prefix == 'mf':
        base = f'INF{R.randint(100, 999)}{pick("ABCDEFGHJK")}01{pick(alnum)}{pick(alnum)}{R.randint(0, 9)}'
    elif prefix == 'gsec':
        base = f'IN00{R.randint(20, 26):02d}{R.randint(0, 9)}{R.randint(0, 9)}{R.randint(0, 9)}{R.randint(0, 9)}{R.randint(0, 9)}'
    elif prefix == 'sdl':
        base = f'IN{pick(["15", "22", "31", "29", "33"])}{R.randint(20, 26):02d}{R.randint(10000, 99999)}'
    elif prefix == 'tbill':
        base = f'IN0026{pick("XYZ")}{R.randint(1000, 9999)}'
    else:  # sgb
        base = f'IN00{R.randint(17, 24):02d}{R.randint(10000, 99999)}'
    base = base[:11]
    return base + isin_check(base)


MON2 = {1: 'JA', 2: 'FB', 3: 'MR', 4: 'AP', 5: 'MY', 6: 'JN', 7: 'JL', 8: 'AG', 9: 'SP', 10: 'OT', 11: 'NV', 12: 'DC'}
ISSUERS = ['DEMO HOUSING FINANCE LIMITED', 'EXAMPLE CAPITAL LIMITED', 'SAMPLE FINCORP LIMITED', 'TESTCO INFRASTRUCTURE LIMITED',
           'PLACEHOLDER GOLD LOANS LIMITED', 'MOCK MICROFINANCE LIMITED', 'FIXTURE POWER FINANCE CORPORATION LTD',
           'SYNTHETIC RURAL ELECTRIFICATION LIMITED', 'DUMMY BANK LIMITED', 'NOTREAL LEASING AND FINANCE LIMITED']


def rupees(minor, comma=True, dec=True):
    major, frac = divmod(minor, 100)
    s = lakh(major) if comma == 'lakh' else (f'{major:,}' if comma else str(major))
    return s + (f'.{frac:02d}' if dec else '')


def cas_holding(kind, stmt):
    """Returns dict of truth for one debt holding."""
    if kind == 'corp':
        coupon = pick([825, 875, 900, 925, 950, 1000, 1050, 1075, 815, 960])
        mat = dt.date(R.randint(2027, 2034), R.randint(1, 12), R.randint(1, 28))
        face = pick([1000, 1000, 1000, 100000, 10000]) * 100
        units = R.randint(1, 200) if face <= 100000 else R.randint(1, 10)
        price = int(face * R.uniform(0.97, 1.04))
        iss = pick(ISSUERS)
        sr = pick(['SR I', 'SR II', 'SR III', 'SERIES IV', 'TR 2 SR B'])
        name_nsdl = f'{iss} {sr} {coupon / 100:.2f} NCD {mat.day:02d}{MON2[mat.month]}{mat.year % 100:02d} FVRS{face // 100}'
        return dict(isin=mk_isin('corp'), name=name_nsdl, issuer=iss, security='corporateBond', units=units, face=face,
                    coupon=coupon, maturity=mat, year=None, perpetual=False, price=price, value=price * units)
    if kind == 'perp':
        coupon = pick([755, 810, 875])
        face = 1000000 * 100
        units = R.randint(1, 3)
        price = int(face * R.uniform(0.99, 1.02))
        iss = pick(['DUMMY BANK LIMITED', 'EXAMPLE PUBLIC SECTOR BANK'])
        return dict(isin=mk_isin('corp'), name=f'{iss} {coupon / 100:.2f} BASEL III AT1 PERPETUAL BONDS SR I', issuer=iss,
                    security='corporateBond', units=units, face=face, coupon=coupon, maturity=None, year=None,
                    perpetual=True, price=price, value=price * units)
    if kind == 'gsec':
        coupon = pick([718, 726, 710, 734, 654, 699])
        mat = dt.date(R.randint(2029, 2053), pick([4, 8, 11, 12, 6]), pick([14, 22, 15, 1]))
        units = R.randint(10, 500) * 10
        face = 100 * 100
        price = int(face * R.uniform(0.96, 1.04))
        return dict(isin=mk_isin('gsec'), name=f'GOI {coupon / 100:.2f}% {mat.year}' if R.random() < 0.5 else f'{coupon / 100:.2f}% GS {mat.year}',
                    issuer='GOI', security='government', units=units, face=face, coupon=coupon, maturity=mat, year=mat.year,
                    perpetual=False, price=price, value=price * units)
    if kind == 'sdl':
        coupon = pick([718, 745, 762, 701])
        mat = dt.date(R.randint(2030, 2040), pick([3, 9, 10]), pick([12, 26]))
        state = pick(['TAMIL NADU', 'MAHARASHTRA', 'KERALA', 'GUJARAT', 'KARNATAKA'])
        units = R.randint(10, 200) * 10
        face = 100 * 100
        price = int(face * R.uniform(0.97, 1.03))
        return dict(isin=mk_isin('sdl'), name=f'{coupon / 100:.2f}% {state} SDL {mat.year}', issuer=state, security='government',
                    units=units, face=face, coupon=coupon, maturity=mat, year=mat.year, perpetual=False, price=price, value=price * units)
    if kind == 'tbill':
        days = pick([91, 182, 364])
        mat = stmt + dt.timedelta(days=R.randint(20, days))
        units = R.randint(10, 100) * 10
        face = 100 * 100
        price = int(face * R.uniform(0.96, 0.995))
        return dict(isin=mk_isin('tbill'), name=f'GOI TBILL {days}D {mat.day:02d}{calendar.month_abbr[mat.month].upper()}{mat.year % 100:02d}',
                    issuer='GOI', security='government', units=units, face=face, coupon=0, maturity=mat, year=mat.year,
                    perpetual=False, price=price, value=price * units)
    # sgb
    yr = R.randint(2027, 2032)
    issue = dt.date(yr - 8, pick([1, 3, 6, 8, 11]), pick([5, 10, 20]))
    mat = dt.date(issue.year + 8, issue.month, issue.day)
    units = R.randint(2, 60)
    price = R.randint(12500, 13900) * 100
    series = pick(['SR-I', 'SR-II', 'SR-III', 'SR-IV', 'SR-VI', 'SR-VIII'])
    return dict(isin=mk_isin('sgb'), name=f'SGB 2.50% {mat.year} {series}' if R.random() < 0.5 else f'SOVEREIGN GOLD BONDS {mat.year - 8}-{(mat.year - 7) % 100:02d} {series.replace("-", " ")} 2.50%',
                issuer='RBI', security='goldBond', units=units, face=None, coupon=250, maturity=mat, year=mat.year,
                perpetual=False, price=price, value=price * units)


def eq_row():
    return dict(isin=mk_isin('eq'), name=pick(['EXAMPLE INDUSTRIES LIMITED', 'SAMPLE SOFTWARE LTD', 'MOCK MOTORS LIMITED']),
                units=R.randint(1, 300), price=R.randint(100, 4000) * 100)


def mf_row():
    return dict(isin=mk_isin('mf'), name=pick(['EXAMPLE FLEXI CAP FUND - DIRECT PLAN - GROWTH', 'SAMPLE LIQUID FUND DIRECT GROWTH']),
                units=round(R.uniform(10, 900), 3), price=R.randint(1000, 90000))


def cas_samples():
    samples = []

    def label(h, merged_units=None, merged_value=None):
        return dict(isin=h['isin'], security=h['security'], units=merged_units or h['units'],
                    face_value_minor=h['face'], coupon_bps=h['coupon'],
                    matures_on=iso(h['maturity']) if h['maturity'] else None,
                    maturity_year=h['year'] if h['maturity'] is None and not h['perpetual'] else (h['maturity'].year if h['maturity'] else None),
                    perpetual=h['perpetual'], value_minor=merged_value or h['value'])

    def name_only_maturity(lb, h):
        """No maturity column: score only what the security name prints."""
        n = h['name'] if h['security'] != 'corporateBond' else None
        if h['security'] == 'corporateBond':
            return lb  # caller decides (CDSL names carry the full date)
        if 'TBILL' in n:
            return lb  # full date in the name
        lb['matures_on'] = None
        lb['maturity_year'] = h['maturity'].year if str(h['maturity'].year) in n else None
        return lb

    # ---- 1. NSDL, debt tables with columns (period ending Nov 2026), page break inside a table, wrapped name
    stmt = dt.date(2026, 11, 30)
    corp = [cas_holding('corp', stmt) for _ in range(4)] + [cas_holding('perp', stmt)]
    gov = [cas_holding('gsec', stmt), cas_holding('sdl', stmt), cas_holding('tbill', stmt)]
    sgb = [cas_holding('sgb', stmt) for _ in range(2)]
    eqs = [eq_row() for _ in range(3)]
    mfs = [mf_row() for _ in range(2)]
    L = ['NSDL', 'National Securities Depository Limited',
         'Consolidated Account Statement', 'Statement for the period from 01-Nov-2026 to 30-Nov-2026',
         'SYNTHETIC USER NAME', 'FLAT 0, EXAMPLE TOWERS, TEST CITY 400000', 'PAN: XXXXX0000X',
         'YOUR CONSOLIDATED PORTFOLIO VALUE ₹ 9,99,999.00', '',
         'NSDL Demat Account', 'EXAMPLE SECURITIES LIMITED DP ID: IN300000 Client ID: 10000001',
         'Equities (E)',
         'ISIN Stock Symbol Company Name Face Value(₹) No. of Shares Market Price(₹) Value in ₹']
    for e in eqs:
        L.append(f'{e["isin"]} EXMPL {e["name"]} 10.00 {e["units"]} {rupees(e["price"])} {rupees(e["price"] * e["units"])}')
    L.append('Sub Total 0.00')
    L.append('Corporate Bonds (C)')
    L.append('ISIN Company Name Coupon Rate Maturity Date Face Value(₹) No. of Bonds Market Price/ Face Value(₹) Value in ₹')
    for i, h in enumerate(corp):
        mat = h['maturity'].strftime('%d-%m-%Y') if h['maturity'] else 'Perpetual'
        name = h['name']
        if i == 1:  # wrapped name across a line
            cut = name.rfind(' ', 0, 30)
            L.append(f'{h["isin"]} {name[:cut]}')
            L.append(f'{name[cut + 1:]} {h["coupon"] / 100:.2f} {mat} {rupees(h["face"])} {h["units"]} {rupees(h["price"])} {rupees(h["value"])}')
        else:
            L.append(f'{h["isin"]} {name} {h["coupon"] / 100:.2f} {mat} {rupees(h["face"])} {h["units"]} {rupees(h["price"])} {rupees(h["value"])}')
        if i == 2:
            L += ['', 'Page 2 of 6', 'NSDL Consolidated Account Statement', 'Corporate Bonds (C) (contd.)',
                  'ISIN Company Name Coupon Rate Maturity Date Face Value(₹) No. of Bonds Market Price/ Face Value(₹) Value in ₹']
    L.append(f'Sub Total {rupees(sum(h["value"] for h in corp))}')
    L.append('Government Securities (G)')
    L.append('ISIN Security Name Coupon Rate Maturity Date Face Value(₹) No. of Units Market Price(₹) Value in ₹')
    for h in gov:
        L.append(f'{h["isin"]} {h["name"]} {h["coupon"] / 100:.2f} {h["maturity"].strftime("%d-%m-%Y")} {rupees(h["face"])} {h["units"]} {rupees(h["price"])} {rupees(h["value"])}')
    L.append(f'Sub Total {rupees(sum(h["value"] for h in gov))}')
    L.append('Sovereign Gold Bonds (S)')
    L.append('ISIN Security Name Coupon Rate Maturity Date No. of Units (grams) Market Price per unit(₹) Value in ₹')
    for h in sgb:
        L.append(f'{h["isin"]} {h["name"]} 2.50 {h["maturity"].strftime("%d-%m-%Y")} {h["units"]} {rupees(h["price"])} {rupees(h["value"])}')
    L.append('Mutual Fund Folios (F)')
    L.append('ISIN UCC ISIN Description Folio No. No. of Units Average Cost Per Units ₹ Total Cost ₹ Current NAV per unit in ₹ Current Value in ₹')
    for m in mfs:
        L.append(f'{m["isin"]} MFXXXX {m["name"]} 1234567/89 {m["units"]:.3f} 10.0000 {rupees(int(m["units"] * 1000))} {m["price"] / 100:.4f} {rupees(int(m["units"] * m["price"]))}')
    samples.append(('nsdl_nov2026_full', 'nsdl', iso(stmt), L, [label(h) for h in corp + gov + sgb], len(eqs), len(mfs)))

    # ---- 2. CDSL, two BO accounts, same NCD in both (merge), names carry coupon and maturity, rupee shows as backtick
    stmt = dt.date(2026, 10, 31)
    a = [cas_holding('corp', stmt) for _ in range(3)] + [cas_holding('sgb', stmt), cas_holding('gsec', stmt)]
    shared = a[0]
    extra_units = R.randint(1, 20)
    b = [cas_holding('corp', stmt), cas_holding('tbill', stmt)]
    eqs = [eq_row() for _ in range(2)]

    def cdsl_name(h):
        if h['security'] == 'corporateBond':
            m = h['maturity']
            return f'{h["issuer"]} SEC RED NCD {h["coupon"] / 100:.2f}% {m.day:02d}{calendar.month_abbr[m.month].upper()}{m.year} FV RS {h["face"] // 100}'
        return h['name']

    def cdsl_row(h, units=None, value=None):
        u = units or h['units']
        v = value or h['value']
        z = '0.000'
        return f'{h["isin"]} {cdsl_name(h)} {u:.3f} {z} {z} {z} {u:.3f} {z} {z} {z} {z} {z} {rupees(h["price"])} {rupees(v)}'

    L = ['CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED', 'CONSOLIDATED ACCOUNT STATEMENT',
         'CAS ID: 00000000 STATEMENT FOR THE PERIOD FROM 01-10-2026 TO 31-10-2026', 'SYNTHETIC INVESTOR', 'PAN : XXXXX1111X', '',
         'DP Name : EXAMPLE BROKING LIMITED   BO ID : 1200000000000001',
         'HOLDING STATEMENT AS ON 31-10-2026',
         'ISIN Security Current Bal Frozen Bal Pledge Bal Pledge Setup Bal Free Bal Lock-in Bal Earmarked Bal Lent Bal Safekeep Bal Borrowed Bal Market Price / Face Value Value (`)']
    for e in eqs:
        L.append(f'{e["isin"]} {e["name"]} - EQUITY SHARES {e["units"]:.3f} 0.000 0.000 0.000 {e["units"]:.3f} 0.000 0.000 0.000 0.000 0.000 {rupees(e["price"])} {rupees(e["price"] * e["units"])}')
    for h in a:
        L.append(cdsl_row(h))
    L.append(f'Portfolio Value ` {rupees(sum(h["value"] for h in a))}')
    L += ['', 'DP Name : SAMPLE CAPITAL SERVICES LTD   BO ID : 1300000000000002', 'HOLDING STATEMENT AS ON 31-10-2026',
          'ISIN Security Current Bal Frozen Bal Pledge Bal Pledge Setup Bal Free Bal Lock-in Bal Earmarked Bal Lent Bal Safekeep Bal Borrowed Bal Market Price / Face Value Value (`)']
    L.append(cdsl_row(shared, extra_units, shared['price'] * extra_units))
    for h in b:
        L.append(cdsl_row(h))
    labels = [label(shared, shared['units'] + extra_units, shared['value'] + shared['price'] * extra_units)] + \
        [name_only_maturity(label(h), h) for h in a[1:] + b]
    # CDSL rows show no face value column: the face value is in the name for NCDs only
    for lb, h in zip(labels, [shared] + a[1:] + b):
        if h['security'] != 'corporateBond':
            lb['face_value_minor'] = None
    samples.append(('cdsl_oct2026_two_accounts', 'cdsl', iso(stmt), L, labels, len(eqs), 0))

    # ---- 3. NSDL, values without commas, 'Rs.' headers, NSDL two-letter month names only in the security name
    #         (no maturity column), two demat accounts holding the same G-sec
    stmt = dt.date(2026, 9, 30)
    corp = [cas_holding('corp', stmt) for _ in range(3)]
    g = cas_holding('gsec', stmt)
    g_units2 = R.randint(10, 100) * 10
    sgb = [cas_holding('sgb', stmt)]
    L = ['NSDL CONSOLIDATED ACCOUNT STATEMENT', 'For the half year ended 30 September 2026', 'Statement Date: 30/09/2026', '',
         'NSDL Demat Account - 1', 'DP ID IN301000 Client ID 20000002',
         'Corporate Bonds', 'ISIN | Security | No. of Bonds | Market Price (Rs.) | Value (Rs.)']
    for h in corp:
        L.append(f'{h["isin"]} | {h["name"]} | {h["units"]} | {rupees(h["price"], comma=False)} | {rupees(h["value"], comma=False)}')
    L += ['Government Securities', 'ISIN | Security | No. of Units | Market Price (Rs.) | Value (Rs.)',
          f'{g["isin"]} | {g["name"]} | {g["units"]} | {rupees(g["price"], comma=False)} | {rupees(g["value"], comma=False)}',
          '', 'NSDL Demat Account - 2', 'DP ID IN302000 Client ID 30000003',
          'Government Securities', 'ISIN | Security | No. of Units | Market Price (Rs.) | Value (Rs.)',
          f'{g["isin"]} | {g["name"]} | {g_units2} | {rupees(g["price"], comma=False)} | {rupees(g["price"] * g_units2, comma=False)}',
          'Sovereign Gold Bonds', 'ISIN | Security | Units | Market Price (Rs.) | Value (Rs.)']
    for h in sgb:
        L.append(f'{h["isin"]} | {h["name"]} | {h["units"]} | {rupees(h["price"], comma=False)} | {rupees(h["value"], comma=False)}')
    labels = [label(h) for h in corp]
    for lb in labels:  # maturity only as an NSDL two-letter month code in the name: not scored
        lb['matures_on'] = None
        lb['maturity_year'] = None
    gl = label(g, g['units'] + g_units2, g['value'] + g['price'] * g_units2)
    gl['face_value_minor'] = None
    gl['matures_on'] = None  # only the year is printed
    gl['maturity_year'] = g['maturity'].year
    labels.append(gl)
    for h in sgb:
        labels.append(name_only_maturity(label(h), h))
    samples.append(('nsdl_sep2026_pipes_no_maturity_col', 'nsdl', iso(stmt), L, labels, 0, 0))

    # ---- 4. CDSL, no thousands separators, date "31/08/2026", lakh-grouped value, ₹ header, SDL and T-bill
    stmt = dt.date(2026, 8, 31)
    hs = [cas_holding('sdl', stmt), cas_holding('tbill', stmt), cas_holding('corp', stmt), cas_holding('corp', stmt)]
    L = ['Central Depository Services (India) Limited', 'Consolidated Account Statement', 'Period: 01/08/2026 - 31/08/2026', '',
         'BO ID: 1200000000000099', 'Holding Statement as on 31/08/2026',
         'ISIN Security Current Bal Free Bal Pledge Bal Market Price Value (₹)']
    for h in hs:
        nm = cdsl_name(h)
        L.append(f'{h["isin"]} {nm} {h["units"]:.3f} {h["units"]:.3f} 0.000 {rupees(h["price"], comma="lakh")} {rupees(h["value"], comma="lakh")}')
    labels = [label(h) for h in hs]
    for lb, h in zip(labels, hs):
        if h['security'] != 'corporateBond':
            lb['face_value_minor'] = None
        name_only_maturity(lb, h)
    samples.append(('cdsl_aug2026_lakh_grouping', 'cdsl', iso(stmt), L, labels, 0, 0))

    # ---- 5. negative: NSDL CAS with only equities and mutual funds
    stmt = dt.date(2026, 11, 30)
    eqs = [eq_row() for _ in range(4)]
    mfs = [mf_row() for _ in range(3)]
    L = ['NSDL', 'Consolidated Account Statement', 'Statement for the period from 01-Nov-2026 to 30-Nov-2026', '',
         'NSDL Demat Account', 'DP ID: IN300000 Client ID: 10000009', 'Equities (E)',
         'ISIN Stock Symbol Company Name Face Value(₹) No. of Shares Market Price(₹) Value in ₹']
    for e in eqs:
        L.append(f'{e["isin"]} EXM {e["name"]} 1.00 {e["units"]} {rupees(e["price"])} {rupees(e["price"] * e["units"])}')
    L += ['Mutual Fund Units Held in Demat (M)', 'ISIN ISIN Description No. of Units NAV(₹) Value in ₹']
    for m in mfs:
        L.append(f'{m["isin"]} {m["name"]} {m["units"]:.3f} {m["price"] / 100:.4f} {rupees(int(m["units"] * m["price"]))}')
    samples.append(('nsdl_nov2026_equity_mf_only', 'nsdl', iso(stmt), L, [], len(eqs), len(mfs)))
    return samples


# ================================================================ main

def main():
    os.makedirs(f'{OUT}/cas', exist_ok=True)
    ins = []
    kinds_cycle = ['renewal_due'] * 9 + ['policy_issued'] * 7 + ['premium_paid'] * 7 + ['claim_update'] * 7
    for src in INSURERS:
        for i, k in enumerate(kinds_cycle):
            ins.append(ins_positive(src, k, i))
    for i in range(320):
        ins.append(ins_negative(INS_NEG_CLASSES[i % len(INS_NEG_CLASSES)], i))
    dep = []
    dkinds = ['opened'] * 12 + ['renewed'] * 6 + ['matured'] * 7 + ['closed'] * 5
    for b in BANKS:
        for i, k in enumerate(dkinds):
            dep.append(dep_positive(b, k, i))
    for i in range(320):
        dep.append(dep_negative(DEP_NEG_CLASSES[i % len(DEP_NEG_CLASSES)], i))
    meta = dict(generator='tool/gen_fresh_heldout_2026_12.py', seed=20261222, frozen='2026-12-22',
                note='Synthetic only. Fresh held-out set: do not tune the readers against it.')
    with open(f'{OUT}/insurance.json', 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, cases=ins), f, ensure_ascii=False, indent=1)
    with open(f'{OUT}/deposit.json', 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, cases=dep), f, ensure_ascii=False, indent=1)
    labels = []
    for sid, depo, sdate, lines, holds, neq, nmf in cas_samples():
        with open(f'{OUT}/cas/{sid}.txt', 'w', encoding='utf-8') as f:
            f.write('\n'.join(lines) + '\n')
        labels.append(dict(id=sid, file=f'cas/{sid}.txt', depository=depo, statement_date=sdate,
                           holdings=holds, equities=neq, funds=nmf))
    with open(f'{OUT}/cas_labels.json', 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, samples=labels), f, ensure_ascii=False, indent=1)
    print(f'insurance: {len(ins)} cases, deposit: {len(dep)} cases, cas: {len(labels)} samples')


if __name__ == '__main__':
    main()
