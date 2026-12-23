#!/usr/bin/env python3
"""Eighth fresh held-out corpus for the insurance mail reader, the FD advice
reader and the depository CAS parser (feature/prod-heldout-8).

Written without reading the readers, their tests, any earlier held-out
generator or any held-out fixture text (only the label field names and enum
wire values were taken from batch 7's labels and harness).

Focus of batch 8: real-world fidelity. Each mail is written the way that kind
of sender actually writes (greeting, reference block, body, table or list,
closing, footer and disclaimers), with natural variation between senders and
a realistic share of routine, clean mails. Hard negatives are the ones a real
inbox holds next to them.

All people, policy numbers, deposit numbers, amounts and ISINs are fake.
Labels hold only what the mail's own words say (see the label decisions in
test/accuracy/fresh_heldout_8_test.dart).

Usage: python3 tool/gen_fresh_heldout_8.py
"""

import datetime as dt
import json
import os
import random

SEED = 80261223
R = random.Random(SEED)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'test',
                   'fixtures', 'fresh_heldout_8')

NOTE = ('Eighth fresh held-out batch. Frozen before the first run. Do not tune '
        'the readers against it. Multi-policy mails (tag multi_policy) are '
        'labelled with the first policy only.')

# Label errors found on review after the first run (mail text unchanged).
# id -> {field: new value or None to drop}.
LABEL_FIXES = {
    # UAE rollover advices print only the old deposit's maturity date
    # ("matured on X and has been rolled over"), never a start or renewal
    # date for the new deposit, so start_on was inferred, not printed. Fixed
    # on every mail of that template (all four).
    'dep8-010': {'start_on': None},
    'dep8-039': {'start_on': None},
    'dep8-087': {'start_on': None},
    'dep8-125': {'start_on': None},
    # Broker payment receipts also say "Your policy has been issued by the
    # insurer and the policy copy is attached", so policy_issued is accepted
    # as well (mirror of the renewed schedule rule). Every mail of that
    # template (both).
    'ins8-129': {'kind_alt': 'policy_issued'},
    'ins8-152': {'kind_alt': 'policy_issued'},
}

D = dt.date
MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
          'August', 'September', 'October', 'November', 'December']


# ---------------------------------------------------------------- helpers
def pick(xs):
    return R.choice(xs)


def chance(p):
    return R.random() < p


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f'{n}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


def fd(d, style):
    """Format a date in one of the styles real senders use."""
    m = MONTHS[d.month - 1]
    s = {
        'dmon': f'{d.day:02d}-{m[:3]}-{d.year}',
        'dmon_up': f'{d.day:02d}-{m[:3].upper()}-{d.year}',
        'slash': f'{d.day:02d}/{d.month:02d}/{d.year}',
        'dash': f'{d.day:02d}-{d.month:02d}-{d.year}',
        'dot': f'{d.day:02d}.{d.month:02d}.{d.year}',
        'long': f'{d.day} {m} {d.year}',
        'short': f'{d.day:02d} {m[:3]} {d.year}',
        'us': f'{m} {d.day}, {d.year}',
        'us_short': f'{m[:3]} {d.day}, {d.year}',
        'ord': f'{ordinal(d.day)} {m} {d.year}',
        'ord_short': f'{ordinal(d.day)} {m[:3]} {d.year}',
        'iso': d.isoformat(),
        'slash_mon': f'{d.day:02d}/{m[:3]}/{d.year}',
    }[style]
    return s


IN_DATE = ['dmon', 'slash', 'dash', 'long', 'short', 'ord', 'dmon_up', 'dot',
           'ord_short', 'slash_mon']
AE_DATE = ['slash', 'long', 'short', 'dmon', 'us', 'us_short', 'iso', 'dash']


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


def group_intl(n):
    return f'{n:,}'


STYLE = {}


def amt(minor, cur, style=None, decimals=None):
    """Money text. cur INR/AED/USD/EUR. style picks the prefix form; one
    mail keeps one form per currency (STYLE is reset per mail)."""
    whole, paise = divmod(minor, 100)
    if decimals is None:
        decimals = paise != 0 or chance(0.6)
    if cur == 'INR':
        num = group_in(whole) + (f'.{paise:02d}' if decimals else '')
        style = style or STYLE.setdefault('INR', pick(['Rs.', 'Rs. ', 'Rs ', '₹', '₹ ', 'INR ', 'Rs.']))
        if style == '/-':
            return f'Rs. {group_in(whole)}/-'
        return f'{style}{num}'
    num = group_intl(whole) + (f'.{paise:02d}' if decimals else '')
    if cur == 'AED':
        style = style or STYLE.setdefault('AED', pick(['AED ', 'AED ', 'AED', 'Dhs. ', 'AED ']))
        if style == 'post':
            return f'{num} AED'
        return f'{style}{num}'
    if cur == 'USD':
        style = style or STYLE.setdefault('USD', pick(['USD ', 'US$ ', '$']))
        return f'{style}{num}'
    if cur == 'EUR':
        return f'EUR {num}'
    raise ValueError(cur)


def lakh_words(minor):
    rupees = minor // 100
    if rupees % 10000000 == 0:
        n = rupees // 10000000
        return pick([f'Rs. {n} Crore', f'₹{n} Cr', f'Rs {n} Cr.'])
    n = rupees // 100000
    return pick([f'Rs. {n} Lakh', f'₹{n} Lakhs', f'Rs {n} Lacs', f'INR {n} lakh'])


ONES = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten',
        'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen',
        'Eighteen', 'Nineteen']
TENS = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety']


def _w99(n):
    return ONES[n] if n < 20 else (TENS[n // 10] + (' ' + ONES[n % 10] if n % 10 else ''))


def in_words(n):
    """Indian system words: 125000 -> One Lakh Twenty Five Thousand."""
    parts = []
    for div, word in ((10000000, 'Crore'), (100000, 'Lakh'), (1000, 'Thousand'), (100, 'Hundred')):
        q, n = divmod(n, div)
        if q:
            parts.append(f'{in_words(q) if q > 99 else _w99(q)} {word}')
    if n:
        parts.append(_w99(n))
    return ' '.join(parts)


def last4(s):
    al = [c for c in s if c.isalnum()]
    return ''.join(al[-4:]).upper()


def digits(n):
    return ''.join(str(R.randint(0, 9)) for _ in range(n))


def nz_digits(n):
    return str(R.randint(1, 9)) + digits(n - 1)


def mask(s, keep=4, ch='X'):
    return ch * (len(s) - keep) + s[-keep:]


def round_minor(x, step=100):
    return int(round(x / step)) * step


def rand_minor(lo, hi, paise=True):
    v = R.randint(lo, hi) * 100
    if paise:
        v += R.randint(0, 99)
    return v


def recv(country, lo=D(2026, 11, 20), hi=D(2026, 12, 22)):
    days = (hi - lo).days
    d = lo + dt.timedelta(days=R.randint(0, days))
    h, mi = R.randint(6, 22), R.randint(0, 59)
    tz = '+05:30' if country == 'IN' else '+04:00'
    return d, f'{d.isoformat()}T{h:02d}:{mi:02d}:00{tz}'


def add_days(d, n):
    return d + dt.timedelta(days=n)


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


FIRST_IN = ['Rohan', 'Priya', 'Arjun', 'Kavya', 'Vikram', 'Anjali', 'Sanjay',
            'Meera', 'Rahul', 'Deepa', 'Karthik', 'Sneha', 'Aditya', 'Lakshmi',
            'Nikhil', 'Divya', 'Harish', 'Pooja', 'Suresh', 'Neha', 'Manoj',
            'Revathi', 'Amit', 'Shalini', 'Gautam', 'Asha', 'Varun', 'Nandini']
LAST_IN = ['Menon', 'Raghavan', 'Pillai', 'Iyer', 'Nair', 'Sharma', 'Kulkarni',
           'Reddy', 'Desai', 'Bhat', 'Joshi', 'Krishnan', 'Rao', 'Verma',
           'Kamath', 'Shetty', 'Varghese', 'Gupta', 'Patil', 'Subramanian',
           'Chandran', 'Mathew', 'Agarwal', 'Hegde']
FIRST_AE = ['Omar', 'Fatima', 'Rashid', 'Aisha', 'Ahmed', 'Mariam', 'Rohan',
            'Priya', 'Daniel', 'Sara', 'Imran', 'Noura', 'Arjun', 'Hessa',
            'Joseph', 'Layla', 'Vivek', 'Reem']
LAST_AE = ['Al Marzooqi', 'Haddad', 'Khan', 'Fernandes', 'Al Suwaidi',
           'Thomas', 'Saleh', 'Menon', 'Qureshi', 'Al Hashimi', 'DSouza',
           'Ibrahim', 'Pereira', 'Nair', 'Al Ketbi']


def person(country):
    if country == 'IN':
        return f'{pick(FIRST_IN)} {pick(LAST_IN)}'
    return f'{pick(FIRST_AE)} {pick(LAST_AE)}'


def salut(name, country):
    first = name.split()[0]
    return pick([f'Dear {name},', f'Dear {first},', 'Dear Customer,',
                 f'Dear Mr./Ms. {name.split()[-1]},', f'Hi {first},',
                 'Dear Policyholder,', f'Dear {name.upper()},'])


IN_CITIES = ['Mumbai', 'Pune', 'Bengaluru', 'Kochi', 'Chennai', 'Hyderabad',
             'Thane', 'Thrissur', 'Coimbatore', 'Mangaluru', 'Ahmedabad',
             'New Delhi', 'Gurugram', 'Kozhikode']
AE_AREAS = ['Jumeirah Village Circle, Dubai', 'Al Barsha, Dubai',
            'Al Nahda, Sharjah', 'Khalifa City, Abu Dhabi',
            'Dubai Marina, Dubai', 'Al Reem Island, Abu Dhabi',
            'Mirdif, Dubai', 'Al Majaz, Sharjah']

IN_PLATES = ['MH', 'KA', 'KL', 'TN', 'TS', 'GJ', 'DL', 'HR']
CARS_IN = ['Maruti Suzuki Baleno Zeta', 'Hyundai Creta SX', 'Tata Nexon XZ+',
           'Honda City VX', 'Kia Seltos HTX', 'Mahindra XUV700 AX5',
           'Toyota Innova Crysta GX', 'Maruti Suzuki Swift VXi',
           'Hyundai i20 Asta', 'Tata Punch Accomplished']
CARS_AE = ['Toyota Corolla 1.6 XLI', 'Nissan Patrol LE', 'Kia Sportage GT Line',
           'Mitsubishi Pajero GLS', 'Hyundai Tucson', 'Toyota Land Cruiser GXR',
           'Honda Accord LX', 'Tesla Model Y Long Range', 'Nissan Sunny SV',
           'Mazda CX-5 GT']


def in_plate():
    return (f'{pick(IN_PLATES)} {R.randint(1, 49):02d} '
            f'{pick("ABCDEFGHJKMNPRSTUVWXZ")}{pick("ABCDEFGHJKMNPRSTUVWXZ")} '
            f'{R.randint(1000, 9999)}')


def ae_plate():
    return pick([f'Dubai {pick("ABCDEFGHIJKLMNOPQRS")} {R.randint(10000, 99999)}',
                 f'Abu Dhabi {R.randint(1, 18)} {R.randint(10000, 99999)}',
                 f'Sharjah {R.randint(1, 3)} {R.randint(10000, 99999)}'])


# ---------------------------------------------------------------- insurers
class Ins:
    def __init__(self, name, aliases, domain, brand, country, lines):
        self.name, self.aliases, self.domain = name, aliases, domain
        self.brand, self.country, self.lines = brand, country, lines


INSURERS = [
    Ins('HDFC ERGO General Insurance Company Limited', ['hdfc ergo'],
        'hdfcergo.com', 'HDFC ERGO', 'IN', {'motor', 'health', 'home', 'travel'}),
    Ins('ICICI Lombard General Insurance Company Limited', ['icici lombard'],
        'icicilombard.com', 'ICICI Lombard', 'IN', {'motor', 'health', 'home', 'travel'}),
    Ins('Tata AIG General Insurance Company Limited', ['tata aig'],
        'tataaig.com', 'Tata AIG', 'IN', {'motor', 'health', 'travel'}),
    Ins('Bajaj General Insurance Limited', ['bajaj general', 'bajaj allianz'],
        'bajajgeneral.in', 'Bajaj General', 'IN', {'motor', 'health'}),
    Ins('Go Digit General Insurance Limited', ['digit', 'go digit'],
        'godigit.com', 'Digit Insurance', 'IN', {'motor', 'health'}),
    Ins('Acko General Insurance Limited', ['acko'], 'acko.com', 'ACKO', 'IN',
        {'motor', 'health'}),
    Ins('SBI General Insurance Company Limited', ['sbi general'],
        'sbigeneral.in', 'SBI General', 'IN', {'motor', 'health', 'home'}),
    Ins('Royal Sundaram General Insurance Co. Limited', ['royal sundaram'],
        'royalsundaram.in', 'Royal Sundaram', 'IN', {'motor', 'health'}),
    Ins('IFFCO TOKIO General Insurance Company Limited',
        ['iffco tokio', 'iffco-tokio'], 'iffcotokio.co.in', 'IFFCO-Tokio', 'IN',
        {'motor', 'health'}),
    Ins('Cholamandalam MS General Insurance Company Limited',
        ['cholamandalam', 'chola ms'], 'cholainsurance.com', 'Chola MS', 'IN',
        {'motor', 'home'}),
    Ins('Star Health and Allied Insurance Co. Ltd.', ['star health'],
        'starhealth.in', 'Star Health', 'IN', {'health'}),
    Ins('Niva Bupa Health Insurance Company Limited', ['niva bupa'],
        'nivabupa.com', 'Niva Bupa', 'IN', {'health'}),
    Ins('Care Health Insurance Limited', ['care health'],
        'careinsurance.com', 'Care Health Insurance', 'IN', {'health'}),
    Ins('Aditya Birla Health Insurance Co. Limited', ['aditya birla'],
        'adityabirlacapital.com', 'Aditya Birla Health Insurance', 'IN', {'health'}),
    Ins('ManipalCigna Health Insurance Company Limited',
        ['manipalcigna', 'manipal cigna'], 'manipalcigna.com', 'ManipalCigna',
        'IN', {'health'}),
    Ins('The New India Assurance Co. Ltd.', ['new india'], 'newindia.co.in',
        'New India Assurance', 'IN', {'motor', 'health'}),
    Ins('United India Insurance Company Limited', ['united india'],
        'uiic.co.in', 'United India Insurance', 'IN', {'motor', 'health'}),
    Ins('The Oriental Insurance Company Limited', ['oriental insurance'],
        'orientalinsurance.org.in', 'Oriental Insurance', 'IN', {'motor', 'health'}),
    Ins('National Insurance Company Limited', ['national insurance'],
        'nationalinsurance.nic.co.in', 'National Insurance', 'IN', {'health'}),
    Ins('Life Insurance Corporation of India',
        ['lic', 'life insurance corporation'], 'licindia.com', 'LIC', 'IN',
        {'life_term', 'life_savings'}),
    Ins('HDFC Life Insurance Company Limited', ['hdfc life'], 'hdfclife.com',
        'HDFC Life', 'IN', {'life_term', 'life_savings'}),
    Ins('SBI Life Insurance Company Limited', ['sbi life'], 'sbilife.co.in',
        'SBI Life', 'IN', {'life_term', 'life_savings'}),
    Ins('ICICI Prudential Life Insurance Company Limited',
        ['icici prudential', 'icici pru'], 'iciciprulife.com',
        'ICICI Prudential Life', 'IN', {'life_term', 'life_savings'}),
    Ins('Axis Max Life Insurance Limited', ['max life', 'axis max life'],
        'axismaxlife.com', 'Axis Max Life', 'IN', {'life_term', 'life_savings'}),
    Ins('Tata AIA Life Insurance Company Limited', ['tata aia'],
        'tataaia.com', 'Tata AIA', 'IN', {'life_term', 'life_savings'}),
    Ins('Kotak Mahindra Life Insurance Company Limited',
        ['kotak life', 'kotak mahindra life'], 'kotaklife.com', 'Kotak Life',
        'IN', {'life_term', 'life_savings'}),
    Ins('PNB MetLife India Insurance Company Limited', ['pnb metlife'],
        'pnbmetlife.com', 'PNB MetLife', 'IN', {'life_term', 'life_savings'}),
    # UAE
    Ins('Sukoon Insurance PJSC', ['sukoon'], 'sukoon.com', 'Sukoon', 'AE',
        {'motor', 'health', 'home', 'travel'}),
    Ins('Orient Insurance PJSC', ['orient'], 'insuranceuae.com',
        'Orient Insurance', 'AE', {'motor', 'health', 'home', 'travel'}),
    Ins('Abu Dhabi National Insurance Company PJSC',
        ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'ADNIC', 'AE',
        {'motor', 'health', 'home', 'travel'}),
    Ins('GIG Gulf', ['gig gulf', 'gig'], 'gig-gulf.com', 'GIG Gulf', 'AE',
        {'motor', 'health', 'home', 'travel'}),
    Ins('Dubai Insurance Company PSC', ['dubai insurance'],
        'dubins.ae', 'Dubai Insurance', 'AE', {'motor', 'health', 'home'}),
    Ins('Liva Insurance', ['liva'], 'livainsurance.ae', 'Liva', 'AE',
        {'motor', 'home'}),
    Ins('Tokio Marine & Nichido Fire Insurance Co. Ltd (UAE Branch)',
        ['tokio marine'], 'tokiomarine.ae', 'Tokio Marine', 'AE', {'motor', 'home'}),
    Ins('Al Wathba National Insurance Company PJSC', ['al wathba'],
        'awnic.com', 'Al Wathba Insurance', 'AE', {'motor', 'health'}),
    Ins('Union Insurance Company PJSC', ['union insurance'],
        'unioninsuranceuae.com', 'Union Insurance', 'AE', {'motor', 'health'}),
    Ins('Emirates Insurance Company PSC', ['emirates insurance'],
        'eminsco.com', 'Emirates Insurance', 'AE', {'motor', 'home'}),
    Ins('National Health Insurance Company - Daman PJSC',
        ['daman', 'national health insurance'], 'damanhealth.ae', 'Daman', 'AE',
        {'health'}),
    Ins('MetLife Alico (UAE)', ['metlife'], 'metlife.ae', 'MetLife', 'AE',
        {'life_term', 'life_savings'}),
    Ins('Zurich International Life Limited', ['zurich'], 'zurich.ae',
        'Zurich International Life', 'AE', {'life_savings', 'life_term'}),
    # takaful
    Ins('Salama Islamic Arab Insurance Company', ['salama'], 'salama.ae',
        'Salama', 'AE', {'motor', 'health', 'home', 'takaful'}),
    Ins('Takaful Emarat - Insurance PSC', ['takaful emarat'],
        'takafulemarat.com', 'Takaful Emarat', 'AE', {'health', 'life_term', 'takaful'}),
    Ins('Abu Dhabi National Takaful Co. PSC',
        ['abu dhabi national takaful', 'adnt'], 'takaful.ae',
        'Abu Dhabi National Takaful', 'AE', {'motor', 'home', 'takaful'}),
    Ins('Watania International Holding PJSC', ['watania'], 'watania.ae',
        'Watania Takaful', 'AE', {'motor', 'health', 'takaful'}),
    Ins('Methaq Takaful Insurance Company PSC', ['methaq'], 'methaq.ae',
        'Methaq Takaful', 'AE', {'motor', 'takaful'}),
]


def insurers(country, line):
    return [i for i in INSURERS if i.country == country and line in i.lines]


def ins_by(brand):
    return next(i for i in INSURERS if i.brand == brand)


def sender(ins, local=None):
    local = local or pick(['noreply', 'no-reply', 'customercare', 'care',
                           'alerts', 'policyservicing', 'renewals', 'info'])
    disp = ins.brand
    return f'{disp} <{local}@{ins.domain}>'


def polno(ins, line=None):
    b = ins.brand
    if b == 'LIC':
        return nz_digits(9)
    if b in ('HDFC ERGO',):
        return pick([f'2311{digits(16)}', f'{nz_digits(4)} {digits(4)} {digits(4)} {digits(4)} 000'])
    if b == 'ICICI Lombard':
        return f'{pick(["3001", "4128", "4016"])}/{pick(["MP", "HPP", "FPRT"])}/{nz_digits(9)}/00/000'
    if b == 'Star Health':
        return f'P/{R.randint(100000, 999999)}/01/2027/{digits(6)}'
    if b == 'Niva Bupa':
        return f'3{digits(10)}'
    if b == 'Care Health Insurance':
        return nz_digits(8)
    if b == 'Bajaj General':
        return f'OG-27-{R.randint(1000, 9999)}-{R.randint(1000, 9999)}-{digits(8)}'
    if b == 'Digit Insurance':
        return f'D{digits(9)}'
    if b == 'ACKO':
        return f'BCP{digits(6)}{pick("ABCDEFGH")}{digits(5)}'
    if b in ('New India Assurance', 'United India Insurance',
             'Oriental Insurance', 'National Insurance'):
        return f'{nz_digits(6)}{pick(["31", "34", "48"])}{digits(2)}{digits(8)}'
    if ins.country == 'IN' and ins.lines & {'life_term', 'life_savings'}:
        return pick([nz_digits(8), f'{pick("CU")}{digits(9)}', nz_digits(10)])
    if ins.country == 'IN':
        return pick([nz_digits(10), f'{nz_digits(4)}/{digits(8)}/00/{digits(3)}',
                     f'{pick(["VPC", "HLT", "PCP"])}{digits(10)}'])
    # UAE: some insurers put the line of business in the number.
    pre = {'motor': ['MOT', 'MTR', 'PMV'], 'health': ['HLT', 'MED', 'IHP'],
           'home': ['HOM', 'HHC'], 'travel': ['TRV', 'TVL']}.get(line)
    forms = [f'P/{pick(["01", "10", "31"])}/2026/{digits(6)}',
             f'{nz_digits(2)}-{nz_digits(2)}-{digits(6)}-{digits(2)}',
             f'{pick(["AE", "DU"])}{nz_digits(9)}']
    if pre:
        forms += [f'{pick(pre)}/{pick(["DXB", "AUH", "SHJ"])}/2026/{nz_digits(6)}',
                  f'{pick(pre)}-{nz_digits(8)}']
    return pick(forms)


FOOT_IN_GEN = [
    '{name}. IRDAI Reg. No. {irdai}. CIN: U66{cin}MH20{yy}PLC{c6}. Registered '
    'office: {city}. Toll free: 1800 {t1} {t2}. Trade logo displayed above '
    'belongs to the respective owners and is used by the company under licence.',
    'This is an auto-generated mail. Please do not reply to this mail.\n'
    '{name} | IRDAI Registration No. {irdai} | CIN U66{cin}DL20{yy}PLC{c6}\n'
    'For more details on risk factors, terms and conditions, please read the '
    'sales brochure carefully before concluding a sale.',
    'Disclaimer: This e-mail and any files transmitted with it are confidential '
    'and intended solely for the addressee. If you have received this e-mail in '
    'error please delete it.\n{name}, IRDAI Regn. No. {irdai}.',
]
FOOT_IN_LIFE = [
    '{name}. IRDAI Regn. No. {irdai}. CIN: L66{cin}MH20{yy}PLC{c6}. Insurance is '
    'the subject matter of solicitation. For more details on risk factors, '
    'terms and conditions please read the sales brochure carefully before '
    'concluding the sale. Tax benefits are subject to changes in tax laws.',
    'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS/FRAUDULENT OFFERS. IRDAI is '
    'not involved in activities like selling insurance policies, announcing '
    'bonus or investment of premiums. Public receiving such phone calls are '
    'requested to lodge a police complaint.\n{name} (IRDAI Regn. No. {irdai})',
]
FOOT_AE = [
    '{name} is licensed by the Central Bank of the UAE, Registration No. {irdai}. '
    'P.O. Box {pobox}, {area}. This is a system generated e-mail; please do not '
    'reply.',
    'Disclaimer: The information contained in this email is confidential and '
    'may be legally privileged. {name}, subject to the provisions of Federal '
    'Law No. (48) of 2023 Regulating Insurance Activities. Reg. No. {irdai}.',
    'Call us on 800 {t1}{t2} | WhatsApp +971 4 {t1} {t2}\n{name}\nP.O. Box {pobox}, '
    '{area}, United Arab Emirates.',
]


def footer(ins, life=False):
    pool = FOOT_AE if ins.country == 'AE' else (FOOT_IN_LIFE if life else FOOT_IN_GEN)
    return pick(pool).format(
        name=ins.name, irdai=R.randint(100, 199), cin=digits(4),
        yy=f'{R.randint(0, 20):02d}', c6=digits(6),
        city=pick(IN_CITIES), t1=digits(3), t2=digits(4),
        pobox=R.randint(1000, 99999), area=pick(AE_AREAS).split(',')[-1].strip())


def signoff(ins, country):
    return pick([f'Warm regards,\nTeam {ins.brand}',
                 f'Regards,\nCustomer Service\n{ins.name}',
                 f'Thank you,\n{ins.brand} Customer Care',
                 f'Sincerely,\nPolicy Servicing Team\n{ins.brand}',
                 f'Best regards,\n{ins.brand}',
                 f'Yours faithfully,\nFor {ins.name}\nAuthorised Signatory'])


# ---------------------------------------------------------------- registry
INS = []
DEP = []


def E(kind, ins, cur=None, **kw):
    e = {'kind': kind, 'insurer': ins.name, 'insurer_aliases': ins.aliases}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    if cur and any(k in e for k in ('premium_minor', 'sum_insured_minor',
                                    'claim_amount_minor')):
        e['currency'] = cur
    return e


def add_ins(source, country, tags, frm, subject, body, received, expect):
    INS.append({'source': source, 'country': country, 'tags': tags,
                'from': frm, 'subject': subject, 'body': body.strip() + '\n',
                'received_at': received, 'expect': expect})


def add_dep(source, country, tags, frm, subject, body, received, expect):
    DEP.append({'source': source, 'country': country, 'tags': tags,
                'from': frm, 'subject': subject, 'body': body.strip() + '\n',
                'received_at': received, 'expect': expect})


def kv(rows, sep=None, width=None):
    """Key/value block the way HTML tables come out as text."""
    sep = sep if sep is not None else pick([': ', ' : ', '\t', ' - ', ': '])
    if width is None:
        width = pick([0, 0, 22, 26])
    out = []
    for k, v in rows:
        if width and sep != '\t':
            out.append(f'{k.ljust(width)}{sep}{v}')
        else:
            out.append(f'{k}{sep}{v}')
    return '\n'.join(out)


# ================================================================ insurance
# ---------------------------------------------------------------- renewal due
def r_in_motor(tags_extra=()):
    ins = pick(insurers('IN', 'motor'))
    rd, ra = recv('IN')
    due = add_days(rd, R.randint(6, 40))
    name = person('IN')
    pol = polno(ins)
    car, plate = pick(CARS_IN), in_plate()
    prem = rand_minor(5800, 27000)
    idv = R.randint(30, 140) * 1000000
    ncb = pick([20, 25, 35, 45, 50])
    ds = pick(IN_DATE)
    si_label = chance(0.5)
    prod = pick(['Private Car Package Policy', 'Comprehensive Car Insurance',
                 'Private Car Comprehensive Policy', 'Motor Insurance - Private Car'])
    subj = pick([f'Renewal reminder: Your car insurance policy {pol} expires on {fd(due, ds)}',
                 f'{ins.brand} | Your car policy is expiring soon - renew now',
                 f'Policy No. {pol} - Renewal Notice',
                 f'Don\'t lose your {ncb}% NCB! Renew your car insurance before {fd(due, ds)}'])
    rows = [('Policy Number', pol), ('Product', prod), ('Vehicle', car),
            ('Registration No.', plate), ('Policy Expiry Date', fd(due, ds))]
    rows.append(('Sum Insured (IDV)' if si_label else 'IDV', amt(idv, 'INR')))
    rows.append(('No Claim Bonus', f'{ncb}%'))
    rows.append(('Renewal Premium (incl. GST)', amt(prem, 'INR')))
    if chance(0.4):
        R.shuffle(rows)
        extra = ['shuffled_lines']
    else:
        extra = []
    body = f"""{salut(name, 'IN')}

Greetings from {ins.brand}!

Your {prod.lower() if chance(0.5) else 'car insurance policy'} is due for renewal. Renew before the expiry date to stay protected on the road and to keep your No Claim Bonus.

{kv(rows)}

Renewing takes less than 2 minutes on our website or app. If your policy lapses, a vehicle inspection may be needed and your NCB benefit can be lost.

Please ignore this mail if you have already renewed.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('renewal_due', 'IN', ['motor'] + extra + list(tags_extra), sender(ins, 'renewals'),
            subj, body, ra,
            E('renewal_due', ins, 'INR', policy_kind='motor', renews_on=due.isoformat(),
              premium_minor=prem, sum_insured_minor=idv if si_label else None,
              policy_last4=last4(pol)))


HEALTH_PRODUCTS = {
    'HDFC ERGO': ['Optima Secure', 'my:Optima Secure', 'Optima Restore'],
    'ICICI Lombard': ['Elevate', 'Complete Health Insurance'],
    'Tata AIG': ['Medicare Premier', 'Medicare Protect'],
    'Bajaj General': ['Health Guard Gold', 'My Health Care Plan'],
    'Digit Insurance': ['Digit Health Plus', 'Double Wallet Plan'],
    'ACKO': ['Platinum Health Plan', 'Standard Health Plan'],
    'SBI General': ['Arogya Supreme', 'Super Health'],
    'Royal Sundaram': ['Lifeline Supreme', 'Family Plus'],
    'IFFCO-Tokio': ['Health Protector Plus', 'Family Health Protector'],
    'Star Health': ['Star Comprehensive', 'Family Health Optima', 'Super Star', 'Young Star'],
    'Niva Bupa': ['ReAssure 2.0', 'Aspire', 'Health Companion'],
    'Care Health Insurance': ['Care Supreme', 'Care Advantage', 'Care Freedom'],
    'Aditya Birla Health Insurance': ['Activ One Maxx', 'Activ Health Platinum Enhanced', 'Activ Fit'],
    'ManipalCigna': ['ProHealth Prime Advantage', 'ProHealth Select', 'Sarvah Param'],
    'New India Assurance': ['New India Mediclaim Policy', 'Floater Mediclaim'],
    'United India Insurance': ['Individual Health Insurance Policy', 'Family Medicare Policy'],
    'Oriental Insurance': ['Happy Family Floater Policy', 'Individual Mediclaim'],
    'National Insurance': ['National Parivar Mediclaim Plus', 'National Mediclaim Policy'],
}


def health_product(ins):
    return pick(HEALTH_PRODUCTS[ins.brand])


def r_in_health_table():
    ins = pick(insurers('IN', 'health'))
    rd, ra = recv('IN')
    due = add_days(rd, R.randint(10, 45))
    name = person('IN')
    pol = polno(ins)
    si = pick([5, 7, 10, 15, 20, 25, 50]) * 10000000
    prem = rand_minor(9000, 48000)
    prod = health_product(ins)
    ds = pick(IN_DATE)
    words = chance(0.25)
    si_txt = lakh_words(si) if words else amt(si, 'INR', decimals=False)
    pipe = chance(0.5)
    if pipe:
        table = (f'Policy No. | Product | Sum Insured | Expiry Date | Renewal Premium\n'
                 f'{pol} | {prod} | {si_txt} | {fd(due, ds)} | {amt(prem, "INR")}')
    else:
        table = kv([('Policy No.', pol), ('Product', prod), ('Sum Insured', si_txt),
                    ('Policy Expiry Date', fd(due, ds)),
                    ('Renewal Premium (incl. of GST)', amt(prem, 'INR'))])
    members = ', '.join(R.sample(['Self', 'Spouse', 'Son', 'Daughter', 'Father', 'Mother'],
                                 R.randint(1, 4)))
    subj = pick([f'{ins.brand}: Renewal due for Policy No. {pol}',
                 f'Your health insurance renewal is due on {fd(due, ds)}',
                 'Renew your health insurance policy today',
                 f'Renewal Notice - {prod} - {pol}'])
    body = f"""{salut(name, 'IN')}

Thank you for choosing {ins.brand} to protect your family's health. Your health insurance policy is due for renewal. Here are your renewal details:

{table}

Members covered: {members}
{pick(['Premium is inclusive of GST @18%.', 'Premium shown includes applicable taxes.', 'GST at 18% is included in the premium above.'])}

Why renew on time?
- Continuity benefits on waiting periods for pre-existing diseases
- Cumulative bonus earned on claim-free years
- Tax benefit under Section 80D of the Income Tax Act

You can renew in a few clicks on our website, our mobile app, or by replying RENEW on WhatsApp. A grace period of 30 days is available after expiry, but claims during the grace period are not payable.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('renewal_due', 'IN', ['health'] + (['sum_insured_words'] if words else []) +
            (['pipe_table'] if pipe else []), sender(ins), subj, body, ra,
            E('renewal_due', ins, 'INR', policy_kind='health', renews_on=due.isoformat(),
              premium_minor=prem, sum_insured_minor=si, policy_last4=last4(pol)))


LIFE_TERM_PLANS = {
    'HDFC Life': 'Click 2 Protect Supreme', 'SBI Life': 'eShield Next',
    'ICICI Prudential Life': 'iProtect Smart', 'Axis Max Life': 'Smart Secure Plus',
    'Tata AIA': 'Sampoorna Raksha Promise', 'Kotak Life': 'e-Term',
    'PNB MetLife': 'Mera Term Plan Plus', 'LIC': "Tech Term (Plan 954)"}
LIFE_SAV_PLANS = {
    'HDFC Life': 'Sanchay Plus', 'SBI Life': 'Smart Platina Assure',
    'ICICI Prudential Life': 'GIFT Pro', 'Axis Max Life': 'Smart Wealth Plan',
    'Tata AIA': 'Fortune Guarantee Plus', 'Kotak Life': 'Guaranteed Fortune Builder',
    'PNB MetLife': 'Guaranteed Future Plan', 'LIC': "Jeevan Labh (Plan 936)"}


def life_plan(ins, term):
    plan = (LIFE_TERM_PLANS if term else LIFE_SAV_PLANS)[ins.brand]
    named = chance(0.6)
    if term:
        word = pick(['term insurance plan', 'term plan', 'term life insurance policy'])
    else:
        word = pick(['savings plan', 'endowment plan', 'guaranteed savings plan',
                     'savings insurance plan'])
    return plan, (word if named else None)


def r_in_life_due():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines
                and i.brand != 'LIC'])
    rd, ra = recv('IN')
    due = add_days(rd, R.randint(7, 30))
    name = person('IN')
    pol = polno(ins)
    term = chance(0.5)
    plan, word = life_plan(ins, term)
    prem = rand_minor(11000, 42000) if term else rand_minor(48000, 200000, paise=False)
    sa = (pick([50, 75, 100, 150, 200]) * 10000000) if term else prem * pick([10, 11, 12])
    show_sa = chance(0.5)
    ds = pick(IN_DATE)
    mode = pick(['Annual', 'Yearly', 'Half-Yearly', 'Annual'])
    rows = [('Policy number', pol), ('Plan name', f'{ins.brand} {plan}'),
            ('Premium amount', amt(prem, 'INR')), ('Premium due date', fd(due, ds)),
            ('Payment frequency', mode)]
    if show_sa:
        rows.insert(2, ('Sum assured', amt(sa, 'INR', decimals=False)))
    what = f'your {word}' if word else 'your policy'
    subj = pick([f'Premium due reminder for your policy {pol}',
                 f'{ins.brand}: Your renewal premium is due on {fd(due, ds)}',
                 'Gentle reminder: Renewal premium due', 'Keep your family protected - premium due soon'])
    body = f"""{salut(name, 'IN')}

This is a gentle reminder that the renewal premium for {what} is due. Paying on time keeps your cover in force{' and your guaranteed benefits intact' if not term else ''}.

{kv(rows)}

You can pay through our website, the {ins.brand} app, UPI, or by setting up auto debit (e-NACH/standing instruction) so you never miss a due date. If you have already paid, please ignore this message.

Premiums paid may be eligible for deduction under Section 80C of the Income Tax Act, 1961, subject to conditions.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('renewal_due', 'IN', ['life', 'term' if term else 'savings'], sender(ins), subj,
            body, ra,
            E('renewal_due', ins, 'INR',
              policy_kind=('life_term' if term else 'life_savings') if word else None,
              renews_on=due.isoformat(), premium_minor=prem,
              sum_insured_minor=sa if show_sa else None, policy_last4=last4(pol)))


def r_lic(multi=False):
    ins = ins_by('LIC')
    rd, ra = recv('IN')
    due = add_days(rd, R.randint(5, 35))
    name = person('IN')
    pol = polno(ins)
    prem = rand_minor(4000, 60000)
    sms = not multi and chance(0.5)
    if sms:
        ds = pick(['slash', 'dash', 'dmon_up'])
        subj = pick(['LIC Premium Due', f'Premium Due - Policy {pol}', 'Reminder from LIC'])
        body = pick([
            f'Dear Customer, Premium of Rs {prem // 100}.{prem % 100:02d} under Policy No. {pol} is due on {fd(due, ds)}. Please pay through LIC website/ LIC Digital app/ authorised collection centres. Ignore if paid. -LIC of India',
            f'LIC: Prem Rs.{prem // 100}.{prem % 100:02d} for Pol {pol} due {fd(due, ds)}. Pay online at licindia.in. Ignore if already paid.',
        ])
        tags = ['sms_style']
        e = E('renewal_due', ins, 'INR', renews_on=due.isoformat(), premium_minor=prem,
              policy_last4=last4(pol))
    else:
        ds = pick(['slash', 'dash'])
        mode = pick(['YLY', 'HLY', 'QLY'])
        planno = pick(['914-21', '936-16', '945-20', '954-30', '915-25'])
        rows = [f'{pol}   {planno}   {mode}   {fd(due, ds)}   {prem // 100}.{prem % 100:02d}']
        if multi:
            pol2 = polno(ins)
            due2 = add_days(due, R.randint(10, 60))
            prem2 = rand_minor(4000, 40000)
            rows.append(f'{pol2}   {pick(["936-16", "914-15"])}   {pick(["YLY", "HLY"])}   {fd(due2, ds)}   {prem2 // 100}.{prem2 % 100:02d}')
        subj = 'Premium Due Intimation'
        body = f"""Dear Policyholder,
{name.upper()}

