#!/usr/bin/env python3
"""Seventeenth fresh held-out corpus for Pulse's mail readers (Dec 29 2026).

Writes test/fixtures/fresh_heldout_17:
  insurance.json   ~120 insurance positives + insurance look-alike negatives
  deposit.json     ~80 FD positives + FD look-alike negatives
  cas_labels.json  20 CDSL / NSDL CAS statements (text in cas/)

Written from general knowledge of real-world insurer, bank and depository
mail, WITHOUT reading the readers, their tests, any earlier held-out
generator / checker or any earlier batch's fixtures. Deterministic: seed
170261229. All people, policy numbers, deposit numbers, account numbers,
phone numbers and addresses are made up.

Label rules
-----------
Common: a label is set only when the mail (subject or body) prints it. A
field that is not printed is left out (null) and is not scored. Each label
carries its printed evidence in case['evidence'], which
tool/check_fresh_heldout_17.py re-reads from the mail text (whole word) and
re-parses independently.

Insurance (expect is null for a negative):
  kind           renewal_due | policy_issued | premium_paid | claim_update |
                 policy_ended (kind_alt where a mail is honestly both, e.g. a
                 renewal confirmation that also acknowledges the premium).
  insurer        the insurer (never the broker, bank, aggregator or TPA);
                 insurer_aliases are lower-case names any of which is right.
  policy_kind    only where the mail names the cover: health (incl. group
                 health, critical illness with alt other), life_term,
                 life_savings (ULIP, endowment, savings plan), motor (incl.
                 two wheeler), home, travel, other (personal accident with
                 alt health, cyber, pet).
  renews_on      renewal_due: the due / expiry date. policy_issued: the
                 period end. premium_paid: the next due date when printed.
  start_on       policy_issued only: the period start.
  paid_on        premium_paid only, when a payment date is printed.
  premium_minor  the total payable / paid (after tax) in minor units.
  currency       the currency of the labelled premium or claim amount.
  sum_insured_minor  when printed.
  policy_last4   last four characters of the policy number when printed.
  claim_status   submitted | info_requested | approved | paid | rejected.
  claim_amount_minor  approved / paid: the approved or settled amount;
                 submitted / info_requested / rejected: the amount claimed.
  end_reason     surrendered | cancelled | lapsed.

FD (expect is null for a negative):
  kind           opened | renewed | matured | closed. An advance renewal
                 notice is kind renewed with tag 'notice' (its figures are
                 the current term's).
  bank           the bank holding the deposit (a fintech app's partner bank,
                 never the app); bank_aliases lower case.
  country        AE / IN only where the bank is a national bank of that
                 country, or the mail says so; not for multinationals unless
                 stated.
  currency, principal_minor, rate_bps (7.25% = 725), start_on, matures_on
                 (printed maturity date; for a premature closure the
                 original maturity date when printed), maturity_amount_minor
                 (opened / renewed / notice: due at maturity; matured /
                 closed: amount paid out), last4 (deposit number, never the
                 funding or payout account).

CAS: one entry per labelled debt holding (corporateBond / government /
goldBond) with ISIN, units, value_minor (the printed market value), and
coupon_bps, face_value_minor, matures_on (exact date printed) or
maturity_year (only the year printed), perpetual where printed. Equities and
fund units are counted (equities, funds) but never labelled as holdings.
statement_date is the 'as on' / period-end date.
"""

import html as _html
import json
import os
import random
from datetime import date, timedelta

SEED = 170261229
R = random.Random(SEED)
OUT = os.path.join(os.path.dirname(__file__), '..', 'test', 'fixtures',
                   'fresh_heldout_17')

MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
          'August', 'September', 'October', 'November', 'December']
WD = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']


def pick(xs):
    return xs[R.randrange(len(xs))]


def chance(p):
    return R.random() < p


def iso(d):
    return d.isoformat() if d else None


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f'{n}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


DATE_STYLES = ['dmy_slash', 'dmy_dash', 'd_mon_y', 'd_mon_y_sp', 'month_d_y',
               'dth_month_y', 'iso', 'dmy_dot', 'dmonY', 'wd', 'd_month_y',
               'd_MON_y']


def fdate(d, style=None):
    style = style or pick(DATE_STYLES)
    m3 = MONTHS[d.month - 1][:3]
    if style == 'dmy_slash':
        return f'{d.day:02d}/{d.month:02d}/{d.year}'
    if style == 'dmy_dash':
        return f'{d.day:02d}-{d.month:02d}-{d.year}'
    if style == 'd_mon_y':
        return f'{d.day:02d}-{m3}-{d.year}'
    if style == 'd_mon_y_sp':
        return f'{d.day} {m3} {d.year}'
    if style == 'month_d_y':
        return f'{MONTHS[d.month - 1]} {d.day}, {d.year}'
    if style == 'dth_month_y':
        return f'{ordinal(d.day)} {MONTHS[d.month - 1]} {d.year}'
    if style == 'iso':
        return d.isoformat()
    if style == 'dmy_dot':
        return f'{d.day:02d}.{d.month:02d}.{d.year}'
    if style == 'dmonY':
        return f'{d.day:02d}{m3.upper()}{d.year}'
    if style == 'wd':
        return f'{WD[d.weekday()]}, {d.day} {m3} {d.year}'
    if style == 'd_month_y':
        return f'{d.day} {MONTHS[d.month - 1]} {d.year}'
    if style == 'd_MON_y':
        return f'{d.day:02d}-{m3.upper()}-{d.year}'
    raise ValueError(style)


def group_in(n):
    """Indian digit grouping of a non-negative integer."""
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


def money(minor, cur, style=None):
    """Printed amount for minor units in cur, in a varied real-world style."""
    whole, frac = divmod(minor, 100)
    dec = f'{frac:02d}'
    if cur == 'INR':
        style = style or pick(['rupee', 'rs_dot', 'inr_w', 'rs_slash',
                               'inr_in', 'rupee_sp', 'rs_nodec'])
        if style == 'rs_nodec' and frac:
            style = 'rupee'
        if style == 'rs_slash' and frac:
            style = 'rs_dot'
        return {
            'rupee': f'₹{group_in(whole)}.{dec}',
            'rupee_sp': f'₹ {group_in(whole)}.{dec}',
            'rs_dot': f'Rs. {group_in(whole)}.{dec}',
            'inr_w': f'INR {group_w(whole)}.{dec}',
            'inr_in': f'INR {group_in(whole)}.{dec}',
            'rs_slash': f'Rs.{group_in(whole)}/-',
            'rs_nodec': f'Rs {group_in(whole)}',
        }[style]
    if cur == 'AED':
        style = style or pick(['aed', 'dhs', 'aed_tight', 'aed_after',
                               'aed_nodec'])
        if style == 'aed_nodec' and frac:
            style = 'aed'
        return {
            'aed': f'AED {group_w(whole)}.{dec}',
            'dhs': f'Dhs. {group_w(whole)}.{dec}',
            'aed_tight': f'AED{whole}.{dec}',
            'aed_after': f'{group_w(whole)}.{dec} AED',
            'aed_nodec': f'AED {group_w(whole)}',
        }[style]
    if cur == 'USD':
        style = style or pick(['usd', 'dollar', 'usd_after'])
        return {'usd': f'USD {group_w(whole)}.{dec}',
                'dollar': f'US${group_w(whole)}.{dec}',
                'usd_after': f'{group_w(whole)}.{dec} USD'}[style]
    if cur == 'EUR':
        eu = f'{whole:,}'.replace(',', '.') + ',' + dec
        style = style or pick(['eur_sym', 'eur_after'])
        return {'eur_sym': f'€{eu}', 'eur_after': f'{eu} EUR'}[style]
    if cur == 'GBP':
        return f'£{group_w(whole)}.{dec}'
    if cur == 'SGD':
        return f'SGD {group_w(whole)}.{dec}'
    if cur == 'THB':
        return f'THB {group_w(whole)}.{dec}'
    raise ValueError(cur)


def lakh_words(minor):
    """'5 Lakh' style for whole lakh / crore rupee amounts, else None."""
    rupees = minor // 100
    if rupees % 10000000 == 0:
        c = rupees // 10000000
        return pick([f'₹{c} Crore', f'Rs {c} crore', f'INR {c} Cr'])
    if rupees % 100000 == 0:
        lk = rupees // 100000
        return pick([f'₹{lk} Lakh', f'Rs. {lk} Lakhs', f'{lk} lakh rupees',
                     f'INR {lk} lacs'])
    if rupees % 50000 == 0:
        lk = rupees / 100000
        return pick([f'₹{lk:.1f} Lakh', f'Rs {lk:.1f} lakh'])
    return None


def digits(n):
    return ''.join(str(R.randrange(10)) for _ in range(n))


def alnum(n):
    return ''.join(pick('ABCDEFGHJKLMNPQRSTUVWXYZ0123456789') for _ in range(n))


PEOPLE = ['Aarav Mehtani', 'Riya Kapadiya', 'Faisal Al Qasmi', 'Neha Iyengar',
          'Omar Haddadi', 'Priyanka Venkatraman', 'Sameer Bhagwat',
          'Layla Al Mansoori', 'Karthik Ramaswami', 'Zoya Merchant',
          'Imran Sheikhani', 'Ananya Bhattacharjee', 'Hamdan Al Ketbi',
          'Deepa Raghunathan', 'Vikram Solanki', 'Sara Fernandes',
          'Yusuf Patelia', 'Meera Nambiar', 'Rohan Deshmane', 'Aisha Rahmani']
USER_MAIL = ['pulse.tester.one@example.com', 'demo.household@example.net',
             'my.inbox.sample@example.org']


def person():
    return pick(PEOPLE)


def first(name):
    return name.split()[0]


# ---------------------------------------------------------------------------
# Wrappers: forward, reply, HTML shell, PDF text
# ---------------------------------------------------------------------------

def forward_wrap(frm, subject, body, sent):
    me = pick(USER_MAIL)
    note = pick(['', 'FYI - please add this.\n\n', 'pls track\n\n',
                 'Saving this for Pulse\n\n', 'see below\n\n'])
    hdr = pick([
        '---------- Forwarded message ---------\nFrom: {f}\nDate: {d}\n'
        'Subject: {s}\nTo: <{m}>\n\n',
        'Begin forwarded message:\n\nFrom: {f}\nSubject: {s}\nDate: {d}\n'
        'To: {m}\n\n',
        '-----Original Message-----\nFrom: {f}\nSent: {d}\nTo: {m}\n'
        'Subject: {s}\n\n',
    ])
    d = f'{WD[sent.weekday()]}, {sent.day} {MONTHS[sent.month - 1][:3]} ' \
        f'{sent.year} at {R.randrange(8, 20)}:{R.randrange(60):02d}'
    return me, 'Fwd: ' + subject if chance(0.7) else 'FW: ' + subject, \
        note + hdr.format(f=frm, d=d, s=subject, m=me) + body


def reply_wrap(frm, subject, body, sent):
    me = pick(USER_MAIL)
    top = pick(['Thanks, noted.', 'Received, thank you.',
                'Ok will check and revert.',
                'Thank you. Please share the soft copy as well.',
                'Noted with thanks.'])
    d = f'On {WD[sent.weekday()]}, {sent.day} {MONTHS[sent.month - 1][:3]} ' \
        f'{sent.year}, {R.randrange(8, 20)}:{R.randrange(60):02d} {frm} wrote:'
    quoted = '\n'.join('> ' + ln if ln else '>' for ln in body.split('\n'))
    return me, 'Re: ' + subject, f'{top}\n\nRegards\n{person()}\n\n{d}\n{quoted}'


HTML_FONTS = ['Arial, Helvetica, sans-serif', "'Segoe UI', Roboto, sans-serif",
              'Verdana, Geneva, sans-serif', 'Georgia, serif']


def html_shell(title, inner, preheader=None, footer=None):
    pre = ''
    if preheader:
        pre = ('<div style="display:none;max-height:0;overflow:hidden;'
               f'mso-hide:all">{_html.escape(preheader)}&nbsp;&zwnj;&nbsp;'
               '&zwnj;</div>')
    foot = footer or ('This is a system generated e-mail. Please do not reply. '
                      'To unsubscribe from marketing communication click here.')
    return (
        '<!DOCTYPE html><html><head><meta charset="utf-8">'
        f'<title>{_html.escape(title)}</title><style>td{{padding:6px 10px}}'
        '.hdr{background:#0b3d91;color:#fff}</style></head>'
        f'<body style="margin:0;font-family:{pick(HTML_FONTS)}">{pre}'
        '<table role="presentation" width="100%" cellpadding="0" '
        'cellspacing="0"><tr><td align="center">'
        '<table width="600" style="border:1px solid #e3e3e3">'
        f'<tr><td class="hdr"><img src="https://cdn.example.com/logo.png" '
        f'alt="{_html.escape(title)}" width="120"></td></tr>'
        f'<tr><td>{inner}</td></tr>'
        f'<tr><td style="font-size:11px;color:#888">{foot}</td></tr>'
        '</table></td></tr></table></body></html>'
    )


def html_kv_table(rows, style=None):
    style = style or pick(['kv', 'kv_th', 'header_row', 'kv_div'])
    if style == 'header_row':
        head = ''.join(f'<th style="background:#eef">{_html.escape(k)}</th>'
                       for k, _ in rows)
        vals = ''.join(f'<td>{_html.escape(v)}</td>' for _, v in rows)
        return (f'<table border="1" cellspacing="0"><tr>{head}</tr>'
                f'<tr>{vals}</tr></table>')
    if style == 'kv_th':
        return '<table>' + ''.join(
            f'<tr><th align="left">{_html.escape(k)}</th>'
            f'<td><b>{_html.escape(v)}</b></td></tr>' for k, v in rows
        ) + '</table>'
    if style == 'kv_div':
        return ''.join(
            f'<div style="display:flex"><span style="width:200px">'
            f'{_html.escape(k)}</span><span><strong>{_html.escape(v)}'
            f'</strong></span></div>' for k, v in rows)
    return '<table cellpadding="4">' + ''.join(
        f'<tr><td style="color:#555">{_html.escape(k)}</td>'
        f'<td style="font-weight:bold">{_html.escape(v)}</td></tr>'
        for k, v in rows) + '</table>'


def text_rows(rows, style=None):
    style = style or pick(['colon', 'colon_pad', 'dash', 'pipe', 'tab',
                           'gap', 'bullets', 'header_row'])
    if style == 'colon':
        return '\n'.join(f'{k}: {v}' for k, v in rows)
    if style == 'colon_pad':
        w = max(len(k) for k, _ in rows) + 2
        return '\n'.join(f'{k.ljust(w)}: {v}' for k, v in rows)
    if style == 'dash':
        return '\n'.join(f'{k} - {v}' for k, v in rows)
    if style == 'pipe':
        return '\n'.join(f'| {k} | {v} |' for k, v in rows)
    if style == 'tab':
        return '\n'.join(f'{k}\t{v}' for k, v in rows)
    if style == 'gap':
        w = max(len(k) for k, _ in rows) + 6
        return '\n'.join(f'{k.ljust(w)}{v}' for k, v in rows)
    if style == 'bullets':
        return '\n'.join(f'• {k}: {v}' for k, v in rows)
    if style == 'header_row':
        ks = [k for k, _ in rows]
        vs = [v for _, v in rows]
        ws = [max(len(k), len(v)) + 3 for k, v in rows]
        return (''.join(k.ljust(w) for k, w in zip(ks, ws)).rstrip() + '\n' +
                ''.join(v.ljust(w) for v, w in zip(vs, ws)).rstrip())
    raise ValueError(style)


def pdf_wrap(title, rows, prose, footer_name, att_name,
             terms='This document is subject to the terms of the policy '
             'wording. Kindly read the policy wording carefully.',
             city='IN'):
    """Text as a PDF-to-text tool prints it: page header, wide gaps, page
    footers, a hyphenated line break."""
    gap = ' ' * R.randrange(6, 18)
    lines = [f'[Attachment: {att_name}]', '', f'{footer_name.upper()}',
             f'{title}', '']
    half = (len(rows) + 1) // 2
    left, right = rows[:half], rows[half:]
    for i in range(half):
        a = f'{left[i][0]} : {left[i][1]}'
        b = f'{right[i][0]} : {right[i][1]}' if i < len(right) else ''
        lines.append((a.ljust(46) + gap + b).rstrip())
    lines += ['', *prose, '',
              f'Page 1 of {R.randrange(2, 5)}{gap}{footer_name} | '
              f'Regd. Office: {R.randrange(10, 400)}, Example Towers, ' +
              (f'Sample Road, Mumbai 4000{R.randrange(10, 99)}' if city == 'IN'
               else f'Example Street, PO Box {R.randrange(1000, 99999)}, '
               'Dubai, UAE'),
              '\f', 'Terms and Conditions', '1. ' + terms]
    return '\n'.join(lines)


# ---------------------------------------------------------------------------
# Snippets in other languages (bilingual lines, as real mails carry them)
# ---------------------------------------------------------------------------

LANG_LINES = {
    'hi': ['आपकी पॉलिसी से संबंधित जानकारी नीचे दी गई है।',
           'कृपया समय पर प्रीमियम का भुगतान करें।',
           'धन्यवाद, हम आपकी सेवा में सदैव तत्पर हैं।'],
    'ar': ['شكراً لاختياركم خدماتنا.', 'تفاصيل وثيقتكم أدناه.',
           'للاستفسار يرجى الاتصال بمركز خدمة العملاء.'],
    'gu': ['તમારી પોલિસીની વિગતો નીચે આપેલ છે.', 'આભાર, અમારી સેવા પસંદ કરવા બદલ.'],
    'ur': ['آپ کی پالیسی کی تفصیلات درج ذیل ہیں۔', 'شکریہ، ہماری خدمات کے لیے۔'],
}


def lang_line(lang):
    return pick(LANG_LINES[lang])


# ---------------------------------------------------------------------------
# Insurance
# ---------------------------------------------------------------------------

COVERS = {
    # key: (policy_kind, alt, printed names, claimable)
    'health': ('health', None, ['Health Insurance', 'Mediclaim Policy',
                                'Family Floater Health Insurance',
                                'Individual Health Policy'], True),
    'group_health': ('health', None, ['Group Health Insurance',
                                      'Group Mediclaim Policy',
                                      'Employee Group Medical Insurance'],
                     True),
    'ci': ('health', 'other', ['Critical Illness Insurance',
                               'Critical Illness Cover'], True),
    'pa': ('other', 'health', ['Personal Accident Insurance',
                               'Personal Accident Policy'], True),
    'motor': ('motor', None, ['Private Car Package Policy',
                              'Comprehensive Motor Insurance',
                              'Car Insurance', 'Motor Insurance'], True),
    'twowheeler': ('motor', None, ['Two Wheeler Package Policy',
                                   'Two Wheeler Insurance',
                                   'Bike Insurance'], True),
    'term': ('life_term', None, ['Term Insurance', 'Term Life Plan',
                                 'Term Plan'], False),
    'ulip': ('life_savings', None, ['ULIP', 'Unit Linked Insurance Plan'],
             False),
    'endow': ('life_savings', None, ['Endowment Plan', 'Savings Plan',
                                     'Guaranteed Savings Plan'], False),
    'travel': ('travel', None, ['Travel Insurance',
                                'Overseas Travel Insurance',
                                'Single Trip Travel Insurance'], True),
    'home': ('home', None, ['Home Insurance', 'Home Contents Insurance',
                            'Householder Package Policy'], True),
    'cyber': ('other', None, ['Cyber Insurance',
                              'Personal Cyber Protection Policy'], True),
    'pet': ('other', None, ['Pet Insurance', 'Pet Dog Insurance'], True),
}

