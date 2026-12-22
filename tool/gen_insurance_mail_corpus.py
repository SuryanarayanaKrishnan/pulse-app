#!/usr/bin/env python3
"""Generates the insurance mail corpus for #554:

  test/fixtures/insurance_mail/train.json    tuning set (templates T*)
  test/fixtures/insurance_mail/heldout.json  held-out set (templates H*)

The held-out templates are written apart from the tuning ones: other
wording, other layouts (bare figures under a "(AED)" header, "#"
references, broker mail, payment gateway style receipts), other date and
money styles and insurers that the detector does not know by name. Do not
tune the detector on the held-out mail: fix what its misses point at, then
add a tuning template that teaches the same thing.

Everything is synthetic. Insurer and broker brand names are public company
names; every person, policy number, claim number, plate, amount and date is
made up from a fixed seed. No real customer message is stored.

Each case:
  id, set, source (uae-html | uae-text | india-html | india-text), region,
  template, from, subject, body, receivedAt (ISO, UTC),
  expect: {detect: false, why} or
          {detect: true, kind, insurer, policyKind, renewsOn, premiumMinor,
           currency, sumInsuredMinor, ref4, claimStatus}

Run: python3 tool/gen_insurance_mail_corpus.py
"""
import datetime as dt
import json
import pathlib
import random

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / 'test/fixtures/insurance_mail'

# ---- insurers ------------------------------------------------------------------
# name, region, sender domain, kinds it sells (policyKind wire values)
UAE = [
    ('Daman', 'damanhealth.ae', ['health']),
    ('GIG Gulf', 'gig-gulf.com', ['motor', 'home', 'health', 'travel']),
    ('Orient Insurance', 'orientinsurance.ae', ['motor', 'home', 'travel']),
    ('Sukoon', 'sukoon.com', ['motor', 'health', 'home', 'life_term']),
    ('ADNIC', 'adnic.ae', ['motor', 'health', 'travel', 'home']),
    ('Salama', 'salama.ae', ['motor', 'home']),
    ('Takaful Emarat', 'takafulemarat.com', ['health', 'life_term']),
    ('Dubai Insurance', 'dubins.ae', ['motor', 'health']),
    ('Watania', 'watania.ae', ['motor']),
    ('Tokio Marine', 'tokiomarine.ae', ['motor', 'home']),
    ('Union Insurance', 'unioninsurance.ae', ['motor', 'health']),
    ('Liva', 'livainsurance.ae', ['motor', 'home', 'travel']),
    ('Bupa', 'bupaglobal.com', ['health']),
    ('MetLife', 'metlife.ae', ['life_term']),
    ('Zurich', 'zurich.ae', ['life_savings']),
    ('Al Sagr', 'alsagr.ae', ['motor']),
    ('Fidelity United', 'fidelityunited.ae', ['motor', 'health']),
]
INDIA = [
    ('LIC', 'licindia.in', ['life_savings']),
    ('HDFC Life', 'hdfclife.com', ['life_term', 'life_savings']),
    ('HDFC ERGO', 'hdfcergo.com', ['health', 'motor', 'travel', 'home']),
    ('ICICI Prudential Life', 'iciciprulife.com', ['life_term', 'life_savings']),
    ('ICICI Lombard', 'icicilombard.com', ['motor', 'health', 'travel', 'home']),
    ('SBI Life', 'sbilife.co.in', ['life_term', 'life_savings']),
    ('SBI General', 'sbigeneral.in', ['motor', 'health', 'home']),
    ('Axis Max Life', 'axismaxlife.com', ['life_term', 'life_savings']),
    ('Bajaj Allianz', 'bajajallianz.co.in', ['motor', 'health', 'travel']),
    ('Tata AIA', 'tataaia.com', ['life_term']),
    ('Tata AIG', 'tataaig.com', ['motor', 'health', 'travel']),
    ('Star Health', 'starhealth.in', ['health']),
    ('Niva Bupa', 'nivabupa.com', ['health']),
    ('Care Health', 'careinsurance.com', ['health']),
    ('New India Assurance', 'newindia.co.in', ['motor', 'health']),
    ('Digit', 'godigit.com', ['motor', 'health', 'travel']),
    ('Acko', 'acko.com', ['motor', 'health']),
    ('ManipalCigna', 'manipalcigna.com', ['health']),
    ('Kotak Life', 'kotaklife.com', ['life_term']),
    ('PNB MetLife', 'pnbmetlife.com', ['life_term', 'life_savings']),
]
# Insurers the detector does not know by name (generalisation).
UNKNOWN_TRAIN = [
    ('Palm Coast Insurance', 'uae', 'palmcoastins.ae', ['motor', 'home']),
    ('Indus Shield General Insurance', 'india', 'indusshield.in', ['motor', 'health']),
]
UNKNOWN_HELD = [
    ('Crescent Shield Insurance', 'uae', 'crescentshield.ae', ['motor', 'health']),
    ('Saffron General Insurance', 'india', 'saffrongeneral.in', ['motor', 'travel']),
    ('Lotus Life Insurance', 'india', 'lotuslife.in', ['life_term']),
]
BROKERS = {'uae': ('InsuranceMarket.ae', 'insurancemarket.ae'),
           'india': ('Policybazaar', 'policybazaar.com')}

