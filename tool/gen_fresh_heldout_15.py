#!/usr/bin/env python3
"""Fifteenth fresh held-out corpus for Pulse's mail readers (Dec 29 2026).

Writes test/fixtures/fresh_heldout_15/{insurance.json, deposit.json,
cas_labels.json, evidence.json, cas/*.txt}. Deterministic: same seed, same
bytes. Written without reading the readers, their tests, any earlier
generator or any earlier batch's mail text; only batch 14's harness shape and
label field names / enum wire values were reused.

Everything here is synthetic: people, policy, account, FD, claim, phone and
plate numbers, addresses and hospitals are made up. Insurer, bank, broker and
TPA names are real brands, because the readers have to recognise them.

Label rules (one label set per item, field names as in batch 14):

* `source` is the channel: email_plain, email_html, sms, whatsapp,
  app_notification or pdf_text (a mail whose body is text pulled out of an
  attached PDF). Negatives carry `source` = their negative class and
  `channel` = their channel.
* A field is labelled only where the mail prints it. A missing field is not
  a wrong field.
* insurer / bank: the company that carries the risk or holds the deposit, as
  the mail names it (not the broker, TPA, bank channel or fintech app);
  `*_aliases` are lower case names any of which, as a whole word in the
  reader's answer, counts as right.
* kind: renewal_due (premium or renewal coming up), premium_paid (money for a
  policy received), policy_issued (new policy or renewed policy document
  issued), claim_update, policy_ended (cancelled, surrendered, lapsed,
  matured or expired). `kind_alt` is a second reading accepted as right
  (a welcome mail that also confirms payment, a payment mail that says the
  policy is issued).
* policy_kind only where the mail names the kind in words (car, bike, motor,
  health, medical, mediclaim, term, endowment, ULIP, savings plan, travel,
  home, contents, critical illness, personal accident). Critical illness and
  personal accident are labelled health with policy_kind_alt other. A plan
  brand name alone (Jeevan Labh, Optima Secure) does not count.
* premium_minor: the total premium (or takaful contribution) the user pays
  for this payment or renewal, including GST / VAT where the mail prints a
  total. Not a refund, fund value, surrender value or sum insured.
* renews_on: the renewal / next premium due date / policy expiry date for
  renewal_due, premium_paid (next due) and policy_issued (end of cover or
  next due). Grace-period end dates are not renews_on.
* start_on: cover start date. paid_on: date the payment was received, only
  where printed.
* sum_insured_minor: sum insured / sum assured / IDV / cover amount.
* policy_last4: the last four characters of the policy number as printed
  (also when masked). Claim, member, receipt and transaction numbers are not
  policy numbers.
* claim_amount_minor: the amount the printed status is about: approved
  amount for approved, paid / settled amount for paid, claimed amount for
  submitted, info_requested and rejected.
* end_reason: cancelled / surrendered / lapsed when the mail says so; not
  labelled for maturity or expiry.
* currency: currency of premium_minor or claim_amount_minor (insurance), of
  principal / maturity amount (FD). sumInsuredCurrency is not scored.
* FD kind: opened, renewed, matured, closed (premature or on request).
  A notice before maturity is matured (kind_alt renewed when the notice says
  it will auto renew). principal_minor is the deposit amount (renewed
  amount for a renewal). maturity_amount_minor only for the amount due or
  paid at maturity, never a premature-closure payout. last4: last four
  characters of the deposit / receipt number as printed (not the linked
  savings account). country: IN or AE (where the bank books the deposit).
* CAS: holdings are debt holdings only (corporateBond, government, goldBond)
  with ISIN, units, value (paise), coupon_bps / face_value_minor when
  printed, matures_on when a full date is printed else maturity_year when a
  year is printed, perpetual when the security says perpetual. Equities,
  fund units and ETFs are not holdings (counted in equities / funds).

`evidence.json` maps id -> field -> the exact text the label was read from;
tool/check_fresh_heldout_15.py re-parses every evidence string, checks it
equals the label and is present in the mail as a whole word.
"""

import datetime as dt
import html as htmllib
import json
import os
import random
import re

SEED = 150261229
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
OUT = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_15')

MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']
DOW = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
       'Sunday']

D = dt.date

# --------------------------------------------------------------------------
# formatting


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f'{n}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


DATE_STYLES = ['dmy/', 'dmy-', 'dmy.', 'd-Mon-Y', 'd-MON-Y', 'd Mon Y',
               'd Month Y', 'Month d, Y', 'Mon d, Y', 'dth Month Y', 'Y-m-d',
               'dmy/yy', 'd-Mon-yy', 'dMONY', 'Dow, d Mon Y', 'd Mon, Y',
               'd-MONTH-Y', 'd/m/Y']
IN_DATE_STYLES = ['dmy/', 'dmy-', 'dmy.', 'd-Mon-Y', 'd-MON-Y', 'd Mon Y',
                  'dth Month Y', 'dmy/yy', 'd-Mon-yy', 'd Month Y', 'Mon d, Y']
AE_DATE_STYLES = ['dmy/', 'dmy-', 'd-Mon-Y', 'd Mon Y', 'd Month Y',
                  'Month d, Y', 'Y-m-d', 'Dow, d Mon Y', 'd-MON-Y', 'd/m/Y']


def fdate(d, st):
    a, m, y = d.day, d.month, d.year
    return {
        'dmy/': f'{a:02d}/{m:02d}/{y}',
        'dmy-': f'{a:02d}-{m:02d}-{y}',
        'dmy.': f'{a:02d}.{m:02d}.{y}',
        'd-Mon-Y': f'{a:02d}-{MON[m-1]}-{y}',
        'd-MON-Y': f'{a:02d}-{MON[m-1].upper()}-{y}',
        'd Mon Y': f'{a} {MON[m-1]} {y}',
        'd Month Y': f'{a} {MONTH[m-1]} {y}',
        'Month d, Y': f'{MONTH[m-1]} {a}, {y}',
        'Mon d, Y': f'{MON[m-1]} {a}, {y}',
        'dth Month Y': f'{ordinal(a)} {MONTH[m-1]} {y}',
        'Y-m-d': f'{y}-{m:02d}-{a:02d}',
        'dmy/yy': f'{a:02d}/{m:02d}/{y % 100:02d}',
        'd-Mon-yy': f'{a:02d}-{MON[m-1]}-{y % 100:02d}',
        'dMONY': f'{a:02d}{MON[m-1].upper()}{y}',
        'Dow, d Mon Y': f'{DOW[d.weekday()][:3]}, {a} {MON[m-1]} {y}',
        'd Mon, Y': f'{a} {MON[m-1]}, {y}',
        'd-MONTH-Y': f'{a:02d}-{MONTH[m-1].upper()}-{y}',
        'd/m/Y': f'{a}/{m}/{y}',
    }[st]


def group_in(n):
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


def group_w(n):
    return f'{n:,}'


def money(minor, cur, rng, style=None, force_dec=False):
    """Formats minor units in a currency; returns the printed string."""
    whole, frac = divmod(minor, 100)
    dd = f'{frac:02d}'
    has_frac = frac != 0 or force_dec
    if cur == 'INR':
        styles = ['₹{i}.{d}', '₹ {i}.{d}', 'Rs. {i}.{d}', 'Rs.{i}.{d}',
                  'INR {i}.{d}', 'INR {w}.{d}', '{i}.{d} INR', 'Rs {r}.{d}',
                  'Rs.{i}.{d}/-']
        if not has_frac:
            styles += ['₹{i}', 'Rs.{i}/-', 'Rs {r}', 'Rs. {i}/-', 'INR {i}',
                       '₹ {i}', 'Rs {i}']
    elif cur == 'AED':
        styles = ['AED {w}.{d}', 'AED{w}.{d}', 'Dhs. {w}.{d}', 'AED {r}.{d}',
                  '{w}.{d} AED', 'AED {w}.{d}', 'Dh {w}.{d}']
        if not has_frac:
            styles += ['AED {w}', 'AED {w}/-', 'Dhs {w}']
    elif cur == 'USD':
        styles = ['USD {w}.{d}', 'US$ {w}.{d}', '$ {w}.{d}', 'USD {r}.{d}']
        if not has_frac:
            styles += ['US$ {w}', 'USD {w}']
    elif cur == 'EUR':
        eu = f'{whole:,}'.replace(',', '.') + ',' + dd
        styles = ['EUR ' + eu, '€{w}.{d}', eu + ' EUR', 'EUR {w}.{d}']
    elif cur == 'GBP':
        styles = ['£{w}.{d}', 'GBP {w}.{d}']
    elif cur == 'THB':
        styles = ['THB {w}.{d}', '{w}.{d} THB']
    elif cur == 'SGD':
        styles = ['SGD {w}.{d}', 'S$ {w}.{d}']
    else:
        raise ValueError(cur)
    st = style if style is not None else rng.choice(styles)
    if isinstance(st, int):
        st = styles[st % len(styles)]
    return st.format(i=group_in(whole), w=group_w(whole), r=str(whole), d=dd)


def lakh_words(minor, rng, cur='INR'):
    """Sum insured in lakh / crore words; minor must be whole lakhs."""
    rupees = minor // 100
    if rupees % 10000000 == 0 or (rupees >= 10000000 and rupees % 5000000 == 0):
        n = rupees / 10000000
        x = f'{n:g}'
        return rng.choice([f'₹{x} Crore', f'Rs {x} Cr', f'INR {x} crore',
                           f'₹{x} Cr', f'Rs. {x} Crore'])
    n = rupees / 100000
    x = f'{n:g}'
    return rng.choice([f'₹{x} Lakh', f'Rs {x} lakhs', f'INR {x} Lacs',
                       f'₹{x} lakh', f'Rs. {x} Lakh', f'Rs {x} lac'])


def ref_mask(ref, rng):
    """Masks a number but keeps its last four characters."""
    core = re.sub(r'[^A-Za-z0-9]', '', ref)
    st = rng.choice(['X', '*', 'dots', 'mid'])
    if st == 'X':
        return 'X' * max(4, len(core) - 4) + core[-4:]
    if st == '*':
        return '*' * 6 + core[-4:]
    if st == 'dots':
        return '...' + core[-4:]
    return core[:2] + 'XXXX' + core[-4:]


# --------------------------------------------------------------------------
# layout helpers


def kv(rows, style):
    w = max(len(r[0]) for r in rows) + 2
    out = []
    for l, v in rows:
        out.append({
            'colon': f'{l}: {v}',
            'pad': f'{l.ljust(w)}: {v}',
            'dots': f'{l} {"." * max(3, 34 - len(l))} {v}',
            'pipe': f'| {l} | {v} |',
            'tab': f'{l}\t{v}',
            'stack': f'{l}\n{v}',
            'bullet': f'• {l}: {v}',
            'wa': f'*{l}:* {v}',
            'arrow': f'{l} → {v}',
            'dash': f'{l} - {v}',
            'cols': f'{l.ljust(w + 6)}{v}',
        }[style])
    return '\n'.join(out)


def table(header, rows, style):
    if style == 'pipe':
        lines = ['| ' + ' | '.join(header) + ' |',
                 '|' + '|'.join('---' for _ in header) + '|']
        lines += ['| ' + ' | '.join(r) + ' |' for r in rows]
        return '\n'.join(lines)
    if style == 'tab':
        return '\n'.join('\t'.join(r) for r in [header] + rows)
    if style == 'stack':
        out = []
        for r in rows:
            for h, v in zip(header, r):
                out.append(h)
                out.append(v)
        return '\n'.join(out)
    widths = [max(len(x[i]) for x in [header] + rows) + 3
              for i in range(len(header))]
    return '\n'.join(''.join(c.ljust(widths[i]) for i, c in enumerate(r)).rstrip()
                     for r in [header] + rows)


def to_html(text, rng, brand='', style=None):
    """Re-sends a plain mail as generated HTML (labels stay intact as text)."""
    st = style or rng.choice(['table', 'div', 'br', 'mso'])
    esc = lambda s: htmllib.escape(s, quote=False).replace('₹', '&#8377;' if rng.random() < 0.5 else '₹')
    pre = rng.choice(['Important information about your account',
                      'Please read this message carefully',
                      'Your update is here', ''])
    parts = []
    parts.append('<!DOCTYPE html><html><head><meta charset="utf-8">'
                 '<style>body{font-family:Arial,sans-serif;font-size:14px;color:#222}'
                 'td{padding:4px 8px}.k{color:#666}.v{font-weight:bold}</style></head><body>')
    if pre:
        parts.append(f'<div style="display:none;max-height:0;overflow:hidden">{esc(pre)}</div>')
    if st == 'mso':
        parts.append('<!--[if mso]><table width="600"><tr><td><![endif]-->')
    if brand:
        parts.append(f'<table width="100%" bgcolor="#0b3d91"><tr><td style="color:#fff;font-size:18px">{esc(brand)}</td></tr></table>')
    blocks = text.split('\n\n')
    for b in blocks:
        lines = [l for l in b.split('\n') if l.strip()]
        if not lines:
            continue
        kvl = [re.match(r'^\s*(?:[|•*]\s*)?([^:|\t]{2,40}?)\s*(?::\*?|\t|\|)\s*(.+?)\s*\|?\s*$', l) for l in lines]
        if st in ('table', 'mso') and all(kvl) and len(lines) >= 2:
            rows = ''.join(f'<tr><td class="k">{esc(m.group(1).strip("* "))}</td><td class="v">{esc(m.group(2).strip("* "))}</td></tr>' for m in kvl)
            parts.append(f'<table cellpadding="0" cellspacing="0" border="0" style="border:1px solid #ddd">{rows}</table>')
        elif st == 'div':
            parts.append('<div>' + ''.join(f'<div><span>{esc(l)}</span></div>' for l in lines) + '</div>')
        elif st == 'br':
            parts.append('<p>' + '<br>\n'.join(esc(l) for l in lines) + '</p>')
        else:
            parts.extend(f'<p style="margin:0 0 8px">{esc(l)}</p>' for l in lines)
    if st == 'mso':
        parts.append('<!--[if mso]></td></tr></table><![endif]-->')
    parts.append('<p style="font-size:11px;color:#999">You are receiving this e-mail because you are a registered customer. '
                 '<a href="https://example.invalid/unsub">Unsubscribe</a> | <a href="https://example.invalid/privacy">Privacy policy</a></p>')
    parts.append('</body></html>')
    return '\n'.join(parts)


# --------------------------------------------------------------------------
# people and noise

FIRST = ['Arjun', 'Priya', 'Kiran', 'Meera', 'Rahul', 'Sneha', 'Vikram',
         'Anjali', 'Farhan', 'Ayesha', 'Omar', 'Fatima', 'Joseph', 'Deepa',
         'Sanjay', 'Lakshmi', 'Rohan', 'Nisha', 'Imran', 'Divya', 'Suresh',
         'Kavya', 'Aditya', 'Pooja', 'Hassan', 'Mariam', 'Tariq', 'Leena',
         'Gautam', 'Shalini', 'Nikhil', 'Rekha', 'Bilal', 'Zara', 'Manoj']
LAST = ['Nair', 'Sharma', 'Iyer', 'Reddy', 'Khan', 'Menon', 'Pillai', 'Das',
        'Banerjee', 'Rao', 'Gupta', 'Varghese', 'Qureshi', 'Shetty',
        'Kulkarni', 'DSouza', 'Chatterjee', 'Mathew', 'Hegde', 'Joshi',
        'Siddiqui', 'Bose', 'Naidu', 'Thomas', 'Kapoor']
CARS_IN = ['Maruti Suzuki Swift VXI', 'Hyundai Creta SX', 'Tata Nexon XZ+',
           'Honda City ZX', 'Mahindra XUV700 AX5', 'Kia Seltos HTX',
           'Toyota Innova Crysta GX', 'Maruti Baleno Alpha', 'Tata Punch Adventure']
BIKES_IN = ['Honda Activa 6G', 'Royal Enfield Classic 350', 'TVS Jupiter',
            'Bajaj Pulsar NS200', 'Hero Splendor Plus', 'Yamaha FZ-S', 'Ather 450X']
CARS_AE = ['Toyota Land Cruiser GXR', 'Nissan Patrol LE', 'Nissan Sunny SV',
           'Toyota Camry SE', 'Kia Sportage', 'Mitsubishi Pajero', 'Hyundai Tucson',
           'Lexus RX 350', 'MG ZS', 'Honda Accord']
HOSP_IN = ['Sunrise Multispeciality Hospital', 'Lotus Care Hospital',
           'Shanti Nursing Home', 'Greenleaf Medical Centre',
           'Riverbend Super Speciality Hospital', 'Kaveri Heart Institute']
HOSP_AE = ['Palm Grove Medical Centre', 'Crescent Specialty Hospital',
           'Dunes Day Surgery Clinic', 'Marina Family Clinic', 'Oasis Diagnostic Centre']
STATES_IN = ['MH', 'KA', 'TN', 'KL', 'DL', 'TS', 'GJ', 'WB', 'UP', 'HR']

HINDI = {
    'due': 'प्रिय ग्राहक, आपकी पॉलिसी का प्रीमियम देय है।',
    'paid': 'आपका भुगतान प्राप्त हो गया है, धन्यवाद।',
    'claim_ok': 'आपका दावा स्वीकृत हो गया है।',
    'issued': 'आपकी पॉलिसी जारी कर दी गई है।',
    'fd_mat': 'आपकी सावधि जमा परिपक्व हो गई है।',
    'fd_open': 'आपकी सावधि जमा खोल दी गई है।',
    'thanks': 'धन्यवाद',
}
ARABIC = {
    'renew': 'عزيزي العميل، يرجى تجديد وثيقة التأمين قبل تاريخ الانتهاء.',
    'paid': 'تم استلام دفعتكم بنجاح، شكراً لكم.',
    'claim_ok': 'تمت الموافقة على مطالبتكم.',
    'issued': 'تم إصدار وثيقة التأمين الخاصة بكم.',
    'cancel': 'تم إلغاء وثيقة التأمين.',
    'fd_open': 'تم فتح الوديعة لأجل بنجاح.',
    'fd_mat': 'لقد استحقت وديعتكم لأجل.',
    'thanks': 'شكراً لتعاملكم معنا',
}
TELUGU = {
    'paid': 'ప్రియమైన వినియోగదారుడా, మీ పాలసీ ప్రీమియం చెల్లింపు అందింది.',
    'claim_ok': 'మీ క్లెయిమ్ ఆమోదించబడింది.',
    'due': 'మీ పాలసీ ప్రీమియం చెల్లించవలసి ఉంది.',
    'fd_open': 'మీ ఫిక్స్‌డ్ డిపాజిట్ తెరవబడింది.',
    'thanks': 'ధన్యవాదాలు',
}
BENGALI = {
    'due': 'প্রিয় গ্রাহক, আপনার পলিসির প্রিমিয়াম বকেয়া আছে।',
    'claim_ok': 'আপনার দাবি অনুমোদিত হয়েছে।',
    'fd_mat': 'আপনার স্থায়ী আমানত পরিপক্ক হয়েছে।',
    'paid': 'আপনার প্রিমিয়াম পেমেন্ট গৃহীত হয়েছে।',
    'thanks': 'ধন্যবাদ',
}


def footer_in(rng, company):
    reg = rng.randint(100, 180)
    cin = f'U{rng.randint(10000, 99999)}MH{rng.randint(1995, 2015)}PLC{rng.randint(100000, 999999)}'
    return rng.choice([
        f'{company} | IRDAI Reg. No. {reg} | CIN: {cin}\nInsurance is the subject matter of solicitation. '
        'This is a system generated e-mail, please do not reply.',
        f'Toll free: 1800-{rng.randint(100, 999)}-{rng.randint(1000, 9999)} (8 AM to 8 PM, all days)\n'
        f'Registered office: {rng.randint(1, 99)}, Corporate Park, Sector {rng.randint(1, 60)}, Mumbai 4000{rng.randint(10, 99)}.\n'
        'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS / FRAUDULENT OFFERS.',
        'Disclaimer: This e-mail and any attachments are confidential and intended solely for the addressee. '
        'If you have received this in error please delete it.',
    ])


def footer_ae(rng, company):
    return rng.choice([
        f'{company} is regulated by the Central Bank of the UAE. Registration No. {rng.randint(10, 99)}. '
        f'TRN {rng.randint(100000000000000, 999999999999999)}',
        f'Call us 24/7 on 800 {rng.randint(1000, 9999)} or +971 4 {rng.randint(200, 499)} {rng.randint(1000, 9999)}.\n'
        'This message was sent from a notification-only address.',
        'Confidentiality notice: the information in this e-mail is intended only for the named recipient.',
    ])


def person(rng):
    return f'{rng.choice(FIRST)} {rng.choice(LAST)}'


def user_mail(rng, name):
    a, b = name.lower().split(' ', 1)
    return rng.choice([f'{a}.{b}{rng.randint(10, 99)}@gmail.com',
                       f'{a}{b[0]}{rng.randint(1, 999)}@outlook.com',
                       f'{a}_{b}@yahoo.co.in', f'{a}.{b}@icloud.com'])


# --------------------------------------------------------------------------
# companies (real brand names; every number tied to them is made up)


class Co:
    def __init__(self, key, name, short, aliases, dom, sms, country, lines):
        self.key, self.name, self.short, self.aliases = key, name, short, aliases
        self.dom, self.sms, self.country, self.lines = dom, sms, country, lines


def _cos(rows):
    return {r[0]: Co(*r) for r in rows}


INS = _cos([
    # India general and health
    ('icici_lombard', 'ICICI Lombard General Insurance Company Limited', 'ICICI Lombard', ['icici lombard'], 'icicilombard.com', 'ICICIL', 'IN', 'mhtp'),
    ('hdfc_ergo', 'HDFC ERGO General Insurance Company Ltd.', 'HDFC ERGO', ['hdfc ergo'], 'hdfcergo.com', 'HDFCER', 'IN', 'mhtpc'),
    ('tata_aig', 'Tata AIG General Insurance Company Limited', 'Tata AIG', ['tata aig'], 'tataaig.com', 'TATAIG', 'IN', 'mhtp'),
    ('bajaj_gen', 'Bajaj General Insurance Limited', 'Bajaj General', ['bajaj general', 'bajaj allianz'], 'bajajgeneral.com', 'BJAJGI', 'IN', 'mht'),
    ('sbi_gen', 'SBI General Insurance Company Limited', 'SBI General', ['sbi general'], 'sbigeneral.in', 'SBIGEN', 'IN', 'mhpc'),
    ('digit', 'Go Digit General Insurance Limited', 'Digit Insurance', ['digit', 'go digit'], 'godigit.com', 'GODGIT', 'IN', 'mht'),
    ('acko', 'ACKO General Insurance Limited', 'ACKO', ['acko'], 'acko.com', 'ACKOIN', 'IN', 'mh'),
    ('royal_sundaram', 'Royal Sundaram General Insurance Co. Limited', 'Royal Sundaram', ['royal sundaram'], 'royalsundaram.in', 'RSGINS', 'IN', 'mh'),
    ('new_india', 'The New India Assurance Co. Ltd.', 'New India Assurance', ['new india assurance', 'new india'], 'newindia.co.in', 'NIACL', 'IN', 'mhp'),
    ('united_india', 'United India Insurance Company Limited', 'United India Insurance', ['united india'], 'uiic.co.in', 'UIICHO', 'IN', 'mh'),
    ('oriental', 'The Oriental Insurance Company Limited', 'Oriental Insurance', ['oriental insurance'], 'orientalinsurance.org.in', 'OICLHO', 'IN', 'mh'),
    ('national', 'National Insurance Company Limited', 'National Insurance', ['national insurance'], 'nationalinsurance.nic.co.in', 'NICLTD', 'IN', 'mh'),
    ('iffco', 'IFFCO-Tokio General Insurance Co. Ltd.', 'IFFCO Tokio', ['iffco tokio', 'iffco-tokio'], 'iffcotokio.co.in', 'IFFCOT', 'IN', 'm'),
    ('zuno', 'Zuno General Insurance Limited', 'Zuno', ['zuno'], 'hizuno.com', 'ZUNOGI', 'IN', 'm'),
    ('universal_sompo', 'Universal Sompo General Insurance Co. Ltd.', 'Universal Sompo', ['universal sompo'], 'universalsompo.com', 'USGICL', 'IN', 'mh'),
    ('star', 'Star Health and Allied Insurance Co. Ltd.', 'Star Health', ['star health'], 'starhealth.in', 'STARHI', 'IN', 'h'),
    ('niva', 'Niva Bupa Health Insurance Company Limited', 'Niva Bupa', ['niva bupa'], 'nivabupa.com', 'NIVABU', 'IN', 'hc'),
    ('care', 'Care Health Insurance Limited', 'Care Health Insurance', ['care health'], 'careinsurance.com', 'CAREHI', 'IN', 'hc'),
    ('abhi', 'Aditya Birla Health Insurance Co. Limited', 'Aditya Birla Health Insurance', ['aditya birla health'], 'adityabirlacapital.com', 'ABHICL', 'IN', 'h'),
    ('manipal', 'ManipalCigna Health Insurance Company Limited', 'ManipalCigna', ['manipalcigna', 'manipal cigna'], 'manipalcigna.com', 'MCHICL', 'IN', 'h'),
    # India life
    ('lic', 'Life Insurance Corporation of India', 'LIC', ['lic', 'life insurance corporation'], 'licindia.in', 'LICIND', 'IN', 'ls'),
    ('hdfc_life', 'HDFC Life Insurance Company Limited', 'HDFC Life', ['hdfc life'], 'hdfclife.com', 'HDFCLI', 'IN', 'lsu'),
    ('ipru', 'ICICI Prudential Life Insurance Company Limited', 'ICICI Prudential Life', ['icici prudential life', 'icici pru life', 'icici prudential'], 'iciciprulife.com', 'IPRULI', 'IN', 'lsu'),
    ('sbi_life', 'SBI Life Insurance Company Limited', 'SBI Life', ['sbi life'], 'sbilife.co.in', 'SBILIF', 'IN', 'lsu'),
    ('axis_max', 'Axis Max Life Insurance Limited', 'Axis Max Life', ['axis max life', 'max life'], 'axismaxlife.com', 'MAXLIF', 'IN', 'ls'),
    ('tata_aia', 'Tata AIA Life Insurance Company Limited', 'Tata AIA', ['tata aia'], 'tataaia.com', 'TATAIA', 'IN', 'lsu'),
    ('bajaj_life', 'Bajaj Life Insurance Limited', 'Bajaj Life', ['bajaj life', 'bajaj allianz life'], 'bajajlife.com', 'BJAJLI', 'IN', 'lsu'),
    ('kotak_life', 'Kotak Mahindra Life Insurance Company Ltd.', 'Kotak Life', ['kotak life', 'kotak mahindra life'], 'kotaklife.com', 'KOTAKL', 'IN', 'ls'),
    ('absli', 'Aditya Birla Sun Life Insurance Company Limited', 'ABSLI', ['aditya birla sun life', 'absli'], 'lifeinsurance.adityabirlacapital.com', 'ABSLIC', 'IN', 'lsu'),
    ('pnb_met', 'PNB MetLife India Insurance Company Limited', 'PNB MetLife', ['pnb metlife'], 'pnbmetlife.com', 'PNBMET', 'IN', 'ls'),
    ('canara_hsbc', 'Canara HSBC Life Insurance Company Limited', 'Canara HSBC Life', ['canara hsbc'], 'canarahsbclife.com', 'CHLIFE', 'IN', 'ls'),
    ('bandhan_life', 'Bandhan Life Insurance Limited', 'Bandhan Life', ['bandhan life'], 'bandhanlife.com', 'BNDLIF', 'IN', 'l'),
    ('ageas', 'Ageas Federal Life Insurance Company Limited', 'Ageas Federal Life', ['ageas federal'], 'ageasfederal.com', 'AGEASF', 'IN', 'ls'),
    # UAE
    ('orient', 'Orient Insurance PJSC', 'Orient Insurance', ['orient insurance'], 'orientinsurance.com', 'ORIENT', 'AE', 'mhtp'),
    ('sukoon', 'Sukoon Insurance PJSC', 'Sukoon', ['sukoon'], 'sukoon.com', 'Sukoon', 'AE', 'mhtp'),
    ('gig', 'GIG Gulf', 'GIG Gulf', ['gig gulf', 'gig'], 'gig-gulf.com', 'GIGGulf', 'AE', 'mhtp'),
    ('liva', 'Liva Insurance', 'Liva Insurance', ['liva'], 'livainsurance.com', 'LIVA', 'AE', 'mp'),
    ('tokio', 'Tokio Marine & Nichido Fire Insurance Co., Ltd. (Dubai Branch)', 'Tokio Marine', ['tokio marine'], 'tokiomarine.ae', 'TokioM', 'AE', 'mtp'),
    ('daman', 'National Health Insurance Company - Daman PJSC', 'Daman', ['daman', 'national health insurance'], 'damanhealth.ae', 'DAMAN', 'AE', 'h'),
    ('adnic', 'Abu Dhabi National Insurance Company', 'ADNIC', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'ADNIC', 'AE', 'mhp'),
    ('salama', 'Salama Islamic Arab Insurance Company', 'SALAMA', ['salama'], 'salama.ae', 'SALAMA', 'AE', 'mh'),
    ('watania', 'Watania International Takaful', 'Watania Takaful', ['watania'], 'watania.ae', 'WATANIA', 'AE', 'mh'),
    ('takaful_emarat', 'Takaful Emarat Insurance PSC', 'Takaful Emarat', ['takaful emarat'], 'takafulemarat.com', 'TEMARAT', 'AE', 'hl'),
    ('al_sagr', 'Al Sagr National Insurance Company', 'Al Sagr Insurance', ['al sagr'], 'alsagrins.ae', 'ALSAGR', 'AE', 'm'),
    ('union', 'Union Insurance Company PJSC', 'Union Insurance', ['union insurance'], 'unioninsuranceuae.com', 'UNIONINS', 'AE', 'mh'),
    ('dubai_ins', 'Dubai Insurance Company PSC', 'Dubai Insurance', ['dubai insurance'], 'dubins.ae', 'DUBINS', 'AE', 'mhp'),
    ('al_ain', 'Al Ain Ahlia Insurance Company', 'Al Ain Ahlia Insurance', ['al ain ahlia'], 'alainahlia.com', 'AAAIC', 'AE', 'mp'),
    ('fidelity', 'Fidelity United Insurance Company', 'Fidelity United', ['fidelity united'], 'fidelityunited.ae', 'FUIC', 'AE', 'mh'),
    ('qic', 'QIC Insurance (Qatar Insurance Company)', 'QIC', ['qic', 'qatar insurance'], 'qic.ae', 'QIC', 'AE', 'mt'),
    ('metlife', 'MetLife Alico (UAE branch)', 'MetLife', ['metlife'], 'metlife.ae', 'MetLife', 'AE', 'ls'),
    ('zurich_int', 'Zurich International Life Limited', 'Zurich International Life', ['zurich international', 'zurich'], 'zurich.ae', 'Zurich', 'AE', 'ls'),
    ('fpi', 'Friends Provident International Limited', 'Friends Provident International', ['friends provident'], 'fpinternational.com', 'FPI', 'AE', 'ls'),
    ('hayah', 'Hayah Insurance Company PJSC', 'Hayah Insurance', ['hayah'], 'hayah.com', 'HAYAH', 'AE', 'lh'),
    ('emirates_ins', 'Emirates Insurance Company PSC', 'Emirates Insurance', ['emirates insurance'], 'eminsco.com', 'EMINS', 'AE', 'mp'),
])

