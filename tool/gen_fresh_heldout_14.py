#!/usr/bin/env python3
"""Fourteenth fresh held-out batch for Pulse's mail readers (Dec 25 2026).

Writes test/fixtures/fresh_heldout_14/{insurance.json, deposit.json,
cas_labels.json, evidence.json, cas/*.txt}. Deterministic (SEED below).

Written without reading the readers, their tests, any earlier held-out
generator or any earlier held-out mail text. Only batch 13's harness shape,
label key names and enum wire values were reused. Every person, number,
address and holding here is made up; insurer and bank brand names are the
real-world brands a reader has to recognise.

Label rules (decided for this batch, written before the first run):

Insurance (`expect`, null for a negative)
- kind: renewal_due | policy_issued | premium_paid | claim_update |
  policy_ended. kind_alt where the mail is honestly both (a schedule that
  also confirms the premium was received; a renewal confirmation; an
  expiry notice that still invites renewal).
- insurer: the insurance company (never the broker, aggregator, bank or
  TPA). insurer_aliases: lower case names any of which, as a whole word in
  the reader's insurer string, counts as right.
- policy_kind: only where the mail names the cover. Motor covers car,
  bike, two wheeler, scooter, third party. life_term for term plans,
  life_savings for ULIP, endowment, savings and money back plans. Critical
  illness and personal accident are labelled health with policy_kind_alt
  other (they are health-line products in India, but neither is a medical
  expenses cover). Family takaful savings plans are life_savings.
- renews_on: renewal, expiry or next premium due date as printed (policy
  end date for a schedule); never a grace period end.
- start_on: printed start of cover. paid_on: printed payment date only.
- premium_minor: premium due, charged or received, tax included when the
  mail prints a total. For an instalment, the instalment.
- currency: the currency of the labelled premium, else of the labelled
  claim amount. Absent when neither is labelled.
- sum_insured_minor: printed sum insured / sum assured.
- policy_last4: last four digits of the printed (or masked) policy number.
- claim_status / claim_amount_minor: the amount the status is about
  (approved amount for approved, paid amount for paid, claimed amount for
  submitted, rejected and info requested).
- end_reason: surrendered | cancelled | lapsed, only when the mail says so.
  An expired policy or a matured plan has no end_reason.
- paid_on is a premium payment date: a claim's settlement date is not
  labelled. An ended policy's past (missed) due date is not labelled as
  renews_on, and its end or cancellation date is not a start_on.

FD (`expect`, null for a negative)
- kind: opened | renewed | matured | closed. A notice that a deposit is
  about to mature and will roll over is renewed with kind_alt matured.
- bank: the bank or company that holds the deposit (not the marketplace).
- country: IN or AE (where that bank books the deposit).
- principal_minor: the amount placed (for a renewal, the new term's
  principal). maturity_amount_minor: the printed maturity value or
  maturity proceeds (never a premature closure payout).
- rate_bps: printed rate or expected profit rate. start_on: deposit,
  value or renewal date. matures_on: printed maturity date.
- last4: last four digits of the printed deposit or account number (never
  the savings account the money came from or went to).
- A premature closure payout, an interest-only figure and a promo rate in
  the same mail are not labelled.
- Bank or insurer named only in an SMS sender ID (AX-SBIINB, ADCBAlert) is
  still labelled (tag name_in_sender_id_only): the reader is given `from`.
- About 30% of plain e-mails (both corpora, positives and negatives) are
  re-sent as the HTML a mail platform builds from them (tag html_converted).

CAS (`cas_labels.json`): debt holdings only (corporateBond, government,
goldBond). value_minor is the printed market value in paise.
coupon_bps / face_value_minor / matures_on / maturity_year / perpetual
only where printed (in a column or in the security name). equities and
funds count the other lines the statement holds. Names print facts the
way Indian depositories abbreviate them: 15JN30 (NSDL month codes) and
10.03.2027 are maturity dates, 91 DTB 18DEC2026 is a T-bill maturing that
day, FVRS1LAC is a face value of Rs 1 lakh, "GS 2033" / "SDL 2036" / "SGB
2030" print a maturity year, PERPETUAL marks an AT1 bond (a CALL year is not
a maturity). A column (coupon, maturity, face value) wins over the name.
statement_date is the period end / "as on" date. Seven layouts (key/value
blocks, NSDL style section columns with and without wrapped names,
semicolon export, value-first PDF text with wrapped names, a page break with
repeated headers, one line per holding with labelled parts) and three
number styles (Indian grouping, western grouping, none).

Self-check: tool/check_fresh_heldout_14.py (whole-word evidence, value
re-parse, aliases, ISIN check digits).
"""
from __future__ import annotations

import datetime as dt
import html
import html as htmllib
import json
import os
import random
import re
import sys

SEED = 140261225
R = random.Random(SEED)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_14')

MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']


def pick(seq):
    return R.choice(seq)


def ordinal(n):
    if 10 <= n % 100 <= 20:
        suf = 'th'
    else:
        suf = {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')
    return f'{n}{suf}'


DATE_STYLES = ['d-Mon-Y', 'd-MON-Y', 'd/m/Y', 'd.m.Y', 'd-m-Y', 'Y-m-d',
               'd Mon Y', 'dth Month Y', 'Month d, Y', 'Mon d, Y', 'd/m/y',
               'd-Mon-y', 'd Month Y', 'dth Mon Y', 'Mon d Y']


def fdate(d: dt.date, style: str) -> str:
    m3, mf = MON[d.month - 1], MONTH[d.month - 1]
    return {
        'd-Mon-Y': f'{d.day:02d}-{m3}-{d.year}',
        'd-MON-Y': f'{d.day:02d}-{m3.upper()}-{d.year}',
        'd/m/Y': f'{d.day:02d}/{d.month:02d}/{d.year}',
        'd.m.Y': f'{d.day:02d}.{d.month:02d}.{d.year}',
        'd-m-Y': f'{d.day:02d}-{d.month:02d}-{d.year}',
        'Y-m-d': d.isoformat(),
        'd Mon Y': f'{d.day} {m3} {d.year}',
        'dth Month Y': f'{ordinal(d.day)} {mf} {d.year}',
        'Month d, Y': f'{mf} {d.day}, {d.year}',
        'Mon d, Y': f'{m3} {d.day}, {d.year}',
        'd/m/y': f'{d.day:02d}/{d.month:02d}/{d.year % 100:02d}',
        'd-Mon-y': f'{d.day:02d}-{m3}-{d.year % 100:02d}',
        'd Month Y': f'{d.day} {mf} {d.year}',
        'dth Mon Y': f'{ordinal(d.day)} {m3} {d.year}',
        'Mon d Y': f'{m3} {d.day} {d.year}',
        'd Mon': f'{d.day} {m3}',
    }[style]


def iso(d):
    return d.isoformat() if d else None


def group_in(n: int) -> str:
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


def group_w(n: int, sep=',') -> str:
    return f'{n:,}'.replace(',', sep)


def money(cur: str, minor: int, style: str = None) -> str:
    """Formats an amount the way real mail does. Returns the printed text."""
    whole, frac = divmod(minor, 100)
    dec = f'{frac:02d}'
    if frac and style in ('rupee', 'rs_slash', 'aed_nodec'):
        style = {'rupee': 'rupee_dec', 'rs_slash': 'rs_dot', 'aed_nodec': 'aed'}[style]
    if cur == 'INR':
        style = style or pick(['rs_dot', 'rupee', 'rupee_dec', 'inr', 'rs_slash',
                               'rs_plain', 'inr_west', 'rs_dec_nospace'])
        if style == 'rs_dot':
            return f'Rs. {group_in(whole)}.{dec}'
        if style == 'rupee':
            return f'₹{group_in(whole)}' + (f'.{dec}' if frac else '')
        if style == 'rupee_dec':
            return f'₹ {group_in(whole)}.{dec}'
        if style == 'inr':
            return f'INR {group_in(whole)}.{dec}'
        if style == 'rs_slash':
            return f'Rs.{group_in(whole)}' + (f'.{dec}' if frac else '/-')
        if style == 'rs_plain':
            return f'Rs {whole}.{dec}' if frac else f'Rs {whole}'
        if style == 'inr_west':
            return f'INR {group_w(whole)}.{dec}'
        if style == 'rs_dec_nospace':
            return f'Rs.{group_in(whole)}.{dec}'
        if style == 'inr_bare':
            return f'{group_in(whole)}.{dec}'
        if style == 'rupee_west':
            return f'₹{group_w(whole)}.{dec}'
    if cur == 'AED':
        style = style or pick(['aed', 'aed_after', 'aed_tight', 'dhs', 'aed_plain'])
        if style == 'aed':
            return f'AED {group_w(whole)}.{dec}'
        if style == 'aed_after':
            return f'{group_w(whole)}.{dec} AED'
        if style == 'aed_tight':
            return f'AED{group_w(whole)}.{dec}'
        if style == 'dhs':
            return f'Dhs. {group_w(whole)}.{dec}'
        if style == 'aed_plain':
            return f'AED {whole}.{dec}'
        if style == 'aed_nodec':
            return f'AED {group_w(whole)}' + (f'.{dec}' if frac else '')
        if style == 'aed_bare':
            return f'{group_w(whole)}.{dec}'
    if cur == 'USD':
        style = style or pick(['usd', 'usd_sign', 'us_dollar'])
        if style == 'usd':
            return f'USD {group_w(whole)}.{dec}'
        if style == 'usd_sign':
            return f'${group_w(whole)}.{dec}'
        if style == 'us_dollar':
            return f'US$ {group_w(whole)}.{dec}'
    if cur == 'EUR':
        style = style or pick(['eur_eu', 'eur_sign', 'eur_after'])
        if style == 'eur_eu':
            return f'EUR {group_w(whole, ".")},{dec}'
        if style == 'eur_sign':
            return f'€{group_w(whole)}.{dec}'
        if style == 'eur_after':
            return f'{group_w(whole, ".")},{dec} €'
    if cur == 'GBP':
        return f'£{group_w(whole)}.{dec}'
    raise ValueError((cur, style))


def lakh_words(minor: int, style: str = None) -> str:
    """₹10 Lakh, Rs 1 Crore, 1.5 lakh. minor must be a round lakh figure."""
    rupees = minor // 100
    style = style or pick(['rupee', 'rs', 'inr'])
    pre = {'rupee': '₹', 'rs': 'Rs ', 'inr': 'INR '}[style]
    if rupees >= 10_000_000:
        v = rupees / 10_000_000
        word = pick(['Crore', 'crore', 'Cr'])
    else:
        v = rupees / 100_000
        word = pick(['Lakh', 'lakh', 'Lakhs', 'lakhs', 'Lac'])
    num = f'{v:g}'
    return f'{pre}{num} {word}'


def digits(n):
    return ''.join(str(R.randint(0, 9)) for _ in range(n))


def nz_digits(n):
    return str(R.randint(1, 9)) + digits(n - 1)


def phone_in():
    return f'+91 {R.randint(70, 99)}{digits(3)} {digits(5)}'


def phone_ae():
    return f'+971 5{R.randint(0, 8)} {digits(3)} {digits(4)}'


FIRST = ['Aarav', 'Meera', 'Rohan', 'Ishita', 'Kabir', 'Nandini', 'Vikram',
         'Lakshmi', 'Arjun', 'Divya', 'Farhan', 'Priya', 'Sanjay', 'Anjali',
         'Rahul', 'Kavya', 'Omar', 'Layla', 'Yusuf', 'Fatima', 'Hassan',
         'Noura', 'Daniel', 'Grace', 'Tariq', 'Sana', 'Joseph', 'Reshma',
         'Karthik', 'Swathi', 'Imran', 'Pooja', 'Ravi', 'Asha', 'Neil']
LAST = ['Raghavan', 'Menon', 'Kapoor', 'Iyer', 'Shah', 'Pillai', 'Nair',
        'Reddy', 'Bose', 'Kulkarni', 'Qureshi', 'Fernandes', 'Al Mansoori',
        'Haddad', 'Thomas', 'Varghese', 'Chatterjee', 'Joshi', 'Mehta',
        'Sinha', 'Abraham', 'Siddiqui', 'Desai', 'Rao', 'Krishnamurthy']


def person():
    return f'{pick(FIRST)} {pick(LAST)}'


START = dt.date(2026, 9, 20)


def received(country, day_offset=None):
    d = START + dt.timedelta(days=day_offset if day_offset is not None
                             else R.randint(0, 95))
    h, m, s = R.randint(6, 22), R.randint(0, 59), R.randint(0, 59)
    tz = '+05:30' if country == 'IN' else '+04:00'
    return dt.datetime(d.year, d.month, d.day, h, m, s), \
        f'{d.isoformat()}T{h:02d}:{m:02d}:{s:02d}{tz}'


def add_months(d: dt.date, months: int) -> dt.date:
    y, m = divmod(d.month - 1 + months, 12)
    y += d.year
    m += 1
    day = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31, 30,
                      31, 30, 31][m - 1])
    return dt.date(y, m, day)


def year_end(start: dt.date, years=1) -> dt.date:
    return add_months(start, 12 * years) - dt.timedelta(days=1)


def round_to(x, step):
    return int(round(x / step) * step)


def html_wrap(inner: str, brand: str, colour='#0b4f8a') -> str:
    return (
        '<!DOCTYPE html><html><head><meta charset="utf-8">'
        f'<title>{brand}</title><style>td{{padding:4px 8px;font-family:Arial}}'
        '</style></head><body style="margin:0;background:#f4f4f4">'
        f'<table width="100%" cellpadding="0" cellspacing="0"><tr><td '
        f'style="background:{colour};color:#fff;font-size:18px">{brand}</td></tr>'
        f'<tr><td>{inner}</td></tr><tr><td style="font-size:10px;color:#888">'
        'This is a system generated e-mail. Please do not reply to this '
        'address. To unsubscribe from service mails write to us. '
        '&copy; 2026 All rights reserved.</td></tr></table></body></html>')


def html_rows(rows):
    return '<table border="1" cellspacing="0" style="border-collapse:collapse">' + ''.join(
        f'<tr><td><b>{k}</b></td><td>{v}</td></tr>' for k, v in rows) + '</table>'


def dotted(rows, width=34):
    return '\n'.join(f'{k} {"." * max(2, width - len(k))} {v}' for k, v in rows)


def colon_rows(rows, pad=True):
    w = max(len(k) for k, _ in rows) if pad else 0
    return '\n'.join(f'{k.ljust(w)} : {v}' for k, v in rows)


def pipe_rows(header, rows):
    out = ['| ' + ' | '.join(header) + ' |',
           '|' + '|'.join('---' for _ in header) + '|']
    out += ['| ' + ' | '.join(r) + ' |' for r in rows]
    return '\n'.join(out)


def quote(text, prefix='> '):
    return '\n'.join(prefix + ln if ln else prefix.rstrip() for ln in text.split('\n'))


def fwd_header(frm, date_str, subject, to):
    return ('---------- Forwarded message ---------\n'
            f'From: {frm}\nDate: {date_str}\nSubject: {subject}\nTo: {to}\n')


class Case:
    """One mail plus its labels and the evidence each label came from."""

    def __init__(self, source, template, country, tags):
        self.source, self.template, self.country = source, template, country
        self.tags = list(tags)
        self.expect = {}
        self.ev = {}
        self.frm = self.subject = self.body = ''
        self.received_at = ''
        self.positive = True

    def lab(self, key, value, evidence):
        self.expect[key] = value
        self.ev[key] = evidence
        return evidence

    def neg(self):
        self.positive = False
        self.expect = None
        return self


# --------------------------------------------------------------- insurers
# key: (display, aliases, sender domain, country, lines)
INS = {
    'hdfcergo': ('HDFC ERGO General Insurance', ['hdfc ergo'], 'hdfcergo.com', 'IN', 'hmtpa'),
    'icicilombard': ('ICICI Lombard', ['icici lombard'], 'icicilombard.com', 'IN', 'hmtpa'),
    'bajajgen': ('Bajaj General Insurance', ['bajaj general', 'bajaj allianz', 'bajaj'], 'bajajgeneral.in', 'IN', 'hmtp'),
    'star': ('Star Health and Allied Insurance', ['star health'], 'starhealth.in', 'IN', 'hp'),
    'niva': ('Niva Bupa Health Insurance', ['niva bupa'], 'nivabupa.com', 'IN', 'hp'),
    'care': ('Care Health Insurance', ['care health'], 'careinsurance.com', 'IN', 'hp'),
    'abhi': ('Aditya Birla Health Insurance', ['aditya birla health', 'aditya birla'], 'adityabirlacapital.com', 'IN', 'h'),
    'tataaig': ('Tata AIG General Insurance', ['tata aig'], 'tataaig.com', 'IN', 'hmtpa'),
    'newindia': ('The New India Assurance Co. Ltd.', ['new india assurance', 'new india'], 'newindia.co.in', 'IN', 'hmtpa'),
    'united': ('United India Insurance', ['united india'], 'uiic.co.in', 'IN', 'hma'),
    'oriental': ('The Oriental Insurance Company', ['oriental insurance', 'oriental'], 'orientalinsurance.org.in', 'IN', 'hma'),
    'sbigen': ('SBI General Insurance', ['sbi general'], 'sbigeneral.in', 'IN', 'hmap'),
    'digit': ('Go Digit General Insurance', ['go digit', 'digit'], 'godigit.com', 'IN', 'hmt'),
    'acko': ('ACKO General Insurance', ['acko'], 'acko.com', 'IN', 'hm'),
    'royal': ('Royal Sundaram General Insurance', ['royal sundaram'], 'royalsundaram.in', 'IN', 'hm'),
    'chola': ('Cholamandalam MS General Insurance', ['cholamandalam', 'chola ms', 'chola'], 'cholainsurance.com', 'IN', 'm'),
    'iffco': ('IFFCO Tokio General Insurance', ['iffco tokio'], 'iffcotokio.co.in', 'IN', 'mha'),
    'manipal': ('ManipalCigna Health Insurance', ['manipalcigna', 'manipal cigna'], 'manipalcigna.com', 'IN', 'hp'),
    'zkotak': ('Zurich Kotak General Insurance', ['zurich kotak'], 'zurichkotak.com', 'IN', 'm'),
    'lic': ('Life Insurance Corporation of India', ['lic', 'life insurance corporation of india', 'life insurance corporation'], 'licindia.com', 'IN', 'ls'),
    'hdfclife': ('HDFC Life', ['hdfc life'], 'hdfclife.com', 'IN', 'ls'),
    'iprulife': ('ICICI Prudential Life Insurance', ['icici prudential life', 'icici prudential', 'icici pru'], 'iciciprulife.com', 'IN', 'ls'),
    'sbilife': ('SBI Life Insurance', ['sbi life'], 'sbilife.co.in', 'IN', 'ls'),
    'axismax': ('Axis Max Life Insurance', ['axis max life', 'max life'], 'axismaxlife.com', 'IN', 'ls'),
    'tataaia': ('Tata AIA Life Insurance', ['tata aia'], 'tataaia.com', 'IN', 'ls'),
    'pnbmet': ('PNB MetLife', ['pnb metlife'], 'pnbmetlife.com', 'IN', 'ls'),
    'kotaklife': ('Kotak Mahindra Life Insurance', ['kotak life', 'kotak mahindra life'], 'kotaklife.com', 'IN', 'ls'),
    'bajajlife': ('Bajaj Allianz Life Insurance', ['bajaj allianz life', 'bajaj life', 'bajaj allianz'], 'bajajallianzlife.com', 'IN', 'ls'),
    'canhsbc': ('Canara HSBC Life Insurance', ['canara hsbc life', 'canara hsbc'], 'canarahsbclife.com', 'IN', 'ls'),
    # UAE
    'orient': ('Orient Insurance', ['orient insurance', 'orient'], 'orientinsurance.ae', 'AE', 'hmth'),
    'sukoon': ('Sukoon Insurance', ['sukoon'], 'sukoon.com', 'AE', 'hmthl'),
    'gig': ('GIG Gulf', ['gig gulf', 'gig'], 'giggulf.ae', 'AE', 'hmth'),
    'adnic': ('Abu Dhabi National Insurance Company', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'AE', 'hmth'),
    'dubins': ('Dubai Insurance', ['dubai insurance'], 'dubins.ae', 'AE', 'hmh'),
    'emins': ('Emirates Insurance Company', ['emirates insurance'], 'eminsco.com', 'AE', 'mh'),
    'alain': ('Al Ain Ahlia Insurance', ['al ain ahlia'], 'alainahlia.com', 'AE', 'mh'),
    'watania': ('Watania International Holding', ['watania'], 'watania.ae', 'AE', 'hm'),
    'salama': ('Salama Insurance', ['salama'], 'salama.ae', 'AE', 'mhl'),
    'takemarat': ('Takaful Emarat', ['takaful emarat'], 'takafulemarat.com', 'AE', 'hl'),
    'adntc': ('Abu Dhabi National Takaful', ['abu dhabi national takaful', 'adnt'], 'takaful.ae', 'AE', 'hm'),
    'daman': ('Daman', ['daman', 'national health insurance company'], 'damanhealth.ae', 'AE', 'h'),
    'union': ('Union Insurance', ['union insurance'], 'unioninsurance.ae', 'AE', 'mh'),
    'qic': ('QIC Insurance', ['qic'], 'qic.ae', 'AE', 'mt'),
    'tokio': ('Tokio Marine', ['tokio marine'], 'tokiomarine.ae', 'AE', 'mh'),
    'methaq': ('Methaq Takaful Insurance', ['methaq'], 'methaq.ae', 'AE', 'mh'),
    'liva': ('Liva Insurance', ['liva'], 'livainsurance.ae', 'AE', 'mht'),
    'zil': ('Zurich International Life', ['zurich international life', 'zurich'], 'zurich.ae', 'AE', 'ls'),
    'metlifeae': ('MetLife', ['metlife'], 'metlife.ae', 'AE', 'lh'),
    'nlgic': ('National General Insurance', ['national general insurance', 'ngi'], 'ngi.ae', 'AE', 'mh'),
    'insh': ('Insurance House', ['insurance house'], 'insurancehouse.ae', 'AE', 'm'),
}


def ins(key):
    d = INS[key]
    return {'key': key, 'name': d[0], 'aliases': d[1], 'domain': d[2],
            'country': d[3]}


def short(i):
    """The short brand name a mail uses in running text."""
    return {
        'HDFC ERGO General Insurance': 'HDFC ERGO',
        'Bajaj General Insurance': 'Bajaj General',
        'Star Health and Allied Insurance': 'Star Health',
        'Niva Bupa Health Insurance': 'Niva Bupa',
        'Care Health Insurance': 'Care Health',
        'Aditya Birla Health Insurance': 'Aditya Birla Health',
        'Tata AIG General Insurance': 'Tata AIG',
        'The New India Assurance Co. Ltd.': 'New India Assurance',
        'United India Insurance': 'United India',
        'The Oriental Insurance Company': 'Oriental Insurance',
        'Go Digit General Insurance': 'Digit Insurance',
        'ACKO General Insurance': 'ACKO',
        'Royal Sundaram General Insurance': 'Royal Sundaram',
        'Cholamandalam MS General Insurance': 'Chola MS',
        'IFFCO Tokio General Insurance': 'IFFCO Tokio',
        'ManipalCigna Health Insurance': 'ManipalCigna',
        'Zurich Kotak General Insurance': 'Zurich Kotak',
        'Life Insurance Corporation of India': 'LIC',
        'ICICI Prudential Life Insurance': 'ICICI Prudential Life',
        'SBI Life Insurance': 'SBI Life',
        'Axis Max Life Insurance': 'Axis Max Life',
        'Tata AIA Life Insurance': 'Tata AIA',
        'Kotak Mahindra Life Insurance': 'Kotak Life',
        'Bajaj Allianz Life Insurance': 'Bajaj Allianz Life',
        'Canara HSBC Life Insurance': 'Canara HSBC Life',
        'Abu Dhabi National Insurance Company': 'ADNIC',
        'Emirates Insurance Company': 'Emirates Insurance',
        'Al Ain Ahlia Insurance': 'Al Ain Ahlia',
        'Watania International Holding': 'Watania Takaful',
        'Abu Dhabi National Takaful': 'Abu Dhabi National Takaful',
        'Methaq Takaful Insurance': 'Methaq Takaful',
        'National General Insurance': 'NGI',
    }.get(i['name'], i['name'])


def sender(i, local=None, display=None):
    local = local or pick(['noreply', 'customercare', 'care', 'donotreply',
                           'policyservice', 'alerts', 'renewals', 'service'])
    display = display or short(i)
    return f'{display} <{local}@{i["domain"]}>'


def policy_no(country, style=None):
    """Returns (printed policy number, last four digits)."""
    if country == 'IN':
        style = style or pick(['og', 'slash', 'plain8', 'plain10', 'dash', 'p_slash', 'alnum'])
        tail = digits(4)
        if style == 'og':
            s = f'OG-{R.randint(25, 27)}-{digits(4)}-{digits(4)}-{digits(4)}{tail}'
        elif style == 'slash':
            s = f'{digits(4)}/{digits(5)}/{R.randint(10, 99)}/{digits(2)}/{digits(3)}{tail}'
        elif style == 'plain8':
            s = nz_digits(4) + tail
        elif style == 'plain10':
            s = nz_digits(6) + tail
        elif style == 'dash':
            s = f'{digits(2)}-{digits(4)}-{digits(6)}{tail}'
        elif style == 'p_slash':
            s = f'P/{digits(6)}/01/2026/00{tail}'
        else:
            s = f'{pick(["H", "M", "T", "C"])}{digits(4)}{pick("ABCDEFGHJKLMNP")}{digits(2)}{tail}'
    else:
        style = style or pick(['mtr', 'hlt', 'plain', 'dash', 'p0'])
        tail = digits(4)
        if style == 'mtr':
            s = f'{pick(["MTR", "MOT", "PMV", "MV"])}/{R.randint(2025, 2026)}/{digits(3)}{tail}'
        elif style == 'hlt':
            s = f'{pick(["HLT", "MED", "HC", "IND"])}-{digits(2)}-{digits(2)}{tail}'
        elif style == 'plain':
            s = nz_digits(5) + tail
        elif style == 'dash':
            s = f'{digits(2)}-{digits(3)}-{digits(3)}{tail}'
        else:
            s = f'P{digits(6)}{tail}'
    return s, tail


def masked(no, last4, style=None):
    style = style or pick(['x', 'star', 'dots', 'ending'])
    n = max(4, len(no) - 4)
    if style == 'x':
        return 'X' * min(n, 8) + last4
    if style == 'star':
        return '*' * min(n, 6) + last4
    if style == 'dots':
        return '••••' + last4
    return f'ending {last4}'


def plate():
    return f'{pick(["Dubai", "Sharjah", "Abu Dhabi", "Ajman"])} {pick("ABCDEFGHIJKLMNOPQRS")} {R.randint(10000, 99999)}'


def reg_in():
    st = pick(['KA', 'MH', 'TN', 'KL', 'DL', 'TS', 'GJ', 'HR'])
    return f'{st}{R.randint(1, 60):02d}{pick(["AB", "MK", "EZ", "CF", "HT", "Q"])}{R.randint(1000, 9999)}'


CARS_AE = ['Toyota Corolla 2022', 'Nissan Patrol 2021', 'Tesla Model Y 2024',
           'Hyundai Tucson 2023', 'Kia Sportage 2022', 'Mitsubishi Pajero 2020',
           'Honda Accord 2023', 'Lexus ES 2021', 'MG ZS 2024', 'Ford Edge 2019']
CARS_IN = ['Maruti Suzuki Baleno', 'Hyundai Creta', 'Tata Nexon EV', 'Honda City',
           'Mahindra XUV700', 'Kia Seltos', 'Toyota Innova Crysta', 'Maruti Swift']
BIKES_IN = ['Honda Activa 6G', 'TVS Jupiter', 'Royal Enfield Classic 350',
            'Bajaj Pulsar NS200', 'Ather 450X', 'Hero Splendor Plus']
HOSP_IN = ['Manipal Hospital, Old Airport Road', 'Apollo Hospitals, Greams Road',
           'Fortis Hospital, Mulund', 'Aster CMI Hospital, Hebbal',
           'KIMS Hospital, Secunderabad', 'Narayana Health City',
           'Amrita Hospital, Kochi', 'Max Super Speciality, Saket']
HOSP_AE = ['Aster Clinic, Al Barsha', 'Mediclinic City Hospital',
           'NMC Royal Hospital, DIP', 'Saudi German Hospital Dubai',
           'Burjeel Hospital, Abu Dhabi', 'Prime Medical Center, Deira',
           'Thumbay Hospital Ajman', 'King\'s College Hospital Dubai']


def amt(lo, hi, frac=False, step=1):
    """A random amount in minor units between lo and hi major units."""
    whole = round_to(R.randint(lo, hi), step)
    return whole * 100 + (R.choice([0, 0, 50, R.randint(1, 99)]) if frac else 0)


def base(c, i, kind, alt=None):
    c.lab('kind', kind, None)
    if alt:
        c.expect['kind_alt'] = alt
    c.expect['insurer'] = i['name']
    c.expect['insurer_aliases'] = i['aliases']
    c.ev['insurer'] = '@alias'


def pk(c, kind, word, alt=None):
    c.lab('policy_kind', kind, word)
    if alt:
        c.expect['policy_kind_alt'] = alt


def lab_money(c, key, cur, minor, style=None, cur_key=True):
    s = money(cur, minor, style)
    c.lab(key, minor, s)
    if cur_key and 'currency' not in c.expect:
        c.lab('currency', cur, s)
    return s


def lab_date(c, key, d, style):
    s = fdate(d, style)
    c.lab(key, iso(d), s)
    return s


def lab_last4(c, printed, last4):
    c.lab('policy_last4', last4, printed)
    return printed