KIND_LABEL = {
    'health': ['health', 'medical', 'health insurance'],
    'motor': ['motor', 'car insurance', 'vehicle'],
    'home': ['home', 'home contents', 'home insurance'],
    'travel': ['travel', 'travel insurance'],
    'life_term': ['term life', 'term plan', 'term insurance'],
    'life_savings': ['savings plan', 'endowment', 'ULIP'],
}
PRODUCT = {
    'health': ['Health Shield Plan', 'Family Health Cover', 'Enhanced Medical Plan',
               'Comprehensive Health Plan'],
    'motor': ['Comprehensive Motor', 'Private Car Package Policy', 'Motor Comprehensive Plus',
              'Two Wheeler Package Policy'],
    'home': ['Home Contents Cover', 'Householder Policy', 'Home Insurance Plus'],
    'travel': ['Annual Multi Trip Travel', 'Single Trip Travel Cover', 'Schengen Travel Plan'],
    'life_term': ['Term Life Protect', 'Smart Term Plan', 'Life Cover Plus Term Plan'],
    'life_savings': ['Guaranteed Savings Plan', 'Endowment Plan', 'Money Back Plan',
                     'Unit Linked Wealth Plan'],
}

GREET = ['Dear Customer,', 'Dear Policyholder,', 'Dear Member,', 'Dear Sir/Madam,',
         'Dear Valued Client,', 'Hello,']

# ---- values --------------------------------------------------------------------


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)

    def digits(self, n):
        return ''.join(self.r.choice('0123456789') for _ in range(n))

    def letters(self, n):
        return ''.join(self.r.choice('ABCDEFGHJKLMNPRSTUVWXYZ') for _ in range(n))

    def ref(self, region, held):
        r = self.r
        if region == 'uae':
            pats = ([lambda: f'P/01/{self.digits(6)}/2026', lambda: f'MOT{self.digits(8)}',
                     lambda: f'HLT-{self.digits(7)}', lambda: f'{self.digits(4)}/{self.digits(6)}/{self.digits(2)}']
                    if not held else
                    [lambda: f'AE-{self.letters(3)}-{self.digits(6)}', lambda: f'DXB{self.digits(9)}',
                     lambda: f'{self.digits(10)}', lambda: f'XXXXXX{self.digits(4)}'])
        else:
            pats = ([lambda: self.digits(9), lambda: f'{self.digits(4)}/{self.digits(8)}/{self.digits(2)}/{self.digits(3)}',
                     lambda: f'OG-{self.digits(2)}-{self.digits(4)}-{self.digits(4)}-{self.digits(8)}',
                     lambda: f'P{self.digits(10)}']
                    if not held else
                    [lambda: f'{self.digits(2)}{self.letters(2)}{self.digits(8)}', lambda: f'H{self.digits(11)}',
                     lambda: f'{self.digits(5)}/{self.digits(5)}', lambda: f'****{self.digits(4)}'])
        return r.choice(pats)()

    def claimref(self, region):
        return (f'CLM{self.digits(8)}' if self.r.random() < 0.5
                else f'{self.letters(2)}{self.digits(9)}')

    def premium(self, region, kind):
        r = self.r
        if region == 'uae':
            lo, hi = {'health': (2000, 15000), 'motor': (800, 6000), 'home': (300, 1500),
                      'travel': (100, 800), 'life_term': (1200, 9000),
                      'life_savings': (6000, 40000)}[kind]
        else:
            lo, hi = {'health': (8000, 60000), 'motor': (2500, 25000), 'home': (1500, 12000),
                      'travel': (800, 5000), 'life_term': (9000, 40000),
                      'life_savings': (20000, 250000)}[kind]
        whole = r.randint(lo, hi)
        cents = r.choice([0, 0, 0, r.randint(1, 99)])
        return whole * 100 + cents

    def sum_insured(self, region, kind):
        r = self.r
        if region == 'uae':
            v = {'health': [150000, 250000, 500000, 1000000, 2000000],
                 'motor': [35000, 48000, 65000, 90000, 120000, 185000],
                 'home': [50000, 100000, 150000, 250000],
                 'travel': [150000, 250000, 500000],
                 'life_term': [500000, 1000000, 2000000],
                 'life_savings': [250000, 500000, 750000]}[kind]
        else:
            v = {'health': [300000, 500000, 1000000, 2500000, 5000000],
                 'motor': [325000, 480000, 650000, 910000, 72000],
                 'home': [1000000, 2500000, 5000000],
                 'travel': [3500000, 4200000],
                 'life_term': [5000000, 10000000, 15000000, 20000000],
                 'life_savings': [500000, 1000000, 2500000]}[kind]
        return r.choice(v) * 100

    def date_after(self, base, lo, hi):
        return base + dt.timedelta(days=self.r.randint(lo, hi))


def indian_group(n):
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


def money(g, minor, cur, styles):
    whole, cents = divmod(minor, 100)
    st = g.r.choice(styles)
    dec = f'.{cents:02d}'
    if cents == 0 and g.r.random() < 0.4:
        dec = ''
    if cur == 'AED':
        n = f'{whole:,}{dec}'
        return {
            'pre': f'AED {n}', 'pre_tight': f'AED{n}', 'post': f'{n} AED',
            'dhs': f'Dhs {n}', 'dhs_dot': f'Dhs. {n}', 'nogroup': f'AED {whole}{dec}',
            'dh': f'Dh {n}',
        }[st]
    n = f'{indian_group(whole)}{dec}'
    return {
        'rupee': f'₹{n}', 'rupee_sp': f'₹ {n}', 'rs_dash': f'Rs. {indian_group(whole)}/-',
        'rs': f'Rs {n}', 'inr': f'INR {n}', 'rs_tight': f'Rs.{n}',
        'western': f'INR {whole:,}{dec}',
    }[st] if not (st == 'rs_dash' and cents) else f'Rs. {n}'


def si_money(g, minor, cur, styles):
    whole = minor // 100
    if cur == 'INR' and g.r.random() < 0.4 and whole % 100000 == 0:
        lakh = whole // 100000
        if lakh >= 100 and lakh % 100 == 0:
            return g.r.choice([f'₹{lakh // 100} Crore', f'Rs. {lakh // 100} crore'])
        return g.r.choice([f'₹{lakh} lakh', f'Rs. {lakh} Lakh', f'INR {lakh} lakhs'])
    return money(g, minor, cur, styles)


