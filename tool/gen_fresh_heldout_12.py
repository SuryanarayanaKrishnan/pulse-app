#!/usr/bin/env python3
"""Twelfth fresh held-out batch for Pulse's wealth mail readers.

Writes test/fixtures/fresh_heldout_12/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}. Seeded and deterministic: the same seed gives
the same bytes.

Written without reading the insurance mail reader, the FD advice reader,
the CAS parser, their tests, any earlier held-out generator or any earlier
held-out fixture text. Only the label field names and enum wire values of
batch 11's labels and harness were taken, so this batch can be scored by
the same harness shape.

Every person, address, phone number, policy number, deposit number, ISIN
and amount here is made up. Insurer and bank names are used only so the
mails read like real ones.

Label rules (each label says only what the mail's own words say):
  * renews_on: the last day of cover as printed (policy end, expiry or
    renewal due date), or for a regular premium life plan the next premium
    due date it prints.
  * premium_minor: the total the customer pays or paid, tax (GST, VAT)
    included, when printed. A takaful "contribution" is its premium.
  * sum_insured_minor: printed sum insured, sum assured, insured value or
    cover limit. Not labelled when it is in another currency than the
    premium (the result has one currency).
  * policy_kind: only where the mail's words name the kind (health,
    motor, travel, ...); a plan code or a policy number prefix alone is
    not enough, so the label is dropped there.
  * currency: the currency of the labelled money fields; not labelled when
    no money field is labelled.
  * policy_last4: last four letters or digits of the printed policy number
    with separators dropped; not labelled when only a claim or member
    number is printed.
  * claim_amount_minor: the settled amount for paid, the approved amount
    for approved, else the claimed amount, when printed.
  * end_reason: surrendered, cancelled (incl. free look, vehicle sold,
    porting, on request) or lapsed (non payment, no revival offered). A
    maturity or a plain expiry labels no end reason.
  * FD: principal is the deposit amount (the renewed principal on a
    renewal); maturity amount only when printed as the maturity amount or
    maturity proceeds; a premature closure labels no maturity amount and,
    when it prints two rates, no rate; an auto renewal notice is renewed
    with matured accepted and labels the current maturity date.
  * CAS: statement date is the "as on" or period end date; maturity date
    when printed in full, else maturity year when the security name or a
    column states the year.
"""

import html as htmllib
import json
import os
import random
import re
import sys
from datetime import date, datetime, timedelta

SEED = 120261224
R = random.Random(SEED)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'test',
                   'fixtures', 'fresh_heldout_12')

# Label fixes made after the first measurement, each one a label that its
# own mail text did not support. Keyed by case id, value: dict of expect
# keys to replace (None deletes). Never a change to match a reader.
LABEL_FIXES = {
    # Policy kind not named by the mail's words. The pre-freeze filter
    # matched substrings and brand or boilerplate words ('car' inside
    # 'care@' and 'carefully', 'bima', 'jeevan', 'sanchay', 'life assured',
    # 'Policy Term', the IRDAI fraud notice's 'bonus or investment').
    'h12i_025': {'policy_kind': None},  # Bima Jyoti issue: plan name only
    'h12i_052': {'policy_kind': None},  # motor renewal confirm: no motor word
    'h12i_054': {'policy_kind': None},  # Jeevan Anand due: plan name only
    'h12i_085': {'policy_kind': None},  # Saral Jeevan Bima issue: plan name only
    'h12i_094': {'policy_kind': None},  # claim settled: no motor word
    'h12i_107': {'policy_kind': None},  # lapse revival: plan name only
    'h12i_125': {'policy_kind': None},  # life due: 'Life Assured' only
    'h12i_144': {'policy_kind': None},  # Sanchay Plus issue: plan name only
    # A health policy's next instalment date is not its renewal date
    # (renews_on rule: last day of cover; next due only for life plans).
    'h12i_104': {'renews_on': None},
    'h12i_105': {'renews_on': None},
    # 'D9999999999 / 99999999': the mail does not say whether the part
    # after ' / ' belongs to the policy number.
    'h12i_093': {'policy_last4': None},
}

# ---------------------------------------------------------------- helpers


def pick(seq):
    return R.choice(seq)


def chance(p):
    return R.random() < p


def ind_group(n):
    """1234567 -> 12,34,567 (Indian grouping)."""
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


def west_group(n):
    return f'{n:,}'


def num(minor, grouping='west', decimals=None):
    whole, frac = divmod(minor, 100)
    g = ind_group(whole) if grouping == 'ind' else (
        west_group(whole) if grouping == 'west' else str(whole))
    if decimals is None:
        decimals = frac != 0 or chance(0.6)
    if frac != 0:
        decimals = True
    return f'{g}.{frac:02d}' if decimals else g


def money(minor, cur, style=None, decimals=None):
    if cur == 'INR':
        grouping = pick(['ind', 'ind', 'ind', 'west', 'none'])
        n = num(minor, grouping, decimals)
        styles = ['₹{n}', '₹ {n}', 'Rs. {n}', 'Rs.{n}', 'Rs {n}', 'INR {n}',
                  '{n} INR', 'INR {n}/-', 'Rs. {n}/-', 'INR{n}']
    elif cur == 'AED':
        n = num(minor, pick(['west', 'west', 'west', 'none']), decimals)
        styles = ['AED {n}', 'AED {n}', 'AED{n}', 'Dhs {n}', 'Dhs. {n}',
                  '{n} AED', 'AED {n}', 'DHS {n}']
    elif cur == 'USD':
        n = num(minor, 'west', decimals)
        styles = ['USD {n}', '$ {n}', 'US$ {n}', '{n} USD', '$' + '{n}']
    elif cur == 'GBP':
        n = num(minor, 'west', decimals)
        styles = ['GBP {n}', '£{n}', 'GBP{n}']
    elif cur == 'EUR':
        n = num(minor, 'west', decimals)
        styles = ['EUR {n}', '€{n}', '{n} EUR']
    else:
        raise ValueError(cur)
    st = styles[style] if isinstance(style, int) else pick(styles)
    return st.format(n=n)


MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
          'August', 'September', 'October', 'November', 'December']


def ordinal(d):
    if 11 <= d % 100 <= 13:
        return f'{d}th'
    return f'{d}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(d % 10, 'th')


def dfmt(d, style=None):
    m3 = MONTHS[d.month - 1][:3]
    styles = [
        f'{d.day:02d}-{m3}-{d.year}',
        f'{d.day:02d}/{d.month:02d}/{d.year}',
        f'{d.day:02d}.{d.month:02d}.{d.year}',
        f'{MONTHS[d.month-1]} {d.day}, {d.year}',
        f'{d.day} {MONTHS[d.month-1]} {d.year}',
        f'{d.day:02d}-{d.month:02d}-{d.year}',
        f'{d.year}-{d.month:02d}-{d.day:02d}',
        f'{d.day:02d} {m3} {d.year}',
        f'{d.day:02d}-{m3}-{d.year % 100:02d}',
        f'{d.day:02d}/{d.month:02d}/{d.year % 100:02d}',
        f'{ordinal(d.day)} {MONTHS[d.month-1]} {d.year}',
        f'{d.day:02d}-{m3.upper()}-{d.year}',
        f'{m3} {d.day}, {d.year}',
        f'{d.day} {m3} {d.year}',
    ]
    if style is None:
        return pick(styles)
    return styles[style]


def date_forms(d):
    forms = set()
    for i in range(14):
        forms.add(dfmt(d, i).lower())
    m3 = MONTHS[d.month - 1][:3].lower()
    forms.update({
        f'{d.day}-{m3}-{d.year}', f'{d.day}/{d.month}/{d.year}',
        f'{d.day:02d}{m3}{d.year}', f'{d.day:02d}-{m3}-{d.year}',
        f'{d.day:02d} {m3} {d.year % 100:02d}', f'{d.day:02d}{m3}{d.year % 100:02d}',
        f'{d.day:02d}-{d.month:02d}-{d.year % 100:02d}',
        f'{d.day:02d}{d.month:02d}{d.year}', f'{d.day:02d}.{d.month:02d}.{d.year % 100:02d}',
        f'{d.day:02d}/{m3}/{d.year}', f'{d.day:02d} {MONTHS[d.month-1].lower()}, {d.year}',
    })
    return forms


def iso(d):
    return d.isoformat() if d else None


def D(y, m, d):
    return date(y, m, d)


def add_years(d, n):
    try:
        return d.replace(year=d.year + n)
    except ValueError:
        return d.replace(year=d.year + n, day=28)


def add_months(d, n):
    y, m = divmod(d.month - 1 + n, 12)
    y += d.year
    m += 1
    day = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31,
                      30, 31, 30, 31][m - 1])
    return date(y, m, day)


def rdate(a, b):
    """Random date between a and b inclusive."""
    return a + timedelta(days=R.randint(0, (b - a).days))


def received(d=None, tz='+04:00'):
    if d is None:
        d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    h, mi = R.randint(6, 22), R.randint(0, 59)
    return f'{d.isoformat()}T{h:02d}:{mi:02d}:{R.randint(0,59):02d}{tz}'


def digits(n):
    return ''.join(str(R.randint(0, 9)) for _ in range(n))


def last4(ref):
    a = re.sub(r'[^A-Za-z0-9]', '', ref)
    return a[-4:].upper()


def mask(ref, keep=4, ch='X'):
    return ch * (len(ref) - keep) + ref[-keep:]