BROKERS_IN = [('Policybazaar', 'policybazaar.com', 'PLCYBZ'), ('InsuranceDekho', 'insurancedekho.com', 'INSDKO'),
              ('Ditto Insurance', 'joinditto.in', 'DITTOI'), ('Turtlemint', 'turtlemint.com', 'TRTLMT'),
              ('RenewBuy', 'renewbuy.com', 'RNWBUY')]
BROKERS_AE = [('Policybazaar.ae', 'policybazaar.ae', 'PBUAE'), ('InsuranceMarket.ae', 'insurancemarket.ae', 'InsMkt'),
              ('Yallacompare', 'yallacompare.com', 'YallaC'), ('Aqeed', 'aqeed.com', 'Aqeed')]
TPAS_IN = [('Medi Assist Insurance TPA', 'mediassist.in'), ('Paramount Health Services & Insurance TPA', 'paramounttpa.com'),
           ('MDIndia Health Insurance TPA', 'mdindia.com'), ('Family Health Plan Insurance TPA', 'fhpl.net'),
           ('Vidal Health Insurance TPA', 'vidalhealthtpa.com')]
TPAS_AE = [('NextCare', 'nextcarehealth.com'), ('Neuron (NAS)', 'neuron.ae'), ('MedNet UAE', 'mednet-uae.com'),
           ('Inayah TPA', 'inayah.ae')]

BANKS = _cos([
    ('sbi', 'State Bank of India', 'SBI', ['state bank of india', 'sbi'], 'sbi.co.in', 'SBIINB', 'IN', 'b'),
    ('hdfc', 'HDFC Bank Ltd.', 'HDFC Bank', ['hdfc bank', 'hdfc'], 'hdfcbank.net', 'HDFCBK', 'IN', 'b'),
    ('icici', 'ICICI Bank Limited', 'ICICI Bank', ['icici bank', 'icici'], 'icicibank.com', 'ICICIB', 'IN', 'b'),
    ('axis', 'Axis Bank Ltd', 'Axis Bank', ['axis bank', 'axis'], 'axisbank.com', 'AXISBK', 'IN', 'b'),
    ('kotak', 'Kotak Mahindra Bank Ltd', 'Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'kotak.com', 'KOTAKB', 'IN', 'b'),
    ('bob', 'Bank of Baroda', 'Bank of Baroda', ['bank of baroda', 'bob'], 'bankofbaroda.co.in', 'BOBTXN', 'IN', 'b'),
    ('canara', 'Canara Bank', 'Canara Bank', ['canara bank', 'canara'], 'canarabank.com', 'CANBNK', 'IN', 'b'),
    ('union_bank', 'Union Bank of India', 'Union Bank of India', ['union bank of india', 'union bank'], 'unionbankofindia.co.in', 'UBOI', 'IN', 'b'),
    ('indian_bank', 'Indian Bank', 'Indian Bank', ['indian bank'], 'indianbank.in', 'INDBNK', 'IN', 'b'),
    ('idfc', 'IDFC FIRST Bank', 'IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'], 'idfcfirstbank.com', 'IDFCFB', 'IN', 'b'),
    ('indusind', 'IndusInd Bank', 'IndusInd Bank', ['indusind bank', 'indusind'], 'indusind.com', 'INDUSB', 'IN', 'b'),
    ('yes', 'YES BANK', 'YES BANK', ['yes bank'], 'yesbank.in', 'YESBNK', 'IN', 'b'),
    ('rbl', 'RBL Bank', 'RBL Bank', ['rbl bank', 'rbl'], 'rblbank.com', 'RBLBNK', 'IN', 'b'),
    ('federal', 'Federal Bank', 'Federal Bank', ['federal bank'], 'federalbank.co.in', 'FEDBNK', 'IN', 'b'),
    ('sib', 'South Indian Bank', 'South Indian Bank', ['south indian bank', 'sib'], 'southindianbank.com', 'SIBSMS', 'IN', 'b'),
    ('kvb', 'Karur Vysya Bank', 'Karur Vysya Bank', ['karur vysya bank', 'kvb'], 'kvb.co.in', 'KVBANK', 'IN', 'b'),
    ('cub', 'City Union Bank', 'City Union Bank', ['city union bank'], 'cityunionbank.com', 'CUBANK', 'IN', 'b'),
    ('dcb', 'DCB Bank', 'DCB Bank', ['dcb bank', 'dcb'], 'dcbbank.com', 'DCBBNK', 'IN', 'b'),
    ('karnataka', 'Karnataka Bank', 'Karnataka Bank', ['karnataka bank'], 'karnatakabank.com', 'KBLBNK', 'IN', 'b'),
    ('csb', 'CSB Bank', 'CSB Bank', ['csb bank', 'csb'], 'csb.co.in', 'CSBBNK', 'IN', 'b'),
    ('au', 'AU Small Finance Bank', 'AU Small Finance Bank', ['au small finance bank', 'au bank', 'au sfb'], 'aubank.in', 'AUBANK', 'IN', 's'),
    ('equitas', 'Equitas Small Finance Bank', 'Equitas Small Finance Bank', ['equitas'], 'equitasbank.com', 'EQUTAS', 'IN', 's'),
    ('ujjivan', 'Ujjivan Small Finance Bank', 'Ujjivan Small Finance Bank', ['ujjivan'], 'ujjivansfb.in', 'UJJIVN', 'IN', 's'),
    ('suryoday', 'Suryoday Small Finance Bank', 'Suryoday Small Finance Bank', ['suryoday'], 'suryodaybank.com', 'SURYDY', 'IN', 's'),
    ('unity', 'Unity Small Finance Bank', 'Unity Small Finance Bank', ['unity small finance bank', 'unity bank', 'unity'], 'theunitybank.com', 'UNTYBK', 'IN', 's'),
    ('utkarsh', 'Utkarsh Small Finance Bank', 'Utkarsh Small Finance Bank', ['utkarsh'], 'utkarsh.bank', 'UTKSFB', 'IN', 's'),
    ('shivalik', 'Shivalik Small Finance Bank', 'Shivalik Small Finance Bank', ['shivalik'], 'shivalikbank.com', 'SHVLIK', 'IN', 's'),
    ('bajaj_fin', 'Bajaj Finance Limited', 'Bajaj Finance', ['bajaj finance'], 'bajajfinserv.in', 'BAJFIN', 'IN', 'n'),
    ('shriram_fin', 'Shriram Finance Limited', 'Shriram Finance', ['shriram finance', 'shriram'], 'shriramfinance.in', 'SHRIFN', 'IN', 'n'),
    ('sundaram_fin', 'Sundaram Finance Limited', 'Sundaram Finance', ['sundaram finance'], 'sundaramfinance.in', 'SUNFIN', 'IN', 'n'),
    ('pnb_hf', 'PNB Housing Finance Limited', 'PNB Housing Finance', ['pnb housing finance', 'pnb housing'], 'pnbhousing.com', 'PNBHFL', 'IN', 'n'),
    ('lichfl', 'LIC Housing Finance Ltd.', 'LIC Housing Finance', ['lic housing finance', 'lic hfl'], 'lichousing.com', 'LICHFL', 'IN', 'n'),
    ('ktdfc', 'Kerala Transport Development Finance Corporation', 'KTDFC', ['ktdfc', 'kerala transport development finance'], 'ktdfc.com', 'KTDFCL', 'IN', 'n'),
    ('saraswat', 'Saraswat Co-operative Bank Ltd.', 'Saraswat Bank', ['saraswat'], 'saraswatbank.com', 'SARBNK', 'IN', 'c'),
    ('cosmos', 'The Cosmos Co-operative Bank Ltd.', 'Cosmos Bank', ['cosmos'], 'cosmosbank.com', 'COSMOS', 'IN', 'c'),
    ('post', 'India Post', 'India Post', ['india post', 'department of posts', 'post office'], 'indiapost.gov.in', 'INDPST', 'IN', 'p'),
    ('enbd', 'Emirates NBD Bank PJSC', 'Emirates NBD', ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'EmiratesNBD', 'AE', 'b'),
    ('adcb', 'Abu Dhabi Commercial Bank PJSC', 'ADCB', ['adcb', 'abu dhabi commercial bank'], 'adcb.com', 'ADCB', 'AE', 'b'),
    ('fab', 'First Abu Dhabi Bank PJSC', 'FAB', ['fab', 'first abu dhabi bank'], 'bankfab.com', 'FAB', 'AE', 'b'),
    ('mashreq', 'Mashreqbank PSC', 'Mashreq', ['mashreq'], 'mashreq.com', 'Mashreq', 'AE', 'b'),
    ('rak', 'The National Bank of Ras Al Khaimah (RAKBANK)', 'RAKBANK', ['rakbank', 'national bank of ras al khaimah'], 'rakbank.ae', 'RAKBANK', 'AE', 'b'),
    ('cbd', 'Commercial Bank of Dubai', 'CBD', ['cbd', 'commercial bank of dubai'], 'cbd.ae', 'CBD', 'AE', 'b'),
    ('ei', 'Emirates Islamic Bank', 'Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae', 'EIB', 'AE', 'i'),
    ('dib', 'Dubai Islamic Bank PJSC', 'Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'dib.ae', 'DIB', 'AE', 'i'),
    ('adib', 'Abu Dhabi Islamic Bank', 'ADIB', ['adib', 'abu dhabi islamic bank'], 'adib.ae', 'ADIB', 'AE', 'i'),
    ('sib_ae', 'Sharjah Islamic Bank', 'Sharjah Islamic Bank', ['sharjah islamic bank'], 'sib.ae', 'SIB', 'AE', 'i'),
    ('ajman', 'Ajman Bank', 'Ajman Bank', ['ajman bank'], 'ajmanbank.ae', 'AjmanBank', 'AE', 'i'),
    ('wio', 'Wio Bank PJSC', 'Wio Bank', ['wio bank', 'wio'], 'wio.io', 'Wio', 'AE', 'f'),
    ('nbf', 'National Bank of Fujairah', 'NBF', ['nbf', 'national bank of fujairah'], 'nbf.ae', 'NBF', 'AE', 'b'),
    ('hsbc_ae', 'HSBC Bank Middle East Limited', 'HSBC', ['hsbc'], 'hsbc.ae', 'HSBC', 'AE', 'b'),
])


class Case:
    def __init__(self, rng, cid, country, channel, template):
        self.rng, self.id, self.country = rng, cid, country
        self.channel, self.template = channel, template
        self.exp, self.ev, self.tags = {}, {}, []
        self.frm = self.subject = self.body = ''
        self.received = None

    def tag(self, *t):
        for x in t:
            if x not in self.tags:
                self.tags.append(x)

    def money(self, field, minor, cur, style=None, words=False, cur_field='currency'):
        s = lakh_words(minor, self.rng) if words else money(minor, cur, self.rng, style)
        self.exp[field] = minor
        self.ev[field] = s
        if cur_field and cur_field not in self.exp:
            self.exp[cur_field] = cur
            self.ev[cur_field] = s
        return s

    def date(self, field, d, st):
        s = fdate(d, st)
        self.exp[field] = d.isoformat()
        self.ev[field] = s
        return s

    def ref(self, field, printed):
        core = re.sub(r'[^A-Za-z0-9]', '', printed)
        self.exp[field] = core[-4:]
        self.ev[field] = printed
        return printed

    def word(self, field, value, phrase):
        self.exp[field] = value
        self.ev.setdefault(field, phrase)
        return phrase

    def insurer(self, co, printed=None):
        p = printed or co.short
        self.exp['insurer'] = co.short
        self.exp['insurer_aliases'] = list(co.aliases)
        self.ev['insurer'] = p
        return p

    def bank(self, co, printed=None):
        p = printed or co.short
        self.exp['bank'] = co.short
        self.exp['bank_aliases'] = list(co.aliases)
        self.ev['bank'] = p
        self.exp['country'] = co.country
        return p

    def rate(self, bps, st=0):
        pct = bps / 100
        s = [f'{pct:.2f}%', f'{pct:.2f} %', f'{pct:g}%', f'{pct:.2f}% p.a.', f'{pct:.2f} % per annum'][st]
        self.exp['rate_bps'] = bps
        self.ev['rate_bps'] = s
        return s


# --------------------------------------------------------------------------
# shared bits for templates


def rdate(rng, a, b):
    return a + dt.timedelta(days=rng.randint(0, (b - a).days))


def at(rng, d, country, h0=7, h1=22):
    tz = '+05:30' if country == 'IN' else '+04:00'
    return f'{d.isoformat()}T{rng.randint(h0, h1):02d}:{rng.randint(0, 59):02d}:{rng.randint(0, 59):02d}{tz}'


def add_year(d, n=1):
    try:
        return d.replace(year=d.year + n)
    except ValueError:
        return d.replace(year=d.year + n, day=28)


def add_months(d, n):
    m = d.month - 1 + n
    y = d.year + m // 12
    m = m % 12 + 1
    day = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1])
    return D(y, m, day)


def polno(rng, co, line='m'):
    r, k = rng, co.key
    if k == 'star':
        return f'P/{r.randint(100000, 999999)}/01/2026/{r.randint(1001, 999999):06d}'
    if k == 'icici_lombard':
        return f'{r.choice(["3001", "3005", "4016", "4128", "4034"])}/{r.randint(100000000, 999999999)}/{r.randint(10, 99)}/{r.randint(101, 999)}'
    if k == 'hdfc_ergo':
        return f'{r.randint(2311, 2399)}{r.randint(10**11, 10**12 - 1)}'
    if k in ('bajaj_gen',):
        return f'OG-{r.randint(25, 27)}-{r.randint(1001, 9999)}-{r.randint(1001, 9999)}-{r.randint(10**7, 10**8 - 1)}'
    if k == 'digit':
        return f'D{r.randint(10**8, 10**9 - 1)}'
    if k == 'acko':
        return f'{ {"m": "DCAR", "h": "DHLT"}.get(line, "DBIK")}{r.randint(10**9, 10**10 - 1)}'
    if k in ('niva',):
        return f'{r.randint(10**10, 10**11 - 1)}'
    if k in ('new_india', 'united_india', 'oriental', 'national'):
        return f'{r.randint(1001, 9999)}{r.randint(11, 99)}{r.randint(11, 99)}{r.randint(10**7, 10**8 - 1)}'
    if k == 'lic':
        return f'{r.randint(100000000, 999999999)}'
    if co.country == 'IN':
        return r.choice([f'{r.randint(10**7, 10**8 - 1)}', f'{r.randint(10**9, 10**10 - 1)}',
                         f'{r.choice("CPTU")}{r.randint(10**8, 10**9 - 1)}'])
    pre = {'m': 'MOT', 'h': 'MED', 't': 'TRV', 'p': 'HOM', 'l': 'LIF', 's': 'SAV', 'u': 'ULP', 'c': 'PAC'}.get(line, 'GEN')
    return r.choice([f'{pre}/2026/{r.randint(1000001, 9999999)}', f'P/{r.randint(10, 99)}/{r.randint(4001, 4999)}/2026/{r.randint(10001, 99999)}',
                     f'{pre}-{r.randint(10, 99)}-{r.randint(100001, 999999)}', f'AE{r.randint(10**8, 10**9 - 1)}',
                     f'{co.sms[:3].upper()}/{pre}/26/{r.randint(100001, 999999)}'])


def pick(rng, country, line, exclude=()):
    opts = [c for c in INS.values() if c.country == country and line in c.lines and c.key not in exclude]
    return rng.choice(opts)


def pick_bank(rng, country, kinds='b'):
    return rng.choice([b for b in BANKS.values() if b.country == country and b.lines in kinds])


def sender(rng, co, local=None):
    local = local or rng.choice(['noreply', 'customercare', 'alerts', 'policy.services', 'donotreply', 'care', 'renewals', 'claims'])
    return rng.choice([f'{co.short} <{local}@{co.dom}>', f'"{co.short}" <{local}@mailer.{co.dom}>', f'{local}@{co.dom}'])


def sms_from(rng, sid, country='IN'):
    if country == 'AE':
        return sid
    return rng.choice([f'{rng.choice(["VM", "AX", "JD", "BZ", "VK", "AD", "TX"])}-{sid}', sid, f'{rng.choice(["VM", "AX", "JM"])}-{sid}-S'])


def ds(c):
    return c.rng.choice(IN_DATE_STYLES if c.country == 'IN' else AE_DATE_STYLES)


def amt(rng, lo, hi, paise=0.3):
    v = rng.randint(lo, hi) * 100
    if rng.random() < paise:
        v += rng.choice([50, 25, 75, rng.randint(1, 99)])
    return v


def motor_kind(c, bike=False):
    if c.country == 'AE':
        p = c.rng.choice(['Motor', 'motor insurance', 'Comprehensive Motor', 'car insurance', 'Motor Third Party Liability', 'Car'])
    elif bike:
        p = c.rng.choice(['Two Wheeler', 'bike insurance', 'Two-Wheeler Package Policy', 'Bike'])
    else:
        p = c.rng.choice(['Private Car Package Policy', 'car insurance', 'Motor', 'Private Car', 'four wheeler insurance'])
    return c.word('policy_kind', 'motor', p)


def health_kind(c):
    p = c.rng.choice(['Health Insurance', 'health insurance', 'Mediclaim', 'medical insurance', 'Health', 'Family Floater Health'])
    return c.word('policy_kind', 'health', p)


def plate(c):
    if c.country == 'AE':
        return f'{c.rng.choice(["Dubai", "Abu Dhabi", "Sharjah"])} {c.rng.choice("ABCDFGHIJKLMNOPQRSTUVWXYZ")} {c.rng.randint(10000, 99999)}'
    return f'{c.rng.choice(STATES_IN)} {c.rng.randint(1, 50):02d} {c.rng.choice(["AB", "CK", "DF", "EZ", "HM", "KP"])} {c.rng.randint(1000, 9999)}'


def sign(c, co):
    return c.rng.choice([f'Warm regards,\nTeam {co.short}', f'Regards,\n{co.name}', f'Thank you for choosing {co.short}.',
                         f'Sincerely,\nCustomer Service\n{co.short}', 'Thanks & Regards,\nPolicy Servicing Team'])


def foot(c, co):
    return footer_in(c.rng, co.name) if c.country == 'IN' else footer_ae(c.rng, co.name)


# ==========================================================================
# INSURANCE POSITIVES


def r_motor_in(c):
    r = c.rng
    bike = r.random() < 0.35
    co = pick(r, 'IN', 'm')
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 31))
    c.received = at(r, due - dt.timedelta(days=r.choice([3, 7, 15, 21, 30, 45])), 'IN')
    st = ds(c)
    p = polno(r, co, 'm')
    prem = amt(r, 1200 if bike else 4500, 4500 if bike else 32000, 0.2)
    idv = r.randint(30, 140) * 1000 * 100 if bike else r.randint(3, 18) * 50000 * 100
    name = person(r)
    veh = r.choice(BIKES_IN if bike else CARS_IN)
    kind = motor_kind(c, bike)
    c.exp['kind'] = 'renewal_due'
    lay = r.choice(['colon', 'pad', 'dots', 'cols'])
    rows = [('Policy Number', c.ref('policy_last4', p)), ('Vehicle', f'{veh} ({plate(c)})'),
            ('Policy Expiry Date', c.date('renews_on', due, st)),
            ('IDV', c.money('sum_insured_minor', idv, 'INR', cur_field=None)),
            ('NCB', f'{r.choice([20, 25, 35, 45, 50])}%'),
            ('Renewal Premium (incl. GST)', c.money('premium_minor', prem, 'INR'))]
    r.shuffle(rows[1:4])
    c.subject = r.choice([f'Renew your {kind} before {fdate(due, st)}', f'Reminder: Your {co.short} policy {p} is expiring',
                          f'{kind} renewal due | Policy {ref_mask(p, r)}', 'Your motor policy expires soon. Renew in 2 minutes!'])
    c.frm = sender(r, co)
    c.body = (f'Dear {name},\n\nYour {kind} with {c.insurer(co)} is due for renewal. Renew before the expiry date '
              f'to keep your No Claim Bonus and avoid a fresh vehicle inspection.\n\n{kv(rows, lay)}\n\n'
              f'Renewing after the expiry date may need a break-in inspection and loss of NCB.\n'
              f'Pay online: https://www.{co.dom}/renew?ref={r.randint(10**9, 10**10)}\n\n{sign(c, co)}\n\n{foot(c, co)}')
    c.tag('vehicle', 'idv', lay)


def r_health_in_html(c):
    r = c.rng
    co = pick(r, 'IN', 'h', exclude=('acko', 'digit'))
    due = rdate(r, D(2026, 10, 5), D(2027, 2, 10))
    c.received = at(r, due - dt.timedelta(days=r.choice([5, 10, 20, 30, 40])), 'IN')
    st = ds(c)
    p = polno(r, co, 'h')
    prem = amt(r, 9000, 68000, 0.25)
    si = r.choice([3, 5, 7, 10, 15, 20, 25, 50, 100]) * 100000 * 100
    grace = due + dt.timedelta(days=30)
    kind = health_kind(c)
    plan = r.choice(['Optima Secure', 'Activ One', 'Supreme', 'Reassure 3.0', 'Comprehensive', 'Smart Health Pro'])
    name = person(r)
    c.exp['kind'] = 'renewal_due'
    words = r.random() < 0.5
    si_s = c.money('sum_insured_minor', si, 'INR', words=words, cur_field=None)
    rows = [('Policy No.', c.ref('policy_last4', p)), ('Plan', f'{plan} ({kind})'), ('Sum Insured', si_s),
            ('Members covered', str(r.randint(1, 4))), ('Renewal due date', c.date('renews_on', due, st)),
            ('Grace period ends', fdate(grace, st)), ('Renewal premium', c.money('premium_minor', prem, 'INR'))]
    if r.random() < 0.4:
        rows.insert(6, ('Premium for 2 years', money(int(prem * 1.85) // 100 * 100, 'INR', r)))
        c.tag('two_amounts')
    c.subject = r.choice([f'{plan}: renewal premium due on {fdate(due, st)}', f'Policy {ref_mask(p, r)} - Renewal Notice',
                          'Your health cover is up for renewal', f'Action needed: renew {plan} for uninterrupted cover'])
    c.frm = sender(r, co, 'renewals')
    esc = htmllib.escape
    trs = ''.join(f'<tr><td style="color:#555">{esc(a)}</td><td><b>{esc(b)}</b></td></tr>' for a, b in rows)
    c.body = (f'<html><body style="font-family:Helvetica"><div style="display:none">Continue your protection without a break</div>'
              f'<table width="600" align="center"><tr><td><img src="https://static.{co.dom}/logo.png" alt="{esc(c.insurer(co))}"></td></tr>'
              f'<tr><td><p>Dear {esc(name)},</p><p>Thank you for being with {esc(co.short)}. Your policy is due for renewal. '
              f'Here are the details:</p><table border="1" cellpadding="6" style="border-collapse:collapse">{trs}</table>'
              f'<p>Renew within the grace period to keep your waiting period credits. Cover is not available during the grace period.</p>'
              f'<p><a href="https://{co.dom}/renew" style="background:#e4002b;color:#fff;padding:10px">RENEW NOW</a></p>'
              f'<p style="font-size:11px">{esc(foot(c, co))}</p></td></tr></table></body></html>')
    c.channel = 'email_html'
    c.tag('html', 'table', 'two_dates', 'grace')


def r_lic_due(c):
    r = c.rng
    co = INS['lic']
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 28))
    c.received = at(r, due - dt.timedelta(days=r.randint(5, 25)), 'IN')
    st = r.choice(['dmy/', 'dmy-', 'd-Mon-Y'])
    p = polno(r, co)
    prem = amt(r, 3500, 52000, 0.5)
    plan = r.choice(['Jeevan Labh', 'Jeevan Anand', 'Jeevan Umang', 'New Endowment Plan', 'Bima Jyoti', 'Tech Term'])
    c.exp['kind'] = 'renewal_due'
    if plan == 'New Endowment Plan':
        c.word('policy_kind', 'life_savings', 'Endowment')
    elif plan == 'Tech Term':
        c.word('policy_kind', 'life_term', 'Term')
    mode = r.choice(['YLY', 'HLY', 'QLY'])
    name = person(r).upper()
    if r.random() < 0.5:
        c.channel = 'sms'
        hin = HINDI['due'] + ' ' if r.random() < 0.5 else ''
        c.frm = sms_from(r, 'LICIND', c.country)
        c.body = (f'{hin}Dear Customer, Premium for Policy {c.ref("policy_last4", p)} of Rs.{group_in(prem // 100)}.{prem % 100:02d} '
                  f'is due on {c.date("renews_on", due, st)}. Pay online at licindia.in or via LIC Pay Direct. Ignore if paid. -{c.insurer(co, "LIC")} of India')
        c.ev['premium_minor'] = c.ev['currency'] = f'Rs.{group_in(prem // 100)}.{prem % 100:02d}'
        c.exp['premium_minor'] = prem
        c.exp['currency'] = 'INR'
        if hin:
            c.tag('hindi')
        c.subject = ''
    else:
        c.frm = f'LIC of India <noreply@{co.dom}>'
        c.subject = f'Premium Due Intimation - Policy No. {p}'
        rows = [('Policy No', c.ref('policy_last4', p)), ('Name', name), ('Plan/Term', f'{r.randint(800, 950)}/{r.choice([15, 20, 21, 25])}'),
                ('Mode', mode), ('Due Date (FUP)', c.date('renews_on', due, st)), ('Installment Premium', c.money('premium_minor', prem, 'INR', style=2)),
                ('Late fee if paid after grace', 'as applicable')]
        c.body = (f'{c.insurer(co, "Life Insurance Corporation of India")}\nDivisional Office, {r.choice(["Ernakulam", "Pune", "Hyderabad", "Kolkata"])}\n\n'
                  f'Dear Policyholder,\n\nThe following premium is due under your policy:\n\n{kv(rows, r.choice(["pad", "tab", "colon"]))}\n\n'
                  f'{plan}. Please pay before the end of the grace period to keep the policy in force. '
                  'Premium can be paid through the LIC Customer Portal, LIC Pay Direct app, authorised banks or any branch.\n\n'
                  f'{HINDI["due"] if r.random() < 0.5 else ""}\n\nSr. Branch Manager')
        c.tag('fup')


def r_term_autodebit(c):
    r = c.rng
    co = pick(r, 'IN', 'l', exclude=('lic',))
    due = rdate(r, D(2026, 10, 3), D(2027, 1, 25))
    c.received = at(r, due - dt.timedelta(days=r.randint(3, 15)), 'IN')
    st = ds(c)
    p = polno(r, co, 'l')
    prem = amt(r, 8000, 46000, 0.3)
    sa = r.choice([50, 75, 100, 150, 200]) * 100000 * 100
    acct = f'XXXXXXXX{r.randint(1000, 9999)}'
    bank = pick_bank(r, 'IN')
    c.exp['kind'] = 'renewal_due'
    tk = c.word('policy_kind', 'life_term', r.choice(['term plan', 'Term Insurance', 'term life cover', 'iProtect term policy']))
    c.frm = sender(r, co)
    c.subject = r.choice([f'Auto-debit scheduled for your {tk}', 'Upcoming premium debit - please keep sufficient balance',
                          f'Premium of policy {ref_mask(p, r)} will be debited soon'])
    c.body = (f'Dear {person(r)},\n\nThis is to inform you that the renewal premium for your {tk} '
              f'(policy no. {c.ref("policy_last4", p)}) with {c.insurer(co)} will be auto-debited through e-NACH.\n\n'
              f'Premium amount: {c.money("premium_minor", prem, "INR")}\n'
              f'Due date: {c.date("renews_on", due, st)}\n'
              f'Debit from: {bank.short} a/c {acct}\n'
              f'Life cover (Sum Assured): {c.money("sum_insured_minor", sa, "INR", words=True, cur_field=None)}\n\n'
              f'Please keep a balance of at least {money(prem + r.randint(1, 5) * 10000, "INR", r)} in the account to avoid a bounce charge '
              f'of {money(r.choice([350, 500, 590]) * 100, "INR", r)}.\n\n{sign(c, co)}\n{foot(c, co)}')
    c.tag('autodebit', 'account_last4', 'two_amounts', 'lakh_words')


def r_sms_in(c):
    r = c.rng
    line = r.choice(['m', 'h', 'l'])
    co = pick(r, 'IN', line, exclude=('lic',))
    due = rdate(r, D(2026, 10, 2), D(2027, 1, 30))
    c.received = at(r, due - dt.timedelta(days=r.randint(1, 20)), 'IN')
    c.channel = 'sms'
    st = r.choice(['dmy/', 'dmy-', 'd-Mon-Y', 'd-Mon-yy', 'dmy/yy', 'd Mon Y'])
    p = polno(r, co, line)
    prem = amt(r, 1500, 40000, 0.15)
    c.exp['kind'] = 'renewal_due'
    pm = ref_mask(p, r)
    c.frm = sms_from(r, co.sms, c.country)
    lang = r.choice(['', '', 'bengali', 'telugu', 'hindi'])
    pre = {'bengali': BENGALI['due'] + ' ', 'telugu': TELUGU['due'] + ' ', 'hindi': HINDI['due'] + ' '}.get(lang, '')
    kindw = ''
    if line == 'm' and r.random() < 0.7:
        kindw = motor_kind(c) + ' '
    elif line == 'h' and r.random() < 0.7:
        kindw = health_kind(c) + ' '
    v = r.randint(0, 2)
    ps = c.money('premium_minor', prem, 'INR', style=r.choice([0, 2, 5, 9]) if prem % 100 == 0 else None)
    if v == 0:
        c.body = (f'{pre}Your {kindw}policy {c.ref("policy_last4", pm)} expires on {c.date("renews_on", due, st)}. '
                  f'Renew now for {ps} at https://{co.dom}/r/{r.randint(1000, 9999)} - {c.insurer(co)}')
    elif v == 1:
        c.body = (f'{pre}Dear Customer, premium of {ps} for {c.insurer(co)} {kindw}policy no {c.ref("policy_last4", pm)} '
                  f'is due on {c.date("renews_on", due, st)}. Pay via UPI/NetBanking. Ignore if already paid. T&C')
    else:
        c.body = (f'{pre}Reminder: {c.insurer(co)} {kindw}Pol {c.ref("policy_last4", pm)} | Due {c.date("renews_on", due, st)} | '
                  f'Amt {ps} | Renew: {co.dom}/renew')
    if lang:
        c.tag(lang)
    c.subject = ''


def r_motor_ae(c):
    r = c.rng
    co = pick(r, 'AE', 'm')
    due = rdate(r, D(2026, 10, 1), D(2027, 2, 15))
    c.received = at(r, due - dt.timedelta(days=r.choice([7, 14, 21, 30])), 'AE')
    st = ds(c)
    p = polno(r, co, 'm')
    net = r.randint(900, 6200) * 100
    vat = net * 5 // 100
    tot = net + vat
    val = r.randint(30, 260) * 1000 * 100
    car = r.choice(CARS_AE)
    c.exp['kind'] = 'renewal_due'
    kindw = motor_kind(c)
    show_vat = r.random() < 0.5
    rows = [('Policy no.', c.ref('policy_last4', p)), ('Vehicle', f'{car} {r.randint(2016, 2025)}'),
            ('Plate no.', plate(c)), ('Chassis no.', f'JT{r.randint(10**12, 10**13 - 1)}X'),
            ('Insured value', c.money('sum_insured_minor', val, 'AED', cur_field=None)),
            ('Expiry date', c.date('renews_on', due, st)), ('Repair', r.choice(['Agency', 'Non-agency (garage)', 'Premium garage']))]
    if show_vat:
        rows += [('Renewal premium', money(net, 'AED', r)), ('VAT 5%', money(vat, 'AED', r)),
                 ('Total payable', c.money('premium_minor', tot, 'AED'))]
        c.tag('vat_breakdown')
    else:
        rows += [('Renewal premium (incl. VAT)', c.money('premium_minor', tot, 'AED'))]
    c.frm = sender(r, co)
    c.subject = r.choice([f'Your {kindw} policy renewal - {car}', f'Renewal reminder: policy {p}', 'Time to renew your car insurance'])
    c.body = (f'Dear {person(r)},\n\nYour {kindw} policy with {c.insurer(co)} expires soon. Your renewal terms are below.\n\n'
              f'{kv(rows, r.choice(["colon", "pad", "dots"]))}\n\nRenew online or reply to this email. A valid policy is required '
              f'for RTA registration renewal.\n\n{ARABIC["renew"] if r.random() < 0.4 else ""}\n\n{sign(c, co)}\n{foot(c, co)}')
    c.tag('plate', 'chassis')


def r_broker_ae_quotes(c):
    r = c.rng
    line = r.choice(['m', 'h'])
    co = pick(r, 'AE', line)
    others = [x for x in INS.values() if x.country == 'AE' and line in x.lines and x.key != co.key]
    r.shuffle(others)
    br = r.choice(BROKERS_AE)
    due = rdate(r, D(2026, 10, 5), D(2027, 2, 1))
    c.received = at(r, due - dt.timedelta(days=r.randint(10, 35)), 'AE')
    st = ds(c)
    p = polno(r, co, line)
    prem = amt(r, 1100 if line == 'm' else 2500, 5200 if line == 'm' else 16000, 0.4)
    c.exp['kind'] = 'renewal_due'
    kindw = motor_kind(c) if line == 'm' else health_kind(c)
    quotes = [(o.short, money(prem + r.randint(-600, 900) * 100, 'AED', r, style=0)) for o in others[:3]]
    c.frm = f'{br[0]} <renewals@{br[1]}>'
    c.subject = r.choice([f'Your {kindw} renewal: compare {len(quotes) + 1} quotes', 'We found cheaper options for your renewal',
                          f'Renewal due on {fdate(due, st)}'])
    qt = table(['Insurer', 'Annual premium'], [[co.short + ' (current)', '']] + [[a, b] for a, b in quotes], 'plain')
    c.body = (f'Hi {person(r).split()[0]},\n\nYour current {kindw} policy {c.ref("policy_last4", p)} with {c.insurer(co)} '
              f'expires on {c.date("renews_on", due, st)}.\n\nYour renewal premium with {co.short}: '
              f'{c.money("premium_minor", prem, "AED")}\n\nOther quotes we found for you:\n{qt}\n\n'
              f'Prices include VAT. Reply to this mail or chat with your advisor on WhatsApp to switch.\n\n'
              f'{br[0]} is a licensed insurance broker.')
    c.tag('broker', 'other_quotes', 'table')


def r_takaful_ae(c):
    r = c.rng
    co = r.choice([INS[k] for k in ('salama', 'watania', 'takaful_emarat')])
    line = r.choice(['m', 'h']) if 'm' in co.lines else 'h'
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 31))
    c.received = at(r, due - dt.timedelta(days=r.randint(7, 30)), 'AE')
    st = ds(c)
    p = polno(r, co, line)
    contrib = amt(r, 900, 9000, 0.4)
    c.exp['kind'] = 'renewal_due'
    kp = c.word('policy_kind', 'motor' if line == 'm' else 'health',
                r.choice(['motor takaful', 'Motor Takaful']) if line == 'm' else r.choice(['health takaful', 'Medical Takaful']))
    c.frm = sender(r, co)
    c.subject = r.choice([f'Renewal of your {kp} certificate', 'تجديد وثيقة التأمين | Renewal reminder', f'Certificate {p} due for renewal'])
    c.body = (f'{ARABIC["renew"]}\n\nDear Participant,\n\nYour {kp} certificate no. {c.ref("policy_last4", p)} with '
              f'{c.insurer(co)} is due for renewal on {c.date("renews_on", due, st)}.\n\n'
              f'Renewal contribution: {c.money("premium_minor", contrib, "AED")}\n'
              f'Wakala fee is included in the contribution. Any surplus in the participants\' fund is shared as per the Shari\'a board approval.\n\n'
              f'{ARABIC["thanks"]}\n{co.name}')
    c.tag('takaful', 'arabic', 'contribution')


