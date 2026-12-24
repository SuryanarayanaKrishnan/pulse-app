#!/usr/bin/env python3
"""Sixth fresh held-out accuracy batch for the wealth/insurance mail readers.

Writes test/fixtures/fresh_heldout_6/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}.

Written without reading the readers (insurance_mail.dart, deposit_mail.dart,
deposit_banks.dart, depository_cas.dart, mail_wealth.dart), their tests, any
earlier held-out generator or any held-out fixture (only the label field
names and enum wire values were taken from batch 5's labels). Every person,
policy, account, deposit, ISIN and amount here is made up.

Labels record only what each mail's own words say. Label decisions are the
same as batch 5 (see test/accuracy/fresh_heldout_6_test.dart):
- multi policy mails are labelled with the first policy only;
- an FD auto renewal notice is kind renewed with matured accepted;
- a renewal notice's renews_on is its due, renewal or expiry date, a grace
  notice's is the premium due date;
- a lapse notice that offers revival is renewal_due with policy_ended
  accepted and no renews_on, premium or end_reason;
- a renewed policy schedule is policy_issued with premium_paid accepted;
- an issued policy that prints a period labels start_on, not renews_on; only
  a life policy's printed next premium due date is its renews_on (same for a
  life premium receipt's next due date);
- claim amount is the amount the status is about (claimed for submitted,
  rejected and info asked; approved, or paid after deductions, otherwise);
- a printed total including GST/VAT is the premium; a takaful contribution
  is the premium;
- policy_kind only when the mail's words name the kind;
- FD country for single country banks and companies, and for global banks
  only when the mail says UAE;
- a premature closure labels the contracted rate only when it is the only
  rate printed, and never a maturity amount;
- a TPA mail's insurer is the insurance company it names, not the TPA.
"""

import datetime as dt
import json
import os
import random
import re
import textwrap

SEED = 60261223
R = random.Random(SEED)
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
OUT = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_6')
D = dt.date
TD = dt.timedelta

META = {
    'generator': 'tool/gen_fresh_heldout_6.py',
    'seed': SEED,
    'note': 'Sixth fresh held-out batch. Frozen before the first run. Do not '
    'tune the readers against it. Multi-policy mails (tag multi_policy) are '
    'labelled with the first policy only.',
}

# Label errors found after the first run are fixed here, by id, without
# touching mail text. Each entry: id -> {field: new value or None to drop}.
LABEL_FIXES = {
    # The mail names the insurer's brand "Digit" ("used by Digit under licence"); the alias list missed it.
    'ins6-037': {'insurer_aliases': ['go digit', 'digit general', 'digit']},
}

# ---------------------------------------------------------------- basics
MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
         'September', 'October', 'November', 'December']
WDAY = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

FIRST = ['Rohan', 'Ananya', 'Farhan', 'Meera', 'Karthik', 'Divya', 'Sanjay', 'Priyanka',
         'Arjun', 'Nisha', 'Vikram', 'Lakshmi', 'Imran', 'Sneha', 'Rahul', 'Kavya',
         'Aditya', 'Fatima', 'Joseph', 'Revathi', 'Nikhil', 'Shreya', 'Tariq', 'Pooja',
         'Hari', 'Zainab', 'Manoj', 'Deepa', 'Omar', 'Anjali', 'Varun', 'Bindu']
LAST = ['Verghese', 'Iyer', 'Siddiqui', 'Pillai', 'Raman', 'Nair', 'Kulkarni', 'Menon',
        'Bhatt', 'Chopra', 'Rao', 'Sharma', 'Thomas', 'Qureshi', 'Das', 'Shetty', 'Joshi',
        'Krishnan', 'Fernandes', 'Hegde', 'Bose', 'Kapoor', 'Mathew', 'Ansari', 'Reddy']


def person():
    return f'{R.choice(FIRST)} {R.choice(LAST)}'


def personal_mail(name):
    a, b = name.lower().split()
    return R.choice([f'{a}.{b}{R.randint(1, 99)}@gmail.com', f'{a}{b[0]}{R.randint(70, 99)}@gmail.com',
                     f'{b}.{a}@outlook.com', f'{a}_{b}@yahoo.co.in', f'{a[0]}{b}{R.randint(1, 9)}@icloud.com'])


def digits(n):
    return ''.join(R.choice('0123456789') for _ in range(n)).replace('0', str(R.randint(1, 9)), 1)


def last4(ref):
    return re.sub('[^A-Za-z0-9]', '', ref)[-4:].upper()


def mask(ref, keep=4):
    tail = re.sub('[^0-9A-Za-z]', '', ref)[-keep:]
    return R.choice(['XXXXXX', 'XXXX', '******', 'xxxxxxxx', 'XXXXXXXX']) + tail


def iso(d):
    return d.isoformat() if d else None


def ordinal(n):
    return f'{n}{"th" if 10 <= n % 100 <= 20 else {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")}'


DSTYLES = ['dmy_dash_mon', 'dmy_slash', 'dmy_dot', 'iso', 'd_mon_y', 'd_month_y', 'month_d_y',
           'ord_mon_yy', 'DMY_UPPER', 'weekday', 'dmy_slash_yy', 'dmy_dash', 'ord_month_y',
           'd_mon_comma_y', 'dmy_nopad']