ORD = {1: 'st', 2: 'nd', 3: 'rd', 21: 'st', 22: 'nd', 23: 'rd', 31: 'st'}


def date(g, d, styles):
    if isinstance(d, dt.datetime):
        d = d.date()
    st = g.r.choice(styles)
    return {
        'slash': d.strftime('%d/%m/%Y'),
        'slash_np': f'{d.day}/{d.month}/{d.year}',
        'dash': d.strftime('%d-%m-%Y'),
        'dot': d.strftime('%d.%m.%Y'),
        'mon_dash': f'{d.day}-{d.strftime("%b")}-{d.year}',
        'mon_dash_up': d.strftime('%d-%b-%Y').upper(),
        'long': f'{d.day} {d.strftime("%B")} {d.year}',
        'ordinal': f'{d.day}{ORD.get(d.day, "th")} {d.strftime("%B")} {d.year}',
        'us_long': f'{d.strftime("%B")} {d.day}, {d.year}',
        'us_short': d.strftime('%b %d, %Y'),
        'iso': d.isoformat(),
        'mon_sp': d.strftime('%d %b %Y'),
    }[st]


# ---- layout --------------------------------------------------------------------

FOOT_UAE = ['This is a system generated email, please do not reply.',
            'Regulated by the Central Bank of the UAE.',
            'Call us on our toll free number for help.']
FOOT_IN = ['Insurance is the subject matter of solicitation.',
           'This is an auto generated mail. Please do not reply.',
           'For any queries call our customer care.']
BANNER = ['Planning a trip? Get a quote for travel insurance in minutes.',
          'Download our app to manage your policy on the go.',
          'Follow us on social media for updates.']


def html(paras, table=None, foot=(), banner=None, header_row=None):
    rows = ''
    if table:
        hr = f'<tr><th>{header_row[0]}</th><th>{header_row[1]}</th></tr>' if header_row else ''
        rows = ('<table class="details">' + hr +
                ''.join(f'<tr><td>{k}</td><td><b>{v}</b></td></tr>' for k, v in table) +
                '</table>')
    body = ''.join(f'<p>{p}</p>' for p in paras)
    ban = f'<div class="banner"><a href="#">{banner}</a></div>' if banner else ''
    ft = ''.join(f'<p style="font-size:10px">{f}</p>' for f in foot)
    return ('<html><head><style>td{padding:4px}.banner{color:#036}</style></head><body>'
            '<div><img src="cid:logo" alt="logo"></div>'
            f'{body}{rows}{ban}{ft}<p><a href="#">Unsubscribe</a></p></body></html>')


def text(paras, table=None, foot=(), banner=None):
    out = list(paras)
    if table:
        out += [f'{k}: {v}' for k, v in table]
    if banner:
        out.append(banner)
    out += list(foot)
    return '\n'.join(out)


# ---- the corpus ----------------------------------------------------------------

CASES = []
AED_TRAIN = ['pre', 'pre_tight', 'post', 'dhs', 'nogroup']
AED_HELD = ['pre', 'dhs_dot', 'dh', 'post']
INR_TRAIN = ['rupee', 'rs_dash', 'rs', 'inr', 'rupee_sp']
INR_HELD = ['rupee_sp', 'rs_tight', 'western', 'inr', 'rupee']
D_UAE_TRAIN = ['slash', 'mon_dash', 'long', 'us_short', 'dash', 'iso']
D_UAE_HELD = ['slash_np', 'mon_dash_up', 'ordinal', 'us_long', 'mon_sp', 'dot']
D_IN_TRAIN = ['slash', 'mon_dash', 'dash', 'long', 'mon_sp']
D_IN_HELD = ['dot', 'mon_dash_up', 'slash_np', 'ordinal', 'us_short']


class Ctx:
    """One synthetic policy and the mail about it."""

    def __init__(self, g, held, insurer, region, domain, kinds, broker=False):
        self.g, self.held, self.region = g, held, region
        self.insurer, self.domain = insurer, domain
        self.kind = g.r.choice(kinds)
        self.cur = 'AED' if region == 'uae' else 'INR'
        self.astyles = (AED_HELD if held else AED_TRAIN) if region == 'uae' else (
            INR_HELD if held else INR_TRAIN)
        self.dstyles = (D_UAE_HELD if held else D_UAE_TRAIN) if region == 'uae' else (
            D_IN_HELD if held else D_IN_TRAIN)
        self.ref = g.ref(region, held)
        self.received = dt.datetime(2026, 1, 1, 6) + dt.timedelta(
            days=g.r.randint(0, 350), minutes=g.r.randint(0, 600))
        self.prem = g.premium(region, self.kind)
        self.si = g.sum_insured(region, self.kind)
        self.product = g.r.choice(PRODUCT[self.kind])
        self.klabel = g.r.choice(KIND_LABEL[self.kind])
        self.broker = broker
        self.foot = FOOT_UAE if region == 'uae' else FOOT_IN
        if broker:
            bname, bdom = BROKERS[region]
            self.sender = f'"{bname}" <renewals@{bdom}>'
        else:
            local = g.r.choice(['noreply', 'renewals', 'customercare', 'policy.services',
                                'donotreply', 'service', 'alerts'])
            sub = g.r.choice(['', '', 'mail.', 'notify.', 'comms.']) if held else ''
            self.sender = f'"{insurer}" <{local}@{sub}{domain}>'

    def m(self, minor=None):
        return money(self.g, self.prem if minor is None else minor, self.cur, self.astyles)

    def s(self):
        return si_money(self.g, self.si, self.cur, self.astyles)

    def d(self, d):
        return date(self.g, d, self.dstyles)

    def greet(self):
        return self.g.r.choice(GREET)

    def maybe_banner(self):
        return self.g.r.choice(BANNER) if self.g.r.random() < 0.35 else None


