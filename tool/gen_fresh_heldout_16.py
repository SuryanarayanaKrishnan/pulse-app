#!/usr/bin/env python3
"""Generate the sixteenth fresh held-out batch for Pulse's mail readers.

Writes test/fixtures/fresh_heldout_16/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt, evidence.json}. Deterministic (seed 160261229).

Written from general knowledge of real-world insurer, bank and depository
mail, without reading the readers, their tests, any earlier generator or any
earlier batch's fixtures. All people, policy numbers, deposit numbers,
account numbers, ISINs and addresses are made up.

Label rules
-----------
Insurance (expect is null for a negative):
  kind           renewal_due | premium_paid | policy_issued | claim_update |
                 policy_ended; kind_alt where the mail honestly reads as two
                 (a renewal confirmation that is also the receipt).
  insurer        the risk carrier named in the mail (never the broker, bank,
                 aggregator or TPA that sent it); insurer_aliases are the
                 lower-case names that count as right (whole-word match).
  policy_kind    only where the mail names the kind of cover: health (incl.
                 group health, critical illness with alt other), motor,
                 life_term, life_savings (ULIP, endowment, savings plans),
                 travel, home, other (personal accident, alt health).
  renews_on      the due / expiry / next premium date printed in the mail
                 (policy end date for a schedule).
  start_on       cover start printed on a schedule or issuance mail.
  paid_on        payment date printed on a receipt (not the received date).
  premium_minor  premium due (renewal), charged (schedule) or received
                 (receipt), the total incl. GST / VAT as printed; takaful
                 "contribution" counts as premium. Not set for claims.
  currency       currency of the labelled premium or claim amount.
  sum_insured_minor  sum insured / assured / IDV / annual limit as printed.
  policy_last4   last four characters of the policy (or certificate)
                 reference; never the claim number.
  claim_status   submitted | info_requested | approved | paid | rejected.
  claim_amount_minor  the amount the status is about: settled amount for
                 paid, approved amount for approved, claimed amount
                 otherwise; only where printed.
  end_reason     surrendered | cancelled | lapsed (policy_ended only).
  A field is labelled only where the mail prints it.

Deposits:
  kind           opened | renewed | matured | closed. An advance renewal
                 notice is renewed with the current term's figures. A one
                 line "opened/renewed" advice is opened with kind_alt renewed.
  bank           the bank / NBFC / post office holding the deposit (for a
                 fintech app, the partner bank); bank_aliases as above.
  country        AE or IN. currency ISO code.
  principal_minor, rate_bps, start_on, matures_on, maturity_amount_minor
                 (due at maturity for opened / renewed; paid out for
                 matured / closed), last4 (deposit number, never the funding
                 account): only where printed.

CAS: per statement depository (nsdl / cdsl), statement_date, and every debt
holding (corporateBond, government, goldBond) with isin, units, value_minor,
coupon_bps where shown (0 for a T-bill), face_value_minor where shown,
matures_on where an exact date is shown, else maturity_year where only a
year is shown, perpetual where the statement says so. equities / funds are
counts of skipped non-debt rows (not scored).

Every labelled value has an evidence string (exactly as printed) in
evidence.json; tool/check_fresh_heldout_16.py checks each one against its
own mail text with whole-word matching and parses it back to the label.
"""

import datetime as dt
import html
import json
import random
from pathlib import Path

SEED = 160261229
R = random.Random(SEED)
ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'test' / 'fixtures' / 'fresh_heldout_16'

D = dt.date
MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']
DOW = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']


def pick(xs):
    return R.choice(xs)


def chance(p):
    return R.random() < p


# ------------------------------------------------------------------ dates
DATE_STYLES = ['d-Mon-Y', 'd/m/Y', 'd Month Y', 'Month d, Y', 'Y-m-d',
               'd.m.Y', 'd Mon Y', 'd-m-Y', 'dth Month Y', 'd-MON-Y', 'dMonY']


def fmt_date(d, style):
    if style == 'd-Mon-Y':
        return f'{d.day:02d}-{MON[d.month-1]}-{d.year}'
    if style == 'd-MON-Y':
        return f'{d.day:02d}-{MON[d.month-1].upper()}-{d.year}'
    if style == 'd/m/Y':
        return f'{d.day:02d}/{d.month:02d}/{d.year}'
    if style == 'd Month Y':
        return f'{d.day} {MONTH[d.month-1]} {d.year}'
    if style == 'Month d, Y':
        return f'{MONTH[d.month-1]} {d.day}, {d.year}'
    if style == 'Y-m-d':
        return d.isoformat()
    if style == 'd.m.Y':
        return f'{d.day:02d}.{d.month:02d}.{d.year}'
    if style == 'd Mon Y':
        return f'{d.day} {MON[d.month-1]} {d.year}'
    if style == 'd-m-Y':
        return f'{d.day:02d}-{d.month:02d}-{d.year}'
    if style == 'dth Month Y':
        suf = 'th' if 11 <= d.day <= 13 else {1: 'st', 2: 'nd', 3: 'rd'}.get(
            d.day % 10, 'th')
        return f'{d.day}{suf} {MONTH[d.month-1]} {d.year}'
    if style == 'dMonY':
        return f'{d.day:02d}{MON[d.month-1]}{d.year}'
    raise ValueError(style)


def plus_days(d, n):
    return d + dt.timedelta(days=n)


def plus_months(d, m):
    y, mo = divmod(d.month - 1 + m, 12)
    y += d.year
    mo += 1
    import calendar
    last = calendar.monthrange(y, mo)[1]
    return D(y, mo, min(d.day, last))


def rand_date(a, b):
    return plus_days(a, R.randint(0, (b - a).days))


def received_iso(d, hh=None):
    hh = R.randint(6, 22) if hh is None else hh
    return f'{d.isoformat()}T{hh:02d}:{R.randint(0, 59):02d}:00+04:00'


# ------------------------------------------------------------------ money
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


def group_west(n):
    return f'{n:,}'


PREFIX = {
    'INR': [('₹', 'in'), ('₹ ', 'in'), ('Rs.', 'in'), ('Rs. ', 'in'),
            ('Rs ', 'in'), ('INR ', 'in'), ('INR ', 'west'), ('INR', 'in'),
            ('Rs.', 'none')],
    'AED': [('AED ', 'west'), ('AED', 'west'), ('Dhs ', 'west'),
            ('Dh ', 'west'), ('AED ', 'none'), ('post AED', 'west')],
    'USD': [('USD ', 'west'), ('US$ ', 'west'), ('US$', 'west'),
            ('post USD', 'west')],
    'EUR': [('EUR ', 'west'), ('€', 'west'), ('post EUR', 'eu')],
    'GBP': [('GBP ', 'west'), ('£', 'west')],
    'SGD': [('SGD ', 'west'), ('S$', 'west')],
    'THB': [('THB ', 'west')],
}


def money_style(cur):
    pre, grp = pick(PREFIX[cur])
    return {'cur': cur, 'pre': pre, 'grp': grp,
            'dec': pick(['always', 'always', 'auto', 'auto', 'never']),
            'slash': cur == 'INR' and pre.startswith('Rs') and chance(0.3)}


def fmt_money(minor, st):
    whole, frac = divmod(minor, 100)
    if st['grp'] == 'in':
        w = group_in(whole)
    elif st['grp'] == 'west':
        w = group_west(whole)
    elif st['grp'] == 'eu':
        w = group_west(whole).replace(',', '.')
    else:
        w = str(whole)
    dec = st['dec']
    if frac or dec == 'always':
        sep = ',' if st['grp'] == 'eu' else '.'
        num = f'{w}{sep}{frac:02d}'
        slash = False
    else:
        num = w
        slash = st['slash']
    if st['pre'].startswith('post '):
        return f'{num} {st["pre"][5:]}'
    s = f'{st["pre"]}{num}'
    if slash:
        s += '/-'
    return s


def fmt_lakh(minor, cur='INR'):
    """Round sums insured as words: '₹10 Lakh', 'Rs. 1 Crore'."""
    rupees = minor // 100
    pre = pick(['₹', 'Rs. ', 'INR ', '₹ '])
    if rupees % 10000000 == 0:
        n = rupees // 10000000
        return f'{pre}{n} {pick(["Crore", "Cr", "crore"])}'
    n = rupees // 100000
    return f'{pre}{n} {pick(["Lakh", "Lakhs", "lakh", "L"]) if n > 1 else "Lakh"}'


def rupees_words(n):
    ones = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven',
            'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen',
            'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen',
            'Nineteen']
    tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy',
            'Eighty', 'Ninety']

    def two(x):
        return ones[x] if x < 20 else (tens[x // 10] + (' ' + ones[x % 10]
                                                         if x % 10 else ''))

    def three(x):
        h, r = divmod(x, 100)
        out = []
        if h:
            out.append(ones[h] + ' Hundred')
        if r:
            out.append(two(r))
        return ' '.join(out)
    parts = []
    cr, n = divmod(n, 10000000)
    lk, n = divmod(n, 100000)
    th, n = divmod(n, 1000)
    if cr:
        parts.append(three(cr) + ' Crore')
    if lk:
        parts.append(two(lk) + ' Lakh')
    if th:
        parts.append(two(th) + ' Thousand')
    if n:
        parts.append(three(n))
    return ' '.join(parts)


def round_to(x, step):
    return int(round(x / step)) * step


# ------------------------------------------------------------------ people
FIRST = ['Aarav', 'Ishita', 'Rohan', 'Meera', 'Kabir', 'Ananya', 'Vikram',
         'Nisha', 'Arjun', 'Divya', 'Farhan', 'Leena', 'Samir', 'Priya',
         'Omar', 'Fatima', 'Rahul', 'Sneha', 'Yusuf', 'Kavya', 'Tariq',
         'Pooja', 'Imran', 'Shreya', 'Naveen', 'Hiba', 'Joseph', 'Anjali',
         'Hamdan', 'Reshma', 'Ganesh', 'Salma', 'Manoj', 'Zara']
LAST = ['Fakename', 'Testwala', 'Samplekar', 'Demoan', 'Placeholderi',
        'Mockridge', 'Dummyraj', 'Exampleson', 'Fictiva', 'Notreal',
        'Synthwal', 'Madeupa', 'Pretendo', 'Inventor', 'Imaginary']


def person():
    return f'{pick(FIRST)} {pick(LAST)}'


def user_mail(name):
    a, b = name.lower().split()
    return f'{a}.{b}{R.randint(10, 99)}@example.com'


def digits(n):
    return ''.join(str(R.randint(0, 9)) for _ in range(n))


def last4_digits():
    while True:
        s = digits(4)
        if s[0] != '0' or chance(0.2):
            return s


INDIC = {
    'hindi': ['आपकी पॉलिसी से जुड़ी जानकारी नीचे दी गई है।',
              'कृपया इस संदेश को सुरक्षित रखें।',
              'किसी भी सहायता के लिए हमारे टोल फ्री नंबर पर संपर्क करें।'],
    'arabic': ['يرجى الاحتفاظ بهذه الرسالة للرجوع إليها.',
               'شكراً لاختياركم خدماتنا.',
               'للاستفسار يرجى التواصل مع مركز خدمة العملاء.'],
    'kannada': ['ನಿಮ್ಮ ಪಾಲಿಸಿಯ ವಿವರಗಳನ್ನು ಕೆಳಗೆ ನೀಡಲಾಗಿದೆ.',
                'ಯಾವುದೇ ಸಹಾಯಕ್ಕಾಗಿ ನಮ್ಮನ್ನು ಸಂಪರ್ಕಿಸಿ.'],
    'marathi': ['आपल्या पॉलिसीचा तपशील खाली दिला आहे.',
                'कृपया हा संदेश जपून ठेवा.'],
}


DEP_INDIC = {
    'hindi': ['आपकी सावधि जमा का विवरण नीचे दिया गया है।', 'बैंक के साथ जुड़े रहने के लिए धन्यवाद।'],
    'arabic': ['تفاصيل الوديعة الخاصة بكم مذكورة أدناه.', 'شكراً لتعاملكم معنا.'],
    'kannada': ['ನಿಮ್ಮ ಠೇವಣಿಯ ವಿವರಗಳು ಕೆಳಗಿವೆ.'],
    'marathi': ['आपल्या मुदत ठेवीचा तपशील खाली दिला आहे.'],
}


def dep_indic_line(country):
    if country == 'AE':
        return 'arabic', pick(DEP_INDIC['arabic'])
    lang = pick(['hindi', 'hindi', 'kannada', 'marathi'])
    return lang, pick(DEP_INDIC[lang])


def indic_line(country):
    if country == 'AE':
        return 'arabic', pick(INDIC['arabic'])
    lang = pick(['hindi', 'hindi', 'kannada', 'marathi'])
    return lang, pick(INDIC[lang])


# ================================================================== insurance
CATS = {
    'health': ('health', None, ['Health Insurance', 'Mediclaim Policy',
                                'Family Floater Health Plan', 'Health Policy',
                                'Medical Insurance', 'Individual Health Plan']),
    'group': ('health', None, ['Group Health Insurance',
                               'Group Mediclaim Policy',
                               'Group Medical Insurance']),
    'ci': ('health', 'other', ['Critical Illness Cover',
                               'Critical Illness Policy',
                               'Critical Illness Plan']),
    'pa': ('other', 'health', ['Personal Accident Policy',
                               'Personal Accident Cover',
                               'Personal Accident Plan']),
    'motor': ('motor', None, ['Private Car Package Policy', 'Motor Insurance',
                              'Car Insurance', 'Comprehensive Motor Policy',
                              'Motor Comprehensive Cover']),
    'bike': ('motor', None, ['Two Wheeler Package Policy', 'Bike Insurance',
                             'Two Wheeler Insurance']),
    'term': ('life_term', None, ['Term Plan', 'Term Life Insurance',
                                 'Term Assurance Plan',
                                 'Term Insurance Plan']),
    'savings': ('life_savings', None, ['Unit Linked Insurance Plan', 'ULIP',
                                       'Endowment Plan', 'Savings Plan',
                                       'Guaranteed Savings Plan',
                                       'Money Back Plan']),
    'travel': ('travel', None, ['Travel Insurance', 'Overseas Travel Policy',
                                'Schengen Travel Plan',
                                'Annual Multi-trip Travel Cover']),
    'home': ('home', None, ['Home Insurance', 'Home Contents Policy',
                            'Householder Policy',
                            'Home Building and Contents Cover']),
}
BRANDS = ['Secure', 'Elite', 'Supreme', 'Shield', 'Assure', 'Smart', 'Prime',
          'Protect', 'Advantage', 'Essential', 'Platinum', 'Gold', 'Optima',
          'iCare', 'Freedom', 'Wellness', 'Value']


def I(name, aliases, country, domain, sms, cats, takaful=False):
    return dict(name=name, aliases=aliases, country=country, domain=domain,
                sms=sms, cats=cats, takaful=takaful)


INSURERS = [
    I('HDFC ERGO', ['hdfc ergo'], 'IN', 'hdfcergo.com', 'HDFCER',
      ['health', 'motor', 'travel', 'home', 'pa', 'ci']),
    I('ICICI Lombard', ['icici lombard'], 'IN', 'icicilombard.com', 'ICICIL',
      ['health', 'motor', 'travel', 'home', 'group', 'bike']),
    I('Tata AIG', ['tata aig'], 'IN', 'tataaig.com', 'TATAIG',
      ['motor', 'health', 'travel', 'home', 'pa']),
    I('Star Health', ['star health', 'star health and allied insurance'],
      'IN', 'starhealth.in', 'STARHL', ['health', 'ci', 'pa', 'group']),
    I('Niva Bupa', ['niva bupa', 'max bupa'], 'IN', 'nivabupa.com', 'NIVABU',
      ['health', 'ci']),
    I('Care Health Insurance', ['care health', 'care health insurance',
                                'religare health'], 'IN',
      'careinsurance.com', 'CAREHI', ['health', 'ci', 'travel']),
    I('Aditya Birla Health Insurance', ['aditya birla health',
                                        'aditya birla health insurance',
                                        'abhi'], 'IN',
      'adityabirlacapital.com', 'ABHICL', ['health']),
    I('ManipalCigna', ['manipalcigna', 'manipal cigna'], 'IN',
      'manipalcigna.com', 'MCIGNA', ['health', 'pa']),
    I('New India Assurance', ['new india assurance', 'new india'], 'IN',
      'newindia.co.in', 'NIACL', ['health', 'motor', 'home']),
    I('United India Insurance', ['united india', 'united india insurance'],
      'IN', 'uiic.co.in', 'UIICHO', ['motor', 'health']),
    I('SBI General', ['sbi general', 'sbi general insurance'], 'IN',
      'sbigeneral.in', 'SBIGEN', ['motor', 'home', 'health', 'pa']),
    I('SBI Life', ['sbi life'], 'IN', 'sbilife.co.in', 'SBILIF',
      ['term', 'savings']),
    I('LIC', ['lic', 'life insurance corporation of india',
              'life insurance corporation'], 'IN', 'licindia.in', 'LICIND',
      ['savings', 'term']),
    I('HDFC Life', ['hdfc life'], 'IN', 'hdfclife.com', 'HDFCLI',
      ['term', 'savings']),
    I('ICICI Prudential Life', ['icici prudential life', 'icici pru life',
                                'icici prudential'], 'IN',
      'iciciprulife.com', 'IPRULI', ['term', 'savings']),
    I('Axis Max Life', ['axis max life', 'max life'], 'IN',
      'axismaxlife.com', 'MAXLIF', ['term', 'savings']),
    I('Kotak Life', ['kotak life', 'kotak mahindra life'], 'IN',
      'kotaklife.com', 'KLIFEI', ['term', 'savings']),
    I('Tata AIA', ['tata aia', 'tata aia life'], 'IN', 'tataaia.com',
      'TATAIA', ['term', 'savings']),
    I('Bajaj Allianz General', ['bajaj allianz', 'bajaj general',
                                'bajaj allianz general'], 'IN',
      'bajajallianz.co.in', 'BAGICL', ['motor', 'health', 'travel', 'bike']),
    I('Bajaj Allianz Life', ['bajaj allianz life', 'bajaj life'], 'IN',
      'bajajallianzlife.co.in', 'BALICL', ['term', 'savings']),
    I('Go Digit', ['digit', 'go digit', 'digit insurance'], 'IN',
      'godigit.com', 'GODIGT', ['motor', 'health', 'travel', 'bike']),
    I('Acko', ['acko'], 'IN', 'acko.com', 'ACKOGI', ['motor', 'health',
                                                    'bike']),
    I('IFFCO Tokio', ['iffco tokio', 'iffco-tokio'], 'IN',
      'iffcotokio.co.in', 'ITGIIN', ['motor', 'home']),
    I('Chola MS', ['chola ms', 'cholamandalam ms', 'cholamandalam'], 'IN',
      'cholainsurance.com', 'CHOLAM', ['motor', 'home']),
    I('Royal Sundaram', ['royal sundaram'], 'IN', 'royalsundaram.in',
      'RSGINS', ['motor', 'health']),
    I('Zuno General', ['zuno', 'zuno general'], 'IN', 'hizuno.com', 'ZUNOGI',
      ['motor', 'bike']),
    I('PNB MetLife', ['pnb metlife'], 'IN', 'pnbmetlife.com', 'PNBMET',
      ['term', 'savings']),
    I('Canara HSBC Life', ['canara hsbc life', 'canara hsbc'], 'IN',
      'canarahsbclife.com', 'CHLIFE', ['savings']),
    I('Bandhan Life', ['bandhan life', 'aegon life'], 'IN',
      'bandhanlife.com', 'BNDLIF', ['term']),
    I('Future Generali', ['future generali', 'generali central'], 'IN',
      'futuregenerali.in', 'FGIICL', ['motor', 'health']),
    I('Oriental Insurance', ['oriental insurance',
                             'the oriental insurance'], 'IN',
      'orientalinsurance.org.in', 'OICLHO', ['motor', 'health']),
    I('Galaxy Health', ['galaxy health'], 'IN', 'galaxyhealth.com', 'GLXHLT',
      ['health']),
    I('Universal Sompo', ['universal sompo'], 'IN', 'universalsompo.com',
      'USGICL', ['motor', 'pa']),
    I('Liberty General', ['liberty general'], 'IN', 'libertyinsurance.in',
      'LIBGEN', ['motor', 'bike']),
    # ---- UAE
    I('Daman', ['daman', 'national health insurance company'], 'AE',
      'damanhealth.ae', 'DAMAN', ['health', 'group']),
    I('GIG Gulf', ['gig gulf', 'gig', 'axa gulf'], 'AE', 'gig-gulf.com',
      'GIGGulf', ['motor', 'health', 'home', 'travel']),
    I('Sukoon', ['sukoon', 'oman insurance'], 'AE', 'sukoon.com', 'Sukoon',
      ['motor', 'health', 'home', 'travel', 'term']),
    I('Orient Insurance', ['orient insurance'], 'AE', 'insuranceuae.com',
      'ORIENT', ['motor', 'health', 'travel', 'group']),
    I('ADNIC', ['adnic', 'abu dhabi national insurance'], 'AE', 'adnic.ae',
      'ADNIC', ['motor', 'health', 'home']),
    I('Salama', ['salama', 'islamic arab insurance'], 'AE', 'salama.ae',
      'SALAMA', ['motor', 'health'], takaful=True),
    I('Dubai Islamic Insurance', ['aman', 'dubai islamic insurance'], 'AE',
      'aman.ae', 'AMAN', ['motor', 'health'], takaful=True),
    I('Watania', ['watania', 'watania international'], 'AE', 'watania.ae',
      'Watania', ['motor', 'home'], takaful=True),
    I('Takaful Emarat', ['takaful emarat'], 'AE', 'takafulemarat.com',
      'TKEMARAT', ['health', 'term'], takaful=True),
    I('Noor Takaful', ['noor takaful'], 'AE', 'noortakaful.com', 'NoorTkfl',
      ['motor', 'travel'], takaful=True),
    I('RSA', ['rsa'], 'AE', 'rsadirect.ae', 'RSA', ['motor', 'home',
                                                   'travel']),
    I('Al Sagr', ['al sagr', 'al sagr national insurance'], 'AE',
      'alsagrins.ae', 'AlSagr', ['motor']),
    I('Dubai Insurance', ['dubai insurance'], 'AE', 'dubins.ae', 'DubaiIns',
      ['health', 'motor']),
    I('Union Insurance', ['union insurance'], 'AE', 'unioninsurance.ae',
      'UnionIns', ['motor', 'health']),
    I('MetLife', ['metlife', 'metlife gulf'], 'AE', 'metlife.ae', 'MetLife',
      ['term', 'pa', 'ci']),
    I('Zurich International Life', ['zurich international life',
                                    'zurich international', 'zurich'], 'AE',
      'zurich.ae', 'Zurich', ['savings', 'term']),
    I('Friends Provident International',
      ['friends provident international', 'friends provident', 'fpi'], 'AE',
      'fpinternational.ae', 'FPI', ['savings']),
    I('Cigna', ['cigna', 'cigna global', 'cigna healthcare'], 'AE',
      'cignaglobal.com', 'Cigna', ['health']),
    I('Bupa Global', ['bupa global', 'bupa'], 'AE', 'bupaglobal.com', 'Bupa',
      ['health']),
    I('Allianz Care', ['allianz care', 'allianz'], 'AE', 'allianzcare.com',
      'Allianz', ['health']),
    I('Emirates Insurance', ['emirates insurance'], 'AE', 'eminsco.com',
      'EIC', ['motor', 'home']),
    I('Al Ain Ahlia', ['al ain ahlia'], 'AE', 'alahlia.ae', 'AAAI',
      ['motor']),
    I('Fidelity United', ['fidelity united'], 'AE', 'fidelityunited.ae',
      'FidUnited', ['motor', 'health']),
]
INS_BY = {i['name']: i for i in INSURERS}