def r_home_ae(c):
    r = c.rng
    co = pick(r, 'AE', 'p')
    due = rdate(r, D(2026, 10, 1), D(2027, 2, 10))
    c.received = at(r, due - dt.timedelta(days=r.randint(5, 30)), 'AE')
    st = ds(c)
    p = polno(r, co, 'p')
    prem = amt(r, 350, 2600, 0.5)
    contents = r.randint(4, 40) * 5000 * 100
    c.exp['kind'] = 'renewal_due'
    kp = c.word('policy_kind', 'home', r.choice(['Home Contents', 'home insurance', 'Home Insurance (Building & Contents)', 'Householder']))
    rows = [('Policy', c.ref('policy_last4', p)), ('Cover', kp),
            ('Property', f'Apartment {r.randint(101, 2405)}, {r.choice(["Marina Heights", "Palm View Residences", "Al Barsha Court"])}'),
            ('Contents sum insured', c.money('sum_insured_minor', contents, 'AED', cur_field=None)),
            ('Personal belongings', money(r.randint(5, 20) * 1000 * 100, 'AED', r)),
            ('Renewal date', c.date('renews_on', due, st)), ('Renewal premium', c.money('premium_minor', prem, 'AED'))]
    c.frm = sender(r, co)
    c.subject = f'{kp} renewal reminder'
    c.body = (f'Dear Policyholder,\n\nYour {c.insurer(co)} home policy is coming up for renewal.\n\n{kv(rows, "dots")}\n\n'
              f'If your belongings have changed, update the sums insured before renewing.\n\n{sign(c, co)}\n{foot(c, co)}')
    c.tag('dotted_leaders', 'two_amounts')


def r_wa_bike(c):
    r = c.rng
    co = r.choice([INS[k] for k in ('acko', 'digit', 'icici_lombard', 'tata_aig', 'zuno')])
    bike = r.random() < 0.6
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 20))
    c.received = at(r, due - dt.timedelta(days=r.randint(2, 12)), 'IN')
    c.channel = 'whatsapp'
    st = r.choice(['d Mon Y', 'd Month Y', 'dmy/', 'Mon d, Y'])
    p = polno(r, co, 'b' if bike else 'm')
    prem = r.randint(900 if bike else 3500, 4200 if bike else 21000) * 100
    c.exp['kind'] = 'renewal_due'
    kp = motor_kind(c, bike)
    veh = r.choice(BIKES_IN if bike else CARS_IN)
    c.frm = f'{co.short} (WhatsApp Business) <+91 {r.randint(70000, 99999)} {r.randint(10000, 99999)}>'
    c.subject = ''
    c.body = (f'*{kp} expiring soon* {"🛵" if bike else "🚗"}\n\nHi {person(r).split()[0]}! Your {c.insurer(co)} policy for '
              f'*{veh}* ({plate(c)}) ends on *{c.date("renews_on", due, st)}*.\n\n'
              f'Policy: {c.ref("policy_last4", p)}\nRenewal price: *{c.money("premium_minor", prem, "INR", style=r.choice([0, 7, 11]))}*\n\n'
              f'Tap *Renew now* below to pay in 30 seconds ⚡\n\n_Reply STOP to opt out_\n\n[ Renew now ]   [ Talk to us ]')
    c.tag('whatsapp', 'emoji')


def r_app_digest(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    line = r.choice(['m', 'h'])
    co = pick(r, country, line)
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 15))
    c.received = at(r, due - dt.timedelta(days=r.randint(1, 10)), country)
    c.channel = 'app_notification'
    st = r.choice(['d Mon Y', 'd Mon', 'dmy/']) if False else r.choice(['d Mon Y', 'dmy/', 'Mon d, Y'])
    p = polno(r, co, line)
    cur = 'INR' if country == 'IN' else 'AED'
    prem = amt(r, 3000 if cur == 'INR' else 800, 30000 if cur == 'INR' else 6000, 0.2)
    c.exp['kind'] = 'renewal_due'
    kp = motor_kind(c) if line == 'm' else health_kind(c)
    app = r.choice(['Policybazaar', co.short, 'InsuranceDekho']) if country == 'IN' else r.choice(['Policybazaar.ae', co.short])
    noise = [f'{app} • {r.randint(1, 9)}h ago\nGet {r.randint(10, 40)}% off on term plans this week only',
             f'{app} • yesterday\nYour KYC is verified ✅',
             f'{app} • {r.randint(2, 6)}d ago\nRate your recent experience ⭐⭐⭐⭐⭐']
    main = (f'{app} • {r.randint(5, 55)}m ago\n{kp} renewal due\n{c.insurer(co)} policy {c.ref("policy_last4", ref_mask(p, r))} expires '
            f'{c.date("renews_on", due, st)}. Renew for {c.money("premium_minor", prem, cur)}')
    items = noise[:2] + [main] + noise[2:]
    r.shuffle(items)
    c.frm = 'Notification digest <digest@notifications.example.invalid>'
    c.subject = f'You have {len(items)} new notifications'
    c.body = 'Notifications\n\n' + '\n\n'.join(items) + '\n\nManage notification settings in the app.'
    c.tag('app_digest', 'noise_items')


def r_offshore_usd(c):
    r = c.rng
    co = r.choice([INS['zurich_int'], INS['fpi'], INS['metlife']])
    via_bank = r.random() < 0.5
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 31))
    c.received = at(r, due - dt.timedelta(days=r.randint(7, 25)), 'AE')
    st = ds(c)
    p = polno(r, co, 's')
    prem = r.choice([250, 300, 500, 750, 1000, 1250, 1500, 2000, 3000]) * 100
    c.exp['kind'] = 'renewal_due'
    kp = c.word('policy_kind', 'life_savings', r.choice(['savings plan', 'Regular Savings Plan', 'education savings plan', 'Vista savings plan']))
    mode = r.choice(['monthly', 'quarterly', 'annual'])
    bank = BANKS[r.choice(['enbd', 'mashreq', 'adcb'])]
    who = f'{bank.short} on behalf of {c.insurer(co)}' if via_bank else c.insurer(co)
    c.frm = sender(r, bank if via_bank else co, 'bancassurance' if via_bank else 'policyservices')
    c.subject = f'Your {mode} contribution is due'
    c.body = (f'Dear {person(r)},\n\nThis is a reminder from {who}.\n\nPolicy number: {c.ref("policy_last4", p)}\nPlan: {kp}\n'
              f'Regular {mode} premium: {c.money("premium_minor", prem, "USD")}\nNext due date: {c.date("renews_on", due, st)}\n'
              f'Current fund value: {money(prem * r.randint(8, 60) + r.randint(1, 99), "USD", r)} (valuation as of {fdate(c_recv_date(c) - dt.timedelta(days=2), st)})\n\n'
              'Missing contributions may reduce your bonus and fund value. Pay by card or set up a standing instruction.\n\n'
              f'{foot(c, co)}')
    if via_bank:
        c.tag('bancassurance')
    c.tag('usd', 'offshore_plan', 'fund_value')


def c_recv_date(c):
    return D.fromisoformat(c.received[:10])


def r_ci(c):
    r = c.rng
    co = pick(r, 'IN', 'c')
    pa = r.random() < 0.4
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 31))
    c.received = at(r, due - dt.timedelta(days=r.randint(5, 30)), 'IN')
    st = ds(c)
    p = polno(r, co, 'c')
    prem = r.randint(900, 9000) * 100
    si = r.choice([5, 10, 15, 20, 25, 50]) * 100000 * 100
    c.exp['kind'] = 'renewal_due'
    kp = c.word('policy_kind', 'health', r.choice(['Personal Accident', 'personal accident cover']) if pa else r.choice(['Critical Illness', 'critical illness plan']))
    c.exp['policy_kind_alt'] = 'other'
    rows = [('Policy number', c.ref('policy_last4', p)), ('Product', kp),
            ('Sum insured', c.money('sum_insured_minor', si, 'INR', words=r.random() < 0.5, cur_field=None)),
            ('Renewal due on', c.date('renews_on', due, st)), ('Premium payable', c.money('premium_minor', prem, 'INR'))]
    c.frm = sender(r, co)
    c.subject = f'{kp} | renewal premium due'
    c.body = (f'Dear Customer,\n\n{kv(rows, r.choice(["dots", "pad", "pipe"]))}\n\nYour {c.insurer(co)} {kp} policy pays a lump sum '
              f'on diagnosis{" of a listed illness" if not pa else " of accidental death or disability"}. Renew on time to stay covered.\n\n{foot(c, co)}')
    c.tag('ci_pa')


def r_pdf_notice(c):
    r = c.rng
    line = r.choice(['m', 'h'])
    co = pick(r, 'IN', line, exclude=('acko', 'digit'))
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 31))
    c.received = at(r, due - dt.timedelta(days=r.randint(10, 40)), 'IN')
    c.channel = 'pdf_text'
    st = r.choice(['dmy/', 'd-Mon-Y', 'dmy.'])
    p = polno(r, co, line)
    net = r.randint(3000, 40000) * 100
    gst = round(net * 0.18)
    tot = net + gst
    c.exp['kind'] = 'renewal_due'
    kp = motor_kind(c) if line == 'm' else health_kind(c)
    frm_d = add_year(due, -1) + dt.timedelta(days=1)
    c.frm = sender(r, co)
    c.subject = f'Renewal Notice - {p}'
    c.body = (f'Please find attached the renewal notice for your policy.\n\n--- Attachment: RenewalNotice_{p.replace("/", "_")}.pdf (text) ---\n\n'
              f'{co.name.upper()}\nRENEWAL NOTICE\n\nPolicy No\n{c.ref("policy_last4", p)}\nProduct\n{kp}\n'
              f'Period of Insurance\n{fdate(frm_d, st)} to {c.date("renews_on", due, st)}\n'
              f'Insured\n{person(r)}\n\nPremium Details\nNet Premium\n{money(net, "INR", r, style="{i}.{d}")}\n'
              f'GST @18%\n{money(gst, "INR", r, style="{i}.{d}")}\nTotal Renewal Premium\n{c.money("premium_minor", tot, "INR", style=r.choice(["Rs. {i}.{d}", "₹{i}.{d}"]))}\n\n'
              f'Page 1 of 2\n\nIMPORTANT: renewal is subject to receipt of premium on or before the due date. {c.insurer(co)} reserves the right to revise terms.\n'
              f'Page 2 of 2\n{foot(c, co)}')
    c.tag('pdf_text', 'gst_split', 'stacked', 'period_range')


def r_group_health(c):
    r = c.rng
    co = pick(r, r.choice(['IN', 'AE']), 'h')
    c.country = co.country
    due = rdate(r, D(2026, 12, 1), D(2027, 3, 1)).replace(day=1)
    c.received = at(r, due - dt.timedelta(days=r.randint(10, 30)), co.country)
    st = ds(c)
    p = polno(r, co, 'h')
    tpa = r.choice(TPAS_IN if co.country == 'IN' else TPAS_AE)
    emp = r.choice(['Acme Logistics Pvt Ltd', 'Northwind Analytics', 'Bluepeak Technologies', 'Orchid Hospitality LLC'])
    c.exp['kind'] = 'renewal_due'
    kp = c.word('policy_kind', 'health', r.choice(['group mediclaim', 'Group Health Insurance', 'group medical cover']))
    c.frm = f'HR Benefits <benefits@{emp.split()[0].lower()}.example.invalid>'
    c.subject = f'{kp} renewal from {fdate(due, st)} - action needed'
    c.body = (f'Hi all,\n\nOur {kp} with {c.insurer(co)} (master policy {c.ref("policy_last4", p)}, administered by {tpa[0]}) renews on '
              f'{c.date("renews_on", due, st)}.\n\nPlease review your dependants in the benefits portal by {fdate(due - dt.timedelta(days=7), st)}. '
              'Parents can be added under the voluntary top up at your own cost; the base cover is paid by the company.\n\nThanks,\nPeople Team')
    c.tag('group', 'employer', 'tpa', 'two_dates')


# ---------------------------------------------------------------- paid


def p_receipt_in(c):
    r = c.rng
    line = r.choice(['m', 'h', 'h'])
    co = pick(r, 'IN', line)
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 26))
    c.received = at(r, paid + dt.timedelta(days=r.choice([0, 0, 1])), 'IN')
    st = ds(c)
    p = polno(r, co, line)
    prem = amt(r, 2500, 60000, 0.3)
    nxt = add_year(paid)
    c.exp['kind'] = 'premium_paid'
    kp = motor_kind(c) if line == 'm' else health_kind(c)
    txn = f'{r.choice(["TXN", "PAY", "RZP"])}{r.randint(10**11, 10**12 - 1)}'
    c.frm = sender(r, co, 'payments')
    c.subject = r.choice(['Payment received - thank you', f'Premium receipt for policy {p}', f'We have received your payment of {money(prem, "INR", r, style=0)}'])
    shown_next = r.random() < 0.6
    c.body = (f'Dear {person(r)},\n\nWe have received your payment of {c.money("premium_minor", prem, "INR")} on {c.date("paid_on", paid, st)} '
              f'towards your {kp} policy {c.ref("policy_last4", p)} with {c.insurer(co)}.\n\nTransaction ID: {txn}\nPayment mode: '
              f'{r.choice(["UPI", "Credit Card", "Net Banking", "Debit Card"])}\n'
              + (f'Your policy is now active till {c.date("renews_on", nxt - dt.timedelta(days=1), st)}.\n' if shown_next else '')
              + f'\nYour receipt is attached. The policy document will be e-mailed separately.\n\n{sign(c, co)}\n{foot(c, co)}')
    c.tag('txn_id')


def p_pdf_gst(c):
    r = c.rng
    line = r.choice(['m', 'h', 'p'])
    co = pick(r, 'IN', line, exclude=('acko', 'digit'))
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 26))
    c.received = at(r, paid + dt.timedelta(days=r.choice([0, 1, 2])), 'IN')
    c.channel = 'pdf_text'
    st = r.choice(['dmy/', 'dmy.', 'd-Mon-Y'])
    p = polno(r, co, line)
    net = r.randint(2000, 38000) * 100 + r.choice([0, 0, 50])
    cg = round(net * 0.09)
    tot = net + 2 * cg
    start = paid + dt.timedelta(days=r.randint(0, 5))
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'premium_paid'
    if line == 'm':
        kp = motor_kind(c)
    elif line == 'h':
        kp = health_kind(c)
    else:
        kp = c.word('policy_kind', 'home', r.choice(['Home Insurance', 'Bharat Griha Raksha', 'Home Shield']))
        if kp == 'Bharat Griha Raksha':
            c.exp.pop('policy_kind')
            c.ev.pop('policy_kind')
    c.frm = sender(r, co, 'receipts')
    c.subject = 'Premium receipt and tax invoice'
    rec = f'R{r.randint(10**9, 10**10 - 1)}'
    cols = r.random() < 0.5
    hdr = f'{co.name}\nPREMIUM RECEIPT CUM TAX INVOICE\nGSTIN: 27AAACX{r.randint(1000, 9999)}X1Z{r.randint(1, 9)}\n'
    if cols:
        body = (f'Receipt No: {rec}          Receipt Date: {c.date("paid_on", paid, st)}\n'
                f'Policy No: {c.ref("policy_last4", p)}          Product: {kp}\n'
                f'Period: {c.date("start_on", start, st)} to {c.date("renews_on", end, st)}\n\n'
                f'Description                     Amount (Rs.)\nBasic Premium                   {money(net, "INR", r, style="{i}.{d}")}\n'
                f'CGST @ 9%                       {money(cg, "INR", r, style="{i}.{d}")}\nSGST @ 9%                       {money(cg, "INR", r, style="{i}.{d}")}\n'
                f'Total Premium                   {money(tot, "INR", r, style="{i}.{d}")}\n')
        c.exp['premium_minor'] = tot
        c.ev['premium_minor'] = money(tot, 'INR', r, style='{i}.{d}')
        c.exp['currency'] = 'INR'
        c.ev['currency'] = 'Rs.'
        c.tag('columns')
    else:
        body = (f'Receipt No\n{rec}\nDate of Receipt\n{c.date("paid_on", paid, st)}\nPolicy Number\n{c.ref("policy_last4", p)}\n'
                f'Cover\n{kp}\nPeriod of Insurance\nFrom {c.date("start_on", start, st)} To {c.date("renews_on", end, st)}\n'
                f'Net Premium\n{money(net, "INR", r, style="₹{i}.{d}")}\nIGST 18%\n{money(2 * cg, "INR", r, style="₹{i}.{d}")}\n'
                f'Gross Premium Received\n{c.money("premium_minor", tot, "INR", style="₹{i}.{d}")}\n')
        c.tag('stacked')
    c.body = (f'Dear Customer, your premium receipt is attached.\n\n[PDF text]\n{hdr}\n{body}\nReceived with thanks from {person(r).upper()} by '
              f'{r.choice(["NEFT", "UPI", "Cheque No. " + str(r.randint(100000, 999999))])}.\n{c.insurer(co, co.name)} | {foot(c, co)}')
    c.tag('pdf_text', 'gst_split', 'receipt_no')


def p_lic_sms(c):
    r = c.rng
    co = INS['lic']
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid, 'IN')
    c.channel = 'sms'
    p = polno(r, co)
    prem = amt(r, 2500, 45000, 0.6)
    nxt = add_months(paid, r.choice([3, 6, 12]))
    c.exp['kind'] = 'premium_paid'
    ps = f'Rs.{prem // 100}.{prem % 100:02d}' if r.random() < 0.5 else f'Rs {group_in(prem // 100)}.{prem % 100:02d}'
    c.exp['premium_minor'] = prem
    c.exp['currency'] = 'INR'
    c.ev['premium_minor'] = c.ev['currency'] = ps
    c.frm = sms_from(r, 'LICIND', c.country)
    if r.random() < 0.5:
        c.body = (f'Received {ps} against Policy No {c.ref("policy_last4", p)} for due {paid.month:02d}/{paid.year} on '
                  f'{c.date("paid_on", paid, "dmy/")}. Next due {nxt.month:02d}/{nxt.year}. Thank you - {c.insurer(co, "LIC")}')
        c.tag('month_year_due')
    else:
        c.body = (f'{HINDI["paid"]} Dear Customer, premium {ps} credited to policy {c.ref("policy_last4", p)} on '
                  f'{c.date("paid_on", paid, "dmy-")}. Next premium due on {c.date("renews_on", nxt, "dmy-")}. -{c.insurer(co, "LIC")} of India')
        c.tag('hindi')
    c.subject = ''


def p_bank_debit_sms(c):
    r = c.rng
    co = pick(r, 'IN', 'l', exclude=('lic',))
    bank = pick_bank(r, 'IN')
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid, 'IN')
    c.channel = 'sms'
    prem = amt(r, 1500, 40000, 0.3)
    c.exp['kind'] = 'premium_paid'
    acct = f'XX{r.randint(1000, 9999)}'
    st = r.choice(['dmy-', 'd-Mon-yy', 'dmy/yy'])
    pol = polno(r, co, 'l')
    bal = money(r.randint(5000, 400000) * 100 + r.randint(0, 99), 'INR', r, style='Rs.{i}.{d}')
    c.frm = sms_from(r, bank.sms, c.country)
    v = r.randint(0, 1)
    ps = c.money('premium_minor', prem, 'INR', style=r.choice(['Rs.{r}.{d}', 'INR {r}.{d}', 'Rs {i}.{d}']))
    if v == 0:
        c.body = (f'{ps} debited from A/c {acct} on {c.date("paid_on", paid, st)} towards {c.insurer(co, co.short.upper())} premium '
                  f'(NACH) Pol {c.ref("policy_last4", pol)}. Avl Bal {bal}. Not you? Call 1800{r.randint(1000000, 9999999)} -{bank.short}')
    else:
        c.body = (f'Dear Customer, your A/c {acct} is debited with {ps} on {c.date("paid_on", paid, st)} for {c.insurer(co)} '
                  f'renewal premium, policy {c.ref("policy_last4", ref_mask(pol, r))}. Bal: {bal} - {bank.short}')
    c.subject = ''
    c.tag('bank_alert', 'balance_amount', 'account_last4')


def p_ae_card(c):
    r = c.rng
    line = r.choice(['m', 'h', 'p', 't'])
    co = pick(r, 'AE', line)
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid, 'AE')
    st = ds(c)
    p = polno(r, co, line)
    prem = amt(r, 180 if line == 't' else 400, 900 if line == 't' else 7500, 0.5)
    c.exp['kind'] = 'premium_paid'
    if line == 'm':
        kp = motor_kind(c)
    elif line == 'h':
        kp = health_kind(c)
    elif line == 'p':
        kp = c.word('policy_kind', 'home', 'home insurance')
    else:
        kp = c.word('policy_kind', 'travel', r.choice(['travel insurance', 'Annual Travel']))
    card = f'**** **** **** {r.randint(1000, 9999)}'
    c.frm = sender(r, co, 'epayments')
    c.subject = r.choice(['Payment successful', f'Receipt for your {kp} payment', 'Thank you for your payment'])
    rows = [('Amount paid', c.money('premium_minor', prem, 'AED')), ('Paid on', c.date('paid_on', paid, st)),
            ('Policy', c.ref('policy_last4', p)), ('Product', kp), ('Card', card), ('Auth code', str(r.randint(100000, 999999))),
            ('Reference', f'EP{r.randint(10**8, 10**9 - 1)}')]
    c.body = (f'Thank you, {person(r).split()[0]}.\n\nYour online payment to {c.insurer(co)} was successful.\n\n'
              f'{kv(rows, r.choice(["colon", "pad", "tab"]))}\n\n{ARABIC["paid"] if r.random() < 0.4 else ""}\n\n{foot(c, co)}')
    c.tag('card_last4', 'auth_code')


def p_takaful_instalment(c):
    r = c.rng
    co = r.choice([INS[k] for k in ('salama', 'takaful_emarat', 'watania', 'daman', 'sukoon')])
    paid = rdate(r, D(2026, 9, 25), D(2026, 12, 27))
    c.received = at(r, paid, 'AE')
    st = ds(c)
    p = polno(r, co, 'h')
    inst = amt(r, 120, 1500, 0.6)
    nxt = add_months(paid, 1)
    c.exp['kind'] = 'premium_paid'
    kp = health_kind(c) if r.random() < 0.6 else ''
    word = 'contribution' if 'akaful' in co.name or co.key == 'salama' else 'premium'
    n = r.randint(2, 11)
    c.frm = sender(r, co)
    c.subject = f'Instalment {n} of 12 received'
    c.body = (f'Dear Member,\n\nWe confirm receipt of your monthly {word} instalment {n}/12 of {c.money("premium_minor", inst, "AED")} '
              f'on {c.date("paid_on", paid, st)} for {kp + " " if kp else ""}policy {c.ref("policy_last4", p)}.\n'
              f'Next instalment due: {c.date("renews_on", nxt, st)}\nOutstanding balance: {money(inst * (12 - n), "AED", r)}\n\n'
              f'{c.insurer(co)}\n{foot(c, co)}')
    c.tag('instalment', 'monthly', 'balance_amount', 'next_due')


def p_life_receipt_table(c):
    r = c.rng
    co = pick(r, 'IN', r.choice(['s', 'u', 'l']), exclude=('lic',))
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid + dt.timedelta(days=r.choice([0, 1])), 'IN')
    st = ds(c)
    p = polno(r, co, 's')
    prem = amt(r, 6000, 150000, 0.4)
    mode = r.choice([('Annual', 12), ('Half-Yearly', 6), ('Quarterly', 3), ('Monthly', 1)])
    nxt = add_months(paid, mode[1])
    c.exp['kind'] = 'premium_paid'
    if r.random() < 0.6:
        kp = c.word('policy_kind', 'life_savings', r.choice(['ULIP', 'Unit Linked', 'Endowment', 'savings plan', 'Guaranteed Savings']))
    else:
        kp = 'Life'
    rows = [['Policy No.', 'Plan', 'Premium Due Date', 'Amount Received', 'Mode', 'Next Due Date'],
            [c.ref('policy_last4', p), f'{co.short} {kp} Plan', fdate(paid, st), c.money('premium_minor', prem, 'INR'), mode[0],
             c.date('renews_on', nxt, st)]]
    tstyle = r.choice(['pipe', 'tab', 'plain'])
    c.frm = sender(r, co, 'service')
    c.subject = 'Renewal Premium Receipt'
    c.body = (f'Dear {person(r)},\n\nThank you for paying your renewal premium. {c.insurer(co)} acknowledges the receipt below.\n\n'
              f'{table(rows[0], rows[1:], tstyle)}\n\nPremium paid is eligible for deduction under Section 80C, subject to conditions.\n\n{foot(c, co)}')
    c.tag('table', tstyle)


def p_broker_in(c):
    r = c.rng
    line = r.choice(['m', 'h', 't'])
    co = pick(r, 'IN', line)
    br = r.choice(BROKERS_IN)
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid, 'IN')
    st = ds(c)
    prem = amt(r, 1500, 45000, 0.1)
    c.exp['kind'] = 'premium_paid'
    c.exp['kind_alt'] = 'policy_issued'
    if line == 'm':
        kp = motor_kind(c)
    elif line == 'h':
        kp = health_kind(c)
    else:
        kp = c.word('policy_kind', 'travel', r.choice(['Travel Insurance', 'international travel insurance']))
    app = f'{r.choice(["PB", "ID", "TM"])}{r.randint(10**7, 10**8 - 1)}'
    c.frm = f'{br[0]} <no-reply@{br[1]}>'
    c.subject = r.choice([f'Payment successful for your {kp}', 'Payment confirmation', f'Booking ID {app}: payment received'])
    c.body = (f'Hi {person(r).split()[0]},\n\nWe have received {c.money("premium_minor", prem, "INR")} for your {kp} from '
              f'{c.insurer(co)} on {c.date("paid_on", paid, st)}.\n\nApplication / Booking ID: {app}\n'
              f'Your policy is being issued by the insurer and will reach you within 30 minutes. In rare cases it can take up to 24 hours.\n\n'
              f'{br[0]} Insurance Brokers Pvt. Ltd. | IRDAI Broking Licence No. {r.randint(100, 999)}')
    c.tag('broker', 'no_policy_number')