The details of premium(s) falling due under your policy(ies) are given below. Kindly arrange to pay the premium on or before the due date to keep the policy in force. You may pay online at www.licindia.in or at any of our branch offices.

Policy No.   Plan-Term   Mode   Due Date (FUP)   Premium (Rs.)
{chr(10).join(rows)}

Late fee will be charged if the premium is paid after the days of grace. Please ignore if already paid.

Branch Manager
Branch Office {R.randint(100, 999)}{pick(['A', 'B', 'D', ''])}, {pick(IN_CITIES)}
Life Insurance Corporation of India

This is a computer generated intimation and does not require signature."""
        tags = ['table'] + (['multi_policy'] if multi else [])
        e = E('renewal_due', ins, 'INR', renews_on=due.isoformat(), premium_minor=prem,
              policy_last4=last4(pol))
    add_ins('renewal_due', 'IN', ['life'] + tags,
            pick(['LIC of India <noreply@licindia.com>', 'LIC <premiumnotice@licindia.com>']),
            subj, body, ra, e)


def r_life_grace():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines])
    rd, ra = recv('IN')
    due = add_days(rd, -R.randint(5, 20))
    grace_end = add_days(due, 30)
    name = person('IN')
    pol = polno(ins)
    prem = rand_minor(9000, 90000)
    ds = pick(IN_DATE)
    subj = pick([f'Grace period ending: premium for policy {pol} is still unpaid',
                 'Your policy is in the grace period', 'Action needed: premium overdue'])
    body = f"""{salut(name, 'IN')}

We have not yet received the premium of {amt(prem, 'INR')} that was due on {fd(due, ds)} for policy number {pol}.

Your policy is currently in the grace period, which ends on {fd(grace_end, ds)}. Your life cover continues during the grace period. If the premium is not received by then, the policy will lapse and the benefits will stop.

Pay now using net banking, UPI, debit or credit card on our website. For help, call our customer service or visit your nearest branch.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('renewal_due', 'IN', ['life', 'grace'], sender(ins), subj, body, ra,
            E('renewal_due', ins, 'INR', renews_on=due.isoformat(), premium_minor=prem,
              policy_last4=last4(pol)))


def r_ae_motor():
    ins = pick(insurers('AE', 'motor'))
    rd, ra = recv('AE')
    due = add_days(rd, R.randint(7, 30))
    name = person('AE')
    pol = polno(ins, 'motor')
    car = pick(CARS_AE)
    year = R.randint(2019, 2025)
    prem = rand_minor(1150, 4800)
    value = R.randint(25, 240) * 100000
    si_label = chance(0.5)
    takaful = 'takaful' in ins.lines
    pword = 'contribution' if takaful else 'premium'
    ds = pick(AE_DATE)
    repair = pick(['Agency repair', 'Non-agency (premium garage) repair', 'Garage repair'])
    rows = [('Policy No', pol), ('Vehicle', f'{year} {car}'), ('Plate No', ae_plate()),
            ('Cover', f'Comprehensive - {repair}'),
            ('Sum Insured' if si_label else 'Vehicle value', amt(value, 'AED')),
            ('Expiry date', fd(due, ds)),
            (f'Renewal {pword} (incl. 5% VAT)', amt(prem, 'AED'))]
    subj = pick([f'Motor Insurance Renewal - Policy {pol}',
                 f'Your {ins.brand} motor {"takaful" if takaful else "insurance"} expires on {fd(due, ds)}',
                 'Time to renew your car insurance', f'Renewal terms for your vehicle {pol}'])
    body = f"""{salut(name, 'AE')}

Your motor {'takaful certificate' if takaful else 'insurance policy'} with {ins.brand} will expire on {fd(due, ds)}. We are pleased to offer you the following renewal terms:

{kv(rows)}

Benefits include roadside assistance, personal accident cover for driver and passengers, and Oman extension (on request).

To renew, reply to this email, call us, or renew online. A valid insurance policy is required for vehicle registration renewal and driving in the UAE. Renewal terms are valid until the expiry date and are subject to no claims being reported before renewal.

{signoff(ins, 'AE')}

{footer(ins)}"""
    add_ins('renewal_due', 'AE', ['motor'] + (['takaful', 'contribution'] if takaful else []),
            sender(ins, 'motor.renewals'), subj, body, ra,
            E('renewal_due', ins, 'AED', policy_kind='motor', renews_on=due.isoformat(),
              premium_minor=prem, sum_insured_minor=value if si_label else None,
              policy_last4=last4(pol)))


def r_ae_health():
    ins = pick(insurers('AE', 'health'))
    rd, ra = recv('AE')
    due = add_days(rd, R.randint(10, 40))
    name = person('AE')
    pol = polno(ins, 'health')
    ds = pick(AE_DATE)
    fam = name.split()[-1]
    members = [('Principal', name.split()[0])] + R.sample(
        [('Spouse', f'{pick(FIRST_AE)} {fam}'), ('Child', f'{pick(FIRST_AE)} {fam}'),
         ('Child', f'{pick(FIRST_AE)} {fam}')], R.randint(0, 2))
    per = [rand_minor(2800, 9800) for _ in members]
    tot = sum(per)
    plan = pick(['Enhanced Plan', 'Silver Network', 'Comprehensive Gold', 'Essential Plus',
                 'Premier Care'])
    lines = '\n'.join(f'{rel:<10} {who:<22} {amt(p, "AED", "AED ", True)}'
                      for (rel, who), p in zip(members, per))
    subj = pick([f'Health insurance renewal - {pol}', 'Your medical insurance is due for renewal',
                 f'Renewal quotation for policy {pol}'])
    body = f"""{salut(name, 'AE')}

Your individual health insurance policy ({plan}) is due to expire on {fd(due, ds)}. Please find your renewal quotation below.

Policy number: {pol}
Member premium breakdown:
{lines}
Total renewal premium (incl. VAT): {amt(tot, 'AED', 'AED ', True)}

Please renew before expiry to avoid a gap in cover. In line with the health insurance law, a lapse in cover may lead to fines and new waiting periods for pre-existing conditions.

{signoff(ins, 'AE')}

{footer(ins)}"""
    add_ins('renewal_due', 'AE', ['health', 'member_breakdown'], sender(ins), subj, body, ra,
            E('renewal_due', ins, 'AED', policy_kind='health', renews_on=due.isoformat(),
              premium_minor=tot, policy_last4=last4(pol)))


def r_ae_home_bank():
    ins = pick(insurers('AE', 'home'))
    bank = pick(['Emirates NBD', 'ADCB', 'Mashreq', 'RAKBANK', 'FAB'])
    rd, ra = recv('AE')
    due = add_days(rd, R.randint(10, 35))
    name = person('AE')
    pol = polno(ins, 'home')
    prem = rand_minor(380, 1900)
    si = R.randint(10, 60) * 1000000
    ds = pick(AE_DATE)
    subj = pick(['Your Home Insurance is due for renewal', f'{bank} Home Insurance - renewal reminder'])
    body = f"""{salut(name, 'AE')}

Your home contents insurance, arranged through {bank} and underwritten by {ins.name}, is due for renewal on {fd(due, ds)}.

Policy number: {pol}
Property: {pick(['Apartment', 'Villa', 'Townhouse'])}, {pick(AE_AREAS)}
Contents sum insured: {amt(si, 'AED')}
Annual premium: {amt(prem, 'AED')} (VAT inclusive)

If you pay by {bank} credit card or account, the renewal premium will be collected automatically on the renewal date. If your details have changed, please contact us before the renewal date.

{bank} acts as an insurance agent for {ins.name}. Insurance products are not bank deposits and are not guaranteed by {bank}.

Regards,
{bank} Bancassurance"""
    add_ins('renewal_due', 'AE', ['home', 'bank_agent'],
            f'{bank} <bancassurance@{bank.lower().replace(" ", "")}.ae>', subj, body, ra,
            E('renewal_due', ins, 'AED', policy_kind='home', renews_on=due.isoformat(),
              premium_minor=prem, sum_insured_minor=si, policy_last4=last4(pol)))


def r_broker():
    india = chance(0.5)
    if india:
        line = pick(['motor', 'health'])
        ins = pick(insurers('IN', line))
        broker, bdom = pick([('Policybazaar', 'policybazaar.com'), ('Turtlemint', 'turtlemint.com'),
                             ('InsuranceDekho', 'insurancedekho.com')])
        rd, ra = recv('IN')
        cur, ds = 'INR', pick(IN_DATE)
        prem = rand_minor(6000, 30000)
        others = [(i.brand, prem + R.randint(-2500, 3500) * 100) for i in
                  R.sample([x for x in insurers('IN', line) if x is not ins], 2)]
    else:
        line = pick(['motor'])
        ins = pick(insurers('AE', line))
        broker, bdom = pick([('InsuranceMarket.ae', 'insurancemarket.ae'),
                             ('Yallacompare', 'yallacompare.com')])
        rd, ra = recv('AE')
        cur, ds = 'AED', pick(AE_DATE)
        prem = rand_minor(1100, 4200)
        others = [(i.brand, prem + R.randint(-300, 500) * 100) for i in
                  R.sample([x for x in insurers('AE', line) if x is not ins], 2)]
    due = add_days(rd, R.randint(5, 30))
    name = person('IN' if india else 'AE')
    pol = polno(ins, line)
    word = 'car insurance' if line == 'motor' else 'health insurance'
    alt = '\n'.join(f'- {b}: {amt(p, cur)}' for b, p in others)
    subj = pick([f'Your {ins.brand} {word} expires on {fd(due, ds)}',
                 f'Renewal due: {ins.brand} policy {pol}'])
    body = f"""{salut(name, 'IN' if india else 'AE')}

Your {ins.brand} {word} policy ({pol}) bought through {broker} expires on {fd(due, ds)}.

Renew with {ins.brand}: {amt(prem, cur)} {'(incl. GST)' if india else '(incl. VAT)'}

Or compare other plans for the same cover:
{alt}

Renewing before expiry keeps your benefits and avoids inspection. Our advisors are available 7 days a week if you want help choosing.

Team {broker}
{broker} is a licensed insurance broker. Insurance is the subject matter of solicitation."""
    add_ins('renewal_due', 'IN' if india else 'AE', [line, 'broker', 'alternatives_listed'],
            f'{broker} <renewals@{bdom}>', subj, body, ra,
            E('renewal_due', ins, cur, policy_kind=line, renews_on=due.isoformat(),
              premium_minor=prem, policy_last4=last4(pol)))


def r_lapse_revival():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines])
    rd, ra = recv('IN')
    unpaid = add_days(rd, -R.randint(40, 200))
    name = person('IN')
    pol = polno(ins)
    term = chance(0.5)
    plan, word = life_plan(ins, term)
    prem = rand_minor(8000, 60000)
    ds = pick(IN_DATE)
    subj = pick([f'Your policy {pol} has lapsed - revive it today',
                 'Important: Policy status changed to Lapsed', 'Revive your lapsed policy'])
    body = f"""{salut(name, 'IN')}

We regret to inform you that your {word or 'policy'} {ins.brand} {plan}, policy number {pol}, has lapsed as the premium of {amt(prem, 'INR')} due on {fd(unpaid, ds)} was not received within the grace period.

While the policy is lapsed, the life cover is not in force.

Good news: you can revive your policy within five years from the date of the first unpaid premium by paying all outstanding premiums with interest, subject to our underwriting rules. You may need to submit a declaration of good health.

To revive, visit our website or contact your nearest branch.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('renewal_due', 'IN', ['life', 'lapse_revival'], sender(ins), subj, body, ra,
            E('renewal_due', ins, None, kind_alt='policy_ended',
              policy_kind=('life_term' if term else 'life_savings') if word else None,
              policy_last4=last4(pol)))


def r_psu_letter():
    ins = pick([i for i in INSURERS if i.brand in ('New India Assurance', 'United India Insurance',
                                                     'Oriental Insurance', 'National Insurance')])
    rd, ra = recv('IN')
    exp = add_days(rd, R.randint(10, 40))
    start = add_days(add_years(exp, -1), 1)
    name = person('IN')
    pol = polno(ins)
    si = pick([3, 5, 10]) * 10000000
    prem = rand_minor(7000, 26000)
    ds = pick(['slash', 'dash', 'dot'])
    subj = pick(['RENEWAL NOTICE', f'Renewal Notice - Mediclaim Policy No {pol}'])
    body = f"""{ins.name.upper()}
(A Government of India Undertaking)
Divisional Office {R.randint(1, 30)}, {pick(IN_CITIES)}

RENEWAL NOTICE

To,
{name}
{pick(IN_CITIES)}

