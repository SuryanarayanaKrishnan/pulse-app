#!/usr/bin/env python3
"""Fresh held-out batch 19 for Pulse's mail readers (Dec 29 2026).

Writes test/fixtures/fresh_heldout_19/{insurance.json, deposit.json,
cas_labels.json, cas_*.txt}. Deterministic (seed 190261229). Every name,
number, address and policy / account number is made up. Insurer, bank and
depository brand names are real so the mails read like real ones.

Written from general knowledge of real-world mail, without reading the
readers' code, their tests, any earlier held-out generator or checker or any
earlier batch's fixtures. Self-checked by tool/check_fresh_heldout_19.py.

Label rules (a field is labelled only where the mail itself prints it):
- insurance kind: renewal_due (renewal / premium due notice for an existing
  policy), premium_paid (a premium or contribution was received; a renewal
  that is confirmed together with its payment also accepts policy_issued as
  kind_alt), policy_issued (new policy or certificate issued / enrolled),
  claim_update, policy_ended.
- insurer: the insurer or takaful operator carrying the risk (never the
  broker, aggregator, bank or TPA that sent the mail); aliases are lower case
  names that appear whole word in the mail.
- policy_kind: only where a generic kind word is printed (term, health,
  mediclaim, car, motor, travel, home, ULIP, endowment ...). Critical
  illness = health (alt other); personal accident, cyber, pet = other
  (personal accident alt health); family takaful protection = life_term (alt
  life_savings).
- renews_on: renewal_due = the due date / expiry date the notice gives (the
  due date, not the end of a grace period); policy_issued = the last day of
  cover as printed, or for life plans the next premium due date;
  premium_paid = the next due date / renewal date where printed.
- start_on: first day of cover (policy_issued only).
- paid_on: the date the premium was received or debited (premium_paid).
- premium_minor: the total paid or payable including GST / VAT, in minor
  units of the mail's currency. currency: currency of the labelled amounts.
- sum_insured_minor: sum insured / sum assured / cover / IDV.
- policy_last4: last four letters or digits of the policy (or certificate)
  number, never of a claim number.
- claim_status: submitted, info_requested, approved, paid, rejected.
  claim_amount_minor: paid -> amount paid / settled; approved -> amount
  approved / authorised; submitted, info_requested, rejected -> amount
  claimed. Unlabelled when the mail prints no amount for that status.
- end_reason: surrendered, cancelled, lapsed.
- FD kind: opened, renewed, matured, closed (closed early / premature).
  Advance renewal notices carry the tag notice; auto renewal notices are
  renewed (alt matured), payout notices matured (alt renewed).
- FD bank: the bank / NBFC / post office holding the deposit (not the app
  that sold it). country IN or AE. principal: the deposit amount (renewed:
  the new deposit amount). rate_bps: the interest / profit rate in basis
  points. start_on: value / opening / renewal date. matures_on: maturity
  date. maturity_amount: the amount payable or paid at maturity (closed: the
  amount paid out). last4: last four digits of the deposit / FD account
  number. Not scored: the rate on early closures that print both the
  contracted and the reduced rate; start_on on advance notices (the
  renewal has not happened yet).
- CAS: depository = the one that issued the statement; statement_date = the
  holdings "as on" date (not the date the file was generated). One label row
  per debt holding (corporateBond, government, goldBond); coupon_bps where a
  coupon is printed, face_value where printed, matures_on where a full date
  is printed, else maturity_year where only a year is printed, perpetual for
  perpetual bonds. equities / funds = count of non-debt rows (informative).
"""
import datetime as dt
import html as htmlmod
import json
import os
import random
import re
import sys

SEED = 190261229
R = random.Random(SEED)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_19')
D = dt.date

MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']


def pick(seq):
    return R.choice(seq)


def digits(n):
    s = str(R.randint(1, 9))
    return s + ''.join(R.choice('0123456789') for _ in range(n - 1))


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th') }"


def fdate(d, st):
    dd, mm, yy = d.day, d.month, d.year
    return {
        'dmy_slash': f'{dd:02d}/{mm:02d}/{yy}',
        'dmy_dash': f'{dd:02d}-{mm:02d}-{yy}',
        'dmy_dot': f'{dd:02d}.{mm:02d}.{yy}',
        'd_mon_y': f'{dd:02d}-{MON[mm-1]}-{yy}',
        'd_mon_y_up': f'{dd:02d}-{MON[mm-1].upper()}-{yy}',
        'd_mon_y_sp': f'{dd} {MON[mm-1]} {yy}',
        'd_month_y': f'{dd} {MONTH[mm-1]} {yy}',
        'month_d_y': f'{MONTH[mm-1]} {dd}, {yy}',
        'mon_d_y': f'{MON[mm-1]} {dd}, {yy}',
        'iso': f'{yy}-{mm:02d}-{dd:02d}',
        'ord': f'{ordinal(dd)} {MONTH[mm-1]} {yy}',
        'd_mon_yy': f'{dd:02d}-{MON[mm-1]}-{yy % 100:02d}',
        'dmonyyyy': f'{dd:02d}{MON[mm-1].upper()}{yy}',
        'mdy_slash': f'{mm:02d}/{dd:02d}/{yy}',
    }[st]


DS_IN = ['dmy_slash', 'dmy_dash', 'd_mon_y', 'd_mon_y_up', 'd_mon_y_sp',
         'd_month_y', 'ord', 'd_mon_yy', 'dmy_dot', 'dmonyyyy']
DS_AE = ['dmy_slash', 'd_mon_y_sp', 'd_month_y', 'month_d_y', 'iso',
         'mon_d_y', 'd_mon_y']


def iso(d):
    return None if d is None else d.isoformat()


def group_ind(n):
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


def group_west(n):
    return f'{n:,}'


def famt(minor, style):
    whole, frac = divmod(minor, 100)
    if style.endswith('0') and frac == 0:
        dec = ''
    else:
        dec = f'.{frac:02d}'
    if style.startswith('ind'):
        return group_ind(whole) + dec
    if style.startswith('west'):
        return group_west(whole) + dec
    if style.startswith('eu'):
        return f'{whole:,}'.replace(',', '.') + f',{frac:02d}'
    if style.startswith('sp'):
        return f'{whole:,}'.replace(',', ' ') + dec
    return str(whole) + dec


SYM = {
    'INR': ['Rs.', 'Rs. ', 'Rs ', '₹', '₹ ', 'INR ', 'INR'],
    'AED': ['AED ', 'AED', 'Dhs ', 'Dhs. ', 'AED '],
    'USD': ['USD ', 'US$ ', '$'],
    'EUR': ['EUR ', '€'],
    'GBP': ['GBP ', '£'],
}


def money(minor, cur, style=None, sym=None, suffix=False):
    if style is None:
        style = pick(['ind2', 'ind0', 'west2', 'plain2', 'ind2'] if cur == 'INR'
                     else ['west2', 'west0', 'plain2', 'west2'])
    if sym is None:
        sym = pick(SYM[cur])
    s = sym + famt(minor, style)
    if suffix and cur == 'INR':
        s += '/-'
    return s


def lakh_words(minor):
    """'5 lakh' style when exact, else None."""
    rupees = minor // 100
    if minor % 100:
        return None
    if rupees % 10000000 == 0:
        return f'{rupees // 10000000} crore'
    if rupees % 100000 == 0:
        return f'{rupees // 100000} lakh'
    if rupees % 50000 == 0 and rupees >= 100000:
        return f'{rupees / 100000:g} lakh'
    return None


def last4(pn):
    return re.sub(r'[^A-Za-z0-9]', '', pn)[-4:].upper()


def mask(pn, ch='X', keep=4):
    a = re.sub(r'[^A-Za-z0-9]', '', pn)
    return ch * max(4, len(a) - keep) + a[-keep:]


def rnd_minor(lo, hi, paise=True):
    v = R.randint(lo, hi) * 100
    if paise and R.random() < 0.5:
        v += R.randint(1, 99)
    return v


def with_gst(base_rupees, rate=18):
    return round(base_rupees * 100 * (100 + rate) / 100)


def recv(d, tz='+05:30', hour=None):
    h = hour if hour is not None else R.randint(6, 22)
    return f'{d.isoformat()}T{h:02d}:{R.randint(0, 59):02d}:00{tz}'


FIRST_IN = ['Aarav', 'Ishita', 'Kabir', 'Meera', 'Vivaan', 'Ananya', 'Rohit',
            'Sneha', 'Arjun', 'Pooja', 'Nikhil', 'Divya', 'Karthik', 'Lavanya',
            'Sourav', 'Riya', 'Harish', 'Tanvi', 'Manoj', 'Shalini']
LAST_IN = ['Venkatraman', 'Bhattacharjee', 'Kulkarni', 'Nair', 'Deshpande',
           'Iyengar', 'Chatterjee', 'Malhotra', 'Pillai', 'Rathore',
           'Subramanian', 'Ghoshal', 'Menon', 'Saxena', 'Bhandari']
FIRST_AE = ['Omar', 'Fatima', 'Rashid', 'Mariam', 'Yousef', 'Layla', 'Daniel',
            'Priya', 'Sameer', 'Hessa', 'Tariq', 'Noura']
LAST_AE = ['Al Marzooqi', 'Haddad', 'Khoury', 'Fernandes', 'Al Suwaidi',
           'Rahman', 'Qureshi', 'D\'Souza', 'Al Nuaimi', 'Saleh']


def name_in():
    return f'{pick(FIRST_IN)} {pick(LAST_IN)}'


def name_ae():
    return f'{pick(FIRST_AE)} {pick(LAST_AE)}'


def vehicle_in():
    return (f"{pick(['MH', 'KA', 'TN', 'DL', 'WB', 'KL', 'TS', 'GJ'])}"
            f"{R.randint(1, 50):02d}{pick(['AB', 'CD', 'KQ', 'MZ', 'HT'])}"
            f"{R.randint(1000, 9999)}")


def vehicle_ae():
    return f"{pick(['Dubai', 'Abu Dhabi', 'Sharjah'])} {pick('ABCDJKLMN')} {R.randint(10000, 99999)}"


def isin_check(body11):
    s = ''.join(str(int(c, 36)) for c in body11)
    total = 0
    for i, ch in enumerate(reversed(s)):
        n = int(ch)
        if i % 2 == 0:
            n *= 2
            if n > 9:
                n -= 9
        total += n
    return body11 + str((10 - total % 10) % 10)


def wrap_html(inner, brand, color='#0b3d91'):
    return (
        '<!DOCTYPE html><html><head><meta charset="utf-8">'
        f'<title>{htmlmod.escape(brand)}</title></head>'
        '<body style="margin:0;padding:0;background:#f4f4f4;font-family:Arial,sans-serif">'
        '<table width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center">'
        f'<table width="600" style="background:#fff"><tr><td style="background:{color};color:#fff;padding:14px 20px;font-size:18px">'
        f'<b>{htmlmod.escape(brand)}</b></td></tr><tr><td style="padding:20px;font-size:14px;color:#333">'
        f'{inner}</td></tr><tr><td style="padding:12px 20px;font-size:11px;color:#888">'
        'This is a system generated e-mail. Please do not reply to this e-mail.'
        '<br>&copy; 2027 All rights reserved. <a href="https://example.invalid/unsubscribe">Unsubscribe</a>'
        '</td></tr></table></td></tr></table></body></html>')


def html_rows(rows, label_style='padding:6px 10px;border:1px solid #ddd;background:#fafafa',
              value_style='padding:6px 10px;border:1px solid #ddd'):
    out = ['<table cellpadding="0" cellspacing="0" style="border-collapse:collapse;width:100%">']
    for k, v in rows:
        out.append(f'<tr><td style="{label_style}">{htmlmod.escape(k)}</td>'
                   f'<td style="{value_style}"><b>{htmlmod.escape(v)}</b></td></tr>')
    out.append('</table>')
    return ''.join(out)


def p(text):
    return f'<p style="margin:0 0 12px">{htmlmod.escape(text)}</p>'


def forward_wrap(fwd_from_name, fwd_from_addr, orig_from, orig_date, orig_subject,
                 orig_to, body, note):
    return (f'{note}\n\n---------- Forwarded message ---------\n'
            f'From: {orig_from}\nDate: {orig_date}\nSubject: {orig_subject}\n'
            f'To: {orig_to}\n\n{body}\n\n-- \n{fwd_from_name}\nSent from my iPhone')


def quote_lines(text):
    return '\n'.join('> ' + ln if ln else '>' for ln in text.split('\n'))