# name, aliases, country, currency, domain, sms id, covers, plan names
INSURERS = [
    ('HDFC ERGO', ['hdfc ergo'], 'IN', 'INR', 'hdfcergo.example.in', 'HDFCEG',
     ['health', 'motor', 'twowheeler', 'travel', 'home', 'cyber'],
     ['Optima Secure', 'my:Optima', 'Home Shield']),
    ('ICICI Lombard', ['icici lombard'], 'IN', 'INR', 'icicilombard.example.in',
     'ICICIL', ['health', 'motor', 'twowheeler', 'travel', 'home', 'cyber'],
     ['Elevate', 'Complete Health Insurance', 'Bharat Griha Raksha']),
    ('Bajaj Allianz', ['bajaj allianz', 'bajaj allianz general',
                       'bajaj general'], 'IN', 'INR', 'bajajallianz.example.in',
     'BAJAJG', ['motor', 'health', 'pet', 'travel', 'home', 'pa'],
     ['Health Guard', 'Drive Smart', 'Travel Prime']),
    ('Tata AIG', ['tata aig'], 'IN', 'INR', 'tataaig.example.in', 'TATAIG',
     ['motor', 'health', 'travel', 'pa'], ['Medicare Premier', 'AutoSecure']),
    ('Digit', ['digit', 'go digit', 'digit insurance'], 'IN', 'INR',
     'godigit.example.in', 'GODIGT', ['motor', 'twowheeler', 'health', 'pet'],
     ['Digit Health Care Plus', 'Digit Car']),
    ('Acko', ['acko', 'acko general'], 'IN', 'INR', 'acko.example.in',
     'ACKOIN', ['motor', 'health'], ['Acko Platinum Health', 'Acko Car']),
    ('New India Assurance', ['new india assurance', 'new india'], 'IN', 'INR',
     'newindia.example.in', 'NIACLB', ['health', 'motor', 'home'],
     ['New India Mediclaim', 'Floater Mediclaim']),
    ('Star Health', ['star health', 'star health and allied'], 'IN', 'INR',
     'starhealth.example.in', 'STARHL', ['health', 'ci', 'pa', 'group_health'],
     ['Family Health Optima', 'Comprehensive', 'Young Star']),
    ('Niva Bupa', ['niva bupa', 'max bupa'], 'IN', 'INR', 'nivabupa.example.in',
     'NIVABP', ['health', 'ci'], ['ReAssure 2.0', 'Health Companion']),
    ('Care Health', ['care health', 'care health insurance'], 'IN', 'INR',
     'careinsurance.example.in', 'CAREHI', ['health', 'ci', 'travel'],
     ['Care Supreme', 'Care Advantage', 'Explore']),
    ('Aditya Birla Health', ['aditya birla health', 'aditya birla'], 'IN',
     'INR', 'adityabirla.example.in', 'ABHICL', ['health', 'group_health'],
     ['Activ One', 'Activ Health Platinum']),
    ('ManipalCigna', ['manipalcigna', 'manipal cigna'], 'IN', 'INR',
     'manipalcigna.example.in', 'MCIGNA', ['health', 'ci'],
     ['ProHealth Prime', 'Sarvah']),
    ('SBI General', ['sbi general'], 'IN', 'INR', 'sbigeneral.example.in',
     'SBIGEN', ['health', 'home', 'pa', 'motor'], ['Arogya Supreme',
                                                   'Griha Suraksha']),
    ('Future Generali', ['future generali'], 'IN', 'INR',
     'futuregenerali.example.in', 'FGIINS', ['pet', 'motor', 'health'],
     ['Pet Insurance Plan', 'Health Total']),
    ('LIC', ['lic', 'life insurance corporation', 'lic of india'], 'IN', 'INR',
     'licindia.example.in', 'LICIND', ['endow', 'term'],
     ['Jeevan Labh', 'New Jeevan Anand', 'Tech Term']),
    ('HDFC Life', ['hdfc life'], 'IN', 'INR', 'hdfclife.example.in', 'HDFCLF',
     ['term', 'ulip', 'endow'], ['Click 2 Protect Supreme', 'Click 2 Invest',
                                 'Sanchay Plus']),
    ('ICICI Prudential Life', ['icici prudential', 'icici pru',
                               'icici prudential life'], 'IN', 'INR',
     'iciciprulife.example.in', 'IPRULI', ['term', 'ulip'],
     ['iProtect Smart', 'Signature']),
    ('SBI Life', ['sbi life'], 'IN', 'INR', 'sbilife.example.in', 'SBILIF',
     ['ulip', 'term', 'endow'], ['Smart Wealth Builder', 'eShield Next',
                                 'Smart Platina Plus']),
    ('Axis Max Life', ['axis max life', 'max life'], 'IN', 'INR',
     'axismaxlife.example.in', 'MAXLIF', ['term', 'endow'],
     ['Smart Secure Plus', 'Smart Wealth Plan']),
    ('Tata AIA', ['tata aia'], 'IN', 'INR', 'tataaia.example.in', 'TATAIA',
     ['term', 'ulip'], ['Sampoorna Raksha Promise', 'Param Rakshak']),
    ('Daman', ['daman', 'national health insurance company'], 'AE', 'AED',
     'damanhealth.example.ae', 'DAMAN', ['health', 'group_health'],
     ['Enhanced Gold', 'Core', 'Premier']),
    ('Sukoon', ['sukoon', 'oman insurance'], 'AE', 'AED',
     'sukoon.example.ae', 'Sukoon', ['motor', 'home', 'health', 'travel'],
     ['Motor Comprehensive', 'Home Plus', 'TravelSmart']),
    ('ADNIC', ['adnic', 'abu dhabi national insurance'], 'AE', 'AED',
     'adnic.example.ae', 'ADNIC', ['motor', 'health', 'home', 'travel'],
     ['Motor Gold', 'Bayti Home', 'Travel Plus']),
    ('Orient Insurance', ['orient insurance', 'orient'], 'AE', 'AED',
     'orientinsurance.example.ae', 'ORIENT', ['motor', 'home', 'travel'],
     ['Motor Classic', 'Home Elite']),
    ('GIG Gulf', ['gig gulf', 'gig'], 'AE', 'AED', 'gig-gulf.example.ae',
     'GIGGulf', ['motor', 'health'], ['Smart Drive', 'Health Silver']),
    ('Salama', ['salama', 'islamic arab insurance'], 'AE', 'AED',
     'salama.example.ae', 'SALAMA', ['motor', 'health'],
     ['Takaful Motor', 'Family Takaful']),
    ('Takaful Emarat', ['takaful emarat'], 'AE', 'AED',
     'takafulemarat.example.ae', 'TKEmarat', ['health', 'term'],
     ['Ecare', 'Term Takaful']),
    ('Dubai Insurance', ['dubai insurance'], 'AE', 'AED', 'dubins.example.ae',
     'DubaiIns', ['motor', 'health'], ['Motor Premium', 'Medical Gold']),
    ('Watania International', ['watania', 'watania international'], 'AE',
     'AED', 'watania.example.ae', 'WATANIA', ['motor'], ['Takaful Car']),
    ('Abu Dhabi National Takaful', ['abu dhabi national takaful', 'adnt',
                                    'adntc'], 'AE', 'AED',
     'takaful.example.ae', 'ADNTC', ['health', 'motor'], ['Takaful Health']),
    ('MetLife', ['metlife'], 'AE', 'AED', 'metlife.example.ae', 'MetLife',
     ['term', 'pa'], ['Term Life Protector', 'Accident Shield']),
    ('Zurich International Life', ['zurich international life', 'zurich'],
     'AE', 'USD', 'zurich.example.com', 'ZURICH', ['endow'],
     ['Vista', 'Futura']),
    ('Allianz Care', ['allianz care', 'allianz'], 'AE', 'EUR',
     'allianzcare.example.com', 'ALLIANZ', ['health'], ['Care Base',
                                                         'Care Plus']),
    ('Friends Provident International', ['friends provident international',
                                         'friends provident', 'fpi'], 'AE',
     'GBP', 'fpinternational.example.com', 'FPI', ['endow'],
     ['Premier Advance', 'Global Wealth']),
]
INS_BY_NAME = {i[0]: i for i in INSURERS}

# Generic plan names (no cover word that could contradict the cover).
PLANS = {
    'health': ['Secure Plus', 'Family Floater Gold', 'Comprehensive Care',
               'Premier', 'Essential'],
    'group_health': ['Employee Benefit Plan A', 'Corporate Floater',
                     'Top-up Gold'],
    'ci': ['Shield 25', 'Protect Max'], 'pa': ['Guard Plus', 'Shield Basic'],
    'motor': ['Comprehensive Plus', 'Gold Cover', 'Zero Dep Plan',
              'Agency Repair Gold'],
    'twowheeler': ['Long Term Comprehensive', 'Standard Package'],
    'term': ['Protect Supreme', 'Smart Shield', 'Secure Life'],
    'ulip': ['Wealth Builder', 'Invest Plus', 'Growth Fund Plan'],
    'endow': ['Guaranteed Income', 'Wealth Plan', 'Futura', 'Vista'],
    'travel': ['Explorer', 'Schengen Basic', 'Worldwide Gold'],
    'home': ['Shield', 'Contents Plus', 'Bayti'],
    'cyber': ['Digital Shield', 'Sachet'], 'pet': ['Paw Care', 'Furry Friend'],
}

INTERMEDIARIES = {
    ('broker', 'IN'): [('Policybazaar', 'policybazaar.example.com', 'PLCYBZ'),
                       ('Turtlemint', 'turtlemint.example.com', 'TRTLMT'),
                       ('InsuranceDekho', 'insurancedekho.example.com',
                        'INSDKO'),
                       ('PolicyX', 'policyx.example.com', 'PLCYXX'),
                       ('RenewBuy', 'renewbuy.example.com', 'RNWBUY')],
    ('advisor', 'IN'): [('Ditto Insurance', 'joinditto.example.in', 'DITTOI')],
    ('bank', 'IN'): [('HDFC Bank', 'hdfcbank.example.net', 'HDFCBK'),
                     ('Axis Bank', 'axisbank.example.com', 'AXISBK'),
                     ('ICICI Bank', 'icicibank.example.com', 'ICICIB'),
                     ('State Bank of India', 'sbi.example.co.in', 'SBIINB')],
    ('tpa', 'IN'): [('Medi Assist', 'mediassist.example.in', 'MEDIAS'),
                    ('Paramount Health Services (TPA)', 'paramounttpa.example'
                     '.com', 'PHSTPA'),
                    ('MDIndia Health Insurance TPA', 'mdindia.example.com',
                     'MDINDA'),
                    ('Vidal Health TPA', 'vidalhealth.example.com', 'VIDALH'),
                    ('FHPL', 'fhpl.example.net', 'FHPLTP')],
    ('broker', 'AE'): [('Policybazaar.ae', 'policybazaar.example.ae',
                        'PBazaar'),
                       ('Yallacompare', 'yallacompare.example.com', 'YallaC'),
                       ('InsuranceMarket.ae', 'insurancemarket.example.ae',
                        'InsMkt')],
    ('bank', 'AE'): [('Emirates NBD', 'emiratesnbd.example.com', 'EmiratesNBD'),
                     ('ADCB', 'adcb.example.com', 'ADCB'),
                     ('Mashreq', 'mashreq.example.com', 'Mashreq'),
                     ('FAB', 'bankfab.example.com', 'FAB')],
    ('tpa', 'AE'): [('NAS Administration Services', 'nas.example.ae', 'NAS'),
                    ('NextCare', 'nextcare.example.ae', 'NextCare'),
                    ('MedNet UAE', 'mednet.example.ae', 'MedNet')],
}

# Bancassurance partners (the bank that sells and services the policy).
BANK_PARTNERS = {'HDFC ERGO': 'HDFC Bank', 'HDFC Life': 'HDFC Bank',
                 'ICICI Lombard': 'ICICI Bank',
                 'ICICI Prudential Life': 'ICICI Bank',
                 'Axis Max Life': 'Axis Bank', 'SBI Life': 'State Bank of India',
                 'SBI General': 'State Bank of India',
                 'Sukoon': 'Emirates NBD', 'MetLife': 'Emirates NBD',
                 'ADNIC': 'ADCB', 'Takaful Emarat': 'Mashreq',
                 'Zurich International Life': 'FAB'}

# Insurer -> TPA style fits only health covers.
TPA_COVERS = {'health', 'group_health'}


def policy_number(ins, cover):
    name, _, country = ins[0], ins[1], ins[2]
    life = cover in ('term', 'ulip', 'endow')
    if country == 'IN':
        if life:
            return pick([digits(8), digits(9), 'C' + digits(9),
                         f'{digits(2)}{alnum(2)}{digits(6)}'])
        return pick([
            f'P/{digits(6)}/01/{R.choice([2026, 2027])}/{digits(6)}',
            f'OG-{R.choice([26, 27])}-{digits(4)}-{digits(4)}-{digits(8)}',
            f'{digits(4)}/{digits(8)}/{digits(2)}/B{digits(5)}',
            f'{digits(2)}{digits(4)}{digits(4)}{digits(6)}',
            f'D{digits(9)}',
            f'{alnum(3)}{digits(10)}',
        ])
    if life:
        return pick([f'ZI{digits(7)}', f'{alnum(2)}{digits(8)}',
                     f'MLAE-{digits(8)}'])
    code = {'motor': 'MTR', 'health': 'HLT', 'group_health': 'GMC',
            'home': 'HOM', 'travel': 'TRV', 'pa': 'PAC'}.get(cover, 'GEN')
    return pick([
        f'P/01/{R.choice([2026, 2027])}/{code}/{digits(6)}',
        f'DXB-{code}-{R.choice([26, 27])}-{digits(7)}',
        f'{code[0]}C-{R.choice([2026, 2027])}-{digits(8)}',
        f'TKF/{code}/{R.choice([2026, 2027])}/{digits(6)}',
        f'{digits(3)}{alnum(1)}{digits(8)}',
    ])


def mask_ref(ref):
    tail = ref[-4:]
    return pick(['XXXXXX', 'xxxx', '******', '**** ']) + tail


def claim_number():
    return pick([f'CLM-{R.choice([2026, 2027])}-{digits(7)}',
                 f'RR-HS{R.choice([26, 27])}-{digits(8)}',
                 f'CL/{R.choice([2026, 2027])}/{digits(6)}',
                 f'{digits(10)}', f'MC{digits(8)}'])


def premium_range(cover, cur):
    if cur == 'INR':
        lo, hi = {
            'health': (11000, 58000), 'group_health': (3000, 15000),
            'ci': (4500, 19000), 'pa': (600, 3800), 'motor': (4200, 26000),
            'twowheeler': (900, 3200), 'term': (9000, 42000),
            'ulip': (50000, 200000), 'endow': (24000, 100000),
            'travel': (800, 5200), 'home': (1500, 8200), 'cyber': (500, 3000),
            'pet': (3000, 12500)}[cover]
    elif cur == 'AED':
        lo, hi = {
            'health': (900, 12500), 'group_health': (700, 4000),
            'motor': (850, 4600), 'home': (280, 1500), 'travel': (55, 650),
            'term': (1400, 6200), 'pa': (300, 1200)}.get(cover, (500, 3000))
    elif cur == 'USD':
        lo, hi = 3000, 24000
    elif cur == 'EUR':
        lo, hi = 3000, 9000
    else:
        lo, hi = 2400, 12000
    return R.randrange(lo, hi)


def sum_insured(cover, cur):
    if cur == 'INR':
        if cover in ('health', 'ci', 'group_health'):
            return pick([300000, 500000, 750000, 1000000, 1500000, 2500000,
                         5000000]) * 100
        if cover == 'term':
            return pick([5000000, 10000000, 15000000, 20000000]) * 100
        if cover in ('motor',):
            return R.randrange(320000, 1450000) * 100
        if cover == 'twowheeler':
            return R.randrange(38000, 140000) * 100
        if cover in ('ulip', 'endow'):
            return pick([500000, 1000000, 1250000, 2000000]) * 100
        if cover == 'pa':
            return pick([1000000, 2500000, 5000000]) * 100
        if cover == 'home':
            return pick([1000000, 2500000, 4000000]) * 100
        if cover == 'pet':
            return pick([25000, 50000, 100000]) * 100
        if cover == 'cyber':
            return pick([50000, 100000, 200000]) * 100
        return pick([5000000, 25000000]) * 100  # travel in INR rarely
    if cur == 'AED':
        if cover in ('health', 'group_health'):
            return pick([150000, 250000, 1000000, 5000000]) * 100
        if cover == 'motor':
            return R.randrange(38, 190) * 100000
        if cover == 'home':
            return pick([75000, 100000, 250000]) * 100
        if cover == 'term':
            return pick([500000, 1000000, 2000000]) * 100
        if cover == 'travel':
            return pick([200000, 500000]) * 100
        return pick([100000, 250000]) * 100
    return pick([100000, 250000, 500000]) * 100


def tax_rate(ins, cover):
    if ins[2] == 'IN':
        # Individual life and health cover is GST exempt from Sept 2025;
        # motor, home, travel, cyber, pet and group cover still carry 18%.
        if cover in ('term', 'ulip', 'endow', 'health', 'ci', 'pa'):
            return 0.0
        return 0.18
    if ins[3] == 'AED' and cover in ('motor', 'home', 'health', 'travel',
                                     'group_health', 'pa'):
        return 0.05
    return 0.0


ADDRESS_LINES = ['Flat 1204, Sample Residency, Sector 99, Example City 560999',
                 'Villa 17, Test Street 4, Example District, Dubai',
                 'Apt 803, Demo Tower, Example Marina, Dubai',
                 '22 Placeholder Lane, Fictional Nagar, Pune 411999',
                 'Office 5, Imaginary Plaza, Example Road, Abu Dhabi']

INS_DISCLAIMERS = [
    'Insurance is the subject matter of solicitation. For more details on '
    'risk factors, terms and conditions please read the sales brochure '
    'carefully before concluding a sale.',
    'IRDAI is not involved in activities like selling insurance policies, '
    'announcing bonus or investment of premiums. Public receiving such phone '
    'calls are requested to lodge a police complaint.',
    'Beware of spurious phone calls and fictitious / fraudulent offers.',
    'This e-mail and any files transmitted with it are confidential and '
    'intended solely for the addressee.',
    'Regulated by the Central Bank of the UAE. This message was sent from an '
    'unmonitored mailbox.',
    'In case of any query, call our 24x7 helpline 1800 000 0000 (toll free).',
]
CROSS_SELL = [
    'Did you know? You can now add your parents to your cover. Know more',
    'Download our app to track claims and renewals on the go.',
    'Refer a friend and get a voucher worth 500 on their first policy.',
    'Protect your home too: home insurance starting at a low price. Explore',
    'Rate us on the app store!',
]


class Ev:
    """Collects labels and their printed evidence."""

    def __init__(self):
        self.labels = {}
        self.evidence = {}

    def set(self, key, value, printed=None):
        self.labels[key] = value
        if printed is not None:
            self.evidence[key] = printed


def premium_block(ins, cover, cur, ms, total_label):
    """Premium (total after tax) with an optional tax breakdown. Returns
    (total_minor, total_str, rows)."""
    base = premium_range(cover, cur) * 100 + pick([0, 0, 0, 50, 25, 99])
    t = tax_rate(ins, cover)
    rows = []
    if t and chance(0.55):
        tax = round(base * t)
        total = base + tax
        tl = 'GST @18%' if ins[2] == 'IN' else 'VAT (5%)'
        if ins[2] == 'IN' and chance(0.4):
            half = tax // 2
            rows += [('Net Premium', money(base, cur, ms)),
                     ('CGST @9%', money(half, cur, ms)),
                     ('SGST @9%', money(tax - half, cur, ms))]
            total = base + half + (tax - half)
        else:
            rows += [(pick(['Net Premium', 'Basic Premium', 'Premium '
                            '(excl. tax)']), money(base, cur, ms)),
                     (tl, money(tax, cur, ms))]
        ts = money(total, cur, ms)
        rows.append((total_label, ts))
        return total, ts, rows
    ts = money(base, cur, ms)
    rows.append((total_label, ts))
    return base, ts, rows


def cover_word(cover):
    return pick(COVERS[cover][2])


