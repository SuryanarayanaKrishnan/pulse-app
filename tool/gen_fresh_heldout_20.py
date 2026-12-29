#!/usr/bin/env python3
"""Generates the twentieth fresh held-out batch for Pulse's mail readers.

    python3 tool/gen_fresh_heldout_20.py      # writes test/fixtures/fresh_heldout_20

Written without reading the readers' code, their tests, any earlier held-out
generator, checker or fixture. Only the harness shape of batch 19, the
readers' public result fields and the wire values in insurance_models.dart
were reused (enum wire values were printed once from the public API).

Deterministic: one random.Random(SEED); no clock, no set iteration.

Output
  insurance.json  {"cases": [...]}: insurance positives and insurance-ish
                  negatives (expect null).
  deposit.json    {"cases": [...]}: FD positives and FD-ish negatives.
  cas_labels.json {"samples": [...]} plus cas_XX.txt statements.

Every case: id, source (positives: the channel; negatives: the negative
class), channel, tags, from, subject, body, received_at, expect, evidence.
evidence maps each labelled field to the exact string printed in the mail;
tool/check_fresh_heldout_20.py parses that string on its own and checks it
equals the label and appears in the mail as a whole word.

Label rules (insurance)
  kind          renewal_due | premium_paid | policy_issued | claim_update |
                policy_ended; kind_alt where a second reading is fair (a
                renewal confirmed with the premium: premium_paid alt
                policy_issued; an expiry with no reason: policy_ended alt
                renewal_due).
  insurer       the underwriting insurer or takaful operator, never the
                broker, bank or TPA that sent it; insurer_aliases are lower
                case names any of which counts.
  policy_kind   only when the mail names the cover. health, life_term,
                life_savings (ULIP, endowment, money back, savings),
                motor (car, two wheeler, motor takaful), home, travel,
                other (cyber, pet, personal accident). Critical illness is
                health alt other; personal accident other alt health;
                family takaful life_term alt life_savings.
  renews_on     renewal or premium due date, else the date cover ends
                (expiry, "valid till", end of the period of insurance).
                For premium_paid, the next due date when printed.
  start_on      start of cover (period from, risk commencement).
  paid_on       the day the premium was paid or debited.
  premium_minor the premium due or paid (total payable incl. GST where a
                total is printed; takaful "contribution" counts). Never last
                year's premium, a refund or a surrender value.
  currency      premium currency; else the claim amount's; else the sum
                insured's.
  sum_insured   sum insured / sum assured / IDV / annual limit / cover.
  policy_last4  last four letters or digits of the policy number as printed
                (masked numbers count). Never a claim, member, card or
                account number. Unlabelled when no policy number is printed.
  claim_status  submitted | info_requested | approved | paid | rejected.
  claim_amount  approved or settled amount for approved / paid; otherwise
                the amount claimed.
  end_reason    surrendered | cancelled | lapsed, only when the mail says so.

Label rules (FD)
  kind          opened | renewed | matured | closed. Advance notices are
                tagged notice, kind matured alt renewed.
  bank          the bank or company holding the deposit (a fintech app's
                partner bank, not the app). bank_aliases lower case.
  country       IN for Indian deposits (NRE / FCNR included), AE for UAE.
  currency      deposit currency. principal_minor the deposit amount (for a
                renewal, the renewed principal). rate_bps the rate or
                expected profit rate. start_on deposit / renewal date.
  matures_on    maturity date. maturity_amount_minor maturity value (not
                labelled on premature closures: a closure payout is not a
                maturity amount). last4 last four digits of the deposit
                number (never the savings account the money went to).

Label rules (CAS)
  Only debt holdings with a closing balance: corporateBond (NCDs, PSU and
  bank bonds, tax free bonds, AT1 perpetuals), government (G-secs, SDLs,
  T-bills, FRBs), goldBond (SGBs). units = closing balance, value_minor =
  value printed, coupon_bps / face_value_minor (per unit) / matures_on
  (full date) / maturity_year (year only) / perpetual only when printed.
  statement_date = holding "as on" date (end of the statement period).
"""

import datetime as dt
import html
import json
import os
import random
import re

SEED = 200261229
rng = random.Random(SEED)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'test',
                   'fixtures', 'fresh_heldout_20')
D = dt.date


def pick(xs):
    return xs[rng.randrange(len(xs))]


def chance(p):
    return rng.random() < p


def between(a, b):
    return a + dt.timedelta(days=rng.randint(0, (b - a).days))


# --------------------------------------------------------------- formatting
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
    return ','.join(parts + [tail])


def group_w(n, sep=','):
    return f'{n:,}'.replace(',', sep)


def num(minor, style, dec=None):
    units, cents = divmod(minor, 100)
    if dec is None:
        dec = cents != 0 or chance(0.55)
    if cents:
        dec = True
    s = {'in': group_in, 'west': group_w, 'plain': str,
         'eu': lambda n: group_w(n, '.')}[style](units)
    if dec:
        s += (',' if style == 'eu' else '.') + f'{cents:02d}'
    return s


CUR_FMT = {
    'INR': [('Rs.', '', 'in'), ('Rs. ', '', 'in'), ('Rs ', '', 'in'),
            ('INR ', '', 'in'), ('₹', '', 'in'), ('₹ ', '', 'in'),
            ('INR ', '', 'west'), ('Rs.', '/-', 'in'), ('', ' INR', 'plain'),
            ('Rs ', '', 'plain'), ('₹', '', 'west')],
    'AED': [('AED ', '', 'west'), ('AED', '', 'west'), ('Dhs ', '', 'west'),
            ('Dh ', '', 'west'), ('', ' AED', 'west'), ('AED ', '', 'plain'),
            ('', ' Dirhams', 'west'), ('AED ', '', 'west')],
    'USD': [('USD ', '', 'west'), ('US$', '', 'west'), ('$', '', 'west'),
            ('', ' USD', 'west')],
    'EUR': [('EUR ', '', 'west'), ('€', '', 'west'), ('', ' EUR', 'eu'),
            ('€ ', '', 'eu')],
    'GBP': [('GBP ', '', 'west'), ('£', '', 'west')],
    'SAR': [('SAR ', '', 'west'), ('', ' SAR', 'west')],
}


def money(minor, cur, words=False, fmt=None):
    if words and cur == 'INR' and minor % 100 == 0:
        r = minor // 100
        if r >= 10_000_000 and r % 5_000_000 == 0:
            c = r / 10_000_000
            cs = str(int(c)) if c == int(c) else f'{c:g}'
            return pick(['Rs. ', '₹', 'INR ', 'Rs ']) + cs + pick(
                [' Crore', ' crore', ' Cr'])
        if r >= 100_000 and r % 50_000 == 0:
            l = r / 100_000
            ls = str(int(l)) if l == int(l) else f'{l:g}'
            return pick(['Rs. ', '₹', 'INR ', 'Rs ', '₹ ']) + ls + pick(
                [' Lakh', ' lakh', ' Lakhs', ' lacs', ' Lac'])
    if words and cur in ('AED', 'USD') and minor % 100 == 0:
        r = minor // 100
        if r >= 1_000_000 and r % 500_000 == 0:
            m = r / 1_000_000
            ms = str(int(m)) if m == int(m) else f'{m:g}'
            return pick([f'{cur} ', f'{cur} ']) + ms + pick(
                [' million', ' Million', ' mn'])
    pre, suf, style = fmt or pick(CUR_FMT[cur])
    if suf == '/-':
        if minor % 100:
            suf = ''
            n = num(minor, style)
        else:
            n = num(minor, style, dec=False)
    else:
        n = num(minor, style)
    return f'{pre}{n}{suf}'


MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']
WD = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']


def ordn(n):
    if 11 <= n % 100 <= 13:
        return f'{n}th'
    return f'{n}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


def date_s(d, style=None):
    style = style or pick(['dmy-', 'dmy/', 'dmy.', 'd mon y', 'd-mon-y',
                           'D-MON-Y', 'd month y', 'month d, y', 'mon d, y',
                           'iso', 'ord', 'dmy2-', 'dmy2/', 'D-MON-YY', 'wd',
                           'd mon y', 'dmy/', 'd-mon-y'])
    y, yy, m, dd = d.year, d.year % 100, d.month, d.day
    return {
        'dmy-': f'{dd:02d}-{m:02d}-{y}',
        'dmy/': f'{dd:02d}/{m:02d}/{y}',
        'dmy.': f'{dd:02d}.{m:02d}.{y}',
        'd mon y': f'{dd} {MON[m-1]} {y}',
        'd-mon-y': f'{dd:02d}-{MON[m-1]}-{y}',
        'D-MON-Y': f'{dd:02d}-{MON[m-1].upper()}-{y}',
        'd month y': f'{dd} {MONTH[m-1]} {y}',
        'month d, y': f'{MONTH[m-1]} {dd}, {y}',
        'mon d, y': f'{MON[m-1]} {dd}, {y}',
        'iso': f'{y}-{m:02d}-{dd:02d}',
        'ord': f'{ordn(dd)} {MONTH[m-1]} {y}',
        'dmy2-': f'{dd:02d}-{m:02d}-{yy:02d}',
        'dmy2/': f'{dd:02d}/{m:02d}/{yy:02d}',
        'D-MON-YY': f'{dd:02d}-{MON[m-1].upper()}-{yy:02d}',
        'wd': f'{WD[d.weekday()]}, {dd:02d} {MON[m-1]} {y}',
        'DMONYY': f'{dd:02d}{MON[m-1].upper()}{yy:02d}',
        'DMONYYYY': f'{dd:02d}{MON[m-1].upper()}{y}',
    }[style]


def iso(d):
    return d.isoformat() if d else None


def recv(d, hour=None):
    h = hour if hour is not None else rng.randint(6, 22)
    tz = pick(['+05:30', '+04:00', '+00:00'])
    return f'{d.isoformat()}T{h:02d}:{rng.randint(0, 59):02d}:00{tz}'


# --------------------------------------------------------------- people
FIRST = ['Aarav', 'Meera', 'Kiran', 'Fatima', 'Omar', 'Priya', 'Rahul',
         'Anjali', 'Joseph', 'Neha', 'Imran', 'Deepa', 'Sanjay', 'Leena',
         'Arjun', 'Noura', 'Vikram', 'Sneha', 'Thomas', 'Ayesha', 'Ravi',
         'Divya', 'Faisal', 'Lakshmi', 'Hari', 'Mariam', 'Nikhil', 'Shreya',
         'Anil', 'Reem', 'Suresh', 'Kavya', 'George', 'Zainab', 'Manoj']
LAST = ['Varghese', 'Nair', 'Sharma', 'Rao', 'Khan', 'Menon', 'Iyer',
        'Gupta', 'Pillai', 'Hegde', 'Al Mansoori', 'Fernandes', 'Kulkarni',
        'Reddy', 'Shetty', 'Qureshi', 'Das', 'Mathew', 'Joshi', 'Al Hashimi',
        'Kurian', 'Bhat', 'Chopra', 'Siddiqui', 'Thampi']


def person():
    return pick(FIRST), pick(LAST)


def digits(n):
    return ''.join(str(rng.randint(0, 9)) for _ in range(n))


def nz_digits(n):
    return str(rng.randint(1, 9)) + digits(n - 1)


def alnum(n):
    return ''.join(pick('ABCDEFGHJKLMNPQRSTUVWXYZ0123456789') for _ in range(n))


def plate(region):
    if region == 'IN':
        return (f"{pick(['MH', 'KA', 'KL', 'DL', 'TN', 'TS', 'GJ'])} "
                f"{rng.randint(1, 50):02d} {alnum(2)} {nz_digits(4)}")
    return f"{pick(['Dubai', 'Abu Dhabi', 'Sharjah'])} {pick('ABCDEFGHIJKLMNOPQRS')} {nz_digits(5)}"


def fake_user_mail(first, last):
    return f'{first.lower()}.{last.split()[-1].lower()}{rng.randint(1, 99)}@{pick(["gmail.com", "outlook.com", "yahoo.co.in", "icloud.com"])}'


# --------------------------------------------------------------- insurers
def I(names, aliases, domain, sms):
    return {'names': names, 'aliases': aliases, 'domain': domain, 'sms': sms}


GEN_IN = [
    I(['HDFC ERGO General Insurance Company Ltd', 'HDFC ERGO',
       'HDFC ERGO General Insurance'], ['hdfc ergo'], 'hdfcergo.com',
      ['HDFCER', 'HDFCGI']),
    I(['ICICI Lombard General Insurance', 'ICICI Lombard', 'ICICI LOMBARD GIC LTD'],
      ['icici lombard'], 'icicilombard.com', ['ICICIL', 'ILGICL']),
    I(['Bajaj Allianz General Insurance', 'Bajaj Allianz'],
      ['bajaj allianz', 'bajaj general'], 'bajajallianz.co.in',
      ['BAJAJA', 'BJAZGI']),
    I(['Tata AIG General Insurance Company Limited', 'TATA AIG', 'Tata AIG'],
      ['tata aig'], 'tataaig.com', ['TATAIG']),
    I(['The New India Assurance Co. Ltd.', 'New India Assurance'],
      ['new india assurance', 'new india'], 'newindia.co.in', ['NIACLH']),
    I(['United India Insurance Company Limited', 'United India Insurance'],
      ['united india'], 'uiic.co.in', ['UIICHO']),
    I(['Go Digit General Insurance Ltd', 'Digit Insurance', 'Go Digit'],
      ['digit', 'go digit'], 'godigit.com', ['GODIGT']),
    I(['ACKO General Insurance', 'Acko'], ['acko'], 'acko.com', ['ACKOIN']),
    I(['SBI General Insurance Company Limited', 'SBI General'],
      ['sbi general'], 'sbigeneral.in', ['SBIGEN']),
    I(['Reliance General Insurance Company Limited', 'Reliance General Insurance'],
      ['reliance general'], 'reliancegeneral.co.in', ['RELGEN']),
    I(['Future Generali India Insurance Company Ltd.', 'Future Generali'],
      ['future generali'], 'fgiinsurance.in', ['FGIICL']),
    I(['IFFCO-TOKIO General Insurance', 'IFFCO Tokio'],
      ['iffco tokio', 'iffco-tokio'], 'iffcotokio.co.in', ['IFFCOT']),
    I(['Cholamandalam MS General Insurance', 'Chola MS'],
      ['chola ms', 'cholamandalam ms', 'cholamandalam'], 'cholainsurance.com',
      ['CHOLAM']),
    I(['Royal Sundaram General Insurance Co. Limited', 'Royal Sundaram'],
      ['royal sundaram'], 'royalsundaram.in', ['RSGIPL']),
    I(['Zuno General Insurance', 'ZUNO'], ['zuno'], 'hizuno.com', ['ZUNOGI']),
    I(['The Oriental Insurance Company Ltd', 'Oriental Insurance'],
      ['oriental insurance', 'oriental'], 'orientalinsurance.org.in',
      ['OICLHO']),
    I(['National Insurance Company Limited', 'National Insurance Co.'],
      ['national insurance'], 'nationalinsurance.nic.co.in', ['NICLHO']),
]
HEALTH_IN = [
    I(['Star Health and Allied Insurance Co. Ltd.', 'Star Health',
       'STAR HEALTH INSURANCE'], ['star health'], 'starhealth.in',
      ['STARHL', 'STARHI']),
    I(['Niva Bupa Health Insurance Company Limited', 'Niva Bupa'],
      ['niva bupa', 'niva'], 'nivabupa.com', ['NIVABP']),
    I(['Care Health Insurance Ltd', 'Care Health Insurance'], ['care health'],
      'careinsurance.com', ['CAREHI']),
    I(['Aditya Birla Health Insurance Co. Limited', 'Aditya Birla Health Insurance'],
      ['aditya birla health', 'abhi'], 'adityabirlacapital.com', ['ABHICL']),
    I(['ManipalCigna Health Insurance Company Limited', 'ManipalCigna'],
      ['manipalcigna', 'manipal cigna'], 'manipalcigna.com', ['MCIGNA']),
]
LIFE_IN = [
    I(['Life Insurance Corporation of India', 'LIC of India', 'LIC'],
      ['lic', 'life insurance corporation'], 'licindia.com', ['LICIND', 'LICHOM']),
    I(['HDFC Life Insurance Company Limited', 'HDFC Life'], ['hdfc life'],
      'hdfclife.com', ['HDFCLI']),
    I(['ICICI Prudential Life Insurance', 'ICICI Prudential Life',
       'ICICI Pru Life'], ['icici prudential', 'icici pru'], 'iciciprulife.com',
      ['IPRULI']),
    I(['SBI Life Insurance Co. Ltd.', 'SBI Life'], ['sbi life'],
      'sbilife.co.in', ['SBILIF']),
    I(['Axis Max Life Insurance Limited', 'Axis Max Life', 'Max Life'],
      ['max life', 'axis max life'], 'axismaxlife.com', ['MAXLIF']),
    I(['Tata AIA Life Insurance Company Limited', 'Tata AIA Life', 'Tata AIA'],
      ['tata aia'], 'tataaia.com', ['TATAIA']),
    I(['Bajaj Allianz Life Insurance', 'Bajaj Allianz Life'],
      ['bajaj allianz life', 'bajaj life', 'bajaj allianz'], 'bajajallianzlife.com',
      ['BALICL']),
    I(['Kotak Mahindra Life Insurance Company Ltd.', 'Kotak Life'],
      ['kotak life', 'kotak mahindra life'], 'kotaklife.com', ['KLIFEI']),
    I(['PNB MetLife India Insurance Company Limited', 'PNB MetLife'],
      ['pnb metlife'], 'pnbmetlife.com', ['PNBMET']),
    I(['Aditya Birla Sun Life Insurance Company Limited', 'ABSLI'],
      ['aditya birla sun life', 'absli'], 'adityabirlacapital.com', ['ABSLIC']),
    I(['Canara HSBC Life Insurance Company Limited', 'Canara HSBC Life'],
      ['canara hsbc'], 'canarahsbclife.com', ['CHLIFE']),
    I(['Bandhan Life Insurance Limited', 'Bandhan Life'], ['bandhan life'],
      'bandhanlife.com', ['BANDLI']),
]
GEN_AE = [
    I(['Orient Insurance PJSC', 'Orient Insurance'], ['orient insurance', 'orient'],
      'insuranceuae.com', ['ORIENT']),
    I(['Sukoon Insurance PJSC', 'Sukoon'], ['sukoon'], 'sukoon.com', ['Sukoon']),
    I(['GIG Gulf', 'Gulf Insurance Group (Gulf)'], ['gig gulf', 'gig',
                                                  'gulf insurance group'],
      'gig-gulf.com', ['GIGGulf']),
    I(['Abu Dhabi National Insurance Company', 'ADNIC'],
      ['adnic', 'abu dhabi national insurance'], 'adnic.ae', ['ADNIC']),
    I(['Daman National Health Insurance', 'Daman'], ['daman'], 'damanhealth.ae',
      ['DAMAN']),
    I(['Dubai Insurance Company PSC', 'Dubai Insurance'], ['dubai insurance'],
      'dubins.ae', ['DubaiIns']),
    I(['Al Ain Ahlia Insurance Company', 'Al Ain Ahlia'], ['al ain ahlia'],
      'alainahlia.com', ['AAAIC']),
    I(['Emirates Insurance Company', 'Emirates Insurance'],
      ['emirates insurance'], 'eminsco.com', ['EmiratesIn']),
    I(['Fidelity United Insurance', 'Fidelity United'], ['fidelity united'],
      'fidelityunited.ae', ['FidelityUn']),
    I(['Liva Insurance', 'LIVA'], ['liva'], 'livainsurance.ae', ['LIVA']),
    I(['Dubai National Insurance & Reinsurance', 'Dubai National Insurance'],
      ['dubai national insurance'], 'dni.ae', ['DNIRC']),
    I(['Union Insurance Company', 'Union Insurance'], ['union insurance'],
      'unioninsuranceuae.com', ['UnionIns']),
]
TAKAFUL_AE = [
    I(['Salama Islamic Arab Insurance Company', 'SALAMA'], ['salama'],
      'salama.ae', ['SALAMA']),
    I(['Takaful Emarat Insurance PSC', 'Takaful Emarat'], ['takaful emarat'],
      'takafulemarat.com', ['TKFEmarat']),
    I(['Abu Dhabi National Takaful Co.', 'Abu Dhabi National Takaful'],
      ['abu dhabi national takaful', 'adntc'], 'takaful.ae', ['ADNTC']),
    I(['Methaq Takaful Insurance Company', 'Methaq Takaful'], ['methaq'],
      'methaq.ae', ['Methaq']),
    I(['Sukoon Takaful PJSC', 'Sukoon Takaful'], ['sukoon takaful', 'sukoon'],
      'sukoontakaful.com', ['SukoonTkf']),
]
LIFE_AE = [
    I(['MetLife Gulf', 'MetLife'], ['metlife'], 'metlife.ae', ['MetLife']),
    I(['Zurich International Life Limited', 'Zurich International Life'],
      ['zurich'], 'zurich.ae', ['Zurich']),
    I(['Friends Provident International', 'FPI'], ['friends provident', 'fpi'],
      'fpinternational.ae', ['FPI']),
    I(['Sukoon Insurance PJSC', 'Sukoon'], ['sukoon'], 'sukoon.com', ['Sukoon']),
]

BROKER = {'IN': [('Policybazaar', 'policybazaar.com'), ('Coverfox', 'coverfox.com'),
                 ('Ditto Insurance', 'joinditto.in'), ('Turtlemint', 'turtlemint.com'),
                 ('InsuranceDekho', 'insurancedekho.com'), ('RenewBuy', 'renewbuy.com')],
          'AE': [('Policybazaar.ae', 'policybazaar.ae'),
                 ('InsuranceMarket.ae', 'insurancemarket.ae'),
                 ('Yallacompare', 'yallacompare.com'), ('Aqeed', 'aqeed.com')]}