def sig_in(i):
    return pick([
        f'Warm regards,\nTeam {short(i)}',
        f'Regards,\nCustomer Service\n{i["name"]}',
        f'Thanks & Regards,\n{short(i)} Customer Care\nToll free: 1800 {digits(3)} {digits(4)}',
        f'Sincerely,\n{person()}\nCustomer Experience, {short(i)}',
    ])


IRDAI = ('IRDAI Regn. No. {n}. CIN: U{c}MH20{y}PLC{d}. Insurance is the subject '
         'matter of solicitation. Trade logo displayed above belongs to the '
         'respective owner and is used under licence.')


def footer_in(i):
    return IRDAI.format(n=R.randint(101, 199), c=digits(5), y=R.randint(0, 9) + 10,
                        d=digits(6))


def footer_ae(i):
    return (f'{i["name"]} is licensed by the Central Bank of the UAE '
            f'(Registration No. {R.randint(10, 99)}). Head office: P.O. Box '
            f'{R.randint(1000, 99999)}, {pick(["Dubai", "Abu Dhabi", "Sharjah"])}, '
            'United Arab Emirates.')


def footer(i):
    return footer_in(i) if i['country'] == 'IN' else footer_ae(i)


# =============================================================== insurance
# ------------------------------------------------------------ renewal due
def r_ae_motor_html(c, rd):
    i = ins(pick(['orient', 'sukoon', 'gig', 'adnic', 'tokio', 'qic', 'liva', 'insh']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('AE', 'mtr')
    due = rd + dt.timedelta(days=R.randint(10, 35))
    car = pick(CARS_AE)
    prem = amt(1100, 4800, frac=True)
    value = amt(30, 190, step=1) * 1000
    rows = [('Policy Number', lab_last4(c, no, l4)),
            ('Vehicle', car), ('Plate No.', plate()),
            ('Cover type', pk_word(c, 'motor', pick(['Comprehensive Motor', 'Motor Comprehensive (Agency Repair)', 'Motor - Comprehensive']))),
            ('Policy expiry date', lab_date(c, 'renews_on', due, pick(['d/m/Y', 'd-Mon-Y', 'd Mon Y']))),
            ('Insured value', lab_money(c, 'sum_insured_minor', 'AED', value, 'aed', cur_key=False))]
    if R.random() < 0.5:
        rows.append(('Last year premium', money('AED', prem + amt(80, 400, frac=True), 'aed')))
        c.tags.append('two_amounts')
    rows.append(('Renewal premium (incl. 5% VAT)', lab_money(c, 'premium_minor', 'AED', prem, pick(['aed', 'aed_tight']))))
    name = person()
    inner = (f'<p>Dear {name},</p><p>Your motor policy with {short(i)} is coming up for '
             'renewal. Renew before the expiry date to stay covered and keep your '
             'no claims discount.</p>' + html_rows(rows) +
             '<p><a href="https://example.invalid/renew">Renew now</a> or call 800 '
             f'{digits(4)}.</p><p>{footer_ae(i)}</p>')
    c.frm = sender(i, 'renewals')
    c.subject = pick([f'Your motor insurance renewal - {car}',
                      f'Renewal reminder: policy {no}',
                      'Time to renew your car insurance'])
    c.body = html_wrap(inner, short(i))
    c.tags += ['html', 'table']


def pk_word(c, kind, word, alt=None):
    pk(c, kind, word, alt)
    return word


def r_in_health_notice(c, rd):
    i = ins(pick(['hdfcergo', 'star', 'niva', 'care', 'abhi', 'manipal', 'tataaig']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('IN')
    due = rd + dt.timedelta(days=R.randint(7, 45))
    si = pick([300000, 500000, 1000000, 1500000, 2500000, 5000000]) * 100
    net = amt(9000, 42000)
    gst = round(net * 0.18 / 100) * 100
    total = net + gst
    plan = pick(['Optima Secure', 'Family Health Optima', 'ReAssure 2.0', 'Care Supreme',
                 'Activ One', 'ProHealth Prime', 'Medicare Premier'])
    name = person()
    si_txt = lab_money(c, 'sum_insured_minor', 'INR', si, 'rupee', cur_key=False) \
        if R.random() < 0.5 else lakh_words(si)
    c.lab('sum_insured_minor', si, si_txt)
    style = pick(['dth Month Y', 'd-Mon-Y', 'd/m/Y'])
    grace = ''
    if R.random() < 0.5:
        grace = (f'\nA grace period of 30 days is available till '
                 f'{fdate(due + dt.timedelta(days=30), style)}, but claims are not '
                 'payable for illnesses that begin during the grace period.')
        c.tags.append('two_dates')
    pk_word(c, 'health', pick(['health insurance policy', 'Health Insurance', 'health policy']))
    lines = [
        f'Dear {name},', '',
        f'Greetings from {short(i)}!', '',
        f'Your {c.ev["policy_kind"]} {plan} (Policy No. {lab_last4(c, no, l4)}) is due for renewal on '
        f'{lab_date(c, "renews_on", due, style)}.{grace}', '',
        f'Sum Insured: {si_txt}',
        f'Members covered: {name.split()[0]}, {pick(FIRST)}, {pick(FIRST)}', '',
        'Premium details',
        f'  Base premium      : {money("INR", net, "rs_dot")}',
        f'  GST @ 18%         : {money("INR", gst, "rs_dot")}',
        f'  Total payable     : {lab_money(c, "premium_minor", "INR", total, "rs_dot")}', '',
        'Renew online in 2 minutes, or pay through any of our branches. Ignore if already paid.',
        '', sig_in(i), '', footer_in(i)]
    c.frm = sender(i)
    c.subject = pick([f'Renewal Notice - Policy No. {no}', f'{short(i)}: your policy renewal is due',
                      f'Reminder: Renew your {plan} policy'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'premium_breakup'] + (['lakh_words'] if 'akh' in si_txt or 'Lac' in si_txt or 'rore' in si_txt or 'Cr' in si_txt else [])


def r_sms_in_motor(c, rd):
    i = ins(pick(['icicilombard', 'hdfcergo', 'bajajgen', 'digit', 'tataaig', 'royal', 'iffco']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('IN')
    due = rd + dt.timedelta(days=R.randint(3, 25))
    prem = amt(700, 2600) if R.random() < 0.6 else amt(5000, 19000)
    w = pick(['Two Wheeler', 'Bike', 'Car', 'Private Car', 'Motor'])
    pk(c, 'motor', w)
    m = masked(no, l4, pick(['x', 'star']))
    lab_last4(c, m, l4)
    d = lab_date(c, 'renews_on', due, pick(['d-Mon-y', 'd/m/y', 'd-m-Y', 'd Mon Y']))
    p = lab_money(c, 'premium_minor', 'INR', prem, pick(['rs_slash', 'rs_plain', 'rupee']))
    vno = reg_in()
    body = pick([
        f'Dear Customer, your {w} policy {m} for {vno} with {short(i)} expires on {d}. Renew now @ {p} at https://example.invalid/r/{digits(5)} . Ignore if renewed.',
        f'{short(i)}: {w} Insurance {m} ({vno}) is expiring on {d}. Renewal premium {p}. Pay via link https://example.invalid/{digits(6)} T&C',
        f'Reminder! {w} policy no {m} expires {d}. Renew for {p} & keep your NCB. -{short(i)}',
    ])
    c.frm = pick(['AD-', 'VM-', 'JD-', 'BP-']) + i['key'].upper()[:6]
    c.subject = ''
    c.body = body
    c.tags += ['sms', 'plain', 'two_wheeler' if w in ('Two Wheeler', 'Bike') else 'car']


def r_life_due(c, rd):
    i = ins(pick(['lic', 'lic', 'sbilife', 'tataaia', 'kotaklife']))
    base(c, i, 'renewal_due')
    no = nz_digits(9)
    l4 = no[-4:]
    due = rd + dt.timedelta(days=R.randint(5, 30))
    style = pick(['d/m/Y', 'd-m-Y'])
    prem = amt(6000, 52000, frac=True)
    mode = pick(['YLY', 'HLY', 'QLY'])
    plan, kind = pick([('New Endowment Plan (914)', 'life_savings'), ('Tech Term (954)', 'life_term'),
                       ('Jeevan Labh (936)', None), ('Bima Jyoti (960)', None)])
    word = 'Endowment' if kind == 'life_savings' else ('Term' if kind else None)
    if kind:
        pk(c, kind, word)
    hindi = R.random() < 0.6
    lines = []
    if hindi:
        lines += ['प्रिय पॉलिसीधारक,', 'आपकी पॉलिसी का प्रीमियम देय है। कृपया समय पर भुगतान करें।', '']
        c.tags.append('hindi')
    lines += [
        'Dear Policyholder,', '',
        'PREMIUM DUE NOTICE', '',
        colon_rows([
            ('Policy No', lab_last4(c, no, l4)),
            ('Name', person().upper()),
            ('Plan/Term', f'{plan} / {R.choice([15, 20, 21, 25])}'),
            ('Mode', mode),
            ('FUP', f'{due.month:02d}/{due.year}'),
            ('Due Date', lab_date(c, 'renews_on', due, style)),
            ('Instalment Premium', lab_money(c, 'premium_minor', 'INR', prem, pick(['rs_dot', 'inr']))),
            ('Late fee if paid after grace', 'as applicable'),
            ('Days of grace up to', fdate(due + dt.timedelta(days=30), style)),
        ]), '',
        'Pay online through the customer portal, UPI or at any branch. Please ignore if already paid.',
        '', sig_in(i)]
    c.frm = sender(i, 'premiumnotice')
    c.subject = pick([f'Premium Due Notice for Policy {no}', 'Premium due reminder', 'प्रीमियम देय सूचना / Premium Due'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'life', 'two_dates']


def r_aggregator_quotes(c, rd):
    agg = pick([('Policybazaar', 'policybazaar.com'), ('InsuranceDekho', 'insurancedekho.com'),
                ('Coverfox', 'coverfox.com'), ('RenewBuy', 'renewbuy.com')])
    i = ins(pick(['hdfcergo', 'icicilombard', 'bajajgen', 'tataaig', 'royal', 'chola', 'zkotak']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('IN')
    due = rd + dt.timedelta(days=R.randint(4, 20))
    prem = amt(6500, 21000)
    car = pick(CARS_IN)
    others = [k for k in ['digit', 'acko', 'iffco', 'sbigen', 'united', 'oriental'] if k != i['key']]
    R.shuffle(others)
    qrows = '\n'.join(f'  {short(ins(k)):<22} {money("INR", prem - amt(300, 4000), "rupee")}' for k in others[:3])
    w = pick(['Car Insurance', 'car insurance', 'Private Car Package policy'])
    pk(c, 'motor', w)
    body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Your {w} for {car} ({reg_in()}) with {short(i)} expires on '
        f'{lab_date(c, "renews_on", due, pick(["d Mon Y", "dth Mon Y", "Mon d, Y"]))}.',
        f'Policy no. ending {lab_last4(c, l4, l4)}', '',
        f'Renewal premium with your current insurer: {lab_money(c, "premium_minor", "INR", prem, "rupee")}', '',
        'Prices we found for you today (incl. GST):', qrows, '',
        'Your No Claim Bonus of 35% carries over to any insurer.', '',
        f'Team {agg[0]}', f'{agg[0]} Insurance Brokers Pvt. Ltd. | IRDAI Broking Licence No. {R.randint(100, 999)}'])
    c.frm = f'{agg[0]} <renewals@{agg[1]}>'
    c.subject = pick(['Your car policy expires soon', f'{car}: renew before {fdate(due, "d Mon Y")}',
                      'Compare and renew your car insurance'])
    c.body = body
    c.tags += ['plain', 'broker', 'other_quotes']


def r_takaful_arabic(c, rd):
    i = ins(pick(['takemarat', 'adntc', 'salama', 'watania', 'methaq']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('AE', 'hlt')
    due = rd + dt.timedelta(days=R.randint(8, 40))
    prem = amt(1800, 9500, frac=True)
    ds = fdate(due, 'd/m/Y')
    c.lab('renews_on', iso(due), ds)
    w = pick(['Health Takaful', 'Medical Takaful', 'health takaful'])
    pk(c, 'health', w)
    p = lab_money(c, 'premium_minor', 'AED', prem, pick(['aed', 'aed_after']))
    lab_last4(c, no, l4)
    body = '\n'.join([
        'عزيزي العميل،',
        f'نود تذكيركم بأن وثيقة التكافل الصحي رقم {no} تنتهي بتاريخ {ds}.',
        'يرجى التجديد قبل تاريخ الانتهاء لضمان استمرار التغطية.', '',
        '---', '',
        'Dear Participant,', '',
        f'Your {w} certificate No. {no} expires on {ds}.',
        f'Renewal contribution: {p} (VAT inclusive)',
        f'Members: {R.randint(1, 5)}  |  Network: {pick(["Gold", "Silver", "Premier", "Essential"])}', '',
        'Renew through our app or reply to this e-mail and our team will call you.', '',
        sig_in(i), footer_ae(i)])
    c.frm = sender(i)
    c.subject = pick(['تجديد وثيقة التكافل الصحي | Health Takaful renewal', f'Renewal due - {no}'])
    c.body = body
    c.tags += ['plain', 'takaful', 'arabic', 'contribution']


def r_ulip_ecs(c, rd):
    i = ins(pick(['hdfclife', 'iprulife', 'axismax', 'bajajlife', 'canhsbc', 'pnbmet']))
    base(c, i, 'renewal_due')
    no = nz_digits(8)
    l4 = no[-4:]
    due = rd + dt.timedelta(days=R.randint(3, 20))
    prem = amt(2000, 15000)
    acct = digits(4)
    plan = pick(['Click 2 Invest', 'Signature', 'Smart Wealth Plan', 'Fortune Pro', 'Invest 4G'])
    w = pick(['ULIP', 'Unit Linked Insurance Plan'])
    pk(c, 'life_savings', w)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'This is to inform you that the renewal premium of '
        f'{lab_money(c, "premium_minor", "INR", prem, pick(["rs_dot", "inr", "rupee_dec"]))} for your policy '
        f'{lab_last4(c, no, l4)} ({short(i)} {plan} - {w}) falls due on '
        f'{lab_date(c, "renews_on", due, pick(["d-Mon-Y", "d/m/Y", "Month d, Y"]))}.', '',
        f'The amount will be debited from your bank account XXXXXX{acct} through NACH on the due date. '
        'Please keep sufficient balance to avoid a bounce charge.', '',
        f'Fund value as on {fdate(rd - dt.timedelta(days=1), "d-Mon-Y")}: {money("INR", amt(80000, 900000, frac=True), "rs_dot")}', '',
        sig_in(i), '', footer_in(i)])
    c.frm = sender(i, 'service')
    c.subject = pick(['Renewal premium due - auto debit', f'Premium due for policy {no}', 'Your premium is due soon'])
    c.body = body
    c.tags += ['plain', 'ulip', 'autodebit', 'account_last4', 'two_amounts']


def r_travel_annual(c, rd):
    i = ins(pick(['gig', 'orient', 'qic', 'liva']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('AE')
    due = rd + dt.timedelta(days=R.randint(10, 30))
    prem = amt(280, 1100, frac=True)
    w = pick(['Annual Multi-Trip Travel', 'annual travel insurance', 'Travel (Annual Multi Trip)'])
    pk(c, 'travel', w)
    body = '\n'.join([
        f'Hello {pick(FIRST)},', '',
        f'Your {w} policy {lab_last4(c, no, l4)} ends on {lab_date(c, "renews_on", due, pick(["d Month Y", "Month d, Y", "d-Mon-Y"]))}.',
        'Planning a winter trip? Renew today so every journey next year is covered, worldwide excluding USA/Canada.', '',
        f'Renewal price: {lab_money(c, "premium_minor", "AED", prem)}',
        'Medical expenses limit: USD 500,000 per trip', '',
        f'{short(i)} Travel Team'])
    c.frm = sender(i, 'travel')
    c.subject = 'Your annual travel cover ends soon'
    c.body = body
    c.tags += ['plain']


def r_home_ae(c, rd):
    i = ins(pick(['orient', 'sukoon', 'adnic', 'gig', 'dubins']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('AE', pick(['plain', 'dash']))
    due = rd + dt.timedelta(days=R.randint(12, 40))
    prem = amt(320, 1900, frac=True)
    si = amt(60, 400) * 1000
    w = pick(['Home Contents', 'Home Insurance', 'home insurance', 'Home (Building & Contents)'])
    pk(c, 'home', w)
    rows = [('Policy', lab_last4(c, no, l4)), ('Product', w),
            ('Location', f'Apt {R.randint(101, 2405)}, {pick(["JLT Cluster", "Al Nahda 2", "Dubai Marina", "Al Reem Island", "Muwaileh"])}'),
            ('Sum insured', lab_money(c, 'sum_insured_minor', 'AED', si, 'aed_nodec', cur_key=False)),
            ('Expiry', lab_date(c, 'renews_on', due, pick(['d/m/Y', 'd-MON-Y']))),
            ('Renewal premium', lab_money(c, 'premium_minor', 'AED', prem, pick(['aed', 'dhs'])))]
    tbl = dotted(rows) if R.random() < 0.5 else colon_rows(rows)
    if '....' in tbl:
        c.tags.append('dotted_leaders')
    c.body = '\n'.join([f'Dear {person()},', '', 'Your home policy is due for renewal. Details below.', '',
                        tbl, '', 'To make changes to the sum insured, reply to this mail before renewal.', '',
                        sig_in(i), footer_ae(i)])
    c.frm = sender(i)
    c.subject = pick(['Home insurance renewal notice', f'Policy {no} - renewal'])
    c.tags += ['plain']


def r_reply_thread(c, rd):
    i = ins(pick(['care', 'niva', 'hdfcergo', 'sukoon', 'orient', 'adnic']))
    base(c, i, 'renewal_due')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    due = rd + dt.timedelta(days=R.randint(5, 25))
    prem = amt(9000, 38000) if cur == 'INR' else amt(1500, 7800, frac=True)
    cust = person()
    agent = person()
    w = pick(['health policy', 'medical insurance', 'Health Insurance'])
    pk(c, 'health', w)
    q = '\n'.join([f'Hi, my {w.lower()} {no} is expiring soon. Can you share the renewal premium if I keep',
                   'the same plan? Also, can I add my mother? Thanks,', cust.split()[0]])
    body = '\n'.join([
        f'Dear {cust},', '',
        'Thank you for writing to us.', '',
        f'Your {w} (Policy No: {lab_last4(c, no, l4)}) is due for renewal on '
        f'{lab_date(c, "renews_on", due, pick(["d-Mon-Y", "d/m/Y", "dth Month Y"]))}. The renewal premium for the '
        f'same plan and members is {lab_money(c, "premium_minor", cur, prem)}.', '',
        'Adding a new member needs a proposal form and may need a medical check up; we can add her at '
        'renewal once the form is approved.', '',
        f'Regards,\n{agent}\nCustomer Relations, {short(i)}', '',
        f'On {fdate(rd - dt.timedelta(days=1), "d Mon Y")}, {cust} <{cust.split()[0].lower()}.{digits(2)}@example.com> wrote:',
        quote(q)])
    c.frm = sender(i, 'customerservice', f'{agent} ({short(i)})')
    c.subject = f'RE: Renewal premium for policy {no}'
    c.body = body
    c.tags += ['plain', 'reply', 'agent']


def r_app_digest(c, rd):
    i = ins(pick(['acko', 'digit', 'sukoon', 'icicilombard']))
    base(c, i, 'renewal_due')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    due = rd + dt.timedelta(days=R.randint(6, 30))
    prem = amt(3000, 16000) if cur == 'INR' else amt(900, 3800, frac=True)
    w = pick(['Car policy', 'Bike policy', 'car insurance'])
    pk(c, 'motor', w)
    m = masked(no, l4, 'dots')
    body = '\n'.join([
        f'Your updates from the {short(i)} app', '=' * 32, '',
        f'[{fdate(rd - dt.timedelta(days=2), "d Mon")}] Wellness: you walked 41,203 steps this week. Keep going!',
        f'[{fdate(rd - dt.timedelta(days=1), "d Mon")}] Tip: download your e-card for cashless claims.',
        f'[{fdate(rd, "d Mon")}] Renewal due: {w} {lab_last4(c, m, l4)} expires on '
        f'{lab_date(c, "renews_on", due, pick(["d Mon Y", "Mon d, Y"]))}. Renew at '
        f'{lab_money(c, "premium_minor", cur, prem, "rupee" if cur == "INR" else "aed")} in one tap.',
        f'[{fdate(rd, "d Mon")}] Refer a friend and get {money(cur, 50000 if cur == "INR" else 10000, "rupee" if cur == "INR" else "aed_nodec")} off.',
        '', 'Open the app to see all notifications.', 'You are receiving this digest because notifications are on.'])
    c.frm = sender(i, 'notifications', f'{short(i)} App')
    c.subject = 'Your notification digest'
    c.body = body
    c.tags += ['plain', 'app_digest']


def r_ci_pa(c, rd):
    i = ins(pick(['hdfcergo', 'icicilombard', 'tataaig', 'manipal', 'star', 'sbigen']))
    base(c, i, 'renewal_due')
    no, l4 = policy_no('IN')
    due = rd + dt.timedelta(days=R.randint(10, 40))
    prem = amt(900, 7500)
    w = pick(['Critical Illness', 'Personal Accident', 'critical illness'])
    pk(c, 'health', w, 'other')
    si = pick([500000, 1000000, 2000000, 2500000]) * 100
    si_txt = lakh_words(si, 'rs')
    c.lab('sum_insured_minor', si, si_txt)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {w} Insurance policy number {lab_last4(c, no, l4)} is due for renewal.', '',
        dotted([('Cover amount', si_txt),
                ('Renewal due date', lab_date(c, 'renews_on', due, pick(['d-Mon-Y', 'd.m.Y', 'dth Month Y']))),
                ('Premium payable', lab_money(c, 'premium_minor', 'INR', prem, pick(['rs_slash', 'inr', 'rs_dot'])))]),
        '', 'Lump sum benefit on first diagnosis or accident as per policy wording.', '', sig_in(i), footer_in(i)])
    c.frm = sender(i)
    c.subject = f'{w} policy renewal reminder'
    c.body = body
    c.tags += ['plain', 'dotted_leaders', 'lakh_words']


# ------------------------------------------------------------ premium paid
def p_pdf_receipt_gst(c, rd):
    i = ins(pick(['hdfcergo', 'icicilombard', 'bajajgen', 'newindia', 'united', 'oriental', 'sbigen', 'iffco']))
    base(c, i, 'premium_paid')
    no, l4 = policy_no('IN')
    paid = rd - dt.timedelta(days=R.randint(0, 3))
    net = amt(4000, 38000)
    cg = round(net * 0.09 / 100) * 100
    total = net + 2 * cg
    prod, kind, word = pick([('Private Car Package Policy', 'motor', 'Private Car'),
                             ('Two Wheeler Package Policy', 'motor', 'Two Wheeler'),
                             ('Health Companion Policy', 'health', 'Health'),
                             ('Family Floater Health Policy', 'health', 'Health'),
                             ('Standard Fire and Special Perils (Home)', 'home', 'Home')])
    pk(c, kind, word)
    start = paid + dt.timedelta(days=R.randint(0, 5))
    end = year_end(start)
    st = pick(['d/m/Y', 'd-m-Y', 'd.m.Y'])
    lines = [
        f'{i["name"].upper()}',
        f'Regd. Office: {R.randint(1, 99)}, {pick(["Nariman Point", "Nungambakkam", "Connaught Place", "Lower Parel"])}',
        f'GSTIN: 27AA{pick("ABCDE")}{digits(4)}{pick("ABCDE")}1Z{R.randint(1, 9)}', '',
        '                    PREMIUM RECEIPT', '',
        f'Receipt No.  {R.randint(10, 99)}{digits(8)}        Receipt Date   {lab_date(c, "paid_on", paid, st)}',
        f'Policy No.   {lab_last4(c, no, l4)}',
        f'Product      {prod}',
        f'Period       {lab_date(c, "start_on", start, st)}   to   {lab_date(c, "renews_on", end, st)}',
        f'Received from  {person().upper()}', '',
        'Particulars                                Amount (Rs.)',
        '-' * 56,
        f'Net Premium                                {money("INR", net, "inr_bare")}',
        f'CGST @ 9%                                  {money("INR", cg, "inr_bare")}',
        f'SGST @ 9%                                  {money("INR", cg, "inr_bare")}',
        '-' * 56,
        f'Total Premium Received                     {money("INR", total, "inr_bare")}',
        f'Rupees {pick(["in words as per original receipt", "(amount in words printed on original)"])}',
        f'Mode: {pick(["Online - Payment Gateway", "UPI", "Credit Card", "Net Banking"])}   Txn Ref: {pick("ABCDEFG")}{digits(11)}',
        '', 'This is a computer generated receipt and does not require signature.', '',
        f'Page 1 of 1', footer_in(i)]
    total_txt = money('INR', total, 'inr_bare')
    c.lab('premium_minor', total, total_txt)
    c.lab('currency', 'INR', 'Rs.')
    c.frm = sender(i, 'receipts')
    c.subject = pick([f'Premium receipt for policy {no}', 'Your premium receipt', 'Payment receipt - thank you'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'pdf_text', 'gst_split', 'columns']


def p_bank_sms_autodebit(c, rd):
    bank = pick([('HDFC Bank', 'HDFCBK'), ('SBI', 'SBIINB'), ('ICICI Bank', 'ICICIB'), ('Axis Bank', 'AXISBK'), ('Kotak Bank', 'KOTAKB')])
    i = ins(pick(['sbilife', 'hdfclife', 'iprulife', 'lic', 'axismax', 'tataaia', 'star', 'niva']))
    base(c, i, 'premium_paid')
    no = nz_digits(pick([8, 9, 10]))
    l4 = no[-4:]
    paid = rd
    prem = amt(1200, 25000, frac=True)
    acct = digits(4)
    st = pick(['d-m-y', 'd/m/y', 'd-Mon-y', 'd-m-Y'])
    if st == 'd-m-y':
        ds = f'{paid.day:02d}-{paid.month:02d}-{paid.year % 100:02d}'
        c.lab('paid_on', iso(paid), ds)
    else:
        ds = lab_date(c, 'paid_on', paid, st)
    p = lab_money(c, 'premium_minor', 'INR', prem, pick(['rs_dec_nospace', 'inr', 'rs_dot']))
    insname = pick([short(i), short(i).upper()])
    m = pick([no, 'XXXX' + l4, '...' + l4])
    lab_last4(c, m, l4)
    bal = money('INR', amt(5000, 300000, frac=True), 'rs_dec_nospace')
    c.body = pick([
        f'{p} debited from A/c XX{acct} on {ds} towards {insname} premium Pol {m} via NACH. Avl Bal {bal}. Not you? Call 1800{digits(7)} -{bank[0]}',
        f'Dear Customer, your a/c no. XXXXXXXX{acct} is debited for {p} on {ds} (SI/ECS: {insname} Policy {m}). Available balance: {bal}',
        f'Txn of {p} on {ds} from A/c **{acct} to {insname} for policy {m} is successful. Bal {bal} -{bank[0]}',
    ])
    c.frm = f'{pick(["VK", "AX", "JM", "BZ"])}-{bank[1]}'
    c.subject = ''
    c.tags += ['sms', 'plain', 'bank_alert', 'autodebit', 'balance_amount', 'account_last4']


def p_ae_payment_html(c, rd):
    i = ins(pick(['orient', 'sukoon', 'gig', 'adnic', 'dubins', 'union', 'alain', 'nlgic']))
    base(c, i, 'premium_paid')
    no, l4 = policy_no('AE')
    paid = rd
    net = amt(600, 6000)
    vat = round(net * 0.05)
    total = net + vat
    kind, word = pick([('motor', 'Motor'), ('health', 'Medical'), ('home', 'Home'), ('travel', 'Travel')])
    pk(c, kind, word)
    rows = [('Policy no.', lab_last4(c, no, l4)), ('Product', f'{word} Insurance'),
            ('Transaction ID', f'TXN{digits(12)}'),
            ('Payment date', lab_date(c, 'paid_on', paid, pick(['d/m/Y', 'd-Mon-Y', 'd Mon Y']))),
            ('Premium', money('AED', net, 'aed')), ('VAT (5%)', money('AED', vat, 'aed')),
            ('Total paid', lab_money(c, 'premium_minor', 'AED', total, 'aed')),
            ('Card', f'Visa ****{digits(4)}')]
    inner = (f'<h2>Payment confirmation</h2><p>Dear {person()},</p><p>Thank you. We have received '
             'your payment.</p>' + html_rows(rows) + f'<p>{footer_ae(i)}</p>')
    c.frm = sender(i, 'payments')
    c.subject = pick(['Payment received - thank you', f'Payment confirmation for {no}', 'Receipt for your payment'])
    c.body = html_wrap(inner, short(i), '#7a1f3d')
    c.tags += ['html', 'table', 'vat_breakdown']


def p_life_receipt(c, rd):
    i = ins(pick(['lic', 'lic', 'hdfclife', 'kotaklife', 'canhsbc']))
    base(c, i, 'premium_paid')
    no = nz_digits(9)
    l4 = no[-4:]
    paid = rd - dt.timedelta(days=R.randint(0, 2))
    mode = pick([('Half-Yearly', 6), ('Yearly', 12), ('Quarterly', 3)])
    nxt = add_months(paid.replace(day=min(paid.day, 28)), mode[1])
    prem = amt(5000, 60000, frac=True)
    st = pick(['d/m/Y', 'd-Mon-Y'])
    hindi = R.random() < 0.5
    lines = (['प्रीमियम भुगतान की पावती', ''] if hindi else []) + [
        'PREMIUM PAID ACKNOWLEDGEMENT', '',
        colon_rows([('Policy Number', lab_last4(c, no, l4)),
                    ('Policyholder', person()),
                    ('Amount Received', lab_money(c, 'premium_minor', 'INR', prem, pick(['rs_dot', 'inr', 'rupee_dec']))),
                    ('Date of Payment', lab_date(c, 'paid_on', paid, st)),
                    ('Mode of Premium', mode[0]),
                    ('Next Due Date', lab_date(c, 'renews_on', nxt, st)),
                    ('Transaction No', f'{pick("PQRS")}{digits(10)}')]),
        '', 'Please preserve this acknowledgement for your records. Final receipt will be available in the customer portal.',
        '', sig_in(i)]
    if hindi:
        c.tags.append('hindi')
    c.frm = sender(i, 'ecs')
    c.subject = pick(['Premium paid acknowledgement', f'Premium received - Policy {no}'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'life', 'next_due']


def p_broker_ae(c, rd):
    agg = pick([('Policybazaar.ae', 'policybazaar.ae'), ('Yallacompare', 'yallacompare.com'), ('InsuranceMarket.ae', 'insurancemarket.ae')])
    i = ins(pick(['orient', 'gig', 'sukoon', 'adntc', 'watania', 'tokio', 'qic', 'salama']))
    base(c, i, 'premium_paid')
    prem = amt(900, 4200, frac=True)
    w = pick(['Comprehensive Car Insurance', 'Third Party Car Insurance', 'car insurance'])
    pk(c, 'motor', w)
    paid = rd
    body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'We\'ve received your payment of {lab_money(c, "premium_minor", "AED", prem, pick(["aed", "aed_tight"]))} for your {w} with {short(i)}.',
        f'Payment date: {lab_date(c, "paid_on", paid, pick(["d Mon Y", "d/m/Y"]))}',
        f'Reference: PB{digits(9)}', '',
        'Your policy documents will be shared by e-mail within 2 working hours once the insurer issues the policy.',
        'Keep your Emirates ID and Mulkiya handy in case the insurer needs to verify.', '',
        f'Team {agg[0]}', f'{agg[0]} is a licensed insurance broker regulated by the CBUAE.'])
    c.frm = f'{agg[0]} <noreply@{agg[1]}>'
    c.subject = pick(['Payment received', 'We have received your payment', 'Thanks for your payment'])
    c.body = body
    c.tags += ['plain', 'broker', 'no_policy_number']


def p_instalment(c, rd):
    i = ins(pick(['niva', 'care', 'abhi', 'hdfcergo', 'iprulife', 'hdfclife']))
    base(c, i, 'premium_paid')
    no, l4 = policy_no('IN', pick(['plain8', 'plain10', 'dash']))
    paid = rd
    prem = amt(900, 4500)
    nxt = add_months(paid, 1)
    kind = 'health' if i['key'] in ('niva', 'care', 'abhi', 'hdfcergo') else None
    if kind:
        pk(c, 'health', 'health insurance')
    st = pick(['d Mon Y', 'd-Mon-Y', 'dth Mon Y'])
    body = '\n'.join([
        f'Dear {person()},', '',
        f'We have received your monthly instalment of {lab_money(c, "premium_minor", "INR", prem, pick(["rupee", "rs_slash"]))} '
        f'on {lab_date(c, "paid_on", paid, st)} for your {"health insurance " if kind else ""}policy {lab_last4(c, no, l4)}.', '',
        f'Next instalment due on: {lab_date(c, "renews_on", nxt, st)}', f'Instalments paid this year: {R.randint(2, 11)} of 12', '',
        'Thank you for staying protected.', sig_in(i)])
    c.frm = sender(i)
    c.subject = pick(['Monthly premium received', 'Instalment received - thank you'])
    c.body = body
    c.tags += ['plain', 'monthly', 'instalment', 'next_due']


def p_forward(c, rd):
    i = ins(pick(['star', 'care', 'tataaig', 'icicilombard', 'sukoon', 'daman', 'orient']))
    base(c, i, 'premium_paid')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    paid = rd - dt.timedelta(days=R.randint(1, 6))
    prem = amt(8000, 45000) if cur == 'INR' else amt(1500, 12000, frac=True)
    st = pick(['d/m/Y', 'd-Mon-Y', 'Month d, Y'])
    pk(c, 'health', pick(['Health', 'Medical']))
    inner = '\n'.join([
        f'Dear Customer,', '',
        f'We acknowledge receipt of {lab_money(c, "premium_minor", cur, prem)} towards {c.ev["policy_kind"]} Insurance Policy '
        f'No. {lab_last4(c, no, l4)} on {lab_date(c, "paid_on", paid, st)}.', '',
        f'Receipt number: {pick("RS")}{digits(10)}', '', sig_in(i)])
    who = person()
    c.body = '\n'.join([
        pick(['FYI - for the tax file.', 'Keep this for our records pls', 'Sharing the receipt. Can you add it to Pulse?']),
        '', who.split()[0], '',
        fwd_header(sender(i, 'receipts'), fdate(paid, 'Mon d, Y') + ' at 10:14 AM', 'Premium Receipt', f'{who.split()[0].lower()}@example.com'),
        inner])
    c.frm = f'{who} <{who.split()[0].lower()}.{digits(3)}@example.com>'
    c.subject = 'Fwd: Premium Receipt'
    c.tags += ['plain', 'forward']


def p_usd_offshore(c, rd):
    i = ins(pick(['zil', 'metlifeae', 'zil']))
    base(c, i, 'premium_paid')
    no = f'{pick(["ZIL", "VST", "ML"])}{digits(3)}{digits(4)}'
    l4 = no[-4:]
    paid = rd
    prem = amt(500, 3000)
    nxt = add_months(paid, 3)
    w = pick(['savings plan', 'Savings Plan', 'regular savings plan'])
    pk(c, 'life_savings', w)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Thank you for your contribution to your {w}.', '',
        colon_rows([('Plan number', lab_last4(c, no, l4)),
                    ('Premium received', lab_money(c, 'premium_minor', 'USD', prem, pick(['usd', 'us_dollar']))),
                    ('Received on', lab_date(c, 'paid_on', paid, pick(['d Month Y', 'd-Mon-Y']))),
                    ('Premium frequency', 'Quarterly'),
                    ('Next premium due', lab_date(c, 'renews_on', nxt, pick(['d Month Y', 'd-Mon-Y'])))]),
        '', 'Your plan values are updated weekly in the online portal.', '', sig_in(i), footer_ae(i)])
    c.frm = sender(i, 'policyservicing')
    c.subject = 'Premium received - thank you'
    c.body = body
    c.tags += ['plain', 'usd', 'offshore_plan', 'foreign_currency']


def p_tamil_sms(c, rd):
    i = ins(pick(['star', 'newindia', 'united', 'royal', 'lic']))
    base(c, i, 'premium_paid')
    no = nz_digits(pick([8, 10, 14]))
    l4 = no[-4:]
    prem = amt(3000, 28000)
    paid = rd
    ds = lab_date(c, 'paid_on', paid, pick(['d/m/Y', 'd-m-Y']))
    p = lab_money(c, 'premium_minor', 'INR', prem, pick(['rs_dec_nospace', 'rs_slash']))
    lab_last4(c, no, l4)
    c.body = (f'அன்புள்ள வாடிக்கையாளரே, உங்கள் பாலிசி {no} க்கான பிரீமியம் பெறப்பட்டது. நன்றி. '
              f'Premium of {p} received for Policy {no} on {ds}. Thank you -{short(i)}')
    c.frm = f'{pick(["VM", "AD"])}-{i["key"].upper()[:6]}'
    c.subject = ''
    c.tags += ['sms', 'plain', 'tamil']


def p_upi_aggregator(c, rd):
    agg = pick([('Turtlemint', 'turtlemint.com'), ('InsuranceDekho', 'insurancedekho.com'), ('Policybazaar', 'policybazaar.com')])
    i = ins(pick(['digit', 'acko', 'bajajgen', 'icicilombard', 'royal']))
    base(c, i, 'premium_paid')
    prem = amt(700, 3200)
    paid = rd
    w = pick(['Two Wheeler Insurance', 'Bike Insurance', 'two-wheeler policy'])
    pk(c, 'motor', w)
    body = '\n'.join([
        'Payment Successful \u2714', '',
        f'Amount paid        {lab_money(c, "premium_minor", "INR", prem, "rupee")}',
        f'Paid on            {lab_date(c, "paid_on", paid, pick(["d Mon Y", "dth Mon Y"]))}, {R.randint(1, 12)}:{R.randint(10, 59)} {pick(["AM", "PM"])}',
        'Payment mode       UPI',
        f'UPI Ref No         {nz_digits(12)}',
        f'Insurer            {short(i)}',
        f'Product            {w}',
        f'Vehicle            {pick(BIKES_IN)} | {reg_in()}', '',
        'Your policy PDF will be e-mailed to you by the insurer shortly. Need help? Chat with us on the app.', '',
        f'{agg[0]} | IRDAI Licence No. {R.randint(100, 999)}'])
    c.frm = f'{agg[0]} <payments@{agg[1]}>'
    c.subject = pick(['Payment successful', f'Payment of {money("INR", prem, "rupee")} successful'])
    c.body = body
    c.tags += ['plain', 'broker', 'columns', 'no_policy_number']


def p_renewal_paid_ae(c, rd):
    i = ins(pick(['daman', 'sukoon', 'orient', 'adnic', 'methaq']))
    base(c, i, 'premium_paid', 'policy_issued')
    no, l4 = policy_no('AE')
    prem = amt(2000, 15000, frac=True)
    start = rd + dt.timedelta(days=R.randint(1, 10))
    end = year_end(start)
    st = pick(['d/m/Y', 'd Mon Y'])
    pk(c, 'health', pick(['health insurance', 'medical insurance']))
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Thank you for renewing your {c.ev["policy_kind"]} with us. We have received '
        f'{lab_money(c, "premium_minor", "AED", prem)}.', '',
        f'Policy number: {lab_last4(c, no, l4)}',
        f'New period: {lab_date(c, "start_on", start, st)} - {lab_date(c, "renews_on", end, st)}', '',
        'Your updated member cards are available in the app.', sig_in(i)])
    c.frm = sender(i)
    c.subject = 'Thank you for renewing'
    c.body = body
    c.tags += ['plain', 'renewed']


# ------------------------------------------------------------ policy issued
def i_welcome_health(c, rd):
    i = ins(pick(['niva', 'care', 'star', 'abhi', 'manipal', 'hdfcergo', 'icicilombard']))
    base(c, i, 'policy_issued', 'premium_paid')
    no, l4 = policy_no('IN')
    start = rd + dt.timedelta(days=R.randint(0, 3))
    end = year_end(start, pick([1, 1, 2, 3]))
    si = pick([500000, 1000000, 2000000, 10000000]) * 100
    prem = amt(12000, 60000)
    plan = pick(['ReAssure 2.0', 'Care Supreme', 'Activ Fit', 'Sarvah Param', 'Optima Secure', 'Elevate'])
    st = pick(['d/m/Y', 'd-Mon-Y', 'dth Month Y'])
    si_txt = money('INR', si, 'rupee') if R.random() < 0.5 else lakh_words(si)
    c.lab('sum_insured_minor', si, si_txt)
    pk(c, 'health', 'health insurance')
    html_mode = R.random() < 0.4
    rows = [('Policy Number', lab_last4(c, no, l4)), ('Plan', plan),
            ('Policy Period', f'{lab_date(c, "start_on", start, st)} to {lab_date(c, "renews_on", end, st)}'),
            ('Sum Insured', si_txt),
            ('Premium Paid (incl. GST)', lab_money(c, 'premium_minor', 'INR', prem, pick(['rupee', 'rs_dot']))),
            ('Insured Members', f'{R.randint(1, 4)}')]
    intro = (f'Welcome to the {short(i)} family! Your health insurance policy has been issued and your '
             'policy kit is attached.')
    if html_mode:
        c.body = html_wrap(f'<p>Dear {person()},</p><p>{intro}</p>' + html_rows(rows) +
                           '<p>Download your health e-card from the app for cashless treatment at 10,000+ network hospitals.</p>'
                           f'<p style="font-size:9px">{footer_in(i)}</p>', short(i), '#1b7a43')
        c.tags += ['html', 'table']
    else:
        c.body = '\n'.join([f'Dear {person()},', '', intro, '', colon_rows(rows), '',
                            'Waiting periods: 30 days initial, 2 years specific illnesses, 3 years pre-existing.',
                            '', sig_in(i), footer_in(i)])
        c.tags += ['plain']
    c.frm = sender(i, 'welcome')
    c.subject = pick(['Welcome! Your policy is issued', f'Your policy kit - {no}', 'Policy issued successfully'])
    c.tags += ['welcome_kit', 'lakh_words' if 'akh' in si_txt or 'rore' in si_txt or 'Cr' in si_txt or 'Lac' in si_txt else 'sum_insured']


def i_ae_motor_cert(c, rd):
    i = ins(pick(['orient', 'sukoon', 'adnic', 'emins', 'alain', 'union', 'tokio', 'insh', 'nlgic']))
    base(c, i, 'policy_issued')
    no, l4 = policy_no('AE', pick(['mtr', 'p0']))
    start = rd + dt.timedelta(days=R.randint(0, 2))
    end = year_end(start)
    val = amt(25, 220) * 1000
    prem = amt(1000, 5500, frac=True)
    st = pick(['d/m/Y', 'd-MON-Y', 'd.m.Y'])
    pk(c, 'motor', pick(['MOTOR', 'Motor']))
    lines = [
        f'CERTIFICATE OF {c.ev["policy_kind"].upper()} INSURANCE', f'Issued under UAE Unified Motor Policy', '',
        f'Policy No        : {lab_last4(c, no, l4)}',
        f'Insured          : {person().upper()}',
        f'Make / Model     : {pick(CARS_AE)}',
        f'Plate No         : {plate()}',
        f'Chassis No       : JTD{pick("BCKLR")}{digits(13)}',
        f'Period From      : {lab_date(c, "start_on", start, st)}   To : {lab_date(c, "renews_on", end, st)}',
        f'Sum Insured      : {lab_money(c, "sum_insured_minor", "AED", val, "aed", cur_key=False)}',
        f'Total Premium    : {lab_money(c, "premium_minor", "AED", prem, "aed")} (VAT included)',
        f'Excess           : {money("AED", pick([35000, 50000, 75000]), "aed")}',
        f'Repair           : {pick(["Agency", "Non agency (premium garage)"])}', '',
        'Geographical area: UAE (Oman extension not opted)', '', footer_ae(i)]
    c.frm = sender(i, 'motor')
    c.subject = pick(['Your motor insurance certificate', f'Policy documents {no}', 'Motor policy issued'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'pdf_text', 'columns', 'deductible']


def i_travel_cert(c, rd):
    i = ins(pick(['tataaig', 'icicilombard', 'bajajgen', 'hdfcergo', 'digit', 'newindia']))
    base(c, i, 'policy_issued', 'premium_paid')
    no, l4 = policy_no('IN')
    start = rd + dt.timedelta(days=R.randint(5, 40))
    end = start + dt.timedelta(days=R.randint(6, 25))
    si = pick([50000, 100000, 250000]) * 100
    prem = amt(900, 6500)
    st = pick(['d-Mon-Y', 'd/m/Y', 'd Mon Y'])
    dest = pick(['Schengen', 'USA', 'UK', 'Thailand', 'Worldwide excl. USA/Canada'])
    pk(c, 'travel', pick(['Travel Insurance', 'travel policy', 'Overseas Travel']))
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {c.ev["policy_kind"]} has been issued. Have a safe trip!', '',
        dotted([('Policy No', lab_last4(c, no, l4)),
                ('Destination', dest),
                ('Trip start', lab_date(c, 'start_on', start, st)),
                ('Trip end', lab_date(c, 'renews_on', end, st)),
                ('Medical cover', lab_money(c, 'sum_insured_minor', 'USD', si, 'usd', cur_key=False)),
                ('Premium paid', lab_money(c, 'premium_minor', 'INR', prem, pick(['rupee', 'rs_dot'])))]),
        '', 'For emergencies abroad call our 24x7 assistance partner. Carry a copy of this policy with your visa papers.',
        '', sig_in(i)])
    c.frm = sender(i, 'travel')
    c.subject = pick(['Your travel insurance policy', f'Travel policy {no} issued'])
    c.body = body
    c.tags += ['plain', 'dotted_leaders', 'usd_cover_other_currency']


def i_term_issued(c, rd):
    i = ins(pick(['hdfclife', 'iprulife', 'axismax', 'tataaia', 'bajajlife', 'pnbmet', 'kotaklife']))
    base(c, i, 'policy_issued')
    no = nz_digits(8)
    l4 = no[-4:]
    start = rd - dt.timedelta(days=R.randint(1, 5))
    nxt = add_months(start, 12)
    si = pick([5000000, 10000000, 15000000, 20000000]) * 100
    prem = amt(9000, 32000)
    st = pick(['d/m/Y', 'd-Mon-Y', 'dth Month Y'])
    pk(c, 'life_term', pick(['term insurance', 'Term Plan', 'term plan']))
    si_txt = lakh_words(si, pick(['rupee', 'rs']))
    c.lab('sum_insured_minor', si, si_txt)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Congratulations! Your {c.ev["policy_kind"]} is now active. Your policy document (e-bond) is attached and a printed copy is on its way.', '',
        colon_rows([('Policy number', lab_last4(c, no, l4)),
                    ('Plan', f'{short(i)} {pick(["iProtect Smart", "Click 2 Protect Super", "Smart Secure Plus", "Sampoorna Raksha"])}'),
                    ('Sum assured', si_txt),
                    ('Policy term', f'{R.choice([25, 30, 35, 40])} years'),
                    ('Annual premium', lab_money(c, 'premium_minor', 'INR', prem, pick(['rupee', 'rs_dot', 'inr']))),
                    ('Risk commencement date', lab_date(c, 'start_on', start, st)),
                    ('Next premium due', lab_date(c, 'renews_on', nxt, st)),
                    ('Nominee', person())]),
        '', 'Free look period: 30 days from receipt of this document.', '', sig_in(i), footer_in(i)])
    c.frm = sender(i, 'newbusiness')
    c.subject = pick(['Your policy is issued - welcome', 'Policy document attached', f'Policy {no} issued'])
    c.body = body
    c.tags += ['plain', 'life', 'lakh_words', 'nominee', 'free_look']


def i_bancassurance(c, rd):
    bank = pick([('Emirates NBD', 'emiratesnbd.com'), ('Mashreq', 'mashreq.com'), ('ADCB', 'adcb.com'), ('RAKBANK', 'rakbank.ae')])
    i = ins(pick(['orient', 'sukoon', 'adnic', 'gig', 'metlifeae']))
    base(c, i, 'policy_issued', 'premium_paid')
    no, l4 = policy_no('AE', pick(['plain', 'dash', 'p0']))
    start = rd
    end = year_end(start)
    prem = amt(250, 2400, frac=True)
    kind, word = pick([('home', 'Home Insurance'), ('home', 'Home Contents Insurance'), ('travel', 'Annual Travel Insurance'), ('health', 'Health Insurance')])
    if i['key'] == 'metlifeae':
        kind, word = 'health', 'Personal Accident'
        c.expect['policy_kind_alt'] = 'other'
    pk(c, kind, word, c.expect.get('policy_kind_alt'))
    card = digits(4)
    st = pick(['d/m/Y', 'd Mon Y'])
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {word} policy, underwritten by {i["name"]}, has been issued.', '',
        f'Policy number : {lab_last4(c, no, l4)}',
        f'Cover period  : {lab_date(c, "start_on", start, st)} to {lab_date(c, "renews_on", end, st)}',
        f'Premium       : {lab_money(c, "premium_minor", "AED", prem)} charged to your credit card ending {card}', '',
        f'{bank[0]} acts as a corporate agent for {short(i)}. The insurer is responsible for all claims.', '',
        f'{bank[0]} Bancassurance'])
    c.frm = f'{bank[0]} <insurance@{bank[1]}>'
    c.subject = pick([f'Your {word} policy is issued', 'Insurance policy confirmation'])
    c.body = body
    c.tags += ['plain', 'bancassurance', 'account_last4']


def i_broker_issued(c, rd):
    agg = pick([('Policybazaar', 'policybazaar.com'), ('Coverfox', 'coverfox.com'), ('Ditto', 'joinditto.in')])
    i = ins(pick(['bajajgen', 'digit', 'icicilombard', 'hdfcergo', 'niva', 'care', 'tataaig']))
    base(c, i, 'policy_issued')
    no, l4 = policy_no('IN')
    start = rd + dt.timedelta(days=R.randint(0, 6))
    end = year_end(start)
    if i['key'] in ('niva', 'care'):
        pk(c, 'health', 'Health Insurance')
    else:
        pk(c, 'motor', pick(['Bike Insurance', 'Car Insurance', 'Two Wheeler']))
    st = pick(['d-m-Y', 'd-Mon-Y', 'd Mon Y'])
    body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Good news! Your {c.ev["policy_kind"]} policy from {short(i)} has been issued. The policy PDF is attached.', '',
        f'Policy no: {lab_last4(c, no, l4)}',
        f'Valid from {lab_date(c, "start_on", start, st)} to {lab_date(c, "renews_on", end, st)}', '',
        'Save this mail. For claims, call the insurer\'s toll free number on the policy or reach us on the app.', '',
        f'Team {agg[0]}'])
    c.frm = f'{agg[0]} <policy@{agg[1]}>'
    c.subject = pick(['Your policy is here', 'Policy issued - download your PDF'])
    c.body = body
    c.tags += ['plain', 'broker']