Policy No: {pol}
Product: {pick(['Mediclaim Policy 2019', 'Family Medicare Policy', 'Individual Health Insurance Policy', 'Young Star Policy'])}
Period of Insurance: {fd(start, ds)} to {fd(exp, ds)}
Sum Insured: Rs. {group_in(si // 100)}/-
Premium payable for renewal: Rs. {group_in(prem // 100)}.{prem % 100:02d} (inclusive of GST)

Dear Sir/Madam,
Your above health insurance policy expires on {fd(exp, ds)}. Please renew on or before the expiry date to enjoy continuity benefits. Renewal can be done online through our customer portal or at the issuing office. Please quote the policy number in all correspondence.

Divisional Manager

Note: This is a computer generated notice. Premium is subject to change if there is any change in age band or sum insured."""
    add_ins('renewal_due', 'IN', ['health', 'psu', 'legal_letter'], sender(ins, 'do'), subj, body, ra,
            E('renewal_due', ins, 'INR', policy_kind='health', renews_on=exp.isoformat(),
              premium_minor=prem, sum_insured_minor=si, policy_last4=last4(pol)))


def r_ae_travel_annual():
    ins = pick(insurers('AE', 'travel'))
    rd, ra = recv('AE')
    due = add_days(rd, R.randint(7, 30))
    name = person('AE')
    pol = polno(ins, 'travel')
    prem = rand_minor(280, 950)
    ds = pick(AE_DATE)
    subj = pick(['Your annual travel insurance is expiring', f'Renew your travel cover - {pol}'])
    body = f"""{salut(name, 'AE')}

Your annual multi-trip travel insurance ({pick(['Worldwide excluding USA & Canada', 'Worldwide', 'Schengen + GCC'])}) ends on {fd(due, ds)}.

Policy number: {pol}
Medical expenses limit: {amt(pick([50000, 100000, 250000]) * 100, 'USD', decimals=False)}
Renewal premium: {amt(prem, 'AED')} including VAT

Renew now so you are covered on every trip next year, including trip cancellation, lost baggage and emergency medical expenses.

{signoff(ins, 'AE')}

{footer(ins)}"""
    add_ins('renewal_due', 'AE', ['travel', 'two_currencies'], sender(ins), subj, body, ra,
            E('renewal_due', ins, 'AED', policy_kind='travel', renews_on=due.isoformat(),
              premium_minor=prem, policy_last4=last4(pol)))


def r_yearless():
    ins = pick(insurers('IN', 'motor'))
    rd, ra = recv('IN', D(2026, 12, 8), D(2026, 12, 22))
    due = D(2027, 1, R.randint(2, 20))
    pol = polno(ins)
    prem = rand_minor(4500, 15000)
    plate = in_plate()
    subj = pick([f'Your bike/car policy expires on {ordinal(due.day)} Jan', 'Renewal reminder'])
    body = pick([
        f'Hi, your {ins.brand} car insurance (policy {pol}) for {plate} expires on {ordinal(due.day)} Jan. Renew now at {amt(prem, "INR")} and keep your NCB. Ignore if renewed.',
        f'Dear customer, your car insurance policy {pol} ({plate}) expires on {due.day:02d} Jan. Renewal premium {amt(prem, "INR")}. Renew today on the {ins.brand} app to stay covered.\n- {ins.brand}',
    ])
    add_ins('renewal_due', 'IN', ['motor', 'yearless_date', 'very_short'], sender(ins, 'alerts'),
            subj, body, ra,
            E('renewal_due', ins, 'INR', policy_kind='motor', renews_on=due.isoformat(),
              premium_minor=prem, policy_last4=last4(pol)))


# ---------------------------------------------------------------- premium paid
def p_in_health_receipt():
    ins = pick(insurers('IN', 'health'))
    rd, ra = recv('IN')
    paid = add_days(rd, -R.randint(0, 2))
    name = person('IN')
    pol = polno(ins)
    prem = rand_minor(8000, 52000)
    ds = pick(IN_DATE)
    mode = pick(['UPI', 'Net Banking', 'Credit Card', 'Debit Card', 'Auto debit (e-Mandate)'])
    rows = [('Receipt No.', f'R{digits(11)}'), ('Receipt Date', fd(paid, ds)),
            ('Policy No.', pol), ('Proposer Name', name),
            ('Amount Received', amt(prem, 'INR')), ('Payment Mode', mode),
            ('Transaction Ref.', digits(12))]
    subj = pick([f'Premium Receipt - Policy No. {pol}', 'Payment received - thank you',
                 f'{ins.brand}: Premium receipt for your health insurance policy'])
    body = f"""{salut(name, 'IN')}

Thank you for your payment. We have received the premium towards your health insurance policy. Your receipt details are below.

PREMIUM RECEIPT
{kv(rows)}

Your renewed policy document will be sent to you separately{', usually within 24 hours' if chance(0.5) else ''}. Please keep this receipt for your records and for claiming tax benefit under Section 80D.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('premium_paid', 'IN', ['health', 'receipt'], sender(ins, 'receipts'), subj, body, ra,
            E('premium_paid', ins, 'INR', policy_kind='health', paid_on=paid.isoformat(),
              premium_minor=prem, policy_last4=last4(pol)))


def p_lic_receipt():
    ins = ins_by('LIC')
    rd, ra = recv('IN')
    paid = add_days(rd, -R.randint(0, 3))
    nxt = add_months(paid, pick([6, 12, 3]))
    name = person('IN')
    pol = polno(ins)
    prem = rand_minor(3500, 48000)
    late = False
    gst = round_minor(prem * 0.0225, 1)
    tot = prem + gst
    ds = pick(['slash', 'dash'])
    show_next = chance(0.7)
    body = f"""Dear {name},

Thank you for making the payment of premium online. The details are given below:

Policy Number: {pol}
Name of the Policyholder: {name.upper()}
Transaction Date: {fd(paid, ds)}
Instalment Premium: Rs. {prem // 100}.{prem % 100:02d}
GST: Rs. {gst // 100}.{gst % 100:02d}
Total Amount Paid: Rs. {tot // 100}.{tot % 100:02d}
{'Late Fee: Rs. 0.00' if not late else 'Late Fee: Rs. ' + str(R.randint(20, 200)) + '.00'}
{('Next Due Date (FUP): ' + fd(nxt, ds)) if show_next else ''}

The premium receipt can be downloaded from the customer portal. This is an electronically generated acknowledgement and does not need signature.

Life Insurance Corporation of India"""
    if late:
        # Total paid then includes the late fee; keep the instalment + GST as premium.
        pass
    add_ins('premium_paid', 'IN', ['life', 'gst_split'] + (['late_fee'] if late else []),
            'LIC of India <ebiz@licindia.com>',
            pick(['Premium Payment Acknowledgement', f'LIC: Premium received for policy {pol}']),
            body, ra,
            E('premium_paid', ins, 'INR', paid_on=paid.isoformat(), premium_minor=tot,
              renews_on=nxt.isoformat() if show_next else None, policy_last4=last4(pol)))


def p_life_autodebit():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines
                and i.brand != 'LIC'])
    rd, ra = recv('IN')
    paid = add_days(rd, -R.randint(0, 1))
    nxt = add_months(paid, pick([12, 1, 6]))
    name = person('IN')
    pol = polno(ins)
    term = chance(0.5)
    plan, word = life_plan(ins, term)
    prem = rand_minor(1200, 6000) if chance(0.3) else rand_minor(12000, 90000)
    ds = pick(IN_DATE)
    subj = pick([f'Premium received for policy {pol}', 'Thank you! Your premium has been paid',
                 'Auto debit successful'])
    body = f"""{salut(name, 'IN')}

Thank you! We have successfully received your renewal premium of {amt(prem, 'INR')} for policy number {pol} ({ins.brand} {plan}) on {fd(paid, ds)} through {pick(['e-NACH auto debit', 'standing instruction on your credit card', 'UPI AutoPay'])}.

Your next premium is due on {fd(nxt, ds)}.
{('Your ' + word + ' continues to keep your loved ones financially secure.') if word else ''}

The premium paid certificate is available on our customer portal under Policy Services > Download Documents.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('premium_paid', 'IN', ['life', 'auto_debit', 'next_due'], sender(ins), subj, body, ra,
            E('premium_paid', ins, 'INR',
              policy_kind=('life_term' if term else 'life_savings') if word else None,
              paid_on=paid.isoformat(), premium_minor=prem, renews_on=nxt.isoformat(),
              policy_last4=last4(pol)))


def p_ae_motor_online():
    ins = pick(insurers('AE', 'motor'))
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins, 'motor')
    net = rand_minor(1000, 4200, paise=False)
    vat = net * 5 // 100
    tot = net + vat
    ds = pick(AE_DATE)
    card = digits(4)
    takaful = 'takaful' in ins.lines
    body = f"""{salut(name, 'AE')}

Your payment was successful. Thank you for renewing your motor {'takaful' if takaful else 'insurance'} with {ins.brand}.

Payment receipt
Date: {fd(rd, ds)}
Policy number: {pol}
Description: Motor {'Takaful' if takaful else 'Insurance'} Renewal - Comprehensive
{'Contribution' if takaful else 'Premium'}: {amt(net, 'AED', 'AED ', True)}
VAT (5%): {amt(vat, 'AED', 'AED ', True)}
Total paid: {amt(tot, 'AED', 'AED ', True)}
Paid by: Visa card ending {card}
Authorisation code: {digits(6)}

Your policy documents and motor certificate will be emailed separately and will also be available in the app. The policy is now updated with the RTA/MOI system.

{signoff(ins, 'AE')}

{footer(ins)}"""
    add_ins('premium_paid', 'AE', ['motor', 'vat_total'] + (['takaful'] if takaful else []),
            sender(ins, 'payments'), pick(['Payment confirmation', f'Payment received - {pol}',
                                           'Your receipt from ' + ins.brand]),
            body, ra,
            E('premium_paid', ins, 'AED', policy_kind='motor', paid_on=rd.isoformat(),
              premium_minor=tot, policy_last4=last4(pol)))


def p_takaful_receipt():
    ins = pick([i for i in INSURERS if 'takaful' in i.lines])
    rd, ra = recv('AE')
    paid = add_days(rd, -R.randint(0, 2))
    name = person('AE')
    pol = polno(ins)
    ds = pick(AE_DATE)
    line = pick([l for l in ('motor', 'health', 'home') if l in ins.lines])
    contrib = {'motor': rand_minor(900, 4500), 'health': rand_minor(2500, 9500),
               'home': rand_minor(350, 1500)}[line]
    pol = polno(ins, line)
    lw = {'motor': 'Motor Takaful', 'health': 'Health Takaful', 'home': 'Home Takaful'}[line]
    body = f"""Assalamu Alaikum {name},

We acknowledge with thanks the receipt of your takaful contribution.

Receipt number: RCT-{digits(8)}
Certificate number: {pol}
Plan: {lw}
Contribution received: {amt(contrib, 'AED')}
Date received: {fd(paid, ds)}
Payment method: {pick(['Bank transfer', 'Card', 'Cheque', 'Direct debit'])}

Your contribution is managed in line with Shari'a principles under the Wakala model. Any surplus in the participants' fund may be distributed as decided by the Board and approved by the Shari'a Supervisory Board.

Jazakum Allahu khairan,
{ins.brand}

{footer(ins)}"""
    add_ins('premium_paid', 'AE', [line, 'takaful', 'contribution'], sender(ins), 
            pick(['Contribution receipt', f'Receipt for certificate {pol}', 'Thank you for your contribution']),
            body, ra,
            E('premium_paid', ins, 'AED', policy_kind=line, paid_on=paid.isoformat(),
              premium_minor=contrib, policy_last4=last4(pol)))


def p_health_monthly():
    ins = pick([ins_by(b) for b in ('Niva Bupa', 'Care Health Insurance', 'Star Health',
                                     'Aditya Birla Health Insurance', 'ACKO')])
    rd, ra = recv('IN')
    paid = rd
    name = person('IN')
    pol = polno(ins)
    inst = rand_minor(900, 4200)
    ds = pick(IN_DATE)
    n = R.randint(2, 11)
    body = f"""{salut(name, 'IN')}

Your monthly instalment of {amt(inst, 'INR')} for health insurance policy {pol} has been received on {fd(paid, ds)}. This was instalment {n} of 12.

Your cover continues without any break. The next instalment will be collected automatically through your registered mandate.

Stay healthy!
{ins.brand}"""
    add_ins('premium_paid', 'IN', ['health', 'instalment', 'short'], sender(ins, 'payments'),
            pick(['Instalment received', f'Monthly premium received - {pol}']), body, ra,
            E('premium_paid', ins, 'INR', policy_kind='health', paid_on=paid.isoformat(),
              premium_minor=inst, policy_last4=last4(pol)))


def p_psu_tax_invoice():
    ins = pick([i for i in INSURERS if i.brand in ('New India Assurance', 'United India Insurance',
                                                     'Oriental Insurance')])
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    net = rand_minor(6000, 30000, paise=False)
    cg = net * 9 // 100
    tot = net + 2 * cg
    ds = pick(['slash', 'dash', 'dot'])
    line = pick(['motor', 'health'])
    prod = 'Private Car Package Policy' if line == 'motor' else 'Floater Mediclaim Policy'
    body = f"""PREMIUM RECEIPT CUM TAX INVOICE

{ins.name}
GSTIN: 27AAACT{digits(4)}{pick('ABCD')}1Z{digits(1)}

Receipt No.: {digits(14)}         Date: {fd(rd, ds)}
Policy No.: {pol}
Insured: {name.upper()}
Product: {prod}

Net Premium              Rs. {group_in(net // 100)}.00
CGST @ 9%                Rs. {group_in(cg // 100)}.{cg % 100:02d}
SGST @ 9%                Rs. {group_in(cg // 100)}.{cg % 100:02d}
Total Premium            Rs. {group_in(tot // 100)}.{tot % 100:02d}

Received with thanks from {name.upper()} the sum of Rupees as above by {pick(['online payment', 'cheque', 'UPI'])} towards premium for the above policy.

This is a computer generated receipt and does not require signature. Subject to realisation of payment."""
    add_ins('premium_paid', 'IN', [line, 'psu', 'gst_split', 'tax_invoice'], sender(ins, 'noreply'),
            pick(['Premium Receipt', f'Receipt for Policy No {pol}']), body, ra,
            E('premium_paid', ins, 'INR', policy_kind=line, paid_on=rd.isoformat(),
              premium_minor=tot, policy_last4=last4(pol)))


def p_ae_life_usd():
    ins = pick([ins_by('Zurich International Life'), ins_by('MetLife')])
    rd, ra = recv('AE')
    paid = add_days(rd, -R.randint(1, 4))
    name = person('AE')
    pol = f'{pick(["ZV", "VP", "ML"])}{nz_digits(7)}'
    prem = pick([150, 200, 250, 300, 500, 750, 1000]) * 100
    ds = pick(AE_DATE)
    sav = chance(0.5)
    body = f"""{salut(name, 'AE')}

Thank you for your regular premium. We confirm that we have received the following payment:

Policy number: {pol}
Plan: {pick(['Vista', 'International Wealth Builder', 'Futura', 'Wealth Accumulator'])}{' savings plan' if sav else ''}
Premium amount: {amt(prem, 'USD', 'USD ', True)}
Payment frequency: Monthly
Date received: {fd(paid, ds)}

Your premium has been allocated to your chosen funds at the next available prices. You can view your plan value at any time on the online portal.

Regards,
Customer Service
{ins.name}

{ins.name} is registered in the UAE with the Insurance Authority. Past performance is not a guide to future returns."""
    add_ins('premium_paid', 'AE', ['life', 'usd'], sender(ins, 'customerservice'),
            pick(['Premium received', 'Payment confirmation for your plan']), body, ra,
            E('premium_paid', ins, 'USD', policy_kind='life_savings' if sav else None,
              paid_on=paid.isoformat(), premium_minor=prem, policy_last4=last4(pol)))


def p_broker_receipt():
    if chance(0.6):
        ins = pick(insurers('IN', pick(['motor', 'health'])))
        broker, bdom, cur, ds, c = 'Policybazaar', 'policybazaar.com', 'INR', pick(IN_DATE), 'IN'
        prem = rand_minor(5500, 34000)
    else:
        ins = pick(insurers('AE', 'motor'))
        broker, bdom, cur, ds, c = 'InsuranceMarket.ae', 'insurancemarket.ae', 'AED', pick(AE_DATE), 'AE'
        prem = rand_minor(900, 3800)
    rd, ra = recv(c)
    name = person(c)
    line = pick(sorted(ins.lines & {'motor', 'health'}))
    ins_line = line
    pol = polno(ins, ins_line)
    word = {'motor': 'car insurance', 'health': 'health insurance'}[line]
    body = f"""{salut(name, c)}

Payment received! Thank you for buying your {word} through {broker}.

Insurer: {ins.name}
Policy number: {pol}
Amount paid: {amt(prem, cur)}
Payment date: {fd(rd, ds)}
Booking ID: {pick(['PB', 'IM'])}{digits(9)}

Your policy has been issued by the insurer and the policy copy is attached. For any changes or claims, our relationship manager is happy to help.

Team {broker}"""
    add_ins('premium_paid', c, [line, 'broker'], f'{broker} <noreply@{bdom}>',
            pick([f'Payment successful for your {ins.brand} policy', 'Payment received - booking confirmed']),
            body, ra,
            E('premium_paid', ins, cur, policy_kind=line, paid_on=rd.isoformat(),
              premium_minor=prem, policy_last4=last4(pol)))


def p_sms_in():
    ins = pick(insurers('IN', 'health') + insurers('IN', 'motor'))
    rd, ra = recv('IN')
    pol = polno(ins)
    prem = rand_minor(3000, 30000)
    body = pick([
        f'Thank you for the payment of Rs.{prem // 100}.{prem % 100:02d} towards policy {pol} on {fd(rd, "dash")}. Policy copy will be sent to your registered email. -{ins.brand}',
        f'Dear Customer, premium of INR {group_in(prem // 100)}.{prem % 100:02d} received for Policy No {pol} on {fd(rd, "slash")}. Thank you. {ins.brand}',
    ])
    add_ins('premium_paid', 'IN', ['sms_style', 'very_short'], sender(ins, 'alerts'),
            pick(['Payment received', 'Premium received', 'Thank you']), body, ra,
            E('premium_paid', ins, 'INR', paid_on=rd.isoformat(), premium_minor=prem,
              policy_last4=last4(pol)))


def p_nri_two_cur():
    ins = pick([i for i in INSURERS if i.country == 'IN' and ('life_term' in i.lines or 'health' in i.lines)])
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins)
    prem = rand_minor(20000, 120000, paise=False)
    rate = R.uniform(23.6, 24.4)
    aed_amt = round_minor(prem / rate, 1)
    ds = pick(IN_DATE)
    body = f"""{salut(name, 'IN')}

We have received your premium payment for policy {pol}.

Premium amount: {amt(prem, 'INR', 'INR ')}
Payment date: {fd(rd, ds)}
Paid using: International credit card ending {digits(4)}
Amount charged by your card issuer: approximately AED {aed_amt // 100:,}.{aed_amt % 100:02d} (the final amount depends on your bank's exchange rate and charges)

As an NRI policyholder, please ensure your overseas address and FATCA details are up to date on the customer portal.

{signoff(ins, 'IN')}

{footer(ins, life='life_term' in ins.lines)}"""
    add_ins('premium_paid', 'AE', ['two_currencies', 'nri'], sender(ins),
            pick(['Premium payment received', f'Receipt: policy {pol}']), body, ra,
            E('premium_paid', ins, 'INR', paid_on=rd.isoformat(), premium_minor=prem,
              policy_last4=last4(pol)))


# ---------------------------------------------------------------- policy issued
def i_in_motor():
    ins = pick(insurers('IN', 'motor'))
    rd, ra = recv('IN')
    start = add_days(rd, R.randint(0, 3))
    end = add_days(add_years(start, 1), -1)
    name = person('IN')
    pol = polno(ins)
    prem = rand_minor(6500, 29000)
    idv = R.randint(30, 150) * 1000000
    ds = pick(IN_DATE)
    label_si = chance(0.5)
    body = f"""{salut(name, 'IN')}

Congratulations! Your car insurance policy is ready. Please find your policy schedule attached.

Policy Number: {pol}
Policy Type: {pick(['Comprehensive', 'Comprehensive with Zero Depreciation', 'Own Damage + Third Party'])}
Policy Period: {fd(start, ds)} {pick(['to', '-', 'till'])} {fd(end, ds)}
Vehicle: {pick(CARS_IN)} ({in_plate()})
{'IDV / Sum Insured' if label_si else 'Insured Declared Value (IDV)'}: {amt(idv, 'INR')}
Total Premium Paid: {amt(prem, 'INR')}
Add-ons: {', '.join(R.sample(['Zero Depreciation', 'Engine Protection', 'Return to Invoice', 'Roadside Assistance', 'Consumables'], 2))}

Keep a digital copy of this policy in DigiLocker or mParivahan; it is valid proof of insurance under the Motor Vehicles Act.

For claims, call our 24x7 helpline or raise a claim in the app.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('policy_issued', 'IN', ['motor', 'new'], sender(ins, 'policy'),
            pick(['Your car insurance policy is here!', f'Policy Issued - {pol}',
                  f'Welcome to {ins.brand}! Your motor policy document']),
            body, ra,
            E('policy_issued', ins, 'INR', policy_kind='motor', start_on=start.isoformat(),
              premium_minor=prem, sum_insured_minor=idv if label_si else None,
              policy_last4=last4(pol)))


def i_in_health_welcome():
    ins = pick(insurers('IN', 'health'))
    rd, ra = recv('IN')
    start = add_days(rd, R.randint(-2, 2))
    end = add_days(add_years(start, pick([1, 1, 2])), -1)
    name = person('IN')
    pol = polno(ins)
    si = pick([5, 10, 15, 25, 50, 100]) * 10000000
    prem = rand_minor(9000, 60000)
    ds = pick(IN_DATE)
    words = chance(0.3)
    body = f"""{salut(name, 'IN')}

Welcome to the {ins.brand} family! Your health insurance policy has been issued. Your welcome kit, policy schedule and health card are attached to this mail.

YOUR POLICY AT A GLANCE
Policy Number      {pol}
Plan               {health_product(ins)}
Policy Start Date  {fd(start, ds)}
Policy End Date    {fd(end, ds)}
Sum Insured        {lakh_words(si) if words else amt(si, 'INR', decimals=False)}
Premium (incl. GST) {amt(prem, 'INR')}
Members insured    {R.randint(1, 4)}

What's next?
1. Download the app and link your policy to access e-cards and cashless claims.
2. Check our network hospital list for cashless treatment.
3. Read the waiting periods in your policy wording.

Free look period: You have 30 days from the date of receipt of the policy document to review the terms. If you are not satisfied, you can return the policy for a refund as per the policy terms.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('policy_issued', 'IN', ['health', 'welcome_kit'] + (['sum_insured_words'] if words else []),
            sender(ins, 'welcome'),
            pick(['Welcome to ' + ins.brand + ' - your policy documents', f'Your policy {pol} is issued']),
            body, ra,
            E('policy_issued', ins, 'INR', policy_kind='health', start_on=start.isoformat(),
              premium_minor=prem, sum_insured_minor=si, policy_last4=last4(pol)))


def i_in_life(term=None):
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines and i.brand != 'LIC'])
    rd, ra = recv('IN')
    start = add_days(rd, -R.randint(1, 6))
    nxt = add_years(start, 1)
    name = person('IN')
    pol = polno(ins)
    term = chance(0.55) if term is None else term
    plan, word = life_plan(ins, term)
    if word is None:
        word = 'term insurance plan' if term else 'savings plan'
    prem = rand_minor(10000, 45000) if term else rand_minor(50000, 250000, paise=False)
    sa = (pick([50, 100, 150, 200]) * 10000000) if term else prem * 10
    ds = pick(IN_DATE)
    pay_term = R.randint(10, 30)
    body = f"""{salut(name, 'IN')}

Thank you for choosing {ins.brand}. We are happy to inform you that your {word} has been issued. Your policy document is attached and is also available in DigiLocker through your e-Insurance Account.

Policy Number: {pol}
Plan: {ins.brand} {plan}
Policy Commencement Date: {fd(start, ds)}
Sum Assured: {amt(sa, 'INR', decimals=False)}
{'Annual' if chance(0.7) else 'Yearly'} Premium: {amt(prem, 'INR')}
Premium Paying Term: {pay_term} years
Next Premium Due Date: {fd(nxt, ds)}
Nominee: {person('IN')}

Free look: If you disagree with any of the terms and conditions, you may return the policy within 30 days of receipt, stating the reasons for your objection.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('policy_issued', 'IN', ['life', 'term' if term else 'savings', 'next_due'], sender(ins, 'welcome'),
            pick([f'Your policy {pol} has been issued', 'Welcome! Your life insurance policy document']),
            body, ra,
            E('policy_issued', ins, 'INR', policy_kind='life_term' if term else 'life_savings',
              start_on=start.isoformat(), premium_minor=prem, sum_insured_minor=sa,
              renews_on=nxt.isoformat(), policy_last4=last4(pol)))


def i_ae_motor_schedule(renewed=False):
    ins = pick(insurers('AE', 'motor'))
    rd, ra = recv('AE')
    start = add_days(rd, R.randint(0, 4))
    end = add_days(add_years(start, 1), -1)
    name = person('AE')
    pol = polno(ins, 'motor')
    si = R.randint(25, 260) * 100000
    net = rand_minor(1100, 4500, paise=False)
    vat = net * 5 // 100
    tot = net + vat
    ds = pick(AE_DATE)
    takaful = 'takaful' in ins.lines
    pw = 'Contribution' if takaful else 'Premium'
    head = ('Your motor policy has been renewed successfully.' if renewed else
            f'Thank you for insuring your vehicle with {ins.brand}.')
    body = f"""{salut(name, 'AE')}

{head} Please find your policy schedule below and the documents attached.

MOTOR {'TAKAFUL CERTIFICATE' if takaful else 'POLICY SCHEDULE'}
{'Renewed policy number' if renewed else 'Policy number'}: {pol}
Insured: {name}
Period of insurance: From {fd(start, ds)} To {fd(end, ds)} (both days inclusive)
Vehicle: {R.randint(2018, 2025)} {pick(CARS_AE)}, Chassis No. {pick('JMSKN')}{digits(16)}
Plate: {ae_plate()}
Cover: {pick(['Comprehensive', 'Comprehensive (Agency)', 'Comprehensive (Non-agency)'])}
Sum insured: {amt(si, 'AED')}
Excess: {amt(pick([250, 350, 500, 750]) * 100, 'AED', decimals=False)}
{pw}: {amt(net, 'AED', 'AED ', True)}
VAT 5%: {amt(vat, 'AED', 'AED ', True)}
Total {pw.lower()}: {amt(tot, 'AED', 'AED ', True)}

Your policy details have been sent electronically to the traffic authority.

{signoff(ins, 'AE')}

{footer(ins)}"""
    add_ins('policy_issued', 'AE', ['motor', 'schedule', 'vat_total'] + (['renewed'] if renewed else [])
            + (['takaful'] if takaful else []), sender(ins, 'motor'),
            pick([f'Policy schedule - {pol}', 'Your motor insurance documents',
                  'Renewal confirmation and policy schedule' if renewed else 'Welcome to ' + ins.brand]),
            body, ra,
            E('policy_issued', ins, 'AED', kind_alt='premium_paid' if renewed else None,
              policy_kind='motor', start_on=start.isoformat(), premium_minor=tot,
              sum_insured_minor=si, policy_last4=last4(pol)))


def i_ae_home():
    ins = pick(insurers('AE', 'home'))
    rd, ra = recv('AE')
    start = add_days(rd, R.randint(0, 5))
    end = add_days(add_years(start, 1), -1)
    name = person('AE')
    pol = polno(ins, 'home')
    si = R.randint(8, 50) * 1000000
    prem = rand_minor(350, 1600)
    ds = pick(AE_DATE)
    body = f"""{salut(name, 'AE')}

Your home insurance is now active. Here's a summary of your cover:

Policy no.            {pol}
Cover type            {pick(['Home contents', 'Contents and personal belongings', 'Tenant contents'])}
Address               {pick(['Apt', 'Unit', 'Flat'])} {R.randint(101, 2409)}, {pick(AE_AREAS)}
Cover starts          {fd(start, ds)}
Cover ends            {fd(end, ds)}
Contents sum insured  {amt(si, 'AED', decimals=False)}
Personal belongings   {amt(pick([5000, 10000, 15000]) * 100, 'AED', decimals=False)}
Premium paid          {amt(prem, 'AED')} (incl. VAT)

Your certificate of insurance is attached. Please keep receipts of valuable items; they help us settle claims faster.

{signoff(ins, 'AE')}

{footer(ins)}"""
    add_ins('policy_issued', 'AE', ['home', 'new'], sender(ins),
            pick(['Your home insurance is active', f'Home insurance certificate {pol}']), body, ra,
            E('policy_issued', ins, 'AED', policy_kind='home', start_on=start.isoformat(),
              premium_minor=prem, sum_insured_minor=si, policy_last4=last4(pol)))


def i_ae_travel():
    ins = pick(insurers('AE', 'travel'))
    rd, ra = recv('AE')
    start = add_days(rd, R.randint(2, 20))
    end = add_days(start, R.randint(4, 21))
    name = person('AE')
    pol = polno(ins, 'travel')
    prem = rand_minor(65, 420)
    ds = pick(AE_DATE)
    dest = pick(['India', 'United Kingdom', 'Schengen countries', 'Georgia', 'Thailand', 'Worldwide'])
    lim = pick([50000, 100000, 500000]) * 100
    cur_lim = 'EUR' if dest == 'Schengen countries' else 'USD'
    body = f"""{salut(name, 'AE')}

Thank you for buying travel insurance with {ins.brand}. Have a safe trip!

Certificate of insurance
Policy number: {pol}
Plan: {pick(['Single trip - Gold', 'Single trip - Standard', 'Single trip - Platinum'])}
Destination: {dest}
Travel dates: {fd(start, ds)} to {fd(end, ds)}
Travellers: {R.randint(1, 4)}
Emergency medical expenses: up to {amt(lim, cur_lim, decimals=False)}
Premium: {amt(prem, 'AED')} (VAT included)

In a medical emergency abroad, call our 24/7 assistance line before visiting a hospital. Keep this certificate with your travel documents; embassies may ask for it with your visa application.

{signoff(ins, 'AE')}

{footer(ins)}"""
    add_ins('policy_issued', 'AE', ['travel', 'certificate', 'two_currencies'], sender(ins, 'travel'),
            pick(['Your travel insurance certificate', f'Travel policy {pol} confirmed']), body, ra,
            E('policy_issued', ins, 'AED', policy_kind='travel', start_on=start.isoformat(),
              premium_minor=prem, policy_last4=last4(pol)))


def i_in_health_renewed():
    ins = pick(insurers('IN', 'health'))
    rd, ra = recv('IN')
    start = add_days(rd, R.randint(0, 6))
    end = add_days(add_years(start, 1), -1)
    name = person('IN')
    old = polno(ins)
    pol = (''.join(str(R.randint(0, 9)) if ch.isdigit() else ch for ch in old)
           if chance(0.5) else old)
    si = pick([5, 10, 20]) * 10000000
    prem = rand_minor(9000, 52000)
    ds = pick(IN_DATE)
    body = f"""{salut(name, 'IN')}

Your health insurance policy has been renewed successfully. Thank you for continuing with us. Your renewed policy schedule is attached.

{'Previous Policy No.: ' + old + chr(10) if pol != old else ''}Policy No.: {pol}
Period of Insurance: {fd(start, ds)} to {fd(end, ds)}
Sum Insured: {amt(si, 'INR', decimals=False)}
Cumulative Bonus: {amt(si // pick([10, 5, 4]), 'INR', decimals=False)}
Premium Paid (incl. GST): {amt(prem, 'INR')}

Your waiting periods continue from your first policy with us. Your existing health cards remain valid.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('policy_issued', 'IN', ['health', 'renewed'] + (['old_new_numbers'] if pol != old else []),
            sender(ins, 'renewals'),
            pick(['Policy renewed successfully', f'Renewed policy schedule - {pol}']), body, ra,
            E('policy_issued', ins, 'INR', kind_alt='premium_paid', policy_kind='health',
              start_on=start.isoformat(), premium_minor=prem, sum_insured_minor=si,
              policy_last4=last4(pol)))


def i_broker_ae():
    ins = pick(insurers('AE', 'motor'))
    rd, ra = recv('AE')
    start = add_days(rd, R.randint(0, 3))
    name = person('AE')
    pol = polno(ins, 'motor')
    prem = rand_minor(900, 3900)
    ds = pick(AE_DATE)
    body = f"""Hi {name.split()[0]},

Great news, your car is insured! {ins.brand} has issued your policy.

Insurer: {ins.brand}
Policy number: {pol}
Policy start date: {fd(start, ds)}
Cover: {pick(['Comprehensive', 'Third party only', 'Comprehensive with agency repair'])}
Premium paid: {amt(prem, 'AED')}

Your policy documents are attached. Need to make a claim or add a driver? Just reply to this email.

Cheers,
The InsuranceMarket.ae team
InsuranceMarket.ae is a licensed insurance broker in the UAE."""
    add_ins('policy_issued', 'AE', ['motor', 'broker'], 'InsuranceMarket.ae <policies@insurancemarket.ae>',
            pick(['Your car insurance policy is issued', f'Policy issued by {ins.brand}']), body, ra,
            E('policy_issued', ins, 'AED', policy_kind='motor', start_on=start.isoformat(),
              premium_minor=prem, policy_last4=last4(pol)))


# ---------------------------------------------------------------- claims
TPAS_IN = [('Medi Assist Insurance TPA Pvt. Ltd.', 'mediassist.in'),
           ('MDIndia Health Insurance TPA Pvt. Ltd.', 'mdindia.com'),
           ('Paramount Health Services & Insurance TPA Pvt. Ltd.', 'paramounttpa.com'),
           ('Vidal Health Insurance TPA Pvt. Ltd.', 'vidalhealthtpa.com'),
           ('Family Health Plan Insurance TPA Ltd.', 'fhpl.net'),
           ('Raksha Health Insurance TPA Pvt. Ltd.', 'rakshatpa.com')]
TPAS_AE = [('NEXtCARE', 'nextcarehealth.com'), ('NAS Neuron Health Services', 'nas.ae'),
           ('MedNet UAE', 'mednet-uae.com'), ('FMC Network UAE', 'fmcnetwork.net')]
HOSP_IN = ['Apollo Hospitals', 'Manipal Hospital', 'Fortis Hospital', 'Aster Medcity',
           'Kokilaben Dhirubhai Ambani Hospital', 'Narayana Health City', 'KIMS Hospital',
           'Amrita Hospital', 'Ruby Hall Clinic', 'Jupiter Hospital']
HOSP_AE = ['Aster Clinic', 'Mediclinic City Hospital', 'NMC Royal Hospital', 'Saudi German Hospital',
           'Prime Hospital', 'King\'s College Hospital Dubai', 'Burjeel Hospital',
           'Thumbay Hospital', 'Al Zahra Hospital']
CLAIM_INS_IN = ['HDFC ERGO', 'ICICI Lombard', 'Tata AIG', 'Bajaj General', 'Niva Bupa',
                'Care Health Insurance', 'Aditya Birla Health Insurance', 'ManipalCigna',
                'New India Assurance', 'United India Insurance', 'Oriental Insurance',
                'National Insurance', 'Star Health', 'Royal Sundaram', 'IFFCO-Tokio', 'SBI General']


def c_in_cashless_approved():
    ins = ins_by(pick(['New India Assurance', 'United India Insurance', 'Oriental Insurance',
                       'National Insurance', 'Tata AIG', 'Bajaj General', 'HDFC ERGO', 'SBI General']))
    tpa, tdom = pick(TPAS_IN)
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    req = rand_minor(40000, 450000, paise=False)
    appr = round_minor(req * R.uniform(0.6, 0.95), 100)
    ds = pick(IN_DATE)
    clm = f'{R.randint(10000000, 99999999)}'
    final = chance(0.4)
    word = 'final bill' if final else 'pre-authorisation'
    body = f"""Dear {name},

This is to inform you that the cashless {word} request received from the hospital has been approved on behalf of {ins.name}.

Claim / CCN No.   : {clm}
Policy No.        : {pol}
Patient Name      : {name}
Hospital          : {pick(HOSP_IN)}, {pick(IN_CITIES)}
Date of Admission : {fd(add_days(rd, -R.randint(0, 4)), ds)}
Amount Requested  : {amt(req, 'INR')}
Amount Approved   : {amt(appr, 'INR')}

Deductions (if any) are for non-payable items, room rent difference and co-payment as per policy terms. Any amount over the approved amount is to be paid by the patient directly to the hospital.

Regards,
Claims Team
{tpa}
(TPA for {ins.name})"""
    add_ins('claim_update', 'IN', ['health', 'tpa', 'approved'], f'{tpa.split(" ")[0]} TPA <claims@{tdom}>',
            pick([f'Cashless {"final" if final else "pre-auth"} approval - Claim {clm}',
                  f'Approval letter: CCN {clm}', 'Cashless request approved']),
            body, ra,
            E('claim_update', ins, 'INR', policy_kind='health' if chance(0) else None,
              claim_status='approved', claim_amount_minor=appr, policy_last4=last4(pol)))


def c_in_reimb_paid():
    ins = ins_by(pick(['Star Health', 'Niva Bupa', 'Care Health Insurance', 'HDFC ERGO',
                       'ICICI Lombard', 'Aditya Birla Health Insurance', 'ManipalCigna']))
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    claimed = rand_minor(8000, 180000)
    ded = rand_minor(300, 9000)
    paid = claimed - ded
    ds = pick(IN_DATE)
    clm = f'CLI/{R.randint(2026, 2027)}/{nz_digits(6)}/{digits(7)}' if chance(0.5) else nz_digits(10)
    body = f"""{salut(name, 'IN')}

We are pleased to inform you that your reimbursement claim has been settled.

Claim Number: {clm}
Policy Number: {pol}
Patient: {name}
Claimed Amount: {amt(claimed, 'INR')}
Disallowed Amount: {amt(ded, 'INR')} (non-medical expenses as per policy terms)
Settled Amount: {amt(paid, 'INR')}
Payment Mode: NEFT to account ending {digits(4)}
UTR Number: {pick(['SBIN', 'HDFC', 'ICIC', 'UTIB'])}{digits(12)}
Payment Date: {fd(add_days(rd, -R.randint(0, 2)), ds)}

The detailed settlement letter with the break-up of deductions is attached.

We wish you good health.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('claim_update', 'IN', ['health', 'paid', 'reimbursement'], sender(ins, 'claims'),
            pick([f'Claim settled - {clm}', 'Your claim has been paid', 'Claim settlement intimation']),
            body, ra,
            E('claim_update', ins, 'INR', claim_status='paid', claim_amount_minor=paid,
              policy_last4=last4(pol)))


def c_in_query():
    ins = ins_by(pick(CLAIM_INS_IN))
    tpa = chance(0.4)
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    claimed = rand_minor(12000, 240000)
    ds = pick(IN_DATE)
    clm = nz_digits(9)
    docs = R.sample(['Original discharge summary', 'Final hospital bill with break-up',
                     'Pharmacy bills with prescriptions', 'Investigation reports',
                     'Cancelled cheque with name printed', 'Indoor case papers',
                     'KYC documents (PAN and Aadhaar)', 'First consultation papers'], 3)
    who = pick(TPAS_IN) if tpa else None
    body = f"""Dear {name},

Sub: Requirement of documents - Claim No. {clm}

We acknowledge receipt of your claim for {amt(claimed, 'INR')} under Policy No. {pol}. To process the claim further, we need the following documents:

{chr(10).join(f'{i + 1}. {d}' for i, d in enumerate(docs))}

Please upload the documents on our portal or send them to the address below within 15 days. If the documents are not received, we will send reminders, and the claim may be closed as per the policy terms.

Regards,
Claims Department
{who[0] + ' (on behalf of ' + ins.name + ')' if who else ins.name}"""
    frm = f'Claims <claims@{who[1]}>' if who else sender(ins, 'claims')
    add_ins('claim_update', 'IN', ['health', 'info_requested'] + (['tpa'] if tpa else []), frm,
            pick([f'Deficiency letter: Claim No. {clm}', f'Documents pending for claim {clm}',
                  'Query on your claim']),
            body, ra,
            E('claim_update', ins, 'INR', claim_status='info_requested', claim_amount_minor=claimed,
              policy_last4=last4(pol)))


def c_in_rejected():
    ins = ins_by(pick(CLAIM_INS_IN))
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    claimed = rand_minor(15000, 320000)
    ds = pick(IN_DATE)
    clm = nz_digits(10)
    reason = pick(['the ailment falls under the 24 month waiting period for specified diseases (Section 4.2 of the policy wording)',
                   'hospitalisation was primarily for evaluation and investigation purposes, which is excluded under Code Excl04',
                   'the treatment is related to a pre-existing condition not disclosed at the time of proposal',
                   'the claim documents were submitted after the time limit specified in the policy without valid reason'])
    body = f"""Dear {name},

Re: Claim No. {clm} | Policy No. {pol}

We have carefully reviewed your claim for {amt(claimed, 'INR')} for hospitalisation at {pick(HOSP_IN)}. We regret to inform you that the claim is not payable because {reason}.

Hence the claim stands repudiated.

If you are not satisfied with our decision, you may write to our Grievance Redressal Officer within 15 days. You may also approach the Insurance Ombudsman or register a complaint on the Bima Bharosa portal.

Yours faithfully,
Claims Team
{ins.name}"""
    add_ins('claim_update', 'IN', ['health', 'rejected', 'legal_letter'], sender(ins, 'claims'),
            pick([f'Claim repudiation - {clm}', 'Decision on your claim', f'Claim No {clm} - Not payable']),
            body, ra,
            E('claim_update', ins, 'INR', claim_status='rejected', claim_amount_minor=claimed,
              policy_last4=last4(pol)))


def c_in_motor_registered():
    ins = pick(insurers('IN', 'motor'))
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    est = rand_minor(8000, 140000, paise=False)
    show_amt = chance(0.6)
    clm = f'{pick(["MOT", "CL", "OD"])}{digits(10)}'
    body = f"""{salut(name, 'IN')}

Your motor claim has been registered successfully.

Claim Number: {clm}
Policy Number: {pol}
Vehicle: {in_plate()}
Date of Loss: {fd(add_days(rd, -R.randint(0, 3)), pick(IN_DATE))}
Nature of Loss: {pick(['Accident - front bumper and headlamp damage', 'Rear-end collision', 'Windshield damage', 'Flood damage'])}
{('Claimed Amount (as per garage estimate): ' + amt(est, 'INR')) if show_amt else 'Garage: ' + pick(['Concorde Motors', 'Popular Hyundai', 'Kalyani Motors', 'Nexa Service'])}

A surveyor will be assigned within 24 hours and will contact you to inspect the vehicle. Please do not start repairs until the survey is complete.

Track your claim anytime in the app.

{signoff(ins, 'IN')}"""
    add_ins('claim_update', 'IN', ['motor', 'submitted'], sender(ins, 'claims'),
            pick([f'Claim registered: {clm}', 'We have received your claim intimation']), body, ra,
            E('claim_update', ins, 'INR', policy_kind='motor', claim_status='submitted',
              claim_amount_minor=est if show_amt else None, policy_last4=last4(pol)))


def c_ae_health_paid():
    ins = pick(insurers('AE', 'health'))
    tpa, tdom = pick(TPAS_AE)
    rd, ra = recv('AE')
    name = person('AE')
    member = f'{pick(["1", "2", "8"])}{digits(2)}-{digits(3)}-{digits(9)}-{digits(2)}'
    pol = polno(ins, 'health')
    has_pol = chance(0.6)
    claimed = rand_minor(180, 4500)
    appr = round_minor(claimed * R.uniform(0.55, 0.9), 1)
    ds = pick(AE_DATE)
    clm = nz_digits(9)
    pol_line = f'Policy number: {pol}\n' if has_pol else ''
    body = f"""{salut(name, 'AE')}

Your reimbursement claim has been processed.

Claim reference: {clm}
Member ID: {member}
{pol_line}Insurer: {ins.name}
Provider: {pick(HOSP_AE)}
Date of treatment: {fd(add_days(rd, -R.randint(7, 30)), ds)}
Amount claimed: {amt(claimed, 'AED', 'AED ', True)}
Amount approved: {amt(appr, 'AED', 'AED ', True)}
Payment status: Paid by bank transfer to IBAN ending {digits(4)}

The difference relates to co-insurance ({pick([10, 20])}%) and items not covered under your table of benefits. The payment may take 2 to 3 working days to reach your account.

Regards,
Claims Team, {tpa}
On behalf of {ins.brand}"""
    add_ins('claim_update', 'AE', ['health', 'tpa', 'paid'] + ([] if has_pol else ['no_policy_number']),
            f'{tpa} <claims@{tdom}>', pick([f'Claim {clm} processed', 'Reimbursement claim update']),
            body, ra,
            E('claim_update', ins, 'AED', claim_status='paid', claim_amount_minor=appr,
              policy_last4=last4(pol) if has_pol else None))


def c_ae_motor_approved():
    ins = pick(insurers('AE', 'motor'))
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins, 'motor')
    appr = rand_minor(1800, 22000, paise=False)
    clm = f'CLM-{digits(2)}-{nz_digits(6)}'
    body = f"""{salut(name, 'AE')}

We are pleased to let you know that the repair estimate for your vehicle has been approved.

Claim no: {clm}
Policy no: {pol}
Vehicle: {pick(CARS_AE)} ({ae_plate()})
Garage: {pick(['Al Futtaim Auto Centre', 'AGMC Body Shop', 'Al Tayer Motors Bodyshop', 'Arabian Automobiles Service', 'Gargash Motors'])}
Approved repair amount: {amt(appr, 'AED')}
Excess payable by you: {amt(pick([250, 350, 500]) * 100, 'AED', decimals=False)}

The garage has been informed and will contact you with the expected delivery date. Please pay the excess directly at the garage when collecting your vehicle.

{signoff(ins, 'AE')}"""
    add_ins('claim_update', 'AE', ['motor', 'approved'], sender(ins, 'motorclaims'),
            pick(['Repair approval - ' + clm, 'Your claim has been approved']), body, ra,
            E('claim_update', ins, 'AED', claim_status='approved', claim_amount_minor=appr,
              policy_last4=last4(pol)))


def c_ae_rejected():
    line = pick(['health', 'motor'])
    ins = pick(insurers('AE', line))
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins, line)
    claimed = rand_minor(300, 9000)
    clm = nz_digits(8)
    takaful = 'takaful' in ins.lines
    reasons = {'health': ['the treatment is listed under the exclusions of your table of benefits',
                          'the condition was pre-existing and was not declared in the application',
                          'the claim was submitted more than 90 days after the date of treatment'],
               'motor': ['the driver did not hold a valid UAE driving licence at the time of the accident',
                         'the police report shows the vehicle was being used for hire, which is not covered',
                         'the accident was reported more than 30 days after it happened']}[line]
    body = f"""Dear {name},

Claim reference {clm}, {'certificate' if takaful else 'policy'} {pol}

Thank you for submitting your claim of {amt(claimed, 'AED')}. After review, we are unable to accept this claim because {pick(reasons)}.

The claim is therefore declined. If you have additional information, you may ask us to review the decision within 30 days. You can also contact the Insurance Disputes Resolution Committee through the Central Bank of the UAE.

Regards,
Claims Department
{ins.name}"""
    add_ins('claim_update', 'AE', ['rejected'] + (['takaful'] if takaful else []), sender(ins, 'claims'),
            pick([f'Claim {clm} - decision', 'Update on your claim']), body, ra,
            E('claim_update', ins, 'AED', claim_status='rejected', claim_amount_minor=claimed,
              policy_last4=last4(pol)))


def c_daman_sms():
    ins = pick([ins_by('Daman'), ins_by('Sukoon'), ins_by('GIG Gulf')])
    rd, ra = recv('AE')
    claimed = rand_minor(150, 2500)
    clm = nz_digits(9)
    pol = polno(ins, 'health')
    body = pick([
        f'Dear Member, your claim no. {clm} for AED {claimed // 100:,}.{claimed % 100:02d} under policy {pol} has been received and is under process. {ins.brand}',
        f'{ins.brand}: Claim {clm} (policy {pol}) submitted successfully. Claimed amount AED {claimed // 100:,}.{claimed % 100:02d}. Track it in the app.',
    ])
    add_ins('claim_update', 'AE', ['health', 'submitted', 'sms_style'], sender(ins, 'notifications'),
            'Claim received', body, ra,
            E('claim_update', ins, 'AED', claim_status='submitted', claim_amount_minor=claimed,
              policy_last4=last4(pol)))


def c_travel_two_cur():
    ins = pick(insurers('AE', 'travel'))
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins, 'travel')
    eur = rand_minor(150, 1600)
    paid = round_minor(eur * R.uniform(3.9, 4.1), 1)
    ds = pick(AE_DATE)
    clm = f'TR{nz_digits(7)}'
    body = f"""{salut(name, 'AE')}

Your travel insurance claim has been settled.

Claim number: {clm}
Policy number: {pol}
Incident: Emergency outpatient treatment in {pick(['Germany', 'France', 'Italy', 'Austria'])}
Expenses submitted: EUR {eur // 100:,}.{eur % 100:02d}
Amount paid to you: {amt(paid, 'AED', 'AED ', True)} (converted at the exchange rate on the date of treatment)
Paid on: {fd(rd, ds)}

We hope you are feeling better. Thank you for travelling with {ins.brand} cover.

{signoff(ins, 'AE')}"""
    add_ins('claim_update', 'AE', ['travel', 'paid', 'two_currencies'], sender(ins, 'travelclaims'),
            pick([f'Claim {clm} settled', 'Your travel claim payment']), body, ra,
            E('claim_update', ins, 'AED', policy_kind='travel', claim_status='paid',
              claim_amount_minor=paid, policy_last4=last4(pol)))


def c_ae_info():
    ins = pick(insurers('AE', 'health'))
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins, 'health')
    claimed = rand_minor(250, 6000)
    clm = nz_digits(9)
    body = f"""Dear {name},

We are reviewing your claim {clm} under policy {pol} for {amt(claimed, 'AED')}.

To complete our assessment, please send us:
- The detailed invoice with item-wise charges
- The medical report stating the diagnosis
- A copy of the prescription for the medicines claimed

You can upload these in the app under My Claims. If we don't receive them within 30 days, the claim will be closed and can be reopened when the documents are submitted.

Regards,
{ins.brand} Claims"""
    add_ins('claim_update', 'AE', ['health', 'info_requested'], sender(ins, 'claims'),
            pick(['Additional documents required', f'Claim {clm}: information needed']), body, ra,
            E('claim_update', ins, 'AED', claim_status='info_requested', claim_amount_minor=claimed,
              policy_last4=last4(pol)))


def c_in_no_policy():
    ins = ins_by(pick(['Star Health', 'Niva Bupa', 'Care Health Insurance']))
    rd, ra = recv('IN')
    name = person('IN')
    claimed = rand_minor(5000, 90000)
    clm = nz_digits(10)
    body = f"""Hi {name.split()[0]},

Update on your claim {clm}: we have received all documents and your claim of {amt(claimed, 'INR')} is now under assessment by our medical team. We will update you within 7 working days.

Track your claim status on the app under Claims > Track.

Team {ins.brand}"""
    add_ins('claim_update', 'IN', ['health', 'submitted', 'no_policy_number', 'short'],
            sender(ins, 'claims'), f'Claim {clm} - under assessment', body, ra,
            E('claim_update', ins, 'INR', claim_status='submitted', claim_amount_minor=claimed))


# ---------------------------------------------------------------- policy ended
def e_in_motor_cancel():
    ins = pick(insurers('IN', 'motor'))
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    refund = rand_minor(800, 9000)
    ds = pick(IN_DATE)
    body = f"""{salut(name, 'IN')}

As requested, your car insurance policy {pol} has been cancelled with effect from {fd(add_days(rd, -R.randint(0, 5)), ds)} as the vehicle has been sold and transferred to the new owner.

Refund of premium for the unexpired period: {amt(refund, 'INR')}, calculated on short period scale as per policy terms. The refund will be credited to your bank account within 7 working days.

The No Claim Bonus certificate for this vehicle is attached; you may use it when you insure your next vehicle.

{signoff(ins, 'IN')}

{footer(ins)}"""
    add_ins('policy_ended', 'IN', ['motor', 'cancelled', 'refund'], sender(ins, 'endorsements'),
            pick(['Policy cancellation confirmation', f'Cancellation of policy {pol}']), body, ra,
            E('policy_ended', ins, None, policy_kind='motor', end_reason='cancelled',
              policy_last4=last4(pol)))


def e_in_surrender():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_savings' in i.lines])
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    sv = rand_minor(60000, 900000)
    ds = pick(IN_DATE)
    word = chance(0.5)
    body = f"""{salut(name, 'IN')}

We have processed your request to surrender {'your savings plan, ' if word else ''}policy number {pol}.

Surrender value: {amt(sv, 'INR')}
Date of payment: {fd(rd, ds)}
Mode: NEFT to your registered bank account ending {digits(4)}

With the payment of the surrender value, the policy stands terminated and no further benefits are payable under it. TDS, if applicable, has been deducted under Section 194DA.

We are sorry to see you go. If there is anything we could have done better, please let us know.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('policy_ended', 'IN', ['life', 'surrendered'], sender(ins, 'service'),
            pick(['Surrender request processed', f'Policy {pol} surrendered - payment details']),
            body, ra,
            E('policy_ended', ins, None, policy_kind='life_savings' if word else None,
              end_reason='surrendered', policy_last4=last4(pol)))


def e_in_terminated_lapsed():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines])
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    ds = pick(IN_DATE)
    body = f"""Dear {name},

Policy No.: {pol}
Status: LAPSED - TERMINATED

The premium under the above term insurance policy has remained unpaid beyond the revival period allowed under the policy. The policy has therefore terminated without any value, and no benefit is payable.

If you still need life cover, you are welcome to apply for a new policy, subject to underwriting.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('policy_ended', 'IN', ['life', 'lapsed'], sender(ins, 'service'),
            pick(['Policy terminated', f'Status update for policy {pol}']), body, ra,
            E('policy_ended', ins, None, policy_kind='life_term', end_reason='lapsed',
              policy_last4=last4(pol)))


def e_ae_motor_cancel():
    ins = pick(insurers('AE', 'motor'))
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins, 'motor')
    refund = rand_minor(150, 1600)
    ds = pick(AE_DATE)
    body = f"""{salut(name, 'AE')}

Further to your request, we confirm that motor policy {pol} has been cancelled effective {fd(rd, ds)} following the {pick(['sale of the vehicle', 'export of the vehicle', 'cancellation of the vehicle registration'])}.

A pro-rata refund of {amt(refund, 'AED')} will be transferred to your account within 10 working days, after deduction of the policy fee.

Please note that the vehicle is no longer insured from the cancellation date.

{signoff(ins, 'AE')}"""
    add_ins('policy_ended', 'AE', ['motor', 'cancelled', 'refund'], sender(ins),
            pick(['Cancellation confirmation', f'Policy {pol} cancelled']), body, ra,
            E('policy_ended', ins, None, policy_kind='motor', end_reason='cancelled',
              policy_last4=last4(pol)))


def e_ae_health_cancel():
    ins = pick(insurers('AE', 'health'))
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins, 'health')
    ds = pick(AE_DATE)
    body = f"""Dear {name},

We confirm the cancellation of your health insurance policy {pol} from {fd(rd, ds)} following the cancellation of your UAE residence visa.

Health cards issued under this policy are no longer valid. Any treatment after the cancellation date will not be covered. Please return or destroy the cards.

{signoff(ins, 'AE')}"""
    add_ins('policy_ended', 'AE', ['health', 'cancelled'], sender(ins, 'memberservices'),
            pick(['Policy cancellation', 'Your health cover has been cancelled']), body, ra,
            E('policy_ended', ins, None, policy_kind='health', end_reason='cancelled',
              policy_last4=last4(pol)))


def e_freelook():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines and i.brand != 'LIC'])
    rd, ra = recv('IN')
    name = person('IN')
    pol = polno(ins)
    refund = rand_minor(20000, 150000)
    body = f"""{salut(name, 'IN')}

We have received your request to cancel policy number {pol} within the free look period.

As per the free look provision, the policy has been cancelled and a refund of {amt(refund, 'INR')} (premium paid less proportionate risk premium, stamp duty and medical examination charges) will be credited to your bank account within 7 working days.

Thank you for considering {ins.brand}.

{signoff(ins, 'IN')}

{footer(ins, life=True)}"""
    add_ins('policy_ended', 'IN', ['life', 'cancelled', 'free_look'], sender(ins, 'service'),
            pick(['Free look cancellation processed', f'Policy {pol} - free look cancellation']), body, ra,
            E('policy_ended', ins, None, end_reason='cancelled', policy_last4=last4(pol)))


def e_takaful_cancel():
    ins = pick([i for i in INSURERS if 'takaful' in i.lines])
    rd, ra = recv('AE')
    name = person('AE')
    pol = polno(ins)
    ds = pick(AE_DATE)
    body = f"""Dear {name},

This is to confirm that takaful certificate {pol} has been cancelled on {fd(rd, ds)} at your request. Any refund of unused contribution will be processed as per the certificate terms and credited to your account.

Thank you for being a participant with {ins.brand}.

{ins.brand} Customer Service"""
    add_ins('policy_ended', 'AE', ['takaful', 'cancelled'], sender(ins),
            'Certificate cancellation confirmation', body, ra,
            E('policy_ended', ins, None, end_reason='cancelled', policy_last4=last4(pol)))


def e_ulip_surrender_short():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_savings' in i.lines and i.brand != 'LIC'])
    rd, ra = recv('IN')
    pol = polno(ins)
    sv = rand_minor(40000, 600000)
    body = f'Your policy {pol} has been surrendered and the surrender value of {amt(sv, "INR")} has been credited to your bank account on {fd(rd, "dash")}. - {ins.brand}'
    add_ins('policy_ended', 'IN', ['life', 'surrendered', 'sms_style'], sender(ins, 'alerts'),
            'Surrender value credited', body, ra,
            E('policy_ended', ins, None, end_reason='surrendered', policy_last4=last4(pol)))


# ---------------------------------------------------------------- insurance negatives
def neg(source, country, tags, frm, subject, body):
    _, ra = recv(country)
    add_ins(source, country, tags, frm, subject, body, ra, None)


def n_newsletter():
    ins = pick(INSURERS)
    c = ins.country
    cur = 'INR' if c == 'IN' else 'AED'
    p = amt(rand_minor(15, 40, False) if c == 'IN' else rand_minor(2, 9, False), cur, decimals=False)
    neg('neg_newsletter', c, ['newsletter', 'sample_amounts'], sender(ins, 'newsletter'),
        pick([f'{ins.brand} Wellness Digest - {pick(MONTHS)} edition', 'Your monthly dose of health and money tips',
              'Winter is here: 5 ways to protect your family']),
        f"""In this issue
1. Five habits that lower your health insurance premium
2. Why a {pick(['term plan', 'super top-up', 'critical illness rider'])} matters in your 30s
3. Customer story: how one family claimed {amt(rand_minor(200000, 900000, False), cur, decimals=False)} without paperwork

Did you know? Cover of {lakh_words(pick([50, 100]) * 10000000) if c == 'IN' else 'AED 1,000,000'} can cost as little as {p} a day.

Plan your renewals early and keep your documents handy in the {ins.brand} app.

You are receiving this newsletter because you subscribed on our website. Unsubscribe | Manage preferences
{ins.name}""")


def n_otp():
    ins = pick(INSURERS)
    c = ins.country
    neg('neg_otp', c, ['otp', 'very_short'], sender(ins, 'otp'),
        pick(['Your OTP', 'One Time Password for login', 'Verification code']),
        pick([f'{digits(6)} is your OTP to log in to your {ins.brand} account. Valid for 10 minutes. Do not share this OTP with anyone. {ins.brand} never asks for your OTP.',
              f'Dear Customer, use OTP {digits(6)} to verify your request for policy {polno(ins)}. This OTP is valid for 5 minutes. If you did not request this, please call us immediately.']))


def n_loan_emi():
    c = pick(['IN', 'AE'])
    if c == 'IN':
        bank = pick(['HDFC Bank', 'ICICI Bank', 'Axis Bank', 'Bajaj Finance'])
        e = rand_minor(8000, 52000)
        body = f"""Dear Customer,

Your EMI of {amt(e, 'INR')} for Loan Account No. XXXXXXXX{digits(4)} is due on {fd(D(2027, 1, 5), 'dmon')}. Please maintain sufficient balance in your account to avoid bounce charges of Rs. 590 (incl. GST).

Your loan is covered by a credit protection insurance policy, details of which are available in your loan agreement.

{bank}"""
    else:
        bank = pick(['Emirates NBD', 'ADCB', 'Mashreq', 'RAKBANK'])
        e = rand_minor(1500, 9000)
        body = f"""Dear Customer,

This is a reminder that the instalment of {amt(e, 'AED')} on your personal loan ending {digits(4)} will be debited on {fd(D(2027, 1, 1), 'long')}. Life insurance on the loan is included in your instalment.

Please ensure sufficient funds are available.

{bank}"""
    neg('neg_loan_emi', c, ['loan'], f'{bank} <alerts@{bank.lower().replace(" ", "")}.com>',
        pick(['EMI due reminder', 'Loan instalment reminder']), body)


def n_card_statement():
    c = pick(['IN', 'AE'])
    ins = pick(insurers(c, 'motor') + insurers(c, 'health'))
    cur = 'INR' if c == 'IN' else 'AED'
    bank = pick(['HDFC Bank', 'SBI Card', 'Axis Bank']) if c == 'IN' else pick(['Emirates NBD', 'FAB', 'Mashreq'])
    lines = [(fd(D(2026, 11, R.randint(1, 28)), 'short'), m, rand_minor(100, 6000))
             for m in ['AMAZON PAY', 'SWIGGY', f'{ins.brand.upper()} PREMIUM', 'UBER', 'NETFLIX']]
    tot = sum(x[2] for x in lines)
    body = f"""Your {bank} credit card statement for November 2026 is ready.

Card ending {digits(4)}
Statement date: {fd(D(2026, 11, 28), 'long')}
Total amount due: {amt(tot, cur)}
Minimum amount due: {amt(tot // 20, cur)}
Payment due date: {fd(D(2026, 12, 18), 'long')}

Recent transactions
{chr(10).join(f'{d}  {m:<28} {amt(a, cur)}' for d, m, a in lines)}

Pay on time to avoid late payment charges and interest."""
    neg('neg_card_statement', c, ['card_statement', 'insurer_merchant'],
        f'{bank} <statements@{bank.lower().replace(" ", "")}.com>',
        f'{bank} Credit Card Statement - November 2026', body)


def n_renewal_not_held():
    c = pick(['IN', 'AE'])
    if c == 'IN':
        frm = pick(['Policybazaar <offers@policybazaar.com>', 'ACKO <hello@acko.com>', 'Digit Insurance <offers@godigit.com>'])
        body = f"""Is your car insurance expiring soon?

Renew in 2 minutes and save up to 85% on your car insurance premium*. Compare 20+ insurers, zero paperwork, instant policy.

- Claims settled in as little as 20 minutes
- Free pick-up and drop for repairs
- Retain your NCB when you switch

Enter your car number to see your renewal price.

*Savings based on third-party premium comparison. T&C apply. Insurance is the subject matter of solicitation."""
        subj = pick(['Your car insurance renewal is coming up?', 'Don\'t miss your renewal: save on car insurance'])
    else:
        frm = pick(['Yallacompare <news@yallacompare.com>', 'InsuranceMarket.ae <hello@insurancemarket.ae>', 'Sukoon <offers@sukoon.com>'])
        body = """Renewing your car insurance this month?

Get quotes from 15+ UAE insurers in under a minute. Agency repair, free Oman cover and roadside assistance included on selected plans.

Start your quote today and we'll remind you before your renewal date.

You received this email because you signed up for updates. Unsubscribe anytime."""
        subj = pick(['Car insurance renewal? Compare and save', 'Your next renewal could cost less'])
    neg('neg_renewal_not_held', c, ['marketing', 'renewal_word'], frm, subj, body)


def n_quote():
    c = pick(['IN', 'AE'])
    plan, line = pick([('Travel Gold (single trip)', 'travel'), ('Health Plus Family', 'health'),
                       ('Home Contents Basic', 'home')])
    ins = pick(insurers(c, line) or insurers(c, 'health'))
    cur = 'INR' if c == 'IN' else 'AED'
    lo_hi = {'travel': (60, 400), 'health': (3000, 12000), 'home': (300, 1200)}[line]
    q = rand_minor(*lo_hi) * (24 if c == 'IN' else 1)
    body = f"""{salut(person(c), c)}

Thank you for your interest. Here is the quote you requested:

Quote reference: Q-{digits(8)}
Plan: {plan}
Quoted premium: {amt(q, cur)}
Quote valid until: {fd(D(2027, 1, R.randint(2, 28)), 'long')}

This is a quotation only. Cover starts only after the proposal is accepted and the premium is received.

{signoff(ins, c)}"""
    neg('neg_quote', c, ['quote'], sender(ins, 'sales'), pick(['Your insurance quote', f'Quote Q-{digits(6)}']), body)


def n_payment_link():
    c = pick(['IN', 'AE'])
    ins = pick(insurers(c, 'motor') + insurers(c, 'health'))
    cur = 'INR' if c == 'IN' else 'AED'
    a = rand_minor(5000, 30000) if c == 'IN' else rand_minor(900, 4000)
    body = f"""Hi,

You're almost done! Your {pick(['car insurance', 'health insurance'])} purchase is waiting for payment.

Amount: {amt(a, cur)}
Proposal no: {digits(10)}

Complete your payment within 48 hours to get your policy issued. After that, the price may change.

Pay now

{ins.brand}"""
    neg('neg_payment_link', c, ['abandoned_purchase'], sender(ins, 'sales'),
        pick(['Complete your purchase', 'Your policy is one step away']), body)


def n_proposal_pending():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines])
    body = f"""Dear {person('IN')},

Thank you for your application for a {pick(['term insurance plan', 'savings plan'])}. Your proposal number {digits(9)} is under review.

To proceed, we need:
- Income proof (last 3 months salary slips or ITR)
- Medical tests at a diagnostic centre (we will schedule a home visit)

Your policy will be issued once underwriting is complete and the premium is confirmed.

{ins.brand}"""
    neg('neg_proposal_pending', 'IN', ['proposal'], sender(ins, 'newbusiness'),
        'Requirements pending for your proposal', body)


def n_wellness():
    ins = pick(insurers('IN', 'health') + insurers('AE', 'health'))
    c = ins.country
    neg('neg_wellness', c, ['wellness'], sender(ins, 'wellness'),
        pick(['You earned 250 wellness points!', 'Book your free annual health check-up']),
        f"""Hi there,

Great job staying active! You walked an average of {R.randint(6000, 11000)} steps a day this month and earned {R.randint(100, 400)} wellness points.

Use your points for discounts on your renewal, pharmacy orders and gym memberships. Your free annual health check-up is also available; book it from the app at any network diagnostic centre.

Stay healthy,
{ins.brand} Wellness""")


def n_network():
    ins = pick(insurers('IN', 'health') + insurers('AE', 'health'))
    c = ins.country
    neg('neg_network', c, ['network_update'], sender(ins, 'network'),
        'Changes to our hospital network',
        f"""Dear Member,

Please note the following changes to our network effective {fd(D(2027, 1, 1), 'long')}:

Added: {pick(HOSP_IN if c == 'IN' else HOSP_AE)}, {pick(HOSP_IN if c == 'IN' else HOSP_AE)}
Removed from cashless network: {pick(HOSP_IN if c == 'IN' else HOSP_AE)}

Planned treatments at removed hospitals can still be claimed on a reimbursement basis as per your policy terms. Check the full list in the app.

{ins.brand}""")


def n_tax80d():
    ins = pick(insurers('IN', 'health') + [ins_by('HDFC Life'), ins_by('Axis Max Life')])
    life = 'life_term' in ins.lines
    prod = pick(['term plan', 'savings plan']) if life else 'health insurance policy'
    neg('neg_tax_ad', 'IN', ['marketing', 'tax'], sender(ins, 'offers'),
        'Save up to Rs 46,800 in tax before 31st March' if life else 'Save tax under Section 80D before 31st March',
        f"""Tax-saving season is here!

Buy a {prod} and save tax under Section {'80C' if life else '80D'}. Premiums from {amt(rand_minor(500, 900, False), 'INR', decimals=False)} a month.

Plans available instantly online. No medicals up to age 45*.

*T&C apply. Tax benefits are subject to changes in tax laws.
{ins.name}""")


def n_ulip_nav():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_savings' in i.lines and i.brand != 'LIC'])
    pol = polno(ins)
    u1, n1 = R.randint(500, 4000) * 10000 + R.randint(0, 9999), R.randint(20, 90) * 10000 + R.randint(0, 9999)
    u2, n2 = R.randint(100, 2000) * 10000 + R.randint(0, 9999), R.randint(15, 40) * 10000 + R.randint(0, 9999)
    v1, v2 = u1 * n1 // 1000000, u2 * n2 // 1000000
    neg('neg_ulip_statement', 'IN', ['unit_statement'], sender(ins, 'statements'),
        f'Unit statement for policy {pol}',
        f"""Dear {person('IN')},

Your unit statement as on {fd(D(2026, 11, 30), 'long')} is attached.

Fund              Units        NAV        Value
Equity Growth II  {u1 / 10000:.4f}  {n1 / 10000:.4f}  {amt(v1, 'INR')}
Bond Fund         {u2 / 10000:.4f}  {n2 / 10000:.4f}  {amt(v2, 'INR')}

Total fund value: {amt(v1 + v2, 'INR')}

Unit linked insurance products do not offer liquidity during the first five years. Past performance is not indicative of future returns.
{ins.name}""")


def n_dividend():
    co = pick(['ICICI Lombard General Insurance Company Limited', 'HDFC Life Insurance Company Limited',
               'SBI Life Insurance Company Limited', 'Star Health and Allied Insurance Co. Ltd.'])
    dps, sh = R.randint(2, 12), R.randint(10, 400)
    gross = dps * sh * 100
    tds = gross // 10 if gross > 500000 else 0
    neg('neg_insurer_dividend', 'IN', ['dividend', 'listed_insurer'],
        f'KFin Technologies <einward.ris@kfintech.com>', f'{co} - Intimation of dividend payment',
        f"""Dear Shareholder,

The Board of Directors of {co} declared an interim dividend of Rs. {dps}.00 per equity share of face value Rs. 10 each. The dividend has been credited to your bank account on {fd(D(2026, 11, R.randint(5, 28)), 'dmon')}.

Folio / DP ID-Client ID: IN30{digits(4)}{digits(8)}
No. of shares: {sh}
Gross dividend: {amt(gross, 'INR')}
TDS: {amt(tds, 'INR')}
Net amount: {amt(gross - tds, 'INR')}

KFin Technologies Limited, Registrar and Share Transfer Agent""")


def n_hospital_bill():
    c = pick(['IN', 'AE'])
    hosp = pick(HOSP_IN if c == 'IN' else HOSP_AE)
    ins = pick(insurers(c, 'health'))
    cur = 'INR' if c == 'IN' else 'AED'
    tot = rand_minor(3000, 90000) if c == 'IN' else rand_minor(300, 4000)
    payer = rand_minor(1, tot // 100 - 1) // 1
    neg('neg_hospital_bill', c, ['hospital_invoice', 'insurer_named'],
        f'{hosp} <billing@{hosp.split()[0].lower()}.com>', f'Your invoice from {hosp}',
        f"""Dear Patient,

Thank you for visiting {hosp}. Your invoice is attached.

Invoice no: INV/{digits(7)}
Visit date: {fd(D(2026, 12, R.randint(1, 20)), 'short')}
Payer: {ins.brand} (via {pick(TPAS_IN if c == 'IN' else TPAS_AE)[0]})
Total bill: {amt(tot, cur)}
Patient share (co-pay): {amt(min(payer, tot // 5), cur)}

For billing queries, contact our billing desk.""")


def n_airline_claim():
    c = pick(['IN', 'AE'])
    al, code, dom = pick([('Emirates', 'EK', 'emirates.com'), ('Air India', 'AI', 'airindia.com'),
                          ('flydubai', 'FZ', 'flydubai.com'), ('IndiGo', '6E', 'goindigo.in'),
                          ('Etihad Airways', 'EY', 'etihad.com')])
    cur = 'AED' if c == 'AE' else 'INR'
    a = rand_minor(150, 600) if cur == 'AED' else rand_minor(2500, 9000)
    ref = f'{pick(["DXB", "BOM", "COK", "AUH"])}{code}{digits(5)}'
    neg('neg_airline_claim', c, ['baggage_claim', 'claim_word'],
        f'{al} Customer Relations <customer.relations@{dom}>',
        f'Your delayed baggage claim {ref}',
        f"""Dear {person(c)},

Reference: {ref}

We have received your claim for delayed baggage on flight {code} {R.randint(100, 999)}. We have approved interim expenses of {amt(a, cur)} and the amount will be credited to your card within 14 days.

We apologise for the inconvenience caused.

Customer Relations
{al}""")


def n_warranty():
    c = pick(['IN', 'AE'])
    shop = pick(['Croma', 'Reliance Digital', 'Amazon']) if c == 'IN' else pick(['Sharaf DG', 'Emax', 'noon'])
    cur = 'INR' if c == 'IN' else 'AED'
    neg('neg_warranty', c, ['extended_warranty'], f'{shop} <orders@{shop.lower().replace(" ", "")}.com>',
        'Your extended warranty plan is active',
        f"""Hi,

Your {pick(['2-year', '3-year'])} extended warranty for {pick(['Samsung 55" QLED TV', 'iPhone 16 Pro', 'LG washing machine', 'MacBook Air M3'])} is active.

Plan number: EW{digits(9)}
Plan price: {amt(rand_minor(900, 6000) if c == 'IN' else rand_minor(150, 700), cur)}
Covered until: {fd(D(2029, R.randint(1, 12), R.randint(1, 28)), 'long')}

This plan covers mechanical and electrical breakdown. Accidental damage is not covered.

{shop}""")


def n_device_protection():
    c = 'AE'
    tel = pick(['e&', 'du'])
    neg('neg_device_protection', c, ['telecom'], f'{tel} <noreply@{"etisalat.ae" if tel == "e&" else "du.ae"}>',
        'Device protection added to your plan',
        f"""Dear Customer,

Device Protection has been added to your mobile plan for {pick(['iPhone 16', 'Samsung Galaxy S25', 'Pixel 9'])}. AED {R.randint(15, 49)} per month will appear on your bill from next month.

Covers accidental damage, liquid damage and theft. Service fees apply per claim.

{tel}""")


def n_rental_cdw():
    c = 'AE'
    co = pick(['Hertz UAE', 'Thrifty Car Rental', 'Budget Rent a Car', 'ekar'])
    neg('neg_rental', c, ['car_rental', 'cdw'], f'{co} <reservations@{co.split()[0].lower()}.ae>',
        'Your rental agreement',
        f"""Rental agreement: RA{digits(8)}
Vehicle: {pick(CARS_AE)}
Pick-up: {fd(D(2026, 12, R.randint(1, 20)), 'short')}  Return: {fd(D(2026, 12, R.randint(21, 28)), 'short')}
Rental charges: AED {R.randint(300, 1500)}.00
Collision Damage Waiver (CDW): AED {R.randint(20, 60)}.00 per day
Super CDW (zero excess): AED {R.randint(30, 80)}.00 per day
Security deposit (card hold): AED 1,500.00

Thank you for renting with {co}.""")


def n_survey():
    ins = pick(INSURERS)
    c = ins.country
    neg('neg_survey', c, ['survey', 'claim_word'], sender(ins, 'feedback'),
        pick(['How was your claim experience?', 'Tell us how we did']),
        f"""Dear Customer,

Your claim {nz_digits(9)} was closed recently. We'd love to know how we did.

On a scale of 0 to 10, how likely are you to recommend {ins.brand} to friends and family?

It takes less than a minute. Thank you for helping us improve.

{ins.brand} Customer Experience""")


def n_event():
    ins = pick(INSURERS)
    c = ins.country
    neg('neg_event', c, ['webinar'], sender(ins, 'events'),
        pick(['Webinar: Planning your retirement', 'You are invited: Financial wellness session']),
        f"""Join our free webinar on {fd(D(2027, 1, R.randint(8, 25)), 'long')} at 7 PM.

Topics:
- How much life cover do you really need?
- Health insurance for parents: what to check
- Q&A with our experts

Register now, seats are limited.
{ins.brand}""")


def n_recruit():
    ins = pick(INSURERS)
    c = ins.country
    neg('neg_recruit', c, ['careers'], sender(ins, 'careers'),
        pick(['Become an insurance advisor', 'Earn with us: part-time advisor opportunity']),
        f"""Looking for flexible income?

Join {ins.brand} as an insurance advisor. Free training, flexible hours and attractive commission on every policy you sell.

Apply in 5 minutes. Minimum qualification: Class 12 pass.

{ins.name}""")


def n_referral():
    ins = pick(INSURERS)
    c = ins.country
    neg('neg_referral', c, ['referral'], sender(ins, 'rewards'),
        'Refer a friend and earn rewards',
        f"""Love {ins.brand}? Share it!

Refer a friend and get {amt(rand_minor(500, 1000, False), 'INR' if c == 'IN' else 'AED', decimals=False) if c == 'IN' else 'AED 100'} in vouchers when they buy a policy. Your referral code: {pick('ABCDEFGH')}{digits(5)}

T&C apply.""")


def n_bancassurance():
    c = pick(['IN', 'AE'])
    bank = pick(['HDFC Bank', 'ICICI Bank', 'Axis Bank']) if c == 'IN' else pick(['Emirates NBD', 'ADCB', 'FAB'])
    neg('neg_bank_offer', c, ['bank', 'marketing'], f'{bank} <offers@{bank.lower().replace(" ", "")}.com>',
        pick(['Secure your family\'s future today', 'Exclusive insurance offer for you']),
        f"""Dear Customer,

As a valued {bank} customer, you are pre-approved for life cover of {lakh_words(pick([50, 100]) * 10000000) if c == 'IN' else 'AED 1,000,000'} with no medical tests*.

Premium can be paid from your account automatically. Talk to your relationship manager or apply on NetBanking.

*Subject to underwriting. {bank} is a corporate agent/insurance agent and does not underwrite the risk.""")


def n_card_cover():
    c = pick(['IN', 'AE'])
    bank = pick(['HDFC Bank', 'SBI Card']) if c == 'IN' else pick(['Emirates NBD', 'Mashreq', 'FAB'])
    neg('neg_card_benefits', c, ['card_benefit', 'complimentary_cover'],
        f'{bank} <cards@{bank.lower().replace(" ", "")}.com>', 'Your card benefits at a glance',
        f"""Dear Cardholder,

Your {pick(['Infinite', 'Signature', 'Platinum'])} credit card comes with complimentary benefits:

- Travel insurance up to USD {pick(['500,000', '250,000'])} when you buy tickets with your card
- Purchase protection up to {'AED 10,000' if c == 'AE' else 'Rs. 1,00,000'}
- Air accident cover

Insurance is provided by a third-party insurer under a group policy. Read the terms on our website.

{bank}""")


def n_regulator():
    c = pick(['IN', 'AE'])
    if c == 'IN':
        frm, subj = 'Bima Bharosa <noreply@bimabharosa.irdai.gov.in>', 'Beware of spurious calls'
        body = 'IRDAI does not sell insurance policies or announce bonuses. If you receive a call offering bonus on your policy or a refund of premium, report it. You can register grievances against insurers on the Bima Bharosa portal.'
    else:
        frm, subj = 'Central Bank of the UAE <consumer.protection@cbuae.gov.ae>', 'Know your rights as an insurance customer'
        body = 'Insurers must give you a key facts statement before you buy a policy. If your complaint is not resolved within 30 days, you can escalate it to Sanadak, the UAE financial ombudsman.'
    neg('neg_regulator', c, ['regulator'], frm, subj, body)


def n_agm():
    co = pick(['The New India Assurance Co. Ltd.', 'General Insurance Corporation of India', 'Life Insurance Corporation of India'])
    neg('neg_agm', 'IN', ['shareholder'], 'NSDL e-Voting <evoting@nsdl.com>',
        f'{co}: Notice of Annual General Meeting', f"""Dear Shareholder,

Notice is hereby given that the Annual General Meeting of {co} will be held through video conferencing on {fd(D(2027, 1, R.randint(10, 28)), 'long')}. Remote e-voting begins on the date mentioned in the notice. Cut-off date for e-voting: {fd(D(2027, 1, 3), 'long')}.

Company Secretary""")


def n_claim_guide():
    ins = pick(INSURERS)
    c = ins.country
    neg('neg_claim_guide', c, ['how_to', 'claim_word'], sender(ins, 'care'),
        'How to make a claim in 3 simple steps',
        f"""Making a claim with {ins.brand} is easy:

1. Inform us: call our 24x7 helpline or use the app within 48 hours of the event.
2. Upload documents: bills, reports and the claim form.
3. Get paid: approved claims are paid directly to your bank account.

Keep your policy number handy when you call.
{ins.brand}""")


def n_vehicle_registration():
    c = pick(['IN', 'AE'])
    if c == 'AE':
        frm = 'RTA <noreply@rta.ae>'
        body = f"""Dear Customer,

The registration of your vehicle {ae_plate()} expires on {fd(D(2027, 1, R.randint(2, 28)), 'slash')}. Renew it through the RTA app after passing the technical inspection. Valid vehicle insurance is required to renew the registration.

Roads and Transport Authority"""
        subj = 'Vehicle registration renewal reminder'
    else:
        frm = 'Parivahan <noreply@parivahan.gov.in>'
        body = f"""Your Pollution Under Control (PUC) certificate for vehicle {in_plate()} expires on {fd(D(2027, 1, R.randint(2, 28)), 'dash')}. Please renew it at an authorised PUC centre to avoid penalty under the Motor Vehicles Act.

Ministry of Road Transport & Highways"""
        subj = 'PUC certificate expiry reminder'
    neg('neg_vehicle_admin', c, ['vehicle', 'renewal_word'], frm, subj, body)


def n_kyc():
    ins = pick([i for i in INSURERS if i.country == 'IN'])
    neg('neg_kyc', 'IN', ['kyc'], sender(ins, 'compliance'), 'Update your KYC details',
        f"""Dear Customer,

As per IRDAI guidelines, all policyholders must complete KYC. Please update your CKYC number, PAN and address proof by logging into the customer portal.

Policies without updated KYC may face delays in claim settlement and payouts.

{ins.brand}""")


def n_hr_enrolment():
    c = pick(['IN', 'AE'])
    neg('neg_group_enrolment', c, ['employer', 'group_policy'], 'HR Team <hr@northwind-tech.example>',
        'Open enrolment: group medical insurance 2027',
        f"""Hi team,

Open enrolment for our group medical insurance for 2027 is now live until {fd(D(2026, 12, 31), 'long')}. You can add your spouse and children, and choose a top-up of {'AED 250,000' if c == 'AE' else 'Rs 5 lakh'} at your own cost.

New health cards will be issued in the first week of January.

Thanks,
People Team""")


def n_shipping():
    c = 'AE'
    wb, ship, ins_fee = digits(11), R.randint(40, 300), R.randint(5, 30)
    neg('neg_shipping_insurance', c, ['courier', 'insurance_addon'], 'Aramex <noreply@aramex.com>',
        f'Shipment {wb} booked', f"""Your shipment has been booked.

Waybill: {wb}
Destination: {pick(['Kochi, India', 'Mumbai, India', 'London, UK'])}
Shipping charges: AED {ship}.00
Shipment insurance: AED {ins_fee}.00
Total: AED {ship + ins_fee}.00

Track your shipment on our website.""")


def n_pet_ad():
    ins = pick([ins_by('Sukoon'), ins_by('Orient Insurance'), ins_by('ACKO')])
    c = ins.country
    neg('neg_marketing', c, ['marketing'], sender(ins, 'offers'), 'New: insurance for your pets',
        f"""Your furry friends deserve cover too.

Introducing pet insurance from {ins.brand}: vet visits, surgery and third-party liability, from {'AED 39' if c == 'AE' else 'Rs 299'} a month.

Get a quote today.""")


def n_nominee_update():
    ins = pick([i for i in INSURERS if i.country == 'IN' and 'life_term' in i.lines])
    pol = polno(ins)
    neg('neg_service_request', 'IN', ['service_request', 'policy_number'], sender(ins, 'service'),
        f'Service request {digits(9)} completed', f"""Dear {person('IN')},

Your request to update the nominee under policy {pol} has been completed successfully. The new nominee details will reflect in your policy records within 2 working days.

{ins.brand}""")


def n_address_change():
    ins = pick([i for i in INSURERS if i.country == 'AE'])
    pol = polno(ins)
    neg('neg_service_request', 'AE', ['service_request', 'policy_number'], sender(ins, 'service'),
        'Your details have been updated', f"""Dear Customer,

We have updated the mobile number and email address on policy {pol} as requested. If you did not make this request, please contact us immediately.

{ins.brand} Customer Service""")


NEG_INS = [n_newsletter, n_otp, n_loan_emi, n_card_statement, n_renewal_not_held, n_quote,
           n_payment_link, n_proposal_pending, n_wellness, n_network, n_tax80d, n_ulip_nav,
           n_dividend, n_hospital_bill, n_airline_claim, n_warranty, n_device_protection,
           n_rental_cdw, n_survey, n_event, n_recruit, n_referral, n_bancassurance,
           n_card_cover, n_regulator, n_agm, n_claim_guide, n_vehicle_registration, n_kyc,
           n_hr_enrolment, n_shipping, n_pet_ad, n_nominee_update, n_address_change]


# ================================================================ deposits
class Bank:
    def __init__(self, name, aliases, domain, brand, country, kind):
        self.name, self.aliases, self.domain = name, aliases, domain
        self.brand, self.country, self.kind = brand, country, kind


BANKS = [
    Bank('State Bank of India', ['sbi', 'state bank of india'], 'sbi.co.in', 'SBI', 'IN', 'psu'),
    Bank('HDFC Bank Ltd.', ['hdfc bank', 'hdfc'], 'hdfcbank.net', 'HDFC Bank', 'IN', 'private'),
    Bank('ICICI Bank Limited', ['icici bank', 'icici'], 'icicibank.com', 'ICICI Bank', 'IN', 'private'),
    Bank('Axis Bank Ltd.', ['axis bank', 'axis'], 'axisbank.com', 'Axis Bank', 'IN', 'private'),
    Bank('Kotak Mahindra Bank Ltd.', ['kotak'], 'kotak.com', 'Kotak Mahindra Bank', 'IN', 'private'),
    Bank('IDFC FIRST Bank Limited', ['idfc first', 'idfc'], 'idfcfirstbank.com', 'IDFC FIRST Bank', 'IN', 'private'),
    Bank('Federal Bank Ltd.', ['federal bank'], 'federalbank.co.in', 'Federal Bank', 'IN', 'private'),
    Bank('The South Indian Bank Ltd.', ['south indian bank'], 'sib.bank.in', 'South Indian Bank', 'IN', 'private'),
    Bank('IndusInd Bank Ltd.', ['indusind'], 'indusind.com', 'IndusInd Bank', 'IN', 'private'),
    Bank('Yes Bank Limited', ['yes bank'], 'yesbank.in', 'YES BANK', 'IN', 'private'),
    Bank('Karur Vysya Bank', ['karur vysya', 'kvb'], 'kvb.co.in', 'Karur Vysya Bank', 'IN', 'private'),
    Bank('Bank of Baroda', ['bank of baroda'], 'bankofbaroda.co.in', 'Bank of Baroda', 'IN', 'psu'),
    Bank('Punjab National Bank', ['punjab national bank', 'pnb'], 'pnb.bank.in', 'Punjab National Bank', 'IN', 'psu'),
    Bank('Canara Bank', ['canara'], 'canarabank.bank.in', 'Canara Bank', 'IN', 'psu'),
    Bank('Union Bank of India', ['union bank'], 'unionbankofindia.bank.in', 'Union Bank of India', 'IN', 'psu'),
    Bank('Indian Bank', ['indian bank'], 'indianbank.bank.in', 'Indian Bank', 'IN', 'psu'),
    Bank('AU Small Finance Bank Limited', ['au small finance', 'au bank'], 'aubank.in', 'AU Small Finance Bank', 'IN', 'sfb'),
    Bank('Equitas Small Finance Bank Ltd.', ['equitas'], 'equitasbank.com', 'Equitas Small Finance Bank', 'IN', 'sfb'),
    Bank('Ujjivan Small Finance Bank Ltd.', ['ujjivan'], 'ujjivansfb.in', 'Ujjivan Small Finance Bank', 'IN', 'sfb'),
    Bank('Suryoday Small Finance Bank Ltd.', ['suryoday'], 'suryodaybank.com', 'Suryoday Small Finance Bank', 'IN', 'sfb'),
    Bank('Utkarsh Small Finance Bank Ltd.', ['utkarsh'], 'utkarsh.bank', 'Utkarsh Small Finance Bank', 'IN', 'sfb'),
    Bank('Unity Small Finance Bank Ltd.', ['unity small finance', 'unity bank'], 'theunitybank.com', 'Unity Small Finance Bank', 'IN', 'sfb'),
    Bank('Saraswat Co-operative Bank Ltd.', ['saraswat'], 'saraswatbank.com', 'Saraswat Bank', 'IN', 'coop'),
    Bank('The Cosmos Co-operative Bank Ltd.', ['cosmos'], 'cosmosbank.com', 'Cosmos Bank', 'IN', 'coop'),
    Bank('SVC Co-operative Bank Ltd.', ['svc'], 'svcbank.com', 'SVC Bank', 'IN', 'coop'),
    Bank('TJSB Sahakari Bank Ltd.', ['tjsb'], 'tjsbbank.co.in', 'TJSB Sahakari Bank', 'IN', 'coop'),
    Bank('Bajaj Finance Limited', ['bajaj finance'], 'bajajfinserv.in', 'Bajaj Finance', 'IN', 'nbfc'),
    Bank('Shriram Finance Limited', ['shriram'], 'shriramfinance.in', 'Shriram Finance', 'IN', 'nbfc'),
    Bank('Mahindra & Mahindra Financial Services Limited', ['mahindra finance', 'mahindra & mahindra financial'], 'mahindrafinance.com', 'Mahindra Finance', 'IN', 'nbfc'),
    Bank('Sundaram Finance Limited', ['sundaram finance'], 'sundaramfinance.in', 'Sundaram Finance', 'IN', 'nbfc'),
    Bank('PNB Housing Finance Limited', ['pnb housing'], 'pnbhousing.com', 'PNB Housing Finance', 'IN', 'nbfc'),
    Bank('LIC Housing Finance Limited', ['lic housing'], 'lichousing.com', 'LIC Housing Finance', 'IN', 'nbfc'),
    # UAE
    Bank('Emirates NBD Bank PJSC', ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'Emirates NBD', 'AE', 'conv'),
    Bank('Abu Dhabi Commercial Bank PJSC', ['adcb', 'abu dhabi commercial bank'], 'adcb.com', 'ADCB', 'AE', 'conv'),
    Bank('First Abu Dhabi Bank PJSC', ['fab', 'first abu dhabi bank'], 'bankfab.com', 'FAB', 'AE', 'conv'),
    Bank('Mashreqbank PSC', ['mashreq'], 'mashreq.com', 'Mashreq', 'AE', 'conv'),
    Bank('The National Bank of Ras Al Khaimah (P.S.C.)', ['rakbank', 'rak bank', 'national bank of ras al khaimah'], 'rakbank.ae', 'RAKBANK', 'AE', 'conv'),
    Bank('Commercial Bank of Dubai PSC', ['cbd', 'commercial bank of dubai'], 'cbd.ae', 'CBD', 'AE', 'conv'),
    Bank('National Bank of Fujairah PJSC', ['nbf', 'national bank of fujairah'], 'nbf.ae', 'NBF', 'AE', 'conv'),
    Bank('Dubai Islamic Bank PJSC', ['dubai islamic bank', 'dib'], 'dib.ae', 'Dubai Islamic Bank', 'AE', 'islamic'),
    Bank('Abu Dhabi Islamic Bank PJSC', ['adib', 'abu dhabi islamic bank'], 'adib.ae', 'ADIB', 'AE', 'islamic'),
    Bank('Emirates Islamic Bank PJSC', ['emirates islamic'], 'emiratesislamic.ae', 'Emirates Islamic', 'AE', 'islamic'),
    Bank('Sharjah Islamic Bank PJSC', ['sharjah islamic', 'sib'], 'sib.ae', 'Sharjah Islamic Bank', 'AE', 'islamic'),
    Bank('Ajman Bank PJSC', ['ajman bank'], 'ajmanbank.ae', 'Ajman Bank', 'AE', 'islamic'),
    Bank('HSBC Bank Middle East Limited', ['hsbc'], 'hsbc.ae', 'HSBC', 'AE', 'global'),
    Bank('Standard Chartered Bank', ['standard chartered'], 'sc.com', 'Standard Chartered', 'AE', 'global'),
    Bank('Citibank N.A.', ['citibank', 'citi'], 'citi.com', 'Citibank', 'AE', 'global'),
]


def banks(country=None, kinds=None):
    return [b for b in BANKS if (country is None or b.country == country)
            and (kinds is None or b.kind in kinds)]


def bank_from(b, local=None):
    local = local or pick(['alerts', 'noreply', 'customercare', 'deposits', 'donotreply'])
    return f'{b.brand} <{local}@{b.domain}>'


def D_E(kind, b, cur, **kw):
    e = {'kind': kind, 'bank': b.name, 'bank_aliases': b.aliases, 'currency': cur}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


def depno(b):
    if b.country == 'IN':
        if b.brand == 'SBI':
            return nz_digits(11)
        if b.kind == 'nbfc':
            return pick([f'{pick(["FD", "FDR", "BFL"])}{nz_digits(9)}', nz_digits(12)])
        if b.kind == 'coop':
            return pick([f'{R.randint(1, 99):03d}/{pick(["FD", "TDR", "RIP"])}/{R.randint(1000, 99999)}', nz_digits(15)])
        return pick([nz_digits(14), nz_digits(12), nz_digits(15)])
    return pick([nz_digits(12), f'{nz_digits(4)}{digits(9)}', f'TD{nz_digits(10)}'])


def tenure_text(start, end, style):
    """Tenure the way the advice prints it. Month and year forms are used only
    when the term is a whole number of months; otherwise days."""
    days = (end - start).days
    m = 0
    while add_months(start, m + 1) <= end:
        m += 1
    dd = (end - add_months(start, m)).days
    yy, mm = divmod(m, 12)
    if style == 'days' or (dd and style in ('months', 'y')):
        return f'{days} days'
    if style == 'months':
        return f'{m} months'
    if style == 'ymd':
        return f'{yy} Year(s) {mm} Month(s) {dd} Day(s)'
    return f'{yy} year{"s" if yy != 1 else ""}' + (f' {mm} months' if mm else '')


def mat_in(p, bps, start, end):
    """Indian cumulative FD: quarterly compounding."""
    days = (end - start).days
    r = bps / 10000
    q = days / 91.25
    return int(round(p * (1 + r / 4) ** q))


def mat_simple(p, bps, start, end):
    days = (end - start).days
    return int(round(p * (1 + bps / 10000 * days / 365)))


def rate_txt(bps, style=None):
    style = style or pick(['%', '% p.a.', '% per annum', '%p.a.'])
    return f'{bps / 100:.2f}{style}'


def in_principal():
    return pick([25000, 50000, 75000, 100000, 150000, 200000, 250000, 300000, 500000,
                 1000000, 125000, 40000, 60000]) * 100


def ae_principal():
    return pick([10000, 25000, 50000, 75000, 100000, 150000, 200000, 250000, 500000]) * 100


def in_rate(b, senior=False):
    base = {'psu': (600, 725), 'private': (650, 760), 'sfb': (720, 860), 'coop': (700, 825),
            'nbfc': (700, 860)}[b.kind]
    r = R.randint(*base) // 5 * 5
    return r


def ae_rate():
    return R.randint(250, 480) // 5 * 5


def in_tenure(start):
    t = pick([('d', 444), ('d', 400), ('d', 555), ('m', 12), ('m', 24), ('m', 36), ('m', 15),
              ('m', 18), ('m', 60), ('d', 180), ('d', 333), ('m', 13)])
    return add_days(start, t[1]) if t[0] == 'd' else add_months(start, t[1])


def ae_tenure(start):
    return add_months(start, pick([1, 3, 6, 6, 12, 12, 9]))


# ---------------------------------------------------------------- FD opened
def o_sbi():
    b = BANKS[0]
    rd, ra = recv('IN')
    start = rd
    end = in_tenure(start)
    p = in_principal()
    r = in_rate(b)
    m = mat_in(p, r, start, end)
    no = depno(b)
    stdr = chance(0.5)
    body = f"""Dear Customer,

Your {'e-STDR' if stdr else 'e-TDR'} A/c No. {mask(no)} has been opened on {fd(start, 'slash')} for Rs. {group_in(p // 100)}.00 for a period of {tenure_text(start, end, 'ymd')} at interest rate {r / 100:.2f} % p.a.

Maturity Date : {fd(end, 'slash')}
Maturity Value : Rs. {group_in(m // 100)}.{m % 100:02d}

The deposit receipt is available under e-Services > Fixed Deposit > Print Deposit Receipt.

Thank you for banking with us.
Team OnlineSBI

Please do not reply to this e-mail. This is a system generated alert."""
    add_dep('opened', 'IN', ['psu', 'masked'], 'OnlineSBI <donotreply.sbialerts@sbi.co.in>',
            pick([f'{"e-STDR" if stdr else "e-TDR"} opened successfully', 'Fixed Deposit Opening Confirmation']),
            body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(), maturity_amount_minor=m,
                last4=last4(no)))


def o_private_in():
    b = pick(banks('IN', {'private'}))
    rd, ra = recv('IN')
    start = add_days(rd, -R.randint(0, 1))
    end = in_tenure(start)
    p = in_principal()
    r = in_rate(b)
    cum = chance(0.7)
    m = mat_in(p, r, start, end) if cum else p
    no = depno(b)
    ds = pick(IN_DATE)
    show_m = cum and chance(0.8)
    rows = [('Deposit Number' if chance(0.5) else 'FD Account No.', mask(no) if chance(0.5) else no),
            ('Deposit Amount', amt(p, 'INR')), ('Rate of Interest', rate_txt(r)),
            ('Tenure', tenure_text(start, end, pick(['days', 'ymd', 'months', 'y']))),
            ('Value Date', fd(start, ds)), ('Maturity Date', fd(end, ds))]
    if show_m:
        rows.append(('Maturity Amount', amt(m, 'INR')))
    rows.append(('Interest Payout', 'On maturity (reinvestment)' if cum else pick(['Monthly', 'Quarterly'])))
    rows.append(('Maturity Instruction', pick(['Renew principal and interest', 'Credit to savings account', 'Renew principal, pay interest'])))
    rows.append(('Nominee', 'Registered'))
    alt = chance(0.25)
    head = f'[{b.brand} logo]\n\n' if alt else ''
    body = f"""{head}{salut(person('IN'), 'IN').replace('Policyholder', 'Customer')}

Thank you for booking a Fixed Deposit with {b.brand}. Your deposit details are below:

{kv(rows)}

{'Interest will be credited to your linked savings account.' if not cum else 'Interest will be compounded quarterly and paid on maturity.'} TDS will be deducted as per Income Tax rules if your interest income exceeds the threshold. Submit Form 15G/15H if eligible.

Deposits are insured by DICGC up to Rs. 5 lakh per depositor.

Warm regards,
{b.brand}

This is a system-generated e-mail. Please do not reply."""
    add_dep('opened', 'IN', ['private'] + (['alt_text'] if alt else []) + (['non_cumulative'] if not cum else []),
            bank_from(b), pick(['Fixed Deposit booked successfully', f'Your FD with {b.brand} is open',
                                'Confirmation of your Fixed Deposit']),
            body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(),
                maturity_amount_minor=m if show_m else None, last4=last4(no)))