BANCA = {'IN': [('HDFC Bank', 'hdfcbank.net'), ('ICICI Bank', 'icicibank.com'),
                ('Axis Bank', 'axisbank.com'), ('State Bank of India', 'sbi.co.in'),
                ('Kotak Mahindra Bank', 'kotak.com')],
         'AE': [('Emirates NBD', 'emiratesnbd.com'), ('Mashreq', 'mashreq.com'),
                ('ADCB', 'adcb.com'), ('First Abu Dhabi Bank', 'bankfab.com'),
                ('RAKBANK', 'rakbank.ae')]}
TPA = {'IN': [('Medi Assist', 'mediassist.in'),
              ('MDIndia Health Insurance TPA', 'mdindia.com'),
              ('Paramount Health Services & Insurance TPA', 'paramounttpa.com'),
              ('Vidal Health TPA', 'vidalhealthtpa.com'),
              ('Health India Insurance TPA', 'healthindiatpa.com')],
       'AE': [('NEXtCARE', 'nextcarehealth.com'), ('NAS Neuron', 'nas.ae'),
              ('Mednet UAE', 'mednet-uae.com'), ('Inayah TPA', 'inayah.ae')]}

# line: (region, policy_kind, alt, words, insurer pool, si range, premium range, currency)
LINES = {
    'health': ('IN', 'health', None,
               ['health insurance policy', 'health insurance', 'mediclaim policy',
                'family floater health plan', 'individual health cover'],
               'health_in'),
    'group_health': ('IN', 'health', None,
                     ['group health insurance', 'group mediclaim policy',
                      'employee group medical cover'], 'gen_in'),
    'ci': ('IN', 'health', 'other', ['critical illness policy',
                                     'critical illness cover'], 'health_in'),
    'pa': ('IN', 'other', 'health', ['personal accident policy',
                                     'personal accident cover'], 'gen_in'),
    'motor': ('IN', 'motor', None, ['private car package policy',
                                    'comprehensive motor insurance',
                                    'car insurance policy', 'motor insurance'],
              'gen_in'),
    'twowheeler': ('IN', 'motor', None, ['two wheeler package policy',
                                         'bike insurance policy',
                                         'two-wheeler insurance'], 'gen_in'),
    'term': ('IN', 'life_term', None, ['term insurance plan', 'term life policy',
                                       'term plan'], 'life_in'),
    'ulip': ('IN', 'life_savings', None, ['unit linked insurance plan',
                                          'ULIP policy', 'unit-linked plan'],
             'life_in'),
    'endow': ('IN', 'life_savings', None, ['endowment plan',
                                           'guaranteed savings plan',
                                           'money back policy'], 'life_in'),
    'travel': ('IN', 'travel', None, ['overseas travel insurance',
                                      'international travel policy',
                                      'Schengen travel insurance',
                                      'travel insurance'], 'gen_in'),
    'home': ('IN', 'home', None, ['home insurance policy', 'householder policy',
                                  'home contents insurance',
                                  'Bharat Griha Raksha policy'], 'gen_in'),
    'cyber': ('IN', 'other', None, ['cyber insurance policy',
                                    'personal cyber cover'], 'gen_in'),
    'pet': ('IN', 'other', None, ['pet insurance policy', 'pet dog insurance'],
            'gen_in'),
    'uae_health': ('AE', 'health', None, ['health insurance', 'medical insurance',
                                          'Enhanced Benefits medical plan',
                                          'DHA basic medical insurance'], 'gen_ae'),
    'med_takaful': ('AE', 'health', None, ['medical takaful plan',
                                           'health takaful'], 'tak_ae'),
    'fam_takaful': ('AE', 'life_term', 'life_savings',
                    ['family takaful plan', 'family takaful protection'], 'tak_ae'),
    'uae_motor': ('AE', 'motor', None, ['comprehensive motor insurance',
                                        'car insurance', 'motor insurance'],
                  'gen_ae'),
    'motor_takaful': ('AE', 'motor', None, ['motor takaful',
                                            'comprehensive motor takaful'],
                      'tak_ae'),
    'uae_life': ('AE', 'life_term', None, ['term life insurance',
                                           'term life cover'], 'life_ae'),
    'uae_home': ('AE', 'home', None, ['home insurance', 'home contents insurance'],
                 'gen_ae'),
    'uae_travel': ('AE', 'travel', None, ['travel insurance',
                                          'annual multi-trip travel insurance'],
                   'gen_ae'),
}
POOLS = {'health_in': HEALTH_IN + GEN_IN[:6], 'gen_in': GEN_IN, 'life_in': LIFE_IN,
         'gen_ae': GEN_AE, 'tak_ae': TAKAFUL_AE, 'life_ae': LIFE_AE}

KIND_LINES = {
    'renewal_due': ['health', 'health', 'ci', 'pa', 'motor', 'twowheeler', 'term',
                    'ulip', 'endow', 'home', 'cyber', 'pet', 'uae_health',
                    'uae_motor', 'motor_takaful', 'med_takaful', 'uae_life',
                    'fam_takaful', 'uae_home', 'uae_travel', 'motor', 'uae_motor'],
    'premium_paid': ['health', 'term', 'ulip', 'endow', 'motor', 'twowheeler', 'ci',
                     'home', 'pet', 'uae_health', 'uae_motor', 'med_takaful',
                     'uae_life', 'fam_takaful', 'motor_takaful', 'uae_home',
                     'term', 'endow'],
    'policy_issued': ['health', 'group_health', 'ci', 'pa', 'motor', 'twowheeler',
                      'term', 'ulip', 'travel', 'travel', 'home', 'cyber', 'pet',
                      'uae_health', 'uae_motor', 'motor_takaful', 'med_takaful',
                      'uae_life', 'fam_takaful', 'uae_home', 'uae_travel'],
    'claim_update': ['health', 'health', 'group_health', 'group_health', 'ci',
                     'pa', 'motor', 'twowheeler', 'travel', 'home', 'pet', 'cyber',
                     'term', 'uae_health', 'uae_health', 'med_takaful',
                     'uae_motor', 'motor_takaful', 'uae_travel', 'uae_home'],
    'policy_ended': ['ulip', 'endow', 'term', 'health', 'motor', 'twowheeler',
                     'travel', 'home', 'cyber', 'endow', 'uae_life',
                     'fam_takaful', 'uae_motor', 'uae_health', 'uae_home',
                     'motor_takaful'],
}


def si_prem(line):
    """(sum insured minor, si currency, premium minor, premium currency)."""
    def r(lo, hi, step=1):
        return rng.randrange(lo, hi + 1, step)

    def paise():
        return rng.choice([0, 0, 0, rng.randint(1, 99)])
    if line in ('health', 'ci'):
        si = pick([300000, 500000, 750000, 1000000, 1500000, 2000000, 2500000,
                   5000000, 10000000]) * 100
        return si, 'INR', r(7000, 62000) * 100 + paise(), 'INR'
    if line == 'group_health':
        return pick([300000, 500000, 700000, 1000000]) * 100, 'INR', r(9000, 45000) * 100, 'INR'
    if line == 'pa':
        return pick([1000000, 2500000, 5000000]) * 100, 'INR', r(900, 6000) * 100 + paise(), 'INR'
    if line == 'motor':
        return r(250000, 1800000, 500) * 100, 'INR', r(6000, 42000) * 100 + paise(), 'INR'
    if line == 'twowheeler':
        return r(40000, 220000, 100) * 100, 'INR', r(900, 4500) * 100 + paise(), 'INR'
    if line == 'term':
        return pick([5000000, 7500000, 10000000, 15000000, 20000000]) * 100, 'INR', r(7000, 42000) * 100 + paise(), 'INR'
    if line in ('ulip', 'endow'):
        return pick([500000, 1000000, 1200000, 2000000, 2500000]) * 100, 'INR', r(24000, 200000, 500) * 100, 'INR'
    if line == 'travel':
        cur = pick(['USD', 'USD', 'EUR'])
        return pick([50000, 100000, 250000, 500000]) * 100, cur, r(450, 9500) * 100 + paise(), 'INR'
    if line == 'home':
        return pick([1000000, 2500000, 5000000, 7500000]) * 100, 'INR', r(1200, 9000) * 100 + paise(), 'INR'
    if line == 'cyber':
        return pick([100000, 200000, 500000]) * 100, 'INR', r(500, 3500) * 100 + paise(), 'INR'
    if line == 'pet':
        return pick([25000, 50000, 100000]) * 100, 'INR', r(1500, 9000) * 100 + paise(), 'INR'
    if line in ('uae_health', 'med_takaful'):
        return pick([150000, 500000, 1000000, 2000000, 5000000]) * 100, 'AED', r(700, 16000) * 100 + paise(), 'AED'
    if line in ('uae_motor', 'motor_takaful'):
        return r(28000, 360000, 500) * 100, 'AED', r(850, 6500) * 100 + paise(), 'AED'
    if line in ('uae_life', 'fam_takaful'):
        cur = pick(['AED', 'AED', 'USD'])
        return pick([500000, 1000000, 1500000, 2000000, 5000000]) * 100, cur, r(1400, 14000) * 100 + paise(), cur
    if line == 'uae_home':
        return pick([50000, 100000, 250000, 500000]) * 100, 'AED', r(280, 2200) * 100 + paise(), 'AED'
    if line == 'uae_travel':
        cur = pick(['USD', 'AED', 'EUR'])
        return pick([50000, 100000, 250000]) * 100, cur, r(90, 900) * 100 + paise(), 'AED'
    raise ValueError(line)


def policy_no(region, line=''):
    if region == 'IN':
        s = pick(['g', 'p', 'og', 'lic', 'd10', 'd8', 'c', 'd16', 'h'])
        return {
            'g': f'{nz_digits(4)} {digits(4)} {digits(4)} {digits(4)} {digits(3)}',
            'p': f'P/{nz_digits(6)}/01/{pick(["2025", "2026"])}/{digits(6)}',
            'og': f'OG-{pick(["26", "27"])}-{nz_digits(4)}-{digits(4)}-{digits(8)}',
            'lic': nz_digits(9),
            'd10': nz_digits(10),
            'd8': nz_digits(8),
            'c': f'C{nz_digits(9)}',
            'd16': nz_digits(16),
            'h': f'{pick("HDK")}{nz_digits(7)}',
        }[s]
    if 'motor' in line:
        s = pick(['p', 'mot', 'p26', 'tkf' if 'takaful' in line else 'p'])
    elif 'health' in line or 'med' in line:
        s = pick(['p', 'hc', 'p26', 'tkf' if 'takaful' in line else 'hc'])
    elif 'life' in line or 'fam' in line:
        s = pick(['l', 'p', 'tkf' if 'takaful' in line else 'l'])
    else:
        s = pick(['p', 'p26'])
    kindcode = 'MOT' if 'motor' in line else 'HLT' if ('health' in line or 'med' in line) else 'HOM' if 'home' in line else 'TRV'
    tkfcode = 'MTR' if 'motor' in line else 'MED' if 'med' in line else 'FAM'
    return {
        'p': f'P/{rng.randint(1, 30):02d}/2026/{nz_digits(5)}',
        'mot': f'MOT/{pick(["DXB", "AUH", "SHJ"])}/2026/{digits(6)}',
        'hc': f'HC-{rng.randint(1, 20):02d}-2026-{digits(8)}',
        'tkf': f'TKF/{tkfcode}/26/{digits(6)}',
        'l': f'AE-L-{nz_digits(7)}',
        'p26': f'P26-{kindcode}-{nz_digits(7)}',
    }[s]


def last4_of(s):
    a = ''.join(c for c in s if c.isalnum())
    return a[-4:].upper()


def masked(pn):
    l4 = last4_of(pn)
    return pick([f'XXXXXX{l4}', f'****{l4}', f'xxxx{l4}', f'XXXX-XXXX-{l4}',
                 f'**** **** {l4}'])


class Doc:
    """Collects the exact strings printed for each labelled field."""

    def __init__(self):
        self.ev = {}

    def put(self, field, s):
        self.ev.setdefault(field, s)
        return s


NOISE_IN = [
    'IRDAI Registration No. {r} | CIN: U{c}MH20{y}PLC{d}',
    'Insurance is the subject matter of solicitation.',
    'Beware of spurious phone calls and fictitious/fraudulent offers. IRDAI is not involved in activities like selling insurance policies.',
    'This is a system generated e-mail. Please do not reply to this e-mail.',
    'Toll free: 1800 {t} {u} (8 AM to 8 PM, all days)',
    'GSTIN: 27AA{g}1Z{z}',
    'Trade logo displayed above belongs to the respective owner and is used under licence.',
    'To unsubscribe from promotional mails, click here.',
    'Download our app: Google Play | App Store',
    'Registered office: {a}, Mumbai 400 0{p}.',
]
NOISE_AE = [
    'Licensed by the Central Bank of the UAE. Registration No. {r}.',
    'Call us 24/7 on 800 {u} or +971 4 {t} {u}.',
    'This e-mail and any attachments are confidential and intended solely for the addressee.',
    'Please do not reply to this automated message.',
    'Follow us on Instagram | LinkedIn | X',
    'Head office: {a}, Dubai, United Arab Emirates. P.O. Box {p}{u}.',
    'TRN: 100{t}{u}{u}003',
]
STREETS = ['Lodha Excelus, Mahalaxmi', 'Sector 21, Level 4', 'Business Bay Tower B',
           'Al Wasl Road, Jumeirah', 'Kanakia Wall Street, Andheri East',
           'Tower 3, One Central', 'Infopark Phase 2, Kakkanad']


NOISE_BANK_IN = [
    'Deposits are insured by DICGC up to Rs 5 lakh per depositor per bank.',
    'Never share your OTP, PIN or CVV with anyone. The bank never asks for these details.',
    'This is a system generated e-mail. Please do not reply to this e-mail.',
    'Toll free: 1800 {t} {u} (24x7)',
    'CIN: L{c}MH19{y}PLC{d}',
    'To unsubscribe from promotional mails, click here.',
    'Registered office: {a}, Mumbai 400 0{p}.',
]
NOISE_BANK_AE = [
    'Regulated by the Central Bank of the UAE.',
    'Never share your card details, OTP or online banking password with anyone.',
    'Call us 24/7 on 600 54 {u} or +971 4 {t} {u}.',
    'Please do not reply to this automated message.',
    'Head office: {a}, Dubai, United Arab Emirates. P.O. Box {p}{u}.',
]
NOISE_NEUTRAL = ['You are receiving this e-mail because you have an account with us.',
                 'Unsubscribe | Privacy policy | Contact us', 'Please do not reply to this e-mail.',
                 '© 2026 All rights reserved.']


def noise_lines(region, n, kind='ins'):
    pool = {'ins': NOISE_IN if region == 'IN' else NOISE_AE,
            'bank': NOISE_BANK_IN if region == 'IN' else NOISE_BANK_AE,
            'neutral': NOISE_NEUTRAL}[kind]
    out = []
    for t in rng.sample(pool, k=min(n, len(pool))):
        out.append(t.format(r=rng.randint(100, 199), c=digits(5), y=rng.randint(10, 20),
                            d=digits(6), t=digits(3), u=digits(4), g=alnum(6),
                            z=alnum(1), a=pick(STREETS), p=digits(2)))
    return out


# language bits (never carry a label on their own unless the value also
# appears in English elsewhere, except where the evidence string is placed
# in them deliberately)
HINDI = ['कृपया समय पर भुगतान करें।', 'अधिक जानकारी के लिए हमारे टोल फ्री नंबर पर कॉल करें।',
         'आपकी पॉलिसी से जुड़ी जानकारी नीचे दी गई है।', 'धन्यवाद।',
         'यह एक स्वचालित संदेश है।']
ARABIC = ['عزيزي العميل،', 'شكراً لاختياركم خدماتنا.', 'للاستفسار يرجى الاتصال بنا.',
          'هذه رسالة آلية، يرجى عدم الرد عليها.', 'تفاصيل الوثيقة أدناه.']
MALAYALAM = ['പ്രിയ ഉപഭോക്താവേ,', 'കൂടുതൽ വിവരങ്ങൾക്ക് ഞങ്ങളെ ബന്ധപ്പെടുക.',
             'നന്ദി.', 'വിശദാംശങ്ങൾ താഴെ നൽകിയിരിക്കുന്നു.']
KANNADA = ['ಆತ್ಮೀಯ ಗ್ರಾಹಕರೇ,', 'ಹೆಚ್ಚಿನ ಮಾಹಿತಿಗಾಗಿ ನಮ್ಮನ್ನು ಸಂಪರ್ಕಿಸಿ.', 'ಧನ್ಯವಾದಗಳು.',
           'ವಿವರಗಳು ಕೆಳಗಿವೆ.']
LANGS = {'hindi': HINDI, 'arabic': ARABIC, 'malayalam': MALAYALAM, 'kannada': KANNADA,
         'hindi_g': HINDI[1:], 'arabic_g': ARABIC, 'malayalam_g': MALAYALAM, 'kannada_g': KANNADA}


# --------------------------------------------------------------- renderers
def rows_plain(rows):
    style = pick(['colon', 'aligned', 'pipe', 'dash', 'tab', 'twocol', 'caps'])
    if style == 'colon':
        return [f'{k}: {v}' for k, v in rows]
    if style == 'aligned':
        w = max(len(k) for k, _ in rows) + 2
        return [f'{k.ljust(w)}: {v}' for k, v in rows]
    if style == 'pipe':
        return ['| Particulars | Details |', '|---|---|'] + [f'| {k} | {v} |' for k, v in rows]
    if style == 'dash':
        return [f'- {k} - {v}' for k, v in rows]
    if style == 'tab':
        return [f'{k}\t{v}' for k, v in rows]
    if style == 'caps':
        return [f'{k.upper()} : {v}' for k, v in rows]
    out = []
    for i in range(0, len(rows), 2):
        a = rows[i]
        line = f'{a[0]:<22}: {a[1]}'
        if i + 1 < len(rows):
            b = rows[i + 1]
            line = f'{line:<52}{b[0]}: {b[1]}'
        out.append(line)
    return out


def ent(s):
    """HTML escape plus a few entity habits of real mail."""
    e = html.escape(s, quote=False)
    if chance(0.5):
        e = e.replace('₹', pick(['&#8377;', '&#x20B9;', '&#x20b9;']))
    if chance(0.4):
        for cur in ('Rs. ', 'AED ', 'INR ', 'USD '):
            e = e.replace(cur, cur.strip() + '&nbsp;')
    return e


def html_doc(title, paras, rows, foot, brand):
    css = pick(['font-family:Arial,sans-serif;font-size:14px;color:#333',
                'font-family:Helvetica;font-size:13px',
                "font-family:'Segoe UI',Tahoma;color:#222"])
    pre = (f'<div style="display:none;max-height:0;overflow:hidden">{ent(paras[0][:70])}</div>'
           if chance(0.5) else '')
    head = (f'<table width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" '
            f'style="background:#{pick(["003366", "e31837", "0a7c3e", "5a2d82"])};padding:12px">'
            f'<img src="https://cdn.example.com/logo.png" alt="{html.escape(brand)}" height="32"></td></tr></table>')
    body = ''.join(f'<p style="margin:0 0 12px">{ent(p)}</p>' for p in paras)
    if rows:
        if chance(0.5):
            trs = ''.join(f'<tr><td style="padding:6px;border:1px solid #ddd">{ent(k)}</td>'
                          f'<td style="padding:6px;border:1px solid #ddd"><b>{ent(v)}</b></td></tr>'
                          for k, v in rows)
            tbl = f'<table style="border-collapse:collapse;width:100%">{trs}</table>'
        else:
            ths = ''.join(f'<th style="background:#f2f2f2;padding:4px">{ent(k)}</th>' for k, _ in rows)
            tds = ''.join(f'<td style="padding:4px">{ent(v)}</td>' for _, v in rows)
            tbl = f'<table border="1" cellspacing="0"><thead><tr>{ths}</tr></thead><tbody><tr>{tds}</tr></tbody></table>'
        body += tbl
    footer = ''.join(f'<p style="font-size:11px;color:#888">{ent(f)}</p>' for f in foot)
    px = '<img src="https://t.example.com/o.gif?u=8f2a" width="1" height="1" alt="">'
    return (f'<!DOCTYPE html><html><head><meta charset="utf-8"><title>{html.escape(title)}</title></head>'
            f'<body style="{css}">{pre}{head}<div style="padding:16px">{body}</div>{footer}{px}</body></html>')


def pdf_text(header_lines, title, rows, paras, foot):
    w = pick([78, 90, 100])
    out = [l.center(w).rstrip() for l in header_lines]
    out += ['', title.upper().center(w).rstrip(), '']
    if chance(0.5):
        for i in range(0, len(rows), 2):
            a = rows[i]
            s = f'{a[0]:<26}{a[1]}'
            if i + 1 < len(rows):
                b = rows[i + 1]
                s = f'{s:<{w // 2 + 4}}{b[0]:<22}{b[1]}'
            out.append(s)
    else:
        for k, v in rows:
            out.append(f'{k:<34}{v}')
    out.append('')
    out += paras
    out += [''] + foot + ['', f'Page 1 of {rng.randint(1, 4)}'.rjust(w)]
    return '\n'.join(out)


def wrap_email(region, channel, d, brand, subject, greeting, paras, rows, closing,
               langs=(), extra_foot=0, title=None, header_lines=None, noise='ins'):
    foot = noise_lines(region, rng.randint(1, 3) + extra_foot, noise)
    for lg in langs:
        lg = lg + '_g' if noise != 'ins' else lg
        paras = paras[:]
        paras.insert(rng.randint(0, len(paras)), pick(LANGS[lg]))
        if chance(0.5):
            paras.append(pick(LANGS[lg]))
    if channel == 'email_html':
        allp = ([greeting] if greeting else []) + paras + closing
        return html_doc(subject, allp, rows, foot, brand)
    if channel == 'pdf_text':
        hl = header_lines or [brand, pick(STREETS)]
        return pdf_text(hl, title or subject, rows, paras + closing, foot)
    out = []
    if chance(0.3):
        out.append(pick(['View this e-mail in your browser', 'Having trouble viewing? Click here']))
        out.append('')
    if greeting:
        out += [greeting, '']
    for p in paras:
        out += [p, '']
    if rows:
        out += rows_plain(rows) + ['']
    out += closing + [''] + (['-' * rng.randint(20, 60)] if chance(0.5) else []) + foot
    return '\n'.join(out)