def last4(ref):
    v = ref.replace(' ', '').replace('/', '').replace('-', '')
    return v[-4:].upper()


def add(c, template, kind, subject, body, fmt, renews=None, premium='same',
        si=None, claim_status=None):
    if isinstance(renews, dt.datetime):
        renews = renews.date()
    exp = {
        'detect': True, 'kind': kind, 'insurer': c.insurer, 'policyKind': c.kind,
        'renewsOn': renews.isoformat() if renews else None,
        'premiumMinor': c.prem if premium == 'same' else premium,
        'currency': c.cur if (premium is not None) else None,
        'sumInsuredMinor': si,
        'ref4': last4(c.ref),
        'claimStatus': claim_status,
    }
    if kind == 'claim_update':
        exp['premiumMinor'] = None
        exp['currency'] = None
    CASES.append({
        'set': 'heldout' if c.held else 'train', 'region': c.region,
        'source': f'{c.region}-{fmt}', 'template': template,
        'from': c.sender, 'subject': subject, 'body': body,
        'receivedAt': c.received.isoformat() + 'Z', 'expect': exp,
    })


def neg(held, region, template, frm, subject, body, why, fmt, g):
    received = dt.datetime(2026, 1, 1, 6) + dt.timedelta(days=g.r.randint(0, 350))
    CASES.append({
        'set': 'heldout' if held else 'train', 'region': region,
        'source': f'{region}-{fmt}', 'template': template, 'from': frm,
        'subject': subject, 'body': body, 'receivedAt': received.isoformat() + 'Z',
        'expect': {'detect': False, 'why': why},
    })


def build(c, fmt, paras, table=None, header_row=None):
    if fmt == 'html':
        return html(paras, table, c.foot, c.maybe_banner(), header_row)
    return text(paras, table, c.foot, c.maybe_banner())


# ---- tuning templates (T) --------------------------------------------------------

def t_renewal(c):
    g = c.g
    due = g.date_after(c.received, 10, 45)
    v = g.r.randrange(5)
    fmt = g.r.choice(['html', 'text'])
    if v == 0:
        body = build(c, fmt, [
            c.greet(),
            f'Your {c.klabel} policy no. {c.ref} is due for renewal on {c.d(due)}.',
            f'Renewal premium: {c.m()}',
            f'Sum insured: {c.s()}',
            'Renew online before the due date to enjoy continuous cover.',
            'If you have already renewed, please ignore this email.',
            f'Regards, {c.insurer}'])
        add(c, 'T-R0', 'renewal_due', f'Renewal reminder for your {c.klabel} policy',
            body, fmt, due, si=c.si)
    elif v == 1:
        body = build(c, fmt, [c.greet(), 'Your policy is expiring soon. Here are your renewal details.'],
                     [('Policy Number', c.ref), ('Product', c.product),
                      ('Expiry Date', c.d(due)), ('Renewal Premium (incl. VAT)' if c.region == 'uae'
                                                  else 'Renewal Premium (incl. GST)', c.m()),
                      ('Sum Insured', c.s())] + [(' ', 'Renew now and save 10% on online renewal')])
        add(c, 'T-R1', 'renewal_due', f'Renewal notice - {c.product}', body, fmt, due, si=c.si)
    elif v == 2:
        grace = due + dt.timedelta(days=30)
        body = build(c, fmt, [
            c.greet(),
            f'This is a reminder that the premium for your policy is due.',
            f'Policy No. {c.ref}', f'Premium due date: {c.d(due)}',
            f'Premium amount: {c.m()}',
            f'Grace period up to {c.d(grace)}. The policy will lapse if the premium is not paid.'])
        add(c, 'T-R2', 'renewal_due', 'Premium due notice', body, fmt, due)
    elif v == 3:
        start = due - dt.timedelta(days=365)
        net = int(c.prem / (1.05 if c.region == 'uae' else 1.18))
        tax = c.prem - net
        body = build(c, fmt, [
            c.greet(),
            f'Your {c.klabel} policy {c.ref} will expire on {c.d(due)}.',
            f'Period of insurance: {c.d(start)} to {c.d(due)}',
            f'Net premium: {c.m(net)}',
            f'{"VAT 5%" if c.region == "uae" else "GST 18%"}: {c.m(tax)}',
            f'Total premium payable: {c.m()}',
            'Pay online to renew your cover.'])
        add(c, 'T-R3', 'renewal_due', 'Your policy is about to expire', body, fmt, due)
    else:
        body = build(c, fmt, [
            c.greet(),
            f'Time to renew! Policy {c.ref} for your {c.klabel} cover ends on {c.d(due)}.',
            'Renew before it expires to keep your no claim benefits.'])
        add(c, 'T-R4', 'renewal_due', f'{c.insurer}: time to renew', body, fmt, due,
            premium=None)