def ins_facts(kind, cover, ins, via, inter, recv, country_lang):
    """Builds the facts of one insurance mail."""
    ev = Ev()
    cur = ins[3]
    ms = None  # money style chosen per call to money() unless fixed
    if chance(0.7):
        ms = {'INR': pick(['rupee', 'rs_dot', 'inr_w', 'inr_in', 'rupee_sp']),
              'AED': pick(['aed', 'dhs', 'aed_after', 'aed_tight']),
              'USD': pick(['usd', 'dollar', 'usd_after']),
              'EUR': pick(['eur_sym', 'eur_after']),
              'GBP': None}[cur]
    ds = pick(DATE_STYLES)
    holder = person()
    pk, pk_alt, _, _ = COVERS[cover]
    cw = cover_word(cover)
    named_cover = chance(0.85)
    plan = pick(PLANS[cover])
    pno = policy_number(ins, cover)
    masked = chance(0.25)
    pno_shown = mask_ref(pno) if masked else pno
    insurer = ins[0]
    rows, prose = [], []
    ev.set('kind', kind)
    ev.set('insurer', insurer)
    ev.labels['insurer_aliases'] = ins[1]
    if named_cover:
        ev.set('policy_kind', pk, cw)
        if pk_alt:
            ev.labels['policy_kind_alt'] = pk_alt
    show_pno = True if kind != 'claim_update' else chance(0.7)
    if show_pno:
        ev.set('policy_last4', pno_shown[-4:].upper(), pno_shown)
    pno_label = pick(['Policy No', 'Policy Number', 'Policy No.', 'Policy #',
                      'Certificate No', 'Policy Ref'])
    if cover in ('term', 'ulip', 'endow'):
        pno_label = pick(['Policy Number', 'Policy No.', 'Contract No'])
    out = dict(cur=cur, ms=ms, ds=ds, holder=holder, cw=cw if named_cover
               else 'insurance', plan=plan, pno=pno_shown if show_pno else None,
               insurer=insurer, ev=ev, rows=rows, prose=prose)
    life = cover in ('term', 'ulip', 'endow')

    def pr(k, v):
        rows.append((k, v))

    pr('Policyholder', holder) if chance(0.6) else None
    if show_pno:
        pr(pno_label, pno_shown)
    if chance(0.6):
        pr(pick(['Plan', 'Product', 'Plan Name']), plan)
    if named_cover:
        pr(pick(['Product Type', 'Line of Business', 'Cover', 'Policy Type']),
           cw)

    if kind == 'renewal_due':
        due = recv + timedelta(days=R.randrange(5, 46))
        dstr = fdate(due, ds)
        ev.set('renews_on', iso(due), dstr)
        due_label = pick(['Due Date', 'Renewal Due Date', 'Policy Expiry Date',
                          'Expiry Date', 'Date of Expiry'] if not life else
                         ['Premium Due Date', 'Due Date', 'Next Due Date'])
        pr(due_label, dstr)
        total_label = pick(['Renewal Premium', 'Total Premium Payable',
                            'Amount Payable', 'Premium Amount',
                            'Total Premium (incl. taxes)'])
        show_prem = chance(0.88)
        if show_prem:
            total, ts, prow = premium_block(ins, cover, cur, ms, total_label)
            rows.extend(prow)
            ev.set('premium_minor', total, ts)
            ev.set('currency', cur)
        if chance(0.55) and not life:
            si = sum_insured(cover, cur)
            sis = (lakh_words(si) if cur == 'INR' and chance(0.4) else None) \
                or money(si, cur, ms)
            pr(pick(['Sum Insured', 'Insured Value (IDV)' if cover in (
                'motor', 'twowheeler') else 'Sum Insured',
                'Annual Limit' if cur == 'AED' and cover == 'health'
                else 'Sum Insured']), sis)
            ev.set('sum_insured_minor', si, sis)
        elif life and chance(0.5):
            si = sum_insured(cover, cur)
            sis = money(si, cur, ms)
            pr('Sum Assured', sis)
            ev.set('sum_insured_minor', si, sis)
        lines = [
            f'Your {out["cw"]} with {insurer} is due for renewal on {dstr}. '
            'Renew now to keep your cover running without a break.',
            f'This is a gentle reminder that your policy expires on {dstr}. '
            'Please renew it on time to retain your renewal benefits.',
            f'The renewal of your {insurer} policy falls due on {dstr}.',
        ]
        if life:
            grace = due + timedelta(days=30)
            lines = [f'The premium for your {insurer} policy is due on {dstr}. '
                     f'A grace period is available till '
                     f'{fdate(grace, ds)}, after which the policy may lapse.',
                     f'Kindly pay your renewal premium on or before {dstr} to '
                     'keep your life cover active.']
        prose.append(pick(lines))
        if show_prem and chance(0.5):
            prose.append(f'Amount to be paid: {ev.evidence["premium_minor"]}.')
        if cover in ('motor', 'twowheeler') and chance(0.5):
            prose.append('Renew before expiry to avoid vehicle inspection and '
                         'keep your No Claim Bonus of 25%.')
        out['subject'] = pick([
            f'Renewal reminder: your {out["cw"]} expires on {dstr}',
            f'Your {insurer} policy is due for renewal',
            'Premium due reminder' + (f' | Policy {pno_shown}' if show_pno
                                      else ''),
            f'Action required: renew before {dstr}',
            'Don\'t let your cover lapse',
        ])
    elif kind == 'premium_paid':
        paid = recv - timedelta(days=R.randrange(0, 3))
        show_paid = chance(0.8)
        total_label = pick(['Amount Received', 'Premium Paid', 'Amount Paid',
                            'Total Amount', 'Premium Received'])
        if chance(0.5):
            pr('Receipt No', f'RCPT{digits(9)}')
        pstr = fdate(paid, ds)
        if show_paid:
            pr(pick(['Receipt Date', 'Payment Date', 'Date of Payment',
                     'Transaction Date']), pstr)
            ev.set('paid_on', iso(paid), pstr)
        total, ts, prow = premium_block(ins, cover, cur, ms, total_label)
        rows.extend(prow)
        ev.set('premium_minor', total, ts)
        ev.set('currency', cur)
        pr(pick(['Payment Mode', 'Mode of Payment']),
           pick(['UPI', 'Net Banking', 'Credit Card ending 4411',
                 'Debit Card', 'Auto debit (NACH)', 'Card ****9032']))
        if chance(0.45):
            nxt = paid.replace(year=paid.year + 1) - timedelta(
                days=0 if not life else 0)
            if life and chance(0.5):
                m = paid.month + pick([1, 3, 6])
                y = paid.year + (m - 1) // 12
                m = (m - 1) % 12 + 1
                nxt = date(y, m, min(paid.day, 28))
            ns = fdate(nxt, ds)
            pr(pick(['Next Due Date', 'Next Premium Due', 'Next Renewal Date']),
               ns)
            ev.set('renews_on', iso(nxt), ns)
        prose.append(pick([
            f'We have received your premium payment of {ts} towards your '
            f'{out["cw"]}. Thank you for choosing {insurer}.',
            f'Thank you! Your payment of {ts} has been successfully received.',
            f'This is to acknowledge receipt of {ts} towards the policy '
            'mentioned below.',
        ]) + (f' Payment received on {pstr}.' if show_paid and chance(0.3)
              else ''))
        out['subject'] = pick([
            'Premium payment received',
            f'Payment receipt for your {insurer} policy',
            'Thank you for your payment',
            'Premium Receipt' + (f' - {pno_shown}' if show_pno else ''),
            f'Your premium of {ts} is received',
        ])
    elif kind == 'policy_issued':
        start = recv + timedelta(days=R.randrange(-2, 11))
        renewal_conf = chance(0.35)
        if life:
            ss = fdate(start, ds)
            pr(pick(['Risk Commencement Date', 'Date of Commencement',
                     'Policy Start Date']), ss)
            ev.set('start_on', iso(start), ss)
            m = start.month + 12
            nxt = date(start.year + 1, start.month, min(start.day, 28))
            ns = fdate(nxt, ds)
            pr(pick(['Next Premium Due Date', 'Next Due Date']), ns)
            ev.set('renews_on', iso(nxt), ns)
            pr('Policy Term', f'{pick([10, 15, 20, 25, 30])} years')
            pr('Premium Payment Frequency', 'Yearly')
        else:
            end = date(start.year + 1, start.month, start.day) - \
                timedelta(days=1) if not (start.month == 2 and start.day ==
                                          29) else date(start.year + 1, 2, 28)
            if cover == 'travel':
                end = start + timedelta(days=R.randrange(6, 30))
            ss, es = fdate(start, ds), fdate(end, ds)
            ev.set('start_on', iso(start), ss)
            ev.set('renews_on', iso(end), es)
            if chance(0.5):
                pr('Period of Insurance', f'From {ss} to {es}')
            else:
                pr(pick(['Policy Start Date', 'Cover From', 'Start Date',
                         'Period From']), ss)
                pr(pick(['Policy End Date', 'Cover To', 'Expiry Date',
                         'Period To']), es)
        if chance(0.7):
            si = sum_insured(cover, cur)
            sis = (lakh_words(si) if cur == 'INR' and chance(0.35) else None) \
                or money(si, cur, ms)
            pr('Sum Assured' if life else pick(['Sum Insured',
                                               'Insured Value', 'Limit of '
                                               'Cover']), sis)
            ev.set('sum_insured_minor', si, sis)
        total, ts, prow = premium_block(ins, cover, cur, ms, pick(
            ['Total Premium', 'Premium (incl. taxes)', 'Total Premium Paid',
             'Gross Premium', 'Annual Premium']))
        rows.extend(prow)
        ev.set('premium_minor', total, ts)
        ev.set('currency', cur)
        if renewal_conf:
            ev.labels['kind_alt'] = 'premium_paid'
            prose.append(pick([
                f'Your {out["cw"]} has been successfully renewed. Thank you '
                'for your payment; the renewed policy schedule is attached.',
                f'Good news! Your {insurer} policy is renewed and your cover '
                'continues without a break.',
            ]))
            out['subject'] = pick(['Your policy has been renewed',
                                   'Renewal confirmation',
                                   f'{insurer}: renewal successful'])
        else:
            prose.append(pick([
                f'Congratulations! Your {out["cw"]} has been issued. Please '
                'find your policy schedule and terms attached.',
                f'Welcome to the {insurer} family. We are delighted to '
                'confirm that your policy is now active.',
                'Thank you for choosing us. Your policy documents are ready.',
            ]))
            out['subject'] = pick([
                'Your policy is issued',
                f'Welcome to {insurer} - policy documents enclosed',
                'Policy Schedule' + (f' {pno_shown}' if show_pno else ''),
                f'Your {out["cw"]} is now active',
            ])
    elif kind == 'claim_update':
        status = pick(['submitted', 'info_requested', 'approved', 'paid',
                       'rejected'])
        cno = claim_number()
        out['cno'] = cno
        ev.set('claim_status', status)
        rows.insert(0, (pick(['Claim No', 'Claim Number', 'Claim Ref',
                              'Claim ID']), cno))
        lo, hi = {'INR': (4500, 380000), 'AED': (350, 42000),
                  'EUR': (300, 9000), 'USD': (300, 9000),
                  'GBP': (300, 9000)}[cur]
        claimed = R.randrange(lo, hi) * 100 + pick([0, 0, 50, 75])
        cs = money(claimed, cur, ms)
        patient = pick([holder, person()])
        if cover in ('health', 'group_health', 'ci', 'pa'):
            pr('Patient Name', patient) if chance(0.6) else None
            pr('Hospital', pick(['Example Multispeciality Hospital',
                                 'Sample Care Clinic', 'Demo Medical Centre',
                                 'Fictional General Hospital']))
        elif cover in ('motor', 'twowheeler'):
            pr('Vehicle No', pick(['MH 12 AB 3456', 'KA 05 MN 7788',
                                   'Dubai P 45123', 'Sharjah 3 22981']))
            pr('Garage', pick(['Example Motors Workshop',
                               'Sample Auto Care LLC']))
        if status in ('submitted', 'info_requested', 'rejected'):
            pr(pick(['Amount Claimed', 'Claimed Amount', 'Claim Amount']), cs)
            ev.set('claim_amount_minor', claimed, cs)
            ev.set('currency', cur)
            if status == 'submitted':
                prose.append(pick([
                    f'We have registered your claim {cno} for {cs}. Our team '
                    'will review it and update you within 7 working days.',
                    f'Your claim intimation has been received and claim '
                    f'number {cno} has been allotted.',
                ]))
                out['subject'] = pick([f'Claim registered: {cno}',
                                       'Claim intimation acknowledged',
                                       'We have received your claim'])
            elif status == 'info_requested':
                if cover in ('motor', 'twowheeler', 'home'):
                    need = ('the repair estimate, photographs of the damage '
                            'and the police report')
                elif cover in ('travel',):
                    need = ('the boarding passes, the original bills and the '
                            'treating doctor\'s report')
                elif cover in ('cyber', 'pet'):
                    need = ('the incident report and the supporting '
                            'invoices')
                else:
                    need = ('the original discharge summary, the final bill '
                            'with break-up and pharmacy invoices')
                prose.append(pick([
                    f'To process your claim {cno}, we need the following '
                    f'documents: {need}. Please upload them within 15 days.',
                    f'Your claim {cno} is on hold pending documents. Kindly '
                    f'submit {need}.',
                ]))
                out['subject'] = pick([f'Documents required for claim {cno}',
                                       'Action needed on your claim',
                                       'Claim query raised - deficiency '
                                       'letter'])
            else:
                prose.append(pick([
                    f'We regret to inform you that your claim {cno} has been '
                    'repudiated as the loss falls under an exclusion of your '
                    'policy.',
                    f'After careful review, claim {cno} is rejected under '
                    'exclusion 4.2 of the policy wording.',
                ]))
                out['subject'] = pick([f'Claim {cno} - repudiation letter',
                                       'Update on your claim: not payable',
                                       'Claim rejected'])
        else:
            appr = claimed - R.randrange(0, claimed // 5 // 100 + 1) * 100
            aps = money(appr, cur, ms)
            if chance(0.6):
                pr('Amount Claimed', cs)
                if appr != claimed:
                    pr('Deductions', money(claimed - appr, cur, ms))
            ev.set('claim_amount_minor', appr, aps)
            ev.set('currency', cur)
            if status == 'approved':
                pr(pick(['Approved Amount', 'Amount Approved',
                         'Sanctioned Amount', 'Authorised Amount']), aps)
                prose.append(pick([
                    f'Your claim {cno} has been approved for {aps}. The '
                    'payment will be processed shortly.',
                    f'Cashless authorisation for {aps} has been approved for '
                    'the hospitalisation.',
                ]))
                out['subject'] = pick(['Claim approved', f'Claim {cno} '
                                       'approved', 'Cashless authorisation '
                                       'letter'])
            else:
                pdt = recv - timedelta(days=R.randrange(0, 3))
                pr(pick(['Amount Paid', 'Settled Amount', 'Net Amount Paid']),
                   aps)
                pr('UTR / Reference', f'UTR{digits(12)}' if cur == 'INR'
                   else f'FT{digits(10)}')
                pr('Payment Date', fdate(pdt, ds))
                prose.append(pick([
                    f'We are pleased to inform you that {aps} has been '
                    'credited to your bank account ending 7781 against claim '
                    f'{cno}.',
                    f'Your claim {cno} is settled. Settlement amount: {aps}.',
                ]))
                out['subject'] = pick(['Claim settled', 'Claim payment '
                                       'processed', f'Claim {cno}: amount '
                                       'credited'])
        if cover == 'travel' and chance(0.6):
            prose.append(f'Original expense in local currency: '
                         f'{money(R.randrange(2000, 60000) * 100, "THB")} '
                         '(converted at the rate on the date of loss).')
    elif kind == 'policy_ended':
        if life:
            reason = pick(['surrendered', 'lapsed', 'surrendered'])
        elif cover == 'health':
            reason = pick(['cancelled', 'lapsed'])
        else:
            reason = 'cancelled'
        ev.set('end_reason', reason)
        edt = recv - timedelta(days=R.randrange(0, 10))
        es = fdate(edt, ds)
        if reason == 'surrendered':
            sv = R.randrange(80000, 900000) * 100
            if cur != 'INR':
                sv = sv // 40
            pr('Surrender Date', es)
            pr('Surrender Value Paid', money(sv, cur, ms))
            prose.append(pick([
                'As requested, your policy has been surrendered and the '
                'surrender value has been credited to your registered bank '
                'account. The policy is now terminated.',
                'We confirm the surrender of your policy. All benefits under '
                'the policy cease from the date of surrender.',
            ]))
            out['subject'] = pick(['Policy surrender processed',
                                   'Confirmation of surrender',
                                   'Your surrender request is complete'])
        elif reason == 'cancelled':
            pr(pick(['Cancellation Effective Date', 'Cancelled w.e.f.',
                     'Date of Cancellation']), es)
            why = pick(['as requested by you (vehicle sold)',
                        'as requested under the free look provision',
                        'as per your request', 'due to non-receipt of '
                        'premium (cheque dishonoured)'])
            prose.append(f'Your policy has been cancelled {why}. Any refund '
                         'due will be credited to the original payment '
                         'method within 7 to 10 working days.')
            out['subject'] = pick(['Policy cancellation confirmation',
                                   'Your policy has been cancelled',
                                   'Cancellation of policy'])
        else:
            pr('Status', 'Lapsed / Terminated')
            pr('Date of Lapse', es)
            prose.append(pick([
                'Your policy has lapsed as the premium was not paid within '
                'the grace period, and the revival period has also ended. '
                'The policy stands terminated and no benefits are payable.',
                'We regret that your policy lapsed and can no longer be '
                'revived. The cover has ended permanently.',
            ] if life else [
                'Your policy was not renewed within the grace period and has '
                'lapsed. The cover has ended and the continuity benefits '
                '(waiting periods served) are lost.',
                'As the renewal premium was not received even after the '
                'grace period, your policy has lapsed and the cover has '
                'ended for good.',
            ]))
            out['subject'] = pick(['Policy lapsed - terminated',
                                   'Your policy has lapsed',
                                   'Important: policy terminated'])
    return out


SHORT_COVER = {'health': 'Health', 'group_health': 'Group Health',
               'ci': 'CI', 'pa': 'PA', 'motor': 'Motor',
               'twowheeler': 'Two Wheeler', 'term': 'Term', 'ulip': 'ULIP',
               'endow': 'Savings', 'travel': 'Travel', 'home': 'Home',
               'cyber': 'Cyber', 'pet': 'Pet'}


def sms_text(kind, F, ins, inter):
    ev = F['ev'].evidence
    p = F['pno'] or ''
    who = ins[0]
    cw = F['cw'] if F['ev'].labels.get('policy_kind') else 'policy'
    tail = pick([f' -{who}', f' - Team {who}', f' T&C. {who}',
                 f'. Call 1800 000 0000. {who}'])
    if kind == 'renewal_due':
        due = ev['renews_on']
        prem = ev.get('premium_minor')
        return pick([
            f'Dear Customer, your {who} {cw} Pol {p} is due for renewal on '
            f'{due}.' + (f' Premium {prem}.' if prem else '') +
            ' Renew now: https://ex.am/r/' + alnum(6) + tail,
            f'Reminder: Premium' + (f' of {prem}' if prem else '') +
            f' for {who} policy {p} ({cw}) due on {due}. Pay via app/UPI to '
            'avoid lapse.',
        ])
    if kind == 'premium_paid':
        prem = ev['premium_minor']
        paid = ev.get('paid_on')
        nxt = ev.get('renews_on')
        return (f'Thank you! Premium of {prem} recd for {who} {cw} Pol {p}' +
                (f' on {paid}' if paid else '') + '.' +
                (f' Next due {nxt}.' if nxt else '') +
                ' Receipt sent to your registered email.')
    if kind == 'policy_issued':
        return (f'Congrats! Your {who} {cw} policy {p} is issued.' +
                (f' Cover {ev["start_on"]} to {ev["renews_on"]}.'
                 if 'start_on' in ev and 'renews_on' in ev else '') +
                f' Premium {ev["premium_minor"]}. Policy copy emailed.' + tail)
    if kind == 'claim_update':
        st = F['ev'].labels['claim_status']
        amt = ev.get('claim_amount_minor', '')
        cno = F['cno']
        pol = f' under {who} Pol {p}' if p else f' ({who})'
        return {
            'submitted': f'Claim {cno}{pol} registered for {amt}. Track on '
                         'our app.',
            'info_requested': f'Claim {cno}{pol} for {amt}: documents '
                              'pending. Pls upload discharge summary & bills '
                              'within 15 days.',
            'approved': f'Claim {cno}{pol} approved for {amt}. Payment will '
                        'be processed shortly.',
            'paid': f'Claim {cno}{pol}: {amt} credited to your a/c XX7781 by '
                    'NEFT.',
            'rejected': f'Claim {cno}{pol} for {amt} is not admissible as per '
                        'policy terms. Letter sent to your email.',
        }[st] + tail
    reason = F['ev'].labels['end_reason']
    word = {'surrendered': 'surrendered', 'cancelled': 'cancelled',
            'lapsed': 'lapsed and the cover has ended'}[reason]
    return f'Your {who} {cw} policy {p} has been {word}.' + tail


def wa_text(kind, F, ins, inter):
    emo = {'renewal_due': '⏰', 'premium_paid': '✅', 'policy_issued': '🎉',
           'claim_update': '📋', 'policy_ended': 'ℹ️'}[kind]
    head = {'renewal_due': 'Renewal reminder', 'premium_paid':
            'Payment received', 'policy_issued': 'Your policy is ready',
            'claim_update': 'Claim update', 'policy_ended':
            'Policy status update'}[kind]
    lines = [f'Hi {first(F["holder"])} 👋', '',
             f'{emo} *{head}* from *{ins[0]}*', '']
    if inter:
        lines.insert(3, f'_Sent by {inter[0]} on behalf of {ins[0]}_')
    for k, v in F['rows']:
        lines.append(f'▪️ *{k}:* {v}')
    lines += [''] + F['prose'] + ['',
              pick(['👉 Tap *Renew Now* below', 'Reply *HELP* for assistance',
                    'Reply STOP to unsubscribe']),
              '[Renew Now]  [Talk to us]' if kind == 'renewal_due' else
              '[View details]']
    return '\n'.join(lines)


def digest_text(kind, F, ins, inter, app):
    ev = F['ev'].evidence
    p = F['pno'] or ''
    noise = ['Your weekly health score is ready. Take the 2 minute quiz.',
             'New blog: 5 things to check before buying term insurance.',
             'Refer & earn: invite friends and get rewards.',
             'Complete your KYC to unlock faster payouts.']
    noise += (['Tip: link your ABHA ID to speed up cashless claims.',
               'Market update: Sensex closed 212 points higher today.']
              if ins[2] == 'IN' else
              ['Tip: keep your Emirates ID handy for faster claims.',
               'Summer travel? Check your cover before you fly.'])
    cw = F['cw']
    if kind == 'renewal_due':
        ours = (f'{ins[0]} · {cw} {p} renews on {ev["renews_on"]}' +
                (f' · premium {ev["premium_minor"]}' if 'premium_minor' in ev
                 else ''))
    elif kind == 'premium_paid':
        ours = (f'{ins[0]} · premium {ev["premium_minor"]} received for '
                f'{cw} {p}' + (f' on {ev["paid_on"]}' if 'paid_on' in ev
                               else ''))
    elif kind == 'policy_issued':
        ours = (f'{ins[0]} · new {cw} {p} issued, cover {ev["start_on"]} to '
                f'{ev["renews_on"]}, premium {ev["premium_minor"]}')
    elif kind == 'claim_update':
        st = F['ev'].labels['claim_status'].replace('_', ' ')
        st = {'info requested': 'documents needed', 'paid': 'settled'}.get(
            st, st)
        ours = (f'{ins[0]} · claim {F["cno"]} {st}' +
                (f' · {ev["claim_amount_minor"]}' if 'claim_amount_minor' in ev
                 else '') + (f' · policy {p}' if p else ''))
    else:
        ours = (f'{ins[0]} · {cw} {p} {F["ev"].labels["end_reason"]}' +
                ' · cover has ended')
    items = R.sample(noise, 3)
    items.insert(R.randrange(0, 4), ours)
    head = pick([f'Your {app} updates', f'{app} daily digest',
                 f'Here is what happened on {app} today'])
    return head, (head + '\n\n' + '\n'.join(
        f'{i + 1}. {t}' for i, t in enumerate(items)) +
        f'\n\nOpen the {app} app to see more.\nManage notifications in '
        'Settings.')


def render_ins(kind, F, ins, via, inter, recv, channel, lang):
    """Returns from, subject, body, extra tags."""
    tags = []
    insurer = ins[0]
    rows, prose = F['rows'], F['prose']
    if inter:
        rows.insert(R.randrange(0, 2), (pick(['Insurer', 'Insurance Company',
                                              'Underwritten by', 'Insurer '
                                              'Name']), insurer))
        prose.insert(0, pick([
            f'We are writing on behalf of {insurer} regarding your policy.',
            f'Please find below an update on your {insurer} policy, managed '
            f'through {inter[0]}.',
            f'As your {"claims administrator (TPA)" if via == "tpa" else via}'
            f', we would like to update you about your {insurer} policy.',
        ]))
        frm_name, dom, sms_id = inter
    else:
        frm_name, dom, sms_id = insurer, ins[4], ins[5]
    box = pick(['noreply', 'customercare', 'alerts', 'service',
                'renewals' if kind == 'renewal_due' else 'communications',
                'claims' if kind == 'claim_update' else 'policyservicing'])
    frm = f'{frm_name} <{box}@{dom}>'
    greet = pick([f'Dear {F["holder"]},', f'Dear {first(F["holder"])},',
                  'Dear Customer,', f'Hello {first(F["holder"])},',
                  'Dear Valued Customer,', f'Dear Mr./Ms. {F["holder"]},'])
    sign = pick([f'Warm regards,\nTeam {insurer}',
                 f'Regards,\n{frm_name} Customer Service',
                 f'Sincerely,\n{insurer}', f'Thanks,\nTeam {frm_name}'])
    if inter and insurer not in sign and chance(0.6):
        sign += f'\n(on behalf of {insurer})'
    subject = F['subject']
    lang_txt = lang_line(lang) if lang else None
    if lang:
        tags.append('lang_' + lang)
    disc = pick(INS_DISCLAIMERS[:3] + INS_DISCLAIMERS[3:4] +
                INS_DISCLAIMERS[5:] if ins[2] == 'IN' else
                INS_DISCLAIMERS[3:5])
    if channel == 'sms':
        frm = f'{pick(["VM", "AD", "JM", "VK", "BZ", "AX"])}-{sms_id}' \
            if ins[2] == 'IN' else sms_id
        body = sms_text(kind, F, ins, inter)
        if lang_txt and chance(0.6):
            body = body + ' ' + lang_txt
        return frm, '', body, tags
    if channel == 'whatsapp':
        frm = f'{frm_name} (WhatsApp Business)'
        body = wa_text(kind, F, ins, inter)
        if lang_txt:
            body += '\n\n' + lang_txt
        return frm, '', body, tags
    if channel == 'app':
        app = inter[0] if inter else f'{insurer}'
        frm = f'{app} <notifications@{dom}>'
        subject, body = digest_text(kind, F, ins, inter, app)
        return frm, subject, body, tags
    if channel == 'pdf':
        att = pick(['Policy_Schedule.pdf', 'Premium_Receipt.pdf',
                    'Renewal_Notice.pdf', 'Claim_Letter.pdf',
                    'Cancellation_Endorsement.pdf'])
        att = {'renewal_due': 'Renewal_Notice', 'premium_paid':
               'Premium_Receipt', 'policy_issued': 'Policy_Schedule',
               'claim_update': 'Claim_Status_Letter', 'policy_ended':
               'Endorsement'}[kind] + f'_{digits(6)}.pdf'
        title = {'renewal_due': 'RENEWAL NOTICE', 'premium_paid':
                 'PREMIUM RECEIPT', 'policy_issued': 'POLICY SCHEDULE',
                 'claim_update': 'CLAIM STATUS LETTER',
                 'policy_ended': 'ENDORSEMENT / POLICY STATUS'}[kind]
        intro = f'{greet}\n\nPlease find attached the document for your ' \
            f'policy.\n\n{sign}\n\n'
        body = intro + pdf_wrap(title, rows, prose, insurer if not inter
                                else f'{insurer} (via {frm_name})', att,
                                city=ins[2])
        if lang_txt:
            body += '\n' + lang_txt
        return frm, subject, body, tags
    if channel == 'html':
        paras = ''.join(f'<p>{_html.escape(t)}</p>' for t in prose)
        table = html_kv_table(rows)
        cross = f'<p style="color:#0a7">{_html.escape(pick(CROSS_SELL))}</p>' \
            if chance(0.4) else ''
        lt = f'<p dir="auto">{_html.escape(lang_txt)}</p>' if lang_txt else ''
        order = pick(['pt', 'tp'])
        mid = paras + table if order == 'pt' else table + paras
        inner = (f'<p>{_html.escape(greet)}</p>{mid}{lt}{cross}'
                 f'<p>{_html.escape(sign).replace(chr(10), "<br>")}</p>')
        pre = pick([None, subject, 'View this email in your browser',
                    f'{insurer} | Important update'])
        body = html_shell(insurer, inner, pre, _html.escape(disc))
        return frm, subject, body, tags
    # plain e-mail
    block = text_rows(rows)
    parts = [greet, '', prose[0]]
    if chance(0.5):
        parts += ['', block] + ([''] + prose[1:] if prose[1:] else [])
    else:
        parts += [''] + prose[1:] + ['', block]
    if lang_txt:
        parts += ['', lang_txt]
    if chance(0.3):
        parts += ['', pick(CROSS_SELL)]
    parts += ['', sign, '', '--', disc]
    body = '\n'.join(parts)
    return frm, subject, body, tags


def _present(needle, text):
    import re as _re
    pat = r'(?<![A-Za-z0-9])' + _re.escape(needle) + r'(?![A-Za-z0-9])'
    return _re.search(pat, text, _re.I) is not None


def prune_summaries(channel, subject, body, ev):
    """SMS and app digests print only some of the facts: a label whose
    printed value is not in the short text is dropped (not scored)."""
    if channel not in ('sms', 'app'):
        return
    text = subject + '\n' + body
    for k in list(ev.evidence):
        if not _present(ev.evidence[k], text):
            del ev.evidence[k]
            ev.labels.pop(k, None)
            if k == 'policy_kind':
                ev.labels.pop('policy_kind_alt', None)
    if not any(k in ev.labels for k in ('premium_minor', 'claim_amount_minor',
                                        'principal_minor',
                                        'maturity_amount_minor')):
        ev.labels.pop('currency', None)


def recv_dt():
    d = date(2026, 10, 1) + timedelta(days=R.randrange(0, 272))
    return d, R.randrange(6, 23), R.randrange(60)


def recv_iso(d, h, m, country):
    off = '+05:30' if country == 'IN' else '+04:00'
    return f'{d.isoformat()}T{h:02d}:{m:02d}:00{off}'


INS_KINDS = (['renewal_due'] * 28 + ['premium_paid'] * 24 +
             ['policy_issued'] * 24 + ['claim_update'] * 28 +
             ['policy_ended'] * 16)
INS_CHANNELS = (['email'] * 34 + ['html'] * 36 + ['sms'] * 17 +
                ['whatsapp'] * 12 + ['app'] * 9 + ['pdf'] * 12)
COVER_CYCLE = ['health', 'motor', 'term', 'travel', 'home', 'group_health',
               'ulip', 'ci', 'twowheeler', 'endow', 'pa', 'health', 'motor',
               'cyber', 'pet', 'health']


def gen_insurance():
    kinds = INS_KINDS[:]
    chans = INS_CHANNELS[:]
    R.shuffle(kinds)
    R.shuffle(chans)
    cases = []
    ci = 0
    for i, kind in enumerate(kinds):
        channel = chans[i]
        # pick a cover that suits the kind
        while True:
            cover = COVER_CYCLE[ci % len(COVER_CYCLE)]
            ci += 1
            if kind == 'claim_update' and not COVERS[cover][3]:
                continue
            if kind == 'policy_ended' and cover in ('group_health', 'cyber',
                                                    'pet', 'ci'):
                continue
            break
        cands = [x for x in INSURERS if cover in x[6]]
        ins = pick(cands)
        country = ins[2]
        via, inter = None, None
        roll = R.random()
        if kind == 'claim_update' and cover in TPA_COVERS and roll < 0.7:
            via = 'tpa'
        elif roll < 0.16 and kind != 'policy_ended':
            via = 'broker'
        elif roll < 0.24 and cover in ('term', 'ulip', 'endow', 'health',
                                       'home') and kind != 'claim_update':
            via = 'bank'
        elif roll < 0.28 and country == 'IN' and kind in ('renewal_due',
                                                          'claim_update'):
            via = 'advisor'
        if via == 'bank':
            cands_p = [x for x in cands if x[0] in BANK_PARTNERS]
            if cands_p and ins[0] not in BANK_PARTNERS:
                ins = pick(cands_p)
                country = ins[2]
            partner = BANK_PARTNERS.get(ins[0])
            if partner:
                inter = next(x for x in INTERMEDIARIES[('bank', country)]
                             if x[0] == partner)
            else:
                via = None
        elif via:
            pool = INTERMEDIARIES.get((via, country))
            if pool:
                inter = pick(pool)
            else:
                via = None
        if channel == 'app' and not inter and chance(0.5):
            pool = INTERMEDIARIES[('broker', country)]
            inter, via = pick(pool), 'aggregator'
        lang = None
        if country == 'IN':
            lang = 'hi' if chance(0.12) else ('gu' if chance(0.08) else None)
        else:
            lang = 'ar' if chance(0.22) else ('ur' if chance(0.07) else None)
        d, h, m = recv_dt()
        F = ins_facts(kind, cover, ins, via, inter, d, lang)
        frm, subject, body, tags = render_ins(kind, F, ins, via, inter, d,
                                              channel, lang)
        tags = [cover] + ([via] if via else ['direct']) + tags
        if channel in ('email', 'pdf') and chance(0.16):
            if chance(0.6):
                frm, subject, body = forward_wrap(frm, subject, body, d)
                tags.append('forward')
            else:
                frm, subject, body = reply_wrap(frm, subject, body, d)
                tags.append('reply')
        elif channel == 'html' and chance(0.08):
            me = pick(USER_MAIL)
            body = ('<div dir="ltr">FYI<br><br>---------- Forwarded message '
                    f'---------<br>From: {_html.escape(frm)}<br>Subject: '
                    f'{_html.escape(subject)}<br></div><br>' + body)
            frm, subject = me, 'Fwd: ' + subject
            tags.append('forward')
        ev = F['ev']
        prune_summaries(channel, subject, body, ev)
        cases.append({
            'id': f'ins17_{i + 1:03d}',
            'source': channel,
            'channel': channel,
            'tags': tags,
            'from': frm,
            'subject': subject,
            'body': body,
            'received_at': recv_iso(d, h, m, country),
            'expect': ev.labels,
            'evidence': ev.evidence,
        })
    return cases


# ---------------------------------------------------------------------------
# Insurance look-alike negatives
# ---------------------------------------------------------------------------

def neg(cid, cls, channel, frm, subject, body, d=None, country='IN'):
    d = d or recv_dt()[0]
    return {'id': cid, 'source': cls, 'channel': channel, 'tags': [cls],
            'from': frm, 'subject': subject, 'body': body,
            'received_at': recv_iso(d, R.randrange(7, 22), R.randrange(60),
                                    country),
            'expect': None}


def gen_insurance_negatives():
    out = []
    n = [0]

    def add(cls, channel, frm, subject, body, country='IN'):
        n[0] += 1
        out.append(neg(f'ins17_neg_{n[0]:03d}', cls, channel, frm, subject,
                       body, country=country))

    # newsletters
    add('insurance_newsletter', 'html', 'Star Health <newsletter@starhealth.'
        'example.in>', 'Monsoon wellness: 7 tips to stay healthy',
        html_shell('Star Health', '<h2>Stay safe this monsoon</h2><p>Drink '
                   'boiled water, avoid street food and keep your vaccinations '
                   'up to date. Remember, your health policy covers dengue '
                   'and malaria hospitalisation.</p><p>Renew on time, stay '
                   'protected. Premiums starting ₹15/day*.</p>',
                   'Your monthly health newsletter'))
    add('insurance_newsletter', 'email', 'ADNIC <news@adnic.example.ae>',
        'ADNIC Insights | Q1 2027',
        'Dear Customer,\n\nIn this edition:\n- Summer travel: why travel '
        'insurance matters\n- Motor claims: the new digital survey process\n- '
        'Policy renewal made easy with our app\n\nPremiums for motor '
        'insurance start from AED 750 per year.\n\nRegards,\nADNIC Marketing'
        '\nUnsubscribe', 'AE')
    add('insurance_newsletter', 'html', 'HDFC Life <insights@hdfclife.example'
        '.in>', 'Your financial wellness digest',
        html_shell('HDFC Life', '<p>Term insurance vs ULIP: which one is right '
                   'for you?</p><table><tr><td>Term cover of ₹1 Crore</td><td>'
                   'from ₹490/month</td></tr><tr><td>Sum Assured</td><td>up '
                   'to ₹20 Crore</td></tr></table><p>Policy terms apply.</p>',
                   'Plan your future today'))
    # quotes
    for (frm, cur, country) in [('Policybazaar <quotes@policybazaar.example.com>',
                                 'INR', 'IN'),
                                ('Yallacompare <quotes@yallacompare.example.com>',
                                 'AED', 'AE'),
                                ('Acko <hello@acko.example.in>', 'INR', 'IN')]:
        dd = recv_dt()[0] + timedelta(days=7)
        add('quote', pick(['email', 'html']), frm,
            f'Your car insurance quote {alnum(8)}',
            f'Hi,\n\nThanks for comparing with us. Here is your quotation:\n\n'
            f'Quote No: QT{digits(9)}\nInsurer: {pick(["Tata AIG", "Sukoon", "Digit", "GIG Gulf"])}\n'
            f'Premium: {money(R.randrange(4000, 19000) * 100, cur)}\n'
            f'IDV / Insured Value: {money(R.randrange(300000, 900000) * 100, cur)}\n'
            f'Quote valid till: {fdate(dd)}\n\nThis is a quotation only and '
            'not a policy. Cover starts only after payment and issuance.\n\n'
            'Buy now', country)
    # cross sell
    add('cross_sell', 'html', 'ICICI Bank <offers@icicibank.example.com>',
        'Pre-approved term cover just for you',
        html_shell('ICICI Bank', '<p>Dear Customer, you are pre-approved for a '
                   'term life cover of ₹1 Crore with ICICI Prudential Life at '
                   'just ₹520 per month. No medicals. Policy issued in 10 '
                   'minutes.</p><p><a href="#">Apply now</a></p>'))
    add('cross_sell', 'sms', 'AD-HDFCBK', '',
        'Get Health cover of Rs 10 Lakh from HDFC ERGO at Rs 18/day. No '
        'medical tests till 45 yrs. Click https://ex.am/h/' + alnum(5) +
        ' T&C apply.')
    add('cross_sell', 'email', 'Emirates NBD <offers@emiratesnbd.example.com>',
        'Protect your home with Sukoon Home Insurance',
        'Dear Valued Customer,\n\nAs an Emirates NBD customer you can now '
        'insure your home contents up to AED 250,000 for an annual premium of '
        'only AED 350. Policy issued by Sukoon Insurance.\n\nCall 600 00 0000 '
        'to buy.\n\nTerms and conditions apply.', 'AE')
    # card benefit
    add('card_benefit', 'html', 'Mashreq <cards@mashreq.example.com>',
        'Your card benefits: complimentary travel insurance',
        html_shell('Mashreq', '<p>Travelling this summer? Your Platinum card '
                   'gives you complimentary multi-trip travel insurance with '
                   'medical cover up to USD 500,000. Simply pay for your '
                   'tickets with your card. Certificate available on request.'
                   '</p>'), 'AE')
    add('card_benefit', 'email', 'Axis Bank <cards@axisbank.example.com>',
        'Insurance benefits on your Magnus card',
        'Dear Cardholder,\n\nYour card comes with: Air accident cover of '
        'Rs 2 Crore, Purchase protection up to Rs 50,000, Lost card liability '
        'cover. Policy number for claims: refer to the card member '
        'agreement.\n\nTeam Axis Bank')
    # warranties
    for frm, item, cur, country in [
            ('Sharaf DG <care@sharafdg.example.ae>', 'Samsung 65" TV', 'AED',
             'AE'),
            ('Croma <care@croma.example.in>', 'MacBook Air', 'INR', 'IN'),
            ('OnsiteGo <renewals@onsitego.example.in>', 'Washing Machine',
             'INR', 'IN')]:
        dd = recv_dt()[0] + timedelta(days=20)
        add('warranty', pick(['email', 'html', 'sms']), frm,
            'Your extended warranty is expiring',
            f'Dear Customer,\n\nYour extended warranty plan EW{digits(8)} for '
            f'{item} expires on {fdate(dd)}. Renew now for '
            f'{money(R.randrange(199, 2999) * 100, cur)} and stay protected '
            'against breakdowns. Renewal is quick and covers parts and '
            'labour.\n\nThank you', country)
    # memberships that renew
    for frm, what, cur, country in [
            ('Fitness First <membership@fitnessfirst.example.ae>',
             'gym membership', 'AED', 'AE'),
            ('Amazon Prime <prime@amazon.example.in>', 'Prime membership',
             'INR', 'IN'),
            ('Club Example <members@clubexample.example.ae>',
             'annual family membership', 'AED', 'AE')]:
        dd = recv_dt()[0] + timedelta(days=12)
        add('membership_renewal', pick(['email', 'html']), frm,
            f'Your {what} renews soon',
            f'Hi there,\n\nYour {what} (member ID M{digits(7)}) will renew '
            f'automatically on {fdate(dd)}. We will charge '
            f'{money(R.randrange(120, 3999) * 100, cur)} to your card ending '
            f'{digits(4)}. Your premium benefits continue without any break. '
            'To cancel, visit Account settings.\n\nCheers', country)
    # car service
    add('car_service', 'email', 'Al Example Motors <service@alexample.'
        'example.ae>', 'Your vehicle is due for service',
        'Dear Customer,\n\nYour Toyota Land Cruiser (Plate Dubai Q 12345) is '
        f'due for its 40,000 km service on {fdate(recv_dt()[0])}. Book now '
        'and get 20% off on labour. Tip: check that your motor insurance and '
        'registration are valid before your trip.\n\nService Advisor', 'AE')
    add('car_service', 'sms', 'VM-MARUTI', '',
        'Dear Customer, your car MH12AB1234 is due for Periodic Maintenance '
        'Service. Book at nearest workshop. Also renew your car insurance '
        'with us & get free roadside assistance. -Maruti Suzuki')
    add('car_service', 'html', 'Tesla <no-reply@tesla.example.com>',
        'Service appointment confirmed',
        html_shell('Tesla', '<p>Your service appointment is confirmed for '
                   f'{fdate(recv_dt()[0])} at Example Service Centre. Estimated '
                   'cost AED 650. Please bring your insurance card and '
                   'registration (Mulkiya).</p>'), 'AE')
    # travel bookings
    add('travel_booking', 'html', 'Emirates <booking@emirates.example.com>',
        f'Booking confirmation {alnum(6)}',
        html_shell('Emirates', '<p>Your booking is confirmed. DXB → BOM, '
                   f'{fdate(recv_dt()[0])}, EK 500.</p>'
                   + html_kv_table([('Booking Ref', alnum(6)),
                                    ('Total fare', 'AED 1,845.00'),
                                    ('Travel insurance', 'Not added'),
                                    ('Add travel insurance', 'from AED 39')])),
        'AE')
    add('travel_booking', 'email', 'MakeMyTrip <noreply@makemytrip.example.'
        'com>', 'Your trip to Goa is confirmed',
        f'Booking ID: NF{digits(10)}\nHotel: Example Beach Resort\nCheck-in: '
        f'{fdate(recv_dt()[0])}\nAmount paid: ₹18,450.00\nTrip protection '
        '(insurance): opted out\n\nHappy travels!')
    add('travel_booking', 'email', 'Booking.com <noreply@booking.example.com>',
        'Reservation confirmed: Example Hotel Bangkok',
        f'Confirmation number: {digits(10)}\nTotal price: THB 12,600\n'
        'Free cancellation until 2 days before arrival.\nConsider travel '
        'insurance for your trip.')
    # card statements
    add('card_statement', 'email', 'HDFC Bank Credit Cards <statements@hdfcbank'
        '.example.net>', 'Your credit card statement for March 2027',
        'Dear Cardmember,\n\nStatement date: 18/03/2027\nTotal amount due: '
        'Rs. 48,215.40\nMinimum amount due: Rs. 2,410.00\nPayment due date: '
        '07/04/2027\n\nTransactions:\n02/03/2027  ICICI LOMBARD GIC LTD     '
        '12,450.00\n05/03/2027  SWIGGY BANGALORE          645.00\n'
        '11/03/2027  LIC OF INDIA PREMIUM      24,310.00\n\nPay now via '
        'NetBanking.')
    add('card_statement', 'pdf', 'ADCB <estatements@adcb.example.com>',
        'Your ADCB credit card e-statement',
        '[Attachment: Statement_Mar2027.pdf]\nStatement Date 15/03/2027   '
        'Payment Due Date 09/04/2027\nTotal Due AED 7,412.55\n'
        '03/03  SUKOON INSURANCE DUBAI        AED 2,310.00\n'
        '07/03  CARREFOUR MOE                 AED   412.55\n', 'AE')
    # OTPs
    add('otp', 'sms', 'VM-HDFCLF', '',
        f'{digits(6)} is your OTP to complete premium payment for policy '
        f'XXXX{digits(4)}. Valid for 10 mins. Do not share it with anyone. '
        '-HDFC Life')
    add('otp', 'email', 'Daman <noreply@damanhealth.example.ae>',
        'Your one-time password',
        f'Your OTP for Daman member portal login is {digits(6)}. Policy '
        f'HC-2027-{digits(8)}. It expires in 5 minutes. Never share your OTP.',
        'AE')
    add('otp', 'sms', 'AD-STARHL', '',
        f'Use OTP {digits(6)} to renew your Star Health policy. OTP valid for '
        '15 min. Do not share.')
    # auto replies
    add('auto_reply', 'email', 'Care Health <customerservice@careinsurance.'
        'example.in>', 'Re: Policy renewal query [SR' + digits(8) + ']',
        'Dear Customer,\n\nThank you for writing to us. This is an automated '
        'acknowledgement. Your service request number is SR' + digits(8) +
        '. Our team will respond within 2 working days.\n\nPlease do not '
        'reply to this email.')
    add('auto_reply', 'email', 'Sukoon <care@sukoon.example.ae>',
        'Automatic reply: Claim documents',
        'Thank you for your email. I am out of office until Sunday with '
        'limited access to email. For urgent motor claims please call 800 '
        '0000.\n\nRegards', 'AE')
    add('auto_reply', 'html', 'Policybazaar <care@policybazaar.example.com>',
        'We have received your request',
        html_shell('Policybazaar', '<p>Hi, we have received your request '
                   f'(Ticket #{digits(7)}) regarding your health insurance. '
                   'An advisor will call you shortly.</p>'))
    # expense tools
    add('expense_tool', 'email', 'Expensify <concierge@expensify.example.com>',
        'Report approved: March travel',
        'Your expense report "March travel" was approved by your manager.\n\n'
        'Category: Travel insurance  AED 85.00\nCategory: Taxi  AED 120.50\n'
        'Total: AED 205.50\nReimbursement will be paid with next payroll.',
        'AE')
    add('expense_tool', 'html', 'Zoho Expense <notifications@zoho.example.com>',
        'Expense submitted for approval',
        html_shell('Zoho Expense', html_kv_table([
            ('Merchant', 'ICICI Lombard'), ('Category', 'Insurance'),
            ('Amount', '₹6,250.00'), ('Status', 'Awaiting approval')])))
    # cashback
    add('cashback', 'sms', 'AD-PAYTMB', '',
        'Yay! Rs 125 cashback credited to your wallet for paying your '
        'insurance premium on Paytm. Keep paying, keep earning!')
    add('cashback', 'html', 'CRED <rewards@cred.example.club>',
        'You earned 2,400 CRED coins',
        html_shell('CRED', '<p>You earned 2,400 coins on your recent bill '
                   'payment. Pay your insurance premiums on CRED and win '
                   'cashback up to ₹1,000.</p>'))
    # EMI
    add('emi_reminder', 'sms', 'VM-BAJAJF', '',
        f'Dear Customer, EMI of Rs 4,512 for loan A/c XX{digits(4)} is due '
        f'on {fdate(recv_dt()[0])}. Ensure sufficient balance. Loan protect '
        'insurance premium included. -Bajaj Finance')
    add('emi_reminder', 'email', 'Emirates Islamic <alerts@emiratesislamic.'
        'example.ae>', 'Instalment reminder',
        f'Your car finance instalment of AED 2,145.00 is due on '
        f'{fdate(recv_dt()[0])}. Your takaful cover is included in the '
        'instalment.', 'AE')
    # health check up
    add('health_checkup', 'html', 'Niva Bupa <wellness@nivabupa.example.in>',
        'Book your free health check-up',
        html_shell('Niva Bupa', '<p>As a valued customer you are eligible for '
                   'a free annual health check-up. Book a slot at a network '
                   'centre near you before your policy anniversary.</p>'))
    add('health_checkup', 'whatsapp', 'Aditya Birla Health (WhatsApp Business)',
        '', 'Hi 👋\n\nEarn up to 100% HealthReturns™ on your premium! Walk '
        '10,000 steps a day and track it in the Activ Health app.\n\nReply '
        'STOP to opt out')
    # abandoned quote
    add('abandoned_quote', 'email', 'InsuranceDekho <hello@insurancedekho.'
        'example.com>', 'You are just one step away',
        'Hi,\n\nYou left your two wheeler insurance purchase incomplete. Your '
        'premium of Rs 1,245 is saved. Complete payment to get your policy '
        'instantly.\n\nTeam InsuranceDekho')
    add('abandoned_quote', 'whatsapp', 'Policybazaar.ae (WhatsApp Business)',
        '', '*Your health insurance plans are ready* 🩺\n\nPlans from AED 650 '
        'per year. Compare 15+ insurers. Tap to continue.\n[Continue]', 'AE')
    # policy servicing marketing with a renewal word but no policy
    add('renewal_offer_generic', 'html', 'Tata AIG <offers@tataaig.example.in>',
        'Renewal season: get 15% off on your motor insurance',
        html_shell('Tata AIG', '<p>Is your car insurance due for renewal? '
                   'Switch to Tata AIG and save up to 15%. Get a quote in 30 '
                   'seconds.</p>'))
    add('renewal_offer_generic', 'sms', 'GIGGulf', '',
        'Motor insurance renewal? Get comprehensive cover from AED 999 with '
        'GIG Gulf. Visit ex.am/g. T&C apply.', 'AE')
    # salary credit with insurance deduction
    add('payslip', 'pdf', 'Payroll <payroll@employer.example.ae>',
        'Payslip for February 2027',
        '[Attachment: Payslip_Feb2027.pdf]\nEmployee: Sample Person   '
        'Employee ID: E' + digits(5) + '\nBasic Salary   AED 12,000.00\n'
        'Housing        AED 4,000.00\nDeductions\nMedical insurance (family '
        'add-on)   AED 420.00\nNet Pay        AED 15,580.00', 'AE')
    return out


# ---------------------------------------------------------------------------
# Fixed deposits
# ---------------------------------------------------------------------------

# name, aliases, country label (None for multinationals), currencies,
# domain, sms id, flavour
BANKS = [
    ('SBI', ['sbi', 'state bank of india'], 'IN', ['INR'], 'sbi.example.co.in',
     'SBIINB', 'psu'),
    ('HDFC Bank', ['hdfc bank'], 'IN', ['INR', 'USD'], 'hdfcbank.example.net',
     'HDFCBK', 'private'),
    ('ICICI Bank', ['icici bank', 'icici'], 'IN', ['INR', 'GBP'],
     'icicibank.example.com', 'ICICIB', 'private'),
    ('Axis Bank', ['axis bank', 'axis'], 'IN', ['INR'], 'axisbank.example.com',
     'AXISBK', 'private'),
    ('Kotak Mahindra Bank', ['kotak', 'kotak mahindra bank',
                             'kotak mahindra'], 'IN', ['INR'],
     'kotak.example.com', 'KOTAKB', 'private'),
    ('Bank of Baroda', ['bank of baroda', 'bob'], 'IN', ['INR'],
     'bankofbaroda.example.in', 'BOBTXN', 'psu'),
    ('Canara Bank', ['canara bank', 'canara'], 'IN', ['INR'],
     'canarabank.example.in', 'CANBNK', 'psu'),
    ('Punjab National Bank', ['punjab national bank', 'pnb'], 'IN', ['INR'],
     'pnb.example.co.in', 'PNBSMS', 'psu'),
    ('Union Bank of India', ['union bank of india', 'union bank'], 'IN',
     ['INR'], 'unionbank.example.in', 'UBOIIN', 'psu'),
    ('IndusInd Bank', ['indusind bank', 'indusind'], 'IN', ['INR'],
     'indusind.example.com', 'INDUSB', 'private'),
    ('IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'], 'IN',
     ['INR'], 'idfcfirstbank.example.com', 'IDFCFB', 'private'),
    ('Federal Bank', ['federal bank', 'federal'], 'IN', ['INR'],
     'federalbank.example.co.in', 'FEDBNK', 'private'),
    ('South Indian Bank', ['south indian bank'], 'IN', ['INR'],
     'southindianbank.example.com', 'SIBSMS', 'private'),
    ('AU Small Finance Bank', ['au small finance bank', 'au bank', 'au sfb'],
     'IN', ['INR'], 'aubank.example.in', 'AUBANK', 'sfb'),
    ('Equitas Small Finance Bank', ['equitas small finance bank', 'equitas'],
     'IN', ['INR'], 'equitasbank.example.com', 'EQUTAS', 'sfb'),
    ('Ujjivan Small Finance Bank', ['ujjivan small finance bank', 'ujjivan'],
     'IN', ['INR'], 'ujjivansfb.example.in', 'UJJIVN', 'sfb'),
    ('Suryoday Small Finance Bank', ['suryoday small finance bank',
                                     'suryoday'], 'IN', ['INR'],
     'suryodaybank.example.com', 'SURYDY', 'sfb'),
    ('Unity Small Finance Bank', ['unity small finance bank', 'unity bank',
                                  'unity'], 'IN', ['INR'],
     'theunitybank.example.com', 'UNITYB', 'sfb'),
    ('Saraswat Co-operative Bank', ['saraswat co-operative bank',
                                    'saraswat bank', 'saraswat'], 'IN',
     ['INR'], 'saraswatbank.example.com', 'SARBNK', 'coop'),
    ('Bajaj Finance', ['bajaj finance', 'bajaj finserv'], 'IN', ['INR'],
     'bajajfinserv.example.in', 'BAJAJF', 'nbfc'),
    ('Shriram Finance', ['shriram finance', 'shriram'], 'IN', ['INR'],
     'shriramfinance.example.in', 'SHRMFN', 'nbfc'),
    ('Mahindra Finance', ['mahindra finance', 'mahindra & mahindra financial '
                          'services'], 'IN', ['INR'],
     'mahindrafinance.example.com', 'MMFSLD', 'nbfc'),
    ('PNB Housing Finance', ['pnb housing finance', 'pnb housing'], 'IN',
     ['INR'], 'pnbhousing.example.com', 'PNBHFL', 'nbfc'),
    ('India Post', ['india post', 'post office', 'department of posts'], 'IN',
     ['INR'], 'indiapost.example.gov.in', 'INPOST', 'post'),
    ('Emirates NBD', ['emirates nbd', 'enbd'], 'AE', ['AED', 'USD'],
     'emiratesnbd.example.com', 'EmiratesNBD', 'ae'),
    ('ADCB', ['adcb', 'abu dhabi commercial bank'], 'AE', ['AED', 'USD'],
     'adcb.example.com', 'ADCB', 'ae'),
    ('FAB', ['fab', 'first abu dhabi bank'], 'AE', ['AED', 'USD'],
     'bankfab.example.com', 'FAB', 'ae'),
    ('Mashreq', ['mashreq', 'mashreq bank', 'mashreq neo'], 'AE',
     ['AED', 'USD'], 'mashreq.example.com', 'Mashreq', 'ae'),
    ('RAKBANK', ['rakbank', 'rak bank', 'national bank of ras al khaimah'],
     'AE', ['AED'], 'rakbank.example.ae', 'RAKBANK', 'ae'),
    ('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'AE',
     ['AED'], 'cbd.example.ae', 'CBD', 'ae'),
    ('Wio Bank', ['wio bank', 'wio'], 'AE', ['AED'], 'wio.example.io', 'Wio',
     'ae'),
    ('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'AE', ['AED'],
     'dib.example.ae', 'DIB', 'islamic'),
    ('ADIB', ['adib', 'abu dhabi islamic bank'], 'AE', ['AED', 'USD'],
     'adib.example.ae', 'ADIB', 'islamic'),
    ('Emirates Islamic', ['emirates islamic'], 'AE', ['AED'],
     'emiratesislamic.example.ae', 'EIBank', 'islamic'),
    ('Sharjah Islamic Bank', ['sharjah islamic bank', 'sib'], 'AE', ['AED'],
     'sib.example.ae', 'SIB', 'islamic'),
    ('HSBC', ['hsbc', 'hsbc bank middle east'], None, ['AED', 'USD'],
     'hsbc.example.ae', 'HSBC', 'multi'),
    ('Standard Chartered', ['standard chartered', 'stanchart'], None,
     ['AED', 'USD'], 'sc.example.com', 'StanChart', 'multi'),
]
FINTECHS = [('Stable Money', 'stablemoney.example.in',
             ['Suryoday Small Finance Bank', 'Unity Small Finance Bank',
              'Shriram Finance']),
            ('Upswing', 'upswing.example.in',
             ['Equitas Small Finance Bank', 'Suryoday Small Finance Bank']),
            ('Jupiter', 'jupiter.example.money', ['Federal Bank']),
            ('Fi Money', 'fi.example.money', ['Federal Bank'])]