def o_sms_in():
    b = pick(banks('IN', {'private', 'psu'}))
    rd, ra = recv('IN')
    start = rd
    end = in_tenure(start)
    p = in_principal()
    r = in_rate(b)
    no = depno(b)
    sweep = chance(0.3)
    ds = pick(['dash', 'slash', 'dmon_up', 'dmon'])
    if sweep:
        body = f'{b.brand}: Auto sweep FD {mask(no, 4, "X")[-6:]} of Rs.{group_in(p // 100)}.00 created from your Savings A/c on {fd(start, ds)} @ {r / 100:.2f}% p.a. Maturity: {fd(end, ds)}.'
    else:
        body = pick([
            f'FD of Rs.{group_in(p // 100)}.00 created successfully. FD No XX{last4(no)}. ROI {r / 100:.2f}%. Maturity on {fd(end, ds)}. -{b.brand}',
            f'Dear Customer, your Fixed Deposit {mask(no)} for INR {group_in(p // 100)}.00 is opened on {fd(start, ds)} at {r / 100:.2f}% p.a., maturing on {fd(end, ds)}. - {b.brand}',
        ])
    has_start = 'opened on' in body or 'created from' in body
    add_dep('opened', 'IN', ['sms_style'] + (['sweep'] if sweep else []), bank_from(b, 'alerts'),
            pick(['Fixed Deposit Alert', 'Alert : Update on your account', 'FD created']), body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat() if has_start else None, matures_on=end.isoformat(),
                last4=last4(no)))