def fdate(d, st):
    m3, mf = MON[d.month - 1], MONTH[d.month - 1]
    return {
        'dmy_dash_mon': f'{d.day:02d}-{m3}-{d.year}',
        'dmy_slash': f'{d.day:02d}/{d.month:02d}/{d.year}',
        'dmy_dot': f'{d.day:02d}.{d.month:02d}.{d.year}',
        'iso': d.isoformat(),
        'd_mon_y': f'{d.day} {m3} {d.year}',
        'd_month_y': f'{d.day} {mf} {d.year}',
        'month_d_y': f'{mf} {d.day}, {d.year}',
        'ord_mon_yy': f"{ordinal(d.day)} {m3}'{d.year % 100:02d}",
        'DMY_UPPER': f'{d.day:02d}-{m3.upper()}-{d.year}',
        'weekday': f'{WDAY[d.weekday()]}, {d.day} {mf} {d.year}',
        'dmy_slash_yy': f'{d.day:02d}/{d.month:02d}/{d.year % 100:02d}',
        'dmy_dash': f'{d.day:02d}-{d.month:02d}-{d.year}',
        'ord_month_y': f'{ordinal(d.day)} {mf} {d.year}',
        'd_mon_comma_y': f'{d.day} {m3}, {d.year}',
        'dmy_nopad': f'{d.day}/{d.month}/{d.year}',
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


class Fmt:
    """One mail's money and date style (real mails keep one style)."""

    def __init__(self, cur, mstyle=None, dstyle=None):
        self.cur = cur
        if cur == 'INR':
            self.styles = ['Rs. {}', 'Rs.{}', 'Rs {}', '₹ {}', '₹{}', 'INR {}', 'INR. {}', 'INR{}']
            self.slash = R.random() < 0.3
            self.grouping = R.choices(['in', 'w', 'none'], [80, 8, 12])[0]
        elif cur == 'AED':
            self.styles = ['AED {}', 'AED. {}', 'AED{}', 'Dhs. {}', 'Dhs {}', '{} AED', 'AED {}']
            self.slash = False
            self.grouping = R.choices(['w', 'none'], [85, 15])[0]
        else:
            self.styles = ['USD {}', 'USD. {}', 'US$ {}', '{} USD']
            self.slash = False
            self.grouping = 'w'
        self.mstyle = mstyle or R.choice(self.styles)
        self.dec = R.random() < 0.65
        self.dstyle = dstyle or R.choice(DSTYLES)

    def n(self, minor, dec=None):
        whole, frac = divmod(minor, 100)
        g = self.grouping
        s = group_in(whole) if g == 'in' else (f'{whole:,}' if g == 'w' else str(whole))
        use_dec = frac != 0 or (self.dec if dec is None else dec)
        return s + (f'.{frac:02d}' if use_dec else '')

    def m(self, minor):
        if self.slash and minor % 100 == 0 and self.cur == 'INR':
            st = self.mstyle.replace('INR{}', 'INR {}')
            return st.format(self.n(minor, dec=False)) + '/-'
        return self.mstyle.format(self.n(minor))

    def d(self, d):
        return fdate(d, self.dstyle)


def amt(lo, hi, cur, cents=0.4, step=1):
    v = R.randint(lo // step, hi // step) * step
    minor = v * 100
    if R.random() < cents:
        minor += R.randint(1, 99)
    return minor


def lakh_words(minor):
    r = minor // 100
    if r % 10000000 == 0:
        c = r // 10000000
        return R.choice([f'₹{c} Crore', f'Rs. {c} Cr', f'Rs {c} crore'])
    lk = r // 100000
    return R.choice([f'₹{lk} Lakh', f'Rs. {lk} Lakhs', f'Rs {lk} Lacs', f'INR {lk} lakh'])


def recv_dt(lo=D(2026, 11, 12), hi=D(2026, 12, 22)):
    d = lo + TD(R.randint(0, (hi - lo).days))
    return dt.datetime(d.year, d.month, d.day, R.randint(6, 23), R.randint(0, 59))


def recv_str(t):
    return t.strftime('%Y-%m-%dT%H:%M:00+04:00')


def mail_date(t):
    return f'{WDAY[t.weekday()][:3]}, {t.day} {MON[t.month - 1]} {t.year} at {t.strftime("%H:%M")}'


# ---------------------------------------------------------------- language
HI = {
    'dear': ['प्रिय ग्राहक,', 'प्रिय पॉलिसीधारक,', 'आदरणीय ग्राहक,'],
    'due': 'आपकी पॉलिसी संख्या {pol} का प्रीमियम {amt} दिनांक {date} को देय है। कृपया समय पर भुगतान करें।',
    'paid': 'हमें आपकी पॉलिसी {pol} के लिए {amt} का प्रीमियम प्राप्त हो गया है। धन्यवाद।',
    'issued': 'आपकी पॉलिसी सफलतापूर्वक जारी कर दी गई है।',
    'claim': 'आपके दावे की स्थिति के बारे में जानकारी नीचे दी गई है।',
    'fd_open': 'आपकी सावधि जमा (एफडी) सफलतापूर्वक खोली गई है।',
    'fd_mat': 'आपकी सावधि जमा की परिपक्वता राशि आपके खाते में जमा कर दी गई है।',
    'fd_renew': 'आपकी सावधि जमा का नवीनीकरण कर दिया गया है।',
    'auto': ['यह एक स्वचालित ईमेल है, कृपया इसका उत्तर न दें।', 'कृपया अपना ओटीपी/पिन किसी के साथ साझा न करें।'],
}
AR = {
    'dear': ['عزيزي العميل،', 'عميلنا العزيز،'],
    'issued': 'تم إصدار وثيقة التأمين الخاصة بكم بنجاح.',
    'renew': 'يرجى تجديد وثيقة التأمين قبل تاريخ الانتهاء.',
    'paid': 'تم استلام دفعتكم بنجاح، شكراً لكم.',
    'claim': 'نود إعلامكم بآخر المستجدات بخصوص مطالبتكم.',
    'ended': 'تم إلغاء وثيقة التأمين الخاصة بكم.',
    'fd_open': 'تم فتح وديعتكم لأجل بنجاح.',
    'fd_mat': 'تم استحقاق وديعتكم لأجل وإيداع المبلغ في حسابكم.',
    'fd_renew': 'تم تجديد وديعتكم لأجل تلقائياً.',
    'auto': ['هذه رسالة آلية، يرجى عدم الرد عليها.', 'لا تشارك رمز التحقق مع أي شخص.'],
    'polno': 'رقم الوثيقة: {pol}',
}


# ---------------------------------------------------------------- footers
def footer_ins(ins):
    if ins['country'] == 'IN':
        reg = R.randint(101, 160)
        cin = f'U66{R.randint(10, 99)}0MH{R.randint(1990, 2012)}PLC{R.randint(100000, 999999)}'
        uin = f'{R.randint(100, 160)}N{R.randint(100, 199)}V0{R.randint(1, 9)}'
        toll = f'1800-{R.randint(100, 299)}-{R.randint(1000, 9999)}'
        gst = f'27AA{R.choice("ABCDEF")}C{R.randint(1000, 9999)}{R.choice("ABCDEFGHJK")}1Z{R.randint(1, 9)}'
        opts = [
            f'{ins["name"].rstrip(".")}. IRDAI Regn. No. {reg}. CIN: {cin}. Registered & Corporate Office: '
            f'{R.randint(1, 99)}, {R.choice(["Lodha Excelus", "Peninsula Business Park", "Kalpataru Synergy", "One World Centre"])}, '
            f'Mumbai - 4000{R.randint(10, 99)}. Toll free: {toll}. GSTIN: {gst}.',
            'Insurance is the subject matter of solicitation. For more details on risk factors, terms and '
            'conditions please read the sales brochure carefully before concluding a sale.',
            f'Product UIN: {uin}. Trade logo displayed above belongs to the respective owner and is used '
            f'by {ins["short"]} under licence.',
            'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS/FRAUDULENT OFFERS. IRDAI is not involved in '
            'activities like selling insurance policies, announcing bonus or investment of premiums. '
            'Public receiving such phone calls are requested to lodge a police complaint.',
            f'For grievances write to care@{ins["dom"]} or call {toll} (Mon-Sat, 9 am to 7 pm). '
            f'Senior citizens may call {R.randint(1800, 1899)}-{R.randint(100, 999)}-{R.randint(1000, 9999)}.',
        ]
    else:
        opts = [
            f'{ins["name"]} is licensed by the Central Bank of the UAE, registration no. {R.randint(3, 90)}. '
            f'P.O. Box {R.randint(1000, 99999)}, {R.choice(["Dubai", "Abu Dhabi", "Sharjah"])}, United Arab Emirates.',
            f'Paid up capital AED {R.randint(100, 900)},{R.randint(100, 999)},{R.randint(100, 999)}. '
            f'TRN {R.randint(100000000, 100999999)}00003.',
            f'Customer care: 800 {R.randint(1000, 9999)} (inside UAE) or +971 4 {R.randint(200, 499)} {R.randint(1000, 9999)}.',
            'This e-mail and any attachments are confidential and intended solely for the addressee. If '
            'you have received it in error, please notify the sender and delete it. Insurance products '
            'are subject to the terms, conditions and exclusions of the policy.',
            'Please consider the environment before printing this e-mail.',
        ]
    R.shuffle(opts)
    return opts[:R.randint(2, len(opts))]


def footer_bank(bank):
    if bank['country'] == 'IN':
        opts = [
            f'{bank["name"].rstrip(".")}. Regd. Office: {R.randint(1, 400)}, {R.choice(["Bandra Kurla Complex", "Nariman Point", "Connaught Place", "MG Road"])}, '
            f'{R.choice(["Mumbai 400051", "New Delhi 110001", "Bengaluru 560001", "Chennai 600002"])}. CIN: L{R.randint(60000, 69999)}MH{R.randint(1990, 2005)}PLC{R.randint(100000, 999999)}.',
            f'Deposits are insured by DICGC up to ₹5 lakh per depositor. Call our 24x7 helpline 1800 {R.randint(100, 299)} {R.randint(1000, 9999)}.',
            'Never share your OTP, PIN, CVV or passwords with anyone. The bank never asks for these over '
            'phone, SMS or e-mail. Report suspicious messages at once.',
            'This is a system generated advice and does not require a signature. Please check the details '
            'and inform the branch of any discrepancy within 15 days.',
            'Interest is subject to TDS as per the Income Tax Act, 1961. Submit Form 15G/15H, if eligible, '
            'at the start of each financial year.',
        ]
    else:
        opts = [
            f'{bank["name"]} is regulated by the Central Bank of the UAE. P.O. Box {R.randint(100, 9999)}, '
            f'{R.choice(["Dubai", "Abu Dhabi", "Sharjah", "Ras Al Khaimah"])}, UAE.',
            f'Call us on 600 {R.randint(50, 59)} {R.randint(1000, 9999)} or +971 4 {R.randint(300, 699)} {R.randint(1000, 9999)} from abroad.',
            'We will never ask you for your card PIN, OTP or online banking password. Please do not share '
            'these details with anyone.',
            'This e-mail is confidential and may be privileged. If you are not the intended recipient '
            'please delete it and notify the sender.',
            'Terms and conditions apply. Rates are indicative and subject to change without notice.',
        ]
    R.shuffle(opts)
    return opts[:R.randint(2, len(opts))]


# ---------------------------------------------------------------- render
CUR_TOKENS = ['Rs. ', 'Rs ', 'INR. ', 'INR ', 'AED. ', 'AED ', 'Dhs. ', 'Dhs ', '₹ ', 'USD ', 'US$ ']


def protect(s):
    for t in CUR_TOKENS:
        s = s.replace(t, t[:-1] + '\x01')
    return s


def unprotect(s):
    return s.replace('\x01', ' ')


def kv_lines(kv, style, sep):
    out = []
    if style == 'columns':
        for i in range(0, len(kv), 3):
            row = kv[i:i + 3]
            w = [max(len(k), len(v)) + 4 for k, v in row]
            out.append(''.join(k.ljust(x) for (k, _), x in zip(row, w)).rstrip())
            out.append(''.join(v.ljust(x) for (_, v), x in zip(row, w)).rstrip())
            out.append('')
        return out
    if style == 'sms':
        return [', '.join(f'{k}: {v}' for k, v in kv) + '.']
    for k, v in kv:
        if style == 'bullets':
            out.append(f'{sep[0]}{k}: {v}')
        elif style == 'pdf':
            if len(k) > 14 and R.random() < 0.25:
                cut = k.rfind(' ', 0, len(k) // 2 + 4)
                if cut > 0:
                    out.append(k[:cut])
                    out.append(k[cut + 1:].ljust(max(30, len(k) - cut + 1)) + v)
                    continue
            out.append(k.ljust(max(30, len(k) + 2)) + v)
        else:
            out.append(f'{k}{sep}{v}')
    return out


def render_text(blocks, style):
    sep = R.choice([' : ', ': ', ' - ', ':\t', ' :- ']) if style != 'bullets' else R.choice(['• ', '- ', '* ', '► '])
    lines = []
    for b in blocks:
        t = b[0]
        if t == 'p':
            txt = b[1]
            if style == 'pdf' and len(txt) > 72:
                txt = unprotect('\n'.join(textwrap.wrap(protect(txt), R.randint(62, 78), break_on_hyphens=False)))
            lines += [txt, '']
        elif t == 'h':
            lines += [b[1].upper() if style in ('pdf', 'columns') else b[1], '']
        elif t == 'kv':
            lines += kv_lines(b[1], style, sep)
            lines.append('')
        elif t == 'list':
            for x in b[1]:
                lines.append(f'{R.choice(["-", "•", "*"])} {x}' if style != 'pdf' else x)
            lines.append('')
        elif t == 'raw':
            lines.append(b[1])
        elif t == 'table':
            hdr, rows = b[1], b[2]
            w = [max(len(str(r[i])) for r in [hdr] + rows) + 3 for i in range(len(hdr))]
            for r in [hdr] + rows:
                lines.append(''.join(str(c).ljust(x) for c, x in zip(r, w)).rstrip())
            lines.append('')
    text = '\n'.join(lines).strip()
    if style == 'pdf':
        pages = R.randint(1, 2)
        text = re.sub(r'(?<=\S) (?=[A-Z])', lambda m: '  ' if R.random() < 0.15 else ' ', text)
        text = f'Page 1 of {pages}\n' + text + f'\n\nPage {pages} of {pages}'
        if pages == 2:
            parts = text.split('\n\n')
            mid = len(parts) // 2
            text = '\n\n'.join(parts[:mid]) + '\n\f\n' + '\n\n'.join(parts[mid:])
    return text + '\n'


def ent(s, rupee_ent):
    s = s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace("'", '&#39;')
    s = s.replace('₹', rupee_ent).replace(' – ', ' &ndash; ')
    return re.sub(r'(Rs\.?|INR\.?|AED\.?|Dhs\.?|USD|US\$) (?=\d)', r'\1&nbsp;', s)


def render_html(blocks, brand, split_cur):
    rupee = R.choice(['&#8377;', '&#x20B9;', '₹'])
    font = R.choice(['Arial,Helvetica,sans-serif', 'Segoe UI,Tahoma,sans-serif', 'Verdana,sans-serif'])
    out = ['<!DOCTYPE html><html><head><meta http-equiv="Content-Type" content="text/html; charset=utf-8">',
           f'<style>td{{font-family:{font};font-size:13px;color:#333}}</style></head><body style="margin:0;padding:0">',
           '<table width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#f2f2f2"><tr><td align="center">',
           '<table width="620" cellpadding="0" cellspacing="0" border="0" bgcolor="#ffffff">',
           f'<tr><td style="padding:18px 24px"><img src="cid:logo001" alt="{ent(brand, rupee)}" width="160"></td></tr>',
           '<tr><td style="padding:0 24px 24px 24px">']
    for b in blocks:
        t = b[0]
        if t == 'p':
            out.append(f'<p style="margin:0 0 12px 0">{ent(b[1], rupee)}</p>')
        elif t == 'h':
            out.append(f'<h3 style="font-size:15px;color:#004b8d">{ent(b[1], rupee)}</h3>')
        elif t == 'raw':
            out.append(f'<div dir="auto">{ent(b[1], rupee)}</div>')
        elif t == 'list':
            out.append('<ul>' + ''.join(f'<li>{ent(x, rupee)}</li>' for x in b[1]) + '</ul>')
        elif t in ('kv', 'table'):
            nest = R.random() < 0.5
            if nest:
                out.append('<table width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td>')
            out.append('<table width="100%" cellpadding="6" cellspacing="0" border="1" style="border-collapse:collapse;border-color:#dddddd">')
            if t == 'kv':
                for k, v in b[1]:
                    vv = ent(v, rupee)
                    if split_cur:
                        m = re.match(r'^(Rs\.?|INR\.?|AED\.?|Dhs\.?|₹|&#8377;|&#x20B9;|USD)(?:&nbsp;| )?(.*\d.*)$', vv)
                        if m and not m.group(2).endswith('/-'):
                            out.append(f'<tr><td bgcolor="#f7f9fc"><b>{ent(k, rupee)}</b></td><td>{m.group(1)}</td>'
                                       f'<td align="right">{m.group(2)}</td></tr>')
                            continue
                    out.append(f'<tr><td bgcolor="#f7f9fc" width="45%"><b>{ent(k, rupee)}</b></td><td>{vv}</td></tr>')
            else:
                out.append('<tr>' + ''.join(f'<th>{ent(str(h), rupee)}</th>' for h in b[1]) + '</tr>')
                for r in b[2]:
                    out.append('<tr>' + ''.join(f'<td>{ent(str(c), rupee)}</td>' for c in r) + '</tr>')
            out.append('</table>')
            if nest:
                out.append('</td></tr></table>')
            out.append('<br>')
    out.append('</td></tr></table></td></tr></table></body></html>')
    return '\n'.join(out) + '\n'


def forward(body, frm_name, frm_addr, subject, t, me, kind):
    note = R.choice(['FYI', 'Pls save this', 'For our records', 'See below', 'Keep this for tax',
                     'Forwarding for the file', 'Can you check this?', ''])
    fwd_t = t - TD(hours=R.randint(1, 30))
    if body.lstrip().startswith('<!DOCTYPE') or body.lstrip().startswith('<html'):
        inner = re.sub(r'(?s)^.*?<body[^>]*>', '', body)
        inner = re.sub(r'(?s)</body>.*$', '', inner)
        hdr = (f'---------- Forwarded message ---------<br>From: <strong class="gmail_sendername">{frm_name}</strong> '
               f'<span dir="auto">&lt;{frm_addr}&gt;</span><br>Date: {mail_date(fwd_t)}<br>Subject: {subject}<br>'
               f'To: &lt;{me}&gt;<br>')
        return (f'<html><body><div dir="ltr">{note}</div><br><div class="gmail_quote"><div dir="ltr" class="gmail_attr">'
                f'{hdr}</div><br><br>{inner}</div></body></html>\n'), 'Fwd: '
    style = R.choice(['gmail', 'iphone', 'outlook'])
    if style == 'gmail':
        top = (f'{note}\n\n---------- Forwarded message ---------\nFrom: {frm_name} <{frm_addr}>\n'
               f'Date: {mail_date(fwd_t)}\nSubject: {subject}\nTo: <{me}>\n\n')
        return top + body, 'Fwd: '
    if style == 'iphone':
        top = (f'{note}\n\nSent from my iPhone\n\nBegin forwarded message:\n\n> From: {frm_name} <{frm_addr}>\n'
               f'> Date: {fwd_t.day} {MONTH[fwd_t.month - 1]} {fwd_t.year} at {fwd_t.strftime("%-I:%M:%S %p")} GST\n'
               f'> To: {me}\n> Subject: {subject}\n\n')
        return top + body, 'Fwd: '
    top = (f'{note}\n\nGet Outlook for Android\n________________________________\nFrom: {frm_name} <{frm_addr}>\n'
           f'Sent: {WDAY[fwd_t.weekday()]}, {MONTH[fwd_t.month - 1]} {fwd_t.day}, {fwd_t.year} {fwd_t.strftime("%-I:%M %p")}\n'
           f'To: {me}\nSubject: {subject}\n\n')
    return top + body, 'FW: '


def quoted(text):
    return '\n'.join('> ' + ln if ln else '>' for ln in text.strip().split('\n'))


def finalize(res, entity, kind, t, allow=None):
    """Renders a template result into (from, subject, body, tags)."""
    blocks = list(res['blocks'])
    tags = list(res.get('tags', []))
    country = entity['country']
    styles = allow or res.get('styles') or ['text', 'bullets', 'html', 'pdf', 'columns']
    weights = {'text': 30, 'bullets': 12, 'html': 30, 'pdf': 14, 'columns': 8, 'sms': 8}
    style = R.choices(styles, [weights[s] for s in styles])[0]
    tags.insert(0, style)
    lang = res.get('lang')
    if lang and R.random() < (0.3 if country == 'IN' else 0.35):
        tbl = HI if country == 'IN' else AR
        dears = tbl['dear'] if kind == 'ins' else [x for x in tbl['dear'] if 'पॉलिसी' not in x]
        extra = [dears[R.randrange(len(dears))]] + lang
        if R.random() < 0.5:
            blocks = [('raw', x) for x in extra] + [('raw', '')] + blocks
        else:
            blocks = blocks + [('raw', '')] + [('raw', x) for x in extra]
        tags.append('hi_en' if country == 'IN' else 'ar_en')
    if res.get('footer', True) and (entity.get('dom') or 'acct' in entity) and R.random() < 0.75:
        fl = footer_bank(entity) if 'acct' in entity else footer_ins(entity)
        auto = R.choice((HI if country == 'IN' else AR)['auto']) if R.random() < 0.3 else None
        blocks.append(('raw', ''))
        blocks.append(('raw', R.choice(['-' * 60, '_' * 48, '=' * 40, ''])))
        for x in fl:
            blocks.append(('raw', x))
            blocks.append(('raw', ''))
        if auto:
            blocks.append(('raw', auto))
        tags.append('long_footer')
    if style == 'html':
        body = render_html(blocks, entity['name'], R.random() < 0.3)
    else:
        body = render_text(blocks, style)
    frm = res.get('from_override') or entity['from']
    subject = res['subject']
    if res.get('forward_ok', True) and R.random() < 0.11:
        me = res.get('me_mail') or personal_mail(person())
        body, pre = forward(body, entity['name'], frm, subject, t, me, kind)
        subject = pre + subject
        frm = res.get('fwd_from') or personal_mail(person())
        tags.append('forward')
    return frm, subject, body, tags


# ---------------------------------------------------------------- catalog
def ins(name, aliases, country, dom, frm, kinds, pol, short=None, takaful=False):
    return dict(name=name, aliases=aliases, country=country, dom=dom, from_=frm, kinds=kinds,
                pol=pol, short=short or name.split()[0], takaful=takaful)


LIFE = ['life_term', 'life_savings']
INSURERS = [
    ins('Life Insurance Corporation of India', ['lic', 'life insurance corporation'], 'IN', 'licindia.in',
        'noreply@licindia.in', LIFE, 'n9', 'LIC'),
    ins('HDFC Life Insurance Company Limited', ['hdfc life'], 'IN', 'hdfclife.com', 'service@hdfclife.com', LIFE, 'n8',
        'HDFC Life'),
    ins('ICICI Prudential Life Insurance Co. Ltd.', ['icici prudential', 'icici pru'], 'IN', 'iciciprulife.com',
        'lifeline@iciciprulife.com', LIFE, 'n8', 'ICICI Prudential'),
    ins('Axis Max Life Insurance Limited', ['axis max life', 'max life'], 'IN', 'axismaxlife.com',
        'service.helpdesk@axismaxlife.com', LIFE, 'n9', 'Axis Max Life'),
    ins('Tata AIA Life Insurance Company Limited', ['tata aia'], 'IN', 'tataaia.com', 'customercare@tataaia.com', LIFE,
        'c10', 'Tata AIA'),
    ins('SBI Life Insurance Co. Ltd.', ['sbi life'], 'IN', 'sbilife.co.in', 'info@sbilife.co.in', LIFE, 'n11',
        'SBI Life'),
    ins('Kotak Mahindra Life Insurance Company Ltd.', ['kotak life', 'kotak mahindra life'], 'IN', 'kotaklife.com',
        'clientservicedesk@kotaklife.com', LIFE, 'n8', 'Kotak Life'),
    ins('Star Health and Allied Insurance Co. Ltd.', ['star health'], 'IN', 'starhealth.in',
        'renewals@starhealth.in', ['health'], 'star', 'Star Health'),
    ins('Niva Bupa Health Insurance Company Limited', ['niva bupa'], 'IN', 'nivabupa.com', 'customercare@nivabupa.com',
        ['health'], 'n11', 'Niva Bupa'),
    ins('Care Health Insurance Ltd.', ['care health'], 'IN', 'careinsurance.com', 'customerfirst@careinsurance.com',
        ['health'], 'n8', 'Care Health'),
    ins('HDFC ERGO General Insurance Company Limited', ['hdfc ergo'], 'IN', 'hdfcergo.com', 'care@hdfcergo.com',
        ['health', 'motor', 'home', 'travel'], 'n19', 'HDFC ERGO'),
    ins('ICICI Lombard General Insurance Company Limited', ['icici lombard'], 'IN', 'icicilombard.com',
        'customersupport@icicilombard.com', ['motor', 'health', 'travel', 'home'], 'lombard', 'ICICI Lombard'),
    ins('Bajaj Allianz General Insurance Co. Ltd.', ['bajaj allianz', 'bajaj general'], 'IN', 'bajajallianz.co.in',
        'bagichelp@bajajallianz.co.in', ['motor', 'health'], 'bajaj', 'Bajaj Allianz'),
    ins('Tata AIG General Insurance Company Limited', ['tata aig'], 'IN', 'tataaig.com', 'customersupport@tataaig.com',
        ['motor', 'travel', 'home'], 'n10', 'Tata AIG'),
    ins('The New India Assurance Co. Ltd.', ['new india assurance', 'new india'], 'IN', 'newindia.co.in',
        'noreply@newindia.co.in', ['health', 'motor'], 'n20', 'New India Assurance'),
    ins('United India Insurance Company Limited', ['united india'], 'IN', 'uiic.co.in', 'noreply@uiic.co.in',
        ['health'], 'n16', 'United India'),
    ins('The Oriental Insurance Company Limited', ['oriental insurance'], 'IN', 'orientalinsurance.co.in',
        'csd@orientalinsurance.co.in', ['health'], 'n15', 'Oriental Insurance'),
    ins('Go Digit General Insurance Ltd.', ['go digit', 'digit general'], 'IN', 'godigit.com', 'hello@godigit.com',
        ['motor'], 'd', 'Digit'),
    ins('Aditya Birla Health Insurance Co. Limited', ['aditya birla health', 'aditya birla'], 'IN',
        'adityabirlacapital.com', 'care.healthinsurance@adityabirlacapital.com', ['health'], 'n12', 'Aditya Birla Health'),
    ins('ManipalCigna Health Insurance Company Limited', ['manipalcigna', 'manipal cigna'], 'IN',
        'manipalcigna.com', 'customercare@manipalcigna.com', ['health'], 'n14', 'ManipalCigna'),
    # UAE
    ins('GIG Gulf', ['gig gulf', 'gulf insurance group'], 'AE', 'gig-gulf.com', 'motorrenewals@gig-gulf.com',
        ['health', 'motor', 'home', 'travel'], 'ae_slash', 'GIG Gulf'),
    ins('Orient Insurance PJSC', ['orient insurance'], 'AE', 'insuranceuae.com', 'noreply@insuranceuae.com',
        ['motor', 'health', 'home'], 'ae_orient', 'Orient'),
    ins('Sukoon Insurance PJSC', ['sukoon'], 'AE', 'sukoon.com', 'customercare@sukoon.com',
        ['motor', 'health', 'home', 'life_term'], 'ae_mot', 'Sukoon'),
    ins('National Health Insurance Company - Daman PJSC', ['daman', 'national health insurance'], 'AE',
        'damanhealth.ae', 'noreply@damanhealth.ae', ['health'], 'ae_num', 'Daman'),
    ins('Abu Dhabi National Insurance Company (ADNIC)', ['adnic', 'abu dhabi national insurance'], 'AE',
        'adnic.ae', 'customerservice@adnic.ae', ['motor', 'health', 'travel', 'home'], 'ae_slash', 'ADNIC'),
    ins('Salama Islamic Arab Insurance Company', ['salama'], 'AE', 'salama.ae', 'motor@salama.ae',
        ['motor', 'home'], 'ae_tkf', 'Salama', takaful=True),
    ins('Takaful Emarat Insurance PSC', ['takaful emarat'], 'AE', 'takafulemarat.com', 'cs@takafulemarat.com',
        ['health', 'life_term', 'life_savings'], 'ae_tkf', 'Takaful Emarat', takaful=True),
    ins('Dubai Insurance Company PSC', ['dubai insurance'], 'AE', 'dubins.ae', 'info@dubins.ae',
        ['health', 'motor'], 'ae_num', 'Dubai Insurance'),
    ins('Al Sagr National Insurance Company', ['al sagr'], 'AE', 'alsagrins.ae', 'motor@alsagrins.ae', ['motor'],
        'ae_mot', 'Al Sagr'),
    ins('Watania International Holding (Watania Takaful)', ['watania'], 'AE', 'watania.ae',
        'service@watania.ae', ['motor', 'home'], 'ae_tkf', 'Watania', takaful=True),
    ins('MetLife Alico (UAE)', ['metlife'], 'AE', 'metlife.ae', 'customer.service@metlife.ae', ['life_term'],
        'ae_num', 'MetLife'),
    ins('Zurich International Life Limited', ['zurich'], 'AE', 'zurich.ae', 'noreply@zurich.ae',
        ['life_savings', 'life_term'], 'ae_alpha', 'Zurich'),
    ins('Liva Insurance', ['liva'], 'AE', 'livainsurance.ae', 'motor.uae@livainsurance.com', ['motor', 'home'],
        'ae_mot', 'Liva'),
    ins('Emirates Insurance Company PSC', ['emirates insurance'], 'AE', 'eminsco.com', 'eic@eminsco.com',
        ['home', 'travel'], 'ae_slash', 'Emirates Insurance'),
    ins('Cigna Insurance Middle East S.A.L.', ['cigna'], 'AE', 'cignaglobal.ae', 'servicesme@cigna.com',
        ['health'], 'ae_alpha', 'Cigna'),
    ins('Abu Dhabi National Takaful Company PSC', ['abu dhabi national takaful', 'adnt'], 'AE', 'takaful.ae',
        'customer.care@takaful.ae', ['health', 'travel'], 'ae_tkf', 'ADNTC', takaful=True),
]
for _i in INSURERS:
    _i['from'] = _i.pop('from_')

TPA_IN = [('Medi Assist Insurance TPA Pvt. Ltd.', 'mediassist.in', 'claims'),
          ('MD India Health Insurance TPA Pvt. Ltd.', 'mdindia.com', 'cashless'),
          ('Paramount Health Services & Insurance TPA Pvt. Ltd.', 'paramounttpa.com', 'claims'),
          ('Health India Insurance TPA Services Pvt. Ltd.', 'healthindiatpa.com', 'claimsupport'),
          ('Vidal Health Insurance TPA Pvt. Ltd.', 'vidalhealthtpa.com', 'reimbursement'),
          ('Family Health Plan Insurance TPA Ltd.', 'fhpl.net', 'claims'),
          ('Raksha Health Insurance TPA Pvt. Ltd.', 'rakshatpa.com', 'claims')]
TPA_AE = [('NAS Administration Services', 'nasintl.com', 'claims.uae'),
          ('Nextcare Claims Management', 'nextcarehealth.com', 'reimbursement'),
          ('MedNet UAE', 'mednet-uae.com', 'claims'),
          ('FMC Network UAE', 'fmcnetwork.net', 'claims'),
          ('Neuron LLC', 'neuron.ae', 'memberservices'),
          ('Inayah TPA', 'inayah.ae', 'claims')]

PRODUCTS = {
    'IN': {
        'life_term': [('Term Shield Plus', True), ('Raksha Protect Secure', False), ('iSecure Life Cover', False),
                      ('Smart Term Protect', True), ('Click 2 Secure Term Plan', True)],
        'life_savings': [('Jeevan Samriddhi Endowment Plan', True), ('Assured Income Savings Plan', True),
                         ('Sampoorn Nivesh', False), ('Guaranteed Future Plus', False), ('Money Back Plus', True)],
        'health': [('Family Health Optima', True), ('Comprehensive Mediclaim Policy', True), ('ReAssure Shield', False),
                   ('Optima Secure Plus', False), ('Arogya Sanjeevani Policy', False), ('Health Companion Gold', True),
                   ('Super Top-up Health Booster', True)],
        'motor': [('Private Car Package Policy', True), ('Two Wheeler Comprehensive Policy', True),
                  ('Motor Comprehensive', True), ('Drive Assure Plus', False)],
        'travel': [('Overseas Travel Insurance - Single Trip', True), ('Globetrotter Plus', False),
                   ('Student Travel Elite', True)],
        'home': [('Home Shield Contents Insurance', True), ('Griha Suraksha', False),
                 ('Home Insurance - Structure and Contents', True)],
    },
    'AE': {
        'health': [('Enhanced Medical Plan', True), ('Essential Benefits Plan (Medical)', True),
                   ('Comprehensive Health Plan', True), ('Silver Network Plan', False), ('Premier Care', False)],
        'motor': [('Motor Comprehensive', True), ('Third Party Liability Motor', True), ('Agency Repair Plus', False),
                  ('Car Insurance - Comprehensive', True)],
        'home': [('Home Contents and Personal Belongings', True), ('Building and Contents Cover', False),
                 ('Home Insurance', True)],
        'travel': [('Travel Insurance - Worldwide', True), ('Schengen Travel Cover', True), ('Explorer Plus', False)],
        'life_term': [('Term Life Protector', True), ('Family Takaful Protection', False), ('Life Secure', False)],
        'life_savings': [('Savings Takaful Plan', True), ('Vista Lifetime Savings', True), ('Futura', False)],
    },
}


def product(insr, kind):
    name, named = R.choice(PRODUCTS[insr['country']][kind])
    return name, (kind if named else None)


def polno(insr, kind=None):
    f = insr['pol']
    if f.startswith('n'):
        return digits(int(f[1:]))
    if f == 'c10':
        return f'C{digits(9)}'
    if f == 'star':
        return f'P/{digits(6)}/01/{R.choice([2026, 2027])}/{digits(6)}'
    if f == 'lombard':
        return f'{R.choice(["3001", "4016", "3005"])}/{digits(9)}/{R.randint(10, 99)}/{digits(4)}'
    if f == 'bajaj':
        return f'OG-{R.choice([26, 27])}-{digits(4)}-{digits(4)}-{digits(8)}'
    if f == 'd':
        return f'D{digits(9)}'
    if f == 'ae_slash':
        return f'P/{R.randint(10, 99)}/2026/{digits(6)}'
    if f == 'ae_orient':
        return f'P{R.randint(10, 30)}/{R.randint(1, 9)}/{digits(4)}/26/{digits(6)}'
    if f == 'ae_mot':
        pre = {'motor': 'MOT', 'health': 'HLT', 'home': 'HOM', 'life_term': 'LIF'}.get(kind) or R.choice(['MOT', 'MTR', 'HLT', 'HOM'])
        return f'{pre}/{R.choice(["DXB", "AUH", "SHJ"])}/26/{digits(7)}'
    if f == 'ae_num':
        return digits(R.choice([8, 10, 12]))
    if f == 'ae_tkf':
        pre = {'motor': 'MOT', 'home': 'HM', 'health': 'MED', 'travel': 'TRV', 'life_term': 'FAM',
               'life_savings': 'FAM'}.get(kind) or R.choice(['MOT', 'HM', 'FAM', 'MED'])
        return f'TKF-{pre}-2026-{digits(6)}'
    if f == 'ae_alpha':
        return f'{R.choice("ZLMK")}{R.choice("ABCDEFGH")}{digits(5)}{R.choice("ABCDEFGHJK")}{digits(2)}'
    raise ValueError(f)


def ins_pick(country=None, kinds=None, exclude_takaful=False):
    pool = [i for i in INSURERS
            if (country is None or i['country'] == country)
            and (kinds is None or any(k in i['kinds'] for k in kinds))
            and not (exclude_takaful and i['takaful'])]
    return R.choice(pool)


def bank(name, aliases, country, frm, acct=14, corp=False, islamic=False, global_=False):
    return dict(name=name, aliases=aliases, country=country, from_=frm, acct=acct, corp=corp, islamic=islamic,
                global_=global_)


BANKS = [
    bank('State Bank of India', ['state bank of india', 'sbi'], 'IN', 'donotreply.sbiintouch@alerts.sbi.co.in', 11),
    bank('HDFC Bank', ['hdfc bank'], 'IN', 'alerts@hdfcbank.net', 14),
    bank('ICICI Bank', ['icici bank', 'icici'], 'IN', 'customernotification@icicibank.com', 12),
    bank('Axis Bank', ['axis bank', 'axis'], 'IN', 'alerts@axisbank.com', 15),
    bank('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'IN', 'bankalerts@kotak.com', 10),
    bank('Bank of Baroda', ['bank of baroda', 'baroda'], 'IN', 'bob.alerts@bankofbaroda.co.in', 14),
    bank('Punjab National Bank', ['punjab national bank', 'pnb'], 'IN', 'pnbalerts@pnb.co.in', 16),
    bank('Canara Bank', ['canara bank', 'canara'], 'IN', 'canarabank@canarabank.com', 13),
    bank('Union Bank of India', ['union bank of india', 'union bank'], 'IN', 'ubialerts@unionbankofindia.bank', 15),
    bank('IDFC FIRST Bank', ['idfc first', 'idfc'], 'IN', 'noreply@idfcfirstbank.com', 11),
    bank('IndusInd Bank', ['indusind'], 'IN', 'transactionalert@indusind.com', 12),
    bank('Federal Bank', ['federal bank'], 'IN', 'fedalerts@federalbank.co.in', 14),
    bank('South Indian Bank', ['south indian bank'], 'IN', 'sibalerts@sib.bank.in', 16),
    bank('AU Small Finance Bank', ['au small finance', 'au bank'], 'IN', 'customercare@aubank.in', 16),
    bank('Ujjivan Small Finance Bank', ['ujjivan'], 'IN', 'noreply@ujjivan.com', 15),
    bank('Equitas Small Finance Bank', ['equitas'], 'IN', 'alerts@equitasbank.com', 12),
    bank('Indian Overseas Bank', ['indian overseas bank', 'iob'], 'IN', 'iobalerts@iob.in', 15),
    bank('Suryoday Small Finance Bank', ['suryoday'], 'IN', 'customercare@suryodaybank.com', 14),
    bank('Bajaj Finance Limited', ['bajaj finance'], 'IN', 'fdservice@bajajfinserv.in', 11, corp=True),
    bank('Shriram Finance Limited', ['shriram finance', 'shriram'], 'IN', 'deposits@shriramfinance.in', 12, corp=True),
    bank('Mahindra & Mahindra Financial Services Ltd.', ['mahindra finance', 'mahindra & mahindra financial'], 'IN',
         'fd.care@mahindrafinance.com', 10, corp=True),
    bank('PNB Housing Finance Limited', ['pnb housing'], 'IN', 'deposits@pnbhousing.com', 12, corp=True),
    bank('Sundaram Finance Limited', ['sundaram finance'], 'IN', 'deposits@sundaramfinance.in', 9, corp=True),
    bank('LIC Housing Finance Ltd.', ['lic housing finance', 'lic hfl'], 'IN', 'deposits@lichousing.com', 10, corp=True),
    bank('Emirates NBD', ['emirates nbd', 'enbd'], 'AE', 'noreply@emiratesnbd.com', 13),
    bank('Abu Dhabi Commercial Bank', ['abu dhabi commercial bank', 'adcb'], 'AE', 'adcbalerts@adcb.com', 12),
    bank('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'AE', 'noreply@bankfab.com', 14),
    bank('Mashreq', ['mashreq'], 'AE', 'mashreqalerts@mashreq.com', 12),
    bank('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'AE', 'alerts@dib.ae', 15, islamic=True),
    bank('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'AE', 'adib.alerts@adib.ae', 9, islamic=True),
    bank('RAKBANK', ['rakbank', 'national bank of ras al khaimah'], 'AE', 'customer.service@rakbank.ae', 13),
    bank('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'AE', 'alerts@cbd.ae', 12),
    bank('Emirates Islamic', ['emirates islamic'], 'AE', 'noreply@emiratesislamic.ae', 13, islamic=True),
    bank('National Bank of Fujairah', ['national bank of fujairah', 'nbf'], 'AE', 'nbfalerts@nbf.ae', 12),
    bank('Sharjah Islamic Bank', ['sharjah islamic bank'], 'AE', 'alerts@sib.ae', 13, islamic=True),
    bank('HSBC', ['hsbc'], 'AE', 'hsbc@notification.hsbc.ae', 12, global_=True),
    bank('Standard Chartered', ['standard chartered'], 'AE', 'alerts@sc.com', 11, global_=True),
]
for _b in BANKS:
    _b['from'] = _b.pop('from_')


def bank_pick(country=None, corp=None, islamic=None, global_=None):
    pool = [b for b in BANKS
            if (country is None or b['country'] == country)
            and (corp is None or b['corp'] == corp)
            and (islamic is None or b['islamic'] == islamic)
            and (global_ is None or b['global_'] == global_)]
    return R.choice(pool)


def acctno(b):
    if b['corp'] and R.random() < 0.4:
        return f'FD{digits(b["acct"] - 2)}'
    return digits(b['acct'])


# ---------------------------------------------------------------- insurance positives
def E(kind, insr, **kw):
    e = {'kind': kind, 'insurer': insr['name'], 'insurer_aliases': insr['aliases']}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


def cur_of(insr):
    return 'INR' if insr['country'] == 'IN' else 'AED'


def prem_for(insr, kind):
    c = insr['country']
    if c == 'IN':
        lo, hi = {'life_term': (9000, 38000), 'life_savings': (24000, 150000), 'health': (8500, 68000),
                  'motor': (2600, 29000), 'travel': (900, 9000), 'home': (1800, 12000)}[kind]
    else:
        lo, hi = {'life_term': (900, 6500), 'life_savings': (6000, 36000), 'health': (700, 19000),
                  'motor': (1100, 6900), 'travel': (45, 480), 'home': (280, 1600)}[kind]
    return amt(lo, hi, cur_of(insr), cents=0.45)


def si_for(insr, kind):
    if insr['country'] == 'IN':
        if kind.startswith('life'):
            return R.choice([2500000, 5000000, 7500000, 10000000, 20000000]) * 100
        if kind == 'motor':
            return R.randint(180, 1500) * 100000
        return R.choice([300000, 500000, 1000000, 1500000, 2500000, 5000000]) * 100
    if kind.startswith('life'):
        return R.choice([500000, 750000, 1000000, 1500000, 2000000]) * 100
    if kind == 'motor':
        return R.randint(30, 260) * 100000
    if kind == 'home':
        return R.choice([75000, 100000, 150000, 250000]) * 100
    return R.choice([150000, 250000, 500000, 1000000]) * 100


def show_pol(pol):
    return pol if R.random() < 0.75 else mask(pol)


def vehicle(country):
    if country == 'IN':
        return (f'{R.choice(["MH", "KA", "TN", "KL", "DL", "GJ"])} {R.randint(1, 50):02d} '
                f'{R.choice("ABCDEFGHJKLMNPRSTUVWXYZ")}{R.choice("ABCDEFGHJKLMNPRSTUVWXYZ")} {R.randint(1000, 9999)}',
                R.choice(['Maruti Suzuki Baleno Zeta', 'Hyundai Creta SX', 'Tata Nexon XZ+', 'Honda City VX',
                          'Kia Seltos HTX', 'Honda Activa 6G']))
    return (f'{R.choice(["Dubai", "Abu Dhabi", "Sharjah"])} {R.choice("ABCDEFGHIJKLMNOPQRS")} {R.randint(10000, 99999)}',
            R.choice(['Toyota Land Cruiser GXR 2022', 'Nissan Patrol LE 2023', 'Mitsubishi Pajero 2021',
                      'Toyota Corolla 2024', 'Kia Sportage 2023', 'Hyundai Tucson 2022', 'Tesla Model Y 2024']))


def gst_break(F, prem, insr):
    """Net + tax = total premium lines; returns kv rows (label total)."""
    rate = 18 if insr['country'] == 'IN' else 5
    net = round(prem * 100 / (100 + rate))
    tax = prem - net
    tname = 'GST @18%' if rate == 18 else R.choice(['VAT 5%', 'VAT @ 5%', 'Value Added Tax (5%)'])
    tot = R.choice(['Total Premium', 'Total Amount Payable', 'Gross Premium (incl. tax)', 'Total premium payable'])
    return [(R.choice(['Net Premium', 'Premium (excl. tax)', 'Basic premium']), F.m(net)), (tname, F.m(tax)), (tot, F.m(prem))]


# ---- renewal_due
def t_rd_life_due(ctx):
    insr = ins_pick(kinds=LIFE, country=ctx.get('country'))
    F = Fmt(cur_of(insr))
    t = ctx['t']
    due = t.date() + TD(R.randint(6, 40))
    kind = R.choice([k for k in insr['kinds'] if k in LIFE])
    prod, pk = product(insr, kind)
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    mode = R.choice(['Yearly', 'Half-Yearly', 'Quarterly', 'Annual', 'Yly'])
    grace = due + TD(30)
    sa = si_for(insr, kind) if R.random() < 0.5 else None
    name = person()
    dlabel = R.choice(['Premium Due Date', 'Due Date (FUP)', 'Next Due Date', 'Due on', 'Renewal Due Date'])
    plabel = R.choice(['Premium Amount', 'Premium Due (incl. GST)', 'Installment Premium', 'Renewal Premium',
                       'Amount Payable']) if insr['country'] == 'IN' else R.choice(['Premium Amount', 'Amount due', 'Regular premium'])
    kv = [('Policy No.', show_pol(pol)), ('Plan Name', prod), ('Mode of Payment', mode), (dlabel, F.d(due)),
          (plabel, F.m(prem))]
    if sa:
        kv.append(('Sum Assured', F.m(sa)))
    kv.append(('Last date without late fee', F.d(grace)))
    if R.random() < 0.5:
        kv.insert(0, ('Policyholder', name))
    blocks = [('p', f'Dear {R.choice(["Mr.", "Ms.", ""])} {name},'.replace('  ', ' ')),
              ('p', R.choice(['This is a gentle reminder that the renewal premium for your policy is falling due. '
                              'Paying on time keeps your life cover and all benefits active.',
                              'Your next premium is due shortly. Please find the details below.',
                              'We wish to remind you that the premium under your policy will fall due as per details below.'])),
              ('kv', kv),
              ('p', R.choice(['Pay instantly through UPI, net banking, our mobile app or at any branch. Kindly ignore '
                              'this reminder if you have already paid.',
                              'Set up auto debit (e-NACH / standing instruction) and never miss a premium. Please '
                              'disregard if payment has been made.']))]
    subject = R.choice([f'Premium Due Intimation - Policy No. {show_pol(pol)}', f'Renewal premium reminder | {prod}',
                        f'Your premium is due on {F.d(due)}', f'Reminder: premium due for policy {mask(pol)}',
                        'Premium due reminder'])
    lang = [HI['due'].format(pol=pol, amt=F.m(prem), date=F.d(due))] if insr['country'] == 'IN' else [AR['renew']]
    return dict(entity=insr, subject=subject, blocks=blocks, lang=lang, tags=['life_due'],
                expect=E('renewal_due', insr, policy_kind=pk, renews_on=iso(due), premium_minor=prem,
                         currency=F.cur, sum_insured_minor=sa, policy_last4=last4(pol)))


def t_rd_general_expiry(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    insr = ins_pick(country=country, kinds=['health', 'motor', 'home'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor', 'home')])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    exp = t.date() + TD(R.randint(8, 45))
    prod, pk = product(insr, kind)
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    name = person()
    kv = [('Policy Number', show_pol(pol)), ('Product', prod)]
    if kind == 'motor':
        reg, mdl = vehicle(country)
        kv += [('Vehicle', mdl), ('Registration No.', reg)]
    elif kind == 'health':
        kv.append(('Insured Members', R.choice(['Self, Spouse', 'Self, Spouse, Son', 'Self', 'Self, Spouse, 2 Children'])))
    kv.append((R.choice(['Policy Expiry Date', 'Expiry Date', 'Policy End Date', 'Valid till']), F.d(exp)))
    breakup = R.random() < 0.45
    if breakup:
        kv += gst_break(F, prem, insr)
    else:
        kv.append((R.choice(['Renewal Premium (incl. GST)' if country == 'IN' else 'Renewal Premium (incl. VAT)',
                             'Renewal Premium', 'Premium payable']), F.m(prem)))
    si = None
    if R.random() < 0.55:
        si = si_for(insr, kind)
        if kind == 'motor':
            kv.append(('IDV / Sum Insured', F.m(si)))
        elif country == 'IN' and R.random() < 0.4:
            kv.append(('Sum Insured', lakh_words(si)))
        else:
            kv.append(('Sum Insured', F.m(si)))
    if kind == 'motor':
        kv.append(('No Claim Bonus', R.choice(['20%', '25%', '35%', '45%', '50%', '5 years claim free'])))
    elif kind == 'health' and country == 'IN':
        kv.append(('Cumulative Bonus', F.m(R.choice([50000, 100000, 250000]) * 100)))
    blocks = [('p', f'Dear {name},'),
              ('p', R.choice([f'Your {prod} is due for renewal. Renew before the expiry date to stay protected without a break.',
                              'Your policy is about to expire. Renew today to continue enjoying uninterrupted cover.',
                              'Renew on time and keep your benefits, including waiting period credit and bonus.'])),
              ('kv', kv),
              ('p', R.choice(['Renew online in 2 minutes. If you have already renewed, please ignore this message.',
                              'A break in cover may require a fresh inspection or reset waiting periods.',
                              'Our renewal team will be happy to assist you with any change in members or cover.']))]
    subject = R.choice([f'Renewal Notice - Policy {show_pol(pol)} expires on {F.d(exp)}',
                        f'Your {prod} expires soon - renew now', f'Renewal reminder for policy no. {pol}',
                        f'Action needed: {kind} policy renewal' if pk else 'Action needed: policy renewal',
                        'Your policy is expiring'])
    lang = [AR['renew'], AR['polno'].format(pol=pol)] if country == 'AE' else [HI['due'].format(pol=pol, amt=F.m(prem), date=F.d(exp))]
    pk2 = pk or (kind if f'{kind} policy' in subject else None)
    return dict(entity=insr, subject=subject, blocks=blocks, lang=lang, tags=['expiry', kind],
                expect=E('renewal_due', insr, policy_kind=pk2, renews_on=iso(exp), premium_minor=prem,
                         currency=F.cur, sum_insured_minor=si, policy_last4=last4(pol)))


def t_rd_takaful(ctx):
    insr = R.choice([i for i in INSURERS if i['takaful']])
    kind = R.choice(insr['kinds'])
    F = Fmt('AED')
    t = ctx['t']
    due = t.date() + TD(R.randint(5, 35))
    prod, pk = product(insr, kind)
    contrib = prem_for(insr, kind)
    pol = polno(insr, kind)
    name = person()
    kv = [('Certificate / Policy No.', pol), ('Plan', prod), ('Contribution due date', F.d(due)),
          ('Annual contribution (incl. VAT)', F.m(contrib)), ('Participant', name)]
    blocks = [('p', f'Dear Participant,'),
              ('p', 'Your takaful contribution is due. Under takaful, contributions are pooled in the participants\' '
                    'risk fund and any surplus may be shared in line with Sharia principles.'),
              ('kv', kv),
              ('p', 'You can pay by card on our website or by bank transfer quoting your certificate number.')]
    subject = R.choice([f'Contribution due - {pol}', 'Your takaful contribution is due', f'Renewal of {prod}'])
    return dict(entity=insr, subject=subject, blocks=blocks, lang=[AR['renew']], tags=['takaful', 'contribution'],
                expect=E('renewal_due', insr, policy_kind=pk, renews_on=iso(due), premium_minor=contrib,
                         currency='AED', policy_last4=last4(pol)))


def t_rd_grace(ctx):
    insr = ins_pick(country='IN', kinds=LIFE)
    F = Fmt('INR')
    t = ctx['t']
    due = t.date() - TD(R.randint(5, 25))
    grace = due + TD(30)
    prem = prem_for(insr, 'life_savings')
    pol = polno(insr)
    blocks = [('p', 'Dear Policyholder,'),
              ('p', f'The premium of {F.m(prem)} due on {F.d(due)} under policy number {pol} has not been received '
                    f'yet. Your policy is now in the grace period, which ends on {F.d(grace)}.'),
              ('p', 'Please pay before the grace period ends so that your policy does not lapse. A lapsed policy may '
                    'need medical evidence and interest to be revived.')]
    subject = R.choice(['Grace period reminder', f'Premium unpaid - policy {mask(pol)}', 'Your policy is in grace period'])
    return dict(entity=insr, subject=subject, blocks=blocks, lang=[HI['due'].format(pol=pol, amt=F.m(prem), date=F.d(due))],
                tags=['grace'], styles=['text', 'html', 'bullets'],
                expect=E('renewal_due', insr, renews_on=iso(due), premium_minor=prem, currency='INR',
                         policy_last4=last4(pol)))


def t_rd_lapse_revival(ctx):
    insr = ins_pick(kinds=LIFE, country=ctx.get('country'))
    F = Fmt(cur_of(insr))
    t = ctx['t']
    due = t.date() - TD(R.randint(60, 200))
    pol = polno(insr)
    arrears = prem_for(insr, 'life_savings') * R.randint(1, 3)
    interest = amt(300, 4000, F.cur)
    blocks = [('p', f'Dear {person()},'),
              ('p', f'We regret to inform you that policy {pol} has lapsed as the premium due on {F.d(due)} was not paid '
                    f'within the grace period.'),
              ('p', 'You can still revive the policy and restore your cover. Revival is possible within five years '
                    'from the date of the first unpaid premium, subject to good health.'),
              ('kv', [('Arrears of premium', F.m(arrears)), ('Interest for late payment', F.m(interest)),
                      ('Total revival amount', F.m(arrears + interest))]),
              ('p', 'Revive online or visit your nearest branch. Our team will guide you through the revival requirements.')]
    subject = R.choice([f'Policy {mask(pol)} lapsed - revive now', 'Your policy has lapsed: revival options',
                        'Restore your life cover today'])
    return dict(entity=insr, subject=subject, blocks=blocks, tags=['lapse_revival'],
                expect=E('renewal_due', insr, kind_alt='policy_ended', policy_last4=last4(pol)))


def t_rd_sms(ctx):
    insr = ins_pick(country='IN', kinds=LIFE + ['health'])
    F = Fmt('INR', mstyle=R.choice(['Rs.{}', 'Rs {}', 'INR {}']))
    t = ctx['t']
    due = t.date() + TD(R.randint(4, 30))
    prem = prem_for(insr, 'life_term' if 'life_term' in insr['kinds'] else 'health')
    pol = polno(insr)
    mp = mask(pol)
    txt = R.choice([
        f'Dear Customer, premium of {F.m(prem)} for Policy No.{mp} is due on {F.d(due)}. Pay via UPI or the '
        f'app to keep your cover active. Ignore if already paid. -{insr["short"]}',
        f'Premium Due: {F.m(prem)} | Policy {mp} | Due date {F.d(due)}. Pay now at https://{insr["dom"]}/pay '
        f'- Team {insr["short"]}'])
    blocks = [('p', txt)]
    return dict(entity=insr, subject=R.choice(['Premium Due Alert', f'{insr["short"]}: premium due', 'Payment reminder']),
                blocks=blocks, tags=['sms_style'], styles=['text'], footer=R.random() < 0.5,
                expect=E('renewal_due', insr, renews_on=iso(due), premium_minor=prem, currency='INR',
                         policy_last4=last4(pol)))


BROKERS_AE = [('Policybazaar Insurance Brokers', 'renewals@policybazaar.ae'),
              ('InsuranceMarket.ae', 'renewals@insurancemarket.ae'),
              ('Lifecare International Insurance Brokers', 'renewals@lifecare.ae'),
              ('Nexus Insurance Brokers', 'service@nexusadvice.com')]


def t_rd_broker(ctx):
    insr = ins_pick(country='AE', kinds=['motor', 'home', 'health'])
    kind = R.choice([k for k in insr['kinds'] if k in ('motor', 'home', 'health')])
    bname, baddr = R.choice(BROKERS_AE)
    F = Fmt('AED')
    t = ctx['t']
    exp = t.date() + TD(R.randint(10, 40))
    prod, pk = product(insr, kind)
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    kv = [('Insurer', insr['name']), ('Policy number', pol), ('Cover', prod), ('Expiry date', F.d(exp)),
          ('Renewal premium incl. VAT', F.m(prem))]
    blocks = [('p', f'Hi {person().split()[0]},'),
              ('p', f'Your {insr["short"]} policy arranged through {bname} is coming up for renewal. Your insurer has '
                    'offered the renewal terms below.'),
              ('kv', kv),
              ('p', 'Reply to this e-mail or click Renew in your account to confirm. We also compared other insurers '
                    'for you; ask us if you would like to see the options.'),
              ('raw', f'{bname} | Regulated by the Central Bank of the UAE | Licence No. {R.randint(20, 300)}')]
    return dict(entity=insr, subject=R.choice([f'Renewal terms: {prod}', f'Your {insr["short"]} renewal is ready',
                                               f'Policy {pol} renewal']),
                blocks=blocks, from_override=baddr, tags=['broker', kind],
                expect=E('renewal_due', insr, policy_kind=pk, renews_on=iso(exp), premium_minor=prem,
                         currency='AED', policy_last4=last4(pol)))


def t_rd_subject_only(ctx):
    insr = ins_pick(country=ctx.get('country'))
    F = Fmt(cur_of(insr))
    t = ctx['t']
    due = t.date() + TD(R.randint(6, 30))
    kind = R.choice(insr['kinds'])
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    subject = R.choice([f'Renewal due | Policy {pol} | Premium {F.m(prem)} | Due {F.d(due)}',
                        f'Premium {F.m(prem)} due on {F.d(due)} for policy {pol}'])
    blocks = [('p', 'Dear Customer,'), ('p', R.choice(['Please find attached your renewal notice.',
                                                        'Kindly refer to the attachment for details.',
                                                        'Your renewal notice is attached for your reference.'])),
              ('p', 'This is a system generated mail. Please do not reply.')]
    return dict(entity=insr, subject=subject, blocks=blocks, tags=['subject_only'], styles=['text', 'html'],
                forward_ok=False,
                expect=E('renewal_due', insr, renews_on=iso(due), premium_minor=prem, currency=F.cur,
                         policy_last4=last4(pol)))


def t_rd_quoted(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=['health', 'motor'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor')])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    exp = t.date() + TD(R.randint(10, 40))
    prem = prem_for(insr, kind)
    old = prem - amt(400, 3000, F.cur, cents=0)
    pol = polno(insr, kind)
    name = person()
    me = personal_mail(name)
    top = (f'Dear {name},\n\nThank you for writing to us. Your policy {pol} is due for renewal on {F.d(exp)}. The '
           f'renewal premium is {F.m(prem)}, which includes the revised rates for your age band.\n\nYou can renew online '
           f'using the link in your renewal notice.\n\nWarm regards,\nCustomer Service Team\n{insr["short"]}')
    q = (f'On {mail_date(t - TD(days=2))}, {name} <{me}> wrote:\n'
         + quoted(f'Hello,\nI got a message that my policy is up for renewal. When is it due and what is the amount? '
                  f'Last year I paid {F.m(old)}.\nThanks,\n{name.split()[0]}'))
    blocks = [('raw', top), ('raw', ''), ('raw', q)]
    return dict(entity=insr, subject=f'Re: Renewal query - policy {pol}', blocks=blocks, tags=['quoted_reply'],
                styles=['text'], footer=True, forward_ok=False,
                expect=E('renewal_due', insr, renews_on=iso(exp), premium_minor=prem, currency=F.cur,
                         policy_last4=last4(pol)))


def t_rd_no_year(ctx):
    insr = ins_pick(country='IN', kinds=LIFE)
    F = Fmt('INR')
    t = dt.datetime(2026, 12, R.randint(10, 20), R.randint(8, 20), R.randint(0, 59))
    ctx['t'] = t
    due = D(2027, 1, R.randint(3, 25))
    prem = prem_for(insr, 'life_term')
    pol = polno(insr)
    dtxt = R.choice([f'{ordinal(due.day)} Jan', f'{due.day} January', f'{due.day:02d}-Jan'])
    blocks = [('p', 'Dear Customer,'),
              ('p', f'Your premium of {F.m(prem)} for policy {pol} is due on {dtxt}. Please keep sufficient balance '
                    'in your account for the auto debit.'),
              ('p', 'Thank you for choosing us.')]
    return dict(entity=insr, subject='Upcoming premium auto debit', blocks=blocks, tags=['no_year'],
                styles=['text', 'html'],
                expect=E('renewal_due', insr, renews_on=iso(due), premium_minor=prem, currency='INR',
                         policy_last4=last4(pol)))


def t_rd_multi(ctx):
    insr = ins_pick(country='IN', kinds=LIFE)
    F = Fmt('INR')
    t = ctx['t']
    rows = []
    first = None
    for i in range(R.randint(2, 3)):
        due = t.date() + TD(R.randint(5, 40))
        prem = prem_for(insr, 'life_savings')
        pol = polno(insr)
        rows.append([str(i + 1), pol, F.d(due), F.n(prem)])
        if first is None:
            first = (due, prem, pol)
    blocks = [('p', 'Dear Customer,'),
              ('p', 'The following policies held by you have premiums falling due:'),
              ('table', ['Sr.', 'Policy No.', 'Due Date', 'Premium (Rs.)'], rows),
              ('p', 'Pay all your premiums in one go from the customer portal.')]
    due, prem, pol = first
    return dict(entity=insr, subject='Premium due for your policies', blocks=blocks, tags=['multi_policy'],
                styles=['text', 'html', 'pdf'],
                expect=E('renewal_due', insr, renews_on=iso(due), premium_minor=prem, currency='INR',
                         policy_last4=last4(pol)))


# ---- premium_paid
NUM_WORDS = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve',
             'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen']
TENS = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety']


def words_99(n):
    return NUM_WORDS[n] if n < 20 else (TENS[n // 10] + (' ' + NUM_WORDS[n % 10] if n % 10 else ''))


def words_999(n):
    h, r = divmod(n, 100)
    return ((NUM_WORDS[h] + ' Hundred' + (' ' if r else '')) if h else '') + (words_99(r) if r else '')


def rupee_words(minor):
    r, p = divmod(minor, 100)
    parts = []
    cr, r = divmod(r, 10000000)
    lk_, r = divmod(r, 100000)
    th, r = divmod(r, 1000)
    if cr:
        parts.append(words_99(cr) + ' Crore')
    if lk_:
        parts.append(words_99(lk_) + ' Lakh')
    if th:
        parts.append(words_99(th) + ' Thousand')
    if r:
        parts.append(words_999(r))
    s = 'Rupees ' + ' '.join(parts)
    if p:
        s += f' and {words_99(p)} Paise'
    return s + ' Only'


def t_pp_receipt(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=LIFE)
    F = Fmt(cur_of(insr))
    t = ctx['t']
    paid = t.date() - TD(R.randint(0, 3))
    kind = R.choice([k for k in insr['kinds'] if k in LIFE])
    prod, pk = product(insr, kind)
    prem = prem_for(insr, kind)
    late = amt(50, 900, F.cur, cents=0.5) if R.random() < 0.25 else 0
    total = prem + late
    pol = polno(insr, kind)
    nxt = None
    mode = R.choice(['Yearly', 'Half-Yearly', 'Quarterly'])
    if R.random() < 0.6:
        months = {'Yearly': 12, 'Half-Yearly': 6, 'Quarterly': 3}[mode]
        m = paid.month - 1 + months
        nxt = D(paid.year + m // 12, m % 12 + 1, min(paid.day, 28))
    kv = [(R.choice(['Receipt No.', 'Receipt Number', 'Transaction Ref.']), f'{R.choice(["RC", "R", "TXN"])}{digits(10)}'),
          ('Policy No.', show_pol(pol)), ('Plan', prod), ('Mode', mode)]
    if late:
        kv += [('Premium', F.m(prem)), ('Late fee / interest', F.m(late)), ('Total amount received', F.m(total))]
    else:
        kv.append((R.choice(['Premium Amount Received', 'Amount Paid', 'Premium received (incl. GST)' if F.cur == 'INR'
                             else 'Premium received (incl. VAT)', 'Total Premium Paid']), F.m(total)))
    if F.cur == 'INR' and R.random() < 0.45:
        kv.append(('Amount in words', rupee_words(total)))
    kv.append((R.choice(['Date of Payment', 'Payment Date', 'Receipt Date', 'Date of receipt']), F.d(paid)))
    kv.append(('Payment mode', R.choice(['UPI', 'Net Banking', 'Credit Card', 'e-NACH', 'Debit Card', 'Cheque'])))
    if nxt:
        kv.append((R.choice(['Next Due Date', 'Next premium due on', 'Next Due']), F.d(nxt)))
    blocks = [('p', f'Dear {person()},'),
              ('p', R.choice(['Thank you for your premium payment. We acknowledge receipt as per details below.',
                              'We have received your renewal premium. Your policy continues to be in force.',
                              'Your payment has been successfully credited to your policy.'])),
              ('kv', kv),
              ('p', R.choice(['This receipt can be used for claiming tax benefits as per prevailing tax laws.',
                              'Please retain this receipt for your records.', 'Premium paid is eligible for tax benefit '
                              'as per applicable law.']))]
    subject = R.choice([f'Premium Paid Acknowledgement - {show_pol(pol)}', 'Renewal Premium Receipt',
                        f'Payment received for policy {mask(pol)}', 'Thank you for your premium payment'])
    lang = [HI['paid'].format(pol=pol, amt=F.m(total))] if F.cur == 'INR' else [AR['paid']]
    return dict(entity=insr, subject=subject, blocks=blocks, lang=lang, tags=['receipt', 'late_fee' if late else 'plain'],
                expect=E('premium_paid', insr, policy_kind=pk, paid_on=iso(paid), premium_minor=total, currency=F.cur,
                         renews_on=iso(nxt) if nxt else None, policy_last4=last4(pol)))


def t_pp_autodebit(ctx):
    insr = ins_pick(country=ctx.get('country'))
    F = Fmt(cur_of(insr))
    t = ctx['t']
    paid = t.date() - TD(R.randint(0, 2))
    kind = R.choice(insr['kinds'])
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    acct = digits(12)
    how = R.choice(['e-NACH mandate', 'auto debit', 'standing instruction on your credit card',
                    'ECS mandate', 'direct debit'])
    src = (f'bank account ending {acct[-4:]}' if 'card' not in how else f'card ending {digits(4)}')
    txt = (f'We have successfully collected the renewal premium of {F.m(prem)} for policy {pol} through {how} from '
           f'your {src} on {F.d(paid)}.')
    blocks = [('p', 'Dear Customer,'), ('p', txt),
              ('p', 'Your policy remains in force. The premium receipt is available in your customer portal.')]
    if R.random() < 0.5:
        blocks.insert(2, ('kv', [('Policy number', pol), ('Amount debited', F.m(prem)), ('Debit date', F.d(paid)),
                                  ('Mandate ID', f'{R.choice(["UMRN", "MD"])}{digits(14)}')]))
    return dict(entity=insr, subject=R.choice(['Premium collected successfully', 'Auto debit successful',
                                               f'Renewal premium received - {mask(pol)}']),
                blocks=blocks, lang=[AR['paid']] if F.cur == 'AED' else [HI['paid'].format(pol=pol, amt=F.m(prem))],
                tags=['autodebit'],
                expect=E('premium_paid', insr, paid_on=iso(paid), premium_minor=prem, currency=F.cur,
                         policy_last4=last4(pol)))


def t_pp_online(ctx):
    insr = ins_pick(country='IN', kinds=['health', 'motor', 'travel', 'home'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor', 'travel', 'home')])
    F = Fmt('INR')
    t = ctx['t']
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    prod, pk = product(insr, kind)
    ts = f'{fdate(t.date(), R.choice(["dmy_dash", "dmy_slash", "DMY_UPPER"]))} {t.strftime("%H:%M:%S")}'
    kv = [('Transaction ID', f'{R.choice(["PAY", "TXN", "BD"])}{digits(12)}'), ('Policy No.', pol),
          ('Product', prod), ('Amount Paid', F.m(prem)), ('Date & Time', ts),
          ('Payment Status', R.choice(['Success', 'SUCCESS', 'Successful']))]
    blocks = [('h', 'Payment Successful!'),
              ('p', f'Thank you, {person().split()[0]}. We have received your payment for the renewal of your policy.'),
              ('kv', kv),
              ('p', 'Your renewed policy document will be sent to your registered e-mail ID within 24 hours.')]
    return dict(entity=insr, subject=R.choice(['Payment successful', 'Payment confirmation',
                                               f'We received your payment of {F.m(prem)}']),
                blocks=blocks, tags=['online_payment', kind],
                expect=E('premium_paid', insr, policy_kind=pk, paid_on=iso(t.date()), premium_minor=prem,
                         currency='INR', policy_last4=last4(pol)))


def t_pp_tax_invoice(ctx):
    insr = ins_pick(country='AE', kinds=['motor', 'health', 'home', 'travel'])
    kind = R.choice([k for k in insr['kinds'] if k in ('motor', 'health', 'home', 'travel')])
    F = Fmt('AED')
    t = ctx['t']
    paid = t.date() - TD(R.randint(0, 2))
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    prod, pk = product(insr, kind)
    kv = [('Tax Invoice No.', f'INV-{digits(8)}'), ('Invoice date', F.d(paid)),
          ('Supplier TRN', f'100{digits(12)}'), ('Policy number', pol), ('Description', f'{prod} - renewal')]
    kv += gst_break(F, prem, insr)
    kv += [('Payment status', f'Paid on {F.d(paid)}'), ('Paid by', R.choice(['Card ending ' + digits(4), 'Bank transfer']))]
    blocks = [('h', 'TAX INVOICE / PAYMENT RECEIPT'),
              ('p', 'Thank you for your payment. Please find your tax invoice below.'),
              ('kv', kv)]
    return dict(entity=insr, subject=R.choice([f'Tax invoice and receipt - {pol}', 'Your payment receipt',
                                               'Tax Invoice']),
                blocks=blocks, lang=[AR['paid']], tags=['tax_invoice', kind],
                expect=E('premium_paid', insr, policy_kind=pk, paid_on=iso(paid), premium_minor=prem,
                         currency='AED', policy_last4=last4(pol)))


def t_pp_takaful(ctx):
    insr = R.choice([i for i in INSURERS if i['takaful']])
    F = Fmt('AED')
    t = ctx['t']
    paid = t.date() - TD(R.randint(0, 3))
    kind = R.choice(insr['kinds'])
    contrib = prem_for(insr, kind)
    pol = polno(insr, kind)
    txt = (f'We acknowledge with thanks the receipt of your contribution of {F.m(contrib)} towards takaful '
           f'certificate {pol} on {F.d(paid)}. May your family stay protected.')
    blocks = [('p', 'Dear Participant,'), ('p', txt),
              ('p', 'Your certificate remains active. A copy of the receipt is available in the member portal.')]
    return dict(entity=insr, subject=R.choice(['Contribution received', 'Receipt of takaful contribution']),
                blocks=blocks, lang=[AR['paid']], tags=['takaful', 'contribution'],
                expect=E('premium_paid', insr, paid_on=iso(paid), premium_minor=contrib, currency='AED',
                         policy_last4=last4(pol)))


def t_pp_subject_only(ctx):
    insr = ins_pick(country=ctx.get('country'))
    F = Fmt(cur_of(insr))
    t = ctx['t']
    paid = t.date() - TD(R.randint(0, 2))
    prem = prem_for(insr, R.choice(insr['kinds']))
    pol = polno(insr)
    subject = R.choice([f'Premium of {F.m(prem)} received for Policy {pol} on {F.d(paid)}',
                        f'Payment received: {F.m(prem)} premium | Policy {pol} | {F.d(paid)}'])
    blocks = [('p', 'Dear Customer,'), ('p', 'Please find attached the premium receipt.'),
              ('p', 'Regards,'), ('p', f'Team {insr["short"]}')]
    return dict(entity=insr, subject=subject, blocks=blocks, tags=['subject_only'], styles=['text', 'html'],
                forward_ok=False,
                expect=E('premium_paid', insr, paid_on=iso(paid), premium_minor=prem, currency=F.cur,
                         policy_last4=last4(pol)))


def t_pp_pdf_columns(ctx):
    insr = ins_pick(country='IN', kinds=['health', 'motor'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor')])
    F = Fmt('INR')
    t = ctx['t']
    paid = t.date() - TD(R.randint(0, 4))
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    net = round(prem * 100 / 118)
    cg = (prem - net) // 2
    sg = prem - net - cg
    rows = [['Policy Number', 'Receipt Date', 'Net Premium', 'CGST 9%', 'SGST 9%', 'Total (Rs.)'],
            [pol, fdate(paid, 'dmy_slash'), F.n(net, dec=True), F.n(cg, dec=True), F.n(sg, dec=True), F.n(prem, dec=True)]]
    blocks = [('h', 'PREMIUM RECEIPT'),
              ('p', f'Received with thanks from {person()} the premium towards the policy below.'),
              ('table', rows[0], [rows[1]]),
              ('p', f'Mode of payment: {R.choice(["Online", "UPI", "NEFT"])}. Subject to realisation.')]
    return dict(entity=insr, subject=R.choice(['Premium receipt', f'Receipt for policy {pol}']), blocks=blocks,
                tags=['table_receipt', 'cgst_sgst'], styles=['pdf', 'text', 'html'],
                expect=E('premium_paid', insr, paid_on=iso(paid), premium_minor=prem, currency='INR',
                         policy_last4=last4(pol)))


# ---- policy_issued
def t_pi_schedule(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    insr = ins_pick(country=country, kinds=['health', 'motor', 'home', 'travel'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor', 'home', 'travel')])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    start = t.date() + TD(R.randint(-2, 10))
    end = (D(start.year + 1, start.month, start.day) - TD(1)) if kind != 'travel' else start + TD(R.randint(6, 25))
    prod, pk = product(insr, kind)
    prem = prem_for(insr, kind)
    pol = polno(insr, kind)
    renewed = R.random() < 0.35
    prev = polno(insr) if renewed and R.random() < 0.7 else None
    si = si_for(insr, kind) if kind != 'travel' and R.random() < 0.7 else None
    period = R.choice([f'From 00:00 hrs of {F.d(start)} to midnight of {F.d(end)}', f'{F.d(start)} to {F.d(end)}',
                       f'{F.d(start)} - {F.d(end)}'])
    kv = [('Policy Number', pol)]
    if prev:
        kv.append(('Previous Policy No.', prev))
    kv += [('Product', prod), ('Period of Insurance', period)]
    if si:
        kv.append(('Sum Insured' if kind != 'motor' else 'Insured Declared Value (Sum Insured)', F.m(si)))
    if R.random() < 0.4:
        kv += gst_break(F, prem, insr)
    else:
        kv.append((R.choice(['Premium Paid', 'Total Premium (incl. taxes)', 'Premium']), F.m(prem)))
    if kind == 'motor':
        reg, mdl = vehicle(country)
        kv += [('Vehicle', f'{mdl} ({reg})')]
    elif kind == 'health':
        kv.append(('Insured persons', R.choice(['Self (38 Y), Spouse (35 Y)', 'Self', 'Self, Spouse, Daughter'])))
    head = 'Your renewed policy is ready' if renewed else R.choice(['Welcome!', 'Your policy has been issued',
                                                                    'Congratulations on your new policy'])
    blocks = [('h', head),
              ('p', f'Dear {person()},'),
              ('p', R.choice(['Thank you for choosing us. Your policy schedule is attached and the key details are below.',
                              'We are pleased to confirm that your policy has been issued as per the details below.',
                              'Please review your policy details and let us know within 15 days if anything needs correcting.'])),
              ('kv', kv),
              ('p', R.choice(['Download our app to access your e-card, file claims and find network hospitals.',
                              'Keep this e-mail handy. Claims can be intimated 24x7 on our helpline.',
                              'Read the policy wording for the full list of benefits and exclusions.']))]
    subject = (R.choice([f'Renewal Policy Schedule - {pol}', 'Your policy has been renewed', f'Renewed: {prod}'])
               if renewed else R.choice([f'Policy issued - {pol}', f'Welcome to {insr["short"]} - your policy documents',
                                         f'Your {prod} policy schedule', 'Policy Schedule']))
    return dict(entity=insr, subject=subject, blocks=blocks,
                lang=[AR['issued'], AR['polno'].format(pol=pol)] if country == 'AE' else [HI['issued']],
                tags=['schedule', kind] + (['renewed', 'prev_policy'] if prev else (['renewed'] if renewed else [])),
                expect=E('policy_issued', insr, kind_alt='premium_paid' if renewed else None, policy_kind=pk,
                         start_on=iso(start), premium_minor=prem, currency=F.cur, sum_insured_minor=si,
                         policy_last4=last4(pol)))


def t_pi_life(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=LIFE)
    kind = R.choice([k for k in insr['kinds'] if k in LIFE])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 6))
    prod, pk = product(insr, kind)
    prem = prem_for(insr, kind)
    sa = si_for(insr, kind)
    pol = polno(insr, kind)
    nxt = D(start.year + 1, start.month, min(start.day, 28)) if R.random() < 0.6 else None
    kv = [('Policy Number', pol), ('Plan', prod), ('Sum Assured', F.m(sa)),
          (R.choice(['Annual Premium', 'Premium (Annual)', 'Modal Premium']), F.m(prem)),
          (R.choice(['Date of Commencement', 'Policy Commencement Date', 'Risk Commencement Date']), F.d(start)),
          ('Policy Term', f'{R.choice([10, 15, 20, 25, 30, 40])} years'),
          ('Premium Paying Term', f'{R.choice([5, 7, 10, 12, 15])} years')]
    if nxt:
        kv.append(('Next Premium Due Date', F.d(nxt)))
    kv.append(('Life Assured', person()))
    kv.append(('Date of Birth (Life Assured)', F.d(D(R.randint(1975, 1998), R.randint(1, 12), R.randint(1, 28)))))
    blocks = [('p', 'Dear Policyholder,'),
              ('p', 'Congratulations! Your policy has been issued and your family is now protected. The policy bond '
                    'has been sent to your registered address and is also available in your account.'),
              ('kv', kv),
              ('p', 'You have a free look period of 30 days from receipt of the policy document to review the terms.')]
    return dict(entity=insr, subject=R.choice([f'Your policy {pol} is issued', 'Welcome to the family',
                                               'Policy issuance confirmation']),
                blocks=blocks, lang=[HI['issued']] if F.cur == 'INR' else [AR['issued']], tags=['life_issued'],
                expect=E('policy_issued', insr, policy_kind=pk, start_on=iso(start), renews_on=iso(nxt) if nxt else None,
                         premium_minor=prem, currency=F.cur, sum_insured_minor=sa, policy_last4=last4(pol)))


COMPANIES = ['Falconridge Logistics LLC', 'Bluewave Technologies FZ-LLC', 'Meridian Retail Group', 'Crestline Engineering',
             'Saffron Analytics Pvt. Ltd.', 'Northstar Payments', 'Tidewater Hospitality LLC', 'Kestrel Software Pvt Ltd']


def t_pi_hr_group(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    insr = ins_pick(country=country, kinds=['health'], exclude_takaful=True)
    F = Fmt(cur_of(insr))
    co = R.choice(COMPANIES)
    start = D(2027, 1, 1) if R.random() < 0.6 else ctx['t'].date() + TD(R.randint(1, 20))
    pol = f'GMC/{R.randint(2026, 2027)}/{digits(6)}' if country == 'IN' else f'GRP-{digits(7)}'
    tpa = R.choice(TPA_IN if country == 'IN' else TPA_AE)[0]
    si = R.choice([300000, 500000, 700000]) * 100 if country == 'IN' else None
    kv = [('Insurer', insr['name']), ('TPA', tpa), ('Group policy number', pol),
          ('Member ID', f'{R.choice(["MA", "NX", "EMP"])}{digits(8)}'),
          ('Cover start date', F.d(start))]
    if si:
        kv.append(('Family floater sum insured', F.m(si)))
    kv.append(('Network', R.choice(['Silver', 'Gold', 'GN+', 'Comprehensive', 'RN3'])))
    blocks = [('p', 'Hi team,'),
              ('p', f'Our group {"mediclaim" if country == "IN" else "medical insurance"} cover for the coming year has '
                    f'been placed. Your e-card is attached and can also be downloaded from the TPA app.'),
              ('kv', kv),
              ('p', 'You do not need to pay anything; the premium is paid by the company. Dependants added during '
                    'enrolment are covered from the same date.'),
              ('p', f'Thanks,\nPeople Team\n{co}')]
    return dict(entity=insr, subject=R.choice(['Group medical insurance 2027 - your e-card',
                                               'Your health insurance cover for 2027', 'GMC policy details and e-card']),
                blocks=blocks, from_override=f'hr@{co.split()[0].lower()}.com', tags=['hr_group', 'tpa_named'],
                footer=False,
                expect=E('policy_issued', insr, policy_kind='health', start_on=iso(start), sum_insured_minor=si,
                         currency=F.cur if si else None, policy_last4=last4(pol)))


def t_pi_travel(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=['travel'])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    start = t.date() + TD(R.randint(2, 20))
    end = start + TD(R.randint(5, 21))
    prem = prem_for(insr, 'travel')
    pol = polno(insr)
    dest = R.choice(['Schengen', 'United Kingdom', 'Worldwide excluding USA/Canada', 'Japan', 'Thailand'])
    kv = [('Certificate No.', pol), ('Destination', dest), ('Travel dates', f'{F.d(start)} to {F.d(end)}'),
          ('Premium paid', F.m(prem)), ('Medical expenses limit', F.m(R.choice([50000, 100000]) * 100 if F.cur == 'INR'
                                                                       else 18500000))]
    blocks = [('p', 'Bon voyage!'), ('p', 'Your travel insurance is confirmed. Carry this certificate on your trip; it '
                                          'is accepted for visa applications.'), ('kv', kv)]
    return dict(entity=insr, subject=R.choice(['Your travel insurance certificate', f'Travel policy issued - {pol}']),
                blocks=blocks, tags=['travel'],
                expect=E('policy_issued', insr, policy_kind='travel', start_on=iso(start), premium_minor=prem,
                         currency=F.cur, policy_last4=last4(pol)))


def t_pi_subject_only(ctx):
    insr = ins_pick(country=ctx.get('country'))
    kind = R.choice(insr['kinds'])
    prod, pk = product(insr, kind)
    pol = polno(insr, kind)
    subject = R.choice([f'Policy Issued - {prod} - Policy No. {pol}', f'{prod} | Policy {pol} | Issued'])
    blocks = [('p', 'Dear Customer,'), ('p', 'Please find attached your policy schedule and certificate.'),
              ('p', 'Regards,'), ('p', insr['short'])]
    return dict(entity=insr, subject=subject, blocks=blocks, tags=['subject_only'], styles=['text', 'html'],
                forward_ok=False, expect=E('policy_issued', insr, policy_kind=pk, policy_last4=last4(pol)))


def t_pi_motor_ae(ctx):
    insr = ins_pick(country='AE', kinds=['motor'])
    F = Fmt('AED')
    t = ctx['t']
    start = t.date() + TD(R.randint(0, 5))
    end = D(start.year + 1, start.month, start.day) - TD(1)
    prem = prem_for(insr, 'motor')
    si = si_for(insr, 'motor')
    pol = polno(insr)
    reg, mdl = vehicle('AE')
    kv = [('Policy No', pol), ('Cover', R.choice(['Comprehensive (agency repair)', 'Comprehensive (non-agency)'])),
          ('Vehicle', mdl), ('Plate', reg), ('Chassis No', f'JT{digits(3)}{R.choice("ABCDEFGH")}{digits(10)}'),
          ('Insurance period', f'{F.d(start)} - {F.d(end)}'), ('Vehicle value / Sum insured', F.m(si))]
    kv += gst_break(F, prem, insr)
    blocks = [('p', f'Dear {person()},'),
              ('p', 'Your motor insurance policy is ready. The insurance details have been updated with the traffic '
                    'authority and you can now renew your vehicle registration.'),
              ('kv', kv)]
    return dict(entity=insr, subject=R.choice(['Your motor insurance policy', f'Motor policy {pol} issued',
                                               'Car insurance confirmation']),
                blocks=blocks, lang=[AR['issued'], AR['polno'].format(pol=pol)], tags=['motor_ae'],
                expect=E('policy_issued', insr, policy_kind='motor', start_on=iso(start), premium_minor=prem,
                         currency='AED', sum_insured_minor=si, policy_last4=last4(pol)))


# ---- claim_update
HOSP_IN = ['Sunrise Multispeciality Hospital, Pune', 'Lakeview Hospital, Kochi', 'Shanti Nursing Home, Jaipur',
           'Greenfield Medical Centre, Bengaluru', 'Riverside Heart Institute, Chennai']
HOSP_AE = ['Palm Jumeirah Medical Centre', 'Al Noor Day Surgery', 'Marina Family Clinic', 'Creekside Hospital Dubai',
           'Al Reem Specialty Hospital']


def claim_amt(country, kind='health'):
    if country == 'IN':
        return amt(8000, 450000, 'INR', cents=0.3) if kind == 'health' else amt(4000, 160000, 'INR', cents=0.2)
    return amt(250, 26000, 'AED', cents=0.5) if kind == 'health' else amt(900, 22000, 'AED', cents=0.3)


def claim_no(country):
    return R.choice([f'CLM{digits(9)}', f'{R.choice(["RR", "CL", "C"])}-{digits(8)}', f'{digits(11)}',
                     f'MC/{digits(4)}/{digits(6)}'])


def t_cu_insurer(ctx):
    """Insurer's own claim update: submitted / approved / paid / rejected / info asked."""
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    insr = ins_pick(country=country, kinds=['health', 'motor'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor')])
    status = ctx.get('status') or R.choice(['submitted', 'approved', 'paid', 'rejected', 'info_requested'])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    pol = polno(insr, kind)
    cno = claim_no(country)
    claimed = claim_amt(country, kind)
    name = person()
    show_pol_ = R.random() < 0.8
    kv = [('Claim Number', cno)]
    if show_pol_:
        kv.append(('Policy Number', pol))
    kv.append(('Insured / Patient' if kind == 'health' else 'Insured', name))
    if kind == 'health':
        kv.append(('Hospital', R.choice(HOSP_IN if country == 'IN' else HOSP_AE)))
        kv.append(('Date of admission', F.d(t.date() - TD(R.randint(5, 40)))))
    else:
        reg, mdl = vehicle(country)
        kv.append(('Vehicle', f'{mdl} / {reg}'))
        kv.append(('Date of loss', F.d(t.date() - TD(R.randint(3, 30)))))
    amount = claimed
    if status == 'submitted':
        kv.append((R.choice(['Claimed Amount', 'Amount Claimed', 'Estimated amount']), F.m(claimed)))
        lead = R.choice(['We have registered your claim and our team has started the assessment.',
                         'Your claim intimation has been received and registered successfully.'])
        subj = R.choice([f'Claim registered - {cno}', 'Claim intimation acknowledged', f'Your claim {cno} is registered'])
    elif status == 'info_requested':
        kv.append(('Claimed Amount', F.m(claimed)))
        lead = 'We need a few more documents to process your claim. Please upload the following within 15 days:'
        subj = R.choice([f'Documents required for claim {cno}', 'Action required: pending documents',
                         f'Query raised on claim {cno}'])
    elif status == 'rejected':
        kv.append(('Claimed Amount', F.m(claimed)))
        lead = R.choice(['After careful review we regret that your claim is not admissible under the policy terms.',
                         'We regret to inform you that your claim stands repudiated.'])
        subj = R.choice([f'Claim {cno} - decision', 'Update on your claim', f'Claim repudiation letter - {cno}'])
    else:
        ded = round(claimed * R.choice([0.05, 0.1, 0.12, 0.2, 0.0]))
        amount = claimed - ded
        kv.append(('Amount Claimed', F.m(claimed)))
        if ded:
            kv.append((R.choice(['Deductions / non-payable', 'Co-payment', 'Less: deductible']), F.m(ded)))
        if status == 'approved':
            kv.append((R.choice(['Approved Amount', 'Amount Approved', 'Admissible amount']), F.m(amount)))
            lead = 'Good news! Your claim has been approved. Payment will be released within 7 working days.'
            subj = R.choice([f'Claim approved - {cno}', 'Your claim is approved'])
        else:
            kv.append((R.choice(['Amount Paid', 'Settled Amount', 'Net amount paid']), F.m(amount)))
            kv.append(('Payment reference', f'{R.choice(["NEFT", "UTR", "FT"])}{digits(12)}'))
            kv.append(('Paid to account', f'XXXXXX{digits(4)}'))
            lead = 'Your claim has been settled and the amount has been transferred to your bank account.'
            subj = R.choice([f'Claim settled - {cno}', 'Claim payment processed', f'Your claim {cno} has been paid'])
    blocks = [('p', f'Dear {name},'), ('p', lead), ('kv', kv)]
    if status == 'info_requested':
        blocks.append(('list', R.sample(['Original discharge summary', 'Final hospital bill with item-wise break-up',
                                         'Pharmacy bills and prescriptions', 'Cancelled cheque', 'Police report (FIR)',
                                         'Repair estimate from garage', 'KYC documents'], 3)))
    if status == 'rejected':
        blocks.append(('p', R.choice(['Reason: treatment relates to a pre-existing condition within the waiting period '
                                      '(exclusion code Excl01).', 'Reason: the loss is not covered under the policy '
                                      'wording, section 4.2.', 'Reason: hospitalisation was for evaluation only.'])))
        blocks.append(('p', 'If you disagree, you may approach our grievance cell or the Insurance Ombudsman.'))
    blocks.append(('p', 'Track your claim anytime in our app.'))
    lang = [HI['claim']] if country == 'IN' else [AR['claim']]
    pk = 'health' if (kind == 'health' and R.random() < 0.5) else None
    if pk:
        blocks.insert(1, ('p', f'This is regarding your health insurance claim.'))
    return dict(entity=insr, subject=subj, blocks=blocks, lang=lang, tags=['insurer_claim', status, kind],
                expect=E('claim_update', insr, policy_kind=pk, claim_status=status, claim_amount_minor=amount,
                         currency=F.cur, policy_last4=last4(pol) if show_pol_ else None))


def t_cu_tpa(ctx):
    """TPA writes on behalf of the insurer; the insurer label is the insurance company."""
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    if country == 'IN':
        insr = R.choice([i for i in INSURERS if i['name'] in ('The New India Assurance Co. Ltd.',
                                                              'United India Insurance Company Limited',
                                                              'The Oriental Insurance Company Limited',
                                                              'ICICI Lombard General Insurance Company Limited',
                                                              'Tata AIG General Insurance Company Limited')])
        tpa, tdom, tbox = R.choice(TPA_IN)
    else:
        insr = ins_pick(country='AE', kinds=['health'])
        tpa, tdom, tbox = R.choice(TPA_AE)
    status = ctx.get('status') or R.choice(['submitted', 'approved', 'paid', 'info_requested', 'rejected'])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    pol = polno(insr, 'health')
    cid = f'{R.choice(["MA", "CL", "RI", "TPA"])}{digits(9)}'
    claimed = claim_amt(country)
    amount = claimed
    kv = [('Claim ID', cid), ('Insurance Company', insr['name']), ('Policy No', pol),
          ('Member / UHID', f'{digits(4)}-{digits(6)}'), ('Patient name', person())]
    if status == 'submitted':
        kv.append(('Claimed amount', F.m(claimed)))
        lead = (f'We acknowledge receipt of your reimbursement claim documents. As the TPA appointed by '
                f'{insr["short"]}, we have registered the claim as per details below.')
        subj = R.choice([f'Claim registered | Claim ID {cid}', 'Acknowledgement of claim documents'])
    elif status == 'approved':
        kv.append(('Amount requested by hospital', F.m(claimed)))
        ded = round(claimed * R.choice([0.08, 0.15, 0.0, 0.1]))
        amount = claimed - ded
        kv.append(('Authorised amount', F.m(amount)))
        lead = (f'Cashless authorisation has been approved on behalf of {insr["name"]} for the admission below. '
                'Any amount over the authorised limit is payable by the patient at discharge.')
        subj = R.choice([f'Cashless Authorization Letter - Approved - {cid}', 'Pre-authorisation approved'])
    elif status == 'paid':
        ded = round(claimed * R.choice([0.1, 0.2, 0.05]))
        amount = claimed - ded
        kv += [('Claimed amount', F.m(claimed)), ('Disallowed amount', F.m(ded)), ('Settled amount', F.m(amount)),
               ('UTR / reference', f'{R.choice(["UTIB", "HDFC", "SBIN"])}{digits(12)}' if country == 'IN' else f'FT{digits(10)}')]
        lead = f'Your claim has been settled by {insr["short"]} and the payment has been made to your registered bank account.'
        subj = R.choice([f'Claim settlement advice - {cid}', 'Payment advice for your claim'])
    elif status == 'rejected':
        kv.append(('Claimed amount', F.m(claimed)))
        lead = f'We regret to inform you that the insurer, {insr["short"]}, has denied the claim below.'
        subj = R.choice([f'Claim denial letter - {cid}', 'Claim not payable'])
    else:
        kv.append(('Claimed amount', F.m(claimed)))
        lead = 'Your claim is on hold for want of the documents listed below (deficiency letter).'
        subj = R.choice([f'Shortfall documents - Claim {cid}', 'Deficiency letter for your claim'])
    blocks = [('p', 'Dear Member,'), ('p', lead), ('kv', kv)]
    if status == 'info_requested':
        blocks.append(('list', ['Indoor case papers', 'Investigation reports', 'Payment receipts in original']))
    blocks.append(('p', f'Regards,\nClaims Team\n{tpa}'))
    blocks.append(('raw', f'{tpa} | TPA licence no. {R.randint(1, 60):03d} | This mail is sent on behalf of the insurer.'))
    return dict(entity=insr, subject=subj, blocks=blocks, from_override=f'{tbox}@{tdom}', footer=False,
                tags=['tpa', status], lang=[HI['claim']] if country == 'IN' else [AR['claim']],
                expect=E('claim_update', insr, claim_status=status, claim_amount_minor=amount, currency=F.cur,
                         policy_last4=last4(pol)))


def t_cu_quoted(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=['health'])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    cno = claim_no(insr['country'])
    claimed = claim_amt(insr['country'])
    approved = claimed - round(claimed * 0.1)
    pol = polno(insr)
    name = person()
    top = (f'Dear {name},\n\nFurther to your mail, we confirm that claim {cno} under policy {pol} has now been '
           f'approved for {F.m(approved)} after applying the 10% co-payment. The amount will reach your bank '
           f'account within 5 working days.\n\nRegards,\nClaims Desk')
    old = (f'On {mail_date(t - TD(days=6))}, Claims Desk <{insr["from"]}> wrote:\n'
           + quoted(f'Dear {name},\nYour claim {cno} for {F.m(claimed)} has been registered and is under review.\n'
                    f'Regards,\nClaims Desk'))
    mine = (f'On {mail_date(t - TD(days=1))}, {name} <{personal_mail(name)}> wrote:\n'
            + quoted('Hi, it has been a week. Any update on my claim?'))
    body_txt = top + '\n\n' + mine + '\n' + quoted(old)
    return dict(entity=insr, subject=f'RE: Claim {cno} status', blocks=[('raw', body_txt)], styles=['text'],
                tags=['quoted_reply', 'approved'], forward_ok=False,
                expect=E('claim_update', insr, claim_status='approved', claim_amount_minor=approved, currency=F.cur,
                         policy_last4=last4(pol)))


def t_cu_travel(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=['travel'])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    cno = claim_no(insr['country'])
    pol = polno(insr)
    amount = amt(150, 1800, F.cur) if F.cur == 'AED' else amt(5000, 60000, F.cur)
    txt = (f'Your travel insurance claim {cno} for delayed baggage under policy {pol} has been approved. The approved '
           f'amount of {F.m(amount)} will be paid to you by bank transfer.')
    return dict(entity=insr, subject=f'Travel claim {cno} approved', blocks=[('p', 'Dear Traveller,'), ('p', txt)],
                tags=['travel_claim'], styles=['text', 'html', 'bullets'],
                expect=E('claim_update', insr, policy_kind='travel', claim_status='approved', claim_amount_minor=amount,
                         currency=F.cur, policy_last4=last4(pol)))


# ---- policy_ended
def t_pe_surrender(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=LIFE)
    F = Fmt(cur_of(insr))
    t = ctx['t']
    pol = polno(insr)
    sv = amt(40000, 900000, F.cur) if F.cur == 'INR' else amt(5000, 90000, F.cur)
    kv = [('Policy No.', pol), ('Surrender value', F.m(sv)), ('Date of payment', F.d(t.date() - TD(1))),
          ('Credited to', f'A/c XXXX{digits(4)}')]
    blocks = [('p', f'Dear {person()},'),
              ('p', 'As requested, your policy has been surrendered and the surrender value has been paid. With this, '
                    'all benefits under the policy have ceased.'),
              ('kv', kv)]
    return dict(entity=insr, subject=R.choice(['Surrender of policy processed', f'Policy {mask(pol)} surrendered',
                                               'Surrender payout confirmation']),
                blocks=blocks, tags=['surrender'],
                expect=E('policy_ended', insr, end_reason='surrendered', policy_last4=last4(pol)))


def t_pe_cancel(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    insr = ins_pick(country=country, kinds=['motor', 'home', 'health'])
    kind = R.choice([k for k in insr['kinds'] if k in ('motor', 'home', 'health')])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    pol = polno(insr, kind)
    eff = t.date() - TD(R.randint(0, 6))
    refund = amt(120, 2400, F.cur) if F.cur == 'AED' else amt(900, 18000, F.cur)
    why = R.choice({'motor': ['as the vehicle has been sold', 'following transfer of the vehicle', 'at your request'],
                    'home': ['as you have moved out of the insured property', 'at your request'],
                    'health': ['as you are now covered under your employer\'s group plan', 'at your request']}[kind])
    txt = (f'As requested, policy {pol} has been cancelled with effect from {F.d(eff)} {why}. A pro rata refund of '
           f'{F.m(refund)} will be credited to your original payment method within 10 working days.')
    return dict(entity=insr, subject=R.choice(['Policy cancellation confirmation', f'Cancellation of policy {pol}',
                                               'Your policy has been cancelled']),
                blocks=[('p', f'Dear {person()},'), ('p', txt)], tags=['cancel'],
                lang=[AR['ended']] if country == 'AE' else None,
                expect=E('policy_ended', insr, end_reason='cancelled', policy_last4=last4(pol)))


def t_pe_freelook(ctx):
    insr = ins_pick(country='IN', kinds=LIFE)
    F = Fmt('INR')
    pol = polno(insr)
    prem = prem_for(insr, 'life_savings')
    stamp = amt(100, 600, 'INR', cents=0)
    txt = (f'Your request to cancel policy {pol} within the free look period has been processed. The premium of '
           f'{F.m(prem)} has been refunded after deducting stamp duty of {F.m(stamp)}.')
    return dict(entity=insr, subject='Free look cancellation processed', blocks=[('p', 'Dear Customer,'), ('p', txt)],
                tags=['free_look'],
                expect=E('policy_ended', insr, end_reason='cancelled', policy_last4=last4(pol)))


def t_pe_lapsed(ctx):
    insr = ins_pick(country=ctx.get('country'), kinds=LIFE)
    F = Fmt(cur_of(insr))
    t = ctx['t']
    pol = polno(insr)
    due = t.date() - TD(R.randint(40, 90))
    txt = (f'As the premium due on {F.d(due)} for policy {pol} was not paid within the grace period, the policy has '
           f'lapsed and the life cover has ceased. No benefit is payable under this term policy.')
    return dict(entity=insr, subject=R.choice(['Policy lapsed', f'Your policy {mask(pol)} has lapsed']),
                blocks=[('p', 'Dear Policyholder,'), ('p', txt),
                        ('p', 'For a new cover, please speak to your advisor.')],
                tags=['lapsed'],
                expect=E('policy_ended', insr, policy_kind='life_term', end_reason='lapsed', policy_last4=last4(pol)))


# ---------------------------------------------------------------- insurance negatives
def neg(entity, subject, blocks, tags, frm=None, styles=None, footer=True):
    return dict(entity=entity, subject=subject, blocks=blocks, tags=tags, from_override=frm, styles=styles,
                footer=footer)


AGGREGATORS = [('Policybazaar', 'IN', 'noreply@policybazaar.com', 'policybazaar.com'),
               ('Ditto Insurance', 'IN', 'hello@joinditto.in', 'joinditto.in'),
               ('InsuranceDekho', 'IN', 'care@insurancedekho.com', 'insurancedekho.com'),
               ('Policybazaar.ae', 'AE', 'noreply@policybazaar.ae', 'policybazaar.ae'),
               ('Yallacompare', 'AE', 'hello@yallacompare.com', 'yallacompare.com')]


def agg(country=None):
    a = R.choice([x for x in AGGREGATORS if country is None or x[1] == country])
    return dict(name=a[0], country=a[1], from_=a[2], dom=a[3], short=a[0], aliases=[]), a[2]


def n_promo_term(ctx):
    insr = ins_pick(kinds=LIFE)
    F = Fmt(cur_of(insr))
    cover = R.choice([10000000, 20000000]) * 100 if F.cur == 'INR' else R.choice([1000000, 2000000]) * 100
    pm = amt(390, 990, F.cur, cents=0) if F.cur == 'INR' else amt(45, 160, F.cur, cents=0)
    blocks = [('h', f'{lakh_words(cover) if F.cur == "INR" else F.m(cover)} life cover at just {F.m(pm)}/month*'),
              ('p', f'Secure your family\'s future with our term plan. Buy online in 10 minutes, no medical tests up to '
                    f'age 45. {"Save up to ₹46,800 in tax." if F.cur == "INR" else "Get 15% off for online purchase."}'),
              ('list', ['Claim settlement ratio 99.1% (FY 2025-26)', 'Covers death due to any cause', 'Optional critical illness rider']),
              ('p', '*Premium for a 30 year old non-smoker male, 30 year term. T&C apply.')]
    return neg(insr, R.choice(['Your family deserves this protection', f'Get {F.m(cover)} cover today', 'Lowest term premiums of the year']),
               blocks, ['promo', 'term'])


def n_promo_health(ctx):
    insr = ins_pick(kinds=['health'])
    F = Fmt(cur_of(insr))
    si = si_for(insr, 'health')
    pm = amt(450, 1800, F.cur, cents=0) if F.cur == 'INR' else amt(60, 300, F.cur, cents=0)
    blocks = [('p', f'Health cover of {F.m(si)} starting at {F.m(pm)} per month.'),
              ('p', 'Cashless treatment at 10,000+ network hospitals. 15% discount for families of four. Renewal bonus up '
                    'to 100% of the sum insured.'),
              ('p', 'Get a quote in 2 minutes. Offer valid till 31 December 2026.')]
    return neg(insr, R.choice(['Year end offer on health insurance', 'Protect your family from rising medical costs',
                               'Last few days: 15% off on health plans']), blocks, ['promo', 'health'])


def n_quote(ctx):
    country = R.choice(['IN', 'AE'])
    a, frm = agg(country)
    insr = ins_pick(country=country, kinds=['health', 'motor'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor')])
    F = Fmt(cur_of(insr))
    prem = prem_for(insr, kind)
    si = si_for(insr, kind)
    t = ctx['t']
    kv = [('Quote ID', f'Q{digits(9)}'), ('Insurer', insr['name']), ('Plan', product(insr, kind)[0]),
          ('Sum insured', F.m(si)), ('Premium (incl. tax)', F.m(prem)), ('Quote valid till', F.d(t.date() + TD(7)))]
    blocks = [('p', f'Hi {person().split()[0]},'), ('p', 'Here is the quote you asked for. Prices may change after the validity date.'),
              ('kv', kv), ('p', 'Click Buy Now to complete your purchase. Need help choosing? Book a free call with an advisor.')]
    return neg(a, R.choice(['Your insurance quote', f'Quote from {insr["short"]} is ready', 'Compare: your shortlisted plan']),
               blocks, ['quote', 'aggregator'], frm=frm)


def n_renewal_not_held(ctx):
    country = R.choice(['IN', 'AE'])
    insr = ins_pick(country=country, kinds=['motor', 'health'])
    F = Fmt(cur_of(insr))
    t = ctx['t']
    save = amt(1500, 6000, F.cur, cents=0) if F.cur == 'INR' else amt(150, 900, F.cur, cents=0)
    start = amt(2094, 4999, F.cur, cents=0) if F.cur == 'INR' else amt(850, 1500, F.cur, cents=0)
    txt = R.choice([
        f'Is your car insurance with another insurer expiring soon? Switch to {insr["short"]} and save up to {F.m(save)}. '
        f'Comprehensive plans from {F.m(start)}.',
        f'Your current health policy renewal coming up? Port to {insr["short"]} and keep all your waiting period credit. '
        f'Plans from {F.m(start)} a year.',
        f'Vehicle registration renewal due this month? Get motor insurance quotes from {F.m(start)} in minutes and renew '
        f'your registration online.'])
    blocks = [('p', 'Dear Customer,'), ('p', txt), ('p', f'Renew before {F.d(t.date() + TD(R.randint(10, 30)))} to grab this offer.')]
    return neg(insr, R.choice(['Renewing soon? Switch and save', 'Don\'t auto-renew before you compare',
                               'Your renewal, made better']), blocks, ['renewal_not_held'])


def n_hospital_preauth(ctx):
    country = R.choice(['IN', 'IN', 'AE'])
    F = Fmt('INR' if country == 'IN' else 'AED')
    hosp = R.choice(HOSP_IN if country == 'IN' else HOSP_AE)
    insr = ins_pick(country=country, kinds=['health'])
    tpa = R.choice(TPA_IN if country == 'IN' else TPA_AE)[0]
    est = claim_amt(country)
    t = ctx['t']
    kv = [('Patient', person()), ('IP No.', f'IP{digits(7)}'), ('Planned admission', F.d(t.date() + TD(R.randint(1, 5)))),
          ('Insurer / TPA', f'{insr["short"]} / {tpa}'), ('Estimated cost', F.m(est))]
    blocks = [('p', 'Dear Sir/Madam,'),
              ('p', f'Greetings from {hosp}. We have sent the pre-authorisation request for the planned procedure to your '
                    'insurer\'s TPA. Approval usually takes 4 to 6 hours.'),
              ('kv', kv),
              ('p', 'Please carry your e-card, photo ID and the policy copy at the time of admission. Any amount not approved '
                    'will be collected at discharge.'),
              ('p', f'Insurance Desk\n{hosp}')]
    ent_ = dict(name=hosp, country=country, from_='', dom='', short=hosp, aliases=[])
    return neg(ent_, R.choice(['Pre-authorisation request sent', 'Cashless request submitted to TPA', 'Your planned admission']),
               blocks, ['hospital_preauth'], frm=f'insurance.desk@{hosp.split()[0].lower()}hospital.com', footer=False)


def n_hospital_bill(ctx):
    country = R.choice(['IN', 'AE'])
    F = Fmt('INR' if country == 'IN' else 'AED')
    hosp = R.choice(HOSP_IN if country == 'IN' else HOSP_AE)
    total = claim_amt(country)
    ins_part = round(total * 0.8)
    kv = [('Bill No.', f'FB{digits(8)}'), ('Total bill', F.m(total)), ('Payable by insurer (cashless)', F.m(ins_part)),
          ('Payable by patient', F.m(total - ins_part))]
    ent_ = dict(name=hosp, country=country, from_='', dom='', short=hosp, aliases=[])
    return neg(ent_, 'Your final bill', [('p', 'Thank you for choosing us for your care.'), ('kv', kv)],
               ['hospital_bill'], frm=f'billing@{hosp.split()[0].lower()}health.com', footer=False)


def n_proposal_pending(ctx):
    insr = ins_pick(kinds=LIFE + ['health'])
    F = Fmt(cur_of(insr))
    prem = prem_for(insr, R.choice([k for k in insr['kinds']]))
    kv = [('Proposal No.', f'{R.choice(["PR", "OS", "AP"])}{digits(9)}'), ('Plan', product(insr, R.choice(insr['kinds']))[0]),
          ('Proposed premium', F.m(prem)), ('Status', 'Pending - medical examination')]
    blocks = [('p', 'Dear Applicant,'),
              ('p', 'Thank you for your application. Your proposal is under underwriting. Please complete the medical tests '
                    'at your nearest diagnostic centre so that we can take a decision.'),
              ('kv', kv),
              ('p', 'The policy will be issued only after underwriting approval and receipt of the first premium.')]
    return neg(insr, R.choice(['Your proposal is pending', 'Medical tests required for your application']), blocks,
               ['proposal_pending'])


def n_illustration(ctx):
    insr = ins_pick(kinds=['life_savings'])
    F = Fmt(cur_of(insr))
    prem = prem_for(insr, 'life_savings')
    rows = [[str(y), F.n(prem), F.n(prem * y * (104 + y) // 100)] for y in (1, 5, 10, 15)]
    blocks = [('p', 'As discussed, please find the benefit illustration for the plan you are considering.'),
              ('table', ['Policy year', 'Annual premium', 'Guaranteed benefit'], rows),
              ('p', 'This is only an illustration and not a contract. Values are based on assumed rates of 4% and 8%.')]
    return neg(insr, 'Benefit illustration for your selected plan', blocks, ['illustration'])


def n_otp(ctx):
    insr = ins_pick()
    otp = digits(6)
    blocks = [('p', f'{otp} is your OTP to log in to your {insr["short"]} account. It is valid for 10 minutes.'),
              ('p', 'Do not share this OTP with anyone, including our employees.')]
    return neg(insr, 'Your one time password', blocks, ['otp'], styles=['text'])


def n_kyc(ctx):
    insr = ins_pick()
    pol = polno(insr)
    blocks = [('p', 'Dear Customer,'),
              ('p', f'As per regulatory guidelines, please update your KYC (PAN/Emirates ID and address proof) for policy '
                    f'{mask(pol)} to avoid delays in future servicing and payouts.'),
              ('p', 'Update in 2 minutes through our customer portal.')]
    return neg(insr, 'Update your KYC details', blocks, ['kyc'])


def n_newsletter(ctx):
    insr = ins_pick(country='IN', kinds=LIFE)
    rows = [[f, f'{R.uniform(12, 95):.4f}', f'{R.uniform(-3, 18):.2f}%'] for f in ['Equity Growth Fund', 'Balanced Fund',
                                                                                  'Bond Fund', 'Liquid Fund']]
    blocks = [('p', 'Monthly fund update for unit linked policyholders.'),
              ('table', ['Fund', 'NAV (Rs.)', '1 year return'], rows),
              ('p', 'Past performance is not indicative of future returns. Investment risk in the portfolio is borne by the policyholder.')]
    return neg(insr, 'Your monthly fund factsheet - November 2026', blocks, ['newsletter'])


def n_event(ctx):
    insr = ins_pick()
    blocks = [('p', 'Join our free webinar: Understanding co-pay, sub-limits and room rent in health insurance.'),
              ('p', f'Date: {fdate(ctx["t"].date() + TD(9), "d_month_y")}, 7:00 pm. Speaker: Head of Claims.'),
              ('p', 'Register now, seats are limited.')]
    return neg(insr, 'Webinar invite: make sense of your health cover', blocks, ['event'])


def n_survey(ctx):
    insr = ins_pick(kinds=['health', 'motor'])
    cno = claim_no(insr['country'])
    blocks = [('p', f'Your claim {cno} was recently closed. How was your experience?'),
              ('p', 'Rate us from 1 to 10. It takes less than a minute.')]
    return neg(insr, 'Tell us about your claim experience', blocks, ['survey'])


def n_recruit(ctx):
    insr = ins_pick(country='IN')
    blocks = [('p', 'Become a certified insurance advisor (POSP) and earn up to ₹50,000 a month from home.'),
              ('p', '15 hours of free training. No investment needed. Get your certificate in 7 days.')]
    return neg(insr, 'Earn extra income as an insurance advisor', blocks, ['recruit'])


def n_network(ctx):
    insr = ins_pick(kinds=['health'])
    hosp = R.sample(HOSP_IN if insr['country'] == 'IN' else HOSP_AE, 2)
    blocks = [('p', 'Network update for members.'),
              ('p', f'Cashless facility at {hosp[0]} and {hosp[1]} will be withdrawn from 1 January 2027. '
                    'Reimbursement claims are still accepted as per policy terms.')]
    return neg(insr, 'Changes to our hospital network', blocks, ['network'])


def n_appointment(ctx):
    insr = ins_pick(kinds=['health'])
    blocks = [('p', f'Your annual health check-up is confirmed for {fdate(ctx["t"].date() + TD(6), "d_mon_y")} at 8:30 am.'),
              ('p', 'Please fast for 10 to 12 hours before the test. This check-up is a wellness benefit of your plan.')]
    return neg(insr, 'Health check-up appointment confirmed', blocks, ['appointment'])


def n_tax80d(ctx):
    insr = ins_pick(country='IN', kinds=['health'])
    blocks = [('p', 'Save tax up to ₹75,000 under Section 80D before 31 March 2027.'),
              ('p', 'Buy a health plan for your parents and claim the deduction this financial year.')]
    return neg(insr, 'Last chance to save tax with health insurance', blocks, ['tax80d'])


def n_bancassurance(ctx):
    b = bank_pick(country=R.choice(['IN', 'AE']), corp=False)
    F = Fmt('INR' if b['country'] == 'IN' else 'AED')
    cover = 5000000 * 100 if F.cur == 'INR' else 500000 * 100
    blocks = [('p', f'Dear Customer, as a valued {b["name"]} customer you are pre-approved for a life cover of {F.m(cover)} '
                    'with no medical tests.'),
              ('p', 'Premium is auto debited from your account. Insurance is offered by our partner insurer.')]
    return neg(b, 'Pre-approved life cover for you', blocks, ['bancassurance'], frm=b['from'])


def n_card_statement(ctx):
    b = bank_pick(country=R.choice(['IN', 'AE']), corp=False)
    F = Fmt('INR' if b['country'] == 'IN' else 'AED')
    insr = ins_pick(country=b['country'])
    t = ctx['t']
    rows = [[fdate(t.date() - TD(d), 'dmy_slash'), m, F.n(a)] for d, m, a in
            [(20, 'AMAZON PAY', amt(300, 3000, F.cur)), (14, insr['short'].upper() + ' PREMIUM', prem_for(insr, insr['kinds'][0])),
             (6, 'FUEL STATION', amt(1500, 4000, F.cur))]]
    blocks = [('p', f'Your credit card statement for card ending {digits(4)} is ready.'),
              ('table', ['Date', 'Description', 'Amount'], rows),
              ('kv', [('Total amount due', F.m(amt(8000, 60000, F.cur))), ('Payment due date', F.d(t.date() + TD(18)))])]
    return neg(b, 'Your credit card e-statement', blocks, ['card_statement'], frm=b['from'])


def n_loan_emi(ctx):
    b = bank_pick(country=R.choice(['IN', 'AE']), corp=False)
    F = Fmt('INR' if b['country'] == 'IN' else 'AED')
    t = ctx['t']
    emi = amt(9000, 48000, F.cur) if F.cur == 'INR' else amt(1200, 5200, F.cur)
    blocks = [('p', f'Your car loan EMI of {F.m(emi)} for loan account {mask(digits(12))} is due on {F.d(t.date() + TD(10))}.'),
              ('p', 'Please keep sufficient balance to avoid bounce charges. Ignore if already paid.')]
    return neg(b, 'EMI due reminder', blocks, ['loan_emi'], frm=b['from'])


def n_warranty(ctx):
    country = R.choice(['IN', 'AE'])
    F = Fmt('INR' if country == 'IN' else 'AED')
    shop = R.choice(['Croma', 'Reliance Digital', 'Sharaf DG', 'Jumbo Electronics'])
    plan = amt(1999, 5999, F.cur, cents=0) if F.cur == 'INR' else amt(199, 599, F.cur, cents=0)
    blocks = [('p', f'Thank you for buying the extended warranty and accidental damage protection plan for your phone.'),
              ('kv', [('Plan ID', f'EW{digits(8)}'), ('Plan price', F.m(plan)), ('Valid till', fdate(ctx['t'].date() + TD(730), 'd_mon_y'))])]
    ent_ = dict(name=shop, country=country, from_='', dom='', short=shop, aliases=[])
    return neg(ent_, 'Your protection plan is active', blocks, ['warranty'], frm=f'care@{shop.split()[0].lower()}.com')


def n_travel_upsell(ctx):
    air = R.choice(['Emirates', 'flydubai', 'Air Arabia', 'IndiGo'])
    F = Fmt('AED' if air != 'IndiGo' else 'INR')
    p = amt(29, 89, F.cur, cents=0.3) if F.cur == 'AED' else amt(199, 699, F.cur, cents=0)
    blocks = [('p', f'Your booking {R.choice("ABCDEFGHJKLMNPQRSTUVWXYZ")}{digits(2)}{R.choice("ABCDEFGHJKLMNP")}{R.choice("QRSTUVWXYZ")} is confirmed.'),
              ('p', f'Travel worry free: add travel insurance for just {F.m(p)} per passenger before you fly.')]
    ent_ = dict(name=air, country='AE', from_='', dom='', short=air, aliases=[])
    return neg(ent_, 'Manage your booking', blocks, ['travel_upsell'], frm=f'noreply@{air.lower().replace(" ", "")}.com')


def n_airline_claim(ctx):
    air = R.choice(['Emirates', 'flydubai', 'Etihad Airways'])
    F = Fmt('AED')
    blocks = [('p', f'We are sorry your bag was delayed. Your claim reference is DXB{R.choice("EKFZ")}{digits(5)}.'),
              ('p', f'An interim compensation of {F.m(amt(200, 600, "AED", cents=0))} has been approved and will be sent to '
                    'your bank account. This is not an insurance claim.')]
    ent_ = dict(name=air, country='AE', from_='', dom='', short=air, aliases=[])
    return neg(ent_, 'Your baggage claim', blocks, ['airline_claim'], frm=f'baggage@{air.split()[0].lower()}.com')


def n_rewards(ctx):
    insr = ins_pick(kinds=['health'])
    blocks = [('p', f'Great job! You walked {R.randint(180, 320)}k steps last month and earned {R.randint(300, 900)} wellness points.'),
              ('p', 'Redeem points for up to 30% off your renewal premium.')]
    return neg(insr, 'You earned wellness rewards', blocks, ['rewards'])


def n_hr_enrolment(ctx):
    country = R.choice(['IN', 'AE'])
    F = Fmt('INR' if country == 'IN' else 'AED')
    co = R.choice(COMPANIES)
    blocks = [('p', 'Hi all,'),
              ('p', f'Open enrolment for next year\'s medical cover closes on {fdate(ctx["t"].date() + TD(8), "d_month_y")}. '
                    'Add dependants or choose an optional top-up:'),
              ('list', [f'Top-up {F.m(R.choice([500000, 1000000]) * 100 if F.cur == "INR" else 5000000)} cover: '
                        f'{F.m(amt(2500, 6000, F.cur, cents=0) if F.cur == "INR" else amt(300, 900, F.cur, cents=0))} a year',
                        'Parents cover: payroll deduction applies']),
              ('p', 'Please submit your choices in the HR portal.')]
    ent_ = dict(name=co, country=country, from_='', dom='', short=co, aliases=[])
    return neg(ent_, 'Action needed: medical insurance open enrolment', blocks, ['hr_enrolment'],
               frm=f'benefits@{co.split()[0].lower()}.com', footer=False)


def n_vehicle_registration(ctx):
    country = R.choice(['IN', 'AE'])
    t = ctx['t']
    if country == 'AE':
        txt = (f'Your vehicle registration (plate {vehicle("AE")[0]}) expires on {fdate(t.date() + TD(20), "dmy_slash")}. '
               'Make sure your vehicle has valid insurance and passes the technical test before renewal.')
        ent_ = dict(name='RTA', country='AE', from_='', dom='', short='RTA', aliases=[])
        frm = 'noreply@rta.ae'
    else:
        txt = (f'The PUC certificate for vehicle {vehicle("IN")[0]} expires on {fdate(t.date() + TD(12), "dmy_dash_mon")}. '
               'Driving without a valid PUC attracts a fine. Visit an authorised centre.')
        ent_ = dict(name='Parivahan', country='IN', from_='', dom='', short='Parivahan', aliases=[])
        frm = 'noreply@parivahan.gov.in'
    return neg(ent_, 'Renewal reminder', [('p', 'Dear Vehicle Owner,'), ('p', txt)], ['vehicle_registration'], frm=frm,
               footer=False)


def n_subscription(ctx):
    svc = R.choice(['Cloudnest Pro', 'NoteFlow Premium', 'StreamMax'])
    F = Fmt(R.choice(['AED', 'INR']))
    t = ctx['t']
    p = amt(29, 499, F.cur) if F.cur == 'AED' else amt(499, 4999, F.cur)
    blocks = [('p', f'Your {svc} plan renews on {F.d(t.date() + TD(14))} for {F.m(p)}.'),
              ('p', 'Your card on file will be charged automatically. Manage your subscription in account settings.')]
    ent_ = dict(name=svc, country='AE', from_='', dom='', short=svc, aliases=[])
    return neg(ent_, f'Your {svc} renewal is coming up', blocks, ['subscription'],
               frm=f'billing@{svc.split()[0].lower()}.io', footer=False)


def n_gym(ctx):
    F = Fmt('AED')
    blocks = [('p', f'Your membership at Fitlab JLT renews on {F.d(ctx["t"].date() + TD(9))}. Renewal fee {F.m(amt(1800, 4200, "AED", cents=0))}.'),
              ('p', 'Renew this week and get a free personal training session.')]
    ent_ = dict(name='Fitlab', country='AE', from_='', dom='', short='Fitlab', aliases=[])
    return neg(ent_, 'Membership renewal', blocks, ['gym'], frm='hello@fitlab.ae', footer=False)


def n_explainer(ctx):
    insr = ins_pick(kinds=['health'])
    F = Fmt(cur_of(insr))
    c = 10000000 if F.cur == 'INR' else 1000000
    blocks = [('h', 'What is co-payment?'),
              ('p', f'If your policy has a 20% co-pay and your approved claim is {F.m(c)}, you pay {F.m(c // 5)} and the insurer '
                    f'pays {F.m(c - c // 5)}. Policies without co-pay usually cost a little more.'),
              ('p', 'Read more in our learning centre.')]
    return neg(insr, 'Insurance made simple: co-pay explained', blocks, ['explainer'])


def n_lead(ctx):
    a, frm = agg()
    F = Fmt('INR' if a['country'] == 'IN' else 'AED')
    blocks = [('p', f'Hi {person().split()[0]}, our advisor tried calling you about your enquiry for '
                    f'{F.m(5000000 * 100 if F.cur == "INR" else 50000000)} health cover.'),
              ('p', 'Pick a convenient time for a call back.')]
    return neg(a, 'We missed you', blocks, ['lead'], frm=frm)


def n_payment_link(ctx):
    insr = ins_pick(kinds=['health', 'motor', 'travel'])
    kind = R.choice([k for k in insr['kinds'] if k in ('health', 'motor', 'travel')])
    F = Fmt(cur_of(insr))
    prem = prem_for(insr, kind)
    blocks = [('p', f'You are one step away from buying {product(insr, kind)[0]}.'),
              ('p', f'Complete your payment of {F.m(prem)} to get covered. This link expires in 24 hours.'),
              ('p', 'If you have already paid, please ignore this mail.')]
    return neg(insr, 'Complete your purchase', blocks, ['payment_link'])


INS_NEG = [(n_promo_term, 3), (n_promo_health, 3), (n_quote, 4), (n_renewal_not_held, 4), (n_hospital_preauth, 4),
           (n_hospital_bill, 2), (n_proposal_pending, 3), (n_illustration, 2), (n_otp, 2), (n_kyc, 2), (n_newsletter, 2),
           (n_event, 2), (n_survey, 2), (n_recruit, 2), (n_network, 2), (n_appointment, 2), (n_tax80d, 2),
           (n_bancassurance, 2), (n_card_statement, 2), (n_loan_emi, 2), (n_warranty, 2), (n_travel_upsell, 2),
           (n_airline_claim, 2), (n_rewards, 2), (n_hr_enrolment, 2), (n_vehicle_registration, 3), (n_subscription, 2),
           (n_gym, 1), (n_explainer, 2), (n_lead, 2), (n_payment_link, 2)]


# ---------------------------------------------------------------- deposit positives
def D_(kind, b, cur, **kw):
    e = {'kind': kind, 'bank': b['name'], 'bank_aliases': b['aliases'], 'currency': cur}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


def fd_rate(b, cur):
    if cur == 'USD':
        lo, hi = 420, 560
    elif b['country'] == 'AE':
        lo, hi = 290, 525
    elif b['corp']:
        lo, hi = 740, 890
    elif 'Small Finance' in b['name']:
        lo, hi = 750, 910
    else:
        lo, hi = 600, 775
    return R.randint(lo // 5, hi // 5) * 5


def rate_str(bps):
    whole = bps / 100
    return R.choice([f'{whole:.2f}% p.a.', f'{whole:.2f} % per annum', f'{whole:.2f}%', f'{whole:g}% p.a.',
                     f'{whole:.3f}%', f'{whole:.2f}% (per annum)'])


def fd_principal(b, cur):
    if cur == 'USD':
        return R.choice([5000, 10000, 15000, 20000, 25000, 50000]) * 100
    if b['country'] == 'AE':
        return R.choice([10000, 25000, 50000, 75000, 100000, 150000, 250000, 500000]) * 100 + (R.randint(1, 999) * 100 if R.random() < 0.2 else 0)
    base = R.choice([25000, 50000, 100000, 150000, 200000, 250000, 300000, 500000, 750000, 1000000, 1500000])
    if R.random() < 0.2:
        base += R.randint(1, 9999)
    return base * 100


TENURES_IN = [(366, '1 Year 1 Day'), (444, '444 Days'), (730, '2 Years'), (456, '15 Months'), (390, '390 Days'),
              (1095, '3 Years'), (555, '555 Days'), (365, '12 Months'), (1825, '5 Years'), (400, '400 days')]
TENURES_AE = [(91, '3 Months'), (182, '6 Months'), (365, '12 Months'), (365, '1 Year'), (730, '2 Years'), (30, '1 Month')]


def add_tenure(start, days, label):
    m = re.match(r'(\d+) (Year|Month)', label, re.I)
    if m and 'Day' not in label:
        n = int(m.group(1)) * (12 if m.group(2).lower() == 'year' else 1)
        mm = start.month - 1 + n
        y, mo = start.year + mm // 12, mm % 12 + 1
        day = min(start.day, 28) if start.day > 28 else start.day
        return D(y, mo, day)
    return start + TD(days)


def maturity_amount(p, bps, days, country, payout='cumulative'):
    if payout != 'cumulative':
        return p
    if country == 'AE':
        return p + round(p * bps / 10000 * days / 365)
    q = days / 365 * 4
    return round(p * (1 + bps / 40000) ** q)


def fd_core(b, cur=None, tenures=None):
    cur = cur or ('INR' if b['country'] == 'IN' else 'AED')
    p = fd_principal(b, cur)
    bps = fd_rate(b, cur)
    days, tlabel = R.choice(tenures or (TENURES_IN if b['country'] == 'IN' and cur != 'USD' else TENURES_AE))
    return cur, p, bps, days, tlabel


def country_label(b, says_uae):
    if b['global_']:
        return 'AE' if says_uae else None
    return b['country']


def t_fo_bank(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    b = bank_pick(country=country, corp=False, islamic=False, global_=False)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 2))
    mat = add_tenure(start, days, tl)
    payout = R.choice(['cumulative', 'cumulative', 'quarterly']) if country == 'IN' else 'cumulative'
    mamt = maturity_amount(p, bps, (mat - start).days, country, payout)
    acct = acctno(b)
    show_mamt = R.random() < 0.7
    show_mat = R.random() < 0.9
    kv = [(R.choice(['Deposit Account No.', 'FD Number', 'Term Deposit No.', 'Deposit No.']), mask(acct) if R.random() < 0.6 else acct),
          (R.choice(['Principal Amount', 'Deposit Amount', 'Amount', 'Principal']), F.m(p)),
          (R.choice(['Rate of Interest', 'Interest Rate', 'ROI']), rate_str(bps)),
          ('Tenure', tl),
          (R.choice(['Date of Deposit', 'Value Date', 'Start Date', 'Opening Date']), F.d(start))]
    if show_mat:
        kv.append(('Maturity Date', F.d(mat)))
    if show_mamt:
        kv.append((R.choice(['Maturity Amount', 'Maturity Value', 'Amount payable at maturity']), F.m(mamt)))
    kv.append(('Interest Payout', {'cumulative': R.choice(['On maturity (cumulative)', 'Reinvestment']),
                                   'quarterly': 'Quarterly payout'}[payout]))
    kv.append(('Maturity instruction', R.choice(['Auto renew principal and interest', 'Credit to savings account',
                                                 'Auto renewal of principal only'])))
    kv.append(('Funded from', f'Savings A/c {mask(digits(b["acct"]))}'))
    if R.random() < 0.4:
        kv.append(('Nominee', 'Registered'))
    blocks = [('p', f'Dear {person()},'),
              ('p', R.choice(['Thank you for banking with us. Your Fixed Deposit has been opened successfully.',
                              'We are pleased to confirm the booking of your term deposit as per the details below.',
                              'Congratulations! Your deposit is now earning interest.'])),
              ('kv', kv)]
    if payout == 'quarterly':
        blocks.append(('p', 'Interest will be credited to your linked savings account every quarter.'))
    subject = R.choice(['Fixed Deposit opened successfully', 'Confirmation of your Term Deposit',
                        f'FD booked - A/c {mask(acct)}', 'Your new deposit confirmation', 'e-Advice: Fixed Deposit'])
    return dict(entity=b, subject=subject, blocks=blocks, tags=['bank_fd', country.lower()],
                lang=[HI['fd_open']] if country == 'IN' else [AR['fd_open']],
                expect=D_('opened', b, cur, country=b['country'], principal_minor=p, rate_bps=bps, start_on=iso(start),
                          matures_on=iso(mat) if show_mat else None,
                          maturity_amount_minor=mamt if show_mamt else None, last4=last4(acct)))


def t_fo_pdf_advice(ctx):
    b = bank_pick(country='IN', corp=False)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 3))
    mat = add_tenure(start, days, tl)
    mamt = maturity_amount(p, bps, (mat - start).days, 'IN')
    acct = acctno(b)
    hdr = ['Deposit No', 'Amount (Rs.)', 'ROI %', 'Value Date', 'Maturity Date', 'Maturity Amt (Rs.)']
    row = [acct, F.n(p, dec=True), f'{bps / 100:.2f}', fdate(start, 'dmy_slash'), fdate(mat, 'dmy_slash'), F.n(mamt, dec=True)]
    blocks = [('h', 'TERM DEPOSIT ADVICE'),
              ('p', f'Customer ID: {digits(9)}   Branch: {R.choice(["Andheri East", "Koramangala", "Vashi", "Ernakulam North", "Salt Lake"])} '
                    f'(IFSC {R.choice(["SBIN", "HDFC", "ICIC", "UTIB", "BARB"])}0{digits(6)})'),
              ('table', hdr, [row]),
              ('p', f'Tenure: {tl}. Interest compounded quarterly. Form 15G/H not submitted, TDS will apply.')]
    return dict(entity=b, subject=R.choice(['Term Deposit Advice', 'Deposit advice for your new FD', 'FD Advice']),
                blocks=blocks, styles=['pdf', 'text', 'html'], tags=['advice_table'],
                expect=D_('opened', b, cur, country='IN', principal_minor=p, rate_bps=bps, start_on=iso(start),
                          matures_on=iso(mat), maturity_amount_minor=mamt, last4=last4(acct)))


def t_fo_tax_saver(ctx):
    b = bank_pick(country='IN', corp=False)
    cur = 'INR'
    p = R.choice([50000, 100000, 150000]) * 100
    bps = fd_rate(b, cur) - 10
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 2))
    mat = D(start.year + 5, start.month, start.day)
    mamt = maturity_amount(p, bps, (mat - start).days, 'IN')
    acct = acctno(b)
    kv = [('Scheme', R.choice(['Tax Saver Fixed Deposit (Sec 80C)', 'Tax Saving FD', 'Tax Saver Scheme 2006'])),
          ('FD Account No.', acct), ('Deposit Amount', F.m(p)), ('Interest Rate', rate_str(bps)),
          ('Deposit Date', F.d(start)), ('Lock-in period', '5 years (premature withdrawal not allowed)'),
          ('Maturity Date', F.d(mat)), ('Maturity Amount', F.m(mamt))]
    blocks = [('p', 'Dear Customer,'),
              ('p', 'Your tax saver fixed deposit has been booked. The deposit qualifies for deduction under Section 80C '
                    'of the Income Tax Act, up to Rs. 1,50,000 in a financial year.'),
              ('kv', kv),
              ('p', 'Loan against this deposit is not available during the lock-in period.')]
    return dict(entity=b, subject=R.choice(['Tax Saver FD booked', 'Your Tax Saving Fixed Deposit confirmation']),
                blocks=blocks, tags=['tax_saver', 'lock_in'], lang=[HI['fd_open']],
                expect=D_('opened', b, cur, country='IN', principal_minor=p, rate_bps=bps, start_on=iso(start),
                          matures_on=iso(mat), maturity_amount_minor=mamt, last4=last4(acct)))


def t_fo_nri(ctx):
    b = bank_pick(country='IN', corp=False)
    fcnr = R.random() < 0.5
    cur = 'USD' if fcnr else 'INR'
    p = fd_principal(b, cur)
    bps = fd_rate(b, cur)
    days, tl = R.choice([(365, '1 Year'), (730, '2 Years'), (1095, '3 Years')]) if fcnr else R.choice(TENURES_IN[:6])
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 2))
    mat = add_tenure(start, days, tl)
    mamt = maturity_amount(p, bps, (mat - start).days, 'IN')
    acct = acctno(b)
    kv = [('Deposit type', 'FCNR (B) Term Deposit' if fcnr else 'NRE Term Deposit'), ('Deposit No.', mask(acct)),
          ('Amount', F.m(p)), ('Rate', rate_str(bps)), ('Period', tl), ('Value date', F.d(start)), ('Due date', F.d(mat))]
    show_m = R.random() < 0.6
    if show_m:
        kv.append(('Maturity value', F.m(mamt)))
    blocks = [('p', 'Dear NRI Customer,'),
              ('p', ('Your FCNR (B) deposit has been booked from your remittance. Interest is free of income tax in India and the '
                     'principal and interest are fully repatriable.') if fcnr else
               ('Your NRE fixed deposit has been opened from your NRE savings account. Interest earned on NRE deposits is '
                'exempt from income tax in India.')),
              ('kv', kv)]
    return dict(entity=b, subject=R.choice(['NRI Deposit Confirmation', 'Your NRE FD is booked' if not fcnr else 'FCNR(B) deposit booked']),
                blocks=blocks, tags=['nri', 'fcnr' if fcnr else 'nre'],
                expect=D_('opened', b, cur, country='IN', principal_minor=p, rate_bps=bps, start_on=iso(start),
                          matures_on=iso(mat), maturity_amount_minor=mamt if show_m else None, last4=last4(acct)))


def t_fo_corporate(ctx):
    b = bank_pick(corp=True)
    cur, p, bps, days, tl = fd_core(b, tenures=[(365, '12 Months'), (730, '24 Months'), (1095, '36 Months'),
                                                  (1460, '48 Months'), (1825, '60 Months'), (548, '18 Months')])
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(1, 6))
    mat = add_tenure(start, days, tl)
    mamt = maturity_amount(p, bps, (mat - start).days, 'IN')
    acct = acctno(b)
    kv = [('FD Receipt No.', acct), ('Scheme', R.choice(['Cumulative', 'Cumulative - Online', 'Monthly income (non-cumulative)']) if R.random() < 0.9 else 'Cumulative'),
          ('Deposit Amount', F.m(p)), ('Rate of Interest', rate_str(bps)), ('Period', tl),
          ('Date of Deposit', F.d(start)), ('Date of Maturity', F.d(mat))]
    noncum = 'Monthly income' in kv[1][1]
    if not noncum:
        kv.append(('Maturity Value', F.m(mamt)))
    kv.append(('Credit rating', R.choice(['CRISIL AAA/Stable', '[ICRA]AAA (Stable)', 'CARE AA+; Stable'])))
    blocks = [('p', f'Dear {person()},'),
              ('p', f'Thank you for investing in the {b["name"].split(" Limited")[0].split(" Ltd")[0]} Fixed Deposit. Your deposit '
                    'has been accepted and the e-receipt is attached.'),
              ('kv', kv),
              ('p', 'Deposits with NBFCs and housing finance companies are not insured by DICGC. Premature withdrawal is '
                    'allowed after 3 months at a reduced rate as per RBI directions.')]
    return dict(entity=b, subject=R.choice(['Fixed Deposit Acknowledgement', 'Your FD receipt', 'FD Investment Confirmation']),
                blocks=blocks, tags=['corporate_fd'],
                expect=D_('opened', b, cur, country='IN', principal_minor=p, rate_bps=bps, start_on=iso(start),
                          matures_on=iso(mat), maturity_amount_minor=None if noncum else mamt, last4=last4(acct)))


def t_fo_islamic(ctx):
    b = bank_pick(country='AE', islamic=True)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 2))
    mat = add_tenure(start, days, tl)
    profit = round(p * bps / 10000 * (mat - start).days / 365)
    acct = acctno(b)
    kv = [('Deposit type', R.choice(['Wakala Term Deposit', 'Mudaraba Term Investment Deposit', 'Fixed Term Investment (Wakala)'])),
          ('Deposit number', acct), ('Investment amount', F.m(p)), ('Expected profit rate', rate_str(bps)),
          ('Start date', F.d(start)), ('Maturity date', F.d(mat)), ('Expected profit', F.m(profit))]
    blocks = [('p', 'Dear Valued Customer,'),
              ('p', 'Your term investment deposit has been booked in line with Sharia principles. The profit rate is '
                    'expected and the actual profit depends on the performance of the investment pool.'),
              ('kv', kv)]
    return dict(entity=b, subject=R.choice(['Term deposit booking confirmation', 'Your Wakala deposit', 'Investment deposit booked']),
                blocks=blocks, lang=[AR['fd_open']], tags=['islamic'],
                expect=D_('opened', b, cur, country='AE', principal_minor=p, rate_bps=bps, start_on=iso(start),
                          matures_on=iso(mat), last4=last4(acct)))


def t_fo_subject_only(ctx):
    b = bank_pick(country=ctx.get('country'), global_=False)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    mat = add_tenure(t.date(), days, tl)
    acct = acctno(b)
    subject = R.choice([f'FD booked: A/c {mask(acct)} | {F.m(p)} | {bps / 100:.2f}% p.a. | matures {F.d(mat)}',
                        f'Deposit {mask(acct)} of {F.m(p)} opened at {bps / 100:.2f}% till {F.d(mat)}'])
    blocks = [('p', 'Dear Customer,'), ('p', 'Your deposit advice is attached. Password: first four letters of your name and date of birth (DDMM).')]
    return dict(entity=b, subject=subject, blocks=blocks, styles=['text', 'html'], tags=['subject_only'], forward_ok=False,
                expect=D_('opened', b, cur, country=b['country'], principal_minor=p, rate_bps=bps, matures_on=iso(mat),
                          last4=last4(acct)))


def t_fo_senior(ctx):
    b = bank_pick(country='IN', corp=False)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 2))
    mat = add_tenure(start, days, tl)
    eff = bps + 50
    mamt = maturity_amount(p, eff, (mat - start).days, 'IN')
    acct = acctno(b)
    kv = [('Deposit No.', acct), ('Principal', F.m(p)), ('Card rate', f'{bps / 100:.2f}%'),
          ('Additional rate for senior citizen', '0.50%'), ('Effective rate of interest', rate_str(eff)),
          ('Deposit date', F.d(start)), ('Maturity date', F.d(mat)), ('Maturity amount', F.m(mamt))]
    blocks = [('p', 'Dear Senior Citizen Customer,'), ('p', 'Your fixed deposit has been opened with the additional senior citizen rate.'),
              ('kv', kv)]
    return dict(entity=b, subject='Fixed Deposit opened - senior citizen rate applied', blocks=blocks, tags=['senior_rate'],
                expect=D_('opened', b, cur, country='IN', principal_minor=p, rate_bps=eff, start_on=iso(start),
                          matures_on=iso(mat), maturity_amount_minor=mamt, last4=last4(acct)))


def t_fo_global(ctx):
    b = bank_pick(global_=True)
    cur, p, bps, days, tl = fd_core(b)
    says = R.random() < 0.6
    F = Fmt(cur)
    t = ctx['t']
    start = t.date() - TD(R.randint(0, 2))
    mat = add_tenure(start, days, tl)
    mamt = maturity_amount(p, bps, (mat - start).days, 'AE')
    acct = acctno(b)
    kv = [('Deposit reference', mask(acct)), ('Amount', F.m(p)), ('Interest rate', rate_str(bps)), ('Value date', F.d(start)),
          ('Maturity date', F.d(mat)), ('Amount at maturity', F.m(mamt))]
    ent = (f'{b["name"]} Bank Middle East Limited, U.A.E. branch' if b['name'] == 'HSBC' else f'{b["name"]} Bank, UAE')
    blocks = [('p', 'Dear Customer,'), ('p', 'Your time deposit has been placed successfully.'), ('kv', kv)]
    if says:
        blocks.append(('p', f'Issued by {ent}. Regulated by the Central Bank of the UAE.'))
    else:
        blocks.append(('p', 'Issued by your relationship team. Deposits are subject to the bank\'s terms.'))
    return dict(entity=b, subject=R.choice(['Time deposit confirmation', 'Your deposit has been placed']), blocks=blocks,
                tags=['global_bank', 'says_uae' if says else 'no_country'], footer=False,
                from_override=None if says else R.choice(['notifications@hsbc.com', 'alerts@sc.com', 'noreply@mail.sc.com']),
                expect=D_('opened', b, cur, country=country_label(b, says), principal_minor=p, rate_bps=bps,
                          start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=mamt, last4=last4(acct)))


def t_fr_renewed(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    corp = ctx.get('corp', False)
    b = bank_pick(country=country, corp=corp, global_=False) if not corp else bank_pick(corp=True)
    cur, p0, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    ren = t.date() - TD(R.randint(0, 3))
    old_bps = bps + R.choice([-40, -25, 15, 30, 50])
    interest = round(p0 * old_bps / 10000 * days / 365)
    principal_only = R.random() < 0.3
    p = p0 if principal_only else p0 + interest
    mat = add_tenure(ren, days, tl)
    mamt = maturity_amount(p, bps, (mat - ren).days, b['country'])
    acct = acctno(b)
    new_no = R.random() < 0.3
    acct2 = acctno(b) if new_no else acct
    kv = [('Deposit No.', mask(acct)), ]
    if new_no:
        kv.append(('New Deposit No.', mask(acct2)))
    kv += [(R.choice(['Renewed Amount', 'Renewal Principal', 'Amount renewed', 'Principal']), F.m(p)),
           (R.choice(['Renewal Date', 'Renewed on', 'Effective Date']), F.d(ren)),
           ('Period', tl), (R.choice(['New Rate of Interest', 'Applicable Rate', 'Rate']), rate_str(bps)),
           (R.choice(['New Maturity Date', 'Maturity Date', 'Due Date']), F.d(mat))]
    show_m = R.random() < 0.7
    if show_m:
        kv.append(('Maturity Amount', F.m(mamt)))
    if principal_only:
        kv.append(('Interest credited to savings account', F.m(interest)))
    blocks = [('p', f'Dear {person()},'),
              ('p', R.choice(['As per your standing instructions, your fixed deposit has been renewed on maturity.',
                              'Your deposit matured and has been automatically renewed for the same period at the '
                              'prevailing rate.', 'Your deposit has been rolled over as per details below.'])),
              ('kv', kv)]
    return dict(entity=b, subject=R.choice(['Fixed Deposit renewed', 'Auto renewal of your deposit',
                                            f'Your FD {mask(acct)} has been renewed', 'Deposit rollover confirmation']),
                blocks=blocks, lang=[HI['fd_renew']] if b['country'] == 'IN' else [AR['fd_renew']],
                tags=['renewed', 'corporate_fd' if b['corp'] else 'bank_fd'] + (['new_deposit_no'] if new_no else []) +
                (['principal_only'] if principal_only else []),
                expect=D_('renewed', b, cur, country=b['country'], principal_minor=p, rate_bps=bps, start_on=iso(ren),
                          matures_on=iso(mat), maturity_amount_minor=mamt if show_m else None, last4=last4(acct2)))


def t_fr_quoted(ctx):
    b = bank_pick(country=ctx.get('country'), corp=False, global_=False)
    cur, p0, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    ren = t.date() - TD(1)
    p = p0 + round(p0 * bps / 10000 * days / 365)
    mat = add_tenure(ren, days, tl)
    acct = acctno(b)
    name = person()
    top = (f'Dear {name},\n\nAs requested, deposit {mask(acct)} has been renewed today for {tl} at {rate_str(bps)}. The renewed '
           f'amount is {F.m(p)} and the new maturity date is {F.d(mat)}.\n\nRegards,\nRelationship Manager\n{b["name"]}')
    q = (f'On {mail_date(t - TD(days=2))}, {name} <{personal_mail(name)}> wrote:\n'
         + quoted(f'Hi,\nMy FD of {F.m(p0)} matures this week. Please renew it for {tl} with interest.\nThanks'))
    return dict(entity=b, subject='Re: FD renewal', blocks=[('raw', top + '\n\n' + q)], styles=['text'],
                tags=['quoted_reply'], forward_ok=False,
                expect=D_('renewed', b, cur, country=b['country'], principal_minor=p, rate_bps=bps,
                          matures_on=iso(mat), last4=last4(acct)))


def t_fm_matured(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    b = bank_pick(country=country, global_=False) if not ctx.get('corp') else bank_pick(corp=True)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    mat = t.date() - TD(R.randint(0, 2))
    start = mat - TD(days)
    gross = maturity_amount(p, bps, days, b['country'])
    tds = round((gross - p) * 0.10) if b['country'] == 'IN' and R.random() < 0.5 and not b['corp'] else 0
    acct = acctno(b)
    kv = [('Deposit No.', mask(acct)), ('Principal', F.m(p))]
    if R.random() < 0.6:
        kv.append(('Rate of interest', rate_str(bps)))
        show_rate = True
    else:
        show_rate = False
    show_start = R.random() < 0.5
    if show_start:
        kv.append(('Date of deposit', F.d(start)))
    kv += [('Maturity Date', F.d(mat)), ('Interest earned', F.m(gross - p)), ('Maturity Amount', F.m(gross))]
    if tds:
        kv += [('TDS deducted', F.m(tds)), ('Net amount credited', F.m(gross - tds))]
    kv.append(('Credited to', f'{R.choice(["SB", "Savings", "Current"])} A/c {mask(digits(b["acct"]))}'))
    blocks = [('p', 'Dear Customer,'),
              ('p', R.choice(['Your fixed deposit has matured and the proceeds have been credited to your account.',
                              'We wish to inform you that your term deposit has matured today. The maturity proceeds have been '
                              'transferred as per your instructions.'])),
              ('kv', kv),
              ('p', 'Thank you for banking with us. Book a new deposit in a few taps on our app.')]
    return dict(entity=b, subject=R.choice(['Fixed Deposit matured', 'Maturity proceeds credited', f'Your deposit {mask(acct)} has matured']),
                blocks=blocks, lang=[HI['fd_mat']] if b['country'] == 'IN' else [AR['fd_mat']],
                tags=['matured'] + (['tds'] if tds else []),
                expect=D_('matured', b, cur, country=b['country'], principal_minor=p, rate_bps=bps if show_rate else None,
                          start_on=iso(start) if show_start else None, matures_on=iso(mat), maturity_amount_minor=gross,
                          last4=last4(acct)))


def t_fm_subject_only(ctx):
    b = bank_pick(country='IN', global_=False)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    gross = maturity_amount(p, bps, days, 'IN')
    acct = acctno(b)
    subject = R.choice([f'FD {mask(acct)} matured - maturity amount {F.m(gross)} credited',
                        f'Maturity of deposit {mask(acct)}: {F.m(gross)} paid to your account'])
    blocks = [('p', 'Dear Customer,'), ('p', 'Details are available in your account statement.')]
    return dict(entity=b, subject=subject, blocks=blocks, styles=['text'], tags=['subject_only'], forward_ok=False,
                expect=D_('matured', b, cur, country='IN', maturity_amount_minor=gross, last4=last4(acct)))


def t_fc_closed(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    b = bank_pick(country=country, global_=False) if not ctx.get('corp') else bank_pick(corp=True)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    close = t.date() - TD(R.randint(0, 2))
    start = close - TD(R.randint(40, max(45, days - 10)))
    mat = add_tenure(start, days, tl)
    pen = R.choice([50, 100])
    two_rates = R.random() < 0.55
    run = (close - start).days
    applied = bps - pen
    interest = round(p * applied / 10000 * run / 365)
    acct = acctno(b)
    kv = [('Deposit No.', mask(acct)), ('Principal amount', F.m(p)), ('Date of deposit', F.d(start))]
    show_mat = R.random() < 0.5
    if show_mat:
        kv.append(('Original maturity date', F.d(mat)))
    if two_rates:
        kv += [('Contracted rate', f'{bps / 100:.2f}%'), (f'Penalty', f'{pen / 100:.2f}%'),
               ('Applicable rate after penalty', f'{applied / 100:.2f}%')]
    else:
        kv.append(('Rate of interest', rate_str(bps)))
    kv += [('Closure date', F.d(close)), ('Interest paid', F.m(interest)), ('Amount credited', F.m(p + interest))]
    blocks = [('p', 'Dear Customer,'),
              ('p', R.choice(['As requested, your fixed deposit has been closed before maturity.',
                              'Your request for premature withdrawal of the deposit below has been processed.',
                              'Your deposit has been broken as per your instruction and the proceeds credited.'])),
              ('kv', kv)]
    if not two_rates:
        blocks.append(('p', 'A premature withdrawal penalty has been applied to the interest as per the bank\'s policy.'))
    return dict(entity=b, subject=R.choice(['Premature closure of Fixed Deposit', 'Your deposit has been closed',
                                            'FD premature withdrawal processed', f'Closure of deposit {mask(acct)}']),
                blocks=blocks, tags=['closed', 'two_rates' if two_rates else 'one_rate'],
                expect=D_('closed', b, cur, country=b['country'], principal_minor=p,
                          rate_bps=None if two_rates else bps, start_on=iso(start),
                          matures_on=iso(mat) if show_mat else None, last4=last4(acct)))


def t_fn_notice(ctx):
    country = ctx.get('country') or R.choice(['IN', 'AE'])
    b = bank_pick(country=country, global_=False) if not ctx.get('corp') else bank_pick(corp=True)
    cur, p, bps, days, tl = fd_core(b)
    F = Fmt(cur)
    t = ctx['t']
    mat = t.date() + TD(R.randint(3, 21))
    mamt = maturity_amount(p, bps, days, b['country'])
    acct = acctno(b)
    show_rate = R.random() < 0.6
    show_m = R.random() < 0.7
    kv = [('Deposit No.', mask(acct)), ('Principal', F.m(p))]
    if show_rate:
        kv.append(('Current rate', rate_str(bps)))
    kv.append(('Maturity date', F.d(mat)))
    if show_m:
        kv.append(('Maturity amount', F.m(mamt)))
    kv.append(('Maturity instruction', R.choice(['Auto renewal - principal and interest', 'Auto renew for same tenure',
                                                 'Renew principal, pay interest to savings'])))
    blocks = [('p', f'Dear {person()},'),
              ('p', R.choice(['Your fixed deposit is maturing soon. As per your instruction it will be renewed automatically '
                              'for the same period at the rate prevailing on the maturity date.',
                              'This is to remind you that the deposit below matures shortly and will be auto renewed.',
                              'Your deposit will be rolled over on maturity unless you change the instruction before the due date.'])),
              ('kv', kv),
              ('p', 'To change the instruction or close the deposit, use net banking or visit your branch before maturity.')]
    return dict(entity=b, subject=R.choice(['Your FD is maturing soon', 'Maturity intimation', 'Upcoming auto renewal of your deposit',
                                            f'Deposit {mask(acct)} matures on {F.d(mat)}']),
                blocks=blocks, tags=['renewal_notice', 'corporate_fd' if b['corp'] else 'bank_fd'],
                expect=D_('renewed', b, cur, kind_alt='matured', country=b['country'], principal_minor=p,
                          rate_bps=bps if show_rate else None, matures_on=iso(mat),
                          maturity_amount_minor=mamt if show_m else None, last4=last4(acct)))


# ---------------------------------------------------------------- deposit negatives
def dneg(b, subject, blocks, tags, styles=None, frm=None, footer=True):
    return dict(entity=b, subject=subject, blocks=blocks, tags=tags, styles=styles, from_override=frm, footer=footer)


def _bF(country=None, corp=False):
    b = bank_pick(country=country or R.choice(['IN', 'AE']), corp=corp, global_=False)
    return b, Fmt('INR' if b['country'] == 'IN' else 'AED')


def dn_rate_card(ctx):
    b, F = _bF()
    tens = TENURES_IN[:7] if b['country'] == 'IN' else TENURES_AE[:5]
    rows = [[tl, f'{fd_rate(b, F.cur) / 100:.2f}%', f'{(fd_rate(b, F.cur) + 50) / 100:.2f}%' if b['country'] == 'IN' else '-']
            for _, tl in tens]
    blocks = [('p', 'Our latest fixed deposit rates for deposits below ' + (F.m(30000000 * 100) if F.cur == 'INR' else F.m(1000000 * 100)) + ':'),
              ('table', ['Tenure', 'Regular', 'Senior citizen'], rows),
              ('p', f'Minimum deposit {F.m(1000000 if F.cur == "INR" else 1000000)}. Rates effective {fdate(ctx["t"].date(), "d_month_y")}.')]
    return dneg(b, R.choice(['New FD rates are here', 'Fixed deposit interest rates', 'Earn more on your savings']), blocks, ['rate_card'])


def dn_rate_revision(ctx):
    b, F = _bF()
    old, new = fd_rate(b, F.cur), fd_rate(b, F.cur)
    blocks = [('p', 'Dear Customer,'),
              ('p', f'With effect from {fdate(ctx["t"].date() + TD(5), "dmy_dash_mon")}, the interest rate on fresh deposits '
                    f'and renewals for 1 year will be revised from {old / 100:.2f}% to {new / 100:.2f}% p.a. Existing deposits '
                    'continue at their contracted rates.')]
    return dneg(b, 'Revision in deposit interest rates', blocks, ['rate_revision'])


def dn_interest_cert(ctx):
    b, F = _bF('IN')
    rows = [[mask(acctno(b)), F.n(amt(5000, 60000, 'INR')), F.n(amt(500, 6000, 'INR'))] for _ in range(R.randint(1, 3))]
    blocks = [('p', 'Please find the interest certificate for the financial year 2025-26 for your deposits.'),
              ('table', ['Deposit No.', 'Interest paid / accrued (Rs.)', 'TDS (Rs.)'], rows),
              ('p', 'This certificate is issued for income tax purposes only.')]
    return dneg(b, 'Interest certificate FY 2025-26', blocks, ['interest_certificate'])


def dn_tds_cert(ctx):
    b, F = _bF('IN')
    blocks = [('p', f'Form 16A for the quarter ended 30 September 2026 is attached. TDS of {F.m(amt(400, 9000, "INR"))} was '
                    f'deducted on interest from your term deposits and deposited against PAN XXXXX{digits(4)}X.')]
    return dneg(b, 'Form 16A - TDS certificate', blocks, ['tds_certificate'])


def dn_form15g(ctx):
    b, F = _bF('IN')
    blocks = [('p', 'Submit Form 15G/15H for FY 2026-27 to avoid TDS on your deposit interest, if your income is below the '
                    'taxable limit. You can submit it online in net banking.')]
    return dneg(b, 'Avoid TDS on your FD interest', blocks, ['form15g'])


def dn_loan_against_fd(ctx):
    b, F = _bF()
    p = fd_principal(b, F.cur)
    acct = acctno(b)
    blocks = [('p', 'Dear Customer,'),
              ('p', f'Your overdraft against fixed deposit has been sanctioned. Deposit {mask(acct)} of {F.m(p)} has been marked '
                    f'as security.'),
              ('kv', [('OD limit', F.m(round(p * 0.9))), ('Interest on OD', f'{(fd_rate(b, F.cur) + 200) / 100:.2f}% p.a.'),
                      ('OD account', mask(digits(12))), ('Limit valid till', F.d(ctx['t'].date() + TD(365)))])]
    return dneg(b, R.choice(['Loan against FD sanctioned', 'Overdraft against deposit is active']), blocks, ['loan_against_fd'])


def dn_lien(ctx):
    b, F = _bF()
    acct = acctno(b)
    blocks = [('p', f'A lien of {F.m(fd_principal(b, F.cur))} has been marked on deposit {mask(acct)} towards the credit card '
                    'limit issued to you. The deposit cannot be closed while the lien is active.')]
    return dneg(b, 'Lien marked on your deposit', blocks, ['lien'])


def dn_rd(ctx):
    b, F = _bF()
    inst = R.choice([2000, 5000, 10000, 25000]) * 100 if F.cur == 'INR' else R.choice([500, 1000, 2000]) * 100
    acct = acctno(b)
    blocks = [('p', R.choice([f'Your recurring deposit {mask(acct)} instalment of {F.m(inst)} has been debited for December 2026.',
                              f'Your Recurring Deposit has been opened. Monthly instalment: {F.m(inst)}. Tenure: 24 months. '
                              f'Rate: {fd_rate(b, F.cur) / 100:.2f}% p.a. RD A/c {mask(acct)}.'])),
              ('p', 'Keep sufficient balance on the instalment date to avoid a missed instalment penalty.')]
    return dneg(b, R.choice(['RD instalment debited', 'Recurring Deposit opened', 'Recurring deposit update']), blocks, ['rd'])


def dn_interest_credit(ctx):
    b, F = _bF()
    acct = acctno(b)
    blocks = [('p', f'Interest of {F.m(amt(800, 9000, F.cur))} on deposit {mask(acct)} for the quarter ended '
                    f'{fdate(D(2026, 12, 31) if R.random() < 0.5 else D(2026, 9, 30), "d_month_y")} has been credited to your '
                    f'savings account {mask(digits(b["acct"]))}.')]
    return dneg(b, R.choice(['Interest credited', 'FD interest payout', 'Quarterly interest credit']), blocks, ['interest_credit'],
                styles=['text', 'html'])


def dn_nomination(ctx):
    b, F = _bF()
    blocks = [('p', f'The nomination for deposit {mask(acctno(b))} has been updated as requested. Nominee: {person()} (spouse).')]
    return dneg(b, 'Nomination updated', blocks, ['nomination'])


def dn_booking_failed(ctx):
    b, F = _bF()
    p = fd_principal(b, F.cur)
    blocks = [('p', f'We could not book your fixed deposit of {F.m(p)} due to a technical issue. The amount has been reversed '
                    'to your savings account. Please try again.')]
    return dneg(b, 'Fixed deposit booking unsuccessful', blocks, ['booking_failed'])


def dn_calculator(ctx):
    b, F = _bF()
    p = 10000000 if F.cur == 'INR' else 10000000
    bps = fd_rate(b, F.cur)
    blocks = [('p', f'Invest {F.m(p)} for 3 years at {bps / 100:.2f}% and get {F.m(maturity_amount(p, bps, 1095, b["country"]))} at maturity*.'),
              ('p', 'Use our FD calculator to plan your goals. *Illustrative, rates subject to change.')]
    return dneg(b, 'See how much your money can grow', blocks, ['calculator'])


def dn_corporate_ad(ctx):
    b = bank_pick(corp=True)
    F = Fmt('INR')
    bps = fd_rate(b, 'INR')
    blocks = [('h', f'Earn up to {bps / 100:.2f}% p.a. with {b["name"]} Fixed Deposits'),
              ('p', f'Invest {F.m(50000000)} for 5 years and get up to {F.m(maturity_amount(50000000, bps, 1825, "IN"))} at maturity. '
                    'Highest safety ratings. Open online in 5 minutes.'),
              ('p', 'Additional 0.40% for senior citizens. T&C apply.')]
    return dneg(b, R.choice(['FD rates hiked again!', 'Lock in high returns today', 'Your money deserves 8%+']), blocks, ['corporate_ad'])


def dn_ncd(ctx):
    b = bank_pick(corp=True)
    F = Fmt('INR')
    units = R.randint(10, 200)
    blocks = [('p', f'You have been allotted {units} secured NCDs of face value Rs. 1,000 each in the public issue. Coupon '
                    f'{fd_rate(b, "INR") / 100:.2f}% p.a., tenure 36 months. The NCDs will be credited to your demat account.'),
              ('kv', [('Application No.', digits(10)), ('Allotment amount', F.m(units * 100000)), ('ISIN', isin('INE', '07'))])]
    return dneg(b, 'NCD allotment advice', blocks, ['ncd'])


def dn_sukuk(ctx):
    b = bank_pick(country='AE', islamic=True)
    F = Fmt('AED')
    blocks = [('p', f'Profit distribution of {F.m(amt(400, 6000, "AED"))} on your sukuk holding (Sukuk ref {digits(8)}) has '
                    'been credited to your account for the period ended 30 November 2026.')]
    return dneg(b, 'Sukuk profit credited', blocks, ['sukuk'])


def dn_ppf(ctx):
    b, F = _bF('IN')
    blocks = [('p', f'Your deposit of {F.m(R.choice([50000, 150000]) * 100)} to PPF account {mask(digits(11))} has been '
                    'credited. Current PPF rate is 7.10% p.a.')]
    return dneg(b, 'PPF deposit successful', blocks, ['ppf'])


def dn_ssy(ctx):
    b, F = _bF('IN')
    blocks = [('p', f'Deposit of {F.m(R.choice([12000, 50000]) * 100)} to Sukanya Samriddhi account {mask(digits(11))} received.')]
    return dneg(b, 'Sukanya Samriddhi deposit received', blocks, ['ssy'])


def dn_fmp(ctx):
    F = Fmt('INR')
    ent = dict(name='Kotak Mahindra Mutual Fund', country='IN', short='Kotak MF')
    blocks = [('p', f'Your units in Fixed Maturity Plan Series 312 (1100 days) matured on {fdate(ctx["t"].date() - TD(2), "d_mon_y")}. '
                    f'Redemption proceeds of {F.m(amt(100000, 800000, "INR"))} will be paid to your bank account.')]
    return dneg(ent, 'Maturity of FMP scheme', blocks, ['fmp'], frm='mfservice@kotakmf.com', footer=False)


def dn_statement(ctx):
    b, F = _bF()
    rows = [[mask(acctno(b)), F.n(fd_principal(b, F.cur)), f'{fd_rate(b, F.cur) / 100:.2f}', fdate(ctx['t'].date() + TD(R.randint(30, 400)), 'dmy_slash')]
            for _ in range(2)]
    blocks = [('p', 'Your consolidated statement for November 2026 is ready. Summary of term deposits:'),
              ('table', ['Deposit', 'Balance', 'Rate %', 'Maturity'], rows),
              ('p', f'Savings balance as on 30-11-2026: {F.m(amt(10000, 400000, F.cur))}.')]
    return dneg(b, 'Your monthly account statement', blocks, ['statement'])


def dn_otp(ctx):
    b, F = _bF()
    blocks = [('p', f'{digits(6)} is the OTP to book a fixed deposit of {F.m(fd_principal(b, F.cur))} in net banking. Valid for 5 '
                    'minutes. Do not share it with anyone.')]
    return dneg(b, 'OTP for your transaction', blocks, ['otp'], styles=['text'])


def dn_secured_card(ctx):
    b, F = _bF()
    blocks = [('p', f'Get a credit card against your fixed deposit with a limit up to 90% of the deposit. No income proof needed. '
                    f'Start with a deposit of just {F.m(2000000 if F.cur == "INR" else 500000)}.')]
    return dneg(b, 'Credit card against FD', blocks, ['secured_card'])


def dn_senior_ad(ctx):
    b, F = _bF('IN')
    blocks = [('p', f'Special FD for senior citizens: {(fd_rate(b, "INR") + 75) / 100:.2f}% p.a. for 400 days. Limited period offer '
                    'till 31 January 2027.')]
    return dneg(b, 'Exclusive rate for senior citizens', blocks, ['senior_ad'])


def dn_savings_rate(ctx):
    b, F = _bF()
    blocks = [('p', f'The interest rate on savings account balances above {F.m(1000000 * 100 if F.cur == "INR" else 5000000)} '
                    f'will change to {R.choice(["3.00", "3.50", "2.75"])}% p.a. from 1 January 2027.')]
    return dneg(b, 'Change in savings account interest rate', blocks, ['savings_rate'])


def dn_dicgc(ctx):
    b, F = _bF('IN')
    blocks = [('p', 'All deposits in this bank, including savings, fixed, recurring and current deposits, are insured by the '
                    'Deposit Insurance and Credit Guarantee Corporation (DICGC) up to Rs. 5,00,000 per depositor. '
                    'The insurance premium is paid by the bank.')]
    return dneg(b, 'Your deposits are insured by DICGC', blocks, ['dicgc'])


def dn_sgb_interest(ctx):
    b, F = _bF('IN')
    blocks = [('p', f'Semi-annual interest of {F.m(amt(900, 6000, "INR"))} at 2.50% p.a. on your Sovereign Gold Bond holding has '
                    'been credited to your account.')]
    return dneg(b, 'SGB interest credited', blocks, ['sgb_interest'])


def dn_nre_account(ctx):
    b, F = _bF('IN')
    blocks = [('p', f'Your NRE savings account {mask(digits(b["acct"]))} has been opened. Your debit card and welcome kit will be '
                    'couriered to your overseas address.')]
    return dneg(b, 'Welcome! Your NRE account is open', blocks, ['nre_account'])


def dn_premature_rules(ctx):
    b, F = _bF()
    blocks = [('p', 'From 1 January 2027 the penalty for premature withdrawal of fixed deposits booked or renewed on or after '
                    'that date will be 1.00% on the applicable rate.')]
    return dneg(b, 'Change in premature withdrawal terms', blocks, ['premature_rules'])


DEP_NEG = [(dn_rate_card, 4), (dn_rate_revision, 3), (dn_interest_cert, 3), (dn_tds_cert, 2), (dn_form15g, 2),
           (dn_loan_against_fd, 3), (dn_lien, 2), (dn_rd, 3), (dn_interest_credit, 3), (dn_nomination, 2),
           (dn_booking_failed, 2), (dn_calculator, 2), (dn_corporate_ad, 3), (dn_ncd, 2), (dn_sukuk, 2), (dn_ppf, 1),
           (dn_ssy, 1), (dn_fmp, 1), (dn_statement, 2), (dn_otp, 2), (dn_secured_card, 2), (dn_senior_ad, 1),
           (dn_savings_rate, 1), (dn_dicgc, 1), (dn_sgb_interest, 1), (dn_nre_account, 1), (dn_premature_rules, 1)]


# ---------------------------------------------------------------- CAS
ALNUM = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'


def isin_check(s11):
    ds = ''.join(str(int(c, 36)) for c in s11)
    total = 0
    for i, ch in enumerate(reversed(ds)):
        n = int(ch)
        if i % 2 == 0:
            n *= 2
            if n > 9:
                n -= 9
        total += n
    return str((10 - total % 10) % 10)


assert isin_check('US037833100') == '5'
assert isin_check('INE002A0101') == '8'

_USED_ISINS = set()


def _uniq(s11):
    s = s11 + isin_check(s11)
    if s in _USED_ISINS:
        return None
    _USED_ISINS.add(s)
    return s


def isin(prefix='INE', typ='01'):
    while True:
        if prefix in ('INE', 'INF'):
            s11 = prefix + f'{R.randint(100, 999)}{R.choice("ABCDEFGHJKLMNPQRSTUVWXYZ")}' + typ + \
                R.choice(ALNUM) + R.choice(ALNUM)
        elif prefix == 'GS':
            s11 = f'IN0020{R.randint(19, 25)}{R.randint(0, 999):03d}'
        elif prefix == 'SDL':
            s11 = f'IN{R.choice(["19", "15", "29", "31", "22"])}20{R.randint(19, 25)}{R.randint(0, 99):02d}'[:11]
            s11 = s11.ljust(11, '0')
        elif prefix == 'TB':
            s11 = f'IN002026X{R.randint(10, 99)}'
        else:
            raise ValueError(prefix)
        out = _uniq(s11)
        if out:
            return out


def inr(minor):
    whole, frac = divmod(minor, 100)
    return f'{group_in(whole)}.{frac:02d}'


EQ_NAMES = ['ARAVALI POLYMERS LIMITED', 'KESTREL MOTORS LIMITED', 'SAHYADRI FOODS LIMITED', 'NILGIRI TEXTILES LIMITED',
            'BRAHMAPUTRA POWER LIMITED', 'MALABAR SPICES LIMITED', 'DECCAN CABLES LIMITED', 'VINDHYA CEMENT LIMITED',
            'KAVERI PHARMA LIMITED', 'TAPTI CHEMICALS LIMITED', 'GODAVARI INFRA LIMITED', 'CHAMBAL AGRO LIMITED',
            'SATPURA STEEL LIMITED', 'KONKAN PORTS LIMITED', 'MAHANADI MINERALS LIMITED', 'PALAR LEATHER LIMITED',
            'SHIVALIK BEVERAGES LIMITED', 'GOMTI SOFTWARE LIMITED', 'BETWA AUTO COMPONENTS LIMITED',
            'SABARMATI DYES LIMITED']
DEBT_NAMED_EQ = ['TREASURY GILTS INDUSTRIES LIMITED', 'SOVEREIGN BOND CAPITAL LIMITED', 'DEBT SOLUTIONS AND RECOVERY LIMITED',
                 'PERPETUAL ENGINEERING LIMITED', 'GILT EDGE FINVEST LIMITED', 'NCD MOTORS AND PARTS LIMITED']


def equity(name=None):
    name = name or EQ_NAMES.pop(R.randrange(len(EQ_NAMES)))
    sym = re.sub('[^A-Z]', '', name.replace(' LIMITED', ''))[:10]
    qty = R.randint(5, 400)
    price = R.randint(4500, 380000)
    return dict(isin=isin('INE', '01'), name=name, sym=sym, qty=qty, price=price, value=qty * price)


def bond_row(name, coupon_bps, face_minor, units, price_minor, mat=None, perpetual=False, year=None, sec='corporateBond',
             prefix='INE', typ='07'):
    i = isin(prefix, typ) if prefix in ('INE',) else isin(prefix)
    return dict(isin=i, name=name, coupon=coupon_bps, face=face_minor, units=units, price=price_minor,
                value=round(units * price_minor), mat=mat, perpetual=perpetual, year=year, sec=sec)


def label(h, coupon=True, face=True, mat=True, year=False):
    out = {'isin': h['isin'], 'security': h['sec'], 'units': h['units'], 'value_minor': h['value']}
    if coupon and h['coupon']:
        out['coupon_bps'] = h['coupon']
    if face and h['face']:
        out['face_value_minor'] = h['face']
    if h['perpetual']:
        out['perpetual'] = True
    elif mat and h['mat']:
        out['matures_on'] = h['mat'].isoformat()
    elif year and h['year']:
        out['maturity_year'] = h['year']
    return out


def cas_header_nsdl(cas_id, name, period_from, period_to, rupee):
    return '\n'.join([
        '                         NSDL Consolidated Account Statement',
        f'                                CAS ID : {cas_id}',
        f'            Statement for the period from {period_from} to {period_to}',
        '',
        name.upper(),
        f'FLAT {R.randint(101, 1204)}, {R.choice(["SUNRISE TOWERS", "PALM GROVE", "LAKE VISTA"])}',
        f'{R.choice(["ANDHERI WEST", "WHITEFIELD", "KAKKANAD", "JVC"])}',
        f'{R.choice(["MUMBAI 400053", "BENGALURU 560066", "KOCHI 682030", "DUBAI"])}',
        f'PAN : XXXXX{digits(4)}{R.choice("ABCDEFGHJK")}',
        '',
        f'Mobile: +91 XXXXXX{digits(4)}   Email: {name.split()[0].lower()}****@gmail.com',
        ''])


def cas_footer_nsdl():
    return '\n'.join([
        '',
        'Notes:',
        '1. The statement is based on information received from NSDL, CDSL and the Mutual Fund RTAs (CAMS, KFintech).',
        '2. Market value of securities is based on the closing price on the last trading day of the period.',
        '3. In case of any discrepancy please contact your Depository Participant within 30 days.',
        'NSDL Database Management Limited | 4th Floor, Trade World, Kamala Mills Compound, Lower Parel, Mumbai 400 013',
        f'Toll free: 1800 1020 990 | CIN U72900MH{R.randint(2004, 2010)}PLC{R.randint(100000, 999999)}',
        ''])


def write_cas():
    samples = []

    # 1. NSDL full statement with explicit columns, transactions section.
    rupee = '`'
    eqs = [equity() for _ in range(4)]
    b1 = bond_row('SHRIVARDHAN FINANCE LIMITED SR-IV 9.10% SECURED NCD', 910, 100000, 75, 100420,
                  mat=D(2029, 4, 18))
    b2 = bond_row('NORTHGATE HOUSING FINANCE LIMITED 8.35% 2031', 835, 10000000, 3, 10124550, mat=D(2031, 7, 21))
    g1 = bond_row('7.18% GOVT. STOCK 2033', 718, 10000, 500, 10185, mat=D(2033, 8, 14), sec='government', prefix='GS')
    s1 = bond_row('SGB 2.50% 2028 SERIES III', 250, None, 12, 781200, mat=D(2028, 9, 26), sec='goldBond', prefix='GS')
    funds = [(isin('INF', '01'), 'NORTHERN STAR CORPORATE BOND FUND - DIRECT PLAN - GROWTH', digits(8),
              '1523.421', '38.4512'),
             (isin('INF', '01'), 'TRIVENI FLEXI CAP FUND - DIRECT GROWTH', digits(8), '402.118', '112.9000')]
    lines = [cas_header_nsdl(f'NC{digits(8)}', person(), '01-Nov-2026', '30-Nov-2026', rupee)]
    tot_demat = sum(h['value'] for h in eqs) + sum(h['value'] for h in (b1, b2, g1, s1))
    fvals = [round(float(u) * float(n) * 100) for _, _, _, u, n in funds]
    lines += ['YOUR CONSOLIDATED PORTFOLIO VALUE', f'{rupee} {inr(tot_demat + sum(fvals))}', '',
              'Summary of value of holdings of the investor as on 30-Nov-2026', '',
              f'Account Type          Account Details                                    No. of ISINs / Schemes     Value in {rupee}',
              f'NSDL Demat Account    HDFC BANK LIMITED DP ID:IN301549 Client ID:{digits(8)}   {len(eqs) + 4:<26} {inr(tot_demat)}',
              f'Mutual Fund Folios    2 Folios                                            2                          {inr(sum(fvals))}',
              '', 'NSDL Demat Account', f'HDFC BANK LIMITED   DP ID:IN301549   Client ID:{digits(8)}', '',
              'Equities (E)',
              f'{"ISIN":<14}{"Stock Symbol":<14}{"Company Name":<34}{"Face Value":>11}{"No. of Shares":>15}{"Market Price in " + rupee:>20}{"Value in " + rupee:>16}']
    for h in eqs:
        lines.append(f'{h["isin"]:<14}{h["sym"]:<14}{h["name"]:<34}{"10.00":>11}{h["qty"]:>15}{inr(h["price"]):>20}{inr(h["value"]):>16}')
    lines += [f'{"Sub Total":>108}{inr(sum(h["value"] for h in eqs)):>16}', '',
              'Corporate Bonds (C)',
              f'{"ISIN":<14}{"Company Name":<52}{"Coupon Rate":>12}{"Maturity Date":>15}{"Face Value per bond in " + rupee:>26}{"No. of Bonds":>14}{"Market Price per bond in " + rupee:>28}{"Value in " + rupee:>16}']
    for h in (b1, b2):
        lines.append(f'{h["isin"]:<14}{h["name"]:<52}{h["coupon"] / 100:>12.2f}{fdate(h["mat"], "dmy_dash_mon"):>15}'
                     f'{inr(h["face"]):>26}{h["units"]:>14}{inr(h["price"]):>28}{inr(h["value"]):>16}')
    lines += [f'{"Sub Total":>161}{inr(b1["value"] + b2["value"]):>16}', '',
              'Government Securities (G)',
              f'{"ISIN":<14}{"Security Name":<30}{"Coupon Rate":>12}{"Maturity Date":>15}{"Face Value":>12}{"No. of Units":>14}{"Market Price":>14}{"Value in " + rupee:>16}',
              f'{g1["isin"]:<14}{g1["name"]:<30}{g1["coupon"] / 100:>12.2f}{fdate(g1["mat"], "dmy_dash_mon"):>15}{inr(g1["face"]):>12}'
              f'{g1["units"]:>14}{inr(g1["price"]):>14}{inr(g1["value"]):>16}', '',
              'Sovereign Gold Bonds (SGB)',
              f'{"ISIN":<14}{"Security":<30}{"Interest Rate":>14}{"Maturity Date":>15}{"No. of Units (grams)":>22}{"Market Price per gram":>23}{"Value in " + rupee:>16}',
              f'{s1["isin"]:<14}{s1["name"]:<30}{"2.50%":>14}{fdate(s1["mat"], "dmy_dash_mon"):>15}{s1["units"]:>22}{inr(s1["price"]):>23}{inr(s1["value"]):>16}',
              '', 'Mutual Fund Folios (F)',
              f'{"ISIN":<14}{"Scheme Name":<60}{"Folio No.":<12}{"No. of Units":>14}{"NAV in " + rupee:>12}{"Current Value in " + rupee:>20}']
    for (i, n, f, u, nav), v in zip(funds, fvals):
        lines.append(f'{i:<14}{n:<60}{f:<12}{u:>14}{nav:>12}{inr(v):>20}')
    lines += ['', 'Transactions for the period from 01-Nov-2026 to 30-Nov-2026', '',
              f'{"Date":<13}{"ISIN":<14}{"Security":<52}{"Transaction":<30}{"Quantity":>10}',
              f'{"07-Nov-2026":<13}{b1["isin"]:<14}{b1["name"]:<52}{"By Market Purchase":<30}{25:>10}',
              f'{"19-Nov-2026":<13}{eqs[0]["isin"]:<14}{eqs[0]["name"]:<52}{"To Market Sale":<30}{10:>10}',
              cas_footer_nsdl()]
    samples.append(dict(id='cas6_01_nsdl_columns', depository='nsdl', statement_date='2026-11-30',
                        holdings=[label(b1), label(b2), label(g1), label(s1, face=False)], equities=4, funds=2,
                        tags=['nsdl', 'explicit_columns', 'rupee_backtick', 'transactions', 'bond_fund_skipped'],
                        text='\n'.join(lines)))

    # 2. CDSL fixed width, details encoded in names (coupon, maturity, face value).
    eqs = [equity() for _ in range(3)]
    n1 = bond_row('KESARI MOTOR FINANCE LIMITED SR I 8.75 NCD 05JN28 FVRS1000', 875, 100000, 50, 100820,
                  mat=D(2028, 6, 5))
    n2 = bond_row('AMBUJA HOUSING FIN LTD SR B 9.25 LOA 30SP30 FVRS1LAC', 925, 10000000, 2, 10210075, mat=D(2030, 9, 30))
    tb = bond_row('364 DAYS TBILL 18MR27', None, None, 500, 9642, mat=D(2027, 3, 18), sec='government', prefix='TB')
    bo = f'1208{digits(12)}'
    hdr = (f'{"ISIN":<14}{"SECURITY":<62}{"CURRENT BAL":>13}{"FROZEN BAL":>12}{"PLEDGE BAL":>12}{"FREE BAL":>12}'
           f'{"MARKET PRICE / FACE VALUE":>27}{"VALUE":>16}')
    rows = []
    for h in eqs:
        rows.append(f'{h["isin"]:<14}{(h["name"] + " - EQ"):<62}{h["qty"]:>13.3f}{0:>12.3f}{0:>12.3f}{h["qty"]:>12.3f}'
                    f'{inr(h["price"]):>27}{inr(h["value"]):>16}')
    for h in (n1, n2, tb):
        rows.append(f'{h["isin"]:<14}{h["name"]:<62}{h["units"]:>13.3f}{0:>12.3f}{0:>12.3f}{h["units"]:>12.3f}'
                    f'{inr(h["price"]):>27}{inr(h["value"]):>16}')
    total = sum(h['value'] for h in eqs) + n1['value'] + n2['value'] + tb['value']
    text = '\n'.join([
        'CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED',
        'A Wing, 25th Floor, Marathon Futurex, N M Joshi Marg, Lower Parel (E), Mumbai - 400013',
        'CONSOLIDATED ACCOUNT STATEMENT (CAS) FOR THE PERIOD 01-11-2026 TO 30-11-2026',
        f'CAS ID : CC{digits(9)}', '',
        f'{person().upper()}', f'PAN : XXXXX{digits(4)}K', '',
        'SUMMARY OF YOUR PORTFOLIO', f'CDSL DEMAT ACCOUNTS  : 1   VALUE : {inr(total)}', 'MUTUAL FUND FOLIOS  : 0', '',
        f'DP NAME : ZENITH BROKING LIMITED        DP ID : 12081600        BO ID : {bo}',
        'BO STATUS : INDIVIDUAL - RESIDENT   NOMINEE : REGISTERED', '',
        'HOLDING STATEMENT AS ON 30-11-2026', hdr, '-' * len(hdr)] + rows + [
        '-' * len(hdr), f'{"PORTFOLIO VALUE":<150}{inr(total):>16}', '',
        'Note: Market price is the closing price on BSE/NSE as on the statement date. Where no market price is available,',
        'face value has been used for valuation.', '',
        'For any queries contact your DP or write to complaints@cdslindia.com. Toll free 1800 22 5533.'])
    samples.append(dict(id='cas6_02_cdsl_encoded_names', depository='cdsl', statement_date='2026-11-30',
                        holdings=[label(n1), label(n2), label(tb)], equities=3, funds=0,
                        tags=['cdsl', 'fixed_width', 'encoded_names', 'tbill'], text=text + '\n'))

    # 3. NSDL equity only.
    eqs = [equity() for _ in range(5)]
    lines = [cas_header_nsdl(f'NC{digits(8)}', person(), '01-Nov-2026', '30-Nov-2026', '₹'),
             'Summary of value of holdings of the investor as on 30-Nov-2026', '',
             f'NSDL Demat Account    ICICI BANK LIMITED DP ID:IN303028 Client ID:{digits(8)}    {inr(sum(h["value"] for h in eqs))}',
             '', 'NSDL Demat Account', '', 'Equities (E)',
             f'{"ISIN":<14}{"Company Name":<34}{"Face Value":>11}{"No. of Shares":>15}{"Market Price (₹)":>18}{"Value (₹)":>16}']
    for h in eqs:
        lines.append(f'{h["isin"]:<14}{h["name"]:<34}{"1.00":>11}{h["qty"]:>15}{inr(h["price"]):>18}{inr(h["value"]):>16}')
    lines += ['', 'Corporate Bonds (C)', 'No holdings', '', 'Government Securities (G)', 'No holdings', '',
              'Mutual Fund Folios (F)', 'You do not have any mutual fund folio.', cas_footer_nsdl()]
    samples.append(dict(id='cas6_03_nsdl_equity_only', depository='nsdl', statement_date='2026-11-30', holdings=[],
                        equities=5, funds=0, tags=['nsdl', 'equity_only', 'empty_sections'], text='\n'.join(lines)))

    # 4. CDSL with debt sounding equity names, a bond ETF, a gilt fund, and one real bond.
    eqs = [equity(n) for n in DEBT_NAMED_EQ[:5]]
    etf = dict(isin=isin('INF', '01'), name='BHARAT BOND ETF - APRIL 2032', qty=850, price=128450, value=850 * 128450)
    gilt_etf = dict(isin=isin('INF', '01'), name='NORTHERN STAR GILT 5 YEAR ETF', qty=300, price=26115, value=300 * 26115)
    rb = bond_row('ADITYAPUR POWER TRANSMISSION LIMITED', 795, 100000, 40, 99875, mat=D(2030, 9, 12))
    bo = f'1301{digits(12)}'
    hdr = f'{"ISIN":<14}{"SECURITY":<48}{"CURRENT BAL":>13}{"FREE BAL":>12}{"LENT BAL":>10}{"RATE":>14}{"VALUE":>16}'
    rows = [f'{h["isin"]:<14}{(h["name"] + " EQ"):<48}{h["qty"]:>13.3f}{h["qty"]:>12.3f}{0:>10.3f}{inr(h["price"]):>14}{inr(h["value"]):>16}'
            for h in eqs + [etf, gilt_etf]]
    total = sum(h['value'] for h in eqs + [etf, gilt_etf]) + rb['value']
    text = '\n'.join([
        'CDSL', 'CONSOLIDATED ACCOUNT STATEMENT', 'Statement for the period 01-11-2026 to 30-11-2026', '',
        f'Name : {person()}', f'PAN : XXXXX{digits(4)}M', '',
        f'DP : AXIS SECURITIES LIMITED   BO ID : {bo}', '',
        'EQUITY AND ETF HOLDINGS AS ON 30-11-2026', hdr] + rows + [
        '', 'BONDS / DEBENTURES AS ON 30-11-2026',
        f'{"ISIN":<14}{"ISSUER":<40}{"COUPON (%)":>12}{"MATURITY":>14}{"FACE VALUE":>12}{"QTY":>8}{"PRICE":>12}{"VALUE":>16}',
        f'{rb["isin"]:<14}{rb["name"]:<40}{rb["coupon"] / 100:>12.2f}{fdate(rb["mat"], "dmy_slash"):>14}{inr(rb["face"]):>12}'
        f'{rb["units"]:>8}{inr(rb["price"]):>12}{inr(rb["value"]):>16}', '',
        f'TOTAL PORTFOLIO VALUE : {inr(total)}', '',
        'Mutual fund units held in this demat account are shown above along with listed ETFs.',
        'This is a computer generated statement and does not require a signature.'])
    samples.append(dict(id='cas6_04_cdsl_debt_named_equities', depository='cdsl', statement_date='2026-11-30',
                        holdings=[label(rb)], equities=5, funds=2,
                        tags=['cdsl', 'debt_named_equity', 'bond_etf', 'gilt_etf'], text=text + '\n'))

    # 5. NSDL PDF extract with wrapped rows, page break, perpetual AT1 and an SDL with only a year.
    pb = bond_row('VARUNA BANK LIMITED 8.10% BASEL III COMPLIANT AT1 PERPETUAL BONDS SERIES I', 810, 1000000000, 1,
                  1004560000, perpetual=True)
    cb = bond_row('TUNGABHADRA INFRA FINANCE LTD 7.65% NCD', 765, 100000, 120, 99010, mat=D(2027, 12, 22))
    sdl = bond_row('8.05% KARNATAKA SDL 2030', 805, 10000, 200, 10240, year=2030, sec='government', prefix='SDL')
    eqs = [equity() for _ in range(2)]
    lines = [cas_header_nsdl(f'NC{digits(8)}', person(), '01-Nov-2026', '30-Nov-2026', '`'),
             'NSDL Demat Account', f'KOTAK SECURITIES LIMITED DP ID:IN303116 Client ID:{digits(8)}', '', 'Equities (E)',
             'ISIN Stock Symbol Company Name Face Value No. of Shares Market Price in ` Value in `']
    for h in eqs:
        lines.append(f'{h["isin"]} {h["sym"]} {h["name"]} 10.00 {h["qty"]} {inr(h["price"])} {inr(h["value"])}')
    lines += ['', 'Corporate Bonds (C)',
              'ISIN Company Name Coupon Rate Maturity Date Face Value per', 'bond in ` No. of Bonds Market Price per bond in ` Value in `',
              f'{pb["isin"]} VARUNA BANK LIMITED 8.10% BASEL III', 'COMPLIANT AT1 PERPETUAL BONDS SERIES I',
              f'8.10 Perpetual {inr(pb["face"])} {pb["units"]} {inr(pb["price"])} {inr(pb["value"])}',
              '', f'Page 2 of 4', '\f', 'NSDL Consolidated Account Statement', 'Corporate Bonds (C) (contd.)',
              f'{cb["isin"]} TUNGABHADRA INFRA FINANCE LTD 7.65%', 'NCD',
              f'7.65 {fdate(cb["mat"], "dmy_dash_mon")} {inr(cb["face"])} {cb["units"]} {inr(cb["price"])} {inr(cb["value"])}',
              f'Sub Total {inr(pb["value"] + cb["value"])}', '',
              'Government Securities (G)', 'ISIN Security Name Coupon Rate Maturity Date Face Value No. of Units Market Price Value in `',
              f'{sdl["isin"]} {sdl["name"]} 8.05 - {inr(sdl["face"])} {sdl["units"]} {inr(sdl["price"])} {inr(sdl["value"])}',
              '', 'Page 3 of 4', cas_footer_nsdl(), 'Page 4 of 4']
    samples.append(dict(id='cas6_05_nsdl_pdf_wrapped', depository='nsdl', statement_date='2026-11-30',
                        holdings=[label(pb, mat=False), label(cb), label(sdl, year=True)], equities=2, funds=0,
                        tags=['nsdl', 'pdf_wrapped', 'page_break', 'perpetual', 'sdl_year_only'], text='\n'.join(lines)))

    # 6. CDSL with two BO accounts.
    a1 = bond_row('MEGHNA SMALL FINANCE BANK LTD 10.15 TIER II 14FB33 FVRS1LAC', 1015, 10000000, 1, 10380000, mat=D(2033, 2, 14))
    a2 = bond_row('SGB 2.50% SR-II 2029-30', 250, None, 20, 779550, sec='goldBond', prefix='GS')
    a3 = bond_row('7.26% GS 2034', 726, 10000, 1000, 10312, year=2034, sec='government', prefix='GS')
    e1 = [equity() for _ in range(2)]
    e2 = [equity()]
    def blk(bo, dp, hs, eqs_):
        h = f'{"ISIN":<14}{"SECURITY":<60}{"CURRENT BAL":>13}{"FREE BAL":>12}{"PLEDGE BAL":>12}{"MKT PRICE":>13}{"VALUE":>16}'
        out = [f'DP NAME : {dp}   BO ID : {bo}', 'HOLDING STATEMENT AS ON 30-11-2026', h]
        for e in eqs_:
            out.append(f'{e["isin"]:<14}{(e["name"] + "-EQ"):<60}{e["qty"]:>13.3f}{e["qty"]:>12.3f}{0:>12.3f}{inr(e["price"]):>13}{inr(e["value"]):>16}')
        for b in hs:
            out.append(f'{b["isin"]:<14}{b["name"]:<60}{b["units"]:>13.3f}{b["units"]:>12.3f}{0:>12.3f}{inr(b["price"]):>13}{inr(b["value"]):>16}')
        out.append(f'{"ACCOUNT VALUE":<124}{inr(sum(x["value"] for x in eqs_ + hs)):>16}')
        return out
    text = '\n'.join([
        'CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED',
        'CONSOLIDATED ACCOUNT STATEMENT (CAS) FOR THE PERIOD 01-11-2026 TO 30-11-2026', f'CAS ID : CC{digits(9)}', '',
        f'{person().upper()}', '', 'CDSL DEMAT ACCOUNTS : 2', ''] +
        blk(f'1203{digits(12)}', 'MERIDIAN CAPITAL SERVICES LTD', [a1], e1) + ['', ''] +
        blk(f'1208{digits(12)}', 'ZENITH BROKING LIMITED', [a2, a3], e2) + [
        '', 'Valuation of Sovereign Gold Bonds is at the RBI reference price of gold per gram.',
        'Government securities held through RBI Retail Direct are not part of this statement.'])
    samples.append(dict(id='cas6_06_cdsl_two_accounts', depository='cdsl', statement_date='2026-11-30',
                        holdings=[label(a1), label(a2, face=False), label(a3, face=False, year=True)], equities=3, funds=0,
                        tags=['cdsl', 'two_accounts', 'encoded_names', 'sgb', 'gsec_year_only'], text=text + '\n'))
    return samples


# ---------------------------------------------------------------- main
def plan(items):
    out = []
    for fn, n, ctxs in items:
        for i in range(n):
            out.append((fn, dict(ctxs[i % len(ctxs)]) if ctxs else {}))
    R.shuffle(out)
    return out


def build(entries, kind, id_prefix, source_of):
    cases = []
    for fn, ctx in entries:
        ctx['t'] = recv_dt()
        res = fn(ctx)
        t = ctx['t']
        frm, subject, body, tags = finalize(res, res['entity'], kind, t)
        e = res.get('expect')
        cases.append({
            'id': f'{id_prefix}{len(cases) + 1:03d}',
            'source': source_of(res, fn),
            'country': res['entity']['country'],
            'tags': tags,
            'from': frm,
            'subject': subject,
            'body': body,
            'received_at': recv_str(t),
            'expect': e,
        })
    return cases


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


def main():
    IN, AE = {'country': 'IN'}, {'country': 'AE'}
    ins_pos = plan([
        (t_rd_life_due, 4, [IN, IN, AE, IN]), (t_rd_general_expiry, 7, [IN, AE]), (t_rd_takaful, 2, None),
        (t_rd_grace, 2, None), (t_rd_lapse_revival, 2, [IN, AE]), (t_rd_sms, 2, None), (t_rd_broker, 2, None),
        (t_rd_subject_only, 2, [IN, AE]), (t_rd_quoted, 2, [AE, IN]), (t_rd_no_year, 1, None), (t_rd_multi, 1, None),
        (t_pp_receipt, 6, [IN, IN, AE]), (t_pp_autodebit, 5, [IN, AE]), (t_pp_online, 3, None),
        (t_pp_tax_invoice, 3, None), (t_pp_takaful, 2, None), (t_pp_subject_only, 2, [AE, IN]),
        (t_pp_pdf_columns, 3, None),
        (t_pi_schedule, 7, [IN, AE]), (t_pi_life, 3, [IN, AE, IN]), (t_pi_hr_group, 3, [AE, IN]),
        (t_pi_travel, 2, [AE, IN]), (t_pi_subject_only, 2, [IN, AE]), (t_pi_motor_ae, 2, None),
        (t_cu_insurer, 9, [dict(country=c, status=s) for c, s in
                           [('IN', 'submitted'), ('AE', 'approved'), ('IN', 'paid'), ('AE', 'rejected'),
                            ('IN', 'info_requested'), ('AE', 'submitted'), ('IN', 'approved'), ('AE', 'paid'),
                            ('IN', 'rejected')]]),
        (t_cu_tpa, 8, [dict(country=c, status=s) for c, s in
                       [('IN', 'submitted'), ('IN', 'approved'), ('AE', 'paid'), ('IN', 'info_requested'),
                        ('AE', 'approved'), ('IN', 'paid'), ('AE', 'submitted'), ('IN', 'rejected')]]),
        (t_cu_quoted, 1, None), (t_cu_travel, 2, [AE, IN]),
        (t_pe_surrender, 3, [IN, AE, IN]), (t_pe_cancel, 3, [AE, IN, AE]), (t_pe_freelook, 2, None),
        (t_pe_lapsed, 2, [IN, AE]),
    ])
    ins_cases = build(ins_pos, 'ins', 'ins6-', lambda r, fn: r['expect']['kind'])
    neg_entries = plan([(fn, n, None) for fn, n in INS_NEG])
    ins_negs = build(neg_entries, 'ins', 'ins6-n', lambda r, fn: 'neg_' + fn.__name__[2:])

    CORP = {'corp': True}
    dep_pos = plan([
        (t_fo_bank, 7, [IN, AE]), (t_fo_pdf_advice, 2, None), (t_fo_tax_saver, 3, None), (t_fo_nri, 3, None),
        (t_fo_corporate, 3, None), (t_fo_islamic, 2, None), (t_fo_subject_only, 2, [IN, AE]), (t_fo_senior, 1, None),
        (t_fo_global, 2, None),
        (t_fr_renewed, 10, [IN, AE, IN, AE, CORP]), (t_fr_quoted, 2, [IN, AE]),
        (t_fm_matured, 10, [IN, AE, IN, CORP, IN]), (t_fm_subject_only, 2, None),
        (t_fc_closed, 13, [IN, AE, IN, AE, IN, CORP]),
        (t_fn_notice, 18, [IN, AE, IN, CORP, AE]),
    ])
    src_map = {'t_fn_notice': 'renewal_notice'}
    dep_cases = build(dep_pos, 'dep', 'dep6-', lambda r, fn: src_map.get(fn.__name__, r['expect']['kind']))
    dneg_entries = plan([(fn, n, None) for fn, n in DEP_NEG])
    dep_negs = build(dneg_entries, 'dep', 'dep6-n', lambda r, fn: 'neg_' + fn.__name__[3:])

    allins = ins_cases + ins_negs
    alldep = dep_cases + dep_negs
    apply_fixes(allins)
    apply_fixes(alldep)
    cas = write_cas()

    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'cases': allins}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'cases': alldep}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    labels = []
    for s in cas:
        fn = f'cas/{s["id"]}.txt'
        with open(os.path.join(OUT, fn), 'w', encoding='utf-8') as f:
            f.write(s['text'])
        labels.append({k: v for k, v in s.items() if k != 'text'} | {'file': fn})
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'samples': labels}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    from collections import Counter
    print('insurance', len(ins_cases), 'positives', len(ins_negs), 'negatives', Counter(c['source'] for c in ins_cases))
    print('deposit', len(dep_cases), 'positives', len(dep_negs), 'negatives', Counter(c['source'] for c in dep_cases))
    print('cas', len(cas))


if __name__ == '__main__':
    main()