def i_renewed_conf(c, rd):
    i = ins(pick(['hdfcergo', 'icicilombard', 'star', 'newindia', 'orient', 'sukoon', 'gig', 'adnic']))
    base(c, i, 'policy_issued', 'premium_paid')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    start = rd + dt.timedelta(days=R.randint(1, 12))
    end = year_end(start)
    prem = amt(6000, 40000) if cur == 'INR' else amt(900, 6000, frac=True)
    kind, word = pick([('motor', 'motor'), ('health', 'health'), ('motor', 'car')])
    pk(c, kind, word)
    st = pick(['d/m/Y', 'd-Mon-Y', 'Month d, Y'])
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {word} insurance policy has been renewed successfully. Thank you for your payment of '
        f'{lab_money(c, "premium_minor", cur, prem)}.', '',
        f'Renewed policy number: {lab_last4(c, no, l4)}',
        f'Period of insurance: {lab_date(c, "start_on", start, st)} to {lab_date(c, "renews_on", end, st)}', '',
        'The renewed schedule is attached. Your previous policy number stays valid for any open claims.', '',
        sig_in(i), footer(i)])
    c.frm = sender(i)
    c.subject = pick(['Policy renewed successfully', f'Renewal confirmation - {no}'])
    c.body = body
    c.tags += ['plain', 'renewed']


def i_pa_bank(c, rd):
    i = ins(pick(['sbigen', 'hdfcergo', 'tataaig', 'iffco', 'newindia']))
    base(c, i, 'policy_issued', 'premium_paid')
    no, l4 = policy_no('IN')
    start = rd
    end = year_end(start)
    si = pick([1000000, 2000000, 1500000]) * 100
    prem = pick([100000, 50000, 120000, 75000, 200000])
    st = pick(['d/m/Y', 'd-Mon-Y'])
    pk(c, 'health', 'Personal Accident', 'other')
    si_txt = lakh_words(si, 'rs')
    c.lab('sum_insured_minor', si, si_txt)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Thank you for choosing Group Personal Accident cover through your bank account.', '',
        colon_rows([('Certificate No', lab_last4(c, no, l4)), ('Cover', 'Personal Accident (accidental death and permanent disability)'),
                    ('Sum Insured', si_txt),
                    ('Premium debited', lab_money(c, 'premium_minor', 'INR', prem, pick(['rs_slash', 'rs_dot']))),
                    ('Cover start', lab_date(c, 'start_on', start, st)),
                    ('Cover end', lab_date(c, 'renews_on', end, st))]),
        '', 'Insurer: ' + i['name'], '', 'This cover is auto renewed every year unless you opt out.'])
    c.frm = sender(i, 'pa')
    c.subject = 'Your Personal Accident certificate of insurance'
    c.body = body
    c.tags += ['plain', 'auto_renew']


def i_home_in(c, rd):
    i = ins(pick(['hdfcergo', 'icicilombard', 'bajajgen', 'sbigen', 'tataaig', 'newindia']))
    base(c, i, 'policy_issued')
    no, l4 = policy_no('IN')
    start = rd + dt.timedelta(days=R.randint(0, 4))
    end = year_end(start, pick([1, 1, 3, 5]))
    bld = pick([2500000, 4000000, 6000000, 8000000]) * 100
    prem = amt(1500, 9000)
    st = pick(['d/m/Y', 'd-Mon-Y'])
    pk(c, 'home', pick(['Home Insurance', 'Bharat Griha Raksha', 'home insurance']))
    bt = lakh_words(bld)
    c.lab('sum_insured_minor', bld, bt)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {c.ev["policy_kind"]} policy is issued. Please check the details below and tell us within 15 days if anything is wrong.', '',
        f'Policy No.                : {lab_last4(c, no, l4)}',
        f'Property                  : Flat {R.randint(101, 1504)}, {pick(["Prestige Lakeside", "Lodha Palava", "DLF Park Place", "Godrej Woods"])}',
        f'Building sum insured      : {bt}',
        f'Period                    : {lab_date(c, "start_on", start, st)} to {lab_date(c, "renews_on", end, st)}',
        f'Total premium             : {lab_money(c, "premium_minor", "INR", prem, pick(["rs_dot", "inr"]))}', '',
        sig_in(i), footer_in(i)])
    c.frm = sender(i, 'property')
    c.subject = pick(['Home insurance policy issued', f'Policy schedule - {no}'])
    c.body = body
    c.tags += ['plain', 'lakh_words']