def t_issued(c):
    g = c.g
    start = g.date_after(c.received, -3, 5)
    end = start + dt.timedelta(days=364)
    v = g.r.randrange(5)
    fmt = g.r.choice(['html', 'text'])
    if v == 4:
        body = build(c, fmt, [
            f'{c.insurer} policy generated', f'Your {c.klabel} cover is now active.',
            f'Policy number - {c.ref} / Valid from - {c.d(start)} / Valid to - {c.d(end)} / '
            f'Premium - {c.m()}'])
        add(c, 'T-I4', 'policy_issued', 'Policy generated', body, fmt, end)
    elif v == 0:
        body = build(c, fmt, [
            c.greet(),
            f'Your policy has been issued. Please find your policy schedule attached.',
            f'Policy Number: {c.ref}',
            f'Period of insurance: {c.d(start)} to {c.d(end)}',
            f'Total premium (incl. {"VAT" if c.region == "uae" else "GST"}): {c.m()}',
            f'Sum insured: {c.s()}'])
        add(c, 'T-I0', 'policy_issued', f'Your {c.product} policy schedule', body, fmt, end,
            si=c.si)
    elif v == 1:
        body = build(c, fmt, [
            c.greet(),
            f'Thank you for renewing with {c.insurer}. Your {c.klabel} policy has been renewed.',
            f'Policy no: {c.ref}', f'New expiry date: {c.d(end)}',
            f'Premium paid: {c.m()}'])
        add(c, 'T-I1', 'policy_issued', 'Renewal confirmation', body, fmt, end)
    elif v == 2:
        body = build(c, fmt, [f'Welcome to {c.insurer}!', 'Your cover is now active.'],
                     [('Policy No', c.ref), ('Plan', c.product), ('Start Date', c.d(start)),
                      ('End Date', c.d(end)), ('Premium', c.m()), ('Sum Insured', c.s())])
        add(c, 'T-I2', 'policy_issued', f'Welcome to {c.insurer}', body, fmt, end, si=c.si)
    else:
        body = build(c, fmt, [
            c.greet(),
            f'Please find attached the policy document for your {c.product}.',
            f'Policy number {c.ref}',
            f'Policy start date: {c.d(start)}', f'Policy end date: {c.d(end)}',
            f'Premium amount: {c.m()}'])
        add(c, 'T-I3', 'policy_issued', 'Policy document', body, fmt, end)


def t_paid(c):
    g = c.g
    pay = c.received.date() - dt.timedelta(days=g.r.randint(0, 2))
    nxt = c.received + dt.timedelta(days=g.r.choice([30, 91, 182, 365]))
    v = g.r.randrange(4)
    fmt = g.r.choice(['html', 'text'])
    if v == 3:
        body = build(c, fmt, [
            c.greet(),
            f'Premium of {c.m()} for policy no. {c.ref} was debited from account ending {g.digits(4)} on {c.d(pay)}.',
            f'Your next premium is due on {c.d(nxt)}.'])
        add(c, 'T-P3', 'premium_paid', 'Premium paid', body, fmt, nxt)
    elif v == 0:
        body = build(c, fmt, [
            c.greet(),
            f'We have received your premium of {c.m()} for policy no. {c.ref} on {c.d(pay)}.',
            f'Next premium due date: {c.d(nxt)}',
            'Thank you for your continued trust.'])
        add(c, 'T-P0', 'premium_paid', 'Premium receipt', body, fmt, nxt)
    elif v == 1:
        body = build(c, fmt, ['Premium payment receipt', c.greet()],
                     [('Receipt No', f'RCPT{g.digits(8)}'), ('Policy No', c.ref),
                      ('Amount Paid', c.m()), ('Payment Date', c.d(pay)),
                      ('Next Due Date', c.d(nxt))])
        add(c, 'T-P1', 'premium_paid', f'Payment receipt for policy', body, fmt, nxt)
    else:
        body = build(c, fmt, [
            c.greet(),
            f'Thank you for your payment of {c.m()} towards your {c.klabel} policy {c.ref}.',
            'Your payment has been received successfully.'])
        add(c, 'T-P2', 'premium_paid', 'Payment confirmation', body, fmt, None)


def t_claim(c):
    g = c.g
    cref = g.claimref(c.region)
    amt = c.prem * g.r.randint(1, 3)
    v = g.r.randrange(5)
    fmt = g.r.choice(['html', 'text'])
    if v == 0:
        paras = [c.greet(), f'Your claim no. {cref} under policy {c.ref} has been registered.',
                 f'Claim amount: {c.m(amt)}', 'We will update you on the next steps.']
        st = 'submitted'
    elif v == 1:
        paras = [c.greet(), f'Good news! Claim number {cref} has been approved.',
                 f'Approved amount: {c.m(amt)}', f'Policy no: {c.ref}']
        st = 'approved'
    elif v == 2:
        paras = [c.greet(), f'Additional documents required for claim no {cref}.',
                 'Please upload the discharge summary and original bills to proceed.',
                 f'Policy number: {c.ref}']
        st = 'info_requested'
    elif v == 3:
        paras = [c.greet(), f'Your claim {cref} has been settled.',
                 f'{c.m(amt)} has been credited to your account.', f'Policy no. {c.ref}']
        st = 'paid'
    elif v == 4 and g.r.random() < 0.5:
        paras = [c.greet(), f'Claim no {cref}: we have released a payment of {c.m(amt)} to your bank account.',
                 f'Policy no. {c.ref}']
        st = 'paid'
    else:
        paras = [c.greet(), f'We regret to inform you that claim ref no {cref} has been rejected.',
                 'The treatment is not covered under your plan.', f'Policy no. {c.ref}']
        st = 'rejected'
    if st == 'paid' and v == 4:
        v = 5
    add(c, f'T-C{v}', 'claim_update', f'Claim update - {cref[-4:]}', build(c, fmt, paras), fmt,
        None, claim_status=st)


# ---- held-out templates (H) ----------------------------------------------------