def p_wa(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    line = r.choice(['m', 'h'])
    co = pick(r, country, line)
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid, country)
    c.channel = 'whatsapp'
    cur = 'INR' if country == 'IN' else 'AED'
    prem = amt(r, 2000 if cur == 'INR' else 500, 30000 if cur == 'INR' else 5000, 0.2)
    st = r.choice(['d Mon Y', 'dmy/', 'Mon d, Y'])
    p = polno(r, co, line)
    c.exp['kind'] = 'premium_paid'
    kp = motor_kind(c) if line == 'm' else health_kind(c)
    c.frm = f'{co.short} ✓ <WhatsApp Business>'
    c.subject = ''
    c.body = (f'✅ *Payment received*\n\nThanks {person(r).split()[0]}! We got *{c.money("premium_minor", prem, cur)}* for your '
              f'{kp} policy *{c.ref("policy_last4", p)}*.\n\n📅 Paid on: {c.date("paid_on", paid, st)}\n🧾 Receipt: '
              f'https://{co.dom}/r/{r.randint(10**6, 10**7)}\n\n— {c.insurer(co)}')
    c.tag('whatsapp', 'emoji')


def p_offshore(c):
    r = c.rng
    co = r.choice([INS['zurich_int'], INS['fpi'], INS['metlife']])
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid + dt.timedelta(days=r.randint(0, 3)), 'AE')
    st = ds(c)
    p = polno(r, co, 's')
    prem = r.choice([200, 400, 500, 800, 1000, 1500, 2500]) * 100
    c.exp['kind'] = 'premium_paid'
    kp = c.word('policy_kind', 'life_savings', r.choice(['savings plan', 'Savings Plan', 'investment-linked savings plan']))
    c.frm = sender(r, co, 'policyservicing')
    c.subject = 'Contribution received'
    allocation = r.choice([95, 100, 101.5, 102])
    c.body = (f'Dear Policyholder,\n\nWe are pleased to confirm that your contribution of {c.money("premium_minor", prem, "USD")} was received on '
              f'{c.date("paid_on", paid, st)} and applied to policy {c.ref("policy_last4", p)} ({kp}).\n\n'
              f'Allocation rate: {allocation}%\nUnits allocated: {r.randint(100, 9000)}.{r.randint(1000, 9999)}\n'
              f'Unit price: USD {r.randint(1, 30)}.{r.randint(1000, 9999)}\n\nKind regards,\n{c.insurer(co, co.name)}\n{foot(c, co)}')
    c.tag('usd', 'offshore_plan', 'units')


def p_gateway(c):
    r = c.rng
    co = pick(r, 'IN', r.choice(['h', 'l', 'm']))
    paid = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, paid, 'IN')
    st = r.choice(['d Mon Y', 'Mon d, Y', 'dmy/'])
    prem = amt(r, 1500, 60000, 0.4)
    gw = r.choice([('Razorpay', 'razorpay.com'), ('PayU', 'payu.in'), ('Paytm Payment Gateway', 'paytm.com'), ('BillDesk', 'billdesk.com')])
    c.exp['kind'] = 'premium_paid'
    c.frm = f'{gw[0]} <no-reply@{gw[1]}>'
    c.subject = f'Payment successful to {co.name}'
    pid = f'pay_{"".join(r.choice("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz0123456789") for _ in range(14))}'
    c.body = (f'Payment Successful\n\n{c.money("premium_minor", prem, "INR")}\nPaid to {c.insurer(co, co.name)}\n\n'
              f'Payment ID: {pid}\nPaid on: {c.date("paid_on", paid, st)}, {r.randint(1, 12)}:{r.randint(10, 59)} {r.choice(["AM", "PM"])}\n'
              f'Method: {r.choice(["UPI", "Card ending " + str(r.randint(1000, 9999)), "Netbanking"])}\nDescription: Insurance premium\n\n'
              f'For any query about this payment, contact the merchant. {gw[0]} only processes the payment.')
    c.tag('gateway', 'no_policy_number')


def p_pm_scheme(c):
    r = c.rng
    bank = pick_bank(r, 'IN')
    pmj = r.random() < 0.5
    co = INS[r.choice(['lic', 'sbi_life', 'hdfc_life'])] if pmj else INS[r.choice(['new_india', 'sbi_gen', 'national', 'oriental'])]
    paid = D(2026, r.choice([9, 10, 11, 12]), r.randint(1, 25))
    c.received = at(r, paid, 'IN')
    c.channel = 'sms'
    prem = 43600 if pmj else 2000
    acct = f'XXXX{r.randint(1000, 9999)}'
    c.exp['kind'] = 'premium_paid'
    c.frm = sms_from(r, bank.sms, c.country)
    scheme = 'PMJJBY' if pmj else 'PMSBY'
    c.body = (f'Rs {prem // 100}.00 debited from a/c {acct} on {c.date("paid_on", paid, "dmy-")} towards {scheme} enrolment, '
              f'insurer {c.insurer(co, co.name)}. Cover valid till 31-05-2027. -{bank.short}')
    c.exp['premium_minor'] = prem
    c.exp['currency'] = 'INR'
    c.ev['premium_minor'] = c.ev['currency'] = f'Rs {prem // 100}.00'
    c.subject = ''
    c.tag('government', 'bank_alert', 'scheme')


# ---------------------------------------------------------------- issued


def i_health_welcome(c):
    r = c.rng
    co = pick(r, 'IN', 'h', exclude=('acko', 'digit'))
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start - dt.timedelta(days=r.randint(0, 3)), 'IN')
    st = ds(c)
    p = polno(r, co, 'h')
    prem = amt(r, 8000, 70000, 0.3)
    si = r.choice([5, 10, 15, 25, 50, 100]) * 100000 * 100
    years = r.choice([1, 1, 1, 2, 3])
    end = add_year(start, years) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    show_prem = r.random() < 0.7
    if show_prem:
        c.exp['kind_alt'] = 'premium_paid'
    kp = health_kind(c)
    members = []
    for rel in ['Self', 'Spouse', 'Son', 'Daughter', 'Father'][:r.randint(1, 4)]:
        dob = D(r.randint(1955, 2020), r.randint(1, 12), r.randint(1, 28))
        members.append([person(r), rel, fdate(dob, st), f'{r.randint(10**7, 10**8 - 1)}'])
    c.frm = sender(r, co, 'welcome')
    c.subject = r.choice([f'Welcome to {co.short}! Your policy {p} is issued', 'Your policy documents are here', f'Policy issued: {kp}'])
    c.body = (f'Dear {members[0][0]},\n\nWelcome to the {c.insurer(co)} family! Your {kp} policy has been issued.\n\n'
              f'Policy number : {c.ref("policy_last4", p)}\nPolicy period : {c.date("start_on", start, st)} to {c.date("renews_on", end, st)}\n'
              f'Sum insured   : {c.money("sum_insured_minor", si, "INR", words=r.random() < 0.5, cur_field=None)}\n'
              + (f'Premium paid  : {c.money("premium_minor", prem, "INR")}\n' if show_prem else '')
              + f'\nInsured members:\n{table(["Name", "Relation", "Date of birth", "Member ID"], members, "plain")}\n\n'
              f'Your health card and policy wordings are attached. Free look period: 30 days from receipt of the policy document.\n\n{sign(c, co)}\n{foot(c, co)}')
    c.tag('welcome_kit', 'dob_dates', 'member_ids')


def i_motor_aggregator(c):
    r = c.rng
    bike = r.random() < 0.3
    co = pick(r, 'IN', 'm')
    br = r.choice(BROKERS_IN + [(co.short, co.dom, co.sms)])
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start - dt.timedelta(days=r.randint(0, 2)), 'IN')
    st = ds(c)
    p = polno(r, co, 'm')
    prem = amt(r, 1100 if bike else 3500, 4500 if bike else 30000, 0.15)
    idv = r.randint(25, 130) * 1000 * 100 if bike else r.randint(3, 16) * 50000 * 100
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    c.exp['kind_alt'] = 'premium_paid'
    kp = motor_kind(c, bike)
    c.frm = f'{br[0]} <policy@{br[1]}>'
    c.subject = f'Your {kp} policy is ready 🎉'
    rows = [('Insurer', c.insurer(co, co.name)), ('Policy number', c.ref('policy_last4', p)),
            ('Vehicle', f'{r.choice(BIKES_IN if bike else CARS_IN)} | {plate(c)}'),
            ('Cover', r.choice(['Comprehensive', 'Own Damage + Third Party', 'Comprehensive with Zero Dep'])),
            ('IDV', c.money('sum_insured_minor', idv, 'INR', cur_field=None)),
            ('Start date', c.date('start_on', start, st)), ('End date', c.date('renews_on', end, st)),
            ('Premium paid', c.money('premium_minor', prem, 'INR'))]
    c.body = (f'Congratulations {person(r).split()[0]}! Your {kp} is now active.\n\n{kv(rows, r.choice(["colon", "pad", "bullet", "arrow"]))}\n\n'
              'Download the policy PDF from your account. Keep a copy in your vehicle (DigiLocker / mParivahan copies are valid).')
    c.tag('aggregator')


def i_term(c):
    r = c.rng
    co = pick(r, 'IN', 'l', exclude=('lic',))
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start + dt.timedelta(days=r.randint(0, 4)), 'IN')
    st = ds(c)
    p = polno(r, co, 'l')
    prem = amt(r, 7000, 52000, 0.4)
    sa = r.choice([50, 75, 100, 150, 200, 250]) * 100000 * 100
    nxt = add_year(start)
    c.exp['kind'] = 'policy_issued'
    kp = c.word('policy_kind', 'life_term', r.choice(['Term Insurance', 'term plan', 'Term Life', 'iTerm Secure term policy']))
    nominee = person(r)
    fl = start + dt.timedelta(days=30)
    c.frm = sender(r, co, 'newbusiness')
    c.subject = f'Your {kp} policy {p} has been issued'
    c.body = (f'Dear {person(r)},\n\nCongratulations! Your {kp} with {c.insurer(co)} is issued.\n\n'
              f'Policy number: {c.ref("policy_last4", p)}\nRisk commencement date: {c.date("start_on", start, st)}\n'
              f'Sum assured: {c.money("sum_insured_minor", sa, "INR", words=r.random() < 0.7, cur_field=None)}\n'
              f'Annual premium: {c.money("premium_minor", prem, "INR")}\nNext premium due: {c.date("renews_on", nxt, st)}\n'
              f'Policy term: {r.choice([20, 25, 30, 35, 40])} years\nNominee: {nominee} ({r.choice(["Spouse", "Mother", "Father"])})\n\n'
              f'Free look: if you disagree with the terms, return the policy by {fdate(fl, st)} for a refund of premium less charges.\n\n{foot(c, co)}')
    c.tag('free_look', 'nominee', 'lakh_words')


def i_ae_motor_pdf(c):
    r = c.rng
    co = pick(r, 'AE', 'm')
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start, 'AE')
    c.channel = 'pdf_text'
    st = r.choice(['dmy/', 'd-MON-Y', 'd-Mon-Y'])
    p = polno(r, co, 'm')
    net = r.randint(900, 6000) * 100
    vat = net // 20
    tot = net + vat
    val = r.randint(25, 300) * 1000 * 100
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    kp = motor_kind(c)
    c.frm = sender(r, co, 'motor')
    c.subject = f'Policy Schedule - {p}'
    eid = f'784-{r.randint(1970, 2004)}-{r.randint(1000000, 9999999)}-{r.randint(1, 9)}'
    c.body = (f'Dear Customer,\nPlease find your policy schedule attached.\n\n==== POLICY SCHEDULE (extracted) ====\n{co.name.upper()}\n'
              f'{kp.upper()}  SCHEDULE\n\nPolicy No.        {c.ref("policy_last4", p)}          Issue Date   {fdate(start - dt.timedelta(days=1), st)}\n'
              f'Insured           {person(r).upper()}          Emirates ID  {eid}\n'
              f'Period of Insurance   From: {c.date("start_on", start, st)}   To: {c.date("renews_on", end, st)}  (both days inclusive)\n'
              f'Make/Model        {r.choice(CARS_AE).upper()}   Year {r.randint(2015, 2026)}   Plate {plate(c)}\n'
              f'Sum Insured (AED) {money(val, "AED", r, style="{w}.{d}")}\n'
              f'Premium (AED)     {money(net, "AED", r, style="{w}.{d}")}\nVAT 5% (AED)      {money(vat, "AED", r, style="{w}.{d}")}\n'
              f'Total (AED)       {money(tot, "AED", r, style="{w}.{d}")}\n\nExcess: AED {r.choice([250, 350, 500])} per claim.\n'
              f'Signed for and on behalf of {c.insurer(co, co.name)}\n{foot(c, co)}')
    c.exp['premium_minor'] = tot
    c.ev['premium_minor'] = money(tot, 'AED', r, style='{w}.{d}')
    c.exp['currency'] = 'AED'
    c.ev['currency'] = 'Total (AED)'
    c.exp['sum_insured_minor'] = val
    c.ev['sum_insured_minor'] = money(val, 'AED', r, style='{w}.{d}')
    c.tag('pdf_text', 'columns', 'vat_breakdown', 'emirates_id', 'issue_date')


def i_ae_health_visa(c):
    r = c.rng
    co = pick(r, 'AE', 'h')
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start, 'AE')
    st = ds(c)
    p = polno(r, co, 'h')
    prem = amt(r, 650, 14000, 0.5)
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    kp = health_kind(c)
    card = f'{r.randint(10**9, 10**10 - 1)}{r.randint(10, 99)}'
    tpa = r.choice(TPAS_AE)
    c.frm = sender(r, co, 'healthcare')
    c.subject = r.choice(['Your health insurance card is ready', f'{kp} - policy issuance', 'Medical insurance for residence visa issued'])
    show_p = r.random() < 0.6
    c.body = (f'Dear {person(r)},\n\nYour {kp} has been issued by {c.insurer(co)} and uploaded for your residence visa.\n\n'
              f'Policy number: {c.ref("policy_last4", p)}\nMember card no.: {card}\nNetwork: {r.choice(["RN3", "GN+", "Silver", "Basic (DHA EBP)"])}\n'
              f'Cover from {c.date("start_on", start, st)} until {c.date("renews_on", end, st)}\n'
              + (f'Annual premium: {c.money("premium_minor", prem, "AED")}\n' if show_p else '')
              + f'Claims administrator: {tpa[0]}\n\n{ARABIC["issued"] if r.random() < 0.5 else ""}\n\n{foot(c, co)}')
    c.tag('member_card', 'tpa', 'visa')


def i_travel(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    co = pick(r, country, 't')
    start = rdate(r, D(2026, 10, 1), D(2027, 1, 20))
    c.received = at(r, start - dt.timedelta(days=r.randint(1, 20)), country)
    st = ds(c)
    p = polno(r, co, 't')
    cur = 'INR' if country == 'IN' else 'AED'
    prem = amt(r, 600 if cur == 'INR' else 60, 8000 if cur == 'INR' else 900, 0.4)
    si = r.choice([50000, 100000, 250000, 500000]) * 100
    days = r.randint(4, 30)
    end = start + dt.timedelta(days=days - 1)
    c.exp['kind'] = 'policy_issued'
    kp = c.word('policy_kind', 'travel', r.choice(['Travel Insurance', 'Overseas Travel', 'Schengen travel insurance', 'Single Trip Travel']))
    dest = r.choice(['Schengen', 'Thailand', 'USA', 'United Kingdom', 'Japan', 'Worldwide excl. USA/Canada'])
    c.frm = sender(r, co, 'travel')
    c.subject = f'{kp} policy certificate - {dest}'
    c.body = (f'Dear Traveller,\n\nThank you for buying {kp} from {c.insurer(co)}.\n\nCertificate / Policy No: {c.ref("policy_last4", p)}\n'
              f'Destination: {dest}\nTrip start: {c.date("start_on", start, st)}\nTrip end: {c.date("renews_on", end, st)}\n'
              f'Medical cover: {c.money("sum_insured_minor", si, "USD", cur_field=None)}\nPremium: {c.money("premium_minor", prem, cur)}\n'
              f'Passport no.: {r.choice("JKLMNPRSTUVWZ")}{r.randint(1000000, 9999999)}\n\nIn an emergency call our 24x7 assistance partner on +{r.randint(1, 99)} {r.randint(100, 999)} {r.randint(100000, 999999)}.\n\n{foot(c, co)}')
    c.tag('usd_cover_other_currency', 'passport', 'trip_dates')


def i_home_ae(c):
    r = c.rng
    co = pick(r, 'AE', 'p')
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start, 'AE')
    st = ds(c)
    p = polno(r, co, 'p')
    prem = amt(r, 300, 3000, 0.5)
    build = r.randint(5, 40) * 100000 * 100
    cont = r.randint(5, 30) * 10000 * 100
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    c.exp['kind_alt'] = 'premium_paid'
    kp = c.word('policy_kind', 'home', r.choice(['Home Insurance', 'home insurance', 'Home Building and Contents']))
    t = table(['Section', 'Sum insured'], [['Building', money(build, 'AED', r, style=0)],
                                          ['Contents', c.money('sum_insured_minor', cont, 'AED', style=0, cur_field=None)],
                                          ['Personal possessions', money(r.randint(1, 5) * 5000 * 100, 'AED', r, style=0)]], r.choice(['plain', 'pipe']))
    c.frm = sender(r, co)
    c.subject = f'Your {kp} policy {p}'
    c.body = (f'Hello {person(r).split()[0]},\n\nThanks for insuring your home with {c.insurer(co)}. You paid '
              f'{c.money("premium_minor", prem, "AED")} and your cover runs from {c.date("start_on", start, st)} to {c.date("renews_on", end, st)}.\n\n'
              f'Policy number {c.ref("policy_last4", p)}\n\n{t}\n\n{foot(c, co)}')
    c.tag('table', 'three_amounts')
    # contents sum is the labelled sum insured only when building is absent; here both print: drop the label
    c.exp.pop('sum_insured_minor')
    c.ev.pop('sum_insured_minor')


def i_pa_bank(c):
    r = c.rng
    bank = pick_bank(r, 'IN')
    co = INS[r.choice(['new_india', 'sbi_gen', 'hdfc_ergo', 'tata_aig'])]
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start, 'IN')
    st = ds(c)
    p = polno(r, co, 'c')
    prem = r.choice([499, 750, 999, 1250, 2000, 2400]) * 100
    si = r.choice([5, 10, 20, 25, 50]) * 100000 * 100
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    c.exp['kind_alt'] = 'premium_paid'
    kp = c.word('policy_kind', 'health', r.choice(['Personal Accident', 'Group Personal Accident', 'personal accident insurance']))
    c.exp['policy_kind_alt'] = 'other'
    c.frm = sender(r, bank, 'insurance')
    c.subject = f'Your {kp} cover is active'
    c.body = (f'Dear Customer,\n\nThank you for opting for {kp} through {bank.short}. The cover is provided by {c.insurer(co, co.name)}.\n\n'
              f'Certificate No.: {c.ref("policy_last4", p)}\nCover: {c.money("sum_insured_minor", si, "INR", words=r.random() < 0.6, cur_field=None)}\n'
              f'Premium: {c.money("premium_minor", prem, "INR")} (debited from your account ending {r.randint(1000, 9999)})\n'
              f'Period: {c.date("start_on", start, st)} - {c.date("renews_on", end, st)}\n\nThe cover renews every year by auto-debit unless you opt out.\n\n'
              f'{bank.name} is a corporate agent (IRDAI CA reg. CA{r.randint(1000, 9999)}).')
    c.tag('bancassurance', 'auto_renew', 'account_last4')


def i_group_enrol(c):
    r = c.rng
    co = pick(r, 'IN', 'h', exclude=('acko', 'digit', 'star', 'niva', 'care', 'abhi', 'manipal'))
    tpa = r.choice(TPAS_IN)
    start = D(2027, r.choice([1, 1, 4]), 1) if r.random() < 0.5 else rdate(r, D(2026, 10, 1), D(2026, 12, 20))
    c.received = at(r, start - dt.timedelta(days=r.randint(0, 20)), 'IN')
    st = ds(c)
    p = polno(r, co, 'h')
    si = r.choice([3, 5, 7, 10]) * 100000 * 100
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    kp = c.word('policy_kind', 'health', r.choice(['Group Mediclaim', 'group health insurance', 'GMC']) if r.random() < 0.8 else 'Group Mediclaim')
    emp = r.choice(['Acme Logistics Pvt Ltd', 'Northwind Analytics India', 'Bluepeak Technologies'])
    eid = f'{tpa[0].split()[0][:3].upper()}{r.randint(10**8, 10**9 - 1)}'
    c.frm = f'{tpa[0]} <noreply@{tpa[1]}>'
    c.subject = f'E-card: {kp} {emp}'
    c.body = (f'Dear Member,\n\nYou are enrolled under the {kp} of {emp}.\n\nInsurer: {c.insurer(co, co.name)}\nPolicy No: {c.ref("policy_last4", p)}\n'
              f'TPA: {tpa[0]}\nTPA ID: {eid}\nSum insured (family floater): {c.money("sum_insured_minor", si, "INR", cur_field=None)}\n'
              f'Policy period: {c.date("start_on", start, st)} to {c.date("renews_on", end, st)}\n\nDownload your e-card from the TPA app. '
              'For cashless treatment show the e-card and photo ID at a network hospital.')
    c.tag('group', 'tpa', 'e_card')


def i_ulip(c):
    r = c.rng
    co = pick(r, 'IN', 'u')
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start + dt.timedelta(days=r.randint(1, 6)), 'IN')
    st = ds(c)
    p = polno(r, co, 'u')
    prem = r.choice([24000, 36000, 50000, 60000, 100000, 120000, 150000]) * 100
    sa = prem * 10
    nxt = add_year(start)
    c.exp['kind'] = 'policy_issued'
    kp = c.word('policy_kind', 'life_savings', r.choice(['Unit Linked Insurance Plan', 'ULIP', 'unit-linked plan']))
    funds = table(['Fund', 'Allocation'], [['Equity Growth Fund', f'{r.choice([40, 50, 60, 70])}%'], ['Bond Fund', 'balance']], 'plain')
    c.frm = sender(r, co, 'welcome')
    c.subject = f'Welcome! {kp} policy {p} issued'
    c.body = (f'Dear {person(r)},\n\nYour {kp} from {c.insurer(co)} has been issued.\n\nPolicy no: {c.ref("policy_last4", p)}\n'
              f'Date of commencement: {c.date("start_on", start, st)}\nAnnualised premium: {c.money("premium_minor", prem, "INR")}\n'
              f'Sum assured: {c.money("sum_insured_minor", sa, "INR", cur_field=None)}\nNext due date: {c.date("renews_on", nxt, st)}\n'
              f'Premium paying term: {r.choice([5, 7, 10, 12])} years\n\nFund choice:\n{funds}\n\n'
              'Lock-in: 5 years. Investment risk in the portfolio is borne by the policyholder.\n\n' + foot(c, co))
    c.tag('ulip', 'fund_table')


def i_sms(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    line = r.choice(['m', 'h'])
    co = pick(r, country, line)
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start, country)
    c.channel = 'sms'
    st = r.choice(['dmy/', 'dmy-', 'd-Mon-Y', 'd-Mon-yy'])
    p = polno(r, co, line)
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    kpw = ''
    if r.random() < 0.6:
        kpw = (motor_kind(c) if line == 'm' else health_kind(c)) + ' '
    c.frm = sms_from(r, co.sms, c.country)
    c.subject = ''
    c.body = (f'Your {kpw}Policy {c.ref("policy_last4", p)} is issued by {c.insurer(co)}. Period '
              f'{c.date("start_on", start, st)} to {c.date("renews_on", end, st)}. Download: https://{co.dom}/p/{r.randint(10**5, 10**6)}')
    if country == 'AE' and r.random() < 0.5:
        c.body = ARABIC['issued'] + '\n' + c.body
        c.tag('arabic')


def i_wa(c):
    r = c.rng
    co = r.choice([INS['digit'], INS['acko'], INS['icici_lombard'], INS['niva']])
    line = 'h' if co.key == 'niva' else 'm'
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start, 'IN')
    c.channel = 'whatsapp'
    st = r.choice(['d Mon Y', 'd Month Y', 'dth Month Y'])
    p = polno(r, co, line)
    end = add_year(start) - dt.timedelta(days=1)
    c.exp['kind'] = 'policy_issued'
    kp = motor_kind(c) if line == 'm' else health_kind(c)
    c.frm = f'{co.short} <WhatsApp>'
    c.subject = ''
    c.body = (f'🎉 Your *{kp}* is ready!\n\n*Policy no:* {c.ref("policy_last4", p)}\n*Valid:* {c.date("start_on", start, st)} → '
              f'{c.date("renews_on", end, st)}\n\nYour policy PDF 👇\n{c.insurer(co)}_Policy.pdf (2 pages)\n\nNeed help? Just reply here.')
    c.tag('whatsapp', 'emoji')


def i_takaful_family(c):
    r = c.rng
    co = r.choice([INS['takaful_emarat'], INS['hayah'], INS['metlife']])
    start = rdate(r, D(2026, 9, 20), D(2026, 12, 28))
    c.received = at(r, start + dt.timedelta(days=r.randint(0, 5)), 'AE')
    st = ds(c)
    p = polno(r, co, 'l')
    cur = r.choice(['AED', 'USD'])
    prem = r.choice([100, 150, 200, 300, 500]) * 100 * (4 if cur == 'AED' else 1)
    sa = r.choice([500000, 1000000, 2000000]) * 100
    nxt = add_months(start, 1)
    c.exp['kind'] = 'policy_issued'
    kp = c.word('policy_kind', 'life_term', r.choice(['term life', 'Term Takaful', 'Family Takaful (term)']))
    c.frm = sender(r, co)
    c.subject = f'Your {kp} certificate'
    c.body = (f'Dear {person(r)},\n\nWe are delighted to confirm your {kp} with {c.insurer(co)}.\n\n'
              f'{kv([("Certificate number", c.ref("policy_last4", p)), ("Effective date", c.date("start_on", start, st)), ("Cover amount", c.money("sum_insured_minor", sa, cur, cur_field=None)), ("Monthly contribution", c.money("premium_minor", prem, cur)), ("Next contribution date", c.date("renews_on", nxt, st))], r.choice(["colon", "pad"]))}\n\n'
              f'{ARABIC["thanks"]}\n{foot(c, co)}')
    c.tag('takaful', 'monthly', cur.lower())


# ---------------------------------------------------------------- claims


def _claim_no(r):
    return r.choice([f'CL{r.randint(10**8, 10**9 - 1)}', f'{r.randint(10**9, 10**10 - 1)}', f'RR-HS-{r.randint(10**5, 10**6 - 1)}',
                     f'CLM/{r.randint(2025, 2026)}/{r.randint(100000, 999999)}'])


def c_cashless_tpa(c):
    r = c.rng
    co = pick(r, 'IN', 'h', exclude=('acko', 'digit'))
    tpa = r.choice(TPAS_IN)
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'IN')
    st = ds(c)
    p = polno(r, co, 'h')
    req = r.randint(40000, 600000) * 100
    appr = int(req * r.choice([0.6, 0.75, 0.82, 0.9, 1.0])) // 100 * 100
    c.exp['kind'] = 'claim_update'
    c.word('claim_status', 'approved', 'approved')
    c.frm = f'{tpa[0]} <preauth@{tpa[1]}>'
    hosp = r.choice(HOSP_IN)
    c.subject = f'Cashless authorization approved - Claim {_claim_no(r)}'
    c.body = (f'CASHLESS AUTHORIZATION LETTER\n\nTo: The Medical Superintendent, {hosp}\nCc: Insured member\n\n'
              f'Insurer: {c.insurer(co, co.name)}\nPolicy No: {c.ref("policy_last4", p)}\nPatient: {person(r)} (age {r.randint(5, 80)})\n'
              f'Date of admission: {fdate(d - dt.timedelta(days=r.randint(0, 2)), st)}\nDiagnosis: {r.choice(["Acute appendicitis", "Dengue fever", "Cataract (right eye)", "Fracture radius"])}\n\n'
              f'Amount requested: {money(req, "INR", r)}\nAmount approved: {c.money("claim_amount_minor", appr, "INR")}\n\n'
              f'The authorization is approved as above. Non-medical items and amounts above the room rent limit are payable by the patient.\n\n'
              f'For {tpa[0]}\nAuthorised signatory')
    c.tag('tpa', 'cashless', 'two_amounts')


def c_registered(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    line = r.choice(['h', 'm'])
    co = pick(r, country, line)
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, line)
    cur = 'INR' if country == 'IN' else 'AED'
    amt_ = amt(r, 8000 if cur == 'INR' else 400, 250000 if cur == 'INR' else 15000, 0.4)
    c.exp['kind'] = 'claim_update'
    status = c.word('claim_status', 'submitted', r.choice(['registered', 'received', 'intimated', 'submitted']))
    kp = motor_kind(c) if line == 'm' and r.random() < 0.5 else (health_kind(c) if line == 'h' and r.random() < 0.5 else '')
    cl = _claim_no(r)
    c.frm = sender(r, co, 'claims')
    c.subject = f'Claim {cl} {status}'
    c.body = (f'Dear {person(r)},\n\nYour {kp + " " if kp else ""}claim has been {status} with {c.insurer(co)}.\n\n'
              f'Claim reference: {cl}\nPolicy number: {c.ref("policy_last4", p)}\nClaimed amount: {c.money("claim_amount_minor", amt_, cur)}\n'
              f'Date of loss / treatment: {fdate(d - dt.timedelta(days=r.randint(3, 25)), st)}\n\nWe will review the documents and update you '
              f'within {r.choice([7, 10, 15])} working days. Track the claim in the app using the reference above.\n\n{sign(c, co)}')
    c.tag('claim_ref', 'loss_date')


def c_settled_deductions(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    co = pick(r, country, 'h', exclude=('acko', 'digit'))
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, 'h')
    cur = 'INR' if country == 'IN' else 'AED'
    claimed = amt(r, 20000 if cur == 'INR' else 600, 400000 if cur == 'INR' else 20000, 0.5)
    ded = int(claimed * r.choice([0.05, 0.08, 0.12, 0.2])) // 100 * 100
    copay = int((claimed - ded) * r.choice([0, 0.1, 0.2])) // 100 * 100
    paid = claimed - ded - copay
    c.exp['kind'] = 'claim_update'
    phrase = c.word('claim_status', 'paid', r.choice(['settled', 'paid', 'credited']))
    acct = f'XXXXXX{r.randint(1000, 9999)}' if cur == 'INR' else f'AE** **** **** **** {r.randint(1000, 9999)}'
    rows = [['Claimed amount', money(claimed, cur, r)], ['Less: non-payable items', money(ded, cur, r)],
            ['Less: co-payment', money(copay, cur, r)], ['Amount settled', c.money('claim_amount_minor', paid, cur)]]
    c.frm = sender(r, co, 'claims')
    c.subject = r.choice(['Claim settlement advice', 'Your reimbursement claim is settled', 'Payment of claim'])
    c.body = (f'Dear {person(r)},\n\nWe are glad to inform you that your reimbursement claim under policy {c.ref("policy_last4", p)} '
              f'with {c.insurer(co)} has been {phrase}; the amount went to account {acct} on {fdate(d, st)}.\n\n'
              f'{table(["Particulars", "Amount"], rows, r.choice(["plain", "pipe", "tab"]))}\n\nUTR / Reference: {r.choice(["N", "UTIB", "HDFCR"])}{r.randint(10**11, 10**12 - 1)}\n\n{foot(c, co)}')
    c.tag('deductions', 'table', 'iban' if cur == 'AED' else 'account_last4')