def i_pdf_schedule(c, rd):
    i = ins(pick(['icicilombard', 'hdfcergo', 'bajajgen', 'royal', 'chola', 'united', 'oriental', 'zkotak']))
    base(c, i, 'policy_issued')
    no, l4 = policy_no('IN')
    start = rd + dt.timedelta(days=R.randint(0, 8))
    end = year_end(start)
    idv = amt(250, 1400) * 1000 * 100
    prem = amt(6000, 32000)
    st = 'd/m/Y'
    pk(c, 'motor', pick(['PRIVATE CAR', 'Private Car']))
    lines = [
        f'{i["name"].upper()}',
        'POLICY SCHEDULE CUM CERTIFICATE OF INSURANCE',
        f'{c.ev["policy_kind"]} PACKAGE POLICY', '',
        f'Policy No: {lab_last4(c, no, l4)}                 Cover Note No: {digits(10)}',
        f'Period of Insurance: From 00:00 hrs of {lab_date(c, "start_on", start, st)} To Midnight of {lab_date(c, "renews_on", end, st)}',
        f'Insured: {person().upper()}            Customer ID: {nz_digits(9)}', '',
        'Registration No   Make/Model            Year    CC     Seating',
        f'{reg_in():<17} {pick(CARS_IN):<21} {R.randint(2018, 2025)}    {pick([1197, 1498, 1956, 2179])}   5', '',
        f'Insured Declared Value (IDV)   {money("INR", idv, "inr_bare")}',
        'Premium (Rs.)',
        f'  Own Damage        {money("INR", round(prem * 0.55), "inr_bare")}',
        f'  Liability         {money("INR", prem - round(prem * 0.55) - round(prem * 0.18 / 1.18), "inr_bare")}',
        f'  GST               {money("INR", round(prem * 0.18 / 1.18), "inr_bare")}',
        f'  Total Premium     {money("INR", prem, "inr_bare")}', '',
        f'NCB: {pick([0, 20, 25, 35, 45, 50])}%', '',
        'Limitations as to use: the policy covers use for any purpose other than hire or reward.', '',
        footer_in(i)]
    c.lab('sum_insured_minor', idv, money('INR', idv, 'inr_bare'))
    c.lab('premium_minor', prem, money('INR', prem, 'inr_bare'))
    c.lab('currency', 'INR', 'Rs.')
    c.frm = sender(i, 'motorpolicy')
    c.subject = pick(['Policy schedule attached', f'Your car policy {no}'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'pdf_text', 'columns', 'ncb']


# ------------------------------------------------------------ claims
TPA_IN = [('Medi Assist', 'mediassist.in'), ('MDIndia Health Insurance TPA', 'mdindia.com'),
          ('Family Health Plan Insurance TPA', 'fhpl.net'), ('Paramount Health Services', 'paramounttpa.com'),
          ('Vidal Health TPA', 'vidalhealthtpa.com'), ('Health India Insurance TPA', 'healthindiatpa.com')]
TPA_AE = [('NAS Neuron', 'nas.ae'), ('NextCare', 'nextcarehealth.com'), ('MedNet UAE', 'mednet-uae.com'),
          ('Inayah TPA', 'inayah.ae'), ('Aafiya TPA', 'aafiya.ae')]


def claim_no(cty):
    if cty == 'IN':
        return pick([f'CLM{digits(9)}', f'{digits(2)}{digits(8)}', f'RR-HS{digits(2)}-{digits(8)}', f'CL-{digits(7)}'])
    return pick([f'C-{digits(2)}-{digits(6)}', f'CLM/{R.randint(2025, 2026)}/{digits(6)}', f'{digits(9)}'])


def c_tpa_cashless(c, rd):
    i = ins(pick(['star', 'niva', 'care', 'newindia', 'united', 'oriental', 'hdfcergo', 'tataaig']))
    base(c, i, 'claim_update')
    tpa = pick(TPA_IN)
    no, l4 = policy_no('IN')
    claimed = amt(40000, 420000)
    approved = claimed - amt(3000, 60000, step=100)
    c.lab('claim_status', 'approved', None)
    pk(c, 'health', pick(['Health', 'Mediclaim', 'Health Insurance']))
    lines = [
        f'{tpa[0].upper()}', 'CASHLESS AUTHORIZATION LETTER', '',
        f'To: The Medical Superintendent, {pick(HOSP_IN)}', '',
        colon_rows([('Claim No', claim_no('IN')), ('Patient Name', person()), ('Age/Sex', f'{R.randint(4, 78)}/{pick("MF")}'),
                    ('Insurer', i['name']), ('Policy No', lab_last4(c, no, l4)),
                    ('Policy type', f'{c.ev["policy_kind"]} (Family Floater)'),
                    ('Diagnosis', pick(['Acute appendicitis', 'Dengue fever', 'Cataract right eye', 'Fracture radius', 'Gall stones'])),
                    ('Date of admission', fdate(rd - dt.timedelta(days=R.randint(0, 3)), 'd/m/Y')),
                    ('Amount requested by hospital', money('INR', claimed, 'rs_dot')),
                    ('Amount authorized', lab_money(c, 'claim_amount_minor', 'INR', approved, 'rs_dot')),
                    ('Status', 'APPROVED')]),
        '', 'Non-payable items, co-payment and deductions as per policy terms will be borne by the patient.',
        'Final authorization will be issued on receipt of the final bill and discharge summary.', '',
        f'For {tpa[0]}', 'Authorized Signatory']
    c.frm = f'{tpa[0]} <preauth@{tpa[1]}>'
    c.subject = pick([f'Cashless approval - Claim', 'Pre-authorization approved', 'Authorization letter (Approved)'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'tpa', 'cashless', 'two_amounts']


def c_reimb_settled(c, rd):
    i = ins(pick(['star', 'niva', 'care', 'abhi', 'hdfcergo', 'icicilombard', 'manipal', 'daman', 'sukoon', 'orient']))
    base(c, i, 'claim_update')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    claimed = amt(5000, 90000) if cur == 'INR' else amt(300, 6000, frac=True)
    ded = amt(200, 6000) if cur == 'INR' else amt(20, 400, frac=True)
    paid = claimed - ded
    c.lab('claim_status', 'paid', None)
    acct = digits(4)
    st = pick(['d/m/Y', 'd-Mon-Y', 'd Mon Y'])
    lines = [f'Dear {person()},', '',
             f'Your reimbursement claim {claim_no(cty)} under policy {lab_last4(c, no, l4)} has been settled.', '',
             f'Amount claimed    : {money(cur, claimed)}',
             f'Deductions        : {money(cur, ded)} (non-payable consumables)',
             f'Amount paid       : {lab_money(c, "claim_amount_minor", cur, paid)}',
             f'Paid on           : {fdate(rd, st)} by {"NEFT" if cty == "IN" else "bank transfer"} to account ending {acct}', '',
             'The settlement letter with the deduction details is attached.', '', sig_in(i)]
    c.frm = sender(i, 'claims')
    c.subject = pick(['Claim settled', 'Your claim has been paid', 'Settlement of your reimbursement claim'])
    c.body = '\n'.join(lines)
    c.tags += ['plain', 'reimbursement', 'two_amounts', 'deductions', 'account_last4']


def c_motor_registered(c, rd):
    i = ins(pick(['icicilombard', 'hdfcergo', 'bajajgen', 'digit', 'tataaig', 'orient', 'sukoon', 'adnic', 'gig']))
    base(c, i, 'claim_update')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    c.lab('claim_status', 'submitted', None)
    pk(c, 'motor', pick(['motor', 'Motor', 'car']))
    with_amt = R.random() < 0.5
    amount_line = ''
    if with_amt:
        claimed = amt(15000, 160000) if cur == 'INR' else amt(1500, 18000)
        amount_line = f'Claimed amount: {lab_money(c, "claim_amount_minor", cur, claimed)}\n'
        c.tags.append('amounts')
    body = '\n'.join([
        f'Dear {person()},', '',
        f'We have registered your {c.ev["policy_kind"]} claim. Claim number {claim_no(cty)}.',
        f'Policy: {lab_last4(c, no, l4)}  |  Vehicle: {reg_in() if cty == "IN" else plate()}',
        f'Date of loss: {fdate(rd - dt.timedelta(days=R.randint(1, 5)), "d/m/Y")}',
        amount_line + f'Surveyor: {person()} ({phone_in() if cty == "IN" else phone_ae()}) will inspect the vehicle within 48 hours.', '',
        'Please keep the RC, driving licence and police report ready.' if cty == 'IN' else 'Please keep the police report, Mulkiya and driving licence ready.',
        '', sig_in(i)])
    c.frm = sender(i, 'motorclaims')
    c.subject = pick(['Claim registered', 'Your claim intimation', 'Motor claim registration acknowledgement'])
    c.body = body
    c.tags += ['plain', 'registered', 'survey']


def c_info_requested(c, rd):
    i = ins(pick(['star', 'care', 'niva', 'newindia', 'united', 'daman', 'sukoon']))
    base(c, i, 'claim_update')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    claimed = amt(8000, 140000) if cur == 'INR' else amt(400, 9000, frac=True)
    c.lab('claim_status', 'info_requested', None)
    docs = R.sample(['Discharge summary (original)', 'Final hospital bill with break up', 'Pharmacy bills',
                     'Investigation reports', 'Cancelled cheque', 'KYC documents', 'Doctor prescription'], 3)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Sub: Claim {claim_no(cty)} - Policy {lab_last4(c, no, l4)} - documents pending', '',
        f'We are processing your claim for {lab_money(c, "claim_amount_minor", cur, claimed)}. To proceed, please send us:',
        '\n'.join(f'  {n}. {d}' for n, d in enumerate(docs, 1)), '',
        'If we do not receive these within 15 days, the claim may be closed. You can upload them in the app.', '',
        sig_in(i)])
    c.frm = sender(i, 'claims')
    c.subject = pick(['Documents required for your claim', 'Claim deficiency letter', 'Action needed: claim documents pending'])
    c.body = body
    c.tags += ['plain', 'numbered_list']


def c_rejected(c, rd):
    i = ins(pick(['star', 'care', 'niva', 'hdfcergo', 'icicilombard', 'daman', 'gig']))
    base(c, i, 'claim_update')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    claimed = amt(10000, 250000) if cur == 'INR' else amt(500, 12000, frac=True)
    c.lab('claim_status', 'rejected', None)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Re: Claim No. {claim_no(cty)}, Policy No. {lab_last4(c, no, l4)}, claimed amount '
        f'{lab_money(c, "claim_amount_minor", cur, claimed)}', '',
        'We have carefully reviewed the documents submitted. We regret to inform you that the claim is not '
        f'payable under {pick(["Exclusion 4.1 (pre-existing diseases)", "Section 3.2 (waiting period)", "the policy terms (treatment not requiring hospitalisation)"])} and has been repudiated.', '',
        'If you disagree, you may write to our Grievance Cell within 15 days, or approach the Insurance Ombudsman.' if cty == 'IN'
        else 'If you disagree, you may raise a complaint with us or with Sanadak.', '', sig_in(i)])
    c.frm = sender(i, 'claims')
    c.subject = pick(['Claim repudiation letter', 'Update on your claim', 'Your claim decision'])
    c.body = body
    c.tags += ['plain', 'repudiation']


def c_ae_sms(c, rd):
    i = ins(pick(['daman', 'sukoon', 'orient', 'adnic', 'gig', 'takemarat']))
    base(c, i, 'claim_update')
    amount = amt(80, 2500, frac=True)
    status = pick(['approved', 'paid', 'submitted'])
    c.lab('claim_status', status, None)
    ref = claim_no('AE')
    a = lab_money(c, 'claim_amount_minor', 'AED', amount, pick(['aed', 'aed_tight', 'aed_plain']))
    if status == 'approved':
        txt = f'Dear member, your claim {ref} for {a} at {pick(HOSP_AE)} has been approved. -{short(i)}'
    elif status == 'paid':
        txt = f'{short(i)}: Your reimbursement claim {ref} of {a} has been paid to your account ending {digits(4)}. Allow 2-3 days to reflect.'
    else:
        txt = f'We have received your claim {ref} for {a}. We will update you within 10 working days. {short(i)}'
    if R.random() < 0.4:
        txt = 'تمت معالجة مطالبتكم. ' + txt
        c.tags.append('arabic')
    c.body = txt
    c.frm = short(i).upper().replace(' ', '')[:11]
    c.subject = ''
    c.tags += ['sms', 'plain']


def c_travel_paid_eur(c, rd):
    i = ins(pick(['tataaig', 'icicilombard', 'bajajgen', 'gig', 'orient']))
    base(c, i, 'claim_update')
    cty = i['country']
    no, l4 = policy_no(cty)
    cur = pick(['EUR', 'USD'])
    amount = amt(120, 2400, frac=True)
    c.lab('claim_status', 'paid', None)
    pk(c, 'travel', pick(['travel', 'Travel']))
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {c.ev["policy_kind"]} claim ({pick(["baggage delay", "trip delay", "outpatient treatment in Lisbon", "lost passport expenses"])}) '
        f'under policy {lab_last4(c, no, l4)} has been settled.', '',
        f'Settlement amount: {lab_money(c, "claim_amount_minor", cur, amount, "eur_eu" if cur == "EUR" else "usd")}',
        f'Paid in {"INR" if cty == "IN" else "AED"} at the exchange rate on the payment date to your registered account.', '',
        sig_in(i)])
    c.frm = sender(i, 'travelclaims')
    c.subject = 'Travel claim settled'
    c.body = body
    c.tags += ['plain', 'foreign_currency']


def c_garage_ae(c, rd):
    i = ins(pick(['orient', 'sukoon', 'adnic', 'gig', 'alain', 'union', 'tokio']))
    base(c, i, 'claim_update')
    no, l4 = policy_no('AE', 'mtr')
    approved = amt(1800, 22000, frac=True)
    excess = pick([25000, 35000, 50000])
    c.lab('claim_status', 'approved', None)
    pk(c, 'motor', pick(['Motor', 'motor']))
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {c.ev["policy_kind"]} claim {claim_no("AE")} (policy {lab_last4(c, no, l4)}) is approved for repair at '
        f'{pick(["Al Futtaim Auto Centre", "AGMC Body Shop", "Al Tayer Motors Service", "Juma Al Majid Body Shop"])}.', '',
        f'Approved repair amount : {lab_money(c, "claim_amount_minor", "AED", approved, "aed")}',
        f'Excess payable by you  : {money("AED", excess, "aed")}', '',
        'Please pay the excess directly to the garage when you collect the vehicle.', '', sig_in(i)])
    c.frm = sender(i, 'motorclaims')
    c.subject = 'Repair approval'
    c.body = body
    c.tags += ['plain', 'garage', 'deductible', 'two_amounts']


def c_partial(c, rd):
    i = ins(pick(['star', 'care', 'niva', 'hdfcergo', 'abhi', 'newindia']))
    base(c, i, 'claim_update')
    no, l4 = policy_no('IN')
    claimed = amt(30000, 300000)
    dis = amt(4000, 40000)
    ok = claimed - dis
    status = pick(['approved', 'paid'])
    c.lab('claim_status', status, None)
    rows = [('Claimed Amount', money('INR', claimed, 'rs_dot')),
            ('Disallowed Amount', money('INR', dis, 'rs_dot')),
            ('Approved Amount' if status == 'approved' else 'Amount Paid', lab_money(c, 'claim_amount_minor', 'INR', ok, 'rs_dot'))]
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Policy No: {lab_last4(c, no, l4)}  Claim No: {claim_no("IN")}', '',
        ('Your claim has been partially approved. The payment will be released within 7 working days.' if status == 'approved'
         else 'Your claim has been partially settled and the amount has been transferred to your bank account.'), '',
        pipe_rows(['Particulars', 'Amount'], rows) if R.random() < 0.5 else colon_rows(rows), '',
        'Reasons for disallowance: room rent above eligibility, non-medical items.', '', sig_in(i)])
    c.frm = sender(i, 'claims')
    c.subject = pick(['Claim partially approved', 'Claim settlement details'])
    c.body = body
    c.tags += ['plain', 'partial', 'two_amounts'] + (['pipes'] if '|' in body else [])


def c_app_digest(c, rd):
    i = ins(pick(['acko', 'digit', 'niva']))
    base(c, i, 'claim_update')
    amount = amt(3000, 60000)
    c.lab('claim_status', 'approved', None)
    body = '\n'.join([
        f'Here\'s what happened in your {short(i)} app this week', '',
        f'\u2022 Claim update: your claim {claim_no("IN")} is approved for {lab_money(c, "claim_amount_minor", "INR", amount, "rupee")}. Money reaches your bank in 2 days.',
        '\u2022 New: add your parents to your cover in two taps.',
        '\u2022 Your steps streak: 6 days.', '', 'Open the app for details.'])
    c.frm = sender(i, 'notifications', f'{short(i)} App')
    c.subject = 'Your weekly app digest'
    c.body = body
    c.tags += ['plain', 'app_digest', 'no_policy_number']


# ------------------------------------------------------------ policy ended
def e_surrender(c, rd):
    i = ins(pick(['hdfclife', 'iprulife', 'sbilife', 'lic', 'bajajlife', 'tataaia', 'zil']))
    base(c, i, 'policy_ended')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'USD'
    no = nz_digits(8) if cty == 'IN' else f'ZIL{digits(7)}'
    l4 = no[-4:]
    val = amt(40000, 900000, frac=True) if cur == 'INR' else amt(3000, 60000, frac=True)
    c.lab('end_reason', 'surrendered', None)
    w = pick(['ULIP', 'Endowment', 'savings plan', None])
    if w:
        pk(c, 'life_savings', w)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'As requested, we have processed the surrender of your {w + " " if w else ""}policy {lab_last4(c, no, l4)} '
        f'effective {fdate(rd - dt.timedelta(days=R.randint(1, 6)), "d-Mon-Y")}.', '',
        f'Surrender value paid : {money(cur, val)}',
        f'Paid to account      : XXXX{digits(4)}', '',
        'All benefits under the policy have ceased. Thank you for having been with us.', '', sig_in(i)])
    c.frm = sender(i, 'payouts')
    c.subject = pick(['Surrender processed', 'Policy surrender - payout confirmation'])
    c.body = body
    c.tags += ['plain', 'surrender', 'life']


def e_free_look(c, rd):
    i = ins(pick(['hdfclife', 'axismax', 'iprulife', 'niva', 'care', 'tataaia']))
    base(c, i, 'policy_ended')
    no, l4 = policy_no('IN', 'plain8')
    refund = amt(5000, 80000)
    c.lab('end_reason', 'cancelled', None)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'We have received your free look cancellation request for policy {lab_last4(c, no, l4)}. The policy has been cancelled from inception.', '',
        f'Refund amount: {money("INR", refund, "rs_dot")} (premium less stamp duty and medical examination charges), '
        'credited to your bank account within 7 working days.', '',
        'We are sorry to see you go.', sig_in(i)])
    c.frm = sender(i)
    c.subject = pick(['Free look cancellation processed', 'Policy cancelled under free look'])
    c.body = body
    c.tags += ['plain', 'free_look', 'refund_amount']


def e_vehicle_sold(c, rd):
    i = ins(pick(['orient', 'sukoon', 'adnic', 'gig', 'icicilombard', 'hdfcergo', 'tokio']))
    base(c, i, 'policy_ended')
    cty = i['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    no, l4 = policy_no(cty)
    c.lab('end_reason', 'cancelled', None)
    pk(c, 'motor', pick(['motor', 'car', 'Motor']))
    refund = amt(1500, 9000) if cur == 'INR' else amt(150, 1500, frac=True)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Following the sale of your vehicle, your {c.ev["policy_kind"]} policy {lab_last4(c, no, l4)} has been cancelled with effect from '
        f'{fdate(rd - dt.timedelta(days=R.randint(0, 10)), "d/m/Y")}.', '',
        f'A pro-rata refund of {money(cur, refund)} will be credited to your original payment method.', '',
        sig_in(i)])
    c.frm = sender(i)
    c.subject = pick(['Policy cancellation confirmation', 'Your motor policy is cancelled'])
    c.body = body
    c.tags += ['plain', 'vehicle_sold', 'refund_amount']


def e_visa_cancel(c, rd):
    i = ins(pick(['daman', 'sukoon', 'orient', 'adnic', 'gig', 'dubins', 'takemarat']))
    base(c, i, 'policy_ended')
    no, l4 = policy_no('AE', 'hlt')
    c.lab('end_reason', 'cancelled', None)
    pk(c, 'health', pick(['health insurance', 'medical insurance', 'Health']))
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {c.ev["policy_kind"]} {"policy" if "Health" == c.ev["policy_kind"] else "policy"} {lab_last4(c, no, l4)} has been cancelled following the cancellation of your residence visa, '
        f'effective {fdate(rd - dt.timedelta(days=R.randint(0, 8)), pick(["d/m/Y", "d Mon Y"]))}.', '',
        'Your member card is no longer valid. Claims for treatment after this date will not be paid.', '',
        sig_in(i)])
    c.frm = sender(i, 'members')
    c.subject = pick(['Policy cancellation - visa cancelled', 'Your medical cover has ended'])
    c.body = body
    c.tags += ['plain', 'visa_cancellation']


def e_lapsed(c, rd):
    i = ins(pick(['lic', 'sbilife', 'hdfclife', 'iprulife', 'pnbmet']))
    base(c, i, 'policy_ended')
    no = nz_digits(9)
    l4 = no[-4:]
    due = rd - dt.timedelta(days=R.randint(40, 120))
    c.lab('end_reason', 'lapsed', None)
    body = '\n'.join([
        f'Dear Policyholder,', '',
        f'We regret to inform you that your policy {lab_last4(c, no, l4)} has lapsed, as the premium due on '
        f'{fdate(due, "d/m/Y")} was not paid within the grace period. The life cover under the policy has ended.', '',
        'No benefits are payable under a lapsed policy.', '', sig_in(i)])
    c.frm = sender(i)
    c.subject = pick(['Policy lapsed', 'Your policy has lapsed'])
    c.body = body
    c.tags += ['plain', 'lapsed']


def e_expired(c, rd):
    i = ins(pick(['hdfcergo', 'digit', 'acko', 'orient', 'sukoon', 'tataaig', 'star']))
    base(c, i, 'policy_ended', 'renewal_due')
    cty = i['country']
    no, l4 = policy_no(cty)
    exp = rd - dt.timedelta(days=R.randint(1, 20))
    kind, word = pick([('motor', 'car'), ('motor', 'bike'), ('health', 'health'), ('travel', 'travel')])
    pk(c, kind, word)
    body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Your {word} insurance policy {lab_last4(c, no, l4)} expired on {lab_date(c, "renews_on", exp, pick(["d Mon Y", "d/m/Y", "d-Mon-Y"]))}. '
        'You are no longer covered.', '',
        ('Driving without valid insurance is an offence. ' if kind == 'motor' else '') +
        'You can still renew it online; an inspection may be needed after a break.', '', sig_in(i)])
    c.frm = sender(i)
    c.subject = pick(['Your policy has expired', 'Policy expired - you are not covered'])
    c.body = body
    c.tags += ['plain', 'expired']


def e_maturity(c, rd):
    i = ins(pick(['lic', 'sbilife', 'hdfclife', 'kotaklife', 'bajajlife']))
    base(c, i, 'policy_ended')
    no = nz_digits(9)
    l4 = no[-4:]
    val = amt(150000, 1800000, frac=True)
    w = pick(['Endowment', 'Money Back', None])
    if w:
        pk(c, 'life_savings', w)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Congratulations! Your {w + " " if w else ""}policy {lab_last4(c, no, l4)} has matured on '
        f'{fdate(rd - dt.timedelta(days=R.randint(0, 5)), "d/m/Y")}.', '',
        f'Maturity amount (including bonus): {money("INR", val, "rs_dot")} has been credited to your bank account by NEFT.', '',
        'The policy now stands terminated after payment of the maturity claim.', '', sig_in(i)])
    c.frm = sender(i, 'maturity')
    c.subject = pick(['Maturity claim paid', 'Your policy has matured'])
    c.body = body
    c.tags += ['plain', 'maturity', 'life']


# ------------------------------------------------------------ insurance negatives
def n_newsletter(c, rd):
    i = ins(pick(['hdfcergo', 'sukoon', 'star', 'icicilombard']))
    c.neg()
    c.frm = sender(i, 'newsletter')
    c.subject = pick(['Your December health digest', 'Stay covered: 5 things to know before you renew', 'Monsoon care tips from us'])
    c.body = '\n'.join([
        f'{short(i)} Insights | {MONTH[rd.month - 1]} {rd.year}', '',
        '1. Why renewing on time protects your no claim bonus',
        '2. How to make a cashless claim in 3 steps',
        '3. Premium vs cover: choosing the right sum insured',
        f'4. Ask the doctor: winter allergies', '',
        'Read more on our blog. You are receiving this newsletter as a valued customer.',
        'Unsubscribe | Manage preferences', footer(i)])
    c.tags += ['plain', 'insurance_word', 'renewal_word']


def n_quote_ready(c, rd):
    i = ins(pick(['acko', 'digit', 'orient', 'gig', 'tataaig']))
    c.neg()
    cur = 'INR' if i['country'] == 'IN' else 'AED'
    q = amt(5000, 20000) if cur == 'INR' else amt(900, 3500, frac=True)
    c.frm = sender(i, 'quotes')
    c.subject = pick(['Your car insurance quote is ready', 'Quote saved - complete your purchase'])
    c.body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Here is the quote you asked for: comprehensive car cover for {money(cur, q)} per year.',
        f'Quote reference Q{digits(8)} is valid until {fdate(rd + dt.timedelta(days=7), "d Mon Y")}.', '',
        'Buy now and your policy starts the moment you pay.', '', f'Team {short(i)}'])
    c.tags += ['plain', 'quote']


def n_otp(c, rd):
    i = ins(pick(['hdfclife', 'sukoon', 'niva', 'lic']))
    c.neg()
    c.frm = f'{pick(["VM", "AX"])}-{i["key"].upper()[:6]}' if R.random() < 0.6 else sender(i, 'otp')
    c.subject = '' if c.frm.startswith(('VM', 'AX')) else 'One time password'
    c.body = pick([
        f'{nz_digits(6)} is your OTP to pay the renewal premium for policy ending {digits(4)}. Valid for 10 minutes. Do not share it with anyone. -{short(i)}',
        f'Use OTP {nz_digits(6)} to log in to {short(i)} customer portal. Never share your OTP.',
    ])
    c.tags += ['sms', 'plain', 'otp']


def n_ooo(c, rd):
    who = person()
    c.neg()
    c.frm = f'{who} <{who.split()[0].lower()}@{pick(["acmebrokers.example", "gulfcover.example"])}>'
    c.subject = 'Automatic reply: Policy renewal documents'
    c.body = '\n'.join([
        'Thank you for your e-mail.', '',
        f'I am out of the office until {fdate(rd + dt.timedelta(days=R.randint(3, 12)), "d Month Y")} with limited access to e-mail. '
        'For urgent motor and health insurance renewals or claims please contact renewals@acmebrokers.example.', '',
        'Kind regards,', who])
    c.tags += ['plain', 'auto_reply']


def n_bank_crosssell(c, rd):
    bank = pick([('HDFC Bank', 'hdfcbank.net'), ('Emirates NBD', 'emiratesnbd.com'), ('ICICI Bank', 'icicibank.com'), ('Mashreq', 'mashreq.com')])
    c.neg()
    ae = bank[0] in ('Emirates NBD', 'Mashreq')
    c.frm = f'{bank[0]} <offers@{bank[1]}>'
    c.subject = pick(['Protect your family from just a few dirhams a day' if ae else 'Term cover of 1 Crore at Rs 490/month',
                      'Exclusive insurance offer for you'])
    c.body = '\n'.join([
        f'Dear Customer,', '',
        (f'Get life cover of AED 1,000,000 for a premium starting at AED 99 a month.' if ae
         else 'Secure your family with a term plan: Rs 1 Crore life cover at a premium starting Rs 490 per month*.'),
        'No medicals up to age 45. Buy in 5 minutes on net banking.', '',
        '*T&C apply. Insurance is underwritten by our partner insurer. The bank is a corporate agent. '
        'Purchase of insurance is voluntary.'])
    c.tags += ['plain', 'promo', 'insurance_upsell']


def n_loan_offer(c, rd):
    c.neg()
    bank = pick(['Bajaj Finserv', 'ADCB', 'Axis Bank', 'RAKBANK'])
    c.frm = f'{bank} <loans@{bank.lower().replace(" ", "")}.example>'
    c.subject = 'Pre-approved personal loan - claim your offer'
    c.body = '\n'.join([
        'Dear Customer,', '',
        f'You are pre-approved for a personal loan of up to {money("INR", 1500000_00, "rupee") if bank in ("Bajaj Finserv", "Axis Bank") else money("AED", 250000_00, "aed_nodec")}.',
        'Optional loan protection insurance covers your EMIs in case of job loss.', '',
        f'Claim your offer before {fdate(rd + dt.timedelta(days=10), "d Mon Y")}.'])
    c.tags += ['plain', 'loan']


def n_card_statement(c, rd):
    c.neg()
    bank = pick([('ICICI Bank', 'INR'), ('HDFC Bank', 'INR'), ('Emirates NBD', 'AED'), ('FAB', 'AED')])
    cur = bank[1]
    i = ins(pick(['icicilombard', 'hdfcergo', 'star']) if cur == 'INR' else pick(['orient', 'sukoon', 'gig']))
    rows = [(fdate(rd - dt.timedelta(days=R.randint(3, 25)), 'd/m/Y'), m, money(cur, a, 'inr_bare' if cur == 'INR' else 'aed_bare'))
            for m, a in [('AMAZON PAY', amt(300, 3000, frac=True)),
                         (f'{short(i).upper()} PREMIUM', amt(3000, 30000) if cur == 'INR' else amt(800, 4000, frac=True)),
                         ('SWIGGY' if cur == 'INR' else 'CARREFOUR', amt(200, 1500, frac=True)),
                         ('UBER', amt(150, 900, frac=True))]]
    c.frm = f'{bank[0]} Credit Cards <statements@{bank[0].lower().replace(" ", "")}.example>'
    c.subject = f'Your credit card statement for {MONTH[(rd.month - 2) % 12]}'
    c.body = '\n'.join([
        f'Card ending {digits(4)} | Statement date {fdate(rd, "d/m/Y")}', '',
        f'Total amount due: {money(cur, amt(8000, 90000, frac=True) if cur == "INR" else amt(1500, 9000, frac=True))}',
        f'Minimum due: {money(cur, amt(500, 3000) if cur == "INR" else amt(100, 400))}',
        f'Payment due date: {fdate(rd + dt.timedelta(days=18), "d/m/Y")}', '',
        'Recent transactions', *[f'{d}  {m:<28} {a}' for d, m, a in rows], '',
        'Pay on time to avoid late charges.'])
    c.tags += ['plain', 'card_statement', 'insurer_txn']


def n_car_service(c, rd):
    c.neg()
    dealer = pick(['Al-Futtaim Toyota', 'Arabian Automobiles', 'Maruti Suzuki Arena', 'Hyundai Service'])
    c.frm = f'{dealer} <service@{dealer.lower().replace(" ", "").replace("-", "")}.example>'
    c.subject = pick(['Your vehicle service is due', 'Service contract renewal reminder'])
    c.body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {pick(CARS_AE + CARS_IN)} is due for its {pick(["20,000 km", "annual", "2nd free"])} service.',
        f'Your service contract expires on {fdate(rd + dt.timedelta(days=20), "d/m/Y")}. Renew it for {money("AED", 1450_00, "aed")} and save 20% on parts.',
        'Book a slot online. Insurance repairs are also handled at our body shop.'])
    c.tags += ['plain', 'service', 'renewal_word']


def n_travel_booking(c, rd):
    c.neg()
    al = pick(['IndiGo', 'Emirates', 'Air India Express', 'flydubai', 'MakeMyTrip'])
    c.frm = f'{al} <bookings@{al.lower().replace(" ", "")}.example>'
    c.subject = f'Booking confirmed - PNR {pick("ABCDEFGHJK")}{pick("LMNPQRSTUV")}{digits(1)}{pick("WXYZ")}{digits(2)}'
    c.body = '\n'.join([
        f'Dear {person()},', '', 'Your booking is confirmed.',
        f'{pick(["DXB", "BLR", "COK", "BOM"])} to {pick(["MAA", "DEL", "LHR", "AUH"])} on {fdate(rd + dt.timedelta(days=R.randint(10, 60)), "d Mon Y")}',
        f'Total fare: {money("INR", amt(6000, 24000), "rupee") if al in ("IndiGo", "MakeMyTrip", "Air India Express") else money("AED", amt(600, 2400), "aed_nodec")}', '',
        'Travel insurance: Not opted. Add trip cover from the manage booking page before you fly.'])
    c.tags += ['plain', 'travel', 'insurance_upsell']


def n_cashback(c, rd):
    c.neg()
    c.frm = pick(['CRED <rewards@cred.example>', 'PhonePe <noreply@phonepe.example>', 'Paytm <cashback@paytm.example>'])
    c.subject = 'You won cashback on your insurance payment!'
    c.body = f'Congrats! {money("INR", amt(25, 250), "rupee")} cashback for paying your insurance premium via the app has been credited to your wallet. Claim more rewards on your next bill payment.'
    c.tags += ['plain', 'cashback', 'premium_word', 'claim_word']