def forward(body, subject, orig_from, when, user):
    sep = pick(['---------- Forwarded message ---------',
                '-------- Original Message --------', 'Begin forwarded message:'])
    top = pick(['', 'FYI', 'Please check this', 'see below, can you add this to Pulse',
                'Forwarding for records.'])
    hdr = (f'{sep}\nFrom: {orig_from}\nDate: {when}\nSubject: {subject}\nTo: {user}\n')
    return f'{top}\n\n{hdr}\n{body}' if top else f'{hdr}\n{body}'


def reply_chain(body, user_name, user_mail, when, q):
    quoted = '\n'.join('> ' + l for l in q.split('\n'))
    return (f'{body}\n\nOn {when}, {user_name} <{user_mail}> wrote:\n{quoted}')


# =============================================================== insurance
SHORT_PK = {'health': 'health', 'group_health': 'group health', 'ci': 'critical illness',
            'pa': 'personal accident', 'motor': 'car', 'twowheeler': 'two wheeler',
            'term': 'term life', 'ulip': 'ULIP', 'endow': 'endowment',
            'travel': 'travel', 'home': 'home', 'cyber': 'cyber', 'pet': 'pet',
            'uae_health': 'medical', 'med_takaful': 'medical takaful',
            'fam_takaful': 'family takaful', 'uae_motor': 'motor',
            'motor_takaful': 'motor takaful', 'uae_life': 'term life',
            'uae_home': 'home', 'uae_travel': 'travel'}
HOSP = ['Sunrise Multispeciality Hospital', 'Lifeline Medical Centre', 'Shree Sai Hospital',
        'Green Valley Clinic', 'City Care Hospital', 'Al Safa Medical Centre',
        'Palm Jumeirah Clinic', 'Lakeshore Hospital', 'Al Raha Medical Center']
GARAGE = ['Speedway Motors', 'AutoHub Service Centre', 'Al Quoz Auto Works',
          'Prime Car Care', 'Highway Honda Service']


class F:
    """Field printers: every labelled value goes through one of these."""

    def __init__(self, c, d):
        self.c, self.d = c, d
        self.ds = pick(['dmy-', 'dmy/', 'd mon y', 'd-mon-y', 'D-MON-Y', 'd month y',
                        'month d, y', 'iso', 'ord', 'dmy2/', 'dmy.', 'mon d, y',
                        'D-MON-YY', 'wd'])
        self.mfmt = pick(CUR_FMT[c['cur']])
        self.cache = {}
        self.mask = chance(0.25)

    def _once(self, field, fn):
        if field not in self.cache:
            self.cache[field] = fn()
        return self.d.put(field, self.cache[field])

    def ins(self, name=None):
        return self.d.put('insurer', name or self.c['ins_name'])

    def pkw(self, w=None):
        return self.d.put('policy_kind', w or self.c['pkw'])

    def pn(self):
        return self._once('policy_last4',
                          lambda: masked(self.c['pn']) if self.mask else self.c['pn'])

    def date(self, field, value):
        st = self.ds if chance(0.8) else None
        return self._once(field, lambda: date_s(value, st))

    def ren(self):
        return self.date('renews_on', self.c['renews'])

    def start(self):
        return self.date('start_on', self.c['start'])

    def paid(self):
        return self.date('paid_on', self.c['paid'])

    def prem(self):
        c = self.c
        return self._once('premium_minor',
                          lambda: money(c['prem'], c['cur'], fmt=self.mfmt if chance(0.8) else None))

    def si(self):
        c = self.c
        return self._once('sum_insured_minor',
                          lambda: money(c['si'], c['sicur'], words=chance(0.4)))

    def claim(self):
        c = self.c
        return self._once('claim_amount_minor', lambda: money(c['claim_amt'], c['claim_cur']))

    def kind(self, phrase):
        return self.d.put('kind', phrase)

    def status(self, phrase):
        return self.d.put('claim_status', phrase)

    def reason(self, phrase):
        return self.d.put('end_reason', phrase)


REASON_LINES = {'surrendered': ['ulip', 'endow', 'fam_takaful', 'ulip', 'endow'],
                'lapsed': ['term', 'ulip', 'endow', 'uae_life', 'fam_takaful', 'term'],
                'cancelled': ['health', 'motor', 'twowheeler', 'travel', 'home', 'cyber', 'term',
                              'uae_motor', 'uae_health', 'uae_home', 'motor_takaful', 'pet'],
                None: ['motor', 'twowheeler', 'health', 'uae_motor', 'home', 'uae_health']}


def ins_ctx(kind, i, reason=None):
    line = KIND_LINES[kind][i % len(KIND_LINES[kind])] if chance(0.5) else pick(KIND_LINES[kind])
    if kind == 'policy_ended':
        line = pick(REASON_LINES[reason])
    region, pk, alt, words, pool = LINES[line]
    ins = pick(POOLS[pool])
    si, sicur, prem, cur = si_prem(line)
    first, last = person()
    c = dict(kind=kind, line=line, region=region, pk=pk, pk_alt=alt, pkw=pick(words),
             ins=ins, ins_name=pick(ins['names']), si=si, sicur=sicur, prem=prem,
             cur=cur, first=first, last=last, pn=policy_no(region, line),
             renews=None, start=None, paid=None)
    if kind == 'renewal_due':
        c['renews'] = between(D(2026, 10, 5), D(2027, 3, 28))
        c['recv'] = min(c['renews'] - dt.timedelta(days=rng.randint(1, 45)), D(2026, 12, 28))
    elif kind == 'premium_paid':
        c['paid'] = between(D(2026, 6, 15), D(2026, 12, 27))
        step = pick([365, 365, 365, 30, 91, 182]) if line in ('term', 'ulip', 'endow', 'uae_life', 'fam_takaful') else 365
        c['freq'] = {365: 'Yearly', 30: 'Monthly', 91: 'Quarterly', 182: 'Half-Yearly'}[step]
        nd = c['paid'] + dt.timedelta(days=step)
        c['renews'] = nd
        c['recv'] = c['paid'] + dt.timedelta(days=rng.randint(0, 1))
    elif kind == 'policy_issued':
        c['start'] = between(D(2026, 7, 20), D(2027, 1, 20))
        if line in ('travel', 'uae_travel') and line != 'uae_travel' or (line == 'uae_travel' and chance(0.5)):
            c['renews'] = c['start'] + dt.timedelta(days=rng.randint(6, 45))
        else:
            try:
                c['renews'] = c['start'].replace(year=c['start'].year + 1) - dt.timedelta(days=1)
            except ValueError:
                c['renews'] = c['start'] + dt.timedelta(days=364)
        c['recv'] = min(c['start'] - dt.timedelta(days=rng.randint(0, 5)), D(2026, 12, 28))
    else:
        c['event'] = between(D(2026, 7, 1), D(2026, 12, 26))
        c['recv'] = c['event'] + dt.timedelta(days=rng.randint(0, 1))
    return c