BROKERS = {
    'IN': [('Policybazaar', 'policybazaar.com', 'PLCYBZ'),
           ('Turtlemint', 'turtlemint.com', 'TRTLMT'),
           ('Ditto Insurance', 'joinditto.in', 'DITTOI'),
           ('InsuranceDekho', 'insurancedekho.com', 'INSDKO'),
           ('Coverfox', 'coverfox.com', 'CVRFOX'),
           ('PolicyX', 'policyx.com', 'PLCYXX')],
    'AE': [('Policybazaar.ae', 'policybazaar.ae', 'PBUAE'),
           ('InsuranceMarket.ae', 'insurancemarket.ae', 'InsMarket'),
           ('Yallacompare', 'yallacompare.com', 'YallaComp'),
           ('Souqalmal', 'souqalmal.com', 'Souqalmal')],
}
BANCA = {
    'IN': [('HDFC Bank', 'hdfcbank.net', 'HDFCBK',
            ['HDFC Life', 'HDFC ERGO']),
           ('ICICI Bank', 'icicibank.com', 'ICICIB',
            ['ICICI Prudential Life', 'ICICI Lombard']),
           ('Axis Bank', 'axisbank.com', 'AXISBK', ['Axis Max Life']),
           ('Kotak Mahindra Bank', 'kotak.com', 'KOTAKB', ['Kotak Life']),
           ('State Bank of India', 'sbi.co.in', 'SBIINB',
            ['SBI Life', 'SBI General'])],
    'AE': [('Emirates NBD', 'emiratesnbd.com', 'EmiratesNBD',
            ['Sukoon', 'MetLife']),
           ('Mashreq', 'mashreq.com', 'Mashreq', ['Sukoon']),
           ('ADCB', 'adcb.com', 'ADCB', ['GIG Gulf', 'MetLife']),
           ('FAB', 'bankfab.com', 'FAB', ['GIG Gulf', 'Zurich International Life']),
           ('Dubai Islamic Bank', 'dib.ae', 'DIB', ['Salama', 'Dubai Islamic Insurance'])],
}
TPAS = {
    'IN': [('Medi Assist', 'mediassist.in', 'MEDIAS'),
           ('MDIndia Health Insurance TPA', 'mdindia.com', 'MDINDA'),
           ('Paramount Health Services', 'paramounttpa.com', 'PHSTPA'),
           ('Vidal Health TPA', 'vidalhealth.com', 'VIDALH'),
           ('Health India Insurance TPA', 'healthindiatpa.com', 'HITPAS')],
    'AE': [('NextCare', 'nextcarehealth.com', 'NextCare'),
           ('NAS Neuron', 'nas.ae', 'NAS'),
           ('MedNet', 'mednet-uae.com', 'MedNet'),
           ('FMC Network', 'fmc.ae', 'FMC'),
           ('Inayah TPA', 'inayah.ae', 'Inayah')],
}


def policy_number(ins, cat):
    """(printed reference, last4)."""
    l4 = last4_digits()
    code = {'health': 'MED', 'group': 'GMC', 'motor': 'MTR', 'bike': 'MTR', 'home': 'HOM', 'travel': 'TRV'}.get(cat, 'GEN')
    yy = pick(['25', '26'])
    if ins['country'] == 'IN':
        if cat in ('term', 'savings'):
            f = pick(['n9', 'n8', 'C{yy}', 'n10'])
            if f == 'n9':
                ref = digits(5) + l4
            elif f == 'n8':
                ref = digits(4) + l4
            elif f == 'n10':
                ref = digits(6) + l4
            else:
                ref = f'C{digits(5)}{l4}'
        else:
            f = R.randint(0, 6)
            ref = [f'OG-{yy}-{digits(4)}-{digits(4)}-{digits(4)}{l4}',
                   f'{digits(4)}/{digits(4)}/{digits(2)}{l4}',
                   f'P{digits(3)}{pick("ABCDEFGHK")}{digits(4)}{l4}',
                   f'{digits(10)}{l4}',
                   f'3{digits(4)}/{digits(3)}/{yy}/{digits(2)}{l4}',
                   f'HLT/{yy}/{digits(2)}{l4}',
                   f'2026-{code[:2]}-{digits(3)}{l4}'][f]
    else:
        if ins['takaful']:
            ref = pick([f'TK-{digits(4)}-{digits(2)}{l4}',
                        f'{code}/TKF/{yy}/{digits(2)}{l4}',
                        f'C{digits(6)}{l4}'])
        else:
            ref = pick([f'P/{digits(2)}/{digits(4)}/{digits(2)}{l4}',
                        f'DXB-{code}-{digits(3)}{l4}',
                        f'HC{digits(4)}{l4}',
                        f'{digits(2)}{pick("ABCDE")}{digits(6)}{l4}',
                        f'AUH/{yy}/{digits(3)}{l4}'])
    return ref, l4


def masked(ref, l4):
    st = R.randint(0, 3)
    if st == 0:
        return 'X' * max(4, len(ref) - 4) + l4
    if st == 1:
        return '****' + l4
    if st == 2:
        return 'xxxx-xxxx-' + l4
    return '•••• ' + l4


def claim_number(country):
    return pick([f'CLM{digits(8)}', f'RR-HEA-{digits(8)}',
                 f'{pick(["25", "26"])}/CL/{digits(6)}', f'CL-{digits(7)}',
                 f'MC{digits(9)}', f'C{digits(4)}-{digits(5)}'])


def ins_amounts(ins, cat):
    """(premium_minor, currency, sum_insured_minor, si_printed_kind)."""
    c = ins['country']
    gst = 1.18 if c == 'IN' else 1.05
    if c == 'IN':
        cur = 'INR'
        base = {'health': (6500, 52000), 'group': (0, 0), 'ci': (2600, 21000),
                'pa': (500, 4300), 'motor': (2100, 24000),
                'bike': (750, 3000), 'term': (7600, 41000),
                'savings': (20000, 210000), 'travel': (600, 7600),
                'home': (1300, 10000)}[cat]
        si = {'health': [300000, 500000, 1000000, 1500000, 2500000, 5000000,
                         10000000],
              'group': [300000, 500000, 700000],
              'ci': [500000, 1000000, 2500000, 5000000],
              'pa': [500000, 1000000, 2500000, 5000000],
              'term': [5000000, 10000000, 15000000, 20000000],
              'savings': [300000, 500000, 1000000, 2000000, 3000000],
              'home': [1000000, 2500000, 5000000, 10000000]}.get(cat)
        if cat == 'motor':
            si_v = R.randint(45000, 1400000)
        elif cat == 'bike':
            si_v = R.randint(24000, 120000)
        elif cat == 'travel':
            si_v = None
        else:
            si_v = pick(si)
    else:
        cur = 'AED'
        if ins['name'] in ('Zurich International Life',
                           'Friends Provident International'):
            cur = pick(['USD', 'USD', 'GBP'])
        if ins['name'] in ('Cigna', 'Bupa Global', 'Allianz Care') and chance(0.5):
            cur = 'USD'
        base = {'health': (620, 13000), 'group': (0, 0), 'ci': (280, 2800),
                'pa': (280, 2800), 'motor': (1050, 6200), 'bike': (400, 900),
                'term': (1150, 8600), 'savings': (300, 2000),
                'travel': (45, 620), 'home': (330, 2700)}[cat]
        si = {'health': [150000, 250000, 500000, 1000000, 5000000],
              'group': [150000, 500000, 1000000],
              'ci': [250000, 500000, 1000000, 2000000],
              'pa': [250000, 500000, 1000000],
              'term': [500000, 1000000, 2000000, 5000000],
              'savings': None,
              'home': [100000, 250000, 400000, 600000]}.get(cat)
        if cat == 'motor':
            si_v = round_to(R.randint(35000, 260000), 500)
        elif cat in ('travel', 'savings'):
            si_v = None
        else:
            si_v = pick(si)
    if base == (0, 0):
        prem = None
    else:
        b = R.randint(*base)
        if chance(0.6):
            prem = int(round(b * gst * 100))
        else:
            prem = b * 100
    return prem, cur, (si_v * 100 if si_v else None)


def claim_amount(ins, cat):
    if cat == 'travel':
        cur = pick(['EUR', 'USD', 'THB', 'SGD', 'GBP']) if chance(0.5) else (
            'INR' if ins['country'] == 'IN' else 'AED')
        rng = {'EUR': (90, 4200), 'USD': (110, 4800), 'THB': (3000, 90000),
               'SGD': (150, 5200), 'GBP': (80, 3600), 'INR': (8000, 300000),
               'AED': (400, 16000)}[cur]
    elif ins['country'] == 'IN':
        cur = 'INR'
        rng = {'motor': (6000, 240000), 'bike': (2500, 40000),
               'ci': (500000, 2500000), 'pa': (20000, 500000),
               'home': (15000, 600000)}.get(cat, (8000, 450000))
    else:
        cur = 'USD' if ins['name'] in ('Cigna', 'Bupa Global', 'Allianz Care') and chance(0.5) else 'AED'
        rng = {'motor': (1500, 30000), 'home': (800, 25000),
               'ci': (100000, 500000), 'pa': (5000, 100000)}.get(cat, (250, 45000))
    v = R.randint(*rng)
    minor = v * 100 + (R.choice([0, 0, 0, 50, R.randint(1, 99)]) if cur != 'THB' else 0)
    return minor, cur


# ------------------------------------------------------------------ rendering
class Mail:
    """A mail under construction: field rows plus prose, rendered later."""

    def __init__(self):
        self.title = ''
        self.subject = ''
        self.greeting = ''
        self.intro = []      # sentences
        self.fields = []     # (label, value)
        self.outro = []
        self.noise = []      # extra lines (offers, help desk, legal)
        self.sign = []
        self.footer = []
        self.sms = ''        # one-line text for sms / whatsapp
        self.wa = None       # list of lines for whatsapp
        self.digest_other = []


PROSE_KEYS = {
    'Policy No.': 'This concerns policy {v}.',
}


def kv_block(fields, style):
    sep = style.get('sep', ': ')
    width = style.get('width', 0)
    out = []
    for lab, val in fields:
        if style.get('leaders'):
            out.append(f'{lab} {"." * max(3, 26 - len(lab))} {val}')
        elif width:
            out.append(f'{lab.ljust(width)}{sep}{val}')
        else:
            out.append(f'{lab}{sep}{val}')
    return out


def cols_block(fields):
    """Header row and value row, aligned with spaces (3 to 5 columns)."""
    out = []
    i = 0
    while i < len(fields):
        chunk = fields[i:i + R.randint(3, 4)]
        i += len(chunk)
        widths = [max(len(l), len(v)) + 3 for l, v in chunk]
        out.append(''.join(l.ljust(w) for (l, _), w in zip(chunk, widths)).rstrip())
        out.append(''.join(v.ljust(w) for (_, v), w in zip(chunk, widths)).rstrip())
        out.append('')
    return out


def pipe_block(fields):
    out = ['| Particulars | Details |', '|---|---|']
    for l, v in fields:
        out.append(f'| {l} | {v} |')
    return out


def prose_of(fields):
    out = []
    for l, v in fields:
        out.append(pick([f'{l}: {v}.', f'The {l.lower()} is {v}.',
                         f'{l} - {v}.']))
    return ' '.join(out)


def render_plain(m, style):
    lines = []
    if style.get('title_line'):
        lines += [m.title.upper() if chance(0.5) else m.title, '']
    if m.greeting:
        lines += [m.greeting, '']
    for s in m.intro:
        lines.append(s)
    lines.append('')
    lay = style['layout']
    if lay == 'kv':
        lines += kv_block(m.fields, style)
    elif lay == 'cols':
        lines += cols_block(m.fields)
    elif lay == 'pipe':
        lines += pipe_block(m.fields)
    elif lay == 'prose':
        if m.fields:
            lines.append(prose_of(m.fields))
    elif lay == 'stacked':
        for l, v in m.fields:
            lines += [l, v, '']
    lines.append('')
    lines += m.outro
    if m.noise:
        lines += [''] + m.noise
    if m.sign:
        lines += [''] + m.sign
    if m.footer:
        lines += ['', '-' * R.randint(20, 40)] + m.footer
    return '\n'.join(lines).strip() + '\n'


def esc(s):
    return html.escape(s, quote=False)


def render_html(m, style):
    lay = style['layout']
    pre = ''
    if chance(0.5):
        pre = (f'<div style="display:none;max-height:0;overflow:hidden">'
               f'{esc(pick(["Renew in 2 minutes and save more", "Your policy update inside", "Important information about your cover", "View this email in your browser"]))}</div>')
    head = ('<!DOCTYPE html><html><head><meta charset="utf-8">'
            '<style>td{font-family:Arial,sans-serif;font-size:14px}'
            '.lbl{color:#666}</style></head><body>')
    parts = [head, pre,
             '<table width="600" cellpadding="0" cellspacing="0" align="center">',
             f'<tr><td><img src="cid:logo01" alt="logo" width="120"></td></tr>',
             f'<tr><td><h2 style="color:#0b3d91">{esc(m.title)}</h2></td></tr>',
             '<tr><td>']
    if m.greeting:
        parts.append(f'<p>{esc(m.greeting)}</p>')
    for s in m.intro:
        parts.append(f'<p>{esc(s)}</p>')
    if lay == 'rows':
        parts.append('<table border="1" cellpadding="6" style="border-collapse:collapse">')
        for l, v in m.fields:
            parts.append(f'<tr><td class="lbl">{esc(l)}</td><td><b>{esc(v)}</b></td></tr>')
        parts.append('</table>')
    elif lay == 'hcols':
        parts.append('<table border="1" cellpadding="5"><tr>')
        parts += [f'<th>{esc(l)}</th>' for l, _ in m.fields]
        parts.append('</tr><tr>')
        parts += [f'<td>{esc(v)}</td>' for _, v in m.fields]
        parts.append('</tr></table>')
    elif lay == 'cards':
        for l, v in m.fields:
            parts.append(f'<div style="margin:8px 0"><div class="lbl" style="font-size:12px">{esc(l)}</div>'
                         f'<div style="font-size:18px;font-weight:bold">{esc(v)}</div></div>')
    elif lay == 'bold':
        parts.append('<p>')
        parts += [f'<strong>{esc(l)}:</strong> {esc(v)}<br>' for l, v in m.fields]
        parts.append('</p>')
    elif lay == 'dl':
        parts.append('<dl>')
        parts += [f'<dt>{esc(l)}</dt><dd>{esc(v)}</dd>' for l, v in m.fields]
        parts.append('</dl>')
    elif lay == 'ul':
        parts.append('<ul>')
        parts += [f'<li>{esc(l)} &ndash; <span>{esc(v)}</span></li>' for l, v in m.fields]
        parts.append('</ul>')
    for s in m.outro:
        parts.append(f'<p>{esc(s)}</p>')
    if style.get('button'):
        parts.append(f'<p><a href="https://example.com/r/{digits(6)}" '
                     f'style="background:#e4002b;color:#fff;padding:10px 18px">{esc(style["button"])}</a></p>')
    for s in m.noise:
        parts.append(f'<p style="font-size:12px;color:#555">{esc(s)}</p>')
    if m.sign:
        parts.append('<p>' + '<br>'.join(esc(s) for s in m.sign) + '</p>')
    parts.append('</td></tr>')
    if m.footer:
        parts.append('<tr><td style="font-size:10px;color:#999">' +
                     '<br>'.join(esc(s) for s in m.footer) + '</td></tr>')
    parts.append('</table></body></html>')
    joiner = '\n' if chance(0.6) else ''
    return joiner.join(parts)