BANK_BY_NAME = {b[0]: b for b in BANKS}


def fd_rate(bank, cur):
    fl = bank[6]
    if cur == 'INR':
        lo, hi = {'psu': (600, 735), 'private': (650, 780), 'sfb': (750, 910),
                  'coop': (680, 800), 'nbfc': (720, 880),
                  'post': (690, 750)}[fl]
    elif cur == 'AED':
        lo, hi = (300, 525)
    else:
        lo, hi = (340, 510)
    r = R.randrange(lo, hi)
    return r - r % 5


def fd_principal(cur):
    if cur == 'INR':
        return pick([10000, 25000, 50000, 75000, 100000, 150000, 200000,
                     250000, 300000, 500000, 750000, 1000000, 1525000,
                     R.randrange(10000, 2500000)]) * 100
    if cur == 'AED':
        return pick([10000, 25000, 50000, 100000, 150000, 250000, 500000,
                     R.randrange(10000, 900000)]) * 100
    return pick([5000, 10000, 25000, 50000, 100000, R.randrange(5000, 150000)]
                ) * 100


def maturity_value(p, bps, days, cur):
    r = bps / 10000
    if cur == 'INR' and days >= 180:
        q = days / 365 * 4
        return round(p * (1 + r / 4) ** q)
    return round(p * (1 + r * days / 365))


