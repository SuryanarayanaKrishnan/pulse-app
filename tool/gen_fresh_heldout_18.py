#!/usr/bin/env python3
"""Eighteenth fresh held-out corpus for Pulse's mail readers (Dec 29 2026).

Writes test/fixtures/fresh_heldout_18/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}. Deterministic (seed 180261229). Written without
reading the readers' code, their tests, any earlier held-out generator or
checker, or any earlier batch's fixtures; only the batch 17 harness shape
(file names, JSON keys, wire values of the result fields) was reused.

Everything is synthetic: people, policy / deposit / account numbers, PANs,
addresses and amounts are made up. Company names are used as senders only.

Label rules
-----------
Insurance (`expect` is null for a negative):
* kind: renewal_due | premium_paid | policy_issued | claim_update |
  policy_ended. kind_alt only where a second reading is just as fair.
* insurer: the insurance company (or takaful operator) the mail names; never
  the broker, aggregator, TPA or bank that sent it. insurer_aliases are lower
  case names that appear in the mail as whole words.
* policy_kind (wire: health, life_term, life_savings, motor, home, travel,
  other) only where the mail names the cover. Critical illness is health
  (alt other); personal accident is other (alt health); cyber, pet and marine
  are other; ULIP / endowment / savings plans are life_savings; group health
  is health.
* renews_on: renewal_due = the printed due or expiry date; policy_issued and
  premium_paid = the printed policy end date or the printed next premium due
  date (only one of the two is printed in a mail).
* start_on: printed policy start (issued, or a renewal receipt's new period).
* paid_on: printed date the premium was paid / received.
* premium_minor: the premium the mail asks for or confirms (where a GST
  break up is printed, the total payable / paid).
* currency: currency of the premium, claim or refund amount printed.
* sum_insured_minor: printed sum insured / cover amount / sum assured.
* policy_last4: last four digits of the printed policy number (masked or
  not). Claim, receipt, card and phone numbers are never used.
* claim_status: submitted | info_requested | approved | paid | rejected.
  claim_amount_minor: paid -> amount paid; approved -> amount approved;
  submitted / info_requested / rejected -> amount claimed. Empty where no
  amount is printed.
* end_reason: lapsed | cancelled | surrendered, only where the mail says so
  (a plain "expired" or "matured" policy has no end reason).
FD (`expect` null for a negative):
* kind: opened | renewed | matured | closed. Advance renewal notices are
  kind renewed with tag "notice" (the harness scores them as their own row).
* bank: the bank / NBFC / post office holding the deposit (for a fintech
  app booking, the partner bank). country IN or AE; currency of the deposit.
* principal_minor: deposit amount (renewed: the renewed amount).
* rate_bps: the deposit's interest / expected profit rate (never an
  effective yield or a promo rate).
* start_on: deposit start / value / renewal date; matures_on: maturity date
  (a notice: the coming maturity date; closed: the original maturity date
  where printed); maturity_amount_minor: printed maturity value (never closure
  proceeds); last4: last four digits of the deposit number (never the
  savings account it pays into).
CAS: every debt holding (corporateBond, government, goldBond) is labelled;
equities, ETFs, REIT / InvIT units and fund units are never labelled.
coupon_bps / face_value_minor / matures_on / maturity_year / perpetual only
where printed. statement_date: the "as on" / period end date.
"""

import html
import json
import os
import random
import sys
from datetime import date, datetime, timedelta

SEED = 180261229
R = random.Random(SEED)
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
OUT = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_18')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_fresh_heldout_18 as chk  # noqa: E402

DROPPED = []


def complete(case, field_ok, frags):
    """Appends a short fragment for any labelled fact the text lacks."""
    e = case['expect']
    for k in list(e.keys()):
        if k.endswith('_aliases') or k.endswith('_alt') or k == 'country':
            continue
        text = chk.case_text(case)
        if field_ok(text, k, e[k], e):
            continue
        frag = frags.get(k)
        if frag is None:
            DROPPED.append(f"{case['id']}:{k}")
            e.pop(k)
            if k == 'policy_kind':
                e.pop('policy_kind_alt', None)
            continue
        b = case['body']
        if case['channel'] == 'app_digest':
            app = case['from'].split(' <')[0]
            lines = b.split('\n')
            j = next(n for n, ln in enumerate(lines) if f'{app}: ' in ln)
            lines[j] = lines[j].rstrip() + ' ' + frag.strip()
            case['body'] = '\n'.join(lines)
        elif case['channel'] == 'whatsapp':
            lines = b.rstrip().split('\n')
            lines.insert(len(lines) - 2, frag.strip())
            case['body'] = '\n'.join(lines)
        elif b.rstrip().endswith('</html>'):
            case['body'] = b.replace('</body></html>', f'<p>{html.escape(frag.strip())}</p></body></html>')
        else:
            case['body'] = b.rstrip() + ('\n' if case['channel'] not in ('sms',) else ' ') + frag.strip()


def pick(xs):
    return R.choice(xs)


def chance(p):
    return R.random() < p


# --------------------------------------------------------------- formatting
MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th') }"


DATE_STYLES = ['dmy_slash', 'dmy_dash', 'dmy_dot', 'd_mon_y_dash', 'd_mon_y',
               'd_month_y', 'month_d_y', 'mon_d_y', 'iso', 'd_mon_yy',
               'dth_month_y', 'dmy_slash_yy', 'D_MON_Y', 'd_mon_comma_y']


def fdate(d, style=None):
    s = style or pick(DATE_STYLES)
    if s == 'dmy_slash':
        return f'{d.day:02d}/{d.month:02d}/{d.year}'
    if s == 'dmy_dash':
        return f'{d.day:02d}-{d.month:02d}-{d.year}'
    if s == 'dmy_dot':
        return f'{d.day:02d}.{d.month:02d}.{d.year}'
    if s == 'd_mon_y_dash':
        return f'{d.day:02d}-{MON[d.month - 1]}-{d.year}'
    if s == 'd_mon_y':
        return f'{d.day} {MON[d.month - 1]} {d.year}'
    if s == 'd_month_y':
        return f'{d.day} {MONTH[d.month - 1]} {d.year}'
    if s == 'month_d_y':
        return f'{MONTH[d.month - 1]} {d.day}, {d.year}'
    if s == 'mon_d_y':
        return f'{MON[d.month - 1]} {d.day}, {d.year}'
    if s == 'iso':
        return d.isoformat()
    if s == 'd_mon_yy':
        return f'{d.day:02d}-{MON[d.month - 1]}-{d.year % 100:02d}'
    if s == 'dth_month_y':
        return f'{ordinal(d.day)} {MONTH[d.month - 1]} {d.year}'
    if s == 'dmy_slash_yy':
        return f'{d.day:02d}/{d.month:02d}/{d.year % 100:02d}'
    if s == 'D_MON_Y':
        return f'{d.day:02d}-{MON[d.month - 1].upper()}-{d.year}'
    if s == 'd_mon_comma_y':
        return f'{d.day} {MON[d.month - 1]}, {d.year}'
    raise ValueError(s)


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


def group_west(n, sep=','):
    s = str(n)
    parts = []
    while len(s) > 3:
        parts.insert(0, s[-3:])
        s = s[:-3]
    parts.insert(0, s)
    return sep.join(parts)


def num(minor, grouping='in', dec=None):
    """A number string. grouping: in | west | eu | plain."""
    whole, frac = divmod(minor, 100)
    if dec is None:
        dec = frac != 0 or chance(0.6)
    if frac != 0:
        dec = True
    if grouping == 'in':
        w = group_in(whole)
    elif grouping == 'west':
        w = group_west(whole)
    elif grouping == 'eu':
        w = group_west(whole, '.')
    else:
        w = str(whole)
    if not dec:
        return w
    return f"{w}{',' if grouping == 'eu' else '.'}{frac:02d}"


def money(minor, cur, style=None):
    """Prints an amount the way that currency's mail usually does."""
    if cur == 'INR':
        g = 'in' if chance(0.8) else pick(['west', 'plain'])
        n = num(minor, g)
        pre = pick(['₹', '₹ ', 'Rs.', 'Rs. ', 'Rs ', 'INR ', 'INR ', 'Rs.'])
        suf = pick(['', '', '', '/-']) if not n.endswith('.00') or chance(0.3) else ''
        return f'{pre}{n}{suf}'
    if cur == 'AED':
        n = num(minor, 'west' if chance(0.85) else 'plain')
        return pick([f'AED {n}', f'AED {n}', f'AED{n}', f'{n} AED',
                     f'Dhs {n}', f'Dh {n}', f'AED {n}'])
    if cur == 'USD':
        n = num(minor, 'west')
        return pick([f'USD {n}', f'US$ {n}', f'${n}', f'{n} USD'])
    if cur == 'EUR':
        g = pick(['eu', 'west'])
        n = num(minor, g)
        return pick([f'EUR {n}', f'€{n}', f'{n} EUR', f'€ {n}'])
    if cur == 'GBP':
        n = num(minor, 'west')
        return pick([f'GBP {n}', f'£{n}'])
    raise ValueError(cur)


def lakh_words(minor, cur='INR'):
    """Sum insured in lakh / crore words where it divides cleanly."""
    rupees = minor // 100
    if rupees % 10000000 == 0 and chance(0.6):
        v = rupees // 10000000
        return f"{pick(['₹', 'Rs. ', 'INR '])}{v} {pick(['Crore', 'crore', 'Cr'])}"
    if rupees % 100000 == 0 and rupees < 10000000:
        v = rupees // 100000
        return f"{pick(['₹', 'Rs ', 'INR ', '₹ '])}{v} {pick(['Lakh', 'lakh', 'Lakhs', 'lacs', 'Lac'])}"
    if rupees % 50000 == 0 and rupees < 10000000:
        v = rupees / 100000
        return f"{pick(['₹', 'Rs '])}{v:g} {pick(['Lakh', 'lakh'])}"
    return money(minor, cur)


def pct(bps, style=None):
    s = style or pick(['a', 'b', 'c', 'd', 'e'])
    whole = f'{bps / 100:.2f}'
    short = f'{bps / 100:g}'
    if s == 'a':
        return f'{whole}%'
    if s == 'b':
        return f'{whole}% p.a.'
    if s == 'c':
        return f'{short}%'
    if s == 'd':
        return f'{whole} %'
    return f'{whole}% per annum'


# ------------------------------------------------------------------- people
FIRST = ['Aarav', 'Ishita', 'Kabir', 'Meera', 'Rohan', 'Tanvi', 'Vikram',
         'Ananya', 'Farhan', 'Noor', 'Omar', 'Layla', 'Sanjay', 'Priyanka',
         'Gurpreet', 'Harleen', 'Subhashree', 'Debasish', 'Joseph', 'Mariam',
         'Arjun', 'Kavya', 'Yusuf', 'Hessa', 'Nikhil', 'Rhea', 'Siddharth',
         'Zainab', 'Manpreet', 'Lipika', 'Ravi', 'Deepa', 'Aditya', 'Sneha']
LAST = ['Varkey', 'Malhotrin', 'Deshpandey', 'Iyengaar', 'Qureshy', 'Al Mehairbi',
        'Kapoorwal', 'Sahoo', 'Mohapatro', 'Sandhu', 'Grewaal', 'Fernandes',
        'Pillaai', 'Bhattacharjee', 'Al Suwaidy', 'Nair', 'Rathore', 'Chhabra',
        'Mishraa', 'Thomaskutty', 'Rizvi', 'Banerjeet', 'Kulkarnee', 'Shetty']


def person():
    return f'{pick(FIRST)} {pick(LAST)}'


def digits(n):
    return ''.join(R.choice('0123456789') for _ in range(n))


def last4():
    while True:
        d = digits(4)
        if d[0] != '0' or chance(0.2):
            return d


def mask(acct, keep=4):
    style = pick(['X', 'x', '*', 'XX', 'end'])
    tail = acct[-keep:]
    if style == 'X':
        return 'X' * (len(acct) - keep) + tail
    if style == 'x':
        return 'xx' + tail
    if style == '*':
        return '*' * 4 + tail
    if style == 'XX':
        return 'XXXX XXXX ' + tail
    return f'ending {tail}'


def received(lo=date(2026, 11, 2), hi=date(2026, 12, 27), tz=None):
    d = lo + timedelta(days=R.randint(0, (hi - lo).days))
    t = timedelta(hours=R.randint(6, 22), minutes=R.randint(0, 59))
    tz = tz or pick(['+04:00', '+05:30'])
    dt = datetime(d.year, d.month, d.day) + t
    return d, dt.strftime('%Y-%m-%dT%H:%M:00') + tz


def add_years(d, n):
    try:
        return d.replace(year=d.year + n)
    except ValueError:
        return d.replace(year=d.year + n, day=28)


def add_months(d, n):
    m = d.month - 1 + n
    y = d.year + m // 12
    m = m % 12 + 1
    day = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31, 30,
                      31, 30, 31][m - 1])
    return date(y, m, day)


# ---------------------------------------------------------------- languages
LANG = {
    'hi': ['प्रिय ग्राहक, यह संदेश आपकी जानकारी के लिए है।',
           'कृपया अपनी पॉलिसी के विवरण जाँच लें।',
           'किसी भी सहायता के लिए हमारे टोल फ्री नंबर पर संपर्क करें।'],
    'ar': ['عزيزي العميل، شكراً لاختياركم خدماتنا.',
           'للاستفسار يرجى التواصل مع مركز خدمة العملاء.',
           'هذه رسالة آلية، يرجى عدم الرد عليها.'],
    'pa': ['ਪਿਆਰੇ ਗਾਹਕ, ਸਾਡੀ ਸੇਵਾ ਚੁਣਨ ਲਈ ਧੰਨਵਾਦ।',
           'ਕਿਸੇ ਵੀ ਮਦਦ ਲਈ ਸਾਡੇ ਨਾਲ ਸੰਪਰਕ ਕਰੋ।'],
    'or': ['ପ୍ରିୟ ଗ୍ରାହକ, ଆମ ସେବା ବାଛିଥିବାରୁ ଧନ୍ୟବାଦ।',
           'ଅଧିକ ସୂଚନା ପାଇଁ ଆମ ଗ୍ରାହକ ସେବା କେନ୍ଦ୍ର ସହ ଯୋଗାଯୋଗ କରନ୍ତୁ।'],
}


def lang_line(code):
    return pick(LANG[code])


DISCLAIMERS = [
    'This is a system generated e-mail. Please do not reply to this mail.',
    'Insurance is the subject matter of solicitation. For more details on '
    'risk factors, terms and conditions please read the sales brochure '
    'carefully before concluding a sale.',
    'Beware of spurious phone calls and fictitious / fraudulent offers. IRDAI '
    'is not involved in activities like selling insurance policies.',
    'CONFIDENTIALITY: This e-mail and any attachment are intended only for '
    'the addressee. If you received it in error please delete it.',
    'Never share your OTP, password or CVV with anyone, including our staff.',
    'Please consider the environment before printing this e-mail.',
    'Trade Logo displayed above belongs to the respective owner and is used '
    'under license.',
]

SIGNOFFS = ['Warm regards,', 'Regards,', 'Thanks & Regards,', 'Sincerely,',
            'Best regards,', 'Yours faithfully,', 'Team']


# ------------------------------------------------------------- shared shells
def wrap_forward(body, orig_from, orig_subject, orig_when, html_mode=False):
    note = pick(['FYI', 'Please file this one.', 'see below',
                 'Forwarding for our records.', 'Pls check', 'fwd'])
    who = person()
    hdr = ('---------- Forwarded message ---------\n'
           f'From: {orig_from}\nDate: {orig_when}\nSubject: {orig_subject}\n'
           f'To: {who.lower().replace(" ", ".")}@mailbox.example\n\n')
    if html_mode:
        return (f'<div dir="ltr">{note}<br><br><div class="gmail_quote">'
                + hdr.replace('\n', '<br>') + body + '</div></div>')
    return f'{note}\n\n{hdr}{body}'


def wrap_reply(body, orig_from, orig_when):
    top = pick(['Thanks, noted.', 'Received, thank you.',
                'Ok. Please share the soft copy as well.',
                'Thank you for the update.', 'Noted with thanks'])
    quoted = '\n'.join('> ' + ln if ln else '>' for ln in body.split('\n'))
    return f'{top}\n\n{person()}\n\nOn {orig_when}, {orig_from} wrote:\n{quoted}'


def html_doc(paras, rows, foot, title=None):
    style = pick(['table', 'divs', 'nested'])
    out = ['<html><head><meta charset="utf-8"><style>td{font-family:Arial;'
           'font-size:13px}</style></head><body>']
    if title:
        out.append(f'<h2 style="color:#0b4f9c">{html.escape(title)}</h2>')
    for p in paras:
        out.append(f'<p>{html.escape(p)}</p>')
    if rows:
        if style == 'table':
            out.append('<table border="1" cellpadding="4" cellspacing="0">')
            for k, v in rows:
                out.append(f'<tr><td><b>{html.escape(k)}</b></td>'
                           f'<td>{html.escape(v)}</td></tr>')
            out.append('</table>')
        elif style == 'divs':
            for k, v in rows:
                out.append(f'<div><span style="color:#666">{html.escape(k)}:'
                           f'</span>&nbsp;<strong>{html.escape(v)}</strong></div>')
        else:
            out.append('<table width="100%"><tr><td><table>')
            for k, v in rows:
                out.append(f'<tr><td width="45%">{html.escape(k)}</td><td>'
                           f'{html.escape(v)}</td></tr>')
            out.append('</table></td></tr></table>')
    for f in foot:
        out.append(f'<p style="font-size:10px;color:#999">{html.escape(f)}</p>')
    out.append('</body></html>')
    sep = pick(['', '\n'])
    return sep.join(out)


def kv_plain(rows):
    style = pick(['colon', 'pad', 'dash', 'bullets', 'pipe'])
    w = max(len(k) for k, _ in rows) + 2
    out = []
    for k, v in rows:
        if style == 'colon':
            out.append(f'{k}: {v}')
        elif style == 'pad':
            out.append(f'{k.ljust(w)}: {v}')
        elif style == 'dash':
            out.append(f'{k} - {v}')
        elif style == 'bullets':
            out.append(f'• {k}: {v}')
        else:
            out.append(f'| {k} | {v} |')
    return '\n'.join(out)


def pdf_text(title, rows, header_lines, page_extra=None):
    w = pick([28, 32, 36])
    out = [f'--- Attachment: {title} ---', '']
    out += header_lines
    out.append('')
    for k, v in rows:
        if chance(0.5):
            out.append(f'{k.ljust(w)}{v}')
        else:
            out.append(f'{k.ljust(w)}:   {v}')
    if page_extra:
        out += ['', 'Page 1 of 2', '\f', header_lines[0], ''] + page_extra
        out += ['', 'Page 2 of 2']
    return '\n'.join(out)


def render_email(channel, intro, rows, outro, sender_name, lang=None,
                 title=None, wrap=None, orig_from='', subject='', when=''):
    """Plain, HTML or PDF-as-text body from paragraphs and key/value rows."""
    greet = pick([f'Dear {person()},', 'Dear Customer,', 'Dear Sir/Madam,',
                  f'Hello {pick(FIRST)},', f'Dear Mr./Ms. {pick(LAST)},',
                  'Dear Valued Customer,', 'Hi,'])
    foot = [pick(DISCLAIMERS)] + ([pick(DISCLAIMERS)] if chance(0.4) else [])
    paras = [greet] + intro
    if lang:
        paras.insert(1 if chance(0.5) else len(paras), lang_line(lang))
    tail = outro + [pick(SIGNOFFS), sender_name]
    if channel == 'email_html':
        body = html_doc(paras, rows, tail + foot, title)
        if wrap == 'fwd':
            body = wrap_forward(body, orig_from, subject, when, html_mode=True)
        return body
    if channel == 'pdf_text':
        lead = pick(['Please find attached the document for your reference.',
                     'PFA.', 'Your document is attached with this mail.',
                     'Attached: your document. Password is not required.'])
        hdr = [sender_name.upper(), title or 'DOCUMENT']
        body = (f'{greet}\n\n{lead}\n\n' +
                pdf_text((title or 'document').replace(' ', '_') + '.pdf',
                         rows, hdr,
                         page_extra=foot if chance(0.4) else None) +
                '\n\n' + '\n'.join(intro[:1]))
        return body
    parts = ['\n\n'.join(paras)]
    if rows:
        parts.append(kv_plain(rows))
    parts.append('\n\n'.join(outro))
    parts.append(f'{pick(SIGNOFFS)}\n{sender_name}')
    parts.append('\n'.join(foot))
    body = '\n\n'.join(p for p in parts if p)
    if wrap == 'fwd':
        body = wrap_forward(body, orig_from, subject, when)
    elif wrap == 'reply':
        body = wrap_reply(body, orig_from, when)
    return body