def render_pdf(m):
    """Text as pulled out of a PDF: page furniture, two fields per line."""
    w = R.randint(88, 110)
    lines = [m.title.upper().center(w).rstrip(), '']
    for s in m.intro:
        # PDF text wraps hard at the page width
        while len(s) > w:
            cut = s.rfind(' ', 0, w)
            lines.append(s[:cut])
            s = s[cut + 1:]
        lines.append(s)
    lines.append('')
    f = list(m.fields)
    i = 0
    sep = pick([' : ', ': ', '   '])
    while i < len(f):
        if i + 1 < len(f) and chance(0.7):
            a = f'{f[i][0]}{sep}{f[i][1]}'
            b = f'{f[i+1][0]}{sep}{f[i+1][1]}'
            lines.append(a.ljust(max(len(a) + 4, w // 2)) + b)
            i += 2
        else:
            lines.append(f'{f[i][0]}{sep}{f[i][1]}')
            i += 1
    lines.append('')
    lines += m.outro
    lines += [''] + m.noise
    lines += ['', f'Page 1 of {R.randint(1, 3)}'.rjust(w)]
    if m.footer:
        lines += m.footer
    return '\n'.join(lines) + '\n'


def wrap_forward(body, orig_from, orig_date, subject, to, html_mode):
    style = R.randint(0, 2)
    if html_mode:
        hdr = (f'<div dir="ltr">{esc(pick(["FYI", "Please check", "Forwarding for records", "pls note"]))}<br><br>'
               f'<div class="gmail_quote">---------- Forwarded message ---------<br>'
               f'From: <b>{esc(orig_from)}</b><br>Date: {esc(orig_date)}<br>'
               f'Subject: {esc(subject)}<br>To: {esc(to)}<br></div><br>')
        return hdr + body + '</div>'
    if style == 0:
        hdr = (f'{pick(["FYI", "See below", "Saving this here", "for the tracker", ""])}\n\n'
               f'---------- Forwarded message ---------\nFrom: {orig_from}\n'
               f'Date: {orig_date}\nSubject: {subject}\nTo: {to}\n\n')
        return hdr + body
    if style == 1:
        hdr = (f'{pick(["Sent from my iPhone", "fwd", "Pls file"])}\n\n'
               f'________________________________\nFrom: {orig_from}\n'
               f'Sent: {orig_date}\nTo: {to}\nSubject: {subject}\n\n')
        return hdr + body
    hdr = ('-----Original Message-----\n'
           f'From: {orig_from}\nSent: {orig_date}\nTo: {to}\nSubject: {subject}\n\n')
    return pick(['Forwarding.\n\n', '', 'Kindly note.\n\n']) + hdr + body


def wrap_reply_top(body, top, user_from, user_date, user_text):
    """The insurer's or bank's answer on top, the user's question quoted."""
    quoted = '\n'.join('> ' + l for l in user_text.split('\n'))
    return (f'{top}\n\n{body}\n\nOn {user_date}, {user_from} wrote:\n{quoted}\n')


def mail_date_str(d):
    return f'{DOW[d.weekday()]}, {d.day} {MON[d.month-1]} {d.year} at {R.randint(8, 20)}:{R.randint(0, 59):02d}'


DISCLAIM_IN = [
    'Insurance is the subject matter of solicitation.',
    'IRDAI Registration No. {n}. CIN: U66010MH20{y}PLC{c}.',
    'Beware of spurious phone calls and fictitious/fraudulent offers. IRDAI is not involved in activities like selling insurance policies.',
    'This is a system generated mail. Please do not reply.',
    'For any queries call our 24x7 toll free number 1800 {a} {b}.',
    'Tax benefits are subject to changes in tax laws.',
    'GSTIN: 27AAACX{g}Z{h}',
]
DISCLAIM_AE = [
    'Licensed by the Central Bank of the UAE (formerly the Insurance Authority), Registration No. {n}.',
    'This is an automatically generated email. Please do not reply.',
    'Customer care: 800 {a}{b} (toll free within the UAE).',
    'Terms, conditions and exclusions apply as per the policy wording.',
    'TRN: 100{t}',
]


def disclaimers(country, k=2):
    pool = DISCLAIM_IN if country == 'IN' else DISCLAIM_AE
    out = []
    for s in R.sample(pool, k):
        out.append(s.format(n=R.randint(100, 199), y=R.randint(0, 9),
                            c=digits(6), a=digits(3), b=digits(4),
                            g=digits(4), h=pick('ABCDEFGH'),
                            t=digits(12)))
    return out


def offer_noise(country, cur_style):
    """An unrelated amount or date, the way real mails cross-sell."""
    cur = cur_style['cur']
    small = fmt_money(R.choice([49900, 99900, 129900, 25000, 50000, 19900]),
                      cur_style)
    return pick([
        f'Add a Zero Depreciation cover for just {small} more.',
        f'Refer a friend and get {small} cashback on your next renewal.',
        f'Get a free health check-up worth {small} with your policy.',
        f'Upgrade your cover today: plans starting at {small} per month.',
        'Download our app to manage your policy, track claims and renew in seconds.',
        f'Save up to {R.randint(10, 25)}% with our multi-year option.',
        'Link your ABHA ID to your health policy for faster cashless claims.' if country == 'IN' else 'Now covering Dubai, Northern Emirates and Abu Dhabi visas.',
    ])


# ------------------------------------------------------------------ insurance cases
CAT_NOUN = {'health': 'health', 'group': 'group health', 'ci': 'critical illness',
            'pa': 'personal accident', 'motor': 'motor', 'bike': 'two wheeler',
            'term': 'term', 'savings': 'savings', 'travel': 'travel', 'home': 'home'}


def fake_reg(country):
    if country == 'IN':
        return f'{pick(["KA", "MH", "DL", "TN", "KL", "GJ"])} {R.randint(1, 50):02d} {pick(["AB", "MX", "CZ", "HK"])} {digits(4)}'
    return f'{pick(["Dubai", "Abu Dhabi", "Sharjah"])} {pick("ABCDEFGHIJKLMNOPQRS")} {digits(5)}'


def choose_ins(kind, country):
    seg_w = {'renewal_due': [('direct', 6), ('broker', 2), ('banca', 1.5)],
             'premium_paid': [('direct', 6), ('broker', 1.5), ('banca', 1.5)],
             'policy_issued': [('direct', 6), ('broker', 2), ('banca', 1)],
             'claim_update': [('direct', 5), ('tpa', 4), ('broker', 1)],
             'policy_ended': [('direct', 6), ('banca', 1)]}[kind]
    segs, ws = zip(*seg_w)
    seg = R.choices(segs, ws)[0]
    via = None
    if seg == 'banca':
        b = pick(BANCA[country])
        ins = INS_BY[pick(b[3])]
        via = dict(type='banca', name=b[0], domain=b[1], sms=b[2])
    elif seg == 'tpa':
        t = pick(TPAS[country])
        ins = pick([i for i in INSURERS if i['country'] == country and
                    set(i['cats']) & {'health', 'group'}])
        via = dict(type='tpa', name=t[0], domain=t[1], sms=t[2])
    else:
        pool = [i for i in INSURERS if i['country'] == country]
        if kind == 'claim_update':
            pool = [i for i in pool if set(i['cats']) - {'term', 'savings'}]
        ins = pick(pool)
        if seg == 'broker':
            b = pick(BROKERS[country])
            via = dict(type='broker', name=b[0], domain=b[1], sms=b[2])
    cats = list(ins['cats'])
    if kind == 'claim_update':
        cats = [c for c in cats if c not in ('term', 'savings')] or ['health']
    if via and via['type'] == 'tpa':
        cats = [c for c in cats if c in ('health', 'group')] or ['health']
    cat = pick(cats)
    return ins, via, cat


def ins_case(idx, kind, channel_hint=None):  # noqa: C901
    country = 'IN' if chance(0.58) else 'AE'
    ins, via, cat = choose_ins(kind, country)
    country = ins['country']
    tak = ins['takaful']
    holder = person()
    first = holder.split()[0]
    ref, l4 = policy_number(ins, cat)
    show_ref = masked(ref, l4) if chance(0.25) else ref
    pk, pk_alt, words = CATS[cat]
    kind_word = pick(words)
    named = chance(0.88)
    if tak and cat in ('motor', 'health', 'home'):
        kind_word = kind_word.replace('Insurance', 'Takaful').replace('Policy', 'Takaful Cover')
    product = f'{pick(BRANDS)} {kind_word}' if named else pick(
        ['Enhanced Plan', 'Platinum Plan', 'Comprehensive Plan', 'Elite Cover', 'Basic Plan', 'Premier Plan'])
    prem, cur, si = ins_amounts(ins, cat)
    ms = money_style(cur)
    ds = pick(DATE_STYLES)
    rec = rand_date(D(2026, 11, 2), D(2026, 12, 27))
    life = cat in ('term', 'savings')
    m = Mail()
    E = {'kind': kind, 'insurer': ins['name'],
         'insurer_aliases': ins['aliases']}
    cand = {}   # label key -> (value, evidence string)
    tags = [country.lower(), via['type'] if via else 'direct']
    if tak:
        tags.append('takaful')
    prem_word = 'Contribution' if tak else 'Premium'
    pol_word = 'Certificate No.' if tak and chance(0.6) else pick(
        ['Policy No.', 'Policy Number', 'Policy #', 'Policy No', 'Policy Ref'])
    mode = pick(['Annual', 'Yearly', 'Half-yearly', 'Quarterly', 'Monthly']) if life else None
    months = {'Annual': 12, 'Yearly': 12, 'Half-yearly': 6, 'Quarterly': 3, 'Monthly': 1}.get(mode, 12)
    if prem and life and months < 12:
        prem = int(round(prem * months / 12 / 100)) * 100 + (prem % 100 if chance(0.5) else 0)
    insurer_disp = ins['name']
    m.greeting = pick([f'Dear {holder},', f'Dear {first},', 'Dear Customer,',
                       f'Dear Mr./Ms. {holder.split()[1]},', f'Hi {first},',
                       'Dear Valued Customer,', 'Dear Policyholder,'])
    fields = []

    def F(label, value, key=None, ev=None):
        fields.append((label, value))
        if key:
            cand[key] = ev if ev is not None else value

    def add_si():
        if si is None:
            return
        if country == 'IN' and si % 10000000 == 0 and chance(0.45):
            s = fmt_lakh(si)
        else:
            s = fmt_money(si, money_style(cur) if cat != 'travel' else ms)
        lab = ('IDV' if cat in ('motor', 'bike') and country == 'IN' else
               'Vehicle Value' if cat in ('motor',) else
               'Annual Limit' if cat in ('health', 'group') and country == 'AE' else
               'Sum Assured' if life else pick(['Sum Insured', 'Sum Insured', 'Cover Amount', 'Basic Sum Insured']))
        if lab == 'IDV' and chance(0.5):
            lab = 'Insured Declared Value (IDV)'
        F(lab, s, 'sum_insured_minor', (si, s))

    def add_ref(label=None):
        F(label or pol_word, show_ref, 'policy_last4', (l4, show_ref))

    def add_product():
        F(pick(['Plan', 'Product', 'Product Name', 'Plan Name', 'Policy Type', 'Cover']), product)

    prem_s = fmt_money(prem, ms) if prem else None
    noise_dates = []

    if kind == 'renewal_due':
        due = plus_days(rec, R.randint(2, 45))
        due_s = fmt_date(due, ds)
        variant = pick(['notice', 'notice', 'expiry', 'lapse'] if life else ['notice', 'expiry', 'expiry'])
        m.title = pick({'notice': ['Renewal Reminder', 'Premium Due Notice', 'Renewal Notice', 'Premium Reminder'],
                        'expiry': ['Your policy is expiring soon', 'Policy Expiry Reminder', 'Renew now to stay protected'],
                        'lapse': ['Premium overdue: act now', 'Your policy may lapse', 'Grace period reminder']}[variant])
        m.subject = pick([f'{m.title} - {pol_word} {show_ref}',
                          f'{insurer_disp}: {m.title}',
                          f'{product}: renewal due on {due_s}',
                          f'Reminder: your {CAT_NOUN[cat]} cover expires on {due_s}' if not life else f'Premium due on {due_s} for policy {show_ref}',
                          f'{R.randint(3, 30)} days left to renew'])
        if variant == 'lapse':
            g = plus_days(due, pick([15, 30]))
            m.intro.append(pick([
                f'The {prem_word.lower()} for your policy was due on {due_s} and is still unpaid. Pay before the grace period ends on {fmt_date(g, ds)} to keep your cover.',
                f'We have not received your {prem_word.lower()} due on {due_s}. Your policy is in its grace period which ends on {fmt_date(g, ds)}.']))
            cand['renews_on'] = (due, due_s)
        elif variant == 'expiry':
            m.intro.append(pick([
                f'Your {product} expires on {due_s}. Renew it today to avoid a break in cover.',
                f'Your policy with {insurer_disp} is set to expire on {due_s}.',
                f'Just a reminder that your cover ends on {due_s}. Renewing on time keeps your benefits intact.']))
            cand['renews_on'] = (due, due_s)
        else:
            m.intro.append(pick([
                f'This is a gentle reminder that your {prem_word.lower()} is due for the policy mentioned below.',
                f'Your {mode.lower() if mode else "renewal"} {prem_word.lower()} for {product} is due shortly.' if life else f'Your {product} is due for renewal. Details of your renewal are below.',
                'Please find below the details of your upcoming renewal.']))
            F(pick(['Due Date', 'Premium Due Date', 'Renewal Due Date', 'Due On']), due_s, 'renews_on', (due, due_s))
        if chance(0.6):
            F(pick(['Policy Holder', 'Proposer Name', 'Insured Name', 'Name']), holder)
        add_ref()
        if named or chance(0.5):
            add_product()
        if variant != 'notice' and chance(0.6):
            F(pick(['Expiry Date', 'Policy Expiry Date', 'Valid Till', 'Due Date']), due_s)
        if prem:
            lab = pick([f'Renewal {prem_word}', f'{prem_word} Payable', f'Total {prem_word} (incl. GST)' if country == 'IN' else f'{prem_word} (incl. VAT)',
                        'Amount Due', f'{prem_word} Amount']) if not life else pick([f'{prem_word} Amount', f'Installment {prem_word}', f'{prem_word} Due', 'Amount Payable'])
            F(lab, prem_s, 'premium_minor', (prem, prem_s))
        if mode:
            F('Payment Mode', mode)
        if chance(0.5):
            add_si()
        if cat in ('motor', 'bike'):
            F(pick(['Vehicle No.', 'Registration No.', 'Plate No.']), fake_reg(country))
            if country == 'IN' and chance(0.6):
                F('No Claim Bonus', f'{pick([20, 25, 35, 45, 50])}%')
        if prem and chance(0.2):
            old = int(prem * R.uniform(0.85, 0.97))
            F(pick(['Last Year Premium', 'Previous Premium', 'Expiring Premium']), fmt_money(old, ms))
        m.outro.append(pick(['Renew online in a few clicks using the link below.',
                             'You can pay using UPI, net banking or card.' if country == 'IN' else 'You can pay online by card or through our app.',
                             'Ignore this message if you have already paid.',
                             'Please renew before the due date to continue enjoying uninterrupted cover.']))
        if life and chance(0.4):
            m.noise.append(f'Fund value as on {fmt_date(plus_days(rec, -1), ds)}: {fmt_money(R.randint(150000, 900000) * 100 if cur == "INR" else R.randint(5000, 90000) * 100, ms)}' if cat == 'savings' else 'Paying on time keeps all your benefits active.')

    elif kind == 'premium_paid':
        paid = plus_days(rec, -R.randint(0, 3))
        paid_s = fmt_date(paid, ds)
        renewed = (not life) and chance(0.3)
        if renewed:
            E['kind_alt'] = 'policy_issued'
        m.title = pick(['Payment Received', 'Premium Receipt', 'Thank you for your payment',
                        'Premium Acknowledgement', 'Renewal Successful' if renewed else 'Payment Confirmation'])
        m.subject = pick([f'{m.title} - {pol_word} {show_ref}', f'{insurer_disp} {m.title.lower()}',
                          f'Receipt for {prem_word.lower()} paid on {paid_s}', f'{m.title}: {product}'])
        if renewed:
            m.intro.append(pick([f'Your policy has been renewed successfully and we have received your payment. Thank you for staying with {insurer_disp}.',
                                 'Great news! Your renewal is complete and the payment has been received.']))
        else:
            m.intro.append(pick([f'We acknowledge with thanks the receipt of your {prem_word.lower()} as detailed below.',
                                 f'Thank you! Your payment towards your {insurer_disp} policy has been received.',
                                 f'Your {prem_word.lower()} payment was successful.']))
        F(pick(['Receipt No.', 'Transaction ID', 'Receipt Number', 'Txn Ref']), pick([f'R{digits(9)}', f'{digits(12)}', f'TXN{digits(8)}']))
        add_ref()
        if named or chance(0.5):
            add_product()
        if prem:
            F(pick(['Amount Received', f'{prem_word} Received', 'Amount Paid', f'{prem_word} Paid', 'Payment Amount']), prem_s, 'premium_minor', (prem, prem_s))
        F(pick(['Payment Date', 'Date of Payment', 'Receipt Date', 'Paid On', 'Transaction Date']), paid_s, 'paid_on', (paid, paid_s))
        F(pick(['Payment Mode', 'Paid via', 'Mode']), pick(['UPI', 'Net Banking', f'Credit Card ending {digits(4)}', 'Auto debit (e-mandate)', 'Debit Card', 'Apple Pay']))
        if renewed:
            st = plus_days(paid, R.randint(0, 6))
            en = plus_days(plus_months(st, 12), -1)
            F(pick(['Period of Insurance', 'Policy Period', 'Cover Period']),
              f'{fmt_date(st, ds)} to {fmt_date(en, ds)}')
            cand['start_on'] = (st, fmt_date(st, ds))
            cand['renews_on'] = (en, fmt_date(en, ds))
        elif life and chance(0.7):
            nd = plus_months(paid, months)
            F(pick(['Next Due Date', 'Next Premium Due', 'Next Installment Due On']), fmt_date(nd, ds), 'renews_on', (nd, fmt_date(nd, ds)))
        if mode:
            F('Frequency', mode)
        if chance(0.3):
            add_si()
        if country == 'IN' and prem and chance(0.35):
            base = int(round(prem / 1.18))
            m.noise.append(f'Breakup: Net premium {fmt_money(base, ms)} plus GST {fmt_money(prem - base, ms)}.')
        if life and chance(0.4):
            m.noise.append(f'This receipt can be used for tax benefit u/s 80C{"D" if cat == "health" else ""} as per prevailing tax laws.' if country == 'IN' else 'Keep this receipt for your records.')

    elif kind == 'policy_issued':
        st = plus_days(rec, R.randint(-3, 10))
        group = cat == 'group'
        m.title = pick(['Welcome to ' + insurer_disp, 'Your policy is issued', 'Policy Schedule',
                        'Your policy documents', 'Certificate of Insurance', 'Policy Confirmation'])
        if group:
            m.title = pick(['Your group health e-card is ready', 'Welcome to your employee health cover'])
        m.subject = pick([f'{m.title} - {pol_word} {show_ref}', f'{insurer_disp}: {m.title}',
                          f'Your {product} - policy documents', f'Policy issued: {show_ref}'])
        m.intro.append(pick([f'Thank you for choosing {insurer_disp}. Your policy has been issued and the documents are attached.',
                             'Congratulations! Your policy is now active. Please find the key details below.',
                             f'We are pleased to confirm the issuance of your {product}.' if named else 'We are pleased to confirm that your policy has been issued.',
                             f'Your employer has enrolled you in a {product}. Your e-card is attached.' if group else 'Please review the policy schedule and let us know within 15 days if anything needs correction.']))
        add_ref()
        if named or chance(0.5):
            add_product()
        F(pick(['Insured', 'Policy Holder', 'Name of Insured', 'Member Name']), holder)
        if life:
            nd = plus_months(st, months)
            F(pick(['Commencement Date', 'Risk Commencement Date', 'Policy Start Date', 'Date of Commencement']), fmt_date(st, ds), 'start_on', (st, fmt_date(st, ds)))
            if chance(0.75):
                F(pick(['Next Premium Due Date', 'Next Due Date', 'Next Installment On']), fmt_date(nd, ds), 'renews_on', (nd, fmt_date(nd, ds)))
            F('Policy Term', f'{pick([10, 15, 20, 25, 30, 35])} years')
            if mode:
                F('Premium Frequency', mode)
        else:
            en = plus_days(plus_months(st, 12 if cat != 'travel' else 0), -1) if cat != 'travel' else plus_days(st, R.randint(6, 40))
            if chance(0.5):
                v = pick(['{a} to {b}', 'From {a} to {b}', '{a} - {b}', 'From 00:00 hrs on {a} to midnight of {b}'])
                F(pick(['Period of Insurance', 'Policy Period', 'Cover Period', 'Valid']), v.format(a=fmt_date(st, ds), b=fmt_date(en, ds)))
                cand['start_on'] = (st, fmt_date(st, ds))
                cand['renews_on'] = (en, fmt_date(en, ds))
            else:
                F(pick(['Start Date', 'Policy Start Date', 'Inception Date', 'Valid From', 'Cover Starts']), fmt_date(st, ds), 'start_on', (st, fmt_date(st, ds)))
                F(pick(['End Date', 'Policy End Date', 'Expiry Date', 'Valid Until', 'Cover Ends']), fmt_date(en, ds), 'renews_on', (en, fmt_date(en, ds)))
        if prem:
            F(pick([f'Total {prem_word}', f'{prem_word} Paid', f'{prem_word} (incl. taxes)', f'Gross {prem_word}', f'{prem_word}']), prem_s, 'premium_minor', (prem, prem_s))
        add_si()
        if cat in ('motor', 'bike'):
            F(pick(['Vehicle', 'Make / Model']), pick(['Hyundai Creta', 'Maruti Baleno', 'Toyota Corolla', 'Nissan Patrol', 'Honda Activa', 'Royal Enfield Classic 350', 'Tesla Model 3', 'Kia Seltos']))
            F('Registration No.', fake_reg(country))
        if cat == 'travel':
            F('Destination', pick(['Schengen', 'Worldwide excl. USA/Canada', 'Asia', 'Worldwide']))
        if life and chance(0.5):
            F('Nominee', person())
        if chance(0.3):
            m.noise.append('Free look period: you may return the policy within 30 days of receipt if you do not agree with its terms.' if life else 'Your policy documents are attached as a PDF. The password is your date of birth in DDMMYYYY format.')

    elif kind == 'claim_update':
        status = R.choices(['submitted', 'info_requested', 'approved', 'paid', 'rejected'], [5, 4, 4, 6, 3])[0]
        camt, ccur = claim_amount(ins, cat)
        cms = money_style(ccur)
        cno = claim_number(country)
        patient = person() if chance(0.4) else holder
        m.title = {'submitted': pick(['Claim Registered', 'Claim Intimation Acknowledgement', 'We have received your claim']),
                   'info_requested': pick(['Documents Required for your Claim', 'Claim Query Raised', 'Action needed on your claim']),
                   'approved': pick(['Claim Approved', 'Cashless Authorisation Approved', 'Your claim is approved']),
                   'paid': pick(['Claim Settled', 'Claim Payment Processed', 'Your claim has been paid']),
                   'rejected': pick(['Claim Repudiation Letter', 'Update on your claim', 'Claim Decision'])}[status]
        m.subject = pick([f'{m.title} - Claim No. {cno}', f'{m.title} | {insurer_disp}',
                          f'Claim {cno}: {m.title.lower()}', f'{m.title} for {pol_word} {show_ref}'])
        amt_s = fmt_money(camt, cms)
        claimed = camt
        if status in ('approved', 'paid') and chance(0.5):
            claimed = camt + R.randint(5, 30) * camt // 100
        claimed_s = fmt_money(claimed, cms)
        F('Claim No.', cno)
        if chance(0.85):
            add_ref()
        F(pick(['Patient Name', 'Insured Member', 'Claimant']) if cat in ('health', 'group', 'ci', 'pa') else 'Insured', patient)
        if cat in ('health', 'group'):
            F(pick(['Hospital', 'Provider', 'Hospital Name']), pick(['Sunrise Multispeciality Hospital', 'City Care Clinic', 'Lakeview Medical Centre', 'Green Valley Hospital', 'Al Noor Fake Hospital']))
            noise_dates.append(plus_days(rec, -R.randint(3, 40)))
            F(pick(['Date of Admission', 'Date of Treatment', 'Admission Date']), fmt_date(noise_dates[-1], ds))
        elif cat in ('motor', 'bike'):
            F(pick(['Garage', 'Workshop']), pick(['Speed Motors Service Centre', 'Al Fake Auto Repairs', 'Highway Car Care']))
            F('Vehicle No.', fake_reg(country))
        if named or chance(0.4):
            add_product()
        if status == 'submitted':
            m.intro.append(pick([f'We have registered your claim under the policy. Your claim number is {cno}.',
                                 'Thank you for intimating your claim. Our team will review the documents and update you.',
                                 f'Your claim has been received by {insurer_disp} and is under process.']))
            if chance(0.75):
                F(pick(['Claimed Amount', 'Amount Claimed', 'Claim Amount']), amt_s, 'claim_amount_minor', (camt, amt_s))
            F('Status', pick(['Registered', 'Under Review', 'Received']))
        elif status == 'info_requested':
            m.intro.append(pick(['To process your claim further we need the following documents: final hospital bill with break-up, discharge summary and pharmacy bills.',
                                 'Your claim is on hold pending the documents listed below. Please upload them within 15 days.',
                                 'A query has been raised on your claim. Kindly submit the original invoices and the investigation reports.']))
            if chance(0.6):
                F(pick(['Claimed Amount', 'Amount Claimed']), amt_s, 'claim_amount_minor', (camt, amt_s))
            F('Status', pick(['Pending documents', 'Query raised', 'Documents awaited']))
        elif status == 'approved':
            m.intro.append(pick([f'We are pleased to inform you that your claim has been approved for {amt_s}.',
                                 f'Cashless authorisation has been approved for {amt_s}. The hospital has been informed.',
                                 'Your claim has been approved. Details are below.']))
            if claimed != camt:
                F(pick(['Amount Claimed', 'Claimed Amount', 'Estimate']), claimed_s)
            F(pick(['Approved Amount', 'Authorised Amount', 'Sanctioned Amount']), amt_s, 'claim_amount_minor', (camt, amt_s))
            F('Status', pick(['Approved', 'Authorised']))
        elif status == 'paid':
            m.intro.append(pick([f'Your claim has been settled and {amt_s} has been transferred to your registered bank account.',
                                 'We have settled your claim. The payment details are below.',
                                 f'Good news: {amt_s} has been paid against your claim.']))
            if claimed != camt:
                F(pick(['Amount Claimed', 'Claimed Amount', 'Billed Amount']), claimed_s)
                F(pick(['Deductions', 'Non payable items', 'Disallowed Amount']), fmt_money(claimed - camt, cms))
            F(pick(['Settled Amount', 'Amount Paid', 'Amount Transferred', 'Claim Paid', 'Net Amount Paid']), amt_s, 'claim_amount_minor', (camt, amt_s))
            F(pick(['UTR No.', 'Payment Reference', 'NEFT Ref']), pick([f'UTIB{digits(12)}', f'N{digits(15)}', f'FT{digits(10)}']))
            F(pick(['Bank Account', 'Credited to']), f'XXXXXX{digits(4)}')
        else:
            m.intro.append(pick(['After careful review, we regret that your claim cannot be admitted as the condition falls under the pre-existing disease waiting period.',
                                 'We regret to inform you that your claim has been repudiated as the treatment is excluded under the policy terms.',
                                 'Your claim has been declined. The reason is stated below. You may appeal within 30 days.']))
            if chance(0.6):
                F(pick(['Claimed Amount', 'Amount Claimed']), amt_s, 'claim_amount_minor', (camt, amt_s))
            F('Decision', pick(['Repudiated', 'Rejected', 'Not admissible']))
            F('Reason', pick(['Pre-existing condition within waiting period', 'Treatment excluded under the policy', 'Non disclosure of material facts']))
        E['claim_status'] = status
        if 'claim_amount_minor' in cand:
            E['currency'] = ccur
        m.outro.append(pick(['Track your claim anytime on our app or website.',
                             'For any clarification please reply quoting the claim number.',
                             'We wish you a speedy recovery.' if cat in ('health', 'group') else 'Thank you for your patience.']))

    elif kind == 'policy_ended':
        reason = R.choices(['surrendered', 'cancelled', 'lapsed'], [4 if life else 0.5, 5, 3])[0]
        eff = plus_days(rec, -R.randint(0, 10))
        m.title = {'surrendered': pick(['Policy Surrender Processed', 'Surrender Confirmation']),
                   'cancelled': pick(['Policy Cancellation Confirmation', 'Your policy has been cancelled', 'Cancellation of Policy']),
                   'lapsed': pick(['Policy Lapsed', 'Your policy has terminated', 'Policy Termination Notice'])}[reason]
        m.subject = pick([f'{m.title} - {pol_word} {show_ref}', f'{insurer_disp}: {m.title}', f'{m.title}'])
        base_amt = prem or (R.randint(5000, 60000) * 100 if cur == 'INR' else R.randint(500, 6000) * 100)
        refund = fmt_money(int(base_amt * R.uniform(0.3, 0.95)) if reason != 'surrendered' else int(base_amt * R.uniform(2.5, 9)), ms)
        if reason == 'surrendered':
            m.intro.append(pick([f'As requested, your policy has been surrendered effective {fmt_date(eff, ds)}. The surrender value of {refund} has been credited to your bank account.',
                                 f'We have processed your surrender request. Surrender value paid: {refund}. All benefits under the policy have ceased.']))
        elif reason == 'cancelled':
            m.intro.append(pick([f'As per your request, your policy stands cancelled with effect from {fmt_date(eff, ds)}. A refund of {refund} will be credited within 7 working days.',
                                 f'Your policy has been cancelled within the free look period and a refund of {refund} has been initiated.',
                                 f'Your policy has been cancelled with effect from {fmt_date(eff, ds)} following the sale of your vehicle.' if cat in ('motor', 'bike') else f'Your cancellation request has been processed. The policy is cancelled from {fmt_date(eff, ds)}.']))
        else:
            m.intro.append(pick([f'Despite our reminders, the {prem_word.lower()} was not paid and the revival period has expired. Your policy has lapsed and is terminated without any value. It can no longer be revived.',
                                 f'Your policy lapsed on {fmt_date(eff, ds)} as the {prem_word.lower()} remained unpaid beyond the grace period, and all cover has ended. This policy cannot be reinstated.']))
        add_ref()
        if named or chance(0.5):
            add_product()
        F(pick(['Effective Date', 'Date of Termination', 'Status Date']), fmt_date(eff, ds))
        F('Status', {'surrendered': 'Surrendered', 'cancelled': pick(['Cancelled', 'Cancelled (Free look)', 'Cancelled at customer request']), 'lapsed': pick(['Lapsed', 'Terminated (lapsed)'])}[reason])
        E['end_reason'] = reason

    # ------------------------------------------------- noise and sign off
    m.event = m.intro[0] if m.intro else m.title
    if chance(0.35) and kind not in ('claim_update', 'policy_ended'):
        m.noise.append(offer_noise(country, ms))
    lang = None
    if chance(0.25):
        lang, l = indic_line(country)
        m.intro.append(l)
        tags.append(lang)
    sender = via['name'] if via else insurer_disp
    m.sign = [pick(['Warm regards,', 'Regards,', 'Sincerely,', 'Thanks & Regards,', 'Best wishes,']),
              pick([f'Team {sender}', f'{sender} Customer Service', sender, f'Customer Care, {sender}'])]
    if via:
        line = {'broker': pick([f'Insurer: {insurer_disp}', f'Your policy is underwritten by {insurer_disp}.', f'Insurance company: {insurer_disp}']),
                'banca': pick([f'This policy is underwritten by {insurer_disp}. {via["name"]} acts as corporate agent / distributor only.',
                               f'Underwritten by {insurer_disp}.']),
                'tpa': pick([f'We are writing on behalf of {insurer_disp}, your insurer.',
                             f'Insurance Company: {insurer_disp}', f'Payer: {insurer_disp}'])}[via['type']]
        if chance(0.5):
            m.intro.insert(0, line)
        else:
            m.fields.append(('Insurer', insurer_disp))
            fields.append(('Insurance Company', insurer_disp))
    m.footer = disclaimers(country, R.randint(1, 3))
    R.shuffle(fields) if chance(0.15) else None
    m.fields = fields

    # ------------------------------------------------- channel + layout
    channel = channel_hint or R.choices(
        ['email_plain', 'email_html', 'sms', 'whatsapp', 'app_digest', 'pdf_text'],
        [32, 26, 15, 11, 6, 10])[0]
    local = pick(['noreply', 'customercare', 'care', 'alerts', 'service', 'donotreply',
                  {'renewal_due': 'renewals', 'claim_update': 'claims', 'premium_paid': 'receipts'}.get(kind, 'policyservice')])
    sdomain = via['domain'] if via else ins['domain']
    disp = sender if chance(0.7) else pick([f'{sender} Customer Care', f'{sender} Insurance',
                                             {'renewal_due': f'{sender} Renewals', 'claim_update': f'{sender} Claims'}.get(kind, f'{sender} Service')])
    frm = f'{disp} <{local}@{sdomain}>' if chance(0.85) else f'{local}@{sdomain}'
    subject = m.subject
    if channel == 'email_plain':
        lay = pick(['kv', 'kv', 'kv', 'cols', 'pipe', 'prose', 'stacked'])
        style = {'layout': lay, 'sep': pick([': ', ' : ', ' - ', '\t', ' = ', ':  ']),
                 'width': pick([0, 0, 24, 28]), 'leaders': chance(0.12) and lay == 'kv',
                 'title_line': chance(0.5)}
        body = render_plain(m, style)
        tags.append(lay)
    elif channel == 'email_html':
        lay = pick(['rows', 'rows', 'hcols', 'cards', 'bold', 'dl', 'ul'])
        if lay == 'hcols' and len(m.fields) > 6:
            lay = 'rows'
        body = render_html(m, {'layout': lay, 'button': pick([None, 'Renew Now', 'View Policy', 'Track Claim', 'Download Receipt'])})
        tags.append('html_' + lay)
    elif channel == 'pdf_text':
        body = render_pdf(m)
        subject = pick([f'{m.title} - {show_ref}', f'Your document from {sender}', f'{m.title} (PDF)', f'{m.title}'])
        tags.append('pdf')
    elif channel in ('sms', 'whatsapp'):
        body = sms_text(m, fields, channel, sender, insurer_disp, first, ins, via)
        subject = ''
        if channel == 'sms':
            hdr = pick(['AD', 'VM', 'JD', 'BP', 'VK', 'TM', 'JM']) + '-' + (via['sms'] if via else ins['sms']) if country == 'IN' else (via['sms'] if via else ins['sms'])
            if country == 'IN' and chance(0.4):
                hdr += '-S'
            frm = hdr
        else:
            frm = f'{sender} <whatsapp:+{"91" if country == "IN" else "971"}{digits(9 if country == "AE" else 10)}>'
        tags.append(channel)
    else:  # app_digest
        body = digest_text(m, fields, sender, rec)
        frm = pick([f'{sender} App <notifications@{sdomain}>', f'Notifications <digest@{sdomain}>'])
        subject = pick([f'Your {sender} updates', f'{R.randint(2, 5)} new notifications', 'Your weekly summary', 'Activity on your account'])
        tags.append('digest')

    rec_dt = rec
    if channel in ('email_plain', 'email_html') and chance(0.22):
        mode2 = pick(['fwd', 'fwd', 'reply'])
        user = person()
        if mode2 == 'fwd':
            body = wrap_forward(body, frm, mail_date_str(rec), subject, user_mail(user), channel == 'email_html')
            subject = pick(['Fwd: ', 'FW: ', 'Fw: ']) + subject
            frm = f'{user} <{user_mail(user)}>'
            rec_dt = plus_days(rec, R.randint(0, 3))
            tags.append('fwd')
        elif channel == 'email_plain':
            q = pick(['Hi, could you please share the status of my claim?', 'Hello, please send me the renewal details for my policy.',
                      'Can you confirm whether my payment went through?', 'Please send the policy copy again, the earlier mail had no attachment.',
                      'I want to know what happened to my policy.'])
            body = wrap_reply_top(body, pick(['Dear Sir/Madam,', 'Hello,', 'Greetings from ' + sender + ',']), f'{user} <{user_mail(user)}>',
                                  mail_date_str(plus_days(rec, -R.randint(1, 5))), q)
            subject = 'Re: ' + subject
            tags.append('reply')
    # make sure the insurer is named somewhere
    text_all = (frm + '\n' + subject + '\n' + html.unescape(body)).lower()
    if not any(_word_in(a, text_all) for a in ins['aliases']):
        body = body.rstrip('\n') + f'\n{insurer_disp}\n'
    # ------------------------------------------------- labels from what is printed
    flat = subject + '\n' + html.unescape(body)
    evid = []
    for key, (val, ev) in cand.items():
        if ev in flat:
            if isinstance(val, dt.date):
                E[key] = val.isoformat()
            else:
                E[key] = val
            evid.append({'field': key, 'printed': ev})
    if 'premium_minor' in E:
        E['currency'] = cur
    if 'claim_amount_minor' not in E and kind == 'claim_update':
        E.pop('currency', None)
    if named and kind_word in flat:
        E['policy_kind'] = pk
        if pk_alt:
            E['policy_kind_alt'] = pk_alt
        evid.append({'field': 'policy_kind', 'printed': kind_word})
    case = {'id': f'ins16_{idx:03d}', 'source': channel, 'channel': channel,
            'tags': tags, 'from': frm, 'subject': subject, 'body': body,
            'received_at': received_iso(rec_dt), 'expect': E}
    return case, evid


def _word_in(w, text):
    import re
    return re.search(r'(?<![a-z0-9])' + re.escape(w) + r'(?![a-z0-9])', text) is not None


def sms_text(m, fields, channel, sender, insurer, first, ins, via):
    """Short message from the same facts; keeps every printed value as is."""
    fl = dict(fields)
    parts = []
    lead = m.title
    if channel == 'whatsapp':
        lines = [f'*{lead}* ' + pick(['✅', '📄', '🔔', '⚠️', '🛡️', ''])]
        lines.append(f'Hi {first} 👋' if chance(0.6) else f'Dear {first},')
        lines += [s for s in m.intro]
        lines.append('')
        for l, v in fields:
            if l in ('Insured', 'Policy Holder', 'Name of Insured', 'Member Name', 'Proposer Name', 'Insured Name', 'Name', 'Nominee'):
                continue
            lines.append(pick([f'*{l}:* {v}', f'{l}: *{v}*', f'▪️ {l} - {v}']))
        lines.append('')
        lines.append(pick(['Reply *MENU* for more options.', 'Tap below to view details.', 'Type HI to talk to us.']))
        lines.append(f'_{sender}_')
        if via:
            lines.append(f'Insurer: {insurer}')
        return '\n'.join(lines) + '\n'
    # sms: compress fields into one line
    keep = [(l, v) for l, v in fields if l not in ('Insured', 'Policy Holder', 'Name of Insured', 'Member Name', 'Proposer Name', 'Insured Name', 'Name', 'Nominee', 'Hospital', 'Provider', 'Hospital Name', 'Garage', 'Workshop', 'Destination', 'Vehicle', 'Make / Model', 'Policy Term')]
    intro = m.event
    if len(intro) > 170:
        intro = lead + '.'
    s = f'Dear {first}, ' + intro[0].lower() + intro[1:] + ' ' + ', '.join(f'{l} {v}' for l, v in keep) + '.'
    if via:
        s += f' Insurer: {insurer}.'
    s += ' ' + pick([f'-{sender}', f'- Team {sender}', f'Regards, {sender}', f'T&C. {sender}'])
    if chance(0.4):
        s += f' Call 1800{digits(7)}' if ins['country'] == 'IN' else f' Call 800{digits(4)}'
    return s


def digest_text(m, fields, sender, rec):
    items = [f'• {m.title}: ' + '; '.join(f'{l} {v}' for l, v in fields)]
    others = [f'• Wellness tip: walk {R.randint(6, 10)},000 steps a day to earn reward points.',
              '• Your health score was updated.',
              f'• New: e-consultations at no extra cost for {sender} customers.',
              '• Rate your recent experience with us.',
              '• Your profile is 80% complete. Add your nominee details.']
    items += R.sample(others, R.randint(1, 3))
    R.shuffle(items)
    hdr = pick([f'Here is what happened on your {sender} app', 'Your notifications', f'Summary for {fmt_date(rec, "d Mon Y")}'])
    return hdr + '\n\n' + '\n'.join(items) + '\n\nOpen the app to see more.\n'


# ================================================================== deposits
def B(name, aliases, country, domain, sms, kind='bank', islamic=False, curs=None):
    return dict(name=name, aliases=aliases, country=country, domain=domain,
                sms=sms, kind=kind, islamic=islamic,
                curs=curs or (['INR'] if country == 'IN' else ['AED']))


BANKS = [
    B('State Bank of India', ['state bank of india', 'sbi'], 'IN', 'sbi.co.in', 'SBIINB'),
    B('HDFC Bank', ['hdfc bank', 'hdfc'], 'IN', 'hdfcbank.net', 'HDFCBK'),
    B('ICICI Bank', ['icici bank', 'icici'], 'IN', 'icicibank.com', 'ICICIB'),
    B('Axis Bank', ['axis bank', 'axis'], 'IN', 'axisbank.com', 'AXISBK'),
    B('Kotak Mahindra Bank', ['kotak mahindra bank', 'kotak', 'kotak bank'], 'IN', 'kotak.com', 'KOTAKB'),
    B('Bank of Baroda', ['bank of baroda', 'bob'], 'IN', 'bankofbaroda.co.in', 'BOBTXN'),
    B('Punjab National Bank', ['punjab national bank', 'pnb'], 'IN', 'pnb.co.in', 'PNBSMS'),
    B('Canara Bank', ['canara bank', 'canara'], 'IN', 'canarabank.com', 'CANBNK'),
    B('Union Bank of India', ['union bank of india', 'union bank'], 'IN', 'unionbankofindia.co.in', 'UNIONB'),
    B('IndusInd Bank', ['indusind bank', 'indusind'], 'IN', 'indusind.com', 'INDUSB'),
    B('IDFC FIRST Bank', ['idfc first bank', 'idfc first', 'idfc'], 'IN', 'idfcfirstbank.com', 'IDFCFB'),
    B('Yes Bank', ['yes bank'], 'IN', 'yesbank.in', 'YESBNK'),
    B('Federal Bank', ['federal bank'], 'IN', 'federalbank.co.in', 'FEDBNK'),
    B('South Indian Bank', ['south indian bank', 'sib'], 'IN', 'sib.bank.in', 'SIBSMS'),
    B('Karnataka Bank', ['karnataka bank'], 'IN', 'ktkbank.com', 'KBLBNK'),
    B('RBL Bank', ['rbl bank', 'rbl'], 'IN', 'rblbank.com', 'RBLBNK'),
    B('Indian Bank', ['indian bank'], 'IN', 'indianbank.in', 'INDBNK'),
    B('Bank of India', ['bank of india'], 'IN', 'bankofindia.co.in', 'BOIIND'),
    B('Karur Vysya Bank', ['karur vysya bank', 'kvb'], 'IN', 'kvb.co.in', 'KVBANK'),
    B('City Union Bank', ['city union bank', 'cub'], 'IN', 'cityunionbank.com', 'CUBLTD'),
    B('DCB Bank', ['dcb bank', 'dcb'], 'IN', 'dcbbank.com', 'DCBBNK'),
    B('Saraswat Co-operative Bank', ['saraswat co-operative bank', 'saraswat bank', 'saraswat'], 'IN', 'saraswatbank.com', 'SARBNK', kind='coop'),
    B('Cosmos Co-operative Bank', ['cosmos co-operative bank', 'cosmos bank'], 'IN', 'cosmosbank.com', 'COSMOS', kind='coop'),
    B('AU Small Finance Bank', ['au small finance bank', 'au bank', 'au sfb'], 'IN', 'aubank.in', 'AUBANK', kind='sfb'),
    B('Equitas Small Finance Bank', ['equitas small finance bank', 'equitas'], 'IN', 'equitasbank.com', 'EQUTAS', kind='sfb'),
    B('Ujjivan Small Finance Bank', ['ujjivan small finance bank', 'ujjivan'], 'IN', 'ujjivansfb.in', 'UJJIVN', kind='sfb'),
    B('Suryoday Small Finance Bank', ['suryoday small finance bank', 'suryoday'], 'IN', 'suryodaybank.com', 'SURYOD', kind='sfb'),
    B('Unity Small Finance Bank', ['unity small finance bank', 'unity bank', 'unity sfb'], 'IN', 'theunitybank.com', 'UNITYB', kind='sfb'),
    B('Jana Small Finance Bank', ['jana small finance bank', 'jana bank'], 'IN', 'janabank.com', 'JANABK', kind='sfb'),
    B('Utkarsh Small Finance Bank', ['utkarsh small finance bank', 'utkarsh'], 'IN', 'utkarsh.bank', 'UTKSFB', kind='sfb'),
    B('Bajaj Finance', ['bajaj finance', 'bajaj finserv'], 'IN', 'bajajfinserv.in', 'BFLFIN', kind='nbfc'),
    B('Shriram Finance', ['shriram finance', 'shriram'], 'IN', 'shriramfinance.in', 'SHRIRM', kind='nbfc'),
    B('Mahindra Finance', ['mahindra finance', 'mahindra & mahindra financial services', 'mahindra'], 'IN', 'mahindrafinance.com', 'MMFSL', kind='nbfc'),
    B('Sundaram Finance', ['sundaram finance'], 'IN', 'sundaramfinance.in', 'SUNFIN', kind='nbfc'),
    B('PNB Housing Finance', ['pnb housing finance', 'pnb housing'], 'IN', 'pnbhousing.com', 'PNBHFL', kind='nbfc'),
    B('LIC Housing Finance', ['lic housing finance', 'lic hfl'], 'IN', 'lichousing.com', 'LICHFL', kind='nbfc'),
    B('India Post', ['india post', 'post office', 'department of posts', 'india post payments bank', 'ippb'], 'IN', 'indiapost.gov.in', 'INDPST', kind='post'),
    # ---- UAE
    B('Emirates NBD', ['emirates nbd', 'enbd'], 'AE', 'emiratesnbd.com', 'EmiratesNBD', curs=['AED', 'AED', 'USD']),
    B('ADCB', ['adcb', 'abu dhabi commercial bank'], 'AE', 'adcb.com', 'ADCB', curs=['AED', 'USD']),
    B('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'AE', 'bankfab.com', 'FAB', curs=['AED', 'USD']),
    B('Mashreq', ['mashreq', 'mashreq neo', 'mashreq bank'], 'AE', 'mashreq.com', 'Mashreq', curs=['AED', 'USD', 'GBP']),
    B('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'AE', 'dib.ae', 'DIB', islamic=True),
    B('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'AE', 'adib.ae', 'ADIB', islamic=True),
    B('Emirates Islamic', ['emirates islamic', 'emirates islamic bank'], 'AE', 'emiratesislamic.ae', 'EI', islamic=True),
    B('RAKBANK', ['rakbank', 'national bank of ras al khaimah', 'rak bank'], 'AE', 'rakbank.ae', 'RAKBANK'),
    B('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'AE', 'cbd.ae', 'CBD'),
    B('Sharjah Islamic Bank', ['sharjah islamic bank', 'sib'], 'AE', 'sib.ae', 'SIB', islamic=True),
    B('Ajman Bank', ['ajman bank'], 'AE', 'ajmanbank.ae', 'AjmanBank', islamic=True),
    B('National Bank of Fujairah', ['national bank of fujairah', 'nbf'], 'AE', 'nbf.ae', 'NBF'),
    B('Liv', ['liv', 'liv.', 'emirates nbd'], 'AE', 'liv.me', 'Liv'),
    B('Wio Bank', ['wio', 'wio bank'], 'AE', 'wio.io', 'Wio'),
    B('HSBC UAE', ['hsbc'], 'AE', 'hsbc.ae', 'HSBC', curs=['AED', 'USD', 'GBP']),
    B('Standard Chartered', ['standard chartered'], 'AE', 'sc.com', 'StanChart', curs=['AED', 'USD']),
    B('Bank of Baroda UAE', ['bank of baroda'], 'AE', 'bankofbaroda.ae', 'BOBUAE'),
    B('Al Hilal Bank', ['al hilal bank', 'al hilal'], 'AE', 'alhilalbank.ae', 'AlHilal', islamic=True),
    B('Zand', ['zand', 'zand bank'], 'AE', 'zand.ae', 'Zand'),
]
NRI_BANKS = ['HDFC Bank', 'ICICI Bank', 'State Bank of India', 'Federal Bank', 'South Indian Bank', 'Axis Bank', 'Kotak Mahindra Bank', 'IDFC FIRST Bank']
BANK_BY = {b['name']: b for b in BANKS}
FINTECH = [('Stable Money', 'stablemoney.in'), ('Upswing', 'upswing.cash'), ('Fixed Deposit by Jupiter', 'jupiter.money'), ('Groww FD', 'groww.in'), ('MobiKwik Xtra FD', 'mobikwik.com')]


def deposit_number(bank):
    l4 = last4_digits()
    c = bank['country']
    if bank['kind'] == 'post':
        ref = f'{digits(6)}{l4}'
    elif c == 'IN':
        ref = pick([f'{digits(10)}{l4}', f'{digits(8)}{l4}', f'FD{digits(8)}{l4}', f'{digits(3)}{digits(2)}{digits(5)}{l4}', f'TD/{digits(4)}/{l4}'])
    else:
        ref = pick([f'{digits(9)}{l4}', f'TD{digits(6)}{l4}', f'{digits(3)}-{digits(6)}-{l4}', f'DEP{digits(7)}{l4}', f'WK-{digits(6)}{l4}'])
    return ref, l4


def fd_amounts(bank, cur):
    if cur == 'INR':
        p = pick([R.randint(10, 500) * 1000, R.randint(1, 30) * 50000, R.randint(10000, 900000)])
        rate = pick([600, 625, 650, 670, 680, 700, 705, 710, 725, 740, 750, 775, 780, 800, 825, 850, 875, 900, 910, 925])
        if bank['kind'] in ('sfb', 'nbfc'):
            rate = pick([775, 800, 825, 850, 860, 875, 890, 900, 905, 910, 925, 950])
        if bank['kind'] == 'post':
            rate = pick([690, 700, 710, 750])
    else:
        p = pick([R.randint(10, 500) * 1000, R.randint(5, 100) * 5000, R.randint(10000, 400000)])
        rate = pick([250, 300, 325, 350, 375, 390, 400, 410, 425, 450, 475, 500])
        if cur == 'GBP':
            rate = pick([320, 350, 380, 410])
    return p * 100, rate


def tenure_choice(cur):
    t = pick([('m', 12), ('m', 6), ('m', 3), ('m', 24), ('m', 36), ('m', 60), ('d', 400), ('d', 444), ('m', 15), ('d', 91), ('d', 181), ('m', 18), ('d', 555), ('m', 13), ('d', 1000)])
    return t


def tenure_text(t):
    u, n = t
    if u == 'd':
        return pick([f'{n} days', f'{n} Days', f'{n}D'])
    y, mo = divmod(n, 12)
    if mo == 0:
        return pick([f'{y} Year' + ('s' if y > 1 else ''), f'{n} Months', f'{y}Y'])
    if y == 0:
        return pick([f'{mo} Months', f'{mo} months', f'{mo}M'])
    return pick([f'{y} Year {mo} Months', f'{n} Months', f'{y}Y {mo}M'])


def mat_date(start, t):
    u, n = t
    return plus_days(start, n) if u == 'd' else plus_months(start, n)


def mat_amount(p, rate, start, end, islamic=False):
    yrs = (end - start).days / 365.0
    if yrs < 1 or islamic:
        return int(round(p * (1 + rate / 10000 * yrs)))
    return int(round(p * (1 + rate / 40000) ** (4 * yrs)))


def fd_case(idx, kind, channel_hint=None):
    nri = False
    fintech = None
    roll = R.random()
    if roll < 0.55:
        bank = pick([b for b in BANKS if b['country'] == 'IN'])
    else:
        bank = pick([b for b in BANKS if b['country'] == 'AE'])
    cur = pick(bank['curs'])
    tags = [bank['country'].lower(), bank['kind'] + ('_islamic' if bank['islamic'] else '')]
    if bank['country'] == 'IN' and bank['name'] in NRI_BANKS and chance(0.25):
        nri = pick(['NRE', 'NRE', 'FCNR'])
        if nri == 'FCNR':
            cur = pick(['USD', 'GBP', 'AED'])
        tags.append(nri.lower())
    if bank['country'] == 'IN' and bank['kind'] in ('sfb',) and chance(0.4):
        fintech = pick(FINTECH)
        tags.append('fintech')
    ref, l4 = deposit_number(bank)
    show_ref = masked(ref, l4) if chance(0.4) else ref
    p, rate = fd_amounts(bank, cur)
    if nri == 'FCNR':
        rate = pick([350, 400, 425, 450, 500, 525])
    t = tenure_choice(cur)
    if nri and t[0] == 'm' and t[1] < 12:
        t = ('m', 12)
    ms = money_style(cur)
    ds = pick(DATE_STYLES)
    rec = rand_date(D(2026, 11, 2), D(2026, 12, 27))
    holder = person()
    first = holder.split()[0]
    isl = bank['islamic']
    dep_word = pick(['Wakala Deposit', 'Mudaraba Term Deposit', 'Murabaha Deposit', 'Islamic Term Deposit']) if isl else (
        pick(['Time Deposit', 'Post Office Time Deposit', 'TD Account']) if bank['kind'] == 'post' else
        pick(['Fixed Deposit', 'Fixed Deposit', 'Term Deposit', 'FD']) if bank['country'] == 'IN' else
        pick(['Fixed Deposit', 'Term Deposit', 'Time Deposit', 'Fixed Saver', 'Term Deposit']))
    if nri:
        dep_word = f'{nri} {pick(["Fixed Deposit", "Term Deposit", "FD"])}'
    if bank['kind'] == 'nbfc':
        dep_word = pick(['Fixed Deposit', 'Corporate Fixed Deposit', 'FD'])
    rate_word = pick(['Expected Profit Rate', 'Profit Rate', 'Indicative Profit Rate']) if isl else pick(['Rate of Interest', 'Interest Rate', 'ROI', 'Rate (p.a.)', 'Interest rate p.a.'])
    rate_s = pick([f'{rate / 100:.2f}%', f'{rate / 100:.2f}% p.a.', f'{rate / 100:g}% per annum', f'{rate / 100:.2f} %', f'{rate / 100:.3f}%'])
    E = {'kind': kind, 'bank': bank['name'], 'bank_aliases': bank['aliases'], 'country': bank['country'], 'currency': cur}
    cand = {}
    fields = []

    def F(label, value, key=None, ev=None):
        fields.append((label, value))
        if key:
            cand[key] = ev if ev is not None else value

    m = Mail()
    m.greeting = pick([f'Dear {holder},', f'Dear {first},', 'Dear Customer,', 'Dear Valued Customer,', f'Dear Mr/Ms {holder.split()[1]},', f'Hello {first},'])
    principal_s = fmt_money(p, ms)
    fund_acct = f'XXXX{digits(4)}' if chance(0.5) else f'{digits(3)}XXXXX{digits(4)}'
    disp_bank = bank['name']
    if kind in ('opened', 'renewed', 'notice'):
        if kind == 'renewed':
            start = plus_days(rec, -R.randint(0, 3))
            p = p + R.randint(2, 9) * p // 100
            principal_s = fmt_money(p, ms)
        elif kind == 'notice':
            start = plus_months(rec, -t[1]) if t[0] == 'm' else plus_days(rec, -t[1])
            start = plus_days(start, R.randint(3, 20))
        else:
            start = plus_days(rec, -R.randint(0, 2))
        mat = mat_date(start, t)
        mamt = mat_amount(p, rate, start, mat, isl)
        mamt_s = fmt_money(mamt, ms)
        if kind == 'opened':
            oneline = bank['name'] == 'State Bank of India' and chance(0.6)
            if oneline:
                E['kind_alt'] = 'renewed'
            m.title = pick([f'{dep_word} Opened Successfully', f'Your {dep_word} is booked', f'{dep_word} Advice', f'Confirmation of {dep_word}', f'Deposit Confirmation'])
            m.intro.append(pick([f'Thank you for banking with us. Your {dep_word} has been opened successfully. Here are the details.',
                                 f'We are pleased to confirm the booking of your {dep_word}.',
                                 f'Congratulations! Your {dep_word} is now active.',
                                 f'Your {dep_word} has been opened/renewed as per the details below.' if oneline else f'Your new {dep_word} has been created.']))
        elif kind == 'renewed':
            m.title = pick([f'{dep_word} Renewed', 'Deposit Renewal Advice', f'Your {dep_word} has been rolled over', 'Auto Renewal Confirmation'])
            m.intro.append(pick([f'Your {dep_word} matured and has been renewed automatically for a further period as per your standing instructions. Details of the renewed deposit:',
                                 f'Your {dep_word} has been rolled over. The new deposit details are below.',
                                 'As per your instructions, your deposit has been renewed on maturity together with the interest earned.']))
            if chance(0.4):
                old = principal_s
                m.intro.append(f'Previous maturity value {old} has been reinvested.')
        else:
            E['kind'] = 'renewed'
            m.title = pick(['Advance Maturity Intimation', 'Your deposit is maturing soon', 'Deposit Renewal Notice', 'Maturity Reminder'])
            m.intro.append(pick([f'Your {dep_word} is maturing soon and will be renewed automatically for the same tenure at the prevailing rate unless you instruct us otherwise.',
                                 f'This is an advance intimation that your {dep_word} will mature shortly. As per your instructions it will roll over on maturity.',
                                 f'Your {dep_word} is due for maturity and is set to auto renew.']))
            tags.append('notice')
        F(pick(['Deposit No.', 'FD Number', 'FD A/c No.', 'Deposit Account Number', 'TD Account No', 'Receipt No.', 'Deal Reference', 'Contract No.']), show_ref, 'last4', (l4, show_ref))
        F(pick(['Principal Amount', 'Deposit Amount', 'Amount', 'Principal', 'Investment Amount', 'Amount Deposited']), principal_s, 'principal_minor', (p, principal_s))
        F(rate_word, rate_s, 'rate_bps', (rate, rate_s))
        if chance(0.8):
            F(pick(['Value Date', 'Start Date', 'Deposit Date', 'Date of Deposit', 'Effective Date', 'Booking Date', 'Opened On', 'Renewal Date' if kind == 'renewed' else 'Value Date']), fmt_date(start, ds), 'start_on', (start, fmt_date(start, ds)))
        if chance(0.7):
            F(pick(['Tenure', 'Period', 'Term']), tenure_text(t))
        if chance(0.85):
            F(pick(['Maturity Date', 'Due Date', 'Matures On', 'Maturity On']), fmt_date(mat, ds), 'matures_on', (mat, fmt_date(mat, ds)))
        if chance(0.6):
            F(pick(['Maturity Amount', 'Maturity Value', 'Amount on Maturity', 'Expected Maturity Amount']) if not isl else pick(['Expected Maturity Amount', 'Expected Payout at Maturity']), mamt_s, 'maturity_amount_minor', (mamt, mamt_s))
        if chance(0.5):
            F(pick(['Interest Payout', 'Interest Payment', 'Profit Distribution' if isl else 'Interest Frequency']), pick(['On maturity', 'Quarterly', 'Monthly', 'Cumulative (reinvestment)', 'At maturity']))
        if chance(0.5):
            F(pick(['Funded from', 'Debited from A/c', 'Source Account']), fund_acct)
        if chance(0.5):
            F(pick(['Maturity Instruction', 'On Maturity']), pick(['Auto renew principal and interest', 'Credit to savings account', 'Auto renew principal, pay interest', 'Close and credit']))
        if chance(0.3):
            F('Nominee', pick(['Registered', 'Yes', person()]))
    else:  # matured / closed
        start = plus_months(rec, -t[1]) if t[0] == 'm' else plus_days(rec, -t[1])
        if kind == 'closed':
            span = (mat_date(start, t) - start).days
            start = plus_days(rec, -R.randint(min(30, span // 3), max(31, span * 2 // 3)))
        mat = mat_date(start, t)
        if kind == 'closed':
            closed_on = plus_days(rec, -R.randint(0, 2))
            el = max(30, (closed_on - start).days)
            pay = int(round(p * (1 + max(rate - 100, 100) / 10000 * el / 365)))
        else:
            closed_on = mat
            pay = mat_amount(p, rate, start, mat, isl)
        tds = 0
        if bank['country'] == 'IN' and not nri and chance(0.3):
            tds = int((pay - p) * 0.10)
        net = pay - tds
        pay_s = fmt_money(pay, ms)
        net_s = fmt_money(net, ms)
        if kind == 'matured':
            m.title = pick(['Deposit Matured', 'Maturity Proceeds Credited', f'Your {dep_word} has matured', 'Maturity Advice'])
            m.intro.append(pick([f'Your {dep_word} has matured and the proceeds have been credited to your account {fund_acct}.',
                                 'We wish to inform you that your deposit has matured and been closed. The maturity proceeds are credited as below.',
                                 f'Your {dep_word} reached maturity and was paid out as per your instructions.']))
        else:
            m.title = pick(['Premature Closure of Deposit', 'Deposit Closed', f'Your {dep_word} has been closed', 'Closure Advice'])
            m.intro.append(pick([f'As requested, your {dep_word} has been closed before maturity. Interest has been paid at the applicable rate after penalty.',
                                 f'Your {dep_word} was closed prematurely on {fmt_date(closed_on, ds)}. The proceeds have been credited to your account.',
                                 'Your request for premature withdrawal has been processed.']))
            tags.append('premature')
        F(pick(['Deposit No.', 'FD Number', 'FD A/c No.', 'Deposit Account', 'TD No.', 'Contract Reference']), show_ref, 'last4', (l4, show_ref))
        if chance(0.8):
            F(pick(['Principal Amount', 'Original Principal', 'Deposit Amount', 'Principal']), principal_s, 'principal_minor', (p, principal_s))
        if chance(0.6):
            F(rate_word, rate_s, 'rate_bps', (rate, rate_s))
        if chance(0.6):
            F(pick(['Deposit Date', 'Value Date', 'Start Date', 'Opened On']), fmt_date(start, ds), 'start_on', (start, fmt_date(start, ds)))
        if kind == 'matured' or chance(0.5):
            F(pick(['Maturity Date', 'Matured On', 'Due Date']) if kind == 'matured' else 'Original Maturity Date', fmt_date(mat, ds), 'matures_on', (mat, fmt_date(mat, ds)))
        if kind == 'closed':
            F(pick(['Closure Date', 'Date of Closure', 'Closed On']), fmt_date(closed_on, ds))
        if chance(0.5):
            F(pick(['Interest Earned', 'Interest Paid', 'Profit Paid' if isl else 'Total Interest']), fmt_money(pay - p, ms))
        if tds:
            F('TDS Deducted', fmt_money(tds, ms))
            F(pick(['Net Amount Credited', 'Net Proceeds', 'Amount Credited']), net_s, 'maturity_amount_minor', (net, net_s))
        else:
            F(pick(['Amount Credited', 'Maturity Proceeds', 'Net Amount Paid', 'Proceeds Credited', 'Total Amount Paid']) if kind == 'matured' else pick(['Closure Proceeds', 'Amount Paid', 'Net Proceeds', 'Amount Credited']), pay_s, 'maturity_amount_minor', (pay, pay_s))
        F(pick(['Credited to A/c', 'Credit Account', 'Paid to Account']), fund_acct)
    m.event = m.intro[0]
    if chance(0.3):
        m.noise.append(pick([f'Book a new deposit at up to {(rate + 25) / 100:.2f}% p.a. through net banking.',
                             'Never share your OTP, PIN or password with anyone.',
                             'Deposits are insured up to Rs. 5 lakh per depositor by DICGC.' if bank['country'] == 'IN' else 'Profit rates are indicative and subject to actual returns.' if isl else 'Rates are subject to change without notice.',
                             'Form 15G/15H can be submitted online to avoid TDS where eligible.' if bank['country'] == 'IN' else 'Download our app for instant deposits.']))
    if chance(0.2):
        lang, l = dep_indic_line(bank['country'])
        m.intro.append(l)
        tags.append(lang)
    sender = fintech[0] if fintech else disp_bank
    if fintech:
        m.intro.insert(0, pick([f'Your deposit with {disp_bank} booked through {fintech[0]}.', f'Partner bank: {disp_bank}.']))
    m.sign = [pick(['Regards,', 'Warm regards,', 'Yours sincerely,', 'Thank you,']), pick([sender, f'Team {sender}', f'{sender} Customer Care', f'Branch Manager, {disp_bank}' if bank['country'] == 'IN' and not fintech else sender])]
    m.footer = [pick(['This is a system generated advice and does not require a signature.', 'Please do not reply to this email.', 'If you did not make this request, call us immediately.', 'Interest rates are subject to change.'])]
    m.fields = fields
    channel = channel_hint or R.choices(['email_plain', 'email_html', 'sms', 'whatsapp', 'pdf_text', 'app_digest'], [30, 28, 20, 9, 8, 5])[0]
    sdomain = fintech[1] if fintech else bank['domain']
    local = pick(['alerts', 'noreply', 'donotreply', 'deposits', 'customercare', 'estatement', 'notifications'])
    frm = f'{sender} <{local}@{sdomain}>' if chance(0.8) else f'{local}@{sdomain}'
    subject = pick([m.title, f'{m.title} - {show_ref}', f'{disp_bank}: {m.title}', f'{m.title} | A/c ending {l4}' if chance(0.3) else m.title])
    if channel == 'email_plain':
        lay = pick(['kv', 'kv', 'cols', 'pipe', 'prose', 'stacked'])
        body = render_plain(m, {'layout': lay, 'sep': pick([': ', ' : ', ' - ', '\t', ':-  ']), 'width': pick([0, 22, 26]), 'leaders': chance(0.1) and lay == 'kv', 'title_line': chance(0.5)})
        tags.append(lay)
    elif channel == 'email_html':
        lay = pick(['rows', 'rows', 'hcols', 'cards', 'bold', 'dl', 'ul'])
        if lay == 'hcols' and len(fields) > 7:
            lay = 'rows'
        body = render_html(m, {'layout': lay, 'button': pick([None, 'View deposit', 'Open app'])})
        tags.append('html_' + lay)
    elif channel == 'pdf_text':
        body = render_pdf(m)
        subject = pick([f'{m.title} - {show_ref}', f'Deposit advice from {disp_bank}', 'e-Advice'])
        tags.append('pdf')
    elif channel in ('sms', 'whatsapp'):
        body = fd_sms(m, fields, channel, sender, disp_bank, first, bank, fintech)
        subject = ''
        code = bank['sms']
        frm = (pick(['AD', 'VM', 'JD', 'BP', 'VK', 'AX']) + '-' + code + (pick(['', '-S', '-T'])) if bank['country'] == 'IN' else code) if channel == 'sms' else f'{sender} <whatsapp:+{"91" if bank["country"] == "IN" else "971"}{digits(9 if bank["country"] == "AE" else 10)}>'
        tags.append(channel)
    else:
        body = digest_fd(m, fields, sender, rec)
        frm = f'{sender} <notifications@{sdomain}>'
        subject = pick(['Your account updates', f'{R.randint(2, 6)} new alerts', 'Daily summary'])
        tags.append('digest')
    rec_dt = rec if kind not in ('matured',) else max(rec, mat)
    if channel in ('email_plain', 'email_html') and chance(0.18):
        user = person()
        body = wrap_forward(body, frm, mail_date_str(rec), subject, user_mail(user), channel == 'email_html')
        subject = pick(['Fwd: ', 'FW: ']) + subject
        frm = f'{user} <{user_mail(user)}>'
        tags.append('fwd')
    text_all = (frm + '\n' + subject + '\n' + html.unescape(body)).lower()
    if not any(_word_in(a, text_all) for a in bank['aliases']):
        body = body.rstrip('\n') + f'\n{disp_bank}\n'
    flat = subject + '\n' + html.unescape(body)
    evid = []
    for key, (val, ev) in cand.items():
        if ev in flat:
            E[key] = val.isoformat() if isinstance(val, dt.date) else val
            evid.append({'field': key, 'printed': ev})
    # Label audit (after the first run): a brand that banks in both
    # countries says nothing about the country unless the mail does (AED
    # amounts, a UAE address, number or domain).
    if bank['name'] in GLOBAL_BRANDS and not _country_marked(bank['country'], frm + '\n' + flat):
        del E['country']
    case = {'id': f'fd16_{idx:03d}', 'source': channel, 'channel': channel, 'tags': tags,
            'from': frm, 'subject': subject, 'body': body,
            'received_at': received_iso(rec_dt), 'expect': E}
    return case, evid


GLOBAL_BRANDS = {'Standard Chartered', 'HSBC UAE', 'Bank of Baroda UAE'}


def _country_marked(country, text):
    if country == 'AE':
        return any(k in text for k in ('AED', 'Dhs', 'Dh ', 'UAE', '.ae>', '+971', 'Dubai', 'Abu Dhabi', 'Sharjah'))
    return any(k in text for k in ('INR', '₹', 'Rs', 'India', '+91'))


def fd_sms(m, fields, channel, sender, bank_name, first, bank, fintech):
    keep = [(l, v) for l, v in fields if l not in ('Nominee', 'Maturity Instruction', 'On Maturity', 'Interest Payout', 'Interest Payment', 'Profit Distribution', 'Interest Frequency')]
    if channel == 'whatsapp':
        lines = [f'*{m.title}* ' + pick(['✅', '🏦', '💰', ''])]
        lines.append(f'Hi {first},')
        lines.append(m.event)
        lines.append('')
        lines += [pick([f'*{l}:* {v}', f'{l} - *{v}*', f'• {l}: {v}']) for l, v in keep]
        lines += ['', pick(['Reply STOP to unsubscribe.', 'Need help? Type *HELP*.', '']), f'- {sender}']
        return '\n'.join(lines) + '\n'
    style = R.randint(0, 2)
    if style == 0:
        s = f'{m.title}: {m.event} ' + ', '.join(f'{l} {v}' for l, v in keep) + f'. -{sender}'
    elif style == 1:
        s = f'Dear Customer, ' + m.event + ' ' + '; '.join(f'{l}: {v}' for l, v in keep) + f' - {sender}'
    else:
        s = f'{bank_name}: {m.event} ' + ' | '.join(f'{l} {v}' for l, v in keep) + pick([' Call 1800' + digits(7), ' T&C apply', '']) + ('' if bank['country'] == 'IN' else '')
    if fintech and bank_name not in s:
        s += f' Bank: {bank_name}.'
    return s


def digest_fd(m, fields, sender, rec):
    items = [f'• {m.title}: ' + '; '.join(f'{l} {v}' for l, v in fields)]
    items += R.sample(['• Your credit card bill is generated.', '• Salary credited to your account.', '• New offer: zero forex markup on your debit card.',
                       '• Your monthly statement is ready.', '• You earned 120 reward points this week.'], R.randint(1, 3))
    R.shuffle(items)
    return f'{sender} notifications for {fmt_date(rec, "d Mon Y")}\n\n' + '\n'.join(items) + '\n'


# ================================================================== CAS
ALNUM = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'


def isin_check(base):
    s = ''.join(str(int(c, 36)) for c in base)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return str((10 - total % 10) % 10)


def mk_isin(nsin):
    base = 'IN' + nsin
    assert len(base) == 11, base
    return base + isin_check(base)


def issuer4():
    return f'{R.randint(0, 999):03d}{pick("ABCDEFGHJKLMNPQRSTUVWXYZ")}'


USED_ISIN = set()


def uniq(fn):
    while True:
        v = fn()
        if v not in USED_ISIN:
            USED_ISIN.add(v)
            return v


EQUITY_NAMES = ['RELIANCE INDUSTRIES LTD', 'INFOSYS LIMITED', 'TATA CONSULTANCY SERVICES LTD', 'HDFC BANK LIMITED',
                'ITC LIMITED', 'LARSEN AND TOUBRO LTD', 'ASIAN PAINTS LTD', 'BHARTI AIRTEL LTD', 'MARUTI SUZUKI INDIA LTD',
                'TITAN COMPANY LIMITED', 'SUN PHARMACEUTICAL IND LTD', 'NTPC LIMITED', 'COAL INDIA LTD', 'WIPRO LTD',
                'HINDUSTAN UNILEVER LTD', 'TATA MOTORS LIMITED', 'ZOMATO LIMITED', 'IRCTC LTD', 'POWER GRID CORP OF INDIA LTD']
FUND_NAMES = ['NIPPON INDIA ETF GOLD BEES', 'SBI ETF NIFTY 50', 'BHARAT BOND ETF APRIL 2030', 'ICICI PRUDENTIAL NIFTY NEXT 50 ETF',
              'MIRAE ASSET NYSE FANG+ ETF', 'HDFC FLEXI CAP FUND - DIRECT PLAN - GROWTH', 'PARAG PARIKH FLEXI CAP FUND DIRECT GROWTH',
              'AXIS LIQUID FUND - DIRECT GROWTH', 'MOTILAL OSWAL NASDAQ 100 ETF', 'KOTAK SILVER ETF']
MCODE = {1: 'JA', 2: 'FB', 3: 'MR', 4: 'AP', 5: 'MY', 6: 'JN', 7: 'JL', 8: 'AG', 9: 'SP', 10: 'OT', 11: 'NV', 12: 'DC'}
STATES = [('MAHARASHTRA', 'MH', '22'), ('TAMIL NADU', 'TN', '31'), ('KARNATAKA', 'KA', '18'), ('GUJARAT', 'GJ', '12'),
          ('UTTAR PRADESH', 'UP', '33'), ('WEST BENGAL', 'WB', '35'), ('RAJASTHAN', 'RJ', '29'), ('KERALA', 'KL', '19')]
CORP_ISSUERS = ['SHRIRAM FINANCE LTD', 'BAJAJ FINANCE LIMITED', 'MUTHOOT FINANCE LTD', 'IIFL FINANCE LTD', 'TATA CAPITAL LTD',
                'L&T FINANCE LTD', 'CHOLAMANDALAM INV & FIN CO LTD', 'INDIABULLS HOUSING FINANCE', 'EDELWEISS FINANCIAL SERVICES']
PSU_ISSUERS = [('NATIONAL HIGHWAYS AUTHORITY OF INDIA', 'NHAI'), ('REC LIMITED', 'REC'), ('POWER FINANCE CORPORATION LTD', 'PFC'),
               ('INDIAN RAILWAY FINANCE CORP LTD', 'IRFC'), ('HUDCO', 'HUDCO'), ('NABARD', 'NABARD')]
AT1_ISSUERS = ['STATE BANK OF INDIA', 'BANK OF BARODA', 'CANARA BANK', 'UNION BANK OF INDIA']


def money_paise(minor, grp='in', dec=True):
    w, f = divmod(minor, 100)
    s = group_in(w) if grp == 'in' else group_west(w) if grp == 'west' else str(w)
    return f'{s}.{f:02d}' if dec or f else s


def debt_holding(stmt_date):
    """One debt holding: dict with label fields plus display bits."""
    typ = R.choices(['ncd', 'psu_tf', 'at1', 'pvt', 'gsec', 'sdl', 'tbill', 'frb', 'sgb'], [5, 3, 2, 2, 4, 3, 2, 1, 4])[0]
    h = {'typ': typ}
    if typ in ('ncd', 'psu_tf', 'at1', 'pvt'):
        h['security'] = 'corporateBond'
        h['isin'] = uniq(lambda: mk_isin('E' + issuer4() + pick(['07', '08']) + pick(ALNUM) + pick(ALNUM)))
        if typ == 'ncd':
            cpn = pick([875, 890, 910, 925, 940, 950, 975, 1000, 1025])
            mat = rand_date(D(2027, 3, 1), D(2033, 12, 31))
            iss = pick(CORP_ISSUERS)
            face = 100000
            h['name_styles'] = [f'{iss} SR-{pick(["I", "II", "III", "IV", "V", "VI"])} {cpn / 100:.2f} NCD {mat.day:02d}{MCODE[mat.month]}{mat.year % 100:02d}',
                                f'{iss.title()} {cpn / 100:.2f}% Secured NCD {mat.day:02d}-{MON[mat.month - 1]}-{mat.year}']
            h['units'] = R.randint(10, 400)
            h['price'] = R.randint(98000, 106500)
        elif typ == 'psu_tf':
            cpn = pick([735, 739, 769, 728, 819, 849, 750, 853])
            mat = rand_date(D(2027, 1, 1), D(2036, 12, 31))
            iss, short = pick(PSU_ISSUERS)
            face = 100000
            h['name_styles'] = [f'{short} {cpn / 100:.2f}% TAX FREE BONDS {mat.year}', f'{short} {cpn / 100:.2f} TF BD {mat.day:02d}{MCODE[mat.month]}{mat.year % 100:02d}']
            h['year_only_style'] = 0
            h['units'] = R.randint(20, 600)
            h['price'] = R.randint(101000, 118000)
        elif typ == 'at1':
            cpn = pick([755, 775, 810, 850, 870, 899])
            mat = None
            iss = pick(AT1_ISSUERS)
            face = pick([10000000, 100000000])
            h['name_styles'] = [f'{iss} {cpn / 100:.2f}% BASEL III AT1 PERPETUAL BONDS', f'{iss[:3]} {cpn / 100:.2f} BD PERP SR-{pick(["I", "II", "III"])}']
            h['units'] = R.randint(1, 5)
            h['price'] = face * R.randint(99, 104) // 100 + R.randint(0, 99)
            h['perpetual'] = True
        else:
            cpn = pick([780, 800, 840, 860, 875])
            mat = rand_date(D(2027, 6, 1), D(2031, 12, 31))
            iss = pick(CORP_ISSUERS)
            face = 10000000
            h['name_styles'] = [f'{iss} {cpn / 100:.2f}% NCD {mat.day:02d}{MCODE[mat.month]}{mat.year % 100:02d} (PP)', f'{iss.title()} {cpn / 100:.2f} Bonds {fmt_date(mat, "d-Mon-Y")}']
            h['units'] = R.randint(1, 4)
            h['price'] = face * R.randint(98, 103) // 100 + R.randint(0, 99)
        h['coupon'] = cpn
        h['face'] = face
        h['mat'] = mat
    elif typ in ('gsec', 'sdl', 'tbill', 'frb'):
        h['security'] = 'government'
        face = 10000
        if typ == 'gsec':
            cpn = pick([710, 718, 725, 726, 730, 734, 637, 654, 699, 733])
            mat = rand_date(D(2028, 1, 1), D(2054, 12, 31))
            yy = R.randint(15, 25)
            h['isin'] = uniq(lambda: mk_isin(f'0020{yy:02d}{R.randint(0, 999):03d}'))
            h['name_styles'] = [f'GOI {cpn / 100:.2f}% {mat.year}', f'{cpn / 100:.2f}% GS {mat.year}', f'GOVT OF INDIA {cpn / 100:.2f} GS {mat.day:02d} {MON[mat.month - 1].upper()} {mat.year}']
            h['year_only_style'] = 1
            h['units'] = R.randint(1, 60) * 100
            h['price'] = R.randint(9600, 10650)
        elif typ == 'sdl':
            cpn = pick([712, 727, 745, 762, 770, 718, 735])
            mat = rand_date(D(2029, 1, 1), D(2040, 12, 31))
            st, ab, code = pick(STATES)
            yy = R.randint(18, 25)
            h['isin'] = uniq(lambda: mk_isin(f'{code}20{yy:02d}{R.randint(0, 999):03d}'))
            h['name_styles'] = [f'{cpn / 100:.2f}% {st} SDL {mat.year}', f'{ab} SDL {cpn / 100:.2f}% {fmt_date(mat, "d-Mon-Y")}', f'SDL {st.title()} {cpn / 100:.2f} {mat.day:02d}{MCODE[mat.month]}{mat.year % 100:02d}']
            h['year_only_style'] = 0
            h['units'] = R.randint(1, 50) * 100
            h['price'] = R.randint(9700, 10500)
        elif typ == 'tbill':
            cpn = 0
            days = pick([91, 182, 364])
            mat = plus_days(stmt_date, R.randint(20, days))
            yy = mat.year % 100
            h['isin'] = uniq(lambda: mk_isin(f'0020{yy:02d}X{R.randint(10, 99)}'))
            h['name_styles'] = [f'{days} DTB {mat.day:02d}{MON[mat.month - 1].upper()}{mat.year % 100:02d}' if False else f'{days} DTB {mat.day:02d} {MON[mat.month - 1].upper()} {mat.year}',
                                f'{days} DAY T-BILL {fmt_date(mat, "d/m/Y")}', f'GOI T-BILL {days}D {fmt_date(mat, "d-Mon-Y")}']
            h['units'] = R.randint(1, 100) * 100
            h['price'] = R.randint(9600, 9950)
        else:
            cpn = None
            mat = rand_date(D(2028, 1, 1), D(2034, 12, 31))
            yy = R.randint(18, 24)
            h['isin'] = uniq(lambda: mk_isin(f'0020{yy:02d}{R.randint(0, 999):03d}'))
            h['name_styles'] = [f'GOI FRB {mat.year}', f'GOVT OF INDIA FLOATING RATE BOND {mat.year}']
            h['year_only_style'] = 'all'
            h['units'] = R.randint(1, 40) * 100
            h['price'] = R.randint(9900, 10300)
        h['coupon'] = cpn
        h['face'] = face
        h['mat'] = mat
    else:
        h['security'] = 'goldBond'
        cpn = 250
        mat = rand_date(D(2026, 12, 31), D(2032, 12, 31))
        yy = R.randint(17, 24)
        h['isin'] = uniq(lambda: mk_isin(f'0020{yy:02d}{R.randint(0, 999):03d}'))
        sr = pick(['I', 'II', 'III', 'IV', 'V', 'VI', 'VIII', 'X'])
        h['name_styles'] = [f'SGB {cpn / 100:.2f}% {mat.year} SR-{sr}', f'SOVEREIGN GOLD BOND {cpn / 100:.2f}% {MON[mat.month - 1].upper()} {mat.year} SERIES {sr}',
                            f'SGB{MON[mat.month - 1].upper()}{mat.year % 100:02d} {sr}-{"GR" if chance(0.5) else "GB"} {fmt_date(mat, "d-Mon-Y")}']
        h['year_only_style'] = 0
        h['units'] = R.randint(1, 60)
        h['price'] = R.randint(1150000, 1390000)
        h['coupon'] = cpn
        h['face'] = None
        h['mat'] = mat
    h['value'] = h['units'] * h['price']
    return h


def other_holdings(n_eq, n_f):
    eq = []
    for nm in R.sample(EQUITY_NAMES, n_eq):
        isin = uniq(lambda: mk_isin('E' + issuer4() + '01' + pick(ALNUM) + pick('0123456789')))
        u = R.randint(1, 400)
        pr = R.randint(9000, 450000)
        eq.append({'isin': isin, 'name': nm, 'units': u, 'price': pr, 'value': u * pr})
    fu = []
    for nm in R.sample(FUND_NAMES, n_f):
        isin = uniq(lambda: mk_isin('F' + issuer4() + pick(['01', '1F', '0Q', '1K']) + pick(ALNUM) + pick('0123456789')))
        u = round(R.uniform(5, 3000), 3)
        pr = R.randint(1500, 900000)
        fu.append({'isin': isin, 'name': nm, 'units': u, 'price': pr, 'value': int(round(u * pr))})
    return eq, fu


def units_s(u):
    if isinstance(u, float):
        return f'{u:,.3f}'
    return f'{u:,}' if chance(0.5) else str(u)


def date_reprs(d):
    return [f'{d.day:02d}{MCODE[d.month]}{d.year % 100:02d}', fmt_date(d, 'd-Mon-Y'), fmt_date(d, 'd/m/Y'),
            f'{d.day:02d} {MON[d.month - 1].upper()} {d.year}', fmt_date(d, 'd-m-Y')]


def finish_holding(h, name, cols):
    """Label dict for one debt holding given its printed name and columns."""
    lab = {'isin': h['isin'], 'security': h['security'], 'units': h['units'], 'value_minor': h['value']}
    ev = []
    mat = h['mat']
    if h['typ'] == 'tbill':
        lab['coupon_bps'] = 0
    elif h['coupon'] is not None and (cols.get('coupon') or f'{h["coupon"] / 100:.2f}' in name):
        lab['coupon_bps'] = h['coupon']
        ev.append(f'{h["coupon"] / 100:.2f}')
    if cols.get('face') and h['face']:
        lab['face_value_minor'] = h['face']
    if mat is not None:
        if cols.get('mat') or any(r in name for r in date_reprs(mat)):
            lab['matures_on'] = mat.isoformat()
        elif str(mat.year) in name:
            lab['maturity_year'] = mat.year
    if h.get('perpetual'):
        lab['perpetual'] = True
    return lab, ev


def cas_header(st):
    dep = st['dep']
    d = st['date']
    ds = st['ds']
    start = D(d.year, d.month, 1)
    if dep == 'nsdl':
        top = pick(['NSDL Consolidated Account Statement', 'CONSOLIDATED ACCOUNT STATEMENT (CAS)', 'National Securities Depository Limited - Consolidated Account Statement'])
    else:
        top = pick(['CDSL Consolidated Account Statement', 'Central Depository Services (India) Limited', 'CDSL - CAS for the month'])
    lines = [top]
    if chance(0.5):
        lines.append(f'Statement for the period from {fmt_date(start, ds)} to {fmt_date(d, ds)}')
    else:
        lines.append(f'Holding statement as on {fmt_date(d, ds)}')
    lines.append(f'Generated on: {fmt_date(plus_days(d, R.randint(3, 9)), ds)}' if chance(0.5) else '')
    lines.append('')
    lines.append(f'Name of the Account Holder : {st["inv"].upper()}')
    lines.append(f'PAN : XXXXX{digits(4)}{pick("ABCDEFGH")}')
    if dep == 'nsdl':
        lines.append(f'DP ID : IN30{digits(4)}    Client ID : {digits(8)}')
        lines.append(f'DP Name : {pick(["ZERODHA BROKING LIMITED", "HDFC SECURITIES LTD", "ICICI SECURITIES LTD", "KOTAK SECURITIES LTD"])}')
    else:
        lines.append(f'BO ID : 1208{digits(12)}')
        lines.append(f'DP Name : {pick(["ANGEL ONE LIMITED", "UPSTOX SECURITIES PVT LTD", "GROWW INVEST TECH PVT LTD", "SBICAP SECURITIES LTD"])}')
    lines.append(f'Address : {R.randint(1, 99)}, Fictional Lane, Sample Nagar, Imaginary City {digits(6)}')
    lines.append('')
    return lines


def cas_layout(st, layout):
    out = cas_header(st)
    labs = []
    evs = []
    debt = st['debt']
    eq, fu = st['eq'], st['fu']
    grp = st['grp']

    def nm(h):
        return h['name_styles'][R.randint(0, len(h['name_styles']) - 1)]

    if layout == 'sections':
        out += ['EQUITY SHARES (E)', f'{"ISIN":<14}{"Security":<40}{"Shares":>10}{"Price":>12}{"Value (Rs.)":>16}']
        for e in eq:
            out.append(f'{e["isin"]:<14}{e["name"][:38]:<40}{e["units"]:>10}{money_paise(e["price"], grp):>12}{money_paise(e["value"], grp):>16}')
        out.append('')
        groups = [('CORPORATE BONDS / DEBENTURES', 'corporateBond'), ('GOVERNMENT SECURITIES', 'government'), ('SOVEREIGN GOLD BONDS', 'goldBond')]
        for title, sec in groups:
            hs = [h for h in debt if h['security'] == sec]
            if not hs:
                continue
            out += [title, f'{"ISIN":<14}{"Security":<46}{"Coupon":>8}{"Maturity":>13}{"Face Value":>14}{"No. of Bonds":>14}{"Market Price":>14}{"Value (Rs.)":>18}']
            for h in hs:
                n = nm(h)[:44]
                cp = '-' if h['coupon'] is None else f'{h["coupon"] / 100:.2f}%'
                mt = 'PERPETUAL' if h.get('perpetual') else (fmt_date(h['mat'], 'd-Mon-Y') if h['mat'] else '-')
                fv = money_paise(h['face'], grp) if h['face'] else '-'
                out.append(f'{h["isin"]:<14}{n[:44]:<46}{cp:>8}{mt:>13}{fv:>14}{units_s(h["units"]):>14}{money_paise(h["price"], grp):>14}{money_paise(h["value"], grp):>18}')
                lab, ev = finish_holding(h, n, {'coupon': h['coupon'] is not None, 'face': bool(h['face']), 'mat': h['mat'] is not None})
                labs.append(lab)
            out.append('')
        out += ['MUTUAL FUND UNITS HELD IN DEMAT (M)', f'{"ISIN":<14}{"Scheme":<48}{"Units":>14}{"NAV":>12}{"Value (Rs.)":>16}']
        for f in fu:
            out.append(f'{f["isin"]:<14}{f["name"][:46]:<48}{f["units"]:>14,.3f}{money_paise(f["price"], grp):>12}{money_paise(f["value"], grp):>16}')
    elif layout == 'single':
        out += ['HOLDING DETAILS', 'ISIN          Security Name                                  Current Bal    Free Bal  Pledge Bal  Lock-in Bal      Rate     Value(INR)']
        rows = [('e', e) for e in eq] + [('f', f) for f in fu] + [('d', h) for h in debt]
        R.shuffle(rows)
        for t, x in rows:
            if t == 'd':
                n = nm(x)[:46]
                u, pr, val = x['units'], x['price'], x['value']
                lab, ev = finish_holding(x, n, {})
                labs.append(lab)
            else:
                n, u, pr, val = x['name'], x['units'], x['price'], x['value']
            us = f'{u:.3f}' if isinstance(u, float) else f'{u:.3f}'
            out.append(f'{x["isin"]:<14}{n[:46]:<47}{us:>12}{us:>12}{"0.000":>12}{"0.000":>13}{money_paise(pr, "none"):>10}{money_paise(val, grp):>15}')
    elif layout == 'kv':
        out.append('Your holdings:')
        rows = [('e', e) for e in eq] + [('d', h) for h in debt] + [('f', f) for f in fu]
        R.shuffle(rows)
        for t, x in rows:
            out.append('')
            if t == 'd':
                n = nm(x)
                out.append(f'Security Name: {n}')
                out.append(f'ISIN: {x["isin"]}')
                out.append(f'Category: {pick({"corporateBond": ["Corporate Bond", "Debenture / Bond"], "government": ["Government Security", "G-Sec / T-Bill / SDL"], "goldBond": ["Sovereign Gold Bond"]}[x["security"]])}')
                show_face = x['face'] and chance(0.6)
                if show_face:
                    out.append(f'Face Value: {money_paise(x["face"], grp)}')
                show_mat = x['mat'] is not None and chance(0.5)
                if show_mat:
                    out.append(f'Maturity Date: {fmt_date(x["mat"], st["ds"])}')
                if x.get('perpetual'):
                    out.append('Maturity Date: Perpetual (call option with issuer)')
                out.append(f'Quantity: {units_s(x["units"])}')
                out.append(f'Closing Price: {money_paise(x["price"], grp)}')
                out.append(f'Market Value: Rs. {money_paise(x["value"], grp)}')
                lab, ev = finish_holding(x, n, {'face': show_face, 'mat': show_mat})
                labs.append(lab)
            else:
                out.append(f'Security Name: {x["name"]}')
                out.append(f'ISIN: {x["isin"]}')
                out.append(f'Category: {"Equity" if t == "e" else pick(["Mutual Fund", "ETF"])}')
                out.append(f'Quantity: {units_s(x["units"])}')
                out.append(f'Closing Price: {money_paise(x["price"], grp)}')
                out.append(f'Market Value: Rs. {money_paise(x["value"], grp)}')
    elif layout == 'semicolon':
        out.append('ISIN;Security;Asset Class;Quantity;Price;Market Value')
        rows = [('Equity', e) for e in eq] + [('Mutual Fund', f) for f in fu] + [('d', h) for h in debt]
        R.shuffle(rows)
        for t, x in rows:
            if t == 'd':
                n = nm(x)
                cls = {'corporateBond': 'Bond', 'government': pick(['GSEC', 'Govt Sec']), 'goldBond': 'SGB'}[x['security']]
                lab, ev = finish_holding(x, n, {})
                labs.append(lab)
            else:
                n, cls = x['name'], t
            q = f'{x["units"]:.3f}' if isinstance(x['units'], float) else str(x['units'])
            out.append(f'{x["isin"]};"{n}";{cls};{q};{money_paise(x["price"], "none")};{money_paise(x["value"], "none")}')
    elif layout == 'wrapped':
        out += ['Statement of Holdings', '-' * 100, f'{"ISIN / Security":<44}{"Qty":>10}{"Coupon":>9}{"Mat. Date":>13}{"Rate":>11}{"Value":>16}', '-' * 100]
        rows = [('e', e) for e in eq] + [('d', h) for h in debt] + [('f', f) for f in fu]
        for t, x in rows:
            if t == 'd':
                n = nm(x)
                cp = '' if x['coupon'] is None else f'{x["coupon"] / 100:.2f}'
                mt = 'PERP' if x.get('perpetual') else (fmt_date(x['mat'], 'd-m-Y') if x['mat'] else '')
                lab, ev = finish_holding(x, n, {'coupon': x['coupon'] is not None, 'mat': x['mat'] is not None})
                labs.append(lab)
            else:
                n, cp, mt = x['name'], '', ''
            q = f'{x["units"]:.3f}' if isinstance(x['units'], float) else str(x['units'])
            first, rest = n[:30], n[30:]
            out.append(f'{x["isin"] + " " + first:<44}{q:>10}{cp:>9}{mt:>13}{money_paise(x["price"], grp):>11}{money_paise(x["value"], grp):>16}')
            if rest:
                out.append(f'{"":<13}{rest}')
        out.append('-' * 100)
    elif layout == 'pipes':
        for title, sel in [('Equities', 'e'), ('Bonds and Government Securities', 'd'), ('Mutual Fund Units', 'f')]:
            out += [f'### {title}', '| ISIN | Description | Units | Rate (Rs.) | Value (Rs.) |', '|---|---|---:|---:|---:|']
            tot = 0
            src = eq if sel == 'e' else fu if sel == 'f' else debt
            for x in src:
                if sel == 'd':
                    n = nm(x)
                    lab, ev = finish_holding(x, n, {})
                    labs.append(lab)
                else:
                    n = x['name']
                q = f'{x["units"]:.3f}' if isinstance(x['units'], float) else str(x['units'])
                out.append(f'| {x["isin"]} | {n} | {q} | {money_paise(x["price"], grp)} | {money_paise(x["value"], grp)} |')
                tot += x['value']
            out += [f'| | **Sub Total** | | | **{money_paise(tot, grp)}** |', '']
    elif layout == 'paged':
        hdr = f'{"ISIN":<13} {"SECURITY":<44} {"BALANCE":>10} {"FACE VAL":>11} {"CPN%":>6} {"MATURITY":>11} {"VALUE":>15}'
        rows = [('e', e) for e in eq] + [('d', h) for h in debt] + [('f', f) for f in fu]
        R.shuffle(rows)
        per = R.randint(4, 6)
        pages = (len(rows) + per - 1) // per
        for p in range(pages):
            if p:
                out += ['', f'Page {p} of {pages}', '\f', f'{st["inv"].upper()}  (continued)', '']
            out += [hdr, '=' * len(hdr)]
            for t, x in rows[p * per:(p + 1) * per]:
                q = f'{x["units"]:.3f}' if isinstance(x['units'], float) else str(x['units'])
                if t == 'd':
                    n = nm(x)[:44]
                    fv = money_paise(x['face'], 'none') if x['face'] else ''
                    cp = '' if x['coupon'] is None else f'{x["coupon"] / 100:.2f}'
                    mt = 'PERP' if x.get('perpetual') else (fmt_date(x['mat'], 'd/m/Y') if x['mat'] else '')
                    lab, ev = finish_holding(x, n, {'face': bool(x['face']), 'coupon': x['coupon'] is not None, 'mat': x['mat'] is not None})
                    labs.append(lab)
                else:
                    n, fv, cp, mt = x['name'], '', '', ''
                out.append(f'{x["isin"]:<13} {n[:44]:<44} {q:>10} {fv:>11} {cp:>6} {mt:>11} {money_paise(x["value"], grp):>15}')
        out += ['', f'Page {pages} of {pages}']
    elif layout == 'sentences':
        out.append('Summary of your demat holdings:')
        rows = [('e', e) for e in eq] + [('d', h) for h in debt] + [('f', f) for f in fu]
        R.shuffle(rows)
        for t, x in rows:
            q = f'{x["units"]:.3f}' if isinstance(x['units'], float) else str(x['units'])
            if t == 'd':
                n = nm(x)
                word = 'grams' if x['security'] == 'goldBond' else 'bonds' if x['security'] == 'corporateBond' else 'units'
                out.append(f'- You hold {q} {word} of {n} (ISIN {x["isin"]}) valued at Rs. {money_paise(x["value"], grp)} at a price of Rs. {money_paise(x["price"], grp)}.')
                lab, ev = finish_holding(x, n, {})
                labs.append(lab)
            else:
                out.append(f'- You hold {q} {"shares" if t == "e" else "units"} of {x["name"]} (ISIN {x["isin"]}) valued at Rs. {money_paise(x["value"], grp)}.')
    elif layout == 'tabs':
        out.append('Value (Rs.)\tQuantity\tISIN\tSecurity\tType')
        rows = [('EQ', e) for e in eq] + [('MF', f) for f in fu] + [('d', h) for h in debt]
        R.shuffle(rows)
        for t, x in rows:
            q = f'{x["units"]:.3f}' if isinstance(x['units'], float) else str(x['units'])
            if t == 'd':
                n = nm(x)
                ty = {'corporateBond': 'DEBT', 'government': 'GSEC', 'goldBond': 'SGB'}[x['security']]
                lab, ev = finish_holding(x, n, {})
                labs.append(lab)
            else:
                n, ty = x['name'], t
            out.append(f'{money_paise(x["value"], grp)}\t{q}\t{x["isin"]}\t{n}\t{ty}')
    elif layout == 'summary':
        tot_e = sum(e['value'] for e in eq)
        tot_f = sum(f['value'] for f in fu)
        tot_d = sum(h['value'] for h in debt)
        out += ['PORTFOLIO SUMMARY', f'{"Asset Class":<34}{"Value (Rs.)":>18}', f'{"Equity":<34}{money_paise(tot_e, grp):>18}',
                f'{"Debt Securities":<34}{money_paise(tot_d, grp):>18}', f'{"Mutual Funds":<34}{money_paise(tot_f, grp):>18}',
                f'{"Total":<34}{money_paise(tot_e + tot_d + tot_f, grp):>18}', '', 'DEBT SECURITIES']
        for h in debt:
            n = nm(h)
            out.append(n)
            show_mat = h['mat'] is not None and chance(0.5)
            extra = f'   Redemption: {fmt_date(h["mat"], st["ds"])}' if show_mat else ''
            out.append(f'   {h["isin"]}   Qty {units_s(h["units"])} @ {money_paise(h["price"], grp)} = {money_paise(h["value"], grp)}{extra}')
            lab, ev = finish_holding(h, n, {'mat': show_mat})
            labs.append(lab)
        out += ['', 'EQUITY']
        for e in eq:
            out.append(f'{e["name"]}\n   {e["isin"]}   Qty {e["units"]} @ {money_paise(e["price"], grp)} = {money_paise(e["value"], grp)}')
        out += ['', 'MUTUAL FUNDS (DEMAT)']
        for f in fu:
            out.append(f'{f["name"]}\n   {f["isin"]}   Units {f["units"]:.3f} @ {money_paise(f["price"], grp)} = {money_paise(f["value"], grp)}')
    out += ['', pick(['This is a computer generated statement and does not require a signature.',
                      'Please report discrepancies, if any, to your Depository Participant within 30 days.',
                      'In case of any query, contact your DP or write to us.'])]
    return '\n'.join(out) + '\n', labs


def cas_samples():
    layouts = ['sections', 'single', 'kv', 'semicolon', 'wrapped', 'pipes', 'paged', 'sentences', 'tabs', 'summary']
    samples = []
    files = {}
    n = 0
    for lay in layouts:
        for rep in range(2):
            n += 1
            dep = pick(['nsdl', 'cdsl']) if lay not in ('sections', 'single') else ('nsdl' if lay == 'sections' else 'cdsl')
            d = pick([D(2026, 10, 31), D(2026, 11, 30), D(2026, 11, 15), D(2026, 12, 15), D(2026, 9, 30)])
            st = {'dep': dep, 'date': d, 'ds': pick(['d-Mon-Y', 'd/m/Y', 'd Month Y', 'd-MON-Y', 'Y-m-d']), 'inv': person(),
                  'grp': pick(['in', 'in', 'west'])}
            st['debt'] = [debt_holding(d) for _ in range(R.randint(2, 7))]
            st['eq'], st['fu'] = other_holdings(R.randint(2, 7), R.randint(1, 4))
            text, labs = cas_layout(st, lay)
            fname = f'cas/cas16_{n:02d}.txt'
            files[fname] = text
            samples.append({'id': f'cas16_{n:02d}', 'file': fname, 'depository': dep, 'statement_date': d.isoformat(),
                            'holdings': labs, 'equities': len(st['eq']), 'funds': len(st['fu']), 'tags': [lay, dep]})
    return samples, files


# ================================================================== negatives
def neg(cls, channel, frm, subject, body, tags=None):
    return {'source': cls, 'channel': channel, 'tags': tags or [cls], 'from': frm,
            'subject': subject, 'body': body, 'expect': None}


def h_wrap(title, paras):
    return ('<html><body><table width="600"><tr><td>' + f'<h2>{esc(title)}</h2>' +
            ''.join(f'<p>{esc(p)}</p>' for p in paras) + '</td></tr></table></body></html>')


def ins_negatives():
    out = []
    ds = lambda: pick(DATE_STYLES)
    r = lambda: rand_date(D(2026, 11, 2), D(2026, 12, 27))
    nm = person
    for _ in range(3):
        i = pick([x for x in INSURERS if set(x['cats']) & {'term', 'health'}])
        st = money_style('INR' if i['country'] == 'IN' else 'AED')
        out.append(neg('insurer_promo', 'email_html', f'{i["name"]} <offers@{i["domain"]}>',
                       pick(['Secure your family\'s future today', 'Cover of 1 Crore at just a few rupees a day', 'Limited time: save on health cover']),
                       h_wrap('Protect what matters', [f'Get a sum insured of {fmt_money(pick([10000000, 50000000, 100000000]), st)} starting at {fmt_money(pick([49900, 69900, 120000]), st)} per month.',
                                                       f'Offer valid till {fmt_date(plus_days(r(), 20), ds())}. Buy online in 5 minutes.', 'Insurance is the subject matter of solicitation.'])))
    for _ in range(3):
        b = pick(BROKERS['IN'] + BROKERS['AE'])
        i = pick(INSURERS)
        st = money_style(i['country'] == 'IN' and 'INR' or 'AED')
        out.append(neg('quote_ready', pick(['email_plain', 'email_html']), f'{b[0]} <quotes@{b[1]}>', 'Your insurance quotes are ready',
                       f'Hi {nm().split()[0]},\n\nWe found {R.randint(6, 24)} plans for you.\nCheapest: {i["name"]} at {fmt_money(R.randint(2000, 30000) * 100, st)}/year\n'
                       f'Best value: {pick(INSURERS)["name"]} with cashless garages near you\n\nQuote reference: Q{digits(9)}. Quotes are valid till {fmt_date(plus_days(r(), 3), ds())}.\nNo policy has been issued yet.\n'))
    for _ in range(3):
        i = pick(INSURERS)
        out.append(neg('proposal_incomplete', pick(['email_plain', 'sms', 'whatsapp']), f'{i["name"]} <sales@{i["domain"]}>' if chance(0.5) else f'VM-{i["sms"]}',
                       'You left something behind' if chance(0.5) else '',
                       f'Dear Customer, your proposal for {pick(list(CATS))} insurance with {i["name"]} is incomplete. Complete it in 2 minutes and get covered from today. Proposal No. PR{digits(8)}. Ignore if already done.'))
    for _ in range(3):
        i = pick(INSURERS)
        out.append(neg('insurer_newsletter', 'email_html', f'{i["name"]} <newsletter@{i["domain"]}>',
                       pick(['5 ways to stay healthy this winter', 'Your monthly wellness digest', 'Monsoon driving tips', 'How to choose the right sum insured']),
                       h_wrap('Wellness corner', ['Drink enough water, sleep 7 hours and walk daily.', f'Did you know? Policyholders can get annual check-ups. Read more on our blog.',
                                                  'You are receiving this because you subscribed to our newsletter. Unsubscribe.'])))
    for _ in range(2):
        i = pick([x for x in INSURERS if 'health' in x['cats']])
        out.append(neg('wellness_checkup', pick(['email_plain', 'sms']), f'{i["name"]} <wellness@{i["domain"]}>',
                       'Book your free health check-up', f'Book your preventive health check-up at a partner lab near you. Use code HC{digits(5)} by {fmt_date(plus_days(r(), 40), ds())}. -{i["name"]}'))
    for _ in range(3):
        i = pick(INSURERS)
        out.append(neg('insurer_otp', 'sms', f'{pick(["AD", "VM", "JD"])}-{i["sms"]}' if i['country'] == 'IN' else i['sms'], '',
                       f'{digits(6)} is your OTP to log in to your {i["name"]} account. Valid for 10 minutes. Do not share it with anyone. {pick(["", "Ref " + digits(4)])}'))
    for _ in range(2):
        i = pick(INSURERS)
        out.append(neg('password_reset', 'email_plain', f'{i["name"]} <security@{i["domain"]}>', 'Reset your password',
                       f'Hello,\n\nWe received a request to reset the password for your {i["name"]} customer portal account. Click the link below within 30 minutes.\n\nIf you did not ask for this, ignore this mail.\n'))
    for _ in range(2):
        i = pick([x for x in INSURERS if x['country'] == 'IN'])
        out.append(neg('kyc_update', pick(['email_plain', 'sms']), f'{i["name"]} <kyc@{i["domain"]}>', 'Update your KYC details',
                       f'Dear Customer, as per IRDAI guidelines please update your KYC (PAN and Aadhaar) with {i["name"]} to avoid delays in future servicing. Visit our website or nearest branch.'))
    for _ in range(3):
        bank = pick([b for b in BANKS if b['kind'] == 'bank'])
        st = money_style(bank['curs'][0])
        txns = [('POLICYBAZAAR INSURANCE', R.randint(3000, 40000)), ('AMAZON', R.randint(200, 9000)), ('UBER', R.randint(100, 900)), ('SWIGGY', R.randint(150, 1200)), ('NOON', R.randint(80, 600))]
        body = f'Dear Cardholder,\n\nYour credit card statement for card ending {digits(4)} is ready.\nStatement date: {fmt_date(r(), ds())}\nTotal amount due: {fmt_money(R.randint(10000, 200000) * 100, st)}\nMinimum due: {fmt_money(R.randint(500, 5000) * 100, st)}\nPayment due date: {fmt_date(plus_days(r(), 18), ds())}\n\nRecent transactions:\n' + '\n'.join(f'{t:<28}{fmt_money(a * 100, st)}' for t, a in txns) + '\n'
        out.append(neg('card_statement', 'email_plain', f'{bank["name"]} <cardstatements@{bank["domain"]}>', 'Your credit card statement', body))
    for _ in range(2):
        shop = pick(['Croma', 'Sharaf DG', 'Reliance Digital', 'Jumbo Electronics', 'Vijay Sales'])
        out.append(neg('extended_warranty', pick(['email_plain', 'email_html']), f'{shop} <care@example-retail.com>', 'Your extended warranty is active',
                       f'Thank you for buying a {pick(["55 inch TV", "washing machine", "laptop", "refrigerator"])}. Your 2 year extended warranty plan EW{digits(8)} is valid till {fmt_date(plus_months(r(), 36), ds())}. Claims can be made at any service centre.'))
    for _ in range(2):
        out.append(neg('car_service', pick(['email_plain', 'sms', 'whatsapp']), pick(['Al Futtaim Toyota <service@example-dealer.ae>', 'Maruti Suzuki Service <service@example-dealer.in>', 'TM-MSILSV']),
                       'Your car is due for service', f'Dear Customer, your vehicle {fake_reg(pick(["IN", "AE"]))} is due for its periodic service on {fmt_date(plus_days(r(), 10), ds())}. Book a slot now. Free pick-up and drop.'))
    out.append(neg('vehicle_registration', 'sms', 'RTA', '', f'Your vehicle registration for plate {digits(5)} expires on {fmt_date(plus_days(r(), 25), ds())}. Renew through the RTA app after passing the technical test and valid insurance.'))
    for _ in range(3):
        st = money_style(pick(['INR', 'AED']))
        out.append(neg('travel_booking', pick(['email_html', 'email_plain']), pick(['MakeMyTrip <noreply@makemytrip.com>', 'Emirates <do-not-reply@emirates.com>', 'Booking.com <noreply@booking.com>', 'IndiGo <reservations@goindigo.in>']),
                       f'Booking confirmed - {pick(["DXB to COK", "BLR to DEL", "Hotel in Baku", "DXB to LHR"])}',
                       f'Your booking ID {pick("ABCDEFGH")}{digits(6)} is confirmed.\nTravel date: {fmt_date(plus_days(r(), 30), ds())}\nTotal paid: {fmt_money(R.randint(400, 60000) * 100, st)}\nTravel insurance: Not opted. Add trip secure cover for {fmt_money(R.randint(199, 599) * 100, st)} before departure.\n'))
    for _ in range(2):
        st = money_style(pick(['INR', 'AED']))
        out.append(neg('hospital_bill', 'email_plain', pick(['Aster Pharmacy <ereceipt@example-pharmacy.com>', 'Apollo Hospitals <billing@example-hospital.in>']), 'Your bill receipt',
                       f'Bill No. B{digits(8)}\nPatient: {nm()}\nAmount paid: {fmt_money(R.randint(200, 25000) * 100, st)}\nPaid by: Card\nPlease keep this receipt to file a claim with your insurer if applicable.\n'))
    out.append(neg('lab_report', 'email_plain', 'Thyrocare <reports@example-lab.in>', 'Your lab report is ready', 'Your test report for order TC12345 is ready. Download it from the app. Values outside the reference range are highlighted.'))
    for _ in range(3):
        svc = pick([('Gold\'s Gym', 'membership'), ('Amazon Prime', 'Prime membership'), ('Careem Plus', 'subscription'), ('Noon VIP', 'membership'), ('Netflix', 'plan'), ('LinkedIn Premium', 'subscription'), ('Costco', 'membership')])
        st = money_style(pick(['INR', 'AED', 'USD']))
        out.append(neg('membership_renews', pick(['email_plain', 'email_html', 'app_digest']), f'{svc[0]} <billing@example-{svc[0].split()[0].lower().replace(chr(39), "")}.com>',
                       f'Your {svc[1]} renews on {fmt_date(plus_days(r(), 7), ds())}',
                       f'Hi {nm().split()[0]},\n\nYour {svc[0]} {svc[1]} will renew automatically on {fmt_date(plus_days(r(), 7), ds())} for {fmt_money(R.randint(10, 1500) * 100, st)}. Your policy on cancellations is explained in our terms.\nManage your {svc[1]} anytime.\n'))
    for _ in range(2):
        bank = pick([b for b in BANKS if b['country'] == 'IN'])
        out.append(neg('loan_offer', pick(['sms', 'email_html']), f'{bank["name"]} <offers@{bank["domain"]}>', 'Pre-approved personal loan',
                       f'Congratulations! You are pre-approved for a personal loan of {fmt_money(R.randint(2, 40) * 10000000, money_style("INR"))} at {pick(["10.49", "10.99", "11.25"])}% p.a. Free credit life insurance cover with every loan. Apply now.'))
    out.append(neg('tax_reminder', 'email_plain', 'ClearTax <hello@example-tax.in>', 'Last chance to save tax under 80C and 80D',
                   'Have you used your 80C limit of Rs 1,50,000? Life insurance premiums, ELSS and PPF all qualify. Health insurance premiums qualify under 80D.'))
    out.append(neg('credit_score', 'email_html', 'CIBIL <alerts@example-bureau.com>', 'Your credit score has changed', h_wrap('Score update', ['Your score went up by 12 points to 781.', 'Keep paying your EMIs and card bills on time.'])))
    for _ in range(2):
        bank = pick([b for b in BANKS if b['kind'] in ('bank', 'nbfc')])
        st = money_style(bank['curs'][0])
        out.append(neg('emi_reminder', pick(['sms', 'whatsapp']), f'VM-{bank["sms"]}' if bank['country'] == 'IN' else bank['sms'], '',
                       f'Reminder: EMI of {fmt_money(R.randint(1500, 80000) * 100, st)} for loan a/c XX{digits(4)} is due on {fmt_date(plus_days(r(), 5), ds())}. Keep sufficient balance to avoid charges. -{bank["name"]}'))
    for _ in range(2):
        i = pick(INSURERS)
        out.append(neg('auto_reply', 'email_plain', f'{i["name"]} <customercare@{i["domain"]}>', f'Re: {pick(["Query on my policy", "Claim status", "Renewal"])} [Ticket #{digits(7)}]',
                       f'Dear Customer,\n\nThank you for writing to {i["name"]}. This is an automated acknowledgement. Your service request number is SR{digits(8)}. Our team will respond within 2 working days.\n\nRegards,\nCustomer Service\n'))
    out.append(neg('survey', 'email_html', f'{pick(INSURERS)["name"]} <feedback@example-survey.com>', 'How did we do?', h_wrap('Rate us', ['Tell us about your recent experience. It takes 1 minute.'])))
    out.append(neg('agent_recruitment', 'whatsapp', f'Insurance Careers <whatsapp:+91{digits(10)}>', '', 'Become a certified POSP insurance advisor and earn up to Rs 50,000 a month from home. Training free. Reply YES to join.'))
    for _ in range(2):
        st = money_style(pick(['INR', 'AED']))
        out.append(neg('cashback', pick(['sms', 'app_digest']), pick(['PhonePe <noreply@example-pay.com>', 'VM-PAYTMB', 'Careem Pay <noreply@example-pay.ae>']), pick(['', 'You won cashback']),
                       f'You won {fmt_money(R.randint(10, 500) * 100, st)} cashback on your insurance premium payment! Credited to your wallet. Scratch more cards in the app.'))
    for _ in range(2):
        st = money_style('INR')
        out.append(neg('sip_confirmation', 'email_plain', pick(['Zerodha Coin <coin@example-broker.com>', 'CAMS <donotreply@example-rta.com>']), 'SIP installment processed',
                       f'Your SIP of {fmt_money(R.randint(5, 50) * 100000, st)} in {pick(FUND_NAMES).title()} was processed on {fmt_date(r(), ds())}. Units allotted: {R.uniform(10, 300):.3f}. Folio {digits(8)}/{digits(2)}.'))
    for i, c in enumerate(out):
        c['id'] = f'insneg16_{i + 1:03d}'
        c['received_at'] = received_iso(rand_date(D(2026, 11, 2), D(2026, 12, 27)))
    return out


def dep_negatives():
    out = []
    ds = lambda: pick(DATE_STYLES)
    r = lambda: rand_date(D(2026, 11, 2), D(2026, 12, 27))
    for _ in range(4):
        b = pick(BANKS)
        out.append(neg('fd_rate_promo', pick(['email_html', 'sms', 'whatsapp']), f'{b["name"]} <offers@{b["domain"]}>' if chance(0.6) else b['sms'],
                       f'Earn up to {pick(["7.75", "8.25", "9.10", "4.50"])}% on Fixed Deposits',
                       f'Book a {pick(["Fixed Deposit", "Term Deposit", "Wakala deposit"])} with {b["name"]} today and earn up to {pick(["7.75", "8.25", "9.10", "4.50"])}% p.a. for {pick(["444 days", "15 months", "1 year"])}. Senior citizens get 0.50% extra. Open in 2 minutes on the app. T&C apply.'))
    for _ in range(2):
        b = pick([x for x in BANKS if x['country'] == 'IN'])
        out.append(neg('fd_rate_revision', 'email_plain', f'{b["name"]} <info@{b["domain"]}>', 'Revision in Fixed Deposit interest rates',
                       f'Dear Customer,\n\nWith effect from {fmt_date(r(), ds())}, interest rates on domestic term deposits below Rs 3 crore have been revised.\n\n7 days to 45 days: 3.50%\n1 year to 15 months: 6.80%\n2 years to 3 years: 7.00%\n\nExisting deposits are not affected.\n'))
    for _ in range(2):
        b = pick(BANKS)
        out.append(neg('loan_against_fd', pick(['email_html', 'sms']), f'{b["name"]} <offers@{b["domain"]}>', 'Instant loan against your Fixed Deposit',
                       f'Need funds? Get an instant overdraft of up to 90% of your Fixed Deposit value without breaking it. Interest at just 1% above the deposit rate. -{b["name"]}'))
    for _ in range(3):
        b = pick(BANKS)
        out.append(neg('fd_otp', 'sms', f'AD-{b["sms"]}' if b['country'] == 'IN' else b['sms'], '',
                       f'{digits(6)} is the OTP to book your Fixed Deposit of {fmt_money(R.randint(10, 500) * 100000, money_style(b["curs"][0]))}. Valid for 5 mins. Never share your OTP. -{b["name"]}'))
    for _ in range(2):
        b = pick([x for x in BANKS if x['country'] == 'IN' and x['kind'] in ('bank', 'nbfc')])
        out.append(neg('personal_loan_offer', 'email_html', f'{b["name"]} <loans@{b["domain"]}>', 'Your loan offer is waiting',
                       h_wrap('Loan offer', [f'Get up to {fmt_money(R.randint(5, 40) * 10000000, money_style("INR"))} at attractive rates. Tenure up to 60 months.', 'Disbursal in 10 seconds.'])))
    for _ in range(2):
        out.append(neg('mf_redemption', 'email_plain', 'KFintech <donotreply@example-rta.com>', 'Redemption processed',
                       f'Your redemption of {R.uniform(10, 900):.3f} units from {pick(FUND_NAMES).title()} has been processed. Amount of {fmt_money(R.randint(5000, 500000) * 100, money_style("INR"))} will be credited to your bank account ending {digits(4)} by {fmt_date(plus_days(r(), 2), ds())}.'))
    for _ in range(2):
        b = pick([x for x in BANKS if x['kind'] == 'bank'])
        st = money_style(b['curs'][0])
        out.append(neg('savings_interest', pick(['sms', 'email_plain']), f'VM-{b["sms"]}' if b['country'] == 'IN' else b['sms'], 'Interest credited',
                       f'Interest of {fmt_money(R.randint(10, 9000) * 100 + R.randint(0, 99), st)} has been credited to your Savings A/c XX{digits(4)} on {fmt_date(r(), ds())}. Avl Bal {fmt_money(R.randint(10000, 900000) * 100, st)}. -{b["name"]}'))
    for _ in range(2):
        out.append(neg('ppf_deposit', pick(['sms', 'email_plain']), pick(['VM-SBIINB', 'India Post <noreply@indiapost.gov.in>']), 'PPF deposit received',
                       f'Rs.{group_in(R.randint(5, 150) * 1000)}.00 deposited to your PPF A/c XXXXXXX{digits(4)} on {fmt_date(r(), ds())}. Balance in PPF account updated.'))
    out.append(neg('nps_contribution', 'email_plain', 'NPS Trust <donotreply@example-cra.in>', 'Contribution credited to your NPS account',
                   f'Your contribution of Rs {group_in(R.randint(5, 50) * 1000)} has been credited to PRAN XXXX{digits(4)} (Tier I) on {fmt_date(r(), ds())}. Units allotted at NAV of {fmt_date(r(), ds())}.'))
    for _ in range(2):
        out.append(neg('gold_scheme_maturity', pick(['email_plain', 'whatsapp']), pick(['Tanishq <noreply@example-jeweller.com>', 'Malabar Gold <info@example-jeweller.ae>']), 'Your Golden Harvest plan has matured',
                       f'Congratulations! Your 11 month jewellery savings plan {digits(8)} has matured on {fmt_date(r(), ds())}. Total instalments paid: {fmt_money(R.randint(20, 200) * 100000, money_style("INR"))}. Visit any store to redeem against jewellery purchases.'))
    for _ in range(2):
        b = pick([x for x in BANKS if x['kind'] == 'bank'])
        st = money_style(b['curs'][0])
        out.append(neg('card_statement', 'email_plain', f'{b["name"]} <statements@{b["domain"]}>', 'Credit card e-statement',
                       f'Your statement for card XXXX{digits(4)} dated {fmt_date(r(), ds())} is attached. Total due {fmt_money(R.randint(5000, 150000) * 100, st)}, due on {fmt_date(plus_days(r(), 20), ds())}.'))
    out.append(neg('expense_tool', 'email_html', 'Expensify <concierge@example-expense.com>', 'Report awaiting your approval', h_wrap('Expense report', ['Report R0123 for Dubai client visit totals AED 2,340.00.', 'Submit before 30 Nov to be reimbursed this cycle.'])))
    for _ in range(2):
        b = pick([x for x in BANKS if x['kind'] == 'bank'])
        st = money_style(b['curs'][0])
        out.append(neg('salary_credit', 'sms', f'JD-{b["sms"]}' if b['country'] == 'IN' else b['sms'], '',
                       f'A/c XX{digits(4)} credited with {fmt_money(R.randint(20000, 400000) * 100, st)} on {fmt_date(r(), ds())} by SALARY NOV 26. Avl bal {fmt_money(R.randint(20000, 900000) * 100, st)}. -{b["name"]}'))
    for _ in range(2):
        b = pick(BANKS)
        out.append(neg('auto_reply_bank', 'email_plain', f'{b["name"]} <customercare@{b["domain"]}>', f'Re: Fixed deposit query [Ref {digits(8)}]',
                       f'Dear Customer,\n\nThank you for contacting {b["name"]}. Your request has been logged with reference number {digits(10)} and will be addressed within 3 working days.\n\nThis is an auto generated response.\n'))
    out.append(neg('login_alert', 'email_plain', f'{pick(BANKS)["name"]} <alerts@example-bank.com>', 'New login to net banking', 'A new login to your net banking was detected from Chrome on Windows. If this was not you, call us immediately.'))
    out.append(neg('estatement_ready', 'email_html', f'{pick(BANKS)["name"]} <estatement@example-bank.com>', 'Your account statement is ready', h_wrap('e-Statement', ['Your consolidated statement for November 2026 is attached. It covers your savings, deposits and loans.', 'Password is the first 4 letters of your name and your date of birth.'])))
    out.append(neg('tds_certificate', 'email_plain', 'Income Tax e-filing <noreply@example-tax.gov.in>', 'Form 16A available', 'TDS certificate (Form 16A) for Q2 FY 2026-27 is available for download. Deductor: bank. Check Form 26AS to verify credits.'))
    for _ in range(2):
        out.append(neg('ncd_issue_promo', pick(['email_html', 'whatsapp']), pick(['Bajaj Finance <invest@bajajfinserv.in>', 'Shriram Finance <ncd@shriramfinance.in>', 'Stable Money <hello@stablemoney.in>']), 'Public issue of secured NCDs opens today',
                       f'Invest in secured NCDs rated AA+ with yields up to {pick(["9.25", "9.60", "10.15"])}%. Issue opens {fmt_date(r(), ds())}. Minimum application Rs 10,000. Read the prospectus carefully.'))
    for _ in range(1):
        out.append(neg('rd_installment_due', 'sms', 'VM-ICICIB', '', f'Your Recurring Deposit instalment of Rs {group_in(R.randint(1, 20) * 1000)} for RD XX{digits(4)} is due on {fmt_date(r(), ds())}. Keep sufficient balance. -ICICI Bank'))
    out.append(neg('cashback', 'app_digest', 'Liv <notifications@liv.me>', 'Your weekly summary', '• You earned AED 12.50 cashback on groceries.\n• Your Save goal is 60% complete.\n• New: round up spare change into savings.\n'))
    for i, c in enumerate(out):
        c['id'] = f'fdneg16_{i + 1:03d}'
        c['received_at'] = received_iso(rand_date(D(2026, 11, 2), D(2026, 12, 27)))
    return out


# ================================================================== main
def main():
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'cas').mkdir(exist_ok=True)
    evidence = {}
    ins_cases = []
    plan = ['renewal_due'] * 28 + ['premium_paid'] * 24 + ['policy_issued'] * 24 + ['claim_update'] * 28 + ['policy_ended'] * 16
    R.shuffle(plan)
    chans = (['email_plain'] * 36 + ['email_html'] * 30 + ['sms'] * 18 + ['whatsapp'] * 14 + ['pdf_text'] * 12 + ['app_digest'] * 10)
    R.shuffle(chans)
    for i, (k, ch) in enumerate(zip(plan, chans), 1):
        c, ev = ins_case(i, k, ch)
        ins_cases.append(c)
        evidence[c['id']] = ev
    negs = ins_negatives()
    all_ins = ins_cases + negs
    R.shuffle(all_ins)
    fd_cases = []
    plan = ['opened'] * 22 + ['renewed'] * 16 + ['notice'] * 12 + ['matured'] * 18 + ['closed'] * 12
    R.shuffle(plan)
    chans = (['email_plain'] * 24 + ['email_html'] * 22 + ['sms'] * 16 + ['whatsapp'] * 8 + ['pdf_text'] * 6 + ['app_digest'] * 4)
    R.shuffle(chans)
    for i, (k, ch) in enumerate(zip(plan, chans), 1):
        c, ev = fd_case(i, k, ch)
        fd_cases.append(c)
        evidence[c['id']] = ev
    all_dep = fd_cases + dep_negatives()
    R.shuffle(all_dep)
    samples, files = cas_samples()
    for name, text in files.items():
        (OUT / name).write_text(text, encoding='utf-8')
    meta = {'generator': 'tool/gen_fresh_heldout_16.py', 'seed': SEED,
            'note': 'Synthetic. All people, numbers and addresses are made up.'}
    (OUT / 'insurance.json').write_text(json.dumps({'meta': meta, 'cases': all_ins}, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    (OUT / 'deposit.json').write_text(json.dumps({'meta': meta, 'cases': all_dep}, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    (OUT / 'cas_labels.json').write_text(json.dumps({'meta': meta, 'samples': samples}, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    (OUT / 'evidence.json').write_text(json.dumps(evidence, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    from collections import Counter
    print('insurance positives', len(ins_cases), Counter(c['channel'] for c in ins_cases))
    print('insurance kinds', Counter(c['expect']['kind'] for c in ins_cases))
    print('insurance negatives', len(negs), Counter(c['channel'] for c in negs))
    print('fd positives', len(fd_cases), Counter(c['channel'] for c in fd_cases))
    print('fd negatives', len(all_dep) - len(fd_cases))
    print('cas', len(samples), 'debt holdings', sum(len(s['holdings']) for s in samples))


if __name__ == '__main__':
    main()