def o_sfb_senior():
    b = pick(banks('IN', {'sfb'}))
    rd, ra = recv('IN')
    start = add_days(rd, -R.randint(0, 2))
    end = in_tenure(start)
    p = in_principal()
    card = in_rate(b)
    extra = pick([25, 50, 50, 60])
    eff = card + extra
    m = mat_in(p, eff, start, end)
    no = depno(b)
    ds = pick(IN_DATE)
    style = pick(['split', 'single'])
    if style == 'split':
        rate_rows = [('Card Rate', rate_txt(card)), ('Additional rate (Senior Citizen)', f'{extra / 100:.2f}%'),
                     ('Effective Rate of Interest', rate_txt(eff))]
    else:
        rate_rows = [('Rate of Interest', f'{eff / 100:.2f}% p.a. (includes additional {extra / 100:.2f}% for senior citizens)')]
    rows = [('Customer Name', person('IN')), ('Deposit Account No.', no), ('Scheme', pick(['Cumulative Fixed Deposit', 'Senior Citizen FD - Cumulative', 'Term Deposit (Reinvestment)'])),
            ('Principal Amount', amt(p, 'INR')), *rate_rows, ('Date of Deposit', fd(start, ds)),
            ('Maturity Date', fd(end, ds)), ('Maturity Value', amt(m, 'INR'))]
    body = f"""Dear Customer,

We are pleased to confirm the opening of your fixed deposit with {b.name.rstrip('.')}.

{kv(rows)}

Your deposit is insured under the DICGC scheme up to Rs. 5,00,000 per depositor across all accounts in the bank.

For any assistance, call our 24x7 phone banking or visit your nearest branch.

Regards,
{b.brand}"""
    add_dep('opened', 'IN', ['small_finance_bank', 'senior_citizen'] + (['two_rates'] if style == 'split' else []),
            bank_from(b), pick(['Deposit Opening Confirmation', 'Your Fixed Deposit Advice']), body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=eff,
                start_on=start.isoformat(), matures_on=end.isoformat(), maturity_amount_minor=m,
                last4=last4(no)))