def pdf_layout(lines, width=96):
    """Mimic pdftotext -layout: label left, value pushed right, page footer."""
    out = []
    for ln in lines:
        if isinstance(ln, tuple):
            k, v = ln
            gap = max(2, width // 2 - len(k))
            out.append(f'   {k}{" " * gap}{v}')
        else:
            out.append(ln)
    return '\n'.join(out)


TAG_LINES = {
    'hindi_ins': 'आपकी पॉलिसी से जुड़ी जानकारी नीचे दी गई है। कृपया इसे सुरक्षित रखें।',
    'hindi_fd': 'आपकी सावधि जमा (एफडी) की जानकारी नीचे दी गई है।',
    'arabic_ins': 'عزيزي العميل، نشكركم على ثقتكم. تفاصيل وثيقة التأمين الخاصة بكم أدناه.',
    'arabic_fd': 'عزيزي العميل، تفاصيل وديعتكم لأجل مبينة أدناه.',
    'tamil_ins': 'உங்கள் காப்பீட்டு பாலிசி விவரங்கள் கீழே கொடுக்கப்பட்டுள்ளன.',
    'tamil_fd': 'உங்கள் நிலை வைப்பு விவரங்கள் கீழே கொடுக்கப்பட்டுள்ளன.',
    'bengali_ins': 'আপনার বিমা পলিসির বিবরণ নিচে দেওয়া হল।',
    'bengali_fd': 'আপনার স্থায়ী আমানতের বিবরণ নিচে দেওয়া হল।',
}


# --------------------------------------------------------------- insurers
def pn_style(st, yr=2027):
    return {
        'lic': lambda: digits(9),
        'n8': lambda: digits(8),
        'n10': lambda: digits(10),
        'n12': lambda: digits(12),
        'star': lambda: f'P/{digits(6)}/01/{yr}/{digits(6)}',
        'care': lambda: digits(8),
        'lombard': lambda: f'{digits(4)}/{digits(8)}/{R.randint(10, 99)}/{digits(4)}',
        'ergo': lambda: f'2{digits(15)}',
        'psu': lambda: f'{digits(6)}{R.randint(10, 99)}{yr % 100}{digits(8)}',
        'digit': lambda: f'D{digits(9)}',
        'acko': lambda: f'DCCR{digits(8)}',
        'bajaj': lambda: f'OG-{yr % 100 + 1}-{digits(4)}-{digits(4)}-{digits(8)}',
        'tata': lambda: f'{digits(4)}/{digits(4)}/{digits(4)}',
        'niva': lambda: f'3{digits(8)}',
        'ae_mot': lambda: f'P/{R.randint(10, 99)}/{yr}/MOT/{digits(6)}',
        'ae_med': lambda: f'HC-{yr}-{digits(7)}',
        'ae_trv': lambda: f'TRV{yr % 100}{digits(7)}',
        'ae_hom': lambda: f'HH/{yr}/{digits(6)}',
        'ae_life': lambda: f'{pick(["UL", "TL", "FT"])}{digits(8)}',
        'tak': lambda: f'TKF-{digits(3)}-{digits(6)}',
        'intl': lambda: f'{digits(3)}-{digits(3)}-{digits(4)}',
    }[st]()


INSURERS = {
    # key: display, aliases, domain, sms sender, country, lines, number style
    'lic': ('LIC of India', ['lic', 'lic of india', 'life insurance corporation of india'], 'licindia.in', 'LICIND', 'IN', ['term', 'endow'], 'lic'),
    'hdfclife': ('HDFC Life', ['hdfc life'], 'hdfclife.com', 'HDFCLI', 'IN', ['term', 'ulip', 'endow'], 'n8'),
    'ipru': ('ICICI Prudential Life Insurance', ['icici prudential', 'icici pru', 'icici prudential life'], 'iciciprulife.com', 'IPRULI', 'IN', ['term', 'ulip', 'endow'], 'n8'),
    'sbilife': ('SBI Life Insurance', ['sbi life'], 'sbilife.co.in', 'SBILIF', 'IN', ['term', 'ulip', 'endow'], 'n10'),
    'maxlife': ('Axis Max Life Insurance', ['axis max life', 'max life'], 'axismaxlife.com', 'AXSMAX', 'IN', ['term', 'ulip', 'endow'], 'n10'),
    'tataaia': ('Tata AIA Life Insurance', ['tata aia', 'tata aia life'], 'tataaia.com', 'TATAIA', 'IN', ['term', 'ulip'], 'n10'),
    'pnbmet': ('PNB MetLife India Insurance', ['pnb metlife'], 'pnbmetlife.com', 'PNBMET', 'IN', ['term', 'endow'], 'n8'),
    'absli': ('Aditya Birla Sun Life Insurance', ['aditya birla sun life', 'absli'], 'adityabirlasunlifeinsurance.com', 'ABSLIF', 'IN', ['term', 'ulip', 'endow'], 'n10'),
    'kotaklife': ('Kotak Mahindra Life Insurance', ['kotak life', 'kotak mahindra life'], 'kotaklife.com', 'KOTAKL', 'IN', ['term', 'endow'], 'n8'),
    'canhsbc': ('Canara HSBC Life Insurance', ['canara hsbc life', 'canara hsbc'], 'canarahsbclife.com', 'CHLIFE', 'IN', ['term', 'ulip'], 'n10'),
    'star': ('Star Health and Allied Insurance', ['star health'], 'starhealth.in', 'STARHI', 'IN', ['health', 'ci', 'pa', 'travel'], 'star'),
    'care': ('Care Health Insurance', ['care health'], 'careinsurance.com', 'CAREHI', 'IN', ['health', 'ci', 'travel'], 'care'),
    'niva': ('Niva Bupa Health Insurance', ['niva bupa'], 'nivabupa.com', 'NIVABP', 'IN', ['health', 'ci', 'pa'], 'niva'),
    'manipal': ('ManipalCigna Health Insurance', ['manipalcigna', 'manipal cigna'], 'manipalcigna.com', 'MCIGNA', 'IN', ['health', 'pa'], 'n12'),
    'abhi': ('Aditya Birla Health Insurance', ['aditya birla health'], 'adityabirlacapital.com', 'ABHICL', 'IN', ['health', 'ci'], 'n12'),
    'ergo': ('HDFC ERGO General Insurance', ['hdfc ergo'], 'hdfcergo.com', 'HDFCER', 'IN', ['health', 'motor', 'bike', 'home', 'travel', 'cyber', 'pa'], 'ergo'),
    'lombard': ('ICICI Lombard General Insurance', ['icici lombard'], 'icicilombard.com', 'ICICIL', 'IN', ['health', 'motor', 'bike', 'home', 'travel', 'pa'], 'lombard'),
    'bajajgen': ('Bajaj Allianz General Insurance', ['bajaj allianz', 'bajaj allianz general', 'bajaj general'], 'bajajallianz.co.in', 'BAJAJA', 'IN', ['health', 'motor', 'bike', 'pet', 'travel', 'home'], 'bajaj'),
    'tataaig': ('Tata AIG General Insurance', ['tata aig'], 'tataaig.com', 'TATAIG', 'IN', ['motor', 'bike', 'travel', 'health', 'cyber'], 'tata'),
    'nia': ('The New India Assurance Co. Ltd.', ['new india assurance', 'new india'], 'newindia.co.in', 'NIACLT', 'IN', ['health', 'motor', 'group', 'home'], 'psu'),
    'uiic': ('United India Insurance Company Limited', ['united india insurance', 'united india'], 'uiic.co.in', 'UIICHO', 'IN', ['health', 'motor', 'group'], 'psu'),
    'oic': ('The Oriental Insurance Company Ltd', ['oriental insurance'], 'orientalinsurance.org.in', 'ORINSR', 'IN', ['health', 'motor', 'group'], 'psu'),
    'digit': ('Go Digit General Insurance', ['go digit', 'digit'], 'godigit.com', 'GODIGT', 'IN', ['motor', 'bike', 'travel', 'health', 'home'], 'digit'),
    'acko': ('ACKO General Insurance', ['acko'], 'acko.com', 'ACKOIN', 'IN', ['motor', 'bike', 'health'], 'acko'),
    'sbigen': ('SBI General Insurance', ['sbi general'], 'sbigeneral.in', 'SBIGEN', 'IN', ['health', 'motor', 'home', 'pa'], 'n12'),
    'royal': ('Royal Sundaram General Insurance', ['royal sundaram'], 'royalsundaram.in', 'RSGINS', 'IN', ['motor', 'health'], 'n10'),
    'iffco': ('IFFCO Tokio General Insurance', ['iffco tokio'], 'iffcotokio.co.in', 'ITGIIN', 'IN', ['motor', 'bike', 'health'], 'n10'),
    'zuno': ('Zuno General Insurance', ['zuno'], 'hizuno.com', 'ZUNOGI', 'IN', ['motor', 'bike', 'health'], 'n12'),
    # UAE
    'sukoon': ('Sukoon Insurance', ['sukoon'], 'sukoon.com', 'Sukoon', 'AE', ['motor', 'health', 'home', 'travel'], 'ae_mot'),
    'orient': ('Orient Insurance PJSC', ['orient insurance', 'orient'], 'insuranceuae.com', 'ORIENT', 'AE', ['motor', 'health', 'home', 'travel'], 'ae_mot'),
    'adnic': ('ADNIC', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'ADNIC', 'AE', ['motor', 'health', 'home', 'travel'], 'ae_mot'),
    'daman': ('Daman (National Health Insurance Company)', ['daman', 'national health insurance company'], 'damanhealth.ae', 'DAMAN', 'AE', ['health'], 'ae_med'),
    'gig': ('GIG Gulf', ['gig gulf', 'gig'], 'gig-gulf.com', 'GIGGulf', 'AE', ['motor', 'health', 'travel', 'home'], 'ae_mot'),
    'dic': ('Dubai Insurance Company', ['dubai insurance'], 'dubins.ae', 'DubaiIns', 'AE', ['health', 'motor', 'home'], 'ae_med'),
    'salama': ('Salama Islamic Arab Insurance', ['salama'], 'salama.ae', 'SALAMA', 'AE', ['takaful_family', 'takaful_med', 'motor'], 'tak'),
    'tkemarat': ('Takaful Emarat', ['takaful emarat'], 'takafulemarat.com', 'TKEMARAT', 'AE', ['takaful_family', 'takaful_med'], 'tak'),
    'watania': ('Watania Takaful', ['watania', 'watania takaful'], 'watania.ae', 'WATANIA', 'AE', ['takaful_med', 'motor', 'travel'], 'tak'),
    'metlife': ('MetLife (Gulf)', ['metlife'], 'metlife.ae', 'MetLife', 'AE', ['term', 'endow', 'ci', 'pa'], 'ae_life'),
    'zurich': ('Zurich International Life', ['zurich international life', 'zurich'], 'zurich.ae', 'Zurich', 'AE', ['term', 'ulip'], 'ae_life'),
    'liva': ('Liva Insurance', ['liva'], 'livainsurance.com', 'LIVA', 'AE', ['motor', 'home', 'travel'], 'ae_mot'),
    'union': ('Union Insurance', ['union insurance'], 'unioninsuranceuae.com', 'UNIONINS', 'AE', ['motor', 'health', 'pet'], 'ae_mot'),
    'bupa': ('Bupa Global', ['bupa global', 'bupa'], 'bupaglobal.com', 'BupaGlb', 'AE', ['health'], 'intl'),
    'allianz': ('Allianz Partners', ['allianz partners', 'allianz'], 'allianz-partners.com', 'Allianz', 'AE', ['travel', 'health'], 'intl'),
}

PT = {
    'term': ('life_term', None, ['term plan', 'term insurance plan', 'term life cover', 'Term Life Protect plan']),
    'ulip': ('life_savings', None, ['ULIP', 'unit linked insurance plan', 'ULIP (Wealth Builder)']),
    'endow': ('life_savings', None, ['endowment plan', 'money back plan', 'guaranteed savings plan', 'Jeevan endowment policy']),
    'health': ('health', None, ['health insurance', 'family floater health policy', 'mediclaim policy', 'health plan']),
    'group': ('health', None, ['group health insurance', 'group mediclaim policy', 'corporate group health cover']),
    'ci': ('health', 'other', ['critical illness plan', 'critical illness cover']),
    'pa': ('other', 'health', ['personal accident policy', 'personal accident cover']),
    'motor': ('motor', None, ['car insurance', 'private car package policy', 'motor insurance', 'comprehensive motor policy']),
    'bike': ('motor', None, ['two wheeler insurance', 'bike insurance']),
    'travel': ('travel', None, ['travel insurance', 'overseas travel policy', 'single trip travel insurance']),
    'home': ('home', None, ['home insurance', 'householder policy', 'home contents insurance']),
    'cyber': ('other', None, ['personal cyber insurance', 'cyber insurance cover']),
    'pet': ('other', None, ['pet insurance', 'pet dog insurance']),
    'takaful_med': ('health', None, ['medical takaful plan', 'health takaful cover']),
    'takaful_family': ('life_term', 'life_savings', ['family takaful protection plan']),
}

SI_WORD = {'term': 'Sum Assured', 'ulip': 'Sum Assured', 'endow': 'Sum Assured',
           'motor': 'IDV', 'bike': 'IDV', 'takaful_family': 'Cover amount'}

IN_KEYS = [k for k, v in INSURERS.items() if v[4] == 'IN']
AE_KEYS = [k for k, v in INSURERS.items() if v[4] == 'AE']


def ins_with(line, country=None):
    ks = [k for k, v in INSURERS.items() if line in v[5] and (country is None or v[4] == country)]
    return pick(ks)


def si_amount(line, cur):
    if cur == 'INR':
        return {
            'term': pick([5000000, 10000000, 15000000, 20000000]) * 100,
            'ulip': pick([500000, 1000000, 1500000]) * 100,
            'endow': pick([300000, 500000, 750000, 1000000]) * 100,
            'motor': R.randint(35, 140) * 10000 * 100 + R.randint(0, 9) * 1000 * 100,
            'bike': R.randint(30, 140) * 1000 * 100,
            'ci': pick([1000000, 2500000, 5000000]) * 100,
            'pa': pick([1000000, 2500000, 5000000]) * 100,
            'travel': pick([5000000, 10000000]) * 100,
            'home': pick([1500000, 2500000, 5000000]) * 100,
            'cyber': pick([100000, 200000, 500000]) * 100,
            'pet': pick([50000, 75000, 100000]) * 100,
        }.get(line, pick([500000, 1000000, 1500000, 2500000, 5000000]) * 100)
    if cur == 'AED':
        return {
            'term': pick([500000, 1000000, 1500000]) * 100,
            'ulip': pick([250000, 500000]) * 100,
            'endow': pick([200000, 400000]) * 100,
            'motor': R.randint(35, 180) * 1000 * 100,
            'home': pick([150000, 250000, 400000]) * 100,
            'takaful_family': pick([500000, 750000, 1000000]) * 100,
            'ci': pick([250000, 500000]) * 100,
            'pa': pick([250000, 500000]) * 100,
            'pet': pick([10000, 15000]) * 100,
        }.get(line, pick([150000, 250000, 1000000]) * 100)
    return pick([50000, 100000, 250000, 500000]) * 100


def premium_amount(line, cur):
    if cur == 'INR':
        lo, hi = {
            'term': (9000, 32000), 'ulip': (50000, 150000), 'endow': (20000, 80000),
            'health': (14000, 52000), 'ci': (5000, 15000), 'pa': (1200, 4000),
            'motor': (8000, 28000), 'bike': (900, 3500), 'travel': (700, 4500),
            'home': (2500, 9000), 'cyber': (600, 2400), 'pet': (2500, 7000),
            'group': (4000, 15000),
        }.get(line, (5000, 20000))
        return with_gst(R.randint(lo, hi), 18) if R.random() < 0.6 else rnd_minor(lo, hi)
    if cur == 'AED':
        lo, hi = {
            'motor': (1100, 4800), 'health': (2800, 14000), 'home': (350, 1400),
            'travel': (80, 450), 'term': (150, 900), 'ulip': (1000, 3000),
            'endow': (500, 2000), 'takaful_med': (3000, 9000), 'takaful_family': (180, 700),
            'ci': (150, 600), 'pa': (120, 500), 'pet': (600, 1800),
        }.get(line, (500, 3000))
        base = R.randint(lo, hi)
        return round(base * 105) if R.random() < 0.5 else base * 100
    return rnd_minor(40, 900)


def pt_name(line):
    return pick(PT[line][2])


def kind_fields(line, mentioned=True):
    if not mentioned:
        return {}
    k, alt, _ = PT[line]
    d = {'policy_kind': k}
    if alt:
        d['policy_kind_alt'] = alt
    return d


def brand(key):
    disp = INSURERS[key][0]
    b = re.sub(r'^The ', '', disp)
    b = re.sub(r' (General )?Insurance( Company)?( Co\.)?( Limited| Ltd\.?| PJSC)?$', '', b)
    b = re.sub(r' \(.*\)$', '', b)
    aliases = INSURERS[key][1]
    low = b.lower()
    if not any(re.search(r'(^|[^a-z0-9])' + re.escape(a) + r'($|[^a-z0-9])', low) for a in aliases):
        return disp
    return b


INS_CASES = []
DEP_CASES = []


def ins_case(kind, channel, tags, frm, subject, body, received, insurer_key, **exp):
    disp, aliases = INSURERS[insurer_key][0], INSURERS[insurer_key][1]
    e = {'kind': kind, 'insurer': disp, 'insurer_aliases': aliases}
    for k, v in exp.items():
        if v is not None:
            e[k] = v
    INS_CASES.append({
        'id': f'h19-ins-{kind}-{len(INS_CASES) + 1:03d}',
        'source': channel, 'channel': channel, 'tags': tags,
        'from': frm, 'subject': subject, 'body': body,
        'received_at': received, 'expect': e,
    })


def neg_case(target, cls, channel, tags, frm, subject, body, received):
    lst = INS_CASES if target == 'ins' else DEP_CASES
    lst.append({
        'id': f'h19-{target}-neg-{cls}-{len(lst) + 1:03d}',
        'source': cls, 'channel': channel, 'tags': tags,
        'from': frm, 'subject': subject, 'body': body,
        'received_at': received, 'expect': None,
    })


def date_in(lo=D(2027, 1, 5), hi=D(2027, 6, 25)):
    return lo + dt.timedelta(days=R.randint(0, (hi - lo).days))


def cur_of(key):
    return 'INR' if INSURERS[key][4] == 'IN' else 'AED'


def ds_of(key):
    return DS_IN if INSURERS[key][4] == 'IN' else DS_AE


def tz_of(key):
    return '+05:30' if INSURERS[key][4] == 'IN' else '+04:00'


def sms_from(key):
    s = INSURERS[key][3]
    if INSURERS[key][4] == 'IN':
        return f"{pick(['VM', 'AD', 'JD', 'BP', 'VK', 'AX'])}-{s.upper()[:6]}-{pick(['S', 'T'])}"
    return s


def mail_from(key, local=None):
    disp, _, dom = INSURERS[key][:3]
    local = local or pick(['noreply', 'customerservice', 'alerts', 'policy', 'care', 'donotreply'])
    return f'{disp} <{local}@{dom}>'


# ============================================================ renewal due
def ren_html_table():
    line = pick(['health', 'motor', 'home', 'ci', 'bike'])
    key = ins_with(line, 'IN')
    cur = 'INR'
    pn = pn_style(INSURERS[key][6])
    exp_d = date_in()
    sent = exp_d - dt.timedelta(days=R.randint(10, 40))
    prem = premium_amount(line, cur)
    si = si_amount(line, cur)
    ds = pick(DS_IN)
    disp = INSURERS[key][0]
    plan = pt_name(line)
    holder = name_in()
    rows = [('Proposer name', holder), ('Policy number', pn), ('Product', plan.title()),
            ('Policy expiry date', fdate(exp_d, ds)),
            (SI_WORD.get(line, 'Sum Insured'), money(si, cur, 'ind0', 'Rs. ')),
            ('Renewal premium (incl. GST)', money(prem, cur, 'ind2', '₹'))]
    if line in ('motor', 'bike'):
        rows.insert(3, ('Vehicle registration no.', vehicle_in()))
    R.shuffle(rows[2:5])
    inner = (p(f'Dear {holder},') +
             p(f'Your {plan} with {disp} is due for renewal. Renew before the expiry date to keep your benefits (including no claim bonus) intact.') +
             html_rows(rows) +
             '<p style="margin:16px 0"><a href="https://example.invalid/renew" style="background:#e4572e;color:#fff;padding:10px 18px;text-decoration:none">Renew now</a></p>' +
             p('Pay online in 2 minutes using UPI, cards or net banking. Ignore if already renewed.') +
             p(f'{disp}. IRDAI Reg. No. {R.randint(100, 199)}. CIN U66010MH{R.randint(1990, 2010)}PLC{digits(6)}.'))
    ins_case('renewal_due', 'email_html', ['table'], mail_from(key, 'renewals'),
             f'Renewal reminder: your {plan} {pn} expires on {fdate(exp_d, ds)}',
             wrap_html(inner, disp), recv(sent), key,
             renews_on=iso(exp_d), premium_minor=prem, currency=cur, sum_insured_minor=si,
             policy_last4=last4(pn), **kind_fields(line))


def ren_sms():
    line = pick(['motor', 'bike', 'health', 'term', 'home'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    exp_d = date_in()
    sent = exp_d - dt.timedelta(days=R.randint(2, 20))
    prem = premium_amount(line, 'INR')
    ds = pick(['d_mon_y', 'dmy_slash', 'dmonyyyy', 'd_mon_yy', 'dmy_dash'])
    short = brand(key)
    plan_word = {'motor': 'Car', 'bike': 'Two Wheeler', 'health': 'Health', 'term': 'Term', 'home': 'Home'}[line]
    variant = R.randint(0, 2)
    if variant == 0:
        body = (f'Dear Customer, your {plan_word} policy no. {mask(pn)} expires on {fdate(exp_d, ds)}. '
                f'Renewal premium {money(prem, "INR", "plain2", "Rs.")}. Renew now: https://exmpl.in/r/{digits(5)} - {short}')
    elif variant == 1:
        body = (f'{short}: Premium of {money(prem, "INR", "ind2", "INR ")} for {plan_word} Policy {pn} is due on '
                f'{fdate(exp_d, ds)}. Pay via app/UPI to avoid lapse. Ignore if paid.')
    else:
        body = (f'Reminder! {plan_word} insurance {mask(pn, "*")} with {short} ends {fdate(exp_d, ds)}. '
                f'Renew @ {money(prem, "INR", "ind0", "Rs")}{" & keep NCB" if line in ("motor", "bike") else ""}. T&C. https://exmpl.in/{digits(4)}')
    exp_k = kind_fields(line)
    ins_case('renewal_due', 'sms', ['sms', f'v{variant}'], sms_from(key), '', body, recv(sent), key,
             renews_on=iso(exp_d), premium_minor=prem, currency='INR', policy_last4=last4(pn), **exp_k)


def ren_life_plain():
    line = pick(['term', 'endow', 'ulip'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    due = date_in()
    grace = due + dt.timedelta(days=30)
    prem = premium_amount(line, 'INR')
    ds = pick(DS_IN)
    holder = name_in()
    freq = pick(['Yearly', 'Half-Yearly', 'Quarterly'])
    tag = []
    lang = ''
    if R.random() < 0.45:
        lk = pick(['hindi_ins', 'tamil_ins', 'bengali_ins'])
        lang = TAG_LINES[lk] + '\n\n'
        tag.append(lk.split('_')[0])
    body = (f'Dear {holder},\n\n{lang}PREMIUM DUE NOTICE\n\n'
            f'Policy No.            : {pn}\n'
            f'Plan                  : {pt_name(line)}\n'
            f'Mode of payment       : {freq}\n'
            f'Premium due date      : {fdate(due, ds)}\n'
            f'Premium amount        : {money(prem, "INR", "ind2", "Rs. ")}\n'
            f'Grace period ends on  : {fdate(grace, ds)}\n\n'
            'Please pay the premium on or before the due date to continue enjoying uninterrupted life cover. '
            'You can pay through our website, mobile app, UPI AutoPay or at any branch.\n\n'
            'If you have already paid, please ignore this notice.\n\n'
            f'Warm regards,\nCustomer Service\n{INSURERS[key][0]}\n\n'
            'Beware of spurious phone calls and fictitious/fraudulent offers. IRDAI is not involved in activities like selling insurance policies.')
    ins_case('renewal_due', 'email_plain', ['life', 'grace'] + tag, mail_from(key),
             f'Premium due for your policy {mask(pn)}', body, recv(due - dt.timedelta(days=R.randint(7, 21))), key,
             renews_on=iso(due), premium_minor=prem, currency='INR', policy_last4=last4(pn), **kind_fields(line))


def ren_whatsapp_aggr():
    line = pick(['motor', 'bike', 'health'])
    key = ins_with(line, 'IN')
    agg = pick(['Policybazaar', 'InsuranceDekho', 'Turtlemint', 'Coverfox'])
    pn = pn_style(INSURERS[key][6])
    exp_d = date_in()
    days = R.randint(3, 30)
    sent = exp_d - dt.timedelta(days=days)
    prem = premium_amount(line, 'INR')
    si = si_amount(line, 'INR')
    ds = pick(['d_mon_y_sp', 'd_month_y', 'dmy_slash'])
    if line in ('motor', 'bike'):
        veh = vehicle_in()
        what = '🚗 Car' if line == 'motor' else '🏍️ Bike'
        body = (f'Hi {pick(FIRST_IN)} 👋\n\n*Your {what} insurance is expiring in {days} days!*\n\n'
                f'Vehicle: {veh}\nInsurer: {INSURERS[key][0]}\nPolicy no: {pn}\nExpiry: *{fdate(exp_d, ds)}*\n'
                f'IDV: {money(si, "INR", "ind0", "₹")}\nRenewal premium: *{money(prem, "INR", "ind0" if prem % 100 == 0 else "ind2", "₹")}*\n\n'
                f'Renew in 2 mins 👉 https://pbz.example.invalid/{digits(6)}\n\n_Reply STOP to opt out_')
        exp = dict(sum_insured_minor=si)
    else:
        body = (f'Namaste {pick(FIRST_IN)} 🙏\nYour *health insurance* with {INSURERS[key][0]} '
                f'(policy {pn}) is up for renewal on {fdate(exp_d, ds)}.\n'
                f'Premium payable: {money(prem, "INR", "ind2", "₹")}\nCover: {money(si, "INR", "ind0", "₹")}\n\n'
                f'Tap to renew 👉 https://idk.example.invalid/{digits(6)}\n— Team {agg}')
        exp = dict(sum_insured_minor=si)
    ins_case('renewal_due', 'whatsapp', ['whatsapp', 'aggregator'], f'{agg} (WhatsApp) <+91 {digits(5)} {digits(5)}>',
             '', body, recv(sent), key, renews_on=iso(exp_d), premium_minor=prem, currency='INR',
             policy_last4=last4(pn), **exp, **kind_fields(line))


def ren_uae_motor():
    key = ins_with('motor', 'AE')
    pn = pn_style('ae_mot')
    exp_d = date_in()
    sent = exp_d - dt.timedelta(days=R.randint(10, 30))
    prem = premium_amount('motor', 'AED')
    si = si_amount('motor', 'AED')
    ds = pick(DS_AE)
    vat_line = ''
    if prem % 105 == 0 and R.random() < 0.7:
        base = prem * 100 // 105
        vat_line = (f'Premium (excl. VAT): {money(base, "AED", "west2", "AED ")}\n'
                    f'VAT 5%: {money(prem - base, "AED", "west2", "AED ")}\n')
    tags = ['uae']
    ar = ''
    if R.random() < 0.6:
        ar = TAG_LINES['arabic_ins'] + '\n\n'
        tags.append('arabic')
    car = pick(['Toyota Land Cruiser 2022', 'Nissan Patrol 2021', 'Kia Sportage 2023', 'Tesla Model Y 2024', 'Mitsubishi Pajero 2020'])
    body = (f'{ar}Dear {name_ae()},\n\nYour motor insurance policy is due for renewal.\n\n'
            f'Policy number: {pn}\nVehicle: {car}  |  Plate: {vehicle_ae()}\n'
            f'Policy expiry date: {fdate(exp_d, ds)}\nAgreed vehicle value: {money(si, "AED", "west0", "AED ")}\n'
            f'{vat_line}Renewal premium payable: {money(prem, "AED", "west2", pick(["AED ", "Dhs. "]))}\n\n'
            'Renew online or call 800-XXXX. Agency repair is included for vehicles up to 3 years old.\n\n'
            f'Kind regards,\n{INSURERS[key][0]}\nP.O. Box {R.randint(1000, 99999)}, Dubai, UAE')
    ins_case('renewal_due', 'email_plain', tags, mail_from(key, 'motor.renewals'),
             f'Motor insurance renewal - {pn}', body, recv(sent, '+04:00'), key,
             renews_on=iso(exp_d), premium_minor=prem, currency='AED', sum_insured_minor=si,
             policy_last4=last4(pn), **kind_fields('motor'))


def ren_digest():
    line = pick(['health', 'term', 'motor'])
    key = ins_with(line, pick(['IN', 'IN', 'AE']))
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    due = date_in()
    prem = premium_amount(line, cur)
    ds = pick(ds_of(key))
    short = INSURERS[key][0]
    noise = [
        f'Swiggy · Your order from Meghana Foods is out for delivery',
        f'Uber · Your Saturday trip receipt: {money(rnd_minor(150, 600), cur, "west2")}',
        'Google Photos · Relive this day 3 years ago',
        f'Amazon · Your package was delivered',
        'LinkedIn · 4 people viewed your profile',
    ]
    R.shuffle(noise)
    item = (f'{short} · Renewal due: premium {money(prem, cur, "west2")} for policy {mask(pn, "•")} '
            f'is due on {fdate(due, ds)}. Tap to pay.')
    lines = noise[:2] + [item] + noise[2:4]
    R.shuffle(lines)
    body = 'Notification summary · 8:00 AM\n\n' + '\n'.join('• ' + x for x in lines) + '\n\nOpen to see all'
    ins_case('renewal_due', 'app_digest', ['digest'], 'Notification summary <digest@device.local>',
             'Your morning summary', body, recv(due - dt.timedelta(days=R.randint(3, 15)), tz_of(key), 8), key,
             renews_on=iso(due), premium_minor=prem, currency=cur, policy_last4=last4(pn))


def ren_forward():
    line = pick(['health', 'home', 'motor', 'ci'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    exp_d = date_in()
    sent = exp_d - dt.timedelta(days=R.randint(10, 30))
    prem = premium_amount(line, 'INR')
    ds = pick(DS_IN)
    holder = name_in()
    first = holder.split()[0]
    orig = (f'Dear {holder},\n\nGreetings from {INSURERS[key][0]}!\n\n'
            f'This is to remind you that your {pt_name(line)} bearing policy number {pn} '
            f'is expiring on {fdate(exp_d, ds)}. The renewal premium is {money(prem, "INR", pick(["ind2", "west2"]), "Rs. ", suffix=True)} '
            '(inclusive of applicable taxes).\n\nRenew now and continue to stay protected.\n\nRegards,\nTeam Renewals')
    body = forward_wrap(first, f'{first.lower()}.{digits(3)}@gmail.com',
                        mail_from(key, 'renewal'), fdate(sent, 'mon_d_y') + ' at 10:02 AM',
                        f'Policy renewal notice - {pn}', f'{first.lower()}@gmail.com', orig,
                        pick(['Pls renew this before it lapses, card is in the drawer.', 'FYI, renewal coming up. Can you check if the premium went up?', 'Renew pls']))
    spouse = f'{pick(FIRST_IN).lower()}.{digits(2)}@gmail.com'
    ins_case('renewal_due', 'email_plain', ['forward'], f'{first} <{first.lower()}.{digits(3)}@gmail.com>',
             f'Fwd: Policy renewal notice - {pn}', body, recv(sent + dt.timedelta(days=1)), key,
             renews_on=iso(exp_d), premium_minor=prem, currency='INR', policy_last4=last4(pn), **kind_fields(line))


def ren_pdf():
    line = pick(['health', 'motor', 'home', 'pa'])
    key = ins_with(line, pick(['IN', 'AE']))
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    exp_d = date_in()
    start = exp_d - dt.timedelta(days=364)
    sent = exp_d - dt.timedelta(days=R.randint(15, 45))
    prem = premium_amount(line, cur)
    si = si_amount(line, cur)
    ds = pick(ds_of(key))
    lines = [f'{INSURERS[key][0].upper()}', '', '                                RENEWAL NOTICE', '',
             ('Policy No.', pn), ('Product', pt_name(line)),
             ('Period of Insurance', f'{fdate(start, ds)} to {fdate(exp_d, ds)}'),
             (SI_WORD.get(line, 'Sum Insured') + f' ({cur})', famt(si, 'ind0' if cur == 'INR' else 'west0')),
             ('Renewal Premium payable' + f' ({cur})', famt(prem, 'ind2' if cur == 'INR' else 'west2')),
             '', '   Please renew on or before the expiry date. Cover will not be available for any loss',
             '   during the break in insurance.', '', '                                                   Page 1 of 1']
    body = ('Dear Customer,\n\nPlease find attached the renewal notice for your policy.\n\n'
            '[Attachment: RenewalNotice.pdf]\n' + pdf_layout(lines) + '\n\nRegards')
    ins_case('renewal_due', 'pdf_text', ['pdf', 'period'], mail_from(key),
             f'Renewal Notice - Policy No {pn}', body, recv(sent, tz_of(key)), key,
             renews_on=iso(exp_d), premium_minor=prem, currency=cur, sum_insured_minor=si,
             policy_last4=last4(pn), **kind_fields(line))


def ren_uae_health_broker():
    key = pick(['daman', 'dic', 'orient', 'sukoon', 'gig', 'bupa'])
    broker = pick(['Nexus Insurance Brokers', 'Bayzat', 'Lifecare International', 'Policybazaar.ae'])
    pn = pn_style('intl' if key == 'bupa' else 'ae_med')
    exp_d = date_in()
    sent = exp_d - dt.timedelta(days=R.randint(14, 40))
    cur = 'USD' if key == 'bupa' else 'AED'
    prem = premium_amount('health', 'AED') if cur == 'AED' else rnd_minor(3000, 9000)
    ds = pick(DS_AE)
    rows = [('Insurer', INSURERS[key][0]), ('Policy / Certificate no.', pn),
            ('Plan', pick(['Enhanced Plus', 'Comprehensive Gold', 'Essential Benefits Plan'])),
            ('Members', str(R.randint(1, 4))), ('Renewal date', fdate(exp_d, ds)),
            ('Annual premium', money(prem, cur, 'west2', cur + ' '))]
    inner = (p(f'Hello {name_ae()},') + p('Your health insurance renews soon. Here are your renewal terms:') +
             html_rows(rows) + p('Reply to this e-mail or book a call with your advisor if you would like to compare other insurers before renewing.') +
             p(f'{broker} is a licensed insurance broker. Insurance is underwritten by the insurer named above.'))
    ins_case('renewal_due', 'email_html', ['broker', 'uae', 'table'],
             f'{broker} <renewals@{broker.lower().replace(" ", "").replace(".", "")}.example.ae>',
             'Your health insurance renewal terms', wrap_html(inner, broker, '#1f7a5a'), recv(sent, '+04:00'), key,
             renews_on=iso(exp_d), premium_minor=prem, currency=cur, policy_last4=last4(pn),
             **kind_fields('health'))


REN_T = [ren_html_table, ren_sms, ren_life_plain, ren_whatsapp_aggr, ren_uae_motor,
         ren_digest, ren_forward, ren_pdf, ren_uae_health_broker]


# ============================================================ premium paid
def paid_receipt_html():
    line = pick(['term', 'ulip', 'endow', 'health'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    nxt = D(paid.year + 1, paid.month, min(paid.day, 28))
    prem = premium_amount(line, 'INR')
    ds = pick(DS_IN)
    holder = name_in()
    mode = pick(['UPI AutoPay', 'NACH / ECS debit', 'Credit card', 'Net banking'])
    rows = [('Receipt number', f'RCPT{digits(10)}'), ('Policy number', pn), ('Policyholder', holder),
            ('Plan name', pt_name(line)), ('Premium received', money(prem, 'INR', 'ind2', '₹ ')),
            ('Date of receipt', fdate(paid, ds)), ('Payment mode', mode)]
    exp_next = None
    if R.random() < 0.6:
        rows.append(('Next premium due date', fdate(nxt, ds)))
        exp_next = iso(nxt)
    inner = (p(f'Dear {holder},') + p('Thank you for your premium payment. Your premium receipt is given below.') +
             html_rows(rows) + p('This receipt is valid subject to realisation of the payment. Premium paid towards life and health insurance may be eligible for tax benefits under Sections 80C/80D, as per prevailing tax laws.'))
    ins_case('premium_paid', 'email_html', ['receipt', 'table'], mail_from(key, 'receipts'),
             f'Premium receipt for policy no. {pn}', wrap_html(inner, INSURERS[key][0], '#8a1538'),
             recv(paid + dt.timedelta(days=R.randint(0, 2))), key,
             paid_on=iso(paid), premium_minor=prem, currency='INR', policy_last4=last4(pn),
             renews_on=exp_next, **kind_fields(line))


def paid_sms():
    line = pick(['term', 'endow', 'health', 'motor', 'ulip'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    prem = premium_amount(line, 'INR')
    ds = pick(['dmy_slash', 'd_mon_y', 'dmonyyyy', 'dmy_dash', 'd_mon_yy'])
    v = R.randint(0, 3)
    sh = brand(key)
    if v == 0:
        body = f'Premium of {money(prem, "INR", "plain2", "Rs.")} received for Policy No {mask(pn)} on {fdate(paid, ds)}. Thank you - {sh}'
        k = {}
    elif v == 1:
        body = (f'Dear Policyholder, we have received {money(prem, "INR", "ind2", "INR ")} towards your {sh} '
                f'{ {"term": "term", "endow": "endowment", "health": "health", "motor": "motor", "ulip": "ULIP"}[line]} policy {pn} on {fdate(paid, ds)}. '
                'E-receipt sent to your registered email.')
        k = kind_fields(line)
    elif v == 2:
        body = (f'{sh}: Txn successful! {money(prem, "INR", "ind0" if prem % 100 == 0 else "ind2", "Rs")} paid on {fdate(paid, ds)} '
                f'for policy {mask(pn, "*")}. Ref {digits(12)}.')
        k = {}
    else:
        body = (f'Thank you for renewing your policy {pn} with {sh}. Payment of {money(prem, "INR", "plain2", "Rs ")} '
                f'received on {fdate(paid, ds)}. Policy copy will be emailed shortly.')
        k = {}
    exp = dict(kind_alt='policy_issued') if v == 3 else {}
    ins_case('premium_paid', 'sms', ['sms', f'v{v}'], sms_from(key), '', body, recv(paid), key,
             paid_on=iso(paid), premium_minor=prem, currency='INR', policy_last4=last4(pn), **k, **exp)


def paid_bancassurance():
    pairs = [('HDFC Bank', 'hdfclife', 'hdfcbank.net'), ('State Bank of India', 'sbilife', 'sbi.co.in'),
             ('ICICI Bank', 'ipru', 'icicibank.com'), ('Axis Bank', 'maxlife', 'axisbank.com'),
             ('Emirates NBD', 'metlife', 'emiratesnbd.com'), ('ADCB', 'zurich', 'adcb.com')]
    bank, key, dom = pick(pairs)
    line = pick([l for l in INSURERS[key][5] if l in ('term', 'ulip', 'endow')])
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    prem = premium_amount(line, cur)
    ds = pick(ds_of(key))
    acct = digits(4)
    body = (f'Dear Customer,\n\nYour account XX{acct} has been debited with {money(prem, cur, "west2", cur + " ")} on '
            f'{fdate(paid, ds)} towards the premium of your {INSURERS[key][0]} {pt_name(line)} (policy number {pn}).\n\n'
            f'The premium has been remitted to {INSURERS[key][0]}. For any policy servicing request, please contact the insurer directly.\n\n'
            f'Available balance information is not included for security reasons.\n\nRegards,\n{bank}\n\n'
            f'{bank} acts as a corporate agent and does not underwrite the risk.')
    ins_case('premium_paid', 'email_plain', ['bancassurance', 'debit'], f'{bank} Alerts <alerts@{dom}>',
             'Insurance premium debited from your account', body, recv(paid, tz_of(key)), key,
             paid_on=iso(paid), premium_minor=prem, currency=cur, policy_last4=last4(pn), **kind_fields(line))


def paid_uae_renewed():
    line = pick(['motor', 'home', 'health'])
    key = ins_with(line, 'AE')
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    start = paid + dt.timedelta(days=R.randint(1, 10))
    end = D(start.year + 1, start.month, start.day) - dt.timedelta(days=1)
    base = R.randint(*{'motor': (1200, 4200), 'home': (300, 1200), 'health': (3000, 12000)}[line]) * 100
    vat = base * 5 // 100
    tot = base + vat
    ds = pick(DS_AE)
    tags = ['uae', 'vat']
    ar = ''
    if R.random() < 0.5:
        ar = '\n\n' + TAG_LINES['arabic_ins']
        tags.append('arabic')
    body = (f'Dear {name_ae()},\n\nThank you. Your payment has been received and your {pt_name(line)} has been renewed.\n\n'
            f'Policy number     {pn}\nPayment date      {fdate(paid, ds)}\n'
            f'Premium           AED {famt(base, "west2")}\nVAT (5%)          AED {famt(vat, "west2")}\n'
            f'Total paid        AED {famt(tot, "west2")}\nNew period        {fdate(start, ds)} - {fdate(end, ds)}\n'
            f'{ar}\n\nYour updated policy documents are available in the app.\n\n{INSURERS[key][0]}')
    ins_case('premium_paid', 'email_plain', tags, mail_from(key, 'payments'),
             f'Payment received - policy {pn} renewed', body, recv(paid, '+04:00'), key,
             kind_alt='policy_issued', paid_on=iso(paid), premium_minor=tot, currency='AED',
             policy_last4=last4(pn), renews_on=iso(end), **kind_fields(line))


def paid_whatsapp():
    line = pick(['health', 'term', 'motor', 'bike'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    prem = premium_amount(line, 'INR')
    ds = pick(['d_mon_y_sp', 'd_month_y', 'dmy_slash', 'ord'])
    word = {'health': 'health', 'term': 'term life', 'motor': 'car', 'bike': 'two wheeler'}[line]
    body = (f'✅ *Payment received!*\n\nHi {pick(FIRST_IN)}, we have received *{money(prem, "INR", "ind2", "₹")}* '
            f'for your {brand(key)} {word} policy.\n\n📄 Policy no: {pn}\n📅 Paid on: {fdate(paid, ds)}\n\n'
            f'Your receipt has been emailed. Need help? Just reply *HI*.')
    ins_case('premium_paid', 'whatsapp', ['whatsapp', 'emoji'], f'{brand(key)} (WhatsApp) <+91 {digits(5)} {digits(5)}>',
             '', body, recv(paid), key, paid_on=iso(paid), premium_minor=prem, currency='INR',
             policy_last4=last4(pn), **kind_fields(line))


def paid_app_digest():
    line = pick(['ulip', 'term', 'health'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    prem = premium_amount(line, 'INR')
    ds = pick(DS_IN)
    item = (f'{brand(key)} app · Premium of {money(prem, "INR", "ind2", "₹")} paid successfully on {fdate(paid, ds)} '
            f'for policy {pn}.')
    noise = ['Zomato · Flat 50% off on your next order', 'CRED · Your card bill is due soon', 'Spotify · New episodes from your shows',
             'Ola · Rate your last ride', 'Groww · Nifty closed 0.4% up today', 'WhatsApp · 12 new messages']
    R.shuffle(noise)
    lines = noise[:3] + [item]
    R.shuffle(lines)
    body = 'You have 4 notifications\n\n' + '\n\n'.join(lines)
    ins_case('premium_paid', 'app_digest', ['digest'], 'Notification summary <digest@device.local>',
             'Missed notifications', body, recv(paid, hour=21), key,
             paid_on=iso(paid), premium_minor=prem, currency='INR', policy_last4=last4(pn))


def paid_reply():
    line = pick(['health', 'term', 'endow'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    prem = premium_amount(line, 'INR')
    ds = pick(DS_IN)
    holder = name_in()
    user_q = (f'Hi,\nMy premium for policy {pn} seems to have been debited twice from my account. Please check and refund the extra amount.\n\nThanks\n{holder}')
    body = (f'Dear {holder},\n\nThank you for writing to us.\n\nWe have checked and confirm that a single premium of '
            f'{money(prem, "INR", "ind2", "Rs. ")} was received on {fdate(paid, ds)} against your {pt_name(line)} policy {pn}. '
            'The second debit shown in your bank statement was a failed transaction and will be auto reversed by your bank within 5-7 working days.\n\n'
            f'Request ID: SR{digits(9)}\n\nRegards,\nCustomer Care\n{INSURERS[key][0]}\n\n'
            f'On {fdate(paid + dt.timedelta(days=1), "mon_d_y")}, {holder} wrote:\n' + quote_lines(user_q))
    ins_case('premium_paid', 'email_plain', ['reply', 'quoted'], mail_from(key, 'care'),
             f'Re: Premium debited twice - policy {pn}', body, recv(paid + dt.timedelta(days=3)), key,
             paid_on=iso(paid), premium_minor=prem, currency='INR', policy_last4=last4(pn), **kind_fields(line))


def paid_intl_dd():
    key = pick(['bupa', 'allianz', 'zurich'])
    cur = pick(['EUR', 'GBP', 'USD'])
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    prem = rnd_minor(180, 950)
    eu = cur == 'EUR' and R.random() < 0.5
    amt = (famt(prem, 'eu2') + ' €') if eu else money(prem, cur, 'west2')
    ds = pick(['d_month_y', 'd_mon_y_sp', 'iso'])
    line = 'health' if key != 'zurich' else 'ulip'
    word = 'international health insurance' if line == 'health' else 'unit linked savings plan (ULIP)'
    body = (f'Dear {name_ae()},\n\nWe have successfully collected your monthly premium of {amt} for your {word} '
            f'(membership / policy number {pn}) on {fdate(paid, ds)} by direct debit.\n\n'
            'No action is needed. You can view your payment history in the member portal.\n\n'
            f'Kind regards\n{INSURERS[key][0]} Customer Services')
    ins_case('premium_paid', 'email_plain', ['intl', 'eu_number' if eu else 'west'], mail_from(key, 'billing'),
             'Premium payment collected', body, recv(paid, '+04:00'), key,
             paid_on=iso(paid), premium_minor=prem, currency=cur, policy_last4=last4(pn), **kind_fields(line))


def paid_pdf_receipt():
    line = pick(['motor', 'health', 'travel', 'term'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    paid = date_in()
    base = R.randint(2000, 30000) * 100
    gst = base * 18 // 100
    tot = base + gst
    ds = pick(DS_IN)
    tags = ['pdf', 'gst']
    lang_line = ''
    if R.random() < 0.4:
        lk = pick(['hindi_ins', 'bengali_ins'])
        lang_line = TAG_LINES[lk]
        tags.append(lk.split('_')[0])
    lines = [f'  {INSURERS[key][0]}', f'  {lang_line}' if lang_line else '', '                     PREMIUM RECEIPT / TAX INVOICE', '',
             ('Receipt No', f'{digits(4)}/{digits(8)}'), ('Receipt Date', fdate(paid, ds)),
             ('Policy No', pn), ('Product', pt_name(line)),
             ('Net Premium', famt(base, 'ind2')), ('CGST @9%', famt(gst // 2, 'ind2')), ('SGST @9%', famt(gst - gst // 2, 'ind2')),
             ('Total Amount Received (Rs.)', famt(tot, 'ind2')), '',
             f'   Received with thanks from {name_in()} the sum mentioned above by {pick(["UPI", "Credit Card", "Net Banking"])}.',
             '', '   This is a computer generated receipt and does not require signature.        Page 1 of 1']
    body = ('Dear Customer,\nPlease find your premium receipt attached.\n\n[Attachment text: Receipt.pdf]\n' + pdf_layout(lines))
    ins_case('premium_paid', 'pdf_text', tags, mail_from(key, 'receipt'), f'Premium Receipt - {pn}', body,
             recv(paid), key, paid_on=iso(paid), premium_minor=tot, currency='INR', policy_last4=last4(pn),
             **kind_fields(line))


PAID_T = [paid_receipt_html, paid_sms, paid_bancassurance, paid_uae_renewed, paid_whatsapp,
          paid_app_digest, paid_reply, paid_intl_dd, paid_pdf_receipt]


# ============================================================ policy issued
def end_of(start, months=12):
    y, m = start.year + (start.month - 1 + months) // 12, (start.month - 1 + months) % 12 + 1
    import calendar
    day = min(start.day, calendar.monthrange(y, m)[1])
    return D(y, m, day) - dt.timedelta(days=1)


def iss_welcome_html():
    line = pick(['health', 'ci', 'health', 'pa'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    start = date_in()
    end = end_of(start)
    issued = start - dt.timedelta(days=R.randint(0, 3))
    prem = premium_amount(line, 'INR')
    si = si_amount(line, 'INR')
    ds = pick(DS_IN)
    holder = name_in()
    members = R.randint(1, 4)
    rows = [('Policy number', pn), ('Plan', pt_name(line).title()), ('Insured members', str(members)),
            ('Policy start date', fdate(start, ds)), ('Policy end date', fdate(end, ds)),
            ('Sum insured', money(si, 'INR', 'ind0', '₹')), ('Premium paid', money(prem, 'INR', 'ind2', '₹'))]
    inner = (p(f'Dear {holder},') + p(f'Welcome to the {brand(key)} family! Your policy has been issued successfully. Your policy documents and health cards are attached.') +
             html_rows(rows) + p('Free look period: you may review the terms and return the policy within 30 days of receipt if you are not satisfied.') +
             p('Download our app to find network hospitals, request cashless and track claims.'))
    ins_case('policy_issued', 'email_html', ['welcome', 'table'], mail_from(key, 'welcome'),
             f'Welcome to {brand(key)}! Your policy {pn} is issued', wrap_html(inner, INSURERS[key][0], '#155e75'),
             recv(issued), key, start_on=iso(start), renews_on=iso(end), premium_minor=prem, currency='INR',
             sum_insured_minor=si, policy_last4=last4(pn), **kind_fields(line))


def iss_sms():
    line = pick(['motor', 'bike', 'health', 'travel', 'term'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    start = date_in()
    prem = premium_amount(line, 'INR')
    ds = pick(['dmy_slash', 'd_mon_y', 'dmy_dash', 'd_mon_yy'])
    word = {'motor': 'Motor', 'bike': 'Two Wheeler', 'health': 'Health', 'travel': 'Travel', 'term': 'Term Life'}[line]
    body = (f'Congratulations! Your {word} policy {pn} with {brand(key)} is issued. Premium {money(prem, "INR", "plain2", "Rs.")}. '
            f'Cover starts {fdate(start, ds)}. Download e-policy: https://exmpl.in/p/{digits(6)}')
    ins_case('policy_issued', 'sms', ['sms'], sms_from(key), '', body, recv(start - dt.timedelta(days=R.randint(0, 2))), key,
             start_on=iso(start), premium_minor=prem, currency='INR', policy_last4=last4(pn), **kind_fields(line))


def iss_motor_pdf():
    line = pick(['motor', 'bike'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    start = date_in()
    end = end_of(start)
    base = R.randint(*((6000, 22000) if line == 'motor' else (800, 3000))) * 100
    gst = base * 18 // 100
    tot = base + gst
    si = si_amount(line, 'INR')
    ds = pick(DS_IN)
    lines = [f'{INSURERS[key][0]}', f'{"PRIVATE CAR" if line == "motor" else "TWO WHEELER"} PACKAGE POLICY - SCHEDULE CUM CERTIFICATE OF INSURANCE', '',
             ('Policy Number', pn), ('Insured Name', name_in()),
             ('Period of Insurance', f'From 00:00 Hrs of {fdate(start, ds)} To Midnight of {fdate(end, ds)}'),
             ('Registration No.', vehicle_in()), ('Make / Model', pick(['MARUTI SWIFT VXI', 'HYUNDAI CRETA SX', 'TATA NEXON EV'] if line == 'motor' else ['HONDA ACTIVA 6G', 'ROYAL ENFIELD CLASSIC 350', 'TVS JUPITER'])),
             ('Insured Declared Value (IDV)', famt(si, 'ind2')),
             ('Own Damage Premium', famt(base * 7 // 10, 'ind2')), ('Liability Premium', famt(base - base * 7 // 10, 'ind2')),
             ('Net Premium', famt(base, 'ind2')), ('GST @18%', famt(gst, 'ind2')), ('Total Premium (Rs.)', famt(tot, 'ind2')), '',
             '   No Claim Bonus: 20%      Compulsory deductible: Rs. 1000', '',
             '   Limitations as to use: The policy covers use of the vehicle for any purpose other than hire or reward.',
             '                                                                         Page 1 of 3']
    body = ('Dear Customer,\n\nThank you for choosing us. Your policy has been issued and the policy schedule is attached.\n\n'
            '----- Policy_Schedule.pdf -----\n' + pdf_layout(lines, 100))
    ins_case('policy_issued', 'pdf_text', ['pdf', 'gst', 'schedule'], mail_from(key, 'policy'),
             f'Your {"Car" if line == "motor" else "Two Wheeler"} Insurance Policy {pn}', body, recv(start - dt.timedelta(days=1)), key,
             start_on=iso(start), renews_on=iso(end), premium_minor=tot, currency='INR', sum_insured_minor=si,
             policy_last4=last4(pn), **kind_fields(line))


def iss_uae_travel():
    key = ins_with('travel', 'AE')
    pn = pn_style('ae_trv')
    start = date_in()
    end = start + dt.timedelta(days=R.randint(5, 25))
    cur = pick(['AED', 'USD'])
    prem = rnd_minor(60, 420)
    si = pick([50000, 100000, 250000]) * 100
    ds = pick(DS_AE)
    dest = pick(['Schengen', 'Worldwide excluding USA/Canada', 'Asia', 'United Kingdom'])
    rows = [('Certificate no.', pn), ('Destination', dest), ('Cover from', fdate(start, ds)), ('Cover to', fdate(end, ds)),
            ('Medical expenses limit', money(si, 'USD', 'west0', 'USD ')), ('Premium', money(prem, cur, 'west2', cur + ' '))]
    inner = (p(f'Dear {name_ae()},') + p(f'Your single trip travel insurance with {brand(key)} is confirmed. Carry this certificate for your visa application.') +
             html_rows(rows) + p('24/7 emergency assistance: +971 4 XXX XXXX'))
    ins_case('policy_issued', 'email_html', ['uae', 'travel', 'table'], mail_from(key, 'travel'),
             'Your travel insurance certificate', wrap_html(inner, INSURERS[key][0], '#004b87'), recv(start - dt.timedelta(days=R.randint(1, 10)), '+04:00'), key,
             start_on=iso(start), renews_on=iso(end), premium_minor=prem, currency=cur, policy_last4=last4(pn),
             sum_insured_minor=si, **kind_fields('travel'))


def iss_group_tpa():
    key = pick(['nia', 'uiic', 'oic', 'star', 'care', 'lombard'])
    tpa = pick(['Medi Assist', 'MDIndia Health Insurance TPA', 'Paramount Health Services', 'Vidal Health TPA', 'FHPL'])
    pn = pn_style(INSURERS[key][6])
    start = D(2027, 4, 1) if R.random() < 0.5 else date_in()
    end = end_of(start)
    si = pick([300000, 500000, 700000, 1000000]) * 100
    ds = pick(DS_IN)
    emp = name_in()
    corp = pick(['Northwind Analytics Pvt Ltd', 'Bluepeak Software Services LLP', 'Greenfield Logistics Ltd'])
    lw = lakh_words(si)
    si_txt = f'{money(si, "INR", "ind0", "Rs. ")}' if (lw is None or R.random() < 0.5) else f'Rs. {lw.title()}'
    body = (f'Dear {emp},\n\nYou and your dependants have been enrolled under the group mediclaim policy of {corp}.\n\n'
            f'Insurer          : {INSURERS[key][0]}\nTPA              : {tpa}\nPolicy number    : {pn}\n'
            f'Policy period    : {fdate(start, ds)} to {fdate(end, ds)}\nSum insured      : {si_txt} (family floater)\n'
            f'Employee ID      : E{digits(5)}\n\nYour e-cards can be downloaded from the {tpa} app. For cashless hospitalisation, show your e-card and a photo ID at any network hospital.\n\n'
            f'Regards,\nHR Benefits Team, {corp}\n(on behalf of {tpa})')
    ins_case('policy_issued', 'email_plain', ['group', 'tpa', 'employer'],
             f'{tpa} <ecards@{tpa.split()[0].lower()}.example.in>',
             f'Group health insurance enrolment confirmed - {corp}', body, recv(start - dt.timedelta(days=R.randint(0, 5))), key,
             start_on=iso(start), renews_on=iso(end), sum_insured_minor=si, currency='INR', policy_last4=last4(pn),
             **kind_fields('group'))


def iss_takaful():
    key = pick(['salama', 'tkemarat'])
    line = pick(['takaful_family', 'takaful_med'])
    pn = pn_style('tak')
    start = date_in()
    contrib = premium_amount(line, 'AED')
    si = si_amount(line, 'AED')
    ds = pick(DS_AE)
    freq = 'monthly' if line == 'takaful_family' else 'annual'
    nxt = end_of(start, 1) + dt.timedelta(days=1) if freq == 'monthly' else None
    tags = ['takaful', 'uae', 'contribution']
    ar = ''
    if R.random() < 0.7:
        ar = TAG_LINES['arabic_ins'] + '\n'
        tags.append('arabic')
    body = (f'{ar}Assalamu alaikum {name_ae()},\n\nWe are pleased to confirm that your {pt_name(line)} has been issued in line with Shariah principles.\n\n'
            f'Certificate number: {pn}\nCommencement date: {fdate(start, ds)}\n'
            f'{"Cover amount" if line == "takaful_family" else "Annual limit"}: {money(si, "AED", "west0", "AED ")}\n'
            f'Contribution: {money(contrib, "AED", "west2", "AED ")} ({freq})\n' +
            (f'Next contribution due: {fdate(nxt, ds)}\n' if nxt else '') +
            f'\nAny surplus in the participants\' takaful fund may be distributed as per the certificate terms.\n\n{INSURERS[key][0]}')
    ins_case('policy_issued', 'email_plain', tags, mail_from(key, 'certificates'),
             f'Your takaful certificate {pn}', body, recv(start, '+04:00'), key,
             start_on=iso(start), renews_on=iso(nxt), premium_minor=contrib, currency='AED', sum_insured_minor=si,
             policy_last4=last4(pn), **kind_fields(line))


def iss_whatsapp_aggr():
    line = pick(['term', 'health', 'motor'])
    key = ins_with(line, 'IN')
    agg = pick(['Policybazaar', 'InsuranceDekho', 'Ditto Insurance', 'RenewBuy'])
    pn = pn_style(INSURERS[key][6])
    start = date_in()
    prem = premium_amount(line, 'INR')
    si = si_amount(line, 'INR')
    ds = pick(['d_mon_y_sp', 'd_month_y', 'dmy_slash'])
    lw = lakh_words(si)
    si_txt = f'₹{lw.title()}' if lw and R.random() < 0.6 else money(si, 'INR', 'ind0', '₹')
    word = {'term': 'term insurance', 'health': 'health insurance', 'motor': 'car insurance'}[line]
    body = (f'🎉 *Policy issued!*\n\nYour {word} from *{INSURERS[key][0]}* is now active.\n\n'
            f'• Policy no: {pn}\n• Cover: {si_txt}\n• Premium: {money(prem, "INR", "ind2", "₹")}\n• Start date: {fdate(start, ds)}\n\n'
            f'Policy PDF 👉 https://pb.example.invalid/d/{digits(6)}\n— {agg}')
    ins_case('policy_issued', 'whatsapp', ['whatsapp', 'aggregator', 'lakh_words' if '₹' + (lw or '').title() == si_txt else 'digits'],
             f'{agg} (WhatsApp) <+91 {digits(5)} {digits(5)}>', '', body, recv(start), key,
             start_on=iso(start), premium_minor=prem, currency='INR', sum_insured_minor=si, policy_last4=last4(pn),
             **kind_fields(line))


def iss_other_line():
    line = pick(['cyber', 'pet', 'home', 'home'])
    key = ins_with(line, pick(['IN', 'IN', 'AE']))
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    start = date_in()
    end = end_of(start)
    prem = premium_amount(line, cur)
    si = si_amount(line, cur)
    ds = pick(ds_of(key))
    extra = {'cyber': 'Covers: identity theft, unauthorised online transactions, phishing and cyber extortion.',
             'pet': f'Pet: {pick(["Bruno", "Coco", "Simba", "Luna"])} ({pick(["Labrador", "Beagle", "Indie", "Golden Retriever"])}, {R.randint(1, 7)} years)',
             'home': f'Property: {R.randint(101, 1504)}, {pick(["Lakeview Towers", "Palm Grove Residency", "Al Noor Building"])} (building and contents)'}[line]
    body = (f'Hello {pick(FIRST_IN + FIRST_AE)},\n\nYour {pt_name(line)} is now active.\n\n{extra}\n\n'
            f'Policy no.: {pn}\nValid from {fdate(start, ds)} till {fdate(end, ds)}\n'
            f'Sum insured: {money(si, cur, "ind0" if cur == "INR" else "west0", cur + " ")}\n'
            f'Premium paid: {money(prem, cur, "ind2" if cur == "INR" else "west2", cur + " ")}\n\n'
            f'Thanks for choosing {brand(key)}.')
    ins_case('policy_issued', 'email_plain', [line], mail_from(key), f'Policy issued: {pt_name(line)} ({pn})', body,
             recv(start, tz_of(key)), key, start_on=iso(start), renews_on=iso(end), premium_minor=prem, currency=cur,
             sum_insured_minor=si, policy_last4=last4(pn), **kind_fields(line))


def iss_life_forward():
    line = pick(['term', 'ulip', 'endow'])
    key = ins_with(line, pick(['IN', 'IN', 'AE']))
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    start = date_in()
    nxt = D(start.year + 1, start.month, min(start.day, 28))
    prem = premium_amount(line, cur)
    si = si_amount(line, cur)
    ds = pick(ds_of(key))
    holder = name_in() if cur == 'INR' else name_ae()
    first = holder.split()[0]
    orig = (f'Dear {holder},\n\nCongratulations! Your {pt_name(line)} has been issued.\n\n'
            f'Policy number: {pn}\nDate of commencement: {fdate(start, ds)}\n{SI_WORD.get(line, "Sum Assured")}: {money(si, cur, "ind0" if cur == "INR" else "west0", cur + " ")}\n'
            f'Annual premium: {money(prem, cur, "ind2" if cur == "INR" else "west2", cur + " ")}\nNext premium due on: {fdate(nxt, ds)}\n\n'
            f'Your welcome kit will be couriered to your registered address.\n\n{INSURERS[key][0]}')
    body = forward_wrap(first, '', mail_from(key, 'newbusiness'), fdate(start, 'mon_d_y'), f'Policy issued - {pn}',
                        f'{first.lower()}{digits(2)}@outlook.com', orig,
                        pick(['Keeping a copy for our records. Nominee is you.', 'fyi - the new policy', 'Save this pls']))
    ins_case('policy_issued', 'email_plain', ['forward', 'life'], f'{first} <{first.lower()}{digits(2)}@outlook.com>',
             f'FW: Policy issued - {pn}', body, recv(start + dt.timedelta(days=2), tz_of(key)), key,
             start_on=iso(start), renews_on=iso(nxt), premium_minor=prem, currency=cur, sum_insured_minor=si,
             policy_last4=last4(pn), **kind_fields(line))


ISS_T = [iss_welcome_html, iss_sms, iss_motor_pdf, iss_uae_travel, iss_group_tpa, iss_takaful,
         iss_whatsapp_aggr, iss_other_line, iss_life_forward]


# ============================================================ claim update
def claim_tpa_sms():
    key = pick(['star', 'care', 'niva', 'nia', 'uiic', 'lombard', 'ergo', 'manipal'])
    tpa = pick(['Medi Assist', 'MDIndia', 'Paramount TPA', 'FHPL', 'Vidal Health', 'Health India TPA'])
    pn = pn_style(INSURERS[key][6])
    cl = f'CL{digits(8)}'
    d0 = date_in()
    st = pick(['submitted', 'approved', 'paid', 'info_requested'])
    amt = rnd_minor(8000, 240000)
    pat = pick(FIRST_IN)
    ins_short = brand(key)
    if st == 'submitted':
        body = (f'Dear {pat}, claim {cl} for {money(amt, "INR", "plain2", "Rs.")} registered under {ins_short} policy {pn}. '
                f'Track status on the {tpa} app. -{tpa}')
    elif st == 'approved':
        body = (f'{tpa}: Cashless request {cl} (policy {mask(pn)}, insurer {ins_short}) APPROVED for {money(amt, "INR", "plain0" if amt % 100 == 0 else "plain2", "Rs.")}. '
                'Final bill subject to policy terms.')
    elif st == 'paid':
        body = (f'Claim {cl} settled. {money(amt, "INR", "ind2", "Rs.")} paid to your bank a/c XX{digits(4)} via NEFT UTR {pick(["N", "SBIN"])}{digits(12)}. '
                f'Insurer: {ins_short}, Policy {pn}. -{tpa}')
    else:
        body = (f'Claim {cl} under {ins_short} policy {pn}: documents pending - original discharge summary, final bill. '
                f'Upload within 15 days to avoid closure. -{tpa}')
        amt = None
    ins_case('claim_update', 'sms', ['sms', 'tpa', st], f'{pick(["VM", "AD", "JM"])}-{tpa.replace(" ", "")[:6].upper()}', '', body, recv(d0), key,
             claim_status=st, claim_amount_minor=amt, currency='INR' if amt else None, policy_last4=last4(pn))


def claim_deficiency_mail():
    key = pick(['star', 'care', 'niva', 'abhi', 'manipal', 'sbigen'])
    pn = pn_style(INSURERS[key][6])
    cl = f'{digits(4)}{R.randint(100000, 999999)}'
    d0 = date_in()
    amt = rnd_minor(15000, 400000)
    ds = pick(DS_IN)
    patient = name_in()
    show_amt = R.random() < 0.6
    tags = ['query']
    lang = ''
    if R.random() < 0.35:
        lang = TAG_LINES['hindi_ins'] + '\n\n'
        tags.append('hindi')
    body = (f'Dear {patient},\n\n{lang}Sub: Requirement of additional documents - Claim No. {cl}\n\n'
            f'We refer to the reimbursement claim submitted under your {pt_name("health")} (Policy No. {pn}) for hospitalisation at '
            f'{pick(["Sunrise Multispeciality Hospital", "Lotus Care Hospital", "Shanti Nursing Home"])} from {fdate(d0 - dt.timedelta(days=12), ds)}. '
            + (f'Amount claimed: {money(amt, "INR", "ind2", "Rs. ")}.' if show_amt else '') +
            '\n\nTo process your claim we require the following:\n 1. Original final hospital bill with break-up\n 2. Investigation reports supporting the diagnosis\n 3. Cancelled cheque with name printed\n\n'
            'Please submit the documents within 30 days from the date of this letter, failing which the claim may be closed.\n\n'
            f'Regards,\nClaims Department\n{INSURERS[key][0]}')
    ins_case('claim_update', 'email_plain', tags, mail_from(key, 'claims'),
             f'Claim No. {cl} - Additional documents required', body, recv(d0), key,
             claim_status='info_requested', claim_amount_minor=amt if show_amt else None,
             currency='INR' if show_amt else None, policy_last4=last4(pn), **kind_fields('health'))


def claim_settled_html():
    key = pick(['star', 'care', 'niva', 'lombard', 'ergo', 'bajajgen', 'daman', 'orient', 'gig'])
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    cl = f'{pick(["CLM", "RC", "MC"])}/{digits(7)}'
    d0 = date_in()
    claimed = rnd_minor(20000, 300000) if cur == 'INR' else rnd_minor(1500, 30000)
    ded = R.randint(5, 25) * claimed // 100 // 100 * 100
    paid = claimed - ded
    ds = pick(ds_of(key))
    style = 'ind2' if cur == 'INR' else 'west2'
    rows = [('Claim number', cl), ('Policy number', pn), ('Patient name', name_in() if cur == 'INR' else name_ae()),
            ('Amount claimed', money(claimed, cur, style, cur + ' ')), ('Deductions', money(ded, cur, style, cur + ' ')),
            ('Amount settled', money(paid, cur, style, cur + ' ')), ('Payment date', fdate(d0, ds)),
            ('Payment reference', f'UTR{digits(12)}')]
    tags = ['table', 'settled']
    extra = ''
    if cur == 'AED' and R.random() < 0.6:
        extra = p(TAG_LINES['arabic_ins'])
        tags.append('arabic')
    inner = (p('Dear Member,') + extra + p('We are pleased to inform you that your reimbursement claim has been settled. Details are below:') +
             html_rows(rows) + p('Deductions are as per policy terms (non-payable items and co-payment). For a detailed settlement letter, log in to the member portal.'))
    ins_case('claim_update', 'email_html', tags, mail_from(key, 'claims'),
             f'Claim settled - {cl}', wrap_html(inner, INSURERS[key][0], '#2d6a4f'), recv(d0, tz_of(key)), key,
             claim_status='paid', claim_amount_minor=paid, currency=cur, policy_last4=last4(pn))


def claim_reject_pdf():
    key = pick(['star', 'care', 'niva', 'nia', 'oic', 'tataaig', 'dic', 'sukoon'])
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    cl = digits(10)
    d0 = date_in()
    amt = rnd_minor(10000, 200000) if cur == 'INR' else rnd_minor(800, 20000)
    ds = pick(ds_of(key))
    reason = pick(['Pre-existing disease not disclosed at the time of proposal (waiting period of 36 months not completed).',
                   'Hospitalisation was primarily for investigation and evaluation, which is excluded under the policy.',
                   'The treatment taken is cosmetic in nature and excluded under the policy wording.'])
    lines = [f'{INSURERS[key][0]}', '', '                       REPUDIATION OF CLAIM', '', ('Date', fdate(d0, ds)),
             ('Claim No', cl), ('Policy No', pn), ('Policy type', pt_name('health')),
             ('Amount claimed', money(amt, cur, 'ind2' if cur == 'INR' else 'west2', cur + ' ')), '',
             '   Dear Sir/Madam,', '', '   We regret to inform you that the above claim has been repudiated for the following reason:',
             f'   {reason}', '',
             '   If you are not satisfied, you may approach our Grievance Redressal Officer within 15 days or the Insurance',
             '   Ombudsman.', '', '   Authorised Signatory                                               Page 1 of 1']
    body = 'Dear Customer,\n\nPlease find the attached letter regarding your claim.\n\n=== ClaimLetter.pdf ===\n' + pdf_layout(lines)
    ins_case('claim_update', 'pdf_text', ['pdf', 'rejected'], mail_from(key, 'claims'),
             f'Claim {cl} - decision letter', body, recv(d0, tz_of(key)), key, claim_status='rejected',
             claim_amount_minor=amt, currency=cur, policy_last4=last4(pn), **kind_fields('health'))


def claim_cashless_approval():
    key = pick(['star', 'care', 'niva', 'manipal', 'abhi', 'nia', 'uiic'])
    tpa = pick(['Medi Assist', 'Raksha Health Insurance TPA', 'Family Health Plan Insurance TPA', 'Ericson TPA'])
    pn = pn_style(INSURERS[key][6])
    cl = f'PA{digits(9)}'
    d0 = date_in()
    req = rnd_minor(50000, 400000, False)
    appr = req - R.randint(1, 9) * 5000 * 100 if R.random() < 0.6 else req
    appr = max(appr, 10000 * 100)
    ds = pick(DS_IN)
    rows = [('Pre-authorisation no.', cl), ('Patient', name_in()), ('Hospital', pick(['Apollo Spectra (Network)', 'Fortis Escorts (Network)', 'Manipal Hospital (Network)'])),
            ('Insurer', INSURERS[key][0]), ('Policy no.', pn), ('Amount requested', money(req, 'INR', 'ind0', 'Rs. ')),
            ('Amount authorised', money(appr, 'INR', 'ind0', 'Rs. ')), ('Date of admission', fdate(d0, ds))]
    inner = (p('Dear Sir/Madam,') + p('Cashless authorisation has been APPROVED as per the details below. The final settlement will be done on receipt of the final bill and discharge summary from the hospital.') +
             html_rows(rows) + p(f'{tpa} is a third party administrator and does not underwrite the policy.'))
    ins_case('claim_update', 'email_html', ['tpa', 'cashless', 'table'], f'{tpa} <preauth@{tpa.split()[0].lower()}.example.in>',
             f'Cashless approval - {cl}', wrap_html(inner, tpa, '#6b21a8'), recv(d0), key,
             claim_status='approved', claim_amount_minor=appr, currency='INR', policy_last4=last4(pn))


def claim_uae_motor_whatsapp():
    key = ins_with('motor', 'AE')
    pn = pn_style('ae_mot')
    cl = f'MC-{2027}-{digits(6)}'
    d0 = date_in()
    st = pick(['submitted', 'approved', 'paid', 'rejected'])
    amt = rnd_minor(1500, 25000)
    msg = {
        'submitted': f'We have registered your motor claim *{cl}* for {money(amt, "AED", "west2", "AED ")}. A surveyor will contact you within 2 working days.',
        'approved': f'Good news! Your motor claim *{cl}* has been *approved* for repairs of {money(amt, "AED", "west2", "AED ")}. Please take the vehicle to the assigned garage.',
        'paid': f'Your motor claim *{cl}* has been *paid*: {money(amt, "AED", "west2", "AED ")} transferred to your account on file.',
        'rejected': f'Your motor claim *{cl}* for {money(amt, "AED", "west2", "AED ")} has been *declined* as the driver did not hold a valid UAE licence at the time of the accident.',
    }[st]
    body = (f'{brand(key)} 🚘\n\nHello {pick(FIRST_AE)},\n{msg}\n\nPolicy: {pn}\nPlate: {vehicle_ae()}\n\nReply 1 to talk to an agent.')
    ins_case('claim_update', 'whatsapp', ['whatsapp', 'uae', st], f'{brand(key)} (WhatsApp) <+971 {digits(2)} {digits(7)}>',
             '', body, recv(d0, '+04:00'), key, claim_status=st, claim_amount_minor=amt, currency='AED',
             policy_last4=last4(pn), **kind_fields('motor'))


def claim_travel_usd():
    key = pick(['tataaig', 'lombard', 'care', 'allianz', 'digit'])
    pn = pn_style(INSURERS[key][6])
    cl = f'TRV{digits(8)}'
    d0 = date_in()
    st = pick(['paid', 'approved', 'submitted'])
    cur = pick(['USD', 'EUR'])
    amt = rnd_minor(150, 2400)
    what = pick(['baggage delay', 'trip cancellation', 'outpatient treatment abroad', 'flight delay'])
    verb = {'paid': 'has been paid', 'approved': 'has been approved', 'submitted': 'has been received and is under review'}[st]
    lbl = {'paid': 'Amount paid', 'approved': 'Approved amount', 'submitted': 'Amount claimed'}[st]
    body = (f'Dear {name_in()},\n\nYour {pt_name("travel")} claim for {what} {verb}.\n\nClaim reference: {cl}\nPolicy number: {pn}\n'
            f'{lbl}: {money(amt, cur, "west2", cur + " ")}\n\n'
            + ('The amount will be credited in INR at the exchange rate on the date of payment.\n\n' if st == 'paid' else '') +
            f'Thank you,\nTravel Claims, {INSURERS[key][0]}')
    ins_case('claim_update', 'email_plain', ['travel', 'fx', st], mail_from(key, 'travelclaims'),
             f'Update on your travel claim {cl}', body, recv(d0), key, claim_status=st, claim_amount_minor=amt,
             currency=cur, policy_last4=last4(pn), **kind_fields('travel'))


def claim_reply_thread():
    key = pick(['ergo', 'lombard', 'acko', 'digit', 'bajajgen', 'star'])
    line = 'motor' if key in ('acko', 'digit') else pick(['motor', 'health'])
    if line not in INSURERS[key][5]:
        line = 'health'
    pn = pn_style(INSURERS[key][6])
    cl = f'{digits(10)}'
    d0 = date_in()
    st = pick(['approved', 'paid', 'info_requested', 'submitted'])
    amt = rnd_minor(5000, 150000)
    ds = pick(DS_IN)
    holder = name_in()
    q = f'Hello,\nIt has been 3 weeks since I filed claim {cl} for policy {pn}. What is the status?\n\n{holder}'
    status_txt = {
        'approved': f'your claim has been approved for {money(amt, "INR", "ind2", "Rs. ")} on {fdate(d0, ds)}. The payment will be processed within 7 working days',
        'paid': f'your claim has been settled and {money(amt, "INR", "ind2", "Rs. ")} was transferred to your registered bank account on {fdate(d0, ds)}',
        'info_requested': 'we are awaiting the repair estimate and the FIR copy from you. Please upload them through the link sent earlier so that we can proceed',
        'submitted': f'your claim for {money(amt, "INR", "ind2", "Rs. ")} is registered and is currently with our surveyor for assessment',
    }[st]
    body = (f'Dear {holder},\n\nThank you for your patience. With reference to claim number {cl} under your {pt_name(line)} {pn}, '
            f'{status_txt}.\n\nWe regret the inconvenience caused.\n\nWarm regards,\nClaims Desk\n{INSURERS[key][0]}\n\n'
            f'-----Original Message-----\nFrom: {holder}\nSent: {fdate(d0 - dt.timedelta(days=2), "d_month_y")}\n' + quote_lines(q))
    exp_amt = None if st == 'info_requested' else amt
    ins_case('claim_update', 'email_plain', ['reply', 'quoted', st], mail_from(key, 'claims.support'),
             f'RE: Claim status {cl}', body, recv(d0), key, claim_status=st, claim_amount_minor=exp_amt,
             currency='INR' if exp_amt else None, policy_last4=last4(pn), **kind_fields(line))


def claim_uae_health_digest():
    key = pick(['daman', 'dic', 'sukoon', 'gig', 'orient'])
    tpa = pick(['NAS', 'Nextcare', 'MedNet', 'NEURON'])
    pn = pn_style('ae_med')
    cl = f'R{digits(9)}'
    d0 = date_in()
    st = pick(['paid', 'rejected', 'submitted', 'approved'])
    amt = rnd_minor(200, 6000)
    phr = {'paid': f'reimbursed AED {famt(amt, "west2")}', 'rejected': f'rejected (claimed AED {famt(amt, "west2")})',
           'submitted': f'received for AED {famt(amt, "west2")}', 'approved': f'approved for AED {famt(amt, "west2")}'}[st]
    item = f'{tpa} · Claim {cl} on {brand(key)} policy {pn}: {phr}.'
    noise = ['Careem · Your ride to DXB T3 is confirmed', 'Talabat · Your order is on the way', 'du · Your bill is ready',
             'Noon · Yellow Friday deals are live', 'Instagram · 3 new followers']
    R.shuffle(noise)
    lines = noise[:3] + [item]
    R.shuffle(lines)
    body = 'Notifications (4)\n' + '\n'.join(lines)
    ins_case('claim_update', 'app_digest', ['digest', 'uae', 'tpa', st], 'Notification summary <digest@device.local>',
             'Notification summary', body, recv(d0, '+04:00', 19), key, claim_status=st, claim_amount_minor=amt,
             currency='AED', policy_last4=last4(pn))


CLAIM_T = [claim_tpa_sms, claim_deficiency_mail, claim_settled_html, claim_reject_pdf, claim_cashless_approval,
           claim_uae_motor_whatsapp, claim_travel_usd, claim_reply_thread, claim_uae_health_digest]


# ============================================================ policy ended
def end_lapse_plain():
    line = pick(['term', 'endow', 'ulip'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    due = date_in(D(2026, 10, 1), D(2027, 3, 1))
    d0 = due + dt.timedelta(days=R.randint(31, 60))
    prem = premium_amount(line, 'INR')
    ds = pick(DS_IN)
    holder = name_in()
    tags = ['lapse']
    lang = ''
    if R.random() < 0.4:
        lk = pick(['tamil_ins', 'hindi_ins'])
        lang = '\n' + TAG_LINES[lk] + '\n'
        tags.append(lk.split('_')[0])
    body = (f'Dear {holder},\n{lang}\nWe regret to inform you that your policy no. {pn} ({pt_name(line)}) has LAPSED as the premium of '
            f'{money(prem, "INR", "ind2", "Rs. ")} due on {fdate(due, ds)} was not received within the grace period.\n\n'
            'As a result, the life cover under the policy has ceased. You can revive the policy within 5 years from the date of the first unpaid premium '
            'by paying all due premiums with interest, subject to underwriting.\n\n'
            f'Regards,\n{INSURERS[key][0]}')
    ins_case('policy_ended', 'email_plain', tags, mail_from(key), f'Important: Your policy {mask(pn)} has lapsed', body,
             recv(d0), key, end_reason='lapsed', policy_last4=last4(pn), **kind_fields(line))


def end_surrender_html():
    line = pick(['ulip', 'endow'])
    key = ins_with(line, pick(['IN', 'IN', 'AE']))
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    d0 = date_in()
    sv = rnd_minor(50000, 900000) if cur == 'INR' else rnd_minor(5000, 90000)
    ds = pick(ds_of(key))
    rows = [('Policy number', pn), ('Plan', pt_name(line)), ('Request type', 'Full surrender'),
            ('Surrender value paid', money(sv, cur, 'ind2' if cur == 'INR' else 'west2', cur + ' ')), ('Payout date', fdate(d0, ds)),
            ('Policy status', 'Surrendered')]
    inner = (p('Dear Policyholder,') + p('As requested, your policy has been surrendered and the surrender value has been credited to your registered bank account. All benefits under the policy have ceased.') +
             html_rows(rows) + p('We are sorry to see you go. If this request was not made by you, please call us immediately.'))
    ins_case('policy_ended', 'email_html', ['surrender', 'table'], mail_from(key, 'service'),
             f'Surrender processed - policy {pn}', wrap_html(inner, INSURERS[key][0], '#7c2d12'), recv(d0, tz_of(key)), key,
             end_reason='surrendered', policy_last4=last4(pn), **kind_fields(line))


def end_freelook():
    line = pick(['term', 'health', 'ulip', 'ci'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    d0 = date_in()
    ref = rnd_minor(5000, 60000)
    ds = pick(DS_IN)
    body = (f'Dear {name_in()},\n\nYour request for free look cancellation of policy {pn} ({pt_name(line)}) has been processed on {fdate(d0, ds)}. '
            f'The policy stands cancelled from inception.\n\nRefund of {money(ref, "INR", "ind2", "Rs. ")} (premium less stamp duty and proportionate risk premium) '
            'will be credited to your bank account in 7 working days.\n\nThank you,\n' + INSURERS[key][0])
    ins_case('policy_ended', 'email_plain', ['free_look', 'refund'], mail_from(key, 'service'),
             f'Free look cancellation - {pn}', body, recv(d0), key, end_reason='cancelled', policy_last4=last4(pn),
             **kind_fields(line))


def end_motor_cancel():
    line = pick(['motor', 'bike'])
    key = ins_with(line, pick(['IN', 'AE']))
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    d0 = date_in()
    ds = pick(ds_of(key))
    veh = vehicle_in() if cur == 'INR' else vehicle_ae()
    word = 'car insurance' if line == 'motor' else 'two wheeler insurance'
    body = (f'Hello,\n\nAs per your request following the sale of vehicle {veh}, your {word} policy {pn} has been cancelled with effect from '
            f'{fdate(d0, ds)}. A pro-rata refund, if applicable, will be processed to the original payment method.\n\n'
            f'Your No Claim Bonus certificate is attached; you can use it for your next vehicle.\n\n{INSURERS[key][0]}')
    ins_case('policy_ended', 'email_plain', ['cancel', 'vehicle_sold'], mail_from(key), f'Policy cancellation confirmation - {pn}', body,
             recv(d0, tz_of(key)), key, end_reason='cancelled', policy_last4=last4(pn), **kind_fields(line))


def end_uae_visa_cancel():
    key = pick(['daman', 'dic', 'orient', 'sukoon', 'watania', 'gig'])
    pn = pn_style('ae_med')
    d0 = date_in()
    ds = pick(DS_AE)
    ref = rnd_minor(300, 4000)
    tags = ['uae', 'visa']
    ar = ''
    if R.random() < 0.5:
        ar = '\n\n' + TAG_LINES['arabic_ins']
        tags.append('arabic')
    body = (f'Dear Member,{ar}\n\nFollowing the cancellation of your residence visa, your health insurance policy {pn} has been cancelled '
            f'effective {fdate(d0, ds)}. A refund of {money(ref, "AED", "west2", "AED ")} for the unused period has been sent to your employer.\n\n'
            f'Please do not use your medical card after this date.\n\n{INSURERS[key][0]}')
    ins_case('policy_ended', 'email_plain', tags, mail_from(key, 'membership'), 'Health insurance cancelled', body,
             recv(d0, '+04:00'), key, end_reason='cancelled', policy_last4=last4(pn), **kind_fields('health'))


def end_sms():
    line = pick(['term', 'endow', 'health'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    d0 = date_in()
    ds = pick(['dmy_slash', 'd_mon_y', 'dmonyyyy'])
    v = R.randint(0, 2)
    if v == 0:
        body = f'Your policy {mask(pn)} has lapsed due to non-payment of premium. Revive now to restore your cover: https://exmpl.in/rv{digits(4)} - {brand(key)}'
        reason, k = 'lapsed', {}
    elif v == 1:
        body = f'{brand(key)}: Surrender of policy {pn} processed on {fdate(d0, ds)}. Amount will be credited to your bank a/c in 3 working days.'
        reason, k = 'surrendered', {}
    else:
        body = f'Dear Customer, your {"Health" if line == "health" else "Life"} policy {pn} with {brand(key)} stands cancelled as requested on {fdate(d0, ds)}.'
        reason, k = 'cancelled', (kind_fields('health') if line == 'health' else {})
    ins_case('policy_ended', 'sms', ['sms', reason], sms_from(key), '', body, recv(d0), key, end_reason=reason,
             policy_last4=last4(pn), **k)


def end_whatsapp():
    line = pick(['ulip', 'term', 'health'])
    key = ins_with(line, 'IN')
    pn = pn_style(INSURERS[key][6])
    d0 = date_in()
    ds = pick(['d_mon_y_sp', 'd_month_y'])
    reason = pick(['surrendered', 'lapsed'])
    word = {'ulip': 'ULIP', 'term': 'term plan', 'health': 'health policy'}[line]
    if reason == 'surrendered':
        msg = f'Your {word} *{pn}* has been *surrendered* on {fdate(d0, ds)}. The fund value will reach your bank account shortly.'
    else:
        msg = f'⚠️ Your {word} *{pn}* has *lapsed* because the premium was not paid in the grace period. Reply REVIVE to know how to restart your cover.'
    body = f'{brand(key)}\n\n{msg}\n\nNeed help? Type *MENU*.'
    ins_case('policy_ended', 'whatsapp', ['whatsapp', reason], f'{brand(key)} (WhatsApp) <+91 {digits(5)} {digits(5)}>', '', body,
             recv(d0), key, end_reason=reason, policy_last4=last4(pn), **kind_fields(line))


def end_pdf_letter():
    line = pick(['term', 'endow', 'motor', 'health'])
    key = ins_with(line, pick(['IN', 'AE']))
    cur = cur_of(key)
    pn = pn_style(INSURERS[key][6])
    d0 = date_in()
    ds = pick(ds_of(key))
    reason = pick(['cancelled', 'lapsed']) if line in ('term', 'endow') else 'cancelled'
    if reason == 'lapsed':
        txt = ['   The above policy has lapsed with effect from the due date of the unpaid premium, as no premium was',
               '   received within the grace period. No benefits are payable under the policy.']
    else:
        txt = ['   As requested by you, the above policy has been cancelled. Cover under the policy ceases from the date',
               '   mentioned below. Any refund due as per the policy terms will be paid to your registered account.']
    lines = [f'{INSURERS[key][0]}', '', '                 POLICY ' + ('LAPSE INTIMATION' if reason == 'lapsed' else 'CANCELLATION ENDORSEMENT'), '',
             ('Policy No.', pn), ('Product', pt_name(line)), ('Effective date', fdate(d0, ds)), ''] + txt + ['', '                                                                  Page 1 of 1']
    body = 'Dear Customer,\n\nPlease find the enclosed letter.\n\n[PDF text follows]\n' + pdf_layout(lines)
    ins_case('policy_ended', 'pdf_text', ['pdf', reason], mail_from(key), f'Policy {pn} - {"lapse intimation" if reason == "lapsed" else "cancellation"}',
             body, recv(d0, tz_of(key)), key, end_reason=reason, policy_last4=last4(pn), **kind_fields(line))


END_T = [end_lapse_plain, end_surrender_html, end_freelook, end_motor_cancel, end_uae_visa_cancel, end_sms,
         end_whatsapp, end_pdf_letter]


# ============================================================ FD banks
BANKS = {
    # key: display, aliases, domain, sms id, country, kind (bank / sfb / nbfc / post / coop / islamic)
    'sbi': ('State Bank of India', ['sbi', 'state bank of india'], 'sbi.co.in', 'SBIINB', 'IN', 'psu'),
    'hdfc': ('HDFC Bank', ['hdfc bank', 'hdfc'], 'hdfcbank.net', 'HDFCBK', 'IN', 'pvt'),
    'icici': ('ICICI Bank', ['icici bank', 'icici'], 'icicibank.com', 'ICICIB', 'IN', 'pvt'),
    'axis': ('Axis Bank', ['axis bank', 'axis'], 'axisbank.com', 'AXISBK', 'IN', 'pvt'),
    'kotak': ('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak'], 'kotak.com', 'KOTAKB', 'IN', 'pvt'),
    'pnb': ('Punjab National Bank', ['punjab national bank', 'pnb'], 'pnb.co.in', 'PNBSMS', 'IN', 'psu'),
    'bob': ('Bank of Baroda', ['bank of baroda', 'bob'], 'bankofbaroda.co.in', 'BOBTXN', 'IN', 'psu'),
    'canara': ('Canara Bank', ['canara bank', 'canara'], 'canarabank.com', 'CANBNK', 'IN', 'psu'),
    'union': ('Union Bank of India', ['union bank of india', 'union bank'], 'unionbankofindia.co.in', 'UBOIIN', 'IN', 'psu'),
    'indusind': ('IndusInd Bank', ['indusind bank', 'indusind'], 'indusind.com', 'INDUSB', 'IN', 'pvt'),
    'idfc': ('IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'], 'idfcfirstbank.com', 'IDFCFB', 'IN', 'pvt'),
    'federal': ('Federal Bank', ['federal bank'], 'federalbank.co.in', 'FEDBNK', 'IN', 'pvt'),
    'sib': ('South Indian Bank', ['south indian bank'], 'southindianbank.com', 'SIBSMS', 'IN', 'pvt'),
    'au': ('AU Small Finance Bank', ['au small finance bank', 'au bank', 'au sfb'], 'aubank.in', 'AUBANK', 'IN', 'sfb'),
    'equitas': ('Equitas Small Finance Bank', ['equitas small finance bank', 'equitas'], 'equitasbank.com', 'EQUTAS', 'IN', 'sfb'),
    'ujjivan': ('Ujjivan Small Finance Bank', ['ujjivan small finance bank', 'ujjivan'], 'ujjivansfb.in', 'UJJIVN', 'IN', 'sfb'),
    'suryoday': ('Suryoday Small Finance Bank', ['suryoday small finance bank', 'suryoday'], 'suryodaybank.com', 'SURYDY', 'IN', 'sfb'),
    'unity': ('Unity Small Finance Bank', ['unity small finance bank', 'unity bank', 'unity sfb'], 'theunitybank.com', 'UNITYB', 'IN', 'sfb'),
    'shivalik': ('Shivalik Small Finance Bank', ['shivalik small finance bank', 'shivalik'], 'shivalikbank.com', 'SHVLIK', 'IN', 'sfb'),
    'utkarsh': ('Utkarsh Small Finance Bank', ['utkarsh small finance bank', 'utkarsh'], 'utkarsh.bank', 'UTKSFB', 'IN', 'sfb'),
    'bajajfin': ('Bajaj Finance Limited', ['bajaj finance'], 'bajajfinserv.in', 'BAJFIN', 'IN', 'nbfc'),
    'shriram': ('Shriram Finance Limited', ['shriram finance', 'shriram'], 'shriramfinance.in', 'SHRIRM', 'IN', 'nbfc'),
    'mahfin': ('Mahindra & Mahindra Financial Services Ltd', ['mahindra finance', 'mahindra & mahindra financial services', 'mahindra'], 'mahindrafinance.com', 'MMFSL', 'IN', 'nbfc'),
    'pnbhf': ('PNB Housing Finance', ['pnb housing finance', 'pnb housing'], 'pnbhousing.com', 'PNBHFL', 'IN', 'nbfc'),
    'lichf': ('LIC Housing Finance', ['lic housing finance', 'lic hfl'], 'lichousing.com', 'LICHFL', 'IN', 'nbfc'),
    'sundaram': ('Sundaram Finance', ['sundaram finance'], 'sundaramfinance.in', 'SUNFIN', 'IN', 'nbfc'),
    'post': ('India Post', ['india post', 'post office', 'department of posts'], 'indiapost.gov.in', 'INDPST', 'IN', 'post'),
    'saraswat': ('Saraswat Co-operative Bank', ['saraswat co-operative bank', 'saraswat bank', 'saraswat'], 'saraswatbank.com', 'SARBNK', 'IN', 'coop'),
    'enbd': ('Emirates NBD', ['emirates nbd'], 'emiratesnbd.com', 'EmiratesNBD', 'AE', 'bank'),
    'adcb': ('ADCB', ['adcb', 'abu dhabi commercial bank'], 'adcb.com', 'ADCBAlert', 'AE', 'bank'),
    'fab': ('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'bankfab.com', 'FAB', 'AE', 'bank'),
    'mashreq': ('Mashreq', ['mashreq', 'mashreq bank'], 'mashreq.com', 'MASHREQ', 'AE', 'bank'),
    'rak': ('RAKBANK', ['rakbank', 'rak bank', 'national bank of ras al khaimah'], 'rakbank.ae', 'RAKBANK', 'AE', 'bank'),
    'cbd': ('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'cbd.ae', 'CBD', 'AE', 'bank'),
    'hsbcae': ('HSBC Bank Middle East', ['hsbc'], 'hsbc.ae', 'HSBC', 'AE', 'bank'),
    'wio': ('Wio Bank', ['wio bank', 'wio'], 'wio.io', 'Wio', 'AE', 'bank'),
    'dib': ('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'dib.ae', 'DIB', 'AE', 'islamic'),
    'adib': ('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'adib.ae', 'ADIB', 'AE', 'islamic'),
    'ei': ('Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae', 'EIBANK', 'AE', 'islamic'),
    'ajman': ('Ajman Bank', ['ajman bank'], 'ajmanbank.ae', 'AjmanBank', 'AE', 'islamic'),
}
IN_BANKS = [k for k, v in BANKS.items() if v[4] == 'IN']
AE_BANKS = [k for k, v in BANKS.items() if v[4] == 'AE']


def bank_of(kinds=None, country=None):
    ks = [k for k, v in BANKS.items() if (kinds is None or v[5] in kinds) and (country is None or v[4] == country)]
    return pick(ks)


def rate_for(bkey, cur='INR'):
    kind = BANKS[bkey][5]
    if cur == 'USD':
        return pick([425, 450, 475, 510, 535])
    if BANKS[bkey][4] == 'AE':
        return pick([300, 325, 350, 375, 400, 410, 425, 450, 475])
    return pick({'psu': [625, 650, 680, 700, 710, 725, 750], 'pvt': [660, 700, 710, 725, 740, 760, 775],
                 'sfb': [790, 805, 825, 850, 860, 875, 900, 910], 'nbfc': [780, 800, 820, 835, 860, 875, 895],
                 'post': [690, 700, 710, 750], 'coop': [700, 725, 750, 775]}[kind])


def fd_principal(cur):
    if cur == 'INR':
        return pick([25000, 50000, 75000, 100000, 150000, 200000, 250000, 300000, 500000, 1000000, 120000, 35000]) * 100 + \
            (R.randint(1, 9999) * 100 + R.randint(0, 99) if R.random() < 0.15 else 0)
    return pick([10000, 25000, 50000, 75000, 100000, 150000, 250000, 30000]) * 100


def maturity_calc(p, bps, start, end, mode='quarterly'):
    days = (end - start).days
    r = bps / 10000
    if mode == 'simple':
        v = p * (1 + r * days / 365)
    else:
        q = days / 365 * 4
        v = p * (1 + r / 4) ** q
    return int(round(v))


def add_months(d, m):
    import calendar
    y, mo = d.year + (d.month - 1 + m) // 12, (d.month - 1 + m) % 12 + 1
    return D(y, mo, min(d.day, calendar.monthrange(y, mo)[1]))


def tenure_text(months, days_extra=0):
    if months % 12 == 0 and not days_extra:
        y = months // 12
        return pick([f'{y} year' + ('s' if y > 1 else ''), f'{months} months', f'{y} Y 0 M 0 D'])
    return f'{months} months' + (f' {days_extra} days' if days_extra else '')


def acct(n=None):
    return digits(n or pick([11, 12, 14, 15, 16]))


def dep_case(kind, channel, tags, frm, subject, body, received, bkey, **exp):
    disp, aliases = BANKS[bkey][0], BANKS[bkey][1]
    e = {'kind': kind, 'bank': disp, 'bank_aliases': aliases, 'country': BANKS[bkey][4]}
    for k, v in exp.items():
        if v is not None:
            e[k] = v
    DEP_CASES.append({
        'id': f'h19-dep-{"notice" if "notice" in tags else kind}-{len(DEP_CASES) + 1:03d}',
        'source': channel, 'channel': channel, 'tags': tags,
        'from': frm, 'subject': subject, 'body': body,
        'received_at': received, 'expect': e,
    })


def bmail(bkey, local=None):
    disp, _, dom = BANKS[bkey][:3]
    return f'{disp} <{local or pick(["alerts", "noreply", "customercare", "info", "donotreply"])}@{dom}>'


def bsms(bkey):
    s = BANKS[bkey][3]
    if BANKS[bkey][4] == 'IN':
        return f"{pick(['VM', 'AD', 'JD', 'BP', 'VK', 'AX', 'JM'])}-{s[:6].upper()}-{pick(['S', 'T'])}"
    return s


def bds(bkey):
    return DS_IN if BANKS[bkey][4] == 'IN' else DS_AE


def btz(bkey):
    return '+05:30' if BANKS[bkey][4] == 'IN' else '+04:00'


def bshort(bkey):
    d = BANKS[bkey][0]
    return re.sub(r' (Limited|Ltd)$', '', d)


def pct(bps, style=None):
    style = style or pick(['2', '2', 'g', 'pa'])
    if style == 'g':
        return f'{bps / 100:g}%'
    if style == 'pa':
        return f'{bps / 100:.2f}% p.a.'
    return f'{bps / 100:.2f}%'


# ============================================================ FD opened
def fd_open_html():
    b = bank_of(['psu', 'pvt', 'coop'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    start = date_in()
    months = pick([12, 15, 18, 24, 36, 60, 13, 444 // 30])
    end = add_months(start, months)
    mat = maturity_calc(p_, r_, start, end)
    no = acct()
    ds = pick(DS_IN)
    rows = [('Deposit account number', no), ('Deposit type', pick(['Fixed Deposit (Cumulative)', 'Term Deposit - Reinvestment', 'FD - Quarterly compounding'])),
            ('Deposit amount', money(p_, 'INR', 'ind2', 'INR ')), ('Rate of interest', pct(r_, 'pa')),
            ('Tenure', tenure_text(months)), ('Value date', fdate(start, ds)), ('Maturity date', fdate(end, ds)),
            ('Maturity amount', money(mat, 'INR', 'ind2', 'INR ')), ('Nominee', 'Registered')]
    inner = (p('Dear Customer,') + p(f'Thank you for choosing {bshort(b)}. Your fixed deposit has been opened successfully. The details are as below:') +
             html_rows(rows) + p('Interest rates are subject to change for new deposits. TDS will be deducted as per Income Tax rules if Form 15G/15H is not submitted.'))
    dep_case('opened', 'email_html', ['table', 'advice'], bmail(b), 'Fixed Deposit Advice', wrap_html(inner, BANKS[b][0], '#0f4c81'),
             recv(start), b, currency='INR', principal_minor=p_, rate_bps=r_, start_on=iso(start), matures_on=iso(end),
             maturity_amount_minor=mat, last4=no[-4:])


def fd_open_sms():
    b = bank_of(['psu', 'pvt', 'sfb'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    start = date_in()
    end = add_months(start, pick([12, 24, 36, 18, 6]))
    mat = maturity_calc(p_, r_, start, end)
    no = acct()
    ds = pick(['d_mon_y', 'dmy_dash', 'dmy_slash', 'd_mon_yy', 'dmonyyyy'])
    v = R.randint(0, 2)
    if v == 0:
        body = (f'Dear Customer, FD A/c XX{no[-4:]} opened for {money(p_, "INR", "plain2", "Rs.")} @ {pct(r_, "2")} p.a. '
                f'Maturity Dt {fdate(end, ds)} Mat Amt {money(mat, "INR", "plain2", "Rs.")} -{bshort(b)}')
        ex = dict(maturity_amount_minor=mat)
    elif v == 1:
        body = (f'{bshort(b)}: Your Fixed Deposit no. {mask(no, "X")} of {money(p_, "INR", "ind0" if p_ % 100 == 0 else "ind2", "INR ")} '
                f'is booked at {pct(r_, "g")} for tenure till {fdate(end, ds)}. Thank you for banking with us.')
        ex = {}
    else:
        body = (f'Deposit of {money(p_, "INR", "ind2", "Rs ")} in FD {mask(no, "*")} created on {fdate(start, ds)}, ROI {pct(r_, "2")}, '
                f'maturity {fdate(end, ds)}. -{bshort(b)}')
        ex = dict(start_on=iso(start))
    dep_case('opened', 'sms', ['sms', f'v{v}'], bsms(b), '', body, recv(start), b, currency='INR', principal_minor=p_,
             rate_bps=r_, matures_on=iso(end), last4=no[-4:], **ex)


def fd_open_uae():
    b = bank_of(['bank', 'islamic'], 'AE')
    isl = BANKS[b][5] == 'islamic'
    p_ = fd_principal('AED')
    cur = 'USD' if R.random() < 0.2 else 'AED'
    r_ = rate_for(b, cur)
    start = date_in()
    months = pick([1, 3, 6, 12])
    end = add_months(start, months)
    mat = maturity_calc(p_, r_, start, end, 'simple')
    no = acct(pick([12, 13, 14]))
    ds = pick(DS_AE)
    tags = ['uae', 'islamic' if isl else 'conventional']
    ar = ''
    if R.random() < 0.5:
        ar = TAG_LINES['arabic_fd'] + '\n\n'
        tags.append('arabic')
    if isl:
        prod = pick(['Wakala Deposit', 'Mudaraba Term Investment Deposit', 'Islamic Term Deposit (Wakala)'])
        body = (f'{ar}Dear Valued Customer,\n\nYour {prod} has been booked successfully.\n\n'
                f'Deposit reference: {no}\nInvestment amount: {money(p_, cur, "west2", cur + " ")}\n'
                f'Expected profit rate: {pct(r_, "2")} per annum\nStart date: {fdate(start, ds)}\nMaturity date: {fdate(end, ds)}\n'
                f'Expected profit at maturity: {money(mat - p_, cur, "west2", cur + " ")}\n\n'
                'The expected profit rate is indicative and the actual profit may vary as per the Wakala/Mudaraba agreement.\n\n'
                f'{BANKS[b][0]}')
        ex = {}
    else:
        body = (f'{ar}Dear Customer,\n\nWe confirm the booking of your Fixed Deposit.\n\nFD number: {no}\n'
                f'Principal: {money(p_, cur, "west2", cur + " ")}\nInterest rate: {pct(r_, "pa")}\nTenor: {months} month{"s" if months > 1 else ""}\n'
                f'Booking date: {fdate(start, ds)}\nMaturity date: {fdate(end, ds)}\nMaturity amount: {money(mat, cur, "west2", cur + " ")}\n\n'
                f'Thank you for banking with {BANKS[b][0]}.')
        ex = dict(maturity_amount_minor=mat)
    dep_case('opened', 'email_plain', tags, bmail(b), pick(['Deposit booking confirmation', 'Your Fixed Deposit is booked', 'Term deposit confirmation']),
             body, recv(start, '+04:00'), b, currency=cur, principal_minor=p_, rate_bps=r_, start_on=iso(start),
             matures_on=iso(end), last4=no[-4:], **ex)


def fd_open_fintech():
    b = pick(['shivalik', 'suryoday', 'unity', 'utkarsh', 'ujjivan', 'bajajfin', 'shriram', 'federal'])
    app = pick(['Stable Money', 'Jupiter', 'Fi Money', 'Groww', 'Upswing', 'Paytm Money']) if b != 'federal' else pick(['Jupiter', 'Fi Money'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    start = date_in()
    months = pick([12, 18, 24, 36, 15])
    end = add_months(start, months)
    mat = maturity_calc(p_, r_, start, end)
    no = acct()
    ds = pick(['d_mon_y_sp', 'd_month_y', 'dmy_slash'])
    if R.random() < 0.5:
        ch = 'whatsapp'
        body = (f'🎉 *FD booked!*\n\nYour fixed deposit with *{BANKS[b][0]}* is confirmed via {app}.\n\n'
                f'💰 Amount: {money(p_, "INR", "ind0" if p_ % 100 == 0 else "ind2", "₹")}\n📈 Interest: {pct(r_, "2")} p.a.\n'
                f'🗓️ Matures on: {fdate(end, ds)}\n💵 Maturity amount: {money(mat, "INR", "ind2", "₹")}\n🔢 FD no: XXXX{no[-4:]}\n\n'
                + ('Your deposit is insured up to ₹5 lakh by DICGC.' if BANKS[b][5] != 'nbfc' else 'Corporate FDs are not covered by DICGC insurance.'))
        frm = f'{app} (WhatsApp) <+91 {digits(5)} {digits(5)}>'
    else:
        ch = 'email_html'
        rows = [('Bank', BANKS[b][0]), ('FD amount', money(p_, 'INR', 'ind2', '₹')), ('Interest rate', pct(r_, 'pa')),
                ('Booked on', fdate(start, ds)), ('Maturity date', fdate(end, ds)), ('Maturity amount', money(mat, 'INR', 'ind2', '₹')),
                ('FD account', 'XXXXXXXX' + no[-4:])]
        body = wrap_html(p('Hi there,') + p(f'Your FD has been successfully booked with {BANKS[b][0]} through {app}. 🎉') + html_rows(rows) +
                         p(f'{app} is a technology platform and not a bank. Deposits are held by the partner institution.' +
                           (' Deposits up to Rs 5 lakh are insured by DICGC.' if BANKS[b][5] != 'nbfc' else ' Corporate deposits are not insured by DICGC.')),
                         app, '#111827')
        frm = f'{app} <hello@{app.lower().replace(" ", "")}.example.in>'
    dep_case('opened', ch, ['fintech', ch], frm, '' if ch == 'whatsapp' else f'Your FD with {BANKS[b][0]} is booked 🎉', body,
             recv(start), b, currency='INR', principal_minor=p_, rate_bps=r_, matures_on=iso(end), maturity_amount_minor=mat,
             last4=no[-4:], **({'start_on': iso(start)} if ch == 'email_html' else {}))


def fd_open_nbfc_pdf():
    b = bank_of(['nbfc'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    start = date_in()
    months = pick([12, 24, 36, 44, 60])
    end = add_months(start, months)
    mat = maturity_calc(p_, r_, start, end, 'quarterly')
    no = digits(10)
    ds = pick(DS_IN)
    lines = [f'  {BANKS[b][0].upper()}', '  FIXED DEPOSIT RECEIPT (Non-transferable)', '',
             ('FDR No.', no), ('Name of depositor(s)', name_in()), ('Scheme', pick(['Cumulative', 'Cumulative - Senior Citizen'])),
             ('Deposit Amount (Rs.)', famt(p_, 'ind2')), ('Rate of Interest (% p.a.)', f'{r_ / 100:.2f}'),
             ('Period (months)', str(months)), ('Date of Deposit', fdate(start, ds)), ('Date of Maturity', fdate(end, ds)),
             ('Maturity Value (Rs.)', famt(mat, 'ind2')), '',
             '   Public deposits are not insured by DICGC. Rated AAA/Stable by a credit rating agency.',
             '   Premature withdrawal is subject to RBI Master Directions for NBFCs.', '', '                                         Page 1 of 1']
    body = 'Dear Investor,\n\nPlease find your FD receipt attached.\n\n[Attachment text: FDR.pdf]\n' + pdf_layout(lines)
    dep_case('opened', 'pdf_text', ['pdf', 'nbfc', 'corporate_fd'], bmail(b, 'fd.services'), f'Fixed Deposit Receipt - {no}', body,
             recv(start + dt.timedelta(days=1)), b, currency='INR', principal_minor=p_, rate_bps=r_, start_on=iso(start),
             matures_on=iso(end), maturity_amount_minor=mat, last4=no[-4:])


def fd_open_post():
    b = 'post'
    p_ = pick([10000, 50000, 100000, 200000, 500000]) * 100
    years = pick([1, 2, 3, 5])
    r_ = {1: 690, 2: 700, 3: 710, 5: 750}[years]
    start = date_in()
    end = add_months(start, 12 * years)
    no = digits(10)
    ds = pick(['dmy_slash', 'd_mon_y', 'dmy_dash'])
    if R.random() < 0.5:
        body = (f'Dear Customer, {years} Yr Time Deposit A/c No XXXXXX{no[-4:]} opened for {money(p_, "INR", "plain2", "Rs.")} '
                f'at {pct(r_, "g")} on {fdate(start, ds)}. Maturity on {fdate(end, ds)}. India Post')
        ch, frm, subj = 'sms', 'VM-INDPST-S', ''
    else:
        body = (f'Dear Customer,\n\nYour Post Office Time Deposit ({years} year) account has been opened.\n\nAccount number: {no}\n'
                f'Deposit amount: {money(p_, "INR", "ind2", "Rs. ")}\nRate of interest: {pct(r_, "2")} (compounded quarterly, paid annually)\n'
                f'Date of opening: {fdate(start, ds)}\nDate of maturity: {fdate(end, ds)}\n\nDepartment of Posts, Government of India\nIndia Post Payments Bank / IPPB mobile banking')
        ch, frm, subj = 'email_plain', 'India Post <dop.alerts@indiapost.gov.in>', 'Time Deposit account opened'
    dep_case('opened', ch, ['post_office', ch], frm, subj, body, recv(start), b, currency='INR', principal_minor=p_,
             rate_bps=r_, start_on=iso(start), matures_on=iso(end), last4=no[-4:])


def fd_open_lang():
    b = bank_of(['psu', 'coop'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    start = date_in()
    end = add_months(start, pick([12, 24, 36]))
    mat = maturity_calc(p_, r_, start, end)
    no = acct()
    ds = pick(DS_IN)
    lk = pick(['hindi_fd', 'tamil_fd', 'bengali_fd'])
    body = (f'{TAG_LINES[lk]}\nDear Customer, the following term deposit has been opened in your name.\n\n'
            f'जमा खाता / Deposit A/c : {no}\nराशि / Amount : {money(p_, "INR", "ind2", "₹")}\nब्याज दर / ROI : {pct(r_, "2")}\n'
            f'आरंभ तिथि / Start date : {fdate(start, ds)}\nपरिपक्वता तिथि / Maturity date : {fdate(end, ds)}\n'
            f'परिपक्वता राशि / Maturity value : {money(mat, "INR", "ind2", "₹")}\n\n{BANKS[b][0]}')
    dep_case('opened', 'email_plain', ['bilingual', lk.split('_')[0]], bmail(b), 'Term Deposit opened / सावधि जमा खोली गई', body,
             recv(start), b, currency='INR', principal_minor=p_, rate_bps=r_, start_on=iso(start), matures_on=iso(end),
             maturity_amount_minor=mat, last4=no[-4:])


def fd_open_fcnr():
    b = bank_of(['pvt', 'psu'])
    cur = pick(['USD', 'USD', 'INR'])
    p_ = pick([10000, 25000, 50000]) * 100 if cur == 'USD' else fd_principal('INR')
    r_ = rate_for(b, cur)
    start = date_in()
    end = add_months(start, pick([12, 24, 36]))
    mat = maturity_calc(p_, r_, start, end)
    no = acct()
    ds = pick(DS_IN)
    prod = 'FCNR(B) deposit' if cur == 'USD' else 'NRE Fixed Deposit'
    body = (f'Dear {name_in()},\n\nYour {prod} has been booked from your NRI account.\n\nDeposit no.        {no}\n'
            f'Amount             {cur} {famt(p_, "west2" if cur == "USD" else "ind2")}\nInterest rate      {pct(r_, "pa")}\n'
            f'Value date         {fdate(start, ds)}\nMaturity date      {fdate(end, ds)}\nMaturity amount    {cur} {famt(mat, "west2" if cur == "USD" else "ind2")}\n\n'
            'Interest on NRE/FCNR deposits is exempt from income tax in India. For any query write to nri.care@example.invalid\n\n'
            f'{BANKS[b][0]} - NRI Services')
    dep_case('opened', 'email_plain', ['nri', cur.lower()], bmail(b, 'nri.alerts'), f'{prod} booked successfully', body,
             recv(start, '+04:00'), b, currency=cur, principal_minor=p_, rate_bps=r_, start_on=iso(start),
             matures_on=iso(end), maturity_amount_minor=mat, last4=no[-4:])


def fd_open_digest():
    b = bank_of(['pvt', 'bank'])
    cur = 'INR' if BANKS[b][4] == 'IN' else 'AED'
    p_ = fd_principal(cur)
    r_ = rate_for(b)
    start = date_in()
    end = add_months(start, pick([6, 12, 24]))
    no = acct()
    item = (f'{bshort(b)} · FD {mask(no, "•")} of {money(p_, cur, "west2")} opened at {pct(r_, "2")}, '
            f'matures {fdate(end, pick(bds(b)))}')
    noise = ['YouTube · New video from a channel you follow', 'Calendar · Team standup in 15 minutes', 'Swiggy Instamart · Your order arrives in 9 mins',
             'Truecaller · Spam call blocked', 'Gmail · 6 new emails']
    R.shuffle(noise)
    lines = noise[:3] + [item]
    R.shuffle(lines)
    body = 'Notification summary\n' + '\n'.join('— ' + x for x in lines)
    dep_case('opened', 'app_digest', ['digest'], 'Notification summary <digest@device.local>', 'Notification summary', body,
             recv(start, btz(b), 20), b, currency=cur, principal_minor=p_, rate_bps=r_, matures_on=iso(end), last4=no[-4:])


OPEN_T = [fd_open_html, fd_open_sms, fd_open_uae, fd_open_fintech, fd_open_nbfc_pdf, fd_open_post, fd_open_lang,
          fd_open_fcnr, fd_open_digest]


# ============================================================ FD renewed
def fd_ren_html():
    b = bank_of(['psu', 'pvt', 'sfb', 'coop'])
    old_p = fd_principal('INR')
    old_r = rate_for(b)
    ren = date_in()
    old_start = add_months(ren, -12)
    new_p = maturity_calc(old_p, old_r, old_start, ren)
    r_ = rate_for(b)
    months = pick([12, 24, 18, 36])
    end = add_months(ren, months)
    mat = maturity_calc(new_p, r_, ren, end)
    no = acct()
    ds = pick(DS_IN)
    rows = [('Deposit number', no), ('Renewed on', fdate(ren, ds)), ('Renewed amount', money(new_p, 'INR', 'ind2', '₹ ')),
            ('New rate of interest', pct(r_, 'pa')), ('New maturity date', fdate(end, ds)), ('Maturity value', money(mat, 'INR', 'ind2', '₹ '))]
    inner = (p('Dear Customer,') + p('Your fixed deposit matured and has been automatically renewed as per your standing instructions. '
                                     f'Previous deposit: {money(old_p, "INR", "ind2", "₹ ")} at {pct(old_r, "2")}.') +
             html_rows(rows) + p('To change your renewal instructions, visit net banking > Deposits > Modify.'))
    dep_case('renewed', 'email_html', ['table', 'auto_renewal'], bmail(b), 'Your Fixed Deposit has been renewed',
             wrap_html(inner, BANKS[b][0], '#1d4ed8'), recv(ren), b, currency='INR', principal_minor=new_p, rate_bps=r_,
             start_on=iso(ren), matures_on=iso(end), maturity_amount_minor=mat, last4=no[-4:])


def fd_ren_sms():
    b = bank_of(['psu', 'pvt', 'sfb'])
    new_p = fd_principal('INR') + R.randint(100, 9000) * 100 + R.randint(0, 99)
    r_ = rate_for(b)
    ren = date_in()
    end = add_months(ren, pick([12, 6, 24, 36]))
    no = acct()
    ds = pick(['d_mon_y', 'dmy_dash', 'dmonyyyy', 'dmy_slash'])
    v = R.randint(0, 1)
    if v == 0:
        body = f'FD XX{no[-4:]} renewed for {money(new_p, "INR", "plain2", "Rs ")} @{pct(r_, "2")} till {fdate(end, ds)}. -{bshort(b)}'
        ex = {}
    else:
        body = (f'Dear Customer, your Term Deposit {mask(no)} has been auto renewed on {fdate(ren, ds)} for '
                f'{money(new_p, "INR", "ind2", "INR ")} at {pct(r_, "g")} p.a., maturing on {fdate(end, ds)}. {bshort(b)}')
        ex = dict(start_on=iso(ren))
    dep_case('renewed', 'sms', ['sms', f'v{v}'], bsms(b), '', body, recv(ren), b, currency='INR', principal_minor=new_p,
             rate_bps=r_, matures_on=iso(end), last4=no[-4:], **ex)


def fd_ren_uae():
    b = bank_of(['bank'], 'AE')
    old_p = fd_principal('AED')
    ren = date_in()
    months = pick([1, 3, 6, 12])
    old_r = rate_for(b)
    new_p = maturity_calc(old_p, old_r, add_months(ren, -months), ren, 'simple')
    r_ = rate_for(b)
    end = add_months(ren, months)
    mat = maturity_calc(new_p, r_, ren, end, 'simple')
    no = acct(13)
    ds = pick(DS_AE)
    body = (f'Dear Customer,\n\nYour fixed deposit {no} has matured and has been rolled over (principal and interest) for a further '
            f'{months} month{"s" if months > 1 else ""}.\n\nRollover date: {fdate(ren, ds)}\nNew principal: {money(new_p, "AED", "west2", "AED ")}\n'
            f'Interest rate: {pct(r_, "pa")}\nNew maturity date: {fdate(end, ds)}\nAmount at maturity: {money(mat, "AED", "west2", "AED ")}\n\n'
            f'{BANKS[b][0]}')
    dep_case('renewed', 'email_plain', ['uae', 'rollover'], bmail(b), 'Fixed deposit rollover confirmation', body,
             recv(ren, '+04:00'), b, currency='AED', principal_minor=new_p, rate_bps=r_, start_on=iso(ren), matures_on=iso(end),
             maturity_amount_minor=mat, last4=no[-4:])


def fd_ren_islamic():
    b = bank_of(['islamic'], 'AE')
    new_p = fd_principal('AED') + R.randint(10, 900) * 100 + R.randint(0, 99)
    r_ = rate_for(b)
    ren = date_in()
    end = add_months(ren, pick([3, 6, 12]))
    no = acct(12)
    ds = pick(DS_AE)
    tags = ['uae', 'islamic']
    ar = ''
    if R.random() < 0.6:
        ar = TAG_LINES['arabic_fd'] + '\n'
        tags.append('arabic')
    body = (f'{ar}Dear Customer,\n\nYour {pick(["Mudaraba", "Wakala"])} investment deposit {no} has been renewed.\n\n'
            f'Renewal date | {fdate(ren, ds)}\nInvestment amount | {money(new_p, "AED", "west2", "AED ")}\n'
            f'Anticipated profit rate | {pct(r_, "2")} p.a.\nMaturity | {fdate(end, ds)}\n\nProfit is distributed as per the actual results of the investment pool.\n\n{BANKS[b][0]}')
    dep_case('renewed', 'email_plain', tags, bmail(b), 'Investment deposit renewed', body, recv(ren, '+04:00'), b,
             currency='AED', principal_minor=new_p, rate_bps=r_, start_on=iso(ren), matures_on=iso(end), last4=no[-4:])


def fd_ren_forward():
    b = bank_of(['psu', 'pvt', 'nbfc'])
    new_p = fd_principal('INR')
    r_ = rate_for(b)
    ren = date_in()
    end = add_months(ren, pick([12, 24, 36]))
    mat = maturity_calc(new_p, r_, ren, end)
    no = acct()
    ds = pick(DS_IN)
    first = pick(FIRST_IN)
    orig = (f'Dear Customer,\n\nWe are pleased to inform you that your deposit no. {no} has been renewed with effect from {fdate(ren, ds)}.\n\n'
            f'Principal amount  : {money(new_p, "INR", "ind2", "Rs. ")}\nRate of interest  : {pct(r_, "2")}\n'
            f'Maturity date     : {fdate(end, ds)}\nMaturity amount   : {money(mat, "INR", "ind2", "Rs. ")}\n\nRegards,\n{BANKS[b][0]}')
    body = forward_wrap(first, '', bmail(b), fdate(ren, 'mon_d_y'), 'Deposit renewal advice', f'{first.lower()}@yahoo.co.in', orig,
                        pick(['Dad, this is the FD that renewed. Keep the advice.', 'For tax file', 'fyi']))
    dep_case('renewed', 'email_plain', ['forward'], f'{first} <{first.lower()}{digits(2)}@gmail.com>', 'Fwd: Deposit renewal advice', body,
             recv(ren + dt.timedelta(days=2)), b, currency='INR', principal_minor=new_p, rate_bps=r_, start_on=iso(ren),
             matures_on=iso(end), maturity_amount_minor=mat, last4=no[-4:])


def fd_ren_pdf():
    b = bank_of(['psu', 'coop', 'nbfc', 'sfb'])
    new_p = fd_principal('INR')
    r_ = rate_for(b)
    ren = date_in()
    months = pick([12, 24, 36, 60])
    end = add_months(ren, months)
    mat = maturity_calc(new_p, r_, ren, end)
    no = digits(12)
    ds = pick(DS_IN)
    lines = [f'  {BANKS[b][0]}', '                       TERM DEPOSIT RENEWAL ADVICE', '',
             '   Deposit No        Renewal Date      Amount (Rs.)       ROI     Period    Maturity Date     Maturity Value (Rs.)',
             f'   {no}   {fdate(ren, ds):<16}  {famt(new_p, "ind2"):>14}   {r_ / 100:.2f}   {months:>3} M    {fdate(end, ds):<16}  {famt(mat, "ind2"):>16}',
             '', '   Interest compounded quarterly. Subject to TDS as applicable.', '', '                                         Page 1 of 1']
    body = 'Dear Customer,\n\nPlease find the renewal advice attached.\n\n[Attachment text: RenewalAdvice.pdf]\n' + '\n'.join(lines)
    dep_case('renewed', 'pdf_text', ['pdf', 'columns'], bmail(b), 'Term Deposit Renewal Advice', body, recv(ren), b,
             currency='INR', principal_minor=new_p, rate_bps=r_, start_on=iso(ren), matures_on=iso(end),
             maturity_amount_minor=mat, last4=no[-4:])


REN_FD_T = [fd_ren_html, fd_ren_sms, fd_ren_uae, fd_ren_islamic, fd_ren_forward, fd_ren_pdf]


# ============================================================ FD matured
def fd_mat_sms():
    b = bank_of(['psu', 'pvt', 'sfb', 'coop'])
    mat = fd_principal('INR') + R.randint(1000, 40000) * 100 + R.randint(0, 99)
    d0 = date_in()
    no = acct()
    sb = digits(4)
    ds = pick(['dmy_slash', 'd_mon_y', 'dmonyyyy', 'dmy_dash'])
    v = R.randint(0, 1)
    if v == 0:
        body = f'FD A/c XX{no[-4:]} matured on {fdate(d0, ds)}. Maturity proceeds {money(mat, "INR", "plain2", "Rs.")} credited to SB A/c XX{sb}. -{bshort(b)}'
        ex = dict(matures_on=iso(d0))
    else:
        body = f'{bshort(b)}: {money(mat, "INR", "ind2", "INR ")} credited to a/c XX{sb} towards maturity of deposit {mask(no, "*")}.'
        ex = {}
    dep_case('matured', 'sms', ['sms', f'v{v}'], bsms(b), '', body, recv(d0), b, currency='INR', maturity_amount_minor=mat,
             last4=no[-4:], **ex)


def fd_mat_html():
    b = bank_of(['psu', 'pvt', 'sfb'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    d0 = date_in()
    start = add_months(d0, -pick([12, 24, 36]))
    mat = maturity_calc(p_, r_, start, d0)
    no = acct()
    ds = pick(DS_IN)
    rows = [('Deposit number', no), ('Principal', money(p_, 'INR', 'ind2', 'Rs. ')), ('Interest rate', pct(r_, '2')),
            ('Opened on', fdate(start, ds)), ('Matured on', fdate(d0, ds)), ('Interest earned', money(mat - p_, 'INR', 'ind2', 'Rs. ')),
            ('Maturity amount credited', money(mat, 'INR', 'ind2', 'Rs. ')), ('Credited to account', 'XXXXXX' + digits(4))]
    inner = p('Dear Customer,') + p('Your fixed deposit has matured and the proceeds have been credited to your linked savings account.') + html_rows(rows) + \
        p('Looking to reinvest? Book a new FD in one click on the mobile app.')
    dep_case('matured', 'email_html', ['table', 'payout'], bmail(b), 'Fixed Deposit matured - proceeds credited',
             wrap_html(inner, BANKS[b][0], '#065f46'), recv(d0), b, currency='INR', principal_minor=p_, rate_bps=r_,
             start_on=iso(start), matures_on=iso(d0), maturity_amount_minor=mat, last4=no[-4:])


def fd_mat_uae():
    b = bank_of(['bank', 'islamic'], 'AE')
    isl = BANKS[b][5] == 'islamic'
    p_ = fd_principal('AED')
    r_ = rate_for(b)
    d0 = date_in()
    start = add_months(d0, -pick([3, 6, 12]))
    mat = maturity_calc(p_, r_, start, d0, 'simple')
    no = acct(14)
    ds = pick(DS_AE)
    tags = ['uae', 'islamic' if isl else 'conventional']
    ar = ''
    if R.random() < 0.5:
        ar = TAG_LINES['arabic_fd'] + '\n\n'
        tags.append('arabic')
    word = 'profit' if isl else 'interest'
    body = (f'{ar}Dear Customer,\n\nYour {"investment deposit" if isl else "fixed deposit"} {no} matured on {fdate(d0, ds)}.\n'
            f'Principal: {money(p_, "AED", "west2", "AED ")}\n{word.title()}: {money(mat - p_, "AED", "west2", "AED ")}\n'
            f'Total credited to your current account: {money(mat, "AED", "west2", "AED ")}\n\nThank you,\n{BANKS[b][0]}')
    dep_case('matured', 'email_plain', tags, bmail(b), 'Deposit maturity', body, recv(d0, '+04:00'), b, currency='AED',
             principal_minor=p_, matures_on=iso(d0), maturity_amount_minor=mat, last4=no[-4:])


def fd_mat_nbfc():
    b = bank_of(['nbfc'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    d0 = date_in()
    start = add_months(d0, -pick([24, 36, 60]))
    mat = maturity_calc(p_, r_, start, d0)
    no = digits(9)
    ds = pick(DS_IN)
    body = (f'Dear Depositor,\n\nYour Fixed Deposit (FDR No. {no}) of {money(p_, "INR", "ind2", "Rs. ")} placed on {fdate(start, ds)} '
            f'at {pct(r_, "2")} has matured on {fdate(d0, ds)}. The maturity amount of {money(mat, "INR", "ind2", "Rs. ")} has been '
            'transferred by NEFT to your registered bank account.\n\nWe would be happy to have you invest with us again. '
            f'Current rates for new deposits go up to {pct(rate_for(b) + 25, "2")} for senior citizens.\n\n{BANKS[b][0]}\nCompany Deposits Department')
    dep_case('matured', 'email_plain', ['nbfc', 'corporate_fd', 'promo_rate_noise'], bmail(b, 'deposits'), f'Maturity of FDR No. {no}', body,
             recv(d0), b, currency='INR', principal_minor=p_, rate_bps=r_, start_on=iso(start), matures_on=iso(d0),
             maturity_amount_minor=mat, last4=no[-4:])


def fd_mat_whatsapp():
    b = pick(['shivalik', 'suryoday', 'unity', 'utkarsh', 'equitas', 'au'])
    app = pick(['Stable Money', 'Upswing', 'Groww', 'Jupiter'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    d0 = date_in()
    start = add_months(d0, -pick([12, 18]))
    mat = maturity_calc(p_, r_, start, d0)
    ds = pick(['d_mon_y_sp', 'd_month_y'])
    no = acct()
    body = (f'Hi {pick(FIRST_IN)} 👋\n\nYour FD with *{BANKS[b][0]}* has matured today ({fdate(d0, ds)}) 🎉\n\n'
            f'Invested: {money(p_, "INR", "ind0" if p_ % 100 == 0 else "ind2", "₹")}\nYou got: *{money(mat, "INR", "ind2", "₹")}*\n'
            f'FD no: ••••{no[-4:]}\n\nThe money will reach your bank account within 24 hours.\n— {app}')
    dep_case('matured', 'whatsapp', ['whatsapp', 'fintech'], f'{app} (WhatsApp) <+91 {digits(5)} {digits(5)}>', '', body,
             recv(d0), b, currency='INR', principal_minor=p_, matures_on=iso(d0), maturity_amount_minor=mat, last4=no[-4:])


def fd_mat_post():
    b = 'post'
    p_ = pick([20000, 50000, 100000]) * 100
    r_ = 690
    d0 = date_in()
    start = add_months(d0, -12)
    mat = maturity_calc(p_, r_, start, d0)
    no = digits(10)
    ds = pick(['dmy_slash', 'd_mon_y'])
    body = (f'Your Post Office TD A/c XXXXXX{no[-4:]} has matured on {fdate(d0, ds)}. Maturity value {money(mat, "INR", "plain2", "Rs.")} '
            'credited to your POSB account. Department of Posts')
    dep_case('matured', 'sms', ['sms', 'post_office'], 'AD-INDPST-S', '', body, recv(d0), b, currency='INR',
             matures_on=iso(d0), maturity_amount_minor=mat, last4=no[-4:])


MAT_T = [fd_mat_sms, fd_mat_html, fd_mat_uae, fd_mat_nbfc, fd_mat_whatsapp, fd_mat_post]


# ============================================================ FD closed early
def fd_close_mail():
    b = bank_of(['psu', 'pvt', 'sfb', 'coop'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    start = date_in(D(2026, 3, 1), D(2026, 11, 30))
    d0 = date_in(D(2027, 1, 5), D(2027, 5, 30))
    eff = r_ - 100
    gross = maturity_calc(p_, eff, start, d0)
    net = gross
    no = acct()
    ds = pick(DS_IN)
    body = (f'Dear Customer,\n\nAs requested, your fixed deposit no. {no} has been closed prematurely on {fdate(d0, ds)}.\n\n'
            f'Principal amount      : {money(p_, "INR", "ind2", "Rs. ")}\nContracted rate       : {pct(r_, "2")}\n'
            f'Applicable rate       : {pct(eff, "2")} (after 1.00% penalty for premature withdrawal)\n'
            f'Interest paid         : {money(gross - p_, "INR", "ind2", "Rs. ")}\nNet amount credited   : {money(net, "INR", "ind2", "Rs. ")}\n\n'
            f'The amount has been credited to your savings account.\n\nRegards,\n{BANKS[b][0]}')
    dep_case('closed', 'email_plain', ['premature', 'penalty', 'two_rates'], bmail(b), 'Premature closure of Fixed Deposit', body,
             recv(d0), b, currency='INR', principal_minor=p_, maturity_amount_minor=net, last4=no[-4:])


def fd_close_sms():
    b = bank_of(['psu', 'pvt', 'sfb'])
    amt = fd_principal('INR') + R.randint(100, 9000) * 100 + R.randint(0, 99)
    d0 = date_in()
    no = acct()
    ds = pick(['dmy_dash', 'd_mon_y', 'dmonyyyy'])
    body = (f'Your FD a/c no XX{no[-4:]} is closed on {fdate(d0, ds)} before maturity. {money(amt, "INR", "plain2", "Rs.")} credited to linked a/c. '
            f'Not you? Call 1800XXXXXX -{bshort(b)}')
    dep_case('closed', 'sms', ['sms', 'premature'], bsms(b), '', body, recv(d0), b, currency='INR', maturity_amount_minor=amt,
             last4=no[-4:])


def fd_close_uae():
    b = bank_of(['bank', 'islamic'], 'AE')
    p_ = fd_principal('AED')
    d0 = date_in()
    paid = p_ + R.randint(0, 900) * 100
    no = acct(13)
    ds = pick(DS_AE)
    body = (f'Dear Customer,\n\nWe confirm that your {"term deposit" if BANKS[b][5] == "bank" else "Wakala deposit"} {no} has been broken before maturity '
            f'on {fdate(d0, ds)} at your request.\n\nDeposit amount: {money(p_, "AED", "west2", "AED ")}\n'
            f'Amount paid to your account: {money(paid, "AED", "west2", "AED ")}\n\nEarly withdrawal means the deposit earns a reduced rate as per the bank\'s schedule of charges.\n\n{BANKS[b][0]}')
    dep_case('closed', 'email_plain', ['uae', 'early_withdrawal'], bmail(b), 'Early withdrawal of deposit', body, recv(d0, '+04:00'), b,
             currency='AED', principal_minor=p_, maturity_amount_minor=paid, last4=no[-4:])


def fd_close_fintech():
    b = pick(['shivalik', 'suryoday', 'unity', 'utkarsh', 'bajajfin', 'shriram'])
    app = pick(['Stable Money', 'Upswing', 'Groww', 'Paytm Money'])
    p_ = fd_principal('INR')
    paid = p_ + R.randint(50, 5000) * 100 + R.randint(0, 99)
    d0 = date_in()
    no = acct()
    if R.random() < 0.5:
        body = (f'Your FD withdrawal request is complete ✅\n\nBank: *{BANKS[b][0]}*\nFD no: XXXX{no[-4:]}\nPrincipal: {money(p_, "INR", "ind2", "₹")}\n'
                f'Amount credited: *{money(paid, "INR", "ind2", "₹")}*\n\nAs this FD was withdrawn before maturity, a penalty was applied as per bank rules.\n— {app}')
        ch, frm = 'whatsapp', f'{app} (WhatsApp) <+91 {digits(5)} {digits(5)}>'
    else:
        body = (f'{app} · FD with {BANKS[b][0]} (••{no[-4:]}) closed early. {money(paid, "INR", "ind2", "₹")} is on its way to your bank account.\n'
                '\nOther notifications:\nPhonePe · Cashback of ₹15 received\nAirtel · Data balance 80% used')
        ch, frm = 'app_digest', 'Notification summary <digest@device.local>'
        p_ = None
    dep_case('closed', ch, ['fintech', ch], frm, '' if ch == 'whatsapp' else 'Notification summary', body, recv(d0), b, currency='INR', principal_minor=p_,
             maturity_amount_minor=paid, last4=no[-4:])


def fd_close_reply():
    b = bank_of(['psu', 'pvt', 'coop'])
    p_ = fd_principal('INR')
    paid = p_ + R.randint(100, 8000) * 100 + R.randint(0, 99)
    d0 = date_in()
    no = acct()
    ds = pick(DS_IN)
    nm = name_in()
    q = f'Dear Sir/Madam,\nPlease close my FD no {no} prematurely and credit the amount to my savings account. I need the funds urgently.\n\nRegards,\n{nm}'
    body = (f'Dear {nm},\n\nWith reference to your mail, your fixed deposit no. {no} for {money(p_, "INR", "ind2", "Rs. ")} has been closed '
            f'on {fdate(d0, ds)} and an amount of {money(paid, "INR", "ind2", "Rs. ")} has been credited to your savings account.\n\n'
            f'Branch Manager\n{BANKS[b][0]}, {pick(["Koramangala", "Andheri East", "Salt Lake Sector V", "Anna Nagar"])} Branch\n\n'
            f'On {fdate(d0 - dt.timedelta(days=1), "d_month_y")} {nm} wrote:\n' + quote_lines(q))
    dep_case('closed', 'email_plain', ['reply', 'quoted', 'branch'], bmail(b, 'branch' + digits(4)), f'RE: Premature closure of FD {no}',
             body, recv(d0), b, currency='INR', principal_minor=p_, maturity_amount_minor=paid, last4=no[-4:])


CLOSE_T = [fd_close_mail, fd_close_sms, fd_close_uae, fd_close_fintech, fd_close_reply]


# ============================================================ FD notices
def fd_notice_auto():
    b = bank_of(['psu', 'pvt', 'sfb', 'coop'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    md = date_in()
    start = add_months(md, -pick([12, 24]))
    mat = maturity_calc(p_, r_, start, md)
    no = acct()
    ds = pick(DS_IN)
    body = (f'Dear Customer,\n\nYour fixed deposit no. {no} of {money(p_, "INR", "ind2", "Rs. ")} is due for maturity on {fdate(md, ds)}.\n'
            f'Maturity amount: {money(mat, "INR", "ind2", "Rs. ")}\n\nAs per your instructions, the deposit will be automatically renewed for the same period at the rate '
            'applicable on the date of renewal. To change the instruction, visit net banking at least 2 days before maturity.\n\n'
            f'{BANKS[b][0]}')
    dep_case('renewed', 'email_plain', ['notice', 'auto_renew'], bmail(b), 'Your FD is maturing soon', body,
             recv(md - dt.timedelta(days=R.randint(5, 15))), b, kind_alt='matured', currency='INR', principal_minor=p_,
             matures_on=iso(md), maturity_amount_minor=mat, last4=no[-4:])


def fd_notice_payout_sms():
    b = bank_of(['psu', 'pvt', 'sfb'])
    p_ = fd_principal('INR')
    md = date_in()
    no = acct()
    ds = pick(['d_mon_y', 'dmy_slash', 'dmonyyyy'])
    body = (f'FD XX{no[-4:]} for {money(p_, "INR", "plain2", "Rs.")} matures on {fdate(md, ds)}. Proceeds will be credited to your SB a/c. '
            f'To renew, use the app. -{bshort(b)}')
    dep_case('matured', 'sms', ['notice', 'sms', 'payout'], bsms(b), '', body, recv(md - dt.timedelta(days=R.randint(3, 10))), b,
             kind_alt='renewed', currency='INR', principal_minor=p_, matures_on=iso(md), last4=no[-4:])


def fd_notice_uae():
    b = bank_of(['bank', 'islamic'], 'AE')
    p_ = fd_principal('AED')
    md = date_in()
    no = acct(12)
    ds = pick(DS_AE)
    auto = R.random() < 0.5
    body = (f'Dear Customer,\n\nThis is to remind you that your deposit {no} of {money(p_, "AED", "west2", "AED ")} will mature on '
            f'{fdate(md, ds)}.\n\n' + ('It will be rolled over automatically for the same tenor at the prevailing rate.' if auto else
                                       'On maturity, the principal and profit/interest will be credited to your account. Contact your Relationship Manager if you wish to reinvest.') +
            f'\n\n{BANKS[b][0]}')
    dep_case('renewed' if auto else 'matured', 'email_plain', ['notice', 'uae', 'auto' if auto else 'payout'], bmail(b),
             'Upcoming deposit maturity', body, recv(md - dt.timedelta(days=7), '+04:00'), b,
             kind_alt='matured' if auto else 'renewed', currency='AED', principal_minor=p_, matures_on=iso(md), last4=no[-4:])


def fd_notice_nbfc():
    b = bank_of(['nbfc'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    md = date_in()
    start = add_months(md, -36)
    mat = maturity_calc(p_, r_, start, md)
    no = digits(9)
    ds = pick(DS_IN)
    rows = [('FDR No.', no), ('Deposit amount', money(p_, 'INR', 'ind2', '₹')), ('Maturity date', fdate(md, ds)),
            ('Maturity amount', money(mat, 'INR', 'ind2', '₹'))]
    inner = (p('Dear Investor,') + p('Your fixed deposit is maturing soon. Renew now and get an additional 0.25% on renewal (offer valid till maturity date).') +
             html_rows(rows) + p('If no renewal instruction is received, the maturity amount will be paid to your registered bank account.'))
    dep_case('matured', 'email_html', ['notice', 'nbfc', 'promo_noise', 'table'], bmail(b, 'deposits'), 'Your FD matures soon - renew & earn more',
             wrap_html(inner, BANKS[b][0], '#b91c1c'), recv(md - dt.timedelta(days=20)), b, kind_alt='renewed', currency='INR',
             principal_minor=p_, matures_on=iso(md), maturity_amount_minor=mat, last4=no[-4:])


def fd_notice_pdf():
    b = bank_of(['psu', 'coop'])
    p_ = fd_principal('INR')
    r_ = rate_for(b)
    md = date_in()
    start = add_months(md, -12)
    mat = maturity_calc(p_, r_, start, md)
    no = acct(12)
    ds = pick(DS_IN)
    lines = [f'   {BANKS[b][0]}', '                      INTIMATION OF MATURITY OF TERM DEPOSIT', '',
             ('Deposit A/c No.', no), ('Date of deposit', fdate(start, ds)), ('Amount of deposit', 'Rs. ' + famt(p_, 'ind2')),
             ('Rate of interest', f'{r_ / 100:.2f} %'), ('Due date', fdate(md, ds)), ('Maturity value', 'Rs. ' + famt(mat, 'ind2')), '',
             '   Kindly submit your renewal / payment instructions at the branch before the due date. In the absence of instructions the',
             '   deposit will be renewed for the same period at the prevailing rate.', '', '                               Page 1 of 1']
    body = 'Dear Customer,\n\nPlease see the attached intimation.\n\n[Attachment text: MaturityIntimation.pdf]\n' + pdf_layout(lines)
    dep_case('renewed', 'pdf_text', ['notice', 'pdf'], bmail(b), 'Intimation of maturity of Term Deposit', body,
             recv(md - dt.timedelta(days=15)), b, kind_alt='matured', currency='INR', principal_minor=p_, rate_bps=r_,
             matures_on=iso(md), maturity_amount_minor=mat, last4=no[-4:])


NOTICE_T = [fd_notice_auto, fd_notice_payout_sms, fd_notice_uae, fd_notice_nbfc, fd_notice_pdf]


# ============================================================ CAS
def rand_alnum(n):
    return ''.join(R.choice('ABCDEFGHJKLMNPQRSTUVWXYZ0123456789') for _ in range(n))


def isin_corp():
    return isin_check(f'INE{R.randint(1, 999):03d}{R.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ")}{pick(["07", "08"])}{rand_alnum(2)}')


def isin_eq():
    return isin_check(f'INE{R.randint(1, 999):03d}{R.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ")}01{R.randint(0, 9)}{R.randint(0, 9)}')


def isin_fund():
    return isin_check(f'INF{R.randint(100, 999)}{R.choice("ABCDEFGHJKLMNPRSTUVW")}01{rand_alnum(2)}')


def isin_gsec(yy):
    return isin_check(f'IN0020{yy:02d}{R.randint(0, 999):03d}')


def isin_sdl():
    return isin_check(f'IN{pick(["22", "31", "15", "10", "29", "33"])}20{R.randint(18, 26):02d}{R.randint(0, 999):03d}')


def isin_tbill():
    return isin_check(f'IN002026X{R.randint(10, 99)}')


CORP_ISSUERS = ['MUTHOOT FINANCE LIMITED', 'IIFL FINANCE LIMITED', 'TATA CAPITAL LIMITED', 'L&T FINANCE LIMITED',
                'SHRIRAM FINANCE LIMITED', 'KOSAMATTAM FINANCE LIMITED', 'EDELWEISS FINANCIAL SERVICES LTD', 'INDEL MONEY LIMITED']
PSU_TF = ['NHAI', 'REC LIMITED', 'POWER FIN CORP LTD', 'NTPC LIMITED', 'IRFC LTD', 'HUDCO LTD', 'NHPC LIMITED']
BANK_AT1 = ['STATE BANK OF INDIA', 'BANK OF BARODA', 'CANARA BANK', 'UNION BANK OF INDIA']
STATES = ['MAHARASHTRA', 'TAMIL NADU', 'KARNATAKA', 'GUJARAT', 'WEST BENGAL', 'RAJASTHAN', 'KERALA', 'UTTAR PRADESH']
EQUITIES = ['RELIANCE INDUSTRIES LTD', 'INFOSYS LIMITED', 'HDFC BANK LIMITED', 'ITC LIMITED', 'LARSEN AND TOUBRO LTD',
            'TATA MOTORS LIMITED', 'ASIAN PAINTS LIMITED', 'BHARTI AIRTEL LIMITED', 'SUN PHARMACEUTICAL INDUSTRIES LTD',
            'COAL INDIA LTD', 'TITAN COMPANY LIMITED', 'MARUTI SUZUKI INDIA LTD', 'EMBASSY OFFICE PARKS REIT', 'INDIA GRID TRUST (INVIT)',
            'NIPPON INDIA ETF NIFTY BEES', 'SBI ETF GOLD']
FUNDS = ['PARAG PARIKH FLEXI CAP FUND - DIRECT PLAN - GROWTH', 'MIRAE ASSET LARGE CAP FUND - REGULAR - GROWTH',
         'HDFC SHORT TERM DEBT FUND - DIRECT GROWTH', 'AXIS ELSS TAX SAVER FUND - DIRECT - IDCW',
         'ICICI PRUDENTIAL CORPORATE BOND FUND - GROWTH', 'SBI GILT FUND - DIRECT - GROWTH']


def cas_debt():
    t = pick(['ncd', 'ncd', 'tf', 'at1', 'gsec', 'gsec', 'sdl', 'tbill', 'sgb', 'sgb', 'frb', 'corp'])
    h = {}
    if t == 'ncd':
        c = pick([875, 900, 925, 950, 1000, 1025, 1050])
        yr = R.randint(2027, 2032)
        md = D(yr, R.randint(1, 12), R.randint(1, 28))
        iss = pick(CORP_ISSUERS)
        name = f'{c / 100:.2f}% {iss} SEC NCD SR {pick(["II", "IV", "VII", "XI", "XXIX"])}'
        h = dict(security='corporateBond', name=name, coupon_bps=c, md=md, face=1000 * 100, price=R.randint(985, 1040) * 100 + R.randint(0, 99),
                 units=R.randint(5, 200), isin=isin_corp(), year_in_name=False)
    elif t == 'corp':
        c = pick([735, 750, 775, 790])
        yr = R.randint(2028, 2035)
        md = D(yr, R.randint(1, 12), R.randint(1, 28))
        name = f'{c / 100:.2f}% {pick(["HDFC BANK", "BAJAJ FINANCE", "LIC HOUSING FINANCE", "SIDBI"])} BONDS {yr}'
        h = dict(security='corporateBond', name=name, coupon_bps=c, md=md, face=100000 * 100, price=R.randint(99000, 102500) * 100,
                 units=R.randint(1, 5), isin=isin_corp(), year_in_name=True)
    elif t == 'tf':
        c = pick([735, 749, 819, 820, 830, 848, 866])
        yr = R.randint(2027, 2036)
        md = D(yr, R.randint(1, 12), R.randint(1, 28))
        name = f'{c / 100:.2f}% {pick(PSU_TF)} TAX FREE BONDS {yr}'
        h = dict(security='corporateBond', name=name, coupon_bps=c, md=md, face=1000 * 100, price=R.randint(1010, 1180) * 100 + R.randint(0, 99),
                 units=R.randint(10, 500), isin=isin_corp(), year_in_name=True)
    elif t == 'at1':
        c = pick([750, 799, 825, 850, 875])
        name = f'{c / 100:.2f}% {pick(BANK_AT1)} BASEL III AT1 PERPETUAL BONDS SR {pick(["I", "II", "III"])}'
        h = dict(security='corporateBond', name=name, coupon_bps=c, md=None, face=1000000 * 100, price=R.randint(990000, 1030000) * 100,
                 units=R.randint(1, 3), isin=isin_corp(), perpetual=True, year_in_name=False)
    elif t == 'gsec':
        c = pick([618, 654, 710, 718, 726, 730, 734, 754])
        yr = R.randint(2028, 2053)
        md = D(yr, R.randint(1, 12), R.randint(1, 28))
        name = pick([f'{c / 100:.2f}% GOI {yr}', f'GOI {c / 100:.2f}% {yr} G-SEC', f'{c / 100:.2f}% GS {yr}'])
        h = dict(security='government', name=name, coupon_bps=c, md=md, face=100 * 100, price=R.randint(96, 106) * 100 + R.randint(0, 99),
                 units=R.randint(10, 2000), isin=isin_gsec(R.randint(18, 26)), year_in_name=True)
    elif t == 'frb':
        yr = R.randint(2028, 2034)
        md = D(yr, R.randint(1, 12), R.randint(1, 28))
        name = f'GOI FRB {yr}'
        h = dict(security='government', name=name, coupon_bps=None, md=md, face=100 * 100, price=R.randint(99, 103) * 100 + R.randint(0, 99),
                 units=R.randint(100, 1500), isin=isin_gsec(R.randint(18, 24)), year_in_name=True)
    elif t == 'sdl':
        c = pick([712, 726, 738, 745, 762, 770, 788])
        yr = R.randint(2029, 2040)
        md = D(yr, R.randint(1, 12), R.randint(1, 28))
        name = f'{c / 100:.2f}% {pick(STATES)} SDL {yr}'
        h = dict(security='government', name=name, coupon_bps=c, md=md, face=100 * 100, price=R.randint(97, 105) * 100 + R.randint(0, 99),
                 units=R.randint(50, 1000), isin=isin_sdl(), year_in_name=True)
    elif t == 'tbill':
        days = pick([91, 182, 364])
        md = D(2027, R.randint(2, 11), R.randint(1, 28))
        name = f'{days} DAY T-BILL {fdate(md, "d_mon_y_up")}'
        h = dict(security='government', name=name, coupon_bps=None, md=md, face=100 * 100, price=R.randint(95, 99) * 100 + R.randint(0, 99),
                 units=R.randint(100, 5000), isin=isin_tbill(), year_in_name=False, date_in_name=True)
    else:
        yr = R.randint(2027, 2032)
        name = pick([f'SGB 2.50% {yr} SR {pick(["I", "II", "III", "IV", "VI"])}', f'SOVEREIGN GOLD BOND 2.50% {yr} SERIES {pick(["II", "IV", "VIII"])}',
                     f'SGB {(sy := R.randint(2017, 2023))}-{(sy + 1) % 100:02d} SERIES {pick(["III", "IV", "X"])}'])
        coupon = 250 if '2.50%' in name else None
        md = D(yr, R.randint(1, 12), R.randint(1, 28))
        h = dict(security='goldBond', name=name, coupon_bps=coupon, md=md, face=None, price=R.randint(12500, 14800) * 100 + R.randint(0, 99),
                 units=R.randint(1, 60), isin=isin_gsec(R.randint(16, 23)), year_in_name=bool(coupon))
    h['value'] = int(round(h['units'] * h['price']))
    return h


def cas_nondebt():
    if R.random() < 0.7:
        nm = pick(EQUITIES)
        is_fund = 'ETF' in nm
        return dict(kind='fund' if is_fund else 'equity', name=nm, isin=isin_fund() if is_fund else isin_eq(),
                    units=R.randint(1, 400), price=R.randint(50, 4000) * 100 + R.randint(0, 99), face=pick([1, 2, 5, 10]) * 100)
    nm = pick(FUNDS)
    return dict(kind='fund', name=nm, isin=isin_fund(), units=round(R.uniform(10, 3000), 3), price=R.randint(12, 900) * 100 + R.randint(0, 99), face=10 * 100)


def nd_value(x):
    return int(round(x['units'] * x['price']))


def label_of(h, show_face, show_md_full, show_coupon):
    printed = h.get('printed', h['name'])
    lab = {'isin': h['isin'], 'security': h['security'], 'units': h['units'], 'value_minor': h['value'], 'name': h['name']}
    if h.get('coupon_bps') and (show_coupon or f"{h['coupon_bps'] / 100:.2f}%" in printed):
        lab['coupon_bps'] = h['coupon_bps']
    if show_face and h.get('face'):
        lab['face_value_minor'] = h['face']
    if h.get('perpetual'):
        lab['perpetual'] = True
    elif h.get('md') and (show_md_full or h.get('date_in_name')):
        lab['matures_on'] = iso(h['md'])
    elif h.get('md') and h.get('year_in_name') and re.search(r'(^|\D)%d($|\D)' % h['md'].year, printed):
        lab['maturity_year'] = h['md'].year
    return lab


def units_txt(u, style='plain'):
    if isinstance(u, float):
        return f'{u:,.3f}' if style != 'plain' else f'{u:.3f}'
    return f'{u:,}' if style == 'grp' else str(u)


def cas_header(dep, asof, gen, holder, pan_mask):
    if dep == 'nsdl':
        return (f'NSDL Consolidated Account Statement\nNational Securities Depository Limited\n'
                f'Statement for the period from {fdate(D(asof.year, asof.month, 1), "d_mon_y")} to {fdate(asof, "d_mon_y")}\n'
                f'{holder}\nPAN : {pan_mask}\nCAS ID : NSDL{digits(9)}\n')
    return (f'Central Depository Services (India) Limited\nCONSOLIDATED ACCOUNT STATEMENT (CAS)\n'
            f'For the period {fdate(D(asof.year, asof.month, 1), "dmy_dash")} to {fdate(asof, "dmy_dash")}\n'
            f'Name : {holder}   PAN : {pan_mask}\nStatement generated on : {fdate(gen, "dmy_dash")}\n')


CAS_SAMPLES = []


def _pr(x, n):
    if len(x['name']) > n:
        x['printed'] = x['name'][:n]
    return x['name'][:n]


def lay_nsdl_sections(dep, asof, gen, debts, nds, hdr):
    out = [hdr, f'Summary of value of holdings as on {fdate(asof, "d_mon_y")}', '',
           f'NSDL Demat Account   DP Name: {pick(["ZERODHA BROKING LTD", "HDFC SECURITIES LTD", "ICICI SECURITIES LTD"])}   DP ID: IN30{digits(4)}  Client ID: {digits(8)}', '']
    eq = [x for x in nds if x['kind'] == 'equity']
    fu = [x for x in nds if x['kind'] == 'fund']
    cols = f'{"ISIN":<14}{"Security":<62}{"Face Value":>12}{"No. of Securities":>19}{"Market Price":>14}{"Value in Rs.":>16}'
    if eq:
        out += ['Equities (E)', cols]
        for x in eq:
            out.append(f'{x["isin"]:<14}{x["name"]:<62}{famt(x["face"], "ind2"):>12}{units_txt(x["units"]):>19}{famt(x["price"], "ind2"):>14}{famt(nd_value(x), "ind2"):>16}')
        out.append('')
    corp = [h for h in debts if h['security'] == 'corporateBond']
    gov = [h for h in debts if h['security'] != 'corporateBond']
    for title, grp in (('Corporate Bonds (CB)', corp), ('Government Securities (GS)', gov)):
        if grp:
            out += [title, cols]
            for h in grp:
                fv = famt(h['face'], 'ind2') if h['face'] else '-'
                out.append(f'{h["isin"]:<14}{_pr(h, 61):<62}{fv:>12}{units_txt(h["units"]):>19}{famt(h["price"], "ind2"):>14}{famt(h["value"], "ind2"):>16}')
            out.append('')
    if fu:
        out += ['Mutual Fund Units held in demat (MF)', cols]
        for x in fu:
            out.append(f'{x["isin"]:<14}{_pr(x, 61):<62}{famt(x["face"], "ind2"):>12}{units_txt(x["units"]):>19}{famt(x["price"], "ind2"):>14}{famt(nd_value(x), "ind2"):>16}')
    return '\n'.join(out), dict(show_face=True, show_md_full=False, show_coupon=False)


def lay_vertical(dep, asof, gen, debts, nds, hdr):
    rows = debts + nds
    R.shuffle(rows)
    out = [hdr, f'HOLDING STATEMENT AS ON {fdate(asof, "dmy_dash")}', 'ISIN', 'Security Description', 'Current Bal', 'Free Bal',
           'Pledged Bal', 'Market Price', 'Value (`)']
    for x in rows:
        v = x['value'] if 'value' in x else nd_value(x)
        out += [x['isin'], x['name'], units_txt(x['units'], 'grp'), units_txt(x['units'], 'grp'), '0.000' if isinstance(x['units'], float) else '0',
                famt(x['price'], 'west2'), famt(v, 'west2')]
    out += ['Portfolio Value', famt(sum(x['value'] if 'value' in x else nd_value(x) for x in rows), 'west2')]
    return '\n'.join(out), dict(show_face=False, show_md_full=False, show_coupon=False)


def lay_semicolon(dep, asof, gen, debts, nds, hdr):
    rows = debts + nds
    R.shuffle(rows)
    out = [f'# {"NSDL" if dep == "nsdl" else "CDSL"} holdings export', f'# As on date;{fdate(asof, "iso")}', f'# Downloaded;{fdate(gen, "iso")} 10:42',
           'ISIN;Instrument;Type;Coupon %;Maturity;Qty;Rate;Amount']
    for x in rows:
        if 'security' in x:
            typ = {'corporateBond': 'BOND', 'government': 'GSEC', 'goldBond': 'SGB'}[x['security']]
            cp = f'{x["coupon_bps"] / 100:.2f}' if x.get('coupon_bps') else ''
            mt = fdate(x['md'], 'iso') if x.get('md') else ('PERPETUAL' if x.get('perpetual') else '')
            out.append(f'{x["isin"]};{x["name"]};{typ};{cp};{mt};{x["units"]};{x["price"] / 100:.2f};{x["value"] / 100:.2f}')
        else:
            out.append(f'{x["isin"]};{x["name"]};{"EQ" if x["kind"] == "equity" else "MF"};;;{x["units"]};{x["price"] / 100:.2f};{nd_value(x) / 100:.2f}')
    return hdr + '\n' + '\n'.join(out), dict(show_face=False, show_md_full=True, show_coupon=True)


def lay_markdown(dep, asof, gen, debts, nds, hdr):
    rows = nds + debts
    out = [hdr, f'### Holdings as on {fdate(asof, "d_month_y")}', '',
           '| # | ISIN | Name of security | Quantity | Price (₹) | Market value (₹) |', '|--:|:--|:--|--:|--:|--:|']
    for i, x in enumerate(rows, 1):
        v = x['value'] if 'value' in x else nd_value(x)
        out.append(f'| {i} | {x["isin"]} | {x["name"]} | {units_txt(x["units"], "grp")} | {famt(x["price"], "ind2")} | {famt(v, "ind2")} |')
    return '\n'.join(out), dict(show_face=False, show_md_full=False, show_coupon=False)


def lay_kv(dep, asof, gen, debts, nds, hdr):
    rows = debts + nds
    R.shuffle(rows)
    out = [hdr, f'Holdings valued as on : {fdate(asof, "d_mon_y_sp")}', '']
    for x in rows:
        out.append(f'ISIN                : {x["isin"]}')
        out.append(f'Security            : {x["name"]}')
        if 'security' in x:
            if x.get('coupon_bps'):
                out.append(f'Coupon rate         : {x["coupon_bps"] / 100:.2f} %')
            if x.get('perpetual'):
                out.append('Maturity date       : Perpetual (call option with issuer)')
            elif x.get('md'):
                out.append(f'Maturity date       : {fdate(x["md"], "d_mon_y_sp")}')
            if x.get('face'):
                out.append(f'Face value          : Rs. {famt(x["face"], "ind2")}')
        out.append(f'Balance             : {units_txt(x["units"])}')
        out.append(f'Valuation (Rs.)     : {famt(x["value"] if "value" in x else nd_value(x), "ind2")}')
        out.append('-' * 50)
    return '\n'.join(out), dict(show_face=True, show_md_full=True, show_coupon=True)


def lay_debt_columns(dep, asof, gen, debts, nds, hdr):
    out = [hdr, f'Valuation date: {fdate(asof, "d_mon_y")}', '', 'A. EQUITY SHARES']
    for x in nds:
        out.append(f'  {x["isin"]}  {x["name"]:<52} {units_txt(x["units"]):>10} {famt(nd_value(x), "ind2"):>16}')
    out += ['', 'B. DEBT INSTRUMENTS (BONDS / DEBENTURES / GOVERNMENT SECURITIES)',
            f'  {"ISIN":<12}  {"Instrument":<58} {"Coupon":>7} {"Maturity":>12} {"FV":>12} {"Qty":>7} {"Value":>15}']
    for h in debts:
        cp = f'{h["coupon_bps"] / 100:.2f}%' if h.get('coupon_bps') else 'VAR' if 'FRB' in h['name'] else '-'
        mt = 'PERP' if h.get('perpetual') else fdate(h['md'], 'dmy_slash') if h.get('md') else '-'
        fv = famt(h['face'], 'ind0') if h['face'] else '-'
        out.append(f'  {h["isin"]}  {_pr(h, 58):<58} {cp:>7} {mt:>12} {fv:>12} {units_txt(h["units"]):>7} {famt(h["value"], "ind2"):>15}')
    return '\n'.join(out), dict(show_face=True, show_md_full=True, show_coupon=True)


def lay_paged(dep, asof, gen, debts, nds, hdr):
    rows = nds + debts
    R.shuffle(rows)
    header = f'{"ISIN":<13} {"Company / Security Name":<44} {"Balance":>10} {"Rate":>12} {"Value":>15}'
    out = [hdr, f'Statement of holdings as on {fdate(asof, "dmy_slash")}', '', header]
    page = 1
    for i, x in enumerate(rows):
        v = x['value'] if 'value' in x else nd_value(x)
        nm = x['name']
        if len(nm) > 44:
            cut = nm[:44].rfind(' ')
            first, rest = nm[:cut], nm[cut + 1:]
        else:
            first, rest = nm, ''
        out.append(f'{x["isin"]:<13} {first:<44} {units_txt(x["units"]):>10} {famt(x["price"], "ind2"):>12} {famt(v, "ind2"):>15}')
        if rest:
            out.append(f'{"":<13} {rest}')
        if i % 4 == 3 and i != len(rows) - 1:
            page += 1
            out += ['', f'{"Page " + str(page - 1) + " of ?":>96}', '\f',
                    f'{"NSDL" if dep == "nsdl" else "CDSL"} CAS (continued)  Holdings as on {fdate(asof, "dmy_slash")}', header]
    return '\n'.join(out), dict(show_face=False, show_md_full=False, show_coupon=False)


def lay_tabs(dep, asof, gen, debts, nds, hdr):
    rows = debts + nds
    R.shuffle(rows)
    out = [hdr, f'Holding as on\t{fdate(asof, "d_mon_y_up")}', 'Value (INR)\tQty\tISIN\tSecurity Name\tFace Value']
    for x in rows:
        v = x['value'] if 'value' in x else nd_value(x)
        fv = famt(x['face'], 'plain2') if x.get('face') else 'NA'
        out.append(f'{famt(v, "ind2")}\t{units_txt(x["units"])}\t{x["isin"]}\t{x["name"]}\t{fv}')
    return '\n'.join(out), dict(show_face=True, show_md_full=False, show_coupon=False)


def lay_mixed_accounts(dep, asof, gen, debts, nds, hdr):
    half = max(1, len(debts) // 2)
    a, b2 = debts[:half], debts[half:]
    na, nb = nds[:len(nds) // 2], nds[len(nds) // 2:]
    out = [hdr, f'Holdings as on {fdate(asof, "d_mon_y")} across your demat accounts', '']
    for acc_dep, ds_, ns_ in (('NSDL', a, na), ('CDSL', b2, nb)):
        if acc_dep == 'NSDL':
            out.append(f'NSDL Demat Account  DP ID: IN30{digits(4)}  Client ID: {digits(8)}  DP: KOTAK SECURITIES LTD')
        else:
            out.append(f'CDSL Demat Account  BO ID: 1208{digits(12)}  DP: GROWW INVEST TECH PVT LTD')
        out.append(f'  {"ISIN":<13}{"Security":<60}{"Qty":>8}{"Value (Rs.)":>16}')
        for x in ds_ + ns_:
            v = x['value'] if 'value' in x else nd_value(x)
            out.append(f'  {x["isin"]:<13}{_pr(x, 59):<60}{units_txt(x["units"]):>8}{famt(v, "ind2"):>16}')
        out.append('')
    return '\n'.join(out), dict(show_face=False, show_md_full=False, show_coupon=False)


def lay_isin_below(dep, asof, gen, debts, nds, hdr):
    rows = debts + nds
    R.shuffle(rows)
    out = [hdr, f'HOLDINGS  (Valuation as on {fdate(asof, "d_mon_y_sp")})', '-' * 90,
           f'{"Security":<58}{"Units":>10}{"Price":>10}{"Value":>14}', '-' * 90]
    for x in rows:
        v = x['value'] if 'value' in x else nd_value(x)
        out.append(f'{_pr(x, 57):<58}{units_txt(x["units"]):>10}{x["price"] / 100:>10.2f}{v / 100:>14.2f}')
        out.append(f'  ISIN: {x["isin"]}')
    out.append('-' * 90)
    return '\n'.join(out), dict(show_face=False, show_md_full=False, show_coupon=False)


def lay_transactions(dep, asof, gen, debts, nds, hdr):
    rows = debts + nds
    out = [hdr, f'Transactions for the period ending {fdate(asof, "d_mon_y")}', '']
    for x in rows:
        v = x['value'] if 'value' in x else nd_value(x)
        u = x['units']
        bought = u if isinstance(u, float) else min(u, R.randint(1, max(1, u)))
        opening = round(u - bought, 3) if isinstance(u, float) else u - bought
        out.append(f'{x["isin"]} - {x["name"]}')
        out.append(f'   Opening Balance{"":>30}{units_txt(opening):>12}')
        out.append(f'   {fdate(asof - dt.timedelta(days=R.randint(2, 25)), "d_mon_y")}  By Market Purchase / Credit{"":>2}{units_txt(bought):>12}')
        out.append(f'   Closing Balance{"":>30}{units_txt(u):>12}   Value as on {fdate(asof, "d_mon_y")}: Rs. {famt(v, "ind2")}')
        out.append('')
    return '\n'.join(out), dict(show_face=False, show_md_full=False, show_coupon=False)


def lay_sentences(dep, asof, gen, debts, nds, hdr):
    rows = debts + nds
    R.shuffle(rows)
    out = [hdr, f'Here is what you held on {fdate(asof, "d_month_y")}:', '']
    for x in rows:
        v = x['value'] if 'value' in x else nd_value(x)
        out.append(f'• {units_txt(x["units"], "grp")} units of {x["name"]} (ISIN {x["isin"]}), worth ₹{famt(v, "ind2")} at ₹{famt(x["price"], "ind2")} each.')
    out += ['', f'Total value: ₹{famt(sum(x["value"] if "value" in x else nd_value(x) for x in rows), "ind2")}']
    return '\n'.join(out), dict(show_face=False, show_md_full=False, show_coupon=False)


LAYOUTS = [('nsdl_sections', lay_nsdl_sections), ('vertical_cells', lay_vertical), ('semicolon_export', lay_semicolon),
           ('markdown_table', lay_markdown), ('key_value_cards', lay_kv), ('debt_columns', lay_debt_columns),
           ('paged_wrapped', lay_paged), ('value_first_tabs', lay_tabs), ('mixed_accounts', lay_mixed_accounts),
           ('isin_below_name', lay_isin_below), ('transactions_closing', lay_transactions), ('bullet_sentences', lay_sentences)]


def gen_cas():
    month_ends = [D(2026, 10, 31), D(2026, 11, 30), D(2026, 12, 31), D(2027, 1, 31), D(2027, 2, 28), D(2027, 3, 31)]
    for i in range(20):
        lname, fn = LAYOUTS[i % len(LAYOUTS)]
        dep = 'nsdl' if lname in ('nsdl_sections', 'mixed_accounts') else pick(['nsdl', 'cdsl'])
        asof = pick(month_ends)
        gen = asof + dt.timedelta(days=R.randint(3, 12))
        holder = name_in().upper()
        pan = f'XXXXX{digits(4)}{pick("ABCDEFGHJK")}'
        debts = []
        seen = set()
        while len(debts) < R.randint(2, 6):
            h = cas_debt()
            if h['isin'] in seen:
                continue
            seen.add(h['isin'])
            debts.append(h)
        nds = [cas_nondebt() for _ in range(R.randint(2, 8))]
        text, flags = fn(dep, asof, gen, debts, nds, cas_header(dep, asof, gen, holder, pan))
        text += ('\n\nThis statement is for information. Please verify holdings with your DP. Values are based on the closing price '
                 'on the valuation date; securities without a price are shown at face value where available.\n')
        fname = f'cas_{i + 1:02d}_{lname}.txt'
        with open(os.path.join(OUT, fname), 'w', encoding='utf-8') as f:
            f.write(text)
        CAS_SAMPLES.append({
            'id': f'h19-cas-{i + 1:02d}', 'file': fname, 'depository': dep, 'statement_date': iso(asof),
            'equities': sum(1 for x in nds if x['kind'] == 'equity'), 'funds': sum(1 for x in nds if x['kind'] == 'fund'),
            'tags': [lname] + (['generated_date'] if dep == 'cdsl' else []),
            'holdings': [label_of(h, flags['show_face'], flags['show_md_full'], flags['show_coupon']) for h in debts],
        })


# ============================================================ negatives
def negatives():
    d = date_in
    # --- insurance look-alikes (in insurance.json)
    k = ins_with('health', 'IN')
    neg_case('ins', 'ins_newsletter', 'email_html', ['newsletter'], mail_from(k, 'newsletter'), 'Monsoon wellness: 5 habits to stay healthy',
             wrap_html(p('Dear Customer,') + p('The monsoon brings relief from heat but also infections. Here are five simple habits to stay healthy this season.') +
                       p('1. Drink boiled water  2. Avoid street food  3. Keep mosquito nets  4. Wash hands often  5. Get your annual health check-up') +
                       p(f'Did you know? Your {brand(k)} policy includes a free annual health check-up. Book it from the app.'), INSURERS[k][0]), recv(d()))
    k = ins_with('term', 'IN')
    neg_case('ins', 'ins_newsletter', 'email_plain', ['newsletter', 'numbers'], mail_from(k, 'insights'), 'Your money, simplified - December edition',
             f'Hello,\n\nIn this edition:\n- Why a term plan of 10x your income matters\n- How ULIPs compare with mutual funds over 15 years\n- Claim settlement ratio FY26: 99.3%\n\n'
             f'A 30 year old can get a cover of Rs. 1 crore for about Rs. 1,050 a month. Get a quote today.\n\nTeam {brand(k)}\n\nUnsubscribe', recv(d()))
    k = pick(AE_KEYS)
    neg_case('ins', 'ins_newsletter', 'email_html', ['newsletter', 'uae'], mail_from(k, 'news'), 'Summer travel tips from your insurer',
             wrap_html(p('Travelling this summer? Make sure you are covered.') + p('Travel insurance from AED 45 per trip. Schengen visa approved cover in 2 minutes.') +
                       p('Motor tip: keep your car insurance active while abroad.'), INSURERS[k][0]), recv(d(), '+04:00'))
    k = ins_with('health', 'IN')
    neg_case('ins', 'ins_newsletter', 'whatsapp', ['newsletter', 'whatsapp'], f'{brand(k)} (WhatsApp) <+91 {digits(5)} {digits(5)}>', '',
             f'🧘 *World Heart Day* 🫀\nWalk 7,000 steps daily and earn up to 20% discount on your next renewal premium with {brand(k)} Wellness!\nTrack steps in the app 👉 https://exmpl.in/w', recv(d()))
    for agg, cur in (('Policybazaar', 'INR'), ('Yallacompare', 'AED'), ('InsuranceDekho', 'INR'), ('Policybazaar.ae', 'AED')):
        amt = premium_amount('motor', cur)
        k = ins_with('motor', 'IN' if cur == 'INR' else 'AE')
        neg_case('ins', 'ins_quote', pick(['email_html', 'email_plain', 'whatsapp']), ['quote'], f'{agg} <quotes@{agg.lower().replace(".", "")}.example.com>',
                 'Your car insurance quotes are ready',
                 f'Hi,\n\nWe found 12 quotes for your {pick(["Hyundai Creta", "Nissan Sunny", "Toyota Corolla"])}. Lowest premium: {money(amt, cur)} from {INSURERS[k][0]}.\n'
                 f'IDV range: {money(si_amount("motor", cur), cur)} onwards. Quote valid for 3 days. Buy now to get instant policy.\n\nCompare all quotes: https://example.invalid/q',
                 recv(d(), '+05:30' if cur == 'INR' else '+04:00'))
    k = ins_with('term', 'IN')
    neg_case('ins', 'ins_marketing', 'email_html', ['marketing'], mail_from(k, 'offers'), 'Rs 1 Crore life cover at Rs 490/month*',
             wrap_html(p('Secure your family\'s future with a term plan.') + p('Cover: Rs. 1 Crore | Premium from Rs. 490/month | Claim settlement ratio 99.4%') +
                       p('*For a 25 year old non-smoker male. T&C apply.'), INSURERS[k][0]), recv(d()))
    k = ins_with('bike', 'IN')
    neg_case('ins', 'ins_marketing', 'sms', ['marketing', 'renew_word'], sms_from(k), '',
             f'Is your bike insurance expiring? Renew with {brand(k)} in 2 mins & save up to 85%! No inspection. Click https://exmpl.in/b{digits(3)} T&C', recv(d()))
    k = ins_with('health', 'IN')
    neg_case('ins', 'ins_marketing', 'email_plain', ['marketing', 'top_up'], mail_from(k, 'offers'), 'Upgrade your health cover to Rs 1 crore',
             f'Dear Customer,\n\nMedical inflation is 14% a year. Add a super top-up of Rs. 50 lakh to your existing health insurance for just Rs. 3,499 a year.\n\nNo medical tests up to age 45. Buy online today.\n\n{brand(k)}', recv(d()))
    k = pick(AE_KEYS)
    neg_case('ins', 'ins_marketing', 'sms', ['marketing', 'uae'], INSURERS[k][3], '',
             f'{brand(k)}: Renew your car insurance early & get 15% off + free roadside assistance. Call 800 4XXX or visit our site. To opt out send STOP to 3XXX', recv(d(), '+04:00'))
    for (sender, subj, body) in [
        ('Croma <zipcare@croma.example.in>', 'Your ZipCare extended warranty is expiring', 'Hi,\nThe ZipCare extended warranty on your LG refrigerator (serial XXXX7712) expires on 14 Mar 2027. Renew for Rs. 1,899 and stay protected for 2 more years.\n\nTeam Croma'),
        ('Apple <no_reply@email.apple.example>', 'Your AppleCare+ plan will renew soon', 'Your AppleCare+ for iPhone 15 Pro will renew on 3 April 2027 for AED 39.99/month. Agreement number 9XXXXXX123. You can cancel any time in Settings.'),
        ('Amazon <warranty-claims@amazon.example.in>', 'Update on your protection plan claim', 'Hello,\nYour claim CLM-88123 under Extended Warranty for the Samsung TV has been approved. A technician will visit on 12 Feb 2027 between 10 AM and 2 PM. Claim amount: Rs. 8,450 (covered).\n\nThanks'),
        ('Samsung Care+ <care@samsung.example.ae>', 'Samsung Care+ subscription renewed', 'Your Samsung Care+ for Galaxy S24 has been renewed. AED 24.00 has been charged to your card ending 4412 on 01/03/2027. Next renewal 01/04/2027.'),
    ]:
        neg_case('ins', 'warranty', 'email_plain', ['warranty'], sender, subj, body, recv(d()))
    for (sender, subj, body, ch) in [
        ('Gold\'s Gym JLT <members@goldsgym.example.ae>', 'Your membership renewal is due', 'Hi, your annual membership (ID GG-55123) expires on 28 Feb 2027. Renew now for AED 2,999 (premium plan) and get 1 month free.', 'email_plain'),
        ('Amazon Prime <prime@amazon.example.in>', 'Your Prime membership will renew on 14 March', 'Your Prime membership renews on 14 March 2027 for Rs. 1,499 using your card ending 0081. Premium benefits: free delivery, Prime Video, Prime Music.', 'email_html'),
        ('AAA Emirates Motoring <service@aaa-uae.example>', 'Roadside assistance cover renewal', 'Your roadside assistance cover (membership no. RSA-771200) for vehicle Dubai K 44120 renews on 05/05/2027. Fee AED 250. This is not an insurance policy.', 'email_plain'),
        ('VM-NETFLX', '', 'Netflix: Your membership will renew on 10-Apr-2027 for Rs 649. Update payment at netflix.com/account', 'sms'),
    ]:
        neg_case('ins', 'membership_renewal', ch, ['membership'], sender, subj, wrap_html(p(body), sender.split(' <')[0]) if ch == 'email_html' else body, recv(d()))
    for (sender, subj, body, ch) in [
        ('Maruti Suzuki Service <service@marutisuzuki.example.in>', 'Your car is due for service', 'Dear Customer, your Swift (MH 12 AB 4471) is due for its 30,000 km paid service. Book at your nearest workshop. Also check: insurance renewal, PUC validity.', 'email_plain'),
        ('Al-Futtaim Toyota <service@toyota.example.ae>', 'Service invoice INV-2027-01882', 'Thank you for visiting. Invoice INV-2027-01882: periodic maintenance AED 845.25 incl. VAT. Paid by card. Next service due at 50,000 km.', 'email_plain'),
        ('RTA <noreply@rta.example.ae>', 'Vehicle registration renewal reminder', 'Your vehicle registration (Mulkiya) for plate Dubai J 23310 expires on 19/03/2027. Valid motor insurance and a passed technical test are required to renew. Renew via the RTA app.', 'sms'),
    ]:
        neg_case('ins', 'car_service', ch, ['car'], sender, subj, body, recv(d()))
    for (sender, subj, body, ch) in [
        ('MakeMyTrip <bookings@makemytrip.example.com>', 'Booking confirmed: BLR - DXB', 'Your flight is confirmed. PNR K7Q2ZP. Bengaluru to Dubai, 14 Feb 2027, 21:40. Total paid Rs. 18,450. Trip Secure travel insurance: not opted. Add it now for Rs. 299.', 'email_html'),
        ('Emirates <do-not-reply@emirates.example>', 'Your booking confirmation EK 2PXL7M', 'Booking reference 2PXL7M. DXB-LHR, 03 Apr 2027. Fare AED 3,420.00. Consider travel insurance for your trip from our partners.', 'email_plain'),
        ('Booking.com <noreply@booking.example>', 'Your stay in Goa is confirmed', 'Confirmation 4012.XXX.551. Check-in 21 Jan 2027. Total INR 22,800 incl. taxes. Free cancellation until 19 Jan.', 'email_html'),
        ('IndiGo <reservations@goindigo.example.in>', 'Itinerary 6E-ZW8Q1', 'PNR ZW8Q1C | DEL to MAA | 10 Mar 2027 | Fare Rs. 6,212. Travel assistance and insurance: declined by passenger.', 'email_plain'),
    ]:
        neg_case('ins', 'travel_booking', ch, ['travel'], sender, subj, wrap_html(p(body), sender.split(' <')[0]) if ch == 'email_html' else body, recv(d()))
    for _ in range(3):
        k = pick(IN_KEYS + AE_KEYS)
        neg_case('ins', 'otp', 'sms', ['otp'], sms_from(k), '',
                 pick([f'{digits(6)} is your OTP to view policy {mask(pn_style(INSURERS[k][6]))} on {brand(k)} portal. Valid 10 min. Do not share.',
                       f'OTP {digits(6)} for claim intimation on {brand(k)}. Never share your OTP with anyone.',
                       f'Use {digits(6)} as OTP to complete renewal payment of {money(premium_amount("health", cur_of(k)), cur_of(k))} with {brand(k)}. Valid for 5 mins.']),
                 recv(d(), tz_of(k)))
    k = ins_with('health', 'IN')
    neg_case('ins', 'auto_reply', 'email_plain', ['auto_reply', 'service_request'], mail_from(k, 'care'), f'Service request SR{digits(9)} registered',
             f'Dear Customer,\n\nThank you for contacting {INSURERS[k][0]}. Your service request has been registered and will be resolved within 7 working days.\n\nThis is an automated response.', recv(d()))
    neg_case('ins', 'auto_reply', 'email_plain', ['auto_reply', 'ooo'], f'{name_ae()} <agent.{digits(3)}@brokerage.example.ae>', 'Out of office: Re: Policy renewal documents',
             'I am out of the office until 15 January with limited access to e-mail. For urgent renewals or claims please contact renewals@brokerage.example.ae.', recv(d(), '+04:00'))
    k = pick(AE_KEYS)
    neg_case('ins', 'auto_reply', 'email_plain', ['auto_reply'], mail_from(k, 'claims'), 'We received your e-mail',
             f'Thank you for writing to {INSURERS[k][0]} Claims. This mailbox is monitored Sunday to Thursday. A claims officer will get back to you within 2 working days. Please quote your claim number in all communication.', recv(d(), '+04:00'))
    for _ in range(2):
        k = ins_with('health', 'IN')
        neg_case('ins', 'ins_health_checkup', 'email_plain', ['wellness'], mail_from(k, 'wellness'), 'Your free annual health check-up is waiting',
                 f'Dear Customer,\n\nAs a {brand(k)} policyholder you are eligible for a free health check-up worth Rs. 2,500 this policy year. Book a slot at a partner lab near you.\n\nPolicy number: {pn_style(INSURERS[k][6])}', recv(d()))
    for bank in ('ICICI Bank', 'Emirates NBD'):
        cur = 'INR' if bank == 'ICICI Bank' else 'AED'
        neg_case('ins', 'card_statement', 'email_plain', ['card_statement'], f'{bank} Cards <statements@{bank.lower().replace(" ", "")}.example>',
                 'Your credit card statement is ready',
                 f'Statement date: 05/02/2027\nTotal amount due: {money(rnd_minor(20000, 90000) if cur == "INR" else rnd_minor(2000, 9000), cur)}\nMinimum due: {money(rnd_minor(1000, 4000) if cur == "INR" else rnd_minor(100, 400), cur)}\nDue date: 25/02/2027\n\n'
                 f'Recent transactions:\n12/01 {"ICICI LOMBARD GIC LTD" if cur == "INR" else "ORIENT INSURANCE PJSC"}  {money(premium_amount("motor", cur), cur)}\n14/01 AMAZON  {money(rnd_minor(500, 3000), cur)}\n19/01 FUEL  {money(rnd_minor(800, 2500), cur)}',
                 recv(d(), '+05:30' if cur == 'INR' else '+04:00'))
    for _ in range(2):
        k = pick(IN_KEYS)
        neg_case('ins', 'ins_survey', 'email_plain', ['survey'], mail_from(k, 'feedback'), 'How was your experience with us?',
                 f'Dear Customer,\n\nYou recently interacted with us regarding claim {digits(10)}. On a scale of 0 to 10, how likely are you to recommend {brand(k)} to a friend?\n\nTake the 1 minute survey: https://example.invalid/s', recv(d()))
    k = ins_with('term', 'IN')
    neg_case('ins', 'kyc_update', 'sms', ['kyc'], sms_from(k), '', f'Dear Customer, update your KYC & PAN for policy {mask(pn_style(INSURERS[k][6]))} to avoid higher TDS on payouts. Visit https://exmpl.in/kyc - {brand(k)}', recv(d()))
    k = pick(IN_KEYS)
    neg_case('ins', 'kyc_update', 'email_plain', ['kyc', 'ckyc'], mail_from(k, 'compliance'), 'Action needed: complete your CKYC',
             f'As per IRDAI guidelines, all policyholders must complete Central KYC. Please upload your Aadhaar and PAN through the {brand(k)} portal.', recv(d()))
    k = pick(IN_KEYS)
    pn = pn_style(INSURERS[k][6])
    neg_case('ins', 'service_change', 'email_plain', ['endorsement', 'nominee'], mail_from(k, 'service'), f'Your request for policy {mask(pn)} is complete',
             f'Dear Customer,\n\nYour request for change of nominee under policy {pn} has been processed. The updated nominee details are available in the policy document on our portal.\n\n{INSURERS[k][0]}', recv(d()))
    k = pick(AE_KEYS)
    neg_case('ins', 'service_change', 'email_plain', ['endorsement', 'address'], mail_from(k, 'service'), 'Address updated',
             f'Your contact address has been updated for your {brand(k)} account. If you did not request this change, call us immediately.', recv(d(), '+04:00'))
    k = ins_with('endow', 'IN')
    neg_case('ins', 'loan_offer', 'email_plain', ['loan_against_policy'], mail_from(k, 'offers'), 'Get a loan against your policy',
             f'Need funds? Get a loan of up to 90% of the surrender value of your {brand(k)} savings plan at 9.5% p.a. No credit check. Apply in 3 clicks.', recv(d()))
    neg_case('ins', 'agent_recruitment', 'email_plain', ['recruitment'], 'Insurance Careers <careers@agency.example.in>', 'Become an insurance advisor - earn from home',
             'Join as a POSP insurance advisor and earn commissions on every health, motor and term policy sold. Free training and IRDAI certification. Register today.', recv(d()))

    # --- FD look-alikes (in deposit.json)
    for b in ('suryoday', 'hdfc', 'enbd', 'unity'):
        cur = 'INR' if BANKS[b][4] == 'IN' else 'AED'
        neg_case('dep', 'fd_rate_promo', pick(['email_html', 'sms', 'email_plain']), ['promo'], bmail(b, 'offers'), 'Earn more on your savings',
                 f'Book a Fixed Deposit and earn up to {pct(rate_for(b) + 50, "2")} p.a.! Senior citizens get an extra 0.50%. Tenure 444 days. Minimum deposit {money(1000000 if cur == "INR" else 1000000, cur, "west0")}. Book in 2 minutes on the app. T&C apply.',
                 recv(d(), btz(b)))
    b = bank_of(['psu', 'pvt'])
    neg_case('dep', 'fd_rate_revision', 'email_plain', ['rate_revision'], bmail(b), 'Revision in interest rates on term deposits',
             f'Dear Customer,\n\nWith effect from 15 January 2027, interest rates on domestic term deposits below Rs. 3 crore have been revised:\n7 days to 45 days: 3.00%\n1 year to 2 years: 6.80%\n2 years to 3 years: 7.00%\n\nExisting deposits will continue at their contracted rates.\n\n{BANKS[b][0]}', recv(d()))
    for _ in range(2):
        b = bank_of(['psu', 'pvt', 'sfb'])
        neg_case('dep', 'rd_promo', 'email_html', ['rd'], bmail(b, 'offers'), 'Start a Recurring Deposit from Rs 500 a month',
                 wrap_html(p('Small savings, big results.') + p(f'Open a Recurring Deposit at {pct(rate_for(b), "2")} p.a. and save every month. Choose 6 months to 10 years.'), BANKS[b][0]), recv(d()))
    for _ in range(2):
        b = bank_of(['psu', 'pvt'])
        neg_case('dep', 'rd_instalment', 'sms', ['rd', 'debit'], bsms(b), '',
                 f'RD instalment of Rs.{pick([2000, 5000, 10000])}.00 for RD A/c XX{digits(4)} debited from SB A/c XX{digits(4)} on {fdate(d(), "d_mon_y")}. -{bshort(b)}', recv(d()))
    for _ in range(3):
        b = bank_of(None)
        cur = 'INR' if BANKS[b][4] == 'IN' else 'AED'
        neg_case('dep', 'savings_interest', pick(['sms', 'email_plain']), ['interest_credit'], bsms(b) if R.random() < 0.5 else bmail(b), 'Interest credited',
                 f'Interest of {money(rnd_minor(200, 9000), cur)} credited to your {pick(["Savings", "SB", "savings"])} A/c XX{digits(4)} on {fdate(d(), pick(bds(b)))} for the quarter. -{bshort(b)}', recv(d(), btz(b)))
    b = bank_of(['pvt'])
    neg_case('dep', 'loan_offer', 'email_html', ['loan', 'against_fd'], bmail(b, 'offers'), 'Instant loan against your Fixed Deposit',
             wrap_html(p('Why break your FD?') + p('Get an overdraft of up to 90% of your fixed deposit value at just 2% over the FD rate. Instant approval on net banking.'), BANKS[b][0]), recv(d()))
    for b in (bank_of(['pvt']), bank_of(['bank'], 'AE')):
        cur = 'INR' if BANKS[b][4] == 'IN' else 'AED'
        neg_case('dep', 'loan_offer', 'sms', ['loan'], bsms(b), '',
                 f'Congrats! You are pre-approved for a Personal Loan of {money(rnd_minor(200000, 1500000, False) if cur == "INR" else rnd_minor(50000, 200000, False), cur, "west0")} at {pick(["10.49", "10.99", "6.99"])}% p.a. Disbursal in 10 secs. T&C', recv(d(), btz(b)))
    for _ in range(3):
        b = bank_of(None)
        cur = 'INR' if BANKS[b][4] == 'IN' else 'AED'
        neg_case('dep', 'emi_reminder', pick(['sms', 'email_plain']), ['emi'], bsms(b), 'EMI reminder',
                 f'Reminder: EMI of {money(rnd_minor(4000, 60000) if cur == "INR" else rnd_minor(800, 5000), cur)} for Loan A/c XX{digits(4)} is due on {fdate(d(), pick(bds(b)))}. Keep sufficient balance. -{bshort(b)}', recv(d(), btz(b)))
    for (sender, body) in [('VM-CAMSPL', 'SIP of Rs. 5,000.00 in Parag Parikh Flexi Cap Fund - Direct Growth processed on 05-Feb-2027 at NAV 82.4512. Units allotted 60.642. -CAMS'),
                           ('Groww <no-reply@groww.example.in>', 'Your SIP of Rs 10,000 in Nippon India Small Cap Fund has been registered. First instalment on 10 Mar 2027. Mandate: UPI AutoPay.'),
                           ('Zerodha Coin <coin@zerodha.example>', 'NFO alert: a new target maturity debt fund (2032) opens on 12 Feb. Indicative yield 7.2%. Invest via Coin.')]:
        neg_case('dep', 'sip', 'sms' if sender.startswith('VM-') else 'email_plain', ['mutual_fund'], sender, 'SIP update', body, recv(d()))
    for _ in range(2):
        b = bank_of(None)
        neg_case('dep', 'otp', 'sms', ['otp'], bsms(b), '',
                 pick([f'{digits(6)} is the OTP to book your Fixed Deposit of {money(fd_principal("INR" if BANKS[b][4] == "IN" else "AED"), "INR" if BANKS[b][4] == "IN" else "AED")}. Valid for 3 mins. Do not share. -{bshort(b)}',
                       f'OTP {digits(6)} for premature closure of FD XX{digits(4)}. If not initiated by you, call us. -{bshort(b)}']), recv(d(), btz(b)))
    neg_case('dep', 'otp', 'sms', ['otp'], 'JD-UNITYB-S', '', f'Your OTP for login is {digits(6)}. Unity Small Finance Bank never asks for OTP over call.', recv(d()))
    for (sender, subj, body) in [
        ('GoldenPi <invest@goldenpi.example.in>', 'Bonds yielding up to 10.2% - this week\'s picks', 'Secured NCDs rated A and above: 9.75% Muthoot Fincorp 2029, 10.2% Kosamattam 2028. Invest from Rs 10,000. Not an FD; bonds carry credit risk.'),
        ('Wint Wealth <hello@wintwealth.example>', 'New NCD issue opens Monday', 'A new public issue of secured NCDs opens on 18 Jan 2027: coupon 9.50% p.a., tenure 36 months, monthly interest option. Apply via UPI.'),
        ('Bajaj Finserv <offers@bajajfinserv.example.in>', 'Corporate FD at 8.6% - lock in today', 'Bajaj Finance FD: earn up to 8.60% p.a. with CRISIL AAA rating. Invest from Rs 15,000. Book now online.'),
    ]:
        neg_case('dep', 'broker_marketing', 'email_html', ['marketing'], sender, subj, wrap_html(p(body), sender.split(' <')[0]), recv(d()))
    for b in (bank_of(['pvt']), bank_of(['bank'], 'AE')):
        cur = 'INR' if BANKS[b][4] == 'IN' else 'AED'
        neg_case('dep', 'card_statement', 'email_plain', ['card_statement'], bmail(b, 'cards'), 'Credit card e-statement',
                 f'Statement period: 16 Dec 2026 - 15 Jan 2027\nTotal due: {money(rnd_minor(5000, 80000) if cur == "INR" else rnd_minor(1000, 8000), cur)}\nPayment due date: 04 Feb 2027\nCredit limit: {money(50000000 if cur == "INR" else 5000000, cur, "west0")}', recv(d(), btz(b)))
    for (sender, body) in [('PhonePe <noreply@phonepe.example>', 'You won ₹25 cashback on your electricity bill payment. Credited to your wallet.'),
                           ('Mashreq Neo <alerts@mashreq.example.ae>', 'Cashback of AED 45.20 has been credited to your account XX1192 for your December card spends.')]:
        neg_case('dep', 'cashback', 'email_plain', ['cashback'], sender, 'Cashback credited', body, recv(d()))
    neg_case('dep', 'expense_tool', 'email_html', ['expense'], 'Expensify <concierge@expensify.example>', 'Report R00XYZ approved',
             wrap_html(p('Your expense report "January travel" totalling INR 18,450.00 has been approved and will be reimbursed in the next payroll.'), 'Expensify'), recv(d()))
    neg_case('dep', 'expense_tool', 'email_plain', ['expense'], 'Splitwise <hello@splitwise.example>', 'You owe Kabir Rs 1,250',
             'Kabir added "Goa villa deposit" (Rs 15,000). You owe Rs 1,250. Settle up in the app.', recv(d()))
    b = bank_of(['psu', 'pvt'])
    neg_case('dep', 'fd_tds', 'email_plain', ['tds', 'certificate'], bmail(b), 'TDS certificate (Form 16A) for Q3 FY 2026-27',
             f'Dear Customer,\n\nTDS of Rs. {rnd_minor(500, 9000) / 100:.2f} has been deducted on interest earned on your term deposits for the quarter Oct-Dec 2026. Form 16A is attached. Submit Form 15G/15H to avoid TDS if eligible.\n\n{BANKS[b][0]}', recv(d()))
    b = bank_of(['sfb'])
    neg_case('dep', 'fd_interest_payout', 'sms', ['monthly_payout'], bsms(b), '',
             f'Monthly interest of Rs.{rnd_minor(500, 4000) / 100:.2f} on your FD XX{digits(4)} credited to SB a/c XX{digits(4)} on {fdate(d(), "d_mon_y")}. -{bshort(b)}', recv(d()))
    neg_case('dep', 'auto_reply', 'email_plain', ['auto_reply'], 'NRI Desk <nri.desk@bank.example.in>', 'Auto acknowledgement',
             'Thank you for your e-mail regarding deposits. Your query reference is Q-552190. Our NRI desk will respond within 2 working days.', recv(d()))
    b = bank_of(['bank'], 'AE')
    neg_case('dep', 'bank_newsletter', 'email_html', ['newsletter'], bmail(b, 'news'), 'Your monthly money digest',
             wrap_html(p('Rates are moving. Here is how fixed deposits, savings accounts and money market funds compare this quarter.') +
                       p('Fixed deposit rates in the UAE are between 3.5% and 4.75% for 12 months. Speak to your relationship manager.'), BANKS[b][0]), recv(d(), '+04:00'))


# ============================================================ main
def run(templates, n):
    for i in range(n):
        templates[i % len(templates)]()


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        os.remove(os.path.join(OUT, f))
    run(REN_T, 25)
    run(PAID_T, 25)
    run(ISS_T, 24)
    run(CLAIM_T, 26)
    run(END_T, 20)
    run(OPEN_T, 20)
    run(REN_FD_T, 16)
    run(MAT_T, 16)
    run(CLOSE_T, 14)
    run(NOTICE_T, 14)
    negatives()
    gen_cas()
    meta = {'generator': 'tool/gen_fresh_heldout_19.py', 'seed': SEED,
            'note': 'Synthetic. Every person, number and address is made up. Frozen before measurement.'}
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump({**meta, 'cases': INS_CASES}, f, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump({**meta, 'cases': DEP_CASES}, f, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump({**meta, 'samples': CAS_SAMPLES}, f, ensure_ascii=False, indent=1)
    from collections import Counter
    pos_i = Counter(c['expect']['kind'] for c in INS_CASES if c['expect'])
    pos_d = Counter(('notice' if 'notice' in c['tags'] else c['expect']['kind']) for c in DEP_CASES if c['expect'])
    ch = Counter(c['channel'] for c in INS_CASES + DEP_CASES)
    print('insurance positives', dict(pos_i), 'negatives', sum(1 for c in INS_CASES if not c['expect']))
    print('deposit positives', dict(pos_d), 'negatives', sum(1 for c in DEP_CASES if not c['expect']))
    print('channels', dict(ch))
    print('cas', len(CAS_SAMPLES), 'debt holdings', sum(len(s['holdings']) for s in CAS_SAMPLES))


if __name__ == '__main__':
    sys.exit(main())