def tenure_text(days):
    if days % 365 == 0:
        y = days // 365
        return pick([f'{y} Year' + ('s' if y > 1 else ''), f'{y * 12} months',
                     f'{y}Y 0M 0D'])
    return pick([f'{days} days', f'{days} Days'])


def deposit_no(bank, cur):
    if bank[2] == 'IN' or bank[2] is None and cur == 'INR':
        return pick([digits(14), digits(12), digits(15), digits(11)])
    return pick([digits(13), f'TD{digits(9)}', f'10{digits(10)}',
                 f'{digits(4)}-{digits(6)}-{digits(4)}'])


FD_KINDS = (['opened'] * 22 + ['renewed'] * 16 + ['matured'] * 16 +
            ['closed'] * 12 + ['notice'] * 14)
FD_CHANNELS = (['email'] * 24 + ['html'] * 24 + ['sms'] * 14 +
               ['whatsapp'] * 7 + ['app'] * 5 + ['pdf'] * 6)

FD_DISCLAIMERS = [
    'This is an auto-generated advice and does not require a signature.',
    'Deposits are insured by DICGC up to Rs 5 lakh per depositor.',
    'Please do not reply to this e-mail. For assistance call our 24x7 '
    'contact centre.',
    'Never share your OTP, PIN or card details with anyone.',
    'Rates are subject to change without notice. TDS as applicable.',
    'Islamic products are approved by the Internal Sharia Supervision '
    'Committee.',
]
FD_LANG = {
    'IN': ['आपकी सावधि जमा का विवरण नीचे दिया गया है।',
           'तमच्या मुदत ठेवीचा तपशील खाली दिला आहे.',
           'તમારી ફિક્સ્ડ ડિપોઝિટની વિગતો નીચે આપેલ છે.'],
    'AE': ['تفاصيل وديعتكم لأجل أدناه.', 'شكراً لتعاملكم معنا.',
           'آپ کے ڈپازٹ کی تفصیل درج ذیل ہے۔'],
}


def fd_term_words(bank):
    fl = bank[6]
    if fl == 'islamic':
        return pick(['Wakala Deposit', 'Term Investment Deposit (Mudaraba)',
                     'Islamic Term Deposit', 'Wakala Investment'])
    if fl in ('ae', 'multi'):
        return pick(['Fixed Deposit', 'Term Deposit', 'Time Deposit'])
    if fl == 'post':
        return pick(['Time Deposit', 'Post Office Time Deposit (TD)'])
    if fl == 'nbfc':
        return pick(['Fixed Deposit', 'Corporate FD', 'Term Deposit'])
    return pick(['Fixed Deposit', 'FD', 'Term Deposit', 'Fixed Deposit (FD)'])