def o_coop():
    b = pick(banks('IN', {'coop'}))
    rd, ra = recv('IN')
    start = add_days(rd, -R.randint(0, 3))
    end = in_tenure(start)
    p = in_principal()
    r = in_rate(b)
    m = mat_in(p, r, start, end)
    no = depno(b)
    ds = pick(['slash', 'dash', 'dot'])
    branch = pick(['Dadar (W)', 'Thane (E)', 'Vile Parle', 'Shivajinagar', 'Malleswaram', 'Andheri (E)'])
    body = f"""{b.name.upper()}
(Scheduled Bank)
{branch} Branch

TERM DEPOSIT RECEIPT - ADVICE

Received from {person('IN').upper()} the sum of Rs. {group_in(p // 100)}.00 (Rupees {in_words(p // 100)} Only) for a fixed period as under:

A/c No.            : {no}
Deposit Date       : {fd(start, ds)}
Period             : {tenure_text(start, end, pick(['days', 'months']))}
Rate of Interest   : {r / 100:.2f}% p.a.
Due Date           : {fd(end, ds)}
Maturity Amount    : Rs. {group_in(m // 100)}.{m % 100:02d}

Interest will be compounded quarterly. Premature payment is subject to the rules of the bank.

Branch Manager
(This is a computer generated advice; the original receipt is held at the branch for safekeeping.)"""
    add_dep('opened', 'IN', ['cooperative', 'legal_letter', 'due_date_word'], bank_from(b, 'branch'),
            pick(['Term Deposit Receipt', 'FD Advice']), body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(), maturity_amount_minor=m,
                last4=last4(no)))


def o_nbfc():
    b = pick(banks('IN', {'nbfc'}))
    rd, ra = recv('IN')
    start = add_days(rd, -R.randint(1, 5))
    end = add_months(start, pick([12, 24, 36, 48, 60, 18, 30]))
    p = pick([25000, 50000, 100000, 200000, 300000, 500000]) * 100
    r = in_rate(b)
    m = mat_in(p, r, start, end)
    no = depno(b)
    ds = pick(IN_DATE)
    body = f"""{salut(person('IN'), 'IN').replace('Policyholder', 'Investor')}

Thank you for investing in {b.brand} Fixed Deposit. We are happy to confirm your deposit. The Fixed Deposit Receipt (FDR) is attached.

FDR Number           : {no}
Scheme               : Cumulative
Deposit Amount       : {amt(p, 'INR')}
Date of Deposit      : {fd(start, ds)}
Tenure               : {tenure_text(start, end, 'months')}
Rate of Interest     : {rate_txt(r)}
Maturity Date        : {fd(end, ds)}
Maturity Amount      : {amt(m, 'INR')}

{b.brand} Fixed Deposits are rated {pick(['CRISIL AAA/STABLE and [ICRA]AAA(Stable)', 'IND AAA/Stable by India Ratings', 'CARE AA+; Stable'])}. Deposits with NBFCs/HFCs are not insured by DICGC.

Regards,
Fixed Deposit Team
{b.name}"""
    add_dep('opened', 'IN', ['corporate_fd', 'nbfc'], bank_from(b, 'fdservice'),
            pick(['Fixed Deposit Confirmation', f'Your FDR {no}', 'Thank you for your investment']),
            body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(), maturity_amount_minor=m,
                last4=last4(no)))


def o_nre():
    b = pick([x for x in banks('IN', {'private', 'psu'}) if x.brand in
              ('HDFC Bank', 'ICICI Bank', 'Federal Bank', 'SBI', 'South Indian Bank', 'Axis Bank', 'Kotak Mahindra Bank')])
    rd, ra = recv('AE')
    start = rd
    end = add_months(start, pick([12, 24, 36, 13]))
    aed_amt = pick([5000, 10000, 15000, 20000, 25000, 40000]) * 100
    fx = R.randint(2360, 2440) / 100
    p = int(round(aed_amt * fx / 100)) * 100
    r = in_rate(b)
    no = depno(b)
    ds = pick(IN_DATE)
    m = mat_in(p, r, start, end)
    show_m = chance(0.5)
    body = f"""Dear Customer,

Your inward remittance has been received and a Fixed Deposit has been booked in your NRE account as per your standing instruction.

Remittance amount: AED {aed_amt // 100:,}.00
Exchange rate: 1 AED = INR {fx:.2f}
Amount credited (INR): {amt(p, 'INR', 'INR ')}

NRE Fixed Deposit details
Deposit No.: {mask(no)}
Principal: {amt(p, 'INR', 'INR ')}
Interest rate: {rate_txt(r)}
Start date: {fd(start, ds)}
Maturity date: {fd(end, ds)}
{('Maturity amount: ' + amt(m, 'INR', 'INR ')) if show_m else ''}

Interest on NRE deposits is exempt from income tax in India. Principal and interest are fully repatriable.

Regards,
NRI Services
{b.name}"""
    add_dep('opened', 'AE', ['nre', 'two_currencies'], bank_from(b, 'nri.alerts'),
            pick(['NRE Fixed Deposit booked', 'Remittance received and FD created']), body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(),
                maturity_amount_minor=m if show_m else None, last4=last4(no)))


def o_ae_conv(usd=False):
    b = pick(banks('AE', {'conv'}))
    rd, ra = recv('AE')
    start = add_days(rd, R.randint(-1, 1))
    end = ae_tenure(start)
    cur = 'USD' if usd else 'AED'
    p = ae_principal() if not usd else pick([10000, 20000, 50000, 100000]) * 100
    r = ae_rate() if not usd else R.randint(320, 470) // 5 * 5
    interest = mat_simple(p, r, start, end) - p
    no = depno(b)
    ds = pick(AE_DATE)
    show_m = chance(0.5)
    rows = [('Deposit account number', mask(no) if chance(0.5) else no), ('Currency', cur),
            ('Deposit amount', amt(p, cur, f'{cur} ')), ('Interest rate', rate_txt(r, '% p.a.')),
            ('Tenor', tenure_text(start, end, 'months')), ('Value date', fd(start, ds)),
            ('Maturity date', fd(end, ds)), ('Interest at maturity', amt(interest, cur, f'{cur} ', True))]
    if show_m:
        rows.append(('Total amount at maturity', amt(p + interest, cur, f'{cur} ', True)))
    rows.append(('At maturity', pick(['Auto-renew principal only', 'Credit to current account', 'Auto-renew principal and interest'])))
    body = f"""{salut(person('AE'), 'AE').replace('Policyholder', 'Customer')}

Thank you for opening a Fixed Deposit with {b.brand}. Here are the details:

{kv(rows)}

Early withdrawal before maturity may result in a lower interest rate and charges as per the Schedule of Charges.

{pick(['Kind regards,', 'Regards,', 'Thank you,'])}
{b.brand}

{b.name} is regulated by the Central Bank of the UAE."""
    add_dep('opened', 'AE', ['conventional'] + (['usd'] if usd else []), bank_from(b),
            pick(['Fixed Deposit confirmation', 'Your deposit has been placed', 'New Fixed Deposit opened']),
            body, ra,
            D_E('opened', b, cur, country='AE', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(),
                maturity_amount_minor=p + interest if show_m else None, last4=last4(no)))


def o_ae_islamic():
    b = pick(banks('AE', {'islamic'}))
    rd, ra = recv('AE')
    start = rd
    end = ae_tenure(start)
    p = ae_principal()
    r = ae_rate()
    no = depno(b)
    ds = pick(AE_DATE)
    struct = pick(['Wakala', 'Mudaraba', 'Murabaha'])
    prof = mat_simple(p, r, start, end) - p
    body = f"""Assalamu Alaikum,

We are pleased to confirm your {struct} Term Deposit with {b.brand}.

Deposit number: {no}
Amount invested: {amt(p, 'AED', 'AED ', True)}
Investment date: {fd(start, ds)}
Maturity date: {fd(end, ds)}
Expected profit rate: {r / 100:.2f}% per annum
Expected profit at maturity: {amt(prof, 'AED', 'AED ', True)}

The expected profit rate is indicative and the actual profit is subject to the performance of the {'investment pool' if struct == 'Mudaraba' else 'Wakala investment'}. All transactions are in accordance with the Fatwa and Shari'a Supervisory Board of {b.brand}.

{b.brand}"""
    add_dep('opened', 'AE', ['islamic', 'expected_profit', 'profit'], bank_from(b),
            pick([f'{struct} deposit confirmation', 'Your Islamic term deposit is booked']), body, ra,
            D_E('opened', b, 'AED', country='AE', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(), last4=last4(no)))


def o_global():
    b = pick(banks('AE', {'global'}))
    rd, ra = recv('AE')
    start = rd
    end = ae_tenure(start)
    p = ae_principal()
    r = ae_rate()
    no = depno(b)
    ds = pick(AE_DATE)
    says_uae = chance(0.6)
    body = f"""Dear Customer,

Your Time Deposit has been placed successfully.

Account: {mask(no)}
Amount: {amt(p, 'AED', 'AED ', True)}
Rate: {r / 100:.3f}% p.a.
Start date: {fd(start, ds)}
Maturity date: {fd(end, ds)}

You can view your deposit in the mobile banking app under Accounts.

{b.brand}{' UAE' if says_uae else ''}
{('Issued by ' + b.name + ', UAE branch, regulated by the Central Bank of the UAE.') if says_uae else 'Please do not reply to this email.'}"""
    add_dep('opened', 'AE', ['global_bank'] + (['says_uae'] if says_uae else []), bank_from(b),
            pick(['Time Deposit confirmation', 'Your deposit has been placed']), body, ra,
            D_E('opened', b, 'AED', country='AE' if says_uae else None, principal_minor=p,
                rate_bps=r, start_on=start.isoformat(), matures_on=end.isoformat(), last4=last4(no)))


def o_subject_only():
    if chance(0.5):
        b = pick(banks('IN', {'private', 'sfb'}))
        rd, ra = recv('IN')
        end = in_tenure(rd)
        p, r, cur, c = in_principal(), in_rate(b), 'INR', 'IN'
        ds = pick(['dmon', 'slash'])
    else:
        b = pick(banks('AE', {'conv'}))
        rd, ra = recv('AE')
        end = ae_tenure(rd)
        p, r, cur, c = ae_principal(), ae_rate(), 'AED', 'AE'
        ds = pick(['slash', 'short'])
    no = depno(b)
    subj = f'FD {mask(no)} opened | {amt(p, cur)} @ {r / 100:.2f}% | matures {fd(end, ds)}'
    body = f"""Dear Customer,

Please find attached the advice for your new fixed deposit. Open the attachment using your date of birth (DDMMYYYY) as the password.

Regards,
{b.brand}

Attachment: FD_Advice_{last4(no)}.pdf"""
    add_dep('opened', c, ['subject_only', 'attachment_name'], bank_from(b), subj, body, ra,
            D_E('opened', b, cur, country=c, principal_minor=p, rate_bps=r,
                matures_on=end.isoformat(), last4=last4(no)))


PSU_SCHEMES = {
    'Bank of Baroda': ['Baroda Advantage Fixed Deposit', 'Baroda Tax Saving Term Deposit', 'Fixed Deposit Reinvestment Plan'],
    'Punjab National Bank': ['PNB Fixed Deposit Scheme', 'Reinvestment Plan'],
    'Canara Bank': ['Kamdhenu Deposit', 'Fixed Deposit'],
    'Union Bank of India': ['Union Fixed Deposit', 'Union Reinvestment Deposit'],
    'Indian Bank': ['IND SUPREME 300 Days', 'Ideal Deposit Scheme (Reinvestment)'],
}


def o_psu():
    b = pick(banks('IN', {'psu'})[1:])
    rd, ra = recv('IN')
    start = rd
    end = in_tenure(start)
    p = in_principal()
    r = in_rate(b)
    m = mat_in(p, r, start, end)
    no = depno(b)
    ds = pick(['slash', 'dash', 'dmon_up'])
    body = f"""Dear Sir/Madam,

Term Deposit opened through Internet Banking.

TD Account Number: {no}
Scheme: {pick(PSU_SCHEMES[b.brand])}
Amount: Rs. {group_in(p // 100)}.00
Period: {tenure_text(start, end, 'days')}
ROI: {r / 100:.2f}
Opening Date: {fd(start, ds)}
Maturity Date: {fd(end, ds)}
Maturity Value: Rs. {group_in(m // 100)}.{m % 100:02d}

The deposit receipt can be printed from Internet Banking. Never share your password, PIN or OTP with anyone.

{b.name}"""
    add_dep('opened', 'IN', ['psu', 'roi_no_percent'], bank_from(b, 'ibanking'),
            pick(['Term Deposit opened', 'TD Account opening confirmation']), body, ra,
            D_E('opened', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(), maturity_amount_minor=m,
                last4=last4(no)))


# ---------------------------------------------------------------- FD renewed (done)
def rn_in():
    b = pick(banks('IN', {'private', 'psu', 'sfb'}))
    rd, ra = recv('IN')
    start = add_days(rd, -R.randint(0, 2))
    end = in_tenure(start)
    old_p = in_principal()
    old_r = in_rate(b)
    p = old_p + round_minor(old_p * R.uniform(0.05, 0.14), 100)
    principal_only = chance(0.35)
    if principal_only:
        p = old_p
    r = in_rate(b)
    m = mat_in(p, r, start, end)
    old = depno(b)
    new = depno(b) if chance(0.5) else old
    ds = pick(IN_DATE)
    lines = []
    if new != old:
        lines += [('Old Deposit No.', mask(old)), ('New Deposit No.', mask(new))]
    else:
        lines += [('Deposit No.', mask(new))]
    lines += [('Renewed Amount', amt(p, 'INR')), ('Renewal Date', fd(start, ds)),
              ('Period', tenure_text(start, end, pick(['days', 'ymd', 'months']))),
              ('Rate of Interest', rate_txt(r)), ('New Maturity Date', fd(end, ds)),
              ('Maturity Amount', amt(m, 'INR'))]
    body = f"""Dear Customer,

Your Fixed Deposit has matured and has been renewed automatically as per your maturity instructions ({'principal renewed, interest credited to your savings account' if principal_only else 'principal and interest renewed'}).

{kv(lines)}

Interest rates are as applicable on the date of renewal. If you wish to change your maturity instructions, please visit NetBanking or your branch.

{b.brand}"""
    add_dep('renewed', 'IN', ['auto_renewed'] + (['old_new_numbers'] if new != old else []),
            bank_from(b), pick(['Your Fixed Deposit has been renewed', 'FD Renewal Advice',
                                'Auto renewal of your deposit']), body, ra,
            D_E('renewed', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(), maturity_amount_minor=m,
                last4=last4(new)))


def rn_ae():
    b = pick(banks('AE', {'conv', 'islamic'}))
    rd, ra = recv('AE')
    start = rd
    end = ae_tenure(start)
    p = ae_principal() + rand_minor(50, 4000)
    r = ae_rate()
    no = depno(b)
    ds = pick(AE_DATE)
    isl = b.kind == 'islamic'
    body = f"""Dear Customer,

Your {'term investment deposit' if isl else 'fixed deposit'} {mask(no)} matured on {fd(start, ds)} and has been rolled over as per your instructions.

New deposit amount: {amt(p, 'AED', 'AED ', True)}
{'Expected profit rate' if isl else 'Interest rate'}: {r / 100:.2f}% p.a.
New maturity date: {fd(end, ds)}

{'The profit for the previous period has been added to the deposit amount.' if chance(0.5) else 'Profit/interest for the previous term has been credited to your account.'}

{b.brand}"""
    add_dep('renewed', 'AE', ['rollover'] + (['islamic', 'expected_profit'] if isl else []), bank_from(b),
            pick(['Deposit rollover confirmation', 'Your deposit has been renewed']), body, ra,
            D_E('renewed', b, 'AED', country='AE', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=end.isoformat(), last4=last4(no)))


def rn_sbi_sms():
    b = BANKS[0]
    rd, ra = recv('IN')
    end = in_tenure(rd)
    p = in_principal() + rand_minor(500, 9000)
    r = in_rate(b)
    no = depno(b)
    body = f'Your TDR A/c No. {mask(no)} has been renewed on {fd(rd, "slash")} for Rs.{group_in(p // 100)}.{p % 100:02d} @ {r / 100:.2f}% upto {fd(end, "slash")}. -SBI'
    add_dep('renewed', 'IN', ['sms_style', 'psu'], 'SBI <sbialerts@sbi.co.in>', 'Deposit renewed', body, ra,
            D_E('renewed', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=rd.isoformat(), matures_on=end.isoformat(), last4=last4(no)))


# ---------------------------------------------------------------- FD renewal notice (coming)
def rnn_in():
    b = pick(banks('IN'))
    rd, ra = recv('IN')
    mat = add_days(rd, R.randint(5, 20))
    start = add_months(mat, -pick([12, 24, 36]))
    p = in_principal()
    r = in_rate(b)
    no = depno(b)
    ds = pick(IN_DATE)
    show_start = chance(0.4)
    show_rate = chance(0.7)
    body = f"""Dear Customer,

This is to inform you that your Fixed Deposit No. {mask(no)} for {amt(p, 'INR')} {('opened on ' + fd(start, ds) + ' ') if show_start else ''}will mature on {fd(mat, ds)}.

As per your maturity instruction, the deposit will be renewed automatically for the same period at the interest rate prevailing on the date of maturity.{(' Current rate of interest on the deposit: ' + rate_txt(r) + '.') if show_rate else ''}

If you wish to change the instruction, please do so before the maturity date through NetBanking or at the branch.

{b.brand}"""
    add_dep('renewal_notice', 'IN', ['auto_renewal_notice'], bank_from(b),
            pick(['Your FD is maturing soon', 'Maturity intimation of your Fixed Deposit',
                  f'FD {mask(no)} will be auto renewed']), body, ra,
            D_E('renewed', b, 'INR', kind_alt='matured', country='IN' if b.kind != 'global' else None,
                principal_minor=p, rate_bps=r if show_rate else None,
                start_on=start.isoformat() if show_start else None, matures_on=mat.isoformat(),
                last4=last4(no)))


def rnn_ae():
    b = pick(banks('AE', {'conv', 'islamic', 'global'}))
    rd, ra = recv('AE')
    mat = add_days(rd, R.randint(3, 15))
    p = ae_principal()
    r = ae_rate()
    no = depno(b)
    ds = pick(AE_DATE)
    isl = b.kind == 'islamic'
    says_uae = b.kind != 'global' or chance(0.5)
    body = f"""Dear Valued Customer,

Your {'investment deposit' if isl else 'fixed deposit'} {no[-4:].rjust(len(no), '*')} of {amt(p, 'AED', 'AED ', True)} {'at an expected profit rate of' if isl else 'at'} {r / 100:.2f}% p.a. will mature on {fd(mat, ds)}.

It will be automatically renewed for the same tenor at the rate applicable on the renewal date unless you tell us otherwise at least two working days before maturity.

{b.brand}{' UAE' if b.kind == 'global' and says_uae else ''}"""
    add_dep('renewal_notice', 'AE', ['rollover_notice'] + (['islamic'] if isl else []), bank_from(b),
            pick(['Upcoming deposit maturity', 'Your deposit matures soon']), body, ra,
            D_E('renewed', b, 'AED', kind_alt='matured', country='AE' if says_uae else None,
                principal_minor=p, rate_bps=r, matures_on=mat.isoformat(), last4=last4(no)))


# ---------------------------------------------------------------- FD matured
def m_in():
    b = pick(banks('IN'))
    if b.kind == 'global':
        b = BANKS[1]
    rd, ra = recv('IN')
    mat = add_days(rd, -R.randint(0, 2))
    start = add_months(mat, -pick([12, 24, 15, 36]))
    p = in_principal()
    r = in_rate(b)
    gross = mat_in(p, r, start, mat)
    tds = round_minor((gross - p) * 0.10, 1) if chance(0.5) else 0
    net = gross - tds
    no = depno(b)
    ds = pick(IN_DATE)
    rows = [('Deposit No.', mask(no)), ('Principal', amt(p, 'INR')), ('Rate of Interest', rate_txt(r)),
            ('Date of Deposit', fd(start, ds)), ('Maturity Date', fd(mat, ds)),
            ('Gross Maturity Amount', amt(gross, 'INR'))]
    if tds:
        rows += [('TDS Deducted', amt(tds, 'INR')), ('Net Amount Credited', amt(net, 'INR'))]
    else:
        rows += [('Amount Credited', amt(net, 'INR'))]
    body = f"""Dear Customer,

Your Fixed Deposit has matured and the proceeds have been credited to your {'savings' if b.kind != 'nbfc' else 'registered bank'} account {'XXXXXXXX' + digits(4)}.

{kv(rows)}

{'TDS certificate (Form 16A) will be available after the end of the quarter.' if tds else 'No TDS was deducted as Form 15G/15H is on record.'}

Thank you for banking with us.
{b.brand}"""
    add_dep('matured', 'IN', ['maturity_credit'] + (['tds', 'gross_and_net'] if tds else []) +
            ([b.kind] if b.kind in ('nbfc', 'coop', 'sfb') else []), bank_from(b),
            pick(['Fixed Deposit matured - proceeds credited', 'Maturity of your FD', 'FD maturity payout']),
            body, ra,
            D_E('matured', b, 'INR', country='IN', principal_minor=p, rate_bps=r,
                start_on=start.isoformat(), matures_on=mat.isoformat(), maturity_amount_minor=gross,
                last4=last4(no)))


def m_ae():
    b = pick(banks('AE', {'conv', 'islamic'}))
    rd, ra = recv('AE')
    mat = rd
    start = add_months(mat, -pick([3, 6, 12]))
    p = ae_principal()
    r = ae_rate()
    tot = mat_simple(p, r, start, mat)
    no = depno(b)
    ds = pick(AE_DATE)
    isl = b.kind == 'islamic'
    word = 'profit' if isl else 'interest'
    body = f"""Dear Customer,

Your {'term investment' if isl else 'fixed deposit'} {mask(no)} matured on {fd(mat, ds)}.

Principal: {amt(p, 'AED', 'AED ', True)}
{word.capitalize()} earned: {amt(tot - p, 'AED', 'AED ', True)}
Total maturity amount: {amt(tot, 'AED', 'AED ', True)}

The total amount has been credited to your account ending {digits(4)}. Thinking of reinvesting? Check today's rates in the app.

{b.brand}"""
    add_dep('matured', 'AE', ['maturity_credit'] + (['islamic', 'profit'] if isl else []), bank_from(b),
            pick(['Your deposit has matured', 'Deposit maturity credit']), body, ra,
            D_E('matured', b, 'AED', country='AE', principal_minor=p, matures_on=mat.isoformat(),
                maturity_amount_minor=tot, last4=last4(no)))