def round_to(minor, step):
    return (minor // step) * step


# ---------------------------------------------------------------- people

IN_FIRST = ['Rohan', 'Aditi', 'Karthik', 'Meera', 'Vikram', 'Sneha',
            'Arjun', 'Kavya', 'Nikhil', 'Pooja', 'Siddharth', 'Anjali',
            'Rahul', 'Divya', 'Harish', 'Lakshmi', 'Manoj', 'Shalini',
            'Gautam', 'Neha', 'Prakash', 'Revathi', 'Sanjay', 'Tanvi']
IN_LAST = ['Mehta', 'Iyer', 'Nair', 'Kulkarni', 'Reddy', 'Sharma', 'Menon',
           'Pillai', 'Joshi', 'Banerjee', 'Rao', 'Desai', 'Varma',
           'Chatterjee', 'Bhatt', 'Krishnamurthy', 'Agarwal', 'Shetty']
AE_FIRST = ['Omar', 'Fatima', 'Khalid', 'Mariam', 'Yousef', 'Aisha',
            'Hamad', 'Noura', 'Tariq', 'Layla', 'Daniel', 'Sarah',
            'Thomas', 'Priya', 'Joseph', 'Rania', 'Marco', 'Elena']
AE_LAST = ['Al Mansoori', 'Haddad', 'Khoury', 'Al Suwaidi', 'Fernandes',
           "D'Souza", 'Thompson', 'Rahman', 'Qureshi', 'Saleh', 'Mathew',
           'Kovacs', 'Barakat', 'Al Hammadi', 'Pereira']
BUILDINGS = ['Palm Grove Residency', 'Lotus Heights', 'Silver Oak Towers',
             'Sea Breeze Apartments', 'Cedar Court', 'Maple Gardens',
             'Sunrise Enclave', 'Blue Lagoon Residence', 'Olive Park',
             'Crescent View']
IN_CITIES = [('Pune', '411021'), ('Bengaluru', '560076'), ('Chennai', '600041'),
             ('Hyderabad', '500032'), ('Mumbai', '400076'), ('Kochi', '682024'),
             ('Ahmedabad', '380015'), ('Noida', '201301')]
AE_AREAS = ['Jumeirah Village Circle', 'Al Nahda', 'Dubai Marina', 'Al Barsha',
            'Khalifa City', 'Al Majaz', 'Mirdif', 'Al Reem Island']


def person(country):
    if country == 'IN':
        return f'{pick(IN_FIRST)} {pick(IN_LAST)}'
    return f'{pick(AE_FIRST)} {pick(AE_LAST)}'


def address(country):
    if country == 'IN':
        c, pin = pick(IN_CITIES)
        return f'Flat {R.randint(1, 19)}{R.randint(0, 2)}{R.randint(1, 9)}, {pick(BUILDINGS)}, {c} - {pin}'
    return f'Apt {R.randint(101, 2405)}, {pick(BUILDINGS)}, {pick(AE_AREAS)}, {pick(["Dubai", "Abu Dhabi", "Sharjah"])}'


def phone(country):
    if country == 'IN':
        return f'+91 9{digits(2)}00 0{digits(4)}'
    return f'+971 5{R.choice("0568")} 000 {digits(4)}'


def first(name):
    return name.split()[0]


def honorific(name):
    return pick(['Mr.', 'Ms.', 'Mr', 'Ms', '']) + (' ' if True else '') + name


# ---------------------------------------------------------------- documents


class Doc:
    """A mail body built from blocks, rendered as plain text or HTML."""

    def __init__(self):
        self.blocks = []

    def p(self, text):
        self.blocks.append(('p', text))
        return self

    def kv(self, rows, style=None):
        self.blocks.append(('kv', [r for r in rows if r], style))
        return self

    def table(self, header, rows):
        self.blocks.append(('table', header, rows))
        return self

    def raw(self, text):
        self.blocks.append(('raw', text))
        return self

    def render(self, html=False, kv_style=None):
        if html:
            return self._html()
        out = []
        for b in self.blocks:
            if b[0] == 'p':
                out.append(b[1])
            elif b[0] == 'raw':
                out.append(b[1])
            elif b[0] == 'kv':
                out.append(render_kv(b[1], b[2] or kv_style))
            elif b[0] == 'table':
                out.append(render_table(b[1], b[2]))
        return '\n\n'.join(out).strip() + '\n'

    def _html(self):
        e = htmllib.escape
        parts = ['<html><head><meta charset="utf-8"><style>td{font-family:Arial;font-size:13px}</style></head>',
                 '<body style="margin:0;padding:0;background:#f4f4f4">',
                 '<table width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center">',
                 '<table width="600" cellpadding="0" cellspacing="0" style="background:#ffffff">']
        for b in self.blocks:
            if b[0] in ('p', 'raw'):
                t = e(b[1]).replace('\n', '<br>')
                parts.append(f'<tr><td style="padding:8px 24px">{t}</td></tr>')
            elif b[0] == 'kv':
                rows = ''.join(
                    f'<tr><td style="padding:4px 8px;color:#555">{e(k)}</td>'
                    f'<td style="padding:4px 8px"><b>{e(v).replace(" ", "&nbsp;", 1) if chance(0.3) else e(v)}</b></td></tr>'
                    for k, v in b[1])
                parts.append(f'<tr><td style="padding:8px 24px"><table cellpadding="0" cellspacing="0" border="1" style="border-collapse:collapse">{rows}</table></td></tr>')
            elif b[0] == 'table':
                head = ''.join(f'<th style="background:#eee;padding:4px">{e(h)}</th>' for h in b[1])
                body = ''.join('<tr>' + ''.join(f'<td style="padding:4px">{e(c)}</td>' for c in r) + '</tr>' for r in b[2])
                parts.append(f'<tr><td style="padding:8px 24px"><table border="1" cellspacing="0" style="border-collapse:collapse"><tr>{head}</tr>{body}</table></td></tr>')
        parts.append('</table></td></tr></table></body></html>')
        return '\n'.join(parts) + '\n'


def render_kv(rows, style=None):
    style = style or pick(['colon', 'colon', 'aligned', 'dots', 'pipe',
                           'stacked', 'tab', 'dash'])
    w = max(len(k) for k, _ in rows) + 2
    if style == 'colon':
        return '\n'.join(f'{k}: {v}' for k, v in rows)
    if style == 'aligned':
        return '\n'.join(f'{k.ljust(w)}{v}' for k, v in rows)
    if style == 'dots':
        return '\n'.join(f'{k} {"." * (w - len(k) + 3)} {v}' for k, v in rows)
    if style == 'pipe':
        vw = max(len(v) for _, v in rows) + 2
        line = '+' + '-' * (w + 1) + '+' + '-' * (vw + 1) + '+'
        body = '\n'.join(f'| {k.ljust(w)}| {v.ljust(vw)}|' for k, v in rows)
        return f'{line}\n{body}\n{line}'
    if style == 'stacked':
        return '\n'.join(f'{k}\n{v}' for k, v in rows)
    if style == 'tab':
        return '\n'.join(f'{k}\t{v}' for k, v in rows)
    if style == 'dash':
        return '\n'.join(f'- {k} : {v}' for k, v in rows)
    if style == 'upper':
        return '\n'.join(f'{k.upper()} : {v}' for k, v in rows)
    raise ValueError(style)


def render_table(header, rows):
    cols = len(header)
    ws = [max(len(str(r[i])) for r in [header] + rows) for i in range(cols)]
    def line(r):
        return '  '.join(str(c).ljust(ws[i]) for i, c in enumerate(r)).rstrip()
    out = [line(header), '  '.join('-' * w for w in ws)]
    out += [line(r) for r in rows]
    return '\n'.join(out)


# ---------------------------------------------------------------- noise

IN_INS_FOOTERS = [
    'Insurance is the subject matter of solicitation.',
    'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS/FRAUDULENT OFFERS. IRDAI is not involved in activities like selling insurance policies, announcing bonus or investment of premiums. Public receiving such phone calls are requested to lodge a police complaint.',
    'This is a system generated e-mail. Please do not reply to this e-mail address.',
    'For any queries, call our toll free number 1800 000 0{n} (available 24x7) or write to care@{dom}.',
    'Trade logo displayed above belongs to the respective owners and is used under license.',
    'CIN: U66010MH20{n2}PLC0{n3} | IRDAI Reg. No. 1{n4}',
    'Please do not print this e-mail unless absolutely necessary.',
    'To unsubscribe from promotional communication, click here.',
]
AE_INS_FOOTERS = [
    'This is an automated message. Please do not reply.',
    'Licensed by the Central Bank of the UAE. Registration No. {n}.',
    'For assistance call 800 {n4} or email support@{dom}.',
    'Disclaimer: This e-mail and any attachments are confidential and intended solely for the addressee.',
    'Please consider the environment before printing this email.',
    'Follow us on Instagram and LinkedIn.',
]
BANK_FOOTERS_IN = [
    'This is a system generated communication and does not require a signature.',
    'Never share your OTP, PIN, CVV or password with anyone, including bank staff.',
    'Deposits are insured by DICGC up to Rs. 5 lakh per depositor per bank.',
    'Please do not reply to this email. For queries, call our PhoneBanking number.',
    'Disclaimer: The information contained in this e-mail is privileged and confidential.',
    'To stop receiving such mails, update your preferences in NetBanking.',
]
BANK_FOOTERS_AE = [
    'This is a system generated message. Please do not reply.',
    'Beware of fraud. We will never ask for your card PIN, OTP or password.',
    'Regulated by the Central Bank of the UAE.',
    'If you did not request this, please call us immediately on 600 {n4}.',
    'Terms and conditions apply.',
]


def footer(country, kind='ins', dom='example.com', n=2):
    pool = (IN_INS_FOOTERS if country == 'IN' else AE_INS_FOOTERS) if kind == 'ins' else (
        BANK_FOOTERS_IN if country == 'IN' else BANK_FOOTERS_AE)
    lines = R.sample(pool, min(n, len(pool)))
    return '\n'.join(l.format(n=digits(3), n2=digits(2), n3=digits(5), n4=digits(3) + digits(1), dom=dom) for l in lines)


def forward_wrap(body, frm, subject, sent, to, note=None, html=False):
    note = note if note is not None else pick([
        'FYI', 'Please check', 'Can you pay this before the due date?',
        'Forwarding for our records', 'pls save this', 'see below',
        'Is this the right amount?', '', 'For the file. Thanks'])
    hdr = (f'---------- Forwarded message ---------\nFrom: {frm}\nDate: {sent}\n'
           f'Subject: {subject}\nTo: {to}\n')
    if html:
        return f'<div dir="ltr">{htmllib.escape(note)}<br><br>{hdr.replace(chr(10), "<br>")}<br>{body}</div>'
    return f'{note}\n\n{hdr}\n{body}'


def outlook_forward(body, frm, subject, sent, to, note=''):
    return (f'{note}\n\n________________________________\nFrom: {frm}\nSent: {sent}\n'
            f'To: {to}\nSubject: {subject}\n\n{body}')


def sent_str(d):
    return f'{["Mon","Tue","Wed","Thu","Fri","Sat","Sun"][d.weekday()]}, {d.day} {MONTHS[d.month-1][:3]} {d.year} at {R.randint(8,21)}:{R.randint(10,59)}'


HINDI = ['प्रिय ग्राहक,', 'धन्यवाद।', 'कृपया ध्यान दें:', 'आपकी पॉलिसी का विवरण नीचे दिया गया है।',
         'हमें आपकी सेवा करने का अवसर देने के लिए धन्यवाद।']
ARABIC = ['عزيزي العميل،', 'شكراً لاختياركم خدماتنا.', 'يرجى الاطلاع على التفاصيل أدناه.',
          'مع أطيب التحيات،', 'هذه رسالة آلية، يرجى عدم الرد عليها.']


def ml(country):
    return pick(HINDI) if country == 'IN' else pick(ARABIC)


def greet(name, country, bank=False):
    return pick([f'Dear {name},', f'Dear {first(name)},', 'Dear Customer,',
                 f'Hi {first(name)},', f'Dear Mr./Ms. {name.split()[-1]},',
                 'Dear Valued Customer,' if bank else 'Dear Policyholder,', 'Dear Sir/Madam,', f'Hello {first(name)},'])


# ---------------------------------------------------------------- insurers


def _pn(fmt):
    """Policy number from a pattern: 9 digit, A letter, others kept."""
    out = []
    for ch in fmt:
        if ch == '9':
            out.append(str(R.randint(0, 9)))
        elif ch == 'A':
            out.append(R.choice('ABCDEFGHJKLMNPRSTUVWXYZ'))
        else:
            out.append(ch)
    return ''.join(out)


class Ins:
    def __init__(self, name, short, aliases, dom, country, kinds, pol,
                 takaful=False, sender=None):
        self.name, self.short, self.aliases = name, short, aliases
        self.dom, self.country, self.kinds = dom, country, kinds
        self.pol, self.takaful = pol, takaful
        self.sender = sender or ['noreply', 'customercare', 'alerts', 'policy', 'service']

    def policy_no(self):
        return _pn(pick(self.pol))

    def frm(self, label=None):
        local = pick(self.sender)
        return f'{label or self.short} <{local}@{self.dom}>'


INSURERS = [
    Ins('HDFC ERGO General Insurance Company Limited', 'HDFC ERGO', ['hdfc ergo'], 'hdfcergo.com', 'IN',
        ['health', 'motor', 'home', 'travel'], ['2311 2045 9999 9999 000', '2856 1001 9999 9999 000', '9999 9999 9999 9999 000']),
    Ins('ICICI Lombard General Insurance Company Limited', 'ICICI Lombard', ['icici lombard'], 'icicilombard.com', 'IN',
        ['health', 'motor', 'travel', 'home'], ['4016/9999999999/00/000', '3001/AA-99999999/00/000', '4128i/9999999/00/000']),
    Ins('Star Health and Allied Insurance Co. Ltd.', 'Star Health', ['star health'], 'starhealth.in', 'IN',
        ['health'], ['P/141113/01/2027/999999', 'P/211211/01/2026/999999']),
    Ins('Niva Bupa Health Insurance Company Limited', 'Niva Bupa', ['niva bupa'], 'nivabupa.com', 'IN',
        ['health'], ['3999999920260', '9999999999999']),
    Ins('Care Health Insurance Limited', 'Care Health Insurance', ['care health'], 'careinsurance.com', 'IN',
        ['health'], ['99999999', '7999999']),
    Ins('Bajaj General Insurance Limited (formerly Bajaj Allianz General Insurance)', 'Bajaj General', ['bajaj general', 'bajaj allianz'],
        'bajajgeneral.in', 'IN', ['motor', 'health', 'travel'], ['OG-27-1901-1801-99999999', 'OG-27-2202-9910-99999999']),
    Ins('Tata AIG General Insurance Company Limited', 'Tata AIG', ['tata aig'], 'tataaig.com', 'IN',
        ['motor', 'travel', 'health', 'home'], ['02999999 99 00', '6200999999 00 000']),
    Ins('Go Digit General Insurance Limited', 'Digit Insurance', ['digit'], 'godigit.com', 'IN',
        ['motor', 'health', 'travel'], ['D999999999', 'D9999999999 / 99999999']),
    Ins('Acko General Insurance Limited', 'ACKO', ['acko'], 'acko.com', 'IN',
        ['motor', 'health'], ['DCOR00999999999/00', 'BCAR99999999999/00']),
    Ins('The New India Assurance Co. Ltd.', 'New India Assurance', ['new india assurance'], 'newindia.co.in', 'IN',
        ['health', 'motor', 'home'], ['99999999999900009999', '3101003127010000999']),
    Ins('Life Insurance Corporation of India', 'LIC', ['lic', 'life insurance corporation'], 'licindia.com', 'IN',
        ['life_savings', 'life_term'], ['999999999'], sender=['donotreply', 'ebiz', 'customerservice']),
    Ins('HDFC Life Insurance Company Limited', 'HDFC Life', ['hdfc life'], 'hdfclife.com', 'IN',
        ['life_term', 'life_savings'], ['29999999', '19999999']),
    Ins('ICICI Prudential Life Insurance Company Limited', 'ICICI Prudential Life', ['icici prudential', 'icici pru'], 'iciciprulife.com', 'IN',
        ['life_term', 'life_savings'], ['99999999', 'A9999999']),
    Ins('SBI Life Insurance Company Limited', 'SBI Life', ['sbi life'], 'sbilife.co.in', 'IN',
        ['life_savings', 'life_term'], ['1A999999909', '9A999999901']),
    Ins('Axis Max Life Insurance Limited', 'Axis Max Life', ['axis max life', 'max life'], 'axismaxlife.com', 'IN',
        ['life_term', 'life_savings'], ['999999999']),
    Ins('Aditya Birla Health Insurance Co. Limited', 'Aditya Birla Health Insurance', ['aditya birla health', 'aditya birla'], 'adityabirlacapital.com', 'IN',
        ['health'], ['31-26-9999999-00', '21-27-9999999-01']),
    Ins('ManipalCigna Health Insurance Company Limited', 'ManipalCigna', ['manipalcigna', 'manipal cigna'], 'manipalcigna.com', 'IN',
        ['health'], ['PROHLR999999999', 'PROSFH99999999']),
    # UAE
    Ins('GIG Gulf', 'GIG Gulf', ['gig gulf', 'gulf insurance group'], 'gig-gulf.com', 'AE',
        ['motor', 'health', 'home', 'travel'], ['P/01/4001/2026/99999', 'AGP/MV/99999999']),
    Ins('Sukoon Insurance PJSC', 'Sukoon', ['sukoon'], 'sukoon.com', 'AE',
        ['motor', 'home', 'health', 'travel'], ['MOT/2026/9999999', 'HH-26-99999-01', 'TRV/2026/999999']),
    Ins('Orient Insurance PJSC', 'Orient Insurance', ['orient insurance'], 'insuremyvehicle.ae', 'AE',
        ['motor', 'home'], ['P/DXB/MV/26/999999', 'P/SHJ/HC/26/99999']),
    Ins('Salama Islamic Arab Insurance Company', 'Salama', ['salama', 'islamic arab insurance'], 'salama.ae', 'AE',
        ['motor', 'life_savings', 'health'], ['STK-MTR-26-9999999', 'SFT-99999999'], takaful=True),
    Ins('Abu Dhabi National Insurance Company', 'ADNIC', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'AE',
        ['motor', 'health', 'travel', 'home'], ['01-MC-2026-9999999', '06-HC-2026-999999']),
    Ins('Watania Takaful General PJSC', 'Watania Takaful', ['watania'], 'watania.ae', 'AE',
        ['motor', 'home'], ['WTG/MTR/26/999999'], takaful=True),
    Ins('Takaful Emarat', 'Takaful Emarat', ['takaful emarat'], 'takafulemarat.com', 'AE',
        ['health', 'life_term'], ['TE/HL/26/999999', 'TE-LF-99999999'], takaful=True),
    Ins('National Health Insurance Company - Daman', 'Daman', ['daman', 'national health insurance company'], 'damanhealth.ae', 'AE',
        ['health'], ['DAM-EB-999999', '9999999999-01']),
    Ins('Dubai Insurance Company', 'Dubai Insurance', ['dubai insurance'], 'dubins.ae', 'AE',
        ['motor', 'health', 'home'], ['DIC/MV/2026/99999', 'DIC-HC-999999']),
    Ins('Al Sagr National Insurance Company', 'Al Sagr', ['al sagr'], 'alsagrins.ae', 'AE',
        ['motor'], ['ASN/MOT/26/999999']),
    Ins('Zurich International Life Limited', 'Zurich International Life', ['zurich international life', 'zurich international'], 'zurich.ae', 'AE',
        ['life_savings', 'life_term'], ['99999999A', 'Z9999999']),
    Ins('MetLife Alico (UAE)', 'MetLife', ['metlife'], 'metlife.ae', 'AE',
        ['life_term', 'health'], ['AE9999999999', 'LTP-9999999']),
    Ins('Friends Provident International Limited', 'Friends Provident International', ['friends provident'], 'fpinternational.ae', 'AE',
        ['life_savings'], ['PL99999999', 'FP/99999999']),
    Ins('Cigna Global Health Options', 'Cigna Global', ['cigna global', 'cigna'], 'cignaglobal.com', 'AE',
        ['health'], ['CG-99999999', '999-99999-99']),
    Ins('Tokio Marine & Nichido Fire Insurance (Dubai branch)', 'Tokio Marine', ['tokio marine'], 'tokiomarine.ae', 'AE',
        ['home', 'motor', 'travel'], ['TM/HH/2026/99999', 'TMDXB-MV-999999']),
]


def insurer(country=None, kind=None, takaful=None):
    pool = [i for i in INSURERS if (country is None or i.country == country)
            and (kind is None or kind in i.kinds)
            and (takaful is None or i.takaful == takaful)]
    return pick(pool)


def ins_expect(kind, ins, **kw):
    e = {'kind': kind, 'insurer': ins.name, 'insurer_aliases': ins.aliases}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


PLAN_NAMES = {
    'health': ['Optima Secure', 'Health Companion', 'Family Health Optima', 'Supreme', 'Reassure 2.0',
               'Comprehensive Health Plan', 'Activ One', 'Care Supreme', 'ProHealth Prime', 'Enhanced Plan Silver',
               'Medical Insurance - Essential Benefits Plan', 'Premier Plus', 'Gold Network Plan'],
    'motor': ['Private Car Package Policy', 'Comprehensive Motor Insurance', 'Two Wheeler Package Policy',
              'Motor Comprehensive (Agency Repair)', 'Car Secure'],
    'home': ['Home Contents Insurance', 'Bharat Griha Raksha', 'Home Shield', 'Householders Comprehensive',
             'Home Insurance - Contents and Personal Belongings'],
    'travel': ['Annual Multi-Trip Travel', 'Travel Guard Gold', 'Explore Asia Plan', 'Schengen Travel Plan',
               'Worldwide Travel Insurance - Annual'],
    'life_term': ['Click 2 Protect Supreme', 'iProtect Smart', 'eShield Next', 'Smart Secure Plus Plan',
                  'Term Life Protector', 'Saral Jeevan Bima', 'Life Protect Plan'],
    'life_savings': ['Jeevan Labh', 'New Endowment Plan', 'Sanchay Plus', 'Guaranteed Income for Tomorrow',
                     'Smart Wealth Builder', 'Vista Savings Plan', 'Family Takaful Savings Plan', 'Reach Savings Plan',
                     'Jeevan Anand', 'Bima Jyoti'],
}
VEHICLES_IN = ['Hyundai Creta SX', 'Maruti Suzuki Baleno Zeta', 'Tata Nexon XZ+', 'Honda City VX', 'Mahindra XUV700 AX5',
               'Kia Seltos HTX', 'Honda Activa 6G', 'Royal Enfield Classic 350']
VEHICLES_AE = ['Toyota Camry 2.5 SE', 'Nissan Patrol LE', 'Mitsubishi Pajero GLS', 'Kia Sportage', 'Hyundai Tucson',
               'Toyota Land Cruiser GXR', 'Honda Accord', 'Tesla Model Y Long Range', 'Ford Edge Titanium', 'Mazda CX-5']


def in_reg():
    return f'{pick(["MH", "KA", "TN", "TS", "KL", "GJ", "UP", "DL"])}{R.randint(1, 50):02d}{pick(["AB", "CK", "DZ", "EF", "MN"])}{R.randint(1000, 9999)}'


def ae_plate():
    return f'{pick(["Dubai", "Abu Dhabi", "Sharjah"])} {pick(["A", "B", "F", "H", "K", "M", "R", "T", "X", "AA"])} {R.randint(10000, 99999)}'


def premium_for(kind, cur):
    if cur == 'INR':
        base = {'health': (12000, 62000), 'motor': (4500, 28000), 'home': (2500, 9000), 'travel': (1800, 9500),
                'life_term': (9000, 38000), 'life_savings': (24000, 150000)}[kind]
        return R.randint(*base) * 100 + pick([0, 0, 0, R.randint(1, 99)])
    if cur == 'AED':
        base = {'health': (2800, 14000), 'motor': (900, 5200), 'home': (350, 1600), 'travel': (180, 900),
                'life_term': (1500, 7000), 'life_savings': (6000, 36000)}[kind]
        return R.randint(*base) * 100 + pick([0, 0, R.randint(1, 99)])
    base = {'health': (2400, 9800), 'life_savings': (3000, 24000), 'life_term': (600, 3600), 'travel': (120, 600)}.get(kind, (500, 3000))
    return R.randint(*base) * 100


def si_for(kind, cur):
    if cur == 'INR':
        return {'health': pick([300000, 500000, 1000000, 1500000, 2500000, 5000000]),
                'motor': R.randint(35, 180) * 10000, 'home': pick([500000, 1000000, 2000000]),
                'travel': None, 'life_term': pick([5000000, 10000000, 15000000, 20000000]),
                'life_savings': pick([500000, 1000000, 2500000])}[kind] * 100 if kind != 'travel' else None
    if cur == 'AED':
        return {'health': pick([150000, 500000, 1000000, 2000000]), 'motor': R.randint(25, 220) * 1000,
                'home': pick([50000, 75000, 100000, 150000, 250000]), 'travel': None,
                'life_term': pick([500000, 1000000, 2000000]), 'life_savings': pick([250000, 500000])}[kind] * 100 if kind != 'travel' else None
    return pick([500000, 1000000, 1500000]) * 100


def gst_split(total):
    """Split a total into base + 18% GST printed lines (base rounded so total exact)."""
    base = round(total / 1.18)
    return base, total - base


def vat_split(total):
    base = round(total / 1.05)
    return base, total - base


# ---------------------------------------------------------------- insurance positives

KIND_WORD = {'health': ['Health Insurance', 'Medical Insurance', 'Health'],
             'motor': ['Motor Insurance', 'Car Insurance', 'Motor'],
             'home': ['Home Insurance', 'Home Contents Insurance', 'Householder'],
             'travel': ['Travel Insurance', 'Travel'],
             'life_term': ['Term Life Insurance', 'Term Plan', 'Term Insurance'],
             'life_savings': ['Savings Plan', 'Endowment Plan', 'Life Insurance Savings Plan']}


def cur_of(ins):
    return 'INR' if ins.country == 'IN' else 'AED'


def kw(kind):
    return pick(KIND_WORD[kind])


AE_PLANS = {
    'health': ['Medical Insurance - Essential Benefits Plan', 'Premier Plus', 'Gold Network Plan', 'Enhanced Plan Silver',
               'Comprehensive Health Plan', 'Global Health Options - Gold'],
    'life_savings': ['Vista Savings Plan', 'Reach Savings Plan', 'Wealth Builder Plus', 'Futura Savings Plan', 'Elite Education Plan'],
    'life_term': ['Life Protect Plan', 'Term Life Protector', 'Family Protection Plan'],
    'motor': ['Comprehensive Motor Insurance', 'Motor Comprehensive (Agency Repair)', 'Car Secure'],
    'home': ['Home Contents Insurance', 'Home Shield', 'Home Insurance - Contents and Personal Belongings'],
    'travel': ['Annual Multi-Trip Travel', 'Schengen Travel Plan', 'Worldwide Travel Insurance - Annual'],
}
IN_PLANS = {
    'health': ['Optima Secure', 'Health Companion', 'Family Health Optima', 'Supreme', 'Reassure 2.0', 'Activ One', 'Care Supreme',
               'ProHealth Prime', 'Elevate', 'Arogya Sanjeevani Policy'],
    'life_savings': ['Jeevan Labh', 'New Endowment Plan', 'Sanchay Plus', 'Guaranteed Income for Tomorrow', 'Smart Wealth Builder',
                     'Jeevan Anand', 'Bima Jyoti', 'Smart Platina Assure'],
    'life_term': ['Click 2 Protect Supreme', 'iProtect Smart', 'eShield Next', 'Smart Secure Plus Plan', 'Saral Jeevan Bima', 'Tech Term'],
    'motor': ['Private Car Package Policy', 'Two Wheeler Package Policy', 'Comprehensive Car Insurance'],
    'home': ['Bharat Griha Raksha', 'Home Shield', 'Householders Comprehensive', 'Home Insurance'],
    'travel': ['Travel Guard Gold', 'Explore Asia Plan', 'Schengen Travel Plan', 'Student Travel Plan', 'Annual Multi-Trip Travel'],
}


def plan(kind, ins):
    p = pick((IN_PLANS if ins.country == 'IN' else AE_PLANS)[kind])
    if ins.takaful and kind == 'life_savings':
        p = 'Family Takaful Savings Plan'
    if ins.takaful and kind == 'health' and chance(0.5):
        p = 'Health Takaful - ' + p
    return p


def tax_rows(total, cur, country, word='Premium'):
    """Rows printing base + tax + total; the total is the label."""
    if country == 'IN':
        base, tax = gst_split(total)
        if chance(0.5):
            cg = tax // 2
            return [(f'Net {word}', money(base, cur)), ('CGST @9%', money(cg, cur)),
                    ('SGST @9%', money(tax - cg, cur)), (f'Total {word}', money(total, cur))]
        return [(f'Basic {word}', money(base, cur)), ('GST @18%', money(tax, cur)),
                (f'Total {word} Payable', money(total, cur))]
    base, tax = vat_split(total)
    return [(f'{word} (excl. VAT)', money(base, cur)), ('VAT 5%', money(tax, cur)),
            (f'Total {word} (incl. VAT)', money(total, cur))]


def finish(doc, country, ins, html, fwd=False, frm=None, subject=None, recv=None, name=None):
    body = doc.render(html=html)
    if fwd:
        rd = date.fromisoformat(recv[:10]) - timedelta(days=R.randint(0, 3))
        to = f'{name} <{first(name).lower()}.{R.randint(10, 99)}@{pick(["gmail.com", "outlook.com", "yahoo.co.in", "hotmail.com"])}>'
        body = forward_wrap(body, frm, subject, sent_str(rd), to, html=html)
    return body


def case(source, template, country, frm, subject, recv, tags, body, expect):
    return {'source': source, 'template': template, 'country': country, 'from': frm,
            'subject': subject, 'received_at': recv, 'tags': sorted(set(tags)), 'body': body,
            'expect': expect}


# ---- renewal due


def ren_notice_email():
    country = pick(['IN', 'IN', 'AE'])
    kind = pick(['health', 'health', 'motor', 'home', 'travel'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 20), D(2026, 12, 22))
    end = recv_d + timedelta(days=R.randint(10, 45))
    start = add_years(end, -1) + timedelta(days=1)
    prem = premium_for(kind, cur)
    si = si_for(kind, cur) if kind != 'travel' else None
    tags = [kind, 'renewal_word']
    html = chance(0.3)
    doc = Doc().p(greet(name, country))
    if chance(0.25):
        doc.p(ml(country))
    doc.p(pick([
        f'Your {kw(kind)} policy is due for renewal. Renew before it expires to continue enjoying uninterrupted cover.',
        f'This is a gentle reminder that your {ins.short} {kw(kind).lower()} policy will expire soon.',
        f'Thank you for choosing {ins.short}. Your policy is about to expire - please find your renewal details below.',
        'We value your association with us. Please renew your policy on time to avoid a break in coverage.',
        f'Your policy expires in {(end - recv_d).days} days. Renew now and stay protected.',
    ]))
    rows = [(pick(['Policy Number', 'Policy No.', 'Policy No', 'Policy #']), pol),
            (pick(['Product', 'Plan Name', 'Product Name', 'Plan']), plan(kind, ins)),
            (pick(['Proposer', 'Policyholder', 'Insured Name', 'Name of Insured']), name)]
    if kind == 'motor':
        rows.append(('Vehicle', pick(VEHICLES_IN if country == 'IN' else VEHICLES_AE)))
        rows.append((pick(['Registration No.', 'Plate No.']), in_reg() if country == 'IN' else ae_plate()))
    mode = pick(['period', 'expiry', 'due'])
    if mode == 'period':
        rows.append((pick(['Policy Period', 'Period of Insurance', 'Current Policy Period']),
                     f'{dfmt(start)} to {dfmt(end)}'))
    elif mode == 'expiry':
        rows.append((pick(['Policy Expiry Date', 'Expiry Date', 'Policy End Date', 'Valid Till']), dfmt(end)))
    else:
        rows.append((pick(['Renewal Due Date', 'Due Date for Renewal', 'Renewal Date']), dfmt(end)))
    if si:
        cap = 'Insured Declared Value (IDV)' if kind == 'motor' and country == 'IN' else (
            'Insured Value' if kind == 'motor' else pick(['Sum Insured', 'Sum Insured (Floater)', 'Coverage Limit', 'Annual Limit']))
        if kind == 'home':
            cap = pick(['Contents Sum Insured', 'Sum Insured'])
        rows.append((cap, money(si, cur)))
    if chance(0.45):
        rows += tax_rows(prem, cur, country, 'Renewal Premium' if chance(0.5) else 'Premium')
        tags.append('premium_breakup')
    else:
        rows.append((pick(['Renewal Premium', 'Renewal Premium (incl. taxes)', 'Premium Payable',
                           'Total Renewal Premium', 'Amount Payable']), money(prem, cur)))
    doc.kv(rows)
    if kind == 'health' and chance(0.4):
        doc.p(pick(['Your No Claim Bonus has been added: cumulative bonus 50% of base sum insured.',
                    'Renew within the grace period of 30 days to retain your continuity benefits. No cover is available during the grace period.',
                    'Port-in customers can renew without losing waiting period credit.']))
        tags.append('base_si')
    doc.p(pick(['Renew now: click the link below or visit our website.', 'Pay online using UPI, card or net banking.',
                'To renew, reply RENEW or call your relationship manager.', 'Ignore if already renewed.']))
    doc.p('Regards,\n' + pick([f'Team {ins.short}', f'{ins.short} Renewals Team', ins.name]))
    doc.p(footer(country, 'ins', ins.dom))
    recv = received(recv_d)
    subject = pick([f'Renewal Notice - Policy No. {pol}', f'Your {ins.short} policy is due for renewal',
                    f'Reminder: {kw(kind)} renewal due on {dfmt(end)}', f'Action required: Renew your {kw(kind)} policy',
                    'Policy renewal reminder', f'{plan(kind, ins)} - Renewal Notice'])
    frm = ins.frm()
    fwd = chance(0.15)
    if fwd:
        tags.append('forward')
    if html:
        tags.append('html')
    body = finish(doc, country, ins, html, fwd, frm, subject, recv, name)
    if fwd:
        frm = f'{person(country)} <{digits(2)}fam@{pick(["gmail.com", "outlook.com"])}>'
        subject = 'Fwd: ' + subject
    e = ins_expect('renewal_due', ins, policy_kind=kind, renews_on=iso(end), premium_minor=prem,
                   currency=cur, sum_insured_minor=si, policy_last4=last4(pol))
    return case('renewal_due', 'ren_notice_email', country, frm, subject, recv, tags + [country.lower()], body, e)


def ren_sms():
    country = pick(['IN', 'IN', 'AE'])
    kind = pick(['motor', 'health', 'motor', 'life_term'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 25), D(2026, 12, 22))
    end = recv_d + timedelta(days=R.randint(3, 30))
    prem = premium_for(kind, cur)
    ref = mask(re.sub(r'\s', '', pol), 4) if chance(0.4) else pol
    dstr = dfmt(end, pick([0, 8, 9, 1, 13]))
    word = {'motor': pick(['Motor', 'Car', 'Pvt Car']), 'health': pick(['Health', 'Mediclaim']),
            'life_term': 'Term'}[kind]
    if kind == 'life_term':
        txt = pick([
            f'Dear Customer, premium of {money(prem, cur)} for your {ins.short} {word} policy {ref} is due on {dstr}. Pay now to keep your cover active. Ignore if paid.',
            f'{ins.short}: Your premium {money(prem, cur)} for policy no {ref} is due on {dstr}. Pay via app/UPI. T&C',
        ])
    else:
        txt = pick([
            f'Dear Customer, your {ins.short} {word} Policy {ref} expires on {dstr}. Renew now for {money(prem, cur)} at https://{ins.dom}/renew . Ignore if renewed.',
            f'Your {word} insurance policy no. {ref} with {ins.short} is expiring on {dstr}. Renewal premium: {money(prem, cur)}. Renew online to avoid inspection. -{ins.short.upper()}',
            f'{ins.short}: Policy {ref} due for renewal on {dstr}. Premium {money(prem, cur)}. Pay: https://{ins.dom}/r/{digits(6)}',
        ])
    sender = pick(['AD-', 'VM-', 'JD-', 'BZ-']) + re.sub(r'[^A-Z]', '', ins.short.upper())[:6] if country == 'IN' else re.sub(r'[^A-Za-z]', '', ins.short)[:11]
    pk = kind
    e = ins_expect('renewal_due', ins, policy_kind=pk if kind != 'health' or 'Health' in txt or 'Mediclaim' in txt else None,
                   renews_on=iso(end), premium_minor=prem, currency=cur, policy_last4=last4(ref))
    return case('renewal_due', 'ren_sms', country, sender, '', received(recv_d), ['sms_style', kind, 'short'], txt + '\n', e)


def ren_life_due():
    country = pick(['IN', 'IN', 'AE'])
    kind = pick(['life_savings', 'life_term'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    if ins.short in ('Friends Provident International', 'Zurich International Life') and chance(0.6):
        cur = pick(['USD', 'GBP'])
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 20), D(2026, 12, 20))
    due = recv_d + timedelta(days=R.randint(5, 35))
    grace_days = 30 if pick([1, 2]) == 1 else 15
    grace = due + timedelta(days=grace_days)
    prem = premium_for(kind, cur)
    mode = pick(['Yearly', 'Half-Yearly', 'Quarterly', 'Annual', 'Monthly'])
    html = chance(0.25)
    doc = Doc().p(greet(name, country))
    doc.p(pick([f'This is to remind you that the premium for your policy is due. Kindly pay the premium on or before the due date to enjoy continuous benefits.',
                f'Your renewal premium for {plan(kind, ins)} is falling due. Please ignore this mail if you have already paid.',
                'Premium Due Reminder - please pay your premium within the grace period to keep your policy in force.']))
    rows = [(pick(['Policy No', 'Policy Number', 'Contract No.']), pol), ('Plan', plan(kind, ins)),
            ('Life Assured', name), (pick(['Mode of Payment', 'Premium Frequency', 'Mode']), mode),
            (pick(['Premium Due Date', 'Due Date', 'Next Due Date']), dfmt(due)),
            (pick(['Premium Amount', 'Installment Premium', 'Premium Payable', 'Renewal Premium']), money(prem, cur))]
    if chance(0.5):
        rows.append((pick(['Grace Period Ends', 'Last date to pay (grace period)', 'Grace period up to']), dfmt(grace)))
        tags = ['grace']
    else:
        tags = []
    si = None
    if chance(0.3):
        si = si_for(kind, cur if cur in ('INR', 'AED') else 'USD')
        rows.append(('Sum Assured', money(si, cur)))
    doc.kv(rows)
    doc.p(pick(['Pay online through our website, mobile app, UPI or at any branch.',
                'You can also set up auto-debit (NACH/e-Mandate) so you never miss a due date.',
                'Please pay by bank transfer quoting your policy number as reference.']))
    doc.p(footer(country, 'ins', ins.dom))
    recv = received(recv_d)
    subject = pick([f'Premium Due Reminder - Policy {pol}', 'Your renewal premium is due', f'{ins.short}: Premium due on {dfmt(due)}',
                    'Renewal premium reminder'])
    body = doc.render(html=html)
    e = ins_expect('renewal_due', ins, policy_kind=kind, renews_on=iso(due), premium_minor=prem, currency=cur,
                   sum_insured_minor=si, policy_last4=last4(pol))
    if html:
        tags.append('html')
    return case('renewal_due', 'ren_life_due', country, ins.frm(), subject, recv, tags + [kind, country.lower()], body, e)


def ren_uae_motor_vat():
    ins = insurer('AE', 'motor')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 20), D(2026, 12, 22))
    end = recv_d + timedelta(days=R.randint(7, 40))
    start = add_years(end, -1) + timedelta(days=1)
    total = premium_for('motor', 'AED')
    value = si_for('motor', 'AED')
    word = 'Contribution' if ins.takaful else 'Premium'
    base, vat = vat_split(total)
    veh = pick(VEHICLES_AE)
    html = chance(0.4)
    doc = Doc().p(greet(name, 'AE'))
    if chance(0.4):
        doc.p('عزيزي العميل، حان موعد تجديد وثيقة تأمين مركبتك.')
    doc.p(f'Your motor {"takaful " if ins.takaful else ""}policy for {veh} ({ae_plate()}) expires on {dfmt(end)}. Here is your renewal offer:')
    rep = pick(['Agency repair', 'Non-agency (premium garage) repair', 'Agency repair (1st year)'])
    doc.kv([('Policy No', pol), ('Cover', f'Comprehensive - {rep}'),
            ('Current period', f'{dfmt(start, 1)} - {dfmt(end, 1)}'),
            ('Vehicle value', money(value, 'AED')), (f'{word}', money(base, 'AED')),
            ('VAT (5%)', money(vat, 'AED')), (f'Total {word.lower()}', money(total, 'AED')),
            ('Excess', money(pick([35000, 50000, 75000]), 'AED', decimals=False))])
    doc.p(pick(['Optional covers: Oman extension, GCC cover, roadside assistance, rent-a-car (7 days).',
                'Renewal is subject to no claims since your last renewal.',
                'If you have sold the vehicle, please ignore this notice.']))
    doc.p(footer('AE', 'ins', ins.dom))
    recv = received(recv_d)
    subject = pick([f'Motor renewal offer - {pol}', 'Your motor insurance renewal', 'Renewal quotation for your vehicle',
                    'Motor policy expiring soon'])
    tags = ['motor', 'vat_total', 'uae'] + (['takaful'] if ins.takaful else []) + (['html'] if html else [])
    e = ins_expect('renewal_due', ins, policy_kind='motor', renews_on=iso(end), premium_minor=total,
                   currency='AED', sum_insured_minor=value, policy_last4=last4(pol))
    return case('renewal_due', 'ren_uae_motor_vat', 'AE', ins.frm(), subject, recv, tags, doc.render(html=html), e)


BROKERS = {'IN': [('Policybazaar', 'policybazaar.com'), ('PolicyX', 'policyx.com'), ('Ditto Insurance', 'joinditto.in'),
                  ('Turtlemint', 'turtlemint.com')],
           'AE': [('InsuranceMarket.ae', 'insurancemarket.ae'), ('Policybazaar.ae', 'policybazaar.ae'), ('Shory', 'shory.com'),
                  ('Yallacompare', 'yallacompare.com')]}


def ren_broker():
    country = pick(['IN', 'AE'])
    kind = pick(['motor', 'health'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    bname, bdom = pick(BROKERS[country])
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 20), D(2026, 12, 22))
    end = recv_d + timedelta(days=R.randint(5, 30))
    prem = premium_for(kind, cur)
    others = R.sample([i for i in INSURERS if i.country == country and kind in i.kinds and i is not ins], 2)
    doc = Doc().p(greet(name, country))
    doc.p(f'Your {ins.short} {kw(kind).lower()} policy ({pol}) bought through {bname} expires on {dfmt(end)}.')
    doc.p(f'Renewal premium with {ins.short}: {money(prem, cur)} (inclusive of taxes).')
    doc.p('Compare and switch - other plans you may like:')
    doc.table(['Insurer', 'Plan', 'Premium'], [[o.short, plan(kind, o), money(premium_for(kind, cur), cur)] for o in others])
    doc.p(f'Renew with {ins.short} or switch in two minutes. Your advisor {person(country)} is available on chat.')
    doc.p(f'{bname} is a registered insurance broker. Insurance is the subject matter of solicitation.' if country == 'IN'
          else f'{bname} is an insurance broker licensed by the Central Bank of the UAE.')
    subject = pick([f'Your {ins.short} policy expires on {dfmt(end)}', f'Renewal due: {kw(kind)} ({ins.short})',
                    f'{first(name)}, your {kind} policy is expiring'])
    e = ins_expect('renewal_due', ins, policy_kind=kind, renews_on=iso(end), premium_minor=prem, currency=cur,
                   policy_last4=last4(pol))
    return case('renewal_due', 'ren_broker', country, f'{bname} <renewals@{bdom}>', subject, received(recv_d),
                ['broker', 'other_insurers_listed', kind, 'table'], doc.render(html=chance(0.5)), e)


def ren_prose():
    country = pick(['IN', 'AE'])
    kind = pick(['health', 'home', 'travel', 'motor'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 20), D(2026, 12, 22))
    end = recv_d + timedelta(days=R.randint(5, 40))
    prem = premium_for(kind, cur)
    p = plan(kind, ins)
    body = pick([
        f'{greet(name, country)}\n\nYour {p} policy (no. {pol}) is due for renewal on {dfmt(end, 10)}. Renew it for just {money(prem, cur)} (incl. taxes) and stay covered without a break.\n\nWhy renew with us?\n* Cashless at 10,000+ network hospitals\n* 24x7 claim support\n* Instant policy issuance\n\nWarm regards,\n{ins.short}\n\n{footer(country, "ins", ins.dom, 1)}\n',
        f'Hi {first(name)},\n\nQuick heads-up: the cover on your {kw(kind).lower()} plan ends on {dfmt(end, 3)}. Policy {pol}. Renewal amount is {money(prem, cur)}.\nTap "Renew" in the {ins.short} app to continue.\n\nThanks,\n{ins.short} team\n',
        f'{greet(name, country)}\nWe wish to inform you that your policy bearing number {pol} under {p} will expire at midnight on {dfmt(end, 4)}. The premium for renewal works out to {money(prem, cur)} inclusive of applicable taxes. Kindly remit the same at the earliest.\nYours faithfully,\nBranch Manager\n{ins.name}\n',
    ])
    subject = pick(['Renew your policy', f'Policy {pol} renewal', 'Your cover ends soon', 'Renewal reminder'])
    e = ins_expect('renewal_due', ins, policy_kind=kind, renews_on=iso(end), premium_minor=prem, currency=cur,
                   policy_last4=last4(pol))
    if kind == 'health' and 'Health' not in body and 'hospital' not in body and 'Medical' not in body and 'Care' not in p:
        e.pop('policy_kind')
    return case('renewal_due', 'ren_prose', country, ins.frm(), subject, received(recv_d), ['prose', kind], body, e)


def ren_bilingual_ae():
    ins = insurer('AE', 'health')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 20), D(2026, 12, 22))
    end = recv_d + timedelta(days=R.randint(10, 40))
    prem = premium_for('health', 'AED')
    word = 'Contribution' if ins.takaful else 'Premium'
    body = (f'عزيزي {name}،\nنود تذكيركم بأن وثيقة التأمين الصحي رقم {pol} ستنتهي بتاريخ {dfmt(end, 1)}.\n'
            f'قيمة التجديد: {num(prem, "west", True)} درهم شاملة ضريبة القيمة المضافة.\n\n'
            f'Dear {name},\nThis is to remind you that your health insurance policy no. {pol} will expire on {dfmt(end, 1)}.\n'
            f'Renewal {word.lower()}: AED {num(prem, "west", True)} (inclusive of VAT).\n'
            f'Members covered: {R.randint(1, 5)}\nNetwork: {pick(["GN+", "RN", "Comprehensive", "Silver"])}\n\n'
            f'{footer("AE", "ins", ins.dom)}\n')
    e = ins_expect('renewal_due', ins, policy_kind='health', renews_on=iso(end), premium_minor=prem, currency='AED',
                   policy_last4=last4(pol))
    return case('renewal_due', 'ren_bilingual_ae', 'AE', ins.frm(), f'Policy renewal reminder | تذكير بتجديد الوثيقة',
                received(recv_d), ['bilingual', 'health', 'uae'] + (['takaful'] if ins.takaful else []), body, e)


def ren_lapse_revival():
    ins = insurer('IN', 'life_savings')
    name = person('IN')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 20), D(2026, 12, 22))
    missed = recv_d - timedelta(days=R.randint(40, 120))
    prem = premium_for('life_savings', 'INR')
    body = (f'{greet(name, "IN")}\n\nWe regret to inform you that your policy no. {pol} ({plan("life_savings", ins)}) is in lapsed condition as the premium '
            f'due on {dfmt(missed)} was not received within the grace period.\n\nYou can revive the policy by paying the outstanding premium of '
            f'{money(prem, "INR")} along with late fee. Revival is subject to underwriting.\n\nRevive now to restore your life cover and benefits.\n\n'
            f'{footer("IN", "ins", ins.dom)}\n')
    e = ins_expect('renewal_due', ins, kind_alt='policy_ended', policy_kind='life_savings', premium_minor=prem, currency='INR',
                   policy_last4=last4(pol))
    return case('renewal_due', 'ren_lapse_revival', 'IN', ins.frm(), 'Revive your lapsed policy', received(recv_d),
                ['lapse_revival', 'life', 'savings'], body, e)


# ---- policy issued


def pdf_header(title, ins):
    return (f'{ins.name.upper()}\n{title}\n' + '=' * min(60, len(title) + 10) + '\n'
            f'Page 1 of {R.randint(2, 6)}')