def fd_case(i, kind, channel):
    fin = None
    if channel == 'app' or chance(0.06):
        fin = pick(FINTECHS)
        bank = BANK_BY_NAME[pick(fin[2])]
    else:
        bank = pick(BANKS)
    cur = pick(bank[3]) if chance(0.3) else bank[3][0]
    if bank[2] == 'IN' and cur != 'INR':
        nr = pick(['FCNR(B)', 'NRE'])
        if nr == 'NRE':
            cur = 'INR'
    else:
        nr = 'NRE' if bank[6] in ('psu', 'private', 'sfb') and \
            chance(0.12) else None
    ev = Ev()
    notice = kind == 'notice'
    akind = 'renewed' if notice else kind
    ev.set('kind', akind)
    ev.set('bank', bank[0])
    ev.labels['bank_aliases'] = bank[1]
    ms = None
    ds = pick(DATE_STYLES)
    words = fd_term_words(bank)
    islamic = bank[6] == 'islamic'
    rate_word = pick(['Expected Profit Rate', 'Profit Rate (expected)',
                      'Anticipated Profit Rate']) if islamic else pick(
        ['Rate of Interest', 'Interest Rate', 'ROI (p.a.)', 'Rate',
         'Interest Rate (p.a.)'])
    p = fd_principal(cur)
    bps = fd_rate(bank, cur)
    days = pick([91, 180, 181, 270, 365, 365, 400, 444, 555, 730, 1095, 1825,
                 732, 1000])
    recv = recv_dt()[0]
    rows = []
    prose = []
    dn = deposit_no(bank, cur)
    masked = chance(0.45)
    dn_shown = pick(['XXXXXXXX', 'XXXX', '****', 'xxxxxx']) + dn[-4:] \
        if masked else dn
    ev.set('last4', dn[-4:], dn_shown)
    if bank[2]:
        ev.set('country', bank[2])
    elif chance(0.5):
        ctry = 'AE'
        ev.set('country', ctry)
        prose.append('HSBC Bank Middle East Limited, UAE Branch.'
                     if bank[0] == 'HSBC' else
                     'Standard Chartered Bank, United Arab Emirates.')
    holder = person()
    fund_acct = 'XXXX' + digits(4)

    def pr(k, v):
        rows.append((k, v))

    dn_label = pick(['Deposit No', 'FD Number', 'FD A/c No', 'Deposit Account',
                     'Account Number', 'TD Number', 'Deposit Reference'])
    if islamic:
        dn_label = pick(['Deposit Number', 'Investment Account No',
                         'Reference'])
    pr(dn_label, dn_shown)
    if nr:
        pr('Deposit Type', f'{nr} {words}')
    else:
        pr(pick(['Deposit Type', 'Product', 'Scheme']), words)
    ps = money(p, cur, ms)
    rs = f'{bps / 100:.2f}% p.a.' if chance(0.6) else pick(
        [f'{bps / 100:.2f}%', f'{bps / 100:.3f} %', f'{bps / 100:g}% per annum'])
    if kind in ('opened', 'renewed', 'notice'):
        if kind == 'notice':
            start = recv - timedelta(days=days - R.randrange(5, 30))
        else:
            start = recv - timedelta(days=R.randrange(0, 3))
        mat = start + timedelta(days=days)
        mv = maturity_value(p, bps, days, cur)
        ss, mss, mvs = fdate(start, ds), fdate(mat, ds), money(mv, cur, ms)
        show = {'p': chance(0.95), 'r': chance(0.9), 's': chance(0.8),
                'm': chance(0.9), 'mv': chance(0.7)}
        if notice:
            show['s'] = chance(0.6)
        if show['p']:
            pr(pick(['Deposit Amount', 'Principal Amount', 'Amount',
                     'Principal', 'Renewed Amount' if kind == 'renewed'
                     else 'Deposit Amount']), ps)
            ev.set('principal_minor', p, ps)
            ev.set('currency', cur)
        if show['r']:
            pr(rate_word, rs)
            ev.set('rate_bps', bps, rs)
        pr('Tenure', tenure_text(days))
        if show['s']:
            pr(pick(['Value Date', 'Start Date', 'Deposit Date',
                     'Date of Deposit', 'Effective Date',
                     'Renewal Date' if kind == 'renewed' else 'Value Date']),
               ss)
            ev.set('start_on', iso(start), ss)
        if show['m']:
            pr('Maturity Date', mss)
            ev.set('matures_on', iso(mat), mss)
        if show['mv']:
            pr(pick(['Maturity Amount', 'Maturity Value',
                     'Expected Maturity Amount' if not islamic else
                     'Expected Maturity Amount']), mvs)
            ev.set('maturity_amount_minor', mv, mvs)
            ev.set('currency', cur)
        if chance(0.5):
            pr('Interest Payout', pick(['On maturity', 'Cumulative',
                                        'Quarterly payout', 'Reinvestment']))
        if chance(0.5):
            pr('Maturity Instruction', pick(
                ['Auto renew principal and interest', 'Auto renewal'] +
                ([] if kind == 'notice' else ['Credit to account ' +
                                              fund_acct])))
        if kind == 'opened':
            pr(pick(['Debited from', 'Funding Account']), fund_acct) \
                if chance(0.5) else None
            prose.insert(0, pick([
                f'Thank you for opening a {words} with {bank[0]}. Your '
                'deposit has been booked successfully as per the details '
                'below.',
                f'Congratulations! Your {words} has been created.',
                f'We are pleased to confirm the booking of your {words}.',
            ]))
            subject = pick([f'{words} opened successfully',
                            'Your Fixed Deposit is booked',
                            f'{bank[0]}: Deposit confirmation advice',
                            'FD booking confirmation', 'Deposit Advice'])
        elif kind == 'renewed':
            prose.insert(0, pick([
                f'Your {words} has been renewed on maturity as per your '
                'instruction. The renewed deposit details are below.',
                f'We wish to inform you that your {words} has been rolled '
                'over for a further term.',
                f'Your deposit was auto-renewed today. New term details:',
            ]))
            if chance(0.4):
                prose.append(f'Previous rate of interest was '
                             f'{(bps + pick([-50, -25, 25, 40])) / 100:.2f}%.')
            subject = pick([f'{words} renewed', 'Deposit renewal advice',
                            'Your FD has been auto-renewed',
                            f'Renewal confirmation - {dn_shown}'])
        else:
            prose.insert(0, pick([
                f'Your {words} is maturing on {mss if show["m"] else "its due date"}'
                ' and will be renewed automatically for the same tenure at '
                'the prevailing rate unless you instruct us otherwise.',
                f'Advance intimation: your {words} will roll over on '
                'maturity. If you wish to close it, please contact us at '
                'least 2 working days before maturity.',
                f'This is to inform you that your {words} is due for '
                'maturity shortly and is set for auto renewal.',
            ]))
            subject = pick(['Advance intimation of FD maturity',
                            'Your deposit is maturing soon',
                            'Auto renewal notice for your Fixed Deposit',
                            'Reminder: deposit maturity and renewal'])
            ev.labels.setdefault('notice', True)
    elif kind == 'matured':
        start = recv - timedelta(days=days + R.randrange(0, 2))
        mat = start + timedelta(days=days)
        mv = maturity_value(p, bps, days, cur)
        ss, mss, mvs = fdate(start, ds), fdate(mat, ds), money(mv, cur, ms)
        if chance(0.7):
            pr(pick(['Principal Amount', 'Deposit Amount', 'Principal']), ps)
            ev.set('principal_minor', p, ps)
            ev.set('currency', cur)
        if chance(0.5):
            pr(rate_word, rs)
            ev.set('rate_bps', bps, rs)
        if chance(0.4):
            pr('Date of Deposit', ss)
            ev.set('start_on', iso(start), ss)
        pr('Maturity Date', mss)
        ev.set('matures_on', iso(mat), mss)
        if chance(0.5):
            pr('Interest Earned', money(mv - p, cur, ms))
        pr(pick(['Maturity Amount', 'Maturity Proceeds', 'Amount Credited',
                 'Maturity Value Paid']), mvs)
        ev.set('maturity_amount_minor', mv, mvs)
        ev.set('currency', cur)
        pr('Credited to', pick(['Savings A/c ', 'Account ', 'A/c ']) +
           fund_acct)
        prose.insert(0, pick([
            f'Your {words} has matured and the proceeds have been credited to '
            'your account.',
            f'We wish to inform you that your {words} matured on {mss} and '
            f'{mvs} has been paid to your linked account.',
            'Your deposit has reached maturity. The maturity amount is '
            'credited as per your instruction.',
        ]))
        subject = pick(['Fixed Deposit matured', 'Maturity proceeds credited',
                        f'{words} maturity advice', 'Your deposit has matured'])
    else:  # closed
        start = recv - timedelta(days=R.randrange(40, days if days > 60 else 61))
        mat = start + timedelta(days=days)
        close_d = recv - timedelta(days=R.randrange(0, 2))
        held = (close_d - start).days
        paid = round(p * (1 + max(bps - 100, 100) / 10000 * held / 365))
        pds = money(paid, cur, ms)
        pr(pick(['Principal Amount', 'Deposit Amount']), ps)
        ev.set('principal_minor', p, ps)
        ev.set('currency', cur)
        if chance(0.6):
            pr(pick(['Contracted Rate', 'Original Rate of Interest',
                     'Booked Rate']), rs)
            ev.set('rate_bps', bps, rs)
            if chance(0.6):
                pr('Penalty', '1.00%')
        if chance(0.5):
            pr(pick(['Original Maturity Date', 'Due Date']), fdate(mat, ds))
            ev.set('matures_on', iso(mat), fdate(mat, ds))
        pr(pick(['Closure Date', 'Date of Premature Closure']),
           fdate(close_d, ds))
        pr(pick(['Amount Paid', 'Net Amount Credited', 'Closure Proceeds',
                 'Payout Amount']), pds)
        ev.set('maturity_amount_minor', paid, pds)
        pr('Credited to', 'A/c ' + fund_acct)
        prose.insert(0, pick([
            f'As requested, your {words} has been closed before maturity and '
            'the proceeds credited to your account. Premature withdrawal '
            'penalty has been applied as per the terms.',
            f'Your {words} has been prematurely closed / broken successfully.',
            f'We confirm the premature closure of your {words}.',
        ]))
        subject = pick(['FD closure advice', 'Premature closure of deposit',
                        'Your Fixed Deposit has been closed',
                        'Deposit closed successfully'])
    tags = [akind, bank[6]] + (['notice'] if notice else []) + \
        (['islamic'] if islamic else []) + ([nr.lower().replace('(b)', 'b')]
                                            if nr else [])
    if fin:
        tags.append('fintech')
        prose.insert(0, f'Your {words} with our partner {bank[0]} booked via '
                        f'{fin[0]}.' if kind == 'opened' else
                     f'Update from {fin[0]} on your {bank[0]} deposit.')
        frm_name, dom, sms_id = fin[0], fin[1], fin[0][:6].upper()
    else:
        frm_name, dom, sms_id = bank[0], bank[4], bank[5]
    country = bank[2] or 'AE'
    lang = pick(FD_LANG[country if country in FD_LANG else 'IN']) \
        if chance(0.15) else None
    if lang:
        tags.append('lang')
    greet = pick([f'Dear {holder},', 'Dear Customer,',
                  f'Dear {first(holder)},', 'Dear Valued Client,',
                  f'Dear Mr/Ms {holder.split()[-1]},'])
    sign = pick([f'Regards,\n{bank[0]}', f'Team {frm_name}',
                 f'Yours faithfully,\nBranch Manager\n{bank[0]}'])
    if fin:
        sign += f'\nDeposits are held with {bank[0]}.'
    disc = pick(FD_DISCLAIMERS[2:5] +
                (FD_DISCLAIMERS[1:2] if country == 'IN' else []) +
                (FD_DISCLAIMERS[5:] if islamic else []) +
                (FD_DISCLAIMERS[:1] if channel != 'pdf' else []))
    frm = f'{frm_name} <{pick(["alerts", "noreply", "deposits", "advice", "customercare"])}@{dom}>'
    E = ev.evidence
    if channel == 'sms':
        frm = (f'{pick(["VM", "AD", "JD", "BP"])}-{sms_id}' if country == 'IN'
               else sms_id)
        word = {'opened': 'opened', 'renewed': 'renewed', 'matured': 'matured',
                'closed': 'closed prematurely'}[kind] if not notice else None
        bits = [f'{words} A/c {dn_shown}']
        if notice:
            s = (f'Dear Customer, your {words} A/c {dn_shown}' +
                 (f' of {E["principal_minor"]}' if 'principal_minor' in E
                  else '') +
                 (f' @{E["rate_bps"]}' if 'rate_bps' in E else '') +
                 (f' booked on {E["start_on"]}' if 'start_on' in E else '') +
                 (f' matures on {E["matures_on"]}' if 'matures_on' in E
                  else ' matures shortly') +
                 (f' (maturity value {E["maturity_amount_minor"]})'
                  if 'maturity_amount_minor' in E else '') +
                 ' and will be auto renewed. To change, visit branch/app.')
        else:
            s = (f'{bits[0]} {word}' +
                 (f' for {E["principal_minor"]}' if 'principal_minor' in E
                  else '') +
                 (f' @{E["rate_bps"]}' if 'rate_bps' in E else '') +
                 (f' on {E["start_on"]}' if 'start_on' in E else '') +
                 (f'. Maturity dt {E["matures_on"]}' if 'matures_on' in E
                  else '') +
                 (f'. Amt {E["maturity_amount_minor"]}'
                  if 'maturity_amount_minor' in E else '') + '.')
        body = s + f' -{bank[0]}' + (f' via {fin[0]}' if fin else '')
        if lang and chance(0.5):
            body += ' ' + lang
        subject = ''
    elif channel == 'whatsapp':
        frm = f'{frm_name} (WhatsApp Business)'
        lines = [f'Hello {first(holder)} 👋', '', f'🏦 *{bank[0]}*', '',
                 prose[0], '']
        lines += [f'• *{k}:* {v}' for k, v in rows]
        lines += ['', '_Reply MENU for more options_']
        if lang:
            lines += ['', lang]
        body = '\n'.join(lines)
        subject = ''
    elif channel == 'app':
        frm = f'{frm_name} <updates@{dom}>'
        subject = f'Your {frm_name} activity summary'
        noise = ['🎁 Refer a friend and earn ₹500.',
                 '📈 New: 9.10% p.a. on 2 year deposits with select partners.'
                 ' Explore now.',
                 '🔔 Complete your nominee details.',
                 '💡 Tip: deposits up to Rs 5 lakh are insured by DICGC.']
        ours = f'{bank[0]} {words} {dn_shown}: ' + ', '.join(
            f'{k} {v}' for k, v in rows[2:])
        status = {'opened': 'booked', 'renewed': 'renewed', 'matured':
                  'matured', 'closed': 'closed early'}.get(kind,
                                                           'set to auto renew')
        ours = f'✅ {status.capitalize()} · ' + ours
        items = R.sample(noise, 2)
        items.insert(R.randrange(0, 3), ours)
        body = subject + '\n\n' + '\n\n'.join(items) + \
            f'\n\n{prose[0]}\n\nOpen {frm_name} to view.'
    elif channel == 'pdf':
        att = f'FD_Advice_{digits(6)}.pdf'
        body = (f'{greet}\n\nPlease find attached the advice for your '
                f'deposit.\n\n{sign}\n\n' +
                pdf_wrap('DEPOSIT ADVICE' if kind != 'closed' else
                         'DEPOSIT CLOSURE ADVICE', rows, prose, bank[0], att,
                         'Interest is paid as per the deposit terms; TDS is '
                         'deducted as applicable under the Income-tax Act.'
                         if country == 'IN' else 'This advice is subject '
                         'to the bank\'s general terms for term deposits.',
                         city=country))
    elif channel == 'html':
        paras = ''.join(f'<p>{_html.escape(t)}</p>' for t in prose)
        table = html_kv_table(rows)
        lt = f'<p>{_html.escape(lang)}</p>' if lang else ''
        promo = '<p style="color:#a60">Book a deposit online and earn up to ' \
            '0.25% extra. Know more</p>' if chance(0.3) else ''
        inner = f'<p>{_html.escape(greet)}</p>{paras}{table}{lt}{promo}' \
            f'<p>{_html.escape(sign).replace(chr(10), "<br>")}</p>'
        body = html_shell(bank[0], inner, pick([None, subject,
                                                'Your deposit advice']),
                          _html.escape(disc))
    else:
        block = text_rows(rows)
        parts = [greet, '', prose[0], '', block]
        if prose[1:]:
            parts += [''] + prose[1:]
        if lang:
            parts += ['', lang]
        parts += ['', sign, '', disc]
        body = '\n'.join(parts)
    if channel in ('email', 'pdf') and chance(0.14):
        if chance(0.6):
            frm, subject, body = forward_wrap(frm, subject, body, recv)
            tags.append('forward')
        else:
            frm, subject, body = reply_wrap(frm, subject, body, recv)
            tags.append('reply')
    ev.labels.pop('notice', None)
    prune_summaries(channel, subject, body, ev)
    if bank[2] is None and ev.labels.get('country') and not _present(
            'UAE', subject + body):
        ev.labels.pop('country')
    return {'id': f'fd17_{i + 1:03d}', 'source': channel, 'channel': channel,
            'tags': tags, 'from': frm, 'subject': subject, 'body': body,
            'received_at': recv_iso(recv, R.randrange(7, 22), R.randrange(60),
                                    country),
            'expect': ev.labels, 'evidence': ev.evidence}


def gen_deposits():
    kinds = FD_KINDS[:]
    chans = FD_CHANNELS[:]
    R.shuffle(kinds)
    R.shuffle(chans)
    return [fd_case(i, k, chans[i]) for i, k in enumerate(kinds)]