def c_rejected(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    co = pick(r, country, 'h', exclude=('acko', 'digit'))
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, 'h')
    cur = 'INR' if country == 'IN' else 'AED'
    claimed = amt(r, 15000 if cur == 'INR' else 500, 300000 if cur == 'INR' else 25000, 0.4)
    c.exp['kind'] = 'claim_update'
    w = c.word('claim_status', 'rejected', r.choice(['repudiated', 'rejected', 'declined', 'not admissible']))
    reason = r.choice(['the ailment is a pre-existing disease within the 36 month waiting period',
                       'hospitalisation was primarily for investigation and evaluation',
                       'the treatment falls under a specific waiting period of 24 months',
                       'the provider is outside the network and the policy is network-only'])
    c.frm = sender(r, co, 'claims')
    c.subject = 'Intimation of claim decision'
    c.body = (f'Dear Sir/Madam,\n\nRe: Claim for {c.money("claim_amount_minor", claimed, cur)} under policy {c.ref("policy_last4", p)}\n\n'
              f'After careful review, we regret to inform you that the above claim is {w} because {reason}, as per the policy terms.\n\n'
              f'If you are not satisfied, you may write to our Grievance Redressal Officer within 30 days or approach the Insurance Ombudsman.\n\n'
              f'{c.insurer(co, co.name)}\nClaims Department\n{fdate(d, st)}')
    c.tag('repudiation')


def c_info(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    line = r.choice(['h', 'h', 'm'])
    co = pick(r, country, line)
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, line)
    cur = 'INR' if country == 'IN' else 'AED'
    claimed = amt(r, 10000 if cur == 'INR' else 300, 300000 if cur == 'INR' else 12000, 0.4)
    c.exp['kind'] = 'claim_update'
    show_amt = r.random() < 0.7
    phrase = c.word('claim_status', 'info_requested', r.choice(['pending for documents', 'additional documents required', 'query raised', 'deficiency']))
    docs = r.sample(['Original discharge summary', 'Final hospital bill with break-up', 'Pharmacy bills with prescriptions',
                     'Investigation reports', 'Cancelled cheque', 'FIR copy', 'Repair estimate from the garage', 'Driving licence copy'], 3)
    c.frm = sender(r, co, 'claims')
    c.subject = r.choice(['Documents required for your claim', 'Claim deficiency letter', 'Action required: claim pending'])
    c.body = (f'Dear Customer,\n\nYour claim{" of " + c.money("claim_amount_minor", claimed, cur) if show_amt else ""} under policy '
              f'{c.ref("policy_last4", p)} with {c.insurer(co)} needs your attention.\nClaim status: {phrase}\nPlease submit the following by '
              f'{fdate(d + dt.timedelta(days=15), st)}:\n\n' + '\n'.join(f'{i + 1}. {x}' for i, x in enumerate(docs))
              + '\n\nIf we do not receive the documents, the claim may be closed. You can upload them in the app.\n\n' + sign(c, co))
    if not show_amt:
        c.exp.pop('currency', None)
    c.tag('numbered_list', 'deficiency')


def c_ae_motor(c):
    r = c.rng
    co = pick(r, 'AE', 'm')
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'AE')
    st = ds(c)
    p = polno(r, co, 'm')
    amt_ = amt(r, 900, 45000, 0.4)
    c.exp['kind'] = 'claim_update'
    c.word('claim_status', 'approved', r.choice(['approved', 'Approved', 'authorised']))
    kp = motor_kind(c) if r.random() < 0.6 else ''
    garage = r.choice(['Al Quoz Auto Care', 'Galadari Service Centre', 'Al Futtaim Auto Centre', 'Juma Motors Workshop'])
    cl = _claim_no(r)
    c.frm = sender(r, co, 'motorclaims')
    c.subject = f'Claim {cl} - repair approved'
    c.body = (f'Dear Customer,\n\nYour {kp + " " if kp else ""}claim {cl} under policy {c.ref("policy_last4", p)} has been approved by '
              f'{c.insurer(co)}.\n\nApproved repair amount: {c.money("claim_amount_minor", amt_, "AED")}\nExcess payable by you: '
              f'{money(r.choice([250, 350, 500]) * 100, "AED", r)}\nGarage: {garage}\nPolice report no.: {r.randint(10**6, 10**7 - 1)}/2026\n\n'
              f'The garage will contact you for the vehicle handover.\n\n{ARABIC["claim_ok"] if r.random() < 0.5 else ""}\n{foot(c, co)}')
    c.tag('excess', 'garage', 'police_report')


def c_ae_health_paid(c):
    r = c.rng
    co = pick(r, 'AE', 'h')
    tpa = r.choice(TPAS_AE)
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'AE')
    st = ds(c)
    p = polno(r, co, 'h')
    amt_ = amt(r, 120, 6000, 0.6)
    c.exp['kind'] = 'claim_update'
    phrase = c.word('claim_status', 'paid', r.choice(['transferred', 'paid', 'settled']))
    c.frm = f'{tpa[0]} <reimbursement@{tpa[1]}>'
    c.subject = 'Reimbursement claim processed'
    c.body = (f'Dear Member,\n\nOn behalf of {c.insurer(co, co.name)}, your reimbursement claim (policy {c.ref("policy_last4", p)}, '
              f'member no. {r.randint(10**6, 10**7 - 1)}) has been {phrase}: {c.money("claim_amount_minor", amt_, "AED")} to your IBAN '
              f'ending {r.randint(1000, 9999)}.\n\nProvider: {r.choice(HOSP_AE)}\nDate of service: '
              f'{fdate(d - dt.timedelta(days=r.randint(10, 40)), st)}\n\nPlease allow 3 to 5 working days for the credit.\n\n{tpa[0]} | Third party administrator')
    c.tag('tpa', 'iban')


def c_travel_foreign(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    co = pick(r, country, 't')
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, 't')
    cur = r.choice(['EUR', 'USD', 'GBP', 'THB', 'SGD'])
    a = r.randint(80, 4000) * 100 + r.choice([0, 50, 25])
    if cur == 'THB':
        a *= 30
    c.exp['kind'] = 'claim_update'
    status = r.choice(['approved', 'paid'])
    c.word('claim_status', status, 'approved' if status == 'approved' else r.choice(['paid', 'reimbursed']))
    kp = c.word('policy_kind', 'travel', r.choice(['travel insurance', 'Travel', 'overseas travel policy']))
    home = 'INR' if country == 'IN' else 'AED'
    fx = money(a * r.choice([88, 91, 104]) if home == 'INR' else a * r.choice([4, 3]), home, r) if status == 'paid' else ''
    c.frm = sender(r, co, 'travelclaims')
    c.subject = f'Update on your {kp} claim'
    c.body = (f'Dear {person(r)},\n\nYour claim for {r.choice(["baggage delay", "outpatient treatment", "trip cancellation", "loss of passport"])} '
              f'under {kp} policy {c.ref("policy_last4", p)} has been {status if status == "approved" else c.ev["claim_status"]}.\n\n'
              f'{"Approved" if status == "approved" else "Paid"} amount: {c.money("claim_amount_minor", a, cur)}'
              + (f' (credited as {fx} at the exchange rate on the payment date)' if fx else '') + f'\n\n{c.insurer(co, co.name)}')
    c.tag('foreign_currency', cur.lower())


def c_sms(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    co = pick(r, country, r.choice(['h', 'm']))
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    c.channel = 'sms'
    p = polno(r, co, 'h')
    cur = 'INR' if country == 'IN' else 'AED'
    a = amt(r, 3000 if cur == 'INR' else 150, 150000 if cur == 'INR' else 9000, 0.2)
    c.exp['kind'] = 'claim_update'
    status = r.choice(['approved', 'paid', 'submitted', 'rejected'])
    phrase = {'approved': r.choice(['approved', 'sanctioned']), 'paid': r.choice(['settled', 'paid']),
              'submitted': r.choice(['registered', 'received']), 'rejected': r.choice(['rejected', 'repudiated'])}[status]
    c.word('claim_status', status, phrase)
    cl = _claim_no(r)
    lang = r.choice(['', 'telugu', 'bengali', 'hindi']) if country == 'IN' else r.choice(['', 'arabic'])
    pre = ''
    if status == 'approved' and lang:
        pre = {'telugu': TELUGU, 'bengali': BENGALI, 'hindi': HINDI, 'arabic': ARABIC}[lang]['claim_ok'] + ' '
        c.tag(lang)
    c.frm = sms_from(r, co.sms, c.country)
    c.subject = ''
    c.body = (f'{pre}Claim {cl} under policy {c.ref("policy_last4", ref_mask(p, r))} is {phrase} for {c.money("claim_amount_minor", a, cur)}. '
              f'Details at {co.dom}. -{c.insurer(co)}')


def c_wa(c):
    r = c.rng
    co = r.choice([INS['acko'], INS['digit'], INS['niva'], INS['care']])
    line = 'h' if co.key in ('niva', 'care') else 'm'
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'IN')
    c.channel = 'whatsapp'
    p = polno(r, co, line)
    a = amt(r, 4000, 180000, 0.2)
    c.exp['kind'] = 'claim_update'
    status = r.choice(['approved', 'paid', 'info_requested'])
    phrase = {'approved': 'approved', 'paid': 'money is on its way', 'info_requested': 'we need a few more documents'}[status]
    if status == 'paid':
        phrase = r.choice(['paid', 'settled'])
    c.word('claim_status', status, phrase)
    c.frm = f'{co.short} <WhatsApp>'
    c.subject = ''
    c.body = (f'Hey {person(r).split()[0]} 👋\n\nUpdate on your claim for policy *{c.ref("policy_last4", p)}*:\n\n'
              f'Status: *{phrase}*\nAmount: *{c.money("claim_amount_minor", a, "INR")}*\n\n'
              + ('Upload the pending documents here 👉 https://' + co.dom + '/claims\n\n' if status == 'info_requested' else '')
              + f'— Team {c.insurer(co)}')
    c.tag('whatsapp', 'emoji')


def c_app(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    co = pick(r, country, 'h', exclude=('acko', 'digit'))
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    c.channel = 'app_notification'
    cur = 'INR' if country == 'IN' else 'AED'
    a = amt(r, 3000 if cur == 'INR' else 100, 90000 if cur == 'INR' else 4000, 0.4)
    p = polno(r, co, 'h')
    c.exp['kind'] = 'claim_update'
    status = r.choice(['approved', 'paid'])
    c.word('claim_status', status, {'approved': 'approved', 'paid': 'settled'}[status])
    other = r.choice(['Steps challenge: you walked 8,214 steps yesterday', 'Your wellness points: 1,250', 'Book a free health check up'])
    c.frm = f'{co.short} app <notifications@{co.dom}>'
    c.subject = 'Your recent notifications'
    c.body = (f'{co.short} • now\nClaim {c.ev["claim_status"]}\nYour claim on policy {c.ref("policy_last4", ref_mask(p, r))} is '
              f'{c.ev["claim_status"]}: {c.money("claim_amount_minor", a, cur)}.\n\n{co.short} • 2h\n{other}\n\n'
              f'Sent by {c.insurer(co, co.name)}')
    c.tag('app_digest', 'noise_items')


def c_reply_chain(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    line = r.choice(['h', 'm'])
    co = pick(r, country, line)
    d = rdate(r, D(2026, 9, 20), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, line)
    cur = 'INR' if country == 'IN' else 'AED'
    a = amt(r, 5000 if cur == 'INR' else 300, 200000 if cur == 'INR' else 15000, 0.4)
    name = person(r)
    c.exp['kind'] = 'claim_update'
    c.word('claim_status', 'approved', r.choice(['approved', 'has been approved']))
    cl = _claim_no(r)
    agent = person(r)
    old = d - dt.timedelta(days=r.randint(2, 6))
    c.frm = f'{agent} <{agent.split()[0].lower()}.{agent.split()[1].lower()}@{co.dom}>'
    c.subject = f'RE: Status of claim {cl}'
    c.body = (f'Dear {name.split()[0]},\n\nThank you for your patience. Your claim {cl} under policy {c.ref("policy_last4", p)} '
              f'{"has been approved" if c.ev["claim_status"] == "has been approved" else "is approved"} for {c.money("claim_amount_minor", a, cur)}. '
              f'The payment will be processed within 7 working days.\n\nBest regards,\n{agent}\nClaims Executive, {c.insurer(co)}\n\n'
              f'On {fdate(old, "Dow, d Mon Y")} at {r.randint(9, 18)}:{r.randint(10, 59)}, {name} <{user_mail(r, name)}> wrote:\n'
              f'> Hello,\n> I submitted claim {cl} on {fdate(old - dt.timedelta(days=12), st)} for {money(a + r.randint(10, 90) * 100, cur, r)}.\n'
              f'> Could you please tell me the status?\n> Thanks,\n> {name.split()[0]}')
    c.tag('reply', 'quoted_amount', 'two_amounts')


# ---------------------------------------------------------------- ended


def e_cancel_sold(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    co = pick(r, country, 'm')
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, 'm')
    cur = 'INR' if country == 'IN' else 'AED'
    refund = amt(r, 600 if cur == 'INR' else 150, 9000 if cur == 'INR' else 2500, 0.5)
    c.exp['kind'] = 'policy_ended'
    c.word('end_reason', 'cancelled', r.choice(['cancelled', 'cancellation']))
    kp = motor_kind(c) if r.random() < 0.7 else ''
    c.frm = sender(r, co, 'endorsements')
    c.subject = r.choice([f'Policy {p} cancelled', 'Cancellation of your motor policy', 'Confirmation of policy cancellation'])
    c.body = (f'Dear {person(r)},\n\nAs requested, your {kp + " " if kp else ""}policy {c.ref("policy_last4", p)} with {c.insurer(co)} '
              f'has been {"cancelled" if c.ev["end_reason"] == "cancelled" else "processed for cancellation and is now cancelled"} '
              f'with effect from {fdate(d, st)} as the vehicle has been sold / transferred.\n\nRefund due to you: {money(refund, cur, r)} '
              f'(short period scale). It will be credited to your original payment method within 10 working days.\n\n{foot(c, co)}')
    c.tag('vehicle_sold', 'refund_amount')


def e_freelook(c):
    r = c.rng
    co = pick(r, 'IN', r.choice(['l', 'u']), exclude=('lic',))
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'IN')
    st = ds(c)
    p = polno(r, co, 'l')
    refund = amt(r, 8000, 90000, 0.5)
    c.exp['kind'] = 'policy_ended'
    c.word('end_reason', 'cancelled', r.choice(['cancelled', 'cancellation']))
    if r.random() < 0.6:
        c.word('policy_kind', r.choice(['life_term', 'life_savings']), '')
        if c.exp['policy_kind'] == 'life_term':
            c.ev['policy_kind'] = r.choice(['term plan', 'Term Insurance'])
        else:
            c.ev['policy_kind'] = r.choice(['ULIP', 'savings plan', 'Endowment'])
    kp = c.ev.get('policy_kind', 'policy')
    c.frm = sender(r, co, 'service')
    c.subject = 'Free look cancellation processed'
    c.body = (f'Dear {person(r)},\n\nWe have received your free look request for your {kp} (policy no. {c.ref("policy_last4", p)}). '
              f'The policy is {c.ev["end_reason"] if c.ev["end_reason"] == "cancelled" else "closed after free look cancellation"} '
              f'from inception.\n\nRefund amount: {money(refund, "INR", r)} (premium less stamp duty, medical costs and proportionate risk premium)\n'
              f'Refund date: {fdate(d, st)}\n\n{c.insurer(co, co.name)}')
    c.tag('free_look', 'refund_amount')


def e_surrender(c):
    r = c.rng
    co = pick(r, 'IN', r.choice(['s', 'u']))
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'IN')
    st = ds(c)
    p = polno(r, co, 's')
    sv = amt(r, 30000, 900000, 0.6)
    c.exp['kind'] = 'policy_ended'
    c.word('end_reason', 'surrendered', r.choice(['surrendered', 'surrender']))
    kp = c.word('policy_kind', 'life_savings', r.choice(['Endowment', 'ULIP', 'money back plan', 'savings plan'])) if r.random() < 0.6 else ''
    rows = [('Policy number', c.ref('policy_last4', p)), ('Surrender value paid', money(sv, 'INR', r)),
            ('Paid on', fdate(d, st)), ('TDS deducted', money(r.randint(0, 50) * 100 * 10, 'INR', r)), ('Bank account', f'XXXX{r.randint(1000, 9999)}')]
    c.frm = sender(r, co, 'payouts')
    c.subject = 'Surrender payout processed'
    c.body = (f'Dear Policyholder,\n\nYour request to surrender your {kp + " " if kp else ""}policy has been processed. The policy now stands '
              f'{"terminated on surrender" if c.ev["end_reason"] == "surrender" else "surrendered"}.\n\n{kv(rows, r.choice(["colon", "pad", "dots"]))}\n\n'
              f'{c.insurer(co, co.name)}\n{foot(c, co)}')
    c.tag('surrender', 'payout_amount')


def e_lapse(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    co = pick(r, country, 'l', exclude=())
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, 'l')
    cur = 'INR' if country == 'IN' else r.choice(['AED', 'USD'])
    due = d - dt.timedelta(days=r.choice([30, 31, 45, 60]))
    c.exp['kind'] = 'policy_ended'
    c.word('end_reason', 'lapsed', r.choice(['lapsed', 'lapse']))
    c.frm = sender(r, co)
    c.subject = 'Your policy has lapsed'
    c.body = (f'Dear {person(r)},\n\nWe have not received the premium of {money(amt(r, 2000 if cur == "INR" else 100, 40000 if cur == "INR" else 3000), cur, r)} '
              f'due on {fdate(due, st)} for policy {c.ref("policy_last4", p)}, and the grace period is over. '
              f'{"Your policy has now lapsed" if c.ev["end_reason"] == "lapsed" else "Your policy is now in lapse status"}'
              f'{" and life cover has stopped" if r.random() < 0.6 else ""}.\n\n'
              f'You can revive it within 5 years by paying the arrears with interest. Contact {c.insurer(co)} or your advisor.\n\n{foot(c, co)}')
    c.tag('lapsed', 'arrears_amount')


def e_expired(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    line = r.choice(['h', 'm'])
    co = pick(r, country, line)
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    p = polno(r, co, line)
    exp_d = d - dt.timedelta(days=r.randint(1, 35))
    c.exp['kind'] = 'policy_ended'
    kp = motor_kind(c) if line == 'm' else health_kind(c)
    c.frm = sender(r, co)
    c.subject = r.choice([f'Your {kp} policy has expired', 'You are no longer covered', 'Policy expired - renew to restore cover'])
    c.body = (f'Dear Customer,\n\nYour {kp} policy {c.ref("policy_last4", p)} with {c.insurer(co)} expired on {fdate(exp_d, st)} and was not renewed. '
              f'You are currently not covered.\n\nBuy a new policy today; an inspection may be needed.\n\n{foot(c, co)}')
    c.tag('expired')


def e_maturity(c):
    r = c.rng
    co = pick(r, 'IN', 's')
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'IN')
    st = ds(c)
    p = polno(r, co, 's')
    mv = amt(r, 100000, 2500000, 0.6)
    c.exp['kind'] = 'policy_ended'
    kp = c.word('policy_kind', 'life_savings', r.choice(['Endowment', 'money back', 'savings plan'])) if r.random() < 0.6 else ''
    c.frm = sender(r, co, 'maturity')
    c.subject = 'Maturity claim settled'
    c.body = (f'Dear {person(r)},\n\nCongratulations! Your {kp + " " if kp else ""}policy {c.ref("policy_last4", p)} with {c.insurer(co)} matured on '
              f'{fdate(d - dt.timedelta(days=r.randint(0, 10)), st)}. The maturity amount of {money(mv, "INR", r)} including bonus has been credited to '
              f'your bank account. The policy contract ends with this payment.\n\n{foot(c, co)}')
    c.tag('maturity', 'payout_amount')


def e_visa_cancel(c):
    r = c.rng
    co = pick(r, 'AE', 'h')
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, 'AE')
    st = ds(c)
    p = polno(r, co, 'h')
    c.exp['kind'] = 'policy_ended'
    c.word('end_reason', 'cancelled', r.choice(['cancelled', 'cancellation']))
    kp = health_kind(c) if r.random() < 0.7 else ''
    c.frm = sender(r, co, 'healthcare')
    c.subject = 'Policy cancellation confirmation'
    c.body = (f'Dear Policyholder,\n\nFollowing the cancellation of the residence visa, the {kp + " " if kp else ""}policy '
              f'{c.ref("policy_last4", p)} issued by {c.insurer(co)} is {"cancelled" if c.ev["end_reason"] == "cancelled" else "under cancellation and now closed"} '
              f'effective {fdate(d, st)}. Member cards are no longer valid.\n\n'
              f'Unused premium refund (if any): {money(amt(r, 100, 3000), "AED", r)}\n\n{ARABIC["cancel"]}\n{foot(c, co)}')
    c.tag('visa_cancellation', 'refund_amount', 'arabic')


def e_sms(c):
    r = c.rng
    country = r.choice(['IN', 'AE'])
    c.country = country
    line = r.choice(['m', 'h', 'l'])
    co = pick(r, country, line)
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 27))
    c.received = at(r, d, country)
    c.channel = 'sms'
    p = polno(r, co, line)
    c.exp['kind'] = 'policy_ended'
    reason = r.choice(['cancelled', 'surrendered', 'lapsed'] if line == 'l' else ['cancelled'])
    c.word('end_reason', reason, reason)
    cur = 'INR' if country == 'IN' else 'AED'
    c.frm = sms_from(r, co.sms, c.country)
    c.subject = ''
    extra = f' Refund of {money(amt(r, 300, 9000), cur, r)} will be credited in 7 days.' if reason == 'cancelled' else ''
    c.body = (f'Your policy {c.ref("policy_last4", ref_mask(p, r))} with {c.insurer(co)} has been {reason} w.e.f. '
              f'{fdate(d, r.choice(["dmy/", "dmy-", "d-Mon-Y"]))}.{extra} For help call {r.randint(1800000000, 1800999999)}.')


# ==========================================================================
# FD POSITIVES


def fdno(rng, b):
    r = rng
    if b.lines == 'n':
        return r.choice([f'FDR/{r.randint(2025, 2026)}/{r.randint(100001, 999999)}', f'{b.sms[:3]}{r.randint(10**8, 10**9 - 1)}',
                         f'{r.randint(10**9, 10**10 - 1)}'])
    if b.lines == 'p':
        return f'{r.randint(10**9, 10**10 - 1)}'
    if b.country == 'AE':
        return r.choice([f'TD{r.randint(10**7, 10**8 - 1)}', f'{r.randint(10**11, 10**12 - 1)}', f'{r.randint(10, 99)}-{r.randint(1000000, 9999999)}-{r.randint(11, 99)}',
                         f'{r.randint(10**12, 10**13 - 1)}'])
    return r.choice([f'{r.randint(10**10, 10**11 - 1)}', f'{r.randint(10**13, 10**14 - 1)}', f'{r.randint(10**11, 10**12 - 1)}',
                     f'{r.randint(10**15, 10**16 - 1)}'])


def mat_amount(p, bps, months, comp=4):
    years = months / 12
    v = p * (1 + bps / 10000 / comp) ** (comp * years)
    return int(round(v))


def fd_rate(r, b):
    if b.country == 'AE':
        return r.choice([250, 300, 325, 350, 375, 400, 410, 425, 450, 475])
    if b.lines == 's':
        return r.choice([750, 775, 800, 825, 850, 860, 875, 900, 910])
    if b.lines == 'n':
        return r.choice([725, 740, 760, 780, 800, 825, 850])
    if b.lines == 'p':
        return r.choice([690, 700, 710, 750])
    return r.choice([600, 625, 650, 660, 675, 690, 700, 710, 725, 730, 740, 750])


def principal(r, cur):
    if cur == 'INR':
        return r.choice([25000, 50000, 75000, 100000, 150000, 200000, 250000, 300000, 500000, 1000000, 1500000]) * 100
    if cur == 'AED':
        return r.choice([10000, 25000, 50000, 75000, 100000, 150000, 250000, 500000]) * 100
    return r.choice([5000, 10000, 20000, 25000, 50000]) * 100


def tenure_words(r, months, days=None):
    if days:
        return r.choice([f'{days} days', f'{days} Days', f'{days}D'])
    if months % 12 == 0:
        y = months // 12
        return r.choice([f'{y} year{"s" if y > 1 else ""}', f'{months} months', f'{y} Yr', f'{y}Y 0M 0D'])
    return r.choice([f'{months} months', f'{months} Months', f'{months // 12}Y {months % 12}M 0D'])


def f_open_in(c):
    r = c.rng
    b = pick_bank(r, 'IN', 'bsc')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'IN')
    st = ds(c)
    months = r.choice([12, 15, 18, 24, 36, 60, 13, 444 // 30])
    days = 444 if months == 14 and r.random() < 0.5 else None
    mat = start + dt.timedelta(days=days) if days else add_months(start, months)
    p = principal(r, 'INR')
    bps = fd_rate(r, b)
    ma = mat_amount(p, bps, (days / 30.4) if days else months)
    no = fdno(r, b)
    sb = f'XXXXXXXX{r.randint(1000, 9999)}'
    c.exp['kind'] = 'opened'
    show_ma = r.random() < 0.7
    rows = [('Deposit Account No.', c.ref('last4', no)), ('Deposit Amount', c.money('principal_minor', p, 'INR')),
            ('Rate of Interest', c.rate(bps, r.randint(0, 3))), ('Tenure', tenure_words(r, months, days)),
            ('Value Date', c.date('start_on', start, st)), ('Maturity Date', c.date('matures_on', mat, st))]
    if show_ma:
        rows.append(('Maturity Amount', c.money('maturity_amount_minor', ma, 'INR')))
    rows += [('Interest Payout', r.choice(['On maturity (reinvestment)', 'Quarterly payout', 'Cumulative'])),
             ('Debited from', f'Savings A/c {sb}'), ('Nominee', r.choice(['Registered', 'Not registered']))]
    c.frm = sender(r, b, r.choice(['alerts', 'fd.services', 'customercare']))
    c.subject = r.choice(['Fixed Deposit opened successfully', f'Your Fixed Deposit {ref_mask(no, r)} is booked', 'Term Deposit Advice',
                          'Confirmation: new FD created through NetBanking'])
    c.body = (f'Dear {person(r)},\n\nThank you for banking with {c.bank(b)}. Your Fixed Deposit has been opened as per the details below:\n\n'
              f'{kv(rows, r.choice(["colon", "pad", "dots", "pipe", "tab"]))}\n\n'
              f'TDS will be deducted as per Income Tax rules unless Form 15G/15H is submitted. Interest rates are subject to change for new deposits.\n\n'
              f'{"Regards,\n" + b.name}\n\nThis is a system generated mail. Please do not reply.')
    c.tag('table', 'account_last4')
    if show_ma:
        c.tag('two_amounts')


def f_open_sms_in(c):
    r = c.rng
    b = pick_bank(r, 'IN', 'bsc')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'IN')
    c.channel = 'sms'
    st = r.choice(['dmy/', 'dmy-', 'd-Mon-yy', 'd-Mon-Y', 'dmy/yy', 'dMONY'])
    months = r.choice([12, 18, 24, 36, 6, 9])
    mat = add_months(start, months)
    p = principal(r, 'INR')
    bps = fd_rate(r, b)
    no = fdno(r, b)
    c.exp['kind'] = 'opened'
    lang = r.choice(['', '', 'hindi', 'telugu'])
    pre = {'hindi': HINDI['fd_open'] + ' ', 'telugu': TELUGU['fd_open'] + ' '}.get(lang, '')
    if lang:
        c.tag(lang, 'bilingual')
    ps = c.money('principal_minor', p, 'INR', style=r.choice(['Rs.{i}.{d}', 'INR {r}.{d}', 'Rs {i}', 'Rs.{r}']))
    nm = c.ref('last4', ref_mask(no, r))
    v = r.randint(0, 2)
    c.frm = sms_from(r, b.sms, c.country)
    if v == 0:
        c.body = (f'{pre}FD A/c {nm} opened for {ps} @{c.rate(bps, 2)} p.a. on {c.date("start_on", start, st)}. '
                  f'Maturity on {c.date("matures_on", mat, st)}. -{c.bank(b)}')
    elif v == 1:
        c.body = (f'{pre}Dear Customer, Term Deposit {nm} of {ps} booked successfully. ROI {c.rate(bps, 0)}, matures '
                  f'{c.date("matures_on", mat, st)}. Call 1800{r.randint(1000000, 9999999)} for help. {c.bank(b)}')
    else:
        c.body = (f'{pre}{c.bank(b)}: Your FD no. {nm} for {ps} is created. Int rate {c.rate(bps, 1)}; maturity dt '
                  f'{c.date("matures_on", mat, st)}. Never share OTP/PIN with anyone.')
    c.subject = ''


def f_open_nbfc_pdf(c):
    r = c.rng
    b = pick_bank(r, 'IN', 'n')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start + dt.timedelta(days=r.randint(1, 5)), 'IN')
    c.channel = 'pdf_text'
    st = r.choice(['dmy/', 'd-Mon-Y', 'dmy.', 'dmy-'])
    months = r.choice([12, 24, 36, 48, 60])
    mat = add_months(start, months)
    p = principal(r, 'INR')
    bps = fd_rate(r, b)
    ma = mat_amount(p, bps, months, 1)
    no = fdno(r, b)
    c.exp['kind'] = 'opened'
    c.frm = sender(r, b, 'fd')
    c.subject = 'Fixed Deposit Receipt'
    lay = r.choice(['stack', 'cols'])
    rows = [('FDR No.', c.ref('last4', no)), ('Depositor', person(r).upper()), ('Scheme', r.choice(['Cumulative', 'Non-Cumulative (Annual)'])),
            ('Date of Deposit', c.date('start_on', start, st)), ('Period', f'{months} Months'),
            ('Amount (Rs.)', money(p, 'INR', r, style='{i}.{d}')), ('Rate of Interest (% p.a.)', f'{bps / 100:.2f}'),
            ('Maturity Date', c.date('matures_on', mat, st)), ('Maturity Value (Rs.)', money(ma, 'INR', r, style='{i}.{d}'))]
    c.exp['principal_minor'] = p
    c.ev['principal_minor'] = money(p, 'INR', r, style='{i}.{d}')
    c.exp['currency'] = 'INR'
    c.ev['currency'] = '(Rs.)'
    c.exp['rate_bps'] = bps
    c.ev['rate_bps'] = f'{bps / 100:.2f}'
    c.exp['maturity_amount_minor'] = ma
    c.ev['maturity_amount_minor'] = money(ma, 'INR', r, style='{i}.{d}')
    c.body = (f'Dear Investor,\nYour fixed deposit receipt is attached.\n\n--- FDR (PDF text) ---\n{c.bank(b, b.name.upper())}\n'
              f'FIXED DEPOSIT RECEIPT\n\n{kv(rows, lay)}\n\nCRISIL / ICRA rating: {r.choice(["AAA/Stable", "AA+/Stable", "MAA+"])}\n'
              'Deposits are not insured by DICGC. Premature withdrawal is not allowed within 3 months of the deposit.\n')
    c.tag('pdf_text', 'nbfc', 'corporate_fd', lay)