def iss_welcome_schedule():
    country = pick(['IN', 'IN', 'AE'])
    kind = pick(['health', 'health', 'motor', 'home'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d + timedelta(days=R.randint(0, 6))
    end = add_years(start, 1) - timedelta(days=1)
    prem = premium_for(kind, cur)
    si = si_for(kind, cur)
    tags = [kind, 'welcome', 'attachment_name']
    intro = Doc().p(greet(name, country)).p(pick([
        f'Welcome to the {ins.short} family! Your {kw(kind).lower()} policy has been issued successfully. Please find your policy schedule attached.',
        f'Thank you for purchasing {plan(kind, ins)}. Your policy documents are attached with this mail.',
        'Congratulations! Your policy is now active. Keep this e-mail safe for future reference.',
    ]))
    if chance(0.3):
        intro.p(ml(country))
    intro.p(f'Attachment: {pick(["PolicySchedule", "Policy_Document", "Schedule_cum_Certificate"])}_{last4(pol)}.pdf')
    sched = [pdf_header(pick(['POLICY SCHEDULE', 'SCHEDULE CUM CERTIFICATE OF INSURANCE', 'POLICY SCHEDULE - ' + kw(kind).upper()]), ins)]
    hrs = chance(0.5)
    per = (f'From 00:00 hrs of {dfmt(start, 1)} To Midnight of {dfmt(end, 1)}' if hrs
           else f'{dfmt(start)} to {dfmt(end)}')
    rows = [('Policy Number', pol), ('Product', plan(kind, ins)), ('Policyholder', name),
            ('Address', address(country)), ('Period of Insurance', per)]
    if kind == 'motor':
        rows.append(('Vehicle', pick(VEHICLES_IN if country == 'IN' else VEHICLES_AE)))
        rows.append(('IDV' if country == 'IN' else 'Sum Insured (Vehicle Value)', money(si, cur)))
    elif kind == 'home':
        rows.append(('Contents Sum Insured', money(si, cur)))
    else:
        rows.append(('Sum Insured', money(si, cur)))
    sched.append(render_kv(rows, pick(['aligned', 'colon', 'dots', 'stacked'])))
    if kind == 'health':
        n = R.randint(1, 4)
        members = [[person(country), pick(['Self', 'Spouse', 'Son', 'Daughter', 'Mother']), str(R.randint(4, 66)),
                    digits(10)] for _ in range(n)]
        members[0][1] = 'Self'
        sched.append('Insured Persons\n' + render_table(['Name', 'Relation', 'Age', 'Member ID'], members))
    sched.append('PREMIUM DETAILS\n' + render_kv(tax_rows(prem, cur, country), 'aligned'))
    sched.append(pick(['Stamp duty paid. Subject to terms, conditions and exclusions of the policy wording.',
                       'In witness whereof the undersigned being duly authorised has hereunto set his hand.',
                       f'Intermediary code: {digits(8)}  GSTIN: 27AA{digits(4)}A1Z{digits(1)}']))
    body = intro.render() + '\n' + '\n\n'.join(sched) + '\n\n' + footer(country, 'ins', ins.dom) + '\n'
    subject = pick([f'Welcome to {ins.short} - Policy {pol}', 'Your policy documents', f'Policy issued: {plan(kind, ins)}',
                    f'Your {kw(kind)} policy is active'])
    e = ins_expect('policy_issued', ins, policy_kind=kind, start_on=iso(start), renews_on=iso(end), premium_minor=prem,
                   currency=cur, sum_insured_minor=si, policy_last4=last4(pol))
    return case('policy_issued', 'iss_welcome_schedule', country, ins.frm(), subject, received(recv_d),
                tags + ['table', country.lower(), 'gst_breakup' if country == 'IN' else 'vat_total'], body, e)


def iss_motor_cert_ae():
    ins = insurer('AE', 'motor')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d
    end = add_years(start, 1) - timedelta(days=1)
    total = premium_for('motor', 'AED')
    value = si_for('motor', 'AED')
    tp = chance(0.2)
    word = 'Contribution' if ins.takaful else 'Premium'
    doc = Doc()
    doc.p(f'Dear {name},\n\nThank you for insuring your vehicle with {ins.short}. Your {"takaful " if ins.takaful else ""}certificate is below.')
    rows = [('Certificate No.', f'C{digits(9)}'), ('Policy No.', pol), ('Insured', name),
            ('Vehicle', pick(VEHICLES_AE)), ('Plate', ae_plate()), ('Chassis No.', f'JT{digits(3)}A{digits(10)}'[:17]),
            ('Cover type', 'Third Party Liability' if tp else 'Comprehensive'), ('Period from', dfmt(start, 1)),
            ('Period to', dfmt(end, 1))]
    if not tp:
        rows.append(('Insured value', money(value, 'AED')))
    rows.append((f'Total {word} incl. VAT', money(total, 'AED')))
    html = chance(0.5)
    doc.kv(rows, pick(['colon', 'aligned', 'upper']))
    doc.p('This certificate is valid in the UAE' + pick(['.', ' and the Sultanate of Oman (if extension purchased).']))
    if chance(0.5):
        doc.p('شهادة تأمين المركبة - يرجى الاحتفاظ بها في السيارة.')
    doc.p(footer('AE', 'ins', ins.dom))
    pk_tags = ['motor', 'uae'] + (['takaful'] if ins.takaful else []) + (['html'] if html else [])
    e = ins_expect('policy_issued', ins, policy_kind='motor', start_on=iso(start), renews_on=iso(end), premium_minor=total,
                   currency='AED', sum_insured_minor=None if tp else value, policy_last4=last4(pol))
    return case('policy_issued', 'iss_motor_cert_ae', 'AE', ins.frm(), pick(['Your motor insurance certificate',
                f'Motor policy issued - {pol}', 'Certificate of Insurance']), received(recv_d), pk_tags, doc.render(html=html), e)


def iss_life():
    country = pick(['IN', 'IN', 'AE'])
    kind = pick(['life_term', 'life_savings'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    if country == 'AE' and chance(0.5):
        cur = 'USD'
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d - timedelta(days=R.randint(1, 8))
    freq = pick(['Annual', 'Yearly', 'Monthly', 'Half-yearly'])
    nxt = {'Annual': add_years(start, 1), 'Yearly': add_years(start, 1), 'Monthly': add_months(start, 1),
           'Half-yearly': add_months(start, 6)}[freq]
    prem = premium_for(kind, cur)
    if freq == 'Monthly':
        prem = round_to(prem // 12, 100) or 50000
    si = si_for(kind, cur if cur != 'USD' else 'USD')
    term = R.randint(10, 35)
    doc = Doc().p(greet(name, country))
    doc.p(pick([f'We are delighted to inform you that your policy has been issued. Your policy document has been sent to your registered e-mail and will also be dispatched to your address.',
                f'Your {plan(kind, ins)} policy is now in force. Here is a summary of your policy.']))
    rows = [('Policy Number', pol), ('Plan', plan(kind, ins)), ('Life Assured', name),
            (pick(['Date of Commencement', 'Risk Commencement Date', 'Policy Start Date']), dfmt(start)),
            ('Sum Assured', money(si, cur)), ('Policy Term', f'{term} years'),
            (pick(['Premium Paying Term', 'PPT']), f'{min(term, R.randint(5, term))} years'),
            ('Premium Frequency', freq), (pick(['Instalment Premium (incl. GST)', 'Premium', 'Modal Premium']) if country == 'IN' else 'Premium', money(prem, cur)),
            (pick(['Next Premium Due Date', 'Next Due Date', 'Next Installment Due']), dfmt(nxt))]
    if chance(0.4):
        rows.append(('Nominee', f'{person(country)} ({pick(["Spouse", "Mother", "Father", "Son"])})'))
    doc.kv(rows)
    doc.p(pick(['Free look period: you may return the policy within 30 days of receipt if you disagree with any terms.',
                'Please review your policy document. In case of any discrepancy contact us within 15 days.']))
    doc.p(footer(country, 'ins', ins.dom))
    html = chance(0.3)
    e = ins_expect('policy_issued', ins, policy_kind=kind, start_on=iso(start), renews_on=iso(nxt), premium_minor=prem,
                   currency=cur, sum_insured_minor=si, policy_last4=last4(pol))
    return case('policy_issued', 'iss_life', country, ins.frm(), pick(['Your policy has been issued', f'Policy Issuance - {pol}',
                f'Welcome to {ins.short}', 'Policy document']), received(recv_d), [kind, 'welcome', 'next_due', country.lower()] + (['usd'] if cur == 'USD' else []),
                doc.render(html=html), e)


EMPLOYERS = ['Northwind Analytics Pvt Ltd', 'Bluefin Logistics LLC', 'Zenith Retail FZ-LLC', 'Coral Software Solutions',
             'Harbor Point Engineering', 'Saffron Foods Trading LLC', 'Lumen Fintech Pvt Ltd']


def iss_group_health_hr():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'health')
    cur = cur_of(ins)
    emp = pick(EMPLOYERS)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = D(2027, 1, 1) if chance(0.5) else D(2026, 12, 1)
    end = add_years(start, 1) - timedelta(days=1)
    si = si_for('health', cur)
    doc = Doc().p(f'Hi {first(name)},')
    doc.p(f'Your group medical insurance for the {start.year} policy year has been enrolled with {ins.name}. The premium is fully paid by {emp}.')
    doc.kv([('Group policy no.', pol), ('Employee', name), ('Employee code', f'E{digits(5)}'),
            ('Coverage', 'Employee + Spouse + 2 Children' if chance(0.5) else 'Employee only'),
            ('Policy period', f'{dfmt(start)} - {dfmt(end)}'),
            ('Sum insured' if country == 'IN' else 'Annual limit', money(si, cur)),
            ('TPA' if country == 'IN' else 'Network', pick(['Medi Assist', 'Paramount Health Services', 'FHPL']) if country == 'IN' else pick(['NAS', 'Nextcare', 'Neuron']))])
    doc.p('E-cards will be available in the TPA app within 7 working days. For queries contact hr-benefits.')
    doc.p(f'Thanks,\nPeople Team\n{emp}')
    dom = re.sub(r'[^a-z]', '', emp.lower().split()[0]) + ('.in' if country == 'IN' else '.ae')
    e = ins_expect('policy_issued', ins, policy_kind='health', start_on=iso(start), renews_on=iso(end), currency=cur,
                   sum_insured_minor=si, policy_last4=last4(pol))
    return case('policy_issued', 'iss_group_health_hr', country, f'HR Benefits <hr-benefits@{dom}>',
                pick([f'Group health insurance {start.year} - enrolment confirmed', 'Your medical insurance is active',
                      'Medical insurance enrolment']), received(recv_d), ['employer', 'group_health', 'health', 'work'], doc.render(html=chance(0.3)), e)


def iss_travel():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'travel')
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d + timedelta(days=R.randint(3, 25))
    annual = chance(0.5)
    end = add_years(start, 1) - timedelta(days=1) if annual else start + timedelta(days=R.randint(5, 21))
    prem = premium_for('travel', cur)
    cover_cur = pick(['USD', 'EUR'])
    cover = pick([50000, 100000, 250000, 500000]) * 100
    dest = pick(['Schengen countries', 'Worldwide excluding USA/Canada', 'Asia', 'Worldwide', 'United Kingdom'])
    rows = [('Policy No.', pol), ('Plan', 'Annual Multi-Trip' if annual else 'Single Trip'), ('Destination', dest),
            ('Traveller(s)', f'{name}' + (f', {person(country)}' if chance(0.4) else '')),
            ('Travel start date' if not annual else 'Cover start', dfmt(start)),
            ('Travel end date' if not annual else 'Cover end', dfmt(end)),
            ('Medical expenses cover', money(cover, cover_cur)), ('Premium paid', money(prem, cur))]
    doc = Doc().p(greet(name, country)).p(f'Your travel insurance is confirmed. Have a safe trip!').kv(rows)
    doc.p('Carry a copy of this policy while travelling. For emergency assistance abroad call the 24x7 helpline printed on your policy.')
    doc.p(footer(country, 'ins', ins.dom))
    e = ins_expect('policy_issued', ins, policy_kind='travel', start_on=iso(start), renews_on=iso(end), premium_minor=prem,
                   currency=cur, policy_last4=last4(pol))
    return case('policy_issued', 'iss_travel', country, ins.frm(), pick(['Your travel insurance policy', f'Travel policy {pol}',
                'Trip insured - policy attached']), received(recv_d), ['travel', 'two_currencies', country.lower()], doc.render(html=chance(0.4)), e)


def iss_renewed_confirm():
    country = pick(['IN', 'AE'])
    kind = pick(['health', 'motor', 'home'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d + timedelta(days=R.randint(0, 10))
    end = add_years(start, 1) - timedelta(days=1)
    prem = premium_for(kind, cur)
    paid = recv_d - timedelta(days=R.randint(0, 2))
    doc = Doc().p(greet(name, country))
    doc.p(pick([f'Thank you for renewing with us. We have received your premium of {money(prem, cur)} and your policy has been renewed.',
                f'Your {kw(kind).lower()} policy has been renewed successfully. Premium received: {money(prem, cur)}.']))
    doc.kv([('Policy No', pol), ('Renewed period', f'{dfmt(start)} to {dfmt(end)}'),
            ('Payment reference', f'{pick(["PAY", "TXN", "UTR"])}{digits(10)}')])
    doc.p('Your renewed policy schedule is attached.')
    doc.p(footer(country, 'ins', ins.dom))
    e = ins_expect('policy_issued', ins, kind_alt='premium_paid', policy_kind=kind, start_on=iso(start), renews_on=iso(end),
                   premium_minor=prem, currency=cur, policy_last4=last4(pol))
    return case('policy_issued', 'iss_renewed_confirm', country, ins.frm(), pick(['Policy renewed successfully', f'Renewal confirmation - {pol}',
                'Your policy has been renewed']), received(recv_d), [kind, 'renewed', 'paid'], doc.render(html=chance(0.4)), e)


def iss_takaful_family():
    ins = insurer('AE', 'life_savings', takaful=True) if chance(0.6) else insurer('AE', 'life_savings')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d - timedelta(days=R.randint(1, 10))
    cur = pick(['AED', 'USD'])
    monthly = round_to(premium_for('life_savings', cur) // 12, 100)
    nxt = add_months(start, 1)
    word = 'Contribution' if ins.takaful else 'Premium'
    p = plan('life_savings', ins)
    doc = Doc().p(f'Dear {name},')
    doc.p(f'Welcome to {ins.short}. Your {p} has been issued. {"Your contributions are invested in Sharia compliant funds." if ins.takaful else ""}')
    doc.kv([('Plan number', pol), ('Plan', p), ('Start date', dfmt(start)), ('Term', f'{R.randint(10, 25)} years'),
            (f'Regular {word.lower()} (monthly)', money(monthly, cur)), (f'Next {word.lower()} due', dfmt(nxt)),
            ('Payment method', pick(['Direct debit', 'Credit card (recurring)', 'Standing instruction']))])
    doc.p('You can review your plan value anytime on the online portal.')
    e = ins_expect('policy_issued', ins, policy_kind='life_savings', start_on=iso(start), renews_on=iso(nxt),
                   premium_minor=monthly, currency=cur, policy_last4=last4(pol))
    return case('policy_issued', 'iss_takaful_family', 'AE', ins.frm(), f'Your {p} is issued', received(recv_d),
                ['savings', 'uae', 'family_takaful' if ins.takaful else 'life'] + (['usd'] if cur == 'USD' else []), doc.render(html=chance(0.3)), e)


def iss_sms():
    country = 'IN'
    kind = pick(['motor', 'health', 'motor'])
    ins = insurer(country, kind)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d
    end = add_years(start, 1) - timedelta(days=1)
    prem = premium_for(kind, 'INR')
    word = 'Motor' if kind == 'motor' else 'Health'
    txt = pick([
        f'Thank you for choosing {ins.short}. Your {word} policy {pol} has been issued. Period {dfmt(start, 8)} to {dfmt(end, 8)}. Premium Rs.{num(prem, "ind")}. Download: https://{ins.dom}/p/{digits(6)}',
        f'Dear Customer, {word} Policy No {pol} issued successfully for premium of INR {num(prem, "none")}. Cover from {dfmt(start, 1)} till {dfmt(end, 1)}. -{ins.short}',
    ])
    e = ins_expect('policy_issued', ins, policy_kind=kind, start_on=iso(start), renews_on=iso(end), premium_minor=prem,
                   currency='INR', policy_last4=last4(pol))
    return case('policy_issued', 'iss_sms', country, 'VM-' + re.sub(r'[^A-Z]', '', ins.short.upper())[:6], '', received(recv_d),
                ['sms_style', kind, 'short'], txt + '\n', e)


def iss_home_ae():
    ins = insurer('AE', 'home')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 10), D(2026, 12, 22))
    start = recv_d + timedelta(days=R.randint(0, 5))
    end = add_years(start, 1) - timedelta(days=1)
    total = premium_for('home', 'AED')
    si = si_for('home', 'AED')
    base, vat = vat_split(total)
    doc = Doc().p(f'Dear {name},').p('Thank you for choosing us to protect your home. Your home insurance policy is now active.')
    doc.table(['Cover', 'Limit'], [['Contents sum insured', money(si, 'AED')], ['Personal belongings (worldwide)', money(pick([500000, 1000000]), 'AED')],
                                   ['Tenant liability', money(pick([50000000, 100000000]), 'AED')]])
    doc.kv([('Policy number', pol), ('Property', address('AE')), ('Start date', dfmt(start)), ('Expiry date', dfmt(end)),
            ('Net premium', money(base, 'AED')), ('VAT', money(vat, 'AED')), ('Total paid', money(total, 'AED'))])
    doc.p(footer('AE', 'ins', ins.dom))
    e = ins_expect('policy_issued', ins, policy_kind='home', start_on=iso(start), renews_on=iso(end), premium_minor=total,
                   currency='AED', sum_insured_minor=si, policy_last4=last4(pol))
    return case('policy_issued', 'iss_home_ae', 'AE', ins.frm(), 'Your home insurance policy', received(recv_d),
                ['home', 'uae', 'table', 'vat_total'], doc.render(html=chance(0.5)), e)


# ---- premium paid


def pay_receipt_pdf():
    country = pick(['IN', 'IN', 'AE'])
    kind = pick(['health', 'life_savings', 'life_term', 'motor', 'home'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    paid = recv_d - timedelta(days=R.randint(0, 3))
    total = premium_for(kind, cur)
    tags = [kind, 'receipt', 'attachment_name']
    life = kind.startswith('life')
    nxt = add_years(paid, 1) if life and chance(0.6) else None
    doc = Doc().p(greet(name, country)).p(pick([
        'Thank you for your payment. Please find attached the premium receipt for your records.',
        'We acknowledge receipt of your premium. The receipt is attached to this e-mail.',
        f'Your premium payment for policy {pol} has been received successfully.']))
    head = pdf_header(pick(['PREMIUM RECEIPT', 'PREMIUM PAID ACKNOWLEDGEMENT', 'RENEWAL PREMIUM RECEIPT', 'TAX INVOICE CUM RECEIPT']), ins)
    rows = [('Receipt No.', f'{pick(["RCP", "R", "PR"])}{digits(10)}'), ('Receipt Date', dfmt(paid)),
            ('Policy No.', pol), ('Name', name), ('Plan', plan(kind, ins))]
    if chance(0.5):
        rows += tax_rows(total, cur, country)
        tags.append('gst_breakup' if country == 'IN' else 'vat_total')
    else:
        rows.append((pick(['Amount Received', 'Total Amount Paid', 'Premium Received (incl. taxes)']), money(total, cur)))
    rows.append(('Payment Mode', pick(['Online - Net Banking', 'UPI', 'Credit Card', 'NACH', 'Cheque No. ' + digits(6)])))
    if nxt:
        rows.append(('Next Due Date', dfmt(nxt)))
        tags.append('next_due')
    receipt = head + '\n\n' + render_kv(rows, pick(['aligned', 'dots', 'stacked', 'colon']))
    if country == 'IN':
        receipt += f'\n\nThis receipt is valid subject to realisation of the instrument.\nSAC Code: 997133  GSTIN: 29AA{digits(4)}B1Z{digits(1)}'
        if life:
            receipt += '\nPremium paid is eligible for deduction u/s 80C / 80D as per prevailing tax laws.'
    body = doc.render() + '\n--- Attachment: Premium_Receipt.pdf ---\n' + receipt + '\n\n' + footer(country, 'ins', ins.dom) + '\n'
    pk = kind
    e = ins_expect('premium_paid', ins, policy_kind=pk, paid_on=iso(paid), premium_minor=total, currency=cur,
                   policy_last4=last4(pol), renews_on=iso(nxt))
    return case('premium_paid', 'pay_receipt_pdf', country, ins.frm(), pick(['Premium Receipt', f'Payment received - Policy {pol}',
                'Your premium receipt', 'Premium paid acknowledgement']), received(recv_d), tags + [country.lower()], body, e)


IN_BANKS_SMS = [('HDFC Bank', 'HDFCBK'), ('ICICI Bank', 'ICICIB'), ('SBI', 'SBIINB'), ('Axis Bank', 'AXISBK'),
                ('Kotak Bank', 'KOTAKB')]


def pay_bank_autodebit():
    ins = insurer('IN', pick(['life_term', 'life_savings', 'health']))
    kind = pick([k for k in ins.kinds if k in ('life_term', 'life_savings', 'health')])
    bank, code = pick(IN_BANKS_SMS)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    amt = premium_for(kind, 'INR')
    if chance(0.5):
        amt = round_to(amt // 12, 100)
    acct = digits(4)
    ref = mask(pol, 4) if chance(0.5) else pol
    txt = pick([
        f'Rs.{num(amt, "ind", True)} debited from A/c XX{acct} on {dfmt(recv_d, 9)} towards {ins.short} premium for Policy {ref} via NACH. Avl Bal Rs.{num(R.randint(10000, 900000) * 100, "ind", True)}. -{bank}',
        f'Dear Customer, your auto-debit of INR {num(amt, "west", True)} for {ins.name} policy no {ref} was successful on {dfmt(recv_d, 1)}. -{bank}',
        f'Your a/c no. XXXXXXXX{acct} is debited for Rs.{num(amt, "ind", True)} on {dfmt(recv_d, 0)} by ECS/NACH ({ins.short.upper()} PREM {ref}). Not you? Call {bank} PhoneBanking.',
    ])
    e = ins_expect('premium_paid', ins, paid_on=iso(recv_d), premium_minor=amt, currency='INR', policy_last4=last4(ref))
    return case('premium_paid', 'pay_bank_autodebit', 'IN', f'{pick(["AD-", "JM-", "VK-"])}{code}', '', received(recv_d),
                ['bank', 'auto_debit', 'sms_style', 'ecs'], txt + '\n', e)


def pay_lic():
    ins = [i for i in INSURERS if i.short == 'LIC'][0]
    pol = ins.policy_no()
    name = person('IN')
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    amt = premium_for('life_savings', 'INR')
    nxt = add_years(recv_d, 1) if chance(0.5) else add_months(recv_d, 6)
    if chance(0.5):
        txt = (f'Thank you for paying premium of Rs.{num(amt, "ind", True)} for policy {pol} on {dfmt(recv_d, 1)}. Next due {dfmt(add_months(recv_d, 6) if False else nxt, 1)[3:]} . -LIC of India\n')
        # next due printed as MM/YYYY only: not a full date, so not labelled
        e = ins_expect('premium_paid', ins, paid_on=iso(recv_d), premium_minor=amt, currency='INR', policy_last4=last4(pol))
        return case('premium_paid', 'pay_lic', 'IN', 'AX-LICIND', '', received(recv_d), ['lic', 'sms_style', 'short'], txt, e)
    doc = Doc().p(f'Dear {name},').p('Greetings from Life Insurance Corporation of India. We acknowledge with thanks the receipt of premium as detailed below.')
    gst = round(amt * 0.045 / 1.045)
    doc.table(['Policy No', 'Plan/Term', 'Due Date', 'Premium (Rs.)', 'GST (Rs.)', 'Total (Rs.)'],
              [[pol, f'{pick(["736", "915", "936", "945"])}/{R.randint(15, 25)}', dfmt(recv_d - timedelta(days=R.randint(0, 20)), 1),
                num(amt - gst, 'ind', True), num(gst, 'ind', True), num(amt, 'ind', True)]])
    doc.kv([('Date of Payment', dfmt(recv_d, 1)), ('Mode', pick(['Online (Net Banking)', 'UPI', 'Digital Wallet'])),
            ('Transaction ID', digits(12)), ('Next Due', dfmt(nxt, 1))])
    doc.p('This is a computer generated receipt and does not require signature. Premium receipts can also be downloaded from the LIC customer portal.')
    e = ins_expect('premium_paid', ins, policy_kind=None, paid_on=iso(recv_d), premium_minor=amt, currency='INR', policy_last4=last4(pol),
                   renews_on=iso(nxt))
    return case('premium_paid', 'pay_lic', 'IN', 'LIC of India <donotreply@licindia.com>', 'Premium Payment Acknowledgement',
                received(recv_d), ['lic', 'receipt', 'table', 'next_due'], doc.render(), e)


def pay_uae_tax_invoice():
    kind = pick(['motor', 'health', 'home', 'travel'])
    ins = insurer('AE', kind)
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    total = premium_for(kind, 'AED')
    base, vat = vat_split(total)
    doc = Doc()
    doc.raw(f'TAX INVOICE\n{ins.name}\nTRN: 100{digits(12)}\nInvoice No: INV-{digits(8)}\nInvoice Date: {dfmt(recv_d, 1)}')
    doc.kv([('Customer', name), ('Policy No', pol), ('Description', f'{plan(kind, ins)} - {pick(["new business", "renewal", "endorsement - addition of driver"]) if kind == "motor" else "premium"}')])
    doc.table(['Description', 'Amount (AED)', 'VAT 5% (AED)', 'Total (AED)'],
              [['Premium' if not ins.takaful else 'Contribution', num(base, 'west', True), num(vat, 'west', True), num(total, 'west', True)]])
    doc.p(f'Amount paid: AED {num(total, "west", True)} by {pick(["card", "bank transfer", "Apple Pay"])} on {dfmt(recv_d, 1)}.')
    doc.p(footer('AE', 'ins', ins.dom))
    e = ins_expect('premium_paid', ins, policy_kind=kind, paid_on=iso(recv_d), premium_minor=total, currency='AED', policy_last4=last4(pol))
    return case('premium_paid', 'pay_uae_tax_invoice', 'AE', ins.frm(), pick(['Tax Invoice', f'Tax invoice for policy {pol}', 'Payment receipt and tax invoice']),
                received(recv_d), [kind, 'tax_invoice', 'uae', 'table'], doc.render(html=chance(0.3)), e)


GATEWAYS = [('Razorpay', 'no-reply@razorpay.com'), ('PayU', 'noreply@payu.in'), ('BillDesk', 'alerts@billdesk.com'),
            ('Paytm', 'no-reply@paytm.com'), ('CCAvenue', 'service@ccavenue.com')]


def pay_gateway():
    kind = pick(['health', 'motor', 'life_term'])
    ins = insurer('IN', kind)
    gname, gaddr = pick(GATEWAYS)
    name = person('IN')
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    amt = premium_for(kind, 'INR')
    pol = ins.policy_no()
    with_pol = chance(0.6)
    doc = Doc().p(f'Hi {first(name)},').p(f'Your payment of {money(amt, "INR")} to {ins.name} was successful.')
    rows = [('Payment ID', f'pay_{digits(4)}{pick(["Ab", "Xy", "Qr"])}{digits(6)}'), ('Paid on', f'{dfmt(recv_d, 3)}, {R.randint(1, 12)}:{R.randint(10, 59)} {pick(["AM", "PM"])}'),
            ('Method', pick(['UPI', 'Card ending 4' + digits(3), 'Netbanking'])), ('Merchant', ins.name)]
    if with_pol:
        rows.append(('Description', f'Premium for policy {pol}'))
    doc.kv(rows)
    doc.p(f'This is a payment receipt from {gname}. For order related queries, contact the merchant.')
    e = ins_expect('premium_paid', ins, paid_on=iso(recv_d), premium_minor=amt, currency='INR',
                   policy_last4=last4(pol) if with_pol else None)
    return case('premium_paid', 'pay_gateway', 'IN', f'{gname} <{gaddr}>', pick([f'Payment successful to {ins.short}', 'Payment receipt',
                f'Receipt for your payment of {money(amt, "INR")}']), received(recv_d), ['gateway', 'insurer_merchant', kind], doc.render(html=chance(0.6)), e)


def pay_instalment_ae():
    ins = insurer('AE', 'health')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    n = R.randint(2, 11)
    amt = round_to(premium_for('health', 'AED') // 12, 100) + pick([0, 50])
    nxt = add_months(recv_d, 1)
    doc = Doc().p(f'Dear {name},')
    doc.p(f'We have received instalment {n} of 12 for your medical insurance policy {pol}.')
    doc.kv([('Instalment amount', money(amt, 'AED')), ('Payment date', dfmt(recv_d)), ('Next instalment due', dfmt(nxt)),
            ('Outstanding instalments', str(12 - n))])
    doc.p('Thank you for staying insured with us.')
    e = ins_expect('premium_paid', ins, policy_kind='health', paid_on=iso(recv_d), premium_minor=amt, currency='AED',
                   policy_last4=last4(pol), renews_on=iso(nxt))
    return case('premium_paid', 'pay_instalment_ae', 'AE', ins.frm(), f'Instalment received - {pol}', received(recv_d),
                ['instalment', 'health', 'uae', 'next_due'], doc.render(html=chance(0.3)), e)


def pay_agent_reply():
    country = pick(['IN', 'AE'])
    kind = pick(['health', 'motor', 'life_savings'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    agent = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    paid = recv_d - timedelta(days=1)
    amt = premium_for(kind, cur)
    q_d = recv_d - timedelta(days=1)
    body = (f'Dear {first(name)},\n\nNoted with thanks. We have received your premium of {money(amt, cur)} on {dfmt(paid)} for policy {pol}. '
            f'The receipt is attached. Your policy continues without break.\n\nRegards,\n{agent}\nSenior Relationship Manager\n{ins.name}\n{phone(country)}\n\n'
            f'On {sent_str(q_d)}, {name} <{first(name).lower()}{digits(2)}@gmail.com> wrote:\n'
            f'> Hi {first(agent)},\n> I have transferred the premium today. Please confirm receipt.\n> Thanks,\n> {first(name)}\n')
    e = ins_expect('premium_paid', ins, paid_on=iso(paid), premium_minor=amt, currency=cur, policy_last4=last4(pol))
    return case('premium_paid', 'pay_agent_reply', country, f'{agent} <{first(agent).lower()}.{agent.split()[-1].lower().replace(" ", "")}@{ins.dom}>',
                f'RE: Premium payment for policy {pol}', received(recv_d), ['reply_thread', 'agent', kind], body, e)


def pay_offshore():
    ins = insurer('AE', 'life_savings')
    ins = pick([i for i in INSURERS if i.short in ('Friends Provident International', 'Zurich International Life')])
    name = person('AE')
    pol = ins.policy_no()
    cur = pick(['GBP', 'USD'])
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    amt = round_to(premium_for('life_savings', 'USD') // 12, 100)
    body = (f'Dear {name}\n\nPolicy number: {pol}\nPlan: {plan("life_savings", ins)}\n\n'
            f'We confirm that your regular premium of {money(amt, cur)} was collected on {dfmt(recv_d, 4)} and has been applied to your plan.\n'
            f'Allocation: {R.randint(95, 101)}% to your chosen funds.\n\nYou can view your plan online at any time.\n\n'
            f'Yours sincerely\nCustomer Services\n{ins.name}\n\n{ins.name} is registered in the Isle of Man. Regulated by the Isle of Man Financial Services Authority.\n')
    e = ins_expect('premium_paid', ins, policy_kind='life_savings', paid_on=iso(recv_d), premium_minor=amt, currency=cur,
                   policy_last4=last4(pol))
    return case('premium_paid', 'pay_offshore', 'AE', ins.frm(), 'Premium collection confirmation', received(recv_d),
                ['savings', cur.lower(), 'uae'], body, e)


def pay_upi_autopay():
    kind = pick(['health', 'life_term'])
    ins = insurer('IN', kind)
    app = pick(['PhonePe', 'Google Pay', 'Paytm', 'BHIM'])
    recv_d = rdate(D(2026, 11, 5), D(2026, 12, 22))
    amt = round_to(premium_for(kind, 'INR') // 12, 100) + pick([0, 0, 1])
    txt = pick([
        f'Your UPI AutoPay mandate for {ins.name} executed successfully. Rs {num(amt, "ind", True)} paid on {dfmt(recv_d, 0)}. UPI Ref: {digits(12)}. -{app}',
        f'AutoPay of Rs.{num(amt, "ind", True)} to {ins.short} (insurance premium) is successful on {dfmt(recv_d, 1)}. Ref no {digits(12)}',
    ])
    e = ins_expect('premium_paid', ins, paid_on=iso(recv_d), premium_minor=amt, currency='INR')
    return case('premium_paid', 'pay_upi_autopay', 'IN', f'{app} <noreply@{app.lower().replace(" ", "")}.com>', 'AutoPay successful',
                received(recv_d), ['upi', 'auto_debit', 'short'], txt + '\n', e)


# ---- claim update

TPAS = [('Medi Assist Insurance TPA', 'mediassist.in'), ('Paramount Health Services & Insurance TPA', 'paramounttpa.com'),
        ('Family Health Plan Insurance TPA (FHPL)', 'fhpl.net'), ('MDIndia Health Insurance TPA', 'mdindia.com'),
        ('Vidal Health Insurance TPA', 'vidalhealthtpa.com')]
HOSPITALS_IN = ['Sunrise Multispeciality Hospital', 'Lakeview Medical Centre', 'Greenfield Hospital', 'City Care Institute of Medical Sciences',
                'Sahyadri Heart Clinic']
HOSPITALS_AE = ['Al Noor Medical Centre', 'Marina Specialist Clinic', 'Gulf Care Hospital', 'Oasis Day Surgery Centre']


def clm_tpa():
    ins = insurer('IN', 'health')
    tpa, tdom = pick(TPAS)
    name = person('IN')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    status = pick(['approved', 'approved', 'info_requested', 'rejected'])
    claimed = R.randint(30000, 450000) * 100
    approved = round_to(int(claimed * R.uniform(0.6, 0.95)), 100)
    cno = f'{pick(["CL", "MA", "PH"])}{digits(9)}'
    doc = Doc().p(f'Dear {name},')
    rows = [('Claim / AL No.', cno), ('Patient Name', name), ('Hospital', pick(HOSPITALS_IN)),
            ('Date of Admission', dfmt(recv_d - timedelta(days=R.randint(0, 3)))), ('Insurance Company', ins.name), ('Policy No.', pol),
            ('Amount Requested', money(claimed, 'INR'))]
    if status == 'approved':
        doc.p(pick(['We are pleased to inform you that the cashless request has been approved.',
                    'Your pre-authorisation request has been approved as per the policy terms.']))
        rows.append((pick(['Amount Approved', 'Approved Amount', 'Sanctioned Amount']), money(approved, 'INR')))
        amt = approved
    elif status == 'info_requested':
        doc.p('Your cashless request is kept on hold as the following documents are required: 1) Detailed indoor case papers 2) Investigation reports 3) Past consultation papers.')
        rows.append(('Status', pick(['Query raised', 'Documents pending', 'Additional information required'])))
        amt = claimed
    else:
        doc.p('We regret to inform you that the cashless request has been denied under the policy terms (pre-existing disease waiting period). You may submit a reimbursement claim after discharge.')
        rows.append(('Status', pick(['Denied', 'Rejected', 'Cashless denied'])))
        amt = claimed
    doc.kv(rows)
    doc.p(f'This is a system generated communication from {tpa}, the third party administrator for your insurer.')
    e = ins_expect('claim_update', ins, policy_kind='health', claim_status=status, claim_amount_minor=amt, currency='INR',
                   policy_last4=last4(pol))
    return case('claim_update', 'clm_tpa', 'IN', f'{tpa.split(" (")[0]} <claims@{tdom}>',
                pick([f'Cashless authorisation - {cno}', f'Claim intimation status: {cno}', f'Pre-auth update for {name}']),
                received(recv_d), ['tpa', status, 'health'], doc.render(html=chance(0.4)), e)


def clm_settled():
    country = pick(['IN', 'AE'])
    kind = pick(['health', 'health', 'motor', 'travel'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    if kind == 'travel' and chance(0.6):
        cur = 'USD'
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    claimed = (R.randint(800, 120000) if cur != 'INR' else R.randint(5000, 350000)) * 100
    settled = round_to(int(claimed * R.uniform(0.7, 1.0)), 100)
    cno = f'{pick(["CLM", "RR-", "C"])}{digits(8)}'
    show_claimed = chance(0.6)
    doc = Doc().p(greet(name, country))
    doc.p(pick([f'We are pleased to inform you that your claim has been settled. An amount of {money(settled, cur)} has been transferred to your bank account.',
                f'Your reimbursement claim has been processed and payment of {money(settled, cur)} has been released via {"NEFT" if country == "IN" else "bank transfer"}.']))
    rows = [('Claim number', cno), ('Policy number', pol)]
    if show_claimed:
        rows.append(('Amount claimed', money(claimed, cur)))
    rows += [('Amount settled', money(settled, cur)), ('Payment date', dfmt(recv_d - timedelta(days=R.randint(0, 2)))),
             ('Bank account', f'XXXXXX{digits(4)}'), ('UTR / Reference', f'{pick(["N", "SBIN", "UTIB"])}{digits(12)}')]
    if show_claimed and settled < claimed:
        rows.append(('Deductions', f'{money(claimed - settled, cur)} (non-payable items, co-pay)'))
    doc.kv(rows)
    doc.p(footer(country, 'ins', ins.dom))
    e = ins_expect('claim_update', ins, policy_kind=kind, claim_status='paid', claim_amount_minor=settled, currency=cur,
                   policy_last4=last4(pol))
    return case('claim_update', 'clm_settled', country, ins.frm(), pick([f'Claim settled - {cno}', 'Your claim payment has been processed',
                f'Claim {cno}: payment released']), received(recv_d), ['paid', kind] + (['deductions'] if show_claimed and settled < claimed else []),
                doc.render(html=chance(0.3)), e)


def clm_rejected():
    country = pick(['IN', 'AE'])
    kind = pick(['health', 'travel', 'motor'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    claimed = (R.randint(600, 40000) if cur == 'AED' else R.randint(4000, 250000)) * 100
    cno = f'{pick(["CL/", "CLM-", ""])}{digits(9)}'
    reason = {'health': 'the treatment falls under the 24 month waiting period for specified illnesses (Section 4.2)',
              'travel': 'the baggage delay was less than the 12 hour deductible period',
              'motor': 'the driver did not hold a valid licence at the time of the accident'}[kind]
    body = (f'{greet(name, country)}\n\nRe: Claim No. {cno} under Policy No. {pol}\n\nWe have carefully reviewed your claim for {money(claimed, cur)}. '
            f'We regret to inform you that the claim is not admissible as {reason}. Accordingly, the claim stands repudiated.\n\n'
            f'If you are not satisfied, you may approach our Grievance Redressal Officer{" or the Insurance Ombudsman" if country == "IN" else ""}.\n\n'
            f'Claims Department\n{ins.name}\n')
    e = ins_expect('claim_update', ins, policy_kind=kind, claim_status='rejected', claim_amount_minor=claimed, currency=cur,
                   policy_last4=last4(pol))
    return case('claim_update', 'clm_rejected', country, ins.frm(), pick([f'Claim repudiation - {cno}', 'Decision on your claim', 'Claim status update']),
                received(recv_d), ['rejected', kind, 'formal_letter'], body, e)


def clm_registered():
    country = pick(['IN', 'AE'])
    kind = pick(['health', 'motor', 'home', 'travel'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    claimed = (R.randint(400, 30000) if cur == 'AED' else R.randint(3000, 200000)) * 100
    cno = f'{pick(["CI", "INT", "MC"])}{digits(8)}'
    with_amt = chance(0.65)
    with_pol = chance(0.8)
    doc = Doc().p(greet(name, country))
    doc.p(pick(['Your claim has been registered successfully. Our team will review the documents and get back to you within 7 working days.',
                'Thank you for intimating your claim. Please keep the claim number for future reference.']))
    rows = [('Claim number', cno)]
    if with_pol:
        rows.append(('Policy number', pol))
    rows.append(('Date of loss', dfmt(recv_d - timedelta(days=R.randint(1, 10)))))
    if with_amt:
        rows.append((pick(['Claimed amount', 'Estimated loss', 'Amount claimed']), money(claimed, cur)))
    rows.append(('Status', pick(['Registered', 'Under review', 'Claim intimated'])))
    doc.kv(rows)
    doc.p(footer(country, 'ins', ins.dom))
    e = ins_expect('claim_update', ins, policy_kind=kind, claim_status='submitted', claim_amount_minor=claimed if with_amt else None,
                   currency=cur if with_amt else None, policy_last4=last4(pol) if with_pol else None)
    return case('claim_update', 'clm_registered', country, ins.frm(), pick([f'Claim registered - {cno}', 'Claim intimation acknowledgement',
                'We have received your claim']), received(recv_d), ['submitted', kind] + ([] if with_pol else ['claim_ref_only']),
                doc.render(html=chance(0.4)), e)


def clm_uae_motor_lpo():
    ins = insurer('AE', 'motor')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    amt = R.randint(1500, 28000) * 100
    cno = f'MC-{recv_d.year}-{digits(6)}'
    garage = pick(['Al Futtaim Auto Centre', 'Gargash Service Centre', 'Emirates Motor Workshop', 'Desert Star Garage'])
    body = (f'Dear {name},\n\nYour motor claim {cno} (policy {pol}) has been approved. A Local Purchase Order (LPO) of {money(amt, "AED")} '
            f'has been issued to {garage} for repairs to your vehicle {ae_plate()}.\n\nExcess payable at the garage: {money(pick([35000, 50000]), "AED", decimals=False)}.\n'
            f'Rent-a-car is available for up to 7 days as per your policy.\n\nRegards,\nMotor Claims\n{ins.short}\n')
    e = ins_expect('claim_update', ins, policy_kind='motor', claim_status='approved', claim_amount_minor=amt, currency='AED',
                   policy_last4=last4(pol))
    return case('claim_update', 'clm_uae_motor_lpo', 'AE', ins.frm(), f'Claim {cno} approved - LPO issued', received(recv_d),
                ['lpo', 'approved', 'motor', 'uae', 'excess'], body, e)


def clm_info_request():
    country = pick(['IN', 'AE'])
    kind = pick(['health', 'travel'])
    ins = insurer(country, kind)
    cur = cur_of(ins)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    cno = f'{pick(["RC", "CLM"])}{digits(9)}'
    claimed = (R.randint(400, 9000) if cur == 'AED' else R.randint(4000, 90000)) * 100
    with_amt = chance(0.5)
    body = (f'{greet(name, country)}\n\nWe refer to your reimbursement claim {cno} under policy {pol}'
            + (f' for {money(claimed, cur)}' if with_amt else '') + '.\n\nTo process the claim we need the following:\n'
            '1. Original itemised bill and payment receipts\n2. Prescription for medicines\n3. Cancelled cheque / IBAN letter\n\n'
            f'Please upload the documents within 15 days of this letter, failing which the claim may be closed.\n\nClaims Team\n{ins.short}\n')
    e = ins_expect('claim_update', ins, policy_kind=None, claim_status='info_requested', claim_amount_minor=claimed if with_amt else None,
                   currency=cur if with_amt else None, policy_last4=last4(pol))
    return case('claim_update', 'clm_info_request', country, ins.frm(), pick(['Documents required for your claim', f'Deficiency letter - claim {cno}',
                'Action needed on your claim']), received(recv_d), ['info_requested', kind], body, e)


def clm_sms():
    ins = insurer('IN', pick(['health', 'motor']))
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    amt = R.randint(3000, 150000) * 100
    cno = digits(10)
    pol = ins.policy_no()
    txt = pick([
        f'Dear Customer, claim no {cno} under policy {pol} has been settled for Rs.{num(amt, "ind")}. Amount credited to your bank a/c via NEFT. -{ins.short}',
        f'{ins.short}: Your claim {cno} for Rs {num(amt, "ind", True)} is approved. Policy {pol}. Payment will be made within 3 working days.',
    ])
    status = 'paid' if 'settled' in txt else 'approved'
    e = ins_expect('claim_update', ins, claim_status=status, claim_amount_minor=amt, currency='INR', policy_last4=last4(pol))
    return case('claim_update', 'clm_sms', 'IN', 'VM-' + re.sub(r'[^A-Z]', '', ins.short.upper())[:6], '', received(recv_d),
                ['sms_style', status, 'short'], txt + '\n', e)


def clm_hr_forward():
    ins = insurer('AE', 'health')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    amt = R.randint(300, 6000) * 100
    cno = digits(8)
    inner = (f'Dear Member,\n\nYour reimbursement claim {cno} for treatment at {pick(HOSPITALS_AE)} has been processed. '
             f'Approved amount: {money(amt, "AED")}. Payment will be transferred to the IBAN on file within 5 working days.\n'
             f'Policy: {pol}\nInsurer: {ins.name}\n\nThis is an automated message.\n')
    hr = person('AE')
    body = outlook_forward(inner, f'Claims Desk <claims@nextcare-tpa.ae>', f'Claim {cno} processed', sent_str(recv_d - timedelta(days=1)),
                           f'hr@{pick(EMPLOYERS).split()[0].lower()}.ae', note=f'Hi {first(name)},\n\nPlease see below, your claim is approved.\n\nBest,\n{hr}\nHR')
    e = ins_expect('claim_update', ins, policy_kind=None, claim_status='approved', claim_amount_minor=amt, currency='AED', policy_last4=last4(pol))
    return case('claim_update', 'clm_hr_forward', 'AE', f'{hr} <{first(hr).lower()}@{pick(EMPLOYERS).split()[0].lower()}.ae>', f'FW: Claim {cno} processed',
                received(recv_d), ['forward', 'employer', 'approved', 'health'], body, e)


# ---- policy ended


def end_surrender():
    country = pick(['IN', 'IN', 'AE'])
    ins = insurer(country, 'life_savings')
    cur = cur_of(ins) if country == 'IN' else pick(['AED', 'USD'])
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    sv = R.randint(20000, 900000) * 100 if cur == 'INR' else R.randint(5000, 120000) * 100
    doc = Doc().p(greet(name, country))
    doc.p(pick([f'As requested, your policy {pol} has been surrendered and the surrender value of {money(sv, cur)} has been paid to your registered bank account.',
                f'We have processed your surrender request. Policy No. {pol} stands terminated with effect from {dfmt(recv_d - timedelta(days=2))}.']))
    doc.kv([('Plan', plan('life_savings', ins)), ('Surrender value paid', money(sv, cur)), ('TDS deducted' if cur == 'INR' else 'Charges deducted', money(round_to(sv // 50, 100), cur)),
            ('Payment date', dfmt(recv_d))])
    doc.p('All benefits under the policy cease from the date of surrender. We are sorry to see you go.')
    e = ins_expect('policy_ended', ins, policy_kind='life_savings', end_reason='surrendered', policy_last4=last4(pol))
    return case('policy_ended', 'end_surrender', country, ins.frm(), pick(['Surrender of policy - payment advice', f'Policy {pol} surrendered',
                'Your surrender request has been processed']), received(recv_d), ['surrendered', 'life', 'payout'], doc.render(html=chance(0.3)), e)


def end_vehicle_sold():
    ins = insurer('AE', 'motor')
    name = person('AE')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    refund = R.randint(150, 1800) * 100
    body = (f'Dear {name},\n\nFurther to your request and the vehicle transfer certificate submitted, your motor policy {pol} has been cancelled '
            f'effective {dfmt(recv_d - timedelta(days=3))} as the vehicle has been sold.\n\nPro-rata refund: {money(refund, "AED")} (incl. VAT), '
            f'which will be credited to your card within 10 working days.\n\nThank you for insuring with {ins.short}.\n')
    e = ins_expect('policy_ended', ins, policy_kind='motor', end_reason='cancelled', policy_last4=last4(pol))
    return case('policy_ended', 'end_vehicle_sold', 'AE', ins.frm(), 'Policy cancellation confirmation', received(recv_d),
                ['cancelled', 'motor', 'refund', 'uae'], body, e)


def end_free_look():
    ins = insurer('IN', pick(['life_term', 'life_savings']))
    kind = pick([k for k in ins.kinds if k.startswith('life')])
    name = person('IN')
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    refund = R.randint(8000, 90000) * 100
    body = (f'{greet(name, "IN")}\n\nWe have received your request for cancellation of policy {pol} within the free look period. '
            f'The policy has been cancelled and a refund of {money(refund, "INR")} (premium less stamp duty and proportionate risk premium) '
            f'will be credited to your account.\n\nThe policy stands cancelled from inception and no benefits are payable.\n\n{footer("IN", "ins", ins.dom)}\n')
    e = ins_expect('policy_ended', ins, end_reason='cancelled', policy_last4=last4(pol))
    return case('policy_ended', 'end_free_look', 'IN', ins.frm(), 'Free look cancellation processed', received(recv_d),
                ['free_look', 'cancelled', 'life'], body, e)


def end_lapsed():
    country = pick(['IN', 'AE'])
    kind = pick(['life_term', 'health'])
    ins = insurer(country, kind)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    body = (f'{greet(name, country)}\n\nYour policy {pol} has lapsed because the premium was not paid within the grace period. '
            f'Your {kw(kind).lower()} cover ended on {dfmt(recv_d - timedelta(days=R.randint(1, 20)))} and no claims will be payable after this date.\n\n'
            f'{"As a term plan carries no surrender value, no amount is payable to you." if kind == "life_term" else "You may buy a new policy at any time; waiting periods will apply afresh."}\n\n'
            f'{footer(country, "ins", ins.dom)}\n')
    e = ins_expect('policy_ended', ins, policy_kind=kind, end_reason='lapsed', policy_last4=last4(pol))
    return case('policy_ended', 'end_lapsed', country, ins.frm(), pick(['Your policy has lapsed', 'Policy lapse intimation', f'Policy {pol}: cover ended']),
                received(recv_d), ['lapsed', 'non_payment', kind], body, e)


def end_maturity():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'life_savings')
    cur = cur_of(ins) if country == 'IN' else 'USD'
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    amt = R.randint(100000, 2500000) * 100 if cur == 'INR' else R.randint(20000, 200000) * 100
    body = (f'{greet(name, country)}\n\nCongratulations! Your policy {pol} ({plan("life_savings", ins)}) has matured on {dfmt(recv_d - timedelta(days=R.randint(0, 10)))}. '
            f'The maturity benefit of {money(amt, cur)} (including bonuses) has been credited to your bank account.\n\n'
            f'The policy terminates on payment of the maturity benefit. Thank you for your long association with us.\n\n{footer(country, "ins", ins.dom)}\n')
    e = ins_expect('policy_ended', ins, policy_kind='life_savings', policy_last4=last4(pol))
    return case('policy_ended', 'end_maturity', country, ins.frm(), pick(['Maturity claim paid', 'Your policy has matured', 'Maturity benefit credited']),
                received(recv_d), ['maturity', 'payout', 'savings'], body, e)


def end_porting():
    old = insurer('IN', 'health')
    new = pick([i for i in INSURERS if i.country == 'IN' and 'health' in i.kinds and i is not old])
    name = person('IN')
    pol = old.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    body = (f'{greet(name, "IN")}\n\nAs per your portability request, your health policy {pol} with {old.short} has been cancelled with effect from '
            f'{dfmt(recv_d + timedelta(days=R.randint(1, 10)))}, the date your new policy with {new.short} starts. Your continuity benefits have been shared with {new.short}.\n\n'
            f'No refund is due as the policy is cancelled at expiry.\n\nTeam {old.short}\n')
    e = ins_expect('policy_ended', old, policy_kind='health', end_reason='cancelled', policy_last4=last4(pol))
    return case('policy_ended', 'end_porting', 'IN', old.frm(), 'Policy cancelled - portability', received(recv_d),
                ['portability', 'cancelled', 'health', 'other_insurers_listed'], body, e)


def end_cancel_request():
    country = pick(['IN', 'AE'])
    kind = pick(['home', 'health', 'travel'])
    ins = insurer(country, kind)
    name = person(country)
    pol = ins.policy_no()
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    doc = Doc().p(greet(name, country)).p(f'Your request to cancel the policy has been processed. Policy {pol} is cancelled.')
    doc.kv([('Policy', f'{plan(kind, ins)}'), ('Cancellation effective', dfmt(recv_d)), ('Reason', pick(['Customer request', 'Relocating abroad', 'Duplicate cover'])),
            ('Refund', pick(['Not applicable', money(R.randint(100, 900) * 100, cur_of(ins))]))])
    doc.p(footer(country, 'ins', ins.dom))
    e = ins_expect('policy_ended', ins, policy_kind=kind, end_reason='cancelled', policy_last4=last4(pol))
    return case('policy_ended', 'end_cancel_request', country, ins.frm(), pick(['Policy cancellation', 'Cancellation confirmed', f'Policy {pol} cancelled']),
                received(recv_d), ['cancelled', kind], doc.render(html=chance(0.4)), e)


# ---------------------------------------------------------------- banks


class Bank:
    def __init__(self, name, aliases, dom, country, kind='private', sms=None, islamic=False, short=None):
        self.name, self.aliases, self.dom, self.country = name, aliases, dom, country
        self.kind, self.sms, self.islamic = kind, sms, islamic
        self.short = short or name

    def frm(self, local=None):
        return f'{self.short} <{local or pick(["alerts", "noreply", "customercare", "estatements", "deposits"])}@{self.dom}>'


BANKS = [
    Bank('HDFC Bank', ['hdfc bank', 'hdfc'], 'hdfcbank.net', 'IN', sms='HDFCBK'),
    Bank('ICICI Bank', ['icici bank', 'icici'], 'icicibank.com', 'IN', sms='ICICIT'),
    Bank('Axis Bank', ['axis bank', 'axis'], 'axisbank.com', 'IN', sms='AXISBK'),
    Bank('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'kotak.com', 'IN', sms='KOTAKB', short='Kotak Bank'),
    Bank('State Bank of India', ['state bank of india', 'sbi'], 'sbi.co.in', 'IN', 'psu', sms='SBIBNK', short='SBI'),
    Bank('Bank of Baroda', ['bank of baroda', 'bob'], 'bankofbaroda.co.in', 'IN', 'psu', sms='BOBTXN'),
    Bank('Punjab National Bank', ['punjab national bank', 'pnb'], 'pnb.co.in', 'IN', 'psu', sms='PNBSMS', short='PNB'),
    Bank('Canara Bank', ['canara bank', 'canara'], 'canarabank.com', 'IN', 'psu', sms='CANBNK'),
    Bank('Union Bank of India', ['union bank of india', 'union bank'], 'unionbankofindia.co.in', 'IN', 'psu', sms='UNIONB'),
    Bank('IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'], 'idfcfirstbank.com', 'IN', sms='IDFCFB'),
    Bank('Federal Bank', ['federal bank'], 'federalbank.co.in', 'IN', sms='FEDBNK'),
    Bank('South Indian Bank', ['south indian bank'], 'sib.bank.in', 'IN', sms='SIBSMS'),
    Bank('IndusInd Bank', ['indusind bank', 'indusind'], 'indusind.com', 'IN', sms='INDUSB'),
    Bank('Yes Bank', ['yes bank'], 'yesbank.in', 'IN', sms='YESBNK'),
    Bank('AU Small Finance Bank', ['au small finance bank', 'au bank', 'au sfb'], 'aubank.in', 'IN', 'sfb', sms='AUBANK', short='AU Bank'),
    Bank('Equitas Small Finance Bank', ['equitas small finance bank', 'equitas'], 'equitasbank.com', 'IN', 'sfb', sms='EQUTAS'),
    Bank('Ujjivan Small Finance Bank', ['ujjivan small finance bank', 'ujjivan'], 'ujjivansfb.in', 'IN', 'sfb', sms='UJJIVN'),
    Bank('Suryoday Small Finance Bank', ['suryoday small finance bank', 'suryoday'], 'suryodaybank.com', 'IN', 'sfb', sms='SURYDY'),
    Bank('Unity Small Finance Bank', ['unity small finance bank', 'unity bank', 'unity sfb'], 'theunitybank.com', 'IN', 'sfb', sms='UNITYB'),
    Bank('Jana Small Finance Bank', ['jana small finance bank', 'jana'], 'janabank.com', 'IN', 'sfb', sms='JANABK'),
    Bank('Bajaj Finance Limited', ['bajaj finance'], 'bajajfinserv.in', 'IN', 'nbfc', sms='BAJAJF', short='Bajaj Finance'),
    Bank('Shriram Finance Limited', ['shriram finance', 'shriram'], 'shriramfinance.in', 'IN', 'nbfc', sms='SHRIRM', short='Shriram Finance'),
    Bank('Saraswat Co-operative Bank Ltd.', ['saraswat'], 'saraswatbank.com', 'IN', 'coop', sms='SARBNK', short='Saraswat Bank'),
    Bank('Emirates NBD', ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'AE'),
    Bank('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'bankfab.com', 'AE', short='FAB'),
    Bank('Abu Dhabi Commercial Bank', ['abu dhabi commercial bank', 'adcb'], 'adcb.com', 'AE', short='ADCB'),
    Bank('Mashreq Bank', ['mashreq'], 'mashreq.com', 'AE', short='Mashreq'),
    Bank('RAKBANK', ['rakbank', 'national bank of ras al khaimah'], 'rakbank.ae', 'AE'),
    Bank('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'cbd.ae', 'AE', short='CBD'),
    Bank('HSBC Bank Middle East Limited', ['hsbc'], 'hsbc.ae', 'AE', short='HSBC UAE'),
    Bank('Standard Chartered Bank UAE', ['standard chartered'], 'sc.com', 'AE', short='Standard Chartered'),
    Bank('Wio Bank', ['wio'], 'wio.io', 'AE', short='Wio'),
    Bank('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'dib.ae', 'AE', islamic=True, short='DIB'),
    Bank('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'adib.ae', 'AE', islamic=True, short='ADIB'),
    Bank('Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae', 'AE', islamic=True),
    Bank('Sharjah Islamic Bank', ['sharjah islamic bank', 'sib'], 'sib.ae', 'AE', islamic=True),
    Bank('Ajman Bank', ['ajman bank'], 'ajmanbank.ae', 'AE', islamic=True),
]


def bank(country=None, kind=None, islamic=None):
    pool = [b for b in BANKS if (country is None or b.country == country) and (kind is None or b.kind in (kind if isinstance(kind, tuple) else (kind,)))
            and (islamic is None or b.islamic == islamic)]
    return pick(pool)


def dep_expect(kind, b, **kw):
    e = {'kind': kind, 'bank': b.name, 'bank_aliases': b.aliases, 'country': b.country}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


def fd_rate(country, islamic=False):
    if country == 'IN':
        return pick([600, 625, 650, 660, 670, 675, 700, 710, 725, 740, 750, 760, 775, 800, 810, 825, 850, 875, 900, 910])
    return pick([300, 325, 350, 375, 385, 400, 410, 425, 440, 450, 475, 500])


def fd_principal(cur):
    if cur == 'INR':
        return pick([25000, 50000, 75000, 100000, 150000, 200000, 250000, 300000, 500000, 750000, 1000000, R.randint(11, 999) * 1000]) * 100
    if cur == 'AED':
        return pick([10000, 25000, 50000, 75000, 100000, 150000, 200000, 250000, 500000]) * 100
    return pick([5000, 10000, 25000, 50000, 100000]) * 100


def fd_interest(principal, bps, days, compounding='quarterly'):
    r = bps / 10000
    if compounding == 'quarterly' and days > 180:
        q = days / 91.25
        return round(principal * ((1 + r / 4) ** q - 1))
    return round(principal * r * days / 365)


TENURES = [(91, '91 days'), (180, '180 days'), (210, '6 months 30 days'), (365, '1 year'), (366, '12 months 1 day'),
           (444, '444 days'), (400, '400 days'), (555, '555 days'), (730, '2 years'), (1095, '3 years'), (1826, '5 years'),
           (390, '13 months'), (456, '15 months'), (31, '1 month'), (92, '3 months')]


def fd_ref(b):
    n = digits(pick([11, 12, 14, 15, 16]))
    if b.country == 'AE':
        n = pick(['', 'TD', 'FD', '10']) + digits(pick([10, 12, 13]))
    return n


def show_ref(ref, style=None):
    style = style or pick(['full', 'mask', 'mask', 'mask_short', 'stars'])
    a = re.sub(r'[^0-9A-Z]', '', ref)
    if style == 'full':
        return ref
    if style == 'mask':
        return 'X' * (len(a) - 4) + a[-4:]
    if style == 'mask_short':
        return 'XX' + a[-4:]
    return '*' * 6 + a[-4:]


# ---------------------------------------------------------------- FD positives


def tenure_pick(country):
    t = pick(TENURES)
    if country == 'AE':
        t = pick([(31, '1 month'), (92, '3 months'), (182, '6 months'), (365, '12 months'), (365, '1 year'), (730, '2 years'), (91, '3 months')])
    return t


def fd_dates(country, recv_d, back=(0, 2)):
    days, label = tenure_pick(country)
    start = recv_d - timedelta(days=R.randint(*back))
    if label.endswith('year') or label.endswith('years') or label.endswith('months') or label.endswith('month'):
        nmon = {'1 year': 12, '2 years': 24, '3 years': 36, '5 years': 60, '13 months': 13, '15 months': 15, '1 month': 1,
                '3 months': 3, '6 months': 6, '12 months': 12}.get(label)
        mat = add_months(start, nmon) if nmon else start + timedelta(days=days)
    else:
        mat = start + timedelta(days=days)
    return start, mat, label, (mat - start).days


def fd_open_advice():
    b = bank('IN', ('private', 'psu', 'sfb'))
    cur = 'INR'
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d)
    p = fd_principal(cur)
    special = pick(['', '', '', 'senior', 'tax'])
    if special == 'tax':
        days, tlabel = 1826, '5 years'
        mat = add_months(start, 60)
        days = (mat - start).days
    rate = fd_rate('IN') + (50 if special == 'senior' else 0)
    payout = pick(['cumulative', 'cumulative', 'quarterly', 'monthly'])
    interest = fd_interest(p, rate, days)
    mamt = p + interest if payout == 'cumulative' else p
    ref = fd_ref(b)
    shown = show_ref(ref)
    show_mamt = chance(0.75) and payout == 'cumulative'
    doc = Doc().p(greet(name, 'IN', bank=True))
    doc.p(pick([f'Thank you for choosing {b.short}. Your Fixed Deposit has been booked successfully. The details are as follows:',
                'We are pleased to confirm the opening of your Fixed Deposit. Please find the deposit advice below.',
                f'Your {"Tax Saver " if special == "tax" else ""}FD is now active. Here is your FD advice for reference.']))
    rows = [(pick(['FD Number', 'Deposit Account No.', 'FD Account Number', 'Deposit No']), shown), ('Customer Name', name),
            (pick(['Deposit Amount', 'Principal Amount', 'Amount', 'Deposit Amt']), money(p, cur)),
            (pick(['Rate of Interest', 'Interest Rate', 'ROI (p.a.)', 'Rate of Interest (% p.a.)']), f'{rate / 100:.2f}%' if chance(0.7) else f'{rate / 100:g}% p.a.'),
            (pick(['Tenure', 'Period', 'Deposit Tenure']), tlabel),
            (pick(['Value Date', 'Date of Deposit', 'Start Date', 'Deposit Date']), dfmt(start)),
            (pick(['Maturity Date', 'Date of Maturity', 'Due Date']), dfmt(mat)),
            (pick(['Interest Payout', 'Interest Payment Frequency', 'Scheme']), {'cumulative': pick(['On maturity (Cumulative)', 'Reinvestment', 'Cumulative']),
                                                                                  'quarterly': 'Quarterly payout', 'monthly': 'Monthly payout (discounted)'}[payout])]
    if show_mamt:
        rows.append((pick(['Maturity Amount', 'Maturity Value', 'Amount on Maturity']), money(mamt, cur)))
    rows.append(('Maturity Instruction', pick(['Auto renew principal and interest', 'Credit to savings account', 'Auto renew principal, credit interest'])))
    if chance(0.5):
        rows.append(('Nominee', f'{person("IN")} ({pick(["Spouse", "Mother", "Son"])})'))
    html = chance(0.3)
    doc.kv(rows)
    if special == 'senior':
        doc.p('An additional 0.50% p.a. senior citizen rate has been applied.')
    if special == 'tax':
        doc.p('This is a 5 year tax saving deposit eligible for deduction under Section 80C. Premature withdrawal is not permitted.')
    doc.p(pick(['Interest is subject to TDS as per Income Tax rules. Submit Form 15G/15H, if applicable.', 'Premature withdrawal attracts a penalty of 1%.', '']))
    doc.p(footer('IN', 'bank', b.dom))
    tags = ['fd_word', 'advice'] + ([special] if special else []) + (['monthly_payout'] if payout == 'monthly' else []) + (['html'] if html else [])
    if b.kind == 'sfb':
        tags.append('sfb')
    if b.kind == 'psu':
        tags.append('psu')
    e = dep_expect('opened', b, currency=cur, principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=mamt if show_mamt else None, last4=last4(ref))
    return case('opened', 'fd_open_advice', 'IN', b.frm(), pick(['Fixed Deposit Advice', 'Your FD has been booked', f'FD opened - {shown}',
                'Fixed Deposit confirmation', 'Deposit advice for your new FD']), received(recv_d), tags, doc.render(html=html), e)


def fd_open_sms():
    b = bank('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (0, 0))
    p = fd_principal('INR')
    rate = fd_rate('IN')
    ref = fd_ref(b)
    l4 = last4(ref)
    txt = pick([
        f'Your FD A/c XX{l4} for Rs.{num(p, "ind", True)} has been opened on {dfmt(start, 9)} @ {rate / 100:.2f}% p.a. Maturity Dt {dfmt(mat, 9)}. -{b.short}',
        f'Dear Customer, Fixed Deposit no. ****{l4} of INR {num(p, "west", True)} booked successfully. ROI {rate / 100:g}%, tenure {tlabel}, maturity {dfmt(mat, 0)}. {b.short}',
        f'{b.short}: FD of Rs {num(p, "ind")} created in a/c ...{l4} on {dfmt(start, 0)} at {rate / 100:.2f}%; matures on {dfmt(mat, 0)}. Not you? Call us.',
    ])
    e = dep_expect('opened', b, currency='INR', principal_minor=p, rate_bps=rate, start_on=iso(start) if 'opened on' in txt or 'created' in txt else None,
                   matures_on=iso(mat), last4=l4)
    sender = f'{pick(["AD-", "VM-", "JD-", "BP-"])}{b.sms}'
    return case('opened', 'fd_open_sms', 'IN', sender, '', received(recv_d), ['sms_style', 'masked'] + ([b.kind] if b.kind != 'private' else []), txt + '\n', e)


def fd_open_sbi_etdr():
    b = [x for x in BANKS if x.short == 'SBI'][0]
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (0, 1))
    p = fd_principal('INR')
    rate = fd_rate('IN')
    ref = digits(11)
    stdr = chance(0.5)
    mamt = p + fd_interest(p, rate, days)
    body = (f'Dear {name},\n\nYou have successfully opened an {"e-STDR" if stdr else "e-TDR"} through YONO / Internet Banking.\n\n'
            + render_kv([('Account Number', ref), ('Account Type', 'STDR (Special Term Deposit)' if stdr else 'TDR (Term Deposit)'),
                         ('Principal Amount', f'INR {num(p, "ind", True)}'), ('Rate of Interest', f'{rate / 100:.2f} %'),
                         ('Date of Deposit', dfmt(start, 1)), ('Date of Maturity', dfmt(mat, 1)),
                         ('Maturity Value', f'INR {num(mamt, "ind", True)}'), ('Debit Account', f'XXXXXXX{digits(4)}'),
                         ('Branch', f'{pick(["Koramangala", "Andheri East", "Anna Nagar", "Kakkanad"])} ({digits(5)})')], 'aligned')
            + '\n\nYou can download the deposit receipt from Deposit Account Summary.\n\nWarm Regards,\nState Bank of India\n\n'
            + footer('IN', 'bank', b.dom) + '\n')
    e = dep_expect('opened', b, currency='INR', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=mamt, last4=last4(ref))
    return case('opened', 'fd_open_sbi_etdr', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>', f'{"e-STDR" if stdr else "e-TDR"} opened successfully',
                received(recv_d), ['psu', 'aligned'], body, e)


def fd_open_nbfc():
    b = bank('IN', 'nbfc')
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (1, 4))
    p = fd_principal('INR')
    if p < 1500000:
        p = pick([1500000, 2500000, 5000000, 10000000])
    rate = fd_rate('IN') + 50
    mamt = p + fd_interest(p, rate, days)
    ref = pick(['FDR', 'FD', '']) + digits(10)
    receipt = (f'{b.name.upper()}\nFIXED DEPOSIT RECEIPT (FDR)\nPage 1 of 1\n\n'
               + render_kv([('FDR No.', ref), ('Depositor', name), ('Scheme', pick(['Cumulative', 'Cumulative (interest at maturity)'])),
                            ('Deposit Amount', f'Rs. {num(p, "ind", True)}'), ('Rate of Interest', f'{rate / 100:.2f}% p.a.'),
                            ('Period', tlabel), ('Date of Deposit', dfmt(start, 1)), ('Maturity Date', dfmt(mat, 1)),
                            ('Maturity Amount', f'Rs. {num(mamt, "ind", True)}'), ('Credit Rating', pick(['CRISIL AAA/Stable', '[ICRA]AAA(Stable)', 'IND AA+/Stable']))],
                           pick(['aligned', 'stacked', 'pipe']))
               + '\n\nDeposits with NBFCs are not insured by DICGC. This receipt is not transferable.')
    body = (f'Dear {name},\n\nThank you for investing in {b.short} Fixed Deposit. Your FD has been booked and the FDR is attached.\n\n'
            f'--- Attachment: FDR_{last4(ref)}.pdf ---\n{receipt}\n\n{footer("IN", "bank", b.dom, 1)}\n')
    e = dep_expect('opened', b, currency='INR', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=mamt, last4=last4(ref))
    return case('opened', 'fd_open_nbfc', 'IN', b.frm(), pick(['Your Fixed Deposit is booked', 'FD Receipt', 'Fixed Deposit Receipt - FDR']),
                received(recv_d), ['nbfc', 'fdr', 'attachment_name'], body, e)


def fd_open_marketplace():
    b = bank('IN', ('sfb', 'nbfc'))
    plat, pdom = pick([('Stable Money', 'stablemoney.in'), ('Upswing', 'getupswing.com'), ('Jupiter', 'jupiter.money')])
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (0, 2))
    p = pick([1000000, 2500000, 5000000, 10000000, 20000000])
    rate = fd_rate('IN') + 75
    mamt = p + fd_interest(p, rate, days)
    ref = digits(12)
    doc = Doc().p(f'Hey {first(name)},').p(f'Your FD with {b.name} is booked! Your money is now earning {rate / 100:.2f}% p.a.')
    doc.kv([('Bank', b.name), ('FD amount', money(p, 'INR')), ('Interest rate', f'{rate / 100:.2f}% p.a.'), ('Tenure', tlabel),
            ('Booked on', dfmt(start)), ('Matures on', dfmt(mat)), ('You will get', money(mamt, 'INR')),
            ('FD account no.', show_ref(ref, 'mask'))])
    doc.p(f'Your deposit is held directly with the bank. {plat} is a technology platform and does not hold your money. Insured up to Rs 5 lakh by DICGC.' if b.kind == 'sfb'
          else f'{plat} is a technology platform and does not hold your money.')
    e = dep_expect('opened', b, currency='INR', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=mamt, last4=last4(ref))
    return case('opened', 'fd_open_marketplace', 'IN', f'{plat} <hello@{pdom}>', pick(['Your FD is booked!', f'FD booked with {b.short}', 'Investment confirmed']),
                received(recv_d), ['marketplace', b.kind], doc.render(html=chance(0.6)), e)


def fd_open_uae():
    b = bank('AE', islamic=False)
    name = person('AE')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('AE', recv_d, (0, 2))
    cur = 'USD' if chance(0.2) else 'AED'
    p = fd_principal(cur)
    rate = fd_rate('AE')
    interest = round(p * rate / 10000 * days / 365)
    ref = fd_ref(b)
    shown = show_ref(ref)
    style = pick(['interest_only', 'total', 'none'])
    doc = Doc().p(f'Dear {name},')
    doc.p(pick([f'Your fixed deposit has been placed successfully. Thank you for banking with {b.short}.',
                'We confirm the booking of your Fixed Deposit as per the details below.',
                'Congratulations, your fixed deposit is now active.']))
    rows = [('Deposit reference', shown), ('Deposit amount', money(p, cur)), ('Interest rate', f'{rate / 100:.2f}% p.a.'),
            ('Tenor', tlabel), ('Value date', dfmt(start)), ('Maturity date', dfmt(mat))]
    if style == 'interest_only':
        rows.append(('Interest at maturity', money(interest, cur)))
    elif style == 'total':
        rows.append(('Maturity amount', money(p + interest, cur)))
    rows.append(('At maturity', pick(['Renew principal and interest', 'Credit to account ending ' + digits(4), 'Renew principal only'])))
    doc.kv(rows)
    doc.p(footer('AE', 'bank', b.dom))
    e = dep_expect('opened', b, currency=cur, principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=p + interest if style == 'total' else None, last4=last4(ref))
    return case('opened', 'fd_open_uae', 'AE', b.frm(), pick(['Fixed Deposit confirmation', 'Your deposit has been placed', 'Fixed deposit booked']),
                received(recv_d), ['uae'] + (['interest_only'] if style == 'interest_only' else []) + (['usd'] if cur == 'USD' else []),
                doc.render(html=chance(0.5)), e)


def fd_open_islamic():
    b = bank('AE', islamic=True)
    name = person('AE')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('AE', recv_d, (0, 2))
    p = fd_principal('AED')
    rate = fd_rate('AE') - 25
    struct = pick(['Wakala', 'Mudaraba', 'Murabaha'])
    ref = fd_ref(b)
    exp_profit = round(p * rate / 10000 * days / 365)
    doc = Doc().p(f'Dear {name},')
    if chance(0.5):
        doc.p('السلام عليكم ورحمة الله وبركاته')
    doc.p(f'Your {struct} Deposit has been booked successfully in accordance with Sharia principles.')
    rows = [('Deposit number', show_ref(ref)), ('Investment amount', money(p, 'AED')),
            ('Expected profit rate' if struct != 'Murabaha' else 'Profit rate', f'{rate / 100:.2f}% p.a.'), ('Tenor', tlabel),
            ('Start date', dfmt(start)), ('Maturity date', dfmt(mat))]
    if chance(0.5):
        rows.append(('Expected profit', money(exp_profit, 'AED')))
    doc.kv(rows)
    doc.p('The expected profit rate is indicative and not guaranteed. Actual profit will be distributed as per the profit sharing ratio.' if struct == 'Mudaraba'
          else 'The bank acts as your Wakeel (agent) to invest the funds.' if struct == 'Wakala' else 'Commodity purchase and sale executed on your behalf.')
    doc.p(footer('AE', 'bank', b.dom))
    e = dep_expect('opened', b, currency='AED', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat), last4=last4(ref))
    return case('opened', 'fd_open_islamic', 'AE', b.frm(), pick([f'{struct} Deposit confirmation', 'Your investment deposit is booked',
                'Term investment deposit opened']), received(recv_d), ['islamic', 'uae', 'expected_profit'], doc.render(html=chance(0.4)), e)


def fd_open_nri():
    b = bank('IN', ('private', 'psu'))
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    fcnr = chance(0.5)
    cur = 'USD' if fcnr else 'INR'
    start, mat, tlabel, days = fd_dates('IN', recv_d, (0, 2))
    if days < 365:
        mat = add_months(start, 12)
        tlabel = '1 year'
        days = (mat - start).days
    p = fd_principal(cur)
    rate = pick([450, 475, 500, 525]) if fcnr else fd_rate('IN')
    mamt = p + fd_interest(p, rate, days)
    ref = fd_ref(b)
    doc = Doc().p(f'Dear {name},').p(f'Your {"FCNR (B)" if fcnr else "NRE"} Term Deposit has been booked. Interest earned is tax free in India{" and the deposit is repatriable" if not fcnr else ""}.')
    doc.kv([('Deposit A/c No.', show_ref(ref)), ('Currency', cur), ('Principal', money(p, cur)), ('Rate', f'{rate / 100:.2f}% p.a.'),
            ('Start date', dfmt(start)), ('Maturity date', dfmt(mat)), ('Maturity value', money(mamt, cur)),
            ('Funded from', 'NRE savings XX' + digits(4) if not fcnr else 'Inward remittance from UAE')])
    doc.p(footer('IN', 'bank', b.dom))
    e = dep_expect('opened', b, currency=cur, principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=mamt, last4=last4(ref))
    return case('opened', 'fd_open_nri', 'IN', b.frm(), f'{"FCNR" if fcnr else "NRE"} deposit booked', received(recv_d),
                ['nri', 'fcnr' if fcnr else 'nre'] + (['usd'] if fcnr else []), doc.render(html=chance(0.3)), e)


def fd_open_hindi_sms():
    b = bank('IN', 'psu')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (0, 0))
    p = fd_principal('INR')
    rate = fd_rate('IN')
    ref = fd_ref(b)
    l4 = last4(ref)
    txt = (f'प्रिय ग्राहक, आपकी सावधि जमा खाता XX{l4} में रु. {num(p, "ind", True)} दिनांक {dfmt(start, 1)} को जमा किए गए। ब्याज दर {rate / 100:.2f}%. परिपक्वता तिथि {dfmt(mat, 1)}. '
           f'Dear Customer, FD a/c XX{l4} opened for Rs.{num(p, "ind", True)} on {dfmt(start, 1)} @{rate / 100:.2f}%, maturity {dfmt(mat, 1)}. -{b.short}')
    e = dep_expect('opened', b, currency='INR', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat), last4=l4)
    return case('opened', 'fd_open_hindi_sms', 'IN', f'BZ-{b.sms}', '', received(recv_d), ['bilingual', 'sms_style', 'psu'], txt + '\n', e)


def fd_open_wio():
    b = [x for x in BANKS if x.short == 'Wio'][0]
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start = recv_d
    nmon = pick([1, 3, 6, 12])
    mat = add_months(start, nmon)
    p = fd_principal('AED')
    rate = fd_rate('AE')
    ref = digits(10)
    body = (f'Your Fixed Saving Space is live\n\nYou locked {money(p, "AED", 0)} for {nmon} month{"s" if nmon > 1 else ""} at {rate / 100:.2f}% p.a.\n'
            f'Space ID: ...{ref[-4:]}\nStarted: {dfmt(start, 3)}\nMatures: {dfmt(mat, 3)}\n'
            f'Interest is paid at maturity. Breaking the Space early means you earn interest at the regular savings rate.\n\nWio Bank PJSC\n')
    e = dep_expect('opened', b, currency='AED', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat), last4=ref[-4:])
    return case('opened', 'fd_open_wio', 'AE', 'Wio <hello@wio.io>', 'Your Fixed Saving Space is live', received(recv_d), ['uae', 'app_style'], body, e)


def fd_open_coop_letter():
    b = bank('IN', 'coop')
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (1, 5))
    p = fd_principal('INR')
    rate = fd_rate('IN') + 25
    mamt = p + fd_interest(p, rate, days)
    ref = digits(15)
    body = (f'To,\n{name}\n{address("IN")}\n\nSub: Confirmation of Term Deposit\n\nDear Member,\n\nWe thank you for placing a term deposit of '
            f'{money(p, "INR")} with our {pick(["Dadar", "Thane", "Vashi", "Borivali"])} branch on {dfmt(start, 4)} for a period of {tlabel} '
            f'at {rate / 100:.2f}% per annum. The deposit (A/c No. {ref}) will mature on {dfmt(mat, 4)} for {money(mamt, "INR")}.\n\n'
            f'Deposits are insured by DICGC up to Rs. 5 lakh.\n\nYours faithfully,\nBranch Manager\n{b.name}\n')
    e = dep_expect('opened', b, currency='INR', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=mamt, last4=last4(ref))
    return case('opened', 'fd_open_coop_letter', 'IN', b.frm(), 'Confirmation of Term Deposit', received(recv_d), ['coop', 'formal_letter', 'prose'], body, e)


def fd_renewed_auto():
    country = pick(['IN', 'IN', 'AE'])
    b = bank(country)
    name = person(country)
    cur = 'INR' if country == 'IN' else 'AED'
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates(country, recv_d, (0, 1))
    old_p = fd_principal(cur)
    old_rate = fd_rate(country)
    old_int = round(old_p * old_rate / 10000 * pick([365, 182, 91]) / 365)
    newp = old_p + old_int
    rate = fd_rate(country, b.islamic)
    ref = fd_ref(b)
    mamt = newp + fd_interest(newp, rate, days)
    show_m = chance(0.5)
    doc = Doc().p(greet(name, country, bank=True))
    doc.p(pick([f'Your Fixed Deposit {show_ref(ref)} has matured and has been renewed automatically as per your instructions.',
                'As per the standing instruction, your deposit has been rolled over on maturity. The renewed deposit details are below.',
                'Your term deposit has been auto-renewed.']))
    rows = [('Deposit No.', show_ref(ref)), ('Renewed amount (principal + interest)' if chance(0.6) else 'Renewed principal', money(newp, cur)),
            ('Rate of interest' if not b.islamic else 'Expected profit rate', f'{rate / 100:.2f}% p.a.'), ('Tenure', tlabel),
            ('Renewal date', dfmt(start)), ('New maturity date', dfmt(mat))]
    if show_m:
        rows.append(('Maturity amount', money(mamt, cur)))
    doc.kv(rows)
    doc.p(footer(country, 'bank', b.dom))
    e = dep_expect('renewed', b, currency=cur, principal_minor=newp, rate_bps=rate, start_on=iso(start), matures_on=iso(mat),
                   maturity_amount_minor=mamt if show_m else None, last4=last4(ref))
    return case('renewed', 'fd_renewed_auto', country, b.frm(), pick(['Your FD has been renewed', 'Fixed Deposit renewal advice', 'Deposit rollover confirmation',
                'Auto renewal of Fixed Deposit']), received(recv_d), ['auto_renewed', country.lower()] + (['islamic'] if b.islamic else []),
                doc.render(html=chance(0.4)), e)


def fd_rollover_ae():
    b = bank('AE')
    name = person('AE')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('AE', recv_d, (0, 1))
    p = fd_principal('AED')
    rate = fd_rate('AE')
    ref = fd_ref(b)
    word = 'profit' if b.islamic else 'interest'
    body = (f'Dear {name},\n\nYour deposit {show_ref(ref)} was rolled over on {dfmt(start, 4)}.\n'
            f'Rolled over amount: AED {num(p, "west", True)}\nNew tenor: {tlabel}\n{word.capitalize()} rate: {rate / 100:.2f}% p.a.\n'
            f'Next maturity: {dfmt(mat, 4)}\n\n{word.capitalize()} earned on the previous term has been {pick(["added to the principal", "credited to your current account"])}.\n\n'
            f'{b.short}\n')
    e = dep_expect('renewed', b, currency='AED', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat), last4=last4(ref))
    return case('renewed', 'fd_rollover_ae', 'AE', b.frm(), 'Deposit rolled over', received(recv_d), ['rollover', 'uae'], body, e)


def fd_renewal_notice():
    country = pick(['IN', 'AE'])
    b = bank(country)
    name = person(country)
    cur = 'INR' if country == 'IN' else 'AED'
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    mat = recv_d + timedelta(days=R.randint(5, 20))
    p = fd_principal(cur)
    rate = fd_rate(country)
    ref = fd_ref(b)
    body = (f'{greet(name, country, bank=True)}\n\nYour {"Fixed Deposit" if not b.islamic else "investment deposit"} {show_ref(ref)} of {money(p, cur)} '
            f'{"at " + format(rate / 100, ".2f") + "% p.a. " if chance(0.6) else ""}is maturing on {dfmt(mat)}. '
            f'As per your instruction it will be renewed automatically for the same tenure at the rate prevailing on the date of renewal.\n\n'
            f'If you wish to change the maturity instruction, please do so before the maturity date through {"NetBanking" if country == "IN" else "online banking"}.\n\n'
            f'{footer(country, "bank", b.dom)}\n')
    rate_lab = rate if f'{rate / 100:.2f}%' in body else None
    e = dep_expect('renewed', b, kind_alt='matured', currency=cur, principal_minor=p, rate_bps=rate_lab, matures_on=iso(mat), last4=last4(ref))
    return case('renewal_notice', 'fd_renewal_notice', country, b.frm(), pick(['Your Fixed Deposit is maturing soon', 'Maturity intimation',
                'Deposit maturity reminder']), received(recv_d), ['notice', 'auto_renew'], body, e)


def fd_renewed_principal_only():
    b = bank('IN')
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (0, 1))
    p = fd_principal('INR')
    rate = fd_rate('IN')
    paid_int = round(p * fd_rate('IN') / 10000)
    ref = fd_ref(b)
    doc = Doc().p(greet(name, 'IN', bank=True)).p('Your Fixed Deposit has been renewed for the principal amount. The interest for the previous term has been credited to your savings account.')
    doc.kv([('FD No', show_ref(ref)), ('Interest credited to SB a/c', money(paid_int, 'INR')), ('Renewed principal', money(p, 'INR')),
            ('ROI', f'{rate / 100:.2f}%'), ('Renewed on', dfmt(start)), ('Maturity date', dfmt(mat))])
    doc.p(footer('IN', 'bank', b.dom))
    e = dep_expect('renewed', b, kind_alt='matured', currency='INR', principal_minor=p, rate_bps=rate, start_on=iso(start), matures_on=iso(mat), last4=last4(ref))
    return case('renewed', 'fd_renewed_principal_only', 'IN', b.frm(), 'FD renewal - principal only', received(recv_d), ['principal_only', 'interest_credit'],
                doc.render(html=chance(0.3)), e)


def fd_renewed_sms():
    b = bank('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    start, mat, tlabel, days = fd_dates('IN', recv_d, (0, 0))
    p = fd_principal('INR')
    rate = fd_rate('IN')
    ref = fd_ref(b)
    l4 = last4(ref)
    txt = f'Your FD XX{l4} has been renewed for Rs.{num(p, "ind", True)} @{rate / 100:.2f}% till {dfmt(mat, 9)}. -{b.short}'
    e = dep_expect('renewed', b, currency='INR', principal_minor=p, rate_bps=rate, matures_on=iso(mat), last4=l4)
    return case('renewed', 'fd_renewed_sms', 'IN', f'VM-{b.sms}', '', received(recv_d), ['sms_style', 'auto_renewed'], txt + '\n', e)


def fd_matured_email():
    country = pick(['IN', 'IN', 'AE'])
    b = bank(country)
    name = person(country)
    cur = 'INR' if country == 'IN' else 'AED'
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    mat = recv_d - timedelta(days=R.randint(0, 1))
    days, tlabel = tenure_pick(country)
    start = mat - timedelta(days=days)
    p = fd_principal(cur)
    rate = fd_rate(country)
    interest = fd_interest(p, rate, days)
    tds = round(interest * 0.10) if country == 'IN' and chance(0.4) else 0
    ref = fd_ref(b)
    show_start = chance(0.5)
    doc = Doc().p(greet(name, country, bank=True))
    doc.p(pick(['Your Fixed Deposit has matured and the proceeds have been credited to your account.',
                f'We wish to inform you that your term deposit matured on {dfmt(mat)}. The maturity proceeds have been credited to your linked account.',
                'Your deposit has completed its tenure. Please find the maturity details below.']))
    rows = [('Deposit No.', show_ref(ref)), ('Principal', money(p, cur)), ('Interest rate' if not b.islamic else 'Profit rate', f'{rate / 100:.2f}% p.a.')]
    if show_start:
        rows.append(('Date of deposit', dfmt(start)))
    rows.append(('Maturity date', dfmt(mat)))
    rows.append(('Interest earned' if not b.islamic else 'Profit earned', money(interest, cur)))
    if tds:
        rows.append(('TDS deducted', money(tds, cur)))
        rows.append(('Maturity amount', money(p + interest, cur)))
        rows.append(('Net amount credited', money(p + interest - tds, cur)))
    else:
        rows.append((pick(['Maturity amount', 'Maturity proceeds', 'Amount credited']), money(p + interest, cur)))
    rows.append(('Credited to', f'Account XXXX{digits(4)}'))
    doc.kv(rows)
    doc.p(pick(['Reinvest now and earn up to 7.75% p.a. on our special tenure.' if country == 'IN' else 'Book a new deposit in a few taps on the mobile app.', '']))
    doc.p(footer(country, 'bank', b.dom))
    e = dep_expect('matured', b, currency=cur, principal_minor=p, rate_bps=rate, start_on=iso(start) if show_start else None, matures_on=iso(mat),
                   maturity_amount_minor=p + interest, last4=last4(ref))
    return case('matured', 'fd_matured_email', country, b.frm(), pick(['Fixed Deposit matured', 'Maturity proceeds credited', 'Your deposit has matured']),
                received(recv_d), ['maturity_word', country.lower()] + (['net_vs_gross', 'tds'] if tds else []) + (['islamic'] if b.islamic else []),
                doc.render(html=chance(0.4)), e)


def fd_matured_sms():
    b = bank('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    mat = recv_d
    p = fd_principal('INR')
    rate = fd_rate('IN')
    amt = p + fd_interest(p, rate, 365)
    ref = fd_ref(b)
    l4 = last4(ref)
    txt = pick([
        f'Your FD A/c XX{l4} has matured on {dfmt(mat, 9)}. Maturity amount Rs.{num(amt, "ind", True)} credited to your SB a/c XX{digits(4)}. -{b.short}',
        f'Dear Customer, FD no. ...{l4} matured. Rs {num(amt, "ind", True)} (maturity proceeds) credited to a/c ...{digits(4)} on {dfmt(mat, 0)}. {b.short}',
    ])
    e = dep_expect('matured', b, currency='INR', matures_on=iso(mat), maturity_amount_minor=amt, last4=l4)
    return case('matured', 'fd_matured_sms', 'IN', f'JD-{b.sms}', '', received(recv_d), ['sms_style', 'proceeds_only'], txt + '\n', e)


def fd_matured_islamic():
    b = bank('AE', islamic=True)
    name = person('AE')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    mat = recv_d - timedelta(days=1)
    days = pick([92, 182, 365])
    p = fd_principal('AED')
    profit = round(p * fd_rate('AE') / 10000 * days / 365)
    ref = fd_ref(b)
    body = (f'Dear {name},\n\nYour investment deposit {show_ref(ref)} matured on {dfmt(mat, 1)}.\n\n'
            f'Investment amount: AED {num(p, "west", True)}\nActual profit distributed: AED {num(profit, "west", True)}\n'
            f'Total credited: AED {num(p + profit, "west", True)}\n\nThe amount has been credited to your account ending {digits(4)}.\n\n{b.short}\n')
    e = dep_expect('matured', b, currency='AED', principal_minor=p, matures_on=iso(mat), maturity_amount_minor=p + profit, last4=last4(ref))
    return case('matured', 'fd_matured_islamic', 'AE', b.frm(), 'Investment deposit matured', received(recv_d), ['islamic', 'uae'], body, e)


def fd_unclaimed():
    b = bank('IN', ('psu', 'private'))
    name = person('IN')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    mat = recv_d - timedelta(days=R.randint(60, 400))
    p = fd_principal('INR')
    ref = fd_ref(b)
    body = (f'{greet(name, "IN", bank=True)}\n\nOur records show that your term deposit {show_ref(ref)} of {money(p, "INR")} matured on {dfmt(mat)} '
            f'and has not been claimed or renewed. Matured deposits earn only savings bank interest after maturity.\n\nPlease visit your branch or use NetBanking to renew or close the deposit.\n\n'
            f'{footer("IN", "bank", b.dom)}\n')
    e = dep_expect('matured', b, currency='INR', principal_minor=p, matures_on=iso(mat), last4=last4(ref))
    return case('matured', 'fd_unclaimed', 'IN', b.frm(), 'Matured deposit - action required', received(recv_d), ['unclaimed', 'maturity_word'], body, e)


def fd_closed_premature():
    country = pick(['IN', 'IN', 'AE'])
    b = bank(country)
    name = person(country)
    cur = 'INR' if country == 'IN' else 'AED'
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    closed = recv_d
    days, tlabel = tenure_pick(country)
    days = max(days, 365)
    start = closed - timedelta(days=R.randint(60, days - 10))
    mat = start + timedelta(days=days)
    p = fd_principal(cur)
    rate = fd_rate(country)
    two = chance(0.6)
    applied = rate - 100
    held = (closed - start).days
    interest = round(p * applied / 10000 * held / 365)
    ref = fd_ref(b)
    doc = Doc().p(greet(name, country, bank=True))
    doc.p(pick(['As requested, your Fixed Deposit has been closed before maturity. The proceeds have been credited to your account.',
                'Your premature withdrawal request has been processed.', 'Your deposit has been broken as requested.']))
    rows = [('Deposit No.', show_ref(ref)), ('Principal', money(p, cur)), ('Date of deposit', dfmt(start)), ('Original maturity date', dfmt(mat)),
            ('Date of closure', dfmt(closed))]
    if two:
        rows += [('Contracted rate', f'{rate / 100:.2f}%'), ('Applicable rate (after 1% penalty)', f'{applied / 100:.2f}%')]
    else:
        rows += [('Interest rate', f'{rate / 100:.2f}% p.a.'), ('Premature penalty', money(round(p * 0.005), cur))]
    rows.append(('Interest paid', money(interest, cur)))
    rows.append(('Amount credited', money(p + interest - (0 if two else round(p * 0.005)), cur)))
    doc.kv(rows)
    doc.p(footer(country, 'bank', b.dom))
    e = dep_expect('closed', b, currency=cur, principal_minor=p, rate_bps=None if two else rate, start_on=iso(start), matures_on=iso(mat), last4=last4(ref))
    return case('closed', 'fd_closed_premature', country, b.frm(), pick(['Premature closure of Fixed Deposit', 'FD closed successfully', 'Deposit closure advice']),
                received(recv_d), ['premature', 'penalty'] + (['two_rates'] if two else ['one_rate']), doc.render(html=chance(0.4)), e)


def fd_closed_sms():
    country = pick(['IN', 'AE'])
    b = bank(country)
    cur = 'INR' if country == 'IN' else 'AED'
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    p = fd_principal(cur)
    ref = fd_ref(b)
    l4 = last4(ref)
    amt = p + round(p * R.uniform(0.002, 0.03) / 100) * 100
    if country == 'IN':
        txt = f'Your FD XX{l4} of Rs.{num(p, "ind", True)} has been closed prematurely on {dfmt(recv_d, 9)}. Rs.{num(amt, "ind", True)} credited to a/c XX{digits(4)}. -{b.short}'
    else:
        txt = f'Your fixed deposit ending {l4} (principal AED {num(p, "west", True)}) has been closed on {dfmt(recv_d, 1)}. AED {num(amt, "west", True)} credited to your account. {b.short}'
    e = dep_expect('closed', b, currency=cur, principal_minor=p, last4=l4)
    return case('closed', 'fd_closed_sms', country, f'VM-{b.sms}' if country == 'IN' else re.sub(r'[^A-Za-z]', '', b.short)[:11], '',
                received(recv_d), ['sms_style', 'premature'], txt + '\n', e)


def fd_closed_ae_broken():
    b = bank('AE')
    name = person('AE')
    recv_d = rdate(D(2026, 11, 2), D(2026, 12, 22))
    p = fd_principal('AED')
    start = recv_d - timedelta(days=R.randint(30, 200))
    mat = add_months(start, 12)
    ref = fd_ref(b)
    word = 'profit' if b.islamic else 'interest'
    body = (f'Dear {name},\n\nWe confirm the early withdrawal of your deposit {show_ref(ref)}.\n'
            f'Deposit amount: AED {num(p, "west", True)}\nPlaced on: {dfmt(start, 4)}\nScheduled maturity: {dfmt(mat, 4)}\nWithdrawn on: {dfmt(recv_d, 4)}\n'
            f'As the deposit was withdrawn before maturity, {"no profit is payable" if b.islamic else "interest has been paid at the reduced early withdrawal rate"}.\n\n{b.short}\n')
    e = dep_expect('closed', b, currency='AED', principal_minor=p, start_on=iso(start), matures_on=iso(mat), last4=last4(ref))
    return case('closed', 'fd_closed_ae_broken', 'AE', b.frm(), 'Early withdrawal of deposit', received(recv_d), ['premature', 'uae'] + (['islamic'] if b.islamic else []), body, e)


# ---------------------------------------------------------------- negatives

def neg(source, template, country, frm, subject, body, tags):
    return case(source, template, country, frm, subject, received(), tags, body, None)


def n_bank_insurance_promo():
    b = bank('IN', 'private')
    ins = insurer('IN', 'life_term')
    name = person('IN')
    body = (f'{greet(name, "IN")}\n\nSecure your family\'s future with {ins.short} {plan("life_term", ins)}.\n\n'
            f'* Life cover of Rs. 1 Crore at just Rs. {R.randint(400, 900)}/month*\n* Claim settlement ratio 99.{R.randint(1, 7)}%\n* Tax benefits u/s 80C\n\n'
            f'Buy now in 5 minutes through {b.short} NetBanking.\n\n*Premium for a 30 year old non-smoker male, 30 year term. {b.short} is a corporate agent of {ins.name}. '
            f'Insurance is the subject matter of solicitation.\n\n{footer("IN", "bank", b.dom)}\n')
    return neg('neg_bank_crosssell', 'n_bank_insurance_promo', 'IN', b.frm('offers'), pick(['Protect your family for less than a cup of coffee a day',
               f'{first(name)}, get Rs 1 Cr life cover']), body, ['marketing', 'bank', 'not_held'])


def n_loan_offer():
    country = pick(['IN', 'AE'])
    b = bank(country)
    cur = 'INR' if country == 'IN' else 'AED'
    amt = (R.randint(2, 40) * 100000 if cur == 'INR' else R.randint(5, 50) * 10000) * 100
    body = (f'{greet(person(country), country)}\n\nYou are pre-approved for a Personal Loan of up to {money(amt, cur)} at {R.randint(9, 15)}.{R.randint(0, 9)}% p.a.\n'
            f'Tenure up to 60 months. Instant disbursal. Free credit life insurance for the loan tenure.\n\nOffer valid till {dfmt(rdate(D(2027, 1, 5), D(2027, 2, 28)))}.\n\n'
            f'{footer(country, "bank", b.dom)}\n')
    return neg('neg_loan_offer', 'n_loan_offer', country, b.frm('offers'), 'Your pre-approved loan offer', body, ['loan', 'marketing'])


def n_expense_tool():
    country = pick(['IN', 'AE'])
    tool, dom = pick([('Expensify', 'expensify.com'), ('Zoho Expense', 'zoho.com'), ('SAP Concur', 'concur.com'), ('Pluto', 'plutocard.io')])
    cur = 'INR' if country == 'IN' else 'AED'
    ins = insurer(country, 'travel')
    amt = premium_for('travel', cur)
    body = (f'Your expense report "{pick(["Business trip - Riyadh", "Client visit Bengaluru", "Q4 travel"])}" was approved by {person(country)}.\n\n'
            + render_table(['Date', 'Merchant', 'Category', 'Amount'],
                           [[dfmt(rdate(D(2026, 11, 1), D(2026, 12, 10)), 7), ins.short, 'Travel insurance', money(amt, cur)],
                            [dfmt(rdate(D(2026, 11, 1), D(2026, 12, 10)), 7), pick(['Emirates', 'IndiGo', 'Air India']), 'Airfare', money(R.randint(800, 4000) * 100, cur)],
                            [dfmt(rdate(D(2026, 11, 1), D(2026, 12, 10)), 7), 'Careem', 'Local transport', money(R.randint(30, 200) * 100, cur)]])
            + f'\n\nReimbursement will be processed in the next payroll cycle.\n\n{tool}\n')
    return neg('neg_expense_claim', 'n_expense_tool', country, f'{tool} <notifications@{dom}>', 'Expense report approved', body, ['work', 'mentions_insurance'])


def n_insurer_otp():
    country = pick(['IN', 'AE'])
    ins = insurer(country)
    cur = cur_of(ins)
    otp = digits(6)
    body = pick([
        f'{otp} is your OTP to complete the payment of {money(premium_for(pick(ins.kinds), cur), cur)} for policy renewal on {ins.short}. Valid for 10 minutes. Do not share it with anyone.',
        f'Dear Customer, {otp} is the One Time Password to log in to your {ins.short} account. Never share your OTP.',
        f'Use OTP {otp} to verify your mobile number for your {ins.short} policy servicing request. -{ins.short}',
    ])
    return neg('neg_otp', 'n_insurer_otp', country, ins.frm(), pick(['', 'Your OTP', 'One Time Password']), body + '\n', ['otp', 'insurer_name'])


def n_auto_reply():
    country = pick(['IN', 'AE'])
    ins = insurer(country)
    body = (f'Dear Customer,\n\nThank you for writing to {ins.short}. Your service request number is SR{digits(9)}. Our team will respond within 2 working days.\n\n'
            f'For faster service, you can also check your policy status, download policy documents and file claims on our app.\n\nThis is an automated acknowledgement. Please do not reply.\n')
    return neg('neg_auto_reply', 'n_auto_reply', country, ins.frm('care'), f'Re: {pick(["Policy query", "Change of address", "Request for policy copy", "Renewal premium query"])} [SR{digits(6)}]',
               body, ['auto_ack', 'auto_reply', 'insurer'])


def n_out_of_office():
    country = pick(['IN', 'AE'])
    ins = insurer(country)
    n = person(country)
    body = (f'Thank you for your email. I am out of the office until {dfmt(rdate(D(2026, 12, 26), D(2027, 1, 6)), 3)} with limited access to email.\n'
            f'For urgent renewal or claim matters please contact {person(country)} at the branch.\n\nRegards,\n{n}\nRelationship Manager | {ins.short}\n')
    return neg('neg_out_of_office', 'n_out_of_office', country, f'{n} <{first(n).lower()}@{ins.dom}>', 'Automatic reply: Policy renewal', body, ['out_of_office'])


def n_mf_sip():
    amc = pick(['HDFC Mutual Fund', 'ICICI Prudential Mutual Fund', 'SBI Mutual Fund', 'Axis Mutual Fund', 'Parag Parikh Mutual Fund', 'Nippon India Mutual Fund'])
    sch = pick(['Flexi Cap Fund - Direct Growth', 'Corporate Bond Fund - Direct Plan', 'Nifty 50 Index Fund', 'Balanced Advantage Fund', 'Gilt Fund - Direct Growth'])
    amt = pick([2000, 5000, 10000, 15000, 25000]) * 100
    body = (f'Dear Investor,\n\nYour SIP instalment of Rs. {num(amt, "ind", True)} in {amc.replace(" Mutual Fund", "")} {sch} has been processed.\n\n'
            + render_kv([('Folio No', digits(10) + '/' + digits(2)), ('NAV date', dfmt(rdate(D(2026, 11, 2), D(2026, 12, 20)))), ('NAV', f'{R.randint(10, 400)}.{digits(4)}'),
                         ('Units allotted', f'{R.randint(1, 900)}.{digits(3)}'), ('Next SIP date', dfmt(rdate(D(2027, 1, 2), D(2027, 1, 28))))])
            + f'\n\nMutual fund investments are subject to market risks, read all scheme related documents carefully.\n\n{amc}\n')
    return neg('neg_mf_sip', 'n_mf_sip', 'IN', f'{amc} <service@{pick(["camsonline.com", "kfintech.com"])}>', 'SIP instalment processed', body, ['mf'])


def n_card_statement():
    country = pick(['IN', 'AE'])
    b = bank(country, ('private',)) if country == 'IN' else bank('AE', islamic=False)
    cur = 'INR' if country == 'IN' else 'AED'
    ins = insurer(country)
    rows = [[dfmt(rdate(D(2026, 11, 1), D(2026, 11, 30)), 7), pick(['AMAZON', 'CARREFOUR', 'SWIGGY', 'NOON.COM', 'ADNOC']), money(R.randint(50, 4000) * 100, cur)],
            [dfmt(rdate(D(2026, 11, 1), D(2026, 11, 30)), 7), f'{ins.short.upper()} {pick(["MUMBAI", "DUBAI", "ONLINE"])}', money(premium_for(pick(ins.kinds), cur), cur)],
            [dfmt(rdate(D(2026, 11, 1), D(2026, 11, 30)), 7), 'CARD PROTECTION PLAN PREMIUM', money(R.randint(10, 60) * 100 + 99, cur)]]
    body = (f'Dear Cardholder,\n\nYour credit card statement for card ending {digits(4)} is ready.\n\n'
            + render_kv([('Statement date', dfmt(D(2026, 12, R.randint(1, 15)))), ('Total amount due', money(R.randint(2000, 60000) * 100, cur)),
                         ('Minimum amount due', money(R.randint(100, 3000) * 100, cur)), ('Payment due date', dfmt(D(2027, 1, R.randint(1, 20))))])
            + '\n\nTransactions\n' + render_table(['Date', 'Description', 'Amount'], rows) + f'\n\n{footer(country, "bank", b.dom)}\n')
    return neg('neg_card_statement', 'n_card_statement', country, b.frm('estatement'), 'Your credit card statement', body, ['card_only', 'statement', 'mentions_insurance'])


def n_car_service():
    country = pick(['AE', 'IN'])
    dealer = pick(['Al Futtaim Toyota', 'Arabian Automobiles', 'AGMC BMW', 'Galadari Motors']) if country == 'AE' else pick(['Kalyani Hyundai', 'Popular Maruti', 'Sundaram Motors'])
    cur = 'AED' if country == 'AE' else 'INR'
    body = (f'{greet(person(country), country)}\n\nYour {pick(VEHICLES_AE if country == "AE" else VEHICLES_IN)} is due for its {pick(["20,000 km", "annual", "40,000 km"])} service.\n'
            f'Book now and get 15% off labour. While you are here, renew your motor insurance with us from {money(R.randint(900, 2500) * 100, cur)} and get free pick-up and drop.\n\n'
            f'Your vehicle registration expires on {dfmt(rdate(D(2027, 1, 5), D(2027, 3, 30)))}. Valid insurance is required for renewal.\n\n{dealer} Service Team\n')
    return neg('neg_car_service', 'n_car_service', country, f'{dealer} <service@{re.sub(r"[^a-z]", "", dealer.lower())}.com>', 'Your service is due', body, ['mentions_insurance', 'marketing'])


def n_travel_booking():
    country = pick(['AE', 'IN'])
    air = pick([('Emirates', 'emirates.com'), ('flydubai', 'flydubai.com'), ('IndiGo', 'goindigo.in'), ('Air India Express', 'airindiaexpress.com'), ('MakeMyTrip', 'makemytrip.com')])
    cur = 'AED' if country == 'AE' else 'INR'
    d = rdate(D(2026, 12, 28), D(2027, 2, 20))
    body = (f'Booking confirmed!\n\nBooking reference: {"".join(R.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(6))}\nPassenger: {person(country)}\n'
            f'Flight: {pick(["EK 500", "FZ 431", "6E 1452", "IX 248"])} on {dfmt(d)}\nTotal paid: {money(R.randint(400, 4000) * 100, cur)}\n\n'
            f'Travel insurance: Not added. Protect your trip against cancellation and medical emergencies from just {money(R.randint(20, 90) * 100, cur)} - add it in Manage Booking.\n\n{air[0]}\n')
    return neg('neg_travel_booking', 'n_travel_booking', country, f'{air[0]} <bookings@{air[1]}>', 'Your booking is confirmed', body, ['travel', 'mentions_insurance'])


def n_insurance_newsletter():
    country = pick(['IN', 'AE'])
    src, dom = pick(BROKERS[country] + ([('Ditto Insurance', 'joinditto.in'), ('Beshak', 'beshak.org')] if country == 'IN' else [('The National Money', 'thenationalnews.com')]))
    body = (f'This week in insurance\n\n1. Health insurance renewal: 7 things to check before you pay the premium\n'
            f'2. Why your sum insured of {"Rs 5 lakh" if country == "IN" else "AED 150,000"} may not be enough in {2027}\n'
            f'3. Claim rejected? Here is how to appeal to the {"Insurance Ombudsman" if country == "IN" else "Central Bank of the UAE"}\n'
            f'4. Term plan vs endowment: which one gives you more cover per {"rupee" if country == "IN" else "dirham"}?\n\n'
            f'Read more on our blog. You are receiving this because you subscribed to our newsletter. Unsubscribe.\n')
    return neg('neg_newsletter', 'n_insurance_newsletter', country, f'{src} <newsletter@{dom}>', pick(['Your weekly insurance digest', 'Insurance explained: December edition']),
               body, ['newsletter'])


def n_motor_quote():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'motor')
    cur = cur_of(ins)
    body = (f'{greet(person(country), country)}\n\nThank you for requesting a motor insurance quote. Here are your quotes for {pick(VEHICLES_AE if country == "AE" else VEHICLES_IN)}:\n\n'
            + render_table(['Insurer', 'Cover', 'Premium'], [[insurer(country, 'motor').short, 'Comprehensive', money(premium_for('motor', cur), cur)],
                                                           [insurer(country, 'motor').short, 'Third party', money(premium_for('motor', cur) // 3, cur)]])
            + '\n\nQuote valid for 7 days. Buy online to get your policy instantly.\n')
    src, dom = pick(BROKERS[country])
    return neg('neg_quote_ready', 'n_motor_quote', country, f'{src} <quotes@{dom}>', 'Your motor insurance quotes are ready', body, ['quote', 'not_held'])


def n_rta_registration():
    body = (f'Dear Customer,\n\nYour vehicle registration ({ae_plate()}) will expire on {dfmt(rdate(D(2027, 1, 5), D(2027, 3, 1)))}. Please renew your registration through the RTA app.\n'
            f'Requirements: valid vehicle insurance, passed technical inspection, no outstanding fines.\n\nRoads and Transport Authority\n')
    return neg('neg_rta_renewal', 'n_rta_registration', 'AE', 'RTA <no-reply@rta.ae>', 'Vehicle registration renewal reminder', body, ['renewal_word', 'mentions_insurance'])


def n_kyc_update():
    country = pick(['IN', 'AE'])
    ins = insurer(country)
    body = (f'{greet(person(country), country)}\n\nAs per regulatory guidelines, please update your KYC details (PAN, address proof, bank account) linked to your policies '
            f'to avoid delays in policy servicing and claim payouts. Update now on our portal.\n\n{footer(country, "ins", ins.dom)}\n')
    return neg('neg_kyc_update', 'n_kyc_update', country, ins.frm(), 'Update your KYC', body, ['kyc', 'insurer'])


def n_webinar():
    country = pick(['IN', 'AE'])
    ins = insurer(country)
    body = (f'Join our free webinar: "Planning for retirement with life insurance" on {dfmt(rdate(D(2027, 1, 5), D(2027, 1, 30)), 3)} at 7 PM.\n'
            f'Speakers: {person(country)} (CFP) and {person(country)}.\nRegister now - limited seats.\n\n{ins.short}\n')
    return neg('neg_webinar', 'n_webinar', country, ins.frm('events'), 'You are invited: free webinar', body, ['marketing'])


def n_payslip():
    country = pick(['IN', 'AE'])
    emp = pick(EMPLOYERS)
    cur = 'INR' if country == 'IN' else 'AED'
    body = (f'Payslip for {pick(["November", "December"])} 2026\n\n'
            + render_table(['Earnings', 'Amount', 'Deductions', 'Amount'],
                           [['Basic', num(R.randint(30000, 150000) * 100, 'west', True), 'Provident Fund' if country == 'IN' else 'Pension', num(R.randint(1800, 9000) * 100, 'west', True)],
                            ['HRA', num(R.randint(10000, 60000) * 100, 'west', True), 'Group medical insurance (dependants)', num(R.randint(500, 3000) * 100, 'west', True)],
                            ['Special allowance', num(R.randint(5000, 40000) * 100, 'west', True), 'Professional tax' if country == 'IN' else 'Other', num(20000, 'west', True)]])
            + f'\n\nNet pay credited to your account. This is a system generated payslip.\n{emp}\n')
    return neg('neg_payslip', 'n_payslip', country, f'Payroll <payroll@{emp.split()[0].lower()}.com>', 'Your payslip is ready', body, ['work', 'deductions'])


def n_open_enrolment():
    country = pick(['IN', 'AE'])
    emp = pick(EMPLOYERS)
    body = (f'Hi team,\n\nOpen enrolment for the {2027} group medical insurance closes on {dfmt(D(2026, 12, R.randint(26, 31)))}. Add or remove dependants and choose top-up '
            f'cover in the benefits portal. Changes are not possible after the window closes except for life events.\n\nPeople Team, {emp}\n')
    return neg('neg_open_enrolment', 'n_open_enrolment', country, f'People Team <people@{emp.split()[0].lower()}.com>', 'Action needed: medical insurance open enrolment',
               body, ['work', 'employer'])


def n_health_checkup():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'health')
    body = (f'{greet(person(country), country)}\n\nAs a valued policyholder you are eligible for a free annual health check-up. Book at any of our partner diagnostic centres '
            f'before {dfmt(rdate(D(2027, 1, 15), D(2027, 3, 31)))}. Earn wellness points on every step you take!\n\n{ins.short} Wellness\n')
    return neg('neg_wellness', 'n_health_checkup', country, ins.frm('wellness'), 'Your free health check-up is waiting', body, ['wellness', 'insurer'])


def n_claim_survey():
    country = pick(['IN', 'AE'])
    ins = insurer(country)
    body = (f'Dear Customer,\n\nWe recently processed your request. How likely are you to recommend {ins.short} to a friend? Rate us from 0 to 10.\n\n'
            f'Your feedback helps us serve you better.\n')
    return neg('neg_claim_survey', 'n_claim_survey', country, ins.frm('feedback'), 'How did we do?', body, ['survey'])


def n_warranty():
    country = pick(['AE', 'IN'])
    shop = pick(['Sharaf DG', 'Jumbo Electronics', 'Croma', 'Reliance Digital', 'Emax'])
    cur = 'AED' if country == 'AE' else 'INR'
    body = (f'Thank you for your purchase!\n\nProduct: {pick(["Samsung 65 inch QLED TV", "iPhone 17 Pro", "LG Washing Machine 9kg", "MacBook Air 15"])}\n'
            f'Extended warranty + accidental damage protection: {money(R.randint(150, 900) * 100, cur)} for 2 years\nInvoice no: {digits(10)}\n\n'
            f'The protection plan is underwritten by a licensed insurer; terms apply.\n{shop}\n')
    return neg('neg_warranty', 'n_warranty', country, f'{shop} <orders@{re.sub(r"[^a-z]", "", shop.lower())}.com>', 'Your order invoice', body, ['warranty', 'mentions_insurance'])


def n_regulator():
    body = ('Dear Policyholder,\n\nThe Insurance Regulatory and Development Authority of India (IRDAI) never calls to sell policies or announce bonuses. '
            'Do not share your policy details or OTP with unknown callers. Report suspicious calls to the insurer or the police.\n\nIssued in public interest.\n')
    ins = insurer('IN')
    return neg('neg_regulator', 'n_regulator', 'IN', ins.frm(), 'Beware of fraudulent calls', body, ['regulator'])


def n_proposal_pending():
    country = pick(['IN', 'AE'])
    ins = insurer(country, pick(['life_term', 'health']))
    body = (f'{greet(person(country), country)}\n\nYour proposal no. {digits(10)} is pending. Please complete your medical examination at the scheduled diagnostic centre and '
            f'upload your income proof so we can complete underwriting. Your policy will be issued once the requirements are met.\n\n{ins.short}\n')
    return neg('neg_proposal_pending', 'n_proposal_pending', country, ins.frm(), 'Pending requirements for your proposal', body, ['proposal'])


def n_rental_cdw():
    body = (f'Your rental agreement RA{digits(8)}\n\nVehicle: {pick(VEHICLES_AE)}\nPick-up: {dfmt(rdate(D(2026, 12, 5), D(2026, 12, 20)))}\n'
            f'Collision damage waiver (CDW): AED {R.randint(30, 80)}.00/day\nSecurity deposit (card hold): AED {pick([1000, 1500, 2000])}.00\n\nThank you for renting with {pick(["Hertz", "Budget", "Sixt", "Ekar"])}.\n')
    return neg('neg_rental_cdw', 'n_rental_cdw', 'AE', 'Car Rentals <reservations@carrental-example.ae>', 'Your rental agreement', body, ['mentions_insurance'])


def n_membership_renewal():
    country = pick(['AE', 'IN'])
    gym = pick(['Fitness First', 'GymNation', 'Cult.fit', 'Gold\'s Gym'])
    cur = 'AED' if country == 'AE' else 'INR'
    body = (f'Hi {first(person(country))},\n\nYour {gym} membership renews on {dfmt(rdate(D(2027, 1, 2), D(2027, 1, 30)))}. Renewal amount: {money(R.randint(150, 3000) * 100, cur)}.\n'
            f'Your card on file will be charged automatically.\n\n{gym}\n')
    return neg('neg_membership_renewal', 'n_membership_renewal', country, f'{gym} <members@{re.sub(r"[^a-z]", "", gym.lower())}.com>', 'Your membership renews soon', body, ['renewal_word'])


def n_ulip_fund_update():
    ins = insurer('IN', 'life_savings')
    body = (f'Dear Policyholder,\n\nFund performance update for November 2026:\nEquity Growth Fund: +{R.randint(1, 4)}.{digits(1)}%\nBond Fund: +0.{digits(2)}%\nBalanced Fund: +1.{digits(1)}%\n\n'
            f'Past performance is not indicative of future returns. Switch funds online for free (4 switches a year).\n\n{ins.short}\n')
    return neg('neg_fund_update', 'n_ulip_fund_update', 'IN', ins.frm('funds'), 'Monthly fund factsheet', body, ['newsletter', 'insurer'])


def n_insurer_privacy():
    country = pick(['IN', 'AE'])
    ins = insurer(country)
    body = f'Dear Customer,\n\nWe have updated our privacy policy effective {dfmt(D(2027, 1, 1))}. No action is needed. Read the updated policy on our website.\n\n{ins.name}\n'
    return neg('neg_privacy_policy', 'n_insurer_privacy', country, ins.frm(), 'Update to our privacy policy', body, ['policy_word'])


def n_domain_renewal():
    body = (f'Your domain {pick(["surya-portfolio", "mehtafamily", "kitchenstories"])}.{pick(["com", "in", "ae"])} expires on {dfmt(rdate(D(2027, 1, 5), D(2027, 2, 28)))}.\n'
            f'Renew now for USD 14.99/year to keep your website and email running. Auto-renew is OFF.\n\nNamecheap\n')
    return neg('neg_domain_renewal', 'n_domain_renewal', 'AE', 'Namecheap <support@namecheap.com>', 'Domain expiring soon', body, ['renewal_word'])


def n_subscription_premium():
    country = pick(['AE', 'IN'])
    svc = pick(['YouTube Premium', 'Spotify Premium', 'LinkedIn Premium', 'Shahid VIP'])
    cur = 'AED' if country == 'AE' else 'INR'
    body = f'Your {svc} subscription has been renewed. Amount charged: {money(R.randint(20, 300) * 100, cur)}. Next billing date: {dfmt(rdate(D(2027, 1, 5), D(2027, 1, 30)))}.\n'
    return neg('neg_subscription_premium', 'n_subscription_premium', country, f'{svc} <no-reply@{svc.split()[0].lower()}.com>', 'Your Premium membership receipt', body, ['subscription', 'premium_word'])


def n_hr_reminder_tax_proof():
    emp = pick(EMPLOYERS)
    body = ('Reminder: submit investment proofs (LIC premium receipts, health insurance premium receipts under 80D, ELSS, PPF) on the payroll portal by '
            f'{dfmt(D(2027, 1, R.randint(10, 25)))} to avoid excess TDS.\n\nPayroll Team, {emp}\n')
    return neg('neg_tax_proof', 'n_hr_reminder_tax_proof', 'IN', f'Payroll <payroll@{emp.split()[0].lower()}.com>', 'Submit your tax saving proofs', body, ['tax', 'work'])


def n_policy_loan_offer():
    ins = insurer('IN', 'life_savings')
    body = (f'{greet(person("IN"), "IN")}\n\nNeed funds? You are eligible for a loan of up to 90% of the surrender value of your policy {mask(ins.policy_no(), 4)} at {R.randint(9, 11)}% p.a. '
            f'No credit checks. Apply online in minutes.\n\n{ins.short}\n')
    return neg('neg_policy_loan_offer', 'n_policy_loan_offer', 'IN', ins.frm('offers'), 'Instant loan against your policy', body, ['loan', 'insurer'])


def n_bonus_declaration():
    ins = insurer('IN', 'life_savings')
    body = (f'Dear Policyholder,\n\nWe are pleased to announce a reversionary bonus of Rs. {R.randint(40, 60)} per Rs. 1,000 sum assured for the financial year 2025-26 on our participating plans. '
            f'The bonus will be added to your policy.\n\n{ins.short}\n')
    return neg('neg_bonus_declaration', 'n_bonus_declaration', 'IN', ins.frm(), 'Bonus declaration 2025-26', body, ['insurer'])


def n_abandoned_purchase():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'health')
    cur = cur_of(ins)
    body = (f'Hi {first(person(country))},\n\nYou were just one step away! Complete your purchase of {plan("health", ins)} for {money(premium_for("health", cur), cur)} '
            f'and get covered today. Your quote is saved for 48 hours.\n\nTeam {ins.short}\n')
    return neg('neg_abandoned_purchase', 'n_abandoned_purchase', country, ins.frm('sales'), 'You left something behind', body, ['quote', 'not_held'])


def n_nominee_update():
    country = pick(['IN', 'AE'])
    ins = insurer(country, pick(['life_term', 'life_savings']))
    body = f'Dear Customer,\n\nThe nominee for your policy {mask(ins.policy_no(), 4)} has been updated as requested. New nominee: {person(country)}.\n\n{ins.short}\n'
    return neg('neg_nominee_update', 'n_nominee_update', country, ins.frm(), 'Nominee updated', body, ['servicing'])


def n_hospital_appointment():
    country = pick(['IN', 'AE'])
    hosp = pick(HOSPITALS_IN if country == 'IN' else HOSPITALS_AE)
    body = (f'Your appointment with Dr. {person(country)} ({pick(["Orthopaedics", "Cardiology", "Dermatology"])}) is confirmed for {dfmt(rdate(D(2026, 12, 26), D(2027, 1, 20)))} at 10:30.\n'
            f'Please bring your insurance card and Emirates ID / ID proof for direct billing.\n\n{hosp}\n')
    return neg('neg_hospital_appointment', 'n_hospital_appointment', country, f'{hosp} <appointments@hospital-example.com>', 'Appointment confirmed', body, ['mentions_insurance'])


def n_job_alert():
    body = (f'New jobs for you: Claims Executive - Motor ({pick(["Dubai", "Pune", "Gurugram"])}), Underwriter - Health, Renewals Associate.\n'
            'Apply now on LinkedIn.\n')
    return neg('neg_job_alert', 'n_job_alert', pick(['IN', 'AE']), 'LinkedIn Job Alerts <jobalerts-noreply@linkedin.com>', 'Insurance jobs near you', body, ['job'])


def n_spam():
    body = ('CONGRATULATIONS!!! Your policy bonus of Rs 4,85,000 is approved. To release the amount pay processing fee Rs 12,500 to the officer. '
            'Call now. Offer closes today.\n')
    return neg('neg_spam', 'n_spam', 'IN', 'Policy Bonus Dept <bonus.release2026@gmail.com>', 'Your policy bonus is approved', body, ['spam'])


def n_cashback_claim():
    country = pick(['AE', 'IN'])
    body = (f'Your cashback claim #{digits(7)} for {money(R.randint(20, 500) * 100, "AED" if country == "AE" else "INR")} has been approved and will be credited within 7 days.\n'
            f'Thank you for shopping with us.\n')
    return neg('neg_cashback_claim', 'n_cashback_claim', country, 'Rewards <rewards@shopback-example.com>', 'Claim approved', body, ['claim_word'])


def n_how_to_claim():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'health')
    body = (f'Dear Customer,\n\nKnow how to make a claim:\n1. Cashless: show your e-card at a network hospital.\n2. Reimbursement: submit bills within 30 days of discharge.\n'
            f'3. Track your claim on the {ins.short} app.\n\nKeep your policy number handy when you call us.\n')
    return neg('neg_how_to_claim', 'n_how_to_claim', country, ins.frm(), 'How to make a claim in 3 easy steps', body, ['claim_word', 'insurer'])


def n_premium_estimate():
    country = pick(['IN', 'AE'])
    ins = insurer(country, 'health')
    cur = cur_of(ins)
    body = (f'Dear Customer,\n\nPlanning ahead? Based on your current plan and age band, your premium next year may be around {money(premium_for("health", cur), cur)}. '
            f'This is only an estimate; the actual renewal premium will be shared 30 days before your renewal date.\n\n{ins.short}\n')
    return neg('neg_premium_estimate', 'n_premium_estimate', country, ins.frm(), 'An early look at next year', body, ['premium_word', 'insurer'])


def f_rate_card():
    country = pick(['IN', 'AE'])
    b = bank(country)
    body = (f'New Fixed Deposit rates effective {dfmt(rdate(D(2026, 11, 15), D(2026, 12, 20)))}:\n\n'
            + render_table(['Tenure', 'General', 'Senior citizen'] if country == 'IN' else ['Tenor', 'Rate p.a.', 'Min amount'],
                           [[t, f'{fd_rate(country) / 100:.2f}%', f'{fd_rate(country) / 100 + 0.5:.2f}%' if country == 'IN' else 'AED 10,000'] for t in ['7-45 days', '1 year', '444 days', '2-3 years', '5 years']])
            + f'\n\nBook online in 2 minutes.\n\n{footer(country, "bank", b.dom)}\n')
    return neg('fneg_rate_card', 'f_rate_card', country, b.frm('offers'), pick(['FD rates revised', 'Earn more with our new FD rates']), body, ['rate_card', 'marketing'])


def f_rd():
    b = bank('IN')
    amt = pick([2000, 5000, 10000]) * 100
    body = f'Your Recurring Deposit A/c XX{digits(4)} instalment of Rs.{num(amt, "ind", True)} has been debited on {dfmt(rdate(D(2026, 11, 2), D(2026, 12, 20)), 0)}. Instalments paid: {R.randint(2, 30)}/36. -{b.short}\n'
    return neg('fneg_rd', 'f_rd', 'IN', f'VM-{b.sms}', '', body, ['rd', 'sms_style'])


def f_ppf():
    b = bank('IN', 'psu')
    body = f'Rs.{num(pick([50000, 100000, 150000]) * 100, "ind", True)} deposited to PPF A/c XXXX{digits(4)} on {dfmt(rdate(D(2026, 11, 2), D(2026, 12, 20)), 1)}. Balance Rs.{num(R.randint(300000, 2000000) * 100, "ind", True)}. -{b.short}\n'
    return neg('fneg_ppf', 'f_ppf', 'IN', f'AD-{b.sms}', '', body, ['ppf', 'small_savings'])


def f_salary():
    country = pick(['IN', 'AE'])
    b = bank(country)
    cur = 'INR' if country == 'IN' else 'AED'
    body = f'Your a/c XX{digits(4)} is credited with {money(R.randint(8000, 40000) * 1000, cur)} on {dfmt(rdate(D(2026, 11, 25), D(2026, 12, 2)), 0)} by SALARY {pick(EMPLOYERS).split()[0].upper()}. Avl bal {money(R.randint(10000, 90000) * 100, cur)}.\n'
    return neg('fneg_salary_credit', 'f_salary', country, b.frm(), 'Account credited', body, ['credit'])


def f_sb_interest():
    country = pick(['IN', 'AE'])
    b = bank(country)
    cur = 'INR' if country == 'IN' else 'AED'
    body = (f'Dear Customer, quarterly interest of {money(R.randint(100, 9000) * 100, cur)} has been credited to your savings account XX{digits(4)} at '
            f'{pick(["2.70", "3.00", "3.50", "4.00"])}% p.a. for the period ending {dfmt(D(2026, 12, 31) if False else D(2026, 9, 30))}.\n')
    return neg('fneg_sb_interest', 'f_sb_interest', country, b.frm(), 'Interest credited to your savings account', body, ['interest_credit'])


def f_tds_cert():
    b = bank('IN')
    body = (f'Dear Customer,\n\nPlease find attached Form 16A (TDS certificate) for Q2 FY 2026-27 for interest paid on your fixed deposits. TDS deducted: Rs.{num(R.randint(500, 20000) * 100, "ind", True)}.\n'
            f'Password: your PAN in capital letters followed by date of birth (DDMMYYYY).\n\n{footer("IN", "bank", b.dom)}\n')
    return neg('fneg_tds_cert', 'f_tds_cert', 'IN', b.frm(), 'Form 16A - TDS certificate', body, ['tds', 'certificate'])


def f_15g():
    b = bank('IN')
    body = f'Dear Customer, your Form 15G for FY 2026-27 has been accepted for all your fixed deposits linked to Customer ID XXXX{digits(4)}. No TDS will be deducted. -{b.short}\n'
    return neg('fneg_15g', 'f_15g', 'IN', b.frm(), 'Form 15G accepted', body, ['tax'])


def f_booking_failed():
    b = bank('IN')
    amt = fd_principal('INR')
    body = (f'Dear Customer,\n\nYour request to open a Fixed Deposit of {money(amt, "INR")} could not be processed due to a technical error. '
            f'The amount debited, if any, will be reversed to your account within 3 working days. Reference: {digits(12)}.\n\n{b.short}\n')
    return neg('fneg_booking_failed', 'f_booking_failed', 'IN', b.frm(), 'FD booking unsuccessful', body, ['failed'])


def f_booking_pending():
    plat, pdom = pick([('Stable Money', 'stablemoney.in'), ('Upswing', 'getupswing.com')])
    b = bank('IN', 'sfb')
    body = (f'Hi {first(person("IN"))},\n\nWe have received your payment of {money(pick([1000000, 2500000, 5000000]), "INR")} for an FD with {b.name}. '
            f'Your FD is being processed by the bank and will be booked within 1 working day. We will share the FD receipt once it is booked.\n\n{plat}\n')
    return neg('fneg_booking_pending', 'f_booking_pending', 'IN', f'{plat} <hello@{pdom}>', 'Payment received - FD in progress', body, ['pending', 'marketplace'])


def f_security_deposit():
    body = (f'Hi {first(person("AE"))},\n\nAs per the move-out inspection, your security deposit of AED {pick(["5,000", "7,500", "10,000"])}.00 has been refunded '
            f'less AED {R.randint(200, 900)}.00 for repainting. The cheque is ready for collection.\n\n{pick(["Betterhomes", "Allsopp & Allsopp", "Asteco"])} Property Management\n')
    return neg('fneg_security_deposit', 'f_security_deposit', 'AE', 'Property Management <leasing@property-example.ae>', 'Security deposit refund', body, ['rent', 'property'])


def f_hotel_deposit():
    body = f'A pre-authorisation of AED {pick(["500", "1,000", "1,500"])}.00 has been placed on your card ending {digits(4)} as an incidental deposit for your stay from {dfmt(rdate(D(2026, 12, 20), D(2027, 1, 10)))}. It will be released after check-out.\n'
    return neg('fneg_hotel_deposit', 'f_hotel_deposit', 'AE', 'Reservations <stay@hotel-example.com>', 'Your reservation', body, ['travel', 'deposit_word'])


def f_cheque_deposit():
    country = pick(['IN', 'AE'])
    b = bank(country)
    cur = 'INR' if country == 'IN' else 'AED'
    body = f'Cheque no. {digits(6)} for {money(R.randint(1000, 90000) * 100, cur)} deposited in your a/c XX{digits(4)} has been sent for clearing. Expected credit by next working day. -{b.short}\n'
    return neg('fneg_cheque_deposit', 'f_cheque_deposit', country, b.frm(), 'Cheque deposited', body, ['deposit_word'])


def f_cash_deposit():
    b = bank('AE')
    body = f'Cash deposit of AED {num(R.randint(500, 20000) * 100, "west", True)} at CDM {pick(["Mall of the Emirates", "Deira City Centre", "Al Wahda"])} credited to your account XXXX{digits(4)} on {dfmt(rdate(D(2026, 11, 2), D(2026, 12, 20)), 1)}.\n'
    return neg('fneg_cash_deposit', 'f_cash_deposit', 'AE', b.frm(), 'Cash deposit successful', body, ['deposit_word'])


def f_sukuk():
    b = bank('AE', islamic=True)
    body = (f'Dear Customer,\n\nYour subscription to the {pick(["Government of Sharjah", "DIB Tier 1", "Emirates Development"])} Sukuk ({pick(["5.25%", "6.10%", "4.85%"])} due {R.randint(2029, 2034)}) '
            f'for USD {pick(["10,000", "20,000", "50,000"])} has been allotted. Profit is paid semi-annually. The holding will appear in your investment account.\n\n{b.short} Wealth\n')
    return neg('fneg_sukuk', 'f_sukuk', 'AE', b.frm('wealth'), 'Sukuk allotment', body, ['sukuk', 'islamic'])


def f_tbill():
    body = (f'RBI Retail Direct: Your bid for 182 Day T-Bill (auction date {dfmt(rdate(D(2026, 11, 2), D(2026, 12, 20)))}) has been allotted. Face value Rs.{num(pick([1, 2, 5]) * 1000000, "ind", True)}, '
            f'cut-off yield {pick(["6.48", "6.52", "6.61"])}%. Securities credited to your RDG account.\n')
    return neg('fneg_tbill', 'f_tbill', 'IN', 'RBI Retail Direct <noreply@rbiretaildirect.org.in>', 'Allotment of Treasury Bill', body, ['gsec'])


def f_ncd():
    co = pick(['Muthoot Finance', 'IIFL Finance', 'Edelweiss Financial Services', 'Shriram Finance'])
    body = (f'Dear Investor,\n\nYou have been allotted {R.randint(10, 200)} NCDs of {co} ({pick(["9.00%", "9.75%", "10.15%"])} p.a., Series {pick(["II", "IV", "VI"])}, tenure 36 months) of face value Rs. 1,000 each. '
            f'The NCDs will be credited to your demat account.\n\nRegistrar to the issue\n')
    return neg('fneg_ncd', 'f_ncd', 'IN', 'KFintech <einward.ris@kfintech.com>', 'NCD allotment advice', body, ['ncd', 'bond'])


def f_corporate_fd_ad():
    body = (f'Earn up to {pick(["8.85", "9.10", "9.40"])}% p.a. on {pick(["Mahindra Finance", "Bajaj Finance", "Shriram Finance", "PNB Housing"])} Fixed Deposits. '
            f'AAA rated. Senior citizens get an additional 0.25%. Invest from Rs 5,000. Book now.\n\nThis is an advertisement.\n')
    return neg('fneg_corporate_fd_ad', 'f_corporate_fd_ad', 'IN', 'Wint Wealth <invest@wintwealth.com>', 'Lock in high FD rates before they fall', body, ['marketing'])


def f_gold_deposit():
    body = (f'Dear Customer,\n\nYour Gold Monetisation Scheme deposit request for {R.randint(20, 200)} grams of gold has been received at the collection centre. '
            f'Purity testing is in progress. The deposit certificate will be issued after testing.\n\n{bank("IN", "psu").short}\n')
    return neg('fneg_gold_deposit', 'f_gold_deposit', 'IN', 'Gold Scheme <gms@bank-example.in>', 'Gold deposit request received', body, ['gold'])


def f_crypto():
    body = f'You have subscribed {R.randint(100, 5000)} USDT to Flexible Earn at {pick(["4.5", "6.2", "8.0"])}% APR. Rewards are paid daily. Redeem anytime.\n'
    return neg('fneg_crypto_deposit', 'f_crypto', 'AE', 'Exchange <no-reply@crypto-exchange-example.com>', 'Earn subscription successful', body, ['crypto'])


def f_sweep():
    b = bank('IN', 'private')
    body = (f'Idle money in your savings account? Activate {b.short} Sweep-in FD: balance above Rs 50,000 is automatically moved into a Fixed Deposit earning up to {fd_rate("IN") / 100:.2f}% p.a., '
            f'and comes back when you need it.\n\nActivate in NetBanking.\n')
    return neg('fneg_sweep_promo', 'f_sweep', 'IN', b.frm('offers'), 'Make your savings work harder', body, ['marketing'])


def f_interest_cert():
    b = bank('IN')
    body = (f'Dear Customer,\n\nThe interest certificate for FY 2025-26 for your deposit accounts is attached. Total interest paid: Rs.{num(R.randint(5000, 200000) * 100, "ind", True)}; '
            f'TDS: Rs.{num(R.randint(500, 20000) * 100, "ind", True)}.\n\n{b.short}\n')
    return neg('fneg_interest_cert', 'f_interest_cert', 'IN', b.frm(), 'Interest certificate FY 2025-26', body, ['certificate', 'tds'])


def f_dicgc():
    b = bank('IN', ('coop', 'sfb'))
    body = ('Dear Depositor,\n\nDeposits in all commercial banks and co-operative banks are insured by the Deposit Insurance and Credit Guarantee Corporation (DICGC) up to Rs 5 lakh per depositor. '
            f'For more details visit the DICGC website.\n\n{b.name}\n')
    return neg('fneg_dicgc', 'f_dicgc', 'IN', b.frm(), 'Your deposits are insured', body, ['dicgc_line', 'regulatory'])


def f_kyc():
    b = bank(pick(['IN', 'AE']))
    body = (f'Dear Customer,\n\nYour KYC is due for periodic update. Please update your documents to continue operating your savings account and fixed deposits without interruption.\n\n{b.short}\n')
    return neg('fneg_kyc', 'f_kyc', b.country, b.frm(), 'KYC update due', body, ['kyc'])


def f_loan_against_fd():
    b = bank('IN')
    body = (f'Dear Customer,\n\nYour overdraft against Fixed Deposit XX{digits(4)} has been sanctioned. Limit: Rs.{num(R.randint(50000, 900000) * 100, "ind", True)} at '
            f'{pick(["7.75", "8.25", "8.60"])}% p.a. The FD is marked as lien in favour of the bank until the overdraft is closed.\n\n{b.short}\n')
    return neg('fneg_loan_against_fd', 'f_loan_against_fd', 'IN', b.frm(), 'Overdraft against FD sanctioned', body, ['loan', 'lien'])


def f_lien():
    b = bank(pick(['IN', 'AE']))
    body = f'Dear Customer, a lien has been marked on your deposit XX{digits(4)} as security for the credit card limit. The lien will be removed on closure of the card. -{b.short}\n'
    return neg('fneg_lien', 'f_lien', b.country, b.frm(), 'Lien marked on deposit', body, ['lien'])


def f_nomination():
    b = bank('IN')
    body = f'Nomination for your Fixed Deposit XX{digits(4)} has been registered in favour of {person("IN")}. If you did not request this, call us immediately. -{b.short}\n'
    return neg('fneg_nomination', 'f_nomination', 'IN', f'VM-{b.sms}', '', body, ['servicing'])


def f_interest_payout():
    b = bank('IN')
    body = f'Quarterly interest of Rs.{num(R.randint(800, 25000) * 100, "ind", True)} on FD XX{digits(4)} credited to your SB a/c XX{digits(4)} on {dfmt(rdate(D(2026, 11, 2), D(2026, 12, 20)), 0)}. -{b.short}\n'
    return neg('fneg_fd_interest_payout', 'f_interest_payout', 'IN', f'AD-{b.sms}', '', body, ['interest_only'])


def f_fd_otp():
    b = bank('IN')
    body = f'{digits(6)} is your OTP to book a Fixed Deposit of Rs.{num(fd_principal("INR"), "ind", True)} on {b.short} NetBanking. Valid for 5 mins. Do not share. -{b.short}\n'
    return neg('fneg_otp', 'f_fd_otp', 'IN', f'VM-{b.sms}', '', body, ['otp'])


def f_debt_fund():
    amc = pick(['HDFC Mutual Fund', 'Aditya Birla Sun Life Mutual Fund', 'Kotak Mutual Fund'])
    body = (f'Account statement for {pick(["Corporate Bond Fund", "Banking & PSU Debt Fund", "Short Duration Fund"])} - Direct Growth\n'
            f'Folio: {digits(9)}\nClosing units: {R.randint(100, 9000)}.{digits(3)}\nNAV as on {dfmt(D(2026, 11, 28))}: {R.randint(20, 60)}.{digits(4)}\n'
            f'Market value: Rs. {num(R.randint(50000, 900000) * 100, "ind", True)}\n\n{amc}\n')
    return neg('fneg_debt_fund', 'f_debt_fund', 'IN', f'{amc} <statements@camsonline.com>', 'Your account statement', body, ['mf', 'debt'])


def f_card_statement():
    return dict(n_card_statement(), source='fneg_card_statement', template='f_card_statement')


def f_loan_emi():
    b = bank(pick(['IN', 'AE']))
    cur = 'INR' if b.country == 'IN' else 'AED'
    body = f'EMI of {money(R.randint(3000, 60000) * 100, cur)} for loan a/c XX{digits(4)} is due on {dfmt(D(2027, 1, R.randint(2, 10)))}. Please maintain sufficient balance. -{b.short}\n'
    return neg('fneg_loan', 'f_loan_emi', b.country, b.frm(), 'EMI due reminder', body, ['loan'])


def f_scss():
    b = bank('IN', 'psu')
    body = (f'Dear Customer,\n\nYour Senior Citizens Savings Scheme account XX{digits(4)} has been opened with a deposit of Rs.{num(pick([500000, 1500000, 3000000]) * 100, "ind", True)} at 8.20% p.a. '
            f'Interest will be paid quarterly. Maturity after 5 years.\n\n{b.short}\n')
    return neg('fneg_scss', 'f_scss', 'IN', b.frm(), 'SCSS account opened', body, ['small_savings', 'senior_citizen'])


def f_nsc():
    body = f'Your National Savings Certificate (VIII Issue) of Rs.{num(pick([10000, 50000, 100000]) * 100, "ind", True)} has been issued. Certificate no. {digits(2)}DD{digits(6)}. Maturity after 5 years. -India Post\n'
    return neg('fneg_nsc', 'f_nsc', 'IN', 'India Post <noreply@indiapost.gov.in>', 'NSC issued', body, ['small_savings'])


def f_savings_profit():
    b = bank('AE', islamic=True)
    body = f'Dear Customer, profit of AED {num(R.randint(10, 900) * 100, "west", True)} has been credited to your savings account XXXX{digits(4)} for November 2026 (expected profit rate {pick(["1.50", "2.25", "3.00"])}%).\n'
    return neg('fneg_savings_profit', 'f_savings_profit', 'AE', b.frm(), 'Profit credited', body, ['islamic'])


def f_statement_summary():
    b = bank(pick(['IN', 'AE']))
    cur = 'INR' if b.country == 'IN' else 'AED'
    body = ('Your monthly relationship summary\n\n' + render_table(['Product', 'Balance'], [
        ['Savings account XX' + digits(4), money(R.randint(1000, 90000) * 100, cur)],
        ['Fixed deposits (3)', money(R.randint(10000, 900000) * 100, cur)],
        ['Credit card XX' + digits(4), money(R.randint(100, 9000) * 100, cur)]]) + f'\n\nView details in online banking.\n{b.short}\n')
    return neg('fneg_statement_summary', 'f_statement_summary', b.country, b.frm('estatements'), 'Your relationship summary', body, ['statement'])


def f_calculator():
    b = bank('IN')
    body = (f'Planning to invest? Rs 1,00,000 in a 2 year FD at {fd_rate("IN") / 100:.2f}% could grow to about Rs 1,1{R.randint(2, 7)},{digits(3)} on maturity. '
            f'Use our FD calculator to plan your goals.\n\n{b.short}\n')
    return neg('fneg_calculator', 'f_calculator', 'IN', b.frm('offers'), 'See how your money can grow', body, ['calculator', 'marketing'])


def f_travel_booking():
    return dict(n_travel_booking(), source='fneg_travel_booking', template='f_travel_booking')


# ---------------------------------------------------------------- CAS


def isin_check(body11):
    s = ''.join(str(int(c, 36)) for c in body11)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return str((10 - total % 10) % 10)


def mk_isin(prefix, rest_len):
    alnum = '0123456789ABCDEFGHJKLMNPQRSTUVWXYZ'
    body = prefix + ''.join(R.choice('0123456789') if i % 3 else R.choice(alnum) for i in range(rest_len))
    body = body[:11]
    return body + isin_check(body)


ISSUERS = ['HDFC BANK LIMITED', 'BAJAJ FINANCE LIMITED', 'SHRIRAM FINANCE LIMITED', 'MUTHOOT FINANCE LIMITED', 'REC LIMITED',
           'POWER FINANCE CORPORATION LTD', 'NATIONAL HIGHWAYS AUTHORITY OF INDIA', 'INDIAN RAILWAY FINANCE CORPORATION LTD',
           'TATA CAPITAL LIMITED', 'L&T FINANCE LIMITED', 'IIFL FINANCE LIMITED', 'EDELWEISS FINANCIAL SERVICES LTD',
           'KERALA INFRASTRUCTURE INVESTMENT FUND BOARD', 'NABARD']
EQUITIES = [('RELIANCE INDUSTRIES LTD', 'RELIANCE'), ('INFOSYS LIMITED', 'INFY'), ('HDFC BANK LIMITED', 'HDFCBANK'),
            ('TATA CONSULTANCY SERVICES LTD', 'TCS'), ('ITC LIMITED', 'ITC'), ('BAJAJ FINANCE LIMITED', 'BAJFINANCE'),
            ('LARSEN AND TOUBRO LIMITED', 'LT'), ('ASIAN PAINTS LIMITED', 'ASIANPAINT'), ('POWER FINANCE CORPORATION LTD', 'PFC'),
            ('REC LIMITED', 'RECLTD'), ('INDIAN RAILWAY FINANCE CORP LTD', 'IRFC'), ('SBI CARDS AND PAYMENT SERVICES LTD', 'SBICARD'),
            ('BHARAT ELECTRONICS LTD', 'BEL'), ('TATA MOTORS LIMITED', 'TATAMOTORS'), ('NIPPON LIFE INDIA ASSET MANAGEMENT', 'NAM-INDIA'),
            ('GOLD BOND FINANCE & INVESTMENTS LTD', 'GBFIL'), ('CANARA BANK', 'CANBK'), ('BOND STREET TEXTILES LTD', 'BONDST')]
FUNDS = ['PARAG PARIKH FLEXI CAP FUND - DIRECT PLAN GROWTH', 'HDFC CORPORATE BOND FUND - DIRECT GROWTH', 'ICICI PRUDENTIAL GILT FUND - DIRECT',
         'BHARAT BOND ETF - APRIL 2030', 'SBI MAGNUM GILT FUND - DIRECT GROWTH', 'NIPPON INDIA ETF GOLD BEES', 'AXIS BANKING & PSU DEBT FUND - DIRECT',
         'UTI NIFTY 50 INDEX FUND - DIRECT GROWTH', 'KOTAK GOLD FUND - DIRECT GROWTH', 'EDELWEISS BHARAT BOND FOF - APRIL 2031']
STATES = ['MAHARASHTRA', 'KARNATAKA', 'TAMIL NADU', 'GUJARAT', 'KERALA', 'UTTAR PRADESH', 'TELANGANA', 'RAJASTHAN']


def mk_corp():
    iss = pick(ISSUERS)
    c = pick([725, 765, 785, 800, 840, 875, 900, 925, 950, 975, 1015, 1050, 515, 550])
    perp = chance(0.12)
    mat = None if perp else rdate(D(2027, 6, 1), D(2036, 12, 31))
    fv = pick([1000, 1000, 1000, 100000, 10000]) * 100
    units = R.randint(5, 400) if fv == 100000 else R.randint(1, 20)
    price = fv * R.uniform(0.95, 1.06)
    price = round(price)
    value = price * units
    if perp:
        name = f'{c / 100:.2f}% {iss.split()[0]} {pick(["PERPETUAL BASEL III AT1 BOND", "PERPETUAL BONDS SR-I"])}'
    else:
        name = pick([f'{c / 100:.2f}% {iss} NCD {mat.strftime("%d%b%y").upper()}', f'{iss} SR-{pick(["I", "II", "IV"])} {c / 100:.2f} NCD {mat.year}',
                     f'{c / 100:.2f}% {iss[:24]} SEC RED NCD', f'{iss[:20]} {c / 100:.2f}% BOND {mat.strftime("%d-%m-%Y")}'])
    return {'isin': mk_isin('INE', 9).replace('INE', 'INE', 1), 'security': 'corporateBond', 'name': name, 'coupon': c, 'mat': mat,
            'fv': fv, 'units': units, 'price': price, 'value': value, 'perp': perp}


def mk_gsec():
    kind = pick(['gs', 'gs', 'sdl', 'tbill', 'frb'])
    if kind == 'gs':
        c = pick([718, 726, 710, 734, 654, 738, 699, 709])
        y = R.randint(2028, 2054)
        mat = D(y, pick([1, 4, 6, 8, 11]), pick([12, 14, 15, 17, 22]))
        name = f'{c / 100:.2f}% GS {y}'
        isin = mk_isin('IN0020', 5)
    elif kind == 'sdl':
        c = pick([745, 768, 712, 720, 733])
        y = R.randint(2029, 2040)
        mat = D(y, pick([2, 3, 9, 10]), pick([8, 15, 24]))
        name = f'{c / 100:.2f}% {pick(STATES)} SDL {y}'
        isin = mk_isin('IN' + pick(['15', '19', '22', '31', '29']) + '20', 5)
    elif kind == 'tbill':
        c = None
        mat = rdate(D(2027, 1, 8), D(2027, 9, 30))
        y = mat.year
        name = f'{pick(["91", "182", "364"])} DTB {mat.strftime("%d%b%Y").upper()}'
        isin = 'IN002' + str(y % 100).zfill(2) + 'X' + digits(3)
        isin = isin[:11] + isin_check(isin[:11])
    else:
        c = None
        y = R.randint(2031, 2037)
        mat = D(y, 10, 4)
        name = f'GOI FRB {y}'
        isin = mk_isin('IN0020', 5)
    fv = 10000
    units = R.randint(10, 2000)
    price = round(fv * (R.uniform(0.975, 0.998) if kind == 'tbill' else R.uniform(0.96, 1.04)))
    return {'isin': isin, 'security': 'government', 'name': name, 'coupon': c, 'mat': mat, 'year': y, 'fv': fv, 'units': units,
            'price': price, 'value': price * units, 'perp': False, 'gkind': kind}


def mk_sgb():
    issue_y = R.randint(2017, 2024)
    mat_y = issue_y + 8
    ser = pick(['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X'])
    units = R.randint(2, 120)
    price = R.randint(12100, 13900) * 100
    name = pick([f'SGB 2.50% {mat_y} SR-{ser}', f'2.50% GOLDBONDS{mat_y}SR-{ser}', f'SOVEREIGN GOLD BOND 2.50% {issue_y}-{(issue_y + 1) % 100:02d} SR-{ser}'])
    issue_price = R.randint(2900, 6300) * 100
    mat = D(mat_y, R.randint(1, 12), R.randint(1, 28))
    return {'isin': mk_isin('IN0020', 5), 'security': 'goldBond', 'name': name, 'coupon': 250, 'mat': mat, 'year': mat_y if str(mat_y) in name.split('SR')[0] and f'{issue_y}-' not in name else None,
            'fv': issue_price, 'units': units, 'price': price, 'value': price * units, 'perp': False}


def cas_number(minor, style):
    if style == 'ind':
        return num(minor, 'ind', True)
    if style == 'west':
        return num(minor, 'west', True)
    return num(minor, 'none', True)


def holding_label(h, show_coupon, show_mat_col, show_fv):
    lab = {'isin': h['isin'], 'security': h['security'], 'units': h['units'], 'value_minor': h['value']}
    in_name_coupon = h['coupon'] is not None and f'{h["coupon"] / 100:.2f}' in h['name']
    if h['coupon'] is not None and (show_coupon or in_name_coupon):
        lab['coupon_bps'] = h['coupon']
    if show_fv:
        lab['face_value_minor'] = h['fv']
    if h.get('perp'):
        lab['perpetual'] = True
    elif show_mat_col and h['mat']:
        lab['matures_on'] = iso(h['mat'])
    else:
        name = h['name']
        if h['mat'] and (h['mat'].strftime('%d%b%y').upper() in name or h['mat'].strftime('%d-%m-%Y') in name or h['mat'].strftime('%d%b%Y').upper() in name):
            lab['matures_on'] = iso(h['mat'])
        elif h['security'] == 'goldBond':
            if h.get('year'):
                lab['maturity_year'] = h['year']
        elif h['mat'] and str(h['mat'].year) in name:
            lab['maturity_year'] = h['mat'].year
    return lab


def cas_statement(idx):
    dep = pick(['nsdl', 'cdsl'])
    asof = pick([D(2026, 10, 31), D(2026, 11, 30), D(2026, 11, 28), D(2026, 12, 15)])
    pfrom = asof.replace(day=1)
    name = person('IN')
    pan = 'XXXXX' + digits(4) + R.choice('ABCDEFGHJKLMNPQRSTUVWXYZ')
    n_eq = R.randint(0, 6)
    eqs = R.sample(EQUITIES, n_eq)
    n_mf = R.randint(0, 4)
    mfs = R.sample(FUNDS, n_mf)
    debts = []
    for _ in range(R.randint(0, 2)):
        debts.append(mk_corp())
    for _ in range(R.randint(0, 2)):
        debts.append(mk_gsec())
    for _ in range(R.randint(0, 2)):
        debts.append(mk_sgb())
    if idx == 7:
        debts = []
    R.shuffle(debts)
    nstyle = pick(['ind', 'west', 'none'])
    tags = [dep]
    lines = []
    labels = []
    page = [1]
    total_pages = R.randint(3, 6)

    def pbreak():
        page[0] += 1
        lines.append('')
        lines.append(f'Page {page[0]} of {total_pages}')
        lines.append(f'{"NSDL Consolidated Account Statement" if dep == "nsdl" else "CDSL Consolidated Account Statement"}   {name.upper()}')
        lines.append('')

    eq_rows = []
    for nm, sym in eqs:
        q = R.randint(1, 500)
        pr = R.randint(100, 500000) * 10
        eq_rows.append((mk_isin('INE', 9), sym, nm, q, pr, q * pr))
    mf_rows = []
    for f in mfs:
        u = round(R.uniform(10, 9000), 3)
        nav = R.randint(1000, 90000)
        mf_rows.append((mk_isin('INF', 9), f, u, nav, round(u * nav)))

    layout = pick(['sections', 'sections', 'mixed', 'pipe']) if dep == 'nsdl' else pick(['mixed', 'mixed', 'sections', 'pipe'])
    tags.append(layout)
    if dep == 'nsdl':
        lines += ['NSDL', 'National Securities Depository Limited', 'CONSOLIDATED ACCOUNT STATEMENT',
                  f'Statement for the period from {dfmt(pfrom, 0)} to {dfmt(asof, 0)}', '', f'{name.upper()}', address('IN').upper(),
                  f'PAN: {pan}', f'CAS ID: NSDL{digits(9)}', '']
    else:
        lines += ['Central Depository Services (India) Limited', 'CONSOLIDATED ACCOUNT STATEMENT (CAS)',
                  pick([f'HOLDING STATEMENT AS ON {dfmt(asof, 5)}', f'Statement Period : {dfmt(pfrom, 5)} TO {dfmt(asof, 5)}']), '',
                  f'Name : {name.upper()}', f'PAN  : {pan}', f'Email : {first(name).lower()}{digits(2)}@example.com', '']
    if chance(0.6):
        tot = sum(r[5] for r in eq_rows) + sum(r[4] for r in mf_rows) + sum(h['value'] for h in debts)
        lines += ['SUMMARY OF VALUE OF HOLDINGS' if dep == 'nsdl' else 'Portfolio Summary',
                  render_table(['Asset class', 'Value (Rs.)'], [['Equity', cas_number(sum(r[5] for r in eq_rows), nstyle)],
                                                                ['Debt (Bonds / G-Sec / SGB)', cas_number(sum(h['value'] for h in debts), nstyle)],
                                                                ['Mutual Funds', cas_number(sum(r[4] for r in mf_rows), nstyle)],
                                                                ['Total', cas_number(tot, nstyle)]]), '']
        tags.append('summary_first')
    acct = (f'NSDL Demat Account  DP Name: {pick(["ZERODHA BROKING LIMITED", "HDFC BANK LIMITED", "ICICI SECURITIES LTD"])}  DP ID: IN30{digits(4)}  Client ID: {digits(8)}'
            if dep == 'nsdl' else f'BO ID : 120{digits(5)}{digits(8)}   DP : {pick(["ANGEL ONE LIMITED", "UPSTOX SECURITIES PVT LTD", "GROWW INVEST TECH PVT LTD", "KOTAK SECURITIES LTD"])}')
    lines += [acct, '']
    show_coupon = show_mat = show_fv = False
    if layout == 'sections':
        if eq_rows:
            lines.append('Equities (E)' if dep == 'nsdl' else 'EQUITY SHARES')
            lines.append(render_table(['ISIN', 'Symbol', 'Company Name', 'No. of Shares', 'Market Price (Rs.)', 'Value (Rs.)'],
                                      [[r[0], r[1], r[2], str(r[3]), cas_number(r[4], nstyle), cas_number(r[5], nstyle)] for r in eq_rows]))
            lines.append('')
        corp = [h for h in debts if h['security'] == 'corporateBond']
        gov = [h for h in debts if h['security'] != 'corporateBond']
        show_coupon = chance(0.7)
        show_mat = chance(0.7)
        show_fv = chance(0.7)
        for title, group in (('Corporate Bonds (B)' if dep == 'nsdl' else 'CORPORATE BONDS / DEBENTURES', corp),
                             ('Government Securities (G)' if dep == 'nsdl' else 'GOVERNMENT SECURITIES / SGB', gov)):
            if not group:
                continue
            if chance(0.3):
                pbreak()
            lines.append(title)
            hdr = ['ISIN', 'Security Description']
            if show_coupon:
                hdr.append('Coupon (%)')
            if show_mat:
                hdr.append('Maturity Date')
            if show_fv:
                hdr.append('Face Value')
            hdr += ['Quantity', 'Market Price', 'Value (Rs.)']
            rows = []
            for h in group:
                r = [h['isin'], h['name']]
                if show_coupon:
                    r.append(f'{h["coupon"] / 100:.2f}' if h['coupon'] is not None else '-')
                if show_mat:
                    r.append('Perpetual' if h['perp'] else dfmt(h['mat'], 0))
                if show_fv:
                    r.append(cas_number(h['fv'], nstyle))
                r += [str(h['units']), cas_number(h['price'], nstyle), cas_number(h['value'], nstyle)]
                rows.append(r)
            lines.append(render_table(hdr, rows))
            lines.append('')
        if mf_rows:
            lines.append('Mutual Fund Units held in Demat (M)' if dep == 'nsdl' else 'MUTUAL FUND UNITS')
            lines.append(render_table(['ISIN', 'Scheme Name', 'Units', 'NAV', 'Value (Rs.)'],
                                      [[r[0], r[1], f'{r[2]:.3f}', cas_number(r[3], nstyle), cas_number(r[4], nstyle)] for r in mf_rows]))
    elif layout == 'mixed':
        lines.append('HOLDINGS' if dep == 'cdsl' else 'Holdings in Demat Account')
        allrows = []
        for r in eq_rows:
            allrows.append([r[0], r[2], str(r[3]), '0', '0', str(r[3]), cas_number(r[4], nstyle), cas_number(r[5], nstyle)])
        for h in debts:
            allrows.append([h['isin'], h['name'], str(h['units']), '0', '0', str(h['units']), cas_number(h['price'], nstyle), cas_number(h['value'], nstyle)])
        for r in mf_rows:
            allrows.append([r[0], r[1], f'{r[2]:.3f}', '0', '0', f'{r[2]:.3f}', cas_number(r[3], nstyle), cas_number(r[4], nstyle)])
        R.shuffle(allrows)
        hdr = ['ISIN', 'ISIN Description', 'Current Bal', 'Frozen Bal', 'Pledge Bal', 'Free Bal', 'Market Price', 'Value']
        half = len(allrows) // 2
        if allrows and chance(0.5) and half:
            lines.append(render_table(hdr, allrows[:half]))
            pbreak()
            lines.append(render_table(hdr, allrows[half:]))
            tags.append('page_break')
        elif allrows:
            lines.append(render_table(hdr, allrows))
        tags.append('one_table')
    else:
        lines.append('ISIN | Description | Type | Coupon | Maturity | Qty | Rate | Value')
        show_coupon = show_mat = True
        allrows = []
        for r in eq_rows:
            allrows.append(f'{r[0]} | {r[2]} | EQ | - | - | {r[3]} | {cas_number(r[4], nstyle)} | {cas_number(r[5], nstyle)}')
        for h in debts:
            t = {'corporateBond': 'BOND', 'government': 'GSEC', 'goldBond': 'SGB'}[h['security']]
            cp = f'{h["coupon"] / 100:.2f}%' if h['coupon'] is not None else '-'
            mt = 'PERPETUAL' if h['perp'] else dfmt(h['mat'], 1)
            allrows.append(f'{h["isin"]} | {h["name"]} | {t} | {cp} | {mt} | {h["units"]} | {cas_number(h["price"], nstyle)} | {cas_number(h["value"], nstyle)}')
        for r in mf_rows:
            allrows.append(f'{r[0]} | {r[1]} | MF | - | - | {r[2]:.3f} | {cas_number(r[3], nstyle)} | {cas_number(r[4], nstyle)}')
        lines += allrows
    lines += ['', 'Note: Market value is computed using the closing price on the statement date. For bonds without a traded price the face value is used.',
              'This is a computer generated statement and does not require a signature.', f'Page {page[0] + 1 if page[0] < total_pages else total_pages} of {total_pages}']
    for h in debts:
        labels.append(holding_label(h, show_coupon, show_mat, show_fv))
    fname = f'cas12_{idx:02d}_{dep}_{layout}.txt'
    meta = {'id': f'cas12_{idx:02d}', 'depository': dep, 'statement_date': iso(asof), 'equities': len(eq_rows), 'funds': len(mf_rows),
            'tags': tags, 'file': f'cas/{fname}', 'holdings': labels}
    return meta, '\n'.join(lines) + '\n'


# ---------------------------------------------------------------- assembly

INS_PLAN = [
    (ren_notice_email, 9), (ren_sms, 4), (ren_life_due, 5), (ren_uae_motor_vat, 3), (ren_broker, 2), (ren_prose, 3),
    (ren_bilingual_ae, 1), (ren_lapse_revival, 1),
    (iss_welcome_schedule, 6), (iss_motor_cert_ae, 3), (iss_life, 4), (iss_group_health_hr, 2), (iss_travel, 3),
    (iss_renewed_confirm, 3), (iss_takaful_family, 2), (iss_sms, 2), (iss_home_ae, 1),
    (pay_receipt_pdf, 6), (pay_bank_autodebit, 3), (pay_lic, 3), (pay_uae_tax_invoice, 3), (pay_gateway, 3),
    (pay_instalment_ae, 2), (pay_agent_reply, 2), (pay_offshore, 2), (pay_upi_autopay, 2),
    (clm_tpa, 5), (clm_settled, 5), (clm_rejected, 3), (clm_registered, 4), (clm_uae_motor_lpo, 2), (clm_info_request, 2),
    (clm_sms, 2), (clm_hr_forward, 1),
    (end_surrender, 3), (end_vehicle_sold, 2), (end_free_look, 2), (end_lapsed, 3), (end_maturity, 2), (end_porting, 1),
    (end_cancel_request, 3),
]
INS_NEG = [
    (n_bank_insurance_promo, 1), (n_loan_offer, 1), (n_expense_tool, 1), (n_insurer_otp, 2), (n_auto_reply, 2), (n_out_of_office, 1),
    (n_mf_sip, 2), (n_card_statement, 2), (n_car_service, 1), (n_travel_booking, 2), (n_insurance_newsletter, 2), (n_motor_quote, 1),
    (n_rta_registration, 1), (n_kyc_update, 1), (n_webinar, 1), (n_payslip, 1), (n_open_enrolment, 1), (n_health_checkup, 1),
    (n_claim_survey, 1), (n_warranty, 1), (n_regulator, 1), (n_proposal_pending, 1), (n_rental_cdw, 1), (n_membership_renewal, 1),
    (n_ulip_fund_update, 1), (n_insurer_privacy, 1), (n_domain_renewal, 1), (n_subscription_premium, 1), (n_hr_reminder_tax_proof, 1),
    (n_policy_loan_offer, 1), (n_bonus_declaration, 1), (n_abandoned_purchase, 1), (n_nominee_update, 1), (n_hospital_appointment, 1),
    (n_job_alert, 1), (n_spam, 1), (n_cashback_claim, 1), (n_how_to_claim, 1), (n_premium_estimate, 1),
]
DEP_PLAN = [
    (fd_open_advice, 10), (fd_open_sms, 4), (fd_open_sbi_etdr, 2), (fd_open_nbfc, 2), (fd_open_marketplace, 2), (fd_open_uae, 4),
    (fd_open_islamic, 3), (fd_open_nri, 2), (fd_open_hindi_sms, 1), (fd_open_wio, 1), (fd_open_coop_letter, 1),
    (fd_renewed_auto, 5), (fd_rollover_ae, 2), (fd_renewal_notice, 4), (fd_renewed_principal_only, 2), (fd_renewed_sms, 2),
    (fd_matured_email, 10), (fd_matured_sms, 3), (fd_matured_islamic, 2), (fd_unclaimed, 2),
    (fd_closed_premature, 9), (fd_closed_sms, 4), (fd_closed_ae_broken, 3),
]
DEP_NEG = [
    (f_rate_card, 1), (f_rd, 1), (f_ppf, 1), (f_salary, 1), (f_sb_interest, 1), (f_tds_cert, 1), (f_15g, 1), (f_booking_failed, 1),
    (f_booking_pending, 1), (f_security_deposit, 1), (f_hotel_deposit, 1), (f_cheque_deposit, 1), (f_cash_deposit, 1), (f_sukuk, 1),
    (f_tbill, 1), (f_ncd, 1), (f_corporate_fd_ad, 1), (f_gold_deposit, 1), (f_crypto, 1), (f_sweep, 1), (f_interest_cert, 1),
    (f_dicgc, 1), (f_kyc, 1), (f_loan_against_fd, 1), (f_lien, 1), (f_nomination, 1), (f_interest_payout, 1), (f_fd_otp, 1),
    (f_debt_fund, 1), (f_card_statement, 1), (f_loan_emi, 1), (f_scss, 1), (f_nsc, 1), (f_savings_profit, 1),
    (f_statement_summary, 1), (f_calculator, 1), (f_travel_booking, 1),
]


def build(plan, prefix):
    out = []
    for fn, n in plan:
        for _ in range(n):
            out.append(fn())
    R.shuffle(out)
    for i, c in enumerate(out, 1):
        c['id'] = f'{prefix}_{i:03d}'
        e = c['expect']
        # A policy kind is labelled only where the mail's words name it
        # (a plan code or policy number prefix alone does not).
        if e and 'policy_kind' in e:
            low = re.sub(r'\s+', ' ', plain(c['from'] + '\n' + c['subject'] + '\n' + c['body']).lower())
            if not any(w in low for w in KIND_EVIDENCE[e['policy_kind']]):
                del e['policy_kind']
    return [{k: c[k] for k in ('id', 'source', 'template', 'country', 'from', 'subject', 'received_at', 'tags', 'body', 'expect')} for c in out]


def apply_fixes(cases):
    for c in cases:
        fx = LABEL_FIXES.get(c['id'])
        if not fx:
            continue
        for k, v in fx.items():
            if v is None:
                c['expect'].pop(k, None)
            else:
                c['expect'][k] = v


# ---------------------------------------------------------------- self check

MONEY_KEYS = ('premium_minor', 'sum_insured_minor', 'claim_amount_minor', 'principal_minor', 'maturity_amount_minor',
              'value_minor', 'face_value_minor')
KIND_EVIDENCE = {'health': ['health', 'medical', 'mediclaim', 'hospital', 'cashless', 'network'],
                 'motor': ['motor', 'car', 'vehicle', 'two wheeler', 'idv'],
                 'home': ['home', 'contents', 'householder', 'griha'],
                 'travel': ['travel', 'trip', 'baggage'],
                 'life_term': ['term', 'life cover', 'protect', 'life assured', 'sum assured'],
                 'life_savings': ['savings', 'endowment', 'jeevan', 'sanchay', 'maturity', 'surrender', 'bonus', 'wealth', 'income', 'bima', 'platina']}
STATUS_EVIDENCE = {'approved': ['approv', 'sanction', 'lpo'], 'paid': ['settled', 'paid', 'released', 'credited', 'transferred'],
                   'rejected': ['reject', 'repudiat', 'denied', 'not admissible'], 'submitted': ['register', 'intimat', 'received your claim', 'under review'],
                   'info_requested': ['required', 'pending', 'need the following', 'query', 'additional information']}


def plain(s):
    s = re.sub(r'<[^>]+>', ' ', s)
    s = htmllib.unescape(s).replace('\xa0', ' ')
    return s


def amounts(text):
    vals = set()
    for m in re.finditer(r'(?<!\d)(?<!\d[.,])(\d[\d,]*)(?:\.(\d{1,2}))?(?!\d)', text):
        whole = m.group(1).replace(',', '')
        if not whole:
            continue
        frac = (m.group(2) or '0').ljust(2, '0')
        vals.add(int(whole) * 100 + int(frac))
    for m in re.finditer(r'(\d+(?:\.\d+)?)\s*(lakh|lac|l\b|crore|cr\b)', text, re.I):
        mult = 100000 if m.group(2).lower().startswith('l') else 10000000
        vals.add(round(float(m.group(1)) * mult * 100))
    return vals


def check_case(c):
    errs = []
    e = c['expect']
    if not e:
        return errs
    text = plain(c['from'] + '\n' + c['subject'] + '\n' + c['body'])
    low = re.sub(r'\s+', ' ', text.lower())
    vals = amounts(text)
    for k in MONEY_KEYS:
        if k in e and e[k] not in vals:
            errs.append(f'{k}={e[k]} not in text')
    for k in ('renews_on', 'start_on', 'paid_on', 'matures_on'):
        if k in e:
            d = date.fromisoformat(e[k])
            if not any(f in low for f in date_forms(d)):
                errs.append(f'{k}={e[k]} not in text')
    for k in ('policy_last4', 'last4'):
        if k in e:
            # Join a reference's parts: '/' or '-' between letters or
            # digits, a space or '.' only between digits.
            t2 = re.sub(r'(?<=[A-Za-z0-9*])[/\-](?=[A-Za-z0-9])', '', text)
            t2 = re.sub(r'(?<=\d)[ .](?=\d)', '', t2)
            if not re.search(re.escape(e[k]) + r'(?![A-Za-z0-9])', t2, re.I):
                errs.append(f'{k}={e[k]} not in text')
    if 'rate_bps' in e:
        r = e['rate_bps'] / 100
        if f'{r:.2f}' not in low and f'{r:g}%' not in low:
            errs.append(f'rate {e["rate_bps"]} not in text')
    for k in ('insurer_aliases', 'bank_aliases'):
        if k in e and not any(re.search(r'(^|[^a-z0-9])' + re.escape(a) + r'($|[^a-z0-9])', low) for a in e[k]):
            errs.append(f'{k} none in text')
    if 'policy_kind' in e and not any(w in low for w in KIND_EVIDENCE[e['policy_kind']]):
        errs.append(f'policy_kind {e["policy_kind"]} no evidence')
    if 'claim_status' in e and not any(w in low for w in STATUS_EVIDENCE[e['claim_status']]):
        errs.append(f'claim_status {e["claim_status"]} no evidence')
    if 'end_reason' in e and not {'surrendered': 'surrender', 'cancelled': 'cancel', 'lapsed': 'lapse'}[e['end_reason']] in low:
        errs.append('end_reason no evidence')
    if 'currency' in e:
        cw = {'INR': ['₹', 'rs', 'inr', 'rupee'], 'AED': ['aed', 'dhs', 'dirham', 'درهم'], 'USD': ['usd', '$'], 'GBP': ['gbp', '£'], 'EUR': ['eur', '€']}[e['currency']]
        if not any(w in low for w in cw):
            errs.append('currency no evidence')
    return errs


def check_cas(meta, text):
    errs = []
    low = text.lower()
    vals = amounts(text)
    m = re.search(r'(statement|as on|to)', low)
    d = date.fromisoformat(meta['statement_date'])
    if not any(f in low for f in date_forms(d)):
        errs.append('statement_date not in text')
    for h in meta['holdings']:
        if h['isin'] not in text:
            errs.append(f'{h["isin"]} missing')
            continue
        line_vals = vals
        if h['value_minor'] not in line_vals:
            errs.append(f'{h["isin"]} value not in text')
        if not re.search(r'(?<![\d.])' + re.escape(str(h['units'])) + r'(?![\d])', text):
            errs.append(f'{h["isin"]} units not in text')
        if 'coupon_bps' in h and f'{h["coupon_bps"] / 100:.2f}' not in text:
            errs.append(f'{h["isin"]} coupon not in text')
        if 'face_value_minor' in h and h['face_value_minor'] not in vals:
            errs.append(f'{h["isin"]} face value not in text')
        if 'matures_on' in h:
            dd = date.fromisoformat(h['matures_on'])
            forms = date_forms(dd) | {dd.strftime('%d%b%y').lower(), dd.strftime('%d%b%Y').lower()}
            if not any(f in low for f in forms):
                errs.append(f'{h["isin"]} maturity not in text')
        if 'maturity_year' in h and str(h['maturity_year']) not in text:
            errs.append(f'{h["isin"]} maturity year not in text')
        if h.get('perpetual') and 'perpetual' not in low:
            errs.append(f'{h["isin"]} perpetual not in text')
    return errs


def main():
    ins = build(INS_PLAN + INS_NEG, 'h12i')
    dep = build(DEP_PLAN + DEP_NEG, 'h12d')
    apply_fixes(ins)
    apply_fixes(dep)
    cas = [cas_statement(i) for i in range(1, 21)]
    bad = 0
    for c in ins + dep:
        for err in check_case(c):
            bad += 1
            print(f'LABEL CHECK {c["id"]} ({c["template"]}): {err}', file=sys.stderr)
    for meta, text in cas:
        for err in check_cas(meta, text):
            bad += 1
            print(f'LABEL CHECK {meta["id"]}: {err}', file=sys.stderr)
    note = ('Twelfth fresh held-out batch. Frozen before the first run. Do not tune the readers against it. All people, numbers '
            'and holdings are made up. Labels describe only what each mail\'s own words say.')
    meta = {'generator': 'tool/gen_fresh_heldout_12.py', 'seed': SEED, 'note': note}
    if '--check' in sys.argv:
        print(f'{bad} label check failures', file=sys.stderr)
        return 1 if bad else 0
    if bad:
        print(f'{bad} label check failures: not writing', file=sys.stderr)
        return 1
    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'cases': ins}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'cases': dep}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    for m, text in cas:
        with open(os.path.join(OUT, m['file']), 'w', encoding='utf-8') as f:
            f.write(text)
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'samples': [m for m, _ in cas]}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    npos_i = sum(1 for c in ins if c['expect'])
    npos_d = sum(1 for c in dep if c['expect'])
    print(f'insurance: {npos_i} positives, {len(ins) - npos_i} negatives; deposit: {npos_d} positives, '
          f'{len(dep) - npos_d} negatives; CAS: {len(cas)} statements, {sum(len(m["holdings"]) for m, _ in cas)} debt holdings')
    return 0


if __name__ == '__main__':
    sys.exit(main())