def h_renewal(c):
    g = c.g
    due = g.date_after(c.received, 7, 60)
    v = g.r.randrange(6)
    fmt = g.r.choice(['html', 'text'])
    if v == 5 and c.region == 'uae':
        body = build(c, fmt, [
            'عزيزي العميل، وثيقة التأمين الخاصة بك تنتهي قريبا.',
            f'Dear customer, policy {c.ref} expires {c.d(due)}.',
            f'Renewal premium {c.m()}', 'شكرا لاختياركم لنا.'])
        add(c, 'H-R5', 'renewal_due', 'تذكير بالتجديد / Renewal reminder', body, fmt, due)
    elif v == 5:
        body = build(c, fmt, [
            c.greet(),
            f'Policy No: {c.ref} | Plan: {c.product} | Due: {c.d(due)} | Premium: {c.m()}',
            'Pay via UPI, net banking or card.'])
        add(c, 'H-R5', 'renewal_due', 'Renewal premium due', body, fmt, due)
    elif v == 0:
        body = build(c, fmt, [
            c.greet(), f'Reminder: your {c.klabel} cover ends on {c.d(due)}.',
            f'Policy ref: {c.ref}', f'Amount payable to renew: {c.m()}',
            f'Insured value {c.s()}', 'Renew in two minutes on our app.'])
        add(c, 'H-R0', 'renewal_due', 'Your cover is ending soon', body, fmt, due, si=c.si)
    elif v == 1 and fmt == 'html':
        cur_h = '(AED)' if c.region == 'uae' else '(in ₹)'
        bare = f'{c.prem // 100:,}.{c.prem % 100:02d}'
        body = html([c.greet(), f'Your {c.product} is up for renewal.'],
                    [('Policy #', c.ref), ('Renewal due on', c.d(due)),
                     (f'Renewal premium {cur_h}', bare)], c.foot, None, ('Detail', 'Value'))
        add(c, 'H-R1', 'renewal_due', f'Renewal due: {c.product}', body, fmt, due)
    elif v in (1, 2):
        body = build(c, fmt, [
            c.greet(),
            f'Your {c.product} (policy #{c.ref}) is expiring on {c.d(due)}.',
            f'Renewal amount {c.m()} including taxes.',
            'Renew now and get 5% off. Get a quote for your family too.'])
        add(c, 'H-R2', 'renewal_due', 'Expiry alert', body, fmt, due)
    elif v == 3:
        body = build(c, fmt, [
            c.greet(),
            f'Premium due for policy {c.ref}.',
            f'Due on: {c.d(due)}', f'Amount due: {c.m()}',
            'Please pay within the grace period of 30 days to avoid lapse.'])
        add(c, 'H-R3', 'renewal_due', 'Premium payment reminder', body, fmt, due)
    else:
        # Broker mail about an insurer's policy.
        bc = Ctx(g, True, c.insurer, c.region, c.domain, [c.kind], broker=True)
        bc.kind, bc.prem, bc.ref, bc.klabel, bc.received = c.kind, c.prem, c.ref, c.klabel, c.received
        body = build(bc, fmt, [
            bc.greet(), f'Your {c.klabel} policy is due for renewal.'],
            [('Insurer', c.insurer), ('Policy number', c.ref), ('Expiry date', bc.d(due)),
             ('Premium', bc.m())])
        add(bc, 'H-R4', 'renewal_due', 'Renew your policy in time', body, fmt, due)


def h_issued(c):
    g = c.g
    start = g.date_after(c.received, -2, 4)
    end = start + dt.timedelta(days=364)
    v = g.r.randrange(4)
    fmt = g.r.choice(['html', 'text'])
    if v == 3:
        tax = int(c.prem * 0.05)
        body = build(c, fmt, [
            'Policy issued', f'Your {c.product} is active.',
            f'Policy No: {c.ref} | Start: {c.d(start)} | End: {c.d(end)} | '
            f'Premium: {c.m()} | {"VAT" if c.region == "uae" else "GST"}: {c.m(tax)}'])
        add(c, 'H-I3', 'policy_issued', f'{c.product}: policy issued', body, fmt, end)
    elif v == 0:
        body = build(c, fmt, [
            c.greet(), 'Your e-policy is ready to download.',
            f'Certificate no. {c.ref}',
            f'Cover valid from {c.d(start)} till {c.d(end)}',
            f'Premium charged: {c.m()}'])
        add(c, 'H-I0', 'policy_issued', 'Your e-policy', body, fmt, end)
    elif v == 1:
        body = build(c, fmt, [
            c.greet(), f'Your policy kit for {c.product} is attached.'],
            [('Policy no.', c.ref), ('Risk start date', c.d(start)),
             ('Next renewal date', c.d(end)), ('Annual premium', c.m()),
             ('Sum assured' if c.kind.startswith('life') else 'Sum insured', c.s())])
        add(c, 'H-I1', 'policy_issued', 'Policy kit', body, fmt, end, si=c.si)
    else:
        body = build(c, fmt, [
            c.greet(),
            f'Policy {c.ref} was successfully renewed until {c.d(end)}.',
            f'Amount received: {c.m()}', 'Your updated certificate of insurance is attached.'])
        add(c, 'H-I2', 'policy_issued', 'Renewed successfully', body, fmt, end)


def h_paid(c):
    g = c.g
    nxt = c.received + dt.timedelta(days=g.r.choice([30, 91, 365]))
    v = g.r.randrange(4)
    fmt = g.r.choice(['html', 'text'])
    if v == 3:
        nxt = c.received + dt.timedelta(days=30)
        body = build(c, fmt, [
            c.greet(),
            f'Your monthly premium of {c.m()} for policy {c.ref} has been collected successfully '
            f'from your card ending {g.digits(4)} on {c.d(c.received)}.',
            f'Next instalment due {c.d(nxt)}.'])
        add(c, 'H-P3', 'premium_paid', 'Monthly premium collected', body, fmt, nxt)
    elif v == 0:
        body = build(c, fmt, [
            'Payment successful', f'Transaction ID: TXN{g.digits(10)}',
            f'Policy: {c.ref}', f'Paid: {c.m()}', f'Premium due next on {c.d(nxt)}'])
        add(c, 'H-P0', 'premium_paid', 'Payment successful', body, fmt, nxt)
    elif v == 1:
        body = build(c, fmt, [
            c.greet(), 'Acknowledgement of premium payment.',
            f'Policy no. {c.ref}', f'Amount: {c.m()}',
            f'Date of receipt: {c.d(c.received.date())}',
            f'Next due (FUP): {c.d(nxt)}'])
        add(c, 'H-P1', 'premium_paid', 'Premium received', body, fmt, nxt)
    else:
        cur_h = '(AED)' if c.region == 'uae' else '(₹)'
        bare = f'{c.prem // 100:,}.{c.prem % 100:02d}'
        body = html(['Thank you for the premium payment.'],
                    [('Policy number', c.ref), (f'Total amount paid {cur_h}', bare)],
                    c.foot, None, ('Item', 'Detail'))
        add(c, 'H-P2', 'premium_paid', 'Receipt', body, 'html', None)