def when_str(recv_iso):
    dt = datetime.fromisoformat(recv_iso[:19])
    return pick([dt.strftime('%a, %d %b %Y at %H:%M'),
                 dt.strftime('%d/%m/%Y %I:%M %p'),
                 dt.strftime('%A, %B %d, %Y %I:%M %p')])


def digest(app, item_line, recv_iso):
    noise = [
        'Swiggy: Your order from Paradise Biryani is out for delivery',
        'Amazon: Your package was delivered to the front door',
        'Careem: Rate your ride with Imran',
        'Zomato: Flat 50% off on your next order',
        'Uber: Your weekly ride summary is ready',
        'Noon: Price drop on items in your wishlist',
        'Google Pay: You received ₹250 from Rhea',
        'Talabat: Your order has been picked up',
        'CRED: Your bill payment reminder for card ending 4417',
        'LinkedIn: 5 people viewed your profile',
    ]
    items = R.sample(noise, R.randint(1, 3))
    items.insert(R.randint(0, len(items)), item_line)
    dt = datetime.fromisoformat(recv_iso[:19])
    lines = [f'{app} notification summary for {dt.strftime("%d %b %Y")}',
             f'You have {len(items)} new notifications', '']
    for i, it in enumerate(items):
        tstamp = (dt - timedelta(minutes=17 * (i + 1))).strftime('%H:%M')
        lines.append(pick([f'• {it}  ({tstamp})', f'[{tstamp}] {it}',
                           f'{i + 1}. {it}']))
    lines += ['', 'Manage notification settings in the app.']
    return '\n'.join(lines)


# ============================================================ INSURANCE
# name, aliases (as printed), sender, country, type
INSURERS_IN = [
    ('HDFC ERGO General Insurance Company Ltd', ['hdfc ergo'], 'HDFC ERGO <care@hdfcergo.com>', 'hdfcergo', 'gen'),
    ('ICICI Lombard General Insurance', ['icici lombard'], 'ICICI Lombard <customersupport@icicilombard.com>', 'icicilombard', 'gen'),
    ('Star Health and Allied Insurance', ['star health'], 'Star Health <noreply@starhealth.in>', 'starhealth', 'health'),
    ('Niva Bupa Health Insurance', ['niva bupa'], 'Niva Bupa <customercare@nivabupa.com>', 'nivabupa', 'health'),
    ('Care Health Insurance', ['care health'], 'Care Health Insurance <customerfirst@careinsurance.com>', 'careinsurance', 'health'),
    ('Bajaj Allianz General Insurance', ['bajaj allianz'], 'Bajaj Allianz <bagichelp@bajajallianz.co.in>', 'bajajallianz', 'gen'),
    ('Tata AIG General Insurance', ['tata aig'], 'Tata AIG <customersupport@tataaig.com>', 'tataaig', 'gen'),
    ('SBI General Insurance', ['sbi general'], 'SBI General <customer.care@sbigeneral.in>', 'sbigeneral', 'gen'),
    ('Go Digit General Insurance', ['go digit', 'digit insurance', 'digit'], 'Digit Insurance <hello@godigit.com>', 'godigit', 'gen'),
    ('Acko General Insurance', ['acko'], 'ACKO <noreply@acko.com>', 'acko', 'gen'),
    ('The New India Assurance Co. Ltd.', ['new india assurance'], 'New India Assurance <noreply@newindia.co.in>', 'newindia', 'gen'),
    ('United India Insurance Company Limited', ['united india insurance', 'united india'], 'United India Insurance <customercare@uiic.co.in>', 'uiic', 'gen'),
    ('ManipalCigna Health Insurance', ['manipalcigna', 'manipal cigna'], 'ManipalCigna <customercare@manipalcigna.com>', 'manipalcigna', 'health'),
    ('Aditya Birla Health Insurance', ['aditya birla health'], 'Aditya Birla Health Insurance <care.healthinsurance@adityabirlacapital.com>', 'abhi', 'health'),
    ('IFFCO-Tokio General Insurance', ['iffco tokio', 'iffco-tokio'], 'IFFCO Tokio <support@iffcotokio.co.in>', 'iffcotokio', 'gen'),
    ('Royal Sundaram General Insurance', ['royal sundaram'], 'Royal Sundaram <customer.services@royalsundaram.in>', 'royalsundaram', 'gen'),
    ('Zuno General Insurance', ['zuno'], 'Zuno <hello@hizuno.com>', 'zuno', 'gen'),
    ('Cholamandalam MS General Insurance', ['cholamandalam ms', 'chola ms'], 'Chola MS <customercare@cholams.murugappa.com>', 'cholams', 'gen'),
    ('Future Generali India Insurance', ['future generali'], 'Future Generali <fgcare@futuregenerali.in>', 'fgii', 'gen'),
    ('Liberty General Insurance', ['liberty general'], 'Liberty General Insurance <care@libertyinsurance.in>', 'liberty', 'gen'),
]
LIFE_IN = [
    ('Life Insurance Corporation of India', ['lic', 'life insurance corporation'], 'LIC of India <donotreply@licindia.com>', 'lic', 'life'),
    ('HDFC Life Insurance', ['hdfc life'], 'HDFC Life <service@hdfclife.com>', 'hdfclife', 'life'),
    ('ICICI Prudential Life Insurance', ['icici prudential life', 'icici pru life', 'icici prudential'], 'ICICI Prudential Life <lifeline@iciciprulife.com>', 'iprulife', 'life'),
    ('Axis Max Life Insurance', ['axis max life', 'max life'], 'Axis Max Life <service.helpdesk@maxlifeinsurance.com>', 'maxlife', 'life'),
    ('SBI Life Insurance', ['sbi life'], 'SBI Life <info@sbilife.co.in>', 'sbilife', 'life'),
    ('Tata AIA Life Insurance', ['tata aia'], 'Tata AIA Life <customercare@tataaia.com>', 'tataaia', 'life'),
    ('Kotak Mahindra Life Insurance', ['kotak life', 'kotak mahindra life'], 'Kotak Life <clientservicedesk@kotak.com>', 'kotaklife', 'life'),
    ('Bajaj Allianz Life Insurance', ['bajaj allianz life'], 'Bajaj Allianz Life <customercare@bajajallianz.co.in>', 'balic', 'life'),
    ('PNB MetLife India Insurance', ['pnb metlife'], 'PNB MetLife <indiaservice@pnbmetlife.co.in>', 'pnbmetlife', 'life'),
    ('Canara HSBC Life Insurance', ['canara hsbc life'], 'Canara HSBC Life <customerservice@canarahsbclife.in>', 'chlife', 'life'),
    ('Bandhan Life Insurance', ['bandhan life'], 'Bandhan Life <care@bandhanlife.com>', 'bandhanlife', 'life'),
]
INSURERS_AE = [
    ('Orient Insurance PJSC', ['orient insurance'], 'Orient Insurance <customer.care@orientinsurance.ae>', 'orient', 'gen'),
    ('Sukoon Insurance', ['sukoon'], 'Sukoon Insurance <service@sukoon.com>', 'sukoon', 'gen'),
    ('GIG Gulf', ['gig gulf'], 'GIG Gulf <customerservice@giggulf.ae>', 'giggulf', 'gen'),
    ('Daman National Health Insurance', ['daman'], 'Daman <noreply@damanhealth.ae>', 'daman', 'health'),
    ('Abu Dhabi National Insurance Company', ['adnic', 'abu dhabi national insurance'], 'ADNIC <motor@adnic.ae>', 'adnic', 'gen'),
    ('Salama Islamic Arab Insurance', ['salama'], 'Salama Takaful <care@salama.ae>', 'salama', 'takaful'),
    ('Takaful Emarat', ['takaful emarat'], 'Takaful Emarat <care@takafulemarat.com>', 'takemarat', 'takaful'),
    ('Watania Takaful', ['watania'], 'Watania Takaful <info@watania.ae>', 'watania', 'takaful'),
    ('Dubai Islamic Insurance & Reinsurance (Aman)', ['aman', 'dubai islamic insurance'], 'AMAN Insurance <customerservice@aman.ae>', 'aman', 'takaful'),
    ('Al Sagr National Insurance', ['al sagr'], 'Al Sagr Insurance <info@alsagrins.ae>', 'alsagr', 'gen'),
    ('Union Insurance', ['union insurance'], 'Union Insurance <customercare@unioninsuranceuae.com>', 'union', 'gen'),
    ('Dubai Insurance Company', ['dubai insurance'], 'Dubai Insurance <motor@dubins.ae>', 'dubins', 'gen'),
    ('Al Ain Ahlia Insurance', ['al ain ahlia'], 'Al Ain Ahlia Insurance <care@alahlia.ae>', 'alahlia', 'gen'),
    ('Emirates Insurance Company', ['emirates insurance'], 'Emirates Insurance <service@eminsco.com>', 'eminsco', 'gen'),
    ('Methaq Takaful Insurance', ['methaq'], 'Methaq Takaful <info@methaq.ae>', 'methaq', 'takaful'),
    ('MetLife Gulf', ['metlife'], 'MetLife Gulf <gulfcustomercare@metlife.ae>', 'metlifegulf', 'life'),
    ('Zurich International Life', ['zurich'], 'Zurich International Life <helpdesk@zurich.ae>', 'zurichint', 'life'),
    ('Friends Provident International', ['friends provident international', 'friends provident'], 'Friends Provident International <service@fpinternational.ae>', 'fpi', 'life'),
]
# intermediaries: name, sender, country, kind
BROKERS_IN = [('Policybazaar', 'Policybazaar <service@policybazaar.com>', 'broker'),
              ('InsuranceDekho', 'InsuranceDekho <care@insurancedekho.com>', 'broker'),
              ('Ditto Insurance', 'Ditto <hello@joinditto.in>', 'broker'),
              ('Turtlemint', 'Turtlemint <support@turtlemint.com>', 'broker'),
              ('RenewBuy', 'RenewBuy <care@renewbuy.com>', 'broker'),
              ('HDFC Bank', 'HDFC Bank InstaAlerts <alerts@hdfcbank.net>', 'bank'),
              ('ICICI Bank', 'ICICI Bank <customercare@icicibank.com>', 'bank'),
              ('Axis Bank', 'Axis Bank <alerts@axisbank.com>', 'bank')]
BROKERS_AE = [('Policybazaar.ae', 'Policybazaar.ae <care@policybazaar.ae>', 'broker'),
              ('Yallacompare', 'yallacompare <noreply@yallacompare.com>', 'broker'),
              ('InsuranceMarket.ae', 'InsuranceMarket.ae <hello@insurancemarket.ae>', 'broker'),
              ('Emirates NBD', 'Emirates NBD <bancassurance@emiratesnbd.com>', 'bank'),
              ('Mashreq', 'Mashreq Bank <insurance@mashreq.com>', 'bank'),
              ('ADCB', 'ADCB <bancassurance@adcb.com>', 'bank')]
TPAS_IN = [('Medi Assist', 'Medi Assist <claims@mediassist.in>'),
           ('MDIndia Health Insurance TPA', 'MDIndia TPA <claims@mdindia.com>'),
           ('Paramount Health Services TPA', 'Paramount TPA <claims@paramounttpa.com>'),
           ('Vidal Health TPA', 'Vidal Health <care@vidalhealth.com>'),
           ('Family Health Plan Insurance TPA', 'FHPL <claims@fhpl.net>'),
           ('Raksha Health Insurance TPA', 'Raksha TPA <claims@rakshatpa.com>')]
TPAS_AE = [('NAS Administration Services', 'NAS <claims@nas.ae>'),
           ('NEXtCARE', 'NEXtCARE <claims@nextcarehealth.com>'),
           ('MedNet UAE', 'MedNet <claims@mednet-uae.com>'),
           ('Neuron', 'Neuron <claims@neuron.ae>')]

# policy key -> (label wire, alt, words that name it, which insurer type)
PK = {
    'health': ('health', None, ['Health Insurance', 'health insurance policy', 'Mediclaim', 'Family Floater health plan', 'Individual Health Policy'], 'health'),
    'group_health': ('health', None, ['Group Health Insurance', 'group mediclaim', 'Group Medical Cover', 'employer group health policy'], 'health'),
    'ci': ('health', 'other', ['Critical Illness cover', 'Critical Illness Insurance', 'critical illness policy'], 'health'),
    'pa': ('other', 'health', ['Personal Accident policy', 'Personal Accident Insurance', 'Group Personal Accident cover'], 'gen'),
    'motor': ('motor', None, ['Motor Insurance', 'Private Car Package Policy', 'car insurance', 'Comprehensive Motor policy', 'Motor Comprehensive'], 'gen'),
    'two_wheeler': ('motor', None, ['Two Wheeler Package Policy', 'bike insurance', 'two wheeler insurance'], 'gen'),
    'term': ('life_term', None, ['Term Life plan', 'term insurance', 'Term Plan', 'term life policy'], 'life'),
    'ulip': ('life_savings', None, ['ULIP', 'Unit Linked Insurance Plan', 'unit linked plan'], 'life'),
    'endowment': ('life_savings', None, ['Endowment plan', 'guaranteed savings plan', 'Money Back policy', 'savings plan'], 'life'),
    'travel': ('travel', None, ['Travel Insurance', 'Overseas Travel policy', 'Student Travel Insurance', 'travel policy'], 'gen'),
    'home': ('home', None, ['Home Insurance', 'Home Contents policy', 'Householder Package Policy', 'home insurance policy'], 'gen'),
    'cyber': ('other', None, ['Cyber Insurance', 'Personal Cyber Protect policy', 'cyber risk cover'], 'gen'),
    'pet': ('other', None, ['Pet Insurance', 'pet dog insurance', 'Pet Care policy'], 'gen'),
    'marine': ('other', None, ['Marine Cargo policy', 'Marine Transit Insurance', 'marine open policy'], 'gen'),
}


def pick_insurer(country, pkkey):
    need = PK[pkkey][3]
    if country == 'IN':
        pool = LIFE_IN if need == 'life' else [i for i in INSURERS_IN
                                                if need != 'gen' or i[4] == 'gen']
        if need == 'health':
            pool = [i for i in INSURERS_IN]
    else:
        if need == 'life':
            pool = [i for i in INSURERS_AE if i[4] in ('life', 'takaful')]
        elif need == 'health':
            pool = [i for i in INSURERS_AE if i[4] != 'life']
        else:
            pool = [i for i in INSURERS_AE if i[4] in ('gen', 'takaful')]
    return pick(pool)


def policy_number(country, l4):
    y = pick(['2026', '2027', '2025'])
    if country == 'IN':
        f = pick([
            lambda: digits(R.randint(8, 14)) + l4,
            lambda: f'{digits(4)}/{digits(6)}/{digits(2)}/{y}/{digits(2)}{l4}',
            lambda: f'OG-{y[2:]}-{digits(4)}-{digits(4)}-{digits(4)}{l4}',
            lambda: f'P{digits(6)}{l4}',
            lambda: f'{digits(2)}{chr(65 + R.randint(0, 25))}{digits(5)}{l4}',
            lambda: f'H{digits(3)}{chr(65 + R.randint(0, 25))}{digits(4)}{l4}',
        ])
    else:
        f = pick([
            lambda: f'P/{digits(4)}/{y}/{digits(1)}{l4}',
            lambda: f'DXB/{pick(["MOT", "MED", "HOM", "TRV", "LIF"])}/{y}/{digits(2)}{l4}',
            lambda: f'{digits(2)}-{digits(3)}-{y}-{digits(2)}{l4}',
            lambda: f'AUH{digits(6)}{l4}',
            lambda: digits(8) + l4,
        ])
    return f()


SMS_IDS_IN = ['VM-', 'AD-', 'JD-', 'BZ-', 'VK-', 'AX-', 'JM-']


def sms_from(short):
    if chance(0.25):
        return short[:11].upper()
    return pick(SMS_IDS_IN) + short[:6].upper() + pick(['', '-S', '-T'])


INS_CHANNELS = ['email_plain'] * 5 + ['email_html'] * 5 + ['sms'] * 3 + \
    ['whatsapp'] * 2 + ['app_digest'] * 2 + ['pdf_text'] * 2