def claim_setup(c, status):
    line = c['line']
    ranges = {'health': (15000, 420000, 'INR'), 'group_health': (12000, 300000, 'INR'),
              'ci': (500000, 2500000, 'INR'), 'pa': (40000, 600000, 'INR'),
              'motor': (8000, 160000, 'INR'), 'twowheeler': (2500, 40000, 'INR'),
              'travel': (300, 9000, pick(['USD', 'EUR'])), 'home': (15000, 250000, 'INR'),
              'pet': (3000, 28000, 'INR'), 'cyber': (8000, 95000, 'INR'),
              'uae_health': (300, 28000, 'AED'), 'med_takaful': (250, 22000, 'AED'),
              'uae_motor': (1500, 32000, 'AED'), 'motor_takaful': (1500, 25000, 'AED'),
              'uae_travel': (200, 6000, pick(['USD', 'AED'])), 'uae_home': (800, 40000, 'AED')}
    if line == 'term':
        claimed = c['si']
        cur = 'INR'
    else:
        lo, hi, cur = ranges[line]
        claimed = rng.randint(lo, hi) * 100 + pick([0, 0, rng.randint(1, 99)])
    approved = claimed if chance(0.35) else claimed - rng.randint(1, max(2, claimed // 500)) * 100
    c['claimed'], c['approved'], c['claim_cur'] = claimed, approved, cur
    c['claim_amt'] = approved if status in ('approved', 'paid') else claimed
    c['claim_no'] = pick([f'CLM/{2026}/{nz_digits(7)}', f'RR-{alnum(4)}-{nz_digits(8)}',
                          nz_digits(8), f'{pick("CR")}{nz_digits(10)}',
                          f'CL-{c["region"]}-{digits(6)}'])
    if c['region'] == 'IN' and c['line'] in ('health', 'group_health', 'ci', 'pa', 'travel'):
        c['tpa'] = pick(TPA['IN']) if chance(0.45) else None
    elif c['region'] == 'AE' and c['line'] in ('uae_health', 'med_takaful'):
        c['tpa'] = pick(TPA['AE']) if chance(0.5) else None
    else:
        c['tpa'] = None


def brand_short(c):
    n = c['ins']['names']
    return min(n, key=len)


def sender(c, route):
    ins = c['ins']
    if route == 'broker':
        b = c['broker']
        return f'{b[0]} <{pick(["care", "renewals", "noreply", "support"])}@{b[1]}>'
    if route == 'banca':
        b = c['banca']
        return f'{b[0]} Insurance <{pick(["insurance", "bancassurance", "alerts"])}@{b[1]}>'
    if route == 'tpa':
        t = c['tpa']
        return f'{t[0]} <{pick(["claims", "noreply", "intimation"])}@{t[1]}>'
    local = pick(['noreply', 'customercare', 'renewals', 'alerts', 'policy.services',
                  'donotreply', 'care', 'info', 'service'])
    if c['kind'] == 'claim_update':
        local = pick(['claims', 'claims.support', 'noreply', 'healthclaims'])
    return f'{brand_short(c)} <{local}@{ins["domain"]}>'


def greeting(c):
    return pick([f"Dear {c['first']} {c['last']},", 'Dear Customer,', f"Hi {c['first']},",
                 'Dear Sir/Madam,', 'Dear Policyholder,', f"Hello {c['first']},",
                 f"Dear Mr./Ms. {c['last']},", 'Dear Valued Customer,'])


def closing(c, route):
    who = {'broker': c.get('broker', ('',))[0], 'banca': c.get('banca', ('',))[0],
           'tpa': (c.get('tpa') or ('',))[0]}.get(route) or brand_short(c)
    return [pick(['Warm regards,', 'Regards,', 'Thanks & Regards,', 'Sincerely,',
                  'Best wishes,', 'Yours faithfully,']), f'Team {who}' if chance(0.5) else who]


def premium_word(c):
    return 'Contribution' if 'takaful' in c['line'] else 'Premium'


# ---- renewal due
def ins_renewal_email(c, f):
    v = rng.randrange(7)
    pw = premium_word(c)
    name = f"{c['first']} {c['last']}"
    if v == 0:
        subj = f"Renewal reminder: your {f.pkw()} expires on {f.ren()}"
        f.kind('Renewal reminder')
        paras = [f"We would like to remind you that your {c['pkw']} with {f.ins()} (Policy No. {f.pn()}) is due for renewal.",
                 'Renew before the expiry date to continue uninterrupted cover and keep your accumulated benefits.']
        rows = [('Policy Number', f.pn()), ('Proposer', name)]
        if chance(0.7):
            rows.append(('Sum Insured', f.si()))
        rows += [(f'Renewal {pw}', f.prem()), ('Expiry Date', f.ren())]
    elif v == 1:
        subj = f"{brand_short(c)}: {pw} due for policy {f.pn()}"
        paras = [f"This is a gentle reminder that the {f.kind('renewal premium')} of {f.prem()} for your {f.pkw()} {f.pn()} falls due on {f.ren()}.",
                 f"Please pay within the grace period to keep the policy in force. Policy issued by {f.ins()}."]
        rows = [('Policy No.', f.pn()), ('Life Assured' if c['pk'].startswith('life') else 'Insured', name),
                ('Mode', pick(['Yearly', 'Half-Yearly', 'Quarterly'])), ('Due Date', f.ren()),
                (f'{pw} Amount', f.prem())]
    elif v == 2:
        subj = pick(['Your policy is about to expire', "Don't let your cover lapse",
                     'Action required: renew your policy', 'Last few days to renew'])
        paras = [f"Your {f.pkw()} {f.kind('will expire on')} {f.ren()}.",
                 f"Insurer: {f.ins()}. Policy {f.pn()}.",
                 f"Renew today for {f.prem()} and stay protected."]
        if c['line'] in ('motor', 'twowheeler', 'uae_motor', 'motor_takaful'):
            paras.insert(1, f"Vehicle: {plate(c['region'])}. Driving without valid insurance is an offence.")
        rows = []
    elif v == 3:
        subj = f"Renewal Notice - {c['pkw'].title()}"
        f.pkw(c['pkw'].title())
        f.kind('Renewal Notice')
        paras = [f"Thank you for choosing {f.ins()}. Your policy details for renewal are given below.",
                 pick(['A No Claim Bonus has been applied to your renewal.',
                       'Your renewal premium includes applicable GST.',
                       'Port your existing waiting period benefits automatically on renewal.'])]
        rows = [('Policy/Certificate No.', f.pn()), ('Policy Expiry Date', f.ren())]
        if chance(0.6):
            rows.append(('Sum Insured' if c['region'] == 'IN' else 'Annual Limit', f.si()))
        if chance(0.35) and c['region'] == 'IN':
            last_year = c['prem'] - rng.randint(200, 3000) * 100
            rows.append(("Last year's premium", money(last_year, c['cur'], fmt=f.mfmt)))
        rows.append((f'Total Renewal {pw} (incl. GST)' if c['region'] == 'IN' else f'Renewal {pw} (incl. VAT)', f.prem()))
        rng.shuffle(rows)
    elif v == 4:
        subj = f"Your {SHORT_PK[c['line']]} insurance renewal is due"
        f.kind('renewal is due')
        paras = [f"Your {f.pkw()} from {f.ins()} is due for renewal on {f.ren()}.",
                 'You can renew in under 2 minutes on our app or website using UPI, cards or net banking.' if c['region'] == 'IN'
                 else 'Renew online in minutes using your Emirates ID.']
        rows = [('Policy', f.pn()), (pw, f.prem())]
    elif v == 5:
        subj = f"Reminder | Policy {f.pn()} | Due {f.ren()}"
        f.kind('Reminder')
        paras = [f"{f.ins()} wishes to remind you that the {pw.lower()} for the policy mentioned above is due.",
                 f"Amount payable: {f.prem()}.",
                 'Kindly ignore this message if the payment has already been made.']
        rows = []
    else:
        subj = pick(['Important: Renewal Information', 'Renew now and save', 'Policy renewal'])
        f.kind('renew')
        paras = [f"Dear {c['first']}, it is time to renew your {f.pkw()}.",
                 f"Coverage under policy number {f.pn()} ends on {f.ren()}.",
                 f"Renewal {pw.lower()}: {f.prem()}" + (f"; cover continues at {f.si()}." if chance(0.6) else '.'),
                 f"This policy is underwritten by {f.ins()}."]
        rows = []
    return subj, paras, rows


def ins_renewal_sms(c, f, brand):
    v = rng.randrange(4)
    pkw = SHORT_PK[c['line']]
    if v == 0:
        return (f"Dear Customer, your {f.pkw(pkw)} policy {f.pn()} with {f.ins(brand)} is "
                f"{f.kind('due for renewal')} on {f.ren()}. Renewal premium {f.prem()}. Pay now: https://l.example.com/{alnum(5)}")
    if v == 1:
        return (f"{f.ins(brand)}: Policy No {f.pn()} {f.kind('expires on')} {f.ren()}. Renew online to avoid break in cover. T&C apply.")
    if v == 2:
        return (f"{premium_word(c)} of {f.prem()} for your policy {f.pn()} is {f.kind('due')} on {f.ren()}. Ignore if already paid. -{f.ins(brand)}")
    return (f"Dear {c['first']}, your {f.pkw(pkw)} insurance ({f.pn()}) {f.kind('expires')} on {f.ren()}. "
            f"Renew with {f.ins(brand)} at {f.prem()}. Call 800 {digits(4)}")


def ins_renewal_wa(c, f, brand):
    return (f"*{f.kind('Policy Renewal Reminder')}* 🔔\n\nHi {c['first']}! 👋\n"
            f"Your *{f.pkw()}* with {f.ins(brand)} (No. {f.pn()}) expires on *{f.ren()}*.\n"
            f"💰 Renewal {premium_word(c).lower()}: *{f.prem()}*\n\nTap below to renew 👇\n[Renew Now]\n\n_Reply STOP to unsubscribe_")


# ---- premium paid
def ins_paid_email(c, f):
    v = rng.randrange(6)
    if v == 2 and c.get('freq', 'Yearly') != 'Yearly':
        v = 0
    pw = premium_word(c)
    rec = f'R{nz_digits(9)}'
    mode = pick(['UPI', 'Net Banking', f'Credit Card ending {digits(4)}', 'NACH auto-debit',
                 'Debit Card', 'Bank transfer'])
    if v == 0:
        subj = pick(['Premium receipt', f'{pw} receipt for policy {f.pn()}', 'Payment acknowledgement'])
        paras = [f"We have {f.kind('received your premium payment')} of {f.prem()} on {f.paid()} towards policy {f.pn()}.",
                 f"Thank you for staying insured with {f.ins()}."]
        rows = [('Receipt No.', rec), ('Policy No.', f.pn()), ('Amount Received', f.prem()),
                ('Date of Payment', f.paid()), ('Payment Mode', mode)]
        if chance(0.6):
            rows.append(('Next Due Date', f.ren()))
    elif v == 1:
        subj = 'Payment successful'
        f.kind('Payment successful')
        paras = [f"Thank you! Your payment of {f.prem()} for {f.pkw()} {f.pn()} has been successfully processed.",
                 f"Transaction ID: {alnum(12)}. Transaction date: {f.paid()}.",
                 f"Insurer: {f.ins()}."]
        rows = []
    elif v == 2:
        subj = f"Renewal {pw.lower()} received - policy renewed"
        f.kind(f'Renewal {pw.lower()} received')
        c['kind_alt'] = 'policy_issued'
        paras = [f"Your renewal {pw.lower()} of {f.prem()} was received on {f.paid()} and your {f.pkw()} with {f.ins()} has been renewed.",
                 f"The renewed policy is valid till {f.ren()}."]
        rows = [('Policy Number', f.pn()), ('Sum Insured', f.si())] if chance(0.6) else []
    elif v == 3:
        subj = 'Your auto-debit was successful'
        f.kind('auto-debit was successful')
        paras = [f"The {pw.lower()} for policy {f.pn()} ({f.ins()}) was debited from your account on {f.paid()}.",
                 f"Amount: {f.prem()}. Frequency: {c.get('freq', 'Yearly')}.",
                 f"Next instalment due on {f.ren()}." if chance(0.7) else 'No action is needed from you.']
        rows = []
    elif v == 4:
        subj = f"{pw} Paid Certificate"
        f.kind('Premium Paid Certificate' if pw == 'Premium' else 'Contribution Paid Certificate')
        paras = [f"This is to certify that the following {pw.lower()} has been received under the policy issued by {f.ins()}."]
        rows = [('Policy No', f.pn()), ('Plan', f.pkw()), ('Amount', f.prem()), ('Paid On', f.paid())]
        if c['region'] == 'IN' and chance(0.6):
            paras.append('This certificate may be used for claiming deduction under section 80C / 80D of the Income Tax Act, subject to conditions.')
    else:
        subj = f"Thank you for your payment - {brand_short(c)}"
        f.kind('Thank you for your payment')
        paras = [f"Payment received: {f.prem()}", f"Policy: {f.pn()}", f"Date: {f.paid()}", f"Paid via {mode}"]
        if chance(0.5):
            paras.append(f"Cover: {f.pkw()} with {f.ins()}")
        else:
            paras.append(f"Insurer: {f.ins()}")
        rows = []
    return subj, paras, rows


def ins_paid_sms(c, f, brand):
    v = rng.randrange(4)
    if v == 0:
        return f"{premium_word(c)} of {f.prem()} {f.kind('received')} for policy {f.pn()} on {f.paid()}. Thank you - {f.ins(brand)}"
    if v == 1:
        return (f"Dear Customer, {f.kind('payment of')} {f.prem()} towards your {f.pkw(SHORT_PK[c['line']])} policy {f.pn()} is successful on {f.paid()}. "
                f"Next due {f.ren()}. -{f.ins(brand)}")
    if v == 2:
        return (f"UPI AutoPay {f.kind('executed')}: {f.prem()} debited on {f.paid()} for {f.ins(brand)} policy {f.pn()}. UPI Ref {nz_digits(12)}")
    return f"{f.kind('Thank you for paying')} {f.prem()} on {f.paid()}. Policy {f.pn()} is active. {f.ins(brand)}"


def ins_paid_wa(c, f, brand):
    return (f"✅ *{f.kind('Payment Received')}*\n\nDear {c['first']},\nWe received {f.prem()} on {f.paid()} for your {f.pkw()} "
            f"(Policy {f.pn()}).\n\n— {f.ins(brand)}")


# ---- policy issued
def ins_issued_email(c, f):
    v = rng.randrange(6)
    pw = premium_word(c)
    name = f"{c['first']} {c['last']}"
    travel = c['line'] in ('travel', 'uae_travel')
    if v == 0:
        subj = f"Welcome to {brand_short(c)} - your policy document"
        f.kind('Welcome')
        paras = [f"Congratulations! Your {f.pkw()} has been issued by {f.ins()}.",
                 'Please find attached your policy schedule and terms and conditions.']
        rows = [('Policy Number', f.pn()), ('Policy Holder', name),
                ('Period of Insurance', f"{f.start()} to {f.ren()}"),
                ('Sum Insured', f.si()), (f'{pw} Paid', f.prem())]
    elif v == 1:
        subj = f"Policy issued successfully | {f.pn()}"
        f.kind('Policy issued successfully')
        paras = [f"Your policy {f.pn()} is effective from {f.start()} and valid till {f.ren()}.",
                 f"Product: {f.pkw()}. Insurer: {f.ins()}."]
        rows = [(f'Total {pw}', f.prem())] if chance(0.7) else []
    elif v == 2:
        subj = f"Your {SHORT_PK[c['line']]} cover is now active"
        f.kind('is now active')
        paras = [f"Good news! Your {f.pkw()} with {f.ins()} is now active."]
        rows = [('Certificate No.', f.pn()), ('Start Date', f.start()), ('End Date', f.ren())]
        if travel:
            rows.insert(1, ('Destination', pick(['Schengen', 'Worldwide excluding USA/Canada', 'Asia', 'United Kingdom'])))
            rows.append(('Medical expenses limit', f.si()))
        else:
            rows.append(('Cover amount', f.si()))
        rows.append((pw, f.prem()))
    elif v == 3:
        subj = 'Certificate of Insurance'
        f.kind('Certificate of Insurance')
        paras = [f"Insured: {name}", f"Insurer: {f.ins()}", f"Plan: {f.pkw()}",
                 f"Risk commencement date: {f.start()}", f"Expiry: {f.ren()}",
                 f"Sum insured: {f.si()}"]
        rows = []
    elif v == 4:
        subj = f"Thank you for buying {f.pkw()}"
        f.kind('Thank you for buying')
        paras = [f"Your policy {f.pn()} has been issued and the policy kit is on its way.",
                 f"Cover starts on {f.start()}." if chance(0.7) else 'Free look period: 30 days from receipt of the policy document.',
                 f"Issued by {f.ins()}."]
        rows = [('Premium (incl. GST)' if c['region'] == 'IN' else f'{pw} (incl. VAT)', f.prem())]
        if c['line'] in ('motor', 'twowheeler', 'uae_motor', 'motor_takaful'):
            rows += [('Vehicle No.', plate(c['region'])), ('IDV' if c['region'] == 'IN' else 'Insured value', f.si())]
    else:
        subj = pick(['Your policy has been renewed', 'Renewal confirmation'])
        f.kind('renewed')
        c['kind_alt'] = 'premium_paid'
        paras = [f"Your {f.pkw()} with {f.ins()} has been renewed for another year.",
                 f"New policy period: {f.start()} - {f.ren()}."]
        rows = [('Policy No', f.pn()), (f'{pw} received', f.prem())]
    return subj, paras, rows


def ins_issued_sms(c, f, brand):
    v = rng.randrange(3)
    if v == 0:
        return (f"Your policy {f.pn()} is {f.kind('issued')}. Coverage {f.start()} to {f.ren()}. Policy copy sent to your email. -{f.ins(brand)}")
    if v == 1:
        return (f"Congrats! {f.ins(brand)} {f.pkw(SHORT_PK[c['line']])} policy {f.pn()} {f.kind('issued')} for {f.prem()}. Valid till {f.ren()}.")
    return (f"Welcome to {f.ins(brand)}. Your {f.pkw(SHORT_PK[c['line']])} cover {f.kind('starts')} {f.start()}. Policy {f.pn()}.")


def ins_issued_wa(c, f, brand):
    return (f"🎉 *{f.kind('Policy Issued')}*\n\n{f.ins(brand)}\nPlan: {f.pkw()}\nPolicy No: {f.pn()}\n"
            f"Valid: {f.start()} → {f.ren()}\n{premium_word(c)}: {f.prem()}\n\nDownload your policy: https://l.example.com/{alnum(6)}")


# ---- claim
STATUS_PHRASES = {
    'submitted': ['We have received your claim', 'Your claim has been registered',
                  'claim intimation has been registered', 'Claim lodged successfully'],
    'info_requested': ['additional documents are required', 'a query has been raised on your claim',
                       'pending for want of documents', 'We need more information'],
    'approved': ['has been approved', 'Cashless authorisation approved', 'is approved',
                 'has been sanctioned'],
    'paid': ['has been settled', 'credited to your bank account', 'reimbursement has been paid',
             'Claim settled'],
    'rejected': ['has been repudiated', 'has been rejected', 'is not admissible', 'has been declined'],
}


SHORT_STATUS = {
    'submitted': ['has been registered', 'is registered', 'has been received'],
    'info_requested': ['is pending for want of documents', 'needs additional documents',
                       'is on hold, documents required'],
    'approved': ['has been approved', 'is approved', 'has been sanctioned'],
    'paid': ['has been settled', 'has been paid', 'is settled and credited to your bank account'],
    'rejected': ['has been repudiated', 'has been rejected', 'has been declined', 'is not admissible'],
}
VET = ['Paws & Claws Veterinary Clinic', 'Happy Tails Pet Hospital', 'Bark Avenue Vet Care']


def ins_claim_email(c, f, status):
    cn = c['claim_no']
    ph = pick(STATUS_PHRASES[status])
    who_ins = f.ins()
    health = c['line'] in ('health', 'group_health', 'ci', 'uae_health', 'med_takaful', 'pa')
    place = pick(VET) if c['line'] == 'pet' else pick(HOSP) if health else pick(GARAGE) if 'motor' in c['line'] or c['line'] == 'twowheeler' else None
    adm = c['event'] - dt.timedelta(days=rng.randint(3, 40))
    rows = [('Claim No.', cn)]
    if chance(0.75):
        rows.append(('Policy No.', f.pn()))
    if health:
        rows.append(('Patient Name', f"{pick(FIRST)} {c['last']}"))
        rows.append(('Date of Admission', date_s(adm)))
    if place:
        rows.append(('Hospital' if health else 'Garage' if 'motor' in c['line'] or c['line'] == 'twowheeler' else 'Clinic', place))
    if c['tpa']:
        rows.append(('Insurance Company', who_ins))
    subj_status = {'submitted': 'Claim registered', 'info_requested': 'Documents required',
                   'approved': 'Claim approved', 'paid': 'Claim settled', 'rejected': 'Claim update'}[status]
    subj = pick([f"{subj_status} - Claim No {cn}", f"Update on your claim {cn}", f"{subj_status}"])
    f.kind('claim')
    if status == 'submitted':
        paras = [f"{f.status(ph)} for {f.claim()} under your {f.pkw()}." if chance(0.6)
                 else f"{f.status(ph)}. Claim amount: {f.claim()}.",
                 'Our team will review the documents and update you within 7 working days.']
        rows.append(('Claimed Amount', f.claim()))
    elif status == 'info_requested':
        pool = (['Original discharge summary', 'Final hospital bill with break-up', 'Investigation reports',
                 'Doctor prescription', 'Cancelled cheque'] if health else
                ['Repair estimate', 'Copy of driving licence', 'Police report', 'Photographs of the damage', 'Cancelled cheque']
                if ('motor' in c['line'] or c['line'] == 'twowheeler') else
                ['Passport copy with entry/exit stamps', 'Original bills and receipts', 'Cancelled cheque', 'Airline letter']
                if 'travel' in c['line'] else ['Invoices and receipts', 'Cancelled cheque', 'Police report', 'Photographs'])
        if c['region'] == 'AE':
            pool = [x for x in pool if x != 'Cancelled cheque'] + ['Emirates ID copy']
        docs = rng.sample(pool, 3)
        paras = [f"With reference to your claim {cn}, {f.status(ph)} to process it further:"] + \
                [f"{i + 1}. {d_}" for i, d_ in enumerate(docs)] + \
                ['Please submit these within 15 days, failing which the claim may be closed.']
        rows.append(('Amount Claimed', f.claim()))
    elif status == 'approved':
        if ph.startswith('Cashless'):
            first = f"{f.status(ph)} for claim {cn}: {f.claim()}."
        elif chance(0.6):
            first = f"Your claim {cn} {f.status(ph)} for {f.claim()}."
        else:
            first = f"We are pleased to inform you that the claim {f.status(ph)}."
        paras = [first,
                 'The payment will be processed within 5 to 7 working days.']
        if c['claimed'] != c['approved'] and chance(0.7):
            rows.append(('Amount Claimed', money(c['claimed'], c['claim_cur'])))
            rows.append(('Deductions', money(c['claimed'] - c['approved'], c['claim_cur'])))
        rows.append(('Approved Amount', f.claim()))
    elif status == 'paid':
        paras = [f"Your claim {cn} {f.status(ph)}.", f"An amount of {f.claim()} has been transferred to your account ending {digits(4)} via NEFT (UTR {alnum(4)}{nz_digits(10)})."]
        if c['claimed'] != c['approved'] and chance(0.6):
            rows.append(('Claimed', money(c['claimed'], c['claim_cur'])))
            rows.append(('Non-payable items', money(c['claimed'] - c['approved'], c['claim_cur'])))
        rows.append(('Settled Amount', f.claim()))
    else:
        reason = pick(['the treatment falls under the waiting period for pre-existing diseases',
                       'hospitalisation was primarily for evaluation and diagnostic purposes',
                       'the documents submitted were not in order'] if health else
                      ['the loss is not covered under the policy terms', 'the documents submitted were not in order',
                       'the claim was reported after the permitted time limit'])
        paras = [f"We regret to inform you that your claim {cn} for {f.claim()} {f.status(ph)} as {reason}.",
                 'You may write to our grievance cell within 30 days if you wish to have this decision reviewed.']
    if chance(0.5) and 'policy_kind' not in f.d.ev:
        paras.append(f"Policy type: {f.pkw()}.")
    if not c['tpa']:
        paras.append(f"{pick(['Regards', 'Claims team'])}, {who_ins}")
    rows.append(('Status', {'submitted': 'Registered', 'info_requested': 'Query raised',
                            'approved': 'Approved', 'paid': 'Settled', 'rejected': 'Repudiated'}[status]))
    return subj, paras, rows


def ins_claim_sms(c, f, status, brand):
    ph = pick(SHORT_STATUS[status])
    pn = f" policy {f.pn()}" if chance(0.6) else ''
    return (f"{f.kind('Claim')} {c['claim_no']}{pn}: your claim {f.status(ph)}. Amt {f.claim()}. -{f.ins(brand)}")


def ins_claim_wa(c, f, status, brand):
    ph = pick(STATUS_PHRASES[status])
    return (f"*{f.kind('Claim')} update* 📋\nClaim No: {c['claim_no']}\nInsurer: {f.ins(brand)}\n"
            f"Status: {f.status(ph)}\nAmount: {f.claim()}\n\nTrack anytime on our app.")


# ---- ended
def ins_ended_email(c, f, reason):
    pw = premium_word(c)
    acct = digits(4)
    d_ = c['event']
    if reason == 'surrendered':
        sv = rng.randint(30000, 900000) * 100 + rng.randint(0, 99)
        subj = pick(['Surrender request processed', f'Policy {f.pn()} - surrender payout'])
        paras = [f"Your request for {f.reason('surrender')} of your {f.pkw()} {f.pn()} has been processed by {f.ins()}.",
                 f"The surrender value of {money(sv, c['cur'])} has been credited to your bank account XXXX{acct} on {date_s(d_)}.",
                 'The policy stands terminated and no further benefits are payable.']
        f.kind(f.d.ev['end_reason'])
        rows = []
    elif reason == 'cancelled':
        v = rng.randrange(4)
        if v == 2 and not ('motor' in c['line'] or c['line'] == 'twowheeler'):
            v = 3
        if v == 1 and c['pk'] not in ('health', 'life_term', 'life_savings'):
            v = 0
        refund = rng.randint(200, max(300, c['prem'] // 100)) * 100
        if v == 0:
            subj = 'Policy cancellation confirmation'
            paras = [f"As requested, your policy {f.pn()} has been {f.reason('cancelled')} with effect from {date_s(d_)}.",
                     f"A refund of {money(refund, c['cur'])} will be credited to the original payment method within 7 working days.",
                     f"{f.ins()} | {f.pkw()}"]
        elif v == 1:
            subj = 'Free look cancellation processed'
            paras = [f"Your {f.pkw()} {f.pn()} has been {f.reason('cancelled')} under the free look provision.",
                     f"Refund after stamp duty and medical charges: {money(refund, c['cur'])}.", f"- {f.ins()}"]
        elif v == 2:
            subj = 'Your motor policy has been cancelled'
            f.pkw('motor policy')
            paras = [f"Following the transfer of ownership of your vehicle, policy {f.pn()} issued by {f.ins()} stands {f.reason('cancelled')}.",
                     'Any unused premium will be refunded on a short period scale.']
        else:
            subj = f"Cancellation of policy {f.pn()}"
            paras = [f"We confirm the {f.reason('cancellation')} of your {f.pkw()} effective {date_s(d_)}.",
                     f"Insurer: {f.ins()}. No refund is applicable as a claim was made during the policy period."]
        f.kind(f.d.ev['end_reason'])
        rows = []
    elif reason == 'lapsed':
        due = d_ - dt.timedelta(days=rng.choice([31, 61, 91]))
        subj = pick(['Your policy has lapsed', 'Important: policy lapsed', f'Lapse intimation - {f.pn()}'])
        paras = [f"Your {f.pkw()} {f.pn()} has {f.reason('lapsed')} as the {pw.lower()} of {f.prem()} due on {date_s(due)} was not received within the grace period.",
                 'You may revive the policy within 5 years from the date of first unpaid premium by paying arrears with interest.',
                 f"{f.ins()}"]
        f.kind(f.d.ev['end_reason'])
        rows = []
    else:
        c['kind_alt'] = 'renewal_due'
        subj = pick(['Your policy has expired', 'You are no longer covered'])
        paras = [f"Your {f.pkw()} {f.pn()} with {f.ins()} {f.kind('expired')} on {date_s(d_)} and was not renewed.",
                 'Any claim for an incident after this date will not be payable. Renew with a break-in inspection to restore cover.']
        rows = []
    return subj, paras, rows


def ins_ended_sms(c, f, reason, brand):
    word = {'surrendered': 'surrendered', 'cancelled': 'cancelled', 'lapsed': 'lapsed'}[reason]
    f.kind(word)
    return f"Policy {f.pn()} has been {f.reason(word)} w.e.f. {date_s(c['event'])}. For queries call 1800 {digits(3)} {digits(4)}. -{f.ins(brand)}"


def ins_digest(c, f, app, brand):
    kind = c['kind']
    pk = SHORT_PK[c['line']]
    if kind == 'renewal_due':
        item = f"• {f.ins(brand)} {f.pkw(pk)} policy {f.pn()} {f.kind('renews on')} {f.ren()} ({premium_word(c).lower()} {f.prem()})"
    elif kind == 'premium_paid':
        item = f"• {f.kind('Payment received')}: {f.prem()} for {f.ins(brand)} policy {f.pn()} on {f.paid()}"
    elif kind == 'policy_issued':
        item = f"• Your {f.ins(brand)} {f.pkw(pk)} policy {f.pn()} is {f.kind('active')} from {f.start()} till {f.ren()}"
    elif kind == 'claim_update':
        ph = pick(SHORT_STATUS[c['status']])
        item = f"• Your {f.kind('claim')} {c['claim_no']} with {f.ins(brand)} {f.status(ph)} ({f.claim()})"
    else:
        word = c['reason']
        item = f"• {f.ins(brand)} policy {f.pn()} was {f.reason(word)}"
        f.kind(word)
    others = rng.sample(['• 3 new offers on health plans for you', '• Tip: add your family members to get reminders',
                         '• Your credit score was refreshed', '• Earn coins by referring friends',
                         '• Read: 5 things to check before buying term cover'], 2)
    lines = [f"Your {app} summary for {date_s(c['recv'], 'd mon y')}", ''] + \
        ([item] + others if chance(0.5) else others[:1] + [item] + others[1:]) + \
        ['', 'Open the app to see details.', f'You get this digest because notifications are on. Manage in Settings.']
    return '\n'.join(lines)


def make_ins_positive(kind, i, status=None, reason=None):
    c = ins_ctx(kind, i, reason)
    d = Doc()
    f = F(c, d)
    region = c['region']
    route = 'direct'
    r = rng.random()
    if kind == 'claim_update':
        claim_setup(c, status)
        c['status'] = status
        route = 'tpa' if c['tpa'] else ('broker' if r < 0.12 else 'direct')
    elif r < 0.2 and kind in ('renewal_due', 'policy_issued', 'premium_paid'):
        route = 'broker'
    elif r < 0.3 and kind in ('renewal_due', 'premium_paid', 'policy_issued') and c['pk'] in ('life_term', 'life_savings', 'health'):
        route = 'banca'
    if route == 'broker':
        c['broker'] = pick(BROKER[region])
    if route == 'banca':
        c['banca'] = pick(BANCA[region])
    if kind == 'policy_ended':
        c['reason'] = reason
    chan = pick(['email_plain'] * 7 + ['email_html'] * 6 + ['sms'] * 3 + ['whatsapp'] * 2 +
                ['app_digest'] + ['pdf_text'] * 2)
    if kind == 'claim_update' and chan == 'app_digest' and chance(0.5):
        chan = 'email_plain'
    if kind == 'policy_ended' and reason is None and chan in ('sms', 'whatsapp', 'app_digest'):
        chan = 'email_plain'
    if chan in ('sms', 'whatsapp') and route in ('broker', 'banca'):
        route = 'direct'
    tags = [route]
    langs = []
    if region == 'IN' and chance(0.2):
        langs.append(pick(['hindi', 'hindi', 'malayalam', 'kannada']))
    if region == 'AE' and chance(0.3):
        langs.append('arabic')
    tags += langs
    brand = brand_short(c)
    frm = sender(c, route)
    subject = ''
    if chan in ('sms', 'whatsapp', 'app_digest'):
        if chan == 'sms':
            sid = pick(c['ins']['sms'])
            frm = (f"{pick(['VM', 'AD', 'JD', 'BZ', 'VK', 'JX', 'TM'])}-{sid}{pick(['', '', '-S', '-T'])}"
                   if region == 'IN' else sid)
            fn = {'renewal_due': lambda: ins_renewal_sms(c, f, brand),
                  'premium_paid': lambda: ins_paid_sms(c, f, brand),
                  'policy_issued': lambda: ins_issued_sms(c, f, brand),
                  'claim_update': lambda: ins_claim_sms(c, f, status, brand),
                  'policy_ended': lambda: ins_ended_sms(c, f, reason or 'lapsed', brand)}[kind]
            body = fn()
            if reason is None and kind == 'policy_ended':
                c['reason'] = 'lapsed'
        elif chan == 'whatsapp':
            num_ = f"+91 {nz_digits(5)} {digits(5)}" if region == 'IN' else f"+971 {rng.randint(2, 9)} {nz_digits(7)}"
            frm = f"{brand} via WhatsApp Business <{num_}>"
            fn = {'renewal_due': lambda: ins_renewal_wa(c, f, brand),
                  'premium_paid': lambda: ins_paid_wa(c, f, brand),
                  'policy_issued': lambda: ins_issued_wa(c, f, brand),
                  'claim_update': lambda: ins_claim_wa(c, f, status, brand),
                  'policy_ended': lambda: ins_ended_sms(c, f, reason or 'lapsed', brand)}[kind]
            body = fn()
            if reason is None and kind == 'policy_ended':
                c['reason'] = 'lapsed'
        else:
            app = (c.get('broker') or pick(BROKER[region]))[0] if chance(0.6) else f'{brand} app'
            frm = f"{app} <digest@{pick(['notify', 'mailer', 'updates'])}.{(c.get('broker') or ('', 'insureapp.example'))[1] or 'insureapp.example'}>"
            subject = f"Your {app} digest"
            body = ins_digest(c, f, app, brand)
        tags.append(chan)
    else:
        if kind == 'renewal_due':
            subject, paras, rows = ins_renewal_email(c, f)
        elif kind == 'premium_paid':
            subject, paras, rows = ins_paid_email(c, f)
        elif kind == 'policy_issued':
            subject, paras, rows = ins_issued_email(c, f)
        elif kind == 'claim_update':
            subject, paras, rows = ins_claim_email(c, f, status)
        else:
            subject, paras, rows = ins_ended_email(c, f, reason)
        if route in ('broker', 'banca'):
            via = c.get('broker', c.get('banca'))[0]
            paras = paras + [f"This policy was arranged through {via}. For servicing, reply to this e-mail or call our helpline."]
        if 'insurer' not in d.ev:
            paras.append(f"Insurer: {f.ins()}")
        if rows and chance(0.15):
            tags.append('table')
        body = wrap_email(region, chan, d, brand, subject, greeting(c), paras, rows,
                          closing(c, route), langs=langs,
                          title={'renewal_due': pick(['Renewal Notice', 'Premium Due Notice']),
                                 'premium_paid': pick(['Premium Receipt', 'Payment Acknowledgement']),
                                 'policy_issued': pick(['Policy Schedule', 'Certificate of Insurance']),
                                 'claim_update': pick(['Claim Intimation Letter', 'Claim Status Letter']),
                                 'policy_ended': pick(['Policy Termination Letter', 'Intimation'])}[kind]
                          if chan == 'pdf_text' else None,
                          header_lines=[c['tpa'][0] if route == 'tpa' else (c['ins_name'] if chance(0.7) else brand),
                                        pick(STREETS)])
        if chan == 'email_plain' and chance(0.25):
            uf, ul = person()
            um = fake_user_mail(uf, ul)
            when = date_s(c['recv'], 'wd') + f" at {rng.randint(8, 21)}:{rng.randint(10, 59)}"
            if chance(0.5):
                body = forward(body, subject, frm, when, um)
                subject = 'Fwd: ' + subject
                frm = f'{uf} {ul} <{um}>'
                tags.append('forward')
            else:
                q = pick(['Hi, can you please share the policy copy again? Thanks.',
                          'Hello team,\nPlease confirm the status. My number is the same as before.',
                          'Please update me on this. Regards'])
                body = reply_chain(body, f"{c['first']} {c['last']}", fake_user_mail(c['first'], c['last']), when, q)
                subject = 'Re: ' + subject
                tags.append('reply')
        tags.append(chan)
    exp = build_ins_expect(c, d)
    return c, d, dict(channel=chan, tags=tags, frm=frm, subject=subject, body=body, expect=exp)


def build_ins_expect(c, d):
    ev = d.ev
    e = {'kind': c['kind'], 'insurer': c['ins_name'], 'insurer_aliases': c['ins']['aliases']}
    if c.get('kind_alt'):
        e['kind_alt'] = c['kind_alt']
    if 'policy_kind' in ev:
        e['policy_kind'] = c['pk']
        if c['pk_alt']:
            e['policy_kind_alt'] = c['pk_alt']
    if 'renews_on' in ev:
        e['renews_on'] = iso(c['renews'])
    if 'start_on' in ev:
        e['start_on'] = iso(c['start'])
    if 'paid_on' in ev:
        e['paid_on'] = iso(c['paid'])
    if 'premium_minor' in ev:
        e['premium_minor'] = c['prem']
    if 'sum_insured_minor' in ev:
        e['sum_insured_minor'] = c['si']
        e['sum_insured_currency'] = c['sicur']
    if 'premium_minor' in ev:
        e['currency'] = c['cur']
    elif 'claim_amount_minor' in ev:
        e['currency'] = c['claim_cur']
    elif 'sum_insured_minor' in ev:
        e['currency'] = c['sicur']
    if 'policy_last4' in ev:
        e['policy_last4'] = last4_of(ev['policy_last4'])
    if c['kind'] == 'claim_update':
        e['claim_status'] = c['status']
        if 'claim_amount_minor' in ev:
            e['claim_amount_minor'] = c['claim_amt']
    if c['kind'] == 'policy_ended' and 'end_reason' in ev:
        e['end_reason'] = c['reason']
    return e


# =============================================================== deposits
def B(names, aliases, domain, country, sms, islamic=False):
    return {'names': names, 'aliases': aliases, 'domain': domain, 'country': country,
            'sms': sms, 'islamic': islamic}


IN_BANKS = [
    B(['State Bank of India', 'SBI'], ['state bank of india', 'sbi'], 'sbi.co.in', 'IN', ['SBIINB', 'CBSSBI']),
    B(['HDFC Bank', 'HDFC Bank Ltd.'], ['hdfc bank', 'hdfc'], 'hdfcbank.net', 'IN', ['HDFCBK']),
    B(['ICICI Bank', 'ICICI Bank Limited'], ['icici bank', 'icici'], 'icicibank.com', 'IN', ['ICICIT', 'ICICIB']),
    B(['Axis Bank'], ['axis bank', 'axis'], 'axisbank.com', 'IN', ['AXISBK']),
    B(['Kotak Mahindra Bank', 'Kotak'], ['kotak mahindra', 'kotak'], 'kotak.com', 'IN', ['KOTAKB']),
    B(['Punjab National Bank', 'PNB'], ['punjab national bank', 'pnb'], 'pnb.co.in', 'IN', ['PNBSMS']),
    B(['Bank of Baroda'], ['bank of baroda', 'bob'], 'bankofbaroda.co.in', 'IN', ['BOBTXN']),
    B(['Canara Bank'], ['canara bank', 'canara'], 'canarabank.com', 'IN', ['CANBNK']),
    B(['Union Bank of India'], ['union bank of india', 'union bank'], 'unionbankofindia.co.in', 'IN', ['UNIONB']),
    B(['IDFC FIRST Bank'], ['idfc first', 'idfc'], 'idfcfirstbank.com', 'IN', ['IDFCFB']),
    B(['IndusInd Bank'], ['indusind'], 'indusind.com', 'IN', ['INDUSB']),
    B(['Federal Bank', 'The Federal Bank Ltd'], ['federal bank'], 'federalbank.co.in', 'IN', ['FEDBNK']),
    B(['South Indian Bank'], ['south indian bank'], 'sib.bank.in', 'IN', ['SIBSMS']),
    B(['Karnataka Bank'], ['karnataka bank'], 'karnatakabank.com', 'IN', ['KBLBNK']),
    B(['Yes Bank', 'YES BANK'], ['yes bank'], 'yesbank.in', 'IN', ['YESBNK']),
    B(['Indian Bank'], ['indian bank'], 'indianbank.in', 'IN', ['INDBNK']),
]
SFB = [
    B(['AU Small Finance Bank', 'AU Bank'], ['au small finance', 'au bank', 'au sfb'], 'aubank.in', 'IN', ['AUBANK']),
    B(['Equitas Small Finance Bank', 'Equitas'], ['equitas'], 'equitasbank.com', 'IN', ['EQUTAS']),
    B(['Ujjivan Small Finance Bank'], ['ujjivan'], 'ujjivansfb.in', 'IN', ['UJJIVN']),
    B(['Jana Small Finance Bank'], ['jana small finance', 'jana'], 'janabank.com', 'IN', ['JANABK']),
    B(['Suryoday Small Finance Bank'], ['suryoday'], 'suryodaybank.com', 'IN', ['SURYOD']),
    B(['Utkarsh Small Finance Bank'], ['utkarsh'], 'utkarsh.bank', 'IN', ['UTKSFB']),
    B(['Unity Small Finance Bank'], ['unity small finance', 'unity bank'], 'theunitybank.com', 'IN', ['UNITYB']),
    B(['ESAF Small Finance Bank'], ['esaf'], 'esafbank.com', 'IN', ['ESAFBK']),
]
COOP = [
    B(['Saraswat Co-operative Bank'], ['saraswat'], 'saraswatbank.com', 'IN', ['SARSWT']),
    B(['The Cosmos Co-operative Bank'], ['cosmos'], 'cosmosbank.com', 'IN', ['COSMOS']),
    B(['TJSB Sahakari Bank'], ['tjsb'], 'tjsbbank.co.in', 'IN', ['TJSBBK']),
    B(['SVC Co-operative Bank'], ['svc'], 'svcbank.com', 'IN', ['SVCBNK']),
]
NBFC = [
    B(['Bajaj Finance Limited', 'Bajaj Finance'], ['bajaj finance'], 'bajajfinserv.in', 'IN', ['BAJFIN']),
    B(['Shriram Finance Ltd', 'Shriram Finance'], ['shriram finance', 'shriram'], 'shriramfinance.in', 'IN', ['SHRIRM']),
    B(['Mahindra & Mahindra Financial Services Ltd', 'Mahindra Finance'],
      ['mahindra finance', 'mahindra & mahindra financial', 'mahindra'], 'mahindrafinance.com', 'IN', ['MMFSLD']),
    B(['PNB Housing Finance Ltd', 'PNB Housing'], ['pnb housing'], 'pnbhousing.com', 'IN', ['PNBHFL']),
    B(['LIC Housing Finance Ltd', 'LIC HFL'], ['lic housing', 'lic hfl'], 'lichousing.com', 'IN', ['LICHFL']),
    B(['Sundaram Finance Limited', 'Sundaram Finance'], ['sundaram finance'], 'sundaramfinance.in', 'IN', ['SUNFIN']),
]
POST = [B(['India Post', 'Department of Posts'], ['india post', 'post office', 'department of posts'],
          'indiapost.gov.in', 'IN', ['INDPST', 'IPOSTB'])]
FINTECH = [('Stable Money', 'stablemoney.in'), ('Upswing', 'upswing.one'),
           ('Bajaj Markets', 'bajajmarkets.in'), ('Groww', 'groww.in'), ('Jupiter', 'jupiter.money')]
AE_BANKS = [
    B(['Emirates NBD'], ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'AE', ['EmiratesNBD']),
    B(['First Abu Dhabi Bank', 'FAB'], ['first abu dhabi bank', 'fab'], 'bankfab.com', 'AE', ['FAB']),
    B(['ADCB', 'Abu Dhabi Commercial Bank'], ['adcb', 'abu dhabi commercial bank'], 'adcb.com', 'AE', ['ADCBAlert']),
    B(['Mashreq', 'Mashreq Bank'], ['mashreq'], 'mashreq.com', 'AE', ['MASHREQ']),
    B(['RAKBANK'], ['rakbank', 'rak bank'], 'rakbank.ae', 'AE', ['RAKBANK']),
    B(['Commercial Bank of Dubai', 'CBD'], ['commercial bank of dubai', 'cbd'], 'cbd.ae', 'AE', ['CBD']),
    B(['HSBC UAE', 'HSBC Bank Middle East'], ['hsbc'], 'hsbc.ae', 'AE', ['HSBC']),
    B(['Wio Bank'], ['wio'], 'wio.io', 'AE', ['Wio']),
    B(['National Bank of Fujairah', 'NBF'], ['national bank of fujairah', 'nbf'], 'nbf.ae', 'AE', ['NBF']),
]
AE_ISLAMIC = [
    B(['Dubai Islamic Bank', 'DIB'], ['dubai islamic bank', 'dib'], 'dib.ae', 'AE', ['DIB'], True),
    B(['Abu Dhabi Islamic Bank', 'ADIB'], ['abu dhabi islamic bank', 'adib'], 'adib.ae', 'AE', ['ADIB'], True),
    B(['Emirates Islamic'], ['emirates islamic'], 'emiratesislamic.ae', 'AE', ['EI'], True),
    B(['Sharjah Islamic Bank'], ['sharjah islamic bank'], 'sib.ae', 'AE', ['SIB'], True),
    B(['Ajman Bank'], ['ajman bank'], 'ajmanbank.ae', 'AE', ['AjmanBank'], True),
]


def add_months(d, m):
    y, mo = divmod(d.month - 1 + m, 12)
    y += d.year
    mo += 1
    for day in (d.day, 30, 29, 28):
        try:
            return D(y, mo, day)
        except ValueError:
            continue


def rate_s(bps, islamic=False):
    r = bps / 100
    rs = pick([f'{r:.2f}', f'{r:.2f}', f'{r:g}', f'{r:.3f}']) if bps % 10 else pick([f'{r:.2f}', f'{r:.1f}', f'{r:.2f}'])
    return pick([f'{rs}%', f'{rs}% p.a.', f'{rs} % p.a.', f'{rs}% per annum', f'{rs}%'])


def fd_no(c):
    if c['country'] == 'AE':
        return pick([f'TD-{nz_digits(10)}', nz_digits(14), f'{nz_digits(3)}-{nz_digits(6)}-{digits(3)}',
                     f'WKL{nz_digits(9)}'])
    if c['grp'] == 'post':
        return nz_digits(10)
    if c['grp'] == 'nbfc':
        return pick([nz_digits(10), f'FD{nz_digits(9)}', f'{nz_digits(4)}/{nz_digits(6)}'])
    return pick([nz_digits(14), nz_digits(11), nz_digits(16), f'{nz_digits(4)}{digits(8)}'])


def fd_mask(no):
    l4 = last4_of(no)
    return pick([f'XXXXXXXX{l4}', f'XX{l4}', f'****{l4}', f'xxxxxx{l4}', f'XXXXXXX{l4}'])


def fd_ctx(kind, notice=False):
    grp = pick(['in'] * 6 + ['sfb'] * 2 + ['coop', 'nbfc', 'nbfc', 'post', 'fintech', 'fintech', 'nre', 'fcnr'] +
               ['ae'] * 4 + ['ae_isl'] * 3)
    bank = {'in': lambda: pick(IN_BANKS), 'sfb': lambda: pick(SFB), 'coop': lambda: pick(COOP),
            'nbfc': lambda: pick(NBFC), 'post': lambda: POST[0], 'fintech': lambda: pick(SFB[:6]),
            'nre': lambda: pick(IN_BANKS[:13]), 'fcnr': lambda: pick(IN_BANKS[:13]),
            'ae': lambda: pick(AE_BANKS), 'ae_isl': lambda: pick(AE_ISLAMIC)}[grp]()
    country = bank['country']
    cur = {'fcnr': pick(['USD', 'USD', 'GBP', 'EUR'])}.get(grp, 'INR' if country == 'IN' else pick(['AED', 'AED', 'AED', 'USD']))
    lo, hi = {'in': (10000, 5000000), 'sfb': (25000, 1500000), 'coop': (25000, 1000000),
              'nbfc': (25000, 2500000), 'post': (10000, 900000), 'fintech': (5000, 500000),
              'nre': (100000, 5000000), 'fcnr': (5000, 200000), 'ae': (10000, 2000000),
              'ae_isl': (10000, 1500000)}[grp]
    princ = rng.randint(lo, hi)
    if chance(0.7):
        q = pick([1000, 1000, 5000, 100])
        princ = princ // q * q
    princ = max(princ, lo) * 100
    rbase = {'in': (600, 780), 'sfb': (750, 910), 'coop': (650, 820), 'nbfc': (720, 865),
             'post': (690, 750), 'fintech': (780, 910), 'nre': (640, 730), 'fcnr': (420, 540),
             'ae': (310, 470), 'ae_isl': (290, 445)}[grp]
    rate = rng.randrange(rbase[0], rbase[1] + 1, 5)
    if grp in ('ae', 'ae_isl', 'fcnr'):
        months = pick([1, 3, 6, 6, 12, 12, 24])
    elif grp == 'post':
        months = pick([12, 24, 36, 60])
    else:
        months = pick([6, 12, 12, 13, 15, 18, 24, 36, 60, 120]) if chance(0.75) else None
    days = None if months else pick([91, 180, 222, 333, 400, 444, 555, 1000])
    if kind == 'closed' and months and months < 6:
        months = 12
    first, last = person()
    c = dict(kind=kind, notice=notice, grp=grp, bank=bank, bank_name=pick(bank['names']),
             country=country, cur=cur, princ=princ, rate=rate, months=months, days=days,
             islamic=bank['islamic'], first=first, last=last, payout=pick(['cum'] * 3 + ['monthly', 'quarterly']))
    if grp in ('ae', 'ae_isl', 'fcnr', 'post'):
        c['payout'] = 'cum' if grp != 'post' else pick(['cum', 'quarterly'])
    c['fintech'] = pick(FINTECH) if grp == 'fintech' else None
    # dates
    if kind == 'opened':
        start = between(D(2026, 7, 1), D(2026, 12, 27))
    elif kind == 'renewed':
        start = between(D(2026, 7, 1), D(2026, 12, 27))
    elif kind == 'matured' and not notice:
        mat = between(D(2026, 7, 1), D(2026, 12, 27))
        start = None
    elif notice:
        mat = between(D(2027, 1, 2), D(2027, 2, 28))
        start = None
    else:
        start = between(D(2025, 1, 10), D(2026, 9, 30))
    if start is None:
        start = add_months(mat, -months) if months else mat - dt.timedelta(days=days)
    mat = add_months(start, months) if months else start + dt.timedelta(days=days)
    c['start'], c['mat'] = start, mat
    years = (mat - start).days / 365.0
    r = rate / 10000
    if c['payout'] == 'cum':
        if country == 'IN' and grp not in ('fcnr',) and years >= 0.5:
            m = princ * (1 + r / 4) ** (4 * years)
        else:
            m = princ * (1 + r * years)
        c['mat_amt'] = int(round(m))
    else:
        c['mat_amt'] = princ
    c['no'] = fd_no(c)
    if kind == 'closed':
        c['closed_on'] = between(start + dt.timedelta(days=40), min(mat - dt.timedelta(days=5), D(2026, 12, 27)))
    if kind == 'renewed':
        c['old_no'] = c['no'] if chance(0.6) else fd_no(c)
    c['recv'] = {'opened': start, 'renewed': start, 'matured': mat if not notice else mat - dt.timedelta(days=rng.randint(5, 20)),
                 'closed': c.get('closed_on')}[kind]
    c['recv'] = min(c['recv'], D(2026, 12, 28))
    return c


def tenure_s(c):
    if c['months']:
        m = c['months']
        if m % 12 == 0 and chance(0.6):
            y = m // 12
            return pick([f'{y} Year' + ('s' if y > 1 else ''), f'{y} Yr', f'{m} Months'])
        return pick([f'{m} Months', f'{m} months', f'{m}M'])
    return pick([f"{c['days']} Days", f"{c['days']} days"])


class G:
    """FD field printers."""

    def __init__(self, c, d):
        self.c, self.d = c, d
        self.ds = pick(['dmy-', 'dmy/', 'd mon y', 'd-mon-y', 'D-MON-Y', 'd month y', 'iso',
                        'dmy2-', 'dmy2/', 'dmy.', 'mon d, y', 'D-MON-YY', 'ord'])
        self.mfmt = pick(CUR_FMT[c['cur']])
        self.cache = {}
        self.mask = chance(0.55)

    def _once(self, field, fn):
        if field not in self.cache:
            self.cache[field] = fn()
        return self.d.put(field, self.cache[field])

    def bank(self, name=None):
        return self.d.put('bank', name or self.c['bank_name'])

    def no(self):
        return self._once('last4', lambda: fd_mask(self.c['no']) if self.mask else self.c['no'])

    def amt(self, field, v):
        return self._once(field, lambda: money(v, self.c['cur'], fmt=self.mfmt if chance(0.8) else None))

    def princ(self):
        return self.amt('principal_minor', self.c['princ'])

    def matamt(self):
        return self.amt('maturity_amount_minor', self.c['mat_amt'])

    def rate(self):
        return self._once('rate_bps', lambda: rate_s(self.c['rate']))

    def date(self, field, v):
        st = self.ds if chance(0.85) else None
        return self._once(field, lambda: date_s(v, st))

    def start(self):
        return self.date('start_on', self.c['start'])

    def mat(self):
        return self.date('matures_on', self.c['mat'])

    def kind(self, p):
        return self.d.put('kind', p)


def dep_word(c):
    if c['islamic']:
        return pick(['Wakala Deposit', 'Term Investment Deposit', 'Mudaraba Term Deposit', 'Murabaha Deposit'])
    if c['grp'] == 'post':
        return 'Time Deposit'
    if c['grp'] == 'nre':
        return pick(['NRE Fixed Deposit', 'NRE Term Deposit'])
    if c['grp'] == 'fcnr':
        return pick(['FCNR(B) Deposit', 'FCNR Deposit'])
    if c['country'] == 'AE':
        return pick(['Fixed Deposit', 'Term Deposit', 'Time Deposit'])
    if c['grp'] == 'nbfc':
        return pick(['Fixed Deposit', 'Corporate Fixed Deposit', 'FD'])
    return pick(['Fixed Deposit', 'Fixed Deposit', 'Term Deposit', 'FD'])


def rate_label(c):
    return pick(['Expected Profit Rate', 'Expected profit rate (p.a.)', 'Anticipated Profit Rate']) if c['islamic'] \
        else pick(['Rate of Interest', 'Interest Rate', 'ROI', 'Rate (p.a.)', 'Interest rate p.a.'])


def payout_s(c):
    return {'cum': pick(['Cumulative', 'Reinvestment', 'On maturity']),
            'monthly': pick(['Monthly payout', 'Monthly interest']),
            'quarterly': pick(['Quarterly payout', 'Quarterly interest payout'])}[c['payout']]


def fd_rows_core(c, g, with_mat_amt=True):
    rows = [(pick(['Deposit Account No.', 'Deposit No.', 'FD Number', 'Account Number', 'Receipt No.']), g.no()),
            (pick(['Deposit Amount', 'Principal Amount', 'Amount', 'Investment Amount']), g.princ()),
            (rate_label(c), g.rate()), ('Tenure', tenure_s(c)),
            (pick(['Value Date', 'Date of Deposit', 'Start Date', 'Deposit Date', 'Effective Date']), g.start()),
            ('Maturity Date', g.mat())]
    if with_mat_amt and chance(0.8):
        rows.append((pick(['Maturity Amount', 'Maturity Value', 'Expected Maturity Amount' if c['islamic'] else 'Amount on Maturity']), g.matamt()))
    if chance(0.5):
        rows.append(('Interest Payout' if not c['islamic'] else 'Profit Distribution', payout_s(c)))
    if chance(0.4):
        rows.append(('Linked Account', f"XXXX{digits(4)}"))
    if chance(0.3):
        rows.append(('Nominee', pick(['Registered', 'Yes', 'Not registered'])))
    return rows


def fd_email(c, g):
    k, w = c['kind'], dep_word(c)
    bank = g.bank()
    if k == 'opened':
        v = rng.randrange(4)
        subj = pick([f'{w} opened successfully', f'Your {w} booking confirmation', f'{w} Advice',
                     f'Confirmation of {w} No. {g.no()}'])
        if v == 0:
            paras = [f"Thank you for choosing {bank}. Your {w} has been opened successfully. The details are below."]
        elif v == 1:
            paras = [f"We are pleased to confirm that your {w} of {g.princ()} has been booked on {g.start()} at {g.rate()}.",
                     f"It will mature on {g.mat()}."]
        elif v == 2:
            paras = [f"Your request for a new {w} has been processed and the deposit is now active in your {bank} account."]
        else:
            paras = [f"This advice confirms the {w} placed with {bank}. Please preserve this mail for your records."]
        blob = ' '.join(paras + [subj])
        g.kind(next(m.group(0) for k_ in ('opened', 'booked', 'confirm', 'placed', 'new')
                    for m in [re.search(r'\b' + k_ + r'\w*', blob, re.I)] if m))
        rows = fd_rows_core(c, g)
    elif k == 'renewed':
        subj = pick([f'Your {w} has been renewed', f'Auto renewal of {w}', f'{w} renewal advice', 'Deposit rolled over'])
        g.kind(re.search(r'\b(auto[ -])?renew\w*|rolled over', subj, re.I).group(0))
        old = c['old_no']
        paras = [f"Your {w} {('no. ' + fd_mask(old)) if old != c['no'] else ''} has been {pick(['auto renewed', 'renewed', 'auto-renewed'])} on maturity as per your standing instructions.".replace('  ', ' '),
                 f"Renewed principal: {g.princ()}. New {rate_label(c)}: {g.rate()}",
                 f"Renewed on {g.start()} for {tenure_s(c)}; new maturity date {g.mat()}."]
        if old != c['no']:
            paras.append(f"New deposit number: {g.no()}.")
        rows = []
        if chance(0.6):
            rows = [('Deposit No.', g.no()), ('Maturity Value', g.matamt())]
        paras.append(f"- {bank}")
    elif k == 'matured' and not c['notice']:
        subj = pick([f'Your {w} has matured', 'Maturity proceeds credited', f'{w} maturity advice'])
        g.kind('matured' if 'matured' in subj else 'Maturity')
        paras = [f"Your {w} {g.no()} matured on {g.mat()}.",
                 f"The maturity proceeds of {g.matamt()} have been credited to your savings account XXXX{digits(4)}."]
        rows = []
        if chance(0.6):
            rows = [('Original Principal', g.princ()), ('Deposit Date', g.start())]
            if chance(0.5):
                rows.append((rate_label(c), g.rate()))
        paras.append(f"Thank you for banking with {bank}.")
    elif k == 'matured':
        subj = pick([f'Your {w} is maturing soon', 'Maturity intimation', f'{w} maturing on {g.mat()}'])
        g.kind('maturing' if 'maturing' in subj else 'Maturity')
        renew = chance(0.5)
        paras = [f"This is to inform you that your {w} {g.no()} with {bank} will mature on {g.mat()}.",
                 f"Maturity value: {g.matamt()} (principal {g.princ()})." if chance(0.6) else f"Expected maturity value: {g.matamt()}.",
                 'As per your instructions the principal and interest will be renewed for the same period at the prevailing rate.' if renew
                 else 'The proceeds will be credited to your linked account. To renew, visit any branch or use net banking before the maturity date.']
        rows = []
    else:
        subj = pick([f'Premature closure of your {w}', f'{w} closed', 'Your deposit has been closed',
                     f'{w} liquidation confirmation'])
        g.kind('closure' if 'closure' in subj else ('closed' if 'closed' in subj else 'liquidation'))
        pen = pick(['0.50%', '1.00%', '1%', 'Nil'])
        payout = c['princ'] + rng.randint(0, max(1, c['princ'] // 30))
        paras = [f"As requested, your {w} {g.no()} has been closed prematurely on {date_s(c['closed_on'])}.",
                 f"Principal: {g.princ()}. Penalty on premature withdrawal: {pen}.",
                 f"Amount credited: {money(payout, c['cur'])}."]
        if chance(0.5):
            paras.append(f"Booked on {g.start()} at {g.rate()}, original maturity {g.mat()}.")
        paras.append(f"{bank}")
        rows = []
    return subj, paras, rows


def fd_sms(c, g, brand):
    k = c['kind']
    a = pick(['A/c', 'Acct', 'FD A/c', 'TD A/c', 'Deposit'])
    if k == 'opened':
        return (f"Dear Customer, {dep_word(c)} {a} {g.no()} {g.kind('opened')} on {g.start()} for {g.princ()} @{g.rate()}, "
                f"maturity dt {g.mat()}" + (f", maturity amt {g.matamt()}" if chance(0.6) else '') + f". -{g.bank(brand)}")
    if k == 'renewed':
        return (f"Your {dep_word(c)} {g.no()} has been {g.kind('renewed')} for {g.princ()} @ {g.rate()} till {g.mat()}. -{g.bank(brand)}")
    if k == 'matured' and not c['notice']:
        return (f"{g.bank(brand)}: {dep_word(c)} {a} {g.no()} {g.kind('matured')} on {g.mat()}. Amt {g.matamt()} credited to your SB a/c.")
    if k == 'matured':
        return (f"Dear Customer, your {dep_word(c)} {g.no()} is due for {g.kind('maturity')} on {g.mat()}. Maturity amt {g.matamt()}. -{g.bank(brand)}")
    return (f"{dep_word(c)} {a} {g.no()} {g.kind('closed')} prematurely. Principal {g.princ()}. Proceeds credited to linked a/c. -{g.bank(brand)}")


def fd_wa(c, g, brand):
    k = c['kind']
    title = {'opened': 'FD Booked ✅', 'renewed': 'FD Renewed 🔁', 'matured': 'FD Matured 💰' if not c['notice'] else 'FD maturing soon ⏰',
             'closed': 'FD Closed'}[k]
    g.kind(title.split()[1])
    lines = [f"*{title}*", '', f"Hi {c['first']},", f"Bank: {g.bank(brand)}", f"FD No: {g.no()}"]
    if k in ('opened', 'renewed'):
        lines += [f"Amount: *{g.princ()}*", f"Rate: {g.rate()}", f"Matures on: {g.mat()}"]
    elif k == 'matured':
        lines += [f"Maturity date: {g.mat()}", f"Maturity amount: *{g.matamt()}*"]
    else:
        lines += [f"Principal: {g.princ()}"]
    lines += ['', '_This is an automated message. Do not share OTP with anyone._']
    return '\n'.join(lines)


def fd_digest(c, g, app):
    k = c['kind']
    bank = g.bank()
    if k == 'opened':
        item = f"• Your FD of {g.princ()} with {bank} at {g.rate()} is {g.kind('booked')}. Maturity on {g.mat()}."
    elif k == 'renewed':
        item = f"• FD {g.no()} with {bank} {g.kind('renewed')}: {g.princ()} till {g.mat()} at {g.rate()}."
    elif k == 'matured' and not c['notice']:
        item = f"• FD {g.no()} with {bank} {g.kind('matured')} on {g.mat()}; {g.matamt()} paid to your bank account."
    elif k == 'matured':
        item = f"• FD {g.no()} with {bank} {g.kind('matures')} on {g.mat()} ({g.matamt()})."
    else:
        item = f"• FD {g.no()} with {bank} {g.kind('closed')} early; principal {g.princ()}."
    others = rng.sample(['• New: 9.1% FD from a partner bank', '• Your portfolio grew 0.6% this week',
                         '• Refer a friend and get a reward', '• DICGC insures deposits up to Rs 5 lakh per bank'], 2)
    return '\n'.join([f'{app} updates', ''] + [others[0], item, others[1]] + ['', 'Open the app for details.'])


def make_fd_positive(kind, notice=False):
    c = fd_ctx(kind, notice)
    d = Doc()
    g = G(c, d)
    chan = pick(['email_plain'] * 6 + ['email_html'] * 5 + ['sms'] * 4 + ['whatsapp'] * 2 +
                ['pdf_text'] * 2 + (['app_digest'] * 3 if c['fintech'] else ['app_digest']))
    if c['fintech'] and chance(0.6):
        chan = 'app_digest' if chance(0.5) else 'email_html'
    brand = min(c['bank']['names'], key=len)
    tags = [c['grp']] + (['notice'] if notice else [])
    langs = []
    if c['country'] == 'IN' and chance(0.2):
        langs.append(pick(['hindi', 'malayalam', 'kannada']))
    if c['country'] == 'AE' and chance(0.25):
        langs.append('arabic')
    tags += langs
    subject = ''
    dom = c['bank']['domain']
    frm = f"{brand} <{pick(['alerts', 'noreply', 'deposits', 'customercare', 'donotreply', 'estatement'])}@{dom}>"
    if chan == 'sms':
        sid = pick(c['bank']['sms'])
        frm = f"{pick(['VM', 'AD', 'JD', 'BZ', 'VK', 'JM'])}-{sid}" if c['country'] == 'IN' else sid
        body = fd_sms(c, g, brand)
    elif chan == 'whatsapp':
        num_ = f"+91 {nz_digits(5)} {digits(5)}" if c['country'] == 'IN' else f"+971 {rng.randint(2, 9)} {nz_digits(7)}"
        frm = f"{brand} WhatsApp Banking <{num_}>"
        body = fd_wa(c, g, brand)
    elif chan == 'app_digest':
        app = c['fintech'][0] if c['fintech'] else f'{brand} mobile'
        dom2 = c['fintech'][1] if c['fintech'] else dom
        frm = f"{app} <updates@{dom2}>"
        subject = f'Your {app} updates'
        body = fd_digest(c, g, app)
    else:
        subject, paras, rows = fd_email(c, g)
        if c['fintech']:
            frm = f"{c['fintech'][0]} <hello@{c['fintech'][1]}>"
            paras = [f"Your FD on {c['fintech'][0]} is with our partner bank {g.bank()}."] + paras
            tags.append('fintech_app')
        greet = pick([f"Dear {c['first']} {c['last']},", 'Dear Customer,', f"Dear {c['last'].upper()} {c['first'].upper()},",
                      'Dear Valued Customer,', f"Hi {c['first']},"])
        clos = [pick(['Regards,', 'Warm regards,', 'Yours sincerely,']), brand]
        if chan == 'pdf_text':
            title = {'opened': pick(['Fixed Deposit Advice', 'Deposit Confirmation Receipt', 'Term Deposit Confirmation']),
                     'renewed': pick(['Deposit Renewal Advice', 'Renewal Confirmation']),
                     'matured': 'Maturity Advice' if not c['notice'] else 'Maturity Intimation',
                     'closed': 'Deposit Closure Advice'}[c['kind']]
            body = pdf_text([c['bank_name'], pick(STREETS), f"Branch: {pick(['Andheri West', 'Deira', 'Kakkanad', 'Koramangala', 'Al Barsha', 'Karama'])}"],
                            title, rows or fd_rows_core(c, g, with_mat_amt=c['kind'] != 'closed'),
                            paras, noise_lines(c['country'], 2, 'bank'))
            if c['bank_name'] in body:
                d.put('bank', c['bank_name'])
        else:
            body = wrap_email(c['country'], chan, d, brand, subject, greet, paras, rows, clos, langs=langs,
                              noise='bank')
            if chan == 'email_plain' and chance(0.15):
                uf, ul = person()
                um = fake_user_mail(uf, ul)
                body = forward(body, subject, frm, date_s(c['recv'], 'wd'), um)
                subject = 'Fwd: ' + subject
                frm = f'{uf} {ul} <{um}>'
                tags.append('forward')
    tags.append(chan)
    e = build_fd_expect(c, d)
    return c, d, dict(channel=chan, tags=tags, frm=frm, subject=subject, body=body, expect=e)


def build_fd_expect(c, d):
    ev = d.ev
    e = {'kind': c['kind'], 'bank': c['bank_name'], 'bank_aliases': c['bank']['aliases'],
         'country': c['country']}
    if c['notice']:
        e['kind_alt'] = 'renewed'
    if any(f in ev for f in ('principal_minor', 'maturity_amount_minor')):
        e['currency'] = c['cur']
    if 'principal_minor' in ev:
        e['principal_minor'] = c['princ']
    if 'rate_bps' in ev:
        e['rate_bps'] = c['rate']
    if 'start_on' in ev:
        e['start_on'] = iso(c['start'])
    if 'matures_on' in ev:
        e['matures_on'] = iso(c['mat'])
    if 'maturity_amount_minor' in ev and c['kind'] != 'closed':
        e['maturity_amount_minor'] = c['mat_amt']
    if 'last4' in ev:
        e['last4'] = last4_of(ev['last4'])
    return e


# =============================================================== negatives
def neg_render(region, chan, brand, subject, paras, rows=(), noise='ins'):
    rows = list(rows)
    if chan == 'email_html':
        return html_doc(subject, paras, rows, noise_lines(region, 2, noise), brand)
    if chan == 'pdf_text':
        return pdf_text([brand, pick(STREETS)], subject, rows, paras, noise_lines(region, 1, noise))
    out = []
    for p in paras:
        out += [p, '']
    if rows:
        out += rows_plain(rows) + ['']
    out += noise_lines(region, rng.randint(1, 2), noise)
    return '\n'.join(out)


def any_ins(region=None):
    region = region or pick(['IN', 'IN', 'AE'])
    pool = (GEN_IN + HEALTH_IN + LIFE_IN) if region == 'IN' else (GEN_AE + TAKAFUL_AE + LIFE_AE)
    return region, pick(pool)


def neg_ins(cls):
    """One insurance look-alike: (channel, from, subject, body)."""
    region, ins = any_ins()
    brand = min(ins['names'], key=len)
    cur = 'INR' if region == 'IN' else 'AED'
    first, last = person()
    chan = pick(['email_plain', 'email_html', 'email_html'])
    frm = f"{brand} <{pick(['noreply', 'care', 'marketing', 'news'])}@{ins['domain']}>"
    when = between(D(2026, 9, 1), D(2027, 3, 31))
    pn = policy_no(region)
    if cls == 'newsletter':
        subj = pick(['Your monthly wellness newsletter', 'Insurance insights: December edition',
                     '5 reasons to review your cover this year'])
        paras = [f"Hi {first}, here is what is new at {brand} this month.",
                 'Did you know? Renewing your health insurance on time keeps your waiting period credits intact.',
                 f"Premiums for term plans can be up to 8% lower when you buy before your next birthday.",
                 'Read: How to file a cashless claim in 3 steps.', 'Webinar: Planning for medical inflation, 18 January.']
        return chan, frm, subj, neg_render(region, chan, brand, subj, paras)
    if cls == 'policy_servicing':
        what = pick(['nominee details', 'communication address', 'registered mobile number', 'e-mail address',
                     'bank account details for claim payouts', 'KYC details'])
        subj = pick([f'Request processed: change of {what}', 'Endorsement issued for your policy',
                     f'Your service request has been completed'])
        paras = [f"Dear {first} {last}, as requested we have updated the {what} for policy {pn}.",
                 'This change does not affect your cover or premium. No additional premium is payable.',
                 f"Service request no. SR{nz_digits(8)} closed on {date_s(when)}."]
        return chan, frm, subj, neg_render(region, chan, brand, subj, paras)
    if cls == 'warranty':
        shop = pick(['Croma', 'Reliance Digital', 'Sharaf DG', 'Jumbo Electronics', 'Vijay Sales'])
        item = pick(['Samsung 55" TV', 'LG washing machine', 'iPhone 16', 'Dell laptop', 'Bosch dishwasher'])
        price = money(rng.randint(1500, 9000) * 100, cur)
        subj = pick(['Your extended warranty is active', 'Protection plan confirmation', 'Your warranty plan renews soon'])
        paras = [f"Thank you for buying the extended warranty for your {item} from {shop}.",
                 f"Plan price: {price}. Valid till {date_s(when + dt.timedelta(days=700))}.",
                 'To raise a repair request call our helpline with your invoice number.']
        frm = f"{shop} <care@{shop.lower().replace(' ', '')}.example>"
        return chan, frm, subj, neg_render(region, chan, shop, subj, paras, noise='neutral')
    if cls == 'membership_renews':
        svc, price = pick([('Amazon Prime', 1499 if region == 'IN' else 16), ('Gold\'s Gym', 2500 if region == 'IN' else 349),
                           ('Careem Plus', 19), ('noon VIP', 25), ('Spotify Premium', 119 if region == 'IN' else 22),
                           ('Swiggy One', 299), ('Costco Executive Membership', 120), ('Club Mahindra', 18000)])
        subj = pick([f'Your {svc} membership renews soon', f'{svc}: renewal reminder', 'Your subscription will auto-renew'])
        paras = [f"Hi {first}, your {svc} membership will renew automatically on {date_s(when)}.",
                 f"Renewal amount: {money(price * 100, 'AED' if svc in ('Careem Plus', 'noon VIP') else cur)} charged to your card ending {digits(4)}.",
                 'You can cancel anytime before the renewal date from your account settings.']
        frm = f"{svc} <no-reply@{svc.split()[0].lower().replace(chr(39), '')}.example>"
        return chan, frm, subj, neg_render(region, chan, svc, subj, paras, noise='neutral')
    if cls == 'car_service':
        dealer = pick(['Al-Futtaim Toyota', 'Arabian Automobiles', 'Maruti Suzuki Arena', 'Hyundai Service', 'Tata Motors Service'])
        subj = pick(['Your car is due for service', 'Service appointment confirmed', 'Periodic maintenance reminder'])
        paras = [f"Dear {first}, your vehicle {plate(region)} is due for its {pick(['10,000', '20,000', '40,000'])} km service on {date_s(when)}.",
                 f"Estimated cost: {money(rng.randint(400, 9000) * 100, cur)}. Free pick-up and drop available.",
                 'Tip: check that your motor insurance is valid before the service visit.']
        frm = f"{dealer} <service@dealer.example>"
        return chan, frm, subj, neg_render(region, chan, dealer, subj, paras, noise='neutral')
    if cls == 'travel_booking':
        air = pick(['Emirates', 'IndiGo', 'Air India Express', 'flydubai', 'Akasa Air'])
        subj = pick(['Your e-ticket and itinerary', 'Booking confirmed', 'Trip confirmation'])
        paras = [f"Booking reference {alnum(6)}. Passenger: {first} {last}.",
                 f"{pick(['DXB', 'COK', 'BOM', 'BLR'])} to {pick(['LHR', 'SIN', 'DEL', 'MCT'])} on {date_s(when)}.",
                 f"Total fare: {money(rng.randint(400, 4000) * 100, cur)}.",
                 pick(['Travel insurance: Not opted.', f"Add travel protection for {money(rng.randint(20, 80) * 100, cur)} before departure.",
                       'Travel insurance is recommended for international trips.'])]
        frm = f"{air} <bookings@{air.lower().replace(' ', '')}.example>"
        return chan, frm, subj, neg_render(region, chan, air, subj, paras, noise='neutral')
    if cls == 'otp':
        code = nz_digits(6)
        body = pick([f"{code} is your OTP to log in to the {brand} customer portal. Valid for 10 minutes. Do not share it with anyone.",
                     f"Use OTP {code} to verify your mobile number for policy {masked(pn)}. -{brand}",
                     f"Dear Customer, OTP for downloading your policy document is {code}. {brand} never asks for your OTP."])
        frm = f"VM-{pick(ins['sms'])}" if region == 'IN' else pick(ins['sms'])
        return 'sms', frm, '', body
    if cls == 'auto_reply':
        subj = 'Re: ' + pick(['Policy query', 'Claim status', 'Renewal premium', 'Request for policy copy'])
        paras = [f"Thank you for writing to {brand}. Your request has been registered with reference number SR{nz_digits(9)}.",
                 'Our team will get back to you within 2 working days. Please do not reply to this automated message.',
                 'For urgent claims assistance, call our 24x7 helpline.']
        return 'email_plain', frm, subj, neg_render(region, 'email_plain', brand, subj, paras)
    if cls == 'quote_marketing':
        v = rng.randrange(3)
        if v == 0:
            subj = 'Your car insurance quote is ready'
            paras = [f"Hi {first}, based on the details you entered, the best quote for your car is {money(rng.randint(900, 30000) * 100, cur)} from {brand}.",
                     'This quote is valid for 7 days. Buy now to get instant policy issuance.']
        elif v == 1:
            subj = pick(['Health cover of 1 crore starting at Rs 25/day', 'Protect your family today'])
            paras = [f"{brand} brings you comprehensive health insurance with sum insured up to {money(10000000 * 100, 'INR', words=True)}.",
                     'No medical tests up to age 45. Buy online in 5 minutes.']
        else:
            subj = 'Compare and save on renewal'
            paras = ['Car insurance renewal coming up? Compare 20+ insurers and save up to 85% on premium.',
                     'Get a quote in 30 seconds. No paperwork.']
            b = pick(BROKER[region])
            frm = f"{b[0]} <offers@{b[1]}>"
        return chan, frm, subj, neg_render(region, chan, brand, subj, paras)
    if cls == 'health_checkup':
        subj = pick(['Your annual health check-up is booked', 'Preventive health check-up appointment'])
        paras = [f"Dear {first}, your complimentary health check-up under policy {pn} is booked for {date_s(when)} at {pick(HOSP)}.",
                 'Please come fasting for 10 to 12 hours. Carry your e-card and photo ID.']
        return chan, frm, subj, neg_render(region, chan, brand, subj, paras)
    if cls == 'vehicle_registration':
        subj = pick(['Vehicle registration renewal reminder', 'Your PUC certificate expires soon'])
        paras = [f"Your vehicle registration for {plate(region)} expires on {date_s(when)}.",
                 'A valid insurance policy and passed technical test are required to renew registration.',
                 f"Renewal fee: {money(rng.randint(350, 900) * 100, cur)}."]
        frm = pick(['RTA <noreply@rta.example>', 'Parivahan <noreply@parivahan.example>'])
        return chan, frm, subj, neg_render(region, chan, 'Transport Authority', subj, paras, noise='neutral')
    if cls == 'software_renewal':
        svc = pick(['Microsoft 365 Family', 'Google One 2 TB', 'Norton 360', 'GoDaddy domain', 'iCloud+'])
        subj = f'Your {svc} subscription will renew'
        paras = [f"Your {svc} plan renews on {date_s(when)} for {money(rng.randint(100, 6000) * 100, cur)}.",
                 'Your payment method on file will be charged. Manage your plan any time.']
        frm = f"{svc.split()[0]} <billing@{svc.split()[0].lower()}.example>"
        return chan, frm, subj, neg_render(region, chan, svc, subj, paras, noise='neutral')
    if cls == 'card_cover_notice':
        bank = pick(BANCA[region])
        subj = 'Complimentary insurance benefits on your card'
        paras = [f"Your {bank[0]} credit card comes with complimentary air accident cover of {money(pick([5000000, 10000000]) * 100, cur, words=True)}.",
                 'Lost card liability cover is also included. No premium is charged for these benefits.',
                 'Terms apply. Cover is provided under a group policy held by the bank.']
        frm = f"{bank[0]} <cards@{bank[1]}>"
        return chan, frm, subj, neg_render(region, chan, bank[0], subj, paras, noise='bank')
    if cls == 'claim_feedback':
        subj = 'How was your claim experience?'
        paras = [f"Dear {first}, we recently closed your claim {pick(['CLM/2026/', 'RR-'])}{nz_digits(7)}.",
                 'Please take 1 minute to rate your experience. Your feedback helps us serve you better.',
                 '[Rate us 1 2 3 4 5]']
        return chan, frm, subj, neg_render(region, chan, brand, subj, paras)
    if cls == 'wellness_points':
        subj = pick(['You earned wellness points!', 'Your Active Rewards summary'])
        paras = [f"Great job {first}! You walked 10,000 steps on 18 days last month and earned {rng.randint(100, 900)} points.",
                 'Points can be redeemed for up to 30% off your next renewal premium.']
        return chan, frm, subj, neg_render(region, chan, brand, subj, paras)
    if cls == 'loan_protect_offer':
        bank = pick(BANCA[region])
        subj = 'Protect your home loan with a credit shield'
        paras = [f"Secure your family against your loan EMIs with a single premium credit life plan from {brand}.",
                 f"Cover equal to your outstanding loan. One-time premium from {money(rng.randint(3000, 20000) * 100, cur)}.",
                 'Apply in the app in 2 minutes.']
        frm = f"{bank[0]} <offers@{bank[1]}>"
        return chan, frm, subj, neg_render(region, chan, bank[0], subj, paras)
    if cls == 'app_promo_digest':
        app = pick(BROKER[region])[0]
        body = '\n'.join([f'Your {app} weekly digest', '', '• Health insurance premiums rising next year? Lock in today',
                          '• Term plan for Rs 1 Crore from Rs 490/month', '• Read: what is a co-payment?', '',
                          'Open the app for more.'])
        return 'app_digest', f'{app} <digest@notify.example>', f'Your {app} weekly digest', body
    if cls == 'whatsapp_promo':
        body = (f"*Hi {first}!* 👋\nGet *15% off* on {brand} motor insurance renewals this month.\n"
                f"Reply YES to get a call back.\n_Reply STOP to opt out_")
        return 'whatsapp', f"{brand} via WhatsApp Business <+971 4 {nz_digits(7)}>", '', body
    raise ValueError(cls)


INS_NEG = [('newsletter', 3), ('policy_servicing', 5), ('warranty', 3), ('membership_renews', 4),
           ('car_service', 2), ('travel_booking', 3), ('otp', 3), ('auto_reply', 2),
           ('quote_marketing', 4), ('health_checkup', 2), ('vehicle_registration', 1),
           ('software_renewal', 2), ('card_cover_notice', 2), ('claim_feedback', 1),
           ('wellness_points', 2), ('loan_protect_offer', 1), ('app_promo_digest', 1),
           ('whatsapp_promo', 1)]


def neg_dep(cls):
    grp = pick(['in', 'in', 'ae'])
    bank = pick(IN_BANKS + SFB if grp == 'in' else AE_BANKS + AE_ISLAMIC)
    region = bank['country']
    cur = 'INR' if region == 'IN' else 'AED'
    brand = min(bank['names'], key=len)
    first, last = person()
    chan = pick(['email_plain', 'email_html', 'email_html', 'sms'])
    frm = f"{brand} <{pick(['alerts', 'offers', 'noreply', 'estatement'])}@{bank['domain']}>"
    sms_frm = f"VM-{bank['sms'][0]}" if region == 'IN' else bank['sms'][0]
    when = between(D(2026, 8, 1), D(2026, 12, 27))
    acct = f"XX{digits(4)}"

    def out(subj, paras, rows=()):
        if chan == 'sms':
            return 'sms', sms_frm, '', ' '.join(paras)[:300]
        return chan, frm, subj, neg_render(region, chan, brand, subj, paras, rows, noise='bank')
    if cls == 'fd_rate_promo':
        r = rng.randrange(700, 900, 5) / 100 if region == 'IN' else rng.randrange(350, 480, 5) / 100
        return out(pick(['Earn more with our Fixed Deposits', f'Special FD rate of {r:.2f}% p.a.', 'Limited period deposit offer']),
                   [f"Book a Fixed Deposit with {brand} and earn up to {r:.2f}% p.a. for {pick(['444 days', '15 months', '1 year', '3 years'])}.",
                    f"Example: {money(100000 * 100, cur)} grows to {money(int(100000 * (1 + r / 100)) * 100, cur)} on maturity.",
                    'Senior citizens get an additional 0.50%. Book in 2 minutes on the app.'])
    if cls == 'rd':
        if chance(0.5):
            return out('Recurring Deposit instalment debited',
                       [f"Your RD instalment of {money(rng.randint(10, 200) * 10000, cur)} for RD a/c {acct} has been debited on {date_s(when)}.",
                        f"Instalments paid: {rng.randint(2, 30)} of 36."])
        return out('Start a Recurring Deposit today',
                   [f"Save every month with a {brand} Recurring Deposit at {rng.randrange(600, 750, 5) / 100:.2f}% p.a.",
                    'Start with as little as 500 per month and watch your savings grow.'])
    if cls == 'loan_offer':
        return out(pick(['Pre-approved personal loan for you', 'Your loan offer is waiting']),
                   [f"Congratulations {first}! You are pre-approved for a personal loan of {money(rng.randint(50, 500) * 100000, cur)} at {rng.randrange(599, 1499, 25) / 100:.2f}% p.a.",
                    f"Offer valid till {date_s(when + dt.timedelta(days=20))}. Disbursal in minutes."])
    if cls == 'savings_interest':
        return out('Interest credited to your account',
                   [f"Interest of {money(rng.randint(100, 900000), cur)} has been credited to your Savings A/c {acct} on {date_s(when)}.",
                    f"Available balance: {money(rng.randint(10000, 5000000) * 100, cur)}."])
    if cls == 'sip':
        fund = pick(['Parag Parikh Flexi Cap Fund', 'HDFC Mid-Cap Opportunities Fund', 'Axis Bluechip Fund', 'SBI Small Cap Fund'])
        return out('SIP instalment processed',
                   [f"Your SIP of {money(rng.randint(10, 250) * 50000, 'INR')} in {fund} - Direct Growth was processed on {date_s(when)}.",
                    f"Units allotted: {rng.randint(10, 999)}.{digits(3)} at NAV {rng.randint(20, 400)}.{digits(4)}. Folio {nz_digits(8)}/{digits(2)}."])
    if cls == 'card_statement':
        return out(pick(['Your credit card statement is ready', 'Credit Card e-statement']),
                   [f"Statement for card ending {digits(4)} dated {date_s(when)}.",
                    f"Total amount due: {money(rng.randint(1000, 900000) * 100 + rng.randint(0, 99), cur)}. Minimum due: {money(rng.randint(100, 5000) * 100, cur)}.",
                    f"Payment due date: {date_s(when + dt.timedelta(days=20))}."])
    if cls == 'emi_reminder':
        return out('EMI due reminder',
                   [f"EMI of {money(rng.randint(2000, 90000) * 100, cur)} for loan a/c {acct} is due on {date_s(when)}.",
                    'Please maintain sufficient balance to avoid bounce charges.'])
    if cls == 'cashback':
        return out('You earned cashback!',
                   [f"{money(rng.randint(5, 500) * 100, cur)} cashback has been credited for your recent spends on {date_s(when)}.",
                    'Keep spending with your card to earn more.'])
    if cls == 'broker_bonds_marketing':
        plat = pick(['Wint Wealth', 'GoldenPi', 'Grip Invest', 'IndiaBonds', 'Zerodha', 'Groww'])
        r = rng.randrange(850, 1250, 25) / 100
        frm2 = f"{plat} <hello@{plat.lower().replace(' ', '')}.example>"
        body = neg_render('IN', 'email_html', plat, 'Fixed returns', noise='neutral', paras=[
            f"Earn up to {r:.2f}% fixed returns with corporate bonds, better than a fixed deposit.",
            f"New NCD issue opens {date_s(when)}. Minimum investment {money(10000 * 100, 'INR')}.",
            'Invest in T-Bills and G-Secs from Rs 1,000. Returns are fixed till maturity.'])
        return 'email_html', frm2, pick(['Better than FD: fixed income at ' + f'{r:.2f}%', 'New bond issue opens tomorrow']), body
    if cls == 'expense_tool':
        app = pick(['Splitwise', 'Expensify', 'Zoho Expense'])
        return 'email_plain', f"{app} <notifications@{app.lower()}.example>", f'{app}: new expense added', \
            '\n'.join([f"{first} added 'Goa trip deposit' for {money(rng.randint(500, 20000) * 100, cur)}.",
                       f"You owe {money(rng.randint(100, 5000) * 100, cur)}.", '', 'Settle up in the app.'])
    if cls == 'fd_otp':
        return 'sms', sms_frm, '', f"{nz_digits(6)} is the OTP to book a Fixed Deposit of {money(rng.randint(10, 500) * 100000, cur)} on {brand} net banking. Do not share it with anyone."
    if cls == 'mf_redemption':
        return out('Redemption processed',
                   [f"Your redemption request for {rng.randint(10, 999)}.{digits(3)} units of {pick(['Kotak Liquid Fund', 'ICICI Pru Savings Fund', 'Nippon India Low Duration Fund'])} has been processed.",
                    f"Amount of {money(rng.randint(5000, 500000) * 100, 'INR')} credited to your bank account on {date_s(when)}."])
    if cls == 'interest_certificate':
        return out('Interest certificate for your deposits',
                   [f"Please find attached the interest certificate for your term deposits with {brand} for FY 2025-26.",
                    f"Total interest paid: {money(rng.randint(5000, 300000) * 100, cur)}. TDS deducted: {money(rng.randint(500, 30000) * 100, cur)}.",
                    'The password is your date of birth in DDMMYYYY format.'])
    if cls == 'fd_nominee':
        return out('Nominee registered',
                   [f"Nominee has been registered for your Fixed Deposit a/c {acct} on {date_s(when)}.",
                    'If you did not request this change, call us immediately.'])
    if cls == 'rate_revision':
        return out('Revision in deposit interest rates',
                   [f"Interest rates on Fixed Deposits are revised with effect from {date_s(when)}.",
                    f"1 year: {rng.randrange(600, 750, 5) / 100:.2f}% | 2 years: {rng.randrange(600, 750, 5) / 100:.2f}% | 5 years: {rng.randrange(600, 750, 5) / 100:.2f}%",
                    'Existing deposits continue at the contracted rate till maturity.'])
    if cls == 'loan_closed':
        return out('Your loan account has been closed',
                   [f"Your {pick(['car loan', 'personal loan', 'home loan'])} account {acct} has been closed on {date_s(when)} after full repayment of {money(rng.randint(50000, 3000000) * 100, cur)}.",
                    'The no objection certificate will be sent to your registered address.'])
    if cls == 'gold_loan_renewal':
        return out('Gold loan renewal due',
                   [f"Your gold loan a/c {acct} of {money(rng.randint(20000, 500000) * 100, 'INR')} matures on {date_s(when)}.",
                    'Pay the interest and renew it online to avoid auction of the pledged ornaments.'])
    if cls == 'account_statement':
        return out('Your account statement for November 2026',
                   [f"Your e-statement for Savings A/c {acct} for the period 01-11-2026 to 30-11-2026 is attached.",
                    f"Closing balance: {money(rng.randint(1000, 9000000) * 100, cur)}."])
    if cls == 'sweep_promo':
        return out('Earn FD returns on your savings',
                   ['Activate auto sweep to move surplus balance above 50,000 into a Fixed Deposit automatically.',
                    'Withdraw any time. Earn fixed deposit interest on idle money.'])
    if cls == 'dividend':
        return out('Dividend credited',
                   [f"Dividend of {money(rng.randint(100, 50000) * 100, 'INR')} from {pick(['Infosys Ltd', 'ITC Ltd', 'HDFC Bank Ltd'])} credited to your account on {date_s(when)}."])
    raise ValueError(cls)


DEP_NEG = [('fd_rate_promo', 4), ('rd', 3), ('loan_offer', 2), ('savings_interest', 3), ('sip', 2),
           ('card_statement', 2), ('emi_reminder', 2), ('cashback', 1), ('broker_bonds_marketing', 3),
           ('expense_tool', 2), ('fd_otp', 2), ('mf_redemption', 2), ('interest_certificate', 2),
           ('fd_nominee', 2), ('rate_revision', 2), ('loan_closed', 2), ('gold_loan_renewal', 1),
           ('account_statement', 1), ('sweep_promo', 1), ('dividend', 1)]


# =============================================================== CAS
def isin_check(body):
    s = ''.join(str(int(ch, 36)) for ch in body)
    total = 0
    for i, ch in enumerate(reversed(s)):
        v = int(ch)
        if i % 2 == 0:
            v *= 2
            if v > 9:
                v -= 9
        total += v
    return str((10 - total % 10) % 10)


def mk_isin(body):
    assert len(body) == 11, body
    return body + isin_check(body)


def issuer4():
    return f"{digits(3)}{pick('ABCDEFGHJKLMN')}"


CORP_ISSUERS = ['Shriram Finance', 'Muthoot Finance', 'Bajaj Finance', 'Tata Capital', 'L&T Finance',
                'IIFL Finance', 'Indiabulls Housing', 'Mahindra Finance', 'Piramal Capital',
                'Cholamandalam Investment', 'Edelweiss Financial', 'Kosamattam Finance']
PSU_TF = ['NHAI', 'IRFC', 'REC', 'PFC', 'HUDCO', 'NHB', 'IIFCL']
BANK_B = ['SBI', 'Bank of Baroda', 'Canara Bank', 'Union Bank of India', 'HDFC Bank', 'Axis Bank']
STATES = [('Maharashtra', 'MH', '22'), ('Karnataka', 'KA', '19'), ('Tamil Nadu', 'TN', '31'),
          ('Kerala', 'KL', '20'), ('Gujarat', 'GJ', '13'), ('Uttar Pradesh', 'UP', '33')]
EQUITIES = ['INFOSYS LIMITED', 'HDFC BANK LIMITED', 'RELIANCE INDUSTRIES LTD', 'TATA CONSULTANCY SERVICES LTD',
            'ITC LIMITED', 'ASIAN PAINTS LIMITED', 'LARSEN AND TOUBRO LTD', 'BHARTI AIRTEL LIMITED',
            'TITAN COMPANY LIMITED', 'SUN PHARMACEUTICAL INDUSTRIES LTD']
TRUSTS = ['EMBASSY OFFICE PARKS REIT', 'MINDSPACE BUSINESS PARKS REIT', 'INDIA GRID TRUST (InvIT)',
          'BROOKFIELD INDIA REAL ESTATE TRUST', 'POWERGRID INFRASTRUCTURE INVESTMENT TRUST']
FUNDS = ['NIPPON INDIA ETF GOLD BEES', 'SBI NIFTY 50 ETF', 'PARAG PARIKH FLEXI CAP FUND - DIRECT PLAN GROWTH',
         'HDFC LIQUID FUND - DIRECT GROWTH', 'ICICI PRUDENTIAL NIFTY NEXT 50 INDEX FUND', 'MOTILAL OSWAL NASDAQ 100 ETF']


def mk_debt(kind, stmt):
    """A debt holding: dict with label values and how its name prints."""
    h = {'kind': kind}
    if kind == 'ncd':
        iss = pick(CORP_ISSUERS)
        cpn = rng.randrange(800, 1100, 5)
        mat = between(D(2027, 3, 1), D(2031, 12, 28))
        h.update(security='corporateBond', coupon=cpn, mat=mat, face=1000 * 100,
                 units=rng.randint(10, 600), price=rng.randint(98500, 104500) / 100,
                 isin=mk_isin(f"INE{issuer4()}{pick(['07', '08'])}{alnum(2)}"))
        nm_style = rng.randrange(3)
        h['name'] = [f"{iss.upper()} {cpn / 100:.2f}% NCD SR {pick(['I', 'II', 'III', 'IV'])} {date_s(mat, 'DMONYY')}",
                     f"SEC RED NCD {cpn / 100:.2f}% {iss} {mat.year}",
                     f"{iss} Limited Secured NCD"][nm_style]
        h['name_has'] = [{'coupon', 'date'}, {'coupon', 'year'}, set()][nm_style]
    elif kind == 'psu_tf':
        iss = pick(PSU_TF)
        cpn = rng.randrange(700, 900, 1)
        mat = between(D(2027, 1, 10), D(2036, 3, 28))
        h.update(security='corporateBond', coupon=cpn, mat=mat, face=1000 * 100,
                 units=rng.randint(20, 1500), price=rng.randint(100000, 112000) / 100,
                 isin=mk_isin(f"INE{issuer4()}07{alnum(2)}"))
        nm_style = rng.randrange(2)
        h['name'] = [f"{iss} {cpn / 100:.2f}% TAX FREE BONDS {mat.year} SR-{pick(['1A', '2B', 'IIA', '3'])}",
                     f"{iss} TF {cpn / 100:.2f}% {date_s(mat, 'DMONYYYY')}"][nm_style]
        h['name_has'] = [{'coupon', 'year'}, {'coupon', 'date'}][nm_style]
    elif kind == 'bank_bond':
        iss = pick(BANK_B)
        cpn = rng.randrange(700, 820, 1)
        mat = between(D(2030, 1, 10), D(2039, 12, 20))
        h.update(security='corporateBond', coupon=cpn, mat=mat, face=100000 * 100,
                 units=rng.randint(1, 12), price=rng.randint(9950000, 10400000) / 100,
                 isin=mk_isin(f"INE{issuer4()}08{alnum(2)}"))
        h['name'] = f"{iss.upper()} {cpn / 100:.2f}% INFRA BONDS {mat.year}"
        h['name_has'] = {'coupon', 'year'}
    elif kind == 'at1':
        iss = pick(BANK_B[:4])
        cpn = rng.randrange(750, 900, 5)
        h.update(security='corporateBond', coupon=cpn, mat=None, perpetual=True, face=100000 * 100,
                 units=rng.randint(1, 6), price=rng.randint(9900000, 10300000) / 100,
                 isin=mk_isin(f"INE{issuer4()}08{alnum(2)}"))
        h['name'] = pick([f"{iss.upper()} {cpn / 100:.2f}% BASEL III AT1 PERPETUAL BONDS SR {pick(['I', 'II'])}",
                          f"{iss} Perpetual Bond {cpn / 100:.2f}% (AT1)"])
        h['name_has'] = {'coupon', 'perpetual'}
    elif kind == 'gsec':
        cpn = rng.randrange(640, 760, 1)
        y = rng.randint(2028, 2054)
        mat = between(D(y, 1, 5), D(y, 12, 20))
        h.update(security='government', coupon=cpn, mat=mat, face=100 * 100,
                 units=rng.randint(100, 8000), price=rng.randint(9600, 10550) / 100,
                 isin=mk_isin(f"IN0020{y % 100:02d}{digits(1)}{digits(2)}"))
        nm_style = rng.randrange(3)
        h['name'] = [f"GOI LOAN {cpn / 100:.2f}% {y}", f"{cpn / 100:.2f}% GS {date_s(mat, 'd mon y').upper()}",
                     f"{cpn / 100:.2f}% Government of India Stock {y}"][nm_style]
        h['name_has'] = [{'coupon', 'year'}, {'coupon', 'date'}, {'coupon', 'year'}][nm_style]
    elif kind == 'frb':
        y = rng.randint(2031, 2036)
        mat = between(D(y, 1, 5), D(y, 12, 20))
        h.update(security='government', coupon=None, mat=mat, face=100 * 100,
                 units=rng.randint(100, 3000), price=rng.randint(9900, 10300) / 100,
                 isin=mk_isin(f"IN0020{y % 100:02d}{digits(1)}{digits(2)}"))
        h['name'] = f"GOI FRB {y}"
        h['name_has'] = {'year'}
    elif kind == 'sdl':
        st, ab, code = pick(STATES)
        cpn = rng.randrange(680, 790, 1)
        y = rng.randint(2028, 2040)
        mat = between(D(y, 1, 5), D(y, 12, 20))
        h.update(security='government', coupon=cpn, mat=mat, face=100 * 100,
                 units=rng.randint(100, 5000), price=rng.randint(9700, 10450) / 100,
                 isin=mk_isin(f"IN{code}20{rng.randint(18, 26):02d}{digits(3)}"))
        h['name'] = pick([f"{cpn / 100:.2f}% {st.upper()} SDL {y}", f"SDL {ab} {cpn / 100:.2f}% {y}",
                          f"{st} State Development Loan {cpn / 100:.2f}% {y}"])
        h['name_has'] = {'coupon', 'year'}
    elif kind == 'tbill':
        days = pick([91, 182, 364])
        mat = stmt + dt.timedelta(days=rng.randint(10, days - 5))
        h.update(security='government', coupon=None, mat=mat, face=100 * 100,
                 units=rng.randint(100, 3000), price=rng.randint(9650, 9960) / 100,
                 isin=mk_isin(f"IN00{mat.year}{pick('XYZ')}{digits(2)}"))
        h['name'] = pick([f"GOI TBILL {days}D {date_s(mat, 'DMONYY')}", f"{days} DAY T-BILL {date_s(mat, 'DMONYYYY')}"])
        h['name_has'] = {'date'}
    else:  # sgb
        y = rng.randint(2028, 2034)
        mat = between(D(y, 1, 5), D(y, 12, 20))
        h.update(security='goldBond', coupon=250, mat=mat, face=None,
                 units=rng.randint(1, 120), price=rng.randint(1200000, 1360000) / 100,
                 isin=mk_isin(f"IN0020{rng.randint(16, 24):02d}{digits(3)}"))
        h['name'] = pick([f"SGB 2.50% {y} SR-{pick(['I', 'IV', 'VI', 'IX', 'XII'])}",
                          f"SOVEREIGN GOLD BOND 2.50% {y}", f"SGB{MON[mat.month - 1].upper()}{y % 100:02d} {pick(['II', 'VIII'])}"])
        h['name_has'] = {'coupon', 'year'} if '2.50%' in h['name'] else set()
    h['value'] = int(round(h['units'] * h['price'] * 100))
    return h


def mk_other(kind):
    if kind == 'eq':
        return {'kind': 'eq', 'name': pick(EQUITIES), 'isin': mk_isin(f"INE{issuer4()}01{rng.randint(0, 9)}{rng.randint(0, 9)}"),
                'units': rng.randint(1, 900), 'price': rng.randint(20000, 400000) / 100}
    if kind == 'trust':
        return {'kind': 'trust', 'name': pick(TRUSTS), 'isin': mk_isin(f"INE{issuer4()}2{rng.randint(3, 5)}0{rng.randint(1, 9)}"),
                'units': rng.randint(10, 2000), 'price': rng.randint(10000, 45000) / 100}
    return {'kind': 'fund', 'name': pick(FUNDS), 'isin': mk_isin(f"INF{digits(3)}{pick('KLMNP')}01{alnum(2)}"),
            'units': round(rng.randint(1000, 900000) / 1000, 3), 'price': rng.randint(1000, 90000) / 100}


def cas_num(v, style):
    if style == 'in':
        return num(v, 'in', dec=True)
    if style == 'west':
        return num(v, 'west', dec=True)
    return num(v, 'plain', dec=True)


def units_s(u):
    if isinstance(u, float) and u != int(u):
        return f'{u:.3f}'
    return pick([f'{int(u)}', f'{int(u)}.000', f'{int(u)}.00', f'{int(u):,}'])


def cas_statement(idx, layout, depo):
    stmt = pick([D(2026, 9, 30), D(2026, 10, 31), D(2026, 11, 30), D(2026, 12, 15), D(2026, 12, 26), D(2026, 11, 28)])
    nd = rng.randint(2, 6)
    kinds = rng.sample(['ncd', 'psu_tf', 'bank_bond', 'at1', 'gsec', 'frb', 'sdl', 'tbill', 'sgb', 'ncd', 'gsec', 'sgb'], nd)
    debts = [mk_debt(k, stmt) for k in kinds]
    others, seen = [], set()
    for _ in range(rng.randint(2, 7)):
        o = mk_other(pick(['eq', 'eq', 'eq', 'trust', 'fund', 'fund']))
        if o['name'] not in seen:
            seen.add(o['name'])
            others.append(o)
    for o in others:
        o['value'] = int(round(o['units'] * o['price'] * 100))
    style = pick(['in', 'in', 'west', 'plain'])
    ds = pick(['dmy-', 'd-mon-y', 'D-MON-Y', 'dmy/', 'd mon y'])
    first, last = person()
    dp_id = f"IN30{nz_digits(4)}" if depo == 'nsdl' else nz_digits(8)
    client = nz_digits(8)
    period_from = stmt.replace(day=1)
    head = []
    hdr_name = 'NSDL Consolidated Account Statement (CAS)' if depo == 'nsdl' else 'CDSL Consolidated Account Statement'
    ev_stmt = date_s(stmt, ds)
    ev_rows = {}

    def rec(h, field, s):
        ev_rows.setdefault(h['isin'], {})[field] = s
        return s

    def fmt_debt(h):
        u = rec(h, 'units', units_s(h['units']))
        v = rec(h, 'value', cas_num(h['value'], style))
        return u, v

    def name_ev(h):
        n = h['name']
        if 'coupon' in h['name_has'] and h.get('coupon'):
            rec(h, 'coupon', f"{h['coupon'] / 100:.2f}%")
        if 'date' in h['name_has']:
            for st in ('DMONYY', 'DMONYYYY', 'd mon y'):
                s = date_s(h['mat'], st)
                if st == 'd mon y':
                    s = s.upper()
                if s in n:
                    rec(h, 'mat', s)
        elif 'year' in h['name_has'] and h.get('mat'):
            rec(h, 'year', str(h['mat'].year))
        if 'perpetual' in h['name_has']:
            rec(h, 'perpetual', 'PERPETUAL' if 'PERPETUAL' in n else 'Perpetual')
        return n

    lines = []
    if layout != 'bullets':
        lines += [hdr_name.center(90).rstrip(), '',
                  pick([f"Statement for the period from {date_s(period_from, ds)} to {ev_stmt}",
                        f"Holding Statement as on {ev_stmt}", f"CAS for the month ending {ev_stmt}"]),
                  f"{first.upper()} {last.upper()}", f"Flat {rng.randint(101, 1504)}, {pick(STREETS)}",
                  f"PAN: XXXXX{digits(4)}X", '']
        total = sum(h['value'] for h in debts) + sum(o['value'] for o in others)
        lines += ['Summary of value of holdings', f"Total portfolio value: {cas_num(total, style)}",
                  f"Equity: {cas_num(sum(o['value'] for o in others if o['kind'] != 'fund'), style)}   "
                  f"Debt: {cas_num(sum(h['value'] for h in debts), style)}   Mutual Funds: {cas_num(sum(o['value'] for o in others if o['kind'] == 'fund'), style)}", '']
        lines += [f"{'NSDL' if depo == 'nsdl' else 'CDSL'} Demat Account  DP ID: {dp_id}  Client ID: {client}", '']

    def eq_lines(cols):
        out = []
        for o in others:
            out.append(cols(o))
        return out

    if layout == 'nsdl_sections':
        lines += ['Equities (E)', f"{'ISIN':<14}{'Company Name':<40}{'No. of Shares':>14}{'Market Price':>14}{'Value (Rs.)':>16}"]
        for o in others:
            if o['kind'] != 'fund':
                lines.append(f"{o['isin']:<14}{o['name']:<40}{units_s(o['units']):>14}{cas_num(int(o['price'] * 100), style):>14}{cas_num(o['value'], style):>16}")
        for sec, title in (('corporateBond', 'Corporate Bonds (CB)'), ('government', 'Government Securities (GS)'),
                           ('goldBond', 'Sovereign Gold Bonds (SGB)')):
            hs = [h for h in debts if h['security'] == sec]
            if not hs:
                continue
            lines += ['', title, f"{'ISIN':<14}{'Security':<46}{'Coupon':>8}{'Maturity':>13}{'Face Value':>12}{'Units':>10}{'Value':>16}"]
            for h in hs:
                n = name_ev(h)
                cp = rec(h, 'coupon', f"{h['coupon'] / 100:.2f}%") if h.get('coupon') else '-'
                mt = rec(h, 'mat', date_s(h['mat'], ds)) if h.get('mat') else 'Perpetual'
                if not h.get('mat'):
                    rec(h, 'perpetual', 'Perpetual')
                fv = rec(h, 'face', cas_num(h['face'], style)) if h.get('face') else '-'
                u, v = fmt_debt(h)
                lines.append(f"{h['isin']:<14}{n:<46}{cp:>8}{mt:>13}{fv:>12}{u:>10}{v:>16}")
        lines += ['', 'Mutual Fund Units held in demat (M)', f"{'ISIN':<14}{'Scheme':<52}{'Units':>12}{'NAV':>10}{'Value':>16}"]
        for o in others:
            if o['kind'] == 'fund':
                lines.append(f"{o['isin']:<14}{o['name']:<52}{units_s(o['units']):>12}{cas_num(int(o['price'] * 100), style):>10}{cas_num(o['value'], style):>16}")
    elif layout == 'cdsl_holding':
        lines += [f"HOLDING STATEMENT AS ON {date_s(stmt, 'dmy-')}" if ds != 'dmy-' else '', '',
                  'ISIN          ISIN Description                              Current Bal   Frozen Bal  Pledge Bal   Free Bal   Market Price / Face Value      Value (Rs)']
        if ds != 'dmy-':
            ev_stmt2 = date_s(stmt, 'dmy-')
        allh = debts + others
        rng.shuffle(allh)
        for h in allh:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
                fv = rec(h, 'face', cas_num(h['face'], style)) if h.get('face') and chance(0.5) else ''
                pr = cas_num(int(h['price'] * 100), style)
                pf = f"{pr} / {fv}" if fv else pr
            else:
                n, u, v, pf = o_name(h), units_s(h['units']), cas_num(h['value'], style), cas_num(int(h['price'] * 100), style)
            lines.append(f"{h['isin']:<14}{n:<46}{u:>12}{'0.000':>12}{'0.000':>12}{u:>11}   {pf:>24}{v:>18}")
    elif layout == 'wrapped_fixed':
        lines += ['Sr  ISIN / Security Name                         Quantity        Rate          Amount', '-' * 88]
        for i, h in enumerate(debts + others, 1):
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
            else:
                n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
            cut = n.rfind(' ', 0, 29) if len(n) > 28 else len(n)
            cut = cut if cut > 0 else len(n)
            first_part, rest = n[:cut], n[cut:].strip()
            lines.append(f"{i:<4}{h['isin']} {first_part:<30}{u:>12}{cas_num(int(h['price'] * 100), style):>14}{v:>16}")
            if rest:
                lines.append(f"{'':<17}{rest}")
            if 'security' in h and h.get('mat') and chance(0.5) and 'mat' not in ev_rows.get(h['isin'], {}):
                lines.append(f"{'':<17}Maturity: {rec(h, 'mat', date_s(h['mat'], ds))}")
    elif layout == 'pipe_csv':
        lines += ['isin|description|qty|price|value|asset_class']
        for h in debts + others:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
                cls = {'corporateBond': 'BOND', 'government': 'GSEC', 'goldBond': 'SGB'}[h['security']]
            else:
                n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
                cls = 'EQ' if h['kind'] != 'fund' else 'MF'
            lines.append(f"{h['isin']}|{n}|{u}|{cas_num(int(h['price'] * 100), 'plain')}|{v}|{cls}")
    elif layout == 'tabs':
        lines += ['ISIN\tName\tBalance\tValue']
        for h in others + debts:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
            else:
                n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
            lines.append(f"{h['isin']}\t{n}\t{u}\t{v}")
    elif layout == 'cards':
        for h in debts + others:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
                lines += [f"ISIN : {h['isin']}", f"Security Name : {n}", f"Type : {'Debt' if h['security'] != 'goldBond' else 'Sovereign Gold Bond'}",
                          f"Quantity : {u}", f"Market Value : {v}"]
                if h.get('mat') and 'mat' not in ev_rows.get(h['isin'], {}) and chance(0.6):
                    lines.append(f"Redemption Date : {rec(h, 'mat', date_s(h['mat'], ds))}")
                if h.get('coupon') and 'coupon' not in ev_rows.get(h['isin'], {}) and chance(0.6):
                    lines.append(f"Coupon : {rec(h, 'coupon', f'{h['coupon'] / 100:.2f}%')}")
            else:
                lines += [f"ISIN : {h['isin']}", f"Security Name : {h['name']}",
                          f"Type : {'Equity' if h['kind'] == 'eq' else 'REIT/InvIT Units' if h['kind'] == 'trust' else 'Mutual Fund'}",
                          f"Quantity : {units_s(h['units'])}", f"Market Value : {cas_num(h['value'], style)}"]
            lines.append('')
    elif layout == 'debt_columns':
        lines += ['DEBT INSTRUMENTS', 'ISIN, Issuer / Instrument, Coupon Rate, Maturity Date, Face Value, Holding, Market Value']
        for h in debts:
            n = name_ev(h)
            cp = rec(h, 'coupon', f"{h['coupon'] / 100:.2f}") if h.get('coupon') else 'FLOATING' if h['kind'] == 'frb' else '-'
            if h['kind'] == 'frb':
                cp = 'FLOATING'
            mt = rec(h, 'mat', date_s(h['mat'], ds)) if h.get('mat') else rec(h, 'perpetual', 'PERPETUAL')
            fv = rec(h, 'face', cas_num(h['face'], 'plain')) if h.get('face') else 'NA'
            u, v = fmt_debt(h)
            lines.append(f"{h['isin']}, {n.replace(',', ' ')}, {cp}, {mt}, {fv}, {u}, {v.replace(',', '')}")
            ev_rows[h['isin']]['value'] = v.replace(',', '')
        lines += ['', 'EQUITY SHARES', 'ISIN, Company, Holding, Market Value']
        for o in others:
            lines.append(f"{o['isin']}, {o['name']}, {units_s(o['units']).replace(',', '')}, {cas_num(o['value'], 'plain')}")
    elif layout == 'value_first':
        lines += ['Value (INR)        Units        ISIN            Description']
        for h in debts + others:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
            else:
                n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
            lines.append(f"{v:>16}   {u:>10}   {h['isin']}    {n}")
    elif layout == 'markdown':
        lines += ['| ISIN | Instrument | Units | Price | Value |', '|---|---|---:|---:|---:|']
        for h in debts + others:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
            else:
                n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
            lines.append(f"| {h['isin']} | {n} | {u} | {cas_num(int(h['price'] * 100), style)} | {v} |")
    elif layout == 'two_depos':
        other_depo = 'CDSL' if depo == 'nsdl' else 'NSDL'
        half = max(1, len(debts) // 2)
        for blk, hs, os_ in ((f"{depo.upper()} account {dp_id} / {client}", debts[:half], others[:len(others) // 2]),
                             (f"{other_depo} account {nz_digits(8)} / {nz_digits(8)}", debts[half:], others[len(others) // 2:])):
            lines += [blk, f"{'ISIN':<14}{'Security':<48}{'Balance':>10}{'Value':>16}"]
            for h in os_ + hs:
                if 'security' in h:
                    n = name_ev(h)
                    u, v = fmt_debt(h)
                else:
                    n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
                lines.append(f"{h['isin']:<14}{n:<48}{u:>10}{v:>16}")
            lines.append('')
    elif layout == 'isin_below':
        for h in debts + others:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
            else:
                n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
            lines += [n, f"   ISIN {h['isin']}    Qty {u}    Value {v}"]
    elif layout == 'transactions':
        sold = mk_debt(pick(['ncd', 'psu_tf']), stmt)
        lines += ['Transaction details for the period', 'Date        ISIN          Security                                  Debit   Credit   Closing Bal']
        sd = date_s(stmt - dt.timedelta(days=rng.randint(2, 20)), ds)
        lines.append(f"{sd:<12}{sold['isin']:<14}{sold['name']:<42}{units_s(sold['units']):>7}{'':>9}{'0':>13}")
        for h in debts[:2]:
            bd = date_s(stmt - dt.timedelta(days=rng.randint(2, 25)), ds)
            lines.append(f"{bd:<12}{h['isin']:<14}{h['name']:<42}{'':>7}{units_s(h['units']):>9}{units_s(h['units']):>13}")
        lines += ['', f"Holdings as on {ev_stmt}", 'ISIN          Security                                          Closing Bal          Value']
        for h in debts + others:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
            else:
                n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
            lines.append(f"{h['isin']:<14}{n:<50}{u:>12}{v:>15}")
    elif layout == 'paged':
        allh = others + debts
        rng.shuffle(allh)
        per = max(2, len(allh) // 2)
        for pg in range(0, len(allh), per):
            lines += [f"Page {pg // per + 1}", f"{'ISIN':<14}{'Security':<40}{'Units':>10}{'Value':>16}"]
            for h in allh[pg:pg + per]:
                if 'security' in h:
                    n = name_ev(h)
                    u, v = fmt_debt(h)
                else:
                    n, u, v = h['name'], units_s(h['units']), cas_num(h['value'], style)
                cut = n.rfind(' ', 0, 37)
                if len(n) > 36 and cut > 0:
                    lines.append(f"{h['isin']:<14}{n[:cut]:<40}{u:>10}{v:>16}")
                    lines.append(f"{'':<14}{n[cut:].strip()}")
                else:
                    lines.append(f"{h['isin']:<14}{n:<40}{u:>10}{v:>16}")
            lines += ['', 'contd. on next page' if pg + per < len(allh) else 'End of holdings', '\f']
    else:  # bullets
        lines += [f"Dear {first} {last},", '', f"Here is a summary of your {depo.upper()} demat holdings as on {ev_stmt}.", '']
        for h in debts + others:
            if 'security' in h:
                n = name_ev(h)
                u, v = fmt_debt(h)
                lines.append(f"- You hold {u} units of {n} (ISIN {h['isin']}) valued at Rs. {v}.")
            else:
                lines.append(f"- {units_s(h['units'])} units of {h['name']} (ISIN {h['isin']}) worth Rs. {cas_num(h['value'], style)}.")
        lines += ['', 'This summary is generated from your consolidated account statement.']
    lines += ['', pick(['Note: Values are based on closing prices on the statement date.',
                        'Market value of debt securities is indicative.', '']),
              f"{'National Securities Depository Limited' if depo == 'nsdl' else 'Central Depository Services (India) Limited'}"]
    text = '\n'.join(lines)
    holdings = []
    for h in debts:
        evr = ev_rows.get(h['isin'], {})
        lab = {'isin': h['isin'], 'name': h['name'], 'security': h['security'], 'units': h['units'],
               'value_minor': h['value']}
        if 'coupon' in evr and h.get('coupon'):
            lab['coupon_bps'] = h['coupon']
        if 'face' in evr:
            lab['face_value_minor'] = h['face']
        if 'mat' in evr:
            lab['matures_on'] = iso(h['mat'])
        elif 'year' in evr:
            lab['maturity_year'] = h['mat'].year
        if 'perpetual' in evr:
            lab['perpetual'] = True
        lab['evidence'] = evr
        holdings.append(lab)
    sample = {'id': f'cas-{idx:02d}', 'file': f'cas_{idx:02d}.txt', 'depository': depo,
              'statement_date': iso(stmt), 'statement_date_evidence': ev_stmt, 'tags': [layout],
              'equities': sum(1 for o in others if o['kind'] != 'fund'),
              'funds': sum(1 for o in others if o['kind'] == 'fund'), 'holdings': holdings}
    return sample, text


def o_name(h):
    return h['name']


CAS_LAYOUTS = ['nsdl_sections', 'cdsl_holding', 'wrapped_fixed', 'pipe_csv', 'tabs', 'cards',
               'debt_columns', 'value_first', 'markdown', 'two_depos', 'isin_below', 'transactions',
               'paged', 'bullets']


# =============================================================== main
def main():
    os.makedirs(OUT, exist_ok=True)
    ins_cases, dep_cases = [], []
    plan = ([('renewal_due', None, None)] * 25 + [('premium_paid', None, None)] * 25 +
            [('policy_issued', None, None)] * 24)
    statuses = ['submitted'] * 5 + ['info_requested'] * 5 + ['approved'] * 5 + ['paid'] * 6 + ['rejected'] * 5
    plan += [('claim_update', s, None) for s in statuses]
    reasons = ['surrendered'] * 5 + ['cancelled'] * 6 + ['lapsed'] * 6 + [None] * 3
    plan += [('policy_ended', None, r) for r in reasons]
    n = 0
    for i, (kind, st, rs) in enumerate(plan):
        c, d, m = make_ins_positive(kind, i, st, rs)
        n += 1
        ins_cases.append({'id': f'ins-{n:03d}', 'source': m['channel'], 'channel': m['channel'],
                          'tags': m['tags'], 'from': m['frm'], 'subject': m['subject'], 'body': m['body'],
                          'received_at': recv(c['recv']), 'expect': m['expect'], 'evidence': d.ev})
    k = 0
    for cls, cnt in INS_NEG:
        for _ in range(cnt):
            chan, frm, subj, body = neg_ins(cls)
            k += 1
            ins_cases.append({'id': f'ins-neg-{k:02d}', 'source': cls, 'channel': chan, 'tags': [cls, chan],
                              'from': frm, 'subject': subj, 'body': body,
                              'received_at': recv(between(D(2026, 8, 1), D(2026, 12, 28))), 'expect': None})
    fd_plan = ([('opened', False)] * 20 + [('renewed', False)] * 16 + [('matured', False)] * 16 +
               [('closed', False)] * 14 + [('matured', True)] * 14)
    for i, (kind, notice) in enumerate(fd_plan):
        c, d, m = make_fd_positive(kind, notice)
        dep_cases.append({'id': f'fd-{i + 1:03d}', 'source': m['channel'], 'channel': m['channel'],
                          'tags': m['tags'], 'from': m['frm'], 'subject': m['subject'], 'body': m['body'],
                          'received_at': recv(c['recv']), 'expect': m['expect'], 'evidence': d.ev})
    k = 0
    for cls, cnt in DEP_NEG:
        for _ in range(cnt):
            chan, frm, subj, body = neg_dep(cls)
            k += 1
            dep_cases.append({'id': f'fd-neg-{k:02d}', 'source': cls, 'channel': chan, 'tags': [cls, chan],
                              'from': frm, 'subject': subj, 'body': body,
                              'received_at': recv(between(D(2026, 8, 1), D(2026, 12, 28))), 'expect': None})
    samples = []
    for i in range(20):
        layout = CAS_LAYOUTS[i % len(CAS_LAYOUTS)] if i < len(CAS_LAYOUTS) else pick(CAS_LAYOUTS)
        depo = 'nsdl' if i % 2 == 0 else 'cdsl'
        s, text = cas_statement(i + 1, layout, depo)
        samples.append(s)
        with open(os.path.join(OUT, s['file']), 'w', encoding='utf-8') as fh:
            fh.write(text + '\n')
    meta = {'seed': SEED, 'generator': 'tool/gen_fresh_heldout_20.py'}
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as fh:
        json.dump({**meta, 'cases': ins_cases}, fh, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as fh:
        json.dump({**meta, 'cases': dep_cases}, fh, ensure_ascii=False, indent=1)
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as fh:
        json.dump({**meta, 'samples': samples}, fh, ensure_ascii=False, indent=1)
    print(f'insurance: {sum(1 for c in ins_cases if c["expect"])} positives, '
          f'{sum(1 for c in ins_cases if not c["expect"])} negatives')
    print(f'deposit: {sum(1 for c in dep_cases if c["expect"])} positives, '
          f'{sum(1 for c in dep_cases if not c["expect"])} negatives')
    print(f'cas: {len(samples)} statements, {sum(len(s["holdings"]) for s in samples)} debt holdings')


if __name__ == '__main__':
    main()