def gen_deposit_negatives():
    out = []
    n = [0]

    def add(cls, channel, frm, subject, body, country='IN'):
        n[0] += 1
        c = neg(f'fd17_neg_{n[0]:03d}', cls, channel, frm, subject, body,
                country=country)
        out.append(c)

    # FD rate promotions
    add('fd_rate_promo', 'html', 'IDFC FIRST Bank <offers@idfcfirstbank.'
        'example.com>', 'Earn up to 7.75% p.a. on Fixed Deposits',
        html_shell('IDFC FIRST Bank', '<h2>Grow your savings</h2>' +
                   html_kv_table([('1 year', '6.75% p.a.'),
                                  ('2 years 1 day to 3 years', '7.25% p.a.'),
                                  ('Senior citizens', 'additional 0.50%')],
                                 'header_row') +
                   '<p>Open an FD in 2 minutes on the app. Minimum deposit '
                   '₹10,000.</p>'))
    add('fd_rate_promo', 'sms', 'AD-AUBANK', '',
        'Book FD @8.10% p.a. for 18 months with AU Small Finance Bank. '
        'Senior citizens get 8.60%. Open now: ex.am/au T&C')
    add('fd_rate_promo', 'email', 'Emirates NBD <offers@emiratesnbd.example.'
        'com>', 'Special 12-month deposit rate: 4.50%',
        'Dear Customer,\n\nLock in our special rate of 4.50% p.a. on a 12 '
        'month Fixed Deposit with a minimum of AED 50,000. Offer valid till '
        '31 March 2027. Book now on the ENBD X app.\n\nTerms apply.', 'AE')
    add('fd_rate_promo', 'whatsapp', 'Stable Money (WhatsApp Business)', '',
        '🚀 *New high!* Earn 9.10% p.a. on a 2 year FD with Unity Small '
        'Finance Bank. Insured up to ₹5 lakh by DICGC.\n\nStart with just '
        '₹1,000 👉 [Invest now]')
    # corporate FD advertisement
    add('corporate_fd_ad', 'html', 'Bajaj Finance <fd@bajajfinserv.example.in>',
        'Bajaj Finance FD: rates up to 8.85%',
        html_shell('Bajaj Finance', '<p>CRISIL AAA/Stable rated. Book a '
                   'Bajaj Finance Fixed Deposit online. Tenure 12 to 60 '
                   'months, interest up to 8.85% p.a.</p><p>Maturity '
                   'calculator: ₹5,00,000 for 36 months could grow to '
                   '₹6,40,000*.</p>'))
    add('corporate_fd_ad', 'email', 'Shriram Finance <invest@shriramfinance.'
        'example.in>', 'Unnati deposits now at 9.40% for women depositors',
        'Dear Investor,\n\nShriram Unnati Fixed Deposit: 9.40% p.a. for '
        'women senior citizens for 50 months. Apply online.\n\n*T&C apply.')
    # RD promos
    add('rd_promo', 'sms', 'VM-SBIINB', '',
        'Start a Recurring Deposit with SBI from Rs 100/month and earn up to '
        '7.00% p.a. Open via YONO now.')
    add('rd_promo', 'html', 'Kotak Mahindra Bank <offers@kotak.example.com>',
        'Save every month with a Recurring Deposit',
        html_shell('Kotak', '<p>Build your savings habit with a Kotak RD. '
                   'Monthly instalment from ₹1,000, tenure 6 months to 10 '
                   'years.</p>'))
    add('rd_promo', 'email', 'RAKBANK <offers@rakbank.example.ae>',
        'Start saving AED 500 a month',
        'Our Saving Plan account helps you save monthly. Earn 3.25% p.a. on '
        'monthly deposits. Apply today.', 'AE')
    # savings interest credits
    add('savings_interest', 'sms', 'VM-HDFCBK', '',
        f'Interest of Rs 1,245.00 credited to your HDFC Bank Savings A/c '
        f'XX{digits(4)} on 31-03-2027. Avl bal Rs 2,45,612.33')
    add('savings_interest', 'email', 'ADCB <alerts@adcb.example.com>',
        'Credit alert on your account',
        f'Dear Customer,\n\nAED 412.50 has been credited to your ADCB Active '
        f'Saver account XXXX{digits(4)} as monthly interest on '
        f'{fdate(recv_dt()[0])}.\n\nAvailable balance: AED 152,300.15', 'AE')
    add('savings_interest', 'sms', 'JD-FEDBNK', '',
        f'Your A/c XX{digits(4)} credited with INR 862.00 towards Savings '
        'Interest. -Federal Bank')
    add('savings_interest', 'html', 'Wio Bank <hello@wio.example.io>',
        'You earned interest this month',
        html_shell('Wio', '<p>Your Saving Space earned AED 96.40 in interest '
                   'this month at 3.25% p.a. Keep saving!</p>'), 'AE')
    # loan offers
    add('loan_offer', 'email', 'ICICI Bank <offers@icicibank.example.com>',
        'Pre-approved personal loan of Rs 5,00,000',
        'Dear Customer, you have a pre-approved personal loan of Rs '
        '5,00,000 at 10.75% p.a. for 60 months. EMI starts at Rs 10,809. '
        'Disbursal in 10 seconds.')
    add('loan_offer', 'sms', 'AD-KOTAKB', '',
        'Loan against FD at 1% over FD rate! Get funds instantly without '
        'breaking your FD. Apply on Kotak app.')
    add('loan_offer', 'html', 'Mashreq <offers@mashreq.example.com>',
        'Personal finance at 5.99%',
        html_shell('Mashreq', '<p>Get up to AED 500,000 with flat rates from '
                   '5.99%. Salary transfer required.</p>'), 'AE')
    # SIP / MF
    add('sip_confirmation', 'email', 'CAMS <donotreply@camsonline.example.com>',
        'SIP registration confirmed',
        f'Folio No: {digits(10)}\nScheme: Example Corporate Bond Fund - '
        'Direct Growth\nSIP Amount: Rs 10,000.00\nSIP Date: 5th of every '
        'month\nStart Date: 05/04/2027\nEnd Date: 05/03/2037\n\nRegards, '
        'CAMS on behalf of Example Mutual Fund')
    add('sip_confirmation', 'sms', 'VM-KFINTK', '',
        f'SIP of Rs 5,000 in Example Banking & PSU Debt Fund processed. '
        f'Units 412.551 @ NAV 12.1196. Folio {digits(8)}.')
    add('sip_confirmation', 'html', 'Zerodha Coin <noreply@zerodha.example.'
        'com>', 'Your SIP order is executed',
        html_shell('Coin', html_kv_table([('Fund', 'Example Liquid Fund'),
                                          ('Amount', '₹2,500.00'),
                                          ('Units', '1.0234'),
                                          ('Status', 'Allotted')])))
    # card statements
    add('card_statement', 'email', 'SBI Card <statements@sbicard.example.com>',
        'Your SBI Card statement',
        'Statement Date: 12 Mar 2027\nTotal Amount Due: Rs 18,412.00\n'
        'Payment Due Date: 01 Apr 2027\nFD-backed card: your card is secured '
        'against FD no. XXXX' + digits(4) + '.')
    add('card_statement', 'html', 'FAB <estatement@bankfab.example.com>',
        'Your credit card statement is ready',
        html_shell('FAB', '<p>Statement balance AED 3,215.40. Minimum due '
                   'AED 160.77 by 05 Apr 2027.</p>'), 'AE')
    # EMI reminders
    add('emi_reminder', 'sms', 'VM-HDFCBK', '',
        f'EMI of Rs 23,410 for Home Loan XX{digits(4)} due on 05-04-2027. '
        'Maintain sufficient balance. -HDFC Bank')
    add('emi_reminder', 'email', 'Bajaj Finance <alerts@bajajfinserv.example.'
        'in>', 'EMI reminder',
        'Your EMI of Rs 3,299 on loan account XX' + digits(4) + ' is due on '
        '02/04/2027.')
    add('emi_reminder', 'sms', 'Emirates NBD' if True else '', '',
        'Reminder: Your personal loan instalment of AED 3,412.00 is due on '
        '01/04/2027.', 'AE')
    # OTPs
    add('otp', 'sms', 'AD-ICICIB', '',
        f'{digits(6)} is the OTP to book your Fixed Deposit of Rs 1,00,000 '
        'on ICICI Bank iMobile. Do not share. Valid 3 min.')
    add('otp', 'sms', 'ADCB', '',
        f'Your OTP for Fixed Deposit placement of AED 50,000.00 is '
        f'{digits(6)}. Never share it.', 'AE')
    add('otp', 'email', 'Axis Bank <alerts@axisbank.example.com>',
        'OTP for FD premature closure',
        f'Your one time password to close FD XXXX{digits(4)} is {digits(6)}. '
        'It is valid for 5 minutes. If you did not request this, call us.')
    # auto replies
    add('auto_reply', 'email', 'Union Bank of India <customercare@unionbank.'
        'example.in>', 'Auto acknowledgement: FD interest certificate',
        'Dear Customer, we have received your mail. Complaint ID '
        f'UBI{digits(8)}. We will respond within 7 working days.')
    add('auto_reply', 'email', 'CBD <care@cbd.example.ae>',
        'Re: Deposit renewal query - Auto reply',
        'Thank you for contacting Commercial Bank of Dubai. Your query has '
        'been logged with reference CRM' + digits(7) + '.', 'AE')
    # TDS / interest certificates
    add('interest_certificate', 'pdf', 'SBI <noreply@sbi.example.co.in>',
        'Form 16A / TDS certificate for FY 2026-27',
        '[Attachment: Form16A.pdf]\nCertificate under section 203 of the '
        'Income-tax Act\nTDS on interest on time deposits\nAmount paid / '
        'credited: Rs 48,210.00\nTax deducted: Rs 4,821.00\nQuarter: Q4')
    add('interest_certificate', 'email', 'HDFC Bank <noreply@hdfcbank.example.'
        'net>', 'Interest certificate for your deposits',
        'Dear Customer,\n\nPlease find attached the interest certificate for '
        'FY 2026-27 for all your deposits.\nTotal interest paid: Rs '
        '1,12,345.00\nTDS deducted: Rs 11,234.50\n\nRegards')
    # rate revision notice
    add('rate_revision', 'email', 'Canara Bank <info@canarabank.example.in>',
        'Revision in deposit interest rates w.e.f. 01.04.2027',
        'Interest rates on domestic term deposits below Rs 3 crore are '
        'revised as below:\n7 to 45 days: 4.00%\n1 year: 6.85%\n444 days: '
        '7.25%\nThe revised rates apply to fresh deposits and renewals.')
    add('rate_revision', 'html', 'Dubai Islamic Bank <info@dib.example.ae>',
        'Updated expected profit rates',
        html_shell('DIB', '<p>Expected profit rates for Wakala deposits from '
                   'April 2027: 3 months 3.10%, 12 months 3.75%.</p>'), 'AE')
    # savings account opened
    add('savings_opened', 'email', 'Kotak Mahindra Bank <welcome@kotak.'
        'example.com>', 'Welcome! Your 811 savings account is open',
        f'Your savings account XXXX{digits(4)} has been opened successfully. '
        'Interest rate: 3.50% p.a. Add money to start earning.')
    add('savings_opened', 'html', 'Mashreq Neo <welcome@mashreq.example.com>',
        'Your account is ready',
        html_shell('Mashreq Neo', '<p>Your Mashreq Neo account is now open. '
                   'Earn up to 4% on your savings with a Neo savings '
                   'account.</p>'), 'AE')
    # sweep promo, account statement, gold loan, debt fund
    add('sweep_promo', 'sms', 'BP-IDFCFB', '',
        'Turn on Auto Sweep: balance above Rs 25,000 moves to FD at 7% and '
        'comes back when you need it. Activate now.')
    add('account_statement', 'pdf', 'Federal Bank <estatement@federalbank.'
        'example.co.in>', 'Account statement March 2027',
        '[Attachment: Statement.pdf]\nOpening balance 1,20,412.00\n'
        '05-03-2027 TRF TO FD XXXX' + digits(4) + '   50,000.00 Dr\n'
        '31-03-2027 SB INTEREST                812.00 Cr\nClosing balance '
        '71,224.00')
    add('account_statement', 'email', 'Emirates Islamic <estatements@'
        'emiratesislamic.example.ae>', 'Your monthly statement',
        'Your statement for March 2027 is attached. Closing balance AED '
        '42,118.20. Profit credited AED 52.11.', 'AE')
    add('gold_loan', 'sms', 'VM-MUTHOT', '',
        'Gold loan at 0.83% per month! Get instant cash against gold. Visit '
        'nearest branch.')
    add('debt_fund', 'html', 'Groww <noreply@groww.example.in>',
        'Better than FD? Try target maturity funds',
        html_shell('Groww', '<p>Target maturity funds may offer FD-like '
                   'predictability with indexation-free taxation. YTM 7.4%.</p>'))
    return out


# ---------------------------------------------------------------------------
# Depository CAS statements
# ---------------------------------------------------------------------------

def isin_check(body11):
    """ISIN check digit (Luhn over letters turned into numbers)."""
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


def make_isin(prefix, used):
    while True:
        rest = prefix + ''.join(pick('0123456789ABCDEFGHJK')
                                if i < 0 else pick('0123456789')
                                for i in range(11 - len(prefix)))
        isin = rest + isin_check(rest)
        if isin not in used:
            used.add(isin)
            return isin


ISSUERS_NCD = ['Example Finance Ltd', 'Sample Housing Finance Ltd',
               'Demo Capital Ltd', 'Placeholder Infra Ltd',
               'Fictive Microfin Ltd', 'Illustra Fincorp Ltd']
PSU_BONDS = ['NHAI', 'REC Ltd', 'PFC Ltd', 'IRFC', 'NHPC', 'HUDCO']
AT1_BANKS = ['State Bank of India', 'Bank of Baroda', 'Canara Bank']
STATES = ['Maharashtra', 'Karnataka', 'Tamil Nadu', 'Gujarat', 'Uttar Pradesh',
          'Kerala', 'Rajasthan', 'West Bengal']
STATE_CODE = {'Maharashtra': '22', 'Karnataka': '19', 'Tamil Nadu': '31',
              'Gujarat': '12', 'Uttar Pradesh': '33', 'Kerala': '20',
              'Rajasthan': '29', 'West Bengal': '35'}
EQUITIES = ['EXAMPLE INDUSTRIES LTD', 'SAMPLE BANK LTD', 'DEMO MOTORS LTD',
            'PLACEHOLDER TECH LTD', 'FICTIVE POWER LTD', 'ILLUSTRA FOODS LTD',
            'MODEL PHARMA LTD']
FUNDS = ['EXAMPLE NIFTY 50 ETF', 'SAMPLE FLEXI CAP FUND - DIRECT GROWTH',
         'DEMO LIQUID BEES', 'PLACEHOLDER GOLD ETF']


def mon3(d):
    return MONTHS[d.month - 1][:3]


def cas_holdings(used, n_debt):
    """Debt holdings with every fact; the renderer decides what prints."""
    kinds = ['ncd', 'psu', 'pp', 'at1', 'gsec', 'frb', 'sdl', 'tbill', 'sgb']
    hs = []
    picks = R.sample(kinds, min(n_debt, len(kinds)))
    while len(picks) < n_debt:
        picks.append(pick(kinds))
    for k in picks:
        h = {'kind': k, 'perpetual': False}
        if k in ('ncd', 'psu', 'pp', 'at1'):
            h['sec'] = 'corporateBond'
            h['isin'] = make_isin('INE' + pick(['0', '1', '5', '9']) +
                                  ''.join(pick('ABCDEFGH') for _ in range(1)) +
                                  digits(2) + pick(['07', '08']), used)
            cpn = pick([725, 750, 790, 815, 850, 875, 899, 910, 935, 960, 1000])
            if k == 'psu':
                cpn = pick([684, 707, 719, 735, 749, 728])
            h['coupon'] = cpn
            y = R.randrange(2027, 2037)
            md = date(y, R.randrange(1, 13), R.randrange(1, 29))
            h['mat'] = md
            if k == 'ncd':
                h['face'] = 100000
                h['units'] = R.randrange(10, 400)
                h['price'] = R.randrange(97000, 104500)
                iss = pick(ISSUERS_NCD)
                h['name_full'] = (f'{cpn / 100:.2f}% {iss} NCD '
                                  f'{md.day:02d}{mon3(md).upper()}{md.year}')
                h['name_bare'] = f'{iss.upper()} SR {pick(["I", "II", "IV", "VII"])} NCD'
            elif k == 'psu':
                h['face'] = 100000
                h['units'] = R.randrange(20, 600)
                h['price'] = R.randrange(100500, 112000)
                iss = pick(PSU_BONDS)
                h['name_full'] = (f'{cpn / 100:.2f}% {iss} Tax Free Bonds '
                                  f'{md.year}')
                h['name_bare'] = f'{iss.upper()} TAX FREE BOND SR {pick(["2A", "3B", "1"])}'
                h['year_in_name'] = True
            elif k == 'pp':
                h['face'] = 10000000
                h['units'] = R.randrange(1, 6)
                h['price'] = R.randrange(9900000, 10250000)
                iss = pick(ISSUERS_NCD)
                h['name_full'] = (f'{iss} {cpn / 100:.2f}% Secured NCD '
                                  f'(Private Placement) {md.day:02d}-'
                                  f'{md.month:02d}-{md.year}')
                h['name_bare'] = f'{iss.upper()} PP NCD'
            else:
                h['face'] = 10000000
                h['units'] = R.randrange(1, 4)
                h['price'] = R.randrange(9950000, 10300000)
                h['perpetual'] = True
                h['mat'] = None
                iss = pick(AT1_BANKS)
                h['name_full'] = (f'{cpn / 100:.2f}% {iss} Perpetual Bond '
                                  'Basel III AT1')
                h['name_bare'] = f'{iss.upper()} AT1 PERPETUAL BOND'
        elif k in ('gsec', 'frb', 'sdl', 'tbill'):
            h['sec'] = 'government'
            h['face'] = 10000
            y = R.randrange(2028, 2054)
            md = date(y, R.randrange(1, 13), R.randrange(1, 29))
            h['mat'] = md
            if k == 'gsec':
                h['isin'] = make_isin('IN0020' + str(R.randrange(16, 26)) +
                                      '0', used)
                cpn = pick([626, 654, 699, 710, 718, 726, 730, 741, 754])
                h['coupon'] = cpn
                h['units'] = R.randrange(1, 60) * 100
                h['price'] = R.randrange(9600, 10600)
                h['name_full'] = f'{cpn / 100:.2f}% GS {md.year}'
                h['name_bare'] = f'GOI LOAN {md.year}'
                h['year_in_name'] = True
            elif k == 'frb':
                h['isin'] = make_isin('IN0020' + str(R.randrange(18, 25)) +
                                      '0', used)
                h['coupon'] = None
                h['units'] = R.randrange(1, 40) * 100
                h['price'] = R.randrange(9900, 10250)
                h['name_full'] = f'GOI FRB {md.year}'
                h['name_bare'] = f'GOI FLOATING RATE BOND {md.year}'
                h['year_in_name'] = True
            elif k == 'sdl':
                st = pick(STATES)
                h['isin'] = make_isin('IN' + STATE_CODE[st] + '20' +
                                      str(R.randrange(18, 26)), used)
                cpn = pick([705, 712, 724, 738, 745, 752, 768])
                h['coupon'] = cpn
                h['units'] = R.randrange(1, 50) * 100
                h['price'] = R.randrange(9700, 10500)
                h['name_full'] = f'{cpn / 100:.2f}% {st} SDL {md.year}'
                h['name_bare'] = f'{st.upper()} STATE DEVELOPMENT LOAN {md.year}'
                h['year_in_name'] = True
            else:
                md = date(2027, R.randrange(4, 13), R.randrange(1, 29))
                h['mat'] = md
                h['isin'] = make_isin('IN002026' + pick(['X', 'Y', 'Z']) +
                                      '', used)
                h['coupon'] = 0
                h['units'] = R.randrange(1, 50) * 100
                h['price'] = R.randrange(9550, 9960)
                h['name_full'] = (f'364 DTB {md.day:02d}{mon3(md).upper()}'
                                  f'{md.year}')
                h['name_bare'] = h['name_full']
        else:  # sgb
            h['sec'] = 'goldBond'
            series = pick(['2019-20 Series X', '2020-21 Series VIII',
                           '2021-22 Series IV', '2022-23 Series II',
                           '2023-24 Series III'])
            iy = int(series[:4])
            h['isin'] = make_isin('IN0020' + series[2:4] + '0', used)
            h['coupon'] = 250
            h['face'] = None
            h['units'] = R.randrange(1, 60)
            h['price'] = R.randrange(760000, 890000)
            md = date(iy + 8, R.randrange(1, 13), R.randrange(1, 29))
            h['mat'] = md
            h['name_full'] = f'SGB {series} 2.50%'
            h['name_bare'] = f'SOVEREIGN GOLD BOND {series}'
        h['value'] = h['units'] * h['price']
        hs.append(h)
    return hs


def amt_str(minor, style):
    whole, frac = divmod(minor, 100)
    if style == 'in':
        return f'{group_in(whole)}.{frac:02d}'
    if style == 'w':
        return f'{whole:,}.{frac:02d}'
    return f'{whole}.{frac:02d}'


def cas_label(h, coupon_shown, mat_exact_shown, year_shown, face_shown):
    lab = {'isin': h['isin'], 'security': h['sec'], 'units': h['units'],
           'value_minor': h['value']}
    if coupon_shown and h.get('coupon') is not None:
        lab['coupon_bps'] = h['coupon']
    if face_shown and h.get('face'):
        lab['face_value_minor'] = h['face']
    if mat_exact_shown and h.get('mat'):
        lab['matures_on'] = iso(h['mat'])
    elif year_shown and h.get('mat'):
        lab['maturity_year'] = h['mat'].year
    if h['perpetual']:
        lab['perpetual'] = True
    return lab


CAS_LAYOUTS = ['nsdl_sections', 'cdsl_flat', 'kv_blocks', 'csv_export',
               'value_first_tabs', 'wrapped_names', 'sentences',
               'two_accounts', 'paged', 'summary_first']