def n_mf_sip(c, rd):
    c.neg()
    amc = pick(['HDFC Mutual Fund', 'ICICI Prudential Mutual Fund', 'SBI Mutual Fund', 'Axis Mutual Fund'])
    c.frm = f'{amc} <sip@{amc.split()[0].lower()}mf.example>'
    c.subject = 'SIP instalment processed'
    c.body = '\n'.join([f'Dear Investor,', '',
                        f'Your SIP instalment of {money("INR", amt(1000, 25000), "rs_dot")} in {amc.split(" Mutual")[0]} Flexi Cap Fund - Direct Growth '
                        f'(Folio {digits(8)}/{digits(2)}) was processed on {fdate(rd, "d-Mon-Y")}. Units allotted: {R.randint(10, 900)}.{digits(3)}.',
                        'Next instalment date as per your mandate.'])
    c.tags += ['plain', 'sip']


def n_expense(c, rd):
    c.neg()
    tool = pick(['Expensify', 'SAP Concur', 'Zoho Expense'])
    c.frm = f'{tool} <notifications@{tool.lower().replace(" ", "")}.example>'
    c.subject = 'Your expense claim has been approved'
    c.body = (f'Your expense claim EXP-{digits(5)} "Client visit - Abu Dhabi" for {money("AED", amt(150, 2500, frac=True))} has been approved '
              f'by {person()} and will be paid with your next salary.')
    c.tags += ['plain', 'expense_tool', 'claim_word']


def n_warranty(c, rd):
    c.neg()
    who = pick([('Croma', 'ZipCare Extended Warranty', 'INR'), ('Sharaf DG', 'Extended Protection Plan', 'AED'),
                ('Samsung Care+', 'Device protection plan', 'INR'), ('Apple', 'AppleCare+', 'AED'), ('Reliance Digital', 'ResQ Care Plan', 'INR')])
    cur = who[2]
    fee = amt(499, 2999) if cur == 'INR' else amt(29, 399)
    c.frm = f'{who[0]} <care@{who[0].lower().replace(" ", "").replace("+", "")}.example>'
    c.subject = pick([f'Your {who[1]} renews soon', f'{who[1]} - payment received', f'Protection plan renewal reminder'])
    c.body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Your {who[1]} for {pick(["Galaxy S24", "iPhone 15", "LG washing machine", "MacBook Air", "Sony TV"])} (plan no. {digits(10)}) '
        f'renews on {fdate(rd + dt.timedelta(days=R.randint(5, 25)), "d Mon Y")} for {money(cur, fee)}.',
        'It covers accidental damage and breakdown after the manufacturer warranty. Claims can be raised from the app.', '',
        'Insurance cover for theft is not included in this plan.'])
    c.tags += ['plain', 'warranty', 'renewal_word']


def n_gym(c, rd):
    c.neg()
    g = pick(['Fitness First', 'GymNation', 'Cult.fit', 'Gold\'s Gym'])
    cur = 'INR' if g == 'Cult.fit' else 'AED'
    c.frm = f'{g} <membership@{g.lower().replace(" ", "").replace(".", "").replace(chr(39), "")}.example>'
    c.subject = pick(['Your membership renews soon', 'Membership renewal confirmation'])
    c.body = '\n'.join([f'Hi {pick(FIRST)},', '',
                        f'Your annual membership (member ID {digits(7)}) will auto renew on {fdate(rd + dt.timedelta(days=9), "d/m/Y")} '
                        f'for {money(cur, amt(1200, 4000) if cur == "AED" else amt(9000, 24000))}. Your plan includes free personal training sessions '
                        'and the members\' accident cover from our partner insurer.', '', 'See you at the gym!'])
    c.tags += ['plain', 'subscription', 'renewal_word', 'insurance_word']


def n_subscription(c, rd):
    c.neg()
    s = pick(['Spotify', 'YouTube', 'Netflix', 'OSN+', 'Shahid VIP'])
    c.frm = f'{s} <no-reply@{s.lower().replace(" ", "").replace("+", "plus")}.example>'
    c.subject = f'Your {s} Premium plan renews on {fdate(rd + dt.timedelta(days=5), "d Mon")}'
    c.body = f'Your Premium plan renews on {fdate(rd + dt.timedelta(days=5), "Month d, Y")}. We will charge {money("AED", amt(20, 60, frac=True))} to your card ending {digits(4)}. Manage your policy and plan in settings.'
    c.tags += ['plain', 'subscription', 'premium_word']


def n_rta(c, rd):
    c.neg()
    c.frm = pick(['RTA Dubai <noreply@rta.example>', 'Abu Dhabi Police <tamm@adpolice.example>', 'Parivahan <noreply@parivahan.example>'])
    c.subject = 'Vehicle registration renewal reminder'
    c.body = '\n'.join([f'Dear Customer,', '',
                        f'The registration of your vehicle {plate()} expires on {fdate(rd + dt.timedelta(days=R.randint(5, 30)), "d/m/Y")}.',
                        'To renew, make sure the vehicle has passed technical inspection and has valid insurance for at least 13 months. Renewal fee AED 400.'])
    c.tags += ['plain', 'government', 'insurance_word']


def n_claim_survey(c, rd):
    i = ins(pick(['niva', 'icicilombard', 'daman', 'orient']))
    c.neg()
    c.frm = sender(i, 'feedback')
    c.subject = 'How was your claim experience?'
    c.body = (f'Dear Customer, your recent claim {claim_no(i["country"])} has been closed. Please rate our service on a scale of 0 to 10. '
              'It takes 30 seconds. Your feedback helps us improve.')
    c.tags += ['plain', 'survey', 'claim_word']


def n_kyc(c, rd):
    i = ins(pick(['lic', 'hdfclife', 'sbilife', 'star']))
    c.neg()
    c.frm = sender(i, 'kyc')
    c.subject = 'Update your KYC to avoid delays'
    c.body = (f'Dear Policyholder, as per regulations please update your KYC (PAN, Aadhaar, bank details) for policy ending {digits(4)} '
              'so that future premium receipts, maturity and claim payouts are not delayed. Update it in the customer portal.')
    c.tags += ['plain', 'kyc']


def n_open_enrolment(c, rd):
    c.neg()
    c.frm = 'HR Benefits <benefits@acme-corp.example>'
    c.subject = 'Open enrolment: group medical insurance 2027'
    c.body = '\n'.join(['Hi all,', '',
                        f'Open enrolment for our group medical insurance renewal is now live until {fdate(rd + dt.timedelta(days=12), "d Month Y")}.',
                        'You can add dependants, opt for a top-up or choose parental cover. The company pays the base premium.',
                        'Policy wording and the hospital list are on the intranet.', '', 'HR Team'])
    c.tags += ['plain', 'employer']


def n_bonus(c, rd):
    i = ins(pick(['lic', 'sbilife', 'hdfclife']))
    c.neg()
    c.frm = sender(i, 'news')
    c.subject = 'Bonus declared for participating policies'
    c.body = (f'{short(i)} has declared a reversionary bonus for the financial year for its participating plans, '
              'at rates per thousand sum assured as listed on our website. Bonus is added to your policy and paid on maturity or claim.')
    c.tags += ['plain', 'bonus']


def n_spam(c, rd):
    c.neg()
    c.frm = pick(['Policy Refund Dept <refund@claims-desk.example>', 'Insurance Helpdesk <alert@policy-renew.example>'])
    c.subject = pick(['URGENT: Your policy is about to EXPIRE', 'Claim your pending insurance refund now'])
    c.body = ('Dear Customer, your insurance policy has an unclaimed bonus of Rs 48,500. Pay a processing fee of Rs 1,250 to release '
              'the amount before your policy expires today. Reply with your bank details.')
    c.tags += ['plain', 'spam']


def n_hospital(c, rd):
    c.neg()
    h = pick(HOSP_IN + HOSP_AE)
    c.frm = f'{h.split(",")[0]} <appointments@hospital.example>'
    c.subject = pick(['Appointment confirmed', 'Your lab reports are ready'])
    c.body = '\n'.join([f'Dear {person()},', '',
                        f'Your appointment with Dr. {person()} at {h} is confirmed for {fdate(rd + dt.timedelta(days=3), "d Mon Y")} at 10:30.',
                        'Please bring your insurance card and Emirates ID / Aadhaar. Cashless treatment is subject to insurer approval.'])
    c.tags += ['plain', 'hospital']


def n_webinar(c, rd):
    c.neg()
    c.frm = 'Ditto Insurance <events@joinditto.example>'
    c.subject = 'Live webinar: how to pick a term plan'
    c.body = f'Join our advisors on {fdate(rd + dt.timedelta(days=6), "d Month Y")} at 7 PM to learn how much term cover you need, how premiums are priced and how claim settlement ratios work. Free registration.'
    c.tags += ['plain', 'event']


def n_payslip(c, rd):
    c.neg()
    c.frm = 'Payroll <payroll@acme-corp.example>'
    c.subject = f'Payslip for {MONTH[(rd.month - 2) % 12]} {rd.year}'
    c.body = '\n'.join(['Please find your payslip attached.', '',
                        f'Net pay: {money("INR", amt(60000, 220000), "rs_dot")}',
                        f'Deductions include: Group mediclaim premium {money("INR", amt(400, 1500), "rs_dot")}, PF, professional tax.'])
    c.tags += ['plain', 'payroll', 'premium_word']


def n_abandoned(c, rd):
    i = ins(pick(['niva', 'care', 'acko']))
    c.neg()
    c.frm = sender(i, 'hello')
    c.subject = 'You left something behind'
    c.body = f'Your health insurance plan is still in your cart. Complete your purchase for {money("INR", amt(9000, 25000), "rupee")} a year and get covered from day one.'
    c.tags += ['plain', 'cart']


def n_proposal(c, rd):
    i = ins(pick(['hdfclife', 'axismax', 'iprulife']))
    c.neg()
    c.frm = sender(i, 'newbusiness')
    c.subject = 'Your application is under process'
    c.body = (f'Dear {person()}, thank you for applying. Your proposal no. {digits(10)} is under review. A medical test has been scheduled for '
              f'{fdate(rd + dt.timedelta(days=4), "d/m/Y")}. We will issue the policy once underwriting is complete.')
    c.tags += ['plain', 'proposal']


def n_domain(c, rd):
    c.neg()
    c.frm = 'GoDaddy <renewals@godaddy.example>'
    c.subject = 'Your domain renewal is due'
    c.body = (f'Your domain example-family.com expires on {fdate(rd + dt.timedelta(days=14), "Month d, Y")}. Renew for {money("USD", 2199, "usd_sign")} '
              'to keep it. Domain privacy protection policy included.')
    c.tags += ['plain', 'renewal_word']


def n_how_to_claim(c, rd):
    i = ins(pick(['digit', 'gig', 'sukoon']))
    c.neg()
    c.frm = sender(i, 'help')
    c.subject = 'How to make a claim, step by step'
    c.body = '1. Report the incident in the app. 2. Upload photos and documents. 3. Our surveyor visits. 4. Approval and repair or payment. Keep this mail handy.'
    c.tags += ['plain', 'guide', 'claim_word']


# =============================================================== deposits
BANKS = {
    'sbi': ('State Bank of India', ['state bank of india', 'sbi'], 'sbi.co.in', 'IN', 'SBIINB'),
    'hdfc': ('HDFC Bank', ['hdfc bank', 'hdfc'], 'hdfcbank.net', 'IN', 'HDFCBK'),
    'icici': ('ICICI Bank', ['icici bank', 'icici'], 'icicibank.com', 'IN', 'ICICIB'),
    'axis': ('Axis Bank', ['axis bank', 'axis'], 'axisbank.com', 'IN', 'AXISBK'),
    'kotak': ('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'kotak.com', 'IN', 'KOTAKB'),
    'idfc': ('IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'], 'idfcfirstbank.com', 'IN', 'IDFCFB'),
    'bob': ('Bank of Baroda', ['bank of baroda', 'bob'], 'bankofbaroda.co.in', 'IN', 'BOBTXN'),
    'pnb': ('Punjab National Bank', ['punjab national bank', 'pnb'], 'pnb.co.in', 'IN', 'PNBSMS'),
    'canara': ('Canara Bank', ['canara bank', 'canara'], 'canarabank.com', 'IN', 'CANBNK'),
    'union': ('Union Bank of India', ['union bank of india', 'union bank'], 'unionbankofindia.co.in', 'IN', 'UBOI'),
    'federal': ('Federal Bank', ['federal bank'], 'federalbank.co.in', 'IN', 'FEDBNK'),
    'sib': ('South Indian Bank', ['south indian bank'], 'sib.co.in', 'IN', 'SIBSMS'),
    'yes': ('Yes Bank', ['yes bank'], 'yesbank.in', 'IN', 'YESBNK'),
    'indus': ('IndusInd Bank', ['indusind bank', 'indusind'], 'indusind.com', 'IN', 'INDUSB'),
    'rbl': ('RBL Bank', ['rbl bank', 'rbl'], 'rblbank.com', 'IN', 'RBLBNK'),
    'au': ('AU Small Finance Bank', ['au small finance bank', 'au bank', 'au sfb'], 'aubank.in', 'IN', 'AUBANK'),
    'equitas': ('Equitas Small Finance Bank', ['equitas small finance bank', 'equitas'], 'equitasbank.com', 'IN', 'EQUTAS'),
    'ujjivan': ('Ujjivan Small Finance Bank', ['ujjivan small finance bank', 'ujjivan'], 'ujjivansfb.in', 'IN', 'UJJSFB'),
    'suryoday': ('Suryoday Small Finance Bank', ['suryoday small finance bank', 'suryoday'], 'suryodaybank.com', 'IN', 'SURYDY'),
    'utkarsh': ('Utkarsh Small Finance Bank', ['utkarsh small finance bank', 'utkarsh'], 'utkarsh.bank', 'IN', 'UTKSFB'),
    'unity': ('Unity Small Finance Bank', ['unity small finance bank', 'unity bank', 'unity'], 'theunitybank.com', 'IN', 'UNTYBK'),
    'shivalik': ('Shivalik Small Finance Bank', ['shivalik small finance bank', 'shivalik'], 'shivalikbank.com', 'IN', 'SHVLIK'),
    'jana': ('Jana Small Finance Bank', ['jana small finance bank', 'jana'], 'janabank.com', 'IN', 'JANABK'),
    'bajajfin': ('Bajaj Finance', ['bajaj finance'], 'bajajfinserv.in', 'IN', 'BAJFIN'),
    'shriram': ('Shriram Finance', ['shriram finance', 'shriram'], 'shriramfinance.in', 'IN', 'SHRFIN'),
    'mahfin': ('Mahindra Finance', ['mahindra finance', 'mahindra & mahindra financial services'], 'mahindrafinance.com', 'IN', 'MAHFIN'),
    'sundaram': ('Sundaram Finance', ['sundaram finance'], 'sundaramfinance.in', 'IN', 'SUNFIN'),
    'pnbhf': ('PNB Housing Finance', ['pnb housing finance', 'pnb housing'], 'pnbhousing.com', 'IN', 'PNBHFL'),
    'indiapost': ('India Post', ['india post', 'department of posts', 'post office'], 'indiapost.gov.in', 'IN', 'INDPST'),
    'saraswat': ('Saraswat Co-operative Bank', ['saraswat co-operative bank', 'saraswat bank', 'saraswat'], 'saraswatbank.com', 'IN', 'SARBNK'),
    'cosmos': ('Cosmos Co-operative Bank', ['cosmos co-operative bank', 'cosmos bank', 'cosmos'], 'cosmosbank.com', 'IN', 'COSMOS'),
    # UAE
    'enbd': ('Emirates NBD', ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'AE', 'EmiratesNBD'),
    'adcb': ('ADCB', ['adcb', 'abu dhabi commercial bank'], 'adcb.com', 'AE', 'ADCBAlert'),
    'fab': ('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'bankfab.com', 'AE', 'FAB'),
    'mashreq': ('Mashreq', ['mashreq'], 'mashreq.com', 'AE', 'MASHREQ'),
    'rak': ('RAKBANK', ['rakbank', 'rak bank'], 'rakbank.ae', 'AE', 'RAKBANK'),
    'cbd': ('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'cbd.ae', 'AE', 'CBD'),
    'nbf': ('National Bank of Fujairah', ['national bank of fujairah', 'nbf'], 'nbf.ae', 'AE', 'NBF'),
    'hsbcae': ('HSBC UAE', ['hsbc'], 'hsbc.ae', 'AE', 'HSBC'),
    'wio': ('Wio Bank', ['wio bank', 'wio'], 'wio.io', 'AE', 'Wio'),
    'dib': ('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'dib.ae', 'AE', 'DIB'),
    'adib': ('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'adib.ae', 'AE', 'ADIB'),
    'eib': ('Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae', 'AE', 'EIB'),
    'sib_ae': ('Sharjah Islamic Bank', ['sharjah islamic bank'], 'sib.ae', 'AE', 'SIB'),
    'ajman': ('Ajman Bank', ['ajman bank'], 'ajmanbank.ae', 'AE', 'AjmanBank'),
}


def bank(key):
    d = BANKS[key]
    return {'key': key, 'name': d[0], 'aliases': d[1], 'domain': d[2], 'country': d[3], 'sms': d[4]}


def bshort(b):
    return {'State Bank of India': 'SBI', 'Kotak Mahindra Bank': 'Kotak Bank', 'Punjab National Bank': 'PNB',
            'AU Small Finance Bank': 'AU Bank', 'First Abu Dhabi Bank': 'FAB', 'Abu Dhabi Islamic Bank': 'ADIB',
            'Dubai Islamic Bank': 'DIB', 'Saraswat Co-operative Bank': 'Saraswat Bank',
            'Cosmos Co-operative Bank': 'Cosmos Bank'}.get(b['name'], b['name'])


def dbase(c, b, kind, alt=None):
    c.lab('kind', kind, None)
    if alt:
        c.expect['kind_alt'] = alt
    c.expect['bank'] = b['name']
    c.expect['bank_aliases'] = b['aliases']
    c.ev['bank'] = '@alias'
    c.lab('country', b['country'], None)


def dsender(b, local=None):
    local = local or pick(['alerts', 'noreply', 'customercare', 'deposits', 'service', 'estatement'])
    return f'{bshort(b)} <{local}@{b["domain"]}>'


def sms_from(b):
    return f'{pick(["VM", "AD", "JD", "BP", "AX", "VK"])}-{b["sms"][:6].upper()}' if b['country'] == 'IN' else b['sms']


def fd_amount(cur, big=False):
    if cur == 'INR':
        return pick([25000, 50000, 75000, 100000, 150000, 200000, 250000, 300000, 500000, 1000000, R.randint(10, 990) * 1000, R.randint(10000, 900000)]) * 100
    if cur == 'AED':
        return pick([10000, 25000, 50000, 75000, 100000, 150000, 250000, 500000, R.randint(10, 400) * 1000]) * 100
    return pick([5000, 10000, 20000, 25000, 50000]) * 100


def fd_rate(country, sfb=False, islamic=False):
    if country == 'IN':
        return R.choice(range(600, 905 if sfb else 780, 5))
    return R.choice(range(250, 520, 5))


def maturity_value(principal, bps, start, end, quarterly=True):
    days = (end - start).days
    years = days / 365
    if quarterly and days > 180:
        v = principal * (1 + bps / 40000) ** (4 * years)
    else:
        v = principal * (1 + bps / 10000 * years)
    return int(round(v))


def tenure_end(start, cty):
    choice = R.random()
    if choice < 0.25:
        days = pick([91, 180, 222, 333, 400, 444, 555, 777])
        return start + dt.timedelta(days=days), f'{days} days'
    months = pick([3, 6, 12, 12, 13, 15, 18, 24, 36, 60])
    end = add_months(start, months)
    if months % 12 == 0:
        t = f'{months // 12} year{"s" if months > 12 else ""}'
    else:
        t = f'{months} months'
    return end, t


def fd_no(cty, n=None):
    n = n or pick([10, 11, 12, 14, 15, 16])
    no = nz_digits(n)
    return no, no[-4:]


def rate_txt(bps, style=None):
    style = style or pick(['pct', 'pct_pa', 'pct2', 'pct_space'])
    v = bps / 100
    if style == 'pct':
        return f'{v:g}%'
    if style == 'pct_pa':
        return f'{v:.2f}% p.a.'
    if style == 'pct2':
        return f'{v:.2f}%'
    return f'{v:.2f} %'


def lab_rate(c, bps, style=None):
    s = rate_txt(bps, style)
    c.lab('rate_bps', bps, s.replace(' p.a.', ''))
    return s


def dlab_money(c, key, cur, minor, style=None):
    s = money(cur, minor, style)
    c.lab(key, minor, s)
    return s


def lab_cur(c, cur, ev):
    c.lab('currency', cur, ev)


def lab_l4(c, printed, l4):
    c.lab('last4', l4, printed)
    return printed


# ------------------------------------------------------------ FD opened
def o_in_sms(c, rd):
    b = bank(pick(['sbi', 'hdfc', 'icici', 'axis', 'kotak', 'idfc', 'bob', 'pnb', 'canara', 'union', 'yes', 'indus', 'rbl', 'federal']))
    dbase(c, b, 'opened')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    start = rd
    end, ten = tenure_end(start, 'IN')
    no, l4 = fd_no('IN')
    m = pick(['XXXXXX' + l4, 'XX' + l4, '*' * 6 + l4, 'ending ' + l4])
    lab_l4(c, m, l4)
    ps = dlab_money(c, 'principal_minor', 'INR', p, pick(['rs_dec_nospace', 'inr', 'rs_dot', 'rs_plain', 'rupee']))
    lab_cur(c, 'INR', ps)
    rt = lab_rate(c, bps, pick(['pct', 'pct_pa', 'pct2']))
    st = pick(['d-m-Y', 'd-Mon-y', 'd/m/Y', 'd-Mon-Y', 'd/m/y'])
    variant = R.randint(0, 4)
    if variant == 0:
        md = lab_date(c, 'matures_on', end, st)
        mv = maturity_value(p, bps, start, end)
        mvs = dlab_money(c, 'maturity_amount_minor', 'INR', mv, 'rs_dec_nospace')
        txt = f'Dear Customer, FD A/c {m} opened for {ps} @ {rt} for {ten}. Maturity date {md}. Maturity amt {mvs} -{bshort(b)}'
    elif variant == 1:
        sd = lab_date(c, 'start_on', start, st)
        md = lab_date(c, 'matures_on', end, st)
        txt = f'Your Fixed Deposit No {m} of {ps} booked on {sd} at {rt} maturing on {md}. Thank you for banking with {bshort(b)}.'
    elif variant == 2:
        txt = f'{bshort(b)}: Congratulations! Your FD of {ps} has been created successfully. FD No: {m}, ROI: {rt}, Tenure: {ten}. Download advice from net banking.'
    elif variant == 3:
        md = lab_date(c, 'matures_on', end, st)
        txt = f'Deposit {m} for {ps} opened. Int rate {rt}, Mat dt {md}. Funds debited from SB a/c XX{digits(4)}. -{bshort(b)}'
        c.tags.append('payout_account')
    else:
        sd = lab_date(c, 'start_on', start, st)
        txt = f'Term Deposit a/c {m} opened on {sd} with {ps} for {ten} @ {rt}. Nominee registered. Call 1800{digits(7)} for help -{bshort(b)}'
    c.body = txt
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', f'sms_{"abcde"[variant]}']


def o_in_html_advice(c, rd):
    b = bank(pick(['hdfc', 'icici', 'axis', 'kotak', 'sbi', 'idfc', 'indus', 'federal', 'yes']))
    dbase(c, b, 'opened')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    start = rd - dt.timedelta(days=R.randint(0, 1))
    end, ten = tenure_end(start, 'IN')
    no, l4 = fd_no('IN')
    mv = maturity_value(p, bps, start, end)
    st = pick(['d/m/Y', 'd-Mon-Y', 'd Mon Y'])
    payout = pick(['On maturity (cumulative)', 'Quarterly payout to savings account', 'Reinvestment'])
    ps = dlab_money(c, 'principal_minor', 'INR', p, pick(['inr', 'rs_dot', 'rupee_dec']))
    lab_cur(c, 'INR', ps)
    rows = [('Deposit Number', lab_l4(c, no, l4)), ('Date of Deposit', lab_date(c, 'start_on', start, st)),
            ('Principal Amount', ps), ('Rate of Interest', lab_rate(c, bps, pick(['pct_pa', 'pct2']))),
            ('Period', ten), ('Maturity Date', lab_date(c, 'matures_on', end, st)), ('Interest Payout', payout)]
    if 'cumulative' in payout or 'Reinvest' in payout:
        rows.append(('Maturity Value', dlab_money(c, 'maturity_amount_minor', 'INR', mv, pick(['inr', 'rs_dot']))))
    else:
        c.tags.append('periodic_payout')
    rows.append(('Nominee', person()))
    inner = (f'<p>Dear {person()},</p><p>Thank you for opening a Fixed Deposit with us. Your deposit advice is below.</p>'
             + html_rows(rows) + '<p>Interest is subject to TDS as per Income Tax rules. Submit Form 15G/15H if eligible.</p>')
    c.body = html_wrap(inner, bshort(b), '#004c8f')
    c.frm = dsender(b, 'deposits')
    c.subject = pick(['Fixed Deposit Advice', f'Your FD {no} is booked', 'Confirmation of Fixed Deposit'])
    c.tags += ['html', 'table']


def o_sfb_app(c, rd):
    b = bank(pick(['suryoday', 'utkarsh', 'unity', 'equitas', 'ujjivan', 'au', 'jana']))
    dbase(c, b, 'opened')
    p = pick([10000, 25000, 50000, 100000, 200000]) * 100
    bps = fd_rate('IN', sfb=True)
    start = rd
    end = add_months(start, pick([12, 15, 18, 24, 30]))
    mv = maturity_value(p, bps, start, end)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rupee')
    lab_cur(c, 'INR', ps)
    body = '\n'.join([
        '\U0001F389 Your FD is live!', '',
        f'{ps} at {lab_rate(c, bps, "pct")} p.a.',
        f'Matures on {lab_date(c, "matures_on", end, pick(["d Mon Y", "dth Mon Y", "Mon d, Y"]))}',
        f'You\'ll get {dlab_money(c, "maturity_amount_minor", "INR", mv, "rupee_dec")} at maturity', '',
        f'FD account: ****{lab_l4(c, digits(8) + "", "") if False else ""}'.rstrip(': *') if False else '',
        'Deposits are insured up to ₹5 lakh per depositor by DICGC.', '',
        f'{bshort(b)} mobile banking'])
    no, l4 = fd_no('IN', 12)
    body = body.replace('\n\n\nDeposits', f'\nFD account: ****{l4}\n\nDeposits')
    if f'****{l4}' in body:
        c.lab('last4', l4, f'****{l4}')
    c.body = body
    c.frm = dsender(b, 'app')
    c.subject = pick(['Your FD is live', 'FD booked successfully'])
    c.tags += ['plain', 'app_style', 'sfb']


def o_marketplace(c, rd):
    mk = pick([('Stable Money', 'stablemoney.in'), ('Jiraaf', 'jiraaf.com'), ('Groww', 'groww.in')])
    b = bank(pick(['shivalik', 'suryoday', 'unity', 'utkarsh', 'bajajfin', 'shriram']))
    dbase(c, b, 'opened')
    p = pick([10000, 25000, 50000, 100000, 150000]) * 100
    bps = fd_rate('IN', sfb=True)
    start = rd
    months = pick([12, 18, 24, 36])
    end = add_months(start, months)
    mv = maturity_value(p, bps, start, end)
    ps = dlab_money(c, 'principal_minor', 'INR', p, pick(['rupee', 'rs_plain']))
    lab_cur(c, 'INR', ps)
    body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Your FD with {b["name"]} is booked \u2705', '',
        f'Investment amount   {ps}',
        f'Interest rate       {lab_rate(c, bps, "pct_pa")}',
        f'Tenure              {months} months',
        f'Booked on           {lab_date(c, "start_on", start, pick(["d Mon Y", "d-Mon-Y"]))}',
        f'Maturity date       {lab_date(c, "matures_on", end, pick(["d Mon Y", "d-Mon-Y"]))}',
        f'Maturity amount     {dlab_money(c, "maturity_amount_minor", "INR", mv, "rupee_dec")}', '',
        f'The FD receipt from {bshort(b)} will reach your e-mail within 2 working days.', '',
        f'Team {mk[0]} (we are a distributor, not a bank)'])
    c.body = body
    c.frm = f'{mk[0]} <support@{mk[1]}>'
    c.subject = pick(['FD booked successfully', f'Your {bshort(b)} FD is confirmed'])
    c.tags += ['plain', 'marketplace', 'no_fd_number', 'columns']


def o_nbfc_fdr(c, rd):
    b = bank(pick(['bajajfin', 'shriram', 'mahfin', 'sundaram', 'pnbhf']))
    dbase(c, b, 'opened')
    p = pick([25000, 50000, 100000, 200000, 500000]) * 100
    bps = R.choice(range(725, 900, 5))
    start = rd - dt.timedelta(days=R.randint(0, 3))
    months = pick([12, 24, 36, 44, 60])
    end = add_months(start, months)
    mv = maturity_value(p, bps, start, end, quarterly=False) if R.random() < 0.3 else maturity_value(p, bps, start, end)
    no = f'{pick(["FDR", "FD", ""])}{nz_digits(10)}'
    l4 = no[-4:]
    st = 'd/m/Y'
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'inr_bare')
    lab_cur(c, 'INR', 'Rs.')
    senior = R.random() < 0.4
    lines = [
        f'{b["name"].upper()} LIMITED', 'FIXED DEPOSIT RECEIPT (e-FDR)', '',
        f'FDR No.: {lab_l4(c, no, l4)}                     Customer ID: {nz_digits(8)}',
        f'Depositor: {person().upper()}',
        f'Scheme: {pick(["Cumulative", "Non-cumulative (annual)"])}', '',
        'Amount (Rs.)     ROI           Deposit Date    Maturity Date   Maturity Amount (Rs.)',
        f'{ps:<16} {lab_rate(c, bps, "pct_pa"):<13} {lab_date(c, "start_on", start, st):<15} {lab_date(c, "matures_on", end, st):<15} '
        f'{dlab_money(c, "maturity_amount_minor", "INR", mv, "inr_bare")}', '',
        ('ROI includes additional 0.25% for senior citizens.' if senior else 'Tenure: ' + f'{months} months'),
        f'CRISIL rating: AAA/Stable | Corporate FD regulated by RBI as a deposit-taking NBFC.', '',
        'This receipt is not transferable.']
    c.body = '\n'.join(lines)
    c.frm = dsender(b, 'fdservice')
    c.subject = pick(['Your Fixed Deposit receipt', 'e-FDR for your deposit', f'FD confirmation {no}'])
    c.tags += ['plain', 'pdf_text', 'columns', 'nbfc', 'corporate_fd']


def o_post_office(c, rd):
    b = bank('indiapost')
    dbase(c, b, 'opened')
    p = pick([100000, 200000, 300000, 500000]) * 100
    yrs = pick([1, 2, 3, 5])
    bps = {1: 690, 2: 700, 3: 710, 5: 750}[yrs]
    start = rd
    end = add_months(start, 12 * yrs)
    no, l4 = fd_no('IN', 10)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rs_dot')
    lab_cur(c, 'INR', ps)
    c.body = '\n'.join([
        'Department of Posts, India', 'Post Office Savings Bank', '',
        f'Dear Customer, your {yrs} Year Time Deposit account {lab_l4(c, no, l4)} has been opened at {pick(["Koramangala", "Vashi", "T Nagar", "Ernakulam HO"])} Post Office.',
        f'Deposit: {ps}  Rate: {lab_rate(c, bps, "pct")} p.a. (compounded quarterly)',
        f'Date of opening: {lab_date(c, "start_on", start, "d/m/Y")}  Date of maturity: {lab_date(c, "matures_on", end, "d/m/Y")}', '',
        'India Post'])
    c.frm = 'India Post <posb@indiapost.gov.in>'
    c.subject = 'Time Deposit account opened'
    c.tags += ['plain', 'post_office']


def o_ae_html(c, rd):
    b = bank(pick(['enbd', 'adcb', 'fab', 'mashreq', 'rak', 'cbd', 'nbf', 'hsbcae', 'wio']))
    dbase(c, b, 'opened')
    cur = 'USD' if R.random() < 0.15 else 'AED'
    p = fd_amount(cur)
    bps = fd_rate('AE')
    start = rd
    months = pick([1, 3, 6, 12])
    end = add_months(start, months)
    interest = int(round(p * bps / 10000 * (end - start).days / 365))
    no, l4 = fd_no('AE', pick([12, 13, 16]))
    st = pick(['d/m/Y', 'd Mon Y', 'd-Mon-Y'])
    ps = dlab_money(c, 'principal_minor', cur, p, 'aed' if cur == 'AED' else 'usd')
    lab_cur(c, cur, ps)
    rows = [('Deposit number', lab_l4(c, no, l4)), ('Deposit amount', ps),
            ('Interest rate', lab_rate(c, bps, pick(['pct_pa', 'pct2']))),
            ('Value date', lab_date(c, 'start_on', start, st)), ('Maturity date', lab_date(c, 'matures_on', end, st))]
    if R.random() < 0.5:
        rows.append(('Interest at maturity', money(cur, interest, 'aed' if cur == 'AED' else 'usd')))
        c.tags.append('two_amounts')
    else:
        rows.append(('Maturity amount', dlab_money(c, 'maturity_amount_minor', cur, p + interest, 'aed' if cur == 'AED' else 'usd')))
    rows.append(('On maturity', pick(['Credit principal and interest to account', 'Auto renew principal, credit interest', 'Auto renew principal and interest'])))
    inner = (f'<p>Dear {person()},</p><p>Your fixed deposit has been placed successfully.</p>' + html_rows(rows) +
             f'<p>Breaking the deposit before maturity may reduce the interest you receive.</p><p>{b["name"]} PJSC is regulated by the Central Bank of the UAE.</p>')
    c.body = html_wrap(inner, bshort(b), '#00335f')
    c.frm = dsender(b)
    c.subject = pick(['Fixed deposit confirmation', 'Your deposit is placed', 'Fixed Deposit - booking confirmation'])
    c.tags += ['html', 'table'] + (['usd'] if cur == 'USD' else [])


def o_islamic(c, rd):
    b = bank(pick(['dib', 'adib', 'eib', 'sib_ae', 'ajman']))
    dbase(c, b, 'opened')
    p = fd_amount('AED')
    bps = R.choice(range(300, 480, 5))
    start = rd
    months = pick([3, 6, 12, 24])
    end = add_months(start, months)
    no, l4 = fd_no('AE', 14)
    contract = pick(['Wakala', 'Mudaraba', 'Murabaha'])
    st = pick(['d/m/Y', 'd Month Y'])
    ps = dlab_money(c, 'principal_minor', 'AED', p, pick(['aed', 'aed_after']))
    lab_cur(c, 'AED', ps)
    c.body = '\n'.join([
        f'Dear {person()},', '',
        f'Your {contract} Term Investment Deposit has been booked.', '',
        colon_rows([('Investment account', lab_l4(c, no, l4)), ('Investment amount', ps),
                    ('Expected profit rate', lab_rate(c, bps, 'pct2') + ' per annum'),
                    ('Start date', lab_date(c, 'start_on', start, st)), ('Maturity date', lab_date(c, 'matures_on', end, st)),
                    ('Profit distribution', 'At maturity')]), '',
        'The expected profit rate is indicative and not guaranteed. Actual profit depends on the performance of the investment pool, as approved by our Internal Sharia Supervision Committee.', '',
        f'{b["name"]}'])
    c.frm = dsender(b, 'investments')
    c.subject = pick([f'{contract} deposit confirmation', 'Term investment deposit booked'])
    c.tags += ['plain', 'islamic', 'profit_rate']


def o_arabic_sms(c, rd):
    b = bank(pick(['enbd', 'adcb', 'fab', 'dib', 'mashreq', 'adib']))
    dbase(c, b, 'opened')
    p = fd_amount('AED')
    bps = fd_rate('AE')
    end = add_months(rd, pick([3, 6, 12]))
    no, l4 = fd_no('AE')
    whole = p // 100
    ar = f'تم فتح وديعة ثابتة رقم XXX{l4} بمبلغ {group_w(whole)}.00 درهم بنسبة {bps / 100:.2f}% تستحق في {fdate(end, "d/m/Y")}.'
    ps = dlab_money(c, 'principal_minor', 'AED', p, 'aed')
    lab_cur(c, 'AED', ps)
    en = (f'Your Fixed Deposit XXX{l4} of {ps} is booked at {lab_rate(c, bps, "pct2")}, maturing '
          f'{lab_date(c, "matures_on", end, "d/m/Y")}.')
    c.lab('last4', l4, f'XXX{l4}')
    c.body = ar + '\n' + en if R.random() < 0.5 else en + ' ' + ar
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'arabic', 'bilingual']