def ins_case(idx, kind):
    country = 'IN' if chance(0.62) else 'AE'
    pool = {
        'renewal_due': ['health', 'health', 'motor', 'motor', 'two_wheeler', 'term', 'home', 'ci', 'pa', 'travel', 'cyber', 'pet', 'group_health', 'ulip', 'endowment'],
        'premium_paid': ['health', 'motor', 'term', 'term', 'ulip', 'endowment', 'home', 'ci', 'pa', 'two_wheeler', 'cyber', 'travel'],
        'policy_issued': ['health', 'motor', 'travel', 'travel', 'home', 'term', 'pet', 'cyber', 'marine', 'pa', 'ci', 'group_health', 'two_wheeler'],
        'claim_update': ['health', 'health', 'health', 'group_health', 'motor', 'motor', 'travel', 'home', 'pa', 'ci', 'pet', 'marine'],
        'policy_ended': ['health', 'motor', 'term', 'ulip', 'ulip', 'endowment', 'travel', 'home', 'two_wheeler', 'pa'],
    }[kind]
    pk = pick(pool)
    if country == 'AE' and pk in ('two_wheeler', 'ulip') and chance(0.6):
        pk = pick(['motor', 'health', 'home'])
    ins = pick_insurer(country, pk)
    iname, ialiases, isender, ishort, itype = ins
    via = None
    r = R.random()
    if kind == 'claim_update' and pk in ('health', 'group_health', 'ci', 'pa') and r < 0.4:
        via = ('tpa',) + pick(TPAS_IN if country == 'IN' else TPAS_AE)
    elif r < 0.25:
        via = ('broker',) + pick(BROKERS_IN if country == 'IN' else BROKERS_AE)[:2]
    channel = pick(INS_CHANNELS)
    if kind == 'policy_issued' and channel == 'sms' and chance(0.5):
        channel = 'pdf_text'
    cur = 'INR' if country == 'IN' else 'AED'
    if country == 'AE' and itype == 'life' and chance(0.6):
        cur = pick(['USD', 'USD', 'EUR', 'GBP'])
    recv_d, recv_iso = received()
    l4 = last4()
    polno = policy_number(country, l4)
    pk_wire, pk_alt, pk_words, _ = PK[pk]
    pk_word = pick(pk_words)
    name_pk = chance(0.85)
    tags = [pk]
    if itype == 'takaful':
        tags.append('takaful')
    if via:
        tags.append(via[0])
    else:
        tags.append('direct')
    lang = None
    if chance(0.22):
        lang = pick(['hi', 'pa', 'or']) if country == 'IN' else 'ar'
        tags.append('lang_' + lang)
    wrap = None
    if channel in ('email_plain', 'email_html') and chance(0.2):
        wrap = pick(['fwd', 'reply']) if channel == 'email_plain' else 'fwd'
        tags.append(wrap)
    # amounts
    def amt(lo, hi, step=1):
        v = R.randint(lo // step, hi // step) * step
        if chance(0.5):
            return v * 100
        return v * 100 + R.randint(0, 99)
    if pk in ('health', 'group_health'):
        si = pick([300000, 500000, 1000000, 1500000, 2500000, 5000000, 10000000]) * 100 if cur == 'INR' else pick([150000, 250000, 500000, 1000000]) * 100
        prem = amt(8000, 68000) if cur == 'INR' else amt(2400, 19000)
    elif pk in ('motor', 'two_wheeler'):
        si = (R.randint(4, 140) * 10000 * 100) if cur == 'INR' else R.randint(25, 260) * 1000 * 100
        prem = amt(1400 if pk == 'two_wheeler' else 6200, 3800 if pk == 'two_wheeler' else 42000) if cur == 'INR' else amt(1100, 6800)
    elif pk == 'term':
        si = pick([5000000, 10000000, 15000000, 20000000, 30000000]) * 100 if cur == 'INR' else pick([250000, 500000, 1000000]) * 100
        prem = amt(9000, 52000) if cur == 'INR' else amt(600, 3200)
    elif pk in ('ulip', 'endowment'):
        si = R.randint(5, 60) * 100000 * 100 if cur == 'INR' else R.randint(5, 50) * 10000 * 100
        prem = amt(24000, 300000, 500) if cur == 'INR' else amt(1200, 24000, 50)
    elif pk == 'travel':
        si = pick([5000000, 10000000, 25000000]) * 100 if cur == 'INR' else pick([50000, 100000, 500000]) * 100
        if cur == 'INR' and chance(0.5):
            cur = 'USD'
            si = pick([50000, 100000, 250000]) * 100
            prem = amt(18, 240)
        else:
            prem = amt(450, 9800) if cur == 'INR' else amt(45, 900)
    else:
        si = R.randint(2, 100) * 100000 * 100 if cur == 'INR' else R.randint(5, 300) * 10000 * 100
        prem = amt(650, 18000) if cur == 'INR' else amt(150, 3800)
    e = {'kind': kind, 'insurer': iname, 'insurer_aliases': ialiases}
    if name_pk:
        e['policy_kind'] = pk_wire
        if pk_alt:
            e['policy_kind_alt'] = pk_alt
    short_name = pick([a for a in ialiases]).title().replace('Lic', 'LIC').replace('Hdfc', 'HDFC').replace('Icici', 'ICICI').replace('Sbi', 'SBI').replace('Aig', 'AIG').replace('Aia', 'AIA').replace('Adnic', 'ADNIC').replace('Gig', 'GIG').replace('Pnb', 'PNB').replace('Hsbc', 'HSBC').replace('Ms', 'MS')
    show_pol = chance(0.85)
    if show_pol:
        e['policy_last4'] = l4
    polshow = polno if chance(0.7) else mask(polno)
    pkw = pk_word if name_pk else pick(['policy', 'cover', 'plan', 'insurance'])
    if not name_pk:
        pkw = pick(['policy', 'insurance policy', 'cover'])
    rows, intro, outro = [], [], []
    subj = ''
    sms = ''
    wa = ''
    # sender
    if via and via[0] == 'tpa':
        sender, sender_name = via[2], via[1]
    elif via:
        sender, sender_name = via[2], via[1]
    else:
        sender, sender_name = isender, iname
    on_behalf = f'{short_name}' if not via else f'{iname}'
    ins_ref = iname if chance(0.6) else short_name

    def P(m):
        return money(m, cur)

    # ------------------------------------------------------------ kinds
    if kind == 'renewal_due':
        due = recv_d + timedelta(days=R.randint(5, 55))
        e['renews_on'] = due.isoformat()
        ds = fdate(due)
        show_prem = chance(0.8)
        show_si = chance(0.45)
        breakup = show_prem and chance(0.1) and cur == 'INR'
        subj = pick([
            f'Renewal reminder: your {pkw} {"no. " + polshow if show_pol else ""} expires on {ds}',
            f'Action required: {pkw} due for renewal',
            f"Don't let your {pkw} lapse - renew before {ds}",
            f'Your {ins_ref} {pkw} is expiring in {(due - recv_d).days} days',
            f'Renewal Notice | Policy {polshow if show_pol else ""}',
            f'Premium due reminder - {ins_ref}',
            f'RENEWAL DUE: {pkw.upper()}',
        ])
        if pk in ('term', 'ulip', 'endowment'):
            grace = due + timedelta(days=30 if pk != 'term' or chance(0.5) else 15)
            intro.append(pick([
                f'The renewal premium for your {pkw} with {ins_ref} is due on {ds}. ',
                f'This is a gentle reminder that your premium for {pkw} is due on {ds}.',
                f'Your next premium due date is {ds}. Please pay before the grace period ends on {fdate(grace)} to keep your life cover active.',
            ]))
        else:
            intro.append(pick([
                f'Your {pkw} with {ins_ref} is due for renewal on {ds}.',
                f'Your {pkw} expires on {ds}. Renew now to stay protected and keep your no claim bonus.',
                f'We would like to remind you that the {pkw} issued by {ins_ref} will expire on {ds}.',
                f'Policy expiry date: {ds}. Renew on time to avoid a break in cover and fresh waiting periods.',
            ]))
        rows.append(('Insurer', iname))
        if show_pol:
            rows.append((pick(['Policy No.', 'Policy Number', 'Policy no', 'Certificate No.']), polshow))
        rows.append((pick(['Plan', 'Product', 'Cover']), pk_word if name_pk else pick(['Secure Plus', 'Shield 360', 'Premier'])))
        rows.append((pick(['Due date', 'Expiry Date', 'Renewal due on', 'Policy end date']), ds))
        if show_prem:
            e['premium_minor'] = prem
            e['currency'] = cur
            if breakup:
                base = round(prem / 1.18)
                rows.append(('Premium', money(base, cur)))
                rows.append(('GST @18%', money(prem - base, cur)))
                rows.append(('Total payable', P(prem)))
            else:
                rows.append((pick(['Renewal Premium', 'Premium (incl. taxes)', 'Amount due', 'Total Premium', 'Premium payable']), P(prem)))
        if show_si:
            e['sum_insured_minor'] = si
            rows.append((pick(['Sum Insured', 'Sum Assured', 'Cover amount', 'IDV']) if pk in ('motor', 'two_wheeler') else pick(['Sum Insured', 'Cover amount', 'Sum Assured' if pk in ('term', 'ulip', 'endowment') else 'Sum Insured']),
                         lakh_words(si) if cur == 'INR' and chance(0.5) else money(si, cur)))
        if pk in ('motor', 'two_wheeler') and chance(0.5):
            rows.append(('Vehicle', f'{pick(["MH", "KA", "DL", "TN"]) if country == "IN" else "Dubai"} {digits(2)} {pick(["AB", "C", "K"])} {digits(4)}'))
            rows.append(('NCB', pick(['20%', '25%', '35%', '45%', '50%'])))
        outro.append(pick([f'Renew online at https://www.{ishort}.example/renew or through our app.',
                           'Ignore if already paid.', 'Pay via UPI, net banking or card.',
                           'If auto debit is set up, the premium will be collected automatically.']))
        polsms = polshow if show_pol else ''
        sms = pick([
            f'Dear Customer, your {short_name} {pkw} {polsms} is due for renewal on {fdate(due, pick(["dmy_slash", "d_mon_y_dash", "dmy_slash_yy", "D_MON_Y"]))}.' + (f' Premium {P(prem)}.' if show_prem else '') + f' Renew: {ishort}.example/r/{digits(5)} -{short_name}',
            f'Reminder: Premium' + (f' of {P(prem)}' if show_prem else '') + f' for Pol {polsms} due on {fdate(due, "d_mon_y_dash")}. Ignore if paid. {short_name}',
            f'{short_name}: Your {pkw} expires {fdate(due, "dmy_slash")}. Renew now to retain benefits.' + (f' Amt: {P(prem)}' if show_prem else '') + (f' Pol no {polsms}' if show_pol else ''),
        ])
        if show_si and 'Sum' not in sms:
            pass
    elif kind == 'premium_paid':
        paid = recv_d - timedelta(days=R.randint(0, 3))
        show_paid = chance(0.85)
        if show_paid:
            e['paid_on'] = paid.isoformat()
        e['premium_minor'] = prem
        e['currency'] = cur
        mode = pick(['next_due', 'period', 'none', 'next_due'])
        freq = 'yearly'
        if pk in ('ulip', 'endowment', 'term') and chance(0.4):
            freq = pick(['monthly', 'quarterly', 'half_yearly'])
        nxt = add_months(paid, {'monthly': 1, 'quarterly': 3, 'half_yearly': 6, 'yearly': 12}[freq])
        start = paid + timedelta(days=R.randint(0, 6))
        end = add_years(start, 1) - timedelta(days=1)
        if pk in ('term', 'ulip', 'endowment') and mode == 'period':
            mode = 'next_due'
        if mode == 'next_due':
            e['renews_on'] = nxt.isoformat()
        elif mode == 'period':
            e['start_on'] = start.isoformat()
            e['renews_on'] = end.isoformat()
        breakup = chance(0.1) and cur == 'INR'
        receipt = f'{pick(["RCPT", "R", "PR", "TXN"])}{digits(9)}'
        card4 = last4()
        subj = pick([
            f'Premium receipt for policy {polshow if show_pol else ""}',
            f'Payment successful - {pkw}',
            f'We have received your premium of {P(prem)}',
            f'Thank you for your payment | {ins_ref}',
            f'Premium Paid Acknowledgement',
            f'Your {pkw} renewal is successful',
        ])
        intro.append(pick([
            f'Thank you! We have received your premium payment of {P(prem)}' + (f' on {fdate(paid)}' if show_paid else '') + f' towards your {pkw}.',
            f'Your payment of {P(prem)} for {pkw} has been processed successfully.' + (f' Date of payment: {fdate(paid)}.' if show_paid else ''),
            f'This is to acknowledge receipt of renewal premium for your {pkw} with {ins_ref}.',
        ]))
        rows.append(('Insurer', iname if chance(0.7) else short_name + ' ' + pick(['General Insurance', 'Insurance', 'Life'])))
        if show_pol:
            rows.append((pick(['Policy No', 'Policy Number', 'Contract No.']), polshow))
        rows.append(('Receipt No.', receipt))
        if breakup:
            base = round(prem / 1.18)
            rows.append(('Premium', money(base, cur)))
            rows.append(('GST', money(prem - base, cur)))
            rows.append(('Total amount paid', P(prem)))
        else:
            rows.append((pick(['Amount paid', 'Premium amount', 'Premium received', 'Total premium paid']), P(prem)))
        if show_paid:
            rows.append((pick(['Payment date', 'Date of receipt', 'Paid on', 'Transaction date']), fdate(paid)))
        rows.append(('Payment mode', pick([f'Credit card {mask("4" + digits(11) + card4)}', 'UPI', 'Net banking', f'Auto debit (NACH)' if country == 'IN' else 'Direct debit', f'Debit card ending {card4}'])))
        if freq != 'yearly':
            rows.append(('Premium frequency', {'monthly': 'Monthly', 'quarterly': 'Quarterly', 'half_yearly': 'Half yearly'}[freq]))
        if mode == 'next_due':
            rows.append((pick(['Next premium due date', 'Next due date', 'Next renewal date']), fdate(nxt)))
        elif mode == 'period':
            rows.append((pick(['Policy period', 'Period of insurance', 'Cover period']), f'{fdate(start)} to {fdate(end)}'))
        if chance(0.3):
            e['sum_insured_minor'] = si
            rows.append((pick(['Sum Insured', 'Sum Assured', 'Cover']), money(si, cur)))
        if name_pk:
            rows.append(('Product', pk_word))
        outro.append(pick(['Your premium receipt is attached.', 'You can claim tax benefit under section 80D.' if pk in ('health', 'ci') and country == 'IN' else 'Keep this mail for your records.', 'Download the receipt from the app.']))
        sms = pick([
            f'Premium of {P(prem)} recd for {short_name} Pol {polshow if show_pol else ""}' + (f' on {fdate(paid, pick(["dmy_slash", "dmy_slash_yy", "d_mon_y_dash"]))}' if show_paid else '') + '.' + (f' Next due {fdate(nxt, "dmy_slash")}.' if mode == 'next_due' else '') + ' Thank you.',
            f'Dear Customer, we have received {P(prem)} towards your {pkw}' + (f' no {polshow}' if show_pol else '') + (f' on {fdate(paid, "d_mon_y")}' if show_paid else '') + f'. Receipt {receipt}. -{short_name}' + (f' Next due: {fdate(nxt, "d_mon_y_dash")}' if mode == 'next_due' else ''),
        ])
        if mode == 'period':
            sms += f' Cover {fdate(start, "dmy_slash")} - {fdate(end, "dmy_slash")}.'
    elif kind == 'policy_issued':
        start = recv_d + timedelta(days=R.randint(-3, 14))
        show_start = chance(0.9)
        if pk in ('term',):
            nxt = add_years(start, 1)
            show_end = chance(0.7)
            endlabel = pick(['Next premium due', 'Next due date'])
            endval = nxt
        elif pk == 'travel':
            endval = start + timedelta(days=R.randint(6, 89))
            show_end = chance(0.9)
            endlabel = pick(['Trip end date', 'Policy end date', 'Valid till', 'To'])
        else:
            endval = add_years(start, 1) - timedelta(days=1)
            show_end = chance(0.8)
            endlabel = pick(['Policy end date', 'Expiry date', 'Valid till', 'Period to'])
        if show_start:
            e['start_on'] = start.isoformat()
        if show_end:
            e['renews_on'] = endval.isoformat()
        show_prem = chance(0.7)
        show_si = chance(0.6)
        if show_prem:
            e['premium_minor'] = prem
            e['currency'] = cur
        if show_si:
            e['sum_insured_minor'] = si
        if pk == 'group_health':
            show_prem = False
            e.pop('premium_minor', None)
            e.pop('currency', None)
        subj = pick([
            f'Welcome to {ins_ref}! Your {pkw} is issued',
            f'Policy issued: {polshow if show_pol else pkw}',
            f'Your {pkw} documents',
            f'Congratulations! Your {pkw} is now active',
            f'Policy Schedule - {polshow if show_pol else ins_ref}',
            f'e-Policy for your {pkw}',
        ])
        intro.append(pick([
            f'Congratulations! Your {pkw} with {ins_ref} has been issued successfully.',
            f'Welcome to the {ins_ref} family. We are pleased to issue your {pkw}.',
            f'Your {pkw} is now active. Please find the policy schedule below.',
            f'Thank you for choosing {ins_ref}. Your policy has been generated and is attached.',
        ]))
        if pk == 'group_health':
            intro.append(f'You have been enrolled under your employer\'s {pkw} for the period below.')
        rows.append(('Insurer', iname))
        rows.append(('Insured', person()))
        if show_pol:
            rows.append((pick(['Policy No.', 'Policy Number', 'Certificate No', 'Member ID / Policy']), polshow))
        if name_pk:
            rows.append(('Product', pk_word))
        if show_start and show_end and chance(0.5) and pk != 'term':
            rows.append((pick(['Period of insurance', 'Policy period', 'Cover period']), f'{fdate(start)} {pick(["to", "-", "till", "–"])} {fdate(endval)}'))
        else:
            if show_start:
                rows.append((pick(['Start date', 'Policy start date', 'Risk commencement date', 'Effective from', 'From']), fdate(start)))
            if show_end:
                rows.append((endlabel, fdate(endval)))
        if pk == 'term':
            rows.append(('Policy term', f'{R.randint(20, 40)} years'))
        if show_si:
            rows.append((pick(['Sum Insured', 'Sum Assured', 'Cover amount', 'Insured Declared Value (IDV)' if pk in ('motor', 'two_wheeler') else 'Sum Insured']),
                         lakh_words(si) if cur == 'INR' and chance(0.4) else money(si, cur)))
        if show_prem:
            rows.append((pick(['Premium paid', 'Total premium', 'Premium (incl. GST)' if cur == 'INR' else 'Premium (incl. VAT)', 'Contribution' if itype == 'takaful' else 'Premium']), P(prem)))
        if pk == 'pet':
            rows.append(('Pet', f'{pick(["Bruno", "Coco", "Simba", "Luna"])} ({pick(["Labrador", "Beagle", "Persian cat", "Shih Tzu"])})'))
        if pk == 'travel':
            rows.append(('Destination', pick(['Schengen', 'USA', 'Worldwide excl. USA/Canada', 'Thailand', 'United Kingdom'])))
        if pk == 'marine':
            rows.append(('Voyage', pick(['Jebel Ali to Mundra', 'Nhava Sheva to Jebel Ali', 'Chennai to Colombo'])))
        outro.append(pick(['Your policy document is attached.', 'Please check all details and let us know within 15 days if anything needs correction (free look period).', 'Download the app to access your e-card.']))
        sms = pick([
            f'Your {short_name} {pkw}' + (f' {polshow}' if show_pol else '') + ' is issued.' + (f' Valid {fdate(start, "dmy_slash")} to {fdate(endval, "dmy_slash")}.' if show_start and show_end and pk != 'term' else '') + (f' Premium {P(prem)}.' if show_prem else '') + ' Policy copy sent to your email.',
            f'Welcome to {short_name}! Policy' + (f' no. {polshow}' if show_pol else '') + ' generated' + (f', start {fdate(start, "d_mon_y_dash")}' if show_start else '') + (f', {endlabel.lower()} {fdate(endval, "d_mon_y_dash")}' if show_end else '') + '.' + (f' SI {money(si, cur)}.' if show_si else ''),
        ])
        if pk == 'term' and show_start and show_end and 'start' not in sms:
            sms = sms.replace('is issued.', f'is issued. Start {fdate(start, "dmy_slash")}, next due {fdate(endval, "dmy_slash")}.')
        if show_start and not show_end:
            pass
    elif kind == 'claim_update':
        status = pick(['submitted', 'info_requested', 'approved', 'paid', 'paid', 'rejected'])
        e['claim_status'] = status
        claim_no = f'{pick(["CLM", "CL", "RR-HS", "C", "MOT-"])}{digits(R.randint(7, 11))}'
        claimed = (R.randint(4000, 480000) * 100 + (R.randint(0, 99) if chance(0.3) else 0)) if cur == 'INR' else (R.randint(300, 45000) * 100)
        if cur == 'USD':
            claimed = R.randint(150, 9000) * 100
        approved = claimed - (R.randint(0, claimed // 400) * 100 if chance(0.6) else 0)
        show_amt = chance(0.8)
        patient = person()
        hosp = pick(['Apollo Hospitals', 'Fortis Memorial', 'Manipal Hospital', 'Aster DM', 'Medcare Hospital', 'NMC Royal', 'Kokilaben Hospital', 'Rainbow Children\'s Hospital', 'Max Super Speciality', 'Prime Hospital'])
        if pk in ('motor', 'two_wheeler'):
            what = pick(['vehicle damage', 'own damage', 'accident repair'])
            where = pick(['Al Tayer Motors', 'Maruti Arena Workshop', 'AGMC Service Centre', 'Tata Motors Authorised Workshop'])
        elif pk == 'travel':
            what, where = pick(['baggage delay', 'trip cancellation', 'medical emergency abroad']), pick(['Bangkok', 'Paris', 'Toronto'])
        elif pk == 'home':
            what, where = pick(['water leakage damage', 'burglary', 'fire damage to contents']), 'insured premises'
        elif pk == 'pet':
            what, where = 'vet treatment', pick(['Paws Vet Clinic', 'City Animal Hospital'])
        elif pk == 'marine':
            what, where = 'cargo damage in transit', 'Jebel Ali'
        else:
            what, where = pick(['hospitalisation', 'cashless hospitalisation', 'reimbursement', 'day care procedure']), hosp
        s_words = {
            'submitted': [f'Your claim no. {claim_no} for {what} has been registered successfully.',
                          f'We have received your claim intimation ({claim_no}) for {what} at {where}.',
                          f'Claim {claim_no} lodged on your {pkw}. Our team will review the documents.'],
            'info_requested': [f'We need a few more documents to process your claim {claim_no}.',
                               f'A query has been raised on claim {claim_no}. Additional documents are required: discharge summary, final bill, cancelled cheque.',
                               f'Claim {claim_no} is on hold - documents pending. Please upload the original invoices within 15 days.'],
            'approved': [f'Your claim {claim_no} has been approved.',
                         f'Cashless authorisation for claim {claim_no} at {where} has been approved.',
                         f'Good news! Claim {claim_no} for {what} is approved and will be paid shortly.'],
            'paid': [f'Your claim {claim_no} has been settled and the amount has been credited to your bank account.',
                     f'We have paid your claim {claim_no} by NEFT. UTR {pick(["N", "SBIN", "HDFC"])}{digits(12)}.',
                     f'Claim settled: {claim_no}. Payment transferred to your account ending {last4()}.'],
            'rejected': [f'We regret to inform you that your claim {claim_no} has been repudiated.',
                         f'Your claim {claim_no} is not admissible under the policy terms and has been declined.',
                         f'Claim {claim_no} rejected: the treatment falls under the waiting period exclusion.'],
        }
        amt_val = {'submitted': claimed, 'info_requested': claimed, 'rejected': claimed, 'approved': approved, 'paid': approved}[status]
        cl_label = {'submitted': 'Claimed amount', 'info_requested': 'Claim amount', 'rejected': 'Amount claimed', 'approved': 'Approved amount', 'paid': 'Amount paid'}[status]
        if show_amt:
            e['claim_amount_minor'] = amt_val
            e['currency'] = cur
        subj = pick([
            f'Claim {claim_no} - status update',
            f'Update on your claim {claim_no}',
            {'submitted': 'Claim registered', 'info_requested': 'Action needed: documents pending for your claim', 'approved': 'Claim approved', 'paid': 'Claim settlement advice', 'rejected': 'Claim decision'}[status] + f' | {claim_no}',
            f'{ins_ref}: claim intimation {claim_no}' if status == 'submitted' else f'{ins_ref} claim {claim_no}',
        ])
        intro.append(pick(s_words[status]))
        rows.append(('Claim No.', claim_no))
        rows.append(('Insurer', iname))
        if show_pol:
            rows.append((pick(['Policy No.', 'Policy Number']), polshow))
        if name_pk:
            rows.append(('Policy type', pk_word))
        rows.append(('Patient / Insured' if pk in ('health', 'group_health', 'ci', 'pa') else 'Insured', patient))
        if show_amt:
            if status in ('approved', 'paid') and approved != claimed and chance(0.6):
                rows.append(('Amount claimed', P(claimed)))
                rows.append(('Deductions', P(claimed - approved)))
            rows.append((cl_label, P(amt_val)))
        rows.append(('Status', {'submitted': pick(['Registered', 'Intimated', 'Under review']), 'info_requested': pick(['Query raised', 'Documents awaited', 'Pending for documents']), 'approved': pick(['Approved', 'Authorised']), 'paid': pick(['Settled', 'Paid']), 'rejected': pick(['Repudiated', 'Rejected', 'Denied'])}[status]))
        if via and via[0] == 'tpa':
            outro.append(f'{via[1]} is the third party administrator processing this claim on behalf of {iname}.')
        sms = pick([
            f'Claim {claim_no}' + (f' under Pol {polshow}' if show_pol else '') + ': ' + {'submitted': 'registered', 'info_requested': 'documents pending, pls upload', 'approved': 'approved', 'paid': 'settled', 'rejected': 'repudiated'}[status] + (f' for {P(amt_val)}' if show_amt else '') + f'. {short_name}',
            f'{short_name}: Your claim {claim_no} is ' + {'submitted': 'received and under process', 'info_requested': 'awaiting additional documents', 'approved': 'approved', 'paid': 'paid', 'rejected': 'rejected'}[status] + '.' + (f' Amt {P(amt_val)}.' if show_amt else '') + (' Policy no ' + polshow if show_pol else ''),
        ])
    elif kind == 'policy_ended':
        reason = pick(['lapsed', 'lapsed', 'cancelled', 'cancelled', 'surrendered', 'expired', 'matured'])
        if reason == 'surrendered' and pk not in ('ulip', 'endowment'):
            reason = 'cancelled'
        if reason == 'matured' and pk not in ('ulip', 'endowment'):
            reason = 'expired'
        if reason == 'lapsed' and pk not in ('term', 'ulip', 'endowment', 'health'):
            reason = pick(['cancelled', 'expired'])
        if reason in ('lapsed', 'cancelled', 'surrendered'):
            e['end_reason'] = reason
        endd = recv_d - timedelta(days=R.randint(0, 40))
        refund = None
        if reason == 'cancelled' and chance(0.6):
            refund = R.randint(300, max(301, prem // 100)) * 100
        if reason in ('surrendered', 'matured'):
            refund = R.randint(5, 80) * 10000 * 100 + R.randint(0, 99999) * 100 if cur == 'INR' else R.randint(5, 90) * 1000 * 100
        show_prem = reason == 'lapsed' and chance(0.6)
        if show_prem:
            e['premium_minor'] = prem
            e['currency'] = cur
        if refund:
            e['currency'] = cur
        subj = {
            'lapsed': pick([f'Your {pkw} has lapsed', 'Policy lapse intimation', f'Important: policy {polshow if show_pol else ""} lapsed due to non payment']),
            'cancelled': pick([f'Cancellation of your {pkw}', f'Policy cancelled - {polshow if show_pol else ins_ref}', 'Confirmation of policy cancellation']),
            'surrendered': pick(['Surrender request processed', f'Surrender value payout for {pkw}', 'Policy surrender confirmation']),
            'expired': pick([f'Your {pkw} has expired', 'Policy expired - you are no longer covered', 'Cover ended']),
            'matured': pick([f'Maturity claim settled for your {pkw}', 'Your policy has matured', 'Maturity payout intimation']),
        }[reason]
        intro.append({
            'lapsed': pick([f'Your {pkw} has lapsed as the premium due on {fdate(endd)} was not received within the grace period.',
                            f'We regret to inform you that your policy stands lapsed w.e.f. {fdate(endd)} due to non payment of premium.',
                            f'As the renewal premium was not paid, the {pkw} has lapsed. You may revive it within 2 years by paying the arrears.']),
            'cancelled': pick([f'As requested, your {pkw} has been cancelled with effect from {fdate(endd)}.',
                               f'Your request for cancellation under the free look period has been processed. The policy is cancelled.',
                               f'Following the sale of your vehicle, the {pkw} stands cancelled from {fdate(endd)}.' if pk in ('motor', 'two_wheeler') else f'The {pkw} was cancelled on {fdate(endd)} as per your request.']),
            'surrendered': pick([f'Your {pkw} has been surrendered on {fdate(endd)} as per your request.',
                                 f'We have processed the surrender of your {pkw}. The surrender value will be credited to your registered bank account.']),
            'expired': pick([f'Your {pkw} expired on {fdate(endd)} and was not renewed. You are no longer covered.',
                             f'The cover under your {pkw} ended on {fdate(endd)}.']),
            'matured': pick([f'Your {pkw} has matured on {fdate(endd)}. The maturity amount has been paid.',
                             f'Congratulations, your {pkw} completed its term on {fdate(endd)}.']),
        }[reason])
        rows.append(('Insurer', iname))
        if show_pol:
            rows.append((pick(['Policy No.', 'Policy Number', 'Contract no']), polshow))
        if name_pk:
            rows.append(('Plan', pk_word))
        rows.append(('Status', {'lapsed': 'Lapsed', 'cancelled': 'Cancelled', 'surrendered': 'Surrendered', 'expired': 'Expired', 'matured': 'Matured'}[reason]))
        if show_prem:
            rows.append(('Premium due', P(prem)))
        if refund:
            rows.append(({'cancelled': 'Refund amount', 'surrendered': 'Surrender value', 'matured': 'Maturity amount paid'}[reason], P(refund)))
        outro.append(pick(['For revival, please contact your nearest branch.' if reason == 'lapsed' else 'Thank you for being with us.',
                           'Call us for any assistance.', 'You can buy a new policy any time on our website.']))
        sms = pick([
            f'{short_name}: Your {pkw}' + (f' {polshow}' if show_pol else '') + {'lapsed': ' has lapsed due to non-payment of premium', 'cancelled': ' is cancelled as per your request', 'surrendered': ' is surrendered', 'expired': ' has expired', 'matured': ' has matured'}[reason] + '.' + (f' Premium due {P(prem)}.' if show_prem else '') + (f' {P(refund)} will be credited to your bank a/c.' if refund else ''),
            f'Dear Customer, policy' + (f' no {polshow}' if show_pol else '') + {'lapsed': ' stands LAPSED', 'cancelled': ' CANCELLED', 'surrendered': ' SURRENDERED', 'expired': ' EXPIRED', 'matured': ' MATURED'}[reason] + f' w.e.f. {fdate(endd, "dmy_slash")}.' + (f' Amt {P(refund)}.' if refund else '') + (f' Premium {P(prem)}.' if show_prem else '') + f' -{short_name}',
        ])
    # insurer must be named when an intermediary sends
    if via:
        intro.append(pick([f'Insurer: {iname}.', f'This policy is underwritten by {iname}.',
                           f'(Policy issued by {iname})', f'Insurance company: {iname}']))
        if via[0] == 'bank':
            intro.append(f'{via[1]} acts as a corporate agent and does not underwrite the risk.')
    if itype == 'takaful' and chance(0.6):
        intro.append('This plan is Shariah compliant and operates on the Takaful model.')
    # ------------------------------------------------------------ channel
    sender_out = sender
    if channel == 'sms':
        body = sms
        if via:
            body += f' Insurer: {iname}.' if iname.lower() not in body.lower() else ''
        elif not any(a in body.lower() for a in ialiases):
            body += f' -{short_name}'
        if lang:
            body = lang_line(lang) + ' ' + body
        if name_pk and not any(w.lower() in body.lower() for w in [pk_word]):
            body = body.replace('policy', pk_word, 1) if 'policy' in body else body + f' ({pk_word})'
        sender_out = sms_from(ishort if not via else via[1].replace(' ', ''))
        subject = ''
    elif channel == 'whatsapp':
        lines = [f'*{sender_name}*', '']
        lines += [pick(['Hi', 'Hello', 'Namaste', 'Dear Customer']) + ' 👋', '']
        lines += intro
        lines.append('')
        for k, v in rows:
            lines.append(pick([f'*{k}:* {v}', f'▪️ {k}: {v}', f'{k} - *{v}*']))
        lines += ['', pick(['Reply *HELP* for assistance.', 'Type *MENU* to see more options.', 'To stop receiving messages reply STOP.'])]
        if lang:
            lines.insert(3, lang_line(lang))
        body = '\n'.join(lines)
        sender_out = f'{sender_name} via WhatsApp <whatsapp-noreply@{(via[1] if via else ishort).replace(" ", "").lower()}.example>'
        subject = pick([f'WhatsApp message from {sender_name}', f'New message from {sender_name}', ''])
    elif channel == 'app_digest':
        app = (via[1] if via and via[0] == 'broker' else pick(['Ditto', 'Policybazaar', 'InsuranceDekho'] if country == 'IN' else ['Policybazaar.ae', 'InsuranceMarket.ae']))
        item = f'{app}: ' + sms
        if not any(a in item.lower() for a in ialiases):
            item += f' Insurer: {iname}.'
        if name_pk and pk_word.lower() not in item.lower():
            item += f' ({pk_word})'
        if lang:
            item = lang_line(lang) + ' ' + item
        body = digest(app, item, recv_iso)
        sender_out = f'{app} <digest@{app.replace(" ", "").replace(".", "").lower()}.example>'
        subject = pick([f'Your {app} updates', f'{app} daily digest', 'You have new notifications'])
        tags.append('digest')
    else:
        subject = subj
        title = {'renewal_due': 'Renewal Notice', 'premium_paid': 'Premium Receipt', 'policy_issued': 'Policy Schedule', 'claim_update': 'Claim Status', 'policy_ended': 'Policy Status Intimation'}[kind]
        if name_pk and not any(pk_word.lower() in (x[1].lower()) for x in rows) and pk_word.lower() not in ' '.join(intro).lower():
            intro.append(f'Cover: {pk_word}.')
        orig_from = sender
        body = render_email(channel, intro, rows, outro, sender_name, lang=lang,
                            title=title, wrap=wrap, orig_from=orig_from,
                            subject=subj, when=when_str(recv_iso))
        if wrap:
            sender_out = f'{person()} <{pick(FIRST).lower()}.{pick(["k", "m", "s"])}@mailbox.example>'
            subject = ('Fwd: ' if wrap == 'fwd' else 'Re: ') + subj
    tags.append(channel)
    case = {
        'id': f'ins18_{idx:03d}', 'from': sender_out, 'subject': subject,
        'body': body, 'received_at': recv_iso, 'source': channel,
        'channel': channel, 'tags': tags, 'expect': e,
    }
    frags = {'insurer': f'Insurer: {iname}.', 'policy_kind': f'({pk_word})',
             'policy_last4': f'Policy no. {polshow}.', 'kind': None}
    for k, lab in (('renews_on', {'renewal_due': 'Due date', 'premium_paid': 'Next due', 'policy_issued': 'Valid till'}.get(kind)),
                   ('start_on', 'Start date'), ('paid_on', 'Paid on')):
        if k in e and lab:
            frags[k] = f'{lab} {fdate(date.fromisoformat(e[k]), pick(["dmy_slash", "d_mon_y", "d_mon_y_dash"]))}.'
    for k, lab in (('premium_minor', 'Premium'), ('sum_insured_minor', 'Sum insured'),
                   ('claim_amount_minor', 'Amount')):
        if k in e:
            frags[k] = f'{lab} {money(e[k], cur)}.'
    frags['currency'] = frags.get('premium_minor') or frags.get('claim_amount_minor')
    if kind == 'policy_ended' and refund:
        frags['currency'] = f'Amount {money(refund, cur)}.'
    complete(case, chk.ins_field_ok, frags)
    return case


# ================================================================ DEPOSITS
# name, aliases, sender, country, type
BANKS_IN = [
    ('State Bank of India', ['state bank of india', 'sbi'], 'SBI <donotreply.sbiinb@sbi.co.in>', 'SBIINB', 'psu'),
    ('HDFC Bank', ['hdfc bank'], 'HDFC Bank <alerts@hdfcbank.net>', 'HDFCBK', 'private'),
    ('ICICI Bank', ['icici bank'], 'ICICI Bank <customercare@icicibank.com>', 'ICICIB', 'private'),
    ('Axis Bank', ['axis bank'], 'Axis Bank <alerts@axisbank.com>', 'AXISBK', 'private'),
    ('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'Kotak Bank <bankalerts@kotak.com>', 'KOTAKB', 'private'),
    ('Bank of Baroda', ['bank of baroda'], 'Bank of Baroda <alerts@bankofbaroda.com>', 'BOBTXN', 'psu'),
    ('Punjab National Bank', ['punjab national bank', 'pnb'], 'PNB <pnbalerts@pnb.co.in>', 'PNBSMS', 'psu'),
    ('Canara Bank', ['canara bank'], 'Canara Bank <canarabank@canarabank.com>', 'CANBNK', 'psu'),
    ('Union Bank of India', ['union bank of india', 'union bank'], 'Union Bank <customercare@unionbankofindia.bank>', 'UBOI', 'psu'),
    ('IndusInd Bank', ['indusind bank', 'indusind'], 'IndusInd Bank <transactionalert@indusind.com>', 'INDUSB', 'private'),
    ('IDFC FIRST Bank', ['idfc first bank', 'idfc first'], 'IDFC FIRST Bank <noreply@idfcfirstbank.com>', 'IDFCFB', 'private'),
    ('Federal Bank', ['federal bank'], 'Federal Bank <alerts@federalbank.co.in>', 'FEDBNK', 'private'),
    ('South Indian Bank', ['south indian bank'], 'South Indian Bank <alerts@sib.co.in>', 'SIBSMS', 'private'),
    ('Yes Bank', ['yes bank'], 'YES BANK <alerts@yesbank.in>', 'YESBNK', 'private'),
    ('RBL Bank', ['rbl bank'], 'RBL Bank <customercare@rblbank.com>', 'RBLBNK', 'private'),
    ('Indian Overseas Bank', ['indian overseas bank'], 'IOB <iobalerts@iob.in>', 'IOBCHN', 'psu'),
    ('The Saraswat Co-operative Bank', ['saraswat'], 'Saraswat Bank <alerts@saraswatbank.com>', 'SARSWT', 'coop'),
    ('AU Small Finance Bank', ['au small finance bank', 'au bank'], 'AU Small Finance Bank <customercare@aubank.in>', 'AUBANK', 'sfb'),
    ('Equitas Small Finance Bank', ['equitas'], 'Equitas SFB <alerts@equitasbank.com>', 'EQUTAS', 'sfb'),
    ('Ujjivan Small Finance Bank', ['ujjivan'], 'Ujjivan SFB <customercare@ujjivan.com>', 'UJJIVN', 'sfb'),
    ('Suryoday Small Finance Bank', ['suryoday'], 'Suryoday SFB <care@suryodaybank.com>', 'SURYDY', 'sfb'),
    ('Unity Small Finance Bank', ['unity small finance bank', 'unity bank'], 'Unity Bank <care@theunitybank.com>', 'UNITYB', 'sfb'),
    ('Utkarsh Small Finance Bank', ['utkarsh'], 'Utkarsh SFB <customercare@utkarsh.bank>', 'UTKSFB', 'sfb'),
    ('Shivalik Small Finance Bank', ['shivalik'], 'Shivalik SFB <care@shivalikbank.com>', 'SHIVLK', 'sfb'),
    ('Jana Small Finance Bank', ['jana small finance bank', 'jana bank'], 'Jana SFB <customercare@janabank.com>', 'JANABK', 'sfb'),
    ('ESAF Small Finance Bank', ['esaf'], 'ESAF SFB <customercare@esafbank.com>', 'ESAFBK', 'sfb'),
    ('Bajaj Finance Ltd', ['bajaj finance'], 'Bajaj Finance <fd@bajajfinserv.in>', 'BAJFIN', 'nbfc'),
    ('Shriram Finance', ['shriram finance', 'shriram'], 'Shriram Finance <deposits@shriramfinance.in>', 'SHRIRM', 'nbfc'),
    ('Mahindra Finance', ['mahindra finance'], 'Mahindra Finance <fdcare@mahindrafinance.com>', 'MAHFIN', 'nbfc'),
    ('PNB Housing Finance', ['pnb housing finance', 'pnb housing'], 'PNB Housing <deposits@pnbhousing.com>', 'PNBHFL', 'nbfc'),
    ('LIC Housing Finance', ['lic housing finance', 'lic hfl'], 'LIC HFL <deposits@lichousing.com>', 'LICHFL', 'nbfc'),
    ('Sundaram Finance', ['sundaram finance'], 'Sundaram Finance <deposits@sundaramfinance.in>', 'SUNDFN', 'nbfc'),
    ('ICICI Home Finance', ['icici home finance'], 'ICICI Home Finance <deposits@icicihfc.com>', 'ICIHFC', 'nbfc'),
    ('India Post', ['india post', 'post office', 'department of posts'], 'India Post <noreply@indiapost.gov.in>', 'INDPST', 'post'),
]
BANKS_AE = [
    ('Emirates NBD', ['emirates nbd'], 'Emirates NBD <noreply@emiratesnbd.com>', 'EmiratesNBD', 'conv'),
    ('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'FAB <alerts@bankfab.com>', 'FAB', 'conv'),
    ('Abu Dhabi Commercial Bank', ['abu dhabi commercial bank', 'adcb'], 'ADCB <customerservice@adcb.com>', 'ADCB', 'conv'),
    ('Mashreq', ['mashreq'], 'Mashreq <noreply@mashreq.com>', 'Mashreq', 'conv'),
    ('RAKBANK', ['rakbank'], 'RAKBANK <alerts@rakbank.ae>', 'RAKBANK', 'conv'),
    ('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'CBD <alerts@cbd.ae>', 'CBD', 'conv'),
    ('National Bank of Fujairah', ['national bank of fujairah', 'nbf'], 'NBF <alerts@nbf.ae>', 'NBF', 'conv'),
    ('HSBC Bank Middle East', ['hsbc'], 'HSBC UAE <alerts@hsbc.ae>', 'HSBC', 'conv'),
    ('Wio Bank', ['wio'], 'Wio <hello@wio.io>', 'Wio', 'conv'),
    ('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'Dubai Islamic Bank <alerts@dib.ae>', 'DIB', 'islamic'),
    ('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'ADIB <alerts@adib.ae>', 'ADIB', 'islamic'),
    ('Emirates Islamic', ['emirates islamic'], 'Emirates Islamic <noreply@emiratesislamic.ae>', 'EIB', 'islamic'),
    ('Sharjah Islamic Bank', ['sharjah islamic bank', 'sib'], 'Sharjah Islamic Bank <alerts@sib.ae>', 'SIB', 'islamic'),
    ('Ajman Bank', ['ajman bank'], 'Ajman Bank <alerts@ajmanbank.ae>', 'AjmanBank', 'islamic'),
]
FINTECHS = [('Stable Money', 'Stable Money <fd@stablemoney.in>'),
            ('Jupiter', 'Jupiter <hello@jupiter.money>'),
            ('Fi Money', 'Fi <care@fi.money>'),
            ('Groww', 'Groww <noreply@groww.in>'),
            ('Upswing', 'Upswing <support@upswing.example>'),
            ('Paytm Money', 'Paytm Money <fd@paytmmoney.com>')]

DEP_CHANNELS = ['email_plain'] * 5 + ['email_html'] * 5 + ['sms'] * 4 + \
    ['whatsapp'] * 2 + ['app_digest'] * 2 + ['pdf_text'] * 2


def tenure_text(start, end):
    days = (end - start).days
    m = (end.year - start.year) * 12 + end.month - start.month
    if add_months(start, m) == end:
        if m % 12 == 0:
            y = m // 12
            return f'{y} year{"s" if y > 1 else ""}'
        if m > 12 and chance(0.5):
            return f'{m // 12} Year(s) {m % 12} Month(s)'
        return f'{m} months'
    return f'{days} days'


def dep_case(idx, kind, notice=False):
    country = 'IN' if chance(0.68) else 'AE'
    fintech = None
    if country == 'IN':
        bank = pick(BANKS_IN)
        if bank[4] == 'sfb' and chance(0.45):
            fintech = pick(FINTECHS)
    else:
        bank = pick(BANKS_AE)
    bname, baliases, bsender, bsms, btype = bank
    channel = pick(DEP_CHANNELS)
    if btype == 'post' and channel in ('whatsapp', 'app_digest'):
        channel = 'sms'
    cur = 'INR' if country == 'IN' else 'AED'
    tags = [kind, btype]
    if country == 'IN' and btype in ('private', 'psu') and chance(0.12):
        if chance(0.5):
            tags.append('nre')
        else:
            cur = 'USD'
            tags.append('fcnr')
    if country == 'AE' and chance(0.2):
        cur = 'USD'
        tags.append('usd')
    if fintech:
        tags.append('fintech')
    if notice:
        tags.append('notice')
    lang = None
    if chance(0.18):
        lang = pick(['hi', 'pa', 'or']) if country == 'IN' else 'ar'
        tags.append('lang_' + lang)
    wrap = None
    if channel in ('email_plain', 'email_html') and chance(0.18):
        wrap = 'fwd' if channel == 'email_html' else pick(['fwd', 'reply'])
        tags.append(wrap)
    recv_d, recv_iso = received()
    if cur == 'INR':
        principal = R.randint(25, 5000) * 1000 * 100
        if chance(0.2):
            principal += R.randint(1, 999) * 100
        rate = R.randint(600, 910) if btype in ('sfb', 'nbfc') else R.randint(600, 785)
        if btype == 'post':
            rate = pick([690, 700, 710, 750])
    elif cur == 'AED':
        principal = R.randint(10, 1000) * 1000 * 100
        rate = R.randint(300, 525)
    else:
        principal = R.randint(5, 200) * 1000 * 100
        rate = R.randint(380, 520)
    rate = rate - rate % 5
    tenor = pick(['days', 'months', 'years'])
    l4 = last4()
    acct = digits(R.randint(8, 12)) + l4
    sav4 = last4()
    islamic = btype == 'islamic'
    prod = pick(['Wakala Deposit', 'Mudaraba Term Investment', 'Term Investment Deposit (Wakala)', 'Murabaha Deposit']) if islamic else \
        pick(['Fixed Deposit', 'Term Deposit', 'FD', 'Fixed Deposit', 'Time Deposit', 'Call Deposit'][:5]) if country == 'AE' else \
        pick(['Fixed Deposit', 'FD', 'Term Deposit', 'Fixed Deposit Receipt', 'Tax Saver FD']) if btype not in ('nbfc', 'post') else \
        ('Corporate Fixed Deposit' if btype == 'nbfc' else pick(['Time Deposit', 'Post Office Time Deposit (POTD)', 'National Savings Time Deposit']))
    if 'nre' in tags:
        prod = 'NRE ' + pick(['Fixed Deposit', 'Term Deposit'])
    if 'fcnr' in tags:
        prod = 'FCNR(B) Deposit'
    rate_word = 'expected profit rate' if islamic else pick(['interest rate', 'rate of interest', 'ROI', 'interest'])

    def make_dates(start):
        if btype == 'post':
            end = add_years(start, pick([1, 2, 3, 5]))
        elif tenor == 'days':
            end = start + timedelta(days=pick([91, 180, 222, 333, 365, 400, 444, 555, 700]))
        elif tenor == 'months':
            end = add_months(start, pick([3, 6, 12, 13, 15, 18, 24, 27, 36]))
        else:
            end = add_years(start, pick([1, 2, 3, 5]))
        return end

    def mat_amount(p, start, end):
        t = (end - start).days / 365.0
        if islamic or country == 'AE':
            return int(round(p * (1 + rate / 10000 * t)))
        return int(round(p * (1 + rate / 40000) ** (4 * t)))

    e = {'kind': 'renewed' if notice else kind, 'bank': bname, 'bank_aliases': baliases,
         'country': country, 'currency': cur}
    if kind == 'closed' and chance(0.3):
        pass
    rows, intro, outro = [], [], []
    acct_show = acct if chance(0.35) else mask(acct)
    show_last4 = chance(0.9)
    if show_last4:
        e['last4'] = l4
    P = lambda m: money(m, cur)  # noqa: E731
    rate_s = pct(rate)
    ref_name = pick(baliases).upper() if len(pick(baliases)) <= 4 else bname
    if notice:
        mat = recv_d + timedelta(days=R.randint(3, 20))
        start = mat - (make_dates(recv_d) - recv_d)
        e['matures_on'] = mat.isoformat()
        show_p = chance(0.8)
        if show_p:
            e['principal_minor'] = principal
        show_rate = chance(0.4)
        if show_rate:
            e['rate_bps'] = rate
        show_ma = chance(0.4)
        ma = mat_amount(principal, start, mat)
        if show_ma:
            e['maturity_amount_minor'] = ma
        subj = pick([f'Your {prod} is maturing on {fdate(mat)}', f'Advance intimation: {prod} maturity / auto renewal',
                     f'Maturity reminder for deposit {acct_show if show_last4 else ""}', f'{prod} renewal notice'])
        intro.append(pick([
            f'Your {prod}' + (f' no. {acct_show}' if show_last4 else '') + f' will mature on {fdate(mat)}. As per your instructions, it will be auto renewed for the same tenure at the rate applicable on the date of renewal.',
            f'This is an advance intimation that your {prod} is due for maturity on {fdate(mat)}. If you do not give any instruction, the principal will be renewed automatically.',
            f'Your deposit matures soon ({fdate(mat)}). You can change the renewal instruction in net banking before the maturity date.',
        ]))
        if show_last4:
            rows.append((pick(['Deposit No.', 'FD Account', 'Deposit account number', 'Contract No']), acct_show))
        if show_p:
            rows.append((pick(['Principal amount', 'Deposit amount', 'Amount']), P(principal)))
        if show_rate:
            rows.append((pick(['Current rate', 'Rate of interest', rate_word.capitalize()]), rate_s))
        rows.append((pick(['Maturity date', 'Due date', 'Matures on']), fdate(mat)))
        if show_ma:
            rows.append(('Maturity value', P(ma)))
        rows.append(('Maturity instruction', pick(['Auto renew principal, credit interest', 'Auto renew principal + interest', 'Renew for same tenure'])))
        sms = pick([
            f'Your {prod} A/c {acct_show if show_last4 else ""}' + (f' of {P(principal)}' if show_p else '') + f' matures on {fdate(mat, pick(["dmy_slash", "d_mon_y_dash", "dmy_dash"]))} and will be auto-renewed.' + (f' ROI {rate_s}.' if show_rate else '') + (f' Maturity amt {P(ma)}.' if show_ma else '') + f' -{ref_name}',
            f'Dear Customer, deposit {acct_show if show_last4 else ""} due for maturity on {fdate(mat, "d_mon_y")}.' + (f' Amount {P(principal)}.' if show_p else '') + ' To change renewal instruction visit net banking.' + (f' Rate {rate_s}.' if show_rate else '') + (f' Maturity value {P(ma)}.' if show_ma else '') + f' {ref_name}',
        ])
    elif kind == 'opened':
        start = recv_d - timedelta(days=R.randint(0, 2))
        mat = make_dates(start)
        ma = mat_amount(principal, start, mat)
        show = {k: chance(p) for k, p in [('p', 0.95), ('rate', 0.9), ('start', 0.8), ('mat', 0.9), ('ma', 0.65)]}
        if show['p']:
            e['principal_minor'] = principal
        if show['rate']:
            e['rate_bps'] = rate
        if show['start']:
            e['start_on'] = start.isoformat()
        if show['mat']:
            e['matures_on'] = mat.isoformat()
        if show['ma']:
            e['maturity_amount_minor'] = ma
        subj = pick([f'Your {prod} has been opened successfully', f'{prod} booked' + (f' - {acct_show}' if show_last4 else ''),
                     f'Confirmation of {prod} booking', f'Deposit Advice', f'Congratulations! Your {prod} is created',
                     f'{prod} Receipt'])
        intro.append(pick([
            f'Thank you for opening a {prod} with {bname}. The details are below.',
            f'We are pleased to confirm that your {prod}' + (f' of {P(principal)}' if show['p'] else '') + ' has been booked successfully.',
            f'Your {prod} has been created through {pick(["net banking", "mobile banking", "branch", "the app"])}.',
        ]))
        if show_last4:
            rows.append((pick(['FD Number', 'Deposit Account No.', 'Account Number', 'FDR No.', 'Deposit no']), acct_show))
        if show['p']:
            rows.append((pick(['Deposit Amount', 'Principal', 'Principal Amount', 'Amount Deposited']), P(principal)))
        if show['rate']:
            rows.append((rate_word.capitalize() if rate_word != 'ROI' else 'ROI', rate_s))
            if btype in ('psu', 'private') and chance(0.2) and cur == 'INR':
                rows.append(('Senior citizen benefit', 'Included (0.50%)'))
        rows.append(('Tenure', tenure_text(start, mat)))
        if show['start']:
            rows.append((pick(['Value Date', 'Start Date', 'Deposit Date', 'Date of Deposit', 'Opening date']), fdate(start)))
        if show['mat']:
            rows.append((pick(['Maturity Date', 'Due Date', 'Matures on']), fdate(mat)))
        if show['ma']:
            rows.append((pick(['Maturity Amount', 'Maturity Value', 'Amount on maturity']), P(ma)))
        rows.append(('Interest payout', pick(['On maturity', 'Cumulative', 'Quarterly', 'Monthly' if not show['ma'] else 'Cumulative'])))
        rows.append(('Funded from', f'Savings A/c {mask(digits(8) + sav4)}'))
        if chance(0.4) and cur == 'INR':
            rows.append(('Nominee', person()))
        sms = pick([
            f'{prod}' + (f' A/c {acct_show}' if show_last4 else '') + ' opened' + (f' for {P(principal)}' if show['p'] else '') + (f' @{rate_s}' if show['rate'] else '') + (f' from {fdate(start, "dmy_slash")}' if show['start'] else '') + (f', maturity {fdate(mat, "dmy_slash")}' if show['mat'] else '') + (f' Mat Amt {P(ma)}' if show['ma'] else '') + f'. -{ref_name}',
            f'Dear Customer, your {prod}' + (f' no. {acct_show}' if show_last4 else '') + (f' of {P(principal)}' if show['p'] else '') + ' is booked' + (f' on {fdate(start, "d_mon_y_dash")}' if show['start'] else '') + (f'. ROI: {rate_s}' if show['rate'] else '') + (f'. Matures {fdate(mat, "d_mon_y_dash")}' if show['mat'] else '') + (f' for {P(ma)}' if show['ma'] else '') + f'. {ref_name}',
        ])
    elif kind == 'renewed':
        start = recv_d - timedelta(days=R.randint(0, 2))
        mat = make_dates(start)
        old_ma = principal
        renew_p = principal
        ma = mat_amount(renew_p, start, mat)
        show = {k: chance(p) for k, p in [('p', 0.9), ('rate', 0.85), ('start', 0.75), ('mat', 0.9), ('ma', 0.5)]}
        if show['p']:
            e['principal_minor'] = renew_p
        if show['rate']:
            e['rate_bps'] = rate
        if show['start']:
            e['start_on'] = start.isoformat()
        if show['mat']:
            e['matures_on'] = mat.isoformat()
        if show['ma']:
            e['maturity_amount_minor'] = ma
        subj = pick([f'Your {prod} has been renewed', f'{prod} renewal confirmation', f'Auto renewal of deposit' + (f' {acct_show}' if show_last4 else ''),
                     'Deposit renewed successfully', f'Renewal advice - {prod}'])
        intro.append(pick([
            f'Your {prod}' + (f' {acct_show}' if show_last4 else '') + ' matured and has been renewed automatically as per your standing instruction.',
            f'We wish to inform you that your {prod} has been renewed on {fdate(start)}.' if show['start'] else f'We wish to inform you that your {prod} has been renewed.',
            f'Your deposit has been rolled over for a further period. Renewed deposit details:',
        ]))
        if chance(0.35) and show['p']:
            intro.append('The interest earned in the previous term has been credited to your linked account.')
        if show_last4:
            rows.append((pick(['Deposit No.', 'FD Account No.', 'Renewed FD no.', 'Contract Number']), acct_show))
        if show['p']:
            rows.append((pick(['Renewed amount', 'Principal', 'Deposit amount', 'Renewal amount']), P(renew_p)))
        if show['rate']:
            rows.append((pick(['New rate of interest', 'Rate', rate_word.capitalize()]), rate_s))
        if show['start']:
            rows.append((pick(['Renewal date', 'Value date', 'Renewed on', 'Effective date']), fdate(start)))
        rows.append(('Period', tenure_text(start, mat)))
        if show['mat']:
            rows.append((pick(['New maturity date', 'Maturity Date', 'Due on']), fdate(mat)))
        if show['ma']:
            rows.append((pick(['Maturity value', 'Maturity amount']), P(ma)))
        sms = pick([
            f'{prod}' + (f' {acct_show}' if show_last4 else '') + ' renewed' + (f' for {P(renew_p)}' if show['p'] else '') + (f' @ {rate_s}' if show['rate'] else '') + (f' w.e.f. {fdate(start, "dmy_slash")}' if show['start'] else '') + (f' till {fdate(mat, "dmy_slash")}' if show['mat'] else '') + (f', mat. amt {P(ma)}' if show['ma'] else '') + f' -{ref_name}',
            f'Your deposit' + (f' A/c {acct_show}' if show_last4 else '') + ' is auto renewed.' + (f' Amt: {P(renew_p)}' if show['p'] else '') + (f' ROI {rate_s}' if show['rate'] else '') + (f' Start {fdate(start, "d_mon_y_dash")}' if show['start'] else '') + (f' Maturity dt {fdate(mat, "d_mon_y_dash")}' if show['mat'] else '') + (f' Maturity value {P(ma)}' if show['ma'] else '') + f'. {ref_name}',
        ])
    elif kind == 'matured':
        mat = recv_d - timedelta(days=R.randint(0, 2))
        start = mat - (make_dates(recv_d) - recv_d)
        ma = mat_amount(principal, start, mat)
        show = {k: chance(p) for k, p in [('p', 0.7), ('rate', 0.4), ('start', 0.45), ('mat', 0.9), ('ma', 0.9)]}
        if show['p']:
            e['principal_minor'] = principal
        if show['rate']:
            e['rate_bps'] = rate
        if show['start']:
            e['start_on'] = start.isoformat()
        if show['mat']:
            e['matures_on'] = mat.isoformat()
        if show['ma']:
            e['maturity_amount_minor'] = ma
        subj = pick([f'Your {prod} has matured', f'Maturity proceeds credited', f'{prod} maturity advice',
                     'Deposit closure on maturity', f'Your deposit' + (f' {acct_show}' if show_last4 else '') + ' matured'])
        intro.append(pick([
            f'Your {prod} has matured' + (f' on {fdate(mat)}' if show['mat'] else '') + f' and the proceeds have been credited to your account {mask(digits(9) + sav4)}.',
            f'We are writing to inform you that your {prod} reached maturity' + (f' on {fdate(mat)}' if show['mat'] else '') + '. The deposit is closed and the amount paid out.',
            f'The maturity amount of your deposit has been transferred to your linked savings account {mask(digits(9) + sav4)}.',
        ]))
        if show_last4:
            rows.append((pick(['Deposit No.', 'FD Account', 'FD No']), acct_show))
        if show['p']:
            rows.append((pick(['Principal', 'Original deposit amount', 'Deposit amount']), P(principal)))
        if show['rate']:
            rows.append((rate_word.capitalize(), rate_s))
        if show['start']:
            rows.append((pick(['Deposit date', 'Opened on', 'Value date']), fdate(start)))
        if show['mat']:
            rows.append((pick(['Maturity date', 'Matured on']), fdate(mat)))
        if show['ma']:
            rows.append((pick(['Maturity amount', 'Maturity value', 'Amount credited']), P(ma)))
        if cur == 'INR' and chance(0.4):
            rows.append(('TDS deducted', P(R.randint(100, 9000) * 100)))
        rows.append(('Credited to', f'A/c {mask(digits(9) + sav4)}'))
        sms = pick([
            f'{prod}' + (f' {acct_show}' if show_last4 else '') + ' matured' + (f' on {fdate(mat, "dmy_slash")}' if show['mat'] else '') + '.' + (f' {P(ma)} credited to A/c XX{sav4}.' if show['ma'] else f' Proceeds credited to A/c XX{sav4}.') + (f' Principal {P(principal)}.' if show['p'] else '') + (f' ROI {rate_s}.' if show['rate'] else '') + (f' Opened {fdate(start, "dmy_slash")}.' if show['start'] else '') + f' -{ref_name}',
            f'Dear Customer, maturity proceeds' + (f' of {P(ma)}' if show['ma'] else '') + ' of your deposit' + (f' no. {acct_show}' if show_last4 else '') + ' credited to your savings a/c' + (f' on {fdate(mat, "d_mon_y_dash")}' if show['mat'] else '') + '.' + (f' Deposit amt {P(principal)}.' if show['p'] else '') + (f' Start dt {fdate(start, "d_mon_y_dash")}.' if show['start'] else '') + (f' Rate {rate_s}.' if show['rate'] else '') + f' {ref_name}',
        ])
    else:  # closed (premature)
        closed = recv_d - timedelta(days=R.randint(0, 2))
        start = closed - timedelta(days=R.randint(40, 400))
        mat = make_dates(start)
        if mat <= closed:
            mat = closed + timedelta(days=R.randint(30, 300))
        proceeds = int(principal * (1 + (rate - 100) / 10000 * (closed - start).days / 365))
        show = {k: chance(p) for k, p in [('p', 0.85), ('rate', 0.35), ('start', 0.4), ('mat', 0.35)]}
        if show['p']:
            e['principal_minor'] = principal
        if show['rate']:
            e['rate_bps'] = rate
        if show['start']:
            e['start_on'] = start.isoformat()
        if show['mat']:
            e['matures_on'] = mat.isoformat()
        subj = pick([f'Premature closure of {prod}', f'Your {prod} has been closed', 'Deposit closure confirmation',
                     f'{prod} closed before maturity', 'Confirmation: deposit liquidated'])
        intro.append(pick([
            f'As requested, your {prod}' + (f' {acct_show}' if show_last4 else '') + f' has been closed prematurely on {fdate(closed)}.',
            f'Your request for premature withdrawal of {prod} has been processed and the deposit is closed.',
            f'Your {prod} has been broken before maturity. A penalty of {pick(["0.50%", "1.00%", "1%"])} on the applicable rate has been applied.',
        ]))
        if show_last4:
            rows.append((pick(['Deposit No.', 'FD Account No', 'Contract no.']), acct_show))
        if show['p']:
            rows.append((pick(['Principal', 'Deposit amount', 'Original principal']), P(principal)))
        if show['rate']:
            rows.append((pick(['Contracted rate', 'Booked rate', rate_word.capitalize()]), rate_s))
        if show['start']:
            rows.append((pick(['Deposit date', 'Value date', 'Opened on']), fdate(start)))
        if show['mat']:
            rows.append((pick(['Original maturity date', 'Maturity date (original)', 'Scheduled maturity']), fdate(mat)))
        rows.append(('Closure date', fdate(closed)))
        rows.append((pick(['Net amount credited', 'Closure proceeds', 'Amount paid']), P(proceeds)))
        sms = pick([
            f'{prod}' + (f' {acct_show}' if show_last4 else '') + ' closed prematurely.' + (f' Principal {P(principal)}.' if show['p'] else '') + f' {P(proceeds)} credited to A/c XX{sav4}.' + (f' Booked ROI {rate_s}.' if show['rate'] else '') + (f' Opened {fdate(start, "dmy_slash")}.' if show['start'] else '') + (f' Orig. maturity {fdate(mat, "dmy_slash")}.' if show['mat'] else '') + f' -{ref_name}',
            f'Your deposit' + (f' no. {acct_show}' if show_last4 else '') + f' has been closed on {fdate(closed, "d_mon_y_dash")} before maturity. Net proceeds {P(proceeds)}.' + (f' Deposit amt {P(principal)}.' if show['p'] else '') + (f' Rate {rate_s}.' if show['rate'] else '') + (f' Value dt {fdate(start, "d_mon_y_dash")}.' if show['start'] else '') + (f' Maturity dt was {fdate(mat, "d_mon_y_dash")}.' if show['mat'] else '') + f' {ref_name}',
        ])
    # fintech / partner bank wording
    sender = bsender
    sender_name = bname
    if fintech:
        sender, sender_name = fintech[1], fintech[0]
        intro.append(pick([f'This deposit is held with our partner bank, {bname}. Deposits are insured by DICGC up to ₹5 lakh per depositor per bank.',
                           f'Your FD is booked with {bname} through {fintech[0]}.',
                           f'Partner bank: {bname}']))
        sms = sms + f' Bank: {bname} via {fintech[0]}'
    if islamic and chance(0.5):
        outro.append('Profit is distributed as per the Mudaraba / Wakala principles approved by the Internal Shariah Supervision Committee.')
    if country == 'IN' and cur == 'INR' and chance(0.4) and btype not in ('post',):
        outro.append(pick(['Interest is subject to TDS as per the Income Tax Act. Submit Form 15G/15H if eligible.',
                           'Deposits up to ₹5 lakh are insured by DICGC.' if btype != 'nbfc' else 'Deposits with NBFCs are not insured by DICGC.',
                           'Download your deposit advice from net banking.']))
    sender_out = sender
    if channel == 'sms':
        body = sms
        if lang:
            body = lang_line(lang) + ' ' + body
        sender_out = (pick(SMS_IDS_IN) + bsms[:6].upper()) if country == 'IN' else bsms
        if fintech:
            sender_out = pick(SMS_IDS_IN) + fintech[0].replace(' ', '')[:6].upper()
        if not any(a in body.lower() for a in baliases):
            body += f' {bname}'
        subject = ''
    elif channel == 'whatsapp':
        lines = [f'*{sender_name}*', '', pick(['Hello', 'Dear Customer', 'Hi there']) + ' 🙂', ''] + intro + ['']
        for k, v in rows:
            lines.append(pick([f'*{k}:* {v}', f'🔹 {k}: {v}', f'{k}: *{v}*']))
        lines += ['', pick(['Reply *1* to talk to us.', 'This is an automated message.', 'Tap below to view details.'])]
        if lang:
            lines.insert(2, lang_line(lang))
        body = '\n'.join(lines)
        if not any(a in body.lower() for a in baliases):
            body += f'\n{bname}'
        sender_out = f'{sender_name} WhatsApp <wa-noreply@{sender_name.replace(" ", "").lower()}.example>'
        subject = pick([f'WhatsApp: {sender_name}', '', f'Message from {sender_name}'])
    elif channel == 'app_digest':
        app = fintech[0] if fintech else (bname if chance(0.5) else pick(['Google Pay', 'CRED', 'Wio']))
        item = f'{app}: {sms}'
        if not any(a in item.lower() for a in baliases):
            item += f' ({bname})'
        if lang:
            item = item + ' ' + lang_line(lang)
        body = digest(app, item, recv_iso)
        sender_out = f'{app} <digest@{app.replace(" ", "").lower()}.example>'
        subject = pick([f'{app}: your updates', 'Daily notification digest', f'{app} summary'])
        tags.append('digest')
    else:
        title = 'Deposit Advice' if not notice else 'Maturity Intimation'
        if not any(a in (' '.join(intro) + ' '.join(v for _, v in rows) + sender_name).lower() for a in baliases):
            intro.append(f'{bname}')
        subject = subj
        body = render_email(channel, intro, rows, outro, sender_name, lang=lang,
                            title=title, wrap=wrap, orig_from=sender,
                            subject=subj, when=when_str(recv_iso))
        if wrap:
            sender_out = f'{person()} <{pick(FIRST).lower()}{digits(2)}@mailbox.example>'
            subject = ('Fwd: ' if wrap == 'fwd' else 'Re: ') + subj
    tags.append(channel)
    case = {
        'id': f'fd18_{idx:03d}', 'from': sender_out, 'subject': subject,
        'body': body, 'received_at': recv_iso, 'source': channel,
        'channel': channel, 'tags': tags, 'expect': e,
    }
    frags = {'bank': f'{bname}.', 'last4': f'Deposit no. {acct_show}.', 'kind': None,
             'rate_bps': f'Rate {rate_s}.'}
    for k, lab in (('start_on', 'Start date'), ('matures_on', 'Maturity date')):
        if k in e:
            frags[k] = f'{lab} {fdate(date.fromisoformat(e[k]), pick(["dmy_slash", "d_mon_y", "d_mon_y_dash"]))}.'
    for k, lab in (('principal_minor', 'Deposit amount'), ('maturity_amount_minor', 'Maturity amount')):
        if k in e:
            frags[k] = f'{lab} {money(e[k], cur)}.'
    frags['currency'] = frags.get('principal_minor') or frags.get('maturity_amount_minor')
    if not any(k in e for k in ('principal_minor', 'maturity_amount_minor')) and \
            not chk.has_currency(chk.case_text(case), cur):
        e.pop('currency')
    complete(case, chk.dep_field_ok, frags)
    return case


# =============================================================== NEGATIVES
def neg(idx, prefix, cls, channel, frm, subject, body):
    recv_d, recv_iso = received()
    return {'id': f'{prefix}{idx:03d}', 'from': frm, 'subject': subject,
            'body': body, 'received_at': recv_iso, 'source': cls,
            'channel': channel, 'tags': [cls, channel], 'expect': None}


def ins_negatives():
    out = []
    d0 = date(2027, 1, 1)
    g = lambda: fdate(d0 + timedelta(days=R.randint(0, 80)))  # noqa: E731
    cases = [
        ('ins_newsletter', 'email_html', 'Star Health <newsletter@starhealth.in>', 'Winter wellness: 5 tips to boost immunity',
         html_doc(['Dear Customer,', 'As the season changes, here are five simple habits to stay healthy. Did you know your health insurance policy covers annual health check ups?', 'Walk 30 minutes a day, drink warm water, sleep 7 hours.'], [], ['You are receiving this newsletter as a Star Health customer. Unsubscribe.'])),
        ('ins_newsletter', 'email_plain', 'HDFC Life <insights@hdfclife.com>', 'Your monthly financial wellness digest',
         'Hello,\n\nThis month: Why a term plan should be bought early, how premiums rise with age, and three myths about life insurance.\n\nRead more on our blog.\n\nHDFC Life\nUnsubscribe | Privacy'),
        ('ins_promo', 'email_html', 'Policybazaar <offers@policybazaar.com>', 'Term cover of ₹1 Crore starting at ₹490/month*',
         html_doc(['Secure your family today.', 'Get ₹1 Crore life cover at just ₹490 per month. Compare 40+ insurers. Premium may vary by age and health.'], [('Cover', '₹1 Crore'), ('Premium from', '₹490/month'), ('Claim settlement ratio', '99.4%')], ['*T&C apply. Insurance is the subject matter of solicitation.'])),
        ('ins_promo', 'sms', 'AD-ACKOIN', '', 'Car insurance renewal at 85% off! Get your quote in 60 secs on ACKO. Zero commission. T&C. acko.example/car'),
        ('ins_promo', 'whatsapp', 'Digit Insurance via WhatsApp <wa@godigit.example>', '', '*Digit Insurance*\n\nHi 👋 Planning a trip? Get travel insurance from ₹225 per day. Covers flight delay, lost baggage and medical emergencies.\n\nReply *TRAVEL* to get a quote.'),
        ('ins_quote', 'email_plain', 'InsuranceDekho <quotes@insurancedekho.com>', 'Your car insurance quotes are ready',
         f'Hi,\n\nBased on your vehicle MH 02 FK {digits(4)}, here are the best quotes:\n\n1. ICICI Lombard - ₹11,240\n2. HDFC ERGO - ₹11,890\n3. Tata AIG - ₹12,105\n\nQuotes valid till {g()}. Complete your purchase in 2 minutes.\n\nTeam InsuranceDekho'),
        ('ins_quote', 'email_html', 'Yallacompare <quotes@yallacompare.com>', 'Your health insurance comparison',
         html_doc(['Thanks for comparing health insurance with yallacompare.', 'We found 6 plans for your family of 3 in Dubai.'], [('Orient Insurance Silver', 'AED 6,420 / year'), ('Sukoon Essential', 'AED 5,980 / year'), ('GIG Gulf Smart', 'AED 7,110 / year')], ['Prices are indicative and subject to underwriting.'])),
        ('warranty', 'email_plain', 'Croma Care <care@croma.example>', 'Your extended warranty is expiring soon',
         f'Dear Customer,\n\nThe extended warranty (ZipCare) on your Samsung refrigerator expires on {g()}. Renew now for ₹1,499 and stay protected for 2 more years.\n\nPlan no: ZC{digits(9)}\n\nCroma'),
        ('warranty', 'email_html', 'Sharaf DG <protect@sharafdg.example>', 'Warranty claim registered',
         html_doc(['Dear Customer,', f'Your warranty claim WC-{digits(7)} for iPhone 15 screen repair has been registered. Our technician will contact you.'], [('Product', 'iPhone 15 128GB'), ('Plan', 'Sharaf DG Protect 2 years'), ('Status', 'Registered')], ['Thank you for shopping with us.'])),
        ('membership_renew', 'email_plain', 'Fitness First <membership@fitnessfirst.example>', 'Your membership renews on ' + g(),
         f'Hi,\n\nYour Platinum membership will auto renew on {g()} for AED 4,800 (12 months). Your card ending {digits(4)} will be charged.\n\nTo cancel, reply before the renewal date.\n\nFitness First Members Team'),
        ('membership_renew', 'email_html', 'Amazon Prime <prime@amazon.example>', 'Your Prime membership renewal',
         html_doc(['Hello,', 'Your Prime membership will renew automatically. You will be charged ₹1,499.00.'], [('Plan', 'Annual'), ('Renewal date', g()), ('Payment method', 'UPI AutoPay')], ['Manage your membership in Your Account.'])),
        ('subscription', 'email_plain', 'Google <payments-noreply@google.com>', 'Your Google One subscription has been renewed',
         f'Google One 2 TB\nAmount: ₹1,300.00\nRenewed on: {g()}\nNext renewal: {g()}\n\nThanks for being a subscriber.'),
        ('subscription', 'sms', 'AX-NETFLX', '', f'Your Netflix membership has been renewed. Rs 649 charged to card XX{digits(4)}. Next billing date {g()}.'),
        ('car_service', 'email_plain', 'Al-Futtaim Toyota <service@toyota.example>', 'Your Land Cruiser is due for service',
         f'Dear Customer,\n\nYour vehicle (Dubai P {digits(5)}) is due for its 40,000 km service. Book before {g()} and get 15% off parts. Also check your insurance and registration renewal dates.\n\nAl-Futtaim Toyota Service'),
        ('car_service', 'sms', 'VM-MARUTI', '', f'Dear Customer, your car MH12AB{digits(4)} is due for 3rd free service. Book at Arena Workshop. Insurance renewal assistance also available. -Maruti Suzuki'),
        ('travel_booking', 'email_html', 'Emirates <do-not-reply@emirates.example>', 'Your booking confirmation EK' + digits(3),
         html_doc(['Thank you for booking with Emirates.', 'Travel insurance was not selected for this booking.'], [('Booking reference', 'KX' + digits(4)), ('Flight', 'EK 512 DXB-DEL'), ('Date', g()), ('Total', 'AED 1,845.00')], ['Check in online 48 hours before departure.'])),
        ('travel_booking', 'email_plain', 'MakeMyTrip <noreply@makemytrip.example>', 'Hotel booking confirmed',
         f'Booking ID: NH{digits(10)}\nHotel: Taj Bengal, Kolkata\nCheck in: {g()}\nAmount paid: ₹18,640\nTrip Secure (insurance) not opted.\n\nHappy travels!'),
        ('otp', 'sms', 'VM-HDFCER', '', f'{digits(6)} is your OTP to log in to HDFC ERGO customer portal. Valid for 10 mins. Do not share it with anyone.'),
        ('otp', 'sms', 'AD-LICIND', '', f'OTP for LIC premium payment is {digits(6)}. Never share OTP. LIC of India'),
        ('otp', 'email_plain', 'ICICI Lombard <otp@icicilombard.com>', 'One Time Password', f'Your OTP for policy download is {digits(6)}. It is valid for 5 minutes.\n\nICICI Lombard'),
        ('auto_reply', 'email_plain', 'claims@orientinsurance.ae', 'Automatic reply: Claim documents',
         'Thank you for your email. This mailbox is monitored Sunday to Thursday, 8 am to 5 pm. Your email will be answered within 2 working days. For urgent motor claims call 800 ORIENT.\n\nOrient Insurance'),
        ('auto_reply', 'email_plain', 'Care Health Insurance <customerfirst@careinsurance.com>', 'Re: policy query [ticket #' + digits(7) + ']',
         'Dear Customer,\n\nWe acknowledge receipt of your email. Your service request number is SR' + digits(8) + '. Our team will get back to you within 48 hours.\n\nCare Health Insurance'),
        ('card_statement', 'email_html', 'HDFC Bank <creditcards@hdfcbank.net>', 'Your Regalia credit card statement',
         html_doc(['Dear Cardmember, your statement is ready.'], [('Statement date', g()), ('Total amount due', '₹48,215.00'), ('Minimum due', '₹2,420.00'), ('Payment due date', g()), ('Transaction', 'ICICI LOMBARD GIC MUMBAI ₹12,480.00'), ('Transaction', 'SWIGGY BANGALORE ₹640.00')], ['Pay on time to avoid charges.'])),
        ('card_statement', 'pdf_text', 'Emirates NBD <statements@emiratesnbd.com>', 'Credit card e-statement',
         'Please find your statement attached.\n\n--- Attachment: Statement.pdf ---\nEMIRATES NBD CREDIT CARD STATEMENT\nCard ending 4417\n' + f'{g()}  SUKOON INSURANCE DUBAI        1,250.00\n{g()}  CARREFOUR MOE                  322.15\nTotal due  AED 6,812.40\nMinimum payment  AED 340.62'),
        ('emi_reminder', 'sms', 'VM-BAJFIN', '', f'EMI of Rs 4,250 for your loan A/c XX{digits(4)} is due on {g()}. Maintain sufficient balance. -Bajaj Finance'),
        ('emi_reminder', 'email_plain', 'HDFC Bank <loans@hdfcbank.net>', 'EMI reminder for your car loan',
         f'Dear Customer,\n\nYour car loan EMI of ₹18,920 is due on {g()}. Please note that your car insurance must stay active as per the loan agreement.\n\nHDFC Bank'),
        ('cashback', 'sms', 'AD-PAYTMB', '', 'Congrats! You won Rs 75 cashback on your insurance premium payment via Paytm. Cashback credited to your wallet.'),
        ('cashback', 'email_html', 'CRED <rewards@cred.example>', 'You earned 2,500 CRED coins',
         html_doc(['Nice! You earned 2,500 coins for paying your Policybazaar premium bill via CRED.'], [('Coins', '2,500'), ('Biller', 'Policybazaar')], ['Coins expire in 12 months.'])),
        ('broker_marketing', 'email_plain', 'Turtlemint <hello@turtlemint.com>', 'Become a Turtlemint insurance advisor',
         'Earn up to ₹50,000 a month selling motor and health insurance. Free training, IRDAI certification support.\n\nRegister today.'),
        ('broker_marketing', 'email_html', 'InsuranceMarket.ae <hello@insurancemarket.ae>', 'Alfred says: your car insurance might be cheaper',
         html_doc(['Hi there,', 'Our customers saved an average of AED 650 on car insurance this year. Get a renewal quote before your policy expires.'], [], ['Unsubscribe from marketing emails.'])),
        ('loan_offer', 'email_plain', 'ICICI Bank <offers@icicibank.com>', 'Pre-approved loan against your insurance policy',
         'Dear Customer,\n\nYou are eligible for a loan of up to ₹8,00,000 against your life insurance policy at 9.5% p.a. Instant disbursal.\n\nApply now.'),
        ('health_checkup', 'email_html', 'Niva Bupa <wellness@nivabupa.com>', 'Book your free annual health check up',
         html_doc(['Dear Member,', 'Your policy includes a free health check up. Book a slot at a partner lab near you.'], [('Package', 'Full body check'), ('Valid till', g())], ['Niva Bupa Health Insurance'])),
        ('expense_tool', 'email_plain', 'Expensify <concierge@expensify.example>', 'Expense report submitted',
         f'Report "December travel" submitted for approval.\n\nItems:\n- Travel insurance (Tata AIG) ₹1,120\n- Taxi ₹640\n- Hotel ₹9,400\nTotal ₹11,160\n\nApprover: {person()}'),
        ('ins_survey', 'email_plain', 'Bajaj Allianz <feedback@bajajallianz.co.in>', 'How was your claim experience?',
         'Dear Customer,\n\nWe recently closed your service request. Please rate your experience on a scale of 1 to 10. It takes 1 minute.\n\nBajaj Allianz'),
        ('ins_kyc', 'email_plain', 'SBI Life <info@sbilife.co.in>', 'Update your KYC and nominee details',
         'Dear Policyholder,\n\nAs per regulatory guidelines, please update your KYC, mobile number and nominee details. Visit the customer portal.\n\nSBI Life'),
        ('ins_tax_cert', 'email_plain', 'Niva Bupa <care@nivabupa.com>', 'Your 80D premium certificate for FY 2025-26',
         'Dear Customer,\n\nYour premium certificate for income tax purposes is attached. Use it while filing your return.\n\nNiva Bupa'),
        ('roadside', 'sms', 'VM-TATAAG', '', 'Roadside assistance request RSA' + digits(6) + ' registered. Tow truck ETA 35 mins. Tata AIG'),
        ('ins_app_digest', 'app_digest', 'Ditto <digest@ditto.example>', 'Ditto weekly digest',
         digest('Ditto', 'Ditto: New blog: Is a ₹1 crore term plan enough for a family of four?', '2026-12-10T09:00:00+05:30')),
        ('ins_referral', 'email_plain', 'ACKO <hello@acko.com>', 'Refer a friend, get ₹500',
         'Hi,\n\nLoved your ACKO car insurance experience? Refer a friend and you both get ₹500 off on your next policy purchase or renewal.\n\nShare your code: ' + digits(6) + '\n\nTeam ACKO'),
        ('ins_webinar', 'email_html', 'Zurich International Life <events@zurich.ae>', 'Webinar: Planning for your child\'s education',
         html_doc(['Join our experts on Thursday at 7 pm GST.', 'Learn how savings plans can help.'], [('Date', g()), ('Speaker', person())], ['Register now. Seats limited.'])),
    ]
    for i, (cls, ch, frm, subj, body) in enumerate(cases):
        out.append(neg(i + 1, 'insneg18_', cls, ch, frm, subj, body))
    return out


def dep_negatives():
    out = []
    d0 = date(2027, 1, 1)
    g = lambda: fdate(d0 + timedelta(days=R.randint(0, 80)))  # noqa: E731
    cases = [
        ('fd_rate_promo', 'email_html', 'Unity Small Finance Bank <offers@theunitybank.com>', 'Earn up to 9.00% p.a. on Fixed Deposits',
         html_doc(['Grow your savings faster.', 'Book an FD for 1001 days and earn 9.00% p.a. Senior citizens earn 9.50%.'], [('Tenure', '1001 days'), ('Rate', '9.00% p.a.'), ('Min amount', '₹1,000')], ['Rates subject to change.'])),
        ('fd_rate_promo', 'sms', 'AD-ICICIB', '', 'New FD rates! Earn 7.25% p.a. for 15 months. Book via iMobile in 2 mins. T&C. -ICICI Bank'),
        ('fd_rate_promo', 'email_plain', 'Mashreq <offers@mashreq.com>', 'Lock in 5.25% on your term deposit',
         'Dear Customer,\n\nOpen a 6 month term deposit of AED 100,000 or more and earn up to 5.25% p.a. Offer valid till ' + g() + '.\n\nMashreq'),
        ('fd_rate_promo', 'whatsapp', 'Stable Money WhatsApp <wa@stablemoney.example>', '', '*Stable Money*\n\n🔥 Shivalik Small Finance Bank FD now at 8.85% for 1 year. DICGC insured up to ₹5 lakh.\n\nTap to invest.'),
        ('rd_promo', 'email_html', 'HDFC Bank <offers@hdfcbank.net>', 'Start a Recurring Deposit with just ₹1,000/month',
         html_doc(['Save a little every month.', 'Open a Recurring Deposit online and earn up to 7.10% p.a.'], [('Minimum instalment', '₹1,000'), ('Tenure', '6 months to 10 years')], ['T&C apply.'])),
        ('rd_promo', 'sms', 'VM-SBIINB', '', 'Save monthly with SBI Recurring Deposit. Earn attractive interest. Open RD on YONO. -SBI'),
        ('savings_interest', 'sms', 'VM-HDFCBK', '', f'Interest of Rs.1,245.00 credited to your A/c XX{digits(4)} on {g()}. Avl bal Rs.2,45,118.40 -HDFC Bank'),
        ('savings_interest', 'email_plain', 'Emirates NBD <noreply@emiratesnbd.com>', 'Interest credited to your account',
         f'Dear Customer,\n\nAED 312.45 profit/interest has been credited to your Savings account ending {digits(4)} for the month.\n\nEmirates NBD'),
        ('savings_interest', 'sms', 'JD-KOTAKB', '', f'Quarterly interest Rs 4,812 credited to Kotak 811 a/c XX{digits(4)}. Balance Rs 6,10,233.18'),
        ('sip', 'email_plain', 'CAMS <donotreply@camsonline.com>', 'SIP registered successfully',
         f'Dear Investor,\n\nYour SIP of ₹5,000 in HDFC Flexi Cap Fund - Direct Growth is registered. First instalment on {g()}. Folio {digits(8)}/{digits(2)}.\n\nCAMS'),
        ('sip', 'sms', 'VM-KFINTK', '', f'SIP instalment of Rs 10,000 for Axis Bluechip Fund processed on {g()}. Units allotted 182.441 at NAV 54.81. -KFintech'),
        ('loan_offer', 'email_html', 'Bajaj Finance <offers@bajajfinserv.in>', 'Pre-approved personal loan of ₹5,00,000',
         html_doc(['Congratulations!', 'You have a pre-approved personal loan at 11.99% p.a.'], [('Loan amount', '₹5,00,000'), ('Tenure', 'up to 60 months')], ['Apply now.'])),
        ('loan_offer', 'sms', 'AD-AXISBK', '', 'Loan against FD: get up to 90% of your FD value instantly at 1% over FD rate. Apply on Axis Mobile. -Axis Bank'),
        ('emi_reminder', 'sms', 'VM-ICICIB', '', f'EMI of INR 23,410 for Home Loan XX{digits(4)} due on {g()}. -ICICI Bank'),
        ('otp', 'sms', 'VM-HDFCBK', '', f'{digits(6)} is the OTP to book Fixed Deposit of Rs 2,00,000 on NetBanking. Do not share. -HDFC Bank'),
        ('otp', 'sms', 'ADCB', '', f'Your OTP for term deposit booking is {digits(6)}. Valid 5 min. Never share it. ADCB'),
        ('bank_promo', 'email_html', 'Kotak Mahindra Bank <offers@kotak.com>', 'Upgrade to Privy League',
         html_doc(['Exclusive banking for you.', 'Enjoy a dedicated relationship manager, preferential FD rates and free lounge access.'], [], ['Kotak Mahindra Bank'])),
        ('bank_promo', 'email_plain', 'Wio <hello@wio.io>', 'Meet Saving Spaces',
         'Hi,\n\nPut money aside in Saving Spaces and earn up to 6% interest, paid monthly. Fixed Saving Space locks in your rate.\n\nWio'),
        ('card_statement', 'email_html', 'Axis Bank <statements@axisbank.com>', 'Axis Bank credit card statement',
         html_doc(['Your statement for the period ending ' + g() + '.'], [('Total due', '₹21,450.00'), ('Minimum due', '₹1,080.00'), ('Due date', g())], ['Pay via UPI.'])),
        ('broker_marketing', 'email_plain', 'Zerodha <marketing@zerodha.example>', 'Bonds now on Coin: earn up to 10% yield',
         'Invest in corporate bonds and G-secs directly from Coin. Yields up to 10.2% on AA rated NCDs. Start with ₹10,000.\n\nZerodha'),
        ('broker_marketing', 'email_html', 'Wint Wealth <hello@wintwealth.example>', 'New NCD issue: 10.5% p.a. for 24 months',
         html_doc(['A new secured bond is live.', 'Earn 10.5% p.a. with monthly payouts.'], [('Issuer', 'XYZ Finance'), ('Rating', 'A+'), ('Min investment', '₹10,000')], ['Investments are subject to risks.'])),
        ('tds_cert', 'email_plain', 'State Bank of India <donotreply.sbiinb@sbi.co.in>', 'Form 16A: TDS certificate on deposit interest',
         'Dear Customer,\n\nThe TDS certificate (Form 16A) for interest on your term deposits for Q2 FY 2026-27 is attached. Total TDS: ₹2,184.00.\n\nSBI'),
        ('form15g', 'email_plain', 'Canara Bank <canarabank@canarabank.com>', 'Submit Form 15G/15H to avoid TDS',
         'Dear Customer,\n\nIf your total income is below the taxable limit, submit Form 15G/15H for your fixed deposits to avoid TDS for FY 2027-28.\n\nCanara Bank'),
        ('interest_cert', 'email_plain', 'Federal Bank <alerts@federalbank.co.in>', 'Interest certificate for FY 2025-26',
         'Please find attached the interest certificate for your deposit accounts for the financial year 2025-26.\n\nFederal Bank'),
        ('fd_interest_payout', 'sms', 'BZ-AUBANK', '', f'Monthly interest Rs 3,125.00 on your FD XX{digits(4)} credited to SB A/c XX{digits(4)}. -AU Small Finance Bank'),
        ('fd_interest_payout', 'sms', 'DIB', '', f'Profit of AED 1,040.18 on your Mudaraba deposit ending {digits(4)} has been credited to your account. Dubai Islamic Bank'),
        ('bond_coupon', 'sms', 'VM-NSDLCA', '', f'Interest of Rs 8,750 on 8.75% XYZ Finance NCD credited to your bank a/c XX{digits(4)}. -NSDL'),
        ('mf_redemption', 'email_plain', 'KFintech <noreply@kfintech.com>', 'Redemption processed',
         'Dear Investor,\n\nYour redemption of 512.330 units of Mirae Asset Liquid Fund for ₹15,80,412.25 has been processed and will be credited in 1 working day.\n\nKFintech'),
        ('salary_credit', 'sms', 'AD-SBIINB', '', f'Your A/c XX{digits(4)} credited by Rs 1,12,450.00 on {g()} by NEFT SALARY DEC. Avl Bal Rs 3,02,118.00 -SBI'),
        ('cashback', 'email_html', 'Jupiter <hello@jupiter.money>', 'You earned 1% back as Jewels',
         html_doc(['You earned 420 Jewels on your spends this week.'], [('Jewels', '420')], ['Jupiter is a fintech platform. Banking services by Federal Bank.'])),
        ('expense_tool', 'email_plain', 'Splitwise <hello@splitwise.example>', 'You owe Rohan ₹2,450',
         'Rohan added "Goa trip villa" - you owe ₹2,450. Settle up in the app.\n\nSplitwise'),
        ('auto_reply', 'email_plain', 'deposits@shriramfinance.in', 'Auto reply: FD query',
         'Thank you for writing to Shriram Finance. We have received your query regarding your deposit and will respond within 3 working days.\n\nThis is an auto generated reply.'),
        ('auto_reply', 'email_plain', 'Out of office <rm.desk@bankfab.com>', 'Out of office: Re: deposit rates',
         'I am out of office until ' + g() + ' with limited access to email. For urgent matters about deposits please contact the FAB contact centre on 600 52 5500.'),
        ('travel_booking', 'email_plain', 'IndiGo <reservations@goindigo.example>', 'Your IndiGo itinerary - PNR ' + 'Q' + digits(5),
         f'PNR: Q{digits(5)}\nFlight 6E 1462 BOM-DXB\nDate: {g()}\nFare: ₹14,280\n\nHave a pleasant journey.'),
        ('car_service', 'email_html', 'Tata Motors <service@tatamotors.example>', 'Service reminder for your Nexon',
         html_doc(['Your Nexon is due for periodic maintenance service.'], [('Vehicle', 'MH 04 KL ' + digits(4)), ('Due by', g())], ['Book online.'])),
        ('ppf_reminder', 'sms', 'VM-INDPST', '', 'Deposit at least Rs 500 in your PPF account before 31 March to keep it active. -India Post'),
        ('kyc', 'email_plain', 'Ujjivan Small Finance Bank <customercare@ujjivan.com>', 'Complete your re-KYC',
         'Dear Customer,\n\nYour KYC is due for periodic update. Please update to continue using your savings and deposit accounts without interruption.\n\nUjjivan SFB'),
        ('fd_calculator', 'email_html', 'Groww <noreply@groww.in>', 'How much will your ₹1 lakh grow in an FD?',
         html_doc(['A ₹1,00,000 FD at 8.5% for 3 years grows to about ₹1,28,700.', 'Compare FD rates from 10+ banks on Groww.'], [], ['This is an illustration, not an offer.'])),
        ('nps_contribution', 'email_plain', 'Protean CRA <nps@proteantech.example>', 'NPS contribution credited',
         f'Dear Subscriber,\n\nYour contribution of ₹50,000.00 to NPS Tier I (PRAN XXXXXXXX{digits(4)}) has been credited on {g()}. Units allotted as per the NAV of the day.\n\nProtean CRA'),
        ('dep_app_digest', 'app_digest', 'Fi <digest@fi.example>', 'Fi: your updates',
         digest('Fi', 'Fi: Your Smart Deposit goal "Bali 2027" is 64% complete. Add ₹2,000 to stay on track.', '2026-12-11T10:00:00+05:30')),
    ]
    for i, (cls, ch, frm, subj, body) in enumerate(cases):
        out.append(neg(i + 1, 'fdneg18_', cls, ch, frm, subj, body))
    return out


# ===================================================================== CAS
def isin_check(base11):
    s = ''.join(str(int(c, 36)) for c in base11)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return str((10 - total % 10) % 10)


def isin(base11):
    assert len(base11) == 11, base11
    return base11 + isin_check(base11)


ALNUM = '0123456789ABCDEFGHJKLMNPQRSTUVWXYZ'


def a(n):
    return ''.join(R.choice(ALNUM) for _ in range(n))


ISSUERS = [('XYLEM HOUSING FINANCE LIMITED', 'Xylem Housing'),
           ('NORTHFIELD CAPITAL LTD', 'Northfield Capital'),
           ('SAFFRON CREDIT SOLUTIONS LTD', 'Saffron Credit'),
           ('INDRA RURAL FINANCE LIMITED', 'Indra Rural'),
           ('KESTREL INFRA INVIT FINCO', 'Kestrel Finco'),
           ('MERIDIAN MICROFINANCE LIMITED', 'Meridian Micro'),
           ('BLUEWATER LEASING & FINANCE LTD', 'Bluewater Leasing'),
           ('ORCHID GOLD LOANS LIMITED', 'Orchid Gold Loans')]
PSU = [('NATIONAL HIGHWAYS AUTHORITY OF INDIA', 'NHAI'), ('POWER FINANCE CORPORATION LTD', 'PFC'),
       ('REC LIMITED', 'REC'), ('INDIAN RAILWAY FINANCE CORPORATION LTD', 'IRFC'),
       ('HOUSING AND URBAN DEVELOPMENT CORPORATION', 'HUDCO')]
BANKS_AT1 = [('STATE BANK OF INDIA', 'SBI'), ('BANK OF BARODA', 'BOB'), ('CANARA BANK', 'CANARA'),
             ('UNION BANK OF INDIA', 'UNION')]
STATES = [('MAHARASHTRA', 22), ('TAMIL NADU', 31), ('KARNATAKA', 19), ('GUJARAT', 15),
          ('UTTAR PRADESH', 35), ('RAJASTHAN', 28), ('WEST BENGAL', 37), ('ODISHA', 26)]
EQUITIES = ['RELIANCE INDUSTRIES LTD', 'INFOSYS LIMITED', 'HDFC BANK LIMITED', 'ITC LIMITED',
            'TATA CONSULTANCY SERVICES LTD', 'LARSEN & TOUBRO LTD', 'ASIAN PAINTS LTD',
            'BHARTI AIRTEL LIMITED', 'TITAN COMPANY LIMITED', 'COAL INDIA LTD']
EQ_SPECIAL = ['EMBASSY OFFICE PARKS REIT', 'INDIA GRID TRUST (INVIT)', 'POWERGRID INFRASTRUCTURE INVESTMENT TRUST']
FUNDS = ['NIPPON INDIA ETF NIFTY BEES', 'BHARAT BOND ETF - APRIL 2032', 'NIPPON INDIA ETF LIQUID BEES',
         'SBI GOLD ETF', 'ICICI PRUDENTIAL NIFTY 50 ETF', 'HDFC CORPORATE BOND FUND - DIRECT GROWTH',
         'ABSL CRISIL IBX GILT APR 2029 INDEX FUND', 'EDELWEISS BHARAT BOND ETF APR 2030']


def split_name(name, w):
    """Splits a long security name at a space at or before column w."""
    if len(name) <= w:
        return name, ''
    cut = name.rfind(' ', 0, w + 1)
    if cut <= 0:
        cut = w
    return name[:cut], name[cut:].strip()


def compact_date(d):
    return f'{d.day:02d}{MON[d.month - 1].upper()}{d.year % 100:02d}'


def make_debt(kind, asof):
    """One debt holding: dict with label fields and display fields."""
    h = {}
    if kind == 'ncd':
        issuer, short = pick(ISSUERS)
        cpn = pick([825, 850, 875, 900, 925, 950, 975, 1000, 1025, 1050, 1100])
        mat = asof + timedelta(days=R.randint(200, 2500))
        fv = pick([100000, 100000, 1000000, 10000000])  # paise: 1000, 10000, 1 lakh
        units = R.randint(5, 400) if fv == 100000 else R.randint(1, 40)
        price = fv + R.randint(-fv // 20, fv // 25)
        name_style = pick(['a', 'b', 'c'])
        if name_style == 'a':
            name = f'{cpn / 100:.2f}% {issuer} SR {pick(["I", "II", "III", "IV"])} NCD {compact_date(mat)}'
        elif name_style == 'b':
            name = f'{issuer} {cpn / 100:.2f} NCD {mat.year} SERIES {a(2)}'
        else:
            name = f'SEC RED NCD {issuer} {cpn / 100:g}% {MON[mat.month - 1].upper()} {mat.year}'
        h.update(isin=isin('INE' + a(4) + pick(['07', '08']) + a(2)), name=name,
                 security='corporateBond', coupon_bps=cpn, mat=mat, fv=fv, units=units, price=price)
    elif kind == 'taxfree':
        issuer, short = pick(PSU)
        cpn = pick([700, 718, 735, 739, 749, 800, 820, 830])
        mat = date(R.randint(2027, 2036), R.randint(1, 12), R.randint(1, 28))
        fv = 100000
        units = R.randint(10, 900)
        price = fv + R.randint(0, fv // 6)
        name = pick([f'{cpn / 100:.2f}% {short} TAX FREE BONDS {mat.year}', f'{issuer} {cpn / 100:.2f}% TAXFREE SR-{a(1)} {compact_date(mat)}',
                     f'{short} {cpn / 100:.2f} TF BOND {MON[mat.month - 1].upper()}{mat.year % 100}'])
        h.update(isin=isin('INE' + a(4) + '07' + a(2)), name=name, security='corporateBond',
                 coupon_bps=cpn, mat=mat, fv=fv, units=units, price=price)
    elif kind == 'at1':
        issuer, short = pick(BANKS_AT1)
        cpn = pick([745, 775, 800, 810, 875, 899])
        fv = 1000000000 if chance(0.3) else 10000000
        units = R.randint(1, 5)
        price = fv + R.randint(-fv // 40, fv // 40)
        name = pick([f'{cpn / 100:.2f}% {short} PERPETUAL BASEL III AT1 BOND', f'{issuer} {cpn / 100:.2f} PERP AT1 SR {a(1)}',
                     f'{short} BASEL III ADDL TIER 1 {cpn / 100:g}% PERP'])
        h.update(isin=isin('INE' + a(4) + '08' + a(2)), name=name, security='corporateBond',
                 coupon_bps=cpn, mat=None, fv=fv, units=units, price=price, perpetual=True)
    elif kind == 'gsec':
        cpn = pick([684, 699, 710, 718, 726, 730, 734, 737, 754, 618, 641])
        y = R.randint(2028, 2064)
        mat = date(y, pick([1, 4, 6, 8, 10, 11, 12]), pick([5, 10, 15, 17, 22]))
        fv = 10000
        units = R.randint(100, 20000)
        price = R.randint(9600, 10600)
        name = pick([f'GOI {cpn / 100:.2f}% {y}', f'{cpn / 100:.2f}% GS {y}', f'{cpn / 100:.2f}GS{y}', f'GOVT. STOCK {cpn / 100:.2f}% {compact_date(mat)}'])
        h.update(isin=isin(f'IN00{R.randint(2015, 2026)}{R.randint(1, 199):03d}'), name=name, security='government',
                 coupon_bps=cpn, mat=mat, fv=fv, units=units, price=price)
    elif kind == 'frb':
        y = R.randint(2028, 2036)
        mat = date(y, R.randint(1, 12), R.randint(1, 28))
        fv = 10000
        units = R.randint(100, 5000)
        price = R.randint(9900, 10250)
        h.update(isin=isin(f'IN00{R.randint(2018, 2025)}{R.randint(1, 199):03d}'), name=f'GOI FRB {y}',
                 security='government', coupon_bps=None, mat=mat, fv=fv, units=units, price=price)
    elif kind == 'sdl':
        st, code = pick(STATES)
        cpn = pick([705, 712, 724, 736, 742, 751, 768, 772])
        y = R.randint(2029, 2045)
        mat = date(y, R.randint(1, 12), R.randint(1, 28))
        fv = 10000
        units = R.randint(200, 10000)
        price = R.randint(9700, 10500)
        name = pick([f'{cpn / 100:.2f}% {st} SDL {y}', f'{st[:2]} SDL {cpn / 100:.2f}% {compact_date(mat)}', f'SDL {st} {cpn / 100:.2f} {y}'])
        h.update(isin=isin(f'IN{code:02d}{R.randint(2019, 2026)}{R.randint(1, 399):03d}'), name=name, security='government',
                 coupon_bps=cpn, mat=mat, fv=fv, units=units, price=price)
    elif kind == 'tbill':
        days = pick([91, 182, 364])
        mat = asof + timedelta(days=R.randint(10, days))
        fv = 10000
        units = R.randint(100, 5000)
        price = 10000 - R.randint(50, 600)
        name = pick([f'{days} DTB {compact_date(mat)}', f'{days} DAY T-BILL {mat.day:02d}{MON[mat.month - 1].upper()}{mat.year}', f'GOI TBILL {days}D {compact_date(mat)}'])
        h.update(isin=isin(f'IN00{mat.year if chance(0.5) else asof.year}X{R.randint(10, 99)}'[:11]), name=name, security='government',
                 coupon_bps=None, mat=mat, fv=fv, units=units, price=price)
    elif kind == 'sgb':
        cpn = 250
        iss = date(R.randint(2019, 2024), R.randint(1, 12), R.randint(1, 28))
        mat = add_years(iss, 8)
        units = R.randint(4, 120)
        price = R.randint(700000, 780000)
        name = pick([f'SGB {iss.year}-{(iss.year + 1) % 100:02d} SR-{pick(["I", "II", "III", "IV"])} 2.50% {mat.year}',
                     f'SOVEREIGN GOLD BOND {iss.year} SERIES {pick(["I", "II", "III"])} 2.50%',
                     f'2.50% GOLDBONDS{mat.year}SR-{pick(["I", "II", "III", "IV", "V"])}'])
        h.update(isin=isin(f'IN00{iss.year}{R.randint(200, 399):03d}'), name=name, security='goldBond',
                 coupon_bps=cpn, mat=mat, fv=None, units=units, price=price)
    h['value'] = h['units'] * h['price']
    return h


def make_equity():
    return _val({'isin': isin('INE' + a(4) + '01' + '0' + R.choice('12')), 'name': pick(EQUITIES),
            'units': R.randint(5, 900), 'price': R.randint(15000, 450000)})


def _val(h):
    h['value'] = int(round(h['units'] * h['price']))
    return h


def make_fund(demat=True):
    return _val({'isin': isin('INF' + a(3) + pick(['01', '0A', '01']) + a(3)), 'name': pick(FUNDS),
            'units': round(R.uniform(10, 9000), 3) if chance(0.5) else R.randint(10, 3000), 'price': R.randint(1100, 600000)})


def fv_units(u):
    return f'{u:,}' if isinstance(u, int) else f'{u:,.3f}'


def inr(minor, style='in'):
    return num(minor, style, dec=True)


def cas_statement(sno, layout):
    depository = pick(['nsdl', 'cdsl'])
    if layout in ('nsdl_sections',):
        depository = 'nsdl'
    if layout in ('cdsl_pipe', 'cdsl_ascii'):
        depository = 'cdsl'
    asof = date(2026, pick([10, 11, 11, 12]), 1) - timedelta(days=1)
    if chance(0.3):
        asof = date(2026, 12, R.randint(5, 20))
    kinds = R.sample(['ncd', 'ncd', 'taxfree', 'at1', 'gsec', 'gsec', 'frb', 'sdl', 'tbill', 'sgb', 'sgb'], R.randint(3, 7))
    debts = [make_debt(k, asof) for k in kinds]
    seen = set()
    debts = [d for d in debts if not (d['isin'] in seen or seen.add(d['isin']))]
    eqs = [make_equity() for _ in range(R.randint(1, 6))]
    for q, nm in zip(eqs, R.sample(EQUITIES, len(eqs))):
        q['name'] = nm
    if chance(0.4):
        sp = make_equity()
        sp['name'] = pick(EQ_SPECIAL)
        sp['isin'] = isin('INE' + a(4) + pick(['23', '24']) + a(2))
        eqs.append(sp)
    funds = [make_fund() for _ in range(R.randint(0, 4))]
    investor = person().upper()
    pan = f'{a(3).replace("0", "A")}P{chr(65 + R.randint(0, 25))}XXXX{chr(65 + R.randint(0, 25))}'
    dp = f'IN30{digits(4)}' if depository == 'nsdl' else digits(8)
    client = digits(8)
    show_fv = layout in ('nsdl_sections', 'kv_blocks', 'fixed_width', 'paged', 'sentences') and chance(0.85)
    show_mat = layout in ('kv_blocks', 'cdsl_pipe', 'csv_export', 'paged', 'summary_first', 'sentences') and chance(0.8)
    lines = []
    dep_name = 'NSDL' if depository == 'nsdl' else 'CDSL'
    full = pick(['National Securities Depository Limited (NSDL)', 'NSDL - National Securities Depository Ltd']) if depository == 'nsdl' else \
        pick(['Central Depository Services (India) Limited (CDSL)', 'CDSL - Central Depository Services (India) Ltd'])
    stamp = fdate(asof, pick(['d_mon_y_dash', 'dmy_slash', 'd_month_y', 'D_MON_Y', 'dmy_dash']))
    other_mention = layout == 'nsdl_sections' and chance(0.5)
    all_rows = []  # (type, holding)
    for d in debts:
        all_rows.append(('debt', d))
    for q in eqs:
        all_rows.append(('eq', q))
    for f in funds:
        all_rows.append(('fund', f))
    R.shuffle(all_rows)

    def dval(h):
        return inr(h['value'], pick(['in', 'in', 'west']))

    def pr(h):
        return inr(h['price'], 'in')

    if layout == 'nsdl_sections':
        lines += [f'{full}', 'CONSOLIDATED ACCOUNT STATEMENT (CAS)',
                  f'Statement for the period from {fdate(asof.replace(day=1), "d_mon_y_dash")} to {stamp}', '',
                  f'{investor}', f'PAN: {pan}', 'FLAT 1204, ACACIA TOWER, FAKE NAGAR, PUNE 411000', '',
                  'YOUR CONSOLIDATED PORTFOLIO VALUE', f'NSDL Demat Account   DP ID: {dp}   Client ID: {client}', '']
        if other_mention:
            lines += [f'CDSL Demat Account   BO ID: {digits(16)}   (No holdings)', '']
        groups = [('Equities (E)', [h for t, h in all_rows if t == 'eq']),
                  ('Mutual Fund Units held in demat (M)', [h for t, h in all_rows if t == 'fund']),
                  ('Corporate Bonds (C)', [h for t, h in all_rows if t == 'debt' and h['security'] == 'corporateBond']),
                  ('Government Securities (G)', [h for t, h in all_rows if t == 'debt' and h['security'] != 'corporateBond'])]
        for title, hs in groups:
            if not hs:
                continue
            lines.append(title)
            lines.append('ISIN          Security                                      ' + ('Face Value  ' if show_fv else '') + 'No. of Units     Market Price    Value (₹)')
            for h in hs:
                fvs = (inr(h['fv']) if h.get('fv') else '-').rjust(10) + '  ' if show_fv else ''
                n1, n2 = split_name(h['name'], 44)
                lines.append(f"{h['isin']}  {n1.ljust(44)}  {fvs}{fv_units(h['units']).rjust(12)}  {pr(h).rjust(14)}  {dval(h).rjust(14)}")
                if n2:
                    lines.append(' ' * 14 + n2)
            lines.append(f"Sub Total{inr(sum(h['value'] for h in hs)).rjust(80)}")
            lines.append('')
        lines += ['Notes: Values are based on the closing price on the last trading day.', 'Page 1 of 3']
    elif layout == 'cdsl_pipe':
        lines += ['CDSL', 'Central Depository Services (India) Limited', 'CONSOLIDATED ACCOUNT STATEMENT',
                  f'HOLDING STATEMENT AS ON {stamp}', f'BO ID : {digits(16)}   NAME : {investor}   PAN : {pan}', '']
        hdr = ['ISIN', 'ISIN NAME', 'CURRENT BAL', 'FREE BAL', 'PLEDGED', 'MARKET PRICE', 'VALUE']
        if show_mat:
            hdr.insert(2, 'MATURITY DATE')
        lines.append(' | '.join(hdr))
        for t, h in all_rows:
            row = [h['isin'], h['name'], fv_units(h['units']), fv_units(h['units']), '0', pr(h), dval(h)]
            if show_mat:
                m = h.get('mat') if t == 'debt' else None
                row.insert(2, fdate(m, 'd_mon_y_dash') if m else '')
            lines.append(' | '.join(row))
        lines += [f"PORTFOLIO VALUE | {inr(sum(h['value'] for _, h in all_rows))}", '', 'This is a computer generated statement.']
    elif layout == 'kv_blocks':
        lines += [f'{dep_name} e-CAS', f'As on {stamp}', f'Holder: {investor} ({pan})', f'Depository: {full}', '']
        for t, h in all_rows:
            lines.append(f"ISIN: {h['isin']}")
            lines.append(f"Name of Security: {h['name']}")
            if t == 'debt':
                lines.append(f"Type: {dict(corporateBond='Corporate Bond / Debenture', government='Government Security', goldBond='Sovereign Gold Bond')[h['security']]}")
                if show_fv and h.get('fv'):
                    lines.append(f"Face Value: {inr(h['fv'])}")
                if show_mat and h.get('mat'):
                    lines.append(f"Maturity Date: {fdate(h['mat'], 'dmy_slash')}")
                if h.get('perpetual'):
                    lines.append('Maturity: Perpetual (call date applicable)')
            else:
                lines.append(f"Type: {'Equity Shares' if t == 'eq' else 'Mutual Fund / ETF Units'}")
            lines.append(f"Quantity: {fv_units(h['units'])}")
            lines.append(f"Rate: {pr(h)}")
            lines.append(f"Value: Rs. {dval(h)}")
            lines.append('')
    elif layout == 'csv_export':
        lines += [f'# {dep_name} holdings export, as of {asof.isoformat()}', f'# Account holder: {investor}', '']
        cols = ['ISIN', 'Security Name', 'Asset Class', 'Quantity', 'Price', 'Market Value']
        if show_mat:
            cols.insert(3, 'Maturity')
        lines.append(','.join(cols))
        for t, h in all_rows:
            cls = {'eq': 'Equity', 'fund': 'ETF/MF'}.get(t) or {'corporateBond': 'Debenture', 'government': 'G-Sec/SDL/T-Bill', 'goldBond': 'SGB'}[h['security']]
            row = [h['isin'], f'"{h["name"]}"', cls, str(h['units']), f'{h["price"] / 100:.2f}', f'"{inr(h["value"], "west")}"']
            if show_mat:
                row.insert(3, h['mat'].isoformat() if t == 'debt' and h.get('mat') else '')
            lines.append(','.join(row))
    elif layout == 'fixed_width':
        lines += [f'{full.upper()}', f'Statement of Holdings as at {stamp}'.center(90), f'Account: {dp}{client}  {investor}', '-' * 100]
        lines.append(f"{'Security Description':40}{'ISIN':14}{'Face Val':>10}{'Qty':>10}{'Closing Price':>14}{'Amount (INR)':>16}" if show_fv else f"{'Security Description':40}{'ISIN':14}{'Qty':>10}{'Closing Price':>14}{'Amount (INR)':>16}")
        lines.append('-' * 100)
        for t, h in all_rows:
            nm = h['name']
            first, rest = split_name(nm, 38)
            fvs = f"{(inr(h['fv']) if h.get('fv') else ''):>10}" if show_fv else ''
            lines.append(f"{first:40}{h['isin']:14}{fvs}{fv_units(h['units']):>10}{pr(h):>14}{dval(h):>16}")
            if rest:
                lines.append(f'  {rest}')
        lines.append('-' * 100)
    elif layout == 'value_first':
        lines += [f'{dep_name} Account Statement', f'Holdings valued as on\t{stamp}', f'{investor}', '']
        lines.append('Value (₹)\tQuantity\tISIN\tDescription')
        for t, h in all_rows:
            lines.append(f"{dval(h)}\t{fv_units(h['units'])}\t{h['isin']}\t{h['name']}")
        lines.append(f"{inr(sum(h['value'] for _, h in all_rows))}\tTOTAL")
    elif layout == 'sentences':
        lines += [f'Dear {investor.title()},', '', f'Here is a summary of the securities held in your {dep_name} demat account as on {stamp}.', '']
        for t, h in all_rows:
            extra = ''
            if t == 'debt' and show_fv and h.get('fv'):
                extra += f', face value ₹{inr(h["fv"])}'
            if t == 'debt' and show_mat and h.get('mat'):
                extra += f', maturing on {fdate(h["mat"], "d_month_y")}'
            lines.append(f"- {fv_units(h['units'])} units of {h['name']} (ISIN {h['isin']}){extra}, valued at ₹{dval(h)}.")
        lines += ['', f'Issued by {full}.']
    elif layout == 'paged':
        hdr = [f'{dep_name} CONSOLIDATED ACCOUNT STATEMENT', f'Period ending {stamp}   Holder: {investor}']
        colh = 'ISIN         | DESCRIPTION                          | ' + ('FACE VALUE | ' if show_fv else '') + ('MATURITY    | ' if show_mat else '') + 'QTY        | PRICE      | VALUE'
        per = max(2, len(all_rows) // 3 + 1)
        page = 1
        total_pages = (len(all_rows) + per - 1) // per
        for i in range(0, len(all_rows), per):
            lines += hdr + ['', colh]
            for t, h in all_rows[i:i + per]:
                n1, n2 = split_name(h['name'], 36)
                cells = [h['isin'], n1.ljust(36)]
                if show_fv:
                    cells.append((inr(h['fv']) if t == 'debt' and h.get('fv') else '-').ljust(10))
                if show_mat:
                    cells.append((fdate(h['mat'], 'dmy_slash') if t == 'debt' and h.get('mat') else '-').ljust(11))
                cells += [fv_units(h['units']).ljust(10), pr(h).ljust(10), dval(h)]
                lines.append(' | '.join(cells))
                if n2:
                    lines.append(' ' * 12 + ' | ' + n2)
            lines += ['', f'Page {page} of {total_pages}', '\f']
            page += 1
    elif layout == 'summary_first':
        tot = lambda pred: sum(h['value'] for t, h in all_rows if pred(t, h))  # noqa: E731
        lines += [f'{full}', f'Consolidated Account Statement as of {stamp}', investor, '', 'PORTFOLIO SUMMARY',
                  f"Equity                     {inr(tot(lambda t, h: t == 'eq'))}",
                  f"Mutual Funds / ETFs        {inr(tot(lambda t, h: t == 'fund'))}",
                  f"Debt (Bonds & G-Secs)      {inr(tot(lambda t, h: t == 'debt'))}",
                  f"Total                      {inr(tot(lambda t, h: True))}", '', 'HOLDING DETAILS']
        for t, h in all_rows:
            m = f"  Mat: {fdate(h['mat'], 'd_mon_y')}" if show_mat and t == 'debt' and h.get('mat') else ''
            lines.append(f"{h['isin']}  {h['name']}{m}")
            lines.append(f"    Units {fv_units(h['units'])} @ {pr(h)} = {dval(h)}")
    elif layout == 'cdsl_ascii':
        lines += [pick(['CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED (CDSL)', 'CDSL | CENTRAL DEPOSITORY SERVICES (INDIA) LTD']), f'CAS FOR THE MONTH ENDED {stamp}', f'{investor}  PAN {pan}', '']
        lines.append('+--------------+--------------------------------------------+------------+--------------+')
        lines.append('| ISIN         | SECURITY                                   | BALANCE    | VALUE (RS)   |')
        lines.append('+--------------+--------------------------------------------+------------+--------------+')
        for t, h in all_rows:
            nm = h['name']
            n1, n2 = split_name(nm, 42)
            lines.append(f"| {h['isin']} | {n1:42} | {fv_units(h['units']):>10} | {dval(h):>12} |")
            if n2:
                lines.append(f"| {'':12} | {n2:42} | {'':10} | {'':12} |")
        lines.append('+--------------+--------------------------------------------+------------+--------------+')
    elif layout == 'txn_then_holdings':
        lines += [f'{full}', f'Statement of Transactions and Holdings for the period ending {stamp}', investor, '',
                  'TRANSACTIONS DURING THE PERIOD', 'Date        ISIN          Description                        Debit    Credit']
        for t, h in all_rows[:3]:
            dt = fdate(asof - timedelta(days=R.randint(1, 25)), 'dmy_slash')
            q = max(1, int(h['units']) // 2)
            lines.append(f"{dt}  {h['isin']}  {('BY MARKET PURCHASE ' + h['name'])[:34]:34}  {'':>7}  {q:>7}")
        lines += ['', 'HOLDINGS AS ON ' + stamp, 'ISIN          Security                                     Qty         Rate          Value']
        for t, h in all_rows:
            n1, n2 = split_name(h['name'], 42)
            lines.append(f"{h['isin']}  {n1:42}  {fv_units(h['units']):>9}  {pr(h):>12}  {dval(h):>14}")
            if n2:
                lines.append(' ' * 14 + n2)
    text = '\n'.join(lines) + '\n'
    labels = []
    for d in debts:
        lab = {'isin': d['isin'], 'security': d['security'], 'units': d['units'], 'value_minor': d['value'], 'name': d['name']}
        if d.get('coupon_bps') and f"{d['coupon_bps'] / 100:.2f}" in d['name'] or (d.get('coupon_bps') and f"{d['coupon_bps'] / 100:g}%" in d['name']):
            lab['coupon_bps'] = d['coupon_bps']
        if show_fv and d.get('fv') and layout in ('nsdl_sections', 'kv_blocks', 'fixed_width', 'paged', 'sentences'):
            lab['face_value_minor'] = d['fv']
        if d.get('perpetual'):
            lab['perpetual'] = True
        elif d.get('mat'):
            if show_mat and layout in ('kv_blocks', 'cdsl_pipe', 'csv_export', 'paged', 'summary_first', 'sentences'):
                lab['matures_on'] = d['mat'].isoformat()
            elif compact_date(d['mat']) in d['name'] or \
                    f"{d['mat'].day:02d}{MON[d['mat'].month - 1].upper()}{d['mat'].year}" in d['name']:
                lab['matures_on'] = d['mat'].isoformat()
            elif str(d['mat'].year) in d['name'] or \
                    f"{MON[d['mat'].month - 1].upper()}{d['mat'].year % 100:02d}" in d['name']:
                lab['maturity_year'] = d['mat'].year
        labels.append(lab)
    sample = {'id': f'cas18_{sno:02d}', 'file': f'cas/cas18_{sno:02d}.txt', 'depository': depository,
              'statement_date': asof.isoformat(), 'equities': len(eqs), 'funds': len(funds),
              'tags': [layout] + (['other_depository_named'] if other_mention else []), 'holdings': labels}
    return text, sample


# ==================================================================== main
def main():
    ins = []
    plan = ['renewal_due'] * 26 + ['premium_paid'] * 26 + ['policy_issued'] * 24 + \
        ['claim_update'] * 26 + ['policy_ended'] * 18
    R.shuffle(plan)
    for i, k in enumerate(plan):
        ins.append(ins_case(i + 1, k))
    ins += ins_negatives()
    dep = []
    dplan = [('opened', False)] * 20 + [('renewed', False)] * 16 + [('matured', False)] * 16 + \
        [('closed', False)] * 14 + [('renewed', True)] * 14
    R.shuffle(dplan)
    for i, (k, n) in enumerate(dplan):
        dep.append(dep_case(i + 1, k, n))
    dep += dep_negatives()
    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    layouts = ['nsdl_sections', 'cdsl_pipe', 'kv_blocks', 'csv_export', 'fixed_width', 'value_first',
               'sentences', 'paged', 'summary_first', 'cdsl_ascii', 'txn_then_holdings']
    lay = layouts + R.sample(layouts, 9)
    R.shuffle(lay)
    samples = []
    for i, layout in enumerate(lay):
        text, sample = cas_statement(i + 1, layout)
        with open(os.path.join(OUT, sample['file']), 'w', encoding='utf-8') as fh:
            fh.write(text)
        samples.append(sample)
    meta = {'seed': SEED, 'generator': 'tool/gen_fresh_heldout_18.py'}
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as fh:
        json.dump(dict(meta, cases=ins), fh, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as fh:
        json.dump(dict(meta, cases=dep), fh, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as fh:
        json.dump(dict(meta, samples=samples), fh, ensure_ascii=False, indent=1)
    pos_i = sum(1 for c in ins if c['expect'])
    pos_d = sum(1 for c in dep if c['expect'])
    print(f'insurance: {pos_i} positives, {len(ins) - pos_i} negatives; '
          f'deposit: {pos_d} positives, {len(dep) - pos_d} negatives; '
          f'CAS: {len(samples)} statements, {sum(len(s["holdings"]) for s in samples)} debt holdings')
    print(f'labels dropped (fact not printed, no fragment): {len(DROPPED)} {DROPPED}')


if __name__ == '__main__':
    main()