def gen_cas(outdir):
    samples = []
    used = set()
    os.makedirs(os.path.join(outdir, 'cas'), exist_ok=True)
    for i in range(20):
        layout = CAS_LAYOUTS[i % len(CAS_LAYOUTS)]
        dep = 'nsdl' if (i // 2) % 2 == 0 else 'cdsl'
        if layout == 'cdsl_flat':
            dep = 'cdsl'
        if layout == 'nsdl_sections':
            dep = 'nsdl'
        sd = date(2027, R.randrange(1, 7), 1) - timedelta(days=1)
        st = 'in' if chance(0.6) else 'w'
        debt = cas_holdings(used, R.randrange(3, 8))
        neq = R.randrange(2, 6)
        nfu = R.randrange(0, 3)
        eqs = []
        for _ in range(neq):
            eqs.append({'isin': make_isin('INE' + pick('0123456789') +
                                          pick('ABCDEFGH') + digits(2) + '01',
                                          used),
                        'name': pick(EQUITIES), 'units': R.randrange(5, 900),
                        'price': R.randrange(5000, 450000)})
        fus = []
        for _ in range(nfu):
            fus.append({'isin': make_isin('INF' + digits(3) + pick('KLMN') +
                                          '01', used),
                        'name': pick(FUNDS),
                        'units': R.randrange(10, 5000) + R.randrange(1000) /
                        1000,
                        'price': R.randrange(1000, 30000)})
        for e in eqs + fus:
            e['value'] = round(e['units'] * e['price'])
        ctx = dict(dep=dep, sd=sd, st=st, debt=debt, eqs=eqs, fus=fus)
        text, labels = render_cas(layout, ctx)
        fname = f'cas/cas17_{i + 1:02d}_{layout}.txt'
        with open(os.path.join(outdir, fname), 'w', encoding='utf-8') as f:
            f.write(text)
        samples.append({'id': f'cas17_{i + 1:02d}', 'file': fname,
                        'depository': dep, 'statement_date': iso(sd),
                        'equities': len(eqs), 'funds': len(fus),
                        'tags': [layout], 'holdings': labels})
    return samples


def dep_header(dep, sd, style):
    period_from = sd.replace(day=1)
    if dep == 'nsdl':
        top = pick(['NSDL Consolidated Account Statement (CAS)',
                    'National Securities Depository Limited\nCONSOLIDATED '
                    'ACCOUNT STATEMENT',
                    'NSDL e-CAS'])
    else:
        top = pick(['CDSL Consolidated Account Statement',
                    'Central Depository Services (India) Limited\n'
                    'Consolidated Account Statement (CAS)',
                    'CDSL CAS'])
    if style == 'period':
        when = (f'Statement for the period from {fdate(period_from, "d_mon_y")}'
                f' to {fdate(sd, "d_mon_y")}')
    else:
        when = f'Holding statement as on {fdate(sd, pick(["dmy_dash", "d_mon_y", "d_month_y", "dmy_slash"]))}'
    return f'{top}\n{when}\n', when


def acct_line(dep):
    if dep == 'nsdl':
        return (f'NSDL Demat Account   DP Name: EXAMPLE SECURITIES LTD   DP ID: '
                f'IN30{digits(4)}   Client ID: {digits(8)}')
    return (f'CDSL Demat Account   DP Name: SAMPLE BROKING PVT LTD   BO ID: '
            f'1208{digits(12)}')


def render_cas(layout, c):
    dep, sd, st, debt, eqs, fus = (c['dep'], c['sd'], c['st'], c['debt'],
                                   c['eqs'], c['fus'])
    head, _ = dep_header(dep, sd, pick(['period', 'ason']))
    investor = (f'{person().upper()}\n{pick(ADDRESS_LINES)}\nPAN: '
                f'XXXXX{digits(4)}X\n')
    labels = []
    L = [head, investor]
    A = lambda m: amt_str(m, st)  # noqa: E731

    def mat_str(d):
        return fdate(d, pick(['d_mon_y', 'dmy_dash', 'd_MON_y', 'dmy_slash']))

    if layout == 'nsdl_sections':
        L.append(acct_line(dep))
        L.append('\nEquities (E)')
        L.append(f'{"ISIN":<14}{"Security":<34}{"No. of Shares":>14}'
                 f'{"Market Price":>14}{"Value (Rs)":>16}')
        for e in eqs:
            L.append(f'{e["isin"]:<14}{e["name"] + " EQ":<34}{e["units"]:>14}'
                     f'{A(e["price"]):>14}{A(e["value"]):>16}')
        groups = [('Corporate Bonds (C)', 'corporateBond'),
                  ('Government Securities (G)', 'government'),
                  ('Sovereign Gold Bonds', 'goldBond')]
        for title, sec in groups:
            rows = [h for h in debt if h['sec'] == sec]
            if not rows:
                continue
            L.append(f'\n{title}')
            L.append(f'{"ISIN":<14}{"Security":<44}{"Coupon":>8}'
                     f'{"Maturity":>14}{"Face Value":>12}{"Qty":>8}'
                     f'{"Price":>12}{"Value":>16}')
            for h in rows:
                cp = f'{h["coupon"] / 100:.2f}' if h.get('coupon') is not None \
                    else '-'
                md = mat_str(h['mat']) if h.get('mat') else 'Perpetual'
                fv = A(h['face']) if h.get('face') else '-'
                L.append(f'{h["isin"]:<14}{h["name_bare"][:43]:<44}{cp:>8}'
                         f'{md:>14}{fv:>12}{h["units"]:>8}{A(h["price"]):>12}'
                         f'{A(h["value"]):>16}')
                labels.append(cas_label(h, h.get('coupon') is not None,
                                        bool(h.get('mat')), False,
                                        bool(h.get('face'))))
        if fus:
            L.append('\nMutual Fund Units held in demat (M)')
            for f in fus:
                L.append(f'{f["isin"]:<14}{f["name"]:<44}{f["units"]:>12.3f}'
                         f'{A(f["price"]):>12}{A(f["value"]):>16}')
    elif layout == 'cdsl_flat':
        L.append(acct_line(dep))
        L.append('\nHOLDING STATEMENT')
        L.append('ISIN          | Security Description                     | '
                 'Current Bal | Frozen | Pledged | Free Bal | Rate     | '
                 'Value')
        allr = [('e', e) for e in eqs] + [('d', h) for h in debt] + \
            [('f', f) for f in fus]
        R.shuffle(allr)
        for t, x in allr:
            if t == 'd':
                nm = x['name_full']
                q = str(x['units'])
                year_shown = x.get('year_in_name', False)
                exact = x['kind'] in ('ncd', 'pp', 'tbill')
                labels.append(cas_label(x, x.get('coupon') is not None and
                                        x['kind'] not in ('frb',), exact and
                                        bool(x.get('mat')), year_shown, False))
            elif t == 'e':
                nm, q = x['name'] + ' - EQUITY SHARES', str(x['units'])
            else:
                nm, q = x['name'], f'{x["units"]:.3f}'
            L.append(f'{x["isin"]} | {nm:<40} | {q:>11} | {"0":>6} | '
                     f'{"0":>7} | {q:>8} | {A(x["price"]):>8} | '
                     f'{A(x["value"])}')
        L.append(f'\nPortfolio Value: {A(sum(x["value"] for _, x in allr))}')
    elif layout == 'kv_blocks':
        L.append(acct_line(dep))
        L.append('\nYOUR HOLDINGS')
        allr = [('e', e) for e in eqs] + [('d', h) for h in debt] + \
            [('f', f) for f in fus]
        R.shuffle(allr)
        for t, x in allr:
            L.append('-' * 60)
            L.append(f'ISIN            : {x["isin"]}')
            if t == 'd':
                L.append(f'Security Name   : {x["name_bare"]}')
                L.append('Instrument Type : ' + {
                    'corporateBond': pick(['Debenture / Bond', 'Corporate Bond']),
                    'government': pick(['Government Security', 'G-Sec / T-Bill']),
                    'goldBond': 'Sovereign Gold Bond'}[x['sec']])
                cs = x.get('coupon') is not None
                if cs:
                    L.append(f'Coupon Rate     : {x["coupon"] / 100:.2f}%')
                if x.get('mat'):
                    L.append(f'Maturity Date   : {mat_str(x["mat"])}')
                elif x['perpetual']:
                    L.append('Maturity Date   : Perpetual (call option)')
                if x.get('face'):
                    L.append(f'Face Value      : {A(x["face"])}')
                L.append(f'Quantity        : {x["units"]}')
                L.append(f'Market Rate     : {A(x["price"])}')
                L.append(f'Market Value    : {A(x["value"])}')
                labels.append(cas_label(x, cs, bool(x.get('mat')), False,
                                        bool(x.get('face'))))
            else:
                L.append(f'Security Name   : {x["name"]}')
                L.append('Instrument Type : ' + ('Equity' if t == 'e' else
                                                 'Mutual Fund Units'))
                L.append(f'Quantity        : {x["units"] if t == "e" else round(x["units"], 3)}')
                L.append(f'Market Rate     : {A(x["price"])}')
                L.append(f'Market Value    : {A(x["value"])}')
    elif layout == 'csv_export':
        L.append(acct_line(dep))
        L.append('\n"ISIN","Security","Asset Class","Quantity","Coupon %",'
                 '"Maturity","Price","Market Value (INR)"')
        for e in eqs:
            L.append(f'"{e["isin"]}","{e["name"]}","Equity","{e["units"]}","",'
                     f'"","{amt_str(e["price"], "plain")}",'
                     f'"{amt_str(e["value"], "plain")}"')
        for h in debt:
            cls = {'corporateBond': 'Corporate Bond', 'government':
                   'Government Security', 'goldBond': 'SGB'}[h['sec']]
            cp = f'{h["coupon"] / 100:.2f}' if h.get('coupon') is not None \
                else ''
            md = h['mat'].isoformat() if h.get('mat') else ''
            L.append(f'"{h["isin"]}","{h["name_bare"]}","{cls}",'
                     f'"{h["units"]}","{cp}","{md}",'
                     f'"{amt_str(h["price"], "plain")}",'
                     f'"{amt_str(h["value"], "plain")}"')
            labels.append(cas_label(h, bool(cp), bool(md), False, False))
        for f in fus:
            L.append(f'"{f["isin"]}","{f["name"]}","Mutual Fund",'
                     f'"{f["units"]:.3f}","","","{amt_str(f["price"], "plain")}",'
                     f'"{amt_str(f["value"], "plain")}"')
    elif layout == 'value_first_tabs':
        L.append(acct_line(dep))
        L.append('\nValue (Rs.)\tQuantity\tISIN\tSecurity\tType')
        allr = [('e', e) for e in eqs] + [('d', h) for h in debt] + \
            [('f', f) for f in fus]
        R.shuffle(allr)
        for t, x in allr:
            if t == 'd':
                nm = x['name_full']
                typ = {'corporateBond': 'BOND', 'government': 'GSEC',
                       'goldBond': 'SGB'}[x['sec']]
                exact = x['kind'] in ('ncd', 'pp', 'tbill')
                labels.append(cas_label(x, x.get('coupon') is not None and
                                        x['kind'] != 'frb', exact,
                                        x.get('year_in_name', False), False))
                q = str(x['units'])
            elif t == 'e':
                nm, typ, q = x['name'], 'EQ', str(x['units'])
            else:
                nm, typ, q = x['name'], 'MF', f'{x["units"]:.3f}'
            L.append(f'{A(x["value"])}\t{q}\t{x["isin"]}\t{nm}\t{typ}')
    elif layout == 'wrapped_names':
        L.append(acct_line(dep))
        L.append('\nStatement of Holdings - Debt and Equity')
        hdr = (f'{"ISIN":<13} {"Name of Security":<26} {"Cpn%":>6} '
               f'{"Maturity":>12} {"Units":>7} {"Mkt Price":>11} '
               f'{"Mkt Value":>15}')
        L.append(hdr)
        for h in debt:
            nm = h['name_full']
            first, rest = nm[:26], nm[26:]
            cp = f'{h["coupon"] / 100:.2f}' if h.get('coupon') is not None \
                else ''
            md = mat_str(h['mat']) if h.get('mat') else 'PERPETUAL'
            L.append(f'{h["isin"]:<13} {first:<26} {cp:>6} {md:>12} '
                     f'{h["units"]:>7} {A(h["price"]):>11} '
                     f'{A(h["value"]):>15}')
            if rest:
                L.append(f'{"":<13} {rest:<26}')
            labels.append(cas_label(h, bool(cp), bool(h.get('mat')), False,
                                    False))
        for e in eqs:
            L.append(f'{e["isin"]:<13} {e["name"][:26]:<26} {"":>6} {"":>12} '
                     f'{e["units"]:>7} {A(e["price"]):>11} '
                     f'{A(e["value"]):>15}')
        for f in fus:
            L.append(f'{f["isin"]:<13} {f["name"][:26]:<26} {"":>6} {"":>12} '
                     f'{f["units"]:>7.3f} {A(f["price"]):>11} '
                     f'{A(f["value"]):>15}')
    elif layout == 'sentences':
        L.append(acct_line(dep))
        L.append('\nSummary of your holdings')
        for e in eqs:
            L.append(f'You hold {e["units"]} equity shares of {e["name"]} '
                     f'(ISIN {e["isin"]}) valued at Rs. {A(e["value"])}.')
        for h in debt:
            bits = []
            cs = h.get('coupon') is not None
            if cs:
                bits.append(f'coupon {h["coupon"] / 100:.2f}%')
            ms = bool(h.get('mat'))
            if ms:
                bits.append(f'maturing on {mat_str(h["mat"])}')
            if h['perpetual']:
                bits.append('perpetual, no fixed maturity')
            unit = 'grams' if h['sec'] == 'goldBond' else 'units'
            L.append(f'You hold {h["units"]} {unit} of {h["name_bare"]} (ISIN '
                     f'{h["isin"]}; {", ".join(bits)}) valued at Rs. '
                     f'{A(h["value"])} at a market price of Rs. '
                     f'{A(h["price"])}.')
            labels.append(cas_label(h, cs, ms, False, False))
        for f in fus:
            L.append(f'You hold {f["units"]:.3f} units of {f["name"]} (ISIN '
                     f'{f["isin"]}) valued at Rs. {A(f["value"])}.')
    elif layout == 'two_accounts':
        # The same debt ISINs split across two demat accounts.
        split = {}
        for h in debt:
            if h['units'] >= 2 and chance(0.6):
                a = R.randrange(1, h['units'])
                split[h['isin']] = (a, h['units'] - a)
        for acct_no, acc in enumerate(['NSDL', 'CDSL']):
            L.append('')
            L.append(acct_line('nsdl' if acc == 'NSDL' else 'cdsl'))
            L.append(f'{"ISIN":<14}{"Description":<42}{"Qty":>8}'
                     f'{"Rate":>12}{"Amount":>16}')
            for e in eqs[acct_no::2]:
                L.append(f'{e["isin"]:<14}{e["name"]:<42}{e["units"]:>8}'
                         f'{A(e["price"]):>12}{A(e["value"]):>16}')
            for h in debt:
                if h['isin'] in split:
                    q = split[h['isin']][acct_no]
                elif acct_no == 1:
                    continue
                else:
                    q = h['units']
                L.append(f'{h["isin"]:<14}{h["name_full"]:<42}{q:>8}'
                         f'{A(h["price"]):>12}{A(q * h["price"]):>16}')
            if acct_no == 0:
                for f in fus:
                    L.append(f'{f["isin"]:<14}{f["name"][:41]:<42}'
                             f'{f["units"]:>8.3f}{A(f["price"]):>12}'
                             f'{A(f["value"]):>16}')
        for h in debt:
            exact = h['kind'] in ('ncd', 'pp', 'tbill')
            labels.append(cas_label(h, h.get('coupon') is not None and
                                    h['kind'] != 'frb', exact,
                                    h.get('year_in_name', False), False))
    elif layout == 'paged':
        page = [1]

        def hdr():
            L.append(f'\nISIN          SECURITY NAME                        '
                     f'COUPON  MATURITY      QTY        VALUE')

        def footer():
            L.append(f'\n{" " * 30}Page {page[0]} of 3\n\f')
            page[0] += 1
            L.append(head.split('\n')[0] + ' (continued)')
            hdr()
        L.append(acct_line(dep))
        hdr()
        rowsall = [('d', h) for h in debt] + [('e', e) for e in eqs] + \
            [('f', f) for f in fus]
        for j, (t, x) in enumerate(rowsall):
            if j and j % 4 == 0:
                footer()
            if t == 'd':
                cp = f'{x["coupon"] / 100:.2f}%' if x.get('coupon') is not None \
                    else ''
                md = mat_str(x['mat']) if x.get('mat') else ''
                L.append(f'{x["isin"]}  {x["name_bare"][:36]:<36} {cp:>6}  '
                         f'{md:<12} {x["units"]:>5}  {A(x["value"]):>14}')
                labels.append(cas_label(x, bool(cp), bool(md), False, False))
            elif t == 'e':
                L.append(f'{x["isin"]}  {x["name"][:36]:<36} {"":>6}  '
                         f'{"":<12} {x["units"]:>5}  {A(x["value"]):>14}')
            else:
                L.append(f'{x["isin"]}  {x["name"][:36]:<36} {"":>6}  '
                         f'{"":<12} {x["units"]:>9.3f}  {A(x["value"]):>14}')
        L.append(f'\n{" " * 30}Page {page[0]} of 3')
    else:  # summary_first
        total = sum(h['value'] for h in debt) + sum(e['value'] for e in eqs) \
            + sum(f['value'] for f in fus)
        L.append('PORTFOLIO SUMMARY')
        L.append(f'Equity              | {A(sum(e["value"] for e in eqs))}')
        L.append(f'Debt Instruments    | {A(sum(h["value"] for h in debt))}')
        L.append(f'Mutual Funds        | {A(sum(f["value"] for f in fus))}')
        L.append(f'Total               | {A(total)}')
        L.append('')
        L.append(acct_line(dep))
        L.append('\nDEBT INSTRUMENTS')
        L.append('ISIN | Instrument | Coupon | Maturity | Face Value | Qty | '
                 'Market Price | Market Value')
        for sec in ('corporateBond', 'government', 'goldBond'):
            sub = [h for h in debt if h['sec'] == sec]
            for h in sub:
                cp = f'{h["coupon"] / 100:.2f}%' if h.get('coupon') is not None \
                    else '-'
                md = mat_str(h['mat']) if h.get('mat') else 'Perpetual'
                fv = A(h['face']) if h.get('face') else '-'
                L.append(f'{h["isin"]} | {h["name_bare"]} | {cp} | {md} | {fv} | '
                         f'{h["units"]} | {A(h["price"])} | {A(h["value"])}')
                labels.append(cas_label(h, h.get('coupon') is not None,
                                        bool(h.get('mat')), False,
                                        bool(h.get('face'))))
            if sub:
                L.append(f'Sub-total | | | | | | | {A(sum(h["value"] for h in sub))}')
        L.append('\nEQUITY')
        L.append('ISIN | Company | Qty | Price | Value')
        for e in eqs:
            L.append(f'{e["isin"]} | {e["name"]} | {e["units"]} | '
                     f'{A(e["price"])} | {A(e["value"])}')
        if fus:
            L.append('\nMUTUAL FUND UNITS')
            for f in fus:
                L.append(f'{f["isin"]} | {f["name"]} | {f["units"]:.3f} | '
                         f'{A(f["price"])} | {A(f["value"])}')
    L.append('\nNote: Market values are based on the closing price / last '
             'traded price available with the depository. Values of unlisted '
             'or illiquid bonds may not reflect realisable value.')
    L.append(f'{"NSDL" if dep == "nsdl" else "CDSL"} | This is a computer '
             'generated statement.')
    return '\n'.join(L) + '\n', labels


# ---------------------------------------------------------------------------

# Label audit after the first measurement (Dec 29 2026): labels the mail
# text does not support, removed (not scored). Never changed to match a
# reader's output.
LABEL_FIXES = {
    # SMS "matured @4.650 % on 24.10.2026. Maturity dt 22.04.2027": the
    # 'on' date reads as the maturity date and contradicts the printed
    # maturity date, so neither the start nor the maturity date is clear.
    'fd17_050': ['start_on', 'matures_on'],
    # SMS "renewed @4.80% p.a. on 27/06/2027. Amt AED 548,131.51" with no
    # principal and no maturity date: "Amt" may be the renewed amount as
    # well as the maturity amount.
    'fd17_072': ['maturity_amount_minor', 'currency'],
}


def apply_label_fixes(cases):
    for c in cases:
        for k in LABEL_FIXES.get(c['id'], []):
            c['expect'].pop(k, None)
            c.get('evidence', {}).pop(k, None)


def main():
    os.makedirs(OUT, exist_ok=True)
    ins = gen_insurance() + gen_insurance_negatives()
    dep = gen_deposits() + gen_deposit_negatives()
    apply_label_fixes(dep)
    cas = gen_cas(OUT)
    meta = {'seed': SEED, 'generator': 'tool/gen_fresh_heldout_17.py'}
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump({**meta, 'cases': ins}, f, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump({**meta, 'cases': dep}, f, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump({**meta, 'samples': cas}, f, ensure_ascii=False, indent=1)
    npos = sum(1 for c in ins if c['expect'])
    dpos = sum(1 for c in dep if c['expect'])
    print(f'insurance {npos} positives, {len(ins) - npos} negatives; '
          f'deposit {dpos} positives, {len(dep) - dpos} negatives; '
          f'cas {len(cas)} statements, '
          f'{sum(len(s["holdings"]) for s in cas)} debt holdings')


if __name__ == '__main__':
    main()