def o_hindi_sms(c, rd):
    b = bank(pick(['sbi', 'bob', 'pnb', 'canara', 'union']))
    dbase(c, b, 'opened')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    end, ten = tenure_end(rd, 'IN')
    no, l4 = fd_no('IN', 11)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rs_dot')
    lab_cur(c, 'INR', ps)
    md = lab_date(c, 'matures_on', end, 'd-m-Y')
    rt = lab_rate(c, bps, 'pct')
    c.lab('last4', l4, f'XX{l4}')
    c.body = (f'प्रिय ग्राहक, आपकी सावधि जमा खाता संख्या XX{l4} में {ps} जमा किए गए, ब्याज दर {rt}, परिपक्वता तिथि {md}. '
              f'Dear Customer, FD a/c XX{l4} opened with {ps} @{rt}, maturity {md} -{bshort(b)}')
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'hindi', 'bilingual']


def o_nre_fcnr(c, rd):
    b = bank(pick(['federal', 'sib', 'icici', 'hdfc', 'sbi']))
    dbase(c, b, 'opened')
    fcnr = R.random() < 0.45
    cur = 'USD' if fcnr else 'INR'
    p = fd_amount(cur)
    bps = R.choice(range(420, 560, 5)) if fcnr else fd_rate('IN')
    start = rd
    end = add_months(start, pick([12, 24, 36]))
    no, l4 = fd_no('IN', 14)
    st = pick(['d-Mon-Y', 'd/m/Y'])
    ps = dlab_money(c, 'principal_minor', cur, p, 'usd' if fcnr else 'inr')
    lab_cur(c, cur, ps)
    c.body = '\n'.join([
        f'Dear {person()},', '',
        f'We confirm the opening of your {"FCNR (B) USD" if fcnr else "NRE"} term deposit.', '',
        dotted([('Deposit account', lab_l4(c, no, l4)), ('Amount', ps), ('Rate', lab_rate(c, bps, 'pct_pa')),
                ('Opened on', lab_date(c, 'start_on', start, st)), ('Matures on', lab_date(c, 'matures_on', end, st)),
                ('Funded from', f'NRE savings XXXX{digits(4)} (remittance from UAE)')]), '',
        'Interest on NRE and FCNR deposits is exempt from Indian income tax for non-residents.', '',
        f'NRI Services, {b["name"]}'])
    c.frm = dsender(b, 'nri')
    c.subject = pick(['NRI term deposit confirmation', 'Your deposit has been opened'])
    c.tags += ['plain', 'nri', 'dotted_leaders'] + (['usd'] if fcnr else ['nre'])


def o_coop(c, rd):
    b = bank(pick(['saraswat', 'cosmos']))
    dbase(c, b, 'opened')
    p = fd_amount('INR')
    bps = R.choice(range(650, 800, 5))
    start = rd
    end, ten = tenure_end(start, 'IN')
    no, l4 = fd_no('IN', 15)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rs_slash' if p % 100 == 0 else 'rs_dot')
    lab_cur(c, 'INR', ps)
    c.body = '\n'.join([
        f'{b["name"].upper()} LTD. (Scheduled Bank)', 'TERM DEPOSIT RECEIPT', '',
        f'Receipt No : {lab_l4(c, no, l4)}',
        f'Amount     : {ps}',
        f'Rate       : {lab_rate(c, bps, "pct2")}',
        f'Period     : {ten}',
        f'From       : {lab_date(c, "start_on", start, "d.m.Y")}',
        f'Due Date   : {lab_date(c, "matures_on", end, "d.m.Y")}', '', 'Branch Manager'])
    c.frm = dsender(b)
    c.subject = 'Term Deposit Receipt'
    c.tags += ['plain', 'cooperative']


BANKS.update({
    'iob': ('Indian Overseas Bank', ['indian overseas bank', 'iob'], 'iob.in', 'IN', 'IOBCHN'),
    'indianbank': ('Indian Bank', ['indian bank'], 'indianbank.in', 'IN', 'INDBNK'),
    'csb': ('CSB Bank', ['csb bank', 'csb'], 'csb.co.in', 'IN', 'CSBBNK'),
    'esaf': ('ESAF Small Finance Bank', ['esaf small finance bank', 'esaf'], 'esafbank.com', 'IN', 'ESAFBK'),
    'mahb': ('Bank of Maharashtra', ['bank of maharashtra'], 'bankofmaharashtra.in', 'IN', 'MAHABK'),
})


def fwd_wrap(c, inner_body, inner_from, inner_subject, note=None):
    """Wraps a mail as a forward by the customer to themself or family."""
    who = person()
    to = f'{who.split()[0].lower()}.{pick(["home", "family", "docs"])}@example.com'
    note = note or pick(['FYI, keep this for the tax file.', 'Saving this here.',
                         'Pls file this with the other deposit papers', 'fwd for records'])
    d = fdate(dt.date(2026, 10, 1) + dt.timedelta(days=R.randint(0, 60)), 'Mon d, Y')
    c.body = f'{note}\n\n{fwd_header(inner_from, d + " at 10:" + str(R.randint(10, 59)) + " AM", inner_subject, to)}\n{inner_body}'
    c.frm = f'{who} <{who.split()[0].lower()}{R.randint(1, 99)}@example.com>'
    c.subject = 'Fwd: ' + inner_subject
    c.tags.append('forward')


# ------------------------------------------------------------ FD opened (more)
def o_forward_advice(c, rd):
    b = bank(pick(['hdfc', 'icici', 'kotak', 'canara', 'idfc', 'csb', 'indianbank']))
    dbase(c, b, 'opened')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    start = rd - dt.timedelta(days=R.randint(1, 9))
    end, ten = tenure_end(start, 'IN')
    no, l4 = fd_no('IN')
    st = pick(['d-MON-Y', 'd/m/Y', 'Y-m-d'])
    ps = dlab_money(c, 'principal_minor', 'INR', p, pick(['inr', 'inr_west', 'rs_dot']))
    lab_cur(c, 'INR', ps)
    inner = '\n'.join([
        f'Dear {person()},', '',
        'Sub: Confirmation of Fixed Deposit booked through Internet Banking', '',
        colon_rows([('FD Account Number', lab_l4(c, no, l4)), ('Amount', ps),
                    ('Value Date', lab_date(c, 'start_on', start, st)), ('Tenor', ten),
                    ('Interest Rate (p.a.)', lab_rate(c, bps, 'pct2')),
                    ('Maturity Date', lab_date(c, 'matures_on', end, st)),
                    ('Maturity Instruction', pick(['Renew principal and interest', 'Credit to linked account']))]), '',
        'Regards,', f'{b["name"]}'])
    fwd_wrap(c, inner, dsender(b), pick(['Fixed Deposit Confirmation', 'Your FD booking details']))
    c.tags += ['plain', 'colon_rows']


def o_pdf_advice(c, rd):
    b = bank(pick(['sbi', 'bob', 'pnb', 'union', 'iob', 'mahb', 'indianbank']))
    dbase(c, b, 'opened')
    p = fd_amount('INR', big=True)
    bps = fd_rate('IN')
    start = rd
    end, ten = tenure_end(start, 'IN')
    no, l4 = fd_no('IN', 11)
    mv = maturity_value(p, bps, start, end)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'inr_bare')
    lab_cur(c, 'INR', '(in Rs.)')
    lines = [
        f'{b["name"].upper()}', f'Branch: {pick(["MG Road", "Anna Nagar", "Andheri East", "Kakkanad", "Salt Lake"])}   IFSC: {b["sms"][:4]}0{digits(6)}',
        '', 'TERM DEPOSIT ADVICE', 'Page 1 of 1', '',
        f'A/c No. {lab_l4(c, no, l4)}          Product: {pick(["MOD Deposit", "Kamdhenu Deposit", "Special TD", "Fixed Deposit - Quarterly Compounding"])}',
        f'Customer Name: {person().upper()}', '',
        'Amount (in Rs.)   Date of Deposit   Period      Rate      Maturity Date    Maturity Value (in Rs.)',
        '----------------  ----------------  ----------  --------  ---------------  ----------------------',
        f'{ps:<17} {lab_date(c, "start_on", start, "d/m/Y"):<17} {ten:<11} {lab_rate(c, bps, "pct2"):<9} '
        f'{lab_date(c, "matures_on", end, "d/m/Y"):<16} {dlab_money(c, "maturity_amount_minor", "INR", mv, "inr_bare")}',
        '', f'Amount in words: Rupees {pick(["(see figures)", "as above"])} only',
        'This is a computer generated advice and does not require signature.',
        f'{fdate(rd, "d/m/Y")} {R.randint(10, 18)}:{R.randint(10, 59)}:{R.randint(10, 59)}  User: CBS{digits(4)}']
    c.body = '\n'.join(lines)
    c.frm = dsender(b, 'estatement')
    c.subject = pick(['Term Deposit Advice', 'e-Advice for your term deposit'])
    c.tags += ['plain', 'pdf_text', 'columns', 'psu']


def o_tamil_sms(c, rd):
    b = bank(pick(['iob', 'indianbank', 'canara']))
    dbase(c, b, 'opened')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    end = add_months(rd, pick([12, 24, 36]))
    no, l4 = fd_no('IN', 15)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rs_dot')
    lab_cur(c, 'INR', ps)
    md = lab_date(c, 'matures_on', end, 'd-m-Y')
    rt = lab_rate(c, bps, 'pct')
    c.lab('last4', l4, f'XXXX{l4}')
    ta = f'உங்கள் வைப்பு கணக்கு XXXX{l4} தொடங்கப்பட்டது. தொகை {ps}, வட்டி {rt}, முதிர்வு தேதி {md}.'
    en = f'Your deposit XXXX{l4} for {ps} at {rt} opened. Maturity {md}. -{bshort(b)}'
    c.body = ta + ' ' + en
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'tamil', 'bilingual']


# ------------------------------------------------------------ FD renewed
def f_ren_in_email(c, rd):
    b = bank(pick(['hdfc', 'icici', 'axis', 'sbi', 'kotak', 'federal', 'yes', 'canara']))
    dbase(c, b, 'renewed')
    old_p = fd_amount('INR')
    old_bps = fd_rate('IN')
    start = rd - dt.timedelta(days=R.randint(0, 2))
    old_start = add_months(start, -12)
    newp = maturity_value(old_p, old_bps, old_start, start)
    newp = newp - newp % 100 if R.random() < 0.3 else newp
    bps = fd_rate('IN')
    end, ten = tenure_end(start, 'IN')
    no, l4 = fd_no('IN')
    st = pick(['d-Mon-Y', 'd/m/Y', 'd Month Y'])
    ps = dlab_money(c, 'principal_minor', 'INR', newp, pick(['inr', 'rs_dot', 'rupee_dec']))
    lab_cur(c, 'INR', ps)
    rows = [('Deposit number', lab_l4(c, no, l4)),
            ('Previous principal', money('INR', old_p, 'inr' if 'INR' in ps else 'rs_dot')),
            ('Renewed principal', ps), ('Renewed on', lab_date(c, 'start_on', start, st)),
            ('New tenure', ten), ('Rate of interest', lab_rate(c, bps, 'pct_pa')),
            ('New maturity date', lab_date(c, 'matures_on', end, st))]
    body = '\n'.join([f'Dear {person()},', '',
                      f'Your Fixed Deposit has been auto renewed as per your standing instruction.', '',
                      dotted(rows, 26), '',
                      'Interest for the renewed period will be paid as per the existing payout option.', '',
                      f'Team {bshort(b)}'])
    c.body = body
    c.frm = dsender(b)
    c.subject = pick(['Your Fixed Deposit has been renewed', f'FD {masked(no, l4, "x")} auto renewal', 'Auto renewal of your deposit'])
    c.tags += ['plain', 'dotted_leaders', 'two_amounts']


def f_ren_sms(c, rd):
    cty = 'AE' if R.random() < 0.3 else 'IN'
    b = bank(pick(['sbi', 'hdfc', 'icici', 'pnb', 'bob', 'au', 'equitas', 'idfc']) if cty == 'IN' else pick(['enbd', 'adcb', 'fab', 'rak', 'mashreq']))
    dbase(c, b, 'renewed')
    cur = 'INR' if cty == 'IN' else 'AED'
    p = fd_amount(cur) + (R.randint(1, 9999) * 100 if R.random() < 0.5 else 0)
    bps = fd_rate(cty)
    end = add_months(rd, pick([3, 6, 12, 12, 24]))
    no, l4 = fd_no(cty)
    m = pick([f'XX{l4}', f'XXXX{l4}', f'*{l4}'])
    lab_l4(c, m, l4)
    ps = dlab_money(c, 'principal_minor', cur, p, pick(['rs_dot', 'inr', 'rs_plain']) if cur == 'INR' else pick(['aed', 'aed_tight']))
    lab_cur(c, cur, ps)
    rt = lab_rate(c, bps, pick(['pct', 'pct2']))
    md = lab_date(c, 'matures_on', end, pick(['d-Mon-y', 'd/m/Y', 'd-m-Y']))
    c.body = pick([
        f'Your FD {m} has been renewed for {ps} @{rt} till {md}. -{bshort(b)}',
        f'{bshort(b)}: Deposit {m} renewed. New principal {ps}, ROI {rt}, new maturity date {md}.',
        f'Dear Customer, TD A/c {m} is rolled over with {ps} at {rt} p.a. maturing on {md}. Call {phone_in() if cty == "IN" else "600 54 0000"} for queries.',
    ])
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain']


def f_ren_ae_html(c, rd):
    b = bank(pick(['enbd', 'adcb', 'fab', 'mashreq', 'cbd', 'nbf', 'hsbcae']))
    dbase(c, b, 'renewed')
    cur = 'USD' if R.random() < 0.2 else 'AED'
    p = fd_amount(cur)
    bps = fd_rate('AE')
    start = rd
    end = add_months(start, pick([1, 3, 6, 12]))
    old_int = int(round(p * fd_rate('AE') / 10000 * 0.25))
    no, l4 = fd_no('AE', 13)
    st = pick(['d/m/Y', 'd Mon Y'])
    sty = 'aed' if cur == 'AED' else 'usd_sign'
    ps = dlab_money(c, 'principal_minor', cur, p, sty)
    lab_cur(c, cur, ps)
    rows = [('Deposit reference', lab_l4(c, no, l4)), ('Principal rolled over', ps),
            ('Interest paid to account', money(cur, old_int, sty)),
            ('New start date', lab_date(c, 'start_on', start, st)), ('New maturity date', lab_date(c, 'matures_on', end, st)),
            ('Rate', lab_rate(c, bps, 'pct_pa'))]
    inner = (f'<p>Dear Valued Customer,</p><p>Your fixed deposit matured and has been rolled over for a further term. '
             'The interest earned has been credited to your current account.</p>' + html_rows(rows) +
             '<p>Want a different term next time? Update your maturity instruction in the app.</p>')
    c.body = html_wrap(inner, bshort(b), '#7a0026')
    c.frm = dsender(b)
    c.subject = pick(['Your deposit has been rolled over', 'Fixed deposit renewal advice'])
    c.tags += ['html', 'table', 'two_amounts'] + (['usd'] if cur == 'USD' else [])


def f_ren_islamic_ar(c, rd):
    b = bank(pick(['dib', 'adib', 'eib', 'sib_ae', 'ajman']))
    dbase(c, b, 'renewed')
    p = fd_amount('AED')
    bps = R.choice(range(280, 460, 5))
    start = rd
    end = add_months(start, pick([3, 6, 12]))
    no, l4 = fd_no('AE', 12)
    ps = dlab_money(c, 'principal_minor', 'AED', p, 'aed')
    lab_cur(c, 'AED', ps)
    st = 'd/m/Y'
    sd = lab_date(c, 'start_on', start, st)
    md = lab_date(c, 'matures_on', end, st)
    c.lab('last4', l4, f'***{l4}')
    rt = lab_rate(c, bps, 'pct2')
    c.body = '\n'.join([
        f'عميلنا العزيز، تم تجديد وديعة الوكالة رقم ***{l4} بمبلغ {group_w(p // 100)}.00 درهم حتى {md}.', '',
        f'Dear Customer, your Wakala deposit ***{l4} has been renewed.',
        f'Amount: {ps}', f'Anticipated profit rate: {rt}', f'Renewal date: {sd}', f'Maturity: {md}', '',
        'Profit is not guaranteed and is subject to the actual return of the Wakala pool.', b['name']])
    c.frm = dsender(b, 'wakala')
    c.subject = pick(['Wakala deposit renewal', 'تجديد الوديعة / Deposit renewed'])
    c.tags += ['plain', 'islamic', 'arabic', 'bilingual']


def f_ren_notice(c, rd):
    """About to mature, will roll over: renewed, kind_alt matured."""
    b = bank(pick(['hdfc', 'icici', 'axis', 'sbi', 'kotak', 'idfc', 'indus', 'enbd', 'adcb', 'fab']))
    dbase(c, b, 'renewed', 'matured')
    cty = b['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    p = fd_amount(cur)
    bps = fd_rate(cty)
    due = rd + dt.timedelta(days=R.randint(5, 20))
    no, l4 = fd_no(cty)
    mv = maturity_value(p, bps, add_months(due, -12), due)
    st = pick(['d-Mon-Y', 'd Month Y', 'dth Month Y'])
    sty = 'inr' if cur == 'INR' else 'aed'
    ps = dlab_money(c, 'principal_minor', cur, p, sty)
    lab_cur(c, cur, ps)
    mvs = dlab_money(c, 'maturity_amount_minor', cur, mv, sty)
    body = '\n'.join([
        f'Dear {person()},', '',
        f'Your fixed deposit {lab_l4(c, masked(no, l4, pick(["x", "star"])), l4)} of {ps} is due to mature on '
        f'{lab_date(c, "matures_on", due, st)}. The maturity value is {mvs}.', '',
        'As per your instruction on record, the deposit will be renewed automatically for the same period at the '
        'interest rate applicable on the date of renewal. You do not need to do anything.', '',
        'If you would like the money credited to your account instead, change the maturity instruction at least '
        'two working days before the maturity date.', '', f'{b["name"]}'])
    c.body = body
    c.frm = dsender(b)
    c.subject = pick(['Your fixed deposit is maturing soon', 'Upcoming maturity of your FD', 'FD maturity intimation'])
    c.tags += ['plain', 'notice', 'auto_renew']


def f_ren_nbfc(c, rd):
    b = bank(pick(['bajajfin', 'shriram', 'mahfin', 'sundaram']))
    dbase(c, b, 'renewed')
    p = pick([50000, 100000, 200000, 300000]) * 100 + R.choice([0, R.randint(1000, 30000) * 100])
    bps = R.choice(range(730, 880, 5))
    start = rd - dt.timedelta(days=R.randint(0, 4))
    months = pick([12, 24, 36])
    end = add_months(start, months)
    old_no = f'{nz_digits(10)}'
    no, l4 = fd_no('IN', 12)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rs_dot')
    lab_cur(c, 'INR', ps)
    c.body = '\n'.join([
        'RENEWAL ADVICE', f'{b["name"]} Limited - Fixed Deposit Programme', '',
        f'Old FDR No       : {old_no}',
        f'New FDR No       : {lab_l4(c, no, l4)}',
        f'Renewal Amount   : {ps}',
        f'Period           : {months} months',
        f'Rate of Interest : {lab_rate(c, bps, "pct_pa")}',
        f'Effective Date   : {lab_date(c, "start_on", start, "d.m.Y")}',
        f'Maturity Date    : {lab_date(c, "matures_on", end, "d.m.Y")}', '',
        'Interest will be paid by ECS to your registered bank account. TDS, if any, will be deducted at source.', '',
        'For Fixed Deposit Department'])
    c.frm = dsender(b, 'fd')
    c.subject = pick(['Renewal of your Fixed Deposit', 'FD renewal advice'])
    c.tags += ['plain', 'nbfc', 'corporate_fd', 'two_numbers']


# ------------------------------------------------------------ FD matured
def f_mat_in_email(c, rd):
    b = bank(pick(['sbi', 'hdfc', 'icici', 'axis', 'bob', 'union', 'canara', 'rbl', 'csb']))
    dbase(c, b, 'matured')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    end = rd - dt.timedelta(days=R.randint(0, 1))
    start = add_months(end, -pick([12, 24, 36]))
    mv = maturity_value(p, bps, start, end)
    no, l4 = fd_no('IN')
    st = pick(['d/m/Y', 'd-Mon-Y'])
    sty = pick(['inr', 'rs_dot', 'rupee_dec'])
    ps = dlab_money(c, 'principal_minor', 'INR', p, sty)
    lab_cur(c, 'INR', ps)
    rows = [('Deposit account', lab_l4(c, no, l4)), ('Principal', ps),
            ('Date of deposit', lab_date(c, 'start_on', start, st)),
            ('Maturity date', lab_date(c, 'matures_on', end, st)),
            ('Rate', lab_rate(c, bps, 'pct2')),
            ('Maturity proceeds', dlab_money(c, 'maturity_amount_minor', 'INR', mv, sty)),
            ('Credited to', f'Savings account XXXXXX{digits(4)}')]
    if R.random() < 0.5:
        tds = int(round((mv - p) * 0.10))
        rows.insert(6, ('TDS deducted', money('INR', tds, sty)))
        c.tags.append('tds')
    c.body = '\n'.join([f'Dear {person()},', '', 'Your Fixed Deposit has matured and the proceeds have been credited to your account.', '',
                        colon_rows(rows), '', 'We hope to serve you again. Book a new FD in seconds on our app.', '', f'{b["name"]}'])
    c.frm = dsender(b)
    c.subject = pick(['Fixed Deposit matured', 'Maturity proceeds credited', 'Your FD has matured'])
    c.tags += ['plain', 'colon_rows', 'two_accounts']


def f_mat_sms(c, rd):
    cty = 'IN' if R.random() < 0.7 else 'AE'
    b = bank(pick(['sbi', 'hdfc', 'icici', 'kotak', 'pnb', 'federal', 'ujjivan', 'suryoday']) if cty == 'IN' else pick(['enbd', 'adcb', 'fab', 'wio', 'dib']))
    dbase(c, b, 'matured')
    cur = 'INR' if cty == 'IN' else 'AED'
    p = fd_amount(cur)
    bps = fd_rate(cty)
    end = rd
    mv = maturity_value(p, bps, add_months(end, -12), end)
    no, l4 = fd_no(cty)
    m = pick([f'XX{l4}', f'XXX{l4}', f'ending {l4}'])
    lab_l4(c, m, l4)
    sty = pick(['rs_dot', 'inr', 'rs_dec_nospace']) if cur == 'INR' else pick(['aed', 'aed_tight'])
    mvs = dlab_money(c, 'maturity_amount_minor', cur, mv, sty)
    lab_cur(c, cur, mvs)
    d = lab_date(c, 'matures_on', end, pick(['d-Mon-y', 'd/m/y', 'd-m-Y', 'd Mon Y']))
    c.body = pick([
        f'FD {m} matured on {d}. {mvs} credited to A/c XX{digits(4)}. -{bshort(b)}',
        f'{bshort(b)}: Your deposit {m} has matured. Maturity proceeds of {mvs} paid to your account on {d}.',
        f'Dear Customer, maturity amt {mvs} of TD {m} (matured {d}) has been transferred to your SB A/c. Thank you.',
    ])
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'two_accounts']