def f_open_post(c):
    r = c.rng
    b = BANKS['post']
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'IN')
    st = r.choice(['dmy/', 'dmy-', 'd-Mon-Y'])
    years = r.choice([1, 2, 3, 5])
    bps = {1: 690, 2: 700, 3: 710, 5: 750}[years]
    mat = add_year(start, years)
    p = r.choice([10000, 50000, 100000, 200000, 500000]) * 100
    no = fdno(r, b)
    c.exp['kind'] = 'opened'
    if r.random() < 0.5:
        c.channel = 'sms'
        c.frm = sms_from(r, 'IPOSTB', c.country)
        c.body = (f'Your {years}Y TD account {c.ref("last4", no)} opened with {c.money("principal_minor", p, "INR", style="Rs.{r}.{d}")} on '
                  f'{c.date("start_on", start, st)}. ROI {c.rate(bps, 0)}. {c.bank(b, "India Post")} - Dak Sewa Jan Sewa')
        c.subject = ''
    else:
        c.frm = f'India Post Payments Bank <noreply@ippbonline.in>'
        c.subject = 'Post Office Time Deposit - account opened'
        c.body = (f'Dear Customer,\n\nYour Post Office Time Deposit ({years} year) has been opened through IPPB.\n\n'
                  f'Account number: {c.ref("last4", no)}\nAmount: {c.money("principal_minor", p, "INR")}\nRate: {c.rate(bps, 3)}, compounded quarterly, paid annually\n'
                  f'Date of opening: {c.date("start_on", start, st)}\nMaturity: {c.date("matures_on", mat, st)}\n\n'
                  f'{c.bank(b, "Department of Posts")}, Government of India. The deposit is held at your linked post office.')
    c.tag('post_office')


def f_open_fintech(c):
    r = c.rng
    b = pick_bank(r, 'IN', 's')
    app = r.choice([('Stable Money', 'stablemoney.in'), ('super.money', 'super.money'), ('Jupiter', 'jupiter.money'), ('Groww', 'groww.in'),
                    ('Blostem', 'blostem.com')])
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'IN')
    c.channel = r.choice(['email_plain', 'app_notification', 'whatsapp'])
    st = r.choice(['d Mon Y', 'Mon d, Y', 'd Month Y', 'dmy/'])
    months = r.choice([12, 15, 18, 24, 36])
    mat = add_months(start, months)
    p = r.choice([5000, 10000, 25000, 50000, 100000, 200000]) * 100
    bps = fd_rate(r, b)
    ma = mat_amount(p, bps, months)
    c.exp['kind'] = 'opened'
    has_no = r.random() < 0.5
    no = fdno(r, b)
    if c.channel == 'app_notification':
        c.frm = f'{app[0]} <notify@{app[1]}>'
        c.subject = f'{app[0]}: 3 updates'
        c.body = (f'{app[0]} • 2m\nFD booked 🎉 {c.money("principal_minor", p, "INR", style=r.choice(["₹{i}", "₹{i}.{d}"]))} in {c.bank(b)} at '
                  f'{c.rate(bps, 0)}. Matures {c.date("matures_on", mat, st)}.\n\n{app[0]} • 1h\nRates on 1 year FDs just went up. See top picks.\n\n'
                  f'{app[0]} • 1d\nComplete your nominee details for faster claims.')
        c.tag('app_digest', 'noise_items')
    elif c.channel == 'whatsapp':
        c.frm = f'{app[0]} <WhatsApp Business>'
        c.subject = ''
        c.body = (f'*Your FD is live!* ✅\n\n🏦 Bank: {c.bank(b)}\n💰 Amount: {c.money("principal_minor", p, "INR")}\n📈 Rate: {c.rate(bps, 0)}\n'
                  f'🗓 Booked: {c.date("start_on", start, st)}\n⏳ Maturity: {c.date("matures_on", mat, st)}\n'
                  + (f'🔢 FD no: {c.ref("last4", no)}\n' if has_no else '') + f'\nDeposits up to ₹5 lakh are insured by DICGC. — {app[0]}')
        c.tag('whatsapp', 'emoji')
    else:
        c.frm = f'{app[0]} <hello@{app[1]}>'
        c.subject = f'Your {b.short} FD is booked'
        c.body = (f'Hi {person(r).split()[0]},\n\nGreat news, your fixed deposit is booked with our partner bank {c.bank(b, b.name)}.\n\n'
                  f'Investment: {c.money("principal_minor", p, "INR")}\nInterest: {c.rate(bps, 3)}\nBooked on: {c.date("start_on", start, st)}\n'
                  f'Maturity date: {c.date("matures_on", mat, st)}\nYou will get: {c.money("maturity_amount_minor", ma, "INR")}\n'
                  + (f'FD number: {c.ref("last4", no)}\n' if has_no else '')
                  + f'\nThe deposit sits in your name at {b.short}; {app[0]} is only the platform. Track it any time in the app.\n\nTeam {app[0]}')
        c.tag('fintech', 'marketplace')
    if not has_no:
        c.tag('no_fd_number')


def f_open_ae(c):
    r = c.rng
    b = pick_bank(r, 'AE', 'b')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'AE')
    st = ds(c)
    cur = 'AED' if r.random() < 0.8 else 'USD'
    months = r.choice([1, 3, 6, 12, 24])
    mat = add_months(start, months)
    p = principal(r, cur)
    bps = fd_rate(r, b)
    ma = p + int(p * bps / 10000 * months / 12)
    no = fdno(r, b)
    c.exp['kind'] = 'opened'
    rows = [('Deposit number', c.ref('last4', no)), ('Currency', cur), ('Principal', c.money('principal_minor', p, cur)),
            ('Interest rate', c.rate(bps, r.choice([0, 3, 4]))), ('Tenor', f'{months} month{"s" if months > 1 else ""}'),
            ('Start date', c.date('start_on', start, st)), ('Maturity date', c.date('matures_on', mat, st)),
            ('Amount at maturity', c.money('maturity_amount_minor', ma, cur)),
            ('On maturity', r.choice(['Credit principal and interest to account', 'Renew principal, credit interest', 'Renew principal and interest']))]
    c.frm = sender(r, b, 'notifications')
    c.subject = r.choice(['Fixed deposit confirmation', 'Your term deposit is booked', 'Deposit placement advice'])
    c.body = (f'Dear {person(r)},\n\nWe confirm the placement of your fixed deposit with {c.bank(b)}.\n\n'
              f'{kv(rows, r.choice(["colon", "pad", "tab"]))}\n\nInterest is calculated on an actual/365 basis. Early withdrawal may reduce the interest paid.\n\n'
              f'{ARABIC["fd_open"] if r.random() < 0.4 else ""}\n{footer_ae(r, b.name)}')
    if cur == 'USD':
        c.tag('usd')
    c.tag('two_amounts')


def f_open_islamic(c):
    r = c.rng
    b = pick_bank(r, 'AE', 'i')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'AE')
    st = ds(c)
    months = r.choice([3, 6, 12, 24, 36])
    mat = add_months(start, months)
    p = principal(r, 'AED')
    bps = fd_rate(r, b)
    no = fdno(r, b)
    contract = r.choice(['Wakala', 'Mudaraba', 'Murabaha'])
    c.exp['kind'] = 'opened'
    c.frm = sender(r, b)
    c.subject = f'{contract} deposit booked successfully'
    c.body = (f'{ARABIC["fd_open"]}\n\nDear Valued Customer,\n\nYour {contract} term deposit with {c.bank(b)} has been booked.\n\n'
              f'Deposit reference: {c.ref("last4", no)}\nInvestment amount: {c.money("principal_minor", p, "AED")}\n'
              f'Expected profit rate: {c.rate(bps, 0)} per annum\nInvestment date: {c.date("start_on", start, st)}\n'
              f'Maturity date: {c.date("matures_on", mat, st)}\n\nThe expected profit rate is indicative; actual profit depends on the performance '
              'of the investment pool. Approved by the Internal Shari\'a Supervision Committee.\n\n' + footer_ae(r, b.name))
    c.tag('islamic', 'profit_rate', 'arabic')


def f_open_wio(c):
    r = c.rng
    b = BANKS[r.choice(['wio', 'mashreq', 'enbd'])]
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'AE')
    c.channel = 'app_notification'
    months = r.choice([1, 3, 6, 12])
    mat = add_months(start, months)
    p = r.choice([5000, 10000, 20000, 50000, 100000]) * 100
    bps = fd_rate(r, b)
    st = r.choice(['d Mon Y', 'Mon d, Y'])
    c.exp['kind'] = 'opened'
    app = {'wio': 'Wio Personal', 'mashreq': 'Mashreq Neo', 'enbd': 'Liv.'}[b.key]
    c.frm = f'{app} <notifications@{b.dom}>'
    c.subject = f'{app}: notifications'
    c.body = (f'{app} • just now\nFixed Saving Space created\n{c.money("principal_minor", p, "AED", style=r.choice(["AED {w}", "AED {w}.{d}"]))} locked at '
              f'{c.rate(bps, 2)} until {c.date("matures_on", mat, st)}.\n\n{app} • 3h\nYou spent AED {r.randint(10, 300)}.{r.randint(10, 99)} at a grocery store\n\n'
              f'Issued by {c.bank(b, b.name)}')
    c.tag('app_digest', 'noise_items', 'no_fd_number')


def f_open_nre(c):
    r = c.rng
    b = pick_bank(r, 'IN', 'b')
    fcnr = r.random() < 0.45
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'AE')  # the NRI reads it in Dubai
    st = ds(c)
    cur = 'USD' if fcnr else 'INR'
    months = r.choice([12, 24, 36, 60])
    mat = add_months(start, months)
    p = principal(r, cur)
    bps = r.choice([425, 450, 475, 500, 525]) if fcnr else fd_rate(r, b)
    no = fdno(r, b)
    c.exp['kind'] = 'opened'
    kind = 'FCNR(B) Deposit' if fcnr else 'NRE Term Deposit'
    c.frm = sender(r, b, 'nri.services')
    c.subject = f'{kind} opened'
    c.body = (f'Dear {person(r)},\n\nYour {kind} with {c.bank(b)} has been opened by debit to your NRE savings account.\n\n'
              f'{kv([("Deposit no.", c.ref("last4", no)), ("Amount", c.money("principal_minor", p, cur)), ("Rate", c.rate(bps, 0)), ("Opened on", c.date("start_on", start, st)), ("Matures on", c.date("matures_on", mat, st)), ("Repatriable", "Yes")], r.choice(["colon", "pad", "dots"]))}\n\n'
              f'Interest on {"FCNR(B)" if fcnr else "NRE"} deposits is exempt from Indian income tax for non-residents.\n\n{b.name} | NRI Services')
    c.tag('nri', 'fcnr' if fcnr else 'nre')
    c.country = 'IN'


def f_renew_in(c):
    r = c.rng
    b = pick_bank(r, 'IN', 'bscn')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'IN')
    st = ds(c)
    months = r.choice([12, 12, 24, 36, 6])
    mat = add_months(start, months)
    old = r.choice([50000, 100000, 200000, 300000]) * 100 + r.randint(0, 99999) * 100 // 10
    bps = fd_rate(r, b)
    no = fdno(r, b)
    c.exp['kind'] = 'renewed'
    prev_mat = start
    rows = [('FD Number', c.ref('last4', no)), ('Renewed Amount', c.money('principal_minor', old, 'INR')),
            ('Renewal Date', c.date('start_on', start, st)), ('New Maturity Date', c.date('matures_on', mat, st)),
            ('Rate of Interest', c.rate(bps, r.randint(0, 3))), ('Period', tenure_words(r, months))]
    if r.random() < 0.5:
        rows.append(('Interest credited for previous term', money(r.randint(2000, 30000) * 100 + r.randint(0, 99), 'INR', r)))
        c.tag('two_amounts')
    c.frm = sender(r, b, 'alerts')
    c.subject = r.choice(['Your Fixed Deposit has been renewed', 'Auto-renewal of Term Deposit', f'FD {ref_mask(no, r)} renewed'])
    c.body = (f'Dear Customer,\n\nYour Fixed Deposit which matured on {fdate(prev_mat, st)} has been automatically renewed with {c.bank(b)} as per your standing instructions.\n\n'
              f'{kv(rows, r.choice(["colon", "pad", "pipe", "dots"]))}\n\nTo change the renewal instruction for the next term, visit NetBanking > Deposits.\n\n{b.name}')
    c.tag('auto_renew')


def f_renew_sms(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    b = pick_bank(r, country, 'bsc' if country == 'IN' else 'bi')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, country)
    c.channel = 'sms'
    st = r.choice(['dmy/', 'dmy-', 'd-Mon-yy', 'd-Mon-Y', 'dmy/yy'])
    months = r.choice([3, 6, 12, 24])
    mat = add_months(start, months)
    cur = 'INR' if country == 'IN' else 'AED'
    p = principal(r, cur) + (r.randint(1, 9999) * 100 if r.random() < 0.5 else 0)
    bps = fd_rate(r, b)
    no = fdno(r, b)
    c.exp['kind'] = 'renewed'
    c.frm = sms_from(r, b.sms, c.country) if country == 'IN' else b.sms
    ps = c.money('principal_minor', p, cur, style=r.choice([0, 1, 3]))
    if r.random() < 0.5:
        c.body = f'Your Deposit {c.ref("last4", ref_mask(no, r))} renewed for {ps} till {c.date("matures_on", mat, st)} @ {c.rate(bps, 0)}. -{c.bank(b)}'
    else:
        c.body = f'{c.bank(b)}: FD {c.ref("last4", ref_mask(no, r))} auto renewed on {c.date("start_on", start, st)}. Amt {ps}, ROI {c.rate(bps, 2)}, Mat dt {c.date("matures_on", mat, st)}.'
    c.subject = ''
    c.tag('auto_renew')


def f_renew_ae(c):
    r = c.rng
    b = pick_bank(r, 'AE', 'bi')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start, 'AE')
    st = ds(c)
    months = r.choice([1, 3, 6, 12])
    mat = add_months(start, months)
    p = principal(r, 'AED') + r.randint(0, 3000) * 100 + r.randint(0, 99)
    bps = fd_rate(r, b)
    no = fdno(r, b)
    c.exp['kind'] = 'renewed'
    w = 'profit' if b.lines == 'i' else 'interest'
    c.frm = sender(r, b)
    c.subject = 'Deposit rollover confirmation'
    t = table(['Deposit No', 'Principal (AED)', f'{w.title()} rate', 'Value date', 'Maturity'],
              [[c.ref('last4', no), money(p, 'AED', r, style='{w}.{d}'), f'{bps / 100:.2f}%', c.date('start_on', start, st), c.date('matures_on', mat, st)]],
              r.choice(['plain', 'pipe', 'stack']))
    c.exp['principal_minor'] = p
    c.ev['principal_minor'] = money(p, 'AED', r, style='{w}.{d}')
    c.exp['currency'] = 'AED'
    c.ev['currency'] = 'Principal (AED)'
    c.exp['rate_bps'] = bps
    c.ev['rate_bps'] = f'{bps / 100:.2f}%'
    c.body = (f'Dear Customer,\n\nYour deposit with {c.bank(b)} has been rolled over (principal and {w}) for a further {months} month(s).\n\n{t}\n\n'
              f'{footer_ae(r, b.name)}')
    c.tag('table', 'rollover')


def f_mat_credit_in(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    b = pick_bank(r, country, 'bscn' if country == 'IN' else 'bi')
    mat = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, mat + dt.timedelta(days=r.choice([0, 0, 1])), country)
    st = ds(c)
    cur = 'INR' if country == 'IN' else 'AED'
    p = principal(r, cur)
    bps = fd_rate(r, b)
    months = r.choice([12, 24, 36])
    ma = mat_amount(p, bps, months)
    no = fdno(r, b)
    c.exp['kind'] = 'matured'
    sb = f'XX{r.randint(1000, 9999)}'
    show_p = r.random() < 0.5
    c.frm = sender(r, b, 'alerts')
    c.subject = r.choice(['Fixed Deposit matured', 'Maturity proceeds credited', 'Your deposit has matured'])
    c.body = (f'Dear Customer,\n\nYour Fixed Deposit {c.ref("last4", no)} with {c.bank(b)} matured on {c.date("matures_on", mat, st)}.\n\n'
              + (f'Original deposit: {c.money("principal_minor", p, cur)}\n' if show_p else '')
              + f'Maturity proceeds: {c.money("maturity_amount_minor", ma, cur)}\nCredited to: Savings account {sb}\n'
              f'TDS deducted: {money(r.randint(0, 40) * 1000, cur, r)}\n\n'
              f'{(HINDI["fd_mat"] if country == "IN" else ARABIC["fd_mat"]) if r.random() < 0.4 else ""}\n\nWould you like to reinvest? Book a new deposit in 2 clicks.\n\n{b.name}')
    c.tag('two_accounts', 'tds')


def f_mat_sms(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    b = pick_bank(r, country, 'bsc' if country == 'IN' else 'bi')
    mat = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, mat, country)
    c.channel = 'sms'
    st = r.choice(['dmy/', 'dmy-', 'd-Mon-yy', 'dmy/yy', 'd-MON-Y'])
    cur = 'INR' if country == 'IN' else 'AED'
    ma = principal(r, cur) + r.randint(1000, 90000) * 100 // 10 + r.randint(0, 99)
    no = fdno(r, b)
    c.exp['kind'] = 'matured'
    sb = f'XX{r.randint(1000, 9999)}'
    lang = r.choice(['', 'bengali', 'hindi']) if country == 'IN' else r.choice(['', 'arabic'])
    pre = {'bengali': BENGALI['fd_mat'], 'hindi': HINDI['fd_mat'], 'arabic': ARABIC['fd_mat']}.get(lang, '')
    if lang:
        c.tag(lang, 'bilingual')
    c.frm = sms_from(r, b.sms, c.country) if country == 'IN' else b.sms
    c.subject = ''
    c.body = ((pre + '\n' if pre else '') +
              f'Your FD {c.ref("last4", ref_mask(no, r))} matured on {c.date("matures_on", mat, st)}. {c.money("maturity_amount_minor", ma, cur, style=r.choice([0, 2, 4]))} '
              f'credited to A/c {sb}. -{c.bank(b)}')
    c.tag('two_accounts')


def f_mat_notice(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    b = pick_bank(r, country, 'bscn' if country == 'IN' else 'bi')
    mat = rdate(r, D(2026, 10, 10), D(2027, 2, 15))
    c.received = at(r, mat - dt.timedelta(days=r.randint(5, 20)), country)
    st = ds(c)
    cur = 'INR' if country == 'IN' else 'AED'
    p = principal(r, cur)
    bps = fd_rate(r, b)
    ma = mat_amount(p, bps, 12)
    no = fdno(r, b)
    auto = r.random() < 0.5
    c.exp['kind'] = 'matured'
    if auto:
        c.exp['kind_alt'] = 'renewed'
    c.frm = sender(r, b)
    c.subject = 'Your Fixed Deposit is maturing soon'
    c.body = (f'Dear {person(r)},\n\nThis is to inform you that your deposit with {c.bank(b)} is due for maturity.\n\n'
              f'Deposit no.: {c.ref("last4", no)}\nPrincipal: {c.money("principal_minor", p, cur)}\nRate: {c.rate(bps, 0)}\n'
              f'Maturity date: {c.date("matures_on", mat, st)}\nMaturity value: {c.money("maturity_amount_minor", ma, cur)}\n\n'
              + ('As per your instruction the deposit will be auto renewed for the same period at the rate applicable on the maturity date.'
                 if auto else 'The proceeds will be credited to your linked account on the maturity date.')
              + f'\n\nTo change this, contact us before {fdate(mat - dt.timedelta(days=1), st)}.\n\n{b.name}')
    c.tag('notice', 'auto_renew' if auto else 'payout')


def f_close_premature(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    b = pick_bank(r, country, 'bscn' if country == 'IN' else 'bi')
    d = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, d, country)
    st = ds(c)
    cur = 'INR' if country == 'IN' else 'AED'
    p = principal(r, cur)
    open_d = d - dt.timedelta(days=r.randint(90, 500))
    no = fdno(r, b)
    pay = p + int(p * r.choice([0.02, 0.035, 0.05]))
    c.exp['kind'] = 'closed'
    rows = [('Deposit No.', c.ref('last4', no)), ('Date of opening', c.date('start_on', open_d, st)), ('Principal', c.money('principal_minor', p, cur)),
            ('Closure date', fdate(d, st)), ('Interest rate (contracted)', f'{fd_rate(r, b) / 100:.2f}%'),
            ('Penalty on premature withdrawal', f'{r.choice([0.5, 1.0])}%'), ('Net amount paid', money(pay, cur, r))]
    c.frm = sender(r, b, 'alerts')
    c.subject = r.choice(['Premature closure of Fixed Deposit', 'FD closed as requested', 'Deposit closure advice'])
    c.body = (f'Dear Customer,\n\nAs requested, your Fixed Deposit with {c.bank(b)} has been closed before maturity.\n\n{kv(rows, r.choice(["colon", "pad", "dots"]))}\n\n'
              f'The net amount has been credited to your account. Interest is paid at the rate for the period the deposit was held, less the penalty.\n\n{b.name}')
    c.tag('premature', 'two_amounts', 'two_dates')


def f_close_sms(c):
    r = c.rng
    country = r.choice(['IN', 'IN', 'AE'])
    c.country = country
    b = pick_bank(r, country, 'bsc' if country == 'IN' else 'bi')
    d = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, d, country)
    c.channel = 'sms'
    cur = 'INR' if country == 'IN' else 'AED'
    pay = principal(r, cur) + r.randint(100, 9999) * 100
    no = fdno(r, b)
    c.exp['kind'] = 'closed'
    sb = f'XX{r.randint(1000, 9999)}'
    c.frm = sms_from(r, b.sms, c.country) if country == 'IN' else b.sms
    c.subject = ''
    c.body = (f'Your FD {c.ref("last4", ref_mask(no, r))} has been closed on {fdate(d, r.choice(["dmy/", "dmy-", "d-Mon-yy"]))} and '
              f'{money(pay, cur, r)} credited to A/c {sb}. If not done by you, call us immediately. -{c.bank(b)}')
    c.tag('premature', 'two_accounts')


def f_coop(c):
    r = c.rng
    b = pick_bank(r, 'IN', 'c')
    start = rdate(r, D(2026, 9, 10), D(2026, 12, 27))
    c.received = at(r, start + dt.timedelta(days=r.randint(0, 2)), 'IN')
    st = r.choice(['dmy/', 'dmy.', 'dmy-'])
    months = r.choice([12, 24, 36, 61])
    mat = add_months(start, months)
    p = principal(r, 'INR')
    bps = r.choice([700, 725, 750, 775, 800])
    ma = mat_amount(p, bps, months)
    no = fdno(r, b)
    c.exp['kind'] = r.choice(['opened', 'renewed'])
    word = 'opened' if c.exp['kind'] == 'opened' else 'renewed'
    c.frm = sender(r, b, 'deposits')
    c.subject = f'Term Deposit {word} - {b.short}'
    c.body = (f'{c.bank(b, b.name.upper())}\n(Scheduled Bank)\n\nDear Member,\nYour term deposit has been {word} as below.\n\n'
              f'TD A/c No ......... {c.ref("last4", no)}\nAmount ............ {c.money("principal_minor", p, "INR", style="Rs.{i}.{d}")}\n'
              f'ROI ............... {c.rate(bps, 0)}\nFrom .............. {c.date("start_on", start, st)}\nTo ................ {c.date("matures_on", mat, st)}\n'
              f'Maturity Value .... {c.money("maturity_amount_minor", ma, "INR", style="Rs.{i}.{d}")}\n\n'
              'Deposits are insured by DICGC up to Rs. 5 lakh per depositor. Senior citizens get 0.50% extra.\nBranch Manager')
    c.tag('cooperative', 'dotted_leaders')


# ==========================================================================
# DEPOSITORY CAS STATEMENTS

NSDL_MON = ['JA', 'FB', 'MR', 'AP', 'MY', 'JN', 'JL', 'AG', 'SP', 'OT', 'NV', 'DC']