def h_claim(c):
    g = c.g
    cref = g.claimref(c.region)
    amt = c.prem * g.r.randint(1, 4)
    v = g.r.randrange(4)
    fmt = g.r.choice(['html', 'text'])
    if v == 0:
        paras = [c.greet(), f'We have received your reimbursement claim.',
                 f'Claim ID: {cref}', f'Policy: {c.ref}', f'Amount claimed {c.m(amt)}']
        st = 'submitted'
    elif v == 1:
        paras = [c.greet(), f'Cashless approval for claim reference {cref} is sanctioned.',
                 f'Sanctioned amount: {c.m(amt)}', f'Member ID {c.ref}']
        st = 'approved'
    elif v == 2:
        paras = [c.greet(), f'A query has been raised on claim number {cref}.',
                 'Please share the prescription and lab reports.', f'Policy no {c.ref}']
        st = 'info_requested'
    else:
        paras = [c.greet(), f'Claim {cref}: payment of {c.m(amt)} has been released to your bank account.',
                 f'Policy {c.ref}']
        st = 'paid'
    add(c, f'H-C{v}', 'claim_update', 'Claim status update', build(c, fmt, paras), fmt, None,
        claim_status=st)


# ---- negatives -------------------------------------------------------------------

def t_negatives(g, n):
    for i in range(n):
        region = g.r.choice(['uae', 'india'])
        ins, dom, _ = g.r.choice(UAE if region == 'uae' else INDIA)
        cur = 'AED' if region == 'uae' else 'INR'
        styles = AED_TRAIN if region == 'uae' else INR_TRAIN
        m = lambda lo, hi: money(g, g.r.randint(lo, hi) * 100, cur, styles)
        frm = f'"{ins}" <offers@{dom}>'
        fmt = g.r.choice(['html', 'text'])
        mk = html if fmt == 'html' else text
        v = i % 9
        if v == 0:
            neg(False, region, 'T-N0', frm, 'Car insurance from just a few dirhams a day' if region == 'uae'
                else 'Car insurance at the lowest price',
                mk([g.r.choice(GREET), f'Get a quote for comprehensive car insurance starting from {m(500, 900)}.',
                    'Buy now and drive worry free.']), 'promo', fmt, g)
        elif v == 1:
            neg(False, region, 'T-N1', frm, 'Your health insurance quote',
                mk([g.r.choice(GREET), f'Your quote Q{g.digits(6)} for health insurance is ready.',
                    f'Premium: {m(3000, 9000)}', f'Valid until {date(g, dt.date(2026, 12, 30), D_UAE_TRAIN)}.',
                    'Buy now to get covered today.']), 'quote', fmt, g)
        elif v == 2:
            bname, bdom = BROKERS[region]
            neg(False, region, 'T-N2', f'"{bname}" <deals@{bdom}>', 'Is your car insurance expiring?',
                mk(['Is your car insurance expiring soon?', 'Renew now and save up to 20%!',
                    'Compare plans from 20 insurers.']), 'renew-and-save', fmt, g)
        elif v == 3:
            neg(False, region, 'T-N3', frm, 'Your monthly wellness newsletter',
                mk(['Health tips for a better winter', 'Did you know that a yearly check up helps?',
                    'Read more on our blog.', 'You are receiving this newsletter as a customer.']),
                'newsletter', fmt, g)
        elif v == 4:
            neg(False, region, 'T-N4', frm, 'Protect your home too',
                mk([g.r.choice(GREET), f'As a valued motor policyholder (policy no {g.ref(region, False)}), '
                    'protect your home too.', f'Home insurance starting at {m(300, 600)} a year.',
                    'Get a quote today.']), 'cross-sell', fmt, g)
        elif v == 5:
            bank = g.r.choice(['alerts@emiratesnbd.com', 'cards@mashreq.com', 'alerts@hdfcbank.net',
                               'cards@icicibank.com'])
            neg(False, region, 'T-N5', bank, 'Travel with complimentary insurance',
                mk(['Your credit card comes with complimentary travel insurance.',
                    f'Master policy no. {g.digits(8)}. Cardholders enjoy cover of up to {m(100000, 500000)}.',
                    'Book your tickets with your card to stay covered.']), 'card-benefit', fmt, g)
        elif v == 6:
            bank = g.r.choice(['estatement@emiratesnbd.com', 'statements@adcb.com',
                               'estatement@hdfcbank.net', 'statements@sbicard.com'])
            neg(False, region, 'T-N6', bank, 'Your credit card statement',
                mk(['Your statement for November 2026 is ready.',
                    f'Credit shield insurance premium {m(10, 60)}',
                    f'Total amount due {m(1500, 9000)}', f'Payment due date {date(g, dt.date(2026, 12, 25), D_UAE_TRAIN)}']),
                'bank-statement', fmt, g)
        elif v == 7:
            neg(False, region, 'T-N7', frm, 'Claim your free health check up',
                mk([g.r.choice(GREET), 'Claim your free health check up this month.',
                    'Book online in a few clicks.', 'Limited time offer.']), 'promo', fmt, g)
        else:
            neg(False, region, 'T-N8', frm, 'Increase your cover',
                mk([g.r.choice(GREET), f'Upgrade your cover: increase your sum insured to {m(200000, 900000)}.',
                    f'Policy no {g.ref(region, False)}', 'Only a small extra premium. Explore plans now.',
                    'Limited time offer.']), 'upsell', fmt, g)