def f_mat_ae(c, rd):
    b = bank(pick(['enbd', 'adcb', 'fab', 'mashreq', 'rak', 'cbd', 'adib', 'dib']))
    dbase(c, b, 'matured')
    isl = b['key'] in ('adib', 'dib')
    cur = 'AED'
    p = fd_amount(cur)
    bps = fd_rate('AE')
    end = rd
    start = add_months(end, -pick([3, 6, 12]))
    interest = int(round(p * bps / 10000 * (end - start).days / 365))
    no, l4 = fd_no('AE', 14)
    st = pick(['d Mon Y', 'd/m/Y', 'Month d, Y'])
    ps = dlab_money(c, 'principal_minor', cur, p, 'aed')
    lab_cur(c, cur, ps)
    word = 'profit' if isl else 'interest'
    rows = [('Deposit no.', lab_l4(c, no, l4)), ('Principal', ps),
            (f'{word.capitalize()} earned', money(cur, interest, 'aed')),
            ('Total credited', dlab_money(c, 'maturity_amount_minor', cur, p + interest, 'aed')),
            ('Start date', lab_date(c, 'start_on', start, st)), ('Maturity date', lab_date(c, 'matures_on', end, st))]
    if isl:
        rows.insert(2, ('Expected profit rate', lab_rate(c, bps, 'pct2')))
    else:
        rows.insert(2, ('Interest rate', lab_rate(c, bps, 'pct_pa')))
    inner = ('<p>Dear Customer,</p><p>Your ' + ('term investment' if isl else 'fixed deposit') +
             ' has matured. The principal and ' + word + ' have been credited to your account.</p>' + html_rows(rows) +
             '<p>Thank you for banking with us.</p>')
    c.body = html_wrap(inner, bshort(b), '#004b3a')
    c.frm = dsender(b)
    c.subject = pick(['Your deposit has matured', 'Maturity of your deposit', 'Deposit maturity credit'])
    c.tags += ['html', 'table', 'two_amounts'] + (['islamic'] if isl else [])


def f_mat_po(c, rd):
    b = bank('indiapost')
    dbase(c, b, 'matured')
    p = pick([100000, 200000, 500000, 900000]) * 100
    yrs = pick([1, 2, 3, 5])
    bps = {1: 690, 2: 700, 3: 710, 5: 750}[yrs]
    end = rd
    start = add_months(end, -12 * yrs)
    mv = maturity_value(p, bps, start, end)
    no, l4 = fd_no('IN', 10)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rs_slash' if p % 100 == 0 else 'rs_dot')
    lab_cur(c, 'INR', ps)
    c.body = '\n'.join([
        'POSB: Dear Customer,', f'Your {yrs} year TD A/c {lab_l4(c, no, l4)} (deposit {ps}) matured on '
        f'{lab_date(c, "matures_on", end, "d-m-Y")}. Maturity value {dlab_money(c, "maturity_amount_minor", "INR", mv, "rs_dot")} '
        'transferred to your POSB savings account.', 'Visit your post office for any help. India Post'])
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'post_office']


def f_mat_digest(c, rd):
    b = bank(pick(['au', 'equitas', 'idfc', 'kotak', 'wio', 'esaf']))
    dbase(c, b, 'matured')
    cur = 'AED' if b['country'] == 'AE' else 'INR'
    p = fd_amount(cur)
    bps = fd_rate(b['country'], sfb=True)
    end = rd - dt.timedelta(days=1)
    mv = maturity_value(p, bps, add_months(end, -12), end)
    no, l4 = fd_no(b['country'], 12)
    sty = 'rupee_dec' if cur == 'INR' else 'aed'
    items = [
        f'\u2022 {fdate(rd, "d Mon")}  UPI payment of {money(cur, amt(80, 900, frac=True), sty)} to a merchant',
        f'\u2022 {fdate(end, "d Mon")}  Your FD ••{lab_l4(c, l4, l4)} matured on {lab_date(c, "matures_on", end, "d Mon Y")}: '
        f'{dlab_money(c, "maturity_amount_minor", cur, mv, sty)} moved to your savings account',
        f'\u2022 {fdate(end, "d Mon")}  Interest of {money(cur, amt(20, 400, frac=True), sty)} credited to savings',
        f'\u2022 {fdate(rd, "d Mon")}  New offer: FD rates up to {fd_rate(b["country"], sfb=True) / 100:.2f}% p.a.',
    ]
    lab_cur(c, cur, c.ev['maturity_amount_minor'])
    c.body = '\n'.join([f'Your {bshort(b)} activity this week', ''] + items + ['', 'Open the app for details. You can switch off this digest in Settings > Notifications.'])
    c.frm = dsender(b, 'notifications')
    c.subject = pick(['Your weekly account digest', 'What happened in your account this week'])
    c.tags += ['plain', 'app_digest', 'noise_lines']


def f_mat_notice_payout(c, rd):
    """About to mature, will be paid out (no renewal): matured."""
    b = bank(pick(['sbi', 'pnb', 'canara', 'union', 'bob', 'federal', 'mashreq', 'rak']))
    dbase(c, b, 'matured')
    cty = b['country']
    cur = 'INR' if cty == 'IN' else 'AED'
    p = fd_amount(cur)
    bps = fd_rate(cty)
    due = rd + dt.timedelta(days=R.randint(3, 15))
    no, l4 = fd_no(cty)
    st = pick(['d/m/Y', 'd-Mon-Y'])
    sty = 'rs_dot' if cur == 'INR' else 'aed_after'
    ps = dlab_money(c, 'principal_minor', cur, p, sty)
    lab_cur(c, cur, ps)
    c.body = '\n'.join([
        f'Dear {person()},', '',
        f'This is to inform you that your term deposit {lab_l4(c, no, l4)} for {ps} at {lab_rate(c, bps, "pct2")} '
        f'will mature on {lab_date(c, "matures_on", due, st)}.', '',
        'As per the maturity instruction on record, the principal and interest will be credited to your linked '
        'account on the maturity date and the deposit will be closed.', '',
        'Wish to keep it invested? Visit the branch or use internet banking to book a new deposit.', '',
        f'Regards,\n{b["name"]}'])
    c.frm = dsender(b)
    c.subject = pick(['Maturity intimation', 'Your term deposit matures soon'])
    c.tags += ['plain', 'notice', 'payout']


def f_mat_malayalam(c, rd):
    b = bank(pick(['federal', 'sib', 'csb', 'esaf']))
    dbase(c, b, 'matured')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    mv = maturity_value(p, bps, add_months(rd, -12), rd)
    no, l4 = fd_no('IN', 14)
    mvs = dlab_money(c, 'maturity_amount_minor', 'INR', mv, 'rs_dot')
    lab_cur(c, 'INR', mvs)
    d = lab_date(c, 'matures_on', rd, 'd-m-Y')
    c.lab('last4', l4, f'XX{l4}')
    c.body = (f'പ്രിയ ഉപഭോക്താവേ, നിങ്ങളുടെ സ്ഥിര നിക്ഷേപം XX{l4} {d} ന് കാലാവധി പൂർത്തിയായി. {mvs} നിങ്ങളുടെ അക്കൗണ്ടിലേക്ക് ക്രെഡിറ്റ് ചെയ്തു. '
              f'Your FD XX{l4} matured on {d}; {mvs} credited to your account. -{bshort(b)}')
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'malayalam', 'bilingual']


# ------------------------------------------------------------ FD closed
def f_close_premature(c, rd):
    b = bank(pick(['hdfc', 'icici', 'axis', 'kotak', 'sbi', 'idfc', 'yes', 'au']))
    dbase(c, b, 'closed')
    p = fd_amount('INR')
    bps = fd_rate('IN')
    start = add_months(rd, -pick([4, 7, 9, 14]))
    orig_end = add_months(start, pick([24, 36]))
    no, l4 = fd_no('IN')
    days = (rd - start).days
    payout = int(round(p * (1 + (bps - 100) / 10000 * days / 365)))
    st = pick(['d-Mon-Y', 'd/m/Y'])
    sty = pick(['inr', 'rs_dot'])
    ps = dlab_money(c, 'principal_minor', 'INR', p, sty)
    lab_cur(c, 'INR', ps)
    rows = [('FD number', lab_l4(c, no, l4)), ('Principal amount', ps),
            ('Booked on', lab_date(c, 'start_on', start, st)),
            ('Contracted rate', lab_rate(c, bps, 'pct_pa')),
            ('Closed on', fdate(rd, st)),
            ('Penalty for premature closure', '1.00%'),
            ('Amount paid out', money('INR', payout, sty))]
    if R.random() < 0.5:
        rows.insert(4, ('Original maturity date', lab_date(c, 'matures_on', orig_end, st)))
        c.tags.append('orig_maturity')
    c.body = '\n'.join([f'Dear {person()},', '', 'As requested, your Fixed Deposit has been closed before maturity.', '',
                        dotted(rows, 32), '', 'The amount has been credited to your linked savings account.', '',
                        f'{bshort(b)} Customer Care'])
    c.frm = dsender(b)
    c.subject = pick(['Premature closure of Fixed Deposit', 'Your FD has been closed', 'FD closure confirmation'])
    c.tags += ['plain', 'dotted_leaders', 'premature', 'two_amounts']


def f_close_sms(c, rd):
    cty = 'IN' if R.random() < 0.65 else 'AE'
    b = bank(pick(['sbi', 'hdfc', 'icici', 'axis', 'bob', 'kotak', 'unity']) if cty == 'IN' else pick(['enbd', 'adcb', 'fab', 'mashreq', 'wio']))
    dbase(c, b, 'closed')
    no, l4 = fd_no(cty)
    m = pick([f'XX{l4}', f'XXXXXX{l4}'])
    lab_l4(c, m, l4)
    cur = 'INR' if cty == 'IN' else 'AED'
    pay = fd_amount(cur) + R.randint(100, 900000)
    d = fdate(rd, pick(['d-Mon-y', 'd/m/Y']))
    c.body = pick([
        f'Your FD {m} has been closed on {d} and {money(cur, pay)} credited to your account. -{bshort(b)}',
        f'{bshort(b)}: Fixed Deposit {m} closed prematurely as requested. Proceeds credited to A/c XX{digits(4)}.',
        f'Deposit {m} closed on {d}. If you did not request this, call us immediately on {phone_in() if cty == "IN" else "800 " + digits(4)}.',
    ])
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'premature']


def f_close_ae(c, rd):
    b = bank(pick(['enbd', 'adcb', 'fab', 'rak', 'cbd', 'hsbcae', 'eib']))
    dbase(c, b, 'closed')
    p = fd_amount('AED')
    bps = fd_rate('AE')
    start = add_months(rd, -pick([1, 2, 4]))
    no, l4 = fd_no('AE', 12)
    ps = dlab_money(c, 'principal_minor', 'AED', p, pick(['aed', 'dhs']))
    lab_cur(c, 'AED', ps)
    inner = ('<p>Dear Customer,</p><p>We have broken your fixed deposit as requested. '
             'As the deposit was closed before maturity, interest has been paid at the reduced rate.</p>' +
             html_rows([('Deposit number', lab_l4(c, no, l4)), ('Deposit amount', ps),
                        ('Placed on', lab_date(c, 'start_on', start, 'd/m/Y')),
                        ('Broken on', fdate(rd, 'd/m/Y')),
                        ('Credited amount', money('AED', p + R.randint(100, 20000), 'aed'))]) +
             '<p>If you did not ask for this, call us straight away.</p>')
    c.body = html_wrap(inner, bshort(b), '#003a70')
    c.frm = dsender(b)
    c.subject = pick(['Fixed deposit break confirmation', 'Your deposit has been closed'])
    c.tags += ['html', 'table', 'premature']


def f_close_fintech(c, rd):
    mk = pick([('Stable Money', 'stablemoney.in'), ('Groww', 'groww.in'), ('Jupiter', 'jupiter.money'), ('Fi Money', 'fi.money')])
    b = bank(pick(['suryoday', 'shivalik', 'unity', 'utkarsh', 'federal', 'equitas']))
    dbase(c, b, 'closed')
    p = pick([5000, 10000, 20000, 25000, 50000]) * 100
    pay = p + R.randint(1000, 300000)
    ps = dlab_money(c, 'principal_minor', 'INR', p, 'rupee')
    lab_cur(c, 'INR', ps)
    c.body = '\n'.join([
        'Withdrawal successful \u2714\ufe0f', '',
        f'Your {b["name"]} FD of {ps} has been withdrawn early.',
        f'{money("INR", pay, "rupee_dec")} will reach your bank account within 1 working day.', '',
        'Interest is paid at the rate for the period the FD stayed invested, less the early withdrawal penalty.', '',
        f'{mk[0]}'])
    c.frm = f'{mk[0]} <hello@{mk[1]}>'
    c.subject = pick(['Your FD withdrawal is processed', 'Withdrawal successful'])
    c.tags += ['plain', 'fintech', 'app_style', 'no_fd_number']


def f_close_hindi(c, rd):
    b = bank(pick(['sbi', 'pnb', 'bob', 'union', 'mahb']))
    dbase(c, b, 'closed')
    no, l4 = fd_no('IN', 11)
    d = fdate(rd, 'd-m-Y')
    c.lab('last4', l4, f'XX{l4}')
    c.body = (f'प्रिय ग्राहक, आपका सावधि जमा खाता XX{l4} दिनांक {d} को बंद कर दिया गया है और राशि आपके बचत खाते में जमा कर दी गई है। '
              f'Dear Customer, your FD A/c XX{l4} has been closed on {d} and the amount credited to your SB a/c. -{bshort(b)}')
    c.frm = sms_from(b)
    c.subject = ''
    c.tags += ['sms', 'plain', 'hindi', 'bilingual']


# ------------------------------------------------------------ FD negatives
def d_rate_promo(c, rd):
    b = bank(pick(['suryoday', 'unity', 'au', 'hdfc', 'enbd', 'rak']))
    c.neg()
    ae = b['country'] == 'AE'
    c.frm = dsender(b, 'offers')
    c.subject = pick(['FD rates revised upwards!', 'Lock in a higher rate today', 'Fixed Deposit special offer'])
    c.body = '\n'.join([
        'Dear Customer,', '',
        f'Earn up to {fd_rate(b["country"], sfb=True) / 100:.2f}% p.a. on a fixed deposit of {"444 days" if not ae else "6 months"}.',
        f'Minimum deposit {money("AED" if ae else "INR", 1000000 if ae else 1000000, "aed" if ae else "rupee")}. Senior citizens get an extra 0.50%.', '',
        'Rates w.e.f. ' + fdate(rd, 'd-Mon-Y') + '. Book now on the app.', '', '*T&C apply.'])
    c.tags += ['plain', 'promo', 'rate_words']


def d_interest_cert(c, rd):
    b = bank(pick(['sbi', 'hdfc', 'icici', 'canara', 'federal']))
    c.neg()
    c.frm = dsender(b, 'estatement')
    c.subject = pick(['Interest certificate for FY 2025-26', 'TDS certificate (Form 16A) for your deposits'])
    rows = [(f'XXXX{digits(4)}', money('INR', amt(2000, 60000, frac=True), 'inr_bare'), money('INR', amt(200, 6000, frac=True), 'inr_bare')) for _ in range(R.randint(2, 4))]
    c.body = '\n'.join([
        f'Dear {person()},', '', 'Please find below the interest paid and tax deducted on your term deposits for the financial year.', '',
        'Deposit A/c      Interest paid (Rs.)   TDS (Rs.)'] + [f'{a:<16} {b2:<21} {t}' for a, b2, t in rows] + [
        '', 'The certificate is attached as a password protected PDF.', '', b['name']])
    c.tags += ['plain', 'tax', 'deposit_words']


def d_loan_against_fd(c, rd):
    b = bank(pick(['icici', 'axis', 'kotak', 'idfc']))
    c.neg()
    c.frm = dsender(b, 'offers')
    c.subject = 'Need funds? Don\'t break your FD'
    c.body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Get an overdraft of up to 90% of your fixed deposit value at just 2% above your FD rate.',
        'Your FD keeps earning interest. No paperwork, instant approval on the app.', '', f'{bshort(b)}'])
    c.tags += ['plain', 'promo', 'loan']


def d_fd_otp(c, rd):
    b = bank(pick(['sbi', 'hdfc', 'au', 'equitas', 'enbd', 'adcb']))
    c.neg()
    c.frm = sms_from(b)
    c.subject = ''
    cur = 'AED' if b['country'] == 'AE' else 'INR'
    c.body = pick([
        f'{nz_digits(6)} is the OTP to book a Fixed Deposit of {money(cur, fd_amount(cur))}. Do not share it with anyone. -{bshort(b)}',
        f'OTP {nz_digits(6)} for premature closure of deposit XX{digits(4)}. Valid 5 mins. If not you, call us. -{bshort(b)}',
    ])
    c.tags += ['sms', 'plain', 'otp']


def d_abandoned_booking(c, rd):
    mk = pick([('Stable Money', 'stablemoney.in'), ('Jiraaf', 'jiraaf.com'), ('Groww', 'groww.in')])
    c.neg()
    c.frm = f'{mk[0]} <updates@{mk[1]}>'
    c.subject = pick(['You left your FD halfway', 'Complete your FD booking'])
    b = bank(pick(['suryoday', 'shivalik', 'unity', 'bajajfin']))
    c.body = '\n'.join([
        f'Hi {pick(FIRST)},', '',
        f'Your {b["name"]} FD at {fd_rate("IN", sfb=True) / 100:.2f}% is waiting. Finish KYC and payment to book it.',
        'Rates can change at any time.', '', 'Complete booking >', '', f'Team {mk[0]}'])
    c.tags += ['plain', 'marketplace', 'abandoned']


def d_rd_instalment(c, rd):
    b = bank(pick(['sbi', 'icici', 'hdfc', 'indiapost']))
    c.neg()
    c.frm = sms_from(b)
    c.subject = ''
    c.body = (f'Rs.{R.choice([500, 1000, 2000, 5000])}.00 debited from A/c XX{digits(4)} towards Recurring Deposit instalment '
              f'for {MON[rd.month - 1]}-{rd.year % 100}. Avl Bal Rs.{group_in(R.randint(5000, 400000))}.{digits(2)} -{bshort(b)}')
    c.tags += ['sms', 'plain', 'rd']


def d_salary_credit(c, rd):
    b = bank(pick(['enbd', 'adcb', 'fab', 'hdfc', 'icici']))
    c.neg()
    cur = 'AED' if b['country'] == 'AE' else 'INR'
    c.frm = sms_from(b)
    c.subject = ''
    c.body = f'{money(cur, amt(8000, 60000, frac=True))} credited to your account XXX{digits(4)} on {fdate(rd, "d/m/Y")} (SALARY). Available balance {money(cur, amt(9000, 90000, frac=True))}.'
    c.tags += ['sms', 'plain', 'credit']


def d_ncd_ipo(c, rd):
    b = bank(pick(['shriram', 'mahfin', 'bajajfin']))
    c.neg()
    c.frm = f'{b["name"]} <invest@{b["domain"]}>'
    c.subject = pick(['Secured NCD issue opens tomorrow', 'Invest in our NCD public issue'])
    c.body = '\n'.join([
        'Public issue of Secured Redeemable Non-Convertible Debentures', '',
        f'Coupon up to {R.choice(range(850, 990, 5)) / 100:.2f}% p.a. | Tenors 24 to 60 months | Rated AA+/Stable',
        f'Issue opens {fdate(rd + dt.timedelta(days=2), "d Mon Y")}, closes {fdate(rd + dt.timedelta(days=16), "d Mon Y")}.', '',
        'Read the prospectus carefully before investing. Apply through your broker or ASBA.'])
    c.tags += ['plain', 'promo', 'ncd']


def d_sweep_promo(c, rd):
    b = bank(pick(['kotak', 'hdfc', 'idfc', 'yes']))
    c.neg()
    c.frm = dsender(b, 'offers')
    c.subject = 'Make your idle savings earn FD interest'
    c.body = '\n'.join(['Dear Customer,', '',
                        f'Activate auto sweep: balances above {money("INR", 5000000, "rupee")} move into a fixed deposit automatically and come back when you need them.',
                        'No lock in. Activate in one tap.', '', bshort(b)])
    c.tags += ['plain', 'promo', 'sweep']


def d_15g(c, rd):
    b = bank(pick(['sbi', 'canara', 'pnb', 'bajajfin']))
    c.neg()
    c.frm = dsender(b)
    c.subject = 'Submit Form 15G/15H to avoid TDS on your deposits'
    c.body = '\n'.join([f'Dear {person()},', '',
                        'If your total income is below the taxable limit, submit Form 15G (or 15H if you are a senior citizen) for the new financial year so that no tax is deducted on your fixed deposit interest.', '',
                        'You can submit it online in two minutes.', '', b['name']])
    c.tags += ['plain', 'tax']


def d_rate_change(c, rd):
    b = bank(pick(['sbi', 'icici', 'mashreq', 'fab']))
    c.neg()
    c.frm = dsender(b)
    c.subject = pick(['Revision in interest rates on term deposits', 'Change in deposit rates'])
    rows = [('7 to 45 days', '3.50%'), ('1 year', f'{fd_rate(b["country"]) / 100:.2f}%'), ('2 to 3 years', f'{fd_rate(b["country"]) / 100:.2f}%'), ('5 years and above', f'{fd_rate(b["country"]) / 100:.2f}%')]
    c.body = '\n'.join([f'Interest rates on fresh deposits and renewals are revised with effect from {fdate(rd, "d.m.Y")}.', ''] +
                       [f'{k:<20} {v}' for k, v in rows] + ['', 'Existing deposits continue at the contracted rate till maturity.', '', b['name']])
    c.tags += ['plain', 'rate_table']


def d_fd_card(c, rd):
    c.neg()
    mk = pick([('OneCard', 'getonecard.app'), ('Kiwi', 'gokiwi.in'), ('SBM Bank', 'sbmbank.co.in')])
    c.frm = f'{mk[0]} <hello@{mk[1]}>'
    c.subject = 'A credit card backed by your FD'
    c.body = '\n'.join([f'Hi {pick(FIRST)},', '',
                        f'Open an FD of just {money("INR", 500000, "rupee")} and get a lifetime free credit card with a limit of 90% of the deposit.',
                        'Build your credit score while your money earns interest.', '', f'Team {mk[0]}'])
    c.tags += ['plain', 'promo', 'secured_card']


def d_nominee(c, rd):
    b = bank(pick(['hdfc', 'axis', 'adcb', 'icici']))
    c.neg()
    c.frm = dsender(b)
    c.subject = 'Add a nominee to your deposits'
    c.body = '\n'.join(['Dear Customer,', '', f'Our records show that one or more of your deposits (for example XXXX{digits(4)}) has no nominee.',
                        'Adding a nominee makes it easy for your family to claim the money. It takes a minute in net banking.', '', bshort(b)])
    c.tags += ['plain', 'service']


def d_acct_statement(c, rd):
    b = bank(pick(['sbi', 'hdfc', 'enbd', 'fab', 'kotak']))
    c.neg()
    cur = 'AED' if b['country'] == 'AE' else 'INR'
    c.frm = dsender(b, 'estatement')
    c.subject = f'Your account statement for {MONTH[(rd.month - 2) % 12]} {rd.year}'
    c.body = '\n'.join([f'Dear {person()},', '', 'Your monthly account statement is attached (password: as communicated).', '',
                        f'Opening balance: {money(cur, amt(10000, 300000, frac=True))}', f'Closing balance: {money(cur, amt(10000, 300000, frac=True))}',
                        f'Fixed deposits linked to this account: {R.randint(1, 4)}', '', b['name']])
    c.tags += ['plain', 'statement', 'deposit_words']


def d_gold_loan(c, rd):
    b = bank(pick(['federal', 'csb', 'mahfin', 'indus']))
    c.neg()
    c.frm = dsender(b, 'offers')
    c.subject = 'Gold loan at 0.75% per month'
    c.body = f'Unlock the value of your gold. Gold loan up to {lakh_words(2500000 * 100, "rs")} in 30 minutes at your nearest branch. Renew online any time. -{bshort(b)}'
    c.tags += ['plain', 'promo', 'loan', 'renew_word']


def d_ppf_reminder(c, rd):
    b = bank(pick(['sbi', 'icici', 'indiapost']))
    c.neg()
    c.frm = dsender(b)
    c.subject = 'Deposit in your PPF account before 31 March'
    c.body = '\n'.join(['Dear Customer,', '', f'Your PPF account XXXX{digits(4)} needs a minimum deposit of Rs. 500 in the financial year to stay active.',
                        'Deposits up to Rs. 1.5 lakh qualify for deduction under section 80C.', '', b['name']])
    c.tags += ['plain', 'ppf']


def d_scam(c, rd):
    c.neg()
    c.frm = f'FD Desk <fdcell{R.randint(10, 99)}@{pick(["gmail-support.example", "bank-kyc.example"])}>'
    c.subject = 'URGENT: Your fixed deposit will be frozen'
    c.body = '\n'.join(['Dear customer,', '', 'Your KYC has expired and your fixed deposit will be frozen in 24 hours.',
                        'Update your PAN and Aadhaar at the link below to keep earning interest.', '', 'http://example.invalid/kyc', '', 'Fixed Deposit Cell'])
    c.tags += ['plain', 'phishing']


def d_mf_sip(c, rd):
    c.neg()
    amc = pick([('Parag Parikh Mutual Fund', 'ppfas.com'), ('Axis Mutual Fund', 'axismf.com'), ('SBI Mutual Fund', 'sbimf.com')])
    c.frm = f'{amc[0]} <service@{amc[1]}>'
    c.subject = 'SIP instalment processed'
    c.body = '\n'.join([f'Dear Investor,', '', f'Your SIP of {money("INR", R.choice([1000, 2500, 5000, 10000]) * 100, "rs_dot")} in {amc[0].replace(" Mutual Fund", "")} Flexi Cap Fund - Direct Growth was processed on {fdate(rd, "d-Mon-Y")}.',
                        f'Units allotted: {R.randint(10, 400)}.{digits(3)} at NAV {R.randint(20, 90)}.{digits(4)}.', f'Folio: {nz_digits(8)}/{digits(2)}', '', amc[0]])
    c.tags += ['plain', 'mutual_fund']


def d_bond_coupon(c, rd):
    c.neg()
    b = bank(pick(['hdfc', 'icici', 'sbi']))
    c.frm = sms_from(b)
    c.subject = ''
    c.body = f'Rs {group_in(R.randint(500, 40000))}.{digits(2)} credited to A/c XX{digits(4)} on {fdate(rd, "d-Mon-y")}: INTEREST {pick(["NHAI", "REC LTD", "PFC", "IRFC"])} BOND {R.randint(5, 8)}.{R.randint(10, 99)}% -{bshort(b)}'
    c.tags += ['sms', 'plain', 'coupon_credit']


def d_islamic_rates(c, rd):
    b = bank(pick(['dib', 'adib', 'eib']))
    c.neg()
    c.frm = dsender(b, 'investments')
    c.subject = 'Expected profit rates for this month'
    c.body = '\n'.join(['Dear Customer,', '', 'Expected profit rates on Wakala and Mudaraba term investment deposits for this month:', '',
                        f'1 month   {R.randint(250, 330) / 100:.2f}%', f'3 months  {R.randint(300, 380) / 100:.2f}%', f'12 months {R.randint(350, 450) / 100:.2f}%', '',
                        'Rates are indicative and not guaranteed.', b['name']])
    c.tags += ['plain', 'islamic', 'rate_table']


# =============================================================== CAS
def isin_check(body11):
    """ISIN check digit (Luhn over letters expanded to numbers)."""
    s = ''.join(str(int(ch, 36)) for ch in body11)
    total, dbl = 0, True
    for ch in reversed(s):
        d = int(ch)
        if dbl:
            d *= 2
            d = d - 9 if d > 9 else d
        total += d
        dbl = not dbl
    return str((10 - total % 10) % 10)


ALNUM = '0123456789ABCDEFGHJKLMNPQRSTUVWXYZ'
USED_ISINS = set()


def mk_isin(prefix, mid, serial_len=2):
    chars = '0123456789' if prefix.startswith('IN0') or prefix[2:4].isdigit() else ALNUM
    while True:
        body = prefix + mid + ''.join(R.choice(chars) for _ in range(11 - len(prefix) - len(mid)))
        body = body[:11]
        isin = body + isin_check(body)
        if isin not in USED_ISINS:
            USED_ISINS.add(isin)
            return isin


NSDL_MON = {1: 'JA', 2: 'FB', 3: 'MR', 4: 'AP', 5: 'MY', 6: 'JN', 7: 'JL', 8: 'AG', 9: 'SP', 10: 'OC', 11: 'NV', 12: 'DC'}

CORP = [('POWER FINANCE CORPORATION LTD', '134E'), ('REC LIMITED', '020B'), ('NATIONAL HIGHWAYS AUTHORITY OF INDIA', '906B'),
        ('INDIAN RAILWAY FINANCE CORPORATION LTD', '053F'), ('BAJAJ FINANCE LIMITED', '296A'), ('SHRIRAM FINANCE LIMITED', '721A'),
        ('MUTHOOT FINANCE LIMITED', '414G'), ('TATA CAPITAL LIMITED', '976I'), ('L&T FINANCE LIMITED', '498L'),
        ('NATIONAL BANK FOR AGRICULTURE AND RURAL DEVELOPMENT', '261F'), ('IIFL FINANCE LIMITED', '530B'),
        ('INDIABULLS HOUSING FINANCE LTD', '148I'), ('HOUSING AND URBAN DEVELOPMENT CORPORATION LTD', '031A'),
        ('KERALA INFRASTRUCTURE INVESTMENT FUND BOARD', '0KF0'), ('NTPC LIMITED', '733E')]