def m_sms():
    if chance(0.5):
        b = pick(banks('IN', {'private', 'psu', 'sfb'}))
        rd, ra = recv('IN')
        g = in_principal() + rand_minor(1000, 40000)
        no = depno(b)
        body = f'{b.brand}: Your FD {mask(no)} has matured on {fd(rd, "dash")}. Maturity amount Rs.{group_in(g // 100)}.{g % 100:02d} credited to A/c XX{digits(4)}.'
        c, cur = 'IN', 'INR'
    else:
        b = pick(banks('AE', {'conv'}))
        rd, ra = recv('AE')
        g = ae_principal() + rand_minor(100, 3000)
        no = depno(b)
        body = f'Your deposit {mask(no)} matured on {fd(rd, "slash")}. AED {g // 100:,}.{g % 100:02d} has been credited to your account. {b.brand}'
        c, cur = 'AE', 'AED'
    add_dep('matured', c, ['sms_style'], bank_from(b, 'alerts'), 'Deposit matured', body, ra,
            D_E('matured', b, cur, country=c, matures_on=rd.isoformat(), maturity_amount_minor=g,
                last4=last4(no)))


# ---------------------------------------------------------------- FD closed early
def cl_in():
    b = pick(banks('IN', {'private', 'psu', 'sfb', 'coop'}))
    rd, ra = recv('IN')
    start = add_months(rd, -R.randint(3, 14))
    orig_end = add_months(start, pick([24, 36]))
    p = in_principal()
    r = in_rate(b)
    pen = pick([50, 100])
    applic = R.randint(550, r - 25) // 5 * 5
    paid = applic - pen
    interest = round_minor(p * paid / 10000 * (rd - start).days / 365, 1)
    no = depno(b)
    ds = pick(IN_DATE)
    two_rates = chance(0.6)
    rows = [('Deposit No.', mask(no)), ('Principal', amt(p, 'INR')), ('Date of Deposit', fd(start, ds)),
            ('Date of Closure', fd(rd, ds))]
    if two_rates:
        rows += [('Contracted Rate', rate_txt(r)),
                 ('Rate applicable for period run', rate_txt(applic)),
                 ('Penalty', f'{pen / 100:.2f}%'), ('Interest paid at', rate_txt(paid))]
    else:
        rows += [('Rate of Interest (contracted)', rate_txt(r))]
    rows += [('Interest paid', amt(interest, 'INR')), ('Amount credited', amt(p + interest, 'INR'))]
    body = f"""Dear Customer,

As requested, your Fixed Deposit has been closed before maturity and the proceeds credited to your savings account.

{kv(rows)}

{'Interest for premature withdrawal is paid at the rate applicable for the period the deposit remained with the bank, less the penalty.' if two_rates else 'Interest has been recalculated as per the bank premature withdrawal policy.'}

{b.brand}"""
    add_dep('closed', 'IN', ['premature'] + (['two_rates'] if two_rates else ['single_rate']), bank_from(b),
            pick(['Premature closure of Fixed Deposit', 'FD closed successfully', 'Your FD has been closed']),
            body, ra,
            D_E('closed', b, 'INR', country='IN', principal_minor=p,
                rate_bps=None if two_rates else r, start_on=start.isoformat(), last4=last4(no)))


def cl_ae():
    b = pick(banks('AE', {'conv', 'islamic'}))
    rd, ra = recv('AE')
    p = ae_principal()
    no = depno(b)
    ds = pick(AE_DATE)
    isl = b.kind == 'islamic'
    body = f"""Dear Customer,

Your request to break your {'investment deposit' if isl else 'fixed deposit'} {mask(no)} has been completed on {fd(rd, ds)}.

Deposit amount: {amt(p, 'AED', 'AED ', True)}
{'Profit' if isl else 'Interest'} paid: {amt(rand_minor(0, 900), 'AED', 'AED ', True)} {'(profit adjusted for early withdrawal as per the Mudaraba terms)' if isl else '(reduced rate for early withdrawal)'}
Credited to account: ending {digits(4)}

{b.brand}"""
    add_dep('closed', 'AE', ['premature', 'early_withdrawal'] + (['islamic'] if isl else []), bank_from(b),
            pick(['Deposit closed before maturity', 'Early withdrawal confirmation']), body, ra,
            D_E('closed', b, 'AED', country='AE', principal_minor=p, last4=last4(no)))


def cl_sms():
    b = pick(banks('IN', {'private', 'psu'}))
    rd, ra = recv('IN')
    p = in_principal()
    no = depno(b)
    body = f'FD {mask(no)} of Rs.{group_in(p // 100)}.00 closed prematurely on {fd(rd, "dmon_up")}. Proceeds credited to your A/c. If not done by you, call us. -{b.brand}'
    add_dep('closed', 'IN', ['premature', 'sms_style'], bank_from(b, 'alerts'),
            'FD closure alert', body, ra,
            D_E('closed', b, 'INR', country='IN', principal_minor=p, last4=last4(no)))


# ---------------------------------------------------------------- FD negatives
def fneg(source, country, tags, frm, subject, body):
    _, ra = recv(country)
    add_dep(source, country, tags, frm, subject, body, ra, None)


def fn_rate_card():
    if chance(0.6):
        b = pick(banks('IN', {'private', 'psu', 'sfb'}))
        rows = '\n'.join(f'{t:<28} {r / 100:.2f}%     {(r + 50) / 100:.2f}%' for t, r in
                         [('7 days to 45 days', 300), ('46 days to 179 days', 550),
                          ('180 days to 1 year', 625), ('1 year to 15 months', 710),
                          ('444 days (special)', 745), ('2 years to 3 years', 700),
                          ('5 years to 10 years', 650)])
        fneg('fneg_rate_card', 'IN', ['rate_card', 'marketing'], bank_from(b, 'offers'),
             pick(['Revised Fixed Deposit rates effective today', 'Earn up to 7.95% p.a. on Fixed Deposits']),
             f"""Dear Customer,

We have revised our interest rates on domestic term deposits below Rs. 3 crore with effect from {fd(D(2026, 12, R.randint(1, 20)), 'long')}.

Tenure                       General   Senior Citizen
{rows}

Book an FD in 2 minutes on NetBanking or our app. Rates are subject to change without notice.

{b.brand}""")
    else:
        b = pick(banks('AE', {'conv', 'islamic'}))
        fneg('fneg_rate_card', 'AE', ['rate_card', 'marketing'], bank_from(b, 'offers'),
             'Lock in today\'s fixed deposit rates',
             f"""Grow your savings with a {b.brand} {'Term Investment' if b.kind == 'islamic' else 'Fixed Deposit'}.

1 month: {ae_rate() / 100:.2f}% p.a.
3 months: {ae_rate() / 100:.2f}% p.a.
6 months: {ae_rate() / 100:.2f}% p.a.
12 months: {ae_rate() / 100:.2f}% p.a.

Minimum deposit AED 10,000. Open instantly in the app. Terms and conditions apply.""")


def fn_calculator():
    c = pick(['IN', 'AE'])
    b = pick(banks(c, {'private', 'sfb', 'nbfc'} if c == 'IN' else {'conv'}))
    cur = 'INR' if c == 'IN' else 'AED'
    p = in_principal() if c == 'IN' else ae_principal()
    r = in_rate(b) if c == 'IN' else ae_rate()
    s = D(2026, 12, 20)
    e = add_years(s, pick([1, 2, 3]))
    m = mat_in(p, r, s, e) if c == 'IN' else mat_simple(p, r, s, e)
    fneg('fneg_calculator', c, ['calculator', 'illustration'], bank_from(b, 'offers'),
         'See how much your money can grow',
         f"""Hi,

Here's an illustration based on what you entered in our FD calculator:

Deposit amount: {amt(p, cur)}
Interest rate: {r / 100:.2f}% p.a.
Tenure: {(e - s).days // 365} year(s)
Maturity value: {amt(m, cur)}

This is only an illustration. Actual returns depend on the rate on the date of booking. Ready to invest? Book your FD now.

{b.brand}""")


def fn_interest_cert():
    b = pick(banks('IN', {'private', 'psu', 'sfb', 'nbfc'}))
    fneg('fneg_interest_cert', 'IN', ['interest_certificate', 'tax'], bank_from(b, 'statements'),
         pick(['Interest certificate for FY 2025-26', 'Your deposit interest certificate']),
         f"""Dear Customer,

Please find attached your interest certificate for the financial year 2025-26 for all deposits held with us.

Total interest paid/accrued: {amt(rand_minor(5000, 90000), 'INR')}
TDS deducted: {amt(rand_minor(0, 9000), 'INR')}

The attachment is password protected. Use the first 4 letters of your PAN in upper case followed by your date of birth in DDMM format.

{b.brand}""")


def fn_tds_cert():
    b = pick(banks('IN', {'private', 'psu', 'nbfc'}))
    fneg('fneg_tds_cert', 'IN', ['tds', 'form16a'], bank_from(b, 'tds'),
         f'Form 16A for Quarter {pick(["1", "2"])} FY 2026-27',
         f"""Dear Customer,

Form 16A (TDS certificate) for TDS deducted on interest from your term deposits for the quarter ending {pick(['30-Jun-2026', '30-Sep-2026'])} is attached.

PAN: XXXXX{digits(4)}X
Amount paid/credited: {amt(rand_minor(4000, 60000), 'INR')}
Tax deducted: {amt(rand_minor(400, 6000), 'INR')}

You can verify the TDS in Form 26AS / AIS on the income tax portal.

{b.brand}""")


def fn_15g():
    b = pick(banks('IN'))
    fneg('fneg_15g', 'IN', ['form15g', 'tax'], bank_from(b),
         'Submit Form 15G/15H to avoid TDS on your deposits',
         f"""Dear Customer,

If your total income is below the taxable limit, submit Form 15G (or Form 15H if you are a senior citizen) for FY 2026-27 to avoid TDS on interest from your fixed deposits. You can submit it online in a few clicks.

{b.brand}""")


def fn_ppf():
    b = pick(banks('IN', {'psu', 'private'}))
    a = rand_minor(5000, 60000, False)
    fneg('fneg_ppf', 'IN', ['ppf', 'small_savings'], bank_from(b),
         pick(['PPF deposit successful', 'Public Provident Fund - contribution received']),
         f"""Dear Customer,

Your deposit of {amt(a, 'INR')} to PPF Account No. XXXXXXX{digits(4)} on {fd(D(2026, 12, R.randint(1, 20)), 'slash')} is successful.

Total deposits in FY 2026-27: {amt(a + rand_minor(0, 80000, False), 'INR')}
Maximum allowed in a financial year: Rs. 1,50,000

Current rate of interest on PPF: 7.10% p.a. (compounded annually). Maturity of account: 15 years from the end of the year of opening.

{b.brand}""")


def fn_rd():
    c = pick(['IN', 'IN', 'AE'])
    b = pick(banks(c, {'private', 'psu', 'sfb'} if c == 'IN' else {'conv'}))
    cur = 'INR' if c == 'IN' else 'AED'
    inst = rand_minor(1000, 20000, False) if c == 'IN' else rand_minor(500, 5000, False)
    r = in_rate(b) if c == 'IN' else ae_rate()
    opened = chance(0.5)
    if opened:
        body = f"""Dear Customer,

Your Recurring Deposit account {mask(depno(b))} has been opened.

Monthly instalment: {amt(inst, cur)}
Tenure: {pick([12, 24, 36])} months
Rate of interest: {r / 100:.2f}% p.a.
First instalment debited on: {fd(D(2026, 12, R.randint(1, 20)), 'long')}

Instalments will be debited from your savings account on the same date every month.

{b.brand}"""
        subj = 'Recurring Deposit opened successfully'
    else:
        body = f'Your RD instalment of {amt(inst, cur)} for RD A/c {mask(depno(b))} has been debited on {fd(D(2026, 12, R.randint(1, 20)), "dash")}. Instalments paid: {R.randint(2, 30)}. -{b.brand}'
        subj = 'RD instalment debited'
    fneg('fneg_rd', c, ['recurring_deposit'] + (['rd_opened'] if opened else ['sms_style']),
         bank_from(b), subj, body)


def fn_small_savings():
    kind = pick(['NSC', 'KVP', 'SSY', 'SCSS', 'MIS'])
    text = {
        'NSC': f'National Savings Certificate (VIII Issue) No. {digits(2)}{pick("ABCDEF")}{digits(6)} for {amt(rand_minor(10, 100, False) * 1000, "INR")} purchased on {fd(D(2026, 12, R.randint(1, 20)), "slash")}. Interest 7.7% p.a. compounded annually, maturity after 5 years.',
        'KVP': f'Kisan Vikas Patra for {amt(rand_minor(10, 100, False) * 1000, "INR")} issued. The amount doubles in 115 months at the current rate of 7.5% p.a.',
        'SSY': f'Deposit of {amt(rand_minor(5, 50, False) * 1000, "INR")} in Sukanya Samriddhi Account XXXX{digits(4)} received. Current interest rate 8.2% p.a.',
        'SCSS': f'Your Senior Citizens Savings Scheme account XXXX{digits(4)} interest of {amt(rand_minor(5000, 30000), "INR")} for the quarter has been credited. Rate 8.2% p.a.',
        'MIS': f'Monthly interest of {amt(rand_minor(2000, 9000), "INR")} under Post Office Monthly Income Scheme account XXXX{digits(4)} credited to your savings account.',
    }[kind]
    fneg('fneg_small_savings', 'IN', ['small_savings', kind.lower()],
         pick(['India Post <noreply@indiapost.gov.in>', 'SBI <sbialerts@sbi.co.in>',
               'Bank of Baroda <alerts@bankofbaroda.co.in>']),
         f'{kind} transaction confirmation', f'Dear Customer,\n\n{text}\n\nThank you.')


def fn_sb_interest():
    c = pick(['IN', 'AE'])
    b = pick(banks(c, {'private', 'psu'} if c == 'IN' else {'conv', 'islamic'}))
    cur = 'INR' if c == 'IN' else 'AED'
    fneg('fneg_sb_interest', c, ['savings_interest', 'sms_style'], bank_from(b, 'alerts'),
         'Interest credited',
         f'Interest of {amt(rand_minor(20, 3000), cur)} has been credited to your Savings A/c XX{digits(4)} on {fd(D(2026, 12, R.randint(1, 20)), "dash")}. Avl Bal: {amt(rand_minor(10000, 900000), cur)}. -{b.brand}')


def fn_fd_interest_payout():
    b = pick(banks('IN', {'private', 'psu', 'sfb', 'nbfc'}))
    no = depno(b)
    fneg('fneg_fd_interest_payout', 'IN', ['interest_payout', 'fd_number'], bank_from(b, 'alerts'),
         pick(['Monthly interest credited on your FD', 'FD interest payout']),
         f'Dear Customer, interest of {amt(rand_minor(500, 9000), "INR")} on your Fixed Deposit {mask(no)} for the period ending {fd(D(2026, 11, 30), "dmon")} has been credited to your account XX{digits(4)}. - {b.brand}')


def fn_lien():
    b = pick(banks('IN', {'private', 'psu'}))
    no = depno(b)
    fneg('fneg_lien', 'IN', ['lien', 'fd_number'], bank_from(b),
         'Lien marked on your Fixed Deposit',
         f"""Dear Customer,

A lien of {amt(in_principal(), 'INR')} has been marked on your Fixed Deposit {mask(no)} towards {pick(['the overdraft facility against deposit', 'a bank guarantee issued on your request', 'your secured credit card'])}. The deposit cannot be closed or withdrawn until the lien is removed.

{b.brand}""")


def fn_nomination():
    c = pick(['IN', 'AE'])
    b = pick(banks(c))
    no = depno(b)
    fneg('fneg_nomination', c, ['nomination', 'fd_number'], bank_from(b),
         'Nomination updated for your deposit',
         f"""Dear Customer,

The nominee details for your deposit account {mask(no)} have been updated as requested on {fd(D(2026, 12, R.randint(1, 20)), 'long')}. If you did not make this request, please contact us immediately.

{b.brand}""")


def fn_loan_against_fd():
    b = pick(banks('IN', {'private', 'psu'}))
    fneg('fneg_loan_against_fd', 'IN', ['loan', 'fd_word'], bank_from(b, 'offers'),
         'Need funds? Get an instant loan against your FD',
         f"""Dear Customer,

Why break your Fixed Deposit? Get an overdraft of up to 90% of your FD value instantly at just 2% above your FD rate. No processing fee, no paperwork.

Apply on NetBanking > Loans > Loan against FD.

{b.brand}""")


def fn_secured_card():
    b = pick(banks('IN', {'private', 'sfb'}))
    fneg('fneg_secured_card', 'IN', ['secured_card', 'fd_word'], bank_from(b, 'cards'),
         'Your FD-backed credit card is approved',
         f"""Congratulations! Your secured credit card against Fixed Deposit has been approved with a credit limit of {amt(in_principal() * 9 // 10, 'INR')}. Your card will be delivered in 7 working days.

{b.brand}""")


def fn_booking_failed():
    c = pick(['IN', 'AE'])
    b = pick(banks(c, {'private', 'sfb'} if c == 'IN' else {'conv'}))
    cur = 'INR' if c == 'IN' else 'AED'
    p = in_principal() if c == 'IN' else ae_principal()
    fneg('fneg_booking_failed', c, ['failed', 'refund'], bank_from(b),
         'Fixed Deposit request could not be processed',
         f"""Dear Customer,

We could not book your Fixed Deposit of {amt(p, cur)} requested on {fd(D(2026, 12, R.randint(1, 20)), 'long')} due to a technical issue. The amount, if debited, will be reversed to your account within 2 working days.

Please try again later.
{b.brand}""")


def fn_newsletter():
    c = pick(['IN', 'AE'])
    b = pick(banks(c))
    cur = 'INR' if c == 'IN' else 'AED'
    p = 100000 * 100 if c == 'IN' else 100000 * 100
    fneg('fneg_newsletter_illustration', c, ['newsletter', 'illustration'], bank_from(b, 'newsletter'),
         'Your money, explained: December edition',
         f"""This month: FDs vs debt funds - which suits you?

Example: {amt(p, cur, decimals=False)} kept for 3 years at 7% grows to about {amt(int(p * 1.231), cur, decimals=False)} with quarterly compounding.

Also inside: how a laddering strategy keeps your money liquid, and 3 tax tips before March.

Read more on our blog. You're receiving this because you're a {b.brand} customer. Unsubscribe.""")


def fn_senior_ad():
    b = pick(banks('IN', {'sfb', 'private'}))
    fneg('fneg_senior_ad', 'IN', ['marketing', 'senior_citizen'], bank_from(b, 'offers'),
         'Special FD rate for senior citizens: up to 8.75%',
         f"""For our senior customers: earn up to 8.75% p.a. on a 2 year Fixed Deposit. Additional 0.50% over regular rates. Open from home with video KYC.

{b.brand}. Rates as on {fd(D(2026, 12, R.randint(1, 20)), 'long')}. T&C apply.""")


def fn_corporate_ad():
    b = pick(banks('IN', {'nbfc'}))
    fneg('fneg_corporate_ad', 'IN', ['marketing', 'corporate_fd'], bank_from(b, 'offers'),
         f'{b.brand} FD: earn up to 8.60% with AAA safety',
         f"""Invest in {b.brand} Fixed Deposits and earn up to 8.60% p.a. Rated AAA for safety. Start with just Rs. 15,000.

Invest online in 5 minutes. Interest payout monthly, quarterly, half-yearly, annually or on maturity.

Read the application form carefully before investing. Deposits are not insured by DICGC.""")


def fn_ncd():
    fneg('fneg_ncd', 'IN', ['ncd', 'bond_offer'], pick(['Zerodha <noreply@zerodha.com>', 'ICICI Securities <service@icicisecurities.com>']),
         'Public issue of secured NCDs opens today',
         f"""{pick(['Muthoot Finance', 'IIFL Finance', 'Edelweiss Financial Services', 'Shriram Finance'])} Secured Redeemable NCDs - Public Issue

Issue opens: {fd(D(2026, 12, R.randint(10, 20)), 'long')}
Coupon: up to {R.randint(900, 1050) / 100:.2f}% p.a.
Tenor: 24 to 60 months
Face value: Rs. 1,000 per NCD, minimum application Rs. 10,000
Rating: CRISIL AA/Stable

Apply through your trading account. Investments in debt securities are subject to risks.""")


def fn_sukuk():
    fneg('fneg_sukuk', 'AE', ['sukuk', 'investment'], pick(['Emirates NBD <wealth@emiratesnbd.com>', 'ADIB <wealth@adib.ae>']),
         'New sukuk offering for Priority customers',
         f"""Diversify with a 5 year USD sukuk issued by a GCC sovereign, expected profit rate {R.randint(450, 560) / 100:.2f}% p.a., paid semi-annually. Minimum investment USD 200,000.

Speak to your relationship manager. Investment products are not deposits and are subject to risk, including loss of principal.""")


def fn_debt_fund():
    fneg('fneg_debt_fund', 'IN', ['mutual_fund'], pick(['CAMS <donotreply@camsonline.com>', 'KFintech <noreply@kfintech.com>']),
         'Transaction confirmation: purchase in debt fund',
         f"""Dear Investor,

Your purchase of {amt(rand_minor(10000, 200000), 'INR')} in {pick(['HDFC Corporate Bond Fund - Direct Growth', 'ICICI Prudential Short Term Fund - Direct', 'SBI Magnum Gilt Fund - Direct Growth'])} has been processed.

Folio: {digits(10)}/{digits(2)}
NAV: {R.randint(20, 90)}.{digits(4)}
Units allotted: {R.randint(100, 5000)}.{digits(3)}

Mutual fund investments are subject to market risks. Read all scheme related documents carefully.""")


def fn_fmp():
    fneg('fneg_fmp', 'IN', ['mutual_fund', 'maturity_word'], 'CAMS <donotreply@camsonline.com>',
         'Maturity of Fixed Maturity Plan - Series 47',
         f"""Dear Investor,

The scheme {pick(['Aditya Birla Sun Life Fixed Term Plan', 'Nippon India Fixed Horizon Fund', 'SBI Fixed Maturity Plan'])} - Series {R.randint(30, 99)} (1140 days) matured on {fd(D(2026, 12, R.randint(1, 20)), 'dmon')}. Redemption proceeds of {amt(rand_minor(50000, 500000), 'INR')} have been credited to your bank account.

Folio: {digits(10)}""")


def fn_sgb_interest():
    fneg('fneg_sgb_interest', 'IN', ['sgb', 'interest'], pick(['RBI Retail Direct <noreply@rbiretaildirect.org.in>', 'HDFC Bank <alerts@hdfcbank.net>']),
         'Semi-annual interest on Sovereign Gold Bond credited',
         f'Interest of {amt(rand_minor(500, 5000), "INR")} at 2.50% p.a. on your Sovereign Gold Bond holding (SGB 2020-21 Series {pick(["IV", "VII", "IX"])}) has been credited to your bank account.')


def fn_statement_summary():
    c = pick(['IN', 'AE'])
    b = pick(banks(c, {'private', 'psu'} if c == 'IN' else {'conv'}))
    cur = 'INR' if c == 'IN' else 'AED'
    fds = '\n'.join(f'{mask(depno(b))}   {amt(in_principal() if c == "IN" else ae_principal(), cur)}   {fd(D(2027, R.randint(1, 12), R.randint(1, 28)), "dmon")}' for _ in range(R.randint(2, 3)))
    fneg('fneg_statement_summary', c, ['statement', 'deposit_summary'], bank_from(b, 'estatement'),
         f'Your {b.brand} account statement for November 2026',
         f"""Dear Customer,

Your consolidated account statement for November 2026 is attached.

Relationship summary
Savings account balance: {amt(rand_minor(10000, 900000), cur)}
Deposits:
Deposit No.            Amount            Maturity
{fds}

Please check the statement and report any discrepancy within 30 days.""")


def fn_otp():
    c = pick(['IN', 'AE'])
    b = pick(banks(c))
    fneg('fneg_otp', c, ['otp', 'very_short'], bank_from(b, 'otp'), 'One Time Password',
         f'{digits(6)} is the OTP for booking a Fixed Deposit of {amt(in_principal() if c == "IN" else ae_principal(), "INR" if c == "IN" else "AED")} on {b.brand}. Valid for 5 mins. Do not share it with anyone.')


def fn_security_deposit():
    which = pick(['dewa', 'ejari', 'rental', 'kseb'])
    if which == 'dewa':
        fneg('fneg_security_deposit', 'AE', ['utility', 'deposit_word'], 'DEWA <noreply@dewa.gov.ae>',
             'Security deposit refund',
             f'Your DEWA account {digits(10)} has been deactivated. The security deposit of AED {pick(["2,000", "4,000", "1,000"])}.00 will be refunded to your bank account within 10 working days.')
    elif which == 'ejari':
        fneg('fneg_security_deposit', 'AE', ['landlord', 'deposit_word'], 'Property Management <leasing@harbourview-properties.example>',
             'Tenancy contract renewal and security deposit',
             f'Dear Tenant,\n\nYour tenancy contract for unit {R.randint(101, 2409)} is renewed until {fd(D(2027, 12, R.randint(1, 28)), "long")}. The security deposit of AED {R.randint(5, 12)},000.00 held by us will carry forward to the new contract.\n\nLeasing Team')
    elif which == 'rental':
        fneg('fneg_security_deposit', 'AE', ['card_hold', 'deposit_word'], 'Mashreq <alerts@mashreq.com>',
             'Card transaction alert',
             f'A pre-authorisation of AED 1,500.00 (security deposit) was placed on your card ending {digits(4)} at {pick(["HERTZ DXB T3", "BUDGET RENT A CAR", "ROVE HOTELS"])}. The hold will be released after the merchant completes the transaction.')
    else:
        fneg('fneg_security_deposit', 'IN', ['utility', 'deposit_word'], 'KSEB <noreply@kseb.in>',
             'Additional cash deposit demand',
             f'Dear Consumer, an additional cash deposit (ACD) of Rs. {R.randint(300, 2500)} is payable with your next electricity bill for consumer no. {digits(13)} as per the annual review of security deposit.')


def fn_dicgc():
    b = pick(banks('IN', {'coop', 'sfb'}))
    fneg('fneg_dicgc', 'IN', ['dicgc', 'insurance_word'], bank_from(b),
         'Your deposits are insured',
         f'Dear Depositor,\n\nDeposits held with {b.name} are insured by the Deposit Insurance and Credit Guarantee Corporation (DICGC) up to Rs. 5,00,000 per depositor, covering principal and interest, in all accounts held in the same capacity and right.\n\n{b.brand}')


def fn_savings_rate():
    b = pick(banks('IN', {'private', 'sfb'}))
    fneg('fneg_savings_rate', 'IN', ['rate_change'], bank_from(b),
         'Change in savings account interest rates',
         f'Dear Customer,\n\nWith effect from {fd(D(2027, 1, 1), "long")}, interest on savings account balances up to Rs. 10 lakh will be {R.randint(250, 400) / 100:.2f}% p.a. and above Rs. 10 lakh {R.randint(300, 600) / 100:.2f}% p.a. There is no change in Fixed Deposit rates.\n\n{b.brand}')


def fn_loan_emi():
    b = pick(banks('IN', {'nbfc'}))
    fneg('fneg_loan_emi', 'IN', ['loan'], bank_from(b),
         'EMI debit successful',
         f'Your EMI of {amt(rand_minor(2000, 30000), "INR")} for loan account {digits(4)}XXXX{digits(4)} has been debited successfully on {fd(D(2026, 12, 5), "dmon")}. Thank you. -{b.brand}')


def fn_tax_saver_ad():
    b = pick(banks('IN', {'psu', 'private'}))
    fneg('fneg_tax_saver_ad', 'IN', ['marketing', 'tax'], bank_from(b, 'offers'),
         'Save tax with a 5 year Tax Saver FD',
         f'Invest up to Rs. 1.5 lakh in a 5 year Tax Saver Fixed Deposit and claim deduction under Section 80C. Current rate: {in_rate(b) / 100:.2f}% p.a. Lock-in of 5 years applies.\n\n{b.brand}')


def fn_maturity_form():
    b = pick(banks('IN', {'coop'}))
    fneg('fneg_kyc', 'IN', ['kyc', 'fd_word'], bank_from(b),
         'Re-KYC due for your deposit accounts',
         f'Dear Customer,\n\nYour KYC is due for periodic update. Please visit the branch with your PAN and address proof. Deposits and accounts may be frozen for debits if KYC is not updated.\n\n{b.brand}')


NEG_DEP = [fn_rate_card, fn_calculator, fn_interest_cert, fn_tds_cert, fn_15g, fn_ppf, fn_rd,
           fn_small_savings, fn_sb_interest, fn_fd_interest_payout, fn_lien, fn_nomination,
           fn_loan_against_fd, fn_secured_card, fn_booking_failed, fn_newsletter, fn_senior_ad,
           fn_corporate_ad, fn_ncd, fn_sukuk, fn_debt_fund, fn_fmp, fn_sgb_interest,
           fn_statement_summary, fn_otp, fn_security_deposit, fn_dicgc, fn_savings_rate,
           fn_loan_emi, fn_tax_saver_ad, fn_maturity_form]


# ================================================================ CAS
def isin_check(body):
    s = ''.join(str(int(c, 36)) for c in body)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
        total += d // 10 + d % 10
    return body + str((10 - total % 10) % 10)


AN = '0123456789ABCDEFGHJKLMNPQRSTUVWXYZ'


def isin_eq():
    return isin_check(f'INE{digits(3)}{pick("ABCDEFGHIJKLMNOPQRSTUVWXYZ")}01{digits(1)}{pick(AN)}')


def isin_bond(typ='07'):
    return isin_check(f'INE{digits(3)}{pick("ABCDEFGHIJKLMNOPQRSTUVWXYZ")}{typ}{pick(AN)}{pick(AN)}')


def isin_gsec(yy):
    return isin_check(f'IN0020{yy:02d}{digits(3)}')


def isin_sdl(state, yy):
    return isin_check(f'IN{state}20{yy:02d}{digits(3)}')


def isin_tbill(yy, ch):
    return isin_check(f'IN0020{yy:02d}{ch}{digits(2)}')