def h_negatives(g, n):
    for i in range(n):
        region = g.r.choice(['uae', 'india'])
        ins, dom, _ = g.r.choice(UAE if region == 'uae' else INDIA)
        cur = 'AED' if region == 'uae' else 'INR'
        styles = AED_HELD if region == 'uae' else INR_HELD
        m = lambda lo, hi: money(g, g.r.randint(lo, hi) * 100, cur, styles)
        frm = f'"{ins}" <marketing@{dom}>'
        fmt = g.r.choice(['html', 'text'])
        mk = html if fmt == 'html' else text
        v = i % 12
        if v == 10:
            neg(True, region, 'H-N10', '"Card Offers" <offers@cardnetwork-mail.com>', 'Travel smarter',
                mk(['Infinite cardholders enjoy complimentary travel insurance.',
                    'Download your certificate of insurance before you fly.']), 'card-benefit', fmt, g)
        elif v == 11:
            neg(True, region, 'H-N11', frm, 'Your policy renewal is coming up',
                mk([g.r.choice(GREET), 'Policy No: XXXXXXXX', 'Renew now and save 15% when you renew online.',
                    'Offer valid for a limited time.']), 'renew-and-save', fmt, g)
        elif v == 0:
            neg(True, region, 'H-N0', frm, 'Introducing our new term plan',
                mk(['Introducing our new term plan for young families.',
                    f'Premiums as low as {m(40, 90)} a month.', 'Buy online in minutes.']), 'promo', fmt, g)
        elif v == 1:
            neg(True, region, 'H-N1', frm, 'Quotation for your motor insurance',
                mk([g.r.choice(GREET), f'Quotation No: QT/{g.digits(7)}',
                    f'Quoted premium {m(900, 3000)}', 'This quotation is valid for 15 days.',
                    'Request a quote for other vehicles too.']), 'quote', fmt, g)
        elif v == 2:
            neg(True, region, 'H-N2', frm, 'This month at ' + ins,
                mk(['Monthly digest', 'Five ways to stay healthy while travelling.',
                    'Join our webinar on financial planning.', 'Unsubscribe from this newsletter.']),
                'newsletter', fmt, g)
        elif v == 3:
            neg(True, region, 'H-N3', frm, "You're covered on the road. What about your family?",
                mk([g.r.choice(GREET), "Your car is covered with us. What about your family's health?",
                    f'Health plans from {m(150, 400)} a month.', 'Explore plans and secure your family.']),
                'cross-sell', fmt, g)
        elif v == 4:
            bank = g.r.choice(['offers@emiratesnbd.com', 'noreply@adcb.com', 'offers@axisbank.com',
                               'cards@kotak.com'])
            neg(True, region, 'H-N4', bank, 'Your card protects your travels',
                mk(['Travel insurance benefit on your Signature card.',
                    'Your policy covers trip cancellation and lost baggage when you pay with your card.',
                    f'Cover up to {m(50000, 300000)}.']), 'card-benefit', fmt, g)
        elif v == 5:
            bank = g.r.choice(['estatement@sbi.co.in', 'statements@icicibank.com', 'estatement@rakbank.ae'])
            neg(True, region, 'H-N5', bank, 'Account statement',
                mk(['Account statement for 01/11/2026 to 30/11/2026',
                    f'LIC PREMIUM ECS DR {m(2000, 9000)}', f'Closing balance {m(20000, 90000)}']),
                'bank-statement', fmt, g)
        elif v == 6:
            bname, bdom = BROKERS[region]
            neg(True, region, 'H-N6', f'"{bname}" <hello@{bdom}>', 'Car insurance expiring? Save up to 85%',
                mk(['Does your car insurance expire soon?', 'Compare and renew in 2 minutes.',
                    'Save up to 85% on your premium.']), 'renew-and-save', fmt, g)
        elif v == 7:
            neg(True, region, 'H-N7', frm, 'Webinar: plan your retirement',
                mk(['Join our free webinar this Saturday.', 'Learn how annuity plans work.',
                    'Register now.']), 'newsletter', fmt, g)
        elif v == 8:
            neg(True, region, 'H-N8', '"Payments" <receipts@paygate-mail.com>', 'Payment successful',
                mk([f'Payment to {ins} successful.', f'Amount {m(1000, 9000)}',
                    f'Order ID ORD{g.digits(9)}']), 'no-policy-ref', fmt, g)
        else:
            neg(True, region, 'H-N9', frm, 'Renewal season is here',
                mk(['Renewal season is here! Renew now and save on your policy.',
                    'Prices go up next month. Do not miss out.']), 'renew-and-save', fmt, g)


# ---- main ----------------------------------------------------------------------

def run(held, seed, per_kind, negs):
    g = Gen(seed)
    pool = [(n, 'uae', d, k) for n, d, k in UAE] + [(n, 'india', d, k) for n, d, k in INDIA]
    pool += UNKNOWN_HELD if held else UNKNOWN_TRAIN
    makers = (h_renewal, h_issued, h_paid, h_claim) if held else (t_renewal, t_issued, t_paid, t_claim)
    for maker, count in zip(makers, per_kind):
        for _ in range(count):
            name, region, dom, kinds = g.r.choice(pool)
            maker(Ctx(g, held, name, region, dom, kinds))
    (h_negatives if held else t_negatives)(g, negs)


def main():
    run(False, 554, (90, 60, 60, 40), 135)
    run(True, 5541, (90, 60, 60, 30), 130)
    OUT.mkdir(parents=True, exist_ok=True)
    for name in ('train', 'heldout'):
        rows = [c for c in CASES if c['set'] == name]
        for i, c in enumerate(rows):
            c['id'] = f'{name[0]}{i:04d}-{c["template"]}'
        with open(OUT / f'{name}.json', 'w', encoding='utf-8') as f:
            json.dump(rows, f, ensure_ascii=False, indent=1)
        print(name, len(rows))


if __name__ == '__main__':
    main()