BANKS_AT1 = [('STATE BANK OF INDIA', '062A'), ('BANK OF BARODA', '028A'), ('CANARA BANK', '476A'), ('UNION BANK OF INDIA', '692A')]
STATES = [('MAHARASHTRA', '15'), ('TAMIL NADU', '31'), ('KARNATAKA', '19'), ('GUJARAT', '10'), ('KERALA', '20'),
          ('UTTAR PRADESH', '33'), ('WEST BENGAL', '34'), ('RAJASTHAN', '29'), ('TELANGANA', '36')]
EQUITY = [('RELIANCE INDUSTRIES LTD', 1250, 1600), ('INFOSYS LIMITED', 1400, 2000), ('HDFC BANK LIMITED', 1600, 2100),
          ('ITC LIMITED', 380, 500), ('TATA MOTORS LIMITED', 650, 1100), ('LARSEN AND TOUBRO LTD', 3200, 4000),
          ('ASIAN PAINTS LIMITED', 2200, 3100), ('BHARTI AIRTEL LIMITED', 1500, 2000), ('COAL INDIA LTD', 350, 480),
          ('ZOMATO LIMITED', 180, 320), ('TITAN COMPANY LIMITED', 3000, 3800), ('SUN PHARMACEUTICAL INDUSTRIES LTD', 1500, 1900)]
FUNDS = ['NIPPON INDIA ETF NIFTY BEES', 'SBI ETF GOLD', 'ICICI PRUDENTIAL NIFTY NEXT 50 ETF', 'MIRAE ASSET NYSE FANG+ ETF',
         'HDFC MUTUAL FUND - HDFC FLEXI CAP FUND - DIRECT PLAN GROWTH', 'UTI NIFTY 50 INDEX FUND - DIRECT GROWTH',
         'BHARAT BOND ETF APRIL 2030', 'PARAG PARIKH FLEXI CAP FUND DIRECT GROWTH']


def in_num(minor, style):
    """A paise amount as printed in a CAS column."""
    whole, frac = divmod(minor, 100)
    if style == 'in':
        return f'{group_in(whole)}.{frac:02d}'
    if style == 'west':
        return f'{group_w(whole)}.{frac:02d}'
    return f'{whole}.{frac:02d}'


def debt_holding(kind, stmt):
    """A debt holding with all its facts; the layout decides what is printed."""
    h = {'kind': kind, 'perpetual': False, 'coupon_bps': None, 'face_value_minor': None, 'matures_on': None}
    if kind in ('ncd', 'psu_bond', 'taxfree', 'at1'):
        h['security'] = 'corporateBond'
        if kind == 'at1':
            issuer, code = pick(BANKS_AT1)
            h['perpetual'] = True
            h['coupon_bps'] = R.choice(range(720, 880, 5))
            h['face_value_minor'] = pick([100000, 1000000]) * 100
            h['call_year'] = R.randint(2027, 2032)
        else:
            issuer, code = pick(CORP)
            h['coupon_bps'] = R.choice(range(560, 1050, 5)) if kind != 'taxfree' else R.choice(range(640, 880, 5))
            h['face_value_minor'] = pick([1000, 1000, 10000, 100000, 1000000]) * 100
            h['matures_on'] = dt.date(R.randint(2027, 2036), R.randint(1, 12), R.randint(1, 28))
        h['issuer'] = issuer
        h['isin'] = mk_isin('INE' + code, pick(['07', '08']))
        price_ratio = R.uniform(0.93, 1.08)
        h['price_minor'] = int(round(h['face_value_minor'] * price_ratio))
        h['units'] = R.randint(1, 12) if h['face_value_minor'] >= 1000000 * 100 // 10 else R.randint(5, 400)
    elif kind in ('gsec', 'sdl', 'tbill', 'frb'):
        h['security'] = 'government'
        h['face_value_minor'] = 10000
        if kind == 'gsec':
            h['coupon_bps'] = R.choice(range(610, 760, 1))
            h['matures_on'] = dt.date(R.randint(2028, 2064), R.randint(1, 12), R.randint(1, 28))
            h['isin'] = mk_isin('IN0020', str(R.randint(15, 25)).zfill(2))
        elif kind == 'sdl':
            st, sc = pick(STATES)
            h['state'] = st
            h['coupon_bps'] = R.choice(range(680, 790, 1))
            h['matures_on'] = dt.date(R.randint(2028, 2040), R.randint(1, 12), R.randint(1, 28))
            h['isin'] = mk_isin('IN' + sc, '20' + str(R.randint(18, 26)))
        elif kind == 'tbill':
            h['days'] = pick([91, 182, 364])
            h['matures_on'] = stmt + dt.timedelta(days=R.randint(10, h['days']))
            h['isin'] = mk_isin('IN002026', pick(['X', 'Y', 'Z', 'A']))
        else:
            h['matures_on'] = dt.date(R.randint(2030, 2037), R.randint(1, 12), R.randint(1, 28))
            h['isin'] = mk_isin('IN0020', str(R.randint(19, 24)))
        h['units'] = pick([100, 200, 500, 1000, 2500, 5000, R.randint(10, 300) * 10])
        if kind == 'tbill':
            h['price_minor'] = R.randint(9600, 9990)
        else:
            h['price_minor'] = R.randint(9400, 10900)
    else:  # sgb
        h['security'] = 'goldBond'
        h['coupon_bps'] = 250
        h['matures_on'] = None
        h['mat_year'] = R.randint(2027, 2032)
        h['series'] = pick(['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X'])
        h['isin'] = mk_isin('IN00', '20' + str(R.randint(19, 24)))
        h['units'] = R.randint(1, 60)
        h['price_minor'] = R.randint(1150000, 1390000)
    h['value_minor'] = h['units'] * h['price_minor']
    return h


def debt_name(h, embed):
    """Security name as printed; returns (name, facts the name prints)."""
    facts = {}
    k = h['kind']
    c = h['coupon_bps']
    ctxt = f'{c / 100:.2f}' if c else ''
    if k == 'at1':
        name = f'{h["issuer"]} SR {pick(["I", "II", "III", "IV"])} {ctxt}% BASEL III AT1 PERPETUAL BONDS'
        facts['coupon_bps'] = (c, ctxt)
        facts['perpetual'] = (True, 'PERPETUAL')
        if embed and R.random() < 0.5:
            name += f' CALL {h["call_year"]}'
        return name, facts
    if k in ('ncd', 'psu_bond', 'taxfree'):
        m = h['matures_on']
        style = pick(['nsdl', 'year', 'dots', 'plain']) if embed else 'plain'
        tf = ' TAX FREE' if k == 'taxfree' else ''
        if style == 'nsdl':
            d = f'{m.day:02d}{NSDL_MON[m.month]}{m.year % 100:02d}'
            fv = h['face_value_minor'] // 100
            fvt = {1000: 'FVRS1000', 10000: 'FVRS10000', 100000: 'FVRS1LAC', 1000000: 'FVRS10LAC'}[fv]
            name = f'{h["issuer"]} SR-{R.randint(100, 260)}{pick(["A", "B", ""])} {ctxt}{tf} NCD {d} {fvt}'
            facts['coupon_bps'] = (c, ctxt)
            facts['matures_on'] = (iso(m), d)
            facts['face_value_minor'] = (h['face_value_minor'], fvt)
        elif style == 'year':
            name = f'{h["issuer"]} {ctxt}%{tf} SECURED NCD {m.year}'
            facts['coupon_bps'] = (c, ctxt)
            facts['maturity_year'] = (m.year, str(m.year))
        elif style == 'dots':
            d = fdate(m, 'd.m.Y')
            name = f'{ctxt}% {h["issuer"]}{tf} NCD {d}'
            facts['coupon_bps'] = (c, ctxt)
            facts['matures_on'] = (iso(m), d)
        else:
            name = f'{h["issuer"]} SR {pick(["XXV", "XXXI", "IX", "B-14"])} OPT {pick(["I", "II", "IV"])}{tf} NCD'
        return name, facts
    if k == 'gsec':
        m = h['matures_on']
        if embed and R.random() < 0.5:
            name = f'{ctxt}% GS {m.year}'
            facts['coupon_bps'] = (c, ctxt)
            facts['maturity_year'] = (m.year, str(m.year))
        elif embed:
            d = fdate(m, 'd-MON-Y')
            name = f'GOI {ctxt}% {d}'
            facts['coupon_bps'] = (c, ctxt)
            facts['matures_on'] = (iso(m), d)
        else:
            name = 'GOVERNMENT OF INDIA DATED SECURITY'
        return name, facts
    if k == 'sdl':
        m = h['matures_on']
        if embed:
            name = f'{ctxt}% {h["state"]} SDL {m.year}' if R.random() < 0.5 else f'SDL {h["state"]} {ctxt}% {m.year}'
            facts['coupon_bps'] = (c, ctxt)
            facts['maturity_year'] = (m.year, str(m.year))
        else:
            name = f'STATE DEVELOPMENT LOAN {h["state"]}'
        return name, facts
    if k == 'tbill':
        m = h['matures_on']
        if embed:
            d = f'{m.day:02d}{MON[m.month - 1].upper()}{m.year}'
            name = f'{h["days"]} DTB {d}'
            facts['matures_on'] = (iso(m), d)
        else:
            name = f'{h["days"]} DAY TREASURY BILL'
        return name, facts
    if k == 'frb':
        m = h['matures_on']
        name = f'GOI FLOATING RATE BOND {m.year}' if embed else 'GOI FLOATING RATE BOND'
        if embed:
            facts['maturity_year'] = (m.year, str(m.year))
        return name, facts
    # sgb
    if embed and R.random() < 0.6:
        name = f'SGB {h["mat_year"]} SR-{h["series"]} 2.50%'
        facts['maturity_year'] = (h['mat_year'], str(h['mat_year']))
    else:
        name = f'SOVEREIGN GOLD BOND {h["series"]} 2.50%'
    facts['coupon_bps'] = (250, '2.50')
    return name, facts


def eq_holding():
    n, lo, hi = pick(EQUITY)
    isin = mk_isin('INE' + ''.join(R.choice(ALNUM) for _ in range(3)) + pick('ABCDEFGHIJ'), '01')
    q = R.randint(1, 300)
    p = R.randint(lo * 100, hi * 100)
    return {'isin': isin, 'name': n, 'units': q, 'price_minor': p, 'value_minor': q * p}


def fund_holding():
    n = pick(FUNDS)
    isin = mk_isin('INF' + ''.join(R.choice(ALNUM) for _ in range(4)), pick(['01', '1B', '1C', '0A']))
    q = R.randint(5, 3000)
    p = R.randint(1500, 30000)
    return {'isin': isin, 'name': n, 'units': q, 'price_minor': p, 'value_minor': q * p}


def cas_header(dep, stmt, style):
    d = fdate(stmt, style)
    start = stmt.replace(day=1)
    if dep == 'nsdl':
        return [pick(['NSDL Consolidated Account Statement', 'National Securities Depository Limited', 'NSDL CAS']),
                f'Statement for the period from {fdate(start, style)} to {d}',
                f'CAS ID: {pick("ABCDEFGH")}{digits(8)}   PAN: XXXXX{digits(4)}{pick("ABCDE")}', ''], d
    return [pick(['Central Depository Services (India) Limited', 'CDSL Consolidated Account Statement', 'CDSL - Consolidated Account Statement (CAS)']),
            f'Holding statement as on {d}',
            f'BO ID: 12{digits(14)}   Name: {person().upper()}', ''], d


def cas_layout_blocks(dep, stmt, debts, eqs, funds, fmt):
    """One record per security, key : value lines."""
    lines, ev = [], {}
    out = []
    allh = [('E', e) for e in eqs] + [('D', d) for d in debts] + [('F', f) for f in funds]
    R.shuffle(allh)
    for t, h in allh:
        if t == 'D':
            name, facts = debt_name(h, True)
            h['_facts'] = facts
        else:
            name = h['name']
        ptxt = in_num(h['price_minor'], fmt)
        vtxt = in_num(h['value_minor'], fmt)
        rec = [f'ISIN            : {h["isin"]}', f'Security Name   : {name}',
               f'Current Balance : {h["units"]:.3f}', f'Free Balance    : {h["units"]:.3f}',
               f'Pledged         : 0.000', f'Market Price    : {ptxt}', f'Value (Rs.)     : {vtxt}', '']
        out += rec
        if t == 'D':
            h['_vtxt'] = vtxt
            h['_name'] = name
    lines += out
    return lines


def cas_layout_columns(dep, stmt, debts, eqs, funds, fmt, wrap=False):
    """NSDL style sections; debt sections with coupon/maturity/face columns."""
    lines = []
    if eqs:
        lines += ['Equity Shares', 'ISIN          Company Name                         No. of Shares   Market Price   Value (in Rs.)']
        for e in eqs:
            lines.append(f'{e["isin"]}  {e["name"][:35]:<36} {e["units"]:>13}   {in_num(e["price_minor"], fmt):>12}   {in_num(e["value_minor"], fmt):>14}')
        lines.append(f'Sub Total{"":>66}{in_num(sum(e["value_minor"] for e in eqs), fmt):>14}')
        lines.append('')
    groups = [('Corporate Bonds', [d for d in debts if d['security'] == 'corporateBond']),
              ('Government Securities', [d for d in debts if d['security'] == 'government']),
              ('Sovereign Gold Bonds', [d for d in debts if d['security'] == 'goldBond'])]
    mstyle = pick(['d-Mon-Y', 'd/m/Y', 'Y-m-d'])
    for title, hs in groups:
        if not hs:
            continue
        lines += [title, 'ISIN          Security                                   Coupon   Maturity       Face Value     No. of Bonds   Market Price    Value (in Rs.)']
        for h in hs:
            name, facts = debt_name(h, R.random() < 0.4)
            cpn = f'{h["coupon_bps"] / 100:.2f}' if h['coupon_bps'] else '-'
            if h['coupon_bps']:
                facts['coupon_bps'] = (h['coupon_bps'], cpn)
            if h['matures_on']:
                mt = fdate(h['matures_on'], mstyle)
                facts['matures_on'] = (iso(h['matures_on']), mt)
                facts.pop('maturity_year', None)
            elif h['perpetual']:
                mt = 'Perpetual'
                facts['perpetual'] = (True, 'Perpetual')
            else:
                mt = '-'
            fv = in_num(h['face_value_minor'], fmt) if h.get('face_value_minor') else '-'
            if h.get('face_value_minor'):
                facts['face_value_minor'] = (h['face_value_minor'], fv)
            vtxt = in_num(h['value_minor'], fmt)
            if wrap and len(name) > 40:
                cut = name.rfind(' ', 0, 40)
                first, rest = name[:cut], name[cut + 1:]
                lines.append(f'{h["isin"]}  {first:<42} {cpn:>6}   {mt:<13} {fv:>12}   {h["units"]:>12}   {in_num(h["price_minor"], fmt):>12}   {vtxt:>14}')
                lines.append(f'{"":14}{rest}')
            else:
                lines.append(f'{h["isin"]}  {name:<42} {cpn:>6}   {mt:<13} {fv:>12}   {h["units"]:>12}   {in_num(h["price_minor"], fmt):>12}   {vtxt:>14}')
            h['_facts'], h['_vtxt'], h['_name'] = facts, vtxt, name
        lines.append('')
    if funds:
        lines += ['Mutual Fund Units held in Demat', 'ISIN          Scheme Name                                   Units        NAV        Value (in Rs.)']
        for f in funds:
            lines.append(f'{f["isin"]}  {f["name"][:44]:<45} {f["units"]:>8}.000 {in_num(f["price_minor"], fmt):>10} {in_num(f["value_minor"], fmt):>14}')
        lines.append('')
    return lines


def cas_layout_semicolon(dep, stmt, debts, eqs, funds, fmt):
    lines = ['ISIN;Security Description;Asset Type;Quantity;Rate;Market Value;Coupon (%);Maturity']
    allh = [('Equity', e) for e in eqs] + [('Debt', d) for d in debts] + [('MF', f) for f in funds]
    R.shuffle(allh)
    for t, h in allh:
        if t == 'Debt':
            name, facts = debt_name(h, R.random() < 0.5)
            cpn = f'{h["coupon_bps"] / 100:.2f}' if h['coupon_bps'] else ''
            if cpn:
                facts['coupon_bps'] = (h['coupon_bps'], cpn)
            mt = h['matures_on'].isoformat() if h['matures_on'] else ''
            if mt:
                facts['matures_on'] = (mt, mt)
                facts.pop('maturity_year', None)
            at = {'corporateBond': 'Bond', 'government': 'Govt Sec', 'goldBond': 'SGB'}[h['security']]
            v = in_num(h['value_minor'], 'plain')
            lines.append(f'{h["isin"]};{name};{at};{h["units"]};{in_num(h["price_minor"], "plain")};{v};{cpn};{mt}')
            h['_facts'], h['_vtxt'], h['_name'] = facts, v, name
        else:
            lines.append(f'{h["isin"]};{h["name"]};{t};{h["units"]};{in_num(h["price_minor"], "plain")};{in_num(h["value_minor"], "plain")};;')
    return lines


def wrap_name(name, width):
    """Splits a long security name at a space, the way PDF text wraps it."""
    if len(name) <= width:
        return name, ''
    cut = name.rfind(' ', 0, width)
    cut = cut if cut > 0 else width
    return name[:cut], name[cut:].strip()


def cas_layout_value_first(dep, stmt, debts, eqs, funds, fmt):
    """PDF text where the value column comes first and names wrap."""
    lines = ['Value (Rs)        Qty        Rate         ISIN            Description', '-' * 90]
    allh = [('E', e) for e in eqs] + [('D', d) for d in debts] + [('F', f) for f in funds]
    R.shuffle(allh)
    for t, h in allh:
        v = in_num(h['value_minor'], fmt)
        if t == 'D':
            name, facts = debt_name(h, True)
            h['_facts'], h['_vtxt'], h['_name'] = facts, v, name
        else:
            name = h['name']
        first, rest = wrap_name(name, 30)
        lines.append(f'{v:>16}  {h["units"]:>8}  {in_num(h["price_minor"], fmt):>12}  {h["isin"]}    {first}')
        if rest:
            lines.append(f'{"":>58}{rest}')
    return lines


def cas_layout_paged(dep, stmt, debts, eqs, funds, fmt, hdr):
    """Columns with a page break (repeated header and footer) in the middle."""
    head = 'ISIN           Security Name                                  Balance      Price          Value'
    rows = []
    allh = [('E', e) for e in eqs] + [('D', d) for d in debts] + [('F', f) for f in funds]
    for t, h in allh:
        v = in_num(h['value_minor'], fmt)
        if t == 'D':
            name, facts = debt_name(h, True)
            h['_facts'], h['_vtxt'], h['_name'] = facts, v, name
        else:
            name = h['name']
        first, rest = wrap_name(name, 46)
        rows.append(f'{h["isin"]}   {first:<46} {h["units"]:>8}.000 {in_num(h["price_minor"], fmt):>12} {v:>14}')
        if rest:
            rows.append(f'{"":15}{rest}')
    cut = max(1, len(rows) // 2)
    while cut < len(rows) and not rows[cut].startswith('IN'):
        cut += 1
    page_foot = [f'{hdr}', f'Page 1 of 2', '']
    return ([head] + rows[:cut] + [''] + page_foot + [hdr, 'Page 2 of 2', head + ' (contd.)'] + rows[cut:])


def cas_layout_inline(dep, stmt, debts, eqs, funds, fmt):
    """One line per holding with labelled parts."""
    lines = []
    allh = [('Equity', e) for e in eqs] + [('Debt', d) for d in debts] + [('MF', f) for f in funds]
    R.shuffle(allh)
    for t, h in allh:
        v = in_num(h['value_minor'], fmt)
        if t == 'Debt':
            name, facts = debt_name(h, R.random() < 0.5)
            parts = [f'{h["isin"]} {name}', f'Qty: {h["units"]}', f'Price: {in_num(h["price_minor"], fmt)}', f'Value: {v}']
            if h['coupon_bps']:
                ct = f'{h["coupon_bps"] / 100:.2f}%'
                parts.append(f'Cpn {ct}')
                facts['coupon_bps'] = (h['coupon_bps'], ct.rstrip('%'))
            if h['matures_on']:
                mt = fdate(h['matures_on'], 'd Mon Y')
                parts.append(f'Mat {mt}')
                facts['matures_on'] = (iso(h['matures_on']), mt)
                facts.pop('maturity_year', None)
            lines.append(' | '.join(parts))
            h['_facts'], h['_vtxt'], h['_name'] = facts, v, name
        else:
            lines.append(f'{h["isin"]} {h["name"]} | Qty: {h["units"]} | Price: {in_num(h["price_minor"], fmt)} | Value: {v}')
    return lines


def make_cas(n):
    sid = f'cas14_{n:03d}'
    dep = pick(['nsdl', 'cdsl'])
    stmt = dt.date(2026, pick([9, 10, 11]), 1)
    stmt = add_months(stmt, 1) - dt.timedelta(days=1)
    kinds = ['ncd', 'psu_bond', 'taxfree', 'at1', 'gsec', 'sdl', 'tbill', 'frb', 'sgb']
    nd = R.randint(2, 6)
    chosen = [kinds[(n + j * 2) % len(kinds)] for j in range(nd)]
    debts = [debt_holding(k, stmt) for k in chosen]
    eqs = [eq_holding() for _ in range(R.randint(0, 7))]
    funds = [fund_holding() for _ in range(R.randint(0, 4))]
    fmt = pick(['in', 'in', 'west', 'plain'])
    dstyle = pick(['d-Mon-Y', 'd/m/Y', 'd-MON-Y', 'd Month Y'])
    hdr, dtxt = cas_header(dep, stmt, dstyle)
    layout = ['blocks', 'columns', 'columns_wrap', 'semicolon', 'value_first', 'paged', 'inline'][n % 7]
    if layout == 'blocks':
        body = cas_layout_blocks(dep, stmt, debts, eqs, funds, fmt)
    elif layout == 'columns':
        body = cas_layout_columns(dep, stmt, debts, eqs, funds, fmt)
    elif layout == 'columns_wrap':
        body = cas_layout_columns(dep, stmt, debts, eqs, funds, fmt, wrap=True)
    elif layout == 'semicolon':
        body = cas_layout_semicolon(dep, stmt, debts, eqs, funds, fmt)
    elif layout == 'value_first':
        body = cas_layout_value_first(dep, stmt, debts, eqs, funds, fmt)
    elif layout == 'paged':
        body = cas_layout_paged(dep, stmt, debts, eqs, funds, fmt, hdr[0])
    else:
        body = cas_layout_inline(dep, stmt, debts, eqs, funds, fmt)
    total = sum(h['value_minor'] for h in debts + eqs + funds)
    summary = ['Summary of holdings', f'Total portfolio value (Rs.) {in_num(total, fmt)}', '']
    tail = ['', 'Note: Market values are indicative, based on the last available price. Bonds with no recent trade are valued at face value or the last traded price.',
            'Please report discrepancies within 30 days. This is a computer generated statement.']
    text = '\n'.join(hdr + summary + body + tail) + '\n'
    holdings, ev = [], {}
    for h in debts:
        lab = {'isin': h['isin'], 'security': h['security'], 'units': h['units'], 'value_minor': h['value_minor']}
        e = {'isin': h['isin'], 'value_minor': h['_vtxt']}
        for k, (v, t) in h['_facts'].items():
            lab[k] = v
            e[k] = t
        holdings.append(lab)
        ev[h['isin']] = e
    sample = {'id': sid, 'depository': dep, 'statement_date': iso(stmt), 'equities': len(eqs), 'funds': len(funds),
              'tags': [layout, fmt, dep], 'file': f'cas/{sid}.txt', 'holdings': holdings}
    ev['_statement_date'] = dtxt
    return sample, text, ev


# =============================================================== assembly
CUR = {'country': 'IN'}
_ins, _bank = ins, bank


def ins(key):  # noqa: F811 (records the country of the entity a template picked)
    i = _ins(key)
    CUR['country'] = i['country']
    return i


def bank(key):  # noqa: F811
    b = _bank(key)
    CUR['country'] = b['country']
    return b


G = globals()
INS_PLAN = [('r_', 26), ('p_', 24), ('i_', 26), ('c_', 26), ('e_', 18)]
FD_PLAN = [('o_', 30), ('f_ren_', 18), ('f_mat_', 18), ('f_close_', 14)]
INS_NEG, FD_NEG = ('n_', 45), ('d_', 35)


def templates(prefix):
    names = [n for n, f in G.items() if n.startswith(prefix) and callable(f) and f.__module__ == __name__]
    return sorted(names, key=lambda n: f.__code__.co_firstlineno if (f := G[n]) else 0)


def run(prefix, count, positive):
    names = templates(prefix)
    out = []
    for k in range(count):
        name = names[k % len(names)]
        CUR['country'] = 'IN'
        off = R.randint(0, 95)
        rd = START + dt.timedelta(days=off)
        c = Case('', name, 'IN', [])
        G[name](c, rd)
        c.country = CUR['country']
        _, c.received_at = received(c.country, off)
        if 'plain' in c.tags and 'sms' not in c.tags and 'forward' not in c.tags and R.random() < 0.3:
            to_html(c)
        if positive:
            aliases = c.expect.get('insurer_aliases') or c.expect.get('bank_aliases')
            text = html.unescape(f'{c.frm}\n{c.subject}\n{c.body}').lower()
            if not any(re.search(r'(?<![a-z0-9])' + re.escape(a) + r'(?![a-z0-9])', text) for a in aliases):
                c.tags.append('name_in_sender_id_only')
        c.tags = list(dict.fromkeys(c.tags))
        if positive:
            assert c.positive, name
            c.source = 'sms' if 'sms' in c.tags else ('email_html' if 'html' in c.tags else 'email_plain')
        else:
            assert not c.positive, name
            c.source = 'neg_' + name.split('_', 1)[1]
        out.append(c)
    return out


def to_html(c):
    """Re-sends a plain mail as the HTML a mail platform would build from it."""
    paras, out = c.body.split('\n\n'), []
    for para in paras:
        lines = [ln for ln in para.split('\n') if ln.strip()]
        if not lines:
            continue
        if len(lines) >= 2 and all(' : ' in ln or ': ' in ln for ln in lines) and R.random() < 0.6:
            cells = [ln.split(':', 1) for ln in lines]
            out.append('<table cellpadding="3" style="border:1px solid #ddd">' + ''.join(
                f'<tr><td style="color:#555">{htmllib.escape(k.strip())}</td><td><strong>{htmllib.escape(v.strip())}</strong></td></tr>'
                for k, v in cells) + '</table>')
        else:
            out.append('<p style="font-family:Helvetica,Arial;font-size:14px">' +
                       '<br>'.join(htmllib.escape(ln) for ln in lines) + '</p>')
    brand = c.frm.split('<')[0].strip() or 'Notification'
    c.body = html_wrap('\n'.join(out), htmllib.escape(brand), pick(['#0b4f8a', '#1d6f42', '#8a1d1d', '#4b2a7a']))
    c.tags = [t for t in c.tags if t != 'plain'] + ['html', 'html_converted']


def as_json(c, cid):
    return {'id': cid, 'source': c.source, 'template': c.template, 'country': c.country, 'from': c.frm,
            'subject': c.subject, 'received_at': c.received_at, 'tags': c.tags, 'body': c.body,
            'expect': c.expect}


def main():
    ins_cases = [c for pre, n in INS_PLAN for c in run(pre, n, True)] + run(*INS_NEG, False)
    fd_cases = [c for pre, n in FD_PLAN for c in run(pre, n, True)] + run(*FD_NEG, False)
    R.shuffle(ins_cases)
    R.shuffle(fd_cases)
    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    evidence = {}
    meta = {'generator': 'tool/gen_fresh_heldout_14.py', 'seed': SEED,
            'note': 'Fourteenth fresh held-out batch. Synthetic mail; fake people and numbers. Label rules in the generator docstring.'}
    files = {}
    for fname, cases, pre in [('insurance.json', ins_cases, 'ins14'), ('deposit.json', fd_cases, 'fd14')]:
        rows = []
        for k, c in enumerate(cases, 1):
            cid = f'{pre}_{k:03d}'
            rows.append(as_json(c, cid))
            if c.positive:
                evidence[cid] = {f: e for f, e in c.ev.items() if isinstance(e, str) and e != '@alias'}
        files[fname] = {'meta': meta, 'cases': rows}
    samples = []
    for n in range(1, 21):
        sample, text, ev = make_cas(n)
        samples.append(sample)
        evidence[sample['id']] = ev
        with open(os.path.join(OUT, sample['file']), 'w', encoding='utf-8') as fh:
            fh.write(text)
    files['cas_labels.json'] = {'meta': meta, 'samples': samples}
    files['evidence.json'] = evidence
    for fname, obj in files.items():
        with open(os.path.join(OUT, fname), 'w', encoding='utf-8') as fh:
            json.dump(obj, fh, ensure_ascii=False, indent=1)
            fh.write('\n')
    npos = sum(1 for c in ins_cases if c.positive), sum(1 for c in fd_cases if c.positive)
    print(f'insurance: {npos[0]} positives, {len(ins_cases) - npos[0]} negatives; '
          f'deposit: {npos[1]} positives, {len(fd_cases) - npos[1]} negatives; cas: {len(samples)}')


if __name__ == '__main__':
    main()