def isin_mf(amc):
    return isin_check(f'INF{amc}01{pick(AN)}{pick(AN)}')


def inr_num(minor, dec=True):
    w, p = divmod(minor, 100)
    return group_in(w) + (f'.{p:02d}' if dec else '')


def cas_holding(isin, security, units, price_minor, **kw):
    h = {'isin': isin, 'security': security, 'units': units,
         'value_minor': int(round(units * price_minor))}
    h.update({k: v for k, v in kw.items() if v is not None})
    return h


CAS = []


def cas_add(cid, depository, statement_date, equities, funds, tags, text, holdings):
    CAS.append({'id': cid, 'depository': depository, 'statement_date': statement_date,
                'equities': equities, 'funds': funds, 'tags': tags,
                'file': f'cas/{cid}.txt', 'holdings': holdings, 'text': text})


EQUITIES = [('HDFCBANK', 'HDFC BANK LIMITED', 1), ('INFY', 'INFOSYS LIMITED', 5),
            ('ITC', 'ITC LIMITED', 1), ('TCS', 'TATA CONSULTANCY SERVICES LIMITED', 1),
            ('RELIANCE', 'RELIANCE INDUSTRIES LIMITED', 10), ('ASIANPAINT', 'ASIAN PAINTS LIMITED', 1),
            ('BAJFINANCE', 'BAJAJ FINANCE LIMITED', 2), ('LT', 'LARSEN & TOUBRO LIMITED', 2),
            ('TITAN', 'TITAN COMPANY LIMITED', 1), ('SBIN', 'STATE BANK OF INDIA', 1),
            ('MARUTI', 'MARUTI SUZUKI INDIA LIMITED', 5), ('NESTLEIND', 'NESTLE INDIA LIMITED', 1),
            ('COALINDIA', 'COAL INDIA LIMITED', 10), ('HINDUNILVR', 'HINDUSTAN UNILEVER LIMITED', 1)]


def eq_rows(n):
    out = []
    for sym, name, fv in R.sample(EQUITIES, n):
        q = R.randint(5, 400)
        pr = R.randint(200, 9000) * 100 + R.randint(0, 99) * 5
        out.append((isin_eq(), sym, name, fv, q, pr, q * pr))
    return out


def cas_nsdl_standard():
    sd = D(2026, 11, 30)
    eqs = eq_rows(3)
    cb1 = (isin_bond('07'), 'SHRIRAM FINANCE LIMITED SR-IV OPTION II NCD', 915, D(2029, 4, 22), 100000, 60, 101245)
    cb2 = (isin_bond('08'), 'MUTHOOT FINANCE LIMITED SERIES 29 NCD', 875, D(2028, 1, 9), 100000, 40, 99870)
    gs = (isin_gsec(23), '7.18% GOVERNMENT OF INDIA 2033', 718, D(2033, 8, 14), 10000, 300, 10172)
    sgb_yy = 2031
    sgb = (isin_gsec(23), 'SOVEREIGN GOLD BONDS 2.50% 2023-24 SERIES III', 250, D(sgb_yy, 12, 26), 15, 1243100)
    mfs = [(isin_mf('179K'), 'HDFC Flexi Cap Fund - Direct Plan - Growth', digits(8) + '/' + digits(2), 412.553, 214521),
           (isin_mf('200K'), 'SBI Magnum Gilt Fund - Direct Plan - Growth', digits(8) + '/' + digits(2), 1250.418, 6873)]
    def val(units, price_paise):
        return units * price_paise
    cbs = [cb1, cb2]
    holdings = []
    cb_lines = []
    for isin, name, cpn, mat, fv, units, price in cbs:
        v = val(units, price)
        holdings.append({'isin': isin, 'security': 'corporateBond', 'units': units, 'value_minor': v,
                         'coupon_bps': cpn, 'face_value_minor': fv, 'matures_on': mat.isoformat()})
        cb_lines.append(f'{isin}  {name:<46} {cpn / 100:>5.2f}  {fd(mat, "dmon")}  {inr_num(fv):>10}  {units:>6}  {inr_num(price):>12}  {inr_num(v):>14}')
    gv = val(gs[5], gs[6])
    holdings.append({'isin': gs[0], 'security': 'government', 'units': gs[5], 'value_minor': gv,
                     'coupon_bps': gs[2], 'face_value_minor': gs[4], 'matures_on': gs[3].isoformat()})
    sv = val(sgb[4], sgb[5])
    holdings.append({'isin': sgb[0], 'security': 'goldBond', 'units': sgb[4], 'value_minor': sv,
                     'coupon_bps': sgb[2], 'matures_on': sgb[3].isoformat()})
    eq_total = sum(e[6] for e in eqs)
    mf_vals = [int(round(u * n)) for _, _, _, u, n in mfs]
    debt_total = sum(h['value_minor'] for h in holdings)
    name = person('IN').upper()
    eq_lines = '\n'.join(f'{i}  {s:<11} {n:<38} {fv:>6}.00  {q:>8}  {inr_num(p):>10}  {inr_num(v):>14}' for i, s, n, fv, q, p, v in eqs)
    mf_lines = '\n'.join(f'{i}  {n:<48} {f:<13} {u:>12.3f}  {n2 / 100:>10.4f}  {inr_num(v):>14}' for (i, n, f, u, n2), v in zip(mfs, mf_vals))
    text = f"""NSDL Consolidated Account Statement
National Securities Depository Limited
CAS ID: NSDL{digits(9)}

Statement for the period from 01-Nov-2026 to 30-Nov-2026

{name}
FLAT {R.randint(101, 1204)}, {pick(['SAI KRUPA CHS', 'SHANTI NIKETAN', 'PALM GROVE APTS'])}
{pick(IN_CITIES).upper()} {R.randint(400001, 699999)}
PAN: {pick('ABCDE')}{pick('ABCDE')}{pick('ABCDE')}P{pick('ABCDE')}{digits(4)}{pick('ABCDE')}

YOUR CONSOLIDATED PORTFOLIO VALUE  ₹ {inr_num(eq_total + debt_total + sum(mf_vals))}

Summary of value of holdings as on 30-Nov-2026
Account Type                         No. of Accounts      Value in ₹
NSDL Demat Account                   1                    {inr_num(eq_total + debt_total)}
Mutual Fund Folios                   2                    {inr_num(sum(mf_vals))}
Grand Total                                               {inr_num(eq_total + debt_total + sum(mf_vals))}

NSDL Demat Account
ICICI SECURITIES LIMITED  DP ID: IN303028  Client ID: {digits(8)}
Account Holder: {name}

Equities (E)
ISIN          Stock Symbol Company Name                            Face Value  No. of Shares  Market Price (₹)  Value (₹)
{eq_lines}
Sub Total                                                                                                 {inr_num(eq_total)}

Corporate Bonds (CB)
ISIN          Company Name                                   Coupon  Maturity     Face Value  No. of  Market Price  Value (₹)
                                                             Rate %  Date         Per Bond    Bonds   Per Bond
{chr(10).join(cb_lines)}
Sub Total                                                                                                 {inr_num(sum(h['value_minor'] for h in holdings[:2]))}

Government Securities (GS)
ISIN          Security Name                                  Coupon  Maturity     Face Value  No. of  Market Price  Value (₹)
{gs[0]}  {gs[1]:<46} {gs[2] / 100:>5.2f}  {fd(gs[3], 'dmon')}  {inr_num(gs[4]):>10}  {gs[5]:>6}  {inr_num(gs[6]):>12}  {inr_num(gv):>14}
Sub Total                                                                                                 {inr_num(gv)}

Sovereign Gold Bonds (SGB)
ISIN          Security Name                                  Issue Date   Maturity Date  Coupon  Units (grams)  Market Price  Value (₹)
{sgb[0]}  {sgb[1]:<46} {fd(add_years(sgb[3], -8), 'dmon')}  {fd(sgb[3], 'dmon')}    {sgb[2] / 100:.2f}   {sgb[4]:>6}  {inr_num(sgb[5]):>12}  {inr_num(sv):>14}
Sub Total                                                                                                 {inr_num(sv)}

Mutual Fund Folios (F)
ISIN          Scheme Name                                      Folio No.     No. of Units   NAV (₹)     Value (₹)
{mf_lines}

Transactions for the period: No transactions during the period.

Notes: Market value of bonds is based on the last traded price or, where not traded, the face value. This statement is generated by NSDL and does not require a signature."""
    cas_add('cas8_01_nsdl_standard', 'nsdl', sd.isoformat(), 3, 2,
            ['nsdl', 'section_tables', 'sgb_section', 'gilt_fund_skipped'], text, holdings)


def cas_cdsl_encoded():
    sd = D(2026, 11, 30)
    eqs = eq_rows(4)
    h = []
    rows = []

    def row(isin, desc, units, price, fv=None):
        v = units * price
        rows.append(f'{isin}  {desc:<52} {units:>10.3f} {0:>8.3f} {0:>8.3f} {units:>10.3f}  {inr_num(price):>10}  {inr_num(v):>14}')
        return v

    for i, s, n, fv, q, p, v in eqs:
        row(i, f'{n}#EQ NEW FV RS {fv}/-', q, p)
    b1 = isin_bond('07')
    v = row(b1, 'IIFL FIN LTD SR-II 9.25 NCD 22AP29 FVRS1000', 80, 101530)
    h.append({'isin': b1, 'security': 'corporateBond', 'units': 80, 'value_minor': v, 'coupon_bps': 925,
              'face_value_minor': 100000, 'matures_on': '2029-04-22'})
    b2 = isin_bond('08')
    v = row(b2, 'BAJAJ HOUSING FIN 8.10 NCD 15MR31 FVRS1LAC', 3, 10094500)
    h.append({'isin': b2, 'security': 'corporateBond', 'units': 3, 'value_minor': v, 'coupon_bps': 810,
              'face_value_minor': 10000000, 'matures_on': '2031-03-15'})
    g1 = isin_gsec(24)
    v = row(g1, 'GOI 7.10 2034', 200, 10185)
    h.append({'isin': g1, 'security': 'government', 'units': 200, 'value_minor': v, 'coupon_bps': 710,
              'maturity_year': 2034})
    t1 = isin_tbill(26, 'Z')
    v = row(t1, 'GOI TBILL 364D 18JN27', 500, 9805)
    h.append({'isin': t1, 'security': 'government', 'units': 500, 'value_minor': v, 'matures_on': '2027-06-18'})
    s1 = isin_gsec(22)
    v = row(s1, 'SGB 2.50% MAR 2032 SR-IV', 10, 1251000)
    h.append({'isin': s1, 'security': 'goldBond', 'units': 10, 'value_minor': v, 'coupon_bps': 250,
              'maturity_year': 2032})
    etf = isin_mf('732E')
    row(etf, 'NIPPON INDIA ETF NIFTY 50 BEES', 120, 28745)
    name = person('IN').upper()
    text = f"""CDSL
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT

CAS for the period 01-11-2026 to 30-11-2026
{name}
PAN : XXXXX{digits(4)}X

YOUR DEMAT ACCOUNT HOLDINGS

DP Name : ZERODHA BROKING LIMITED
DP ID : 12081600   BO ID : 1208160000{digits(6)}
Account Status : Active   BSDA : No

HOLDING STATEMENT AS ON 30-11-2026
ISIN          ISIN Description                                     Current Bal  Frozen   Pledge   Free Bal    Market     Value (₹)
                                                                                 Bal      Bal                 Price /
                                                                                                              Face Value
{chr(10).join(rows)}

* Where the market price is not available, the face value has been used to compute the value.

STATEMENT OF TRANSACTIONS FOR THE PERIOD 01-11-2026 TO 30-11-2026
No transactions in your account for the period.

MUTUAL FUND UNITS HELD AS ON 30-11-2026 (in Statement of Account form)
No mutual fund folios linked with this PAN.

This is a system generated statement. Contact your DP for any discrepancy."""
    cas_add('cas8_02_cdsl_encoded_names', 'cdsl', sd.isoformat(), 4, 1,
            ['cdsl', 'encoded_names', 'tbill', 'face_value_in_words', 'sgb_month_year', 'etf_skipped'],
            text, h)


def cas_nsdl_equity_only():
    sd = D(2026, 10, 31)
    eqs = eq_rows(6)
    mfs = [(isin_mf('109K'), 'ICICI Prudential Corporate Bond Fund - Direct Plan - Growth', 2104.554, 3021),
           (isin_mf('846K'), 'Axis Treasury Advantage Fund - Direct Growth', 15.882, 315420),
           (isin_mf('247L'), 'Parag Parikh Flexi Cap Fund - Direct Plan - Growth', 845.123, 9412)]
    name = person('IN').upper()
    eq_total = sum(e[6] for e in eqs)
    mfv = [int(round(u * n)) for _, _, u, n in mfs]
    text = f"""NSDL CONSOLIDATED ACCOUNT STATEMENT
For the period: 01-Oct-2026 to 31-Oct-2026
CAS ID: NSDL{digits(9)}

{name}
PAN: XXXXX{digits(4)}X

Summary of Value of Holdings as on 31-Oct-2026
| Asset Class | Value (₹) | % |
| Equities | {inr_num(eq_total)} | {100 * eq_total // (eq_total + sum(mfv))} |
| Mutual Funds | {inr_num(sum(mfv))} | {100 - 100 * eq_total // (eq_total + sum(mfv))} |
| Corporate Bonds | 0.00 | 0 |
| Government Securities | 0.00 | 0 |
| Total | {inr_num(eq_total + sum(mfv))} | 100 |

NSDL Demat Account | HDFC BANK LIMITED | DP ID: IN300214 | Client ID: {digits(8)}

Equity Shares
| ISIN | Symbol | Company Name | Face Value (₹) | Shares | Market Price (₹) | Value (₹) |
{chr(10).join(f'| {i} | {s} | {n} | {fv}.00 | {q} | {inr_num(p)} | {inr_num(v)} |' for i, s, n, fv, q, p, v in eqs)}
| | | Sub Total | | | | {inr_num(eq_total)} |

Mutual Fund Folios
| ISIN | Scheme Name | Units | NAV (₹) | Value (₹) |
{chr(10).join(f'| {i} | {n} | {u:.3f} | {nv / 100:.4f} | {inr_num(v)} |' for (i, n, u, nv), v in zip(mfs, mfv))}

You do not hold any corporate bonds, government securities or sovereign gold bonds in your demat accounts.

This is a computer generated statement."""
    cas_add('cas8_03_nsdl_equity_only', 'nsdl', sd.isoformat(), 6, 3,
            ['nsdl', 'equity_only', 'pipe_columns', 'bond_and_treasury_funds_skipped'], text, [])


def cas_cdsl_debt_named():
    sd = D(2026, 11, 30)
    names = ['SOVEREIGN SPECIALITY CHEMICALS LIMITED', 'GILT EDGE INFRA PROJECTS LIMITED',
             'TREASURY TECH SOLUTIONS LIMITED', 'BOND STREET RETAIL LIMITED',
             'PERPETUAL PAPERS AND BOARDS LIMITED', 'COUPON COMMERCE INDIA LIMITED']
    rows = []
    h = []

    def row(isin, desc, units, price):
        v = units * price
        rows.append(f'{isin} | {desc} | {units:.3f} | {units:.3f} | {inr_num(price)} | {inr_num(v)}')
        return v

    for n in names:
        row(isin_eq(), f'{n} EQ FV RS 10', R.randint(20, 900), R.randint(15, 1500) * 100 + R.randint(0, 19) * 5)
    row(isin_mf('754K'), 'BHARAT BOND ETF - APRIL 2033', 300, 132145)
    row(isin_mf('204K'), 'NIPPON INDIA ETF GILT 5 YEAR', 250, 6512)
    s = isin_sdl(29, 24)
    v = row(s, '7.42% KERALA SDL 2036', 400, 10215)
    h.append({'isin': s, 'security': 'government', 'units': 400, 'value_minor': v, 'coupon_bps': 742,
              'maturity_year': 2036})
    c = isin_bond('07')
    v = row(c, 'IRFC 7.28 TF BONDS 21DC30 FVRS1000', 50, 106230)
    h.append({'isin': c, 'security': 'corporateBond', 'units': 50, 'value_minor': v, 'coupon_bps': 728,
              'face_value_minor': 100000, 'matures_on': '2030-12-21'})
    name = person('IN').upper()
    text = f"""Central Depository Services (India) Limited
Consolidated Account Statement for {name}
Period: 01-11-2026 to 30-11-2026

DP: ANGEL ONE LIMITED | DP ID 12033200 | BO ID 1203320{digits(9)}

Holding statement as on 30-11-2026
ISIN | Security | Current Bal | Free Bal | Market Price / Face Value (₹) | Value (₹)
{chr(10).join(rows)}

Notes:
1. Value of debt securities without a market price is shown at face value.
2. ETFs are shown at the closing price on the exchange.

Transactions during the period: none."""
    cas_add('cas8_04_cdsl_debt_named_equities', 'cdsl', sd.isoformat(), 6, 2,
            ['cdsl', 'debt_sounding_equity_names', 'bond_and_gilt_etfs', 'sdl', 'tax_free_bond', 'pipe_rows'],
            text, h)


def cas_nsdl_two_accounts():
    sd = D(2026, 11, 30)
    eqs1 = eq_rows(2)
    name = person('IN').upper()
    h = []
    p1 = isin_bond('08')
    p1v = 1 * 1009850000
    h.append({'isin': p1, 'security': 'corporateBond', 'units': 1, 'value_minor': p1v, 'coupon_bps': 755,
              'face_value_minor': 1000000000, 'perpetual': True})
    g = isin_gsec(23)
    gv = 250 * 10241
    h.append({'isin': g, 'security': 'government', 'units': 250, 'value_minor': gv, 'coupon_bps': 726,
              'face_value_minor': 10000, 'matures_on': '2033-08-22'})
    c = isin_bond('07')
    cv = 2 * 10130000
    h.append({'isin': c, 'security': 'corporateBond', 'units': 2, 'value_minor': cv, 'coupon_bps': 840,
              'face_value_minor': 10000000, 'matures_on': '2030-09-30'})
    e1 = sum(e[6] for e in eqs1)
    text = f"""NATIONAL SECURITIES DEPOSITORY LIMITED
CONSOLIDATED ACCOUNT STATEMENT
Statement for the period from 01 November 2026 to 30 November 2026

{name}
PAN XXXXX{digits(4)}X

Summary of value of holdings as on 30 November 2026
Account                                         Value in ₹
NSDL Demat Account (IN301549 / {digits(8)})       {inr_num(e1 + p1v)}
CDSL Demat Account (1304140000{digits(6)})          {inr_num(gv + cv)}
Total                                           {inr_num(e1 + p1v + gv + cv)}

--------------------------------------------------------------------------
NSDL DEMAT ACCOUNT
DP Name: KOTAK SECURITIES LIMITED   DP ID: IN301549   Client ID: {digits(8)}

Equity Shares
{chr(10).join(f'{i}   {n}   Shares: {q}   Price: {inr_num(p)}   Value: {inr_num(v)}' for i, s, n, fv, q, p, v in eqs1)}

Corporate Bonds
ISIN: {p1}
Security: SBI 7.55% BASEL III AT1 PERPETUAL BONDS SERIES I
Coupon: 7.55% p.a.
Maturity: Perpetual (call option 14-Sep-2031)
Face value per bond: ₹ 1,00,00,000.00
No. of bonds: 1
Market value: ₹ {inr_num(p1v)}

--------------------------------------------------------------------------
CDSL DEMAT ACCOUNT
DP Name: HDFC SECURITIES LIMITED   BO ID: 1304140000{digits(6)}

Government Securities
ISIN: {g}
Security: 7.26% GS 2033
Coupon: 7.26%
Maturity date: 22 August 2033
Face value: ₹ 100.00
Quantity: 250
Value: ₹ {inr_num(gv)}

Bonds / Debentures
ISIN: {c}
Security: CHOLAMANDALAM INVESTMENT 8.40 SEC NCD SR 641
Coupon: 8.40%
Maturity date: 30 September 2030
Face value: ₹ 1,00,000.00
Quantity: 2
Value: ₹ {inr_num(cv)}

--------------------------------------------------------------------------
Mutual Fund Folios: Not applicable

Please report discrepancies, if any, to your Depository Participant within 30 days."""
    cas_add('cas8_05_nsdl_two_accounts_vertical', 'nsdl', sd.isoformat(), 2, 0,
            ['nsdl', 'two_demat_accounts', 'vertical_key_value', 'perpetual', 'call_date', 'long_date_words'],
            text, h)


def cas_cdsl_pledge_txn():
    sd = D(2026, 10, 31)
    eqs = eq_rows(3)
    name = person('IN').upper()
    h = []
    rows = []

    def row(isin, desc, cur, pledge, price):
        free = cur - pledge
        v = cur * price
        rows.append(f'{isin}  {desc:<50} {cur:>9.3f} {0:>7.3f} {pledge:>8.3f} {free:>9.3f}  {inr_num(price):>10}  {inr_num(v):>14}')
        return v

    for i, s, n, fv, q, p, v in eqs:
        row(i, f'{n} - EQ', q, 0, p)
    b = isin_bond('07')
    v = row(b, 'EDELWEISS FIN 9.80 SEC NCD 05OC28 FVRS1000', 150, 60, 100840)
    h.append({'isin': b, 'security': 'corporateBond', 'units': 150, 'value_minor': v, 'coupon_bps': 980,
              'face_value_minor': 100000, 'matures_on': '2028-10-05'})
    nb = isin_bond('07')
    v = row(nb, 'TATA CAPITAL 8.00 NCD 12OC29 FVRS1000', 25, 0, 100000)
    h.append({'isin': nb, 'security': 'corporateBond', 'units': 25, 'value_minor': v, 'coupon_bps': 800,
              'face_value_minor': 100000, 'matures_on': '2029-10-12'})
    sg = isin_gsec(21)
    v = row(sg, 'SGB 2.50% SR-VIII 2021-22 MAT 2029', 8, 0, 1238500)
    h.append({'isin': sg, 'security': 'goldBond', 'units': 8, 'value_minor': v, 'coupon_bps': 250,
              'maturity_year': 2029})
    old_sgb = isin_gsec(18)
    text = f"""CDSL CONSOLIDATED ACCOUNT STATEMENT (CAS)
FOR THE PERIOD FROM 01-10-2026 TO 31-10-2026

{name}
BO ID: 1201090000{digits(6)}    DP: UPSTOX SECURITIES PRIVATE LIMITED

STATEMENT OF TRANSACTIONS FOR THE PERIOD 01-10-2026 TO 31-10-2026
DATE        ISIN          DESCRIPTION                                   OPENING   CREDIT   DEBIT    CLOSING
{fd(D(2026, 10, 12), 'dash')}  {nb}  TATA CAPITAL 8.00 NCD 12OC29 FVRS1000 ALLOTMENT     0.000    25.000   0.000    25.000
{fd(D(2026, 10, 20), 'dash')}  {old_sgb}  SGB 2.50% SR-II 2018-19 REDEMPTION              12.000    0.000   12.000    0.000
{fd(D(2026, 10, 27), 'dash')}  {b}  EDELWEISS FIN 9.80 SEC NCD 05OC28 PLEDGE         150.000    0.000    0.000  150.000

HOLDING STATEMENT AS ON 31-10-2026
ISIN          SECURITY                                           CURRENT    FROZEN  PLEDGED       FREE    PRICE (₹)       VALUE (₹)
{chr(10).join(rows)}

PORTFOLIO VALUE AS ON 31-10-2026: ₹ {inr_num(sum(int(r.split()[-1].replace(',', '').replace('.', '')) for r in rows))}

Pledged securities remain in your account but cannot be sold until the pledge is released."""
    cas_add('cas8_06_cdsl_pledge_and_transactions', 'cdsl', sd.isoformat(), 3, 0,
            ['cdsl', 'transactions_first', 'pledged_balance', 'new_allotment', 'redeemed_sgb_nil_balance', 'all_caps'],
            text, h)


CAS_BUILDERS = [cas_nsdl_standard, cas_cdsl_encoded, cas_nsdl_equity_only, cas_cdsl_debt_named,
                cas_nsdl_two_accounts, cas_cdsl_pledge_txn]


# ================================================================ main
INS_PLAN = [
    # renewal due (25)
    (r_in_motor, 4), (r_in_health_table, 4), (r_in_life_due, 3), (r_lic, 2),
    (lambda: r_lic(multi=True), 1), (r_life_grace, 1), (r_ae_motor, 3), (r_ae_health, 2),
    (r_ae_home_bank, 1), (r_broker, 2), (r_lapse_revival, 2), (r_psu_letter, 1),
    (r_ae_travel_annual, 1), (r_yearless, 1),
    # premium paid (22)
    (p_in_health_receipt, 3), (p_lic_receipt, 2), (p_life_autodebit, 3), (p_ae_motor_online, 2),
    (p_takaful_receipt, 2), (p_health_monthly, 2), (p_psu_tax_invoice, 2), (p_ae_life_usd, 1),
    (p_broker_receipt, 2), (p_sms_in, 2), (p_nri_two_cur, 1),
    # policy issued (20)
    (i_in_motor, 3), (i_in_health_welcome, 3), (lambda: i_in_life(True), 2),
    (lambda: i_in_life(False), 1), (i_ae_motor_schedule, 2),
    (lambda: i_ae_motor_schedule(renewed=True), 2), (i_ae_home, 2), (i_ae_travel, 2),
    (i_in_health_renewed, 2), (i_broker_ae, 1),
    # claims (21)
    (c_in_cashless_approved, 3), (c_in_reimb_paid, 3), (c_in_query, 2), (c_in_rejected, 2),
    (c_in_motor_registered, 2), (c_ae_health_paid, 2), (c_ae_motor_approved, 1),
    (c_ae_rejected, 1), (c_daman_sms, 1), (c_travel_two_cur, 1), (c_ae_info, 1),
    (c_in_no_policy, 2),
    # policy ended (12)
    (e_in_motor_cancel, 2), (e_in_surrender, 2), (e_in_terminated_lapsed, 1),
    (e_ae_motor_cancel, 2), (e_ae_health_cancel, 1), (e_freelook, 2), (e_takaful_cancel, 1),
    (e_ulip_surrender_short, 1),
]

DEP_PLAN = [
    # opened (31)
    (o_sbi, 3), (o_private_in, 6), (o_sms_in, 3), (o_sfb_senior, 3), (o_coop, 2), (o_nbfc, 3),
    (o_nre, 2), (o_ae_conv, 3), (lambda: o_ae_conv(usd=True), 1), (o_ae_islamic, 2),
    (o_global, 2), (o_subject_only, 2), (o_psu, 2),
    # renewed (12)
    (rn_in, 6), (rn_ae, 4), (rn_sbi_sms, 2),
    # renewal notices (11)
    (rnn_in, 6), (rnn_ae, 5),
    # matured (13)
    (m_in, 6), (m_ae, 4), (m_sms, 3),
    # closed (12)
    (cl_in, 6), (cl_ae, 4), (cl_sms, 2),
]

NEG_INS_EXTRA = [n_newsletter, n_renewal_not_held, n_card_statement, n_quote]
NEG_DEP_EXTRA = [fn_rate_card, fn_rate_card, fn_calculator, fn_small_savings, fn_small_savings,
                 fn_security_deposit, fn_security_deposit, fn_fd_interest_payout,
                 fn_statement_summary, fn_otp, fn_interest_cert, fn_rd, fn_lien, fn_booking_failed,
                 fn_sb_interest, fn_newsletter, fn_nomination, fn_corporate_ad, fn_tds_cert]


def finalize(cases, prefix):
    R.shuffle(cases)
    out = []
    for n, c in enumerate(cases, 1):
        cid = f'{prefix}-{n:03d}'
        e = c['expect']
        if e is not None and cid in LABEL_FIXES:
            for k, v in LABEL_FIXES[cid].items():
                if v is None:
                    e.pop(k, None)
                else:
                    e[k] = v
        out.append({'id': cid, 'source': c['source'], 'country': c['country'], 'tags': c['tags'],
                    'from': c['from'], 'subject': c['subject'], 'body': c['body'],
                    'received_at': c['received_at'], 'expect': e})
    return out


def main():
    def run(f):
        STYLE.clear()
        f()

    for f, n in INS_PLAN:
        for _ in range(n):
            run(f)
    for f in NEG_INS:
        run(f)
        run(f)
    for f in NEG_INS_EXTRA:
        run(f)
    for f, n in DEP_PLAN:
        for _ in range(n):
            run(f)
    for f in NEG_DEP:
        run(f)
    for f in NEG_DEP_EXTRA:
        run(f)
    for f in CAS_BUILDERS:
        f()
    meta = {'generator': 'tool/gen_fresh_heldout_8.py', 'seed': SEED, 'note': NOTE}
    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    ins = finalize(INS, 'ins8')
    dep = finalize(DEP, 'dep8')
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'cases': ins}, f, indent=1, ensure_ascii=False)
        f.write('\n')
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'cases': dep}, f, indent=1, ensure_ascii=False)
        f.write('\n')
    samples = []
    for c in CAS:
        with open(os.path.join(OUT, c['file']), 'w', encoding='utf-8') as f:
            f.write(c['text'].rstrip() + '\n')
        samples.append({k: v for k, v in c.items() if k != 'text'})
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'samples': samples}, f, indent=1, ensure_ascii=False)
        f.write('\n')
    pos_i = sum(1 for c in ins if c['expect'])
    pos_d = sum(1 for c in dep if c['expect'])
    print(f'insurance: {pos_i} positives, {len(ins) - pos_i} negatives')
    print(f'deposit: {pos_d} positives, {len(dep) - pos_d} negatives')
    print(f'cas: {len(CAS)} statements, {sum(len(c["holdings"]) for c in CAS)} debt holdings')


if __name__ == '__main__':
    main()