def isin_check(s11):
    digits = ''.join(str(int(ch, 36)) for ch in s11)
    total = 0
    for i, ch in enumerate(reversed(digits)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return str((10 - total % 10) % 10)


_ISINS = set()


def mk_isin(rng, kind, issuer=None):
    while True:
        r = rng
        al = 'ABCDEFGHJKLMNPQRSTUVWXYZ0123456789'
        if kind in ('ncd', 'bond', 'perp', 'taxfree'):
            body = 'INE' + (issuer or f'{r.randint(100, 999)}{r.choice("ABCDEFGHJKLMN")}') + ('07' if kind == 'ncd' else '08') + r.choice(al) + r.choice(al)
        elif kind == 'eq':
            body = 'INE' + (issuer or f'{r.randint(100, 999)}{r.choice("ABCDEFGHJKLMN")}') + '01' + r.choice('0123') + r.choice('0123456789')
        elif kind == 'mf':
            body = 'INF' + f'{r.randint(100, 999)}{r.choice("ABCDEFGHJK")}' + f'{r.randint(1, 99):02d}' + r.choice(al) + r.choice(al)
        elif kind in ('gsec', 'sgb', 'frb'):
            body = f'IN0020{r.randint(15, 25):02d}{r.randint(10, 999):03d}'
        elif kind == 'tbill':
            body = f'IN0020{r.choice(["26", "27"])}{r.choice("XYZ")}{r.randint(10, 99)}'
        elif kind == 'sdl':
            body = f'IN{r.choice(["15", "22", "29", "31", "33", "34", "36"])}20{r.randint(18, 25):02d}{r.randint(100, 999)}'
        body = body[:11]
        isin = body + isin_check(body)
        if isin not in _ISINS:
            _ISINS.add(isin)
            return isin


CORP = [('SHRIRAM FINANCE LIMITED', 'ncd'), ('MUTHOOT FINANCE LIMITED', 'ncd'), ('IIFL FINANCE LIMITED', 'ncd'),
        ('TATA CAPITAL LIMITED', 'bond'), ('BAJAJ FINANCE LIMITED', 'bond'), ('KOSAMATTAM FINANCE LIMITED', 'ncd'),
        ('NAVI FINSERV LIMITED', 'ncd'), ('EDELWEISS FINANCIAL SERVICES LIMITED', 'ncd'), ('REC LIMITED', 'bond'),
        ('POWER FINANCE CORPORATION LIMITED', 'bond'), ('NATIONAL HIGHWAYS AUTHORITY OF INDIA', 'taxfree'),
        ('INDIAN RAILWAY FINANCE CORPORATION LIMITED', 'taxfree'), ('HOUSING AND URBAN DEVELOPMENT CORPORATION LTD', 'taxfree'),
        ('NABARD', 'bond'), ('STATE BANK OF INDIA', 'perp'), ('BANK OF BARODA', 'perp'), ('CANARA BANK', 'perp'),
        ('PUNJAB NATIONAL BANK', 'perp'), ('UNION BANK OF INDIA', 'perp')]
SHORT = {'NATIONAL HIGHWAYS AUTHORITY OF INDIA': 'NHAI', 'INDIAN RAILWAY FINANCE CORPORATION LIMITED': 'IRFC',
         'HOUSING AND URBAN DEVELOPMENT CORPORATION LTD': 'HUDCO', 'POWER FINANCE CORPORATION LIMITED': 'PFC',
         'STATE BANK OF INDIA': 'SBI', 'BANK OF BARODA': 'BOB', 'PUNJAB NATIONAL BANK': 'PNB'}
STATES = [('MAHARASHTRA', 'MH'), ('TAMIL NADU', 'TN'), ('KARNATAKA', 'KA'), ('GUJARAT', 'GJ'), ('UTTAR PRADESH', 'UP'),
          ('WEST BENGAL', 'WB'), ('RAJASTHAN', 'RJ'), ('KERALA', 'KL')]
EQUITY = ['RELIANCE INDUSTRIES LIMITED', 'INFOSYS LIMITED', 'HDFC BANK LIMITED', 'ITC LIMITED', 'TATA MOTORS LIMITED',
          'INDIAN RAILWAY FINANCE CORPORATION LIMITED', 'REC LIMITED', 'LARSEN AND TOUBRO LIMITED', 'BHARAT ELECTRONICS LIMITED',
          'COAL INDIA LIMITED', 'STATE BANK OF INDIA']
FUNDS = ['BHARAT BOND ETF - APRIL 2030', 'NIPPON INDIA ETF GOLD BEES', 'SBI MAGNUM GILT FUND - DIRECT GROWTH',
         'ICICI PRUDENTIAL CORPORATE BOND FUND - DIRECT', 'NIPPON INDIA ETF NIFTY 50 BEES', 'HDFC GOLD ETF',
         'EDELWEISS BHARAT BOND ETF APRIL 2033']


def dcode(d, style):
    if style == 'nsdl':
        return f'{d.day:02d}{NSDL_MON[d.month - 1]}{d.year % 100:02d}'
    if style == 'mon':
        return f'{d.day:02d}{MON[d.month - 1].upper()}{d.year % 100:02d}'
    if style == 'dash':
        return f'{d.day:02d}-{MON[d.month - 1].upper()}-{d.year}'
    if style == 'dot':
        return f'{d.day:02d}.{d.month:02d}.{d.year}'
    return f'{d.day:02d}/{d.month:02d}/{d.year}'


def cas_holding(rng, sec, name_style, has_cols):
    """Returns (label, display) for one debt holding. has_cols: the layout
    prints coupon / maturity / face value columns."""
    r = rng
    lab = {}
    disp = {}
    if sec == 'corp':
        issuer, kind = r.choice(CORP)
        isin = mk_isin(r, kind)
        cpn = r.choice([715, 730, 745, 760, 775, 790, 800, 825, 850, 875, 890, 910, 925, 950, 975, 1000, 1025])
        if kind == 'taxfree':
            cpn = r.choice([728, 735, 749, 765, 830, 840, 850])
        fv = r.choice([1000, 1000, 100000, 1000000, 10000000]) * 100
        if kind == 'perp':
            fv = r.choice([1000000, 10000000]) * 100
        mat = None if kind == 'perp' else D(r.randint(2027, 2036), r.randint(1, 12), r.randint(1, 28))
        units = r.randint(5, 900) if fv <= 100000 else r.randint(1, 12)
        price_pct = r.uniform(0.94, 1.07)
        sn = SHORT.get(issuer, issuer.split()[0])
        lab.update(security='corporateBond')
        if kind == 'perp':
            nm = r.choice([f'{sn} {cpn / 100:.2f}% BASEL III AT1 PERPETUAL BONDS SR-{r.choice(["I", "II", "III", "IV"])}',
                           f'{issuer} SR {r.choice(["X", "XI", "XII"])} {cpn / 100:.2f} PERP BD', f'{sn} AT1 {cpn / 100:.2f}% PERPETUAL'])
            lab['perpetual'] = True
            lab['coupon_bps'] = cpn
        elif kind == 'taxfree':
            sty = r.choice(['dash', 'nsdl', 'year'])
            if sty == 'year':
                nm = f'{sn} {cpn / 100:.2f}% TAX FREE BONDS {mat.year}'
                lab['maturity_year'] = mat.year
            else:
                nm = f'{sn} {cpn / 100:.2f} TF BOND {dcode(mat, sty)}'
                lab['matures_on'] = mat.isoformat()
            lab['coupon_bps'] = cpn
        else:
            sty = r.choice([name_style, name_style, 'dot', 'year', 'none'])
            word = 'NCD' if kind == 'ncd' else r.choice(['BOND', 'BD', 'DEB'])
            if sty == 'year':
                nm = f'{cpn / 100:.2f}% {issuer} {word} {mat.year}'
                lab['maturity_year'] = mat.year
            elif sty == 'none':
                nm = f'{issuer} SEC RED {word} SR {r.randint(1, 9)} {cpn / 100:.2f}%'
            elif sty == 'dot':
                nm = f'{cpn / 100:.2f}% {issuer} {word} {dcode(mat, "dot")}'
                lab['matures_on'] = mat.isoformat()
            else:
                nm = f'{issuer} SR-{r.choice(["PPD", "B", "IV", "VII"])}{r.randint(1, 9)} {cpn / 100:.2f} {word} {dcode(mat, sty)}'
                lab['matures_on'] = mat.isoformat()
            lab['coupon_bps'] = cpn
        price = int(fv * price_pct)
    elif sec in ('gsec', 'sdl', 'tbill', 'frb'):
        lab['security'] = 'government'
        fv = 10000
        units = r.choice([100, 200, 500, 1000, 2000, 2500, 5000])
        isin = mk_isin(r, sec)
        if sec == 'tbill':
            mat = D(2027, r.randint(1, 9), r.randint(1, 28))
            days = r.choice([91, 182, 364])
            nm = r.choice([f'{days} DAY T-BILL {dcode(mat, "dash")}', f'{days} DTB {dcode(mat, "mon")}', f'GOI TBILL {days}D {dcode(mat, "dash")}'])
            lab['matures_on'] = mat.isoformat()
            price = int(fv * r.uniform(0.95, 0.995))
        elif sec == 'frb':
            y = r.randint(2028, 2035)
            nm = f'GOI FRB {y}'
            lab['maturity_year'] = y
            price = int(fv * r.uniform(0.99, 1.03))
        else:
            cpn = r.choice([668, 679, 701, 718, 726, 732, 738, 741, 745, 754, 762, 776, 788])
            mat = D(r.randint(2028, 2064), r.randint(1, 12), r.randint(1, 28))
            if sec == 'gsec':
                nm = r.choice([(f'{cpn / 100:.2f}% GOI {mat.year}', 'y'), (f'{cpn / 100:05.2f} GS {mat.year}', 'y'),
                               (f'GOI {cpn / 100:.2f}% {dcode(mat, "dash")}', 'd'), (f'{cpn / 100:.2f} GS {dcode(mat, "mon")}', 'd')])
            else:
                stn, stc = r.choice(STATES)
                nm = r.choice([(f'{cpn / 100:.2f}% {stn} SDL {mat.year}', 'y'), (f'{stc} SDL {cpn / 100:.2f} {mat.year}', 'y'),
                               (f'{cpn / 100:.2f}% SDL {stn} {dcode(mat, "dash")}', 'd')])
            nm, how = nm
            if how == 'y':
                lab['maturity_year'] = mat.year
            else:
                lab['matures_on'] = mat.isoformat()
            lab['coupon_bps'] = cpn
            price = int(fv * r.uniform(0.96, 1.08))
    else:  # sgb
        lab['security'] = 'goldBond'
        isin = mk_isin(r, 'sgb')
        units = r.randint(1, 60)
        fv = None
        price = r.randint(7200, 9800) * 100
        iss = r.randint(2017, 2024)
        sty = r.choice(['a', 'b', 'c', 'd'])
        if sty == 'a':
            y = iss + 8
            nm = f'SGB 2.50% {y} SR-{r.choice(["I", "II", "IV", "VI", "VIII"])}'
            lab['coupon_bps'] = 250
            lab['maturity_year'] = y
        elif sty == 'b':
            nm = f'SOVEREIGN GOLD BOND {iss}-{(iss + 1) % 100:02d} SERIES {r.choice(["I", "III", "V", "VII"])}'
        elif sty == 'c':
            y = iss + 8
            nm = f'2.50% GOLD BONDS {y} TR-{r.randint(1, 9)}'
            lab['coupon_bps'] = 250
            lab['maturity_year'] = y
        else:
            m = D(iss + 8, r.randint(1, 12), r.randint(1, 28))
            nm = f'SGB {m.strftime("%b").upper()}{m.year % 100:02d} {dcode(m, "dash")} 2.50%'
            lab['coupon_bps'] = 250
            lab['matures_on'] = m.isoformat()
    value = units * price
    lab.update(isin=isin, units=units, value_minor=value)
    if fv is not None:
        disp['fv'] = fv
    disp.update(name=nm, price=price, units=units, value=value, isin=isin)
    return lab, disp


def inr(minor, grouping='in', dec=True):
    whole, frac = divmod(minor, 100)
    g = group_in(whole) if grouping == 'in' else group_w(whole)
    return f'{g}.{frac:02d}' if dec else g


def cas_statement(rng, idx):
    r = rng
    dep = r.choice(['nsdl', 'cdsl'])
    layout = ['nsdl_cols', 'nsdl_wrap', 'cdsl_cols', 'pipe', 'stack', 'blocks', 'semicolon', 'paged', 'tabs', 'inline'][idx % 10]
    if layout.startswith('nsdl'):
        dep = 'nsdl'
    elif layout.startswith('cdsl'):
        dep = 'cdsl'
    sdate = r.choice([D(2026, 9, 30), D(2026, 10, 31), D(2026, 11, 30), D(2026, 12, 15)])
    grouping = 'w' if r.random() < 0.3 else 'in'
    nh = r.randint(3, 8)
    secs = [r.choice(['corp', 'corp', 'gsec', 'sdl', 'tbill', 'sgb', 'frb', 'corp']) for _ in range(nh)]
    has_cols = layout in ('nsdl_cols', 'nsdl_wrap', 'blocks', 'stack')
    hold = [cas_holding(r, s, 'nsdl' if dep == 'nsdl' else 'mon', has_cols) for s in secs]
    neq = r.randint(0, 6)
    nmf = r.randint(0, 3)
    eqs = []
    for nm in r.sample(EQUITY, neq):
        q = r.randint(5, 800)
        px = r.randint(150, 4500) * 100 + r.randint(0, 99)
        eqs.append(dict(isin=mk_isin(r, 'eq'), name=nm, units=q, price=px, value=q * px))
    mfs = []
    for nm in r.sample(FUNDS, nmf):
        q = round(r.uniform(10, 4000), 3)
        px = r.randint(10, 300) * 100 + r.randint(0, 99)
        mfs.append(dict(isin=mk_isin(r, 'mf'), name=nm, units=q, price=px, value=int(q * px)))
    # columns for coupon / maturity printed separately in some layouts
    for lab, d in hold:
        if layout in ('nsdl_cols', 'nsdl_wrap', 'blocks') and 'fv' in d:
            lab['face_value_minor'] = d['fv']
    holder = person(r).upper()
    boid = f'{r.randint(10**15, 10**16 - 1)}' if dep == 'cdsl' else f'IN{r.randint(300000, 309999)}{r.randint(10**7, 10**8 - 1)}'
    title = 'NSDL Consolidated Account Statement' if dep == 'nsdl' else 'CDSL Consolidated Account Statement (CAS)'
    period_from = sdate.replace(day=1)
    head = (f'{title}\nCAS ID: {r.randint(10**7, 10**8)}\n{holder}\n{r.randint(1, 99)} {r.choice(["MG Road", "Link Road", "Park Street"])}, '
            f'{r.choice(["Pune", "Kochi", "Chennai", "Kolkata"])} {r.randint(400001, 700099)}\nPAN: XXXXX{r.randint(1000, 9999)}X\n')
    st_line = r.choice([f'Statement for the period from {fdate(period_from, "d-Mon-Y")} to {fdate(sdate, "d-Mon-Y")}',
                        f'HOLDING STATEMENT AS ON {fdate(sdate, "dmy-")}', f'Holdings as on {fdate(sdate, "d Month Y")}',
                        f'Statement Date: {fdate(sdate, "dmy/")}'])
    money_s = lambda m: inr(m, grouping)
    out = [head, st_line, '']
    if dep == 'nsdl':
        out.append(f'NSDL Demat Account  DP ID: {boid[:8]}  Client ID: {boid[8:]}')
    else:
        out.append(f'CDSL Demat Account  BO ID: {boid}  DP: {r.choice(["ZERODHA BROKING LTD", "ICICI SECURITIES LTD", "HDFC SECURITIES LTD", "KOTAK SECURITIES LTD"])}')
    total = sum(d['value'] for _, d in hold) + sum(e['value'] for e in eqs) + sum(m['value'] for m in mfs)
    out.append(f'Total portfolio value: ₹ {money_s(total)}\n')

    def rows_of(items, kind):
        return items

    if layout in ('nsdl_cols', 'nsdl_wrap'):
        def sect(name, items, debt):
            if not items:
                return
            out.append(name)
            hdr = ['ISIN', 'Security', 'Face Value (₹)', 'No. of Units', 'Market Price (₹)', 'Value (₹)'] if debt else ['ISIN', 'Security', 'No. of Shares', 'Market Price (₹)', 'Value (₹)']
            rows = []
            for it in items:
                d = it[1] if debt else it
                nm = d['name']
                if layout == 'nsdl_wrap' and len(nm) > 26:
                    cut = nm.rfind(' ', 0, 26)
                    nm1, nm2 = nm[:cut], nm[cut + 1:]
                else:
                    nm1, nm2 = nm, None
                row = [d['isin'], nm1] + ([money_s(d['fv']) if 'fv' in d else '-'] if debt else []) + [f'{d["units"]:g}' if isinstance(d['units'], float) else str(d['units']), money_s(d['price']), money_s(d['value'])]
                rows.append(row)
                if nm2:
                    rows.append(['', nm2] + [''] * (len(hdr) - 2))
            out.append(table(hdr, rows, 'plain'))
            out.append('')
        sect('Equities (E)', eqs, False)
        sect('Corporate Bonds (C)', [h for h in hold if h[0]['security'] == 'corporateBond'], True)
        sect('Government Securities (G)', [h for h in hold if h[0]['security'] != 'corporateBond'], True)
        sect('Mutual Fund Folios (F) held in demat', mfs, False)
    elif layout == 'cdsl_cols':
        allr = [(e, False) for e in eqs] + [(h[1], True) for h in hold] + [(m, False) for m in mfs]
        r.shuffle(allr)
        hdr = ['ISIN', 'SECURITY', 'CURRENT BAL', 'FREE BAL', 'PLEDGE BAL', 'MARKET PRICE', 'VALUE']
        rows = [[d['isin'], d['name'], f'{d["units"]:.3f}', f'{d["units"]:.3f}', '0.000', money_s(d['price']), money_s(d['value'])] for d, _ in allr]
        out += ['HOLDINGS', table(hdr, rows, 'plain'), '']
    elif layout == 'pipe':
        hdr = ['ISIN', 'Security Name', 'Type', 'Qty', 'Rate', 'Value']
        rows = []
        for e in eqs:
            rows.append([e['isin'], e['name'], 'EQ', str(e['units']), money_s(e['price']), money_s(e['value'])])
        for lab, d in hold:
            t = {'corporateBond': 'BOND', 'government': 'GSEC', 'goldBond': 'SGB'}[lab['security']]
            rows.append([d['isin'], d['name'], t, str(d['units']), money_s(d['price']), money_s(d['value'])])
        for m in mfs:
            rows.append([m['isin'], m['name'], 'MF', f'{m["units"]:.3f}', money_s(m['price']), money_s(m['value'])])
        out += [table(hdr, rows, 'pipe'), '']
    elif layout == 'stack':
        out.append('YOUR HOLDINGS')
        for lab, d in hold:
            out += [d['isin'], d['name'], f'FV {money_s(d["fv"])}' if 'fv' in d else 'FV -', f'Qty {d["units"]}', f'Value ₹{money_s(d["value"])}']
            if 'fv' in d:
                lab['face_value_minor'] = d['fv']
        for e in eqs:
            out += [e['isin'], e['name'], f'Qty {e["units"]}', f'Value ₹{money_s(e["value"])}']
        for m in mfs:
            out += [m['isin'], m['name'], f'Units {m["units"]:.3f}', f'Value ₹{money_s(m["value"])}']
        out.append('')
    elif layout == 'blocks':
        for lab, d in hold:
            cp = lab.get('coupon_bps')
            out += [f'ISIN            : {d["isin"]}', f'Security        : {d["name"]}']
            if 'fv' in d:
                out.append(f'Face value      : ₹{money_s(d["fv"])}')
            out += [f'Holding (units) : {d["units"]}', f'Valuation (₹)   : {money_s(d["value"])}', '']
        out.append('Equity holdings')
        for e in eqs:
            out += [f'ISIN            : {e["isin"]}', f'Security        : {e["name"]}', f'Holding (units) : {e["units"]}', f'Valuation (₹)   : {money_s(e["value"])}', '']
        for m in mfs:
            out += [f'ISIN            : {m["isin"]}', f'Scheme          : {m["name"]}', f'Units           : {m["units"]:.3f}', f'Valuation (₹)   : {money_s(m["value"])}', '']
    elif layout == 'semicolon':
        out.append('Value;ISIN;Security;Quantity;Price')
        for d in [h[1] for h in hold] + eqs + mfs:
            out.append(f'{money_s(d["value"])};{d["isin"]};{d["name"]};{d["units"]};{money_s(d["price"])}')
        out.append('')
    elif layout == 'paged':
        items = [('D', h[1]) for h in hold] + [('E', e) for e in eqs] + [('F', m) for m in mfs]
        hdr = ['ISIN', 'Description', 'Balance', 'Value in Rs.']
        for i in range(0, len(items), 3):
            out.append(f'Page {i // 3 + 2} of {(len(items) + 2) // 3 + 1}')
            out.append(table(hdr, [[d['isin'], d['name'], f'{d["units"]}', money_s(d['value'])] for _, d in items[i:i + 3]], 'plain'))
            out.append(f'{title} | {holder} | continued\n')
    elif layout == 'tabs':
        out.append('ISIN\tSecurity\tQty\tMkt Price\tMkt Value')
        for d in eqs + [h[1] for h in hold] + mfs:
            out.append(f'{d["isin"]}\t{d["name"]}\t{d["units"]}\t{money_s(d["price"])}\t{money_s(d["value"])}')
        out.append('')
    else:  # inline
        out.append('Debt instruments held in your account:')
        for lab, d in hold:
            out.append(f'{d["units"]} units of {d["name"]} (ISIN {d["isin"]}) worth ₹{money_s(d["value"])}')
        if eqs:
            out.append('\nShares:')
            for e in eqs:
                out.append(f'{e["units"]} shares of {e["name"]} (ISIN {e["isin"]}) worth ₹{money_s(e["value"])}')
        if mfs:
            out.append('\nFund units:')
            for m in mfs:
                out.append(f'{m["units"]:.3f} units of {m["name"]} (ISIN {m["isin"]}) worth ₹{money_s(m["value"])}')
        out.append('')
    out.append('Note: Market prices are as available with the depository on the statement date. Bonds without a traded price are valued at face value.')
    out.append(r.choice(['This is a computer generated statement and does not require a signature.',
                         'For grievances write to relations@nsdl.example.invalid / complaints@cdsl.example.invalid']))
    labels = [h[0] for h in hold]
    names = {h[1]['isin']: h[1]['name'] for h in hold}
    return names, dict(depository=dep, statement_date=sdate.isoformat(), equities=len(eqs), funds=len(mfs),
                tags=[layout, dep, 'west' if grouping == 'w' else 'in'], holdings=labels), '\n'.join(out) + '\n'


# ==========================================================================
# NEGATIVES (close look-alikes; expect = null)


def neg(c, frm, subject, body, channel='email_plain'):
    c.frm, c.subject, c.body, c.channel = frm, subject, body, channel
    if c.received is None:
        c.received = at(c.rng, rdate(c.rng, D(2026, 9, 15), D(2026, 12, 28)), c.country)


def n_bank_promo_ins(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, sender(r, b, 'offers'), 'Protect your family from just ' + money(r.choice([20, 25, 30]) * 100, cur, r, style=0) + ' a day',
        f'Dear Customer,\n\nGet a {r.choice(["health insurance", "term plan", "family floater"])} with cover up to '
        f'{lakh_words(r.choice([50, 100]) * 100000 * 100, r) if cur == "INR" else money(r.choice([1000000, 2000000]) * 100, "AED", r)} through {b.short}. '
        f'Premium starts at {money(r.randint(400, 1200) * 100, cur, r)} per month. No medical tests up to age 45. Renew every year online.\n\n'
        'Insurance is the subject matter of solicitation. T&C apply.\n' + (footer_in(r, b.name) if cur == 'INR' else footer_ae(r, b.name)))
    c.tag('promo', 'insurance_upsell')


def n_loan_offer(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, sender(r, b, 'loans'), 'Pre-approved personal loan with free life cover',
        f'Congratulations! You are pre-approved for a personal loan of {money(r.randint(2, 40) * 50000 * 100, cur, r)} at {r.choice([10.49, 11.25, 6.99])}% p.a.\n'
        f'EMI from {money(r.randint(2000, 15000) * 100, cur, r)}. Credit life insurance cover included at no extra premium for the first year.\n'
        f'Offer valid till {fdate(rdate(r, D(2026, 12, 30), D(2027, 2, 28)), ds(c))}. Apply in the app.')
    c.tag('loan', 'insurance_word')


def n_expense_tool(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    tool = r.choice([('Zoho Expense', 'zohoexpense.com'), ('Expensify', 'expensify.com'), ('SAP Concur', 'concur.com')])
    ins = pick(r, c.country, 't')
    neg(c, f'{tool[0]} <notifications@{tool[1]}>', 'Expense report approved',
        f'Your expense report "Client visit {r.choice(["Riyadh", "Singapore", "London"])}" was approved by your manager.\n\n'
        f'Items:\n- Flight: {money(r.randint(800, 4000) * 100, cur, r)}\n- Hotel (3 nights): {money(r.randint(900, 3000) * 100, cur, r)}\n'
        f'- Travel insurance ({ins.short}): {money(r.randint(60, 400) * 100, cur, r)}\n\nReimbursement will be paid with your next salary.')
    c.tag('expense_tool', 'insurer_named')


def n_otp(c):
    r = c.rng
    ins = pick(r, c.country, r.choice(['m', 'h']))
    neg(c, sms_from(r, ins.sms, c.country), '', f'{r.randint(100000, 999999)} is your OTP to log in to {ins.short} customer portal for policy '
        f'{ref_mask(polno(r, ins), r)}. Valid for 10 minutes. Do not share it with anyone.', 'sms')
    c.tag('otp', 'policy_number')


def n_ooo(c):
    r = c.rng
    ins = pick(r, c.country, r.choice(['m', 'h', 'l']))
    who = person(r)
    neg(c, f'{who} <{who.split()[0].lower()}@{ins.dom}>', f'Automatic reply: Renewal of policy {polno(r, ins)}',
        f'Thank you for your email. I am out of the office until {fdate(rdate(r, D(2026, 12, 29), D(2027, 1, 10)), ds(c))} with limited access to email.\n'
        f'For urgent renewals, endorsements or claims please contact {r.choice(["the service desk", "my colleague"])} at service@{ins.dom}.\n\n{who}\nRelationship Manager, {ins.short}')
    c.tag('auto_reply')


def n_sip(c):
    r = c.rng
    amc = r.choice(['HDFC Mutual Fund', 'SBI Mutual Fund', 'ICICI Prudential Mutual Fund', 'Axis Mutual Fund', 'Parag Parikh Mutual Fund'])
    d = rdate(r, D(2026, 9, 15), D(2026, 12, 28))
    neg(c, f'{amc} <service@{amc.split()[0].lower()}mf.example.invalid>', 'SIP instalment processed',
        f'Dear Investor,\n\nYour SIP instalment of {money(r.choice([1000, 2000, 5000, 10000, 25000]) * 100, "INR", r)} in '
        f'{amc.replace(" Mutual Fund", "")} {r.choice(["Flexi Cap Fund", "Balanced Advantage Fund", "Life Insurance themed fund?"]).replace("?", "")} - Direct Growth '
        f'was processed on {fdate(d, ds(c))}. Units allotted: {r.uniform(5, 300):.3f} at NAV {r.uniform(20, 400):.4f}.\n'
        f'Folio: {r.randint(10**7, 10**8)}/{r.randint(10, 99)}. Next instalment: {fdate(add_months(d, 1), ds(c))}.\n\nMutual fund investments are subject to market risks.')
    c.country = 'IN'
    c.tag('sip')


def n_card_stmt(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    cur = 'INR' if c.country == 'IN' else 'AED'
    ins = pick(r, c.country, 'h')
    due = rdate(r, D(2026, 10, 1), D(2027, 1, 20))
    lines = [(fdate(due - dt.timedelta(days=r.randint(15, 40)), 'dmy/'), m, money(r.randint(20, 2000) * 100 + r.randint(0, 99), cur, r, style=0))
             for m in [r.choice(['AMAZON', 'NOON.COM', 'CARREFOUR', 'SWIGGY']), f'{ins.short.upper()} PREMIUM', r.choice(['UBER', 'CAREEM', 'SHELL'])]]
    neg(c, sender(r, b, 'estatement'), f'Your credit card statement for {MONTH[(due.month - 2) % 12]}',
        f'Dear Cardmember,\n\nYour statement is ready.\n\nTotal amount due: {money(r.randint(5000, 90000) * 100, cur, r)}\n'
        f'Minimum amount due: {money(r.randint(200, 3000) * 100, cur, r)}\nPayment due date: {fdate(due, ds(c))}\n\nRecent transactions:\n'
        + '\n'.join(f'{a}  {b_}  {m}' for a, b_, m in lines) + f'\n\nCard ending {r.randint(1000, 9999)}. Pay on time to avoid late fees.')
    c.tag('card_statement', 'insurer_txn')


def n_car_service(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    dealer = r.choice(['Kothari Hyundai', 'Popular Maruti', 'Al Futtaim Toyota', 'Arabian Automobiles Nissan', 'Trident Tata Motors'])
    neg(c, f'{dealer} <service@{dealer.split()[0].lower()}.example.invalid>', 'Your car is due for service',
        f'Dear {person(r)},\n\nYour {r.choice(CARS_IN if cur == "INR" else CARS_AE)} ({plate(c)}) is due for its {r.choice([10000, 20000, 40000])} km service '
        f'on or before {fdate(rdate(r, D(2027, 1, 1), D(2027, 2, 28)), ds(c))}. Estimated cost {money(r.randint(30, 300) * 100 * (10 if cur == "INR" else 1), cur, r)}.\n'
        'While you are here, ask us about renewing your motor insurance and extended warranty at the service desk.\n\nBook a slot online.')
    c.tag('car', 'service', 'insurance_word')


def n_travel_booking(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    al = r.choice(['IndiGo', 'Air India Express', 'Emirates', 'flydubai', 'Air Arabia', 'Akasa Air'])
    d = rdate(r, D(2026, 12, 30), D(2027, 3, 1))
    neg(c, f'{al} <bookings@{al.lower().replace(" ", "")}.example.invalid>', f'Booking confirmed - PNR {"".join(r.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(6))}',
        f'Your trip is confirmed.\n\nFlight: {al} {r.randint(100, 999)}  {fdate(d, "d Mon Y")}\nPassenger: {person(r)}\nTotal fare: {money(r.randint(40, 300) * 100 * (25 if cur == "INR" else 1), cur, r)}\n'
        f'Travel insurance: Not selected. Add trip protection from {money(r.randint(15, 60) * 100 * (10 if cur == "INR" else 1), cur, r)} before you fly.\n\nWeb check-in opens 48 hours before departure.')
    c.tag('travel_booking', 'insurance_word')


def n_newsletter(c):
    r = c.rng
    ins = pick(r, c.country, 'h')
    neg(c, sender(r, ins, 'newsletter'), r.choice(['5 things to check before your health policy renews', 'Your December wellness newsletter']),
        f'Hello from {ins.short}!\n\nThis month: how to choose the right sum insured, why a super top-up helps, and how cashless claims work.\n'
        f'Did you know? Renewing on time keeps your waiting period credits. Premium for a 30 year old starts at {money(r.randint(500, 900) * 100, "INR" if c.country == "IN" else "AED", r)}/month.\n\n'
        'Read more on our blog. You are receiving this because you subscribed to our newsletter. Unsubscribe.')
    c.tag('newsletter', 'renewal_word', 'premium_word')


def n_cashback(c):
    r = c.rng
    app = r.choice(['PhonePe', 'CRED', 'Amazon Pay', 'Paytm']) if c.country == 'IN' else r.choice(['Payit', 'e& money', 'Careem Pay'])
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, f'{app} <rewards@{app.lower().replace(" ", "").replace("&", "")}.example.invalid>', 'Cashback credited 🎉',
        f'Yay! {money(r.randint(10, 250) * 100, cur, r)} cashback has been added to your wallet for your recent insurance payment. '
        f'Use it before {fdate(rdate(r, D(2027, 1, 5), D(2027, 3, 1)), "d Mon Y")}.\n\nPay your next premium, bills and recharges on {app} to earn more.', r.choice(['email_plain', 'app_notification']))
    c.tag('cashback', 'premium_word')


def n_warranty(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    plan = r.choice(['Samsung Care+', 'AppleCare+', 'Croma Zip Care', 'Sharaf DG Extended Warranty', 'OneAssist Protection Plan'])
    neg(c, f'{plan.split()[0]} <support@{plan.split()[0].lower()}.example.invalid>', f'Your {plan} plan renews soon',
        f'Your {plan} for {r.choice(["iPhone 16 Pro", "Galaxy S25", "MacBook Air", "LG Washing Machine"])} (serial {r.randint(10**8, 10**9)}) '
        f'renews on {fdate(rdate(r, D(2027, 1, 1), D(2027, 3, 1)), ds(c))} for {money(r.randint(20, 150) * 100 * (10 if cur == "INR" else 1), cur, r)}. '
        'It covers accidental damage and breakdown. Cancel any time from your account.')
    c.tag('warranty', 'renewal_word')


def n_membership(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    m = r.choice([('Amazon Prime', 'amazon.example.invalid'), ('noon One', 'noon.example.invalid'), ('Fitness First', 'fitnessfirst.example.invalid'),
                  ('Spotify Premium', 'spotify.example.invalid'), ('LinkedIn Premium', 'linkedin.example.invalid'), ('YouTube Premium', 'youtube.example.invalid')])
    neg(c, f'{m[0]} <no-reply@{m[1]}>', f'Your {m[0]} membership renews on {fdate(rdate(r, D(2027, 1, 1), D(2027, 2, 15)), "d Mon Y")}',
        f'Hi {person(r).split()[0]},\n\nThis is a reminder that your {m[0]} membership will renew automatically and '
        f'{money(r.randint(9, 150) * 100 * (10 if cur == "INR" else 1), cur, r)} will be charged to your card ending {r.randint(1000, 9999)}.\n'
        'Your plan covers unlimited access. To cancel, go to Account > Membership.')
    c.tag('subscription', 'renewal_word', 'premium_word' if 'Premium' in m[0] else 'membership')


def n_emi(c):
    r = c.rng
    b = pick_bank(r, c.country, 'bn' if c.country == 'IN' else 'b')
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, sms_from(r, b.sms, c.country), '', f'EMI of {money(r.randint(2000, 45000) * 100, cur, r)} for loan a/c XX{r.randint(1000, 9999)} is due on '
        f'{fdate(rdate(r, D(2026, 12, 30), D(2027, 1, 31)), "dmy-")}. Keep sufficient balance to avoid charges. -{b.short}', 'sms')
    c.tag('loan', 'due_date')


def n_quote(c):
    r = c.rng
    ins = pick(r, c.country, r.choice(['m', 'h', 't']))
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, sender(r, ins, 'quotes'), 'Your insurance quote is ready',
        f'Hi {person(r).split()[0]},\n\nThanks for your enquiry. Here is your quote from {ins.short}:\n\nQuote no.: Q{r.randint(10**7, 10**8)}\n'
        f'Annual premium: {money(r.randint(500, 30000) * 100, cur, r)}\nQuote valid until: {fdate(rdate(r, D(2027, 1, 1), D(2027, 1, 31)), ds(c))}\n\n'
        'This is not a policy. Cover starts only after payment and policy issuance. Buy now to lock this price.')
    c.tag('quote', 'premium_word')


def n_abandoned(c):
    r = c.rng
    br = r.choice(BROKERS_IN if c.country == 'IN' else BROKERS_AE)
    ins = pick(r, c.country, 'm')
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, f'{br[0]} <hello@{br[1]}>', 'You left something behind',
        f'Your {ins.short} car insurance plan is still waiting for you at {money(r.randint(900, 20000) * 100, cur, r)}. '
        f'Prices may change after {fdate(rdate(r, D(2026, 12, 30), D(2027, 1, 10)), "d Mon Y")}. Complete your purchase in 2 minutes.', r.choice(['email_plain', 'whatsapp']))
    c.tag('cart', 'abandoned')


def n_claim_survey(c):
    r = c.rng
    ins = pick(r, c.country, 'h')
    neg(c, sender(r, ins, 'feedback'), 'How was your claim experience?',
        f'Dear Customer,\n\nYour recent claim with {ins.short} was closed. We would love to hear how it went.\n'
        'On a scale of 0 to 10, how likely are you to recommend us? It takes 1 minute.\n\n[ Take the survey ]')
    c.tag('survey', 'claim_word')


def n_how_to_claim(c):
    r = c.rng
    ins = pick(r, c.country, r.choice(['m', 'h']))
    neg(c, sender(r, ins, 'care'), 'How to file a claim in 3 easy steps',
        f'1. Intimate the claim within 48 hours on the {ins.short} app.\n2. Upload bills and reports.\n3. Track the status and get paid.\n\n'
        'Cashless claims at network hospitals are approved in as little as 1 hour. Keep your policy number handy.')
    c.tag('guide', 'claim_word', 'numbered_list')


def n_hospital_bill(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    ins = pick(r, c.country, 'h')
    h = r.choice(HOSP_IN if cur == 'INR' else HOSP_AE)
    neg(c, f'{h} <billing@{h.split()[0].lower()}.example.invalid>', 'Your invoice',
        f'Invoice no. INV-{r.randint(10**5, 10**6)}\nPatient: {person(r)}\nVisit date: {fdate(rdate(r, D(2026, 10, 1), D(2026, 12, 20)), ds(c))}\n'
        f'Consultation: {money(r.randint(3, 15) * 100 * (100 if cur == "INR" else 10), cur, r)}\nInsurance: {ins.short} (direct billing)\n'
        f'Patient share (co-pay): {money(r.randint(20, 100) * 100, cur, r)}\n\nThank you for choosing {h}.')
    c.tag('hospital', 'insurer_named')


def n_payslip(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, 'Payroll <payroll@acme.example.invalid>', f'Payslip for {MONTH[r.randint(8, 11)]} 2026',
        f'Gross salary: {money(r.randint(50, 400) * 1000 * 100, cur, r)}\nDeductions:\n  Provident fund: {money(r.randint(18, 50) * 100 * 10, cur, r)}\n'
        f'  Group medical insurance (parents top up): {money(r.randint(5, 30) * 100 * 10, cur, r)}\n  Professional tax: {money(20000, cur, r)}\n'
        f'Net pay: {money(r.randint(40, 300) * 1000 * 100, cur, r)}\n\nThis is a system generated payslip.')
    c.tag('payroll', 'premium_word')


def n_kyc(c):
    r = c.rng
    ins = pick(r, c.country, r.choice(['l', 'h']))
    neg(c, sender(r, ins, 'kyc'), 'Complete your KYC',
        f'Dear Customer,\n\nAs per regulatory guidelines, please update your KYC (PAN / Aadhaar / Emirates ID) with {ins.short} by '
        f'{fdate(rdate(r, D(2027, 1, 5), D(2027, 3, 31)), ds(c))}. You can do it online in 5 minutes.\n\nIgnore if already done.')
    c.tag('kyc')


def n_webinar(c):
    r = c.rng
    ins = pick(r, c.country, r.choice(['l', 'h']))
    neg(c, sender(r, ins, 'events'), 'Join our live session: Planning for retirement',
        f'Join {ins.short} experts on {fdate(rdate(r, D(2027, 1, 5), D(2027, 2, 1)), "Dow, d Mon Y")} at 7 PM. Topics: term cover, annuities and '
        'why you should review your policies every year. Register now, seats are limited.')
    c.tag('event')


def n_rta(c):
    c.country = 'AE'
    r = c.rng
    neg(c, 'RTA Dubai <noreply@rta.example.invalid>', 'Vehicle registration renewal reminder',
        f'Dear Customer,\n\nThe registration of vehicle {plate(c)} expires on {fdate(rdate(r, D(2027, 1, 1), D(2027, 2, 28)), "dmy/")}. '
        'Renew it through the RTA app after the technical test. A valid insurance policy is required for renewal.\n\nRoads and Transport Authority')
    c.tag('registration', 'insurance_word', 'renewal_word')


def n_puc(c):
    c.country = 'IN'
    r = c.rng
    neg(c, sms_from(r, 'VAHAN', c.country), '', f'PUC certificate of vehicle {plate(c)} expires on {fdate(rdate(r, D(2027, 1, 1), D(2027, 2, 28)), "dmy-")}. '
        'Renew at an authorised centre. Also check your insurance validity on Vahan. -MoRTH', 'sms')
    c.tag('puc', 'insurance_word')


def n_subscription(c):
    r = c.rng
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, 'GoDaddy <renewals@godaddy.example.invalid>', 'Your domain is set to auto-renew',
        f'{r.choice(["mybakery", "nairfamily", "pixelstudio"])}.com will auto-renew on {fdate(rdate(r, D(2027, 1, 1), D(2027, 3, 1)), "Mon d, Y")} '
        f'for {money(r.randint(9, 25) * 100 * (80 if cur == "INR" else 4), cur, r)}. Protection plan: Full Domain Protection included.')
    c.tag('domain', 'renewal_word')


def n_airline_claim(c):
    r = c.rng
    al = r.choice(['Emirates', 'IndiGo', 'Etihad Airways', 'Air India'])
    neg(c, f'{al} Baggage Services <baggage@{al.split()[0].lower()}.example.invalid>', 'Update on your baggage claim',
        f'Your delayed baggage claim reference DXB{r.choice("EKFZ")}{r.randint(10000, 99999)} has been approved. Interim expenses of '
        f'{money(r.randint(100, 900) * 100, "AED" if c.country == "AE" else "INR", r)} will be reimbursed to your card within 14 days.')
    c.tag('airline', 'claim_word')


def n_spam(c):
    r = c.rng
    neg(c, 'Policy Support <alert@secure-policy-renewal.example.invalid>', 'URGENT: your policy will be cancelled today',
        f'Your insurance policy will be cancelled in 24 hours due to a failed payment. Pay {money(r.randint(5, 50) * 100 * 10, "INR" if c.country == "IN" else "AED", r)} '
        'now at the link below to avoid losing cover. http://bit.example.invalid/renew-now')
    c.tag('spam', 'phishing')


def n_health_checkup(c):
    r = c.rng
    ins = pick(r, c.country, 'h')
    neg(c, sender(r, ins, 'wellness'), 'Your free annual health check-up is waiting',
        f'As a {ins.short} member you get a free health check-up every policy year. Book at a partner lab before '
        f'{fdate(rdate(r, D(2027, 1, 15), D(2027, 4, 30)), ds(c))}. Earn wellness points that can give you up to 10% off your renewal premium.')
    c.tag('wellness', 'renewal_word')


def n_illustration(c):
    c.country = 'IN'
    r = c.rng
    ins = pick(r, 'IN', 's')
    neg(c, sender(r, ins, 'sales'), 'Your benefit illustration',
        f'Dear {person(r)},\n\nAs discussed, here is the benefit illustration for {ins.short} {r.choice(["Guaranteed Income", "Smart Wealth", "Assured Savings"])} Plan.\n'
        f'Annual premium: {money(r.choice([50000, 100000, 150000]) * 100, "INR", r)} for 10 years\nIllustrated maturity at 8%: {money(r.randint(20, 40) * 100000 * 100, "INR", r)}\n\n'
        'This is an illustration, not a policy. Submit the proposal form and KYC to proceed.')
    c.tag('proposal', 'premium_word')


def n_open_enrolment(c):
    r = c.rng
    neg(c, 'Benefits Team <benefits@globex.example.invalid>', 'Open enrolment closes Friday',
        f'Reminder: the annual benefits open enrolment window closes on {fdate(rdate(r, D(2027, 1, 5), D(2027, 1, 20)), ds(c))}. '
        'Review your medical plan tier, add dependants and choose the optional dental and vision cover. No action means your current choices roll over.')
    c.tag('open_enrolment', 'employer')


# ---- deposit look-alikes


def d_rate_promo(c):
    r = c.rng
    b = pick_bank(r, c.country, 'bsn' if c.country == 'IN' else 'bi')
    neg(c, sender(r, b, 'offers'), 'FD rates just went up!',
        f'Earn up to {r.choice([7.5, 7.75, 8.1, 8.5, 4.25, 4.5])}% p.a. on Fixed Deposits with {b.short}. Senior citizens get an extra 0.50%.\n'
        f'Book a deposit of {money(r.choice([10000, 100000]) * 100, "INR" if c.country == "IN" else "AED", r)} or more for {r.choice([400, 444, 555, 18 * 30])} days. Offer valid till '
        f'{fdate(rdate(r, D(2027, 1, 1), D(2027, 2, 28)), ds(c))}.')
    c.tag('promo', 'rate_words')


def d_interest_cert(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'bs')
    neg(c, sender(r, b, 'statements'), 'Interest certificate for FY 2025-26',
        f'Dear Customer,\n\nPlease find attached the interest certificate for your deposit accounts for 01-04-2025 to 31-03-2026.\n'
        f'Total interest paid/accrued: {money(r.randint(5000, 150000) * 100 + r.randint(0, 99), "INR", r)}\nTDS deducted: {money(r.randint(0, 15000) * 100, "INR", r)}\n'
        f'Deposits covered: {r.randint(1, 5)} fixed deposit(s), {r.randint(0, 2)} recurring deposit(s).\n\n{b.name}')
    c.tag('tax', 'statement')


def d_15g(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'bsn')
    neg(c, sms_from(r, b.sms, c.country), '', f'Submit Form 15G/15H for FY 2026-27 for your FD {ref_mask(fdno(r, b), r)} to avoid TDS. Submit online via NetBanking. -{b.short}', 'sms')
    c.tag('tax', 'fd_number')


def d_tds_cert(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'b')
    neg(c, sender(r, b, 'tax'), 'Form 16A for Q2 FY 2026-27',
        f'TDS of {money(r.randint(500, 20000) * 100, "INR", r)} was deducted on interest from your term deposits for the quarter ended 30-09-2026. '
        'Form 16A is attached (password: your PAN in capitals and date of birth).')
    c.tag('tax')


def d_rd(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'bp')
    neg(c, sms_from(r, b.sms, c.country), '', f'RD instalment of {money(r.choice([1000, 2000, 5000, 10000]) * 100, "INR", r)} debited from A/c XX{r.randint(1000, 9999)} '
        f'to Recurring Deposit {ref_mask(fdno(r, b), r)} on {fdate(rdate(r, D(2026, 9, 15), D(2026, 12, 28)), "dmy-")}. -{b.short}', 'sms')
    c.tag('rd')


def d_loan_fd(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    neg(c, sender(r, b, 'offers'), 'Need funds? Take a loan against your Fixed Deposit',
        f'Why break your FD? Get up to 90% of your deposit value as an overdraft at just 1% above the FD rate, instantly in the app. '
        f'No processing fee till {fdate(rdate(r, D(2027, 1, 1), D(2027, 3, 1)), ds(c))}.')
    c.tag('loan', 'deposit_words')


def d_fd_card(c):
    r = c.rng
    b = pick_bank(r, c.country, 'bs')
    neg(c, sender(r, b, 'cards'), 'Get a credit card against your FD',
        f'Open a fixed deposit of {money(r.choice([10000, 20000, 25000]) * 100, "INR" if c.country == "IN" else "AED", r)} and get a secured credit card with a limit up to 90% of the deposit. '
        'Build your credit score while your FD keeps earning interest.')
    c.tag('secured_card', 'promo')


def d_ncd_ipo(c):
    c.country = 'IN'
    r = c.rng
    iss = r.choice(['Muthoot Fincorp', 'IIFL Finance', 'Kosamattam Finance', 'Indel Money', 'Shriram Finance'])
    neg(c, f'{r.choice(["Zerodha", "ICICIdirect", "HDFC Securities"])} <ipo@broker.example.invalid>', f'{iss} NCD issue opens today',
        f'{iss} public issue of secured NCDs opens {fdate(rdate(r, D(2026, 12, 30), D(2027, 1, 20)), "d Mon Y")}. Coupon up to {r.choice([9.75, 10.1, 10.5])}% p.a., '
        f'tenures 24 to 72 months, minimum application {money(1000000, "INR", r)}. Rated {r.choice(["CRISIL AA-", "ICRA A+"])}. Apply with UPI.')
    c.tag('ncd', 'promo')


def d_sweep(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    neg(c, sender(r, b, 'offers'), 'Earn FD rates on your savings with auto sweep',
        f'Activate auto sweep and balances above {money(r.choice([25000, 50000]) * 100, "INR" if c.country == "IN" else "AED", r)} move into a deposit automatically. '
        'Withdraw any time; it breaks in units of 1,000.')
    c.tag('sweep', 'promo')


def d_acct_statement(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, sender(r, b, 'estatements'), f'Your account statement for {MONTH[r.randint(8, 11)]} 2026',
        f'Opening balance: {money(r.randint(1000, 900000) * 100 + r.randint(0, 99), cur, r)}\nClosing balance: {money(r.randint(1000, 900000) * 100 + r.randint(0, 99), cur, r)}\n'
        f'Deposits linked to this account: {r.randint(1, 4)} (view in NetBanking)\nInterest credited: {money(r.randint(10, 3000) * 100 + r.randint(0, 99), cur, r)}\n\nStatement password: first 4 letters of your name + date of birth.')
    c.tag('statement', 'deposit_words')


def d_salary(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, sms_from(r, b.sms, c.country) if c.country == 'IN' else b.sms, '', f'Salary of {money(r.randint(5, 50) * 1000 * 100, cur, r)} credited to A/c XX{r.randint(1000, 9999)} on '
        f'{fdate(rdate(r, D(2026, 9, 25), D(2026, 12, 28)), "dmy-")} by ACME TECHNOLOGIES. Avl bal {money(r.randint(5, 900) * 1000 * 100, cur, r)}. -{b.short}', 'sms')
    c.tag('credit')


def d_nominee(c):
    r = c.rng
    b = pick_bank(r, c.country, 'bs')
    neg(c, sender(r, b, 'service'), 'Add a nominee to your deposits',
        f'Some of your accounts and fixed deposits with {b.short} have no nominee registered. Adding a nominee makes it easier for your family to claim the money. '
        'Update in the app under Profile > Nominee.')
    c.tag('service', 'deposit_words')


def d_gold_loan(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'bn')
    neg(c, sms_from(r, b.sms, c.country), '', f'Gold loan a/c {ref_mask(fdno(r, b), r)} interest of {money(r.randint(500, 9000) * 100, "INR", r)} due on '
        f'{fdate(rdate(r, D(2026, 12, 30), D(2027, 1, 31)), "dmy-")}. Renew the loan to avoid auction. -{b.short}', 'sms')
    c.tag('loan', 'renew_word')


def d_fd_otp(c):
    r = c.rng
    b = pick_bank(r, c.country, 'bs')
    neg(c, sms_from(r, b.sms, c.country) if c.country == 'IN' else b.sms, '', f'{r.randint(100000, 999999)} is the OTP to book a Fixed Deposit of '
        f'{money(principal(r, "INR" if c.country == "IN" else "AED"), "INR" if c.country == "IN" else "AED", r)} in {b.short} NetBanking. Do not share.', 'sms')
    c.tag('otp')


def d_abandoned(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 's')
    app = r.choice(['Stable Money', 'super.money', 'Groww'])
    neg(c, f'{app} <hello@{app.lower().replace(" ", "")}.example.invalid>', 'Your FD booking is incomplete',
        f'You were just one step away from earning {r.choice([8.25, 8.5, 9.1])}% on {money(r.choice([25000, 50000, 100000]) * 100, "INR", r)} with {b.short}. '
        'Complete the video KYC to book your FD. The rate is held for 24 hours.', r.choice(['email_plain', 'app_notification', 'whatsapp']))
    c.tag('abandoned', 'fintech')


def d_savings_rate(c):
    r = c.rng
    b = pick_bank(r, c.country, 'bs')
    neg(c, sender(r, b, 'notices'), 'Change in savings account interest rates',
        f'With effect from {fdate(rdate(r, D(2027, 1, 1), D(2027, 1, 15)), ds(c))}, the interest rate on savings balances above '
        f'{money(r.choice([100000, 500000]) * 100, "INR" if c.country == "IN" else "AED", r)} will be {r.choice([2.5, 2.75, 3.0])}% p.a. Fixed deposit rates are unchanged.')
    c.tag('rate_change')


def d_ppf(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'bp')
    neg(c, sender(r, b, 'alerts'), 'Deposit in your PPF account before 31 March',
        f'Deposit at least {money(50000, "INR", r)} in your PPF account {ref_mask(fdno(r, b), r)} in FY 2026-27 to keep it active. '
        f'PPF earns {r.choice([7.1])}% p.a., tax free. Matures after 15 years.')
    c.tag('ppf', 'deposit_words')


def d_bond_coupon(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'b')
    neg(c, sms_from(r, b.sms, c.country), '', f'A/c XX{r.randint(1000, 9999)} credited with {money(r.randint(500, 30000) * 100, "INR", r)} on '
        f'{fdate(rdate(r, D(2026, 9, 15), D(2026, 12, 28)), "dmy-")} by NEFT from {r.choice(["REC LTD COUPON", "NHAI INT", "IRFC TAX FREE BOND INT"])}. -{b.short}', 'sms')
    c.tag('coupon_credit')


def d_fmp(c):
    c.country = 'IN'
    r = c.rng
    amc = r.choice(['Nippon India Mutual Fund', 'ICICI Prudential Mutual Fund', 'Aditya Birla Sun Life Mutual Fund'])
    neg(c, f'{amc} <service@amc.example.invalid>', 'Maturity of Fixed Maturity Plan',
        f'Dear Investor,\n\nThe scheme {amc.replace(" Mutual Fund", "")} Fixed Term Plan Series {r.randint(10, 40)} ({r.randint(1000, 1200)} days) matured on '
        f'{fdate(rdate(r, D(2026, 9, 15), D(2026, 12, 28)), ds(c))}. Redemption proceeds of {money(r.randint(50, 900) * 1000 * 100 + r.randint(0, 99), "INR", r)} '
        f'were paid to your bank account. Folio {r.randint(10**7, 10**8)}.\n\nMutual fund investments are subject to market risks.')
    c.tag('mutual_fund', 'maturity_word')


def d_rent_deposit(c):
    c.country = 'AE'
    r = c.rng
    neg(c, f'{r.choice(["Betterhomes", "Allsopp & Allsopp", "Haus & Haus"])} <leasing@agency.example.invalid>', 'Security deposit refund',
        f'Dear Tenant,\n\nFollowing the move-out inspection of apartment {r.randint(101, 2405)}, your security deposit of {money(r.randint(5, 15) * 1000 * 100, "AED", r)} '
        f'less {money(r.randint(2, 15) * 100 * 10, "AED", r)} for repainting has been refunded by cheque dated {fdate(rdate(r, D(2026, 10, 1), D(2026, 12, 28)), "dmy/")}.')
    c.tag('rent', 'deposit_words')


def d_dewa(c):
    c.country = 'AE'
    r = c.rng
    neg(c, 'DEWA <noreply@dewa.example.invalid>', 'Refund of security deposit',
        f'Your DEWA account {r.randint(2000000000, 2999999999)} has been closed. The security deposit of {money(r.choice([2000, 4000]) * 100, "AED", r)} '
        'after final bill adjustment will be refunded to your IBAN within 10 working days.')
    c.tag('utility', 'deposit_words')


def d_cash_deposit(c):
    r = c.rng
    b = pick_bank(r, c.country, 'b')
    cur = 'INR' if c.country == 'IN' else 'AED'
    neg(c, sms_from(r, b.sms, c.country) if c.country == 'IN' else b.sms, '', f'Cash deposit of {money(r.randint(5, 200) * 100 * 100, cur, r)} at CDM {r.randint(1000, 9999)} '
        f'to A/c XX{r.randint(1000, 9999)} on {fdate(rdate(r, D(2026, 9, 15), D(2026, 12, 28)), "dmy/")} successful. -{b.short}', 'sms')
    c.tag('cash_deposit')


def d_trading_deposit(c):
    c.country = 'IN'
    r = c.rng
    br = r.choice(['Zerodha', 'Groww', 'Upstox', 'Angel One'])
    neg(c, f'{br} <funds@{br.lower().replace(" ", "")}.example.invalid>', 'Funds added to your account',
        f'{money(r.randint(5, 200) * 1000 * 100, "INR", r)} has been deposited to your {br} trading account via UPI on '
        f'{fdate(rdate(r, D(2026, 9, 15), D(2026, 12, 28)), "d Mon Y")}. Available margin updated.', r.choice(['email_plain', 'app_notification']))
    c.tag('broker', 'deposit_words')


def d_scam(c):
    r = c.rng
    neg(c, 'Bank Security <verify@kyc-update.example.invalid>', 'Your Fixed Deposit will be frozen',
        f'Dear customer your FD will be frozen today due to pending KYC. Update PAN now at http://kyc.example.invalid/fd to avoid penalty of '
        f'{money(r.randint(10, 50) * 100 * 100, "INR", r)}.', r.choice(['email_plain', 'sms']))
    c.tag('phishing')


def d_islamic_rates(c):
    c.country = 'AE'
    r = c.rng
    b = pick_bank(r, 'AE', 'i')
    neg(c, sender(r, b, 'notices'), 'Expected profit rates for this month',
        f'{b.short} announces expected profit rates on Wakala deposits: 3 months {r.choice([3.0, 3.25])}%, 6 months {r.choice([3.5, 3.75])}%, '
        f'12 months {r.choice([4.0, 4.25])}%. Minimum deposit AED 10,000. Rates are indicative and subject to change.')
    c.tag('islamic', 'rate_table')


def d_corp_fd_ad(c):
    c.country = 'IN'
    r = c.rng
    b = pick_bank(r, 'IN', 'n')
    neg(c, sender(r, b, 'marketing'), f'{b.short} FD: up to {r.choice([8.25, 8.6, 8.85])}% p.a.',
        f'Invest in {b.short} Fixed Deposit and earn assured returns. Tenure 12 to 60 months. Minimum {money(1500000, "INR", r)}. '
        f'Rated AAA. Calculate your maturity amount with our FD calculator: {money(100000 * 100, "INR", r)} grows to {money(r.randint(115, 150) * 1000 * 100, "INR", r)} in 36 months.')
    c.tag('promo', 'nbfc')


# ==========================================================================
# assembly

INS_POS = [
    (r_motor_in, 2, 'IN'), (r_health_in_html, 2, 'IN'), (r_lic_due, 2, 'IN'), (r_term_autodebit, 2, 'IN'), (r_sms_in, 3, 'IN'),
    (r_motor_ae, 2, 'AE'), (r_broker_ae_quotes, 2, 'AE'), (r_takaful_ae, 1, 'AE'), (r_home_ae, 1, 'AE'), (r_wa_bike, 2, 'IN'),
    (r_app_digest, 2, None), (r_offshore_usd, 1, 'AE'), (r_ci, 1, 'IN'), (r_pdf_notice, 1, 'IN'), (r_group_health, 1, None),
    (p_receipt_in, 2, 'IN'), (p_pdf_gst, 3, 'IN'), (p_lic_sms, 2, 'IN'), (p_bank_debit_sms, 2, 'IN'), (p_ae_card, 3, 'AE'),
    (p_takaful_instalment, 2, 'AE'), (p_life_receipt_table, 2, 'IN'), (p_broker_in, 2, 'IN'), (p_wa, 3, None), (p_offshore, 1, 'AE'),
    (p_gateway, 2, 'IN'), (p_pm_scheme, 1, 'IN'),
    (i_health_welcome, 3, 'IN'), (i_motor_aggregator, 2, 'IN'), (i_term, 2, 'IN'), (i_ae_motor_pdf, 3, 'AE'), (i_ae_health_visa, 2, 'AE'),
    (i_travel, 3, None), (i_home_ae, 1, 'AE'), (i_pa_bank, 1, 'IN'), (i_group_enrol, 1, 'IN'), (i_ulip, 2, 'IN'), (i_sms, 2, None),
    (i_wa, 2, 'IN'), (i_takaful_family, 1, 'AE'),
    (c_cashless_tpa, 2, 'IN'), (c_registered, 2, None), (c_settled_deductions, 3, None), (c_rejected, 2, None), (c_info, 2, None),
    (c_ae_motor, 2, 'AE'), (c_ae_health_paid, 2, 'AE'), (c_travel_foreign, 2, None), (c_sms, 3, None), (c_wa, 2, 'IN'), (c_app, 2, None),
    (c_reply_chain, 2, None),
    (e_cancel_sold, 3, None), (e_freelook, 2, 'IN'), (e_surrender, 3, 'IN'), (e_lapse, 3, None), (e_expired, 3, None),
    (e_maturity, 2, 'IN'), (e_visa_cancel, 2, 'AE'), (e_sms, 2, None),
]
INS_NEG = [
    (n_bank_promo_ins, 2), (n_loan_offer, 2), (n_expense_tool, 2), (n_otp, 2), (n_ooo, 2), (n_sip, 1), (n_card_stmt, 2),
    (n_car_service, 2), (n_travel_booking, 2), (n_newsletter, 2), (n_cashback, 2), (n_warranty, 2), (n_membership, 3), (n_emi, 1),
    (n_quote, 2), (n_abandoned, 1), (n_claim_survey, 1), (n_how_to_claim, 1), (n_hospital_bill, 2), (n_payslip, 1), (n_kyc, 1),
    (n_webinar, 1), (n_rta, 1), (n_puc, 1), (n_subscription, 1), (n_airline_claim, 1), (n_spam, 1), (n_health_checkup, 1),
    (n_illustration, 1), (n_open_enrolment, 1),
]
DEP_POS = [
    (f_open_in, 6, 'IN'), (f_open_sms_in, 5, 'IN'), (f_open_nbfc_pdf, 3, 'IN'), (f_open_post, 2, 'IN'), (f_open_fintech, 5, 'IN'),
    (f_open_ae, 5, 'AE'), (f_open_islamic, 3, 'AE'), (f_open_wio, 1, 'AE'), (f_open_nre, 2, 'IN'), (f_coop, 2, 'IN'),
    (f_renew_in, 7, 'IN'), (f_renew_sms, 5, None), (f_renew_ae, 3, 'AE'),
    (f_mat_credit_in, 7, None), (f_mat_sms, 7, None), (f_mat_notice, 6, None),
    (f_close_premature, 7, None), (f_close_sms, 4, None),
]
DEP_NEG = [
    (d_rate_promo, 3), (d_interest_cert, 1), (d_15g, 1), (d_tds_cert, 1), (d_rd, 1), (d_loan_fd, 1), (d_fd_card, 1), (d_ncd_ipo, 1),
    (d_sweep, 1), (d_acct_statement, 1), (d_salary, 1), (d_nominee, 1), (d_gold_loan, 1), (d_fd_otp, 2), (d_abandoned, 2),
    (d_savings_rate, 1), (d_ppf, 1), (d_bond_coupon, 1), (d_fmp, 2), (d_rent_deposit, 1), (d_dewa, 1), (d_cash_deposit, 2),
    (d_trading_deposit, 2), (d_scam, 2), (d_islamic_rates, 1), (d_corp_fd_ad, 1),
]


def forward(c):
    r = c.rng
    name = person(r)
    me = user_mail(r, name)
    orig = c.frm
    rd = D.fromisoformat(c.received[:10])
    hh = f'{r.randint(7, 21)}:{r.randint(10, 59)}'
    st = r.choice(['gmail', 'outlook', 'ios'])
    if st == 'gmail':
        hdr = (f'---------- Forwarded message ---------\nFrom: {orig}\nDate: {fdate(rd, "Dow, d Mon Y")} at {hh}\n'
               f'Subject: {c.subject}\nTo: <{me}>\n')
    elif st == 'outlook':
        hdr = (f'________________________________\nFrom: {orig}\nSent: {DOW[rd.weekday()]}, {MONTH[rd.month - 1]} {rd.day}, {rd.year} {hh} AM\n'
               f'To: {name} <{me}>\nSubject: {c.subject}\n')
    else:
        hdr = (f'Begin forwarded message:\n\nFrom: {orig}\nSubject: {c.subject}\nDate: {rd.day} {MONTH[rd.month - 1]} {rd.year} at {hh}:00 '
               f'{"GST" if c.country == "AE" else "IST"}\nTo: {me}\n')
    note = r.choice(['FYI', 'Please keep this for our records.', 'Forwarding for the file', 'see below', ''])
    c.body = f'{note}\n\n{hdr}\n{c.body}'
    c.subject = 'Fwd: ' + c.subject if st != 'outlook' else 'FW: ' + c.subject
    c.frm = f'{name} <{me}>'
    later = rd + dt.timedelta(days=r.randint(0, 4))
    c.received = c.received.replace(c.received[:10], later.isoformat(), 1)
    c.tag('forward', st)


def quote_reply(c):
    r = c.rng
    name = person(r)
    me = user_mail(r, name)
    rd = D.fromisoformat(c.received[:10])
    body = '\n'.join('> ' + l if l else '>' for l in c.body.split('\n'))
    c.body = (f'{r.choice(["Thanks, noted.", "Ok, will do this week.", "Received, thank you.", "Can you confirm this is correct?"])}\n\n'
              f'{name.split()[0]}\n\nOn {fdate(rd, "Dow, d Mon Y")} at {r.randint(8, 20)}:{r.randint(10, 59)}, {c.frm} wrote:\n{body}')
    c.subject = 'Re: ' + c.subject
    c.frm = f'{name} <{me}>'
    c.tag('quoted_reply')


def post(c):
    r = c.rng
    if c.channel == 'email_plain':
        x = r.random()
        if x < 0.07:
            forward(c)
        elif x < 0.10:
            quote_reply(c)
        if r.random() < 0.30:
            c.body = to_html(c.body, r, brand=c.frm.split('<')[0].strip(' "'))
            c.channel = 'email_html'
            c.tag('html', 'html_converted')
    if c.channel in ('email_plain', 'pdf_text', 'whatsapp', 'app_notification', 'sms'):
        c.tag('plain' if c.channel != 'sms' else 'sms')
    tz = '+05:30' if c.country == 'IN' else '+04:00'
    c.received = c.received[:-6] + tz


def run_all():
    master = random.Random(SEED)
    out = {'ins': [], 'dep': []}
    for group, sched, neg_sched in (('ins', INS_POS, INS_NEG), ('dep', DEP_POS, DEP_NEG)):
        made = []
        for fn, n, country in sched:
            for _ in range(n):
                c = Case(random.Random(master.random()), '', country or master.choice(['IN', 'AE']), 'email_plain', fn.__name__)
                fn(c)
                post(c)
                made.append((c, False))
        for fn, n in neg_sched:
            for _ in range(n):
                c = Case(random.Random(master.random()), '', master.choice(['IN', 'IN', 'AE']), 'email_plain', fn.__name__)
                fn(c)
                post(c)
                made.append((c, True))
        master.shuffle(made)
        out[group] = made
    return master, out


def case_json(c, negative, prefix, i):
    c.id = f'{prefix}{i:03d}'
    e = None if negative else dict(c.exp)
    return {
        'id': c.id,
        'source': c.template[2:] if negative else c.channel,
        'channel': c.channel,
        'template': c.template,
        'country': c.country,
        'from': c.frm,
        'subject': c.subject,
        'received_at': c.received,
        'tags': c.tags,
        'body': c.body,
        'expect': e,
    }


def main():
    master, out = run_all()
    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    evidence = {}
    meta = {'generator': 'tool/gen_fresh_heldout_15.py', 'seed': SEED,
            'note': 'Fifteenth fresh held-out batch. Synthetic mail; fake people and numbers. Label rules in the generator docstring.'}
    for group, prefix, fname in (('ins', 'ins15_', 'insurance.json'), ('dep', 'fd15_', 'deposit.json')):
        cases = []
        for i, (c, negative) in enumerate(out[group], 1):
            cj = case_json(c, negative, prefix, i)
            cases.append(cj)
            if not negative:
                evidence[c.id] = c.ev
        with open(os.path.join(OUT, fname), 'w', encoding='utf-8') as f:
            json.dump({'meta': meta, 'cases': cases}, f, ensure_ascii=False, indent=1)
            f.write('\n')
    crng = random.Random(master.random())
    samples = []
    for i in range(20):
        names, lab, text = cas_statement(crng, i)
        sid = f'cas15_{i + 1:03d}'
        evidence[sid] = names
        fn = f'cas/{sid}.txt'
        with open(os.path.join(OUT, fn), 'w', encoding='utf-8') as f:
            f.write(text)
        samples.append({'id': sid, **{k: lab[k] for k in ('depository', 'statement_date', 'equities', 'funds', 'tags')}, 'file': fn,
                        'holdings': lab['holdings']})
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'samples': samples}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    with open(os.path.join(OUT, 'evidence.json'), 'w', encoding='utf-8') as f:
        json.dump(evidence, f, ensure_ascii=False, indent=1)
        f.write('\n')
    print(f'insurance cases {len(out["ins"])}, deposit cases {len(out["dep"])}, cas {len(samples)}')


if __name__ == '__main__':
    main()
